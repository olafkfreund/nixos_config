---
status: approved
issue: 3506
spec: spec/2026-12-08-3506-herdr-markdown-reader.md
tiers:
  1: "standard — a new Rust package (pkgs/), checked by nix build and --version"
  2: "standard — two pinned third-party mods with small patches, managed list and a key, checked by build, herdr-app check and patch application"
  3: "light — one layout block and one button in two files (~15 lines), checked by build and herdr-app check"
  4: "light — build and lint only, no repo files except this plan's Evidence"
reviewers:
  - codex (plan)  # steps 1-2 are standard, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-08-3506-herdr-markdown-reader.md
  - pkgs/markdown-reader/default.nix
  - pkgs/markdown-reader/no-update-check.patch
  - pkgs/default.nix
  - home/development/herdr-app.nix
  - home/development/herdr-app/patches/markdown-browser-open-reader.patch
  - home/development/herdr-app/patches/on-screen-reader-entry.patch
  - home/development/herdr-app/layouts/freund.json
  - home/development/herdr-app/mods/freund-tabs/main.js
dependencies:
  - pkgs/markdown-reader/default.nix  # new source pin and cargoHash
  - home/development/herdr-app.nix    # two new fetchFromGitHub pins
---

<!-- markdownlint-disable MD013 -->

# Plan: open and read Markdown files from herdr, with Mermaid

The manager does all four steps in order, in one session. They are sequential (2 needs 1's package, 3 needs 2's mod), so nothing is handed off and `coders:` is empty.

## Approved decisions (from the spec)

- **markdown-reader** (leboiko/markdown-reader, MIT) is a local package `pkgs/markdown-reader/default.nix`: `rustPlatform.buildRustPackage`, `fetchFromGitHub` tag `v1.36.0` = commit `5799f86ef83d80464a874c70005f91d30fb35821`, `cargoHash`, `cargoBuildFlags = [ "--package" "markdown-tui-explorer" ]`, `meta.mainProgram = "markdown-reader"`. Not a flake input. Registered in `pkgs/default.nix` beside `herdr-agent-plans`; installed via `home.packages` inside `home/development/herdr-app.nix`'s `mkIf cfg.enable`. It draws Mermaid as Unicode in any terminal. **No network at view time:** `pkgs/markdown-reader/no-update-check.patch` changes upstream's `default_check_for_updates()` in `src/config.rs` from `true` to `false`, so the daily crates.io check started in `src/main.rs` never runs; no `config.toml` is managed (the app writes it itself).
- **Two mods**, pinned in `home/development/herdr-app.nix` beside `terminalIds`/`tuiMode`, added to the `linkFarm` and `managed.json` `mods`:
  - `markdownBrowser`: `ohneda/herdr-markdown-browser` rev `bb1f3c76882266837662b2f253a241c3ee94463a` → `mods/markdown-browser` (repo folder `mods/markdown-browser`).
  - `onScreen`: `kerembakir/herdr-mods` rev `a88ff07bb56b00233464fedb7ed81b5ec3a21fb2` → `mods/on-screen` (repo folder `on-screen/mods/on-screen`).
- **Patches** (`pkgs.applyPatches`, one file each under `home/development/herdr-app/patches/`):
  - markdown-browser `open.js`: on Linux, "Open in Default app" runs `run("terminal.open", { argv: [<markdown-reader>, path], folder: <dir of path>, place: "right" })` instead of `xdg-open`. `check()` (real Markdown file, no symlink to a program) still runs first. macOS and Windows branches unchanged.
  - on-screen `editors.js`: entry `{ id: "mdreader", name: "Markdown reader", cli: [<markdown-reader>], tui: true }` placed before `nvim`; `config.json` `letters` gains `"mdreader": "m"`.
