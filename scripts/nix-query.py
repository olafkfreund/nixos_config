#!/usr/bin/env python3
"""Read-only questions about this flake's hosts (#3454).

  nix-query where ATTR [--host H]...             which files declare ATTR, and the effective definitions that set it
  nix-query value ATTR [ATTR...] [--host H]...   what each ATTR finally resolves to

Run from anywhere: python3 -I scripts/nix-query.py ... Hosts: p620, razer, p510 or all
(default: this host). An option NixOS does not have is looked up in Home Manager
(--user, default olafkfreund); for a name both have, ask for
home-manager.users.<user>.<option>. Only `nix eval`, `nix flake metadata` and
`nix flake archive --dry-run` run, never with a lock file write or a build.
Idea taken from github.com/JEFF7712/nix-agent (MIT); no code copied.
"""

import argparse
import json
import re
import socket
import subprocess
import sys
from pathlib import Path

ROOT = str(Path(__file__).resolve().parent.parent)
HOSTS = ("p620", "razer", "p510")
SEGMENT = re.compile(r"[A-Za-z0-9_+-]+")
EVAL = [
    "nix",
    "eval",
    "--json",
    "--no-write-lock-file",
    "--option",
    "allow-import-from-derivation",
    "false",
]
MAX, HEAD = 2048, 512

# Shared Nix helpers. `san` makes any value JSON-safe and bounded in depth; whatever it
# cannot show (functions, derivations, options, past the depth limit) becomes a "«nq: …»" marker.
PRELUDE = r"""
  san = d: v: let t = builtins.typeOf v; in
    if t == "lambda" then "«nq: function»"
    else if t == "set" then (
      if (v.type or null) == "derivation" then "«nq: derivation ${v.name or "?"}»"
      else if (v._type or null) == "option" then "«nq: option»"
      else if d == 0 then "«nq: attrs, ${toString (builtins.length (builtins.attrNames v))} keys, depth limit»"
      else builtins.mapAttrs (_: san (d - 1)) v)
    else if t == "list" then (if d == 0 then "«nq: list, ${toString (builtins.length v)} items, depth limit»" else map (san (d - 1)) v)
    else if t == "path" then toString v
    else v;
  isOpt = v: builtins.isAttrs v && (v._type or null) == "option";
"""


