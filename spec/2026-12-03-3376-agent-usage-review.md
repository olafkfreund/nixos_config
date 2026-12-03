---
status: approved
issue: 3376
intent: intent/2026-12-03-3376-agent-usage-review.md
---

# Spec: weekly agent usage review

## Design

One stdlib Python script, `scripts/agent-usage.py`, run as `python3 -I`, a
Home Manager user timer on p620 that runs it weekly, and a docs section. No
model is called.

### Sources

- Claude Code transcripts, `~/.claude/projects/*/*.jsonl`, files modified in
  the window (`--days`, default 7). 464 files in the last 14 days.
- agent-mcp runs, `~/.local/state/agent-mcp/runs/*/meta.json`, by
  `created_at` in the window (355 runs so far).

### Signals

Every signal is keyed only by tool name, Bash command family (the existing
`key()` from `scripts/measure-bash-output.py`), hook class, backend, kind,
state or session id. No arguments, paths or result text are kept or printed.

1. **Output tokens by tool and Bash family:** tool-result size / 4, the
   existing `size()` estimate, plus each family's share of the total.
2. **Hook denials and tool errors:** tool results with `is_error`. A hook
   denial is one whose text starts with `PreToolUse:<Tool> hook error`
   (checked: 217 in 14 days); its class comes from a fixed table of phrases
   our own hooks print (bus guard, p510 guard, worktree guard, graphify
   guard, read gate), else `other hook`. Also counted: permission denials and
   `Exit code N` by tool and family. 14-day counts for scale: exit 1 342,
   hook denials 217, permission 139, exit 2 107.
3. **Retries:** an error result followed, in the same session, by the next
   call with the same tool (and, for Bash, the same family).
4. **Re-reads:** a session reading the same file three or more times (Read,
   or a Bash `cat`/`sed`/`head`/`tail` on that path). Counted per tool;
   paths are compared in memory only.
5. **Delegated runs:** by backend and kind: runs, failed, timed out,
   cancelled, minutes in failed or timed-out runs, tokens where `meta.json`
   records them.

Plus the top five sessions by tokens from `message.usage`, by session id
only, for context.

### Output and flags

- `~/.local/state/agent-usage/<date>.json`: the numbers, one file per run.
- `~/.local/state/agent-usage/report-<date>.md`: per signal the top five
  with the change against the previous snapshot. An item is **flagged** when
  it was in the top five of the same signal in the previous snapshot too, and
  is at least 10% of that signal's total or at least 10 events.
- Directory mode 0700, files 0600.
- `--stdout` prints the report instead of writing files (manual runs, tests).

### Notice

After writing, the script posts one line to `#agents:freundcloud.org.uk`:
`agent-usage: report-<date>.md, <n> flagged` and nothing else. It calls the
existing `post()` of `pkgs/agent-bus-mcp/agent_bus_mcp.py` through that
package's Python (checked: an `MCPServer` tool function stays callable as a
plain function), with `AGENT_BUS_NAME=agent-usage`. A failed post is logged
and does not fail the run.

### Timer

- `modules/programs/agent-usage.nix` (`features.agent-usage.enable`,
  `features.agent-usage.timer`), a Home Manager user service and timer
  (`OnCalendar = "Mon 08:00"`, `Persistent = true`) running the script
  from the store.
- p620 sets `enable = true` (the `agent-usage` command is installed) and
  `timer = false`: by hand for two weeks first, as the approved intent
  proposes. A one-line follow-up turns the timer on.
- A user unit has no `DynamicUser`; it is added to the exception list in
  `AGENTS.md` (rule 2) with a doc link, like omaPOD's units.

### Docs

A section in `docs/tooling/token-budget.md`: running it, reading the report,
the rule for a fix (a hook for a mistake a hook can detect, a command for a
repeated sequence, a skill for a judgment call), and that the intent for a
finding records its baseline and target from the report.

### measure-bash-output.py

Stays; `agent-usage.py` imports its `key()`, `size()` and `stamp()` by path
(the file name has a hyphen), so one family table serves both.

## Alternatives rejected

- **A GitHub issue for the report:** the repository is public.
- **An LLM summary of the week:** costs tokens and can quote transcripts.
- **Parsing Codex and agy session logs now:** formats unverified; later if
  the first version is useful.
- **A new bus CLI or a `--post` flag on agent-bus-mcp:** the existing
  function is callable.
- **A system service with `DynamicUser`:** it must read the owner's home.

## Risks

- **Privacy:** the canary test feeds a transcript with a unique token in
  arguments, paths and results and fails if it appears in the report or the
  JSON snapshot.
- **Transcript format changes:** unknown entries are skipped; a run that
  finds no tool calls in a non-empty window says so in the report.
- **Cost:** a 7-day window is a few hundred files; the 14-day scan above took
  seconds.
- **Goodhart:** the docs tell a fix to check its own signal and the retry and
  error signals together.

## Verification

- `python3 -I scripts/test_agent_usage.py`: canary, flag rule (two
  snapshots), retry and re-read counting on fixture transcripts.
- A manual `--stdout --days 30` run on p620 reproduces #3361's shape (`cat`
  and `sed` the largest Bash families) and the agent-mcp state counts.
- `just test-host p620`; after deploy, `agent-usage` runs and writes both
  files, and posts one bus line.
