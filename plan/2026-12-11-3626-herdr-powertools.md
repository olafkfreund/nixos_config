---
status: approved
issue: 3626
spec: spec/2026-12-11-3626-herdr-powertools.md
tiers:
  1: "heavy — security patches to third-party code (login enforcement, preview CSP, local-only collection)"
  2: "standard — Nix wiring of mods, layout and keys, with an isolated sync check"
  3: "standard — memory bench of the new layout; no code unless a mod leaks"
  4: "light — documentation"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review, a provider other than Claude, which implements every step"
files:
  - pkgs/herdr-powertools/default.nix
  - pkgs/herdr-powertools/codex-login.patch
  - pkgs/herdr-powertools/preview-csp.patch
  - pkgs/herdr-powertools/usage-local.patch
  - pkgs/herdr-powertools/layout-excluded.patch
  - pkgs/default.nix
  - home/development/herdr-app/powertools-keys.nix
  - home/development/herdr-app.nix
  - docs/applications/herdr.md
  - plan/2026-12-11-3626-herdr-powertools.md
dependencies:
  - pkgs/herdr-powertools/default.nix   # new fetchFromGitHub pin
---

# Plan: herdr-powertools mods in herdr-app

Self-contained summary of the approved spec. Upstream paths are relative to the source at the pinned revision;
`<pkg>/<mod>/` means `packages/<pkg>/mods/<mod>/`.

- **D1 Source.** stefanoginella/herdr-powertools at `5053881d746e0cf05414cbe162ebe280b667313d` (Apache-2.0), pinned
  with `fetchFromGitHub` and a hash in a new package `pkgs/herdr-powertools`. It installs, after patches, only the
  chosen mods under `$out/share/herdr-powertools/mods/<name>`, `layouts/herdr-powertools.json` and
  `keys.windows.json`. Nothing is built. Upgrades are by hand.
- **D2 Mods (18).** `file-editor`, `editor-links`, `go-to-file`, `project-search`, `git-panel`, `git-diff`,
  `file-explorer`, `agent-usage`, `machine-stats`, `spaces-sidebar`, `mark-agents-unread`, `back-and-forward`,
  `powertools-settings`, and from the hide-names package `side-names`, `tabs-names`, `pane-names`, `toast-names`,
  `hide-names` (the layout is built from them; the masking key is not bound). Left out: `spotify-mini`,
  `quick-actions` (blocker B2). No name clashes with our installed mods.
- **D3 Overlaps.** Beside ours: `freund` keeps `files`, `changes`, `reviewer`, `gitview`, `spaces`.
- **D4 Layout.** `freund` stays `first_layout`. `herdr-powertools` is added to `managed.layouts`, patched by P4 so it
  names no left-out mod.
- **D5 Keys.** Upstream `keys.windows.json`, minus `alt-q` (quick-actions) and `ctrl-shift-h` (hide-names; ours is
  herdr-github). Written out in `home/development/herdr-app/powertools-keys.nix` (19 global keys and the
  `mod:file-editor` 26, `mod:file-editor > Input` 6, `mod:file-explorer` 3, `mod:project-search` 2,
  `mod:project-search > Input` 4, `mod:go-to-file > Input` 2 sections), not read from the store at evaluation time
  (that would be import-from-derivation). Ours win any collision. No clash with our keys.json, the app's built-ins or
  Hyprland's global map today. A bound key never reaches the terminal program, even when no mod handles it, so the
  eight global keys whose mods load only in the Power Tools layout (`alt-e`, `alt-g`, `alt-shift-f`,
  `alt-shift-left`, `alt-shift-right`, `alt-shift-z`, `f4`, `shift-f4`) are `"terminal"` in our `global` and keep
  their commands in a `layout:herdr-powertools` section, which wins over `global` in that layout. `keys.json` is
  deep-merged, so overriding them, not deleting them, is what reaches the live file.
- **D6 Patches.**
  - P1 `git-panel/git-panel/write.js:128`: the codex argv gains `"-c", 'forced_login_method="chatgpt"'`.
  - P2 `file-editor/file-editor/html-preview.py:149`: `serve()` uses `static=True` (the snapshot path at line 135
    already does).
  - P3 `agent-usage/agent-usage/main.js:54` and `:387`: `const collectDevcontainers = () => false;` and
    `const others = [];`. Collection is this machine only, no devcontainer is inspected, and the saved snapshot's
    `collectDevcontainers: false` (line 458) matches the helper, so the snapshot still restores (line 341).
  - P4 `layouts/herdr-powertools.json`: remove every reference to a left-out mod: the `spotify_mini` setting (lines
    211-223), the `spotify-status` block (529-541) and the `quick-actions-status` block (552-564, the array's last
    item, so the comma before it goes too). The spec named only the Spotify block; the quick-actions block goes
    because the approved spec leaves that mod out (B3).
