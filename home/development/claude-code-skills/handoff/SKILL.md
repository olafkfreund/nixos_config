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
- Delegated handoffs use agent-mcp, including inside Herdr. For plans
  without `tiers:`, keep the existing defaults: native Sonnet for `coder`
  and the agent-mcp default worker role for delegated backends.

## Scout a tiered step

For steps touching at least three files, about 100 lines, or multiple
components, start a read-only agent-mcp `run_start` with `kind: ask`,
`role: explorer`, backend `codex` and its light model and effort from the
worker tier table. Give it the step and path scope. Ask for entry points,
affected files and checks. Verify those against the worktree before sharing
the report with the worker. If the scout fails, report the failure verbatim
and give the scout to your own Claude agent (Claude Code's `Explore` agent;
in Codex or agy, an agent-mcp `claude` ask).

## Run it

1. Record the starting worktree, branch, HEAD, clean index
   and diff before dispatch. Use `run_start` with:
   - `backend` from the selected worker. Map `coder` to `claude`.
     agy requires `agyTarget` and a passing owner-run `agy-guard-probe` for
     the installed version. If either is missing, report that route as unavailable;
   - `kind: implement`, `role: worker`;
   - For a tiered step, `tier` from its `tiers:` entry and
     `route: "<work_class>[/<domain>]"`, with no `model` or `effort`:
     agent-mcp picks the start rung from labelled history and never goes
     below the floor (#3697). The work class is the step's main file kind:
     `nix`, `shell`, `python`, `js`, `docs` or `other`. Add `/security`,
     `/secrets` or `/deploy` when the tier reason names one. Return a missing
     or invalid tier entry to the manager. For a legacy step, use the existing
     backend defaults and no `route`;
   - `cwd`: the absolute path of the task's linked worktree;
   - for an independent step that should not touch the task worktree while
     other work runs, add `worktree: "<task branch>"` instead: agent-mcp
     creates `agent/implement-<id>` from it and returns its `path` and
     `branch`. Review and merge that branch into the task branch yourself,
     then run `agent-mcp worktree clean`;
   - `prompt`: the step number and text and the plan path (template below);
   - `skills`: the step's `Skills:` names (at most 8, names only) when the
     run's tier is standard or heavy. Leave them out on a light run: light
     models ignored them in testing;
   - optionally `review_by`: a backend other than the implementer's, for a
     quick diff review chained to the run. The run stays `reviewing` until it
     ends, and the result's `review` holds the findings. It is advice and does
     not replace the plan's formal diff review (`second-opinion`).

   One `implement` run per worktree at a time.
2. `run_status` with the `run_id`, `until: "terminal"` and `wait_s: 50`,
   passing `after_event` back, until `state` is `succeeded`, `failed`,
   `cancelled` or `timed_out` (`reviewing` is not final).
3. The terminal status carries `result`; call `run_result` only when it is
   missing. Report `verdict.status`, `reason` (and `error` if set) and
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

If agent-mcp is unavailable, return the step to the manager. For a legacy
handoff, verify the original linked worktree, branch and HEAD, a clean
index, and a non-empty diff for an edit-producing step. Run the plan's
acceptance check yourself and review the diff before committing.

## Verify and retry a tiered step

After your own acceptance check, label every finished attempt of a tiered
step once, a pass included:
`agent-mcp runs label <run id> --outcome pass|model-fail|brief-fail|env-fail`.
`model-fail`: the model could not do it. `brief-fail`: the plan or prompt
was wrong. `env-fail`: a tool, guard, quota or the machine failed. A refused
admission (`refused: true`) is not an attempt: fix its cause and never label
it. Only labels teach agent-mcp's pick.

Use this decision for every tiered handoff that failed. Review the diff and verify the
original linked worktree, branch and HEAD and a clean index before any retry.
Check the run events and log for guard blocks. The only eligible outcomes are:

- A failed verdict with reason `empty_diff` for an edit-producing step and
  `workspace_unverified: false`.
- An approved acceptance check fails after a `succeeded` verdict with
  `workspace_unverified: false`. Rerun the same check once against the same
  state and confirm the same failure.

Keep valid edits and remove only invalid changes from the failed attempt
that you can separate from existing work. Then, at most three worker
attempts per step in all:

1. **Find the cause.** When it is clear, label the attempt with it (above).
   When it is unclear, triage first, then label.
2. **Triage when the cause is unclear.** Start one read-only `kind: ask`,
   `role: explorer` on Codex with the light tier's model and effort and
   `escalated_from` set to the first run's ID. Give it the plan step,
   `git diff`, the check output and the final text of each run so far. Ask
   for one class as the first word of the answer, then one line of reason:
   `capability`, `plan-gap`, `environment` or `flaky`. Its answer is
   advice: check it, then label `capability` as `model-fail`, `plan-gap` as
   `brief-fail`, and `environment` or `flaky` as `env-fail`.
3. **Act on the label.** `model-fail`: run
   `agent-mcp runs next <last run id>`. If it names a rung, start one fresh
   run on the same backend with the same `route` and `tier`, the failure
   evidence and `escalated_from` set to the last run's ID; agent-mcp gives it
   that rung. If it says `routing_blocked`, return the step to the manager.
   `brief-fail`: return to the manager, who fixes the plan (a deviation or a
   re-approval) or asks the owner. `env-fail`: report it to the manager.

A failure after three attempts, `routing_blocked` or any other failed
verdict returns to the manager, even if files changed. Refusals, guard or
workspace failures, cancellations, timeouts and provider or quota failures
also return to the manager. The preflight probe above is separate from a
retry.

After the acceptance check of every tiered step, until 2027-01-14 also
record its outcome once (then `runs label` replaces it, #3697):
`python3 -I <this skill's directory>/route-outcomes.py record <last run id> --outcome accepted|rejected`.
It appends one line per step to `~/.local/state/route-outcomes/outcomes.jsonl`
(tiers, models, tokens, class), which `suggest` and `report` read (#3686).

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
- Write the step's `## Evidence` lines in the plan yourself, from checks you
  ran, not from the implementer's report. A heavy step's prompt asks for the
  red run (a command that fails before the fix); rerun it yourself and record
  it as `- <n> red: ...`.
- Stage and commit yourself. The implementer is instructed not to stage, commit
  or deploy, and the coder guard blocks commits and deploys.
- Record in the PR which steps each agent did.
- Record the manager's acceptance check separately from the saved agent-mcp
  verdict in the handoff and PR verification. Use agent-mcp's report for
  runs, tokens, verdict passes and retries by backend, model and tier. Mark
  missing token counts as unknown.

## Never

- `HUMANIZE_CODEX_BYPASS_SANDBOX`
- an API key (subscription login only)
