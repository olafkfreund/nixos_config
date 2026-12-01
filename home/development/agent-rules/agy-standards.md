# Antigravity global standards

## Model by stage

Models per role are in the Team policy table below.

- Intent, spec, plan and revisions: `agy --model <manager row id>`.
- Implementation of an approved `plan/`: use `handoff` through agent-mcp
  for tiered delegation, including inside Herdr. The plan's `tiers:` entry
  selects the worker model and effort, and `handoff` governs retries.
  Plans without `tiers:` use the existing worker model and effort through
  agent-mcp for delegated Codex work. Antigravity requires `agyTarget`.
  A guarded worker reports changed files and plan deviations. The manager commits.
- Review: `agy --mode plan --model <reviewer row id>`. Another provider's review
  goes through the `second-opinion` skill.
- At every gate's "stop for review", name the next stage's model and command.
