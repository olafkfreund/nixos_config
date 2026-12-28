---
status: approved
issue: 3967
# coders: none. One small step, done by the manager.
tiers:
  1: "standard — deletes code across several files, covered by builds and the existing guard tests"
reviewers:
  - codex (plan)  # default plan reviewer
  - codex (diff)  # default diff reviewer, another provider than the implementer
files:
  - plan/2026-12-27-3967-remove-steer-hook.md
  - hosts/common/nixos/llm-index-steer.py
  - hosts/common/nixos/llm-index-steer.test.sh
  - hosts/common/nixos/llm-index.nix
  - hosts/p620/nixos/nixarchy.nix
  - home/development/agent-rules.nix
  - scripts/steer-usage.py
  - scripts/test_steer_usage.py
  - Justfile
dependencies: []
---

# Plan: remove the llm-index search hook

## Why

The hook from #3671 blocks an exact-name Grep once and tells the agent to use the llm-index search. After almost two
weeks on p620 the search share is 0.5%; the goal was 20% and the baseline 0.6%. It can act on 69 of 994 Grep calls only,
and agents repeated 15 of the 20 searches it blocked. It costs a blocked call each time and about 690 lines to maintain.

This plan applies only if the final measurement on 2026-12-28 fails (#3692, O6). If it passes, the plan is dropped.

## Proposed outcome

- **O1.** Claude Code's managed settings on p620 no longer contain the hook, neither before Grep nor at session start.
- **O2.** The general rule that tells agents to use the llm-index search is still in every agent's instructions.
- **O3.** The llm-index search still answers on p620.

## Design

Delete the hook, its option, its tests and the script that measured it. Also delete the extra note for Codex and agy,
which the same option switches on. The general llm-index rules already tell every agent when to use the search.

Rejected:

- **Extend the hook to `grep` in the terminal.** Agents run about 120,000 terminal commands with `grep` in two weeks, most
  of them to filter output. Telling those apart from code searches would block harmless commands.
- **Only switch the option off.** That leaves unused code and its tests behind.

Risk: none for running services. razer and p510 never had the option on, so nothing changes for them.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 The managed settings no longer contain the hook | p620's built settings hold 0 mentions of the hook; it was 2 before | pre-merge |
| O2 The general rule is still in every agent's instructions | the built Claude, Codex and agy rules name the `search(` tool | pre-merge |
| O3 The search still answers on p620 | a search for a known name after the deploy | post-merge |

## Steps

1. First run the final measurement for #3692 and record its numbers: this step deletes the script. Start only if it
   exits 1. Then delete `hosts/common/nixos/llm-index-steer.py`, `hosts/common/nixos/llm-index-steer.test.sh`,
   `scripts/steer-usage.py` and `scripts/test_steer_usage.py`. Remove what uses them:
   - `hosts/common/nixos/llm-index.nix:153` (the option), `:163-178` (the hook wiring) and the outer `pkgs`
     argument at `:5`, which only that block uses;
   - `hosts/p620/nixos/nixarchy.nix:79`;
   - `home/development/agent-rules.nix:18-20` (`steerRule`) and its two uses at `:76` and `:81`;
   - `Justfile:196`.

   → verify by `git grep -nE 'steer\.enable|steerRule|llm-index-steer|steer-usage'` outside `plan/`, `spec/` and
   `intent/` with no result, `just test-guards`, `just check-syntax`, and builds of p620 and razer
   Deps: none
   Traps: `sourcePath` and `excludePaths` in `llm-index.nix` are still used by the index itself; p510 is only evaluated.
   Skills: none

## Post-merge

1. Deploy p620 with `just p620`; no reboot. Check that a search still answers.
2. Post the final numbers on #3692 with a link to this change. O6 stays unticked, because #3671 allows the tick only on
   a pass; the comment says that it failed and is closed by the owner's decision.

## Tests

```bash
just test-guards
just check-syntax
just test-host p620
just test-host razer
```

All pass.

## Rollback

Revert the merge and deploy p620.

## Deviations

None yet.

## Evidence

- 1 red: `python3 -I scripts/steer-usage.py --since 2026-12-14T09:20:44Z --until 2026-12-28T09:20:44Z --check` → exit 1
- 1: `steer-usage.py, same run` → 3743 transcripts; search 5, Grep 1209, Glob 74
- 1: `steer-usage.py, same run` → search share 5/1288 = 0.4%; whole-file Read after 74/1288 = 5.7%
- 1: `steer-usage.py, same run` → 20 lookups refused, 15 repeated
- 1: `just test-guards` → exit 0
- 1: `just check-syntax` → exit 0
- 1: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → exit 0; razer too; p510 only evaluated
- 1: `git grep -nE 'steer\.enable|steerRule|llm-index-steer|steer-usage'` → no hit outside plan, spec and intent
- O1: `grep -o llm-index-steer <p620 build>/etc/claude-code/managed-settings.json` → 0 mentions, 2 before
- O2: `grep -c 'search(' <built rules of Claude, Codex and agy>` → 1 in each

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] O2 needs a live search but is marked pre-merge => fixed (plan/2026-12-27-3967-remove-steer-hook.md)
- codex-plan r1 F2 [blocker] O6 may be ticked only on a pass; measure before deleting the script => fixed (plan/2026-12-27-3967-remove-steer-hook.md)
- codex-plan r1 F3 the hook block ends at line 178, and `pkgs` becomes unused => fixed (plan/2026-12-27-3967-remove-steer-hook.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 the evidence lacks the measured numbers => fixed (plan/2026-12-27-3967-remove-steer-hook.md)
