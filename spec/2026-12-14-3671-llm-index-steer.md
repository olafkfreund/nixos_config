---
status: approved
issue: 3671
intent: intent/2026-12-14-3671-llm-index-steer.md
---

# Spec: steer identifier Grep calls to the llm-index search

The intent was approved with the suggested answers to its open questions: the hook skips folders that have a
graphify graph, phrases need a new issue, and `Glob` is left out.

## Design

### The hook script

A new `hosts/common/nixos/llm-index-steer.py` (standard-library Python 3, run as `python3 -I`) is the Claude
`PreToolUse` hook for `Grep` and the `SessionStart` hook. Nix substitutes three values at build time: the public
root (`local.llmIndex.sourcePath`), the excluded paths (`local.llmIndex.excludePaths`) and the `llm-index` binary.

On `PreToolUse` for `Grep` it reads the hook JSON from stdin and **denies** (exit 2, message on stderr) only when all
of these hold; otherwise it exits 0 with no output:

1. `LLM_INDEX_STEER` is not `0`.
2. `tool_input.pattern` is identifier-shaped: it matches `^[A-Za-z_][A-Za-z0-9_.:-]{2,63}$`. A space, a backslash,
   brackets, parentheses, `|`, `^`, `$`, `*`, `+` or `?` anywhere means the call passes.
