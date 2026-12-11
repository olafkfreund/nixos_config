---
status: approved
issue: 3626
intent: intent/2026-12-11-3626-herdr-powertools.md
---

# Spec: herdr-powertools mods in herdr-app

## Design

### Source

`pkgs/herdr-powertools` fetches stefanoginella/herdr-powertools at commit
`5053881d746e0cf05414cbe162ebe280b667313d` with `fetchFromGitHub` and a hash, applies our patches (below), and installs
`share/herdr-powertools/{mods,layouts,keys.windows.json}`. Nothing is built; the mods are plain JavaScript. Upgrades
are by hand: bump the rev and hash, re-read the changed upstream code, port the patches.

`home/development/herdr-app.nix` adds each chosen mod to the `herdr-app-sync` source (`linkFarm`, one
`mods/<name>` entry each), adds the names to `managed.mods`, adds the layout to the managed layouts, and merges the
keys. herdr-app-sync installs a mod only after `herdr-app check` passes, as it does for ours. No herdr-pkg, no runtime
download.

### Mods (intent question 1)

| Installed | From package | Note |
| --- | --- | --- |
| `file-editor`, `editor-links` | file-editor | editor, Markdown and HTML preview |
| `go-to-file` | go-to-file | |
| `project-search` | project-search | search and replace across the project |
| `git-panel` | git-panel | commit, branches, stashes; commit-message writer patched (P1) |
| `git-diff` | git-diff | side-by-side diff |
| `file-explorer` | file-explorer | |
| `agent-usage` | agent-usage | local only (P3) |
| `machine-stats`, `spaces-sidebar`, `mark-agents-unread`, `back-and-forward`, `powertools-settings` | their packages | |
| `side-names`, `tabs-names`, `pane-names`, `toast-names`, `hide-names` | hide-names | the layout's sidebar, tab bar, pane header and toasts are these mods; installed for the layout, with no masking key |

Left out:

- `spotify-mini`: macOS-only (intent).
- `quick-actions`: the Codex review's blocker B2. It substitutes branch names, folders and answers into script source
  (`quick-actions/vars.js:56`, `run.js:66`, `:112`), and its background writer runs agents with write permissions. It
  can come back in its own change once values travel outside the script text.

This differs from the intent's proposal in two places: the hide-names package is installed (its toggle is not bound),
because upstream's layout is built from its components, and `quick-actions` is left out for B2.

No name clashes with our 50 installed mods (checked against `~/.config/herdr-app/mods`).

### Overlaps (intent question 2)

Beside ours. `files`, `changes`, `reviewer`, `gitview` and `spaces` stay in `freund`; the Power Tools mods appear in
the `herdr-powertools` layout and on their keys. A later change drops whichever loses.

### Layout (intent question 3)

`freund` stays the default. `layouts/herdr-powertools.json` is added, patched (P4) to drop the `spotify-mini` block
(line 533). Switch with `herdr-app do layout.switch --name herdr-powertools`.

### Keys (intent question 4)

From upstream's `keys.windows.json` (Alt-based), not the Cmd file. Dropped: `ctrl-shift-h` (`hide-names.toggle`;
taken by herdr-github, #3625) and `alt-q` (quick-actions). Everything else as upstream:

| Key | Command |
| --- | --- |
| `alt-o` | go to file |
| `alt-shift-f`, `f4`, `shift-f4` | project search, next, previous |
| `alt-shift-u` | agent usage |
| `alt-e`, `alt-g` | toggle editor and Git tab names (tabs-names) |
| `alt-shift-left`, `alt-shift-right` | back, forward |
| `alt-shift-z` | undo the last file-explorer change |
| `alt-shift-1` … `alt-shift-9` | select agent N |
| `mod:file-editor`, `mod:file-explorer`, `mod:project-search`, `mod:go-to-file` sections | as upstream (scoped to the mod) |

Clash checks:

- `~/.config/herdr-app/keys.json`: none of these keys is bound (each counted 0).
- herdr-app built-ins (strings in the 0.1.21 binary): `alt-1`…`alt-9`, `alt-hjkl`, `alt-shift-hjkl`, `alt-arrows`,
  `alt-s`; none overlaps.
- Hyprland on p620: Alt is bound only inside the vimarchy submaps, never in the global map, so Alt keys reach the app.

### Patches (Codex upstream review, 5053881)

