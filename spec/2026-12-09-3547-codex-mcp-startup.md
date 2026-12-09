---
status: approved
issue: 3547
intent: intent/2026-12-09-3547-codex-mcp-startup.md
---

<!-- markdownlint-disable MD013 -->

# Spec: restore Codex MCP startup on p620

## Design

Findings on p620 (2026-12-09), `codex mcp list` against the store:

| Registration | Cause |
|---|---|
| `nixos`, `github` | `~/.codex/config.toml` names store paths (`mcp-nixos-3.0.1`, `github-mcp-server-0.33.0`) that garbage collection removed. Nothing in the repo writes these two entries. The live binaries are `/run/current-system/sw/bin/mcp-nixos` and `/run/current-system/sw/bin/github-mcp-server` (`modules/ai/mcp-servers.nix`). |
| `mcp-server-fetch`, `mcp-server-git` | The same kind of stale store paths. |
| `browseros` | Nothing listens on `127.0.0.1:9000`. |
| `aifactory`, `tfactory` | Their launchers run each repo's `apps/backend/.venv`, which has the `mcp` SDK 2.2.0 / 2.3.0; it no longer has `Server.list_tools`, so the server exits with "'Server' object has no attribute 'list_tools'". PFactory's venv has `mcp` 1.27.2 and starts. |
| `atlassian` | Needs an OAuth sign-in. |

Changes:

1. **NixOS and GitHub (O1, O3).** In `home/development/codex-cli.nix`, add an activation block after the `obsidian-rest` one, using its pattern (#3425): read the entry with `codex mcp get <name> --json`, and when it is missing or its command differs, `codex mcp remove` and `codex mcp add` it.
   - `nixos` → `/run/current-system/sw/bin/mcp-nixos`.
   - `github` → `sh -c 'GITHUB_PERSONAL_ACCESS_TOKEN="$(gh auth token)" exec /run/current-system/sw/bin/github-mcp-server stdio'`, the same runtime token handling as today.
   - `/run/current-system/sw/bin` always points into the active generation, so a rebuild or garbage collection never leaves the entries stale. The block runs only when `features.ai.mcp.enable` is on (the existing `mcpCfg` gate), since that is what installs the binaries.
2. **Optional registrations (O2).** The same activation sets `enabled = false` on the `mcp-server-fetch`, `mcp-server-git` and `browseros` tables when they exist and are not already disabled. Codex has no disable command, so a small `python3 -I` step edits the file and checks the result with `tomllib` before replacing it, as `codex-agent-mcp.sh` does. The registrations stay in the file and can be turned on again.
3. **AIFactory and TFactory (O1).** Outside this repository: in each repo, pin `mcp>=1.27,<2` in `apps/backend` (the version PFactory runs) and resync the venv, one PR per repo. Porting both servers to the `mcp` 2 API is a larger change and not needed to restore startup.
4. **Atlassian (O1).** The owner runs `codex mcp login atlassian` once on p620.

## Alternatives rejected

- **`codex mcp remove` for fetch, git and BrowserOS.** The issue agreed to disable them, so they can be turned back on without re-adding.
- **Profile paths in `/etc/profiles/per-user/…/bin`.** Neither binary is in the user profile; `modules/ai/mcp-servers.nix` installs them system-wide.
- **Pinning store paths through Nix string context in the activation.** That is what went stale. The `sw/bin` path follows every generation.
- **Porting AIFactory and TFactory to `mcp` 2.** Larger, and the version pin restores startup today.

## Risks

- Another session writing `~/.codex/config.toml` during activation. The edit writes a temporary file and renames it, as `codex-agent-mcp.sh` does.
- p620 and razer get the activation; razer only where `features.ai.mcp.enable` is set. p510 is not built or deployed.
- `llm-index` and `solidcraft` also name store paths. They resolve today and are outside this issue.

## Verification

- O1: after the deploy and the two factory PRs, a fresh `codex exec` on p620 reports no startup failure for `nixos`, `github`, `aifactory`, `tfactory` and `atlassian`. Before merge: each factory launcher, run with `</dev/null`, no longer prints the `list_tools` error, and `codex mcp get nixos --json` / `github` name the `sw/bin` commands after a test activation.
- O2: `codex mcp list` shows `mcp-server-fetch`, `mcp-server-git` and `browseros` as `disabled`, and a fresh session does not try to start them.
- O3: after a rebuild, `codex mcp get nixos --json` and `github` still name `/run/current-system/sw/bin/…`, and that path resolves to the active generation's binary.
