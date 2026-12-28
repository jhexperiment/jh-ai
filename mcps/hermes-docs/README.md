# hermes-docs-mcp

A small MCP server (stdio, no dependencies, Python 3.8+) that serves a local copy of the Hermes Agent docs.

## Setup

1. Download the full docs once: `https://hermes-agent.nousresearch.com/docs/llms-full.txt` (about 1.8 MB), and save it as `llms-full.txt` next to `server.py`, or anywhere and set `HERMES_DOCS_FILE`.
2. Re-download when the docs change.

## Tools

- `list_docs`: lists page titles with index numbers.
- `search_docs(query, limit?)`: keyword search, returns the best pages with snippets.
- `read_doc(page, offset?, max_chars?)`: reads a page by title or index. Long pages come back in chunks.

## Add to Hermes (`~/.hermes/config.yaml`)

```yaml
mcp_servers:
  hermes-docs:
    command: "python3"
    args: ["-I", "/absolute/path/to/hermes-docs-mcp/server.py"]
    env:
      HERMES_DOCS_FILE: "/absolute/path/to/llms-full.txt"
```

Then run `/reload-mcp` in Hermes.

## Add to Claude Desktop or Claude Code

```json
{
  "mcpServers": {
    "hermes-docs": {
      "command": "python3",
      "args": ["-I", "/absolute/path/to/hermes-docs-mcp/server.py"],
      "env": { "HERMES_DOCS_FILE": "/absolute/path/to/llms-full.txt" }
    }
  }
}
```

## Notes

- Pages are split at each `<!-- source: ... -->` marker, which the official `llms-full.txt` uses. If the file has no markers, the server falls back to splitting at top-level `# ` headings.
- Tested against the uploaded `llms-full.txt`: 277 pages plus a preamble.
- Search is plain keyword matching, not semantic.
