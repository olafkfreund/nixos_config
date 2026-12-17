#!/usr/bin/env python3
"""The four rule files state the same artifact-workflow rule (#3767)."""

import sys

RULE = (
    "Routine work: one single-file plan and one approval. "
    "Heavy work (a heavy tier): intent, spec and plan, each approved."
)
FILES = [
    "modules/programs/claude-code-managed-claude.md",
    "home/development/claude-code-skills/artifact-workflow/SKILL.md",
    "docs/ai/working-with-agents.md",
    "AGENTS.md",
]
# Wording of the old rule, under which every task needed an intent first.
STALE = [
    "1. New task: write `intent/`",
    "goes through three files",
    "Three committed files per task",
    "The PR description links all three",
]

failed = False
for path in FILES:
    text = " ".join(open(path).read().split())
    if RULE not in text:
        print(f"FAIL {path}: rule sentence missing")
        failed = True
    for stale in STALE:
        if stale in text:
            print(f"FAIL {path}: stale wording: {stale}")
            failed = True
if failed:
    sys.exit(1)
print(f"ok: rule text agrees in {len(FILES)} files")
