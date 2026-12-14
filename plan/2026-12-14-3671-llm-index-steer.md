---
status: draft
issue: 3671
spec: spec/2026-12-14-3671-llm-index-steer.md
tiers:
  1: "standard — new hook script with parsing and a test; route-outcomes suggest python standard: no history"
  2: "standard — Nix wiring over four files plus a Justfile line; route-outcomes suggest nix standard: no history"
  3: "standard — new transcript counter with a test; route-outcomes suggest python standard: no history"
reviewers:
  - codex # plan review: steps are standard
  - codex (diff) # diff review, agent-team mode
files:
  - hosts/common/nixos/llm-index-steer.py
  - hosts/common/nixos/llm-index-steer.test.sh
  - hosts/common/nixos/llm-index.nix
  - hosts/p620/nixos/nixarchy.nix
  - home/development/agent-rules.nix
  - scripts/steer-usage.py
  - scripts/test_steer_usage.py
  - Justfile
  - plan/2026-12-14-3671-llm-index-steer.md
dependencies: []
---

# Plan: steer identifier Grep calls to the llm-index search

The approved spec's decisions:

- **Hook script.** `hosts/common/nixos/llm-index-steer.py`, stdlib Python 3, run as `python3 -I <script> pre|start`.
  Nix substitutes `@root@` (`local.llmIndex.sourcePath`), `@exclude@` (a JSON list of `local.llmIndex.excludePaths`)
  and `@llmindex@` (the `llm-index` binary).
  - `pre` (PreToolUse, matcher `^Grep$`) denies with exit 2 and a stderr message only when all hold:
    `LLM_INDEX_STEER` is not `0`; `tool_input.pattern` matches `^[A-Za-z_][A-Za-z0-9_.:-]{2,63}$`;
    `tool_input.glob` and `tool_input.type` are unset; the search path (`tool_input.path`, else `cwd`) resolves with
    `os.path.realpath` to the root or below it and not under an excluded path; no folder from the search path up to the
    root has `graphify-out/graph.json`; the status cache says `ok` and is younger than 60 s; and this session was not
    already denied the same (pattern, path). Otherwise exit 0, no output.
  - The deny message: `llm-index has this identifier: call search(query="<pattern>", folder="<path>", mode="words")
    (about 10 ms). Repeat this Grep unchanged if you need its exact regex semantics; it will pass.`
  - Any exception exits 0.
  - **Cache:** `$XDG_RUNTIME_DIR/llm-index-steer/status.json` = `{"ok": bool, "at": unix_s}` for the public root only.
    Missing or older than 60 s: allow, and start one detached `@llmindex@ status --json` refresh under a non-blocking
    `flock` on `refresh.lock`. The refresh writes the file atomically (temp file and rename) and removes `denied-*`
    files older than a day.
  - **Repeat memory:** `$XDG_RUNTIME_DIR/llm-index-steer/denied-<session_id>`, one SHA-256 hex of `pattern\0path` per
    line; a session id outside `[A-Za-z0-9-]{1,64}` disables the memory and allows the call.
  - `start` (SessionStart) prints `{"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext":
    NOTE}}` when the cache says `ok`, else nothing. NOTE (at most 300 characters): `llm-index indexes the code under
    <root>. For an exact identifier there, use the llm-index search tool with mode "words" (about 10 ms) before Grep;
    Grep still works for regex.`
  - The private root is never written to the cache or named in output.
- **Registration.** `local.llmIndex.steer.enable` (default `false`) in `hosts/common/nixos/llm-index.nix`. When it is
  on, the same file sets `modules.programs.claude-code-managed.extraHooks` (`attrsOf (listOf anything)`, merged per
  event) with `PreToolUse` matcher `^Grep$` (timeout 5) and `SessionStart` (timeout 5). p620 enables it. Codex and
  agy `AGENTS.md` get NOTE through `home/development/agent-rules.nix`.
- **Measurement.** `scripts/steer-usage.py --since T --until T [--projects DIR]` (stdlib, like
  `scripts/context-bytes.py`) prints, for sessions whose first timestamp is in the window: counts of
  `mcp__llm-index__search`, `Grep` and `Glob`; the search share; the share of those calls whose next tool call is a
  `Read` without `offset` or `limit`; steer denials (Grep results holding `llm-index has this identifier`) and how
  many were repeated.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 An identifier Grep under the public root is denied once with the exact search call | `llm-index-steer.test.sh` | pre-merge |
| O2 Every other call passes; private roots are never named | `llm-index-steer.test.sh` pass cases | pre-merge |
| O3 Fails open, repeats pass, kill switch works, p95 under 50 ms | test cases; 200-run benchmark on p620 | pre-merge |
| O4 Session note at most 300 characters; Codex and agy rules carry it | test case; grep of built AGENTS.md | pre-merge |
| O5 One option adds or removes all of it, on p620 only | `nix eval` of p620 on and off, and razer | pre-merge |
| O6 After 14 days search share at least 20% and search-then-Read at most 35% | `steer-usage.py` on T..T+14d vs baseline | post-merge |

