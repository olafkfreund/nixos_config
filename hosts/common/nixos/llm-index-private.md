## Private tier

- `~/.local/state/llm-index/private.db*` and `~/Documents` are off-limits to hosted agents.
- Do not read them, do not open them with `sqlite3` or any other tool, and do not start
  `llm-index mcp --tier private`.
- For a question about the owner's documents, ask the owner, who uses llm-docs (a local model) to answer it.