def run(argv):
    p = subprocess.run(argv, capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


def nix_str(s):
    """A Nix string literal; inputs are validated, so `${` cannot occur."""
    return json.dumps(s)


def split_attr(attr, user):
    """-> (segments, user, force_hm). An explicit home-manager.users.<u>. prefix forces Home Manager."""
    segs = attr.split(".")
    if len(segs) >= 4 and segs[:2] == ["home-manager", "users"]:
        return segs[3:], segs[2], True
    return segs, user, False


def where_expr(segs, user, force):
    return f"""os: let
  {PRELUDE}
  p = builtins.fromJSON {nix_str(json.dumps(segs))};
  user = {nix_str(user)}; forceHm = {"true" if force else "false"};
  walk = s: ps: if ps == [] then {{ found = true; v = s; }}
    else let h = builtins.head ps; in
      if builtins.isAttrs s && !(isOpt s) && s ? ${{h}} then walk s.${{h}} (builtins.tail ps) else {{ found = false; }};
  users = os.home-manager.users.valueMeta.attrs or {{ }};
  sys = if forceHm then {{ found = false; }} else walk os p;
  hm = if users ? ${{user}} then walk users.${{user}}.configuration.options p else {{ found = false; }};
  show = isHm: o: {{
    hm = isHm; value = san 16 o.value;
    declarations = map toString o.declarations;
    definitions = map (d: {{ file = toString d.file; value = san 16 d.value; }}) o.definitionsWithLocations;
  }};
  notOpt = {{ error = "not an option but an attribute set; ask for a leaf option"; }};
in
  if !(users ? ${{user}}) then {{ error = "unknown Home Manager user " + user; }}
  else if sys.found && isOpt sys.v then show false sys.v
  else if sys.found then notOpt
  else if hm.found && isOpt hm.v then show true hm.v
  else if hm.found then notOpt
  else {{ error = "no such option in NixOS or Home Manager"; }}"""


def value_expr(items):
    req = [{"p": s, "user": u, "force": f} for s, u, f in items]
    return f"""cfg: let
  {PRELUDE}
  walk = s: ps: if ps == [] then {{ found = true; v = s; }}
    else let h = builtins.head ps; in
      if builtins.isAttrs s && s ? ${{h}} then walk s.${{h}} (builtins.tail ps) else {{ found = false; }};
  one = r: let
    sys = if r.force then {{ found = false; }} else walk cfg r.p;
    users = cfg.home-manager.users or {{ }};
    hm = if users ? ${{r.user}} then walk users.${{r.user}} r.p else {{ found = false; }};
    got = isHm: v: {{ hm = isHm; value = san 16 v; }};
  in
    if !(users ? ${{r.user}}) then {{ error = "unknown Home Manager user " + r.user; }}
    else if sys.found then got false sys.v
    else if hm.found then got true hm.v
    else {{ error = "no such attribute in NixOS or Home Manager"; }};
in map one (builtins.fromJSON {nix_str(json.dumps(req))})"""


def first_error(stderr):
    """Nix's real message: the last `error: <text>` line (a bare `error:` is followed by trace steps)."""
    lines = [re.sub(r"\x1b\[[0-9;]*m", "", ln).strip() for ln in stderr.splitlines()]
    msgs = [
        ln[len("error:") :].strip()
        for ln in lines
        if ln.startswith("error:") and ln[len("error:") :].strip()
    ]
    if msgs:
        return msgs[-1]
    return next((x for x in reversed(lines) if x), "nix failed")


def compact(v):
    return json.dumps(v, separators=(",", ":"), ensure_ascii=False)


def bounded(v):
    s = compact(v).encode()  # limits are in UTF-8 bytes, as emitted
    if len(s) <= MAX:
        return v
    return {
        "truncated": True,
        "type": type(v).__name__,
        "length": len(v) if hasattr(v, "__len__") else len(s),
        "head": s[:HEAD].decode("utf-8", "ignore"),
        "hint": "ask for a narrower attribute",
    }


def path_labels(repo, inputs):
    """store path -> label; a top-level input name wins, then the shortest nested name."""
    best = {}
    todo = [(n, i, 1) for n, i in inputs.items()]
    while todo:
        name, i, depth = todo.pop()
        path = i.get("path")
        if path:
            key = (depth > 1, len(name), name)
            if path not in best or key < best[path][0]:
                best[path] = (key, name)
        todo += [
            (f"{name}/{c}", ci, depth + 1) for c, ci in (i.get("inputs") or {}).items()
        ]
    return {repo: "", **{p: n for p, (_, n) in best.items() if p != repo}}


def short(f, labels):
    for path, label in labels.items():
        if f.startswith(path + "/"):
            rel = f[len(path) + 1 :]
            return f"{label}:{rel}" if label else rel
    return f


def nix_eval(host, kind, expr):
    return run(EVAL + [f"{ROOT}#nixosConfigurations.{host}.{kind}", "--apply", expr])


def labels_once(cache={}):
    if "l" not in cache:
        rc, out, _ = run(
            ["nix", "flake", "metadata", "--json", "--no-write-lock-file", ROOT]
        )
        repo = json.loads(out)["path"] if rc == 0 else ROOT
        rc, out, _ = run(
            [
                "nix",
                "flake",
                "archive",
                "--json",
                "--dry-run",
                "--no-write-lock-file",
                ROOT,
            ]
        )
        cache["l"] = path_labels(
            repo, json.loads(out).get("inputs", {}) if rc == 0 else {}
        )
    return cache["l"]


def emit(obj):
    print(compact(obj))


def compact_where(line, raw, many):
    """#3463: value, HM flag and effective definitions; a definition's value only where it differs.

    Equality is decided on the raw Nix values (raw), so truncation can't hide a difference.
    """
    v = line["value"]
    out = {"@host": line["host"]} if many else {}
    out["v"] = v
    if line["hm"]:
        out["hm"] = 1
    out["defs"] = [
        d["file"]
        if compact(rd["value"]) == compact(raw["value"])
        else [d["file"], d["value"]]
        for d, rd in zip(line["definitions"], raw["definitions"])
    ]
    return out


def compact_value(line, many):
    """#3463: attribute -> value, plus the attributes answered from Home Manager."""
    out = {"@host": line["host"]} if many else {}
    out.update((k, r["value"]) for k, r in line["values"].items())
    hm = [k for k, r in line["values"].items() if r["hm"]]
    if hm:
        out["hm"] = hm
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(
        prog="nix-query",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name, nargs in (("where", None), ("value", "+")):
        p = sub.add_parser(name)
        p.add_argument("attrs", nargs=nargs or 1, metavar="ATTR")
        p.add_argument("--host", action="append", default=[])
        p.add_argument("--user", default="olafkfreund")
        p.add_argument(
            "--full",
            action="store_true",
            help="declarations, host, attribute and flags",
        )
    a = ap.parse_args(argv)
    if not a.full and {"hm", "error"} & set(a.attrs):
        ap.error("hm and error are reserved in compact output; use --full")
    for attr in a.attrs + [a.user]:
        if not all(SEGMENT.fullmatch(s) for s in attr.split(".")):
            ap.error(
                f"bad attribute name {attr!r}: segments may use A-Z a-z 0-9 _ + - only"
            )
    hosts = [
        h
        for x in (a.host or [socket.gethostname()])
        for h in (HOSTS if x == "all" else (x,))
    ]
    failed, many = False, len(hosts) > 1
    for host in hosts:
        if host not in HOSTS:
            emit(
                {
                    "host": host,
                    "attr": " ".join(a.attrs),
                    "error": f"unknown host; use one of {', '.join(HOSTS)} or all",
                }
            )
            failed = True
            continue
        if a.cmd == "where":
            attr = a.attrs[0]
            rc, out, err = nix_eval(
                host, "options", where_expr(*split_attr(attr, a.user))
            )
            r = json.loads(out) if rc == 0 else {"error": first_error(err)}
            if "error" in r:
                emit({"host": host, "attr": attr, "error": r["error"]})
                failed = True
                continue
            lab = labels_once()
            line = {
                "host": host,
                "attr": attr,
                "hm": r["hm"],
                "value": bounded(r["value"]),
                "declarations": [short(f, lab) for f in r["declarations"]],
                "effective_only": True,
                "definitions": [
                    {"file": short(d["file"], lab), "value": bounded(d["value"])}
                    for d in r["definitions"]
                ],
            }
            emit(line if a.full else compact_where(line, r, many))
        else:
            rc, out, err = nix_eval(
                host, "config", value_expr([split_attr(x, a.user) for x in a.attrs])
            )
            if rc != 0:
                emit(
                    {"host": host, "attr": " ".join(a.attrs), "error": first_error(err)}
                )
                failed = True
                continue
            values, bad = {}, []
            for attr, r in zip(a.attrs, json.loads(out)):
                if "error" in r:
                    bad.append(attr)
                values[attr] = (
                    {**r, "value": bounded(r["value"])} if "value" in r else r
                )
            line = {"host": host, "values": values}
            if bad:
                failed = True
                line.update(
                    attr=" ".join(bad),
                    error=f"{len(bad)} of {len(a.attrs)} attributes failed",
                )
            emit(line if a.full or bad else compact_value(line, many))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