- **P1 (B1)**: `git-panel/write.js:128`, the commit writer's codex call gains `-c forced_login_method="chatgpt"`, so it
  cannot bill an API key. Its claude call needs no patch: `claude auth status` reports `forcedLoginMethod: claudeai`
  on these hosts, and no API key is in the environment (#1831).
- **P2**: `file-editor/html-preview.py:149`, the browser preview uses the static CSP (`static=True`) like the
  snapshot, so a project's HTML cannot run scripts against the preview server.
- **P3**: `agent-usage`, collection is local only: no remote machines (`main.js:387`, `:399`) and no devcontainer
  discovery (`collect.mjs:715`). The dashboard shows this machine's Claude Code, Codex and Copilot usage.
- **P4**: `layouts/herdr-powertools.json`, the `spotify-mini` block is removed.

Accepted, documented in `docs/applications/herdr.md`:

- The commit writer sends the diff (and, with nothing staged, untracked files) to the chosen agent, only when you
  press its button. Stage first.
- Remote saves in the editor and project search are not atomic (`file-editor/remote.js:26`); local saves are.
- agent-usage history files use default permissions; home directories are 0700 on all three hosts.
- `spaces-sidebar` can start a project's DDEV or Docker Compose stack, only on your click.
- File-explorer delete is permanent after a confirmation (no Trash on Linux).

### Tools (O3)

ripgrep, node, python3, gh, git and ImageMagick are already on PATH on p620, razer and p510 (checked). Nothing to add.

## Alternatives rejected

- **herdr-pkg** (upstream's installer): downloads at run time, outside the Nix store.
- **Upstream's Cmd keys mapped to Super**: Super belongs to Hyprland.
- **Patching the layout to use our sidebar and tabs instead of the `*-names` mods**: a larger patch to keep in step
  with upstream, for mods that are harmless with masking off.
- **Patching quick-actions' variable substitution**: it is a redesign (values outside the script source), not a
  local patch.
- **Adopting `herdr-powertools` as the default layout**: the intent keeps `freund`.

## Risks

- **Memory (#3606):** the new mods add timers to whichever layout loads them; herdr-app's growth is open upstream
  (#560, #1578, #1813). Mods in `herdr-powertools` only run when that layout or their view is open.
- **Upstream drift:** a bump re-reads the code; patches that fail to apply stop the build.
- **Key collisions with future herdr-app versions:** re-run the clash check at each bump.
- p510 is built and deployed only with the owner's OK.

## Verification

- O1: `nix build …customPkgs.herdr-powertools`; the HM build's sync source lists the 18 mods; after the switch,
  `ls ~/.config/herdr-app/mods` has them on each host; `grep -rn 'herdr-pkg\|curl '` on the store copy finds no
  runtime install path.
- O2: `herdr-app check` on each mod (the sync does it, and the plan runs it on a scratch copy); after the deploy, each
  key opens its mod in `herdr-powertools` (owner, live).
- O3: `rg`, `node`, `gh`, `git` on PATH on each host; P1 visible in the built `write.js`; `codex login status` →
  ChatGPT and `claude auth status` → claude.ai.
- O4: keys.json before and after: only the new keys added, none changed; `freund` still the default
  (`herdr-app status` → `"layout": "freund"`); the GitHub key `ctrl-shift-h` still opens herdr-github.
- O5: deployed on p620 and razer; p510 after the owner's OK.

## Upstream review (Codex, 5053881)

| # | Finding | Severity | Outcome here |
| --- | --- | --- | --- |
| B1 | writers do not enforce subscription login | blocker | P1; claude already forced |
| B2 | quick-actions substitutes values into script source | blocker | left out |
| B3 | layout and keys use excluded mods | blocker | `*-names` installed; spotify block removed (P4); 2 keys dropped |
| S1 | HTML browser preview runs project scripts | should-fix | P2 |
| S2 | commit writer sends diffs and untracked files | should-fix | accepted, documented |
| S3 | quick-actions background writer has write permissions | should-fix | left out with quick-actions |
| S4 | agent-usage collects from remote machines and devcontainers | should-fix | P3 |
| S5 | remote saves are not atomic | should-fix | accepted, documented |
| S6 | usage history file permissions | should-fix | accepted: home is 0700 |
| A1 | DDEV/Compose start, remote quick-action runs | accept | accepted (quick-actions out) |
