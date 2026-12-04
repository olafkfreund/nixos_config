# Obsidian Nexus feeds

The Nexus vault (`~/Documents/Nexus`, p620) is fed by four Home Manager user units from
`home/desktop/obsidian/nexus.nix` (#3425):

| Unit | Trigger | Writes |
| ---- | ------- | ------ |
| `obsidian-github-docs` | daily 06:30 | `70 GitHub/<repo>/` and `GitHub MOC.md` |
| `obsidian-report-nixos-updates` | daily 07:45 UTC | `60 Reports/NixOS-Updates/` from the Gmail draft |
| `obsidian-report-morning` | path unit on `~/.cache/oma-morning-repo/summary.txt` | `60 Reports/Morning-Repo/` |
| `obsidian-dashboard` | hourly | `60 Reports/Dashboard/` (GitHub, agents, time per project) |

Every file they write is generated and read-only (mode 0444). Wakapi (`features.wakapi`, `127.0.0.1:3456`) supplies
the editor time in the dashboard.

## Hardening exception

These units are an exception to AGENTS.md rule 2:

- **No `DynamicUser` and no `ProtectHome = true`:**
  - The units must run as the owner, because they use the owner's `gh` login and `gog` keyring.
  - They read the owner's session logs and `~/.wakatime.cfg`, and write into the vault in `$HOME`.
- **What they get instead:**
  - `NoNewPrivileges`, `PrivateTmp` and `ProtectSystem = "strict"`;
  - `ProtectHome = "read-only"`, with write access only to:
    - the vault;
    - `~/.cache` and `$XDG_RUNTIME_DIR`;
    - `~/.config/gh`, `~/.config/gogcli`, `~/.config/gogmail`, `~/.local/share/gogcli` and `~/.local/state/gh` (token refresh).

## Caches

`obsidian-dashboard` keeps two kinds of cache in `~/.cache/obsidian-dashboard/` (mode 0600, #3427):

| File | Holds |
| ---- | ----- |
| `commits-<monday>.json` | One finished week of commits: each commit's day and repository name, and whether the week hit GitHub's 1,000-result cap. Reused for 7 days. |
| `sessions.json` | Per agent session log: its path, mtime and size, and the active seconds per day and project name. |

Message text is never stored. Deleting either file is safe: the next run rebuilds it, slower.

GitHub searches are spaced at about 27 requests a minute. A rate-limited search waits a minute and is tried once more.
A count that hit GitHub's cap shows as `≥1000` and adds a `<name>_capped: true` property.

## Agent registrations

`obsidian-rest` is registered for Claude Code, Codex and agy only where Obsidian is on (p620). Where it is off,
activation removes the entry this repo added. An entry with another command is left alone.

`~/.gemini/config/mcp_config.json` is per host since #3427. It is no longer synced, so razer can drop the entry
without removing p620's. A server you add to agy by hand is added on each host.

## Owner setup for Wakapi

1. Sign up at <http://127.0.0.1:3456>.
2. Write `~/.wakatime.cfg`:

   ```ini
   [settings]
   api_url = http://127.0.0.1:3456/api
   api_key = <key from Wakapi>
   ```

Open follow-ups: #3427.
