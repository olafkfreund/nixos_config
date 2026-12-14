---
status: approved
issue: 3697
intent: intent/2026-12-14-3697-agent-mcp-routing.md
---

# Spec: use agent-mcp's cheapest-first routing for delegated runs

## Decisions on the intent's open questions

These were taken as recommended when the intent was approved (2026-12-14):

1. **Tier floors:** none (revised 2026-12-14, owner-approved). The first version floored standard at the light pair
   and heavy at the reviewer pair, and floored the reviewer and manager roles. A dry-run matrix showed that refuses
   runs that work today:
   - of 660 patterns covering every backend, kind, role and tier, and every role-table model at every effort,
     226 were refused;
   - they were reviews on the explorer or worker role, runs labelled `tier: heavy` on a cheaper role, and explicit
     pairs off the ladder.

   The owner's constraint is that nothing that works today may break. With domain floors only, all 660 are still
   admitted, because agent-mcp checks a run against the ladder only when a floor applies, and domains come only
   with `route`.
2. **Domain floors:** `security`, `secrets` and `deploy`, each at the reviewer pair.
3. **`route-outcomes.py`:** `record` stays beside `runs label` until 2027-01-14, then it is retired.
4. **Pick:** automatic from the start.

## Design

### Ladder (O1): `modules/programs/agent-team.nix`

- Add `ladder`: one rung per role pair, ordered cheapest first.

  | Rung | Role pair | claude | codex | agy |
  |---|---|---|---|---|
  | `r0` | explorer | haiku (low) | gpt-6-luna (low) | gemini-4-hydrogen-low |
  | `r1` | worker | sonnet (medium) | gpt-6.2-sol (medium) | gemini-4-hydrogen-medium |
  | `r2` | reviewer | opus (medium) | gpt-6.2-astra (medium) | gemini-4-neon-medium |
  | `r3` | manager | opus (high) | gpt-6.2-astra (high) | gemini-4-neon-high |

- The rungs are built from `roles`, not written out. A model renamed in `roles` moves its rung with it, and every
  role or tier pair stays on the ladder by construction.
- agy rungs name only a model, because agy model names carry the effort, as
  `home/development/agent-mcp.nix:10` does today.
- A rung is dropped for agy when `agyTarget` is off, like `tiers`.
- An `assert` makes the evaluation fail when two rungs have the same pair for a backend. agent-mcp would accept
  that, but the climb would stall.
- Rename the existing `routing` attribute (the `@agent_routing@` policy text) to `routingText`. Update its two
  users: `home/development/agent-rules.nix:31` and `modules/programs/claude-code-managed.nix:1203`. This frees
  `routing` for the agent-mcp block and removes the clash.

### Config (O1, O2): `home/development/agent-mcp.nix`

`settings.routing` takes the following values:

- `ladder`: from `team.ladder`.
- `start`: `{ light = "r0"; standard = "r1"; heavy = "r3"; }`. These are today's tier pairs (`tiers` maps
  light → explorer, standard → worker, heavy → manager), so cold history behaves as it does today.
- `floors.domains`: `{ security = "r2"; secrets = "r2"; deploy = "r2"; }`. There are no role or tier floors
  (decision 1). A floor applies only to a run whose `route` names one of these domains.
- Reviewer and manager runs keep their role pairs, as today: nothing routes them, so nothing picks a cheaper rung
  for them (O2).
- `memory_days` keeps agent-mcp's default (90).

The existing build step (`agent-mcp runs list` against the generated file) already rejects a config agent-mcp
cannot parse, so a bad ladder fails the host build.

**Effect on runs started today without a route.**

- No floor applies to them, so agent-mcp neither checks nor changes their pair. Every one of today's patterns is
  admitted exactly as before (the 660-pattern dry-run matrix, a pre-merge check).
- The `handoff` skill's "resume one effort up" step (for example sonnet at high) is replaced by `runs next`. On a
  routed run with a domain floor, it would be `off_ladder`.

### `handoff` skill (O3, O4): `home/development/claude-code-skills/handoff/SKILL.md`

**Run it, tiered steps.**

- Pass `tier` (as now) and `route: "<work_class>[/<domain>]"`, with no `model` and no `effort`. agent-mcp picks
  the rung.
- The work class is the step's main file kind, using the names `route-outcomes.py` already uses: `nix`,
  `shell`, `python`, `js`, `docs`, `other`.
- The domain is one of `security`, `secrets` or `deploy` when the plan step's tier reason names it. Otherwise
  there is none.
- Legacy steps (plans without `tiers:`) are unchanged. They get no route.

**Verify and retry.** The hand-written ladder (resume one effort up, triage, next tier) is replaced:

1. After each attempt and the manager's own acceptance check, label it once:
   `agent-mcp runs label <run-id> --outcome <o>`.
   - `pass`: the check passed and the diff is right.
   - `model-fail`: the model could not do it.
   - `brief-fail`: the plan or prompt was wrong.
   - `env-fail`: a tool, guard, quota or the machine failed.
