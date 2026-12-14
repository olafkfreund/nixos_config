---
status: draft
issue: 3697
spec: spec/2026-12-14-3697-agent-mcp-routing.md
tiers:
  1: "standard — new derived Nix value with an eval assert plus a rename across three files; route-outcomes: standard no history"
  2: "standard — admission policy for every agent-mcp run, checked by agent-mcp's build-time config check and dry runs; route-outcomes: standard no history"
  3: "light — skill documentation only, one file, checked by the host build and a grep"
  4: "light — policy text only, one file, checked by the host build and a grep of the generated policy"
reviewers:
  - "codex (plan) — default plan reviewer when Claude Code manages"
  - "agy (diff) — a provider other than the implementer (Claude); the owner wants agy as a reviewer on agent-mcp work"
files:
  - modules/programs/agent-team.nix
  - home/development/agent-rules.nix
  - modules/programs/claude-code-managed.nix
  - home/development/agent-mcp.nix
  - home/development/claude-code-skills/handoff/SKILL.md
  - modules/programs/claude-code-managed-claude.md
  - plan/2026-12-14-3697-agent-mcp-routing.md
dependencies: []
---

# Plan: use agent-mcp's cheapest-first routing for delegated runs

This plan switches on agent-mcp's routing (agent-mcp#118, live since #3701) for this config. The approved
decisions it carries are:

**Ladder.** The rungs are built from the role table in `modules/programs/agent-team.nix`, cheapest first:

| Rung | Role pair |
|---|---|
| `r0` | explorer |
| `r1` | worker |
| `r2` | reviewer |
| `r3` | manager |

- claude and codex rungs carry `{ model; effort; }`. agy rungs carry `{ model = "<model>-<effort>"; }`, as
  `home/development/agent-mcp.nix:10` does.
- agy is dropped when `agyTarget` is off.
- An eval `assert` fails when two rungs share a pair for one backend.

**Rename.** The policy-text attribute `routing` (`@agent_routing@`) becomes `routingText`. Its users are
`home/development/agent-rules.nix:31` and `modules/programs/claude-code-managed.nix:1203`.

**agent-mcp config.**

- `start`: `{ light = "r0"; standard = "r1"; heavy = "r3"; }`, today's tier pairs.
- `floors.roles`: `{ reviewer = "r2"; manager = "r3"; }`.
- `floors.tiers`: `{ standard = "r0"; heavy = "r2"; }`.
- `floors.domains`: `{ security = "r2"; secrets = "r2"; deploy = "r2"; }`.
- `memory_days` stays at agent-mcp's default.

**`handoff`, tiered steps.**

- Pass `tier` and `route: "<work_class>[/<domain>]"`, with no model or effort.
- Work classes are `nix`, `shell`, `python`, `js`, `docs` or `other` (`route-outcomes.py` KINDS). The domain is
  `security`, `secrets` or `deploy` when the tier reason names one.
- After each attempt and the manager's check, run `agent-mcp runs label <id> --outcome pass|model-fail|brief-fail|env-fail`.
- Triage classes map to labels: `capability` → `model-fail`, `plan-gap` → `brief-fail`, `environment` or
  `flaky` → `env-fail`.
- Retry with `agent-mcp runs next <last id>`:
  - a rung: start a fresh run with the same `route` and `tier`, and `escalated_from` set to the last run's ID;
  - `routing_blocked`: return the step to the manager;
  - after `brief-fail`: fix the plan or ask the owner first.
- At most three attempts per step.
- The "resume one effort up" step is removed.
- `route-outcomes.py record` stays until 2027-01-14.
- Legacy steps (plans without `tiers:`) are unchanged.

**Policy.** In `modules/programs/claude-code-managed-claude.md`, the `route-outcomes.py suggest … standard`
sentence becomes this: for a tiered step, `handoff` passes `route` and agent-mcp picks the rung (cheapest that
has passed, never below the floor). The tier rubric stays.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 The generated agent-mcp config holds a ladder built from the role table, with every current role and tier pair on it, validated at build time | `nix eval --json --file modules/programs/agent-team.nix ladder` shows 4 rungs; host builds exit 0; the generated config's `.routing` has 4 rungs | pre-merge |
| O2 Reviewer and manager runs and the security, secrets and deploy domains never fall below their floors | the generated config's `.routing.floors` equals the spec values; dry runs on p620 refuse a review on the worker pair and a heavy run on the worker pair | post-merge |
| O3 A tiered handoff passes route and on cold history starts on today's tier pair | the skill text passes `route` with no model; `agent-mcp run --dry-run --route nix --tier standard` on p620 is admitted at r1 | post-merge |
| O4 The manager labels every routed attempt and retries by runs next | the skill text has the label, triage mapping and runs next steps; the next tiered handoff shows labelled in `runs report --by route` | post-merge |
| O5 The managed policy for Claude, Codex and agy describes the flow consistently with the skill | `grep` finds no `route-outcomes.py suggest` in the policy source; the generated policy contains the new sentence | pre-merge |
| O6 p620 and razer build, and a dry-run run_start with route on p620 is admitted at the expected rung | p620 and razer toplevel builds exit 0 before the merge; dry run on p620 after the switch | post-merge |