- **Placement**: a `markdown` block (`mod: markdown-browser`) in the right-hand panel stack of `layouts/freund.json`, and a **Markdown** button in `mods/freund-tabs/main.js` next to GitLab. The mod's `"place": "right"` docking is not relied on.
- **Right-click**: root field `"terminal_menu": "on-screen"` in `layouts/freund.json` (the mod's install notes require it; without it right-click opens the stock `menu`).
- **Key**: `ctrl-shift-m` = `mod.open:on-screen` in our generated `keys.json` `global`. `ctrl-shift-o` is herdr-app's `pane.split:right` in the live key map and stays; `ctrl-shift-m` is unbound in every scope. markdown-browser's own key is not bound.
- **Editing in herdr**: no new Neovim plugin; on-screen's built-in **Neovim** action (`v`) opens a path in `nvim` in a herdr split, and `herdr-splits.nvim` already does navigation.

### Settled here (the spec left it to the plan)

- **The reader is referenced by store path**, not by name on PATH: both patches carry `@markdownReader@`, replaced in `applyPatches`' `postPatch` with `substituteInPlace --subst-var-by markdownReader ${lib.getExe pkgs.customPkgs.markdown-reader}`. herdr-app's own PATH (desktop launch) is not guaranteed to include the Home Manager profile. on-screen's detection does `command -v <cli>`, which prints an absolute path unchanged, so detection still works.

## Steps

1. **Package markdown-reader.**
   - `pkgs/markdown-reader/default.nix` (new): as decided above; `doCheck = true` with `cargoTestFlags = [ "--workspace" ]`, as upstream's flake; `patches = [ ./no-update-check.patch ]`. First build with `cargoHash = lib.fakeHash`, then paste the reported hash; same for the source `hash`.
   - `pkgs/markdown-reader/no-update-check.patch` (new): `src/config.rs`, the body of `default_check_for_updates()` `true` → `false`. Upstream's own test `updates_check_for_updates_roundtrip_false` still passes; if a test asserts the old default, adjust it in the same patch.
   - `pkgs/default.nix`: `markdown-reader = pkgs.callPackage ./markdown-reader { };` after `herdr-agent-plans` (line 137).
   - Check: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.markdown-reader` → builds; `./result/bin/markdown-reader --version` → `1.36.0`; with `HOME` and `XDG_*` set to a new empty folder, `timeout 5 script -qec "strace -f -e trace=connect ./result/bin/markdown-reader sample.md" /dev/null` shows no `connect` to an `AF_INET`/`AF_INET6` address.
   Deps: none
   Traps: Rust crates use `cargoHash` + fetchCargoVendor (no `cargoLock.outputHashes`: the lock has no git deps); no overlay on a deep package; `pipefail` when piping `nix build` (memory: pipefail on nix build).

2. **Add, patch and register the two mods.**
   - Fetch both sources at the pinned revs; write the two patches against them (`diff -u` of a scratch copy), with `@markdownReader@` placeholders.
   - `home/development/herdr-app.nix`:
     - `markdownBrowser` and `onScreen` = `pkgs.applyPatches { src = fetchFromGitHub {…}; patches = [ ./herdr-app/patches/<file> ]; postPatch = "substituteInPlace <file> --subst-var-by markdownReader ${reader}"; }` where `reader = lib.getExe pkgs.customPkgs.markdown-reader`;
     - `linkFarm` entries `mods/markdown-browser` → `${markdownBrowser}/mods/markdown-browser`, `mods/on-screen` → `${onScreen}/on-screen/mods/on-screen`;
     - `managed.json` `mods` gains `"markdown-browser" "on-screen"`;
     - `keys.global."ctrl-shift-m" = "mod.open:on-screen";`
     - in `config`: `home.packages = [ pkgs.customPkgs.markdown-reader ];` (so it is also on the shell PATH).
   - Check: `just test-host p620` builds; in the built source, `grep -c markdown-reader` on the patched `open.js` and `editors.js` ≥ 1 and no `@markdownReader@` left; `herdr-app check <built source>/mods/markdown-browser` and `…/mods/on-screen` pass.
   Deps: 1
   Traps: herdr-app-sync owns `keys.json` and `managed.json` (no store symlinks into `~/.config/herdr-app`); a mod's own `keys.json` is not read; external mods are pinned by rev and hash; no `with pkgs;` new imports.

3. **Panel and button.**
   - `home/development/herdr-app/layouts/freund.json`: in the right-hand stack (children files, changes, review, issues, gitlab, plans; `"active": "files"`), add `{ "id": "markdown", "type": "block", "content": { "mod": "markdown-browser" } }` after `gitlab`; add the root field `"terminal_menu": "on-screen"`.
   - `home/development/herdr-app/mods/freund-tabs/main.js`: line 161 `enabled` gains `"markdown"` after `"gitlab"`; line 183 gains `.when(enabled.includes("markdown"), el => el.child(panelButton("markdown", "Markdown", "mods/markdown-browser/markdown.svg")))` after the GitLab button.
   - Check: `jq -e '.terminal_menu == "on-screen"' home/development/herdr-app/layouts/freund.json`; `jq -e '[.. | objects | select(.content.mod? == "markdown-browser")] | length == 1' home/development/herdr-app/layouts/freund.json`; `herdr-app check home/development/herdr-app/mods/freund-tabs`; `just test-host p620` builds.
   Deps: 2
   Traps: the layout is the managed `freund` copy, rewritten by sync on every switch; the panel id must match the button's first argument.

4. **Build and lint.**
   - `just check-syntax`; `just validate`; `just test-host p620`; `just test-host razer`; `npx --no-install markdownlint-cli2 plan/2026-12-08-3506-herdr-markdown-reader.md`.
   - Check: all pass.
   Deps: 1, 2, 3
   Traps: p510 is not affected (its home files do not import `Users/olafkfreund/profile.nix`) and is not built.

## Post-merge

1. Read the `#agents:freundcloud.org.uk` bus, post, then `just quick-deploy p620` from `main`.
2. Manual checks on p620 in herdr-app:
   1. `herdr-app check ~/.config/herdr-app/mods/markdown-browser` and `herdr-app check ~/.config/herdr-app/mods/on-screen` pass on the installed copies (sync can keep an old folder after a failed check and still exit 0), and `jq -r '.global["ctrl-shift-m"]' ~/.config/herdr-app/keys.json` prints `mod.open:on-screen`.
   2. From a pane in `~/.config/nixos`, print `../nixos-3506/spec/2026-12-08-3506-herdr-markdown-reader.md`; right-click lists it; **Markdown reader** opens it in a split on the right, and the spec's ```mermaid flowchart renders as a diagram.
   3. `ctrl-shift-m` opens the path list; `m` opens the reader, `v` opens Neovim on the file in a split.
   4. The **Markdown** button shows the panel with the repo's `intent/`, `spec/`, `plan/` files; a click previews; the preview header's **Default app** button and a row's right-click **Open in Default app** each open markdown-reader in a split.
3. `just deploy-via-p620 razer` after the bus check.

## Tests

- `nix build .#nixosConfigurations.p620.pkgs.customPkgs.markdown-reader` → success, `--version` 1.36.0.
- `just check-syntax`, `just test-host p620`, `just test-host razer` → pass.
- `herdr-app check` on both new mods and on `freund-tabs` → pass.
- Post-merge manual checks 2.1–2.4 above.

## Rollback

`git revert` the implementation commits and redeploy p620 and razer (bus first). Then on each host:

- herdr-app-sync merges keys, so the revert does not remove ours: delete `global["ctrl-shift-m"]` from `~/.config/herdr-app/keys.json` if it still reads `mod.open:on-screen` (it was unbound before).
- If the mod folders stay in `~/.config/herdr-app/mods`, delete `markdown-browser` and `on-screen` there (backups of replaced files are in `~/.local/state/herdr-app-sync/backups/`).
- The `freund` layout is rewritten by sync, so `terminal_menu` goes back to the stock menu by itself.

## Deviations

- Step 1: `no-update-check.patch` also sets `version_check_enabled = false` in `src/main.rs` (startup), not only the config default. Found by the codex diff review: an existing `config.toml` with `check_for_updates = true` would still start the crates.io check. The only other network code, `--check-links`, runs only when that flag is given, never when viewing.

## Evidence

- 1: e743b4331
- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.markdown-reader; result/bin/markdown-reader --version` → builds with upstream workspace tests; markdown-reader 1.36.0
- 1: `strace -f -e trace=connect markdown-reader sample.md, empty HOME/XDG dirs, 6 s` → 0 connect calls (control with check_for_updates = true: 17, incl. AF_INET 151.101.66.137)
- 2: 1a235994f
- 2: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.xdg.configFile."herdr-app-sync/source".source` → mods/markdown-browser and mods/on-screen present; open.js and editors.js hold the reader's store path, no @markdownReader@ left; keys.json ctrl-shift-m = mod.open:on-screen; managed.json lists both
- 2: `herdr-app check <source>/mods/markdown-browser; herdr-app check <source>/mods/on-screen` → check passed (both)
- 3: fa8d2d926
- 3: `jq -e '.terminal_menu == "on-screen"' and the markdown-browser block count == 1 on layouts/freund.json` → true, true
- 3: `herdr-app check home/development/herdr-app/mods/freund-tabs` → check passed
- 1 red: `strace -f -e trace=connect markdown-reader sample.md, config.toml check_for_updates = true, before the startup fix` → 17 connect calls, incl. AF_INET 151.101.66.137
- 1: `strace -f -e trace=connect markdown-reader sample.md, config.toml check_for_updates = true, after the startup fix` → 0 connect calls
- 4: `just check-syntax; just validate; just test-host p620; just test-host razer` → all exit 0
- 4: `just test-host p620; just test-host razer, after babde1d46` → both exit 0

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] right-click still opens the stock menu: freund.json lacks "terminal_menu": "on-screen" => fixed (plan/2026-12-08-3506-herdr-markdown-reader.md)
- codex-plan r1 F2 [blocker] markdown-reader checks crates.io for updates by default, breaking the no-network constraint => fixed (pkgs/markdown-reader/no-update-check.patch)
- codex-plan r1 F3 the ctrl-shift-m key change needs a spec decision => fixed (spec/2026-12-08-3506-herdr-markdown-reader.md)
- codex-plan r1 F4 rollback leaves ctrl-shift-m in the merged keys.json => fixed (plan/2026-12-08-3506-herdr-markdown-reader.md)
- codex-plan r1 F5 checks miss the installed copies, the row right-click action and just validate => fixed (plan/2026-12-08-3506-herdr-markdown-reader.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 [blocker] an existing config.toml with check_for_updates = true still starts the crates.io check at launch => fixed (pkgs/markdown-reader/no-update-check.patch)
