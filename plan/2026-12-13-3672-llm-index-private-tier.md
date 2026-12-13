---
status: approved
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
| O1 a hosted agent running `llm-index mcp --tier private` is refused | `bash hosts/common/nixos/llm-index-guard.test.sh` passes: the guard script refuses `--tier private` and `--tier=private` with exit 77 and the message, outside the sandbox (the installed-command check is Post-merge step 2) | pre-merge |
| O2 the agent rules say `private.db*` and `~/Documents` are off-limits | the full rule text (every sentence of `llm-index-private.md`) is in the built `.claude/rules/llm-index.md`, `.codex/AGENTS.md` and `.gemini/AGENTS.md` of p620's home generation | pre-merge |
| O3 llm-docs still answers from `~/Documents` with its local model | the owner, in a local terminal on p620, asks `llm-docs` about the O5 fixture file; it calls `private_search` and answers with the fixture's marker phrase; recorded as pass or fail only | post-merge |
| O4 the public tier is unchanged | a Claude session's registered `llm-index` `search` returns results on p620 and on razer; the `llm-index` user unit is active and `llm-index status --json` lists the public root ok on both | post-merge |
| O5 the indexer still updates `private.db` | the owner creates a new nonempty text fixture with a unique marker phrase in `~/Documents`; within the indexer interval `llm-index status --json` shows the docs root's file count up by one, and the `llm-index` user unit logs no error; the fixture is deleted after O3 | post-merge |

## Steps

1. `hosts/common/nixos/llm-index-guard.sh` (new), `hosts/common/nixos/llm-index-guard.test.sh` (new), `Justfile`
   `test-guards` (add one line after `codex-mcp-disable.test.sh`): write the wrapper and its test → verify by
   `bash hosts/common/nixos/llm-index-guard.test.sh`
   Deps: none
   Traps:
   - The real binary path is the placeholder `@real@`, filled in by Nix (`replaceVars`). The wrapper reads no
     environment variable for the path or the markers.
   - Pure bash only. Read `/proc/net/dev` with `while read`, because inside the sandbox `PATH` is coreutils only.
   - Inside means: `/proc/net/dev` was read successfully, it has an actual `lo:` row, it has no other interface row,
     and `/run/llm-docs.sock` is a socket. A failed read counts as outside.
   - Parse both `--tier private` and `--tier=private`.
   - The test copies the script and puts a stub "real" binary in place of `@real@`. The stub echoes its arguments.
   - The test asserts the stub is reached for `status --json`, `index`, `mcp --tier public` and `mcp --tier=public`.
   - On the host, which has a network and no `/run/llm-docs.sock`, the test asserts exit 77 with the message and no
     stub output for `mcp --tier private`, `mcp --tier=private` and `--config x mcp --tier private`.
   - Red: run the test before the wrapper file exists. It must fail.
   Skills: shell-scripting:bash-defensive-patterns
2. `hosts/common/nixos/llm-index.nix:50-63`: build the guarded package and set `services.llm-index.package` to it →
   verify by `just test-host p620` and `just test-host razer`, then evaluate p620's public MCP command
   (`home-manager.users.olafkfreund.services.llm-index.mcpServers.public.command`) and the `llm-index` user unit's
   `ExecStart` and `ExecStartPre`: all three start with the wrapper's store path and end in `/bin/llm-index`
   Deps: 1
   Traps:
   - Build it with `pkgs.symlinkJoin` over the upstream package, taken from
     `inputs.nixarchy-llm-index.packages.${pkgs.stdenv.hostPlatform.system}.default`. Do not refer to `cfg.package`
     while defining it, which would recurse.
   - Set `meta.mainProgram = "llm-index"` on the joined package. Upstream resolves the binary with
     `lib.getExe cfg.package` (`nix/hm-module.nix:12`) for the unit (`nix/config.nix:213-214`) and the public MCP
     command (`nix/config.nix:233`). Without it, `getExe` uses the join's name and points at the wrong path.
   - Replace only `bin/llm-index`, with the filled-in guard script, executable and run by a store bash. Keep every
     other output path, such as `share/` and the plugin.
   - Workers and the self-test re-exec through the Rust `current_exe()` (`src/index/mod.rs:242,553`), so after
     `exec` they resolve the real binary, not the wrapper. No change is needed.
   - The `llmIndexMcp` activation (`llm-index.nix:71-`) re-registers the public server at the new path by itself. Do
     not change it.
   - llm-docs (`llm-docs.nix:49`) uses `llmIndex.package`, which picks up the wrapper. Its sandbox mounts all of
     `/nix/store`.
   - Never `builtins.readFile` anything from the private tier.
   Skills: nixos, home-manager
