#!/usr/bin/env python3
"""Every disruptive Justfile recipe runs under exactly one host lease (#3767).

A recipe either re-executes itself under scripts/deploy-hold.sh on its first
body line (multi-command recipes; nested `just` calls then re-enter the hold),
or puts deploy-hold.sh in front of each line that does the disruptive work.
Never both: a recipe that holds the lease and then calls deploy-hold again for
the same host would refuse itself.
"""

import re
import sys

DISRUPTIVE = {
    "deploy",
    "update",
    "update-commit-deploy",
    "razer",
    "p620",
    "p510",
    "p510-clear-sessions",
    "cleanup",
    "boot-space-clean",
    "fix-agenix-remote",
    "deploy-local-build",
    "deploy-via-p620",
}
# Recipes that start host units which take the lease themselves (#3812): an outer hold would make them skip.
SELF_LEASED = {"gc"}
CALLS_GC_NOW = re.compile(r"(^|;\s*|then\s+|ssh\s+\S+\s+)nix-gc-now\s*\|\|\s*rc=\$\?")
# Recipes that only call other recipes, each of which takes its own lease.
DELEGATING = {"quick-deploy"}
VERB = re.compile(
    r"nixos-rebuild[^|;&]*\b(switch|boot|test)\b|nh os (switch|boot)|nix-collect-garbage"
    r"|nix store optimise|check-boot-space\.sh .*--clean|update-commit-deploy\.sh(?!.*--no-deploy)"
)
REEXEC = re.compile(
    r'^\[ "\$\{DEPLOY_HOLD_RECIPE:-\}" = "([^"@]+)@([^"]+)" \] \|\| exec env '
    r'DEPLOY_HOLD_LABEL=(\S+) DEPLOY_HOLD_RECIPE="\1@\2" \./scripts/deploy-hold\.sh (\S+) -- just (\S+)'
)
# Lines a re-exec may follow: the shebang and shell options.
PREAMBLE = re.compile(r"^(#!|set -)")


def recipes(text):
    out, name = {}, None
    for line in text.splitlines():
        if m := re.match(r"^([a-z0-9_-]+)(\s[^:]*)?:(?!=)", line):
            name = m[1]
            out[name] = []
        elif name and line.startswith("    "):
            out[name].append(line[4:])
        elif line.strip() and not line.startswith(" "):
            name = None
    return out


def main():
    body = recipes(open("Justfile").read())
    errors = []
    for name in sorted(DISRUPTIVE):
        lines = [
            line
            for line in body.get(name, [])
            if line.strip() and not line.lstrip().startswith("#")
        ]
        if not lines:
            errors.append(f"{name}: recipe not found")
            continue
        reexec = [m for line in lines if (m := REEXEC.match(line))]
        direct = [
            line
            for line in lines
            if "deploy-hold.sh" in line and not REEXEC.match(line)
        ]
        if reexec:
            mark, host, label, target, again = reexec[0].groups()
            if not mark == label == again == name or host != target.strip('"'):
                errors.append(
                    f"{name}: re-exec names {mark}@{host}/{label}/{target}/{again}"
                )
            first = next(line for line in lines if not PREAMBLE.match(line.strip()))
            if not REEXEC.match(first.strip()):
                errors.append(
                    f"{name}: a line runs before the lease: {first.strip()[:80]}"
                )
            if direct:
                errors.append(
                    f"{name}: re-executes under the lease and calls deploy-hold again"
                )
            continue
        for line in lines:
            if VERB.search(line) and "deploy-hold.sh" not in line:
                errors.append(
                    f"{name}: disruptive line outside the lease: {line.strip()[:80]}"
                )
        if not direct:
            errors.append(f"{name}: takes no lease")
        # Posts and the holder file name the recipe, not the command (#3768).
        for line in direct:
            if f"DEPLOY_HOLD_LABEL={name} ./scripts/deploy-hold.sh" not in line:
                errors.append(f"{name}: direct lease without its recipe label")
    for name in sorted(SELF_LEASED):
        lines = [
            line
            for line in body.get(name, [])
            if line.strip() and not line.lstrip().startswith("#")
        ]
        if not lines:
            errors.append(f"{name}: recipe not found")
        # A call whose exit code is kept, not a mention (#3812 review).
        elif not any(CALLS_GC_NOW.search(line) for line in lines):
            errors.append(f"{name}: does not run nix-gc-now")
        for line in lines:
            if "deploy-hold.sh" in line or "nix-collect-garbage" in line:
                errors.append(
                    f"{name}: self-leased, so no deploy-hold.sh or nix-collect-garbage"
                )
    for name in sorted(DELEGATING):
        for line in body.get(name, []):
            if "deploy-hold.sh" in line or (VERB.search(line) and "just " not in line):
                errors.append(
                    f"{name}: must only call recipes that take their own lease"
                )
            for called in re.findall(r"\bjust (\S+)", line):
                if (
                    called != "{{"
                    and called.strip("{}; ") not in ("HOST",)
                    and called not in DISRUPTIVE | SELF_LEASED
                ):
                    errors.append(
                        f"{name}: calls {called}, which is not a leased recipe"
                    )
    for e in errors:
        print("FAIL", e)
    if errors:
        sys.exit(1)
    print(f"ok: {len(DISRUPTIVE)} disruptive recipes each take one lease")


main()