2. When the cause is unclear, keep today's triage ask. It is one read-only Codex explorer run, given the step, the
   diff, the check output and each run's final text. Map its class to the label:
   - `capability` → `model-fail`;
   - `plan-gap` → `brief-fail`;
   - `environment` or `flaky` → `env-fail`.
3. Retry with `agent-mcp runs next <last run-id>`.
   - It gives a rung: start a fresh run with the same `route`, `tier` and `escalated_from` set to the last run's ID.
   - It gives `routing_blocked` (3 failures, or 2 model failures): stop and return the step to the manager.
   - After `brief-fail`, the plan is fixed or the owner is asked before any retry, as with `plan-gap` today.
4. The three-attempts-per-step limit stays.

**Record.** After the last attempt, keep `route-outcomes.py record <last run id> --outcome accepted|rejected`
until 2027-01-14 (decision 3). A dated line in the skill says when it stops, and a follow-up issue is filed for
its removal.

### Managed policy text (O5): `modules/programs/claude-code-managed-claude.md`

- In **Worker tiers**, replace the `route-outcomes.py suggest … standard` sentence with this one: for a tiered
  step, `handoff` passes `route`, and agent-mcp picks the start rung from labelled history.
  - It picks the cheapest rung with at least two passes and more passes than model failures.
  - It may first probe one untested rung below that.
  - With no history, it uses the tier's start rung.
  - It never picks below the floor.

  This is agent-mcp#118's approved pick rule, stated as the clients will see it.
- The tier rubric (light, standard, heavy) stays. It now chooses the start rung, not a fixed pair.
- Codex and agy read the same file through `agent-rules.nix`, so they get the same text.

## Alternatives rejected

- **A ladder written out in `agent-mcp.nix`:** it would drift from the role table. Building it from `roles` keeps
  one source.
- **Extra rungs between the role pairs** (for example haiku at medium): these are new pairs with no history, and
  the intent says no new models. They can be added later as a table change.
- **Label-only first, then the automatic pick:** on cold history the automatic pick gives today's pair anyway, so
  a label-only phase delays nothing useful (decision 4).
- **Retiring `route-outcomes.py` now:** this loses the comparison while `runs report --by route` fills up
  (decision 3).
- **Keeping the resume-one-effort-up step:** an effort change off the ladder is refused under a floor. `runs next`
  gives the next different pair instead.

## Risks

- **A routed run below a domain floor is refused.** This applies to security, secrets or deploy work started
  cheaply. This is intended, and the refusal names the floor. Unrouted runs are never refused by routing.
- **Routed heavy work can drift down.** With no heavy-tier floor, a routed heavy step starts at `r3` but may move
  to a cheaper rung once that rung has two labelled passes for the same work class. The domain floors cover the
  riskiest heavy work. Tier floors can be added later, once the owner accepts the refusals they bring.
- **Model availability.** Cheaper rungs are used only after two labelled passes. A weak rung that slips through
  costs one `model-fail` and a climb.
- **Hosts:** p620 and razer build the new config. p510 builds it only at its next deploy, which needs the owner's
  OK.
- **Rollback:** reverting the commit removes `routing`, and runs go back to role pairs. Labels in
  `route-memory.ndjson` stay and do no harm.

## Verification

- **O1:**
  - `nix build` of the p620 and razer toplevels exits 0, which runs agent-mcp's config check.
  - `nix eval` of `team.ladder` shows four rungs with no duplicate pair.
  - Every `roles.<r>` pair matches a rung (eval check).
- **O2 and no regressions:**
  - Before merge, the dry-run matrix admits all 660 patterns under both the live config and the new one.
  - On p620 after deploy, these dry runs (with a `--cwd` outside the protected path) give:
    - `--backend claude --kind ask --role worker --route nix/secrets --tier light` → admitted at `r2`;
    - `--backend codex --kind review --role reviewer --route nix/deploy` → admitted at `r2`;
    - `--backend codex --kind review --role worker` → admitted on the worker pair, as today.
- **O3:** on p620, with no `nix` labels in route memory:
  - `agent-mcp run --dry-run --backend claude --kind ask --role worker --route nix --tier standard` → admitted
    at `r1` (today's worker pair), with reason `cold start at r1`;
  - `agent-mcp runs pick --backend claude --work-class nix --tier standard` agrees.
- **O4:**
  - The skill text has the label, triage-to-label and `runs next` steps.
  - Post-merge, for the next real tiered handoff: every finished attempt's `run_result` carries a `label`. A retry
    carries `escalated_from` and the rung `runs next` gave.
- **O5:**
  - `grep` finds no `route-outcomes.py suggest` in the managed policy.
  - All three generated files contain the new sentence: `/etc/claude-code/CLAUDE.md`, and Home Manager's
    `.codex/AGENTS.md` and `.gemini/AGENTS.md`.
- **O6:** the builds above; the deploy and dry runs on p620 (post-merge).
