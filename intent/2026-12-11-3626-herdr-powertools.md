---
status: approved
issue: 3626
author: olafkfreund
---

# Intent: herdr-powertools mods in herdr-app

## Problem

To read what an agent changed, search the project, make a small fix or commit, the owner leaves herdr-app for an
editor, lazygit or a browser. herdr-app has panels for files, changes, issues, Actions and plans, but no editor, no
project-wide search, no Git history view, and no view of how much of the week's agent limits are used.

[stefanoginella/herdr-powertools](https://github.com/stefanoginella/herdr-powertools) (Apache-2.0, built against
herdr-app 0.1.21, the version installed here) is a set of herdr-app mods for that:

- file editor, go to file, project search and replace;
- Git panel and side-by-side Git diff;
- agent usage for Claude, Codex and Copilot;
- machine stats, spaces sidebar, mark agents unread, back and forward, quick actions and settings.

It also ships its own layout and key bindings.

Upstream installs through the herdr-pkg manager at run time, which downloads each mod from GitHub into
`~/.config/herdr-app/mods/`. That doesn't fit this repository, where herdr-app-sync owns the mods and copies them in
from the Nix store.

## Proposed outcome

- **O1.** The chosen Power Tools mods are installed in herdr-app on every host that runs it, from a pinned upstream
  revision, through herdr-app-sync. Nothing is downloaded at run time.
- **O2.** Each installed mod opens and works: its key or command opens it, and `herdr-app check` passes on it.
- **O3.** The tools they call (ripgrep, node, gh, git, and claude or codex for commit messages) are available to them.
  None asks for an API key.
- **O4.** No existing herdr-app key, mod or panel changes meaning unless the owner chose it, and the `freund` layout
  still works.
- **O5.** It works on p620, razer and p510.

## Affected users and systems

- The owner, in herdr-app on p620, razer and p510.
- `home/development/herdr-app.nix` (the managed mods, keys and layouts) and `pkgs/herdr-app-sync`.
- Mods already running that some Power Tools mods overlap:
  - the Files panel and `file-explorer`;
  - the Changes and Review panels and `git-diff` / `git-panel`;
  - the `freund` layout and the `herdr-powertools` layout;
  - `freund-agents` and `spaces-sidebar`.
- `agent-usage` reads local Claude Code, Codex and Copilot session files.

## Constraints

- Declarative: a pinned revision with a hash, copied in by herdr-app-sync, never herdr-pkg or a runtime download.
- Upstream code is reviewed at the pinned revision before it lands, because the mods run shell commands, Git
  actions and file writes in the owner's projects.
- No API key (#1831). The commit-message writer may call `claude` or `codex` only with their subscription sign-in.
- Upstream's keys use `cmd`, which is Super on Linux and taken by Hyprland, so its keys need Linux bindings here.
- `spotify-mini` is macOS-only and stays out.
- p510 is built and deployed only with the owner's OK.

## Open questions

1. **Which mods?** Proposed: all except `spotify-mini` (macOS-only) and `hide-names` (screen-share masking).
2. **Overlaps:** for files, diffs and the sidebar, should Power Tools' mods replace ours, sit beside them, or be
   left out? Proposed: beside them, so both can be tried, and drop the losers in a later change.
3. **Layout:** keep `freund` as the default and add `herdr-powertools` as a second layout to switch to, or adopt
   it? Proposed: keep `freund` as the default and add `herdr-powertools`.
4. **Keys:** upstream's `cmd` keys become `ctrl-shift` or `ctrl-alt` keys where free. Proposed: the spec lists each
   key with its clash check. #3625 proposed `ctrl-shift-h` for herdr-github, which upstream's Windows keys use for
   Hide Names; leaving out Hide Names avoids that clash.
