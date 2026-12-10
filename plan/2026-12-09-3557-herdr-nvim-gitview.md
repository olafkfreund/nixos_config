---
status: approved
issue: 3557
spec: spec/2026-12-09-3557-herdr-nvim-gitview.md
tiers:
  1: "standard — new Rust package; check is the build plus a run of its --help"
  2: "standard — new Rust package with a bundle-shaped share tree; check is the build plus the tree's layout"
  3: "standard — new branch in herdr-app-sync; regression check is its test.sh with a new case"
  4: "light — wiring in one Nix file under 40 lines; check is the p620 build"
  5: "standard — edits the owner's live app home once, with a backup; check is a converging second run"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review, a provider other than the implementer"
files:
  - pkgs/herdr-gitview/default.nix
  - pkgs/herdr-nvim/default.nix
  - pkgs/default.nix
  - pkgs/herdr-app-sync/herdr-app-sync.sh
  - pkgs/herdr-app-sync/test.sh
  - home/development/herdr-app.nix
  - home/development/herdr-app/layouts/freund.json
  - plan/2026-12-09-3557-herdr-nvim-gitview.md
dependencies:
  - pkgs/herdr-gitview/default.nix # new source: ChmaraX/herdr-gitview v0.7.0
  - pkgs/herdr-nvim/default.nix # new source: ChmaraX/herdr-nvim v1.4.0
---

# Plan: herdr-nvim and herdr-gitview in the Herdr app on p620 and razer

Approved decisions, carried from the spec:

- gitview replaces the `changes` slot of `freund.json`; Herdr app only, no TUI plugins.
- Both add-ons are built from source, pinned: herdr-nvim v1.4.0, herdr-gitview v0.7.0. No download at runtime.
- Their own converging installers (`herdr-nvim app-install`, `herdr-gitview app-install --source <tree>`) run from
  the store, through a new optional `addons` hook in `herdr-app-sync`, only while `herdr-app status` answers. The
  sync's existing post-launch waiter covers a launch where the app is not up yet.
- Their layout edits are baked into our `freund.json`, so the sync and the installers agree. Keys are left to the
  installers: the sync merges `keys.json` and keeps them.
- nvim comes from `PATH` (0.12.7); `[sidebar] nvim_bin` is not set.

Facts the steps rely on:

- herdr-nvim's installer finds its tree as the first folder above its binary holding `lua/herdr-nvim`, `plugin/` and
  `herdr-app/mods/<mod>` (`src/install/source.rs`), so the binary must sit in `<tree>/bin/`, not only `$out/bin`.
- Both installers need the app home (`--home`, else `$HERDR_APP_HOME`, else `~/.config/herdr-app`) and an
  `herdr-app` that answers `status` for it (`src/install/locate.rs`); otherwise they exit non-zero.
- Neither `Cargo.lock` has a git dependency. herdr-nvim uses `merman` with `system-fonts` (fontconfig); gitview uses
  `syntect` with Oniguruma.
- `herdr-app-sync` replaces a managed file whose disk hash differs from its manifest hash, after backing it up to
  `~/.local/state/herdr-app-sync/backups/<stamp>/`; mods not in `managed.json` are never touched.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 both add-ons' mods are installed from the store after a deploy, no installer run by hand | after `just p620` and `just deploy-via-p620 razer` with the app open: the mod folders exist, the binaries they run resolve into `/nix/store`, the sync log shows the hook ran | post-merge |
| O2 the Files button opens the tree with nvim beside it, and a picked file opens in that nvim | owner's check, or a screenshot, in a tab on this repository | post-merge |
| O3 the Changes panel is gitview, lists a changed file, shows its diff, Enter opens it in nvim | owner's check, or a screenshot, with an uncommitted change | post-merge |
| O4 our mods, keys and `freund` layout still work | `bash pkgs/herdr-app-sync/test.sh` passes; `keys.json` holds every key of our `keys` attrset; a second window launch makes no new backup; freund-agents, plan-progress, issues and inbox panels open | post-merge |

## Steps

