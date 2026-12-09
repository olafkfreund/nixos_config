---
status: approved
issue: 3506
intent: intent/2026-12-08-3506-herdr-markdown-reader.md
---

# Spec: open and read Markdown files from herdr, with Mermaid

## Design

Three parts, all in Home Manager config for p620 and razer, the hosts whose
home files import `Users/olafkfreund/profile.nix`, which sets
`programs.herdrSkill.enable` and so `home/development/herdr-app.nix`.

```mermaid
flowchart LR
  P[Path in a pane] -->|right-click / ctrl-shift-m| O[on-screen menu]
  O -->|m| R[markdown-reader split]
  O -->|v| V[Neovim split]
  L[Markdown panel] -->|click| Q[quick preview]
  Q -->|Default app button| R
  L -->|right-click, Open in Default app| R
```

### 1. markdown-reader package

`pkgs/markdown-reader/default.nix`: `rustPlatform.buildRustPackage` from
`fetchFromGitHub` `leboiko/markdown-reader` tag `v1.36.0`
(`5799f86ef83d80464a874c70005f91d30fb35821`), `cargoHash` (the repo's rule
for Rust crates; the lock has no git dependencies),
`cargoBuildFlags = [ "--package" "markdown-tui-explorer" ]` as upstream's
own flake does, `meta.mainProgram = "markdown-reader"`. Registered in
`pkgs/default.nix` next to `herdr-agent-plans`, and installed by
`home/development/herdr-app.nix` inside its `mkIf cfg.enable`
(`home.packages`), so it ships with the mods that call it.

It draws Mermaid as Unicode text in any terminal (herdr panes included),
reloads on change, and has a vim-mode editor of its own.

**No network at view time** (intent constraint): upstream checks crates.io
for a newer version once a day by default (`src/config.rs`
`default_check_for_updates() -> true`, started from `src/main.rs` before the
TUI). The package carries a one-line patch
(`pkgs/markdown-reader/no-update-check.patch`) that makes the default
`false`. A `config.toml` is not managed instead, because the app writes that
file itself from its settings screen.

### 2. Two pinned third-party mods

In `home/development/herdr-app.nix`, beside `terminalIds` and `tuiMode`:

- `markdownBrowser`: `ohneda/herdr-markdown-browser` at
  `bb1f3c76882266837662b2f253a241c3ee94463a` (2026-10-31), served as
  `mods/markdown-browser`.
- `onScreen`: `kerembakir/herdr-mods` at
  `a88ff07bb56b00233464fedb7ed81b5ec3a21fb2` (2026-11-04), served as
  `mods/on-screen` from its `on-screen/mods/on-screen` folder.

Both are added to the `linkFarm` and to `managed.json`'s `mods`. Each is
patched with `pkgs.applyPatches` and one small patch file under
`home/development/herdr-app/patches/`:

- **markdown-browser, `open.js`**: on Linux, "Open in Default app" (the
  preview header button and the right-click item) opens the file in
  markdown-reader in a new herdr terminal to the right (`run("terminal.open",
  { argv: ["markdown-reader", path], folder, place: "right" })`, the call
  on-screen already uses for Neovim) instead of `xdg-open`. The file check
  before it (`check()`: a real Markdown file, no symlink to a program) stays.
  macOS and Windows branches are untouched.
- **on-screen, `editors.js` + `config.json`**: one catalog entry
  `{ id: "mdreader", name: "Markdown reader", cli: ["markdown-reader"], tui: true }`
  ahead of Neovim, letter `m`. It is offered for every path, like the other
  editors. The mod already resolves relative paths against the pane's folder
  (`paths.js` CHECK), so `../meetingai-130/intent/...md` works.

### 3. Placement and keys

- **Markdown panel**: a `markdown` block (`mod: markdown-browser`) in the
  right-hand panel stack of `home/development/herdr-app/layouts/freund.json`
  (with files, changes, review, issues, gitlab, plans), and a **Markdown**
  button in `home/development/herdr-app/mods/freund-tabs/main.js` next to
  GitLab (lines 160-183, the same pattern). The mod's `"place": "right"` is
  not used: the managed layout is rewritten by herdr-app-sync on every switch,
  so a docked column would not stick.
- **Right-click**: the root field `"terminal_menu": "on-screen"` in
  `freund.json`, as the mod's install notes require; without it a right-click
  still opens herdr's stock `menu`. on-screen's terminal menu keeps Split
  right/down, Zoom, right-click passthrough, Send back and Close pane under
  the paths it lists.
