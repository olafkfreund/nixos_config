---
status: draft
issue: 3562
spec: spec/2026-12-10-3562-herdr-focus-request.md
tiers:
  1: "standard — a live probe on the owner's desktop that decides the mechanism; check is the urgent flag and focus"
  2: "light — one mod file under 40 lines; check is herdr-app check plus a test toast"
  3: "light — a Lua rule file and its require in one Nix file; check is the p620 build and the live rule"
  4: "light — documentation; check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review by a provider other than the implementer"
files:
  - home/development/herdr-app/mods/notify/main.js
  - home/development/herdr-app.nix
  - docs/applications/herdr.md
  - plan/2026-12-10-3562-herdr-focus-request.md
dependencies: []
---

# Plan: agents waiting for the owner ask Hyprland for attention

Approved decisions, carried from the spec:

- The `notify` mod asks for attention only for a toast whose action is `agent.focus` and whose agent
  (`agents()` by `terminal` address) has `status == "blocked"`; every toast still goes to `notify-send` as today.
- Attention = Hyprland's urgent flag: a window rule for class `herdr-app` sets `focus_on_activate = false` for that
  window only (the global `misc:focus_on_activate` stays `true`), and the mod makes Herdr ask to activate its own
  window, which Hyprland then marks urgent instead of focusing. No raise, no tab or agent switch.
- Rejected: focusing or `agent.focus`, the global option, a tag and border only (kept as fallback), a new watcher
  mod.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a blocked agent's toast marks the Herdr window urgent until focused | step 1 probe, then a test toast after the deploy: urgent flag set, bar marks the workspace, cleared on focus | post-merge |
| O2 focus is never taken | `hyprctl activewindow` unchanged across the step 1 probe and the post-deploy toast | pre-merge |
| O3 the notification and its Open keep working | a test toast after the deploy: notification shown, Open focuses the agent | post-merge |
| O4 other toasts do not mark the window | a toast for a `done` agent after the deploy leaves the urgent flag unset | post-merge |

## Steps

1. Live probe on p620, no repository change. Ask the owner through ai-mirror `control` (mode agent) for a 10 s
   window; add the rule at run time (`hyprctl eval` of the step 3 rule); focus another window
   (`hyprctl dispatch` focus by address); run each candidate that should make Herdr activate its own window: bare
   `herdr-app` (it "opens or raises the window"), then `herdr-app do app.show_all`; after each, read the Herdr
   window's urgent flag (Lua `window.urgent` through `hyprctl eval`, or `hyprctl clients`) and
   `hyprctl activewindow`; focus Herdr again and release control. Record the working command and its readings.
   → verify by one candidate leaving the urgent flag set and the active window unchanged. If none does, stop: the
   spec goes back to the owner with the tag-and-border fallback.
   Deps: none
   Traps: the owner's desktop: never type into their windows; give control back at the end even on failure.
2. `home/development/herdr-app/mods/notify/main.js:9-19`: import `agents` from `herdr`; when
   `p.action?.name === "agent.focus"` and `agents().find((a) => a.address === p.action.args?.terminal)?.status ===
   "blocked"`, also `exec` the step 1 command (detached, output discarded). Keep the `notify-send` script as it is.
   → verify by `herdr-app check home/development/herdr-app/mods/notify` → ok.
   Deps: 1
   Traps: `exec` takes a program and argv (no shell needed); the mod renders once per toast (`this.sent`).
3. `home/development/herdr-app.nix`: `home.file.".config/hypr/herdr-app-rules.lua".text` with
   `hl.window_rule({ name = "herdr-attention", match = { class = "^(herdr-app)$" }, focus_on_activate = false })`,
   and an activation entry that appends `pcall(require, "hypr.herdr-app-rules") -- managed by NixOS (#3562)` to
   `~/.config/hypr/hyprland.lua` once, as `modules/programs/agent-voice.nix:121-128` does for its file.
   → verify by `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds; after the deploy `hyprctl eval` shows the rule.
   Deps: 1
   Traps: append-only, inside `run` so a dry run changes nothing; `lib.hm.dag` from Home Manager's `lib`.
4. `docs/applications/herdr.md:401` (`notify` row) and the notify section: blocked agents mark the window urgent;
   the window rule and why the global option stays on.
   → verify by markdownlint → 0 issues.
   Deps: 2, 3
   Traps: line length 120.

## Post-merge

1. Announce on the bus; `just p620`, then `just deploy-via-p620 razer`; 0 failed units.
2. O1, O3, O4 with test toasts on p620 (`herdr-app do` or a real blocked agent), with the owner's OK for the focus
   change; tick them on #3562 and close it.

## Tests

- `herdr-app check home/development/herdr-app/mods/notify` → ok.
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `... razer` → build.

## Rollback

Revert the merge and deploy; remove the `pcall(require, "hypr.herdr-app-rules")` line from `hyprland.lua`.

## Deviations

None yet.

## Evidence

## Review triage