1. `pkgs/herdr-gitview/default.nix` (new) and `pkgs/default.nix` (beside `herdr-agent-plans`, line 137): a
   `rustPlatform.buildRustPackage` of `ChmaraX/herdr-gitview` tag `v0.7.0` (`fetchFromGitHub`, `hash`, `cargoHash`),
   `doCheck = false` (its tests drive a real app), Oniguruma from nixpkgs if the bundled build fails
   (`RUSTONIG_SYSTEM_LIBONIG = 1`, `buildInputs = [ oniguruma ]`, `nativeBuildInputs = [ pkg-config ]`).
   `postInstall` copies the source tree's `herdr-app/` to `$out/share/herdr-gitview/herdr-app` so
   `--source $out/share/herdr-gitview` names a tree with it. `meta.mainProgram = "herdr-gitview"`.
   → verify by `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-gitview` and
   `result/bin/herdr-gitview --help` prints usage naming `app-install`.
   Deps: none
   Traps: hashes from a failed build (`lib.fakeHash` first); no `readDir`; a package in `pkgs/` takes only what it
   uses (`docs/PATTERNS.md`).
2. `pkgs/herdr-nvim/default.nix` (new) and `pkgs/default.nix`: the same for `ChmaraX/herdr-nvim` tag `v1.4.0`, two
   binaries (`herdr-nvim`, `herdr-nvim-launch`), `buildInputs = [ fontconfig ]`, `nativeBuildInputs = [ pkg-config
   ]`. `postInstall` builds the release-bundle tree in `$out/share/herdr-nvim`: `bin/` (both binaries moved there),
   `lua/`, `plugin/`, `herdr-app/` (mods, keys.json); `$out/bin/herdr-nvim` is a symlink into that `bin/`.
   → verify by the build, `result/share/herdr-nvim/bin/herdr-nvim --help` prints usage naming `app-install`, and
   `ls result/share/herdr-nvim/herdr-app/mods` → `herdr-nvim herdr-nvim-header`.
   Deps: none
   Traps: the installer locates its tree above the binary's own path, so run it from `share/herdr-nvim/bin`, never
   the `$out/bin` symlink (step 4); `doCheck = false`.
3. `pkgs/herdr-app-sync/herdr-app-sync.sh` (after `merge_json keys.json`, line ~181) and
   `pkgs/herdr-app-sync/test.sh`: if `$source_dir/addons` is executable and `herdr-app status` answers, run it with
   `HERDR_APP_HOME="$app"`, under `timeout 120`, logging `addons failed` on a non-zero exit and going on; when the app
   does not answer and `HERDR_APP_SYNC_RUNNING` is set, start the same post-launch waiter the layout switch uses
   (once, whichever of the two needs it). The test adds a source with an `addons` script that writes a marker, run
   once with a stub `herdr-app status` that succeeds (marker written) and once with one that fails (no marker,
   exit 0).
   → verify by `bash pkgs/herdr-app-sync/test.sh` → passes; before the change the new case fails.
   Deps: none
   Traps: the sync always exits 0 and must keep doing so; the hook runs inside the existing `flock`.
