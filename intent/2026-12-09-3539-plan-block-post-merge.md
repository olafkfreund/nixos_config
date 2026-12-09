---
status: approved
issue: 3539
author: olafkfreund
---

# Intent: herdr-app Plan block shows post-merge outcomes as pending until proven

## Problem

The herdr-app Plan block (#3519) marks a Done-when outcome that is checked after merge as done (✓) as soon as the
plan has any Evidence line for it. The artifact workflow says an early Evidence line does not close a post-merge
outcome, and `scripts/check_plan_evidence.py` treats it that way. The block therefore claims work is proven when it
is not, which is the opposite of what the view is for.

The herdr TUI pane (#3535) had the same bug and was fixed in its review. The desktop block still has it, in
`home/development/herdr-app/mods/plan-progress/rows.js`.

## Proposed outcome

- **O1.** In the herdr-app Plan block, an outcome whose `When` is `post-merge` shows "after merge" whether or not it
  has Evidence lines; a pre-merge outcome with Evidence shows ✓, and one without shows ○.
- **O2.** On p620 after the deploy, a plan with an early Evidence line for a post-merge outcome shows that outcome as
  "after merge" in the Plan block.

## Affected users and systems

- The owner's herdr-app window on p620 and razer.
- `home/development/herdr-app/mods/plan-progress/rows.js`.
- p510 is not affected.

## Constraints

- Match `check_plan_evidence.py` and the TUI pane: `post-merge` is tested before Evidence.
- No other change to the block's rows, text or layout.
- p510: no build or deploy.

## Open questions

None.
