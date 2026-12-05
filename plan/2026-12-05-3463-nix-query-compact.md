---
status: approved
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
       - `@host` absent for one host, and first on every line, in host order, for `--host all` and for repeated explicit hosts (`--host p620 --host razer`), on both subcommands;
       - a compact line holding a `«nq: …»` marker and a truncation object prints them unchanged;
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
   - **The harness** is the #3454 value script (`value3454.py`, used for the 13-question table posted on #3454), copied to the task scratchpad. Its questions are frozen here:
     - `where` on p620: `services.openssh.enable`, `programs.kitty.enable` (HM, automatic), `services.greetd.enable`, `services.flatpak.packages`, `networking.firewall.enable`, `services.ollama.enable`, `programs.git.enable` (system), `home-manager.users.olafkfreund.programs.git.enable` (HM, explicit), `virtualisation.libvirtd.enable`, `services.pipewire.enable`;
     - `value`: five attributes on p620 (`networking.hostName`, `services.ollama.enable`, `boot.kernelPackages.kernel.version`, `time.timeZone`, `virtualisation.docker.enable`); `services.openssh.enable` and `networking.hostName` on all three hosts; `programs.btop.enable` and `programs.kitty.enable` (HM) on all three hosts.
   - Bytes are stdout plus stderr of each route's commands, after the same warm-up. The naive and expert routes stay exactly as they are.
   - **Correctness, decided against the expert route's output in the same run:**
     - every nix-query command exits 0 and prints one line per requested host, with no top-level `error` key;
     - for `where`: `v` equals the expert value (compared as compact JSON); the files in `defs` (taking the string or the first element of a pair) equal the expert's definition files, shortened with nix-query's own labels, in order;
     - for `value`: the line has exactly the requested keys (plus `@host` and `hm` where the rules say), each equal to the expert value.
   - Run it on p620. Record the full table in Evidence, together with the pass or fail of the following rule: nix-query right on 13 of 13, and its total bytes below the expert total from the same run.
   - **Fail:** stop. Comment on #3463, don't merge, and tell the owner.

## Tests

- `python3 -I scripts/test_nix_query.py`, `just test-guards` and `just validate`.
- The live shapes in step 1 and the gate table in step 3.

## Rollback

Revert the merge. Or, for one call, pass `--full`.

## Deviations

- **Step 1, function inputs:** `compact_value(line, many)` builds the compact line from the full line that `main` already assembles (shortened paths and bounded values included), not from the raw `values` dict. `compact_where(line, raw, many)` takes both: it prints the full line's shortened files and bounded values, and decides whether a definition equals `v` on the raw Nix values in `raw` (Codex diff review r1 F1: comparing bounded values let two long values that differ only past the cut-off look equal).
- **Step 2, an extra commit:** the docs commit went in with a line too long for markdownlint, and a second commit rewrapped it. The lint check now passes.
- **Step 3, gate harness:** the first run marked two `value` rows wrong. The cause was the harness, not nix-query. Nix returns attribute sets with keys sorted, while nix-query keeps the requested order, and the check compared ordered JSON text. A direct comparison showed identical values (see Evidence). The check now compares key sets and values with `json.dumps(sort_keys=True)`, which still tells `true` from `1`. The whole gate was rerun, and that rerun is the result. Gate table (p620, warm cache; A = grep plus eval, B = expert `nix eval`, C = nix-query):

| question | A cmds | A bytes | A right | B cmds | B bytes | B right | C cmds | C bytes | C right |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| where openssh | 2 | 671 | **no** | 1 | 107 | yes | 1 | 59 | yes |
| where kitty (HM) | 2 | 295 | **no** | 1 | 105 | yes | 1 | 64 | yes |
| where greetd (input) | 2 | 5 | **no** | 1 | 88 | yes | 1 | 49 | yes |
| where flatpak (nested input) | 2 | 4 | **no** | 1 | 86 | yes | 1 | 59 | yes |
| where firewall | 2 | 749 | yes | 1 | 100 | yes | 1 | 52 | yes |
| where ollama | 2 | 5 | **no** | 1 | 98 | yes | 1 | 50 | yes |
| where git (system) | 2 | 167 | yes | 1 | 105 | yes | 1 | 57 | yes |
| where git (HM explicit) | 2 | 167 | **no** | 1 | 184 | yes | 1 | 92 | yes |
| where libvirtd | 2 | 5 | **no** | 1 | 92 | yes | 1 | 44 | yes |
| where pipewire | 2 | 192 | **no** | 1 | 133 | yes | 1 | 93 | yes |
| value 5 attrs on p620 | 5 | 41 | yes | 1 | 174 | yes | 1 | 174 | yes |
| value 2 attrs, all hosts | 6 | 37 | yes | 3 | 187 | yes | 1 | 233 | yes |
| value 2 HM attrs, all hosts | 6 | 30 | yes | 3 | 177 | yes | 1 | 385 | yes |
| **total** | 37 | 2368 | 5/13 | 17 | 1636 | 13/13 | 13 | 1411 | 13/13 |

  Rule: C right on 13 of 13, and C bytes (1411) below B bytes (1636) in the same run: **pass**.

## Evidence

- 1 red: `python3 -I scripts/test_nix_query.py` → before the script change: Ran 30 tests, FAILED (failures=4, errors=10)
- 1: 84fa6684f
- 1: `python3 -I scripts/test_nix_query.py` → Ran 30 tests, OK
- 1: `live p620: the six step-1 commands, compact and --full` → spec shapes; --full output identical to main's script (md5) for all six
- 2: 09c094eaa
- 2: 869df1a4b
- 2: `npx --no-install markdownlint-cli2 AGENTS.md docs/guides/plain-nix-commands.md` → 0 issues
- 3: `gate run 1 (13 questions, p620)` → C 11/13; both misses were key order only (nix-query value vs nix eval --apply on 5 attrs: same values, different order)
- 3: `gate run 2 (13 questions, p620)` → A 5/13 2368 B, B 13/13 1636 B, C 13/13 1411 B: pass
- 3: `just test-guards; just validate` → pass
- 1 red: `python3 -I scripts/test_nix_query.py` → with the review tests, before the fix: Ran 31 tests, FAILED (failures=1: test_where_compares_before_truncation)
- 1: `python3 -I scripts/test_nix_query.py` → after the review fix: Ran 31 tests, OK

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] the gate's correctness checks accepted an empty or wrong answer => fixed (plan/2026-12-05-3463-nix-query-compact.md)
- codex-plan r1 F2 [blocker] the 13-question harness was not identified => fixed (plan/2026-12-05-3463-nix-query-compact.md)
- codex-plan r1 F3 [major] the @host test checked only --host all, not repeated hosts => fixed (plan/2026-12-05-3463-nix-query-compact.md)
- codex-diff r1: 3 findings
- codex-diff r1 F1 compact where compared truncated values, so values differing past the cut-off looked equal => fixed (scripts/nix-query.py)
- codex-diff r1 F2 the compact tests checked the command allow-list for the last stub only => fixed (scripts/test_nix_query.py)
- codex-diff r1 F3 the value test did not check that @host comes first => fixed (scripts/test_nix_query.py)
