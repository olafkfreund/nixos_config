---
status: approved
issue: 3975
tiers:
  1: "standard — a small wrapper around existing hooks, with an install check for both halves"
  2: "standard — local statistics in one script, with a unit test"
reviewers:
  - codex (plan)   # agent-team mode is on; the statistics and the decision rule deserve a second look
  - codex (diff)   # the diff is written by Claude Code, so the reviewer is another provider
files:
  - plan/2026-12-27-3975-context-mode-trial.md
  - pkgs/context-mode/default.nix
  - scripts/context-bytes.py
  - scripts/test_context_bytes.py
  - Justfile
dependencies: []
---

# Plan: Compare Claude sessions with context-mode on and off

## Why

context-mode (#3683) was meant to cut the median tool output per Claude session by 30%. After 14 days the median had
tripled (#3692). Sessions had also become fewer and much longer, so before/after says little about context-mode.

Its own counter reports about 40% kept out of the chat. That counter does not see what a cut costs afterwards: extra
searches and repeated commands when the missing part was needed after all.

## Proposed outcome

- **O1.** About half of new Claude sessions run without context-mode's hooks, chosen at random, with nothing for the
  owner to do.
- **O2.** One command compares the two halves and prints the difference with its uncertainty.
- **O3.** After the trial the result is on the issue, and the hooks are kept or removed by the rule below.

## Design

**The split.** Claude Code gives every hook the session id. A wrapper in our package reads it: an id that ends in an
odd hex digit turns the hooks off for that session, an even one leaves them on. Ids are random, so the halves are too.
The 1,167 transcripts on p620 split about evenly (79, 83, 73, 66, … per digit). The half can be read from the
transcript's file name later, so nothing extra is logged. A payload without a readable id runs the hooks, as today.

**What is compared.** Only the Claude hooks: cutting large results, refusing the Read of a large file, the session
journal. The MCP server and its `ctx_` tools work without the hooks and stay in both halves, so the trial decides about
the hooks only. It says nothing about the `ctx_` tools or Codex's search. In the server's 7-day report the hooks made
all of the savings shown.

**Is the measure valid?** Yes: a transcript stores the cut result, not the original. Checked on 2026-12-27 with a
result that context-mode had cut to 491 bytes.

**The measure.** One number per half: all tool-result bytes, divided by the number of *new* results. A result is not new
when it only gets something back: a `ctx_search` or `search.mjs` lookup, or the same tool call with the same input again
in that session. Its bytes still count. So a cut that makes the agent look twice is charged for both looks. A changed
repeat (the same command with another `head`) counts as new, which slightly favours the hooks.

- **Sessions:** transcripts whose first event is inside the window, with at least one new result. The first call of a
  session happens before any cut, so this limit cannot favour a half. A higher limit could: extra calls would push
  sessions over it.
- **Window:** results after the window's end are ignored, so a later run gives the same answer.
- **Resume and compaction** keep the session id, so also the half. `/clear` starts a new session. A fork copies history
  into a new id: sessions that share a tool call id are left out and counted (2 of 346 in the last 14 days).
- **Subagents** follow their parent's half, but their own transcripts are not counted: the goal is a smaller main chat.
- **Interval:** 95%, from 10,000 bootstrap samples of whole sessions per half, with a fixed seed.

The script also prints, without a role in the rule: results per session, lookups and repeats per 100 results, and the
number of sessions per half and left out.

**How sure can it be?** Splitting the last 14 days at random 2,000 times gives a 95% range of ±29% for the ratio between
two equal halves (267 sessions). Bytes per whole session would be the more natural measure, but it varies by ±98%, so
it could not decide anything.

**The rule, fixed now.** After 14 days check only the number of sessions. With at least 200, compare; otherwise go on to
28 days, once, and compare then, whatever the number. Keep the hooks only if both hold:

- on/off is at most 0.85: at least 15% fewer bytes per new result;
- the whole 95% interval is below 1.

Otherwise remove the hooks, also when the result is unclear. That is on purpose: the hooks must earn their upkeep. What
the rule does for a given true effect, with 14 days of data:

| True saving | Chance that the hooks are kept |
|---|---|
| 40% (what context-mode reports) | 97% |
| 30% | 78% |
| 20% | 40% |
| none | 2% |

If the hooks go, the owner decides separately whether the `ctx_` tools are worth keeping.

**Rejected.**

- *One week on, one week off:* the work differs from week to week, which is what spoiled the first measurement.
- *Turning the whole plugin off in one half:* the MCP server outlives a `/clear`, so its half could change midway, and a
  server that refuses to start shows an error in every such session.
- *Replaying old sessions:* shows the direct saving only, never the extra calls.
- *A `features.ai` option for the trial:* it lives for two to four weeks, so removing the wrapper is the off switch.

**Risks.**

- Half of the new sessions put large outputs into the chat uncut and fill up sooner, and have no context-mode journal
  after a compaction. Nothing is lost: the transcript stays complete.
- The hooks are not a security boundary. The guards that check commands are separate and stay on in both halves.
- `jq` adds a few milliseconds to each hook call.
- The server's instructions say that large results are cut, which is not true in the half without hooks. An agent may
  search for output that was never stored there. The lookup counts per half show how often.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 half of the sessions run without the hooks | install check in the package: odd id gives no output and does not start the hook, even or unreadable id passes payload and exit code through | pre-merge |
| O2 one command compares the halves | `scripts/test_context_bytes.py`, and a run over the past 14 days, when both halves had the hooks | pre-merge |
| O3 the result is recorded and the rule applied | the script's output on the issue after 14 or 28 days, and a follow-up PR | post-merge |

## Steps

1. `pkgs/context-mode/default.nix`:
   - Add `trialHook` to the outer `let`, a `writeShellScript`: read stdin; take `.session_id` with the store path of
     `jq`; exit 0 without output when it is a UUID that ends in an odd hex digit, in either case; otherwise run the
     hook with the unchanged payload on stdin and return its exit code. Comment: #3975, temporary.
   - In the `jq` that rewrites `hooks/claude-code.json`, put `${trialHook}` in front of the node command.
   - Install check: change the "store node" pattern to expect the wrapper, then node. Run the wrapper with a stub that
     records its start, saves stdin and exits 7. Cases: odd id, odd id in upper case, even id, no id, `not-a-uuid-1`,
     invalid JSON. The first two must not start the stub; the rest must, with a byte-identical payload (`cmp`,
     trailing newlines included) and exit code 7.
   → verify by `nix build .#nixosConfigurations.p620.pkgs.customPkgs.context-mode`, and by piping a sample payload with
   an odd and an even id through the built hook command
   Deps: none
   Traps: the other agents' hook files stay untouched; hooks fail open
   Skills: none
2. `scripts/context-bytes.py`: add `--trial` (the measure above) and `--count` (only the number of sessions per half,
   for day 14). The output without them stays the same. New `scripts/test_context_bytes.py` with fixture transcripts in
   a temporary folder: the split by file name; a session of toolless turns; empty results; lookups and repeats charged
   but not new; a result after the window; two sessions that share a call id; a known ratio; the same interval on a
   second run; `--count` prints no ratio; the old output. Add the test to `test-guards` in the `Justfile`.
   → verify by `python3 -I scripts/test_context_bytes.py`, and by `--trial` over the past 14 days, when both halves had
   the hooks. That run is a sanity check: an interval without 1 happens by chance in 1 of 20 and needs an explanation
   Deps: none
   Traps: standard library only; print no transcript text, only numbers (public repository)
   Skills: none

## Post-merge

1. Deploy to p620 and razer with `switch`, no reboot. The window starts at p620's switch; record it on the issue.
   p510 has context-mode too and would join at its next deploy, which needs the owner's OK and is not part of this.
2. Start one throwaway session of each kind with a large made-up output. Record only the sizes: the odd one must be
   uncut in its transcript, the even one cut.
3. On day 14 run `--count` only, then follow the rule. Post the comparison on the issue once, and apply the rule in a
   follow-up PR that also removes the wrapper.

## Tests

- `python3 -I scripts/test_context_bytes.py` passes.
- `just test-guards`, `just check-syntax` pass.
- p620 and razer build; p510 is only evaluated.

## Rollback

Revert the PR and switch. New sessions then have the hooks again, whatever their id.

## Deviations

- Step 2: "the same tool call with the same input" ignores a Bash call's `description`, a plain label. The simulation
  behind the ±29% and the table above already did this; the text did not say so.
- Step 2: `--trial` also prints what the rule says (keep or remove), so nobody has to apply it by hand.

## Evidence

- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.context-mode` → built, install check with seven cases passed
- 1: `built PostToolUse hook, 122 KB payload` → odd id: exit 0, no output, 29 ms; even id: result cut, 247 ms
- 2: `python3 -I scripts/test_context_bytes.py` → all cases passed
- 2: `scripts/context-bytes.py without the new flags, before and after, past 14 days` → same output
- O1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.context-mode` → odd ids skip the hook, others pass through
- O2: `scripts/context-bytes.py --trial, past 14 days` → on/off 0.977, 95% interval 0.733 to 1.240, 264 sessions, 40 s
- Tests: `just test-guards` and `just check-syntax` → both exit 0; p620 and razer built, p510 only evaluated

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] the trial tests the hooks only, but would remove the whole plugin => fixed (plan/2026-12-27-3975-context-mode-trial.md)
- codex-plan r1 F2 [blocker] the 10-result limit can create the difference it measures => fixed (plan/2026-12-27-3975-context-mode-trial.md)
- codex-plan r1 F3 forks, resumes and subagents were not defined => fixed (plan/2026-12-27-3975-context-mode-trial.md)
- codex-plan r1 F4 the estimate, its interval and the end of the window were not defined => fixed (plan/2026-12-27-3975-context-mode-trial.md)
- codex-plan r1 F5 the stopping and decision rules left cases open => fixed (plan/2026-12-27-3975-context-mode-trial.md)
- codex-plan r1 F6 the install check lacked details on ids and payloads => fixed (plan/2026-12-27-3975-context-mode-trial.md)
- codex-diff r1: 5 findings
- codex-diff r1 F1 any text naming search.mjs counted as a lookup => fixed (scripts/context-bytes.py)
- codex-diff r1 F2 descriptions were dropped for every tool, not only Bash => fixed (scripts/context-bytes.py)
- codex-diff r1 F3 a shared call without a result was not seen as a fork => fixed (scripts/context-bytes.py)
- codex-diff r1 F4 an off half without any bytes stopped the script => fixed (scripts/context-bytes.py)
- codex-diff r1 F5 an odd id before a JSON error still skipped the hook => fixed (pkgs/context-mode/default.nix)
