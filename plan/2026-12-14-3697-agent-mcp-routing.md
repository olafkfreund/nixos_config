---
status: approved
issue: 3697
spec: spec/2026-12-14-3697-agent-mcp-routing.md
tiers:
  1: "standard — new derived Nix value with an eval assert plus a rename across three files; route-outcomes: standard no history"
  2: "heavy — sets the security, secrets and deploy admission floors (risk-first), checked by a direct build of the generated config, which runs agent-mcp's config check"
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

This plan switches on agent-mcp's routing (agent-mcp#118, deployed by #3701) for this config. The approved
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
sentence becomes this: for a tiered step, `handoff` passes `route`, and agent-mcp picks the start rung from
labelled history.

- It picks the cheapest rung with at least two passes and more passes than model failures.
- It may first probe one untested rung below that.
- With no history, it uses the tier's start rung.
- It never picks below the floor.

The tier rubric stays. (Spec revised after codex r1 F1: the earlier "cheapest that has passed" wording left out
the probe.)

**Retained by `handoff`.**

- Recording worktree, branch, HEAD and index before dispatch.
- Verifying them before any retry.
- Checking run events for guard blocks.
- Keeping valid edits and removing only separable invalid ones.
- The read-only Codex explorer triage ask, used when the cause is unclear. It runs on the light pair, with
  `escalated_from` set to the first run's ID.
