---
status: approved
issue: 3562
intent: intent/2026-12-10-3562-herdr-focus-request.md
---

# Spec: agents waiting for the owner ask Hyprland for attention

## Design

1. **Which toasts.** Herdr posts a toast when an agent needs the owner or finished unseen; our `notify` mod
   (`home/development/herdr-app/mods/notify/main.js`) receives each one. Its action is `agent.focus` with the
   agent's `terminal` address. The mod looks that address up in `agents()` (`herdr.d.ts`) and asks for attention
   only when its `status` is `blocked`. Every other toast is handled as today (O3, O4).
2. **How attention is asked.** Hyprland marks a window urgent when the window asks to be activated but may not take
   focus. Here `misc:focus_on_activate` is `true`, so an activation would take focus. A window rule for the Herdr
   window's class (`herdr-app`) sets `focus_on_activate = false` for that window only; its activation requests then
   mark it urgent, which the bar shows on its workspace, and Hyprland clears it when the window is focused (O1,
   O2). Other apps keep the global setting.
3. **Who activates the window.** The mod runs, through `exec`, the Herdr command that raises the existing window
   (found in plan step 1 among `herdr-app commands` and the bare `herdr-app` raise). That command only raises: it
   does not switch tab or agent (O2).
4. **Where the rule lives.** The window rule goes where this repository already keeps Hyprland window rules for
   our apps (found in plan step 1), on p620 and razer.

## Alternatives rejected

- **Raising or focusing the window, or `agent.focus`**: the owner chose the urgency hint (intent constraint).
- **`misc:focus_on_activate = false` globally**: every app's activation (a link opening the browser) would stop
  taking focus.
- **A tag and a border colour only**: marks the window but not its workspace in the bar, so O1 fails when Herdr is
  on another workspace. Kept as the fallback if step 1 finds no command that activates the window.
- **Watching `agents()` in a new mod**: the toast already arrives at the right moment, once per change.

## Risks

- Herdr may have no command that requests activation of its own window. Plan step 1 proves the mechanism live
  before anything else; without one, the spec goes back to the owner with the fallback.
- The rule must match only the Herdr window, not Herdr's other surfaces (popups are inside the window).

## Verification

- O1: with Herdr on another workspace, a test toast for a blocked agent → `hyprctl clients`/Lua `window.urgent`
  true for the Herdr window and the bar marks its workspace; focusing the window clears it.
- O2: `hyprctl activewindow` is unchanged across the toast; typing in the focused window continues.
- O3: the desktop notification still appears and its Open runs `agent.focus`.
- O4: a toast for a `done` agent leaves the window unmarked.
