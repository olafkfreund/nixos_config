---
status: approved
issue: 3559
spec: spec/2026-12-09-3559-herdr-app-subagents.md
tiers:
  1: "standard — a fix in herdr-run's hc path; regression check is herdr-run-test.sh with a stricter fake hc"
  2: "standard — changes how every Codex run starts; checked live by a run in Herdr mode against a headless one"
  3: "light — a list and a flag in one activation block; check is the p620 build"
  4: "standard — environment of herdr-team members; checks are herdr-team-test.sh and herdr-run-test.sh"
  5: "light — documentation only; check is markdownlint"
  6: "light — an issue on the agent-mcp repository; check is its URL"
reviewers:
  - "agy (plan) — agent-team plan review; Codex runs fail until #3560 lands"
  - "codex (diff) — agent-team diff review by a provider other than the implementer"
  - "agy (diff) — second diff review, in case Codex is still down"
files:
  - home/development/herdr-run.sh
  - home/development/herdr-run-test.sh
  - home/development/agent-mcp.nix
  - home/development/herdr.nix
  - home/development/agent-env.sh
  - home/development/herdr-team.sh
  - home/development/herdr-team-test.sh
  - docs/applications/herdr.md
  - docs/tooling/agent-mcp.md
  - plan/2026-12-09-3559-herdr-app-subagents.md
dependencies: []
---

# Plan: delegated agent runs show as subagents in the Herdr app

Approved decisions, carried from the spec:

- The Agents panel (`freund-agents`) already nests a live hc terminal under the agent whose terminal is its
  `parent`. Making delegated runs such terminals is the whole visible change; no mod change.
- `herdr-run`'s hc path names its terminal `<label>-<suffix>` (valid for hc: 1-32 of `a-z 0-9 - _ .`, starting with
  a letter or digit, not shaped like an id such as `t7`), passes `--parent "$HC_TERMINAL_ID"` and `--no-notify`. The
  `↳` stays in TUI labels only.
- agent-mcp's Herdr mode goes on: `herdr.enabled = true`. In agent-mcp 5b7cceb only the Codex backend uses it; agy
  and Claude runs stay headless until agent-mcp supports them (an issue there, step 6).
- Integrations refreshed on activation: claude, codex, copilot, opencode, antigravity-cli, each only when its command
  is on `PATH`.
- `herdr-team` members get `HERDR_AGENT=<kind>`, allowed through `agent-env.sh`; the `herdr-team.sh:318` agy
  workaround stays.
- Docs: Claude, Codex and agy state comes from screen detection; their integrations add session reporting and resume.

Repo facts for the steps:

- `herdr-run` is packaged in `home/development/agent-run.nix` as `agent-env.sh` + `herdr-run.sh`, and its check runs
  `herdr-run-test.sh`; `herdr-team-test.sh` runs the same way. Both run in `just test-host`.
- The fake `hc` in `herdr-run-test.sh:442-458` accepts any `--name`, which is why the bug never failed a test.
- Codex runs through agent-mcp fail on p620 until #3560 (another session) lands. For the live checks, layer both
  that workaround (`policy.credential_paths` without `~/.npmrc`) and `{"herdr":{"enabled":true}}` through
  `AGENT_MCP_CONFIG`.
- `home/development/agent-mcp.nix` is also edited by #3560: rebase on main after it merges, before this PR merges.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a delegated run from a Claude session in the app is nested under that session's row while it works, and leaves when it ends | step 2's live run: `hc ls --json` shows a `codex-…` terminal with `parent` = `$HC_TERMINAL_ID` while it runs, none after; the owner sees the row after the deploy | pre-merge |
| O2 a delegated run returns the same result as today | the same ask headless and in Herdr mode both end `succeeded` with the expected text; `agent-mcp doctor --probe --backend codex` passes the wrapper | pre-merge |
| O3 without the app or TUI, runs stay headless as today | `herdr-run-test.sh` case `outside-herdr-exec` passes | pre-merge |
| O4 herdr-run's fallback reviews also show as subagents | `herdr-run codex bash -c 'sleep 10'` from an hc terminal makes a child terminal, checked with `hc ls` | pre-merge |

## Steps

1. `home/development/herdr-run.sh:264` and `home/development/herdr-run-test.sh:442-458`: in the test, make the fake
   `hc run` exit 1 unless `--name` matches `^[a-z0-9][a-z0-9_.-]{0,31}$` and is not `^t[0-9a-z]+$`, and record its
   argv to `$TEST_STATE/hc-argv`; assert in `hc-io-status` that the argv has `--parent lead` and `--no-notify`. Then in
   `herdr-run.sh`, name the terminal `"$label-$suffix"`, the suffix the last 6 characters of `${dir##*/}` lowercased
   and reduced to `[a-z0-9]`, and add `--parent "$HC_TERMINAL_ID" --no-notify`.
   → verify by `bash home/development/herdr-run-test.sh <built herdr-run>` → all `ok` (the built `herdr-run` is the
   `herdr-run` package in `agent-run.nix`); before the fix `hc-io-status` fails; and O4 by hand.
   Deps: none
   Traps: `set -euo pipefail` with an unset suffix; `tr` the case, never rely on `mktemp`'s alphabet.
