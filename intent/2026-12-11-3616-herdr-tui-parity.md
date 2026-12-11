---
status: approved
issue: 3616
author: olafkfreund
---

# Intent: the herdr TUI with the same features as our herdr-app mods

## Problem

The owner works in herdr-app, the desktop app, with 16 mods in its layout. Its runtime has bugs we cannot fix
ourselves (Issue #3606): memory grows with uptime until input lags, and a full host task pool makes every mod fail.
The owner wants a fallback: the herdr TUI (`herdr`, 0.9.5), which runs the same agents and terminals.

Today the TUI lacks most of what the mods give. herdr-app mods are JavaScript inside herdr-app's own runtime, so the
TUI cannot load them. The TUI has its own plugin system instead: panes that run a command, palette actions, and link
handlers (`home/development/herdr-plugins/plan-progress/herdr-plugin.toml`). Eleven plugins are installed already,
including a TUI version of plan-progress.

## Proposed outcome

- **O1.** Every mod in the owner's herdr-app layout has a recorded decision: covered by a TUI built-in, covered by an
  installed plugin, rebuilt as our own TUI plugin, or dropped with the owner's agreement.
- **O2.** Each mod marked "rebuilt" works in the TUI on p620: it shows the same information as the herdr-app mod, for
  the focused pane's repository, and the owner can do its main actions (open an issue or run in the browser, open a
  plan, and so on).
- **O3.** The TUI plugins are installed by Home Manager on p620 and razer, like plan-progress, not by hand.
- **O4.** The owner can switch between herdr-app and the TUI on the same day without losing terminals or agents: both
  attach to the same sessions.
- **O5.** The docs (`docs/applications/herdr.md`) have a table: each herdr-app mod and its TUI counterpart.

## Affected users and systems

- The owner, on p620 and razer. p510 runs herdr too, but changes there need the owner's OK first.
- `home/development/herdr.nix`, `home/development/herdr-plugins/`, `docs/applications/herdr.md`.
- herdr-app and its mods are not changed.

## Constraints

- Upstream herdr and its plugins are not forked or patched; we add our own plugins.
- Plugins must be packaged by Nix with their own `PATH`, as plan-progress is (herdr runs plugin commands with a
  minimal one).
- No secrets in plugin code; `gh` and `glab` use their existing logins.
- A TUI plugin must not poll so hard it causes its own lag: no sub-second loops.
- p510: no build or deploy without the owner's OK.

## Open questions

- Which mods does the owner use daily? Those come first. A first guess, from the layout: spaces, freund-agents,
  issues, actions, plan-progress, reviewer, gitview.
- Is a pane per feature acceptable in the TUI, given there is no sidebar of stacked panels like herdr-app's?
- Should `reviewer` be rebuilt, or is the installed `persiyanov.reviewr` plugin enough?
