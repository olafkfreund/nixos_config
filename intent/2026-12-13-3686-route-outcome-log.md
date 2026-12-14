---
status: approved
issue: 3686
author: olafkfreund
---

# Intent: log tiered step outcomes and use them to pick tiers

## Problem

Each implementation step of a plan gets a starting tier (`light`, `standard`, `heavy`) from the rubric in the managed
instructions. The `handoff` skill's ladder moves a failing step up: a resume one effort level higher, a triage that
names the failure class, then the next tier. What happens is not kept anywhere useful:

- agent-mcp stores each run's backend, model, effort and state, but not the plan step, its tier, the kind of work, or
  whether the step's acceptance check finally passed.
- So the next plan grades tiers from the rubric alone. A kind of step that always passes on `light` can keep starting
  on `standard`, and a kind that always climbs from `light` keeps paying for the failed first try.
- The routing review due around 2026-12-31 (#3378) has token totals but no pass rate per tier.

The owner's working rules are: Haiku for searching and reading, Sonnet for small clear jobs, Opus for design, review or
anything that fails twice, and effort as low as the task allows. The tier rubric already follows the first three. The
missing piece is evidence for "as low as the task allows".

The idea comes from blauwtje/bossy, which logs one outcome line per routed task and starts the next similar task at
the cheapest model and effort that has passed it before. Its other parts (the effort-up retry, the failure classes, the
tier climb, a fresh reviewer) are already in the `handoff` and `second-opinion` skills.

## Proposed outcome

- **O1.** Every tiered step that finishes, passes or fails, adds one line to a local outcome log: the date, the task's
  issue, the step's kind of work, its tier, the backend, model and effort of each attempt, the outcome, the failure
  class of any failed attempt, and the tokens used.
- **O2.** One command prints, per kind of work and tier, the number of steps, the share that passed on the first
  attempt, and the tokens per passed step.
- **O3.** When a plan's `tiers:` are graded, a kind of step with at least two logged first-attempt passes on a lower
  tier starts on that tier, with the log line cited as the reason. Reviews, design and anything the rubric calls
  `heavy` never start below their current floor.
- **O4.** The routing review (#3378) reads its pass rates and tokens per tier from the log.

## Affected users and systems

- The manager session (Claude Code, Codex or agy) when it grades tiers and runs the handoff ladder.
- The `handoff` skill and the managed instructions' tier rules (`modules/programs/claude-code-managed-claude.md`).
- p620 and razer, where agent-mcp runs. p510 only with the owner's OK.

## Constraints

- The log holds no prompt text, file contents or secrets: only the fields in O1.
- It stays local, like agent-mcp's run store; nothing is sent anywhere.
- The floors stay: Opus medium for reviews and design, and the heavy rubric (security, secrets, migration,
  concurrency, deployment) is never lowered by history.
- It adds no steps to a plan that has no tiered handoffs.
- Token use per task must not grow. The log line is written by a script, not by the model reasoning about it.

## Open questions

- **The manager's model.** bossy's own measurements show that its saving came from running the session lead on
  Sonnet, not from routing: Sonnet alone was 9% cheaper than bossy, and the lead made no delegated calls in 9 of 9
  runs. Our manager runs on Opus (high). Should a later task trial a Sonnet manager for exempt or all-`light` tasks,
  measured with this log? This intent does not change the manager either way.
