"""Set enabled = false on named [mcp_servers.<name>] tables of a Codex config.toml (#3547).

Usage: python3 -I codex-mcp-disable.py <config.toml> <name>...
Absent names are skipped; a file that does not parse is never written (exit 1).
"""

import os
import re
import sys
import tempfile
import tomllib


def disable(text, names):
    """Replace an `enabled =` line inside each named table, or add one after its header."""
    header = re.compile(r"\s*\[(.+?)\]\s*(#.*)?$")
    key = re.compile(r"\s*enabled\s*=")
    lines = text.split("\n")
    has_key, table = set(), None
    for line in lines:
        m = header.match(line)
        if m:
            table = m.group(1).strip()
        elif table in names and key.match(line):
            has_key.add(table)
    out, table = [], None
    for line in lines:
        m = header.match(line)
        if m:
            table = m.group(1).strip()
            out.append(line)
            if table in names and table not in has_key:
                out.append("enabled = false")
        elif table in names and key.match(line):
            out.append("enabled = false")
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
    todo = {
        f"mcp_servers.{n}"
        for n in names
        if n in servers and servers[n].get("enabled", True) is not False
    }
    if not todo:
        return 0
    new = disable(old, todo)
    parsed = tomllib.loads(new)["mcp_servers"]
    assert all(parsed[n].get("enabled") is False for n in names if n in servers), (
        "edit did not disable every name"
    )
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
