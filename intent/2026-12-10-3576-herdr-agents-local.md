---
status: approved
issue: 3576
author: olafkfreund
---

# Intent: agents use the Herdr app's AGENTS.md with our setup's notes

## Problem

The Herdr app writes its agent guide to `~/.config/herdr-app/AGENTS.md` on every start, and our `herdr-app` skill
(Claude, Codex and agy) already points agents at it. The guide tells them to edit layouts, keys, mods and themes in
place, and to read `AGENTS.local.md` for the owner's notes on this setup. We have no such file. On p620 and razer,
herdr-app-sync manages most of those files from this repository and backs up and replaces any local edit on its next
run, so an agent that follows the guide loses its work, and it cannot tell our mods from upstream ones.

## Proposed outcome

- **O1.** `~/.config/herdr-app/AGENTS.local.md` exists on p620 and razer after a deploy, managed from this
  repository, and is not overwritten by the app.
- **O2.** It names every file herdr-app-sync manages (mods, layouts, themes, the merged `keys.json` and
  `settings.json`, the add-on installers) and says lasting changes to them go into the repository.
- **O3.** It says what an agent may change locally without losing it (its own new mods and layouts, keys
  `keys.json` does not set), and how to check an edit (`herdr-app check`, the `.error` files).
- **O4.** An agent asked to change the app in a Herdr session reads both files and makes the change in the right
  place: checked by asking one agent for a small change and reading what it edits.

## Affected users and systems

The owner and every agent working in the Herdr app on p620 and razer: `home/development/herdr-app.nix`,
`pkgs/herdr-app-sync`.

## Constraints

- The app's own `AGENTS.md` is not edited or replaced: the app rewrites it on every start.
- No store symlinks in the app home: the file is copied, as the sync does for everything else.
- Same deploy path as #3557: Home Manager on p620 and razer.

## Open questions

None.
