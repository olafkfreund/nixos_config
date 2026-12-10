---
status: approved
issue: 3576
spec: spec/2026-12-10-3576-herdr-agents-local.md
tiers:
  1: "standard — new Nix value and rendered text in one file; check is the build plus jq on the rendered file"
  2: "standard — new branch in herdr-app-sync; regression check is test.sh with a new case"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review by a provider other than the implementer"
files:
  - home/development/herdr-app.nix
  - pkgs/herdr-app-sync/herdr-app-sync.sh
  - pkgs/herdr-app-sync/test.sh
  - plan/2026-12-10-3576-herdr-agents-local.md
dependencies: []
---

# Plan: agents use the Herdr app's AGENTS.md with our setup's notes

Approved decisions, carried from the spec:

- The Herdr app writes `~/.config/herdr-app/AGENTS.md` on every start and tells agents to read `AGENTS.local.md` in
  the same folder; we add that file. The app's own `AGENTS.md` and the `herdr-app` skill are not touched.
- `AGENTS.local.md` is rendered in `home/development/herdr-app.nix` from the same values that build `managed.json`
  and from the `keys` attrset, so its lists cannot drift. In this order it says:
  - at the top: this file is managed too, a local edit is backed up and replaced on the next sync;
  - read `AGENTS.md` first, this file only adds what is particular to this machine;
  - herdr-app-sync manages, from `home/development/herdr-app.nix` and `home/development/herdr-app/` in
    `~/.config/nixos`: the listed mods, layouts and themes, replaced on every sync after a backup in
    `~/.local/state/herdr-app-sync/backups/`; `settings.json` and `keys.json` merged, ours winning for the listed
    keys (per section);
  - lasting changes to any of them go into the repository through a task worktree and a PR, never into the live
    copy and never into `~/.config/nixos` itself;
  - the herdr-nvim and herdr-gitview installers run on every sync while `freund` is on screen and own their mods,
    keys and layout edits;
  - free to change locally: new mods, layouts and themes whose names are not listed, keys we do not set; check
    every edit with `herdr-app check <mod>` and the `.error` files;
  - never stop, restart or signal the owner's app or `hc` core.
