#!/usr/bin/env python3
"""
MemoNodes stdio MCP server (Python 3 stdlib only, zero external dependencies).
Talks strictly to http://127.0.0.1:<port> using Bearer token from mcp_bridge.json,
and safely reads .mnode archives offline via read_mnode(path).
"""

import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path
from typing import Any, Dict, List, Optional

WINDOWS_RESERVED = re.compile(
    r"^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$", re.IGNORECASE
)
MAX_ZIP_ENTRIES = 500
MAX_ZIP_UNCOMPRESSED_BYTES = 250 * 1024 * 1024  # 250 MB


def find_bridge_json() -> Optional[Path]:
    env_path = os.environ.get("MEMONODE_BRIDGE_JSON")
    if env_path:
        p = Path(env_path)
        if p.is_file():
            return p

    candidates: List[Path] = []
    appdata = os.environ.get("APPDATA")
    if appdata:
        root = Path(appdata)
        candidates.extend(
            [
                root / "CWimZy0" / "MemoNode" / "mcp_bridge.json",
                root / "MemoNode" / "mcp_bridge.json",
                root / "MemoNodes" / "mcp_bridge.json",
            ]
        )
        # Fallback: поиск на 2 уровня в глубину в %APPDATA%
        for c in candidates:
            if c.is_file():
                return c
        try:
            for p in root.glob("*/*/mcp_bridge.json"):
                if p.is_file():
                    return p
        except OSError:
            pass
    return None


def load_bridge_info() -> Dict[str, Any]:
    path = find_bridge_json()
    if path is None or not path.is_file():
        raise RuntimeError(
            "Открой MemoNodes на ПК (файл mcp_bridge.json не найден)."
        )
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("host") != "127.0.0.1":
        raise RuntimeError("Недопустимый host в mcp_bridge.json (разрешён только 127.0.0.1).")
    return data


