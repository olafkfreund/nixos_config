#!/usr/bin/env bash
# herdr-plus-sync (#3634): writes one herdr-plus project and one worktree layout per listed repo.
# Input: $HERDR_PLUS_PROJECTS, JSON {"projects": [{name, slug, dir, repo, tabs}]}; tabs is the central default.
# A repo's committed .herdr-plus/layout.toml replaces the tabs when it passes the layout rules.
# Only files that start with the marker line are overwritten or deleted.
set -euo pipefail

projects=${HERDR_PLUS_PROJECTS:-@projects@}
target=${HERDR_PLUS_CONFIG_DIR:-}
if [ -z "$target" ]; then
  target=$(herdr plugin config-dir cloudmanic.herdr-plus 2>/dev/null || true)
  [ -n "$target" ] || target=${XDG_CONFIG_HOME:-$HOME/.config}/herdr/plugins/config/cloudmanic.herdr-plus
fi

exec python3 -I - "$projects" "$target" <<'PY'
import json, os, re, sys, tempfile, tomllib

MARK = "# managed-by: herdr-plus-sync\n"
projects_file, target = sys.argv[1], sys.argv[2]

def warn(msg):
    print(f"herdr-plus-sync: {msg}", file=sys.stderr)

def check_tabs(doc):
    """The layout rules: only `tabs`, a non-empty list of valid tabs."""
    if set(doc) != {"tabs"} or not isinstance(doc["tabs"], list) or not doc["tabs"]:
        return "the only top-level key must be a non-empty tabs list"
    for t in doc["tabs"]:
        if not isinstance(t, dict) or set(t) - {"name", "command", "working_dir", "panes"}:
            return "tab keys are name, command, working_dir and panes"
        if not isinstance(t.get("name"), str) or not t["name"].strip():
            return "every tab needs a name"
        if ("command" in t) == ("panes" in t):
            return f"tab {t['name']!r} needs command or panes, not both or neither"
        panes = t.get("panes", [])
        if "panes" in t and (not isinstance(panes, list) or not 1 <= len(panes) <= 4):
            return f"tab {t['name']!r} needs 1 to 4 panes"
        for p in panes:
            if not isinstance(p, dict) or set(p) - {"command", "working_dir", "split", "ratio"}:
                return "pane keys are command, working_dir, split and ratio"
            if p.get("split", "down") not in ("down", "right"):
                return "split is down or right"
            r = p.get("ratio", 0.5)
            if isinstance(r, bool) or not isinstance(r, (int, float)) or not 0 < r < 1:
                return "ratio is between 0 and 1"
            for k in ("command", "working_dir"):
                if k in p and not isinstance(p[k], str):
                    return f"pane {k} is a string"
        for k in ("command", "working_dir"):
            if k in t and not isinstance(t[k], str):
                return f"tab {k} is a string"
    return None

def q(v):
    return json.dumps(v, ensure_ascii=False) if isinstance(v, str) else repr(v)

def render(head, tabs):
    out = [MARK] + [f"{k} = {q(v)}\n" for k, v in head]
    for t in tabs:
        out.append("\n[[tabs]]\n")
        out += [f"{k} = {q(t[k])}\n" for k in ("name", "command", "working_dir") if k in t]
        for p in t.get("panes", []):
            out.append("\n[[tabs.panes]]\n")
            out += [f"{k} = {q(p[k])}\n" for k in ("command", "working_dir", "split", "ratio") if k in p]
    return "".join(out)

def owned(path):
    try:
        with open(path) as f:
            return f.readline() == MARK
    except FileNotFoundError:
        return None

def write(path, text):
    d = os.path.dirname(path)
    os.makedirs(d, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".sync-")
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.replace(tmp, path)

with open(projects_file) as f:
    projects = json.load(f)["projects"]

wanted = set()
for p in projects:
    slug = p["slug"]
    if not re.fullmatch(r"[a-z0-9-]+", slug):
        warn(f"bad slug {slug!r}, skipped")
        continue
    tabs = p["tabs"]
    override = os.path.join(os.path.expanduser(p["dir"]), ".herdr-plus", "layout.toml")
    if os.path.exists(override):
        try:
            with open(override, "rb") as f:
                doc = tomllib.load(f)
            why = check_tabs(doc)
        except (OSError, ValueError) as e:  # TOMLDecodeError and UnicodeDecodeError are ValueErrors
            why = str(e)
        if why:
            warn(f"{override}: {why}; using the default layout")
        else:
            tabs = doc["tabs"]
    # herdr names a worktree's repo after the local checkout directory, so the selector is the dir's basename.
    checkout = os.path.basename(os.path.normpath(os.path.expanduser(p["dir"])))
    files = {
        os.path.join(target, "projects", f"nix-{slug}.toml"):
            render([("name", p["name"]), ("working_dir", p["dir"])], tabs),
        os.path.join(target, "worktrees", f"nix-{slug}.toml"):
            render([("repo", checkout)], tabs),
    }
    wanted.update(files)
    foreign = [path for path in files if owned(path) is False]
    if foreign:
        warn(f"{', '.join(foreign)} not managed (no marker line); {p['name']} skipped")
        continue
    for path, text in files.items():
        write(path, text)

for sub in ("projects", "worktrees"):
    d = os.path.join(target, sub)
    if not os.path.isdir(d):
        continue
    for n in os.listdir(d):
        path = os.path.join(d, n)
        if n.endswith(".toml") and path not in wanted and owned(path):
            os.remove(path)
PY
