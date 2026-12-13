---
status: draft
issue: 3672
spec: spec/2026-12-13-3672-llm-index-private-tier.md
tiers:
  1: "heavy — security guard on the private tier; the test proves the refusal and pass-through"
  2: "standard — swaps the package every llm-index consumer uses; checked by host builds"
  3: "light — one markdown file and two one-line additions; checked by grepping the built files"
reviewers:
  - codex   # plan review (agent-team on); the plan reviewer for a Claude manager
  - codex (diff)   # diff review: a provider other than the implementer (Claude)
files:
  - hosts/common/nixos/llm-index-guard.sh       # new: the wrapper
  - hosts/common/nixos/llm-index-guard.test.sh  # new: its test
  - hosts/common/nixos/llm-index-private.md     # new: the agent rule
  - hosts/common/nixos/llm-index.nix
  - home/development/agent-rules.nix
  - Justfile                                    # test-guards runs the new test
  - plan/2026-12-13-3672-llm-index-private-tier.md
dependencies: []
---

# Plan: keep the private llm-index tier away from agents that have a shell

These are the approved decisions. Everything is in this repo, and nothing
upstream changes.

- **Guard (O1).** A wrapper replaces `services.llm-index.package` on p620 and
  razer. For `mcp` combined with `--tier private` or `--tier=private`, it runs
  the real binary only inside the llm-docs sandbox. "Inside" means two things
  are both true: `/run/llm-docs.sock` is a socket, and `/proc/net/dev` lists
  only `lo`. Otherwise it prints `llm-index: the private tier is only served
  inside llm-docs (#3672)` and exits 77. Every other invocation is
  `exec "$real" "$@"`.
- **Markers.** The markers are not environment variables, because an agent can
  set any variable. A deliberate agent can still bypass the guard by calling
  the store binary directly or by using `sqlite3`. The approved intent accepts
  that. Enforcement is #3677.
- **Rule (O2).** `hosts/common/nixos/llm-index-private.md` is appended to
  `~/.claude/rules/llm-index.md`, and added to the Codex and agy AGENTS.md
  through `home/development/agent-rules.nix`. Upstream `agentInstructions` is
  read-only.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a hosted agent running `llm-index mcp --tier private` is refused | `bash hosts/common/nixos/llm-index-guard.test.sh` passes; after the deploy `llm-index mcp --tier private </dev/null` exits 77 on p620 and razer | pre-merge |
| O2 the agent rules say `private.db*` and `~/Documents` are off-limits | the rule heading is in the built `.claude/rules/llm-index.md`, `.codex/AGENTS.md` and `.gemini/AGENTS.md` of p620's home | pre-merge |
| O3 llm-docs still answers from `~/Documents` with its local model | on p620 `llm-docs run` with a question about a known document returns its content | post-merge |
| O4 the public tier is unchanged | `cmd@p620: llm-index status --json --brief` is ok, and a Claude session's llm-index `search` returns results on p620 and razer | post-merge |
| O5 the indexer still updates `private.db` | after touching a file in `~/Documents`, `llm-index status --json` shows the docs root advance, and the `llm-index` user unit logs no error | post-merge |

## Steps

1. `hosts/common/nixos/llm-index-guard.sh` (new), `hosts/common/nixos/llm-index-guard.test.sh` (new), `Justfile`
   `test-guards` (add one line after `codex-mcp-disable.test.sh`): write the wrapper and its test → verify by `bash
   hosts/common/nixos/llm-index-guard.test.sh`
   Deps: none
   Traps:
   - The real binary path is the placeholder `@real@`, filled in by Nix (`replaceVars`). The wrapper reads no
     environment variable for the path or the markers.
   - Pure bash only. Read `/proc/net/dev` with `while read`, because inside the sandbox `PATH` is coreutils only.
   - Parse both `--tier private` and `--tier=private`.
   - The test copies the script and puts a stub "real" binary in place of `@real@`. The stub echoes its arguments.
   - The test asserts the stub is reached for `status --json`, `index`, `mcp --tier public` and `mcp --tier=public`.
   - On the host, which has a network and no `/run/llm-docs.sock`, the test asserts exit 77 with the message and no
     stub output for `mcp --tier private`, `mcp --tier=private` and `--config x mcp --tier private`.
   - Red: run the test before the wrapper file exists. It must fail.
   Skills: shell-scripting:bash-defensive-patterns
2. `hosts/common/nixos/llm-index.nix:50-63`: build the guarded package and set `services.llm-index.package` to it →
   verify by `just test-host p620` and `just test-host razer`
   Deps: 1
   Traps:
   - Build it with `pkgs.symlinkJoin`. Take the upstream package from `options.services.llm-index.package.default` or
     the flake's `packages.${system}.default`. Do not refer to `cfg.package` while defining it, which would recurse.
   - Replace only `bin/llm-index`, with the filled-in guard script made executable. Keep every other output path, such
     as `share/`, the plugin and the units' store paths.
   - The `llmIndexMcp` activation (`llm-index.nix:71-`) re-registers the public server at the new path by itself. Do
     not change it.
   - llm-docs (`llm-docs.nix:49`) uses `llmIndex.package`, which picks up the wrapper. Its sandbox mounts all of
     `/nix/store`.
   - Never `builtins.readFile` anything from the private tier.
   Skills: nixos, home-manager
3. `hosts/common/nixos/llm-index-private.md` (new, at most 8 lines, `##` heading "Private tier"),
   `hosts/common/nixos/llm-index.nix:69` (`text = cfg.agentInstructions + "\n" + builtins.readFile
   ./llm-index-private.md;`), `home/development/agent-rules.nix:9-10` (the list gets the rule as a second element):
   add the agent rule → verify by building p620's home files and grepping the three built files for the heading
   Deps: none
   Traps:
   - `agent-rules.nix` is a Home Manager file under `home/`. Read the rule by a relative path
     (`../../hosts/common/nixos/llm-index-private.md`) only inside the `services.llm-index.enable` condition, so hosts
     without llm-index are unchanged.
   - The rule must not name private roots beyond `~/Documents`.
   Skills: none

## Post-merge

1. Announce on the agent bus, then deploy: `just quick-deploy p620` and `just deploy-via-p620 razer`.
2. Check O1 on both hosts. Then check O3, O4 and O5, and tick them on the issue.
3. Comment on olafkfreund/nixarchy-llm-index#25, pointing to this repo's wrapper.

## Tests

- `bash hosts/common/nixos/llm-index-guard.test.sh` → all cases pass.
- `just test-guards` → passes, with the new test included.
- `just test-host p620` and `just test-host razer` → both build.
- `just check-syntax` → clean.

## Rollback

Revert the merge commit and deploy. The wrapper and the rule are additive.
Upstream, the database files and the indexer's state are untouched.

## Deviations

None yet.

## Evidence

## Review triage
