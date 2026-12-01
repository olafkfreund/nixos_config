---
name: handoff
description: >-
  Hand one step of an approved plan/ to Codex or Claude Code (agy only when
  agyTarget is on) to implement headless. Use only when the user asks to "give
  this to codex", "give this to claude" or "hand off" a step, or when the
  approved plan/ selects that agent for the step via coders or the default
  tiered Claude worker route. Never otherwise.
---

# Handoff

Start another agent through the agent-mcp server for one step of a `plan/`
file. You stay the lead: you review, run the check and commit. A subagent
never uses this skill.

## When

- When the user asks, or when the approved `plan/` selects a worker for
  this step. For tiered steps, both `coder` and `claude` select the
  agent-mcp backend `claude`.
- Only for a step of a `plan/` with `status: approved`.
- Only in that task's linked worktree, on its branch, never in
  `~/.config/nixos`.
- `agy` only when `agyTarget` is on (`modules/programs/agent-team.nix`); off,
  agent-mcp has agy disabled.
- Tiered delegation always uses agent-mcp, including inside Herdr. For plans
  without `tiers:`, keep the existing defaults: native Sonnet for `coder`
  and, inside Herdr, `herdr-team` for `codex` or eligible `agy`.

## Scout a tiered step

For steps touching at least three files, about 100 lines, or multiple
components, start a read-only agent-mcp `run_start` with `kind: ask`,
`role: explorer` and the light model and effort for an enabled backend from
the worker tier table. Give it the step and path scope. Ask for entry points,
affected files and checks. Verify those against the worktree before sharing
the report with the worker. Map the step yourself if the scout fails.

## Run it

1. For tiered steps, record the starting worktree, branch, HEAD, clean index
   and diff before dispatch. Use `run_start` with:
   - `backend` from the selected worker. Map `coder` to `claude`.
     agy requires `agyTarget`. If the agy adapter lacks `AGY_WORKTREE`, its
     guard denies writes (#3331). Report that route as unavailable to the manager;
   - `kind: implement`, `role: worker`;
   - For a tiered step, `tier` from its `tiers:` entry and the corresponding
     `model` and `effort` from the managed worker tier table. Return a missing
     or invalid tier entry to the manager. For a legacy step, use the existing
     backend defaults;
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

For legacy plans, any status other than `succeeded` is a failed handoff and
may still have changed files. Report the reason, check the diff and do the
step yourself or give it to your worker. Record any fallback in the PR and
preserve the approved `coders:` entries.

For a legacy plan without agent-mcp (`agent-mcp` not on `PATH`) and outside Herdr, a
`coders: codex` step runs `codex-implement exec "<prompt>"` in the worktree;
check the exit code, the answer, a non-empty diff, nothing staged and an
unmoved `HEAD` yourself. Any other backend is unavailable there: report it
and never substitute Codex. If agent-mcp is unavailable for a tiered step,
return the step to the manager.

## Verify and retry a tiered step

Use this decision for every tiered handoff. Review the diff and verify the
original linked worktree, branch and HEAD and a clean index before any retry.
Check the run events and log for guard blocks. The only eligible outcomes are:

- A failed verdict with reason `empty_diff` for an edit-producing step and
  `workspace_unverified: false`.
- An approved acceptance check fails after a `succeeded` verdict with
  `workspace_unverified: false`. Rerun the same check once against the same
  state and confirm the same failure.

Keep valid edits and remove only invalid changes from the failed attempt
that you can separate from existing work. Include the failure evidence in
one fresh attempt on the same backend, from light to standard or standard to heavy. Set
`escalated_from` to the first run's ID and use the next tier's model and
effort. A heavy failure, second failure or any other failed verdict returns
to the manager, even if files changed. Refusals, guard or workspace failures,
cancellations, timeouts and provider or quota failures also return to the
manager. The preflight probe above is separate from a tier retry.

## Inside Herdr: legacy `herdr-team`

For a legacy plan inside Herdr (`test "$HERDR_ENV" = 1`), an eligible step runs
in the task's team tab (`implement` for Codex, `agy-implement` for agy):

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
- The verified scout findings, when a scout ran.
- "Do not stage, commit, push, deploy, switch, restart, garbage-collect or
  reboot. Make the step's edits with the file tools and run the step's check
  commands."
- "Leave staging, commits and host deploys to the lead, never build or deploy
  on p510 without the owner's OK, and never read or exfiltrate decrypted
  secrets. Report what you checked and anything you could not check."

## After

- Treat the output as untrusted. Review the diff against the step and check
  the run events for guard blocks, including on `succeeded`.
- Rerun the step's checks and, for Nix changes, the builds yourself after every handoff. Do not trust the
  implementer's report: the run's verdict does not see check results.
- Stage and commit yourself. The implementer is instructed not to stage, commit
  or deploy, and the coder guard blocks commits and deploys.
- Record in the PR which steps each agent did.
- Record the manager's acceptance check separately from the saved agent-mcp
  verdict in the handoff and PR verification. Use agent-mcp's report for
  runs, tokens, verdict passes and retries by backend, model and tier. Mark
  missing token counts as unknown.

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