def call_bridge(
    method: str,
    path: str,
    body: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    info = load_bridge_info()
    port = int(info["port"])
    token = str(info["token"])
    url = f"http://127.0.0.1:{port}{path}"
    payload = json.dumps(body).encode("utf-8") if body is not None else None

    req = urllib.request.Request(
        url,
        data=payload,
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
            "Host": f"127.0.0.1:{port}",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {e.code}: {raw}")
    except urllib.error.URLError:
        raise RuntimeError(
            "Открой MemoNodes на ПК — локальный мост 127.0.0.1 не отвечает."
        )


def safe_read_mnode(file_path: str) -> Dict[str, Any]:
    p = Path(file_path).resolve()
    if not p.is_file():
        raise RuntimeError(f"Файл не найден: {file_path}")

    with zipfile.ZipFile(p, "r") as zf:
        infos = zf.infolist()
        if len(infos) > MAX_ZIP_ENTRIES:
            raise RuntimeError(
                f"Zip Bomb protection: слишком много файлов ({len(infos)} > {MAX_ZIP_ENTRIES})."
            )
        total_size = 0
        board_data: Optional[Dict[str, Any]] = None
        asset_list: List[Dict[str, Any]] = []

        for entry in infos:
            norm = entry.filename.replace("\\", "/")
            if norm.startswith("/") or ".." in norm or re.match(r"^[a-zA-Z]:", norm):
                raise RuntimeError(f"Zip Slip detected in archive entry: {entry.filename}")
            base = norm.split("/")[-1]
            if base and WINDOWS_RESERVED.match(base):
                raise RuntimeError(f"Reserved Windows filename in archive: {entry.filename}")
            if entry.file_size < 0 or entry.file_size > MAX_ZIP_UNCOMPRESSED_BYTES:
                raise RuntimeError(f"Zip Bomb protection: invalid entry size {entry.filename}")
            total_size += entry.file_size
            if total_size > MAX_ZIP_UNCOMPRESSED_BYTES:
                raise RuntimeError("Zip Bomb protection: total uncompressed size limit exceeded.")

            if norm == "board.json":
                board_data = json.loads(zf.read(entry).decode("utf-8"))
            elif norm.startswith("assets/") and not entry.is_dir():
                asset_list.append({"name": norm[len("assets/"):], "size": entry.file_size})

        if board_data is None:
            raise RuntimeError("В архиве .mnode не найден board.json.")
        return {"board": board_data, "assets": asset_list}


TOOLS: List[Dict[str, Any]] = [
    {
        "name": "list_boards",
        "description": "Получить список всех досок MemoNodes.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "get_board_outline",
        "description": "Получить сжатый граф доски без координат и бинарников.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "nodeId": {"type": "string"},
                "depth": {"type": "integer"},
            },
            "required": ["boardId"],
        },
    },
    {
        "name": "search_nodes",
        "description": "Поиск нод по заголовку, тексту и именам вложений.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "q": {"type": "string"},
            },
            "required": ["boardId", "q"],
        },
    },
    {
        "name": "create_board",
        "description": "Создать новую доску.",
        "inputSchema": {
            "type": "object",
            "properties": {"title": {"type": "string"}},
            "required": ["title"],
        },
    },
    {
        "name": "create_node",
        "description": "Создать новую ноду на доске (с авто-раскладкой, если x/y не заданы).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "title": {"type": "string"},
                "content": {"type": "string"},
                "status": {"type": "string", "enum": ["thought", "argument", "question", "summary"]},
                "frameId": {"type": "string"},
                "x": {"type": "number"},
                "y": {"type": "number"},
            },
            "required": ["boardId", "title"],
        },
    },
    {
        "name": "update_node",
        "description": "Обновить заголовок, текст, статус или привязку к фрейму ноды.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "nodeId": {"type": "string"},
                "title": {"type": "string"},
                "content": {"type": "string"},
                "status": {"type": "string"},
                "frameId": {"type": "string"},
            },
            "required": ["boardId", "nodeId"],
        },
    },
    {
        "name": "delete_node",
        "description": "Мягко удалить ноду (tombstone).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "nodeId": {"type": "string"},
            },
            "required": ["boardId", "nodeId"],
        },
    },
    {
        "name": "connect_nodes",
        "description": "Соединить две ноды связью.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "sourceId": {"type": "string"},
                "targetId": {"type": "string"},
                "label": {"type": "string"},
                "meaning": {"type": "string"},
                "sourcePort": {"type": "string"},
                "targetPort": {"type": "string"},
            },
            "required": ["boardId", "sourceId", "targetId"],
        },
    },
    {
        "name": "update_edge",
        "description": "Изменить подпись или смысл связи.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "edgeId": {"type": "string"},
                "label": {"type": "string"},
                "meaning": {"type": "string"},
            },
            "required": ["boardId", "edgeId"],
        },
    },
    {
        "name": "delete_edge",
        "description": "Мягко удалить связь.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "edgeId": {"type": "string"},
            },
            "required": ["boardId", "edgeId"],
        },
    },
    {
        "name": "create_branch",
        "description": "Атомарно создать ветку нод и связей (tempId -> realId) одним шагом Undo/Redo.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "nodes": {"type": "array", "items": {"type": "object"}},
                "edges": {"type": "array", "items": {"type": "object"}},
            },
            "required": ["boardId", "nodes"],
        },
    },
    {
        "name": "focus_nodes",
        "description": "Переключить доску и сфокусировать камеру на указанных нодах на ПК.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "nodeIds": {"type": "array", "items": {"type": "string"}},
            },
            "required": ["boardId"],
        },
    },
    {
        "name": "get_attachment",
        "description": "Получить метаданные вложения (и содержимое для картинок/текста до 2 МБ).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "attachmentId": {"type": "string"},
                "includeContent": {"type": "boolean"},
            },
            "required": ["boardId", "attachmentId"],
        },
    },
    {
        "name": "create_frame",
        "description": "Создать фрейм-контейнер на холсте.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "title": {"type": "string"},
                "accent": {"type": "string", "enum": ["primary", "secondary", "tertiary", "neutral"]},
                "x": {"type": "number"},
                "y": {"type": "number"},
                "width": {"type": "number"},
                "height": {"type": "number"},
            },
            "required": ["boardId", "title"],
        },
    },
    {
        "name": "update_frame",
        "description": "Переименовать, свернуть/развернуть или изменить геометрию фрейма.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "frameId": {"type": "string"},
                "title": {"type": "string"},
                "accent": {"type": "string", "enum": ["primary", "secondary", "tertiary", "neutral"]},
                "isCollapsed": {"type": "boolean"},
                "x": {"type": "number"},
                "y": {"type": "number"},
                "width": {"type": "number"},
                "height": {"type": "number"},
                "rebindNodes": {"type": "boolean"},
            },
            "required": ["boardId", "frameId"],
        },
    },
    {
        "name": "delete_frame",
        "description": "Удалить фрейм (по умолчанию ноды внутри остаются на холсте).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "boardId": {"type": "string"},
                "frameId": {"type": "string"},
                "deleteNodes": {"type": "boolean"},
            },
            "required": ["boardId", "frameId"],
        },
    },
    {
        "name": "read_mnode",
        "description": "Безопасно прочитать локальный архив .mnode напрямую (с защитой от Zip Slip и Zip Bomb).",
        "inputSchema": {
            "type": "object",
            "properties": {"path": {"type": "string"}},
            "required": ["path"],
        },
    },
]


