---
status: approved
issue: 3671
author: olafkfreund
---

# Intent: steer identifier Grep calls to the llm-index search

## Problem

The local index is available to every agent but rarely used. Over 30 days, Claude sessions made 103 llm-index
`search` calls against 4,077 `Grep` and 1,317 `Glob` calls (1.9%). Half of all searches (2,281 of 4,561) were
followed by a whole-file `Read`, and Read results cost about 55M tokens.

The issue was blocked on search speed. A benchmark on p620 on 2026-12-14 (`llm-index bench --repeat 3`, with the
llm-index pin from PR 3688) shows:

| Query shape | Mode | Latency |
|---|---|---|
| identifier (`adopt_uuid`, `FS_IOC_GETFSUUID`) | `words` | 2–10 ms |
| short phrase (`agent bus guard hook`) | `words` | 0.3–2 s |
| question | `words` | 1.4–5.2 s |
| any | `hybrid` or `meaning` | about 1.6 s |

Identifier lookups are now under the 50 ms target. Phrases and questions are not, so steering them would slow agents
down.

## Proposed outcome

- **O1.** A Claude `Grep` whose pattern is a single identifier-shaped token (letters, digits, `_`, `-`, `.`, `:`;
  no spaces, no regex syntax) and whose path is inside an indexed public root reporting `ok` is denied once. The
  message names the exact call to make instead: `search(query="<pattern>", folder="<path>", mode="words")`.
- **O2.** Every other call passes untouched: regex or multi-word patterns, paths outside public roots, an unhealthy
  or missing index, `Glob`, `Read`, `Edit` and `Bash`. Private roots are never named in any message.
- **O3.** The hook fails open and stays out of the way: it allows the call when it errors, it allows a repeat of a
  call it already denied in the session, `LLM_INDEX_STEER=0` turns it off, and it runs in under 50 ms at p95.
- **O4.** Sessions are told: a `SessionStart` note of at most 300 characters says the index exists and when to use
  it, and the Codex and agy rules carry the same sentence.
- **O5.** One option on p620 adds or removes all of it.
- **O6.** After 14 days on p620, against the baseline: llm-index `search` is at least 20% of `search` + `Grep` +
  `Glob` calls, and the share of searches followed by a whole-file `Read` drops from 50% to at most 35%.

## Affected users and systems

- p620 only, per the owner's decision of 2026-12-14 (razer and p510 later).
- Claude Code sessions, including agent-mcp children through the managed settings.
- Codex and agy see the rule text only; their hooks are not changed.
- `hosts/common/nixos/llm-index.nix` and the managed Claude settings in `modules/programs/claude-code-managed.nix`.

## Constraints

- Never block `Read`, `Edit` or `Bash`; never rewrite shell `rg` calls.
- The hook must not reveal private roots, and must not open `private.db*` or anything in `~/Documents`.
- The status check is cached (younger than 10 min), so the hook does not wait on the index service.
- It must coexist with the coder-guard, bus and p510 guards, the context-mode hooks, and the graphify `Bash|Grep`
  nudge in `.claude/settings.json`.

## Open questions

1. **Graphify overlap.** In this repo the graphify hook already nudges `Grep` toward `graphify query`. Should the
   llm-index hook (a) skip paths where `graphify-out/graph.json` exists, (b) take precedence there, or (c) both
   messages stand? I suggest (a): graphify covers its own repos, the index covers everything else.
2. **Phrases later.** Should multi-word phrases join automatically once `words` phrase search is under 50 ms at p95,
   or by a new issue? I suggest a new issue, so the steering rule never changes without a measurement.
3. **Glob.** The issue named `Glob` too. Glob finds files by path pattern, which the index answers less directly.
   I suggest leaving `Glob` out (O2).
