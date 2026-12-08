---
status: approved
issue: 3506
author: olafkfreund
---

# Intent: open and read Markdown files from herdr, with Mermaid

## Problem

Claude and the other agents write Markdown files all day: intent, spec and plan
artifacts, meeting briefs, reports. They show up in herdr panes as plain-text
paths, for example `../meetingai-130/intent/2026-12-08-130-premeeting-brief.md`.
To read one, the owner has to copy the path and open it somewhere else.
These files often contain Mermaid diagrams, and herdr-app's built-in Markdown
view (gpui TextView, used by the shipped `files` mod) shows a mermaid block as
plain code. No `.md` default app is set on the desktop (`xdg-mime query
default text/markdown` is empty).

## Proposed outcome

- A Markdown path printed in a herdr pane can be opened from herdr's
  right-click menu (or a key), and the file is shown rendered in a herdr pane.
- A panel lists the Markdown files of the focused pane's project; clicking one
  previews it.
- In the full view, Mermaid diagrams (flowchart, sequence, state, class, ER,
  Gantt, pie, xychart and the others markdown-reader supports) are drawn, not
  shown as code.

Chosen tools (owner-approved 2026-12-08):

- `markdown-reader` (leboiko/markdown-reader, crate `markdown-tui-explorer`,
  MIT): a terminal Markdown reader that draws Mermaid as Unicode text in any
  terminal, so it works inside herdr panes. Not in nixpkgs; it ships a flake.
- herdr-app mod `markdown-browser` (ohneda/herdr-markdown-browser): the
  Markdown file panel and quick preview.
- herdr-app mod `on-screen` (kerembakir/herdr-mods, "Open paths and links"):
  lists paths on screen in the right-click menu and on a key.

Rejected: mdview (astrosteveo) draws diagrams only in a direct Kitty session,
needs Node, Puppeteer and Chromium, and its GitHub repo returned "not found";
MarkText or Obsidian as default app (diagrams only outside herdr).

## Affected users and systems

- Owner, in herdr-app on p620 and razer (the hosts that run herdr-app).
- `home/development/herdr-app.nix` (mods list, keys) and a new package or flake
  input for markdown-reader.
- p510 is untouched unless it imports the same Home Manager module; if it does,
  building it needs the owner's OK.

## Constraints

- Third-party mods are pinned by rev and hash, like `terminal-ids` and
  `tui` in `herdr-app.nix`, and read before they are added (herdr.dev does not
  review mods).
- Mods must not override existing keys: ctrl+hjkl / alt+hjkl (splits),
  ctrl-shift-u, ctrl-shift-d and the rest of the current map.
- markdown-reader must come from the binary cache or build locally without an
  overlay on a deep package (cache-poisoning rule).
- No network use at view time.

## Open questions

1. Add markdown-reader as a flake input (its own flake) or as a local package
   under `pkgs/`? Decided in the spec unless the owner has a preference.
2. Should markdown-reader also become the system default app for `.md`
   (`xdg-mime`), so the mods' "Open in Default app" uses it? That opens a
   terminal window outside herdr; the alternative is patching the mods to open
   it in a herdr pane instead.
3. The on-screen mod's key is `cmd-shift-o`; which key on Linux?