3. `hosts/common/nixos/llm-index-private.md` (new), `hosts/common/nixos/llm-index.nix:69`
   (`text = cfg.agentInstructions + "\n" + builtins.readFile ./llm-index-private.md;`),
   `home/development/agent-rules.nix:9-10` (the list gets the rule as a second element): add the agent rule → verify by
   building p620's home generation and checking that each of the three built files contains every sentence of the rule
   Deps: none
   Traps:
   - The rule has a `## Private tier` heading and says, in full:
     - `~/.local/state/llm-index/private.db*` and `~/Documents` are off-limits to hosted agents.
     - Do not read them, do not open them with `sqlite3` or any other tool, and do not start
       `llm-index mcp --tier private`.
     - For a question about the owner's documents, ask the owner, who uses llm-docs (a local model) to answer it.
   - `agent-rules.nix` is a Home Manager file under `home/`. Read the rule by a relative path
     (`../../hosts/common/nixos/llm-index-private.md`) only inside the `services.llm-index.enable` condition, so hosts
     without llm-index are unchanged.
   - The rule must not name private roots beyond `~/Documents`.
   Skills: none

## Post-merge

1. Announce on the agent bus, then roll out: `just quick-deploy p620` and `just deploy-via-p620 razer`.
2. Check O1 against the installed command on p620 and on razer, from a Claude Code shell: `llm-index mcp --tier
   private </dev/null` and `llm-index mcp --tier=private </dev/null` both exit 77 and print the refusal on stderr.
   Check that the `llm-index` unit's `ExecStartPre` self-test succeeded in the new generation.
3. Check O4 on both hosts, then O5 and O3 with the owner's fixture file, and tick them on the issue.
4. Comment on olafkfreund/nixarchy-llm-index#25, pointing to this repo's wrapper.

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

- 1: `bash hosts/common/nixos/llm-index-guard.test.sh` → llm-index-guard: all tests passed (5 pass-through, 3 refusals)
- 1 red: `bash hosts/common/nixos/llm-index-guard.test.sh` → sed: cannot read the guard script, exit 2
- 1: `bwrap --unshare-all ... --bind sock /run/llm-docs.sock bash guard mcp --tier private` → passed to the real binary;
  without the socket → exit 77 with the refusal
- O1: `bash hosts/common/nixos/llm-index-guard.test.sh` → refusals exit 77 for `--tier private` and `--tier=private`
- 2: `nix eval` of p620 and razer `mcpServers.public.command`, unit `ExecStart` and `ExecStartPre` → all
  `/nix/store/j9sdkcxd…-llm-index-guarded/bin/llm-index`
- 2: guarded package: `bin/llm-index` has a store-bash shebang, `share/llm-index` kept; `status --json --brief`
  answers; public MCP `initialize` answers; `mcp --tier private` and `--tier=private` → exit 77
- 2: `just test-host p620` and `just test-host razer` → both toplevels built (8567smam…, dlf2gzpm…)
- O1: guarded package `mcp --tier private </dev/null` → exit 77, "the private tier is only served inside llm-docs"
- 3: p620 home generation (a7x5k2f1…) → all 5 rule lines found in `.claude/rules/llm-index.md`, `.codex/AGENTS.md`
  and `.gemini/AGENTS.md`; p510 (no llm-index option) still evaluates
- O2: `grep -F` of the 5 rule lines in the 3 built files of p620's home generation → 5/5 in each

## Review triage

- codex r1: 5 findings
- codex r1 F1 [blocker] O4 row had a `cmd@p620: llm-index status` token that the post-merge checker would run and tick
  without testing a search on either host => fixed (plan/2026-12-13-3672-llm-index-private-tier.md)
- codex r1 F2 [blocker] symlinkJoin without `meta.mainProgram` makes upstream `lib.getExe` point the unit and the public
  MCP at the wrong path => fixed (plan/2026-12-13-3672-llm-index-private-tier.md)
- codex r1 F3 step 3 checked only the rule heading, not the approved rule text => fixed
  (plan/2026-12-13-3672-llm-index-private-tier.md)
- codex r1 F4 O5 had no reliable observable for a touched file => fixed (plan/2026-12-13-3672-llm-index-private-tier.md)
- codex r1 F5 O1 mixed pre-merge and installed-command evidence; O3 omitted the `private_search` observation => fixed
  (plan/2026-12-13-3672-llm-index-private-tier.md)