3. `tool_input.glob` and `tool_input.type` are unset. A file filter means the agent wants specific files.
4. The search path (`tool_input.path`, else the hook's `cwd`) resolves with `os.path.realpath` to the public root or
   a folder under it, and not under an excluded path.
5. No folder from the search path up to the public root contains `graphify-out/graph.json`.
6. The status cache says the public root is `ok` and is younger than 10 min.
7. This session has not already been denied the same (pattern, path) pair.

The deny message names the exact call to make, for example:

```text
llm-index has this identifier: call search(query="adopt_uuid", folder="/mnt/code/Source-home/x", mode="words")
(about 10 ms). Repeat this Grep unchanged if you need its exact regex semantics; it will pass.
```

Any exception inside the script exits 0, so a bug allows the call.

**Status cache.** `$XDG_RUNTIME_DIR/llm-index-steer/status.json` holds only `{"ok": true|false, "at": <unix s>}` for
the public root. Private roots are never written there or named in any message. When the cache is missing or older
than 10 min, the hook allows the call and starts one detached refresh, guarded by a non-blocking `flock` so only one
refresh runs. **(r2)** The refresh starts the public MCP server, with the same command and arguments that agents are
given (`services.llm-index.mcpServers.public`, `mcp --tier public`), sends `initialize` and one `tools/call` of
`status` over stdio, and reads the `source` root's `state`. The public server opens its store with
`Mode::PublicOnly`. The CLI `llm-index status` is never used: in the pinned source it opens the store with
`Mode::Both`, which touches `private.db`. A refresh takes seconds, too slow to run inline.

**Repeat memory.** `$XDG_RUNTIME_DIR/llm-index-steer/denied-<session_id>` holds one SHA-256 of `pattern\0path` per
line. A repeat of a denied pair passes. **(r2)** The check and the append run under an exclusive `flock` on that
session's file, so two identical calls at once give exactly one deny. Files older than a day are removed on the next
refresh.

On `SessionStart` it prints a context note of at most 300 characters, only when the cache says `ok`:

```text
llm-index indexes the code under /mnt/code/Source-home. For an exact identifier there, use the llm-index search
tool with mode "words" (about 10 ms) before Grep; Grep still works for regex.
```

### Registration

- A new option `local.llmIndex.steer.enable` (default `false`) in `hosts/common/nixos/llm-index.nix`; p620 sets it to
  `true` in `hosts/p620/nixos/nixarchy.nix`.
- `modules/programs/claude-code-managed.nix` adds, when the option is on, a `PreToolUse` entry with matcher
  `^Grep$` (timeout 5 s) and a `SessionStart` entry. Both use the same script. The managed settings reach every
  Claude process, including agent-mcp children. The coder-guard, bus and p510 guards keep their own entries.
- `home/development/agent-rules.nix` adds the same sentence as the session note to Codex and agy `AGENTS.md` when
  the option is on.

### Measurement

A new `scripts/steer-usage.py` (stdlib, `python3 -I`, same window flags as `scripts/context-bytes.py`) reads the
Claude transcripts in `~/.claude/projects/*/*.jsonl`. For sessions starting in the window it prints:

- the counts of `mcp__llm-index__search`, `Grep` and `Glob` calls, and the search share;
- the share of those calls whose next tool call in the session is a whole-file `Read` (no `offset` or `limit`);
- the steer denials, counted from `Grep` results that carry the deny message, and how many were repeated.

Before the deploy, the baseline is the 14 days before deploy time T. After the deploy, the script is run on
`T..T+14d`.

## Alternatives rejected

- **Run `llm-index status` inside the hook.** It takes 3.4 s, so every Grep would pay that.
- **(r2) The CLI `llm-index status --json` for the refresh.** It opens the private store (`Mode::Both`).
- **A systemd user timer for the status cache.** It is one more user unit and one more hardening exception in
  AGENTS.md, for something the hook can refresh itself.
- **A Beacon-style plugin.** It brings its own index; ours already exists.
- **Steer phrases and questions now.** They take 0.3–5 s in `words` mode, so a hook would slow agents down.
- **Rewrite the Grep into a search.** Hooks cannot return another tool's result, and a silent rewrite would hide what
  happened from the agent.
- **Home Manager settings for the hook.** Managed settings already carry the guards and reach agent-mcp children.

## Risks

- **A deny loop.** The repeat memory lets the second identical call through, and any hook error allows the call.
- **A stale `ok`.** The cache is at most 10 min old. If the index fails in that time, the agent's search fails, and the
  repeated Grep passes.
- **Hook latency.** Python's start-up costs about 20 ms. It is measured in the plan, and the timeout is 5 s.
- **Two hooks on Grep.** The context-mode hooks may also see Grep. A deny from either one wins, and our hook never
  writes `allow`, so it cannot override another hook's deny.
- **Hosts.** p620 only. razer and p510 do not set the option, so nothing changes there.

## Verification

- O1: a test script (`hosts/common/nixos/llm-index-steer.test.sh`) feeds hook JSON to the built script, with a
  temporary public root, cache and session directory. An identifier under the root is denied, and the message holds
  the exact `search(...)` call.
- O2: the same test passes a regex, a phrase, a `glob` or `type` filter, a path outside the root, an excluded path, a
  folder with `graphify-out/graph.json`, a stale, missing or not-ok cache, and `Glob`, `Read`, `Edit` and `Bash`
  inputs. No message or cache file contains the private root's path or name. **(r2)** The test's stub
  `llm-index` fails if it is called with anything but the public MCP arguments. On p620, `strace -f -e trace=openat`
  over one real refresh shows no open of `private.db`.
- O3: the test checks a broken cache and broken stdin (exit 0), a repeated denied call (exit 0), and
  `LLM_INDEX_STEER=0` (exit 0). **(r2)** Two identical calls started together give one exit 2 and one exit 0; two
  cold-cache calls with a slow refresh stub both return at once and start one refresh. A benchmark runs the built
  hook 200 times on p620 with a fresh `ok` cache and 200 distinct eligible patterns, each exiting 2, and checks p95
  under 50 ms.
- O4: the `SessionStart` output is at most 300 characters and empty when the cache is not `ok`. **(r2)** The full
  note text is in p620's built Codex and agy `AGENTS.md`, and absent when the option is off.
- O5: **(r2)** the built `/etc/claude-code/managed-settings.json` of p620 has the two hook entries with the option
  on and none with it off, and razer's has none. With the two entries removed, the on and off hook lists are equal,
  so every existing guard survives.
- O6: `scripts/steer-usage.py` on the 14 days before T (baseline) and on `T..T+14d`: search share at least 20%, and
  search-then-whole-file-Read at most 35%. **(r2)** The report prints each numerator and denominator. T is the ISO
  deploy time, used for both windows. O6 stays open if either threshold fails or a denominator is 0. The result is
  posted on the tracking issue.
