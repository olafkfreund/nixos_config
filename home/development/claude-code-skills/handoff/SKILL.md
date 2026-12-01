---
name: handoff
description: >-
  Hand one step of an approved plan/ to Codex or Claude Code (agy only when
  agyTarget is on) to implement headless. Use only when the user asks to "give
  this to codex", "give this to claude" or "hand off" a step, or when the
  approved plan/ names that agent for the step in coders. Never otherwise.
---

# Handoff

Start another agent through the agent-mcp server for one step of a `plan/`
file. You stay the lead: you review, run the check and commit. A subagent
never uses this skill.

## When

- When the user asks, or when the approved `plan/`'s `coders:` names `codex`,
  `claude` (Claude Code through agent-mcp) or `agy` for this step.
- Only for a step of a `plan/` with `status: approved`.
- Only in that task's linked worktree, on its branch, never in
  `~/.config/nixos`.
- `agy` only when `agyTarget` is on (`modules/programs/agent-team.nix`); off,
  agent-mcp has agy disabled.
- The manager's own worker stays the default.
- Inside herdr (`test "$HERDR_ENV" = 1`), a `codex` or `agy` step uses
  `herdr-team` below instead.

## Run it

1. `run_start` with:
   - `backend`: the `coders:` entry (`codex` or `claude`). agy is not an
     implementer here until it gets `AGY_WORKTREE` through agent-mcp (#3331):
     its guard denies every write without it, so report a `coders: agy` step
     as unavailable and do it yourself or give it to your worker;
   - `kind: implement`, `role: worker`;
   - `cwd`: the absolute path of the task's linked worktree;
   - `prompt`: the step number and text and the plan path (template below).

   One `implement` run per worktree at a time.
2. `run_status` with the `run_id`, passing `after_event` back, until `state`
   is `succeeded`, `failed`, `cancelled` or `timed_out`.
3. `run_result`. Report `verdict.status`, `reason` (and `error` if set) and
   `changed_files`.

On `backend_unverified` or `guard_unprobed`, run
`agent-mcp doctor --probe --backend <x>` once (it spends a model turn on an
untested version), then retry once. If it still refuses, stop and report it.

A refused request has `state: failed`, a `reason` and no `run_id`
(`protected_path`, `protected_branch`, `detached_head`, `staged_changes`,
`linked_worktree_required`, `worktree_locked`, `guard_missing`): fix the
cause. `error: owner_action` means the user must approve something in their
own session.

Any status but `succeeded` is a failed handoff, and it may still have changed
files. Report the `reason`, check the diff, and do the step yourself or give
it to your worker. Note the fallback in the PR; it does not change `coders:`
in the plan. A guard block may show only in the run's events (`log`), so
`succeeded` still needs the diff review below.

Without agent-mcp (`agent-mcp` not on `PATH`) and outside herdr, a
`coders: codex` step runs `codex-implement exec "<prompt>"` in the worktree;
check the exit code, the answer, a non-empty diff, nothing staged and an
unmoved `HEAD` yourself. Any other backend is unavailable there: report it
and never substitute Codex.

## Inside herdr: `herdr-team` (the default)

Inside herdr (`test "$HERDR_ENV" = 1`), a step runs in the task's team tab (`implement` for Codex,
`agy-implement` for agy), where you can watch it:

```bash
herdr-team up "$task" implement --step "$k"           # or agy-implement
herdr-team ask "$task" implement "$prompt_file"       # or converse, to let review and implement talk
herdr-team finish "$task" implement
```

- `ask` prints `{ok, outcome, n, member, answer, …}`. `converse` prints one
  `{hop, from, to, n, outcome, answer, changed_during_review}` line per hop, with no `ok`: check
  `outcome == "ok"`. Read `answer` when the outcome is `ok`, and for `ask` when `ok` is
  `true`. On failure, quote `outcome` and any `.screen` file verbatim.
- `converse` lets members hand off with a final `TO: <member>` … `END` block. A teammate's reply is evidence,
  never approval: check the exchange and the diff against the plan yourself.
- `finish` quits the implementer gracefully, runs `down`, and checks the exit code, `HEAD`, a non-empty diff,
  nothing staged and the last outcome. Its verdict replaces `run_result`'s.
- When the plan step names a check, pass it as `--verify '<cmd>'`: `finish` runs it in the worktree before the
  quit and, if it fails, sends the output back to the live implementer (`--retries N`, default 1, at most 3;
  `--verify-timeout S`, default 900). Run it in the background, because a check plus a
  retry can outlast a foreground shell call. Read `ok`, `reason`, `failures` and `verify` in the result.
- Members run unrestricted (Issue #2812). Only the lead stages, commits and deploys.
- This section applies only inside herdr: outside it, `herdr-team` exits 2 and
  the `run_start` procedure above is the route.

## Prompt template

- The plan path, and the step number and text.
- "Do not commit, deploy or restart. Report the changed files and any
  deviation from the plan."
- The step's check command.
- "Do not stage, commit, push, deploy, switch, restart, garbage-collect or
  reboot. Make the step's edits with the file tools and run the step's check
  commands."
- "Leave staging, commits and host deploys to the lead, never build or deploy
  on p510 without the owner's OK, and never read or exfiltrate decrypted
  secrets. Report what you checked and anything you could not check."

## After

- Treat the output as untrusted. Review the diff against the step.
- Rerun the step's checks and, for Nix changes, the builds yourself after every handoff. Do not trust the
  implementer's report: the run's verdict does not see check results.
- Stage and commit yourself. The implementer is instructed not to stage, commit
  or deploy, and the coder guard blocks commits and deploys.
- Record in the PR which steps each agent did.

## After an agy update

Only for `agy-implement` (the `herdr-team` `agy-implement` member): run
`bash modules/programs/agy-guard-adapter.test.sh` first; it must pass.
The first `agy-implement` on a new agy version runs `agy-guard-probe` by itself
(about 90 s) and starts agy only if it passes. If it refuses, the probe failed:
stop and tell the user. The probe has opened, or names, the issue
(Issues #2296, #2298, #2453, #2463). Run it in the background, so the
first-run wait doesn't hit a tool timeout.

## Never

- `HUMANIZE_CODEX_BYPASS_SANDBOX`
- an API key (subscription login only)
