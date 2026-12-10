---
status: draft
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
  and from the `keys` attrset, so its lists cannot drift. It says: read `AGENTS.md` first; what herdr-app-sync
  manages (mods, layouts, themes replaced after a backup; `settings.json` and `keys.json` merged, ours winning);
  lasting changes go into the repository through a task worktree and PR, never into the live copy or
  `~/.config/nixos`; the herdr-nvim and herdr-gitview installers own their mods, keys and layout edits; what is
  free to change locally (new names, keys we do not set), checked with `herdr-app check` and the `.error` files;
  never stop or signal the owner's app or `hc` core; local edits to this file are replaced too.
- herdr-app-sync copies it as a real 0644 file, backing up a differing copy first; no change when identical.
- Rejected: a Home Manager symlink (no store symlinks in the app home), copying upstream `AGENTS.md` (the app
  writes the right version), changing the skill (the app's own guide names `AGENTS.local.md`).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the file exists on p620 and razer after a deploy, managed from this repository, not overwritten by the app | `cmp` of the live file with the sync source on both hosts; a second sync makes no new backup | post-merge |
| O2 it names every managed mod, layout, theme, the merged JSON files and the add-on installers | jq on the rendered file's lists against `managed.json` in the same build | pre-merge |
| O3 it says what may change locally and how to check an edit | reading the rendered file | pre-merge |
| O4 an agent asked to change the app edits the right place | a Herdr-session agent asked to narrow freund's left panel edits the repository's freund.json in a worktree | post-merge |

## Steps

1. `home/development/herdr-app.nix:144-150`: move the `managed.json` attrset into a `let` value `managed`, used by
   `managed.json` as before, and add `agentsLocal = pkgs.writeText "AGENTS.local.md" ...` rendering the prose above
   with `managed.mods`, `managed.layouts`, `managed.themes` and the `keys` sections' key names
   (`lib.concatMapStringsSep`), one list item per name in backticks. Add
   `{ name = "AGENTS.local.md"; path = agentsLocal; }` to the `source` linkFarm.
   → verify by building the sync source for p620 and
   `grep -c` of every `managed.json` mod, layout and theme in `AGENTS.local.md` → each found; a markdownlint run on
   the rendered file → 0 issues.
   Deps: none
   Traps: line length 120 in the rendered markdown too; Nix `''` strings need `''$` for a literal `$`.
2. `pkgs/herdr-app-sync/herdr-app-sync.sh` (after `merge_json keys.json`, line 181) and `pkgs/herdr-app-sync/test.sh`:
   a `copy_file AGENTS.local.md` that returns when the source lacks it, does nothing when `cmp -s` matches,
   otherwise backs up an existing copy to `$backup/` (logging `backup:`) and installs the source with
   `install -m 0644` through a temporary file and `mv`. The test adds a source file, checks the copy, edits the live
   copy, runs again and checks it is restored with one new backup, then runs once more and checks no new backup.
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

None yet.

## Evidence

## Review triage
