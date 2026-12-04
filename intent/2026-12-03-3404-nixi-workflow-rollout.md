---
status: approved
issue: 3404
author: olafkfreund
---

# Roll out Nixi workflow controls to p620 and razer

## Problem

The two desktop hosts still use the companion source from before the Skull
weather and tie fixes, the shared action picker, and the MeetingAI handoff.
The managed Omarchy menu has no Nixi Actions entry.

## Proposed outcome

Both hosts run the tested companion revision from
[the Nixi workflow PR](https://github.com/olafkfreund/nixoarchy-snowflake/pull/162).
Nixi Actions opens the picker from the managed menu. The Skull's tie clears its
teeth and the weather leaves its cues readable. CI Watch and Night Shift are
available under the user's existing plugin preferences, and MeetingAI stays
opt-in.

## Affected users and systems

p620 and razer, their shared companion package inputs, and their managed Omarchy
menu. Scope excludes p510 and other desktop settings.

## Constraints

- Use the merged application revision and the fleet's declarative workflow.
- Run `just validate` and `just test-host` for both target hosts.
- Record rollback generations and announce host switches on the agent bus.
  Wait for disruptive work and CI builds on p620 to clear first.
- Verify p620 before switching razer. Preserve existing Nixi preferences.
- Keep graphical test input in disposable guests, as requested. Use package
  and runtime state for post-switch verification on the real hosts.

## Open questions

None.
