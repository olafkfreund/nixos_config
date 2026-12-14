---
status: approved
issue: 3697
author: olafkfreund
---

# Intent: use agent-mcp's cheapest-first routing for delegated runs

## Problem

agent-mcp 1a11ae1 (agent-mcp#118, deployed on p620 by #3701) can now do three things:

- pick the cheapest model and effort that has worked for a kind of work;
- climb only after a model failure;
- refuse any run below a floor for its role, tier or domain.

None of this is switched on here:

- `home/development/agent-mcp.nix` writes no `routing` block, so a run with `route` and no model is refused
  `routing_unconfigured`, and no run is checked against a floor.
- The `handoff` skill picks a fixed tier pair from the managed table (`modules/programs/agent-team.nix`). It
  climbs by a hand-written ladder (resume one effort up, triage, next tier).
- It records outcomes in its own log (`route-outcomes.py`, #3686). agent-mcp never sees those outcomes, so it
  cannot learn a cheaper starting rung.

Light and standard work therefore always starts on the tier's pair, even where a cheaper pair has passed before.

## Proposed outcome

- **O1.** The generated agent-mcp config holds a `routing` ladder built from the managed role table. Every pair a
  role or tier uses today is a rung, so no current run becomes `off_ladder`. agent-mcp validates the config at
  build time, as it does now.
- **O2.** Floors stop the cheap path where it matters. Reviewer and manager runs never fall below their role's
  pair today, and named risky domains (at least security and secrets) never fall below a configured rung.
- **O3.** A tiered `handoff` passes `route` (work class, and domain when one applies) so agent-mcp picks the rung.
  On cold history it starts at the tier's pair, as today.
- **O4.** After its acceptance check, the manager labels every routed attempt once with `agent-mcp runs label`
  (`pass`, `model-fail`, `brief-fail` or `env-fail`). A retry takes the rung `agent-mcp runs next` gives, or stops
  where it says to stop.
- **O5.** The managed policy text (Claude, Codex and agy) describes the new flow and stays consistent with the
  `handoff` skill.
- **O6.** p620 and razer build, and a dry-run `run_start` with `route` on p620 is admitted at the expected rung.

## Affected users and systems

- `modules/programs/agent-team.nix`: the role and tier tables; the existing `routing` attribute is policy text
  for `@agent_routing@`, which is a name clash to resolve.
- `home/development/agent-mcp.nix`: the generated config.
- `home/development/claude-code-skills/handoff/SKILL.md` and `route-outcomes.py`.
- `modules/programs/claude-code-managed-claude.md` and the Codex and agy policy text built from it.
- p620 and razer, where agent-mcp runs. p510 only with the owner's OK.

## Constraints

- **Today's behaviour on cold history.** With no labels, every run starts on the pair it gets today. Cheaper
  rungs are used only after labelled passes.
- **No new models.** The ladder only orders pairs already in the managed table; renaming a model stays a change
  to that table.
- **Managers keep control.** Labels come from the manager after its own check, never from a worker or a run's
  verdict. Agent output stays advice.
- **Keep #3686's evidence.** Nothing recorded in `route-outcomes.py`'s log is lost.
- **The `run_start` input stays within agent-mcp's tool size limit.** This needs no agent-mcp change.

## Open questions

1. **How low may each tier go?** The savings come only from floors below the tier's start rung. Recommended:
   - light work: no floor;
   - standard work: floor at the light pair (haiku, luna or hydrogen at low);
   - heavy work: floor at the reviewer pair (opus, astra or neon at medium), one rung under today's heavy pair.
2. **Which domains get a floor, and at which rung?** Recommended: `security`, `secrets` and `deploy` at the
   reviewer pair.
3. **What happens to `route-outcomes.py`?** Recommended: keep `record` for one month beside `runs label`, then
   retire it once `runs report --by route` covers it. The other choice is to retire it now and keep the old log
   read-only.
4. **Automatic pick from the start, or label-only first?** Recommended: automatic from the start. On cold
   history it gives today's pair, and floors bound it.
