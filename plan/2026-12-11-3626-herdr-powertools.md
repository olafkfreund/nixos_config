---
status: draft
issue: 3626
spec: spec/2026-12-11-3626-herdr-powertools.md
tiers:
  1: "heavy — security patches to third-party code (login enforcement, preview CSP, remote collection)"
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
  - pkgs/herdr-powertools/layout-no-spotify.patch
  - pkgs/default.nix
  - home/development/herdr-app/powertools-keys.nix
  - home/development/herdr-app.nix
  - docs/applications/herdr.md
  - plan/2026-12-11-3626-herdr-powertools.md
dependencies:
  - pkgs/herdr-powertools/default.nix   # new fetchFromGitHub pin
---

# Plan: herdr-powertools mods in herdr-app

Self-contained summary of the approved spec.

- **D1 Source.** stefanoginella/herdr-powertools at `5053881d746e0cf05414cbe162ebe280b667313d` (Apache-2.0), pinned
  with `fetchFromGitHub` and a hash in a new package `pkgs/herdr-powertools`. It installs, after patches, only the
  chosen mods under `$out/share/herdr-powertools/mods/<name>` and `layouts/herdr-powertools.json`. Nothing is built.
  Upgrades are by hand.
- **D2 Mods (18).** `file-editor`, `editor-links`, `go-to-file`, `project-search`, `git-panel`, `git-diff`,
  `file-explorer`, `agent-usage`, `machine-stats`, `spaces-sidebar`, `mark-agents-unread`, `back-and-forward`,
  `powertools-settings`, and from the hide-names package `side-names`, `tabs-names`, `pane-names`, `toast-names`,
  `hide-names` (the layout is built from them; the masking key is not bound). Each lives at
  `packages/<package>/mods/<name>` upstream. Left out: `spotify-mini`, `quick-actions` (blocker B2). No name clashes
  with our installed mods.
- **D3 Overlaps.** Beside ours: `freund` keeps `files`, `changes`, `reviewer`, `gitview`, `spaces`.
- **D4 Layout.** `freund` stays `first_layout`. `herdr-powertools` is added to `managed.layouts`, with the
  `spotify-status` block (upstream line 530-541) removed by P4.
- **D5 Keys.** Upstream `keys.windows.json`, minus `alt-q` (quick-actions) and `ctrl-shift-h` (hide-names; ours is
  herdr-github). Written out in `home/development/herdr-app/powertools-keys.nix` (19 global keys and the
  `mod:file-editor` 26, `mod:file-editor > Input` 6, `mod:file-explorer` 3, `mod:project-search` 2,
  `mod:project-search > Input` 4, `mod:go-to-file > Input` 2 sections), not read from the store at evaluation time
  (that would be import-from-derivation). No clash with our keys.json, the app's built-ins or Hyprland's global map.
- **D6 Patches.**
  - P1 `git-panel/mods/git-panel/write.js:128`: the codex argv gains `"-c", 'forced_login_method="chatgpt"'`.
  - P2 `file-editor/mods/file-editor/html-preview.py:149`: `serve()` uses `static=True`.
  - P3 `agent-usage/mods/agent-usage/main.js:380` and `:386`: `const withDevcontainers = false;` and
    `const others = [];`, so collection is this machine only and no devcontainer is inspected.
  - P4 `layouts/herdr-powertools.json`: the `spotify-status` block is removed.
- **D7 Accepted risks** (documented): the commit writer sends the diff on click; remote saves are not atomic; usage
  history uses default permissions (homes are 0700); spaces-sidebar starts DDEV/Compose stacks on click; delete in
  the explorer is permanent after a confirmation.
