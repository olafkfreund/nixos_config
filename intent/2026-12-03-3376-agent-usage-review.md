---
status: approved
issue: 3376
author: olafkfreund
---

# Intent: weekly agent usage review

## Problem

We find out where agents spend tokens and time only when someone measures it
by hand. The one time we did (issue 3361, `scripts/measure-bash-output.py`),
it showed that `cat`/`sed` reads were about 30% of Bash output tokens and led
to three fixes. Nothing repeats that measurement, and nothing looks at the
other costs: hooks that deny the same thing again and again, commands that
are retried after failing, files read several times in one session, and
delegated agent-mcp runs that fail or time out. Hooks, commands and skills
improve only when someone happens to notice.

## Proposed outcome

- Once a week, p620 produces a private usage report from the Claude Code
  transcripts and the agent-mcp run records, with the top items for each
  signal and the change since last week. It is a script, not an LLM, and
  costs no model tokens.
- It flags only items that stay near the top two weeks running, and posts one
  line on `#agents:freundcloud.org.uk` saying the report exists.
- The owner picks at most one finding. It becomes a normal issue with a
  baseline and a target, goes through intent, spec and plan, and the next
  reports show whether the number moved.
- `docs/tooling/token-budget.md` explains how to read the report and how to
  choose between a hook, a command and a skill for a finding.

## Affected users and systems

- p620 only: the script, a weekly user timer, and its report directory.
- `scripts/` (the review script, reusing `measure-bash-output.py`), a module
  under `modules/` with a `features.*` flag, `hosts/p620`, the docs page.
- The owner, who reads the report and decides.
- Read: `~/.claude/projects/*/*.jsonl`,
  `~/.local/state/agent-mcp/runs/*/meta.json`.

## Constraints

- Privacy: the report holds names, counts, tokens and minutes only, never
  command arguments, file paths or result text. It stays on p620. This
  repository is public, so no usage numbers go to GitHub automatically.
- No automatic changes to hooks, commands or skills; agents never approve.
- Standard library Python, run as `python3 -I`, like the existing script.
- The timer must read the owner's home directory, so it is a user unit and an
  exception to the `DynamicUser` service rule, documented like the omaPOD and
  `hc-core-ensure` units.
- Not in this task: Codex and agy session parsing, LLM summaries,
  dashboards, databases, collection from razer and p510.

## Open questions

- The exact marker of a hook denial in the transcripts is not verified yet;
  the spec settles it by inspection before that signal is designed.
- Switch on the timer straight away, or run the script by hand for two weeks
  first to tune the thresholds (agy's suggestion)? Proposed: by hand first.
