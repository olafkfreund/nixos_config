---
status: approved
issue: 3650
spec: spec/2026-12-12-3650-lean-team-members.md
tiers:
  1: "standard — launch flags plus a tool list without Edit and Write for reviewers; the package's team test is the check"
  2: "light — documentation; check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review, a provider other than Claude, which implements every step"
files:
  - home/development/herdr-team.sh
  - home/development/herdr-team-test.sh
  - docs/applications/herdr.md
  - plan/2026-12-12-3650-lean-team-members.md
dependencies: []
---

# Plan: lean herdr team Claude members

herdr team Claude members start lean, following craicoverflow/herdr-spec-kit (MIT) `adapters.py` `lean_args`:

- connectors off (`ENABLE_CLAUDEAI_MCP_SERVERS=false` in the env, `"disableClaudeAiConnectors": true` in the
  settings file);
- `--exclude-dynamic-system-prompt-sections`;
- `SLASH_COMMAND_TOOL_CHAR_BUDGET=2000`;
- `--strict-mcp-config` with an empty `--mcp-config`;
- a role `--tools` list, and `--disable-slash-commands` for `claude-review` only.

Approved decisions:

- The herdr-plus project pane is not changed: it is the owner's interactive session.
- The values are constants in `claude_argv`: two fixed roles need no config options.
- MCP servers are dropped: members report through files.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a member's launch is lean and its prompt well under half of today's | team test asserts argv and env; a live `claude -p` with the member's flags shows tokens | pre-merge |
| O2 claude-review has no Edit or Write and no slash commands; claude-implement keeps Edit and Write | team test asserts both tool lists and the review-only flag; the live init event lists the tools | pre-merge |
| O3 hooks, permission modes and model or effort overrides unchanged | the existing team test assertions keep passing | pre-merge |

## Steps

1. `home/development/herdr-team.sh` `claude_argv` (lines 81-95) and `home/development/herdr-team-test.sh`:
   - the settings `jq` adds `disableClaudeAiConnectors: true` beside `hooks`;
   - write `"$2/claude-mcp.json"` as `{"mcpServers":{}}`;
   - local `tools=Bash,Read,Glob,Grep,ToolSearch`, and `extra=(--disable-slash-commands)`; for `claude-implement`
     `tools=Bash,Read,Edit,Write,Glob,Grep,ToolSearch` and `extra=()`;
   - `argv=(agent-env env -u ANTHROPIC_API_KEY -u ANTHROPIC_API_KEY_FILE ENABLE_CLAUDEAI_MCP_SERVERS=false
     SLASH_COMMAND_TOOL_CHAR_BUDGET=2000 claude --model … --effort … --permission-mode "$mode"
     --settings "$2/claude-settings.json" --exclude-dynamic-system-prompt-sections --strict-mcp-config
     --mcp-config "$2/claude-mcp.json" --tools "$tools" "${extra[@]}")`;
   - test: the fake `claude` (line 173) also appends `ENABLE_CLAUDEAI_MCP_SERVERS` and
     `SLASH_COMMAND_TOOL_CHAR_BUDGET` from its env to `$TEST_STATE/lean-env`. The exact-launch assertions at lines
     1577 and 1603 gain the new flags. New assertions: `lean-env` holds both values, both settings files have
     `.disableClaudeAiConnectors == true`, and `claude-mcp.json` is `{"mcpServers":{}}`. The override checks
     (lines 1627, 1834) keep their substrings.

   → verify by:
   - building the `herdr-team` package, whose `checkPhase` (`home/development/agent-run.nix:36`) runs
     shellcheck and `herdr-team-test.sh` against the built script:
     `nix build -L <drv>`, with `<drv>` from `nix eval --raw` of the p620 Home Manager `home.packages`, filtered to
     `pname == "herdr-team"` and its `drvPath` → builds, the test prints its `ok` lines;
   - live, from a scratch folder:
     `ENABLE_CLAUDEAI_MCP_SERVERS=false SLASH_COMMAND_TOOL_CHAR_BUDGET=2000 claude -p "Reply ok." --model haiku
     --output-format json` with the review flags, then the implement flags: input + cache tokens under 30k each,
     against 66k for a plain start. A `stream-json` init event for review lists no `Edit` or `Write`.

   Deps: none.
   Traps:
   - never run herdr-team against the owner's tabs;
   - the hook settings file must keep its hooks exactly as before (O3).
2. `docs/applications/herdr.md`, the herdr-team section (line 324): one short paragraph on what a Claude member
   starts with, and why the herdr-plus pane is left full.
   → verify: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors.
   Deps: 1.

## Post-merge

1. Announce on the bus; deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`).
2. Nothing else: the next `herdr-team up` starts lean.

## Tests

The `herdr-team` package build (its `checkPhase` runs shellcheck and `herdr-team-test.sh`), `markdownlint-cli2`,
and the live token check in step 1. A reviewer keeps `Bash`, so only the absence of `Edit` and `Write` is by
construction; shell writes still rest on permission mode `plan`.

## Rollback

Revert the commit; members start full again at their next `up`.

## Deviations

None yet.

## Evidence

- 1: `nix build -L --rebuild <herdr-team drv>^out` → checkPhase shellcheck + herdr-team-test.sh pass, exit 0
- 1: `claude -p --model haiku --output-format json <member flags>` → review 14,961 tokens, implement 15,545 (plain 66,171)
- 2: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors
- O1: `claude -p --model haiku --output-format json <member flags>` → about 15k tokens per request, against 66k
- O2: `claude -p --verbose --output-format stream-json <member flags>` → review tools Bash,Glob,Grep,Read,ToolSearch; implement adds Edit,Write
- O3: `nix build -L --rebuild <herdr-team drv>^out` → existing hook, mode and override assertions pass

## Review triage

- codex-plan r1: 2 findings
- codex-plan r1 F1 [blocker] the test needs the built herdr-team => fixed (plan/2026-12-12-3650-lean-team-members.md)
- codex-plan r1 F2 reviewers keep Bash: not fully read-only => fixed (plan/2026-12-12-3650-lean-team-members.md)
- codex-diff r1: 1 findings
- codex-diff r1 F1 [blocker] live token and tool counts not visible to the reviewer => rejected: manager ran them, see Evidence