- **D8 Memory (#3606).** herdr-app never frees `exec` output (herdrdev/herdr-app#1953). Several of these mods poll
  (machine-stats 1 s, spaces-sidebar 250 ms, file-explorer 500 ms). The new layout must hold steady in a bench
  window before merge; a mod that leaks is patched or left out, recorded as a deviation.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the chosen mods are installed on every host from a pinned revision through herdr-app-sync, nothing downloaded at run time | package build; isolated sync installs 18 mods; no herdr-pkg or curl install path | pre-merge |
| O2 each installed mod opens and works, and `herdr-app check` passes on it | check on all 18 (step 2); each key opens its mod in the live window (owner) | post-merge |
| O3 the tools they call are available and none asks for an API key | tools on PATH (spec); P1 in the built `write.js`; codex and claude login status | pre-merge |
| O4 no existing key, mod or panel changes meaning, and `freund` still works | isolated sync: 0 existing keys changed, `first_layout` freund; live `ctrl-shift-h` still GitHub | pre-merge |
| O5 it works on p620, razer and p510 | deploys and `ls ~/.config/herdr-app/mods` per host; p510 with the owner's OK | post-merge |

## Steps

1. `pkgs/herdr-powertools/default.nix` (new), the four patches (new), `pkgs/default.nix` after `herdr-github` (line
   138): `stdenvNoCC.mkDerivation`, `src = fetchFromGitHub { owner = "stefanoginella"; repo = "herdr-powertools";
   rev = "5053881d…"; hash = <from lib.fakeHash>; }`, `patches = [ the four ]`, `installPhase` copies the 18 mod
   folders from `packages/<package>/mods/<name>` and the layout; `meta.license = lib.licenses.asl20`. → verify by
   `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-powertools` and on the output:
   `grep -c forced_login_method mods/git-panel/write.js` → 1; `grep -c 'static=True' mods/file-editor/html-preview.py`
   ≥ 1 and `grep -c 'static=False' …` → 0; `grep -c 'const others = \[\];' mods/agent-usage/main.js` → 1;
   `grep -c spotify layouts/herdr-powertools.json` → 0; `ls mods | wc -l` → 18; `ls mods/quick-actions` fails.
   Red: the same greps on the unpatched source give 0, 0 (with `static=False` 1), 0, ≥ 1.
   Deps: none
   Traps: a patch made with `git diff` gets no hunk-header context (the pre-push spell check flags cut words); MD013
   120 characters in any Markdown; no `readDir` (explicit list of the 18).
2. `home/development/herdr-app/powertools-keys.nix` (new) and `home/development/herdr-app.nix`: `powertools =
   pkgs.customPkgs.herdr-powertools`; a `ptMods` list of the 18 names; `managed.mods ++ ptMods`;
   `managed.layouts ++ [ "herdr-powertools" ]`; source entries `mods/<name>` → `${powertools}/share/herdr-powertools/
   mods/<name>` and `layouts/herdr-powertools.json`; keys merged section by section with `lib.recursiveUpdate keys
   (import ./herdr-app/powertools-keys.nix)` so `global` keeps ours. → verify by the p620 HM build, then the isolated
   sync of #3625 (scratch `HOME` and `HERDR_APP_HOME`, a stub `herdr-app` first on PATH whose `status` fails,
   `HERDR_APP_SYNC_RUNNING` unset): 18 new mods installed (sync's own `herdr-app check` passed for each), layout
   present, manifest lists them, `jq` diff of keys.json against the current one: only added keys, 0 changed,
   `ctrl-shift-h` still `mod.open:github`; real `~/.config/herdr-app` and sync state unchanged (`md5sum` before and
   after).
   Deps: 1
   Traps: `herdr-app-sync` installs a mod only after `herdr-app check`; never run it against the real home; never
   restart the owner's window.
3. Bench (no repository change unless a mod leaks): a scratch `HERDR_APP_HOME` with the step 2 sync output, the
   unwrapped binary (`.herdr-app-wrapped`, so the wrapper's sync does not run), `layout.switch --name
   herdr-powertools`, window moved to `special:bench`; `VmRSS` once a minute for 10 minutes. → verify: growth under
   20 MB in 10 minutes. A leaking mod is found by benching mods alone, then patched or dropped; that is a deviation
   in this plan.
   Deps: 2
   Traps: announce on the bus before starting extra windows; close them after.
4. `docs/applications/herdr.md`: a "Power Tools" subsection under "## Herdr app (herdr-app + hc)" with the mod list,
   the keys, the layout switch command, the patches and the accepted risks (D7). → verify by
   `markdownlint-cli2 docs/applications/herdr.md` → 0 errors.
   Deps: 1
   Traps: nav needs no change (same page).

## Post-merge

1. Announce on the bus; deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`). p510 only with the
   owner's OK.
2. Per host: `ls ~/.config/herdr-app/mods` has the 18; `jq .mods ~/.local/state/herdr-app-sync/manifest.json`.
3. With the owner (the window loads new mods at its next launch): `herdr-app do layout.switch --name
   herdr-powertools`, each key from D5, back to `freund`; `ctrl-shift-h` still opens GitHub.
4. Tick the O lines on #3626.

## Tests

The step checks above; `just check-syntax`; the p620 and razer system builds; `check_plan_evidence.py`.

## Rollback

Revert the merge commit and deploy. herdr-app-sync does not delete mods it no longer manages: per host, remove the
18 `mods/<name>` folders and `layouts/herdr-powertools.json`, and restore keys.json from
`~/.local/state/herdr-app-sync/backups/` if a binding must go back (only the added keys differ).

## Deviations

None yet.

## Evidence

## Review triage
