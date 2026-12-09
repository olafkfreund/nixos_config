"""Set enabled = false on named [mcp_servers.<name>] tables of a Codex config.toml (#3547).

Usage: python3 -I codex-mcp-disable.py <config.toml> <name>...
Absent names are skipped. A file that does not parse, or that the edit would change in any other
way, is never written (exit 1).
"""

import os
import re
import sys
import tempfile
import tomllib

HEADER = re.compile(r"\s*\[([^\[\]]+)\]\s*(#.*)?$")
PART = re.compile(r"\s*(\"[^\"]*\"|'[^']*'|[^.\s]+)\s*(?:\.|$)")
KEY = re.compile(r"^(\s*enabled\s*=\s*)(true|false)\b")


def table_of(line):
    """The decoded dotted key of a `[table]` header line, or None."""
    m = HEADER.match(line)
    if not m:
        return None
    parts = PART.findall(m.group(1))
    return ".".join(p[1:-1] if p[0] in "\"'" else p for p in parts)


def scan(text):
    """Yield (line, table, is_header); a line inside a multi-line string never starts a table."""
    table, quote = None, None
    for line in text.split("\n"):
        head = quote is None and table_of(line) is not None
        if head:
            table = table_of(line)
        yield line, table, head
        for q in ('"""', "'''"):
            if quote in (None, q) and line.count(q) % 2:
                quote = None if quote == q else q


def disable(text, names):
    """Set the value of an `enabled =` line inside each named table, or add one after its header."""
    has_key = {
        t for line, t, head in scan(text) if not head and t in names and KEY.match(line)
    }
    out = []
    for line, t, head in scan(text):
        if head:
            out.append(line)
            if t in names and t not in has_key:
                out.append("enabled = false")
        elif t in names and KEY.match(line):
            out.append(KEY.sub(r"\1false", line))
        else:
            out.append(line)
    return "\n".join(out)


def main(path, names):
    with open(path, "rb") as f:
        old = f.read().decode()
    try:
        servers = tomllib.loads(old).get("mcp_servers", {})
    except tomllib.TOMLDecodeError as e:
        print(
            f"codex-mcp-disable: {path} does not parse, left untouched: {e}",
            file=sys.stderr,
        )
        return 1
    todo = [
        n
        for n in names
        if n in servers and servers[n].get("enabled", True) is not False
    ]
    if not todo:
        return 0
    new = disable(old, {f"mcp_servers.{n}" for n in todo})
    # Exactly the named `enabled` values may change; anything else means the edit misread the file.
    want = tomllib.loads(old)
    for n in todo:
        want["mcp_servers"][n]["enabled"] = False
    try:
        safe = tomllib.loads(new) == want
    except tomllib.TOMLDecodeError:
        safe = False
    if not safe:
        print(
            f"codex-mcp-disable: could not edit {path} safely, left untouched",
            file=sys.stderr,
        )
        return 1
    fd, tmp = tempfile.mkstemp(
        dir=os.path.dirname(os.path.abspath(path)), prefix=".config.toml."
    )
    with os.fdopen(fd, "w") as f:
        f.write(new)
    os.chmod(tmp, os.stat(path).st_mode & 0o777)
    os.replace(tmp, path)
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2:]))
