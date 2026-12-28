#!/usr/bin/env python3
"""Small stdio MCP server that serves a local copy of the Hermes Agent docs.

Reads a markdown file (normally llms-full.txt from the official docs site)
and exposes three tools: list_docs, search_docs, read_doc.

No third-party dependencies. Set HERMES_DOCS_FILE to the path of the file,
or put llms-full.txt in the same directory as this script.
"""

import json
import os
import re
import sys

PROTOCOL_VERSION = "2024-11-05"
SERVER_INFO = {"name": "hermes-docs", "version": "0.1.0"}
SNIPPET_CHARS = 300
MAX_READ_CHARS = 8000

HEADING_RE = re.compile(r"^# (.+?)\s*$", re.MULTILINE)
# Official llms-full.txt marks each page with a source comment. Prefer these:
# a '# ' line inside a code block would otherwise start a false page.
SOURCE_RE = re.compile(r"^<!-- source: (.+?) -->\s*$", re.MULTILINE)


def log(msg):
    print(f"[hermes-docs] {msg}", file=sys.stderr, flush=True)


def load_pages(path):
    """Split the markdown into pages at each top-level '# ' heading."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    pages = []
    src_matches = list(SOURCE_RE.finditer(text))
    if src_matches:
        if src_matches[0].start() > 0 and text[: src_matches[0].start()].strip():
            pages.append({"title": "(preamble)", "body": text[: src_matches[0].start()]})
        for i, m in enumerate(src_matches):
            end = src_matches[i + 1].start() if i + 1 < len(src_matches) else len(text)
            body = text[m.start():end]
            h1 = HEADING_RE.search(body)
            title = h1.group(1).strip() if h1 else m.group(1).strip()
            pages.append({"title": title, "body": body})
    else:
        matches = list(HEADING_RE.finditer(text))
        if not matches:
            pages.append({"title": os.path.basename(path), "body": text})
        else:
            if matches[0].start() > 0 and text[: matches[0].start()].strip():
                pages.append({"title": "(preamble)", "body": text[: matches[0].start()]})
            for i, m in enumerate(matches):
                end = matches[i + 1].start() if i + 1 < len(matches) else len(text)
                pages.append({"title": m.group(1).strip(), "body": text[m.start():end]})
    log(f"loaded {len(pages)} pages from {path}")
    return pages


def find_page(pages, ref):
    """Resolve a page by 1-based index or by title (exact, then substring)."""
    if isinstance(ref, int) or (isinstance(ref, str) and ref.isdigit()):
        idx = int(ref)
        if 1 <= idx <= len(pages):
            return pages[idx - 1], None
        return None, f"No page with index {idx}. Valid range is 1-{len(pages)}."
    needle = str(ref).strip().lower()
    exact = [p for p in pages if p["title"].lower() == needle]
    if len(exact) == 1:
        return exact[0], None
    partial = [p for p in pages if needle in p["title"].lower()]
    if len(partial) == 1:
        return partial[0], None
    if not partial:
        return None, f"No page titled like '{ref}'. Use list_docs to see titles."
    names = "; ".join(p["title"] for p in partial[:10])
    return None, f"'{ref}' matches several pages: {names}"


def tool_list_docs(pages, args):
    lines = [f"{i}. {p['title']}" for i, p in enumerate(pages, 1)]
    return f"{len(pages)} pages\n" + "\n".join(lines)


def tool_search_docs(pages, args):
    query = str(args.get("query", "")).strip().lower()
    if not query:
        return "Error: query is required."
    limit = int(args.get("limit", 5) or 5)
    terms = [t for t in re.split(r"\s+", query) if t]
    scored = []
    for i, p in enumerate(pages, 1):
        body_l = p["body"].lower()
        title_l = p["title"].lower()
        score = 0
        for t in terms:
            score += body_l.count(t)
            if t in title_l:
                score += 20
        if score > 0 and all(t in body_l or t in title_l for t in terms):
            score += 50  # prefer pages that contain every term
        if score > 0:
            scored.append((score, i, p))
    if not scored:
        return f"No matches for '{args.get('query')}'."
    scored.sort(key=lambda x: (-x[0], x[1]))
    out = []
    for score, i, p in scored[:limit]:
        body_l = p["body"].lower()
        pos = min((body_l.find(t) for t in terms if t in body_l), default=0)
        start = max(0, pos - SNIPPET_CHARS // 3)
        snippet = " ".join(p["body"][start:start + SNIPPET_CHARS].split())
        out.append(f"[{i}] {p['title']}\n    ...{snippet}...")
    return "\n\n".join(out)


def tool_read_doc(pages, args):
    ref = args.get("page", args.get("title"))
    if ref is None:
        return "Error: page (title or index) is required."
    page, err = find_page(pages, ref)
    if err:
        return err
    offset = int(args.get("offset", 0) or 0)
    max_chars = int(args.get("max_chars", MAX_READ_CHARS) or MAX_READ_CHARS)
    body = page["body"]
    chunk = body[offset:offset + max_chars]
    footer = ""
    if offset + max_chars < len(body):
        footer = f"\n\n[truncated: call again with offset={offset + max_chars} to continue; total {len(body)} chars]"
    return f"{chunk}{footer}"


TOOLS = {
    "list_docs": {
        "description": "List all Hermes Agent doc page titles with their index numbers.",
        "inputSchema": {"type": "object", "properties": {}},
        "handler": tool_list_docs,
    },
    "search_docs": {
        "description": "Keyword search over the Hermes Agent docs. Returns the best-matching pages with a snippet.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {"type": "string", "description": "Words to search for"},
                "limit": {"type": "integer", "description": "Max results (default 5)"},
            },
            "required": ["query"],
        },
        "handler": tool_search_docs,
    },
    "read_doc": {
        "description": "Read one doc page by title (or index from list_docs). Long pages are returned in chunks.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "page": {"type": ["string", "integer"], "description": "Page title or index"},
                "offset": {"type": "integer", "description": "Character offset to start from (default 0)"},
                "max_chars": {"type": "integer", "description": "Chunk size (default 8000)"},
            },
            "required": ["page"],
        },
        "handler": tool_read_doc,
    },
}


def respond(msg_id, result=None, error=None):
    msg = {"jsonrpc": "2.0", "id": msg_id}
    if error is not None:
        msg["error"] = error
    else:
        msg["result"] = result
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def handle(msg, pages):
    method = msg.get("method")
    msg_id = msg.get("id")
    params = msg.get("params") or {}

    if msg_id is None:  # notification, no reply
        return

    if method == "initialize":
        respond(msg_id, {
            "protocolVersion": PROTOCOL_VERSION,
            "capabilities": {"tools": {}},
            "serverInfo": SERVER_INFO,
        })
    elif method == "ping":
        respond(msg_id, {})
    elif method == "tools/list":
        respond(msg_id, {"tools": [
            {"name": n, "description": t["description"], "inputSchema": t["inputSchema"]}
            for n, t in TOOLS.items()
        ]})
    elif method == "tools/call":
        name = params.get("name")
        args = params.get("arguments") or {}
        tool = TOOLS.get(name)
        if tool is None:
            respond(msg_id, error={"code": -32602, "message": f"Unknown tool: {name}"})
            return
        try:
            text = tool["handler"](pages, args)
            respond(msg_id, {"content": [{"type": "text", "text": text}]})
        except Exception as e:  # report tool errors to the client, keep serving
            log(f"tool {name} failed: {e!r}")
            respond(msg_id, {"content": [{"type": "text", "text": f"Error: {e}"}], "isError": True})
    else:
        respond(msg_id, error={"code": -32601, "message": f"Method not found: {method}"})


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.environ.get("HERMES_DOCS_FILE") or os.path.join(here, "llms-full.txt")
    if not os.path.isfile(path):
        log(f"docs file not found: {path}. Set HERMES_DOCS_FILE.")
        sys.exit(1)
    pages = load_pages(path)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            log("skipping malformed JSON line")
            continue
        handle(msg, pages)


if __name__ == "__main__":
    main()
