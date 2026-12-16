---
status: approved
issue: 3781
tiers:
  1: "light — one pinned source, one managed-mod entry and one key in one file, checked by herdr-app check and a build"
reviewers:
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3781-herdr-project-finder.md
  - home/development/herdr-app.nix
dependencies:
  - home/development/herdr-app.nix  # adds a pinned fetchFromGitHub source
---

# Plan: add the project-finder herdr-app mod on p620 and razer

## Why

The owner asked for three community herdr-app mods and herdr-web-browser on p620
and razer. Of the three mods:

- **agent-usage** is already installed: it is one of the 18 Power Tools mods (#3626).
- **spotify-mini** stays out: it is macOS-only (`osascript`, Core Graphics, System
  Events), as #3626 found; upstream rev 5b698f57 is unchanged on that.
- **project-finder** is new: this plan.

herdr-web-browser is a Rust program with a downloaded Chrome and a login import,
so it has its own issue (#3782).

## Proposed outcome

- **O1.** On p620 and razer, herdr-app has the project-finder mod (fuzzy-pick git
  repos and worktrees, open them as spaces), opened from the command palette or
  `ctrl-shift-j`.

## Design

`home/development/herdr-app.nix`, the same way as the other pinned community mods
(`issues`, `gitlab`, `terminal-ids`):

- `projectFinder = pkgs.fetchFromGitHub`: owner `mike-bronner`, repo `herdr-extensions`,
  rev `8944edd77c3ec02df010602b819dfdee5d7998db`.
- `managed.mods` gains `"project-finder"`; the sync source gains
  `{ name = "mods/project-finder"; path = "${projectFinder}/project-finder/mods/project-finder"; }`.
- Only the app mod is used. The folder's Rust TUI plugin is for the herdr terminal
  app, which this setup does not need for this.
- Key: upstream's `cmd-shift-o` is a macOS key, and `ctrl-shift-o` is bound to
  `pane.split:right`. `ourKeys.global."ctrl-shift-j" = "mod.open:project-finder"`,
  which is free.

Reviewed at that rev (962 lines of JS): it runs `sh -c` with its own
home-folder script and `test -d` on the chosen machine, reads its own `mod.json`
and the app's `settings.json`, and makes no network calls.

Rejected:

- Upstream's installer or copying by hand: herdr-app-sync owns
  `~/.config/herdr-app` and would not track it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 project-finder is in herdr-app on p620 and razer | `herdr-app check` of the built mod folder passes; p620 and razer toplevels build; the generated AGENTS.local.md lists `project-finder` and `ctrl-shift-j` | pre-merge |

## Steps

1. `home/development/herdr-app.nix`: add the `projectFinder` source (near
   `terminalIds`), `"project-finder"` to `managed.mods`, its line in `source`, and
   `"ctrl-shift-j"` in `ourKeys.global`. → verify by building p620's toplevel,
   running `herdr-app check` on a writable copy of the mod folder from the store,
   and reading the built AGENTS.local.md.
   Deps: none
   Traps: get the hash from a build with `lib.fakeHash` first; `herdr-app check`
   writes into the folder, so copy it out of the store first.
   Skills: none

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`).
2. On p620: `herdr-app status` shows no error for project-finder, and
   `ctrl-shift-j` opens it.

## Tests

- `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → rc 0
- `herdr-app check <copy of mods/project-finder>` → passes

## Rollback

Revert the commit and deploy, then delete `~/.config/herdr-app/mods/project-finder`
if it is still there (herdr-app-sync is not shown to remove mods it stops listing).

## Deviations

- Design said the mod runs only `sh` and `test -d`. It also runs `find`, `stat` and `awk` (discover.js) on
  the chosen machine to list repos; still no network. The code comment says so (codex-diff r1 F2).

## Evidence

- 1: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → rc 0
- 1: `herdr-app check <writable copy of project-finder/mods/project-finder at 8944edd7>` → Check passed
- O1: `nix build .#nixosConfigurations.razer.config.system.build.toplevel` → rc 0
- O1: `grep -n "project-finder\|ctrl-shift-j" <AGENTS.local.md in p620's closure>` → 64: project-finder, 122: ctrl-shift-j

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 the razer toplevel build is not in the evidence => fixed (razer build recorded under O1)
- codex-diff r1 F2 the mod also runs find, stat and awk => fixed (comment and Deviations)
