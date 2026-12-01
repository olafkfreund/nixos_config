# Antigravity global standards

## Model by stage

Models per role are in the Team policy table below.

- Intent, spec, plan and revisions: `agy --model <manager row id>`.
- Implementation of an approved `plan/`: hand a step to a worker with the
  `handoff` skill (worker row, write access, guarded). A worker does not
  commit; it reports changed files and plan deviations.
- Review: `agy --mode plan --model <reviewer row id>`. Another provider's review
  goes through the `second-opinion` skill.
- At every gate's "stop for review", name the next stage's model and command.