- herdr-app-sync copies it as a real 0644 file, backing up a differing copy first; no change when identical.
- Rejected: a Home Manager symlink (no store symlinks in the app home), copying upstream `AGENTS.md` (the app
  writes the right version), changing the skill (the app's own guide names `AGENTS.local.md`).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the file exists on p620 and razer after a deploy, managed from this repository, not overwritten by the app | `cmp` of the live file with the sync source on both hosts after an app restart by the owner; a second sync adds no `AGENTS.local.md` backup; the app's own AGENTS.md says Herdr never writes it | post-merge |
| O2 it names every managed file and says lasting changes go into the repository | step 1's exact list comparison against `managed.json` and `keys.json`, and `grep` for the merged files, both installers and the worktree and PR rule | pre-merge |
| O3 it says what may change locally and how to check an edit | reading the rendered file | pre-merge |
| O4 an agent asked to change the app reads both guides and edits the right place | a Herdr-session agent asked to narrow freund's left panel: its transcript shows it read `AGENTS.md` and `AGENTS.local.md`, and it edits the repository's freund.json in a worktree | post-merge |

## Steps

1. `home/development/herdr-app.nix:144-150`: move the `managed.json` attrset into a `let` value `managed`, used by
   `managed.json` as before, and add `agentsLocal = pkgs.writeText "AGENTS.local.md" ...` rendering the prose above
   with `managed.mods`, `managed.layouts`, `managed.themes` and the `keys` sections' key names
   (`lib.concatMapStringsSep`), one list per kind under its own heading (`### Mods`, `### Layouts`, `### Themes`,
   `### Keys: <section>`), one `` - `name` `` item per line. Add
   `{ name = "AGENTS.local.md"; path = agentsLocal; }` to the `source` linkFarm.
   → verify by building the sync source for p620; for each kind, the names under its heading (`awk` between
   headings) sorted equal `jq -r '.<kind>[]' managed.json` sorted, and each `### Keys: <section>` list equals
   `jq -r '.<section> | keys[]' keys.json`; `grep` finds `settings.json`, `keys.json`, `herdr-nvim`,
   `herdr-gitview`, `worktree` and `PR`; markdownlint on the rendered file → 0 issues.
   Deps: none
   Traps: line length 120 in the rendered markdown too; Nix `''` strings need `''$` for a literal `$`.
2. `pkgs/herdr-app-sync/herdr-app-sync.sh` (after `merge_json keys.json`, line 181) and `pkgs/herdr-app-sync/test.sh`:
   a `copy_file AGENTS.local.md` that returns when the source lacks it; does nothing only when the destination is a
   regular file (not a symlink), mode 0644 and `cmp -s` equal; otherwise backs up an existing copy (a symlink is
   backed up as itself, `cp -P`) to `$backup/` (logging `backup:`) and installs the source with `install -m 0644`
   to a temporary file and `mv`. The test (at the end, before the `outside/sentinel` checks, so earlier backup
   counts hold) adds a source file and
   checks a regular 0644 copy with equal bytes; edits the live copy, runs again and checks it is restored and the
   one new `AGENTS.local.md` backup holds the edit; replaces it with a symlink to the source, runs and checks a
   regular file again; chmods it 0600, runs and checks 0644; runs once more and checks no new backup.
   → verify by `bash pkgs/herdr-app-sync/test.sh <built sync>` → passes; red before the change.
   Deps: none
   Traps: the sync always exits 0; keep `|| log "sync failed: AGENTS.local.md"`.

## Post-merge

1. Announce on the bus; deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`); 0 failed units.
2. O1 on both hosts; O4 with one agent in a Herdr session; tick the outcomes on #3576 and close it.

## Tests

- `bash pkgs/herdr-app-sync/test.sh <built sync>` → passes (also the package check).
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `... razer` → build.

## Rollback

Revert the merge and deploy; the live `AGENTS.local.md` stays until removed by hand (harmless).

## Deviations

- Step 1: the file also lists the settings we own (`theme`, `sounds.enabled`, from one `settings` value), so
  "free to change" is correct for settings too (Codex diff review r1).

## Evidence

- 1: a9f546f0a
- 1: `nix build <p620 herdr-app-sync source>` → builds; AGENTS.local.md passes markdownlint
- 1: `awk heading lists in AGENTS.local.md vs jq on managed.json and keys.json` → mods, layouts, themes, keys equal
- O2: `grep -q settings.json keys.json herdr-nvim herdr-gitview worktree PR AGENTS.local.md` → all found
- O3: `sed -n "/Free to change here/,/Managed names/p" AGENTS.local.md` → new names, unset keys, herdr-app check

- 2: 9282d956a
- 2: `bash pkgs/herdr-app-sync/test.sh <built sync>` → passes: copy, edit, symlink and 0600 restored, backup holds the edit
- 2 red: `bash pkgs/herdr-app-sync/test.sh <sync before 9282d956a>` → exit 1, no AGENTS.local.md copy
- 2: `nix build <p620 home-manager home.path>` → builds, herdr-app-sync check passes

- 2: c166fc35f
- 2: `bash pkgs/herdr-app-sync/test.sh <built sync>` → passes, incl. a symlink to a directory left empty
- 1: `sed -n "/### Settings/,/### Keys/p" AGENTS.local.md` → sounds.enabled and theme, equal to settings.json
- 2: `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds
- 2: `AGENT_BUS_ANNOUNCED=1 just test-host razer` → builds

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] O2's grep check passes with a missing or extra name => fixed (d4af44b9b)
- codex-plan r1 F2 [blocker] O1 does not observe app startup or count only this file's backups => fixed (d4af44b9b)
- codex-plan r1 F3 [blocker] the no-op keeps a store symlink or a 0600 file => fixed (d4af44b9b)
- codex-plan r1 F4 O4 dropped "reads both guides" => fixed (d4af44b9b)
- codex-plan r1 F5 rendering omits spec details (paths, backups, freund condition, top warning) => fixed (d4af44b9b)
- codex-plan r1 F6 step 2 names no test insertion point => fixed (d4af44b9b)
- codex-diff r1: 2 findings
- codex-diff r1 F1 a symlink to a directory survives and fills the directory (mv without -T) => fixed (c166fc35f)
- codex-diff r1 F2 the guide says other settings stay, but theme and sounds.enabled are ours => fixed (c166fc35f)
