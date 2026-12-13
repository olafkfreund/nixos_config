---
status: approved
issue: 3672
intent: intent/2026-12-13-3672-llm-index-private-tier.md
---

# Spec: keep the private llm-index tier away from agents that have a shell

## Design

This adds two things, both in this repo: a guard on the `llm-index` command (O1)
and a rule in the agent instructions (O2). The indexer, the database files and
the public tier stay as they are (O3–O5).

### 1. Guard wrapper on the `llm-index` command (O1)

In `hosts/common/nixos/llm-index.nix`, set `services.llm-index.package` to a
small wrapper around the upstream package. The wrapper is a
`writeShellApplication` and a `symlinkJoin` that keeps every other file of the
package. The wrapper:

- finds a private MCP request: the subcommand `mcp` together with
  `--tier private` or `--tier=private`, anywhere in the arguments;
- for that request, runs the real binary only when it is inside the llm-docs
  sandbox. The sandbox has two markers, and both must hold:
  - `/run/llm-docs.sock` is a socket. The llm-docs launcher binds it there, in
    `hosts/common/nixos/llm-docs.nix`.
  - `/proc/net/dev` lists no interface but `lo`. The launcher runs bwrap with
    `--unshare-all`, so the sandbox has no network.
- otherwise prints `llm-index: the private tier is only served inside llm-docs
  (#3672)` to stderr and exits with code 77;
- execs the real binary unchanged for every other command: `index`, `worker`,
  `status` and `mcp --tier public`.

Because the HM module uses `cfg.package` everywhere, these all pick up the
wrapper:

- the indexer service;
- the public MCP registration, which the `llmIndexMcp` activation converges to
  the new store path;
- the llm-docs `mcp.private` command (`llmIndex.package`);
- `home.packages`, which is the `llm-index` on agents' `PATH`.

The llm-docs sandbox mounts all of `/nix/store`, so the wrapper and its
`coreutils` work inside it.

### 2. Agent rule (O2)

A new file, `hosts/common/nixos/llm-index-private.md`, holds the rule (about
five lines):

- `~/.local/state/llm-index/private.db*` and `~/Documents` are off-limits to
  hosted agents. Agents must not read them, open them with `sqlite3`, or start
  `llm-index mcp --tier private`.
- Questions about the owner's documents go to the owner, who asks llm-docs.

Two places add the file. `agentInstructions` is read-only upstream, so it
cannot be changed there.

- `hosts/common/nixos/llm-index.nix`: `.claude/rules/llm-index.md` becomes
  `cfg.agentInstructions` followed by the rule. Claude Code and agent-mcp
  Claude children load it.
- `home/development/agent-rules.nix`: the `llmIndex` list gets the rule as a
  second element, under the same `services.llm-index.enable` condition. Codex
  and agy read it from `~/.codex/AGENTS.md` and `~/.gemini/AGENTS.md`.

### Where the fix lands

This resolves the intent's open question: the fix goes in this repo. The
guard is useful only together with the deferred user split (#3677). An
upstream release and flake bump would add a cross-repo step and close no gap
that the wrapper leaves open. olafkfreund/nixarchy-llm-index#25 gets a comment
that points to this repo's wrapper.

## Alternatives rejected

- **Put the guard in the Rust binary (upstream).** It would stop a direct
  call to the unwrapped store binary. `sqlite3 private.db` is just as easy,
  though, so it closes nothing that matters before #3677, and it needs a
  release and a flake bump.
- **Detect the sandbox with an environment variable.** Any agent can set
  one. The socket and network markers need a mount and network namespace that
  an agent does not get by accident. A deliberate agent can still bypass the
  guard, which is accepted in the intent.
- **Move `private.db` to a separate user, or sandbox the agents (levels b and
  c).** The owner deferred these to #3677, because the agents' passwordless
  sudo defeats both.

## Risks

- **The wrapper breaks the indexer or the public MCP server on p620 and
  razer.** Mitigations:
  - every path except the private one is a plain `exec "$real" "$@"`;
  - the checks below run the indexer self-test and a public search;
  - rollback is reverting the commit.
- **The sandbox markers fail inside llm-docs** (for example, `/proc/net/dev`
  is not readable there), and llm-docs loses its private tier. O3's check runs
  llm-docs for real after the deploy.
- **The agent rule makes agents refuse legitimate work in `~/Documents`.**
  This is the intended behaviour. The owner can still do that work by hand.

## Verification

- **O1:** On p620, from a Claude Code shell, run `llm-index mcp --tier private
  </dev/null` and `llm-index mcp --tier=private </dev/null`. Both exit 77 with
  the refusal message. Build check: a test in the plan runs the wrapper
  against a stub real binary for the refusal path and the pass-through paths,
  so the logic is tested before the deploy.
- **O2:** After the HM build, `~/.claude/rules/llm-index.md`,
  `~/.codex/AGENTS.md` and `~/.gemini/AGENTS.md` all contain the rule's
  heading. Pre-merge: `nix build` of p620's home files and a grep of the built
  files.
- **O3:** After the deploy on p620, `llm-docs run "<question about a known
  file in ~/Documents>"` answers from that file, using `private_search`.
- **O4:** After the deploy, a public `search` through the registered
  `llm-index` MCP server returns results, from a Claude session on p620 and
  one on razer.
- **O5:** After the deploy, touch a file in `~/Documents`. Within the
  indexer's interval, `llm-index status --json` shows the docs root's count or
  mtime advance, and `journalctl --user -u llm-index` shows no error.
