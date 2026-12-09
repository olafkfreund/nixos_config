---
status: approved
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
| O1 a fresh Codex session on p620 initializes the NixOS, GitHub, AIFactory, TFactory and Atlassian MCP servers | the O1/O2 session check under Post-merge lists all five servers, and its log has no `startup failed` or `unavailable` line naming any of them | post-merge |
| O2 Codex skips startup for the optional fetch, git and BrowserOS registrations on p620 | `codex mcp list` shows the three as disabled, and the same session neither lists them nor logs a startup line for them | post-merge |
| O3 the declaratively managed NixOS and GitHub launchers resolve to binaries retained by the active system generation after a rebuild | after the deploy, `codex mcp get nixos --json` and `github` name `/run/current-system/sw/bin/…`, and `test -x` and `readlink -e` succeed for both `mcp-nixos` and `github-mcp-server` there | post-merge |

## Steps

1. `home/development/codex-mcp-disable.py` (new): `python3 -I codex-mcp-disable.py <config.toml> <name>...`. For each `[mcp_servers.<name>]` table present, set `enabled = false`: replace an existing `enabled = …` line inside that table, or insert one after its header. Absent names are skipped. Parse the original with `tomllib` first and exit 1 without writing when it does not parse; then parse the result and check every named, present server reads `enabled == false`, then write a temporary file in the same folder and `os.replace` it. When nothing changes, do not write. A config that does not parse is left untouched, with exit 1. `home/development/codex-mcp-disable.test.sh` (new) covers: one table without the key, one with `enabled = true`, one already disabled, one name absent; a second run changes nothing (same `sha256sum`); a malformed file is untouched with exit 1, including a repairable one whose target table has a bare `enabled =` line (same `sha256sum` before and after). Add `@bash ./home/development/codex-mcp-disable.test.sh` to the `Justfile` recipe that runs `codex-agent-mcp`'s neighbours (near line 177).
   → verify by `bash home/development/codex-mcp-disable.test.sh` → `ok`
   Deps: none
   Traps: run Python with `-I`; never touch tables other than the named ones; keep the file's other bytes as they are.
2. `home/development/codex-cli.nix`: add `home.activation.codexSystemMcp`, `lib.mkIf (mcpCfg.enable or false)`, `entryAfter [ "codexNixdMcp" "codexAgentMcp" ]`, following `codexObsidianMcp` (lines 101-113). For `nixos` compare `codex mcp get nixos --json | jq -c '[.transport.command] + (.transport.args // [])'` with `["/run/current-system/sw/bin/mcp-nixos"]`; for `github` with `["sh","-c","GITHUB_PERSONAL_ACCESS_TOKEN=\"$(gh auth token)\" exec /run/current-system/sw/bin/github-mcp-server stdio"]`. On a difference `codex mcp remove`; when missing or removed, `codex mcp add <name> -- <command> <args>`, all under `$DRY_RUN_CMD`. Then run `python3 -I ${./codex-mcp-disable.py} "$HOME/.codex/config.toml" mcp-server-fetch mcp-server-git browseros` under `$DRY_RUN_CMD`.
   → verify by `just test-host p620` → builds; then run the block's script (`nix eval --raw` of `home-manager.users.olafkfreund.home.activation.codexSystemMcp.data`) with `HOME` set to a new temporary folder, `CODEX_HOME` to its `.codex` subfolder holding a copy of `~/.codex/config.toml`, and `DRY_RUN_CMD=`, so neither `codex` nor the disable script can reach the real file → `codex mcp get nixos --json` and `github` name the `sw/bin` commands, `codex mcp list` shows fetch, git and BrowserOS disabled; a second run changes nothing; the real `~/.codex/config.toml` is unchanged (`sha256sum` before and after).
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
3. O1, O2: `RUST_LOG=codex_mcp=debug,codex_mcp_startup=debug codex exec --skip-git-repo-check "List the MCP servers whose tools you can call, one name per line, nothing else." </dev/null > out 2>&1` on p620 (the prompt is an argument; stdin is closed so it is not read). The reply lists `nixos`, `github`, `aifactory`, `tfactory` and `atlassian`; `grep -E 'startup failed|unavailable' out` names none of them; `mcp-server-fetch`, `mcp-server-git` and `browseros` appear neither in the reply nor in any startup line; `codex mcp list` shows those three `disabled`. O3: `codex mcp get nixos --json` and `github`, then `test -x` and `readlink -e` on `/run/current-system/sw/bin/mcp-nixos` and `/run/current-system/sw/bin/github-mcp-server`. Tick each on #3547 and close it.

