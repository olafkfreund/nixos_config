---
name: obsidian
description: >-
  Read, write, search and reorganise notes in the Nexus Obsidian vault (~/Documents/Nexus): find, edit, rename or move notes without breaking links, and file new notes in the right area. Triggers: "my notes", "my vault", "Obsidian", "Nexus".
---

# The Nexus vault

One vault: `~/Documents/Nexus`. It is a plain Markdown directory.

| Folder | Holds |
|---|---|
| `00 Home` | start page and the maps of content (MOCs) |
| `10 Inbox` | unsorted new notes |
| `20 Work` | `Synechron`, `Clients/<client>` |
| `30 Meetings` | meetingai output |
| `40 Knowledge` | `NixOS`, `Linux`, `Kubernetes`, `Cloud`, `Terraform`, `AI`, `DevOps-Wiki` |
| `50 Personal` | personal notes |
| `60 Reports` | generated reports; `60 Reports/Dashboard/` holds the hourly dashboard notes |
| `70 GitHub` | generated copies of repository docs, read-only |
| `80 Templates` | note templates |
| `90 Archive` | retired notes |

## Rules

- **Never edit `60 Reports` or `70 GitHub`.** Both are generated; a feed overwrites or deletes whatever changes there.
  Change the source instead (the repository, or the report's producer). That includes the hourly dashboard notes in
  `60 Reports/Dashboard/`, which are read-only.
- **Never edit `.obsidian/`.** It is app state.
- **A new note goes in the right area** and links up to that area's map of content, `<Area> MOC.md`. If no area fits,
  put it in `10 Inbox`.
- **Keep the link style of the note being edited** (`[[wikilink]]` or `[text](file.md)`). Do not convert one to the
  other.
- **Move or rename only with `notesmd-cli move`** (short alias `ob`), so every link is updated:

  ```bash
  notesmd-cli move --vault Nexus "Old Note Name" "New Note Name"
  ```

  Never use `mv` plus `sed`: it misses heading anchors, block references and aliases.
- **Credential notes are off limits.** Never open, read, grep or quote a note whose filename matches, in any letter
  case: `key`, `token`, `password`, `passwd`, `login`, `credential`, `secret`, `oauth`, `ssh keys`, `api` as a word, or
  `NI Number`. If unsure whether a note is one of these, ask the owner. Those notes are also in the vault's `.gitignore`
  and in Obsidian's excluded files. A vault-wide content search must exclude them too.

## Tools

- **Obsidian open:** use the `obsidian-rest` MCP server (search, read, patch through the running app).
- **Obsidian closed, or no MCP server:** use the file tools (`Read`, `Write`, `Edit`, `Grep`, `Glob`) on the folder.
- **Obsidian syntax:** use the `obsidian-markdown` skill for notes (wikilinks, embeds, callouts, properties), the
  `obsidian-bases` skill for `.base` files, and the `json-canvas` skill for `.canvas` files.
- `notesmd-cli` (`ob`) is for `move` only. `obsidian-cli` is a different tool bundled with the desktop app, and `obs`
  is OBS Studio.

## Editor time on the dashboard

`60 Reports/Dashboard/Time.md` shows editor hours once the owner has an account on the local Wakapi
(`http://127.0.0.1:3456`) and has written `~/.wakatime.cfg`:

```ini
[settings]
api_url = http://127.0.0.1:3456/api
api_key = <key from Wakapi>
```

The owner writes that file. Never read it, print it or put the key anywhere else.

## Safety

- State the note and its destination before running `move`.
- Ask before deleting a note.
