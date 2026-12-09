---
status: approved
issue: 3557
intent: intent/2026-12-09-3557-herdr-nvim-gitview.md
---

# Spec: herdr-nvim and herdr-gitview in the Herdr app on p620 and razer

## Decisions on the intent's open questions

The intent was approved with its two questions open; these are the defaults this spec takes. Change them before
approving the spec if you want otherwise.

1. **gitview replaces the Changes panel** in `freund.json`. The slot shows the app's stock `changes` mod today; our
   `reviewer` mod is opened by its own key (`ctrl-shift-d`) and is not in that slot, so nothing of ours is lost.
   gitview's own tab (`mod.open:gitview-tab`) stays available too.
2. **Herdr app only.** The herdr TUI plugins are not installed.

## What upstream's installers need (observed)

- Both add-ons install with their own binary: `herdr-nvim app-install` and `herdr-gitview app-install --source
  <repo>`. Both converge: a second run changes nothing.
- They refuse to run unless a live Herdr app answers for the app home: a scratch run of herdr-nvim v1.4.0 against a
  scratch home printed `herdr-app … does not answer for <home>: open the Herdr app first`. So they cannot run at
  build time.
- herdr-nvim writes:
  - two mods, `herdr-nvim` and `herdr-nvim-header`, in generations (`main.js` points at `gen/<id>/main.js`), with a
    launcher at `mods/herdr-nvim/bin/herdr-nvim` and a `.herdr-nvim` mark;
  - its runtime (binary, Lua) to `~/.local/share/herdr-nvim/app/<stamp>/`;
  - three keys into `keys.json` where free;
  - layout edits (`src/app/layout_patch.rs`): the `files` slot shows its tree, a floating `herdr-nvim-sync` block,
    and pane headers become `herdr-nvim-header`.
- gitview writes its mods (`gitview-*`) with its binary at `mods/gitview/bin/herdr-gitview`, two keys, and points
  the layout's `changes` slot at gitview. Its trace goes to `<appHome>/data/gitview/trace/`, local only: paths, keys
  and counts, no file contents.
- Linux keys: herdr-nvim `cmd-e`, `cmd-o`, `cmd-shift-e`; gitview `ctrl-alt-shift-g`, `ctrl-alt-g`. None of these is in
  our `keys.json` (`ctrl-shift-*`, `ctrl-alt-shift-y`, `ctrl`/`alt`+`hjkl`).

## Design

1. **Packages from source**: `pkgs/herdr-nvim/default.nix` and `pkgs/herdr-gitview/default.nix`, each
   `rustPlatform.buildRustPackage` from a pinned tag (v1.4.0 and v0.7.0), with `cargoHash`. Rust git dependencies, if
   there are any, use `cargoLock.outputHashes` (as `docs/PATTERNS.md` and the repo's Rust packages do). Each
   package's `$out/share/<name>` holds what its `app-install` reads beside the binary:
   - herdr-nvim: `lua/`, `plugin/`, `bin/herdr-nvim-launch` and `herdr-app/`, the same tree as the release bundle;
   - gitview: the repo root that `--source` names (its `herdr-app/` folder).
   Registered in `pkgs/default.nix` as `customPkgs.herdr-nvim` and `customPkgs.herdr-gitview`.
2. **The installers run from the store when the app answers.** `herdr-app-sync` gets one optional hook: if the
   source tree has an executable `addons`, the sync runs it after its own work, but only while `herdr-app status`
   answers. When the app is not up at a window launch, the existing post-launch waiter (which already waits for the
   app to answer) runs the sync again, and the hook with it. `home/development/herdr-app.nix` adds `addons` to the
   source: a script that runs `herdr-nvim app-install --home "$app" --app-bin <herdr-app>` and
   `herdr-gitview app-install --source <share> --home "$app"`, each with a timeout, and logs a failure without
   stopping the sync.
3. **Baked layout.** The add-ons' layout edits go into our `home/development/herdr-app/layouts/freund.json`, copied
   from the result of one installer run against the live app on p620. The sync then installs a layout the
   installers already accept, and they change nothing on it. Without this, every sync would restore the unpatched
   layout (its hash no longer matches the manifest) and back the patched one up, at every window launch.
4. **Keys** are left to the installers: the sync merges `keys.json` (`existing * ours`), so keys they add survive.
5. **nvim**: `[sidebar] nvim_bin` is not set; herdr-nvim finds nvim on `PATH` (0.12.7). The installer's offer to
   download Neovim is never reached.

## Alternatives rejected

- **Run the upstream `curl | sh` installer by hand on each host**: not reproducible, downloads at runtime, and the
  sync would fight its layout edits.
- **Rebuild herdr-nvim's mod tree in the store and sync it as managed mods**: the generation layout, launcher record
  and runtime stamp are upstream internals (`src/install/mods.rs`, `runtime.rs`) that change between releases; the
  upstream installer already converges and repairs.
- **Fetch the release tarballs instead of building**: prebuilt glibc binaries need patching on NixOS, and a source
  build gives the same files.
- **Leave the layout to the installers**: the sync restores `freund.json` on every launch (design point 3).

## Risks

- **Layout drift on upgrade**: a later release may patch the layout differently. A version bump re-bakes
  `freund.json`. If the baked layout and the installer disagree, the installer re-patches the live file and the next
  sync restores ours, a loop visible as a new backup under `~/.local/state/herdr-app-sync/backups/` per launch. The
  verification checks that no backup appears.
- **`cmd-e` on Linux**: if the app reads `cmd` as Super, Hyprland may take Super+E before the app sees it. The
  Files button still works; the key may need a different binding in our `keys`.
- **Build**: unknown native dependencies (a fuzzy finder, a Mermaid renderer with system fonts) may need inputs.
- **State outside the store**: `~/.local/share/herdr-nvim/app/<stamp>/` is written by the installer from store
  files; it is content-stamped and pruned by the installer itself.
- **Fresh home**: with the app never started, nothing installs until the first window launch, which the waiter
  covers.
- p620 and razer only.

## Verification

- O1: after a deploy on p620 and on razer with the app open, `herdr-app mods` (or the app's mod list) shows
  `herdr-nvim`, `herdr-nvim-header` and the `gitview-*` mods; `readlink -f` of each binary the add-ons run resolves
  into `/nix/store`; and `herdr-app-sync`'s log shows the add-ons' installers ran.
- O2: in a Herdr tab on this repository, the Files button opens the tree with nvim beside it, and picking `flake.nix`
  opens it in that nvim (screenshot, or the owner's check).
- O3: in the same tab with an uncommitted change, the Changes panel is gitview, lists the file and shows its diff;
  Enter opens the file in the tab's nvim.
- O4: `herdr-app-sync`'s check (`pkgs/herdr-app-sync/test.sh`) passes; `keys.json` still holds every key in our
  `keys` attrset; a second window launch creates no new backup; and the `freund-agents`, `plan-progress`, `issues`
  and `inbox` panels still open.