- **D7 Accepted risks** (documented): the commit writer sends the diff, and with nothing staged also untracked
  files, to the chosen agent on click (stage first); remote saves are not atomic; usage history uses default
  permissions (homes are 0700); spaces-sidebar starts DDEV/Compose stacks on click; delete in the explorer is
  permanent after a confirmation.
- **D8 Memory (#3606).** herdr-app never frees `exec` output (herdrdev/herdr-app#1953). Several of these mods poll
  (machine-stats 1 s, spaces-sidebar 250 ms, file-explorer 500 ms), some only while the window is active or the
  block visible. The new layout must plateau in a focused window before merge; a mod that leaks is patched or left
  out, recorded as a deviation.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the chosen mods are installed on every host from a pinned revision through herdr-app-sync, nothing downloaded at run time | pre-merge: package build, installer scan, isolated sync on p620, razer build; then per-host `ls` of mods | post-merge |
| O2 each installed mod opens and works, and `herdr-app check` passes on it | check on all 18 in the isolated sync; the per-mod exercise list in Post-merge 3 (owner) | post-merge |
| O3 the tools they call are available and none asks for an API key | P1 in the built `write.js`; per host `command -v` for rg, node, gh, git and both login-status checks | pre-merge |
| O4 no existing key, mod or panel changes meaning, and `freund` still works | isolated sync: 0 existing keys changed, a test collision keeps ours, `first_layout` freund; live key check | post-merge |
| O5 it works on p620, razer and p510 | deploys and `ls ~/.config/herdr-app/mods` per host; p510 with the owner's OK | post-merge |

## Steps

1. `pkgs/herdr-powertools/default.nix` (new), the four patches (new), `pkgs/default.nix` after `herdr-github` (line
   138): `stdenvNoCC.mkDerivation`, `src = fetchFromGitHub { owner = "stefanoginella"; repo = "herdr-powertools";
   rev = "5053881d…"; hash = <from lib.fakeHash>; }`, `patches = [ the four ]`, `installPhase` copies the 18 mod
   folders from `packages/<pkg>/mods/<name>` (an explicit list), the layout and `keys.windows.json`;
   `meta.license = lib.licenses.asl20`. → verify by
   `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-powertools` and on `share/herdr-powertools`:
   - `grep -c forced_login_method mods/git-panel/write.js` → 1;
   - `sed -n 149p mods/file-editor/html-preview.py` has `static=True`; `grep -c 'static=False' …` → 0;
   - `grep -c 'collectDevcontainers = () => false' mods/agent-usage/main.js` → 1 and
     `grep -c 'const others = \[\];' …` → 1;
   - `jq -r '[..|objects|.mod?|strings]|unique[]' layouts/herdr-powertools.json` is a subset of the 18 names, and
     `grep -cE 'spotify|quick-actions' layouts/herdr-powertools.json` → 0;
   - `ls mods | wc -l` → 18;
   - installer scan: `grep -rlE 'herdr-pkg|npm (i|install)|curl ' mods` → nothing.

   Red (unpatched source): 0; line 149 has `static=False`; 0 and 0; the mod list includes `quick-actions` and
   `spotify-mini`, and the grep gives 5.
   Deps: none
   Traps: a patch made with `git diff` gets no hunk-header context (the pre-push spell check flags cut words); MD013
   120 characters in any Markdown; no `readDir`.
2. `home/development/herdr-app/powertools-keys.nix` (new) and `home/development/herdr-app.nix`:
   - line 120: rename the current attrset to `ourKeys` and define
     `keys = lib.recursiveUpdate (import ./herdr-app/powertools-keys.nix) ourKeys;` (the right side wins, so ours
     do); `keys` already feeds both `AGENTS.local.md` (line 201) and `keys.json` (line 225);
   - `ourKeys`: `ptLayoutKeys` (the eight keys in D5) set to `"terminal"` in `global`, and
     `"layout:herdr-powertools" = lib.getAttrs ptLayoutKeys (import ./herdr-app/powertools-keys.nix).global`;
   - line 144: `managed.mods ++ ptMods` (the 18 names), `managed.layouts ++ [ "herdr-powertools" ]`;
   - line 204: source entries `mods/<name>` → `${powertools}/share/herdr-powertools/mods/<name>` and
     `layouts/herdr-powertools.json`.

   → verify by:
   - `nix eval --json` of `powertools-keys.nix` equals `jq 'del(.global["alt-q"], .global["ctrl-shift-h"])'` of the
     package's `keys.windows.json`;
   - `nix eval` of the merge with a test entry `global."ctrl-shift-g" = "x"` on the Power Tools side → ours
     (`terminal.open` for lazygit) wins;
   - in the built `keys.json`, the eight D5 keys are `"terminal"` in `global` and carry their Power Tools commands
     in `layout:herdr-powertools`;
   - the p620 and razer HM builds;
   - the isolated sync of #3625 (scratch `HOME` and `HERDR_APP_HOME`, `HERDR_APP_SYNC_RUNNING` unset, a stub
     `herdr-app` first on PATH whose `status` fails and whose `check` runs the real binary's `check`): 18 new mods
     installed, each after a passing `herdr-app check`; the layout present; the manifest lists them; a `jq` diff of
     the resulting keys.json against the current `~/.config/herdr-app/keys.json` shows only added keys, 0 changed,
     and `ctrl-shift-h` still `mod.open:github`; `first_layout` freund; the real `~/.config/herdr-app` and sync
     state unchanged (`md5sum` before and after).
   Deps: 1
   Traps: never run herdr-app-sync against the real home; never restart the owner's window.
3. Bench (no repository change unless a mod leaks): a scratch `HERDR_APP_HOME` with the step 2 sync output, the
   unwrapped binary (`.herdr-app-wrapped`, so the wrapper's sync does not run), `layout.switch --name
   herdr-powertools`, a pane in this worktree. The window must be focused and visible, so it runs on its own
   workspace at a time the owner agrees to (it takes focus for 20 minutes). `VmRSS` once a minute for 20 minutes;
   `herdr-app shot` at minutes 1 and 20 shows machine-stats values and the explorer listing, proving the polls ran.
   → verify: after a 5-minute warm-up, growth ≤ 5 MB over the remaining 15 (the fixed `freund` window: 193 → 194 MB
   in 10 minutes). A leaking mod is found by benching mods alone, then patched or dropped; that is a deviation.
   Deps: 2
   Traps: announce on the bus before starting the window; close it after.
4. `docs/applications/herdr.md`: a "Power Tools" subsection under "## Herdr app (herdr-app + hc)" (line 428) with
   the mod list, the keys, the layout switch command, the patches and the accepted risks (D7, including "stage
   first"). → verify by `markdownlint-cli2 docs/applications/herdr.md` → 0 errors.
   Deps: 1
   Traps: nav needs no change (same page).

## Post-merge

1. Announce on the bus; deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`). p510 only with the
   owner's OK.
2. Per host: `ls ~/.config/herdr-app/mods` has the 18; `jq .mods ~/.local/state/herdr-app-sync/manifest.json`;
   `command -v rg node gh git`; `codex login status` → ChatGPT; `claude auth status` → claude.ai.
3. With the owner (the window loads new mods at its next launch): `herdr-app do layout.switch --name
   herdr-powertools`, then exercise each mod and note the result:
   - by key: `alt-o` go-to-file, `alt-e` file-editor via tabs-names, `alt-g` git-panel via tabs-names,
     `alt-shift-f` project-search, `alt-shift-u` agent-usage, `alt-shift-left`/`right` back-and-forward,
     `alt-shift-z` file-explorer undo, `alt-shift-1` agent select;
   - by command: `herdr-app do mod.open:powertools-settings`, `mod.open:git-diff`;
   - visible in the layout (screenshot): file-explorer, spaces-sidebar, machine-stats, side-names, pane-names,
     tabs-names, mark-agents-unread, toast-names on the next toast;
   - editor-links: a file link from a terminal opens in file-editor; hide-names: loaded, no key.

   Then back to `freund`; `ctrl-shift-h` still opens GitHub.
4. Tick the O lines on #3626.

## Tests

The step checks above; `just check-syntax`; the p620 and razer system builds; `check_plan_evidence.py`.

## Rollback

Revert the merge commit and deploy. herdr-app-sync does not delete mods it no longer manages: per host, remove the
18 `mods/<name>` folders and `layouts/herdr-powertools.json`, and restore keys.json from
`~/.local/state/herdr-app-sync/backups/` if a binding must go back (only the added keys differ).

## Deviations

- P3 also removes the "Collect devcontainer usage" switch from `powertools-settings/main.js` (lines 305, 378-381),
  in the same `usage-local.patch`: with collection forced off the switch showed on and did nothing (codex-diff r1
  F2).
- Follow-up after merge (O4 key check): the eight Power Tools-only keys are scoped to `layout:herdr-powertools` and go
  back to the program elsewhere; D5 and step 2 were amended and re-approved first (662dc314a).

## Evidence

- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-powertools` → 7rxkkax8…-herdr-powertools, 18 mods
- 1: `grep -c forced_login_method mods/git-panel/write.js # built output` → 1
- 1: `sed -n 149p mods/file-editor/html-preview.py; grep -c static=False # built` → static=True, 0
- 1: `grep -c 'collectDevcontainers = () => false'; grep -c 'const others = \[\];' # agent-usage/main.js` → 1, 1
- 1: `jq '[..|objects|.mod?|strings]|unique' layouts/herdr-powertools.json # built` → 12 names, all installed
- 1: `grep -cE 'spotify|quick-actions' layouts/herdr-powertools.json # built` → 0
- 1: `grep -rlE 'herdr-pkg|npm (i|install)|curl ' mods # built output` → nothing
- 1 red: `grep -c forced_login_method; sed -n 149p html-preview.py # unpatched source` → 0, static=False
- 1 red: `grep -cE 'spotify|quick-actions' layouts/herdr-powertools.json # unpatched` → 7 (the plan said 5)
- 2: `nix eval --json --file powertools-keys.nix` vs `jq 'del(.global["alt-q"],.global["ctrl-shift-h"])'` → equal, 19 global
- 2: `nix eval: recursiveUpdate (pt // global.ctrl-shift-g = "x") ourKeys` → ours (terminal.open) wins
- 2: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activationPackage` → built
- 2: `nix build .#nixosConfigurations.razer.config.home-manager.users.olafkfreund.home.activationPackage` → built
- 2: `herdr-app-sync <built source> # scratch HOME, stub status fails, check forwarded` → rc 0, 18/18 mods, layout
- 2: `jq: keys.json after sync vs the current one` → 0 changed, 62 added, ctrl-shift-h mod.open:github
- 2: `md5sum of ~/.config/herdr-app and sync state, before and after` → unchanged; first_layout freund
- 3: `VmRSS each minute, herdr-powertools layout, focused window, 20 min` → 182 → 189 MB; min 5-20: 187 → 189 (+2)
- 3: `hyprctl activewindow each minute` → bench window focused in all 21 samples
- 3: `herdr-app shot at minutes 1 and 20` → machine stats changed (CPU 3 → 5%, p510 62 → 10 W): polls ran
- 4: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors
- 1: `herdr-app check mods/powertools-settings mods/agent-usage # rebuilt 3807yk9w…` → check passed, check passed
- 1: `grep -c 'Collect devcontainer usage' mods/powertools-settings/main.js # rebuilt` → 0
- O3: `grep -c forced_login_method mods/git-panel/write.js # built` → 1 (the codex call cannot use an API key)
- O3: `command -v rg node gh git; codex login status; claude auth status # p620` → all ok; ChatGPT; claude.ai
- O3: `command -v rg node gh git; codex login status; claude auth status # razer` → all ok; ChatGPT; claude.ai
- O3: `command -v rg node gh git; codex login status; claude auth status # p510` → all ok; Not logged in; none
- 2: `jq built keys.json` → the 8 D5 keys "terminal" in global, their commands in layout:herdr-powertools
- 2: `jq -s '.[0] * .[1]' live keys.json + built keys.json` → 16 changed: those 8 in global, 8 added in the layout
- 2: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → y50rb1cm…-nixos-system-p620

## Review triage

- codex-plan r1: 10 findings
- codex-plan r1 F1 [blocker] the layout still names quick-actions and has a Spotify setting => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F2 the bench passes in a hidden window where polls stop => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F3 P3 rejects its own snapshots; the remote list is at 387 => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F4 recursiveUpdate order lets upstream keys win => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F5 O1 and O4 marked pre-merge but proven after merge => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F6 keys do not exercise every mod; the stub must forward check => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F7 O3 has no per-host tool and login check => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F8 keys.windows.json not installed; untracked-files risk missing => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F9 P2 red result wrong (line 135 already static=True) => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-plan r1 F10 steps 2 and 4 lack line references => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-diff r1: 2 findings
- codex-diff r1 F1 O3 lacks per-host tool and login evidence => fixed (plan/2026-12-11-3626-herdr-powertools.md)
- codex-diff r1 F2 the settings panel shows a devcontainer switch that P3 made dead => fixed (pkgs/herdr-powertools/usage-local.patch)
- codex-diff r2: 0 findings
