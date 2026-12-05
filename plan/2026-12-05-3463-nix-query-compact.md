---
status: draft
issue: 3463
spec: spec/2026-12-05-3463-nix-query-compact.md
tiers:
  1: "standard — new output logic in one script (compact shapes, reserved names), with regression tests for both modes; red check: the compact tests fail before the change"
  2: "light — docs examples and one AGENTS.md word, checked by markdownlint"
  3: "light — measurement only, no repo files except this plan's Evidence"
reviewers:
  - codex (plan)  # step 1 is standard, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-05-3463-nix-query-compact.md
  - scripts/nix-query.py
  - scripts/test_nix_query.py
  - AGENTS.md
  - docs/guides/plain-nix-commands.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: compact output for nix-query

The manager does all three steps in order, in one session. They are small and sequential, so nothing is handed off and `coders:` is empty.

## Approved decisions (from the spec)

- **Only printing changes** in `scripts/nix-query.py`. These stay the same:
  - the Nix expressions;
  - the three allowed command shapes;
  - the Home Manager rules;
  - path shortening, `bounded()` truncation and the `«nq: …»` markers.
- **Compact is the default.** `--full` on both subcommands prints exactly today's output.
- **Compact `where`:** `{"v": <value>, "defs": [...]}` per host.
  - A definition whose value equals `v` (compared as compact JSON) is just its file string. Otherwise it is `[file, value]`.
  - `"hm": 1` is added only for a Home Manager answer.
  - No declarations.
- **Compact `value`:** `{"<attr>": <value>, ...}` per host. `"hm": [<attrs from Home Manager>]` is added only when non-empty.
- **`@host`:** the first key, only when the run covers more than one host (after `all` is expanded).
- **Reserved names:** in compact mode, a one-segment attribute named `hm` or `error` exits 2 before Nix runs.
- **Never compacted:**
  - **Error lines** keep `{"host", "attr", "error"}`.
  - **A `value` line with failures** keeps its successful values, with each failing attribute as `{"error": ...}`, plus the top-level `attr` and `error`.
  - **Truncation objects and markers** are kept as they are.
- **Docs:** the guide shows the compact shapes and `--full`; AGENTS.md gets `[--full]`.
- **Gate:** the #3454 13-question script, parsing the compact shape. nix-query must be right on 13 of 13, with total bytes below the expert route's total in the same run. Otherwise it is not merged, and the result goes on #3463.

## Steps

1. **Compact output.**
   - **`scripts/nix-query.py`:**
     - add `--full` to both subparsers;
     - in compact mode, reject the reserved one-segment names with `ap.error` (exit 2);
     - add two small functions, `compact_where(r, host, many)` and `compact_value(values, host, many)`, that build the compact lines from the same `r` and `values` dicts the full mode uses;
     - `main` calls them unless `--full` is given;
     - error lines go through the existing code paths unchanged.
   - **`scripts/test_nix_query.py`:**
     - existing `PythonSide` cases pass `--full`, so their assertions stay unchanged;
     - new compact cases:
       - `where` with a definition equal to `v` (just the file) and one differing (a pair);
       - `hm: 1` present and absent;
       - `@host` present only for `--host all`;
       - `value` `hm` list present and absent;
       - an unknown host and a partly failing `value` keep the full error envelope;
       - a truncated value keeps the truncation object;
       - `hm` and `error` as one-segment attributes exit 2 with no `run` call, while `--full` still accepts them.
     - the allow-list `tearDown` check still runs on every case.
   - **Checks:**
     - `python3 -I scripts/test_nix_query.py` passes. Red: the new compact cases fail before the script change.
     - Live on p620: `where services.greetd.enable`, `where home-manager.users.olafkfreund.programs.git.enable`, `where networking.hostName`, `value networking.hostName services.ollama.enable`, `value services.openssh.enable networking.hostName --host all` and `value programs.btop.enable` give the spec's shapes. The same commands with `--full` match today's output.
   - **Traps:**
     - Pre-commit formats Python. On a rejected commit, re-add and commit again; never amend another commit.
     - Run Python with `-I`; the test must not leave `scripts/__pycache__`.
2. **Docs.**
   - `docs/guides/plain-nix-commands.md`: the examples show compact output, plus a line on `--full`, which adds declarations, host, attribute and flags.
   - AGENTS.md: the nix-query line becomes `` `python3 -I scripts/nix-query.py where|value ATTR [--host H|all] [--full]` ``.
   - Check: `npx --no-install markdownlint-cli2 AGENTS.md docs/guides/plain-nix-commands.md` → 0 issues.
3. **Gate.**
   - Copy the #3454 measurement script. Change only the nix-query side's correctness parsing:
     - for `where`, every expected repository file appears in `defs`, and every input file is labelled with `:`;
     - for `value`, no `error` key.
   - Keep the 13 questions, the warm-up, and the naive and expert routes exactly as they were.
   - Run it on p620. Record the full table in Evidence, together with the pass or fail of the following rule: nix-query right on 13 of 13, and its total bytes below the expert total from the same run.
   - **Fail:** stop. Comment on #3463, don't merge, and tell the owner.

## Tests

- `python3 -I scripts/test_nix_query.py`, `just test-guards` and `just validate`.
- The live shapes in step 1 and the gate table in step 3.

## Rollback

Revert the merge. Or, for one call, pass `--full`.

## Deviations

None yet.

## Evidence

## Review triage