- Only a finished attempt is labelled. A refused admission (`refused: true`) is not an attempt: fix its cause.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 The generated agent-mcp config holds a ladder built from the role table, with every current role and tier pair on it, validated at build time | the step 1 eval returns `true` (each rung equals its role's normalized pair, in role order); the direct build of the generated config exits 0 and its `.routing.ladder` has 4 rungs and `.routing.start` is r0, r1, r3 | pre-merge |
| O2 Reviewer and manager runs and the security, secrets and deploy domains never fall below their floors | the generated config's `.routing.floors` equals the spec values (pre-merge); the post-merge dry runs on p620 refuse `--kind review --role worker` and a `--tier heavy` worker-pair run with `below_floor` | post-merge |
| O3 A tiered handoff passes route and on cold history starts on today's tier pair | the skill text passes `route` with no model; on p620 `agent-mcp run --dry-run --backend claude --kind ask --role worker --route nix --tier standard` is admitted at r1 with reason `cold start at r1`, and `runs pick --backend claude --work-class nix --tier standard` agrees | post-merge |
| O4 The manager labels every routed attempt and retries by runs next | the skill text has the label, triage mapping and runs next steps (pre-merge grep); for the next real tiered handoff every finished attempt's `run_result` has a `label`, and a retry has `escalated_from` and the rung `runs next` gave | post-merge |
| O5 The managed policy for Claude, Codex and agy describes the flow consistently with the skill | `grep` finds no `route-outcomes.py suggest` in the policy source; `/etc/claude-code/CLAUDE.md` in the p620 toplevel and the built `.codex/AGENTS.md` and `.gemini/AGENTS.md` all contain "picks the start rung from labelled history" | pre-merge |
| O6 p620 and razer build, and a dry-run run_start with route on p620 is admitted at the expected rung | p620 and razer toplevel builds exit 0 before the merge; dry run on p620 after the switch | post-merge |

## Steps

1. `modules/programs/agent-team.nix`: add a `ladder` list after `tiers` (line 31).
   - Map `[ roles.explorer roles.worker roles.reviewer roles.manager ]` with ids `r0` to `r3`.
   - claude and codex get `{ inherit (r.<b>) model effort; }`.
   - agy gets `{ model = "${r.agy.model}-${r.agy.effort}"; }`, only when `agyTarget` is on.
   - Wrap the list in an `assert` that, per backend, the pairs are distinct.
   - Rename `routing` (line 33) to `routingText`, and update `inherit` (line 54),
     `home/development/agent-rules.nix:31` and `modules/programs/claude-code-managed.nix:1203`.

   → verify by:
   ```sh
   nix eval --impure --expr 'let t = import ./modules/programs/agent-team.nix; n = r: { claude = { inherit (r.claude) model effort; }; codex = { inherit (r.codex) model effort; }; agy = { model = "${r.agy.model}-${r.agy.effort}"; }; }; in map (x: removeAttrs x [ "id" ]) t.ladder == map n [ t.roles.explorer t.roles.worker t.roles.reviewer t.roles.manager ] && map (x: x.id) t.ladder == [ "r0" "r1" "r2" "r3" ]'
   ```
   (`true`), and `grep -rn "team.routing\b" --include=*.nix .` (no hits).

   Deps: none

   Traps:
   - agent-team.nix takes no arguments (plain `let … in`), so the assert uses `builtins` only.
   - `routing` in Nix files outside this list may mean other things. Rename only the three uses.

   Skills: nix-language
2. `home/development/agent-mcp.nix`: in `settings` (line 26), add
   `routing = { ladder = team.ladder; start = …; floors = { roles = …; tiers = …; domains = …; }; };` with the
   values above.

   → verify by:
   ```sh
   out=$(nix build --no-link --print-out-paths '.#nixosConfigurations.p620.config.home-manager.users.olafkfreund.xdg.configFile."agent-mcp/config.json".source') || exit 1
   jq -e '(.routing.ladder | length) == 4 and .routing.start == {light:"r0",standard:"r1",heavy:"r3"} and .routing.floors == {roles:{reviewer:"r2",manager:"r3"},tiers:{standard:"r0",heavy:"r2"},domains:{security:"r2",secrets:"r2",deploy:"r2"}}' "$out"
   ```
   The build runs agent-mcp's config check.

   Red: before the change, `jq -e '.routing.floors.domains.secrets == "r2"'` on the same build exits 1.

   Deps: 1

   Traps:
   - CI does not build agent-mcp, so propagate the `nix build` exit code; never trust only the last output line.
   - A wrong rung id fails the config check at build time, which is intended.

   Skills: nix-language
3. `home/development/claude-code-skills/handoff/SKILL.md`:
   - **"Run it" (lines 50-53):** tiered steps pass `tier` and `route` with no `model` or `effort`, plus the work
     class and domain rules.
   - **"Verify and retry a tiered step" (lines 97-137):**
     - Replace only the resume rung, the next-tier rung and the triage class actions, with these:
       - label each finished attempt;
       - map the triage class to a label;
       - retry with `runs next` (a fresh run with `route`, `tier` and `escalated_from`);
       - `routing_blocked` and `brief-fail` return the step to the manager;
       - at most three attempts.
     - Keep, word for word where possible:
       - the eligibility rules;
       - recording and verifying worktree, branch, HEAD and index;
       - the guard-block check;
       - keeping valid edits;
       - the read-only Codex explorer triage ask on the light pair, with `escalated_from` set to the first run's
         ID.
     - Add: a refused admission is not an attempt and is never labelled.
   - **Lines 139-142:** keep `route-outcomes.py record`, with "until 2027-01-14".
   - Legacy text stays unchanged.

   → verify by:
   - `grep -c "runs label" …` (at least 1), `grep -c "runs next" …` (at least 1) and `grep -c "route:" …`
     (at least 1);
   - `grep -c "one level up" …` (0);
   - `grep -c "workspace_unverified\|guard blocks\|explorer" …` (at least 3, so the safeguards are still there).

   Deps: none

   Traps: the skill is also installed for Codex and agy; keep it client-neutral (no Claude-only tool names).

   Skills: none
4. `modules/programs/claude-code-managed-claude.md:68-70`: replace the `route-outcomes.py suggest` sentence with
   the policy text above. Then build both hosts and check all three generated policy files.

   → verify by `grep -c "route-outcomes.py suggest" modules/programs/claude-code-managed-claude.md` (0), then:
   ```sh
   set -e
   for h in p620 razer; do
     out=$(nix build --no-link --print-out-paths .#nixosConfigurations.$h.config.system.build.toplevel)
     echo "$h $out"
   done
   top=$(nix build --no-link --print-out-paths .#nixosConfigurations.p620.config.system.build.toplevel)
   grep -c "picks the start rung from labelled history" "$top/etc/claude-code/CLAUDE.md"
   for f in .codex/AGENTS.md .gemini/AGENTS.md; do
     p=$(nix build --no-link --print-out-paths ".#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.file.\"$f\".source")
     grep -c "picks the start rung from labelled history" "$p"
   done
   ```
   (each count at least 1; any failed build stops the script).

   Deps: 1, 2, 3

   Traps: `agent-rules.nix` asserts exactly one "Claude Code mechanics" heading; don't touch headings.

   Skills: none

## Post-merge

1. Switch p620 with the repo's p620 recipe, after announcing it on the agent bus. Do razer through p620 if the
   owner wants it now. The media server waits for the owner's OK.
2. On p620, run `agent-mcp run --dry-run` with `--cwd /mnt/code/Source-home/GitHub/agent-mcp` (outside the
   protected path) for each case:
   - `--backend codex --kind review --role worker` → `below_floor`, floor `r2`;
   - `--backend claude --kind ask --role worker --tier heavy` → `below_floor`, floor `r2`;
   - `--backend claude --kind ask --role worker --route nix --tier standard` → admitted at `r1`, reason
     `cold start at r1` (check first that `route-memory.ndjson` has no `nix` line);
   - `--backend claude --kind ask --role worker --route nix/secrets --tier light` → admitted at `r2`.

   Also run `agent-mcp runs pick --backend claude --work-class nix --tier standard`, which should match the cold
   start. Post the results on #3697.
3. After the next real tiered handoff, check with `agent-mcp runs result <id>`:
   - every finished attempt has a `label`;
   - a retry has `escalated_from` and the rung `runs next` gave.

   File the removal issue for `route-outcomes.py record`, due 2027-01-14.

## Tests

- **Step 1:** the eval expression → `true`.
- **Step 2:** the direct config build and the `jq -e` check → exit 0. The red run before the change → exit 1.
- **Step 4:** the host builds under `set -e`, then the three policy greps → at least 1 each.
- **Step 3:** the greps named in the step.

## Rollback

Revert the merge commit and switch again. Runs go back to fixed role pairs. Labels already in agent-mcp's
`route-memory.ndjson` stay and are ignored without a `routing` block.

## Deviations

None yet.

## Evidence

- 1: `nix eval --impure --expr '<step 1 expression>'` → true (each rung equals its role's normalized pair; ids r0-r3)
- 1: `grep -rn "team.routing\b" --include=*.nix .` → no hits (exit 1)
- O1: `nix eval --impure --expr '<step 1 expression>'` → true
- 2 red: `jq -e '.routing.floors.domains.secrets == "r2"' <p620 agent-mcp config.json>` before the change → false, exit 1
- 2: `nix build '.#nixosConfigurations.p620.config.home-manager.users.olafkfreund.xdg.configFile."agent-mcp/config.json".source'` → built (agent-mcp config check passed); `jq -e '<ladder 4, start, floors>'` → true, exit 0
- O1: `jq '.routing.ladder[1]'` on the built config → r1 = sonnet/medium, gpt-6.2-sol/medium, gemini-4-hydrogen-medium
- 3: `grep -c` on home/development/claude-code-skills/handoff/SKILL.md → "runs label" 2, "runs next" 1, "route:" 1, "one level up" 0, "workspace_unverified\|guard blocks\|explorer" 7
- 4: `grep -c "route-outcomes.py suggest" modules/programs/claude-code-managed-claude.md` → 0
- 4: `set -e; nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → p620 fmhck9ma…, razer crb45c8v… (both built)
- 4: `grep -c "picks the start rung from labelled history"` → 1 in p620 /etc/claude-code/CLAUDE.md, 1 in .codex/AGENTS.md, 1 in .gemini/AGENTS.md
- O5: `grep -c "picks the start rung from labelled history"` on the three generated policy files → 1 each
- O6: `nix build` of the p620 and razer toplevels → both built under set -e (pre-merge part)
- 3: after the agy-diff r1 F1 fix, `grep -c` on handoff/SKILL.md → "runs label" 2, "runs next" 1, "route:" 1, "one level up" 0, safeguards 7

## Review triage

- codex r1: 5 findings
- codex r1 F1 [blocker] the policy sentence "cheapest that has passed" omits agent-mcp's probe one rung below => fixed (spec and plan policy text restate the full pick rule; spec back to draft for re-approval)
- codex r1 F2 [blocker] the O3/O6 dry run lacks --kind (fails `run needs --kind`) and the cold-start and runs pick checks => fixed (post-merge dry runs name backend, kind, role and cwd; cold-start reason and runs pick cross-check added)
- codex r1 F3 O1 checks only rung count and O5 only Claude's policy file => fixed (step 1 eval compares each rung to its role pair; step 2 checks start and floors; step 4 greps CLAUDE.md, .codex/AGENTS.md and .gemini/AGENTS.md)
- codex r1 F4 step 3's replacement range would drop the retry safeguards and the triage ask; O4 checked via an aggregate report => fixed (step 3 names what is kept; refused admissions are not labelled; O4 checks each attempt's label, escalated_from and rung)
- codex r1 F5 step 2's check relied on step 4's later build, the build loop hid failures, and step 2's domain floors are heavy => fixed (step 2 has a direct config build and a red check, tier heavy; step 4 depends on 1-3 and runs under set -e)
- agy-diff r1: 1 finding
- agy-diff r1 F1 in handoff/SKILL.md the label step (incl. pass) sits under the failed-attempt lead-in and before triage, so a pass or an unclear failure is labelled in the wrong order => fixed (the label rule moves to the top of "Verify and retry" for every finished attempt; the failure ladder starts with "find the cause", triage then label)
