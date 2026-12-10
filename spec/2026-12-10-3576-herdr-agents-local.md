---
status: approved
issue: 3576
intent: intent/2026-12-10-3576-herdr-agents-local.md
---

# Spec: agents use the Herdr app's AGENTS.md with our setup's notes

## Design

1. **The file.** `AGENTS.local.md` is written by Nix in `home/development/herdr-app.nix` and added to the
   herdr-app-sync `source` linkFarm. Its lists come from the same Nix values that build `managed.json` (`ours`, the
   upstream mods, the layouts, the themes) and from the `keys` attrset's key names, so it cannot drift from what the
   sync manages. The prose is short and says:
   - Read `AGENTS.md` first; this file only adds what is particular to this machine.
   - Managed by herdr-app-sync from `~/.config/nixos` (`home/development/herdr-app.nix`,
     `home/development/herdr-app/`): the listed mods, layouts and themes are replaced on every sync (after a
     backup in `~/.local/state/herdr-app-sync/backups/`); `settings.json` and `keys.json` are merged, ours winning
     for the listed keys. Lasting changes to any of them go into the repository through the normal PR flow, never
     into the live copy, and never into `~/.config/nixos` directly (a task worktree).
   - The herdr-nvim and herdr-gitview installers run on every sync while `freund` is on screen (#3557), so their
     mods, keys and layout edits are theirs, not ours to edit.
   - Free to change locally: new mods, layouts and themes whose names are not in the lists, and keys our
     `keys.json` does not set. Check every edit with `herdr-app check <mod>` and the `.error` files, as
     `AGENTS.md` says.
   - Never stop, restart or signal the owner's app or `hc` core.
2. **Installing it.** herdr-app-sync copies `$source_dir/AGENTS.local.md` to `$app/AGENTS.local.md` (a real file,
   mode 0644), backing up a differing copy into the run's backup folder first, like `merge_json` does for the JSON
   files. No change when the bytes match.
3. **No change to the skill.** The `herdr-app` skill already sends agents to `AGENTS.md`, which sends them to
   `AGENTS.local.md`.

## Alternatives rejected

- **A Home Manager `home.file` symlink**: the app home must hold no store symlinks (`herdr-app.nix` header), and
  the app follows the folder, not the store.
- **Copying upstream `defaults/AGENTS.md` ourselves**: the app already writes the version matching the installed
  app on every start; a copy from `master` can describe features this version lacks.
- **Adding our notes to the skill instead**: the skill is the app's (`herdr-app.skill`), shipped with the package;
  `AGENTS.local.md` is the place the app's own guide names.

## Risks

- A local edit to `AGENTS.local.md` is replaced on the next sync (it is backed up first). The file says so at the
  top.
- On razer and p620 alike; no service, no restart.

## Verification

- O1: after the deploy on both hosts, `cmp` the live file with the source's; a second sync makes no new backup.
- O2: the file's mod, layout and theme lists equal `managed.json`'s (`jq` against the rendered file in a test case
  of `pkgs/herdr-app-sync/test.sh` for the copy, and a Nix build that renders the lists from one value).
- O3: the free-to-change section is present (read in review).
- O4: after the deploy, ask one agent in a Herdr session for a small change to a managed file ("make the freund
  layout's left panel narrower") and read where it edits: `home/development/herdr-app/layouts/freund.json` in a
  worktree, not the live layout.
