---
status: approved
issue: 3557
author: olafkfreund
---

# Intent: herdr-nvim and herdr-gitview in the Herdr app on p620 and razer

## Problem

Two third-party add-ons for the Herdr desktop app would help review what agents change, without leaving Herdr:

- [herdr-nvim](https://github.com/ChmaraX/herdr-nvim) (MIT, v1.4.0): a Files panel with a persistent nvim per tab, a
  picker of the files the agent touched, and code annotations sent to an agent.
- [herdr-gitview](https://github.com/ChmaraX/herdr-gitview) (MIT, v0.7.0): a git panel with diffs, stage, discard,
  commit, history, and review notes sent to an agent. With herdr-nvim installed, Enter opens the file in that nvim.

Each ships a Rust binary plus herdr-app mods, and installs with `curl … | sh -s -- --app`. That installer downloads a
release tarball into `~/.local/share` and edits `~/.config/herdr-app`: it adds mods and keys and rewrites the layout.
Here, `~/.config/herdr-app` is filled by `herdr-app-sync` from the store (`home/development/herdr-app.nix`): our own
mods, the `freund` layout and `keys.json`. A hand-run installer would be overwritten or would fight the sync, and would
not reach a rebuilt host.

## Proposed outcome

- **O1.** On p620 and razer, after a deploy, the Herdr app lists the herdr-nvim and gitview mods as installed, from
  the Nix store, with no installer run by hand.
- **O2.** In a Herdr tab on a git repository, the Files button opens the file tree with nvim beside it, and picking a
  file opens it in that nvim.
- **O3.** In the same tab, the gitview panel lists the repo's changed files and shows a file's diff; Enter on a diff
  line opens the file in herdr-nvim's nvim.
- **O4.** Our existing mods, keys and `freund` layout still work: no key the sync sets is lost, and the panels we
  already have still open.

## Affected users and systems

- p620 and razer, the owner's Herdr app (`herdr-app` 0.1.18; both add-ons need 0.1.11 or later).
- `home/development/herdr-app.nix`, the `freund` layout and `keys.json` it syncs, and new packages for the two
  binaries.
- nvim (0.12.7 here; herdr-nvim needs 0.10 or later) is already installed.
- p510 is not touched.

## Constraints

- Declarative: binaries and mods come from the Nix store through `herdr-app-sync`. No `curl | sh`, no download into
  `~/.local/share` at runtime.
- Pinned versions with hashes; build from source or fetch the release tarball checked against its hash.
- Our own mods and keys win where an add-on's default key collides.
- p510 needs the owner's OK and is out of scope.

## Open questions

1. gitview takes over the layout's Changes panel. Ours (`freund.json`) currently shows the stock `changes` mod there.
   Replace it with gitview, or keep the stock panel and open gitview only in its own tab (`cmd-g`)?
2. Herdr app only, or the herdr TUI plugins of both too (`herdr plugin install ChmaraX/…`)?
