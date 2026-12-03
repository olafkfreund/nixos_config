---
status: draft
issue: 3376
spec: spec/2026-12-03-3376-agent-usage-review.md
coders:
  1: "claude — new stdlib parsing logic with fixture tests; the manager's own worker"
  2: "claude — a NixOS module and a host flag, following guarded-upgrade.nix"
  3: "claude — documentation and one AGENTS.md exception line"
  4: "claude — the manager; verification and records only"
tiers:
  1: "standard — new local logic (about 250 lines) with a canary and fixture tests"
  2: "standard — a new user unit and package with a build check, p620 only"
  3: "light — documentation in two files, checked by markdownlint"
  4: "standard — manager verification: builds, manual run, records"
reviewers:
  - "codex (plan) — default plan reviewer"
  - "codex (diff) — Claude implements, so Codex is the other provider"
files:
  - plan/2026-12-03-3376-agent-usage-review.md
  - scripts/agent-usage.py
  - scripts/test_agent_usage.py
  - modules/programs/agent-usage.nix
  - hosts/p620/configuration.nix
  - AGENTS.md
  - docs/tooling/token-budget.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: weekly agent usage review

Self-contained summary of the approved spec.

- **What:** `scripts/agent-usage.py`, stdlib only, run as `python3 -I`,
  reads Claude Code transcripts (`~/.claude/projects/*/*.jsonl`, files
  modified in the window) and agent-mcp runs
  (`~/.local/state/agent-mcp/runs/*/meta.json`, by `created_at`), window
  `--days` (default 7). No model is called.
- **Privacy:** every signal is keyed only by tool name, Bash family (`key()`
  from `scripts/measure-bash-output.py`), hook class, backend, kind, state or
  session id. Arguments, paths and result text are never kept in output or
  printed. Paths are compared in memory only.
- **Signals:**
  1. output tokens by tool and Bash family (`size()` / 4) and share of total;
  2. errors: tool results with `is_error`. A hook denial starts with
     `PreToolUse:<Tool> hook error`; its class comes from a fixed table of
     phrases our hooks print (bus guard `disrupt a host`, p510 guard, worktree
     guard, graphify guard, read gate), else `other hook`. Also
     `Permission` denials and `Exit code N`, by tool and family;
  3. retries: an error followed, in the same session, by the next call with
     the same tool (and, for Bash, the same family);
  4. re-reads: a session reading one file three or more times (Read, or Bash
     `cat`/`sed`/`head`/`tail` naming that path), counted per tool;
  5. delegated runs by backend and kind: runs, failed, timed out, cancelled,
     minutes in failed or timed-out runs, tokens where `meta.json` has them;
  plus the top five sessions by `message.usage` tokens, by session id.
- **Output:** `~/.local/state/agent-usage/<date>.json` (numbers) and
  `report-<date>.md` (top five per signal, change against the previous
  snapshot). **Flagged:** in the top five of the same signal in the previous
  snapshot too, and at least 10% of that signal's total or at least 10
  events. Directory 0700, files 0600. `--stdout` prints the report and writes
  nothing.
- **Notice:** one line, `agent-usage: report-<date>.md, <n> flagged`, posted
  with `post()` from `agent_bus_mcp` (on `PYTHONPATH`, as
  `modules/nix/guarded-upgrade.nix:76` does), `AGENT_BUS_NAME=agent-usage`.
  Skipped with `--stdout` or `--no-post`; a failed post is logged and the run
  still succeeds.
- **Module:** `features.agent-usage.enable` installs an `agent-usage`
  command and a user service; `features.agent-usage.timer` (default false)
  adds a weekly timer (`OnCalendar = "Mon 08:00"`, `Persistent = true`).
  p620 sets `enable = true`, `timer = false` (two weeks by hand first).
- **Docs:** a section in `docs/tooling/token-budget.md`; the `DynamicUser`
  exception for the user unit in `AGENTS.md` rule 2.
- **Rejected:** a GitHub issue (public repo), an LLM summary, Codex/agy log
  parsing now, a new bus CLI, a system service with `DynamicUser`.

## Steps

