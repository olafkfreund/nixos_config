---
status: approved
issue: 3376
spec: spec/2026-12-03-3376-agent-usage-review.md
coders:
  1: "claude — new stdlib parsing logic with fixture tests; the manager's own worker"
  2: "claude — a NixOS feature module writing the owner's Home Manager units, following modules/desktop/flux.nix"
  3: "claude — documentation and one AGENTS.md exception line"
  4: "claude — the manager; verification and records only"
tiers:
  1: "standard — new local logic (about 250 lines) with a canary and fixture tests"
  2: "standard — a new user unit and package with a checked build, the owner on p620 only"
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
  printed. Paths are compared in memory only. A Bash family label is
  emitted only when it is on an allowlist: the first word of `key()` from a
  fixed set of command names (an unlisted first word becomes `other`), plus
  the second word only for `git`, `nix`, `gh` and `just` (the helper's
  `TWO_WORD` set, `nh` too) when it is in a fixed subcommand set (for
  `just`, the recipe names in this repository's `Justfile`); an unlisted
  second word leaves the first word alone. `systemctl` stays one family.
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
  with `post()` from `agent_bus_mcp`. The script itself imports only the
  standard library; it runs under `python3.withPackages (ps: [ ps.mcp
  ps.httpx ])` (as `modules/nix/guarded-upgrade.nix:4`) with `-I`, which
  ignores `PYTHONPATH`, so the wrapper passes `--bus-module <store path of
  agent-bus-mcp>/share/agent-bus-mcp` and the script inserts that one
  directory into `sys.path` before importing it. `AGENT_BUS_NAME=agent-usage`
  and the `MATRIX_*` paths as in `modules/nix/guarded-upgrade.nix:77-80`.
  Skipped with `--stdout` or `--no-post` (no import, no post attempt); a
  failed post is logged on stderr without its text and the run still
  succeeds.
- **Module:** `modules/programs/agent-usage.nix`, the spec's interface:
  `features.agent-usage.enable` installs an `agent-usage` command and a
  Home Manager user service for the owner only
  (`home-manager.users.${username}`, as `modules/desktop/flux.nix:37`);
  `features.agent-usage.timer` (default false) adds a weekly timer
  (`OnCalendar = "Mon 08:00"`, `Persistent = true`). p620 sets
  `enable = true`, `timer = false` (two weeks by hand first).
- **Docs:** a section in `docs/tooling/token-budget.md`; the `DynamicUser`
  exception for the user unit in `AGENTS.md` rule 2.
- **Rejected:** a GitHub issue (public repo), an LLM summary, Codex/agy log
  parsing now, a new bus CLI, a system service with `DynamicUser`.

## Steps

1. `scripts/agent-usage.py` and `scripts/test_agent_usage.py`:
   - Load `key`, `size`, `stamp` from `measure-bash-output.py` in the same
     directory with `importlib.util.spec_from_file_location` (the file name
     has a hyphen); do not change that script. Apply the family allowlist
     above to every `key()` result.
   - Arguments: `--days` (7), `--glob`, `--runs` (the agent-mcp runs dir),
     `--state` (`~/.local/state/agent-usage`), `--justfile` (for the recipe
     allowlist), `--bus-module`, `--stdout`, `--no-post`.
   - Unknown or malformed entries are skipped; a window with files but no
     tool calls says so in the report.
   - Tests, stdlib `unittest`, fixtures written to a temp dir, a fake
     `agent_bus_mcp` module (given with `--bus-module`) that records posts
     or raises:
     (a) canary: unique strings that match the helper's `NAME` pattern
     (so `key()` keeps them) placed as a command name (`privatecmdcanary`,
     family must be `other`), a second word (`just recipecanary`,
     `git subcanary`), a Bash argument, a Read path, a tool result and a
     session's cwd appear in none of: the report, the JSON, stdout, stderr,
     the recorded post, and stderr of a failed post;
     (b) one hook denial per class in the table, one unknown hook text
     (`other hook`), a permission denial and `Exit code 2`, each under its
     key;
     (c) retries: an error then the same tool and family next → 1; the same
     after an intervening other call → 0; in another session → 0; a
     different Bash family → 0. Re-reads: three Read calls and three Bash
     `cat` of one path in one session → counted per tool; two reads → not;
     the reads split across two sessions → not;
     (c2) transcript files on either side of the modification-time cutoff:
     only the newer one counts;
     (d) exact token totals and shares, six ranked items with only five
     shown, and the change against a previous snapshot;
     (e) flags: recurring and at 10% exactly → flagged; recurring and at
     10 events exactly → flagged; recurring but below both → not; new and
     over both → not;
     (f) agent-mcp: state counts, minutes of failed and timed-out runs,
     tokens, and a run outside the window ignored; top session tokens;
     (g) a non-empty window with no tool calls is reported as such;
     (h) the notice text is exactly `agent-usage: report-<date>.md, <n>
     flagged`; `--stdout` and `--no-post` make zero post attempts and
     `--stdout` writes no files; directory mode 0700, files 0600.
   → verify: `python3 -I scripts/test_agent_usage.py` exits 0.
   Traps: no output may contain arguments, paths or result text; stdlib only;
   no line in the plan or a commit body may start with `#<number>`.
2. `modules/programs/agent-usage.nix` and `hosts/p620/configuration.nix`:
   - A `stdenvNoCC` package with three sources, `agent-usage.py`,
     `measure-bash-output.py` (both installed side by side in
     `$out/share/agent-usage/`) and `test_agent_usage.py` (check only), and
     `bin/agent-usage` (`makeWrapper` around
     `python3.withPackages (ps: [ ps.mcp ps.httpx ])` with `-I`, adding
     `--bus-module ${pkgs.customPkgs.agent-bus-mcp}/share/agent-bus-mcp`
     and `--justfile` of this repository's `Justfile` from the store).
     `doCheck = true` runs the tests. `doInstallCheck = true` (a) runs the
     installed `bin/agent-usage --stdout --no-post` against a fixture and
     requires exit 0 and a report heading, and (b) under the same
     interpreter and `-I`, inserts the bus module directory and imports the
     real `post` callable (no network), requiring exit 0.
   - Options `features.agent-usage.enable` (`mkEnableOption`) and
     `features.agent-usage.timer` (bool, default false), taking `username`
     from the module arguments as `modules/desktop/flux.nix:2` does.
   - Under `home-manager.users.${username}`: `home.packages` gets the
     package; `systemd.user.services.agent-usage` (`Type = oneshot`) runs it
     with `AGENT_BUS_NAME = "agent-usage"`, `MATRIX_HOMESERVER`,
     `MATRIX_SERVER_NAME` and the two `MATRIX_*_FILE` paths from
     `config.age.secrets` (as `modules/nix/guarded-upgrade.nix:77-80`); no
     `ProtectHome`, as it reads `~/.claude`.
     `systemd.user.timers.agent-usage` only when `timer`, with
     `OnCalendar = "Mon 08:00"`, `Persistent = true`,
     `WantedBy = [ "timers.target" ]`.
   - p620: import `../../modules/programs/agent-usage.nix` beside
     `agent-voice.nix` (line 49) and set `features.agent-usage.enable = true;`.
   → verify: `just check-syntax`; `nix eval` on p620:
   `home-manager.users.olafkfreund.systemd.user.services.agent-usage`
   exists, `...systemd.user.timers` has no `agent-usage`, and no other
   `home-manager.users.<name>` on p620 has the service; the same eval with
   `features.agent-usage.timer = true` (a throwaway local edit, reverted)
   shows `Mon 08:00`, `Persistent = true` and `timers.target`; `nix build`
   of the package runs both checks.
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
   2. `python3 -I scripts/agent-usage.py --stdout --no-post --days 30` on
      p620: `cat` and `sed` among the largest Bash families (as in issue
      3361); the agent-mcp state counts match a direct count of
      `meta.json` files; the output holds no `/home` and no `/tmp` path
      (grep).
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
   `systemctl --user start agent-usage` once: the unit succeeds, both files
   appear (directory 0700, files 0600), and exactly one
   `agent-usage: report-<date>.md, <n> flagged` line appears on the bus.
2. After two weeks of manual runs, a one-line follow-up sets
   `features.agent-usage.timer = true` in `hosts/p620/configuration.nix`.

## Tests

- Unit and canary tests: steps 1 and 4.1, and the package's check and
  install check.
- Manual run: step 4.2. Build: step 4.3. CI on the PR:
  `check-configurations` for p620, razer and p510, `plan-evidence`,
  `test-guards`, lint.

## Rollback

Revert the merge commit and deploy p620; delete
`~/.local/state/agent-usage` if wanted. Nothing else reads it.

## Deviations

- Step 4.2 found `Bash:other` at 24% and `Bash:cd` at 13% of tokens: `key()`
  labels commands that start with `VAR=value` or `cd dir &&` by that prefix.
  The manager strips those prefixes in memory before `key()`, widens the
  first-word allowlist with the commands that showed up, and adds
  `FamilyTest` (with canaries). After it, `cat` and `sed` are 32% together,
  matching issue 3361.

## Evidence

- 1: 1ce1f4435
- 1: `python3 -I scripts/test_agent_usage.py` → Ran 30 tests, OK
- 2: b1a4650cc
- 2: `just test-host p620` → exit 0; the agent-usage package ran its tests and install check
- 3: 800700e54
- 3: `markdownlint docs/tooling/token-budget.md AGENTS.md` → exit 0
- 4: 7c77febce
- 4: `python3 -I scripts/agent-usage.py --stdout --no-post --days 30` → exit 0, empty stderr, no /home or /tmp in the report, cat and sed lead the token families, delegated-run counts match the run records

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] privacy canary misses the second word of a command => fixed (18a173bed)
- codex-plan r1 F2 [blocker] bus import cannot rely on PYTHONPATH under python3 -I => fixed (18a173bed)
- codex-plan r1 F3 unit declared for the wrong users and a missing timer would pass => fixed (18a173bed)
- codex-plan r1 F4 a passing build does not prove the package tests ran => fixed (18a173bed)
- codex-plan r1 F5 fixture checks let incorrect reports pass => fixed (18a173bed)
- codex-plan r2: 5 findings
- codex-plan r2 F1 [blocker] the installed command could pass checks and still fail to post => fixed (b9dd074d9)
- codex-plan r2 F2 [blocker] timer follow-up used an undeclared option => fixed (b9dd074d9)
- codex-plan r2 F3 privacy test left the executable name untested => fixed (b9dd074d9)
- codex-plan r2 F4 counting fixtures admitted incorrect implementations => fixed (b9dd074d9)
- codex-plan r2 F5 systemctl subcommand label not obtainable from key() => fixed (b9dd074d9)
- codex-diff r1: 10 findings
- codex-diff r1 F1 [blocker] httpx logged Matrix request paths to stderr => fixed (0ba5b449e)
- codex-diff r1 F2 [blocker] transcript I/O errors printed private paths => fixed (0ba5b449e)
- codex-diff r1 F3 [blocker] zero-token signals divided by zero => fixed (0ba5b449e)
- codex-diff r1 F4 delegated runs were not compared or flagged => fixed (0ba5b449e)
- codex-diff r1 F5 re-reads used the last shell word, not reader operands => fixed (0ba5b449e)
- codex-diff r1 F6 session ranking left out cache tokens => fixed (0ba5b449e)
- codex-diff r1 F7 parallel pending error families were lost => fixed (0ba5b449e)
- codex-diff r1 F8 malformed transcript fields could abort the scan => fixed (0ba5b449e)
- codex-diff r1 F9 manual command lacked the unit's bus settings => fixed (0ba5b449e)
- codex-diff r1 F10 install check did not prove the fixture was processed => fixed (0ba5b449e)
- codex-diff r2: 6 findings
- codex-diff r2 F1 [blocker] a malformed linked result could abort the report => fixed (4e6b56bed)
- codex-diff r2 F2 runs table and flags ranked ties differently => fixed (4e6b56bed)
- codex-diff r2 F3 re-reads behind a cd prefix were missed => fixed (4e6b56bed)
- codex-diff r2 F4 cat - counted standard input as a file => fixed (4e6b56bed)
- codex-diff r2 F5 the two graphify guards were told apart by text they share => fixed (4e6b56bed)
- codex-diff r2 F6 evidence and triage records were empty => fixed (plan/2026-12-03-3376-agent-usage-review.md)
- codex-diff r3: 6 findings
- codex-diff r3 F1 [blocker] session key used the transcript file name => fixed (d4261e412)
- codex-diff r3 F2 non-text error content could abort the report => fixed (d4261e412)
- codex-diff r3 F3 later commands and comments counted as operands => fixed (d4261e412)
- codex-diff r3 F4 denied reads counted as re-reads => fixed (d4261e412)
- codex-diff r3 F5 prefix match scanned the whole command => fixed (d4261e412)
- codex-diff r3 F6 notice sender and room followed the caller's environment => fixed (d4261e412)
- codex-diff r4: 2 findings
- codex-diff r4 F1 [blocker] default Justfile followed the working directory => fixed (7c77febce)
- codex-diff r4 F2 [blocker] a stderr redirect dropped reader operands => fixed (7c77febce)