## Steps

1. `modules/programs/agent-team.nix`: add a `ladder` list after `tiers` (line 31). Map `[ roles.explorer
   roles.worker roles.reviewer roles.manager ]` with ids `r0` to `r3`. claude and codex get `{ inherit
   (r.<b>) model effort; }`, and agy gets `{ model = "${r.agy.model}-${r.agy.effort}"; }` only when
   `agyTarget`. Wrap the list in `assert` that, per backend, the pairs are distinct. Rename `routing` (line 33)
   to `routingText`, and update `inherit` (line 54), `home/development/agent-rules.nix:31` and
   `modules/programs/claude-code-managed.nix:1203`.
   → verify by `nix eval --json --file modules/programs/agent-team.nix ladder` (4 rungs, ids `r0` to `r3`) and
   `grep -rn "team.routing\b" --include=*.nix .` (no hits).
   Deps: none
   Traps: agent-team.nix takes no arguments (plain `let … in`), so the assert uses `builtins` only. `routing`
   in Nix files outside this list may mean other things; rename only the three uses.
   Skills: nix-language
2. `home/development/agent-mcp.nix`: in `settings` (line 26), add
   `routing = { ladder = team.ladder; start = …; floors = { roles = …; tiers = …; domains = …; }; };` with the
   values above.
   → verify by building p620 and razer (step 4's command), whose `agent-mcp runs list` step validates the
   config, then `jq .routing` on the `agent-mcp-config.json` in the p620 closure: 4 rungs, and floors and start as
   above.
   Deps: 1
   Traps: CI does not build agent-mcp, so build the hosts locally and check the exit code, never only the last
   output line. A wrong rung id fails the config check at build time, which is intended.
   Skills: nix-language
3. `home/development/claude-code-skills/handoff/SKILL.md`:
   - "Run it" (lines 50-53): tiered steps pass `tier` and `route` with no `model` or `effort`, plus the work
     class and domain rules.
   - "Verify and retry a tiered step" (lines 97-137): replace the resume, triage and next-tier ladder with
     label, triage-to-label, `runs next` and the three-attempt limit.
   - Lines 139-142: keep `route-outcomes.py record`, with "until 2027-01-14".
   - Legacy text unchanged.
   → verify by `grep -c "runs label\|runs next\|route:" home/development/claude-code-skills/handoff/SKILL.md`
   (at least 3) and `grep -c "one level up" …` (0).
   Deps: none
   Traps: the skill is also installed for Codex and agy; keep it client-neutral (no Claude-only tool names).
   Skills: none
4. `modules/programs/claude-code-managed-claude.md:68-70`: replace the `route-outcomes.py suggest` sentence with
   the route sentence above.
   → verify by `grep -c "route-outcomes.py suggest" modules/programs/claude-code-managed-claude.md` (0), then:
   ```sh
   for h in p620 razer; do
     out=$(nix build --no-link --print-out-paths .#nixosConfigurations.$h.config.system.build.toplevel)
     echo "$h exit=$?"
   done
   ```
   (both 0), and `grep -c "agent-mcp picks the rung"` on the built `/etc/claude-code/CLAUDE.md` (at least 1).
   Deps: 1
   Traps: `agent-rules.nix` asserts exactly one "Claude Code mechanics" heading; don't touch headings.
   Skills: none

## Post-merge

1. Switch p620 with `just p620`, after announcing it on the agent bus. Do razer through p620 if the owner wants
   it now. The media server waits for the owner's OK.
2. On p620, run these dry runs:
   - `agent-mcp run --dry-run --backend codex --kind review --role worker` → `below_floor` (r2);
   - `--kind implement --tier heavy --model sonnet` (claude) → `below_floor`;
   - `--route nix --tier standard` → admitted at `r1`;
   - `--route nix/secrets --tier light` → admitted at `r2`.
   Post the results on #3697.
3. After the next real tiered handoff, check `agent-mcp runs report --since <date> --by route` for its labelled
   row. File the removal issue for `route-outcomes.py record`, due 2027-01-14.

## Tests

- Step 1: `nix eval --json --file modules/programs/agent-team.nix ladder` → a JSON list of 4 rungs.
- Step 4: host builds of p620 and razer → `exit=0` for each. This runs agent-mcp's config check, which covers
  step 2.
- Steps 3 and 4: the greps named in each step.

## Rollback

Revert the merge commit and switch again. Runs go back to fixed role pairs. Labels already in agent-mcp's
`route-memory.ndjson` stay and are ignored without a `routing` block.

## Deviations

None yet.

## Evidence

## Review triage