## Steps

1. `hosts/common/nixos/llm-index-steer.py` and `llm-index-steer.test.sh` (both new): the script as above, and a bash
   test that copies the script to a temp dir, substitutes `@root@` with a temp public root, `@exclude@` with one
   excluded subfolder and `@llmindex@` with a stub that prints a fixed status JSON, sets `XDG_RUNTIME_DIR` to a temp
   dir, and feeds hook JSON on stdin.
   → verify by `bash hosts/common/nixos/llm-index-steer.test.sh`, cases:
   - deny: `adopt_uuid` under the root with a fresh `ok` cache exits 2, and stderr holds
     `search(query="adopt_uuid", folder="<root>/sub", mode="words")`;
   - pass (exit 0, empty stderr): `a.*b`, `foo bar`, `x` (too short), a `glob` set, a `type` set, a path outside the
     root, an excluded path, a folder with `graphify-out/graph.json` above it, a missing cache, a 61 s old cache, a
     not-ok cache, `tool_name` `Glob`, `Read`, `Edit`, `Bash`;
   - a missing cache starts the stub refresh, and the cache appears with `ok: true`;
   - a repeat of the denied call exits 0; a different session is denied again;
   - `LLM_INDEX_STEER=0`, broken stdin, and a corrupt cache exit 0;
   - `start` prints valid JSON with `additionalContext` of at most 300 characters when `ok`, and nothing when not;
   - no output, cache or memory file contains the private root path or `docs`.
   Write the test first and run it red.
   Deps: none
   Traps: run Python with `-I`; never open `private.db*` or `~/Documents`; the hook must never print `allow`.
   Skills: none
2. Wiring:
   - `hosts/common/nixos/llm-index.nix`: add `steer.enable` to `options.local.llmIndex`; when on, build the script with
     `builtins.replaceStrings` and `pkgs.writeText`, and set `modules.programs.claude-code-managed.extraHooks` with
     `PreToolUse = [{ matcher = "^Grep$"; hooks = [{ type = "command"; command = "${python3} -I ${script} pre";
     timeout = 5; }]; }]` and `SessionStart` likewise with `start`. The `llm-index` binary for `@llmindex@` is the
     upstream package's `bin/llm-index` (status is public-safe).
   - `hosts/p620/nixos/nixarchy.nix:74`: `local.llmIndex.steer.enable = true; # #3671`.
   - `home/development/agent-rules.nix`: a `steerRule` list with NOTE when `osConfig.local.llmIndex.steer.enable`,
     appended to both `.codex/AGENTS.md` and `.gemini/AGENTS.md`.
   - `Justfile` `test-guards` (after line 184): `@bash ./hosts/common/nixos/llm-index-steer.test.sh`.
   → verify by `just test-guards`; `nix eval` of p620's managed settings `hooks.PreToolUse` and `hooks.SessionStart`
   holding the script (and none with the option forced off, and none for razer); `grep -c 'llm-index indexes the
   code'` on p620's built `.codex/AGENTS.md` and `.gemini/AGENTS.md` (1 each); and a 200-run timing of the built
   script's `pre` against the real cache on p620, p95 under 50 ms.
   Deps: 1
   Traps: managed settings reach agent-mcp children, so a bug blocks every Grep: the fail-open cases must pass first;
   `local.llmIndex` exists only on hosts that import `llm-index.nix`, so read it with `or false` elsewhere.
   Skills: nixos
3. `scripts/steer-usage.py` and `scripts/test_steer_usage.py` (both new): the counter as above, tested on a fixture
   projects dir with three sessions (one outside the window), covering the counts, the share, whole-file Read after a
   search vs a ranged Read, and a denied-then-repeated Grep.
   → verify by `python3 -I scripts/test_steer_usage.py`, and a real run on p620 for the 14 days before now.
   Deps: none
   Traps: read only `~/.claude/projects`; print counts, never transcript text.
   Skills: none

## Post-merge

1. Take the baseline at deploy time T: `python3 -I scripts/steer-usage.py --since T-14d --until T`; post it on #3692.
2. Deploy p620 (announce on the bus). Start a new Claude session in `~/Source/<repo>` and check that the session note
   appears and an identifier Grep is denied once.
3. On T+14d, run `steer-usage.py --since T --until T+14d` and tick O6 on #3692.

## Tests

- `bash hosts/common/nixos/llm-index-steer.test.sh` → all cases pass.
- `python3 -I scripts/test_steer_usage.py` → all cases pass.
- `just test-guards` → passes.
- `just test-host p620` → builds.

## Rollback

Set `local.llmIndex.steer.enable = false` on p620 and deploy, or `export LLM_INDEX_STEER=0` in a session.

## Deviations

None yet.

## Evidence

## Review triage
