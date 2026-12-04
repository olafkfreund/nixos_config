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

## Owner setup for Wakapi

1. Sign up at <http://127.0.0.1:3456>.
2. Write `~/.wakatime.cfg`:

   ```ini
   [settings]
   api_url = http://127.0.0.1:3456/api
   api_key = <key from Wakapi>
   ```

Open follow-ups: #3427.
