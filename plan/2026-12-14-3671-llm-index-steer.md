---
status: approved
issue: 3671
spec: spec/2026-12-14-3671-llm-index-steer.md
tiers:
  1: "heavy — concurrency (per-session deny lock, one refresh) and private-store access rules (plan review r1)"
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
  and `@mcp@` (a JSON list: the public MCP server's command and arguments, from the Home Manager option
  `services.llm-index.mcpServers.public`, i.e. the guarded `llm-index` with `mcp --tier public --config ...`).
  - `pre` (PreToolUse, matcher `^Grep$`) denies with exit 2 and a stderr message only when all hold:
    `LLM_INDEX_STEER` is not `0`; `tool_input.pattern` matches `^[A-Za-z_][A-Za-z0-9_.:-]{2,63}$`;
    `tool_input.glob` and `tool_input.type` are unset; the search path (`tool_input.path`, else `cwd`) resolves with
    `os.path.realpath` to the root or below it and not under an excluded path; no folder from the search path up to the
    root has `graphify-out/graph.json`; the status cache says `ok` and is younger than 10 min; and this session was not
    already denied the same (pattern, path). Otherwise exit 0, no output.
  - The deny message: `llm-index has this identifier: call search(query="<pattern>", folder="<path>", mode="words")
    (about 10 ms). Repeat this Grep unchanged if you need its exact regex semantics; it will pass.`
  - Any exception exits 0.
  - **Cache:** `$XDG_RUNTIME_DIR/llm-index-steer/status.json` = `{"ok": bool, "at": unix_s}` for the public root only.
    Missing or older than 10 min: allow, and start one detached refresh (`start_new_session`, stdio to `/dev/null`)
    under a non-blocking `flock` on `refresh.lock`. The refresh runs `@mcp@`, sends `initialize`,
    `notifications/initialized` and one `tools/call` of `status`, reads the `source` root's `state` (2.95 s on
    p620), and writes the file atomically (temp file and rename); any failure writes `ok: false`. It removes
    `denied-*` files older than a day. It never runs the CLI `llm-index status`, which opens `private.db`
    (`Mode::Both`).
  - **Repeat memory:** `$XDG_RUNTIME_DIR/llm-index-steer/denied-<session_id>`, one SHA-256 hex of `pattern\0path` per
    line; the check and the append run under an exclusive `flock` on that file, so two identical calls at once give
    one deny. A session id outside `[A-Za-z0-9-]{1,64}` disables the memory and allows the call.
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
   excluded subfolder and `@mcp@` with a stub MCP server (a small script that answers `initialize` and the
   `status` call, logs its argv, and exits 3 if its arguments are not the public MCP ones),
   sets `XDG_RUNTIME_DIR` to a temp
   dir, and feeds hook JSON on stdin.
   → verify by `bash hosts/common/nixos/llm-index-steer.test.sh`, cases:
   - deny: `adopt_uuid` under the root with a fresh `ok` cache exits 2, and stderr holds
     `search(query="adopt_uuid", folder="<root>/sub", mode="words")`;
   - pass (exit 0, empty stderr): `a.*b`, `foo bar`, `x` (too short), a `glob` set, a `type` set, a path outside the
     root, an excluded path, a folder with `graphify-out/graph.json` above it, a missing cache, a 601 s old cache, a
     not-ok cache, `tool_name` `Glob`, `Read`, `Edit`, `Bash`;
   - a missing cache starts the stub refresh, and the cache appears with `ok: true`; the stub's argv log shows only
     the public MCP arguments;
   - two cold-cache calls with a stub that sleeps 2 s both return in under 1 s, and the stub runs once;
   - a repeat of the denied call exits 0; a different session is denied again;
   - two identical calls started together in one session give exactly one exit 2 and one exit 0;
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
     timeout = 5; }]; }]` and `SessionStart` likewise with `start`. `@mcp@` is
     `builtins.toJSON ([ want.command ] ++ want.args)` from
     `config.home-manager.users.olafkfreund.services.llm-index.mcpServers.public`.
   - `hosts/p620/nixos/nixarchy.nix:74`: `local.llmIndex.steer.enable = true; # #3671`.
   - `home/development/agent-rules.nix`: a `steerRule` list with NOTE when `osConfig.local.llmIndex.steer.enable`,
     appended to both `.codex/AGENTS.md` and `.gemini/AGENTS.md`.
   - `Justfile` `test-guards` (after line 184): `@bash ./hosts/common/nixos/llm-index-steer.test.sh`.
   → verify by:
   - `just test-guards` passing;
   - building `environment.etc."claude-code/managed-settings.json".source` for p620 (on), p620 with the option forced
     off, and razer, and parsing the JSON: on has one `^Grep$` PreToolUse entry and one SessionStart entry running the
     script, off and razer have none, and on minus those two entries equals off;
   - the full NOTE in p620's built `.codex/AGENTS.md` and `.gemini/AGENTS.md`, and absent with the option off;
   - a 200-run timing of the built script's `pre` with a fresh `ok` cache in a temp `XDG_RUNTIME_DIR` and 200
     distinct identifiers, each exiting 2: p95 under 50 ms;
   - `strace -f -e trace=openat` over one real refresh of the built script on p620: no open of `private.db`.
   Deps: 1
   Traps: managed settings reach agent-mcp children, so a bug blocks every Grep: the fail-open cases must pass first;
   `local.llmIndex` exists only on hosts that import `llm-index.nix`, so read it with `or false` elsewhere.
   Skills: nixos
