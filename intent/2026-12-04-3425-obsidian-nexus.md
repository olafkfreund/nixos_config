---
status: approved
issue: 3425
author: olafkfreund
---

# Intent: feed the Nexus vault and give every agent the same Obsidian tools

## Problem

The owner is merging three Obsidian vaults into one vault, `~/Documents/Nexus`, as the hub for notes, reports and
documentation. The merge itself happens outside this repository. The rest is configuration this repository owns, and
today none of it reaches the vault:

- **GitHub documentation:** the README and `docs/` of the owner's repositories exist only on GitHub. Nothing mirrors
  them anywhere local.
- **NixOS update report:** a claude.ai cloud routine ("NixOS Daily Update Check", 07:00 UTC) writes it as a Gmail
  draft. It runs in the cloud and cannot write to disk.
- **Morning repo report:** the `omarchy-voice-routine-morning-repo` timer (weekdays 08:00) writes
  `~/.cache/oma-morning-repo/rows.tsv` and `summary.txt`, then shows a table in a terminal. Nothing keeps it.
- **Agent access:**
  - Only Claude Code has an Obsidian MCP (`obsidian-rest`, p620); Codex and agy have none.
  - No agent has a skill for Obsidian's own formats (callouts, embeds, properties, `.base` and `.canvas` files).
  - The `obsidian` skill describes the three old vaults.
- **Old paths:**
  - meetingai exports into the old Synechron vault (`hosts/common/nixos/omarchy-meetingai.nix:25`).
  - `OBSIDIAN_VAULT_PATH` points at `~/Documents/Caliti`, a vault that no longer exists (`Users/common/base-home.nix:21`,
    `home/shell/bash.nix:144`, `home/shell/zsh.nix:184`).
  - `ai.mcp.obsidian.vaultPath` is unset.

## Proposed outcome

On p620, with Nexus open in Obsidian:

- `70 GitHub/<repo>/` holds a read-only copy of each non-archived repository's README and docs, refreshed daily.
- `60 Reports/NixOS-Updates/` gets a dated note on each day the routine writes a draft.
- `60 Reports/Morning-Repo/` gets a dated note each time the morning report runs.
- Claude Code, Codex and agy all list the same `obsidian-rest` server, and all three have the Obsidian format skills
  and a rewritten `obsidian` skill for Nexus.
- meetingai writes new meetings to `30 Meetings/`, and the vault path variables name Nexus.

## Affected users and systems

- p620 gets the feeds and the MCP registrations (the Obsidian app runs only there).
- razer gets the skills and the path changes; its Obsidian app stays off (#370).
- p510 is not built or switched.
- New: a Home Manager module for the feeds. Changed: the Codex and agy MCP setup, the skills registry, the `obsidian`
  skill, meetingai, the shell variables and the MCP vault path.

## Constraints

- **Secrets:** no secret goes into the Nix store. `gh` and `gog` use the owner's existing login, and the REST key stays
  at its agenix runtime path.
- **Generated notes:** they are read-only, written atomically, and never deleted outside their own folder.
- **Notes the owner writes:** nothing touches them.
- **Credential-named notes:** agents must not read them. The `obsidian` skill says so.
- **Public repository:** the skill names folders only, not client details.
- **Shared MCP wiring:** the existing Claude Code `obsidian-rest` behaviour (loopback HTTP, gated on the app) stays as
  #3406 left it.

## Open questions

Decided by the owner at approval (2026-12-04), on the recommendations below.

Recommendations first:

1. **How to read the Gmail draft:** with the `gog` CLI, using the owner's existing Google login (recommended). The
   alternative is to change the cloud routine to also write the report somewhere local can fetch.
2. **Which hosts get the feeds:** p620 only (recommended), because Nexus is not synced to razer.

## Amendment (2026-12-04): dashboard and editor time

After seeing the first start page, the owner asked for more on it, in this same issue:

- **Open GitHub work:** all open issues and pull requests across the non-archived repos.
- **GitHub activity charts:** commits, merged PRs and closed issues per day, plus CI failures per repo.
- **Agent work charts:** agent-mcp runs per backend, success rate, and tokens per day.
- **Time per project,** from four sources:
  - Claude Code and Codex session logs;
  - git commits;
  - meeting durations;
  - a new self-hosted editor time tracker, Wakapi, which speaks the WakaTime protocol. Its clients are VS Code,
    Neovim and Zed.

Added outcome:

- `60 Reports/Dashboard/` holds four generated notes (GitHub Work, GitHub Activity, Agent Work, Time). Each has
  Mermaid charts and tables, refreshed hourly, and the start page embeds them.
- Wakapi runs on p620 on loopback only, and the three editors on p620 report to it.

Added affected systems and constraints:

- **Wakapi:** a new system service on p620 (`services.wakapi`, SQLite), hardened like every service, on loopback only.
- **Secrets:** a new agenix secret holds its password salt. The owner creates it.
- **API key:** the WakaTime client reads it from `~/.wakatime.cfg`, which the owner writes after signing up in the
  local Wakapi. It never enters the Nix store or the repo.
- **Editors:** the VS Code, Neovim and Zed WakaTime plugins are installed on p620 only.
- **Personal data:** the dashboard reads local session logs and agent run records. It writes only counts, durations
  and project names into the vault, never prompts or message text.
