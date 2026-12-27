---
status: draft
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
- **O3.** After 14 days the result is on the issue, and context-mode is kept or removed by the rule below.

## Design

**The split.** Claude Code gives every hook the session id. A wrapper in our package reads it: an id that ends in an
odd hex digit turns the hooks off for that session, an even one leaves them on. Ids are random, so the halves are too.
The 1,167 transcripts on p620 split about evenly (79, 83, 73, 66, … per digit). The half can be read from the
transcript's file name later, so nothing extra is logged. A payload without a readable id runs the hooks, as today.

**What is compared.** Only the hooks: cutting large results, refusing the Read of a large file, the session journal.
The MCP server and its `ctx_` tools stay in both halves. The hooks do nearly all the saving that context-mode reports.
Codex is not affected.

**Is the measure valid?** Yes: a transcript stores the cut result, not the original. Checked on 2026-12-27 with a
result that context-mode had cut to 491 bytes.

**The numbers.** Only sessions that start inside the window and have at least 10 tool results count. For each measure
the script prints on/off as a ratio of geometric means with a 95% interval:

1. bytes per tool result: the direct effect;
2. bytes per session: the net effect, including repeated work;
3. tool results per session: shows whether cutting causes extra calls.

It also prints the sessions per half, those left out, and `ctx_` calls per half. Transcripts are not synced between
hosts, so p620's sessions decide. razer gets the same split so that both hosts behave alike; its numbers are reported
next to them.

**How long.** The last 14 days had 214 sessions that count. With that many, 14 days detect a drop of 18% in the first
measure and 37% in the second (80% power). A few days would not be enough.

**The rule, fixed now.** Keep context-mode only if both hold:

- bytes per result are at least 15% lower with the hooks on, and the whole 95% interval is below 1;
- bytes per session are not higher with the hooks on (ratio at most 1).

Otherwise remove it: a tool that cannot show a gain in this test does not earn its upkeep. If fewer than 150 sessions
count after 14 days, run on to 28 days, once. Nobody looks at the comparison before the window ends.

**Rejected.**

- *One week on, one week off:* the work differs from week to week, which is what spoiled the first measurement.
- *Replaying old sessions:* shows the direct saving only, never the extra calls.
- *A `features.ai` option for the trial:* it lives for two to four weeks, so removing the wrapper is the off switch.

**Risks.**

- Half of the new sessions put large outputs into the chat uncut and fill up sooner, and have no context-mode journal
  after a compaction. Nothing is lost: the transcript stays complete.
- The hooks are not a security boundary. The guards that check commands are separate and stay on in both halves.
- `jq` adds a few milliseconds to each hook call.
- Agents may notice the difference between sessions. That does not bias the split.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 half of the sessions run without the hooks | install check in the package: odd id gives no output and does not start the hook, even id and missing id pass payload and exit code through | pre-merge |
| O2 one command compares the halves | `scripts/test_context_bytes.py`, and a run over the past 14 days, when both halves had the hooks | pre-merge |
| O3 the result is recorded and the rule applied | the script's output on the issue after 14 days, and a follow-up PR | post-merge |

## Steps

1. `pkgs/context-mode/default.nix`:
   - Add `trialHook`, a `writeShellScript`: read stdin; take `.session_id` with the store path of `jq`; exit 0 without
     output when it ends in `[13579bdf]`; otherwise `exec "$@"` with the payload on stdin. Comment: #3975, temporary.
   - In the `jq` that rewrites `hooks/claude-code.json`, put `${trialHook}` in front of the node command.
   - Install check: change the "store node" pattern to expect the wrapper, then node. Run the wrapper with a stub
     command for an odd id, an even id, an id in upper case, no id, and invalid JSON. Check the output, the unchanged
     payload and the exit code.
   → verify by `nix build .#nixosConfigurations.p620.pkgs.customPkgs.context-mode`, and by piping a sample payload with
   an odd and an even id through the built hook command
   Deps: none
   Traps: the other agents' hook files stay untouched; hooks fail open
   Skills: none
2. `scripts/context-bytes.py`: add `--trial`, which prints the three ratios and the counts. `session()` also returns
   the number of results and `ctx_` calls; the output without `--trial` stays the same. New
   `scripts/test_context_bytes.py`: fixture transcripts in a temporary folder; checks the split by file name, the
   10-result limit, the window, a known ratio and its interval, and the old output. Add the test to `test-guards` in
   the `Justfile`.
   → verify by `python3 -I scripts/test_context_bytes.py`, and by the run over the past 14 days: both halves had the
   hooks then, so the intervals should contain 1. If one does not, say so in the evidence and look for the cause first
   Deps: none
   Traps: standard library only; print no transcript text, only numbers (public repository)
   Skills: none

## Post-merge

1. Deploy to p620 and razer with `switch`, no reboot. The window starts at p620's switch; record it on the issue.
   p510 has context-mode too and would join at its next deploy, which needs the owner's OK and is not part of this.
2. Check one new session of each kind: the odd one has uncut output, the even one is cut.
3. After 14 days run the comparison on p620 and post it. Apply the rule in a follow-up PR: remove the wrapper, and
   context-mode too if the rule says so.

## Tests

- `python3 -I scripts/test_context_bytes.py` passes.
- `just test-guards`, `just check-syntax` pass.
- p620 and razer build; p510 is only evaluated.

## Rollback

Revert the PR and switch. New sessions then have the hooks again, whatever their id.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