2. `home/development/agent-mcp.nix:55`: `herdr.enabled = true;`.
   → verify by the live checks O1 and O2 from this session, with the step 1 `herdr-run` first on `PATH` and
   `AGENT_MCP_CONFIG` layering herdr on and the #3560 workaround; and `agent-mcp doctor --probe --backend codex`.
   Deps: 1
   Traps: none of the live check's settings are committed; the #3560 workaround stays out of this diff.
3. `home/development/herdr.nix:479-490`: loop over `claude codex copilot opencode antigravity-cli`, skipping one
   whose command (`claude`, `codex`, `copilot`, `opencode`, `agy`) is not on `PATH`; take the list from
   `herdr integration status --outdated-only` plus the `not installed` lines of `herdr integration status`.
   → verify by `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds.
   Deps: none
   Traps: activation runs under `set -eu`: every command keeps its `|| true` / `|| echo`.
4. `home/development/agent-env.sh:11-12` and `home/development/herdr-team.sh`, both member launchers: `up_tui`'s
   `LAUNCH` heredoc (lines 603-650) and `up_hc`'s (lines 843-895, the Herdr app path). Add `HERDR_AGENT` to
   `agent_env_names`. Both heredocs are single-quoted, so bake the member's kind into each launcher's header (as its
   other values are) and export `HERDR_AGENT` from it: `codex` for `review`, `claude` for `claude-review` and
   `claude-implement`. Add `herdr-team-test.sh` assertions that the member's environment has it, for a TUI and an hc
   launch.
   → verify by `bash home/development/herdr-team-test.sh <built herdr-team>` and `herdr-run-test.sh` → all `ok`.
   Deps: none
   Traps: `herdr-run-test.sh`'s `env-allow-list` case reads `agent_env_names` from the built `herdr-run`, so it
   follows the new name by itself.
5. `docs/applications/herdr.md` (integrations section, about lines 179-190) and `docs/tooling/agent-mcp.md:57`: state
   detection and the integrations list as above; the `herdr.enabled` row says `true` and what the owner sees.
   → verify by `markdownlint` through the pre-commit hook → passes.
   Deps: 1, 2, 3, 4
   Traps: line length 120.
6. agent-mcp repository: open an issue asking for Herdr mode on the agy-acp and claude backends, citing this plan.
   → verify by the issue URL.
   Deps: 2
   Traps: none

## Post-merge

1. Announce on the bus; pull main into `~/.config/nixos`; `just p620`, then `just deploy-via-p620 razer`; 0 failed
   units on both.
2. Reconnect `/mcp` (the agent-mcp server re-reads its config at start), run a second-opinion ask, and the owner
   confirms the nested row in the Agents panel.

## Tests

- `herdr-run-test.sh` and `herdr-team-test.sh` → all `ok` (also run by `just test-host`).
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `AGENT_BUS_ANNOUNCED=1 just test-host razer` → build.

## Rollback

Revert the merge and deploy: `herdr.enabled = false` sends every run back to headless.

## Deviations

- Step 2 is blocked: agent-mcp's `herdrWrap()` (`dist/herdr.js`) only wraps when `HERDR_ENV=1`, which only the herdr
  TUI sets; a Herdr app (hc) session sets `HC_TERMINAL_ID`. With `herdr.enabled = true` a Codex run from the app logs
  `spawning codex directly, not through herdr: not running inside herdr`. `herdr.enabled` stays `false` until
  olafkfreund/agent-mcp#98 (accept `HC_TERMINAL_ID`, pass it to the wrapper, probe there, wrap agy and claude) is
  released; then step 2 and O1/O2 follow in a later PR. Step 6 became #98, filed early with these asks.
- Step 3 keeps one `herdr integration status` call: it already lists the `outdated` and the `not installed` lines, so
  `--outdated-only` adds nothing.
- Step 5's `herdr.enabled` row stays `false`, naming agent-mcp#98.

## Evidence

- 1: 8de682b87
- 1: `bash home/development/herdr-run-test.sh <built herdr-run>` → all 30 cases ok, hc-io-status asserts --parent lead and --no-notify
- 1 red: `bash home/development/herdr-run-test.sh <herdr-run before 8de682b87>` → exit 2: hc-tty missing, the fake hc refused "↳ codex" and the run went headless
- O4: `herdr-run codex bash -c "echo o4; sleep 12"` from hc terminal t2g → t37 named codex-a0wvay with parent t2g, live while running, gone after; output o4 passed through
- O3: `bash home/development/herdr-run-test.sh <built herdr-run>` → ok outside-herdr-exec

- 1: d817b8627 (shellcheck SC2018/SC2019 in the package check)
- 1: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.path` → builds; herdr-run check (shellcheck and herdr-run-test.sh) passes

- 3: 3dd59266b
- 3: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.path` → builds

- 4: 672a06ce4
- 4: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.path` → builds; herdr-team-test.sh asserts HERDR_AGENT=codex for a TUI and an hc launch, and herdr-run-test.sh env-allow-list passes with the new name

- 5: 8b45fc984
- 5: `npx markdownlint-cli2 docs/applications/herdr.md docs/tooling/agent-mcp.md` → 0 issues
- 6: https://github.com/olafkfreund/agent-mcp/issues/98

## Review triage

- agy-plan r1: 2 findings
- agy-plan r1 F1 [blocker] step 4 missed up_hc's launcher, the Herdr app path, and the kind is not passed into the
  single-quoted launchers => fixed (12c1430a3)
- agy-plan r1 F2 a colon after the gate in reviewers: entries breaks the checker's key parsing => fixed (12c1430a3)
