---
status: draft
issue: 3547
spec: spec/2026-12-09-3547-codex-mcp-startup.md
tiers:
  1: "standard — a new TOML-editing script with its own test"
  2: "standard — a new activation block in one Nix file, checked against a scratch CODEX_HOME"
  3: "light — one requirements line in AIFactory, with the launcher as its check"
  4: "light — one requirements line in TFactory, with the launcher as its check"
reviewers:
  - codex (plan) # agent-team: steps 1 and 2 are standard
  - codex (diff) # agent-team: a provider other than the implementer (Claude)
files:
  - home/development/codex-mcp-disable.py
  - home/development/codex-mcp-disable.test.sh
  - home/development/codex-cli.nix
  - Justfile # runs the new test with the other shell tests
  - plan/2026-12-09-3547-codex-mcp-startup.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: restore Codex MCP startup on p620

Codex on p620 fails to start eight MCP servers. Decisions from the approved spec:

- `nixos` and `github` are registered by Home Manager activation at `/run/current-system/sw/bin/mcp-nixos` and `/run/current-system/sw/bin/github-mcp-server` (installed by `modules/ai/mcp-servers.nix`), so no rebuild or garbage collection leaves them stale. `github` keeps reading its token at runtime: `sh -c 'GITHUB_PERSONAL_ACCESS_TOKEN="$(gh auth token)" exec … stdio'`.
- `mcp-server-fetch`, `mcp-server-git` and `browseros` stay registered with `enabled = false`.
- AIFactory and TFactory pin `mcp>=1.27,<2` in `apps/backend/requirements.txt` (their venvs have `mcp` 2.2/2.3, which dropped `Server.list_tools`), one PR per repo. A dry run resolves both: TFactory `mcp` 2.3.0 → 1.30.0, AIFactory without conflict.
- Atlassian needs the owner's `codex mcp login atlassian`.
- p510 is not built or deployed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a fresh Codex session on p620 initializes the NixOS, GitHub, AIFactory, TFactory and Atlassian MCP servers | a fresh `codex exec` on p620 after the deploy, the factory PRs and the owner's Atlassian login, with no startup failure for those five | post-merge |
| O2 Codex skips startup for the optional fetch, git and BrowserOS registrations on p620 | `codex mcp list` shows the three as disabled, and the fresh session does not start them | post-merge |
| O3 the declaratively managed NixOS and GitHub launchers resolve to binaries retained by the active system generation after a rebuild | after the deploy, `codex mcp get nixos --json` and `github` name `/run/current-system/sw/bin/…`, and that path resolves into the active generation | post-merge |

## Steps

1. `home/development/codex-mcp-disable.py` (new): `python3 -I codex-mcp-disable.py <config.toml> <name>...`. For each `[mcp_servers.<name>]` table present, set `enabled = false`: replace an existing `enabled = …` line inside that table, or insert one after its header. Absent names are skipped. Parse the result with `tomllib` and check every named, present server reads `enabled == false`, then write a temporary file in the same folder and `os.replace` it. When nothing changes, do not write. A config that does not parse is left untouched, with exit 1. `home/development/codex-mcp-disable.test.sh` (new) covers: one table without the key, one with `enabled = true`, one already disabled, one name absent; a second run changes nothing (same `sha256sum`); a malformed file is untouched with exit 1. Add `@bash ./home/development/codex-mcp-disable.test.sh` to the `Justfile` recipe that runs `codex-agent-mcp`'s neighbours (near line 177).
   → verify by `bash home/development/codex-mcp-disable.test.sh` → `ok`
   Deps: none
   Traps: run Python with `-I`; never touch tables other than the named ones; keep the file's other bytes as they are.
2. `home/development/codex-cli.nix`: add `home.activation.codexSystemMcp`, `lib.mkIf (mcpCfg.enable or false)`, `entryAfter [ "codexNixdMcp" "codexAgentMcp" ]`, following `codexObsidianMcp` (lines 101-113). For `nixos` compare `codex mcp get nixos --json | jq -c '[.transport.command] + (.transport.args // [])'` with `["/run/current-system/sw/bin/mcp-nixos"]`; for `github` with `["sh","-c","GITHUB_PERSONAL_ACCESS_TOKEN=\"$(gh auth token)\" exec /run/current-system/sw/bin/github-mcp-server stdio"]`. On a difference `codex mcp remove`; when missing or removed, `codex mcp add <name> -- <command> <args>`, all under `$DRY_RUN_CMD`. Then run `python3 -I ${./codex-mcp-disable.py} "$HOME/.codex/config.toml" mcp-server-fetch mcp-server-git browseros` under `$DRY_RUN_CMD`.
   → verify by `just test-host p620` → builds; then run the block's script (`nix eval --raw` of `home-manager.users.olafkfreund.home.activation.codexSystemMcp.data`) with `CODEX_HOME` set to a scratch copy of `~/.codex/config.toml` and `DRY_RUN_CMD=` → `codex mcp get nixos --json` and `github` name the `sw/bin` commands, `codex mcp list` shows fetch, git and BrowserOS disabled; a second run changes nothing; the real `~/.codex/config.toml` is unchanged (`sha256sum` before and after).
   Deps: 1
   Traps: the `$(gh auth token)` in the Nix string must reach the file literally (escape `$` as `''$` in the indented string); never print the token; HM activation runs without a login PATH, so use `${pkgs.jq}` and `${bin}/codex` as the neighbouring blocks do.
3. AIFactory (`~/Source/GitHub/AIFactory`, in a worktree off its default branch): add `mcp>=1.27,<2` with a one-line why to `apps/backend/requirements.txt`, open a PR there that names #3547, then reinstall the pin into `apps/backend/.venv` of the checkout the launcher uses.
   → verify by `bash ~/Source/GitHub/AIFactory/scripts/start-aifactory-mcp.sh </dev/null` → no `list_tools` error
   Deps: none
   Traps: leave the AIFactory checkout's branch and its other files alone.
4. TFactory (`~/Source/GitHub/TFactory`, in a worktree off its default branch; the checkout is on `sync/probe-404-1050` with three untracked files): the same pin and PR, then `uv pip install --python apps/backend/.venv/bin/python "mcp>=1.27,<2"` in the checkout the launcher uses (that venv has no pip).
   → verify by `bash ~/Source/GitHub/TFactory/scripts/start-tfactory-mcp.sh </dev/null` → no `list_tools` error
   Deps: none
   Traps: never touch the untracked files or switch that checkout's branch.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, pull `main` into `~/.config/nixos`, `just p620`, then `just deploy-via-p620 razer`.
2. The owner runs `codex mcp login atlassian` on p620.
3. O1, O2: a fresh `codex exec` on p620 (with `</dev/null`) and its startup lines; `codex mcp list`. O3: `codex mcp get nixos --json` and `github`, and `readlink -f /run/current-system/sw/bin/mcp-nixos`. Tick each on #3547 and close it.

## Tests

```bash
bash home/development/codex-mcp-disable.test.sh   # → ok
just test-host p620                                # → builds
```

Then the scratch-CODEX_HOME run of step 2 and the two launcher checks of steps 3 and 4.

## Rollback

Revert the PR and deploy; the activation only rewrites the two entries and sets `enabled = false` on three, which `codex mcp remove`/`add` or setting `enabled = true` undoes. Revert the factory PRs and reinstall their requirements to undo the pins.

## Deviations

None yet.

## Evidence

## Review triage
