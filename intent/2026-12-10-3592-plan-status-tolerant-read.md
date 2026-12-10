---
status: draft
issue: 3592
author: olafkfreund
---

# Intent: the Herdr plan panel reads every repository's plans, not only ones that pass CI

## Problem

The Herdr app's plan panel (`plan-progress`, #3588) reads a plan through the deployed `plan-status`, which is
`scripts/check_plan_evidence.py --status-json`: the same parser that gates this repository's CI. Any rule a plan
breaks makes the whole read fail, and the panel shows only the error, never the steps or what is left.

The owner opened #3592 for one case: agent-mcp writes its tiers as `"standard: …"`, so the checker reads
`standard:` and stops with `invalid tier word`. A survey of 40 repository checkouts on p620 (2026-12-10) found that
case is small:

- `unsupported step format`: plans in the older step layout, in almost every repository, including 30 of this
  repository's own.
- `invalid tier word` (agent-mcp, nixarchy), `invalid reviewer` (nixoarchy-snowflake, nixarchy), `tier keys do not
  match steps` (agent-mcp, nixarchy), `invalid Done when row` (nixos, nixarchy-flux), `invalid tier entry`
  (nix-craftapps).

Agents in those repositories work to their own conventions; the panel should show their progress anyway.

## Proposed outcome

- **O1.** A plan whose tiers read `"standard: …"` or `"standard — …"` shows its steps and what is left in the
  panel (agent-mcp's `2026-12-10-98-herdr-app-mode.md`).
- **O2.** A plan that breaks a rule the panel does not need (reviewers, the tier list, the Done when table) still
  shows the steps it has; the parts the panel cannot read are left out, and the panel says one short line about
  what it skipped.
- **O3.** A plan whose steps the panel cannot find at all still shows the header and stage line, with one short
  line saying the steps could not be read, instead of the raw error alone.
- **O4.** This repository's CI gate is unchanged: `check_plan_evidence.py` without `--status-json` rejects exactly
  what it rejects today.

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

1. Should the older step layout (`unsupported step format`) be read too, or only plans in the current layout with
   field-level differences? Recommended: the current layout's field differences only (O1, O2), and the older
   layout gets O3's message; those plans are mostly finished.