## Tests

```bash
bash home/development/codex-mcp-disable.test.sh   # → ok
just test-host p620                                # → builds
```

Then the scratch-CODEX_HOME run of step 2 and the two launcher checks of steps 3 and 4.

## Rollback

Revert the PR and deploy; the activation only rewrites the two entries and sets `enabled = false` on three, which `codex mcp remove`/`add` or setting `enabled = true` undoes. Revert the factory PRs and reinstall their requirements to undo the pins.

## Deviations

- Step 2: the block reads `${CODEX_HOME:-$HOME/.codex}/config.toml`, not a fixed `$HOME/.codex/config.toml`, so the disable script edits the same file as `codex` itself. `jq --args` needs `--` before the command, or it reads `sh -c`'s `-c` as its own option (found by the second scratch run, which re-added `github`).

## Evidence

- 1: a9a778347
- 1: `bash home/development/codex-mcp-disable.test.sh` → ok
- 1: `python3 -I home/development/codex-mcp-disable.py <copy of ~/.codex/config.toml> mcp-server-fetch mcp-server-git browseros` → three `enabled = false` lines, each directly after its table header; nothing else changed

- 2: 4b8ecde75
- 2: `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds nixos-system-p620
- 2: `the codexSystemMcp script run twice with HOME and CODEX_HOME in a scratch folder` → nixos `["/run/current-system/sw/bin/mcp-nixos"]`, github `["sh","-c","GITHUB_PERSONAL_ACCESS_TOKEN=\"$(gh auth token)\" exec /run/current-system/sw/bin/github-mcp-server stdio"]`, fetch, git and BrowserOS disabled; second run unchanged; real ~/.codex/config.toml sha256 unchanged

- 3: `gh pr view 2324 -R olafkfreund/AIFactory` → open, pins mcp>=1.27,<2 in apps/backend/requirements.txt
- 3: `bash ~/Source/GitHub/AIFactory/scripts/start-aifactory-mcp.sh </dev/null` → no list_tools error (venv mcp 1.30.0)
- 4: `gh pr view 1763 -R olafkfreund/TFactory` → open, the same pin
- 4: `bash ~/Source/GitHub/TFactory/scripts/start-tfactory-mcp.sh </dev/null` → no list_tools error (venv mcp 1.30.0)
- O1: `RUST_LOG=codex_mcp=debug codex exec "List the MCP servers whose tools you can call…" </dev/null` → before the deploy: aifactory and tfactory listed with no startup failure (nixos, github and atlassian not yet)

- 1: a56ff8643
- 1: `bash home/development/codex-mcp-disable.test.sh` → ok, now with multi-line string, quoted header, inline comment and exit-1 cases
- 2: `the codexSystemMcp script with nixos set to enabled = false in the scratch config` → nixos enabled true after the rerun; second run unchanged; real config unchanged
- 2: `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds nixos-system-p620 (after the review fixes)

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] the scratch activation passes $HOME/.codex/config.toml to the disable script, so it could edit the live config => fixed (bf11f0e0e)
- codex-plan r1 F2 [blocker] codex exec </dev/null has no prompt, and no startup failure does not prove the five servers started => fixed (bf11f0e0e)
- codex-plan r1 F3 [blocker] readlink -f accepts a missing path, and O3 checked only mcp-nixos => fixed (bf11f0e0e)
- codex-plan r1 F4 the disable script parsed only the edited TOML, so a repairable malformed file could be overwritten => fixed (bf11f0e0e)
- codex-diff r1: 5 findings
- codex-diff r1 F1 the disable script took a header-like line inside a multi-line string for a table => fixed (a56ff8643)
- codex-diff r1 F2 a quoted table header such as [mcp_servers."browseros"] was not matched => fixed (a56ff8643)
- codex-diff r1 F3 a nixos or github entry with the right command but enabled = false stayed disabled => fixed (a56ff8643)
- codex-diff r1 F4 replacing the enabled line dropped its inline comment => fixed (a56ff8643)
- codex-diff r1 F5 the malformed-file test accepted any nonzero exit, not exactly 1 => fixed (a56ff8643)