3. `scripts/steer-usage.py` and `scripts/test_steer_usage.py` (both new): the counter as above, tested on a fixture
   projects dir with three sessions (one outside the window), covering the counts, the share, whole-file Read after a
   search vs a ranged Read, and a denied-then-repeated Grep. The report prints each numerator and denominator, and
   `--check` exits 1 unless the search share is at least 20% and search-then-whole-file-Read at most 35%, with
   nonzero denominators.
   → verify by `python3 -I scripts/test_steer_usage.py`, and a real run on p620 for the 14 days before now.
   Deps: none
   Traps: read only `~/.claude/projects`; print counts, never transcript text.
   Skills: none

## Post-merge

1. Record the deploy time T as an ISO UTC timestamp. Take the baseline:
   `python3 -I scripts/steer-usage.py --since <T minus 14 days> --until <T>`; post it on #3692 with T.
2. Deploy p620 (announce on the bus). Warm the cache (one Grep), then start a new Claude session with `--debug` in a
   `~/Source` repo without `graphify-out/`: the debug log shows the SessionStart context, and an identifier Grep is
   denied once.
3. On T plus 14 days, run `steer-usage.py --since <T> --until <T plus 14 days> --check`. Tick O6 on #3692 only on
   exit 0; otherwise leave it open with the numbers.

## Tests

- `bash hosts/common/nixos/llm-index-steer.test.sh` → all cases pass.
- `python3 -I scripts/test_steer_usage.py` → all cases pass.
- `just test-guards` → passes.
- `just test-host p620` → builds.

## Rollback

Set `local.llmIndex.steer.enable = false` on p620 and deploy, or `export LLM_INDEX_STEER=0` in a session.

## Deviations

- Step 3: `steer-usage.py` reads every `~/.claude/projects/**/*.jsonl`, not only `*/*.jsonl`. Subagent transcripts
  (`<session>/subagents/*.jsonl`) hold most Grep calls (1,179 of 1,407 in 14 days), and the hook reaches subagents
  too. It reports transcripts instead of sessions; test case added.
- Step 3, finding for O6: on the spec's definition (the next tool call is a whole-file `Read`), the 14 days before
  2026-12-14 already show 115/1408 = 8.2%, under the 35% target; the issue's 50% used a different definition. O6's
  search share (9/1408 = 0.6%, target 20%) is the measure that matters. O6 is unchanged.