1. `scripts/agent-usage.py` and `scripts/test_agent_usage.py`:
   - Load `key`, `size`, `stamp` from `measure-bash-output.py` in the same
     directory with `importlib.util.spec_from_file_location` (the file name
     has a hyphen); do not change that script.
   - Arguments: `--days` (7), `--glob`, `--runs` (the agent-mcp runs dir),
     `--state` (`~/.local/state/agent-usage`), `--stdout`, `--no-post`.
   - Unknown or malformed entries are skipped; a window with files but no
     tool calls says so in the report.
   - Tests, stdlib `unittest`, on fixture transcripts and `meta.json` files
     written to a temp dir: (a) canary: a unique string placed in a Bash
     command, a Read path and a tool result appears in neither the report
     nor the JSON; (b) a hook denial, a permission denial and `Exit code 2`
     are counted under the right keys; (c) one retry and one re-read
     (three reads) are counted; (d) flags: an item in the top five of two
     snapshots and over the threshold is flagged, a new item is not;
     (e) agent-mcp state and minutes counts; (f) `--stdout` writes no files.
   → verify: `python3 -I scripts/test_agent_usage.py` exits 0.
   Traps: no output may contain arguments, paths or result text; stdlib only;
   no line in the plan or a commit body may start with `#<number>`.
2. `modules/programs/agent-usage.nix` and `hosts/p620/configuration.nix`:
   - In the module, a `stdenvNoCC` package installs both scripts into
     `$out/share/agent-usage/` and a `bin/agent-usage` wrapper running
     `python3 -I`; its `checkPhase` runs `test_agent_usage.py`, so CI's p620
     build runs the tests.
   - Options `features.agent-usage.enable` (`mkEnableOption`) and
     `features.agent-usage.timer` (`mkOption`, bool, default false).
   - `environment.systemPackages` gets the package; `systemd.user.services.agent-usage`
     (`Type = oneshot`) runs it with the bus environment copied from
     `guarded-upgrade.nix:71-80` (`PYTHONPATH`, `MATRIX_*` paths,
     `AGENT_BUS_NAME = "agent-usage"`) and a python with `mcp` and `httpx`;
     `NoNewPrivileges = true`; no `DynamicUser` or `ProtectHome`, as it reads
     `~/.claude`. `systemd.user.timers.agent-usage` only when `timer`.
   - p620: add `../../modules/programs/agent-usage.nix` to the imports
     (beside `agent-voice.nix`, line 49) and `features.agent-usage.enable = true;`.
   → verify: `just check-syntax`; `nix build .#nixosConfigurations.p620.config.system.build.toplevel`
   evaluates and builds; `nix eval` of `systemd.user.timers.agent-usage`
   on p620 is absent (timer off).
   Traps: explicit imports only; no `mkIf cond true`; secrets only as paths.
3. `docs/tooling/token-budget.md` and `AGENTS.md`:
   - New section `## Weekly usage review` after `## Measurement`: running
     `agent-usage --stdout`, the files it writes, how flags work, the rule
     for a fix (hook: a mistake a hook can detect; command: a repeated
     sequence; skill: a judgment call), that an intent for a finding records
     its baseline and target from the report, and that a fix is judged on its
     own signal together with retries and errors.
   - `AGENTS.md` rule 2: add the `agent-usage` user unit to the exceptions,
     linking the new section.
   → verify: `markdownlint-cli2` on both files reports 0 errors.
4. The manager verifies and records. This step edits only this plan's record
   sections.
   1. Rerun `python3 -I scripts/test_agent_usage.py`.
   2. `python3 -I scripts/agent-usage.py --stdout --days 30` on p620: `cat`
      and `sed` among the largest Bash families (as in issue 3361); the
      agent-mcp state counts match a direct count of `meta.json` files; the
      output holds no path under `/home` (grep).
   3. `just test-host p620`.
   4. Codex diff review through `second-opinion` (agent-mcp, `kind: review`,
      no `review_target`); record the `codex (plan)` and `codex (diff)`
      rounds in `## Review triage` and answer every finding.
   5. Record `## Evidence`, commit, generate the PR block with
      `python3 -I scripts/check_plan_evidence.py --pr-body plan/2026-12-03-3376-agent-usage-review.md`,
      check it locally with `--base origin/main --head HEAD --branch feat/3376-agent-usage-review --body-file <body>`
      (exit 0, prints `covered:`). Push and open the PR.

## Post-merge

1. Announce on the agent bus, deploy p620 (`just p620`). Then run
   `systemctl --user start agent-usage` once: both files appear with mode
   0600 and one bus line is posted.
2. After two weeks of manual runs, a one-line follow-up sets
   `features.agent-usage.timer = true` on p620.

## Tests

- Unit and canary tests: steps 1 and 4.1, and in the package `checkPhase`.
- Manual run: step 4.2. Build: step 4.3. CI on the PR:
  `check-configurations` for p620, razer and p510, `plan-evidence`,
  `test-guards`, lint.

## Rollback

Revert the merge commit and deploy p620; delete
`~/.local/state/agent-usage` if wanted. Nothing else reads it.

## Deviations

None yet.

## Evidence

## Review triage
