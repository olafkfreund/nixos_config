---
status: approved
issue: 3562
author: olafkfreund
---

# Intent: agents waiting for the owner ask Hyprland for attention

## Problem

When an agent in the Herdr app is waiting for approval or asks the owner something (state `blocked`), the only signal
is a desktop notification from our `notify` mod (`home/development/herdr-app/mods/notify/main.js`), with an **Open**
button. Nothing marks the Herdr window or its workspace, so a waiting agent goes unnoticed when the owner works in
another window or workspace, or when the notification has timed out.

## Proposed outcome

- **O1.** When an agent in the Herdr app becomes `blocked`, Hyprland marks the Herdr window urgent, so the window
  and its workspace are highlighted in the bar, until the owner focuses the window.
- **O2.** Focus is never taken: the owner's current window keeps keyboard focus, and typing is not interrupted.
- **O3.** The existing notification and its **Open** button (which jumps to the waiting agent) keep working.
- **O4.** Toasts that are not about a waiting agent (an agent finished, an error) do not mark the window urgent.

## Affected users and systems

The owner, on p620 and razer (the hosts with the Herdr app). The `notify` mod; possibly the Omarchy bar's urgent
workspace style.

## Constraints

- No auto-focus or tab switch: the owner chose the urgency hint (2026-12-10).
- Herdr app only; the herdr TUI is out of scope.
- Hyprland only (both hosts run it); no new daemon or service.

## Open questions

None. The owner picked the urgency hint over raising the window or switching tabs.