- Step 1, after diff review r1: Nix also substitutes `@rootname@` (`source`, the public root's name in
  `services.llm-index.roots`), and only that root's `state` counts as healthy. A Grep whose path is a file or does not
  exist passes (a folder filter cannot repeat it). `LLM_INDEX_STEER=0` also silences the session note and the refresh,
  and the note needs a fresh cache. One `memory.lock`, never removed, orders deny lookups against expiry.

## Evidence

- 1 red: `bash hosts/common/nixos/llm-index-steer.test.sh` → 28 passed, 12 failed (script missing)
- 1: `bash hosts/common/nixos/llm-index-steer.test.sh` → 49 passed, 0 failed (three runs, after diff review r1)
- 1: `ruff check hosts/common/nixos/llm-index-steer.py` → All checks passed
- O1: `bash hosts/common/nixos/llm-index-steer.test.sh` → deny cases pass
- O2: `bash hosts/common/nixos/llm-index-steer.test.sh` → pass cases pass; state names no private root
- O3: `bash hosts/common/nixos/llm-index-steer.test.sh` → fail-open, repeat, race and kill-switch cases pass
- 2: `just test-guards` → rc 0; llm-index-steer 40 passed
- 2: `python3 -I o5check.py <built settings: p620 on, forced off, razer>` → on minus steer == off; razer none
- 2: `python3 -I bench3671.py <built script>` → 200/200 exit 2, median 40.5 ms, p95 43.5 ms (after review r1)
- 2: `strace -f -e trace=openat <built script> refresh` → 167 opens, private.db 0 (after review r1)
- O3: `python3 -I bench3671.py <built script>` → p95 43.5 ms (under 50)
- O4: `python3 -I o5check.py` → 189-char note in built Codex and agy AGENTS.md; absent with the option off
- O5: `python3 -I o5check.py` → steer hooks only with the option on; razer settings have none
- 3: `python3 -I scripts/test_steer_usage.py` → all cases passed
- 3: `python3 -I scripts/steer-usage.py --since <now-14d> --until <now>` → 1146 transcripts, search 9/1408
- 3: `ruff check scripts/steer-usage.py scripts/test_steer_usage.py` → All checks passed
- 1: `bash hosts/common/nixos/llm-index-steer.test.sh` → 50 passed, 0 failed (three runs, TTL 10 min follow-up)
- 1 red: `bash llm-index-steer.test.sh with the 60 s script` → FAIL deny on a 5-minute-old cache

## Review triage

- codex r1: 5 findings
- codex r1 F1 [blocker] the CLI status refresh opens the private store (Mode::Both) => fixed (spec/2026-12-14-3671-llm-index-steer.md)
- codex r1 F2 a deny-once race, and step 1 under-tiered => fixed (plan/2026-12-14-3671-llm-index-steer.md)
- codex r1 F3 O4/O5 checks read inputs, not the generated settings => fixed (plan/2026-12-14-3671-llm-index-steer.md)
- codex r1 F4 p95 and smoke checks could hit the wrong path => fixed (plan/2026-12-14-3671-llm-index-steer.md)
- codex r1 F5 O6 could be ticked without meeting the thresholds => fixed (plan/2026-12-14-3671-llm-index-steer.md)
- codex-diff r1: 9 findings
- codex-diff r1 F1 status accepted any ok root, not the configured one => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F2 a file or missing path was steered to a folder search => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F3 expiry could unlink a deny file mid-append => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F4 the kill switch did not cover the session note => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F5 the note showed on a stale ok cache => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F6 pass cases did not assert silence => fixed (hosts/common/nixos/llm-index-steer.test.sh)
- codex-diff r1 F7 a second refresh could run for one miss => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F8 trailing newline passed the identifier check => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r1 F9 a future-dated cache counted as fresh => fixed (hosts/common/nixos/llm-index-steer.py)
- codex-diff r2: 0 findings
