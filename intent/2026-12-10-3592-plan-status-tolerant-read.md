---
status: approved
issue: 3592
author: olafkfreund
---

# Intent: the Herdr plan panel reads every repository's plans, not only ones that pass CI

## Problem

The Herdr app's plan panel (`plan-progress`, #3588) reads a plan through the deployed `plan-status`, which is
`scripts/check_plan_evidence.py --status-json`: the same parser that gates this repository's CI. Many of the
rules it enforces make the whole read fail; the panel then keeps its header and stage line but shows only the
error, never the steps, the outcomes or what is left.

The owner opened #3592 for one case: agent-mcp writes its tiers as `"standard: …"`, so the checker reads
`standard:` and stops with `invalid tier word`. A survey of 40 repository checkouts on p620 (2026-12-10) found that
case is small:

- `unsupported step format`: plans in the older step layout, in almost every repository, including 30 of this
  repository's own.
- `invalid tier word` (agent-mcp, nixarchy), `invalid reviewer` (nixoarchy-snowflake, nixarchy), `tier keys do not
  match steps` (agent-mcp, nixarchy), `invalid Done when row` (nixos, nixarchy-flux), `invalid tier entry`
  (nix-craftapps).

Their Evidence differs too: agent-mcp records `- 1 red:` / `- 1 green:`, `- 3 (failed, …)` and `- 4 (not
needed)`, which the reader does not count, so a plan that parsed would still mark the wrong step as in progress.

Agents in those repositories work to their own conventions; the panel should show their progress anyway.

## Proposed outcome

- **O1.** A plan whose tiers read `"standard: …"` or `"standard — …"` shows its steps in the panel, each step's
  state agreeing with its recorded Evidence, including `- <n> green:` (done), `- <n> (failed …)` (not done) and
  `- <n> (not needed)` (done); agent-mcp's `2026-12-10-98-herdr-app-mode.md` is the example.
- **O2.** A plan that breaks a rule the panel does not need (reviewers, the tier list, the Done when table) still
  shows its steps and the outcomes it can read; one short line names what was skipped.
- **O3.** Where a count cannot be read, the left line says so (for example `left: steps unknown`) instead of
  `nothing before merge`; a plan whose steps cannot be found at all says the steps could not be read, instead of
  the raw error alone.
- **O4.** This repository's strict paths are unchanged: CI (`check_plan_evidence.py --event`), `--pr-body` and
  `--report` accept and reject exactly what they do today.

## Affected users and systems

The owner, on p620 and razer, through the Herdr app's `plan-progress` mod. `scripts/check_plan_evidence.py`
(its `--status-json` path) and the deployed `plan-status` (`home/development/plan-commands.nix`). The herdr TUI
plugin (#3535) uses the same `plan-status`, so it gains the same tolerance.

## Constraints

- The CI gate and `--pr-body` / `--report` keep their strict parsing.
- Branch code never runs in the panel: `plan-status` stays the store copy from main.
- Other repositories' plans are not edited by this task.
- The owner asked for agy and Codex to take part (2026-12-10): reviews and, where a step qualifies, implementation.

## Open questions

1. Should the older step layout (`unsupported step format`) be read too? Codex (review r1) recommends yes where the
   steps are identifiable (the #2988 plan has four `Step N` headings), shown with completion unknown when there is
   no Evidence, and O3's message only for genuinely unreadable steps. My earlier recommendation was no, because
   those plans are mostly finished. Recommended now: yes, as Codex describes; the panel shows the newest task, and
   an older-layout plan in flight should not go blank.
