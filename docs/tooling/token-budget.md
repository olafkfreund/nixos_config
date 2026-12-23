# Token budget for command output

Agents pay tokens for every line a command prints (Issue #3361). This page records what was measured, what was
rejected, and the three settings that keep output small.

## Measurement

30 days to 2026-12-02 on p620: 1,310 sessions, 96,534 Bash calls, about 46.7M tokens (characters / 4).

| Command | Share | Calls | Avg tokens |
| --- | --- | --- | --- |
| `cd … &&` chains | 19.0% | 13,996 | 635 |
| `sed` | 16.5% | 9,113 | 847 |
| `cat` | 13.7% | 7,446 | 861 |
| `grep` | 7.8% | 7,965 | 459 |
| `git diff` | 3.4% | 1,342 | 1,196 |
| `git status` | 2.8% | 1,871 | 700 |
| `git show` | 1.5% | 759 | 947 |
| `git log` | 1.2% | 664 | 823 |

About 30% of Bash output tokens are `cat` and `sed` reads, and about 9% is git. `nix` and `just` are not in the
top 15.

Re-run it with `python3 -I scripts/measure-bash-output.py --days 30`. Options: `--glob` (default
`~/.claude/projects/*/*.jsonl`) and `--top`. It is read-only and prints sizes and command keys, never transcript
content.

## Weekly usage review

Run `agent-usage --stdout` to read the review without writing anything. A normal run writes two files to
`~/.local/state/agent-usage`: `<date>.json` with the numbers and `report-<date>.md` with the top five per signal and
the change since the last snapshot. A signal is flagged when it is in the top five in both snapshots and is at least
10% of its total or at least 10 events.

The `## Routing` section (#3378) reads the agent-mcp run records. Its rows group runs by tier, backend and kind, with
tier `none` for untiered runs. Each row shows the runs, the succeeded share, and the median tokens and minutes of
succeeded runs, with the change since the last snapshot. Passes and escalations per kind of work come from the labels
in agent-mcp: `agent-mcp runs report --since <UTC time> --by route`. It counts every attempt after the first on a task
as an escalation, also on the same rung. Rework is judged from the PRs. To judge a routing change, run the
repository's `scripts/agent-usage.py --days 28 --no-post --state <dir>` before the rollout and again four weeks after,
each with its own state directory so the weekly snapshots stay apart.

Pick a fix by the kind of mistake. A mistake a hook can detect gets a hook. A repeated sequence of commands gets a
command or recipe. A judgment call gets a skill. An intent for a flagged finding records its baseline and target from
the report. Judge the fix on its own signal, and check retries and errors too, so a drop in one place does not hide a
rise in another.

## Why rtk-ai/rtk was rejected

rtk compresses `git`, `gh` and `rg` output, which is about 9% of the total. It cuts `just` to 50 lines, stores raw
output on disk, and leaves `nix build` untouched. Codex, agy and Claude reviewed it. The reads that cost most
(`cat`, `sed`) are better handled by the graphify gate and the output cap below.

## The three settings

| Setting | Where | Effect |
| --- | --- | --- |
| Guidance | `AGENTS.md:177` (`## Command output`) | tells agents to read ranges and use short git and gh forms |
| Read gate | `.claude/hooks/graphify-read-guard.sh`, registered in `.claude/settings.json:5` (`Bash\|Grep`) | a plain `cat`, `head`, `tail` or `sed -n` of an indexed file is denied once per session, unless a `graphify query` ran in the last 30 minutes |
| Output cap | `modules/programs/claude-code-managed.nix:859` (`BASH_MAX_OUTPUT_LENGTH = "20000"` in `env = {`) | a Bash result over 20,000 characters is middle-truncated; the head and the trailing error stay |

How to change or disable each:

- Guidance: edit or delete the section in `AGENTS.md`. It has no runtime effect.
- Read gate: export `GRAPHIFY_HOOK_STRICT=0` before starting Claude Code to keep the nudges and drop the deny. To
  remove the gate, delete its entry under `"Bash|Grep"` in `.claude/settings.json`. The hook does nothing where
  graphify or `jq` is missing (p510).
- Output cap: change or remove the value in the `env = {` block, then deploy. The managed settings are written to
  `/etc/claude-code/managed-settings.json`. If a result was truncated, re-run a narrower command, or
  `cmd > file; sed -n '1,80p' file`.
