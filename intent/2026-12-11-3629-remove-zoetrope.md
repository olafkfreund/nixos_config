---
status: approved
issue: 3629
author: olafkfreund
---

# Intent: remove the zoetrope plugin

## Problem

zoetrope draws an agent session as a live flow graph. The owner will not use it, but the flake still builds and
installs it everywhere herdr runs:

- `pkgs/zoetrope/` packages it, and `pkgs/default.nix` exposes it as `customPkgs.zoetrope`.
- `home/development/herdr.nix` links it into herdr as `nixarchy.zoetrope`, with an activation step and two keys
  (`prefix+shift+z`, `prefix+alt+z`).
- herdr-app opens the `zoe` binary from two keys (`ctrl-shift-y`, `ctrl-alt-shift-y` in
  `home/development/herdr-app.nix`) and from the "Graph" button on the "Task subagents" row in the freund-agents mod
  (`home/development/herdr-app/mods/freund-agents/main.js`).
- `docs/applications/herdr.md` describes it as installed.

The `zoe` these herdr-app paths run is not the Nix package. It is `~/.cargo/bin/zoe`, which the GitHub copy of the
plugin (`furkankly.zoetrope`) built on install. That copy was uninstalled by hand on p620 on 2026-12-11, but its binary
is still there.

## Proposed outcome

- **O1.** After a switch, `herdr plugin list` on p620 and razer shows no zoetrope plugin.
- **O2.** No file in the flake mentions zoetrope or `zoe`, except the intent, spec and plan history, and
  `customPkgs.zoetrope` no longer exists.
- **O3.** No herdr or herdr-app key, and no button, opens zoetrope. The "Task subagents: N" count stays, without its
  "Graph" button.
- **O4.** `docs/applications/herdr.md` no longer lists zoetrope as installed or bound, and its two page links still
  resolve.
- **O5.** `~/.cargo/bin/zoe` is gone on p620.

## Affected users and systems

- Hosts with the herdr modules: p620 and razer. p510 only if it imports them; the spec checks.
- Files: `pkgs/zoetrope/`, `pkgs/default.nix`, `home/development/herdr.nix`, `home/development/herdr-app.nix`,
  `home/development/herdr-app/mods/freund-agents/main.js`, `docs/applications/herdr.md`.

## Constraints

- Removing the `xdg.configFile` link leaves herdr's registry pointing at a missing manifest. The plugin has to be
  unlinked (`herdr plugin unlink nixarchy.zoetrope`) on each host, either by a one-off step after the deploy or by the
  activation script.
- `~/.cargo/bin/zoe` is outside Nix. Removing it is a manual step after the merge.
- p510 is never built or deployed without the owner's OK.
- Docs nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` need no edit.

## Open questions

1. Unlink by hand once per host after the deploy, or add a temporary activation step that runs
   `herdr plugin unlink nixarchy.zoetrope` when it is still registered? The default is by hand: two hosts and no new
   code.
2. Keep the "Task subagents: N" count line in freund-agents once its Graph button is gone? The default is to keep it,
   because the count is useful on its own.
