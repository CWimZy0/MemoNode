# MemoNode MCP Server (`stdio`)

[Русский](README.md) | **English**

A zero-dependency local `stdio` MCP server written in pure Python 3.
It communicates strictly over loopback `127.0.0.1` using `mcp_bridge.json`, which MemoNode generates automatically when running on Windows.

## Self-check

```powershell
python "C:\path\to\MemoNode\mcp_server\server.py" --self-check
```

## MCP Client Configuration (JSON)

```json
{
  "mcpServers": {
    "memonode": {
      "command": "python",
      "args": [
        "C:\\path\\to\\MemoNode\\mcp_server\\server.py"
      ]
    }
  }
}
```

If needed, you can specify an explicit path to `mcp_bridge.json` via the `MEMONODE_BRIDGE_JSON` environment variable.

## Available Tools

- `list_boards`, `get_board_outline`, `search_nodes`
- `create_board`, `create_node`, `update_node`, `delete_node`
- `connect_nodes`, `update_edge`, `delete_edge`, `create_branch` (atomic `/batch` with single Undo/Redo step)
- `focus_nodes`, `get_attachment`
- `read_mnode` — safely read `.mnode` archives directly from disk even when MemoNode is closed (with Zip Slip and Zip Bomb protection).