- **Keys** (our generated `keys.json`, `global`): `ctrl-shift-m` =
  `mod.open:on-screen`. The mod ships `cmd-shift-o` (macOS only), and
  `ctrl-shift-o` is herdr-app's `pane.split:right` in the live key map, so it
  is not taken over. `ctrl-shift-m` is unbound in every scope.
  markdown-browser's own key for "default app" is not bound: the button and
  right-click cover it.

### Editing in herdr (owner request)

No new Neovim plugin is needed for this. on-screen's **Neovim** action (letter
`v`, right-click menu) already opens a path in `nvim` in a new herdr terminal
beside the pane, and navigation between herdr panes and Neovim splits is
already done by `herdr-splits.nvim` (`home/development/herdr.nix:332`). So
"see a path → edit it in Neovim inside herdr" comes with part 2.
markdown-reader's own vim-mode editor is a second route for Markdown.

## Alternatives rejected

- **markdown-reader as a flake input**: its flake pins its own nixpkgs and
  flake-utils (two more lock entries, `follows` needed) for a single
  `buildRustPackage`; a local package is smaller and matches `pkgs/`.
- **Make markdown-reader the system `.md` default (`xdg-mime`)**: opens a
  separate terminal window outside herdr, and changes every app's `.md`
  handling.
- **Mermaid inside the quick preview** (mmdc to SVG): needs Node and Chromium
  and a fork of the preview code.
- **mdview, MarkText, Obsidian**: see the intent.
- **Neovim send-to-agent plugins** (shepherd.nvim, herdr.nvim): useful but a
  different job; separate change if wanted.
- **The mod's own keys.json**: herdr-app-sync owns `keys.json`, so mod key
  files are ignored; binding goes through our `keys` attribute.

## Risks

- **Mod API drift**: the pins were written for herdr-app 0.1.10–0.1.16; we run
  0.1.18. `herdr-app check` (run by the sync on every switch) catches load
  errors; a runtime break shows only in use. Mitigation: manual check below.
- **`ctrl-shift-m` in terminal programs**: a global herdr key is taken
  before the program sees it; no program the owner runs is known to use it.
- **Stock right-click menu replaced** in the `freund` layout: items herdr's
  own `menu` has and on-screen lacks are gone there (the `tui` layout keeps
  the stock menu). Undo is removing the field.
- **Undo leaves the key**: herdr-app-sync merges our keys into the live
  `keys.json`, so a revert leaves `ctrl-shift-m` pointing at a removed mod
  until it is deleted by hand.
- **on-screen is macOS-first**: "Reveal" uses `xdg-open` on Linux (fine),
  app-bundle detection finds nothing (fine), only CLI editors on PATH show.
- **Patches stop applying** after a future rev bump: the build fails loudly,
  nothing silent.
- **Build cost**: about 480 crates, built once per bump on p620; razer gets it
  through `just deploy-via-p620 razer`.
- **Third-party code**: both mods were read for this spec (network: none;
  programs run: git, find, sh/realpath, xdg-open, the shell's `which`). They
  run with the owner's rights inside herdr-app.

## Verification

- `nix build .#…markdown-reader` (via `just test-host p620`) and
  `markdown-reader --version` prints 1.36.0.
- First launch with an empty `HOME` (no config, no update cache) makes no
  `connect` call to the network (`strace -f -e trace=connect`).
- `just test-host p620` and `just test-host razer` build; `just check-syntax`;
  `just validate`.
- After the p620 switch: `herdr-app check ~/.config/herdr-app/mods/markdown-browser`
  and `…/on-screen` pass; both are listed in `~/.config/herdr-app/mods`.
- Manual, in herdr-app on p620:
  1. Print `../meetingai-130/intent/2026-12-08-130-premeeting-brief.md` from a
     pane one level below; right-click shows it at the top of the menu;
     **Markdown reader** opens it in a split to the right.
  2. A test file with a ```mermaid flowchart renders as a diagram in that
     split, not as code.
  3. `ctrl-shift-m` opens the on-screen list; `m` and `v` open the reader and
     Neovim.
  4. The **Markdown** button shows the panel listing the repo's
     `intent/`/`spec/`/`plan/` files; a click previews; both the preview's
     **Default app** button and a row's right-click **Open in Default app**
     open markdown-reader in a split.
