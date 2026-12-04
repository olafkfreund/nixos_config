---
status: approved
issue: 3427
author: olafkfreund
---

<!-- markdownlint-disable MD013 -->

# Intent: Nexus dashboard — reliable GitHub numbers, cheaper runs, clean agent registrations

## Problem

The Nexus dashboard (#3425) is live on p620 but has gaps found in review and in use:

- **GitHub activity charts are empty.**
  - The hourly run reports `gh-failed` for commits, merged pull requests and closed issues.
  - Each query works on its own. Together they trip GitHub's search limit of 30 calls a minute: the 6-week commit search returns over 5,000 results, so the run splits it into weeks and pages, about 60 calls.
  - The run also fetches pages of the unsplit search that it then throws away.
- **Capped counts look exact.** GitHub search stops at 1,000 results. A repo or week past that limit shows 1,000 as if it were the real count.
- **Stale agent registrations.**
  - Codex keeps the `obsidian-rest` entry after Obsidian is turned off on a host.
  - agy's config syncs between hosts, so razer carries p620's entry for a wrapper razer does not have.
- **Hourly CPU cost.** Each run re-parses about 6 GB of agent session logs, though almost none of them changed since the last hour.

## Proposed outcome

- The GitHub Activity note shows commits, merged pull requests and closed issues per day on a normal hourly run, with no `gh-failed`.
- A count that hit GitHub's 1,000-result cap is shown as `≥1000` in charts, tables and front-matter.
- On a host where Obsidian is off, `codex mcp list` has no `obsidian-rest` entry. agy on razer does not offer a server that cannot start there, and p620 keeps its entry.
- A dashboard run after an idle hour takes a fraction of today's CPU time (today: about 1 min 7 s CPU).

## Affected users and systems

- p620: `obsidian-dashboard` user unit, `home/desktop/obsidian/nexus-dashboard.py`.
- p620 and razer: Codex and agy MCP config (`home/development/codex-cli.nix`, `home/development/antigravity-config.nix`).
- p510: Obsidian is off there and it does not run Codex with this config. Evaluated only; never built or deployed without the owner's OK.

## Constraints

- No new secrets and no API keys: GitHub access stays the owner's `gh` login.
- The unit hardening from #3428 and #3429 stays as it is. The cache lives under `~/.cache`, which the unit can already write.
- The agy fix must not delete p620's entry when razer syncs `~/.gemini`.
- Prompts and answers in session logs are still never read. The cache stores only the numbers the dashboard already derives.
- Out of scope: the unit hardening item in #3427, which #3428 and #3429 completed.

## Open questions

- agy on razer: drop the entry there, or install the `obsidian-rest` wrapper on razer so the synced entry works (it would reach p620's Obsidian over the network)? The draft assumes **drop it**, keeping Obsidian access on p620 only.
