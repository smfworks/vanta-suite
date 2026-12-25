# Recipe: Vanta Desk MCP clients

Vanta Desk can run as a Model Context Protocol (MCP) server over stdio:

```bash
vanta-desk mcp serve
```

The client starts the process and exchanges newline-delimited JSON-RPC 2.0 messages on stdin and stdout. Diagnostics go to stderr. This mode does not open a network port and does not use the HTTP gateway token.

## Configuration

Use [`../addons/mcp/vanta-desk.mcp.json`](../addons/mcp/vanta-desk.mcp.json):

```json
{
  "mcpServers": {
    "vanta-desk": {
      "command": "vanta-desk",
      "args": ["mcp", "serve", "--audit-db", "/path/to/vanta-desk-audit.db"]
    }
  }
}
```

Use an absolute path for `command` if the client does not inherit a PATH that includes `~/.local/bin`. Point `--audit-db` at a persistent file so the audit chain survives restarts.

## Scoped sessions

The MCP server is fail-closed. By default only the read-only tools are available.

| Tool | Plane | Enabled by |
| --- | --- | --- |
| `desk_doctor` | Control | default (`--allow-read-only`) |
| `desk_audit_verify` | Control | default (`--allow-read-only`) |
| `desk_observe` | Computer | `--allow-observe` |
| `desk_act` | Computer | `--allow-computer` |
| `desk_terminal_exec` | Terminal | `--allow-terminal` |
| `desk_browser_observe` | Browser | `--allow-browser` |
| `desk_browser_act` | Browser | `--allow-browser` |

Enable only the flags the operator intends to grant, for example:

```json
{
  "mcpServers": {
    "vanta-desk": {
      "command": "vanta-desk",
      "args": ["mcp", "serve", "--allow-observe", "--audit-db", "/path/to/vanta-desk-audit.db"]
    }
  }
}
```

## Approval gates

MCP tools never approve their own actions. Every call goes through the Vanta Desk policy engine, observation freshness checks, sensitive-surface guards, and the audit journal. Actions that require approval stay pending until an operator decides, for example through the Vanta Desk console or a supervising client. Do not configure a client to auto-approve Desk actions.

## Checking the setup

```bash
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
  | vanta-desk mcp serve --audit-db /tmp/vanta-desk-mcp-check.db
```

`tools/list` should show only the tools allowed by the flags you passed.

## MCP or the Vanta Prime integration?

- Use **MCP stdio** when an MCP-compatible host should drive Vanta Desk directly.
- Use the **Vanta Prime integration** ([`prime-plus-desk.md`](prime-plus-desk.md)) when Vanta Desk should be part of the Vanta Prime agent loop, Desk panel, and approval cards over the loopback `vanta.desk/v1` gateway.
