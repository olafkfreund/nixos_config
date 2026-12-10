---
status: approved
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
| O2 focus is never taken | step 1 probe, then the post-deploy toast: `hyprctl activewindow` and Herdr's selected tab and pane unchanged before Open is clicked; typing in the focused window continues | post-merge |
| O3 the notification and its Open keep working | a test toast after the deploy: notification shown, Open focuses the agent | post-merge |
| O4 other toasts do not mark the window | a toast for a `done` agent after the deploy leaves the urgent flag unset | post-merge |

## Steps

1. Live probe on p620, no repository change. Ask the owner through ai-mirror `control` (mode agent) for about 30 s.
   Record the active window and `herdr-app status` (`tab`, `focused_pane`). Add the step 3 rule at run time
   (`hyprctl eval`). Move focus to a window on another workspace, so Herdr is unfocused and not urgent
   (`hl.get_urgent_window()` through `hyprctl eval` returns nothing). Run the candidate
   `HERDR_APP_SYNC_RUNNING=1 herdr-app` (the window launch path without `hc-core-ensure` and the 60 s sync,
   `pkgs/herdr-app/default.nix:37-46`; `app.show_all` is macOS only). Within 3 s read: the urgent window's address
   (must be Herdr's, a fresh transition), the active window (unchanged), Herdr's `tab` and `focused_pane`
   (unchanged). Focus Herdr and check the urgency clears. Clean up on success and failure alike: `hyprctl reload`
   (drops the run-time rule), restore the recorded active window, release control.
   → verify by the readings above. If the candidate does not mark Herdr urgent, stop: the spec goes back to the
   owner with the tag-and-border fallback.
   Deps: none
   Traps: the owner's desktop: never type into their windows; release control at the end even on failure.
2. `home/development/herdr-app/mods/notify/main.js` (import at line 4, render at lines 10-19): import `agents`;
   when
   `p.action?.name === "agent.focus"` and `agents().find((a) => a.address === p.action.args?.terminal)?.status ===
   "blocked"`, also `exec` the step 1 command (`env HERDR_APP_SYNC_RUNNING=1 herdr-app`, detached, output
   discarded). Keep the `notify-send` script as it is.
   → verify by `herdr-app check home/development/herdr-app/mods/notify` → ok.
   Deps: 1
   Traps: `exec` takes a program and argv (no shell needed); the mod renders once per toast (`this.sent`).
3. `home/development/herdr-app.nix` (the Home Manager block, lines 155-163):
   `home.file.".config/hypr/herdr-app-rules.lua".text` with
   `hl.window_rule({ name = "herdr-attention", match = { class = "^(herdr-app)$" }, focus_on_activate = false })`,
   and an activation entry that appends `pcall(require, "hypr.herdr-app-rules") -- managed by NixOS (#3562)` to
   `~/.config/hypr/hyprland.lua` once, as `modules/programs/agent-voice.nix:121-128` does for its file.
   → verify by `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds; after the deploy and a clean `hyprctl reload`,
   the rule is active (the post-merge toast check), proving the `require` line and not a run-time rule.
   Deps: 1
   Traps: append-only, inside `run` so a dry run changes nothing; `lib.hm.dag` from Home Manager's `lib`.
4. `docs/applications/herdr.md:401` (the Herdr app's `notify` mod row) and one paragraph after that table: blocked
   agents mark the window urgent; the window rule and why the global option stays on. The TUI's `[ui.toast]` prose
   (lines 344-345) is not about the app and stays.
   → verify by markdownlint → 0 issues.
   Deps: 2, 3
   Traps: line length 120.

## Post-merge

1. Announce on the bus; `just p620`, then `just deploy-via-p620 razer`; 0 failed units.
2. After a clean `hyprctl reload`, O1, O2, O3 and O4 with test toasts on p620 (a real blocked agent, and a `done`
   one), with the owner's OK for the focus change; tick them on #3562 and close it.

## Tests

- `herdr-app check home/development/herdr-app/mods/notify` → ok.
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `... razer` → build.

## Rollback

Revert the merge and deploy; remove the `pcall(require, "hypr.herdr-app-rules")` line from `hyprland.lua`.

## Deviations

- Step 1: Hyprland's Lua config takes `hl.dispatch(hl.dsp.focus({ window = "address:..." }))` to move focus, and
  `hyprctl eval` prints only `ok`, so the probe wrote `hl.get_urgent_window()` to a file to read it.
- Step 3: the `require` line goes into `~/.config/hypr/bindings.lua`, not `hyprland.lua`: every other managed Lua
  file (gog, meet, ai-mirror, agent-voice) is loaded from there.
  Rollback removes the `pcall(require, "hypr.herdr-app-rules")` line from `bindings.lua` accordingly.
- Step 2: the mod runs the raise through `sh -c '... &'`, detached, so a slow raise never holds the toast.

## Evidence

- 1: `HERDR_APP_SYNC_RUNNING=1 herdr-app` → with run-time rule, Herdr unfocused: urgent = Herdr, active window unchanged
- 1: `herdr-app status` → tab and focused_pane unchanged across the raise; urgency cleared when Herdr focused
- 2: 04d1b4e4a
- 2: `herdr-app check home/development/herdr-app/mods/notify` → check passed
- 3: 04d1b4e4a
- 3: `nix build <p620 home-manager home.path>` → builds; herdr-app-rules.lua holds the herdr-attention rule
- 4: 04d1b4e4a
- 4: `npx markdownlint-cli2 docs/applications/herdr.md` → 0 issues

- 4: bd45ace06
- 3: `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds
- 3: `AGENT_BUS_ANNOUNCED=1 just test-host razer` → builds

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] O2 marked pre-merge but proven after the deploy => fixed (71ffdd5a9)
- codex-plan r1 F2 [blocker] the probe can pick the wrong command, no fresh urgency => fixed (71ffdd5a9)
- codex-plan r1 F3 the probe leaves its run-time rule and focus behind => fixed (71ffdd5a9)
- codex-plan r1 F4 line references for main.js, herdr-app.nix and the docs => fixed (71ffdd5a9)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] no recorded p620 and razer host builds => fixed (bd45ace06)
- codex-diff r1 F2 without bindings.lua the rule is not loaded => rejected: every switch re-adds it; both hosts have it
- codex-diff r1 F3 rollback names hyprland.lua, not bindings.lua => fixed (bd45ace06)
- codex-diff r1 F4 evidence landed one commit after its step => rejected: same push, written right after by the helper
- codex-diff r1 F5 the docs table row is 153 characters => fixed (bd45ace06)
