---
status: approved
issue: 3559
intent: intent/2026-12-09-3559-herdr-app-subagents.md
---

# Spec: delegated agent runs show as subagents in the Herdr app

## Findings this design rests on

- The Agents panel (`home/development/herdr-app/mods/freund-agents/main.js:237-246`) nests every live hc terminal
  whose `parent` is an agent's terminal under that agent's row. `hc run` sets `parent` to the terminal it is started
  from, or to `--parent <t>`. Checked from this session (`t2g`): `hc run --bg --name sub-codex -- sleep 15` made `t36`
  with `parent: t2g`, shown nested, and hc typed `<hc>t36 sub-codex exited (exit 0)` into the session's input.
- agent-mcp's Herdr mode (`herdr.enabled`, off at `home/development/agent-mcp.nix:55` since #3316) starts the backend
  through the wrapper `herdr-run <label> <command…>`. In the deployed agent-mcp (5b7cceb) only the Codex backend uses
  it (`dist/backends/codex.js`); agy (ACP) and Claude runs are always headless.
- `herdr-run`'s hc path (`home/development/herdr-run.sh:264`) runs `hc run --bg --keep --name "↳ $label"`. hc now
  refuses that name (`use 1-32 of a-z 0-9 - _ . starting with a letter or digit`), so `herdr-run` always falls back
  to `headless` (traced with `bash -x`). Its TUI path is unaffected: TUI tab labels allow `↳`.
- `herdr integration status` on p620: claude v11, codex v10, copilot v4 and opencode v13 are current;
  `home.activation.herdrIntegrations` (`home/development/herdr.nix:479-490`) only refreshes claude, codex and
  antigravity-cli.
- Nothing sets `HERDR_AGENT`; `agent-env.sh:11` drops variables not on its allow-list. `herdr-team.sh:318` accepts
  an empty pane agent for agy as a workaround for agy not being detected.

## Design

1. **`herdr-run`'s hc terminal** (`home/development/herdr-run.sh:264`): name it `<label>-<suffix>`, the suffix the
   last characters of the run's temporary directory lowercased to `[a-z0-9]`, so it is valid, at most 32 characters,
   unique and not shaped like an id. Pass `--parent "$HC_TERMINAL_ID"` explicitly and `--no-notify`, so the caller's
   input does not get an `<hc>` note per run: agent-mcp already returns the result. The `↳` stays only in the TUI
   label.
2. **agent-mcp Herdr mode on** (`home/development/agent-mcp.nix:55`): `herdr.enabled = true`. The wrapper is
   `herdr-run` on `PATH` (installed by `home/development/agent-run.nix`). agent-mcp's doctor already probes the
   wrapper (a line must come back undecorated, in the wrapper's process group) and runs headless when it is missing.
3. **agy and Claude runs**: not possible from this repository. Open an agent-mcp issue asking for Herdr mode on the
   agy-acp and claude backends; this spec does not wait for it.
4. **Integrations** (`home/development/herdr.nix:483`): refresh `claude codex copilot opencode antigravity-cli`, each
   only when its command is on `PATH`, using `herdr integration status --outdated-only` plus the `not installed`
   lines.
5. **`HERDR_AGENT`**: add it to `agent-env.sh`'s allow-list and set it to the member's kind in `herdr-team.sh`'s
   launcher, so wrapped members are detected as the docs describe. The `herdr-team.sh:318` workaround stays until a
   run shows agy detected without it.
6. **Docs**: `docs/applications/herdr.md` states that Claude, Codex and agy state comes from screen detection (their
   integrations add session reporting and resume), and lists the integrations refreshed; `docs/tooling/agent-mcp.md`
   documents `herdr.enabled = true` and the subagent row.

## Alternatives rejected

- **Make `freund-agents` poll `agent-mcp runs observe` and draw runs itself** (agy's first suggestion): duplicates the
  nesting and live state hc already gives a child terminal, and shows nothing the owner can open.
- **Report runs with `herdr pane report-agent` / `report-metadata`**: TUI socket only; the app runs on hc.
- **`herdr agent start` for delegated runs**: TUI only, needs a pane per run, and loses agent-mcp's structured
  protocol.
- **Rewrite `herdr-team` on `agent start` / `agent prompt --wait`**: it needs its scope, environment filtering and
  turn files; no gain.

## Risks

- **Output through the wrapper**: a Codex run's JSON stream passes through `herdr-run`'s feeder. The doctor probe and a
  direct comparison (Verification O2) cover it; if it fails, Herdr mode goes back off.
- **Terminals left behind**: a killed run must not leave a live child. `herdr-run` already kills its terminal on exit
  and on interrupt (`close_pane`); `--keep` is kept as today.
- **Another session edits `agent-mcp.nix`** for the `~/.npmrc` bug (#3560): merge after it, or rebase; the two edits
  touch different keys.
- **Codex reviews are down** until #3560 lands; this task's plan and diff reviews use agy, or wait.
- p620 and razer only; p510 is not touched.

## Verification

- O1: from this Claude session in the app, before merge: `AGENT_MCP_CONFIG` layering `{"herdr":{"enabled":true}}`
  and the worktree's `herdr-run` first on `PATH`, start a Codex ask; while it runs, `hc ls --json` shows a terminal
  named `codex-…` with `parent` equal to `$HC_TERMINAL_ID` and `state: live`, and it is gone after the run. After the
  deploy, the owner sees the row nested under the session.
- O2: the same ask, headless and in Herdr mode, both end `succeeded` with the expected final text;
  `agent-mcp doctor --probe --backend codex` reports the wrapper passing.
- O3: `herdr-run-test.sh` (run by the package's check in `agent-run.nix`) still passes its no-herdr case: with
  neither `HERDR_ENV` nor `HC_TERMINAL_ID`, `herdr-run` execs the command directly.
- O4: `herdr-run codex bash -c 'sleep 10'` from an hc terminal makes a child terminal (not headless), checked by
  `hc ls`.