4. `home/development/herdr-app.nix`: add `{ name = "addons"; path = <writeShellScript> }` to the `source`
   linkFarm. The script runs
   `${herdr-nvim}/share/herdr-nvim/bin/herdr-nvim app-install --home "$HERDR_APP_HOME" --app-bin ${herdr-app}/bin/herdr-app`
   and `${herdr-gitview}/bin/herdr-gitview app-install --source ${herdr-gitview}/share/herdr-gitview --home "$HERDR_APP_HOME"`,
   each `|| echo "<name> install failed" >&2`.
   → verify by `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds.
   Deps: 1, 2, 3
   Traps: none
5. `home/development/herdr-app/layouts/freund.json`: bake the add-ons' layout edits. On p620, with the app open:
   copy `~/.config/herdr-app` to a backup folder in the scratchpad, run the step 4 `addons` script from the p620
   build once against the live home, copy the live `layouts/freund.json` into the repo, and run the script a second
   time.
   → verify by the second run leaving `layouts/freund.json` and `keys.json` byte-identical (sha256 before and after),
   and `jq` showing the `files` slot on `herdr-nvim`, the `changes` slot on a gitview mod and a `herdr-nvim-sync`
   floating block.
   Deps: 4
   Traps: the shared checkout and its deploy are not involved; the backup restores the app home if anything goes
   wrong; announce on the bus first (it changes the live app).

## Post-merge

1. Announce on the bus; pull main into `~/.config/nixos`; `just p620`, then `just deploy-via-p620 razer`; 0 failed
   units on both.
2. O1 on each host with the app open: `ls ~/.config/herdr-app/mods` shows `herdr-nvim`, `herdr-nvim-header` and the
   `gitview*` mods; `readlink -f` of the runtime binary in `~/.local/share/herdr-nvim/app/*/bin/` and of
   `mods/gitview/bin/herdr-gitview` resolves, or is a copy whose sha256 equals the store binary's.
3. O2 and O3: owner's check in the app, or a screenshot.
4. O4: `keys.json` check with `jq`; close and reopen the window and confirm no new folder under
   `~/.local/state/herdr-app-sync/backups/`.

## Tests

- `bash pkgs/herdr-app-sync/test.sh` → passes.
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `AGENT_BUS_ANNOUNCED=1 just test-host razer` → build.

## Rollback

Revert the merge and deploy. Then, on each host with the app open,
`~/.local/share/herdr-nvim/app/*/bin/herdr-nvim app-install --uninstall` and the gitview installer with `--uninstall`
take their mods, keys and layout edits out; the sync restores our `freund.json`.

## Deviations

- Step 1: the bundled Oniguruma build failed, so the plan's fallback is in (system `oniguruma`,
  `RUSTONIG_SYSTEM_LIBONIG`).
- Step 2: herdr-nvim also links libgit2 (`libgit2-sys`), so `libgit2` joins `buildInputs`.
- Step 1: `herdr-gitview --help` is not a mode (it lists its modes instead), so the check reads that list.
- Step 4: both installers also get `--app-bin` and `--source`, so neither depends on `PATH` or its own location.
- Step 4: herdr-nvim's installer runs from a writable temporary copy of its tree. `herdr-app check` writes into the
  staged mod, and a copy of read-only store files failed with "Permission denied"; the installer copies the binaries
  and runtime into the app home, so the copy is removed afterwards.
- Step 4: the addons script puts `git` and `hc` (herdr-core) on `PATH`, which activation lacks, and installs only while
  `freund` is the layout on screen: both installers patch the shown layout, and only `freund` is baked with their
  edits, so on `tui` every sync would restore and re-patch it (Codex diff review r1).

## Evidence

- 1: f84c6748f
- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-gitview` → builds
- 1: `herdr-gitview --help` → lists its modes, app-install among them

- 2: eb2af7057
- 2: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-nvim` → builds
- 2: `ls share/herdr-nvim/herdr-app/mods` → herdr-nvim herdr-nvim-header; bin/ lua/ plugin/ present

- 3: cc0f7eb10
- 3: `bash pkgs/herdr-app-sync/test.sh <built sync>` → passes, addons case runs when up and not when down
- 3 red: `bash pkgs/herdr-app-sync/test.sh <sync before cc0f7eb10>` → fails, addons-ran missing

- 4: 8bcf93d22
- 4: `nix build <p620 home-manager home.path>` → builds, herdr-app-sync check passes

- 4: 80ca8a75e
- 4: `herdr-app-addons` on the live p620 app home → herdr-nvim installed (was: check failed, Permission denied)

- 5: 1be3a1e96
- 5: `herdr-app-addons` run again on the live p620 app home → layouts/freund.json and keys.json sha256 identical
- 5: `jq` on freund.json → herdr-nvim replaces files, gitview replaces changes, floating herdr-nvim-sync block

- 4: 099425284
- 4: `env -i PATH=/run/current-system/sw/bin herdr-app-addons` on p620 → both install; rerun leaves layouts and keys identical
- 4: `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds
- 4: `AGENT_BUS_ANNOUNCED=1 just test-host razer` → builds

## Review triage

- codex-plan r1: not obtained (agent-mcp codex runs fail before starting: bwrap cannot mount on the
  ~/.npmrc symlink after agent-mcp 5b7cceb, four attempts)
- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] activation PATH lacks git and hc, so gitview's installer refuses => fixed (099425284)
- codex-diff r1 F2 on the tui layout every sync restores it and herdr-nvim patches it again => fixed (099425284)
- codex-diff r1 F3 no evidence of full p620 and razer builds => fixed (099425284)
