---
status: approved
issue: 3782
author: olafkfreund
---

# Intent: herdr-web-browser on p620 and razer

## Problem

When a coding agent works on a web page, the owner and the agent can't look at the
same page inside herdr-app. The agent can't read the page's console or network
errors, or take a screenshot, unless it opens a separate browser.

danieldaeschle/herdr-web-browser (v1.7.0, rev 04638d7a) adds a browser pane beside
the agent in herdr-app, with console, network and screenshot tools for agents. It
is not a plain mod:

- It is a Rust program, built with `cargo`.
- It installs itself at runtime: a command in `~/.local/bin`, mods and a key in
  `~/.config/herdr-app`, and a downloaded Chrome for Testing (~200 MB).
- Its `install-agents` writes a Claude Code skill into `~/.claude/skills/`
  (syncthing-synced) and sections into `~/.codex/AGENTS.md` and other agent
  instruction files.
- It drives Chrome through CDP, and it can copy the owner's Chrome logins
  (cookies) for sites the owner ticks, so every agent using the browser is signed
  in to them.

## Proposed outcome

- **O1.** On p620 and razer, herdr-app's + menu has Browser, and it opens a browser
  pane beside the agent that shows a local page (for example `localhost:3000`).
- **O2.** The program, its herdr-app mods and its key come from the repository
  (a package and herdr-app-sync), and nothing is downloaded or installed into the
  home folder at runtime: it uses the Chromium both hosts already have
  (`/run/current-system/sw/bin/chromium`).
- **O3.** Agents' access is the owner's choice (see open questions); whatever is
  chosen is installed from the repository, not by `install-agents`.

## Affected users and systems

- p620 and razer (herdr-app is on both); not p510.
- `pkgs/` (a new package), `home/development/herdr-app.nix` (mods, keys,
  AGENTS.local.md), possibly the Claude Code skills and Codex instructions.

## Constraints

- No runtime downloads or self-install into `~/.local/bin`, `~/.claude` or
  `~/.codex`: those are store-, HM- or syncthing-managed.
- herdr-app-sync owns `~/.config/herdr-app`; the mods and key go through it.
- No secret goes into the Nix store. The login import reads the owner's Chrome
  cookie database at runtime only, if it is allowed at all.

## Open questions

1. Chrome login import: allow it, or leave it unused or disabled? With it, every
   agent using the browser is signed in to the ticked sites.
2. Agents: give Claude Code and Codex the skill and instructions (so they open
   previews there), or only the browser pane for the owner?
