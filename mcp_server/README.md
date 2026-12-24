# MemoNode MCP Server (`stdio`)

**Русский** | [English](README.en.md)

Локальный `stdio` MCP-сервер на чистом Python 3 (без внешних зависимостей).
Работает строго по loopback `127.0.0.1` через файл `mcp_bridge.json`, который MemoNodes автоматически создаёт при запуске на Windows.

## Проверка запуска

```powershell
python "C:\path\to\MemoNode\mcp_server\server.py" --self-check
```

## Подключение в MCP-клиент (JSON-конфиг)

```json
{
  "mcpServers": {
    "memonodes": {
      "command": "python",
      "args": [
        "C:\\path\\to\\MemoNode\\mcp_server\\server.py"
      ]
    }
  }
}
```

При необходимости можно явно указать путь к `mcp_bridge.json` через переменную окружения `MEMONODE_BRIDGE_JSON`.

## Доступные инструменты

- `list_boards`, `get_board_outline`, `search_nodes`
- `create_board`, `create_node`, `update_node`, `delete_node`
- `connect_nodes`, `update_edge`, `delete_edge`, `create_branch` (атомарный `/batch` с одним шагом Undo/Redo)
- `focus_nodes`, `get_attachment`
- `read_mnode` — безопасное чтение `.mnode` напрямую с диска даже когда MemoNodes закрыт (с защитой от Zip Slip и Zip Bomb).