def execute_tool(name: str, args: Dict[str, Any]) -> Any:
    if name == "read_mnode":
        return safe_read_mnode(args["path"])
    if name == "list_boards":
        return call_bridge("GET", "/boards")
    if name == "get_board_outline":
        qs = {}
        if args.get("nodeId"):
            qs["nodeId"] = args["nodeId"]
        if args.get("depth") is not None:
            qs["depth"] = str(args["depth"])
        suffix = f"?{urllib.parse.urlencode(qs)}" if qs else ""
        return call_bridge("GET", f"/boards/{args['boardId']}/outline{suffix}")
    if name == "search_nodes":
        qs = urllib.parse.urlencode({"q": args.get("q", "")})
        return call_bridge("GET", f"/boards/{args['boardId']}/search?{qs}")
    if name == "create_board":
        return call_bridge("POST", "/boards", {"title": args["title"]})
    if name == "create_node":
        return call_bridge("POST", f"/boards/{args['boardId']}/nodes", args)
    if name == "update_node":
        return call_bridge(
            "PATCH",
            f"/boards/{args['boardId']}/nodes/{args['nodeId']}",
            args,
        )
    if name == "delete_node":
        return call_bridge(
            "DELETE",
            f"/boards/{args['boardId']}/nodes/{args['nodeId']}",
        )
    if name == "connect_nodes":
        return call_bridge("POST", f"/boards/{args['boardId']}/edges", args)
    if name == "update_edge":
        return call_bridge(
            "PATCH",
            f"/boards/{args['boardId']}/edges/{args['edgeId']}",
            args,
        )
    if name == "delete_edge":
        return call_bridge(
            "DELETE",
            f"/boards/{args['boardId']}/edges/{args['edgeId']}",
        )
    if name == "create_frame":
        return call_bridge("POST", f"/boards/{args['boardId']}/frames", args)
    if name == "update_frame":
        return call_bridge(
            "PATCH",
            f"/boards/{args['boardId']}/frames/{args['frameId']}",
            args,
        )
    if name == "delete_frame":
        return call_bridge(
            "DELETE",
            f"/boards/{args['boardId']}/frames/{args['frameId']}",
            {"deleteNodes": bool(args.get("deleteNodes", False))},
        )
    if name == "create_branch":
        return call_bridge(
            "POST",
            f"/boards/{args['boardId']}/batch",
            {"nodes": args.get("nodes", []), "edges": args.get("edges", [])},
        )
    if name == "focus_nodes":
        return call_bridge(
            "POST",
            f"/boards/{args['boardId']}/focus",
            {"nodeIds": args.get("nodeIds", [])},
        )
    if name == "get_attachment":
        inc = "?include=content" if args.get("includeContent") else ""
        return call_bridge(
            "GET",
            f"/boards/{args['boardId']}/assets/{args['attachmentId']}{inc}",
        )
    raise RuntimeError(f"Unknown tool: {name}")


def send_response(obj: Dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def main() -> None:
    if "--self-check" in sys.argv:
        print(json.dumps({"ok": True, "tools": len(TOOLS)}))
        return

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue

        req_id = req.get("id")
        method = req.get("method", "")
        params = req.get("params") or {}

        if method == "initialize":
            send_response(
                {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "result": {
                        "protocolVersion": "2024-11-05",
                        "capabilities": {"tools": {}},
                        "serverInfo": {"name": "memonodes-mcp", "version": "0.2.0"},
                    },
                }
            )
        elif method == "notifications/initialized":
            continue
        elif method == "tools/list":
            send_response(
                {"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOLS}}
            )
        elif method == "tools/call":
            tool_name = params.get("name", "")
            tool_args = params.get("arguments") or {}
            try:
                res = execute_tool(tool_name, tool_args)
                send_response(
                    {
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "result": {
                            "content": [
                                {
                                    "type": "text",
                                    "text": json.dumps(res, ensure_ascii=False, indent=2),
                                }
                            ]
                        },
                    }
                )
            except Exception as e:
                send_response(
                    {
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "result": {
                            "isError": True,
                            "content": [{"type": "text", "text": str(e)}],
                        },
                    }
                )
        elif req_id is not None:
            send_response(
                {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "error": {"code": -32601, "message": f"Method not found: {method}"},
                }
            )


if __name__ == "__main__":
    main()
