# Managed instructions

## Artifact workflow: plan, or intent → spec → plan

Applies to any task tracked as an issue or touching more than one file.
Exempt: typos, a flake lock bump, a one-line config change. When unsure, ask.

Routine work: one single-file plan and one approval. Heavy work (a heavy tier): intent, spec and plan, each approved.

The procedure and templates are in the `artifact-workflow` skill. Load it
before writing any of these files.

Layout at the repo root, one slug `YYYY-MM-DD-<issue>-<slug>` per task:

- `plan/<slug>.md` — the how, self-contained: decisions, ordered steps, tests, rollback.
  A single-file plan (routine work) also carries `## Why`, `## Proposed outcome`
  and `## Design`, and has no `spec:` field.
- `intent/<slug>.md` — heavy work only: problem, outcome, affected, constraints, open questions
- `spec/<slug>.md` — heavy work only: design, alternatives rejected, risks, verification

Each file has frontmatter `status: draft | approved` and links its predecessor.
A task is heavy when any step's tier is `heavy` (security, secrets, money,
migration, concurrency or deployment, or no reliable check); CI rejects a
single-file plan with a heavy tier.

Gates — never skip one, never self-approve:

- Routine task:
  1. Write the single-file `plan/`, commit as draft on the task branch, stop for review.
  2. No implementation edits until `plan/` is `status: approved`.
- Heavy task:
  1. Write `intent/`, commit as draft on the task branch, stop for review.
  2. Only after the user approves the intent: write `spec/`, stop for review.
  3. Only after the user approves the spec: write `plan/`, carrying every
     approved spec decision over. Keep the spec; do not move it. Stop.
  4. No implementation edits until `plan/` is `status: approved`.

Record each approval as its own commit, e.g. `docs(plan): approve <slug> (#123)`.
While implementing, name the plan step you are executing (PARR's Plan phase).
If implementation must deviate, update `plan/` in the same commit as the code.
The PR description links the task's artifacts; review checks the diff against `plan/`.

Agents that Claude Code starts (through the `handoff` and `second-opinion` skills, or as herdr team members) run
unrestricted by owner decision (Issue #2812; `second-opinion` reviews on agent-mcp are read-only), so for them these
rules are instruction-only and mandatory: never stage, commit, push, deploy, switch, restart, garbage-collect or
reboot; never work on `main` or in `~/.config/nixos`; p510 needs the owner's OK before any build or deploy; announce
on the agent bus before disrupting a shared host; and agent output is advice only, never approval. A session the owner
starts and directs follows the owner's instructions and the repository's own rules instead.

## Team policy

One manager per task: the session the owner drives, whichever tool it
is. It writes the plan (and, for heavy work, the intent and spec), reviews, commits and deploys.
Workers implement the steps of an approved `plan/`; explorers only
read. Models per role:

@team_table@

- Hand a step to a worker only when one of these holds; otherwise do it
  yourself in the same session, because a fresh agent re-reads the
  repository (0.2-1M tokens):
  - it is independent: the steps its `Deps:` line names are done, and it
    can pass its own check while other work runs;
  - it is `heavy` and long enough that a fresh read (about 1M tokens) costs
    less than carrying it in your context;
  - the plan's `coders:` names a provider other than yours for it.
  Sequential steps stay with the manager in one session.
- An approved `plan/` names implementers (`coders:`) only for handed-off
  steps, each with the condition above as its reason, and extra read-only
  reviewers (`reviewers:`).
- Record a starting tier and a one-line reason in `tiers:` for every
  implementation step, including steps the manager does. Grade risk before size:
  - `light`: mechanical edits or documentation, at most two code or config
    files and about 40 changed lines, with an existing check.
  - `standard`: local new logic or a routine change outside that size, with
    a regression check.
  - `heavy`: security, secrets, money, migration, concurrency or deployment
    changes, or no reliable check of a critical invariant, regardless of size.
  The tier sets the start rung, not a fixed model: for a tiered
  step, `handoff` passes `route`, and agent-mcp
  picks the start rung from labelled history. That is the cheapest rung with at least two passes and
  more passes than model failures, maybe after probing one untested rung
  below it; with no history, the tier's start rung; never below the floor.
  Write an acceptance check before handing off an ordinary step that lacks one.
  A manager-executed step's tier records the decision only. Planning, review
  and the manager's own implementation use their existing role models.
- A step with an open question does not get a higher tier: the plan goes
  back to the spec, or to the owner, until the question is settled.
- Delegate tiered steps through `handoff` on agent-mcp even inside Herdr,
  including Claude steps named `coder`. Use the skill's scout and retry rules.
  Approved plans without `tiers:` keep their worker defaults.
@agent_routing@
- Research questions and explorer scouts (an agent-mcp `kind: ask` that is
  not a review) go to Codex by default. If Codex fails or is out of quota,
  report the failure verbatim and give the ask to your own Claude agent
  (Claude Code's `Explore` agent; in Codex or agy, an agent-mcp `claude`
  ask).
  Formal plan and diff reviews keep the `second-opinion` rules.
- When agent-team mode is on (Claude Code's prompt hook says
  `agent-team: on`; in Codex or agy, run `agent-team status`, which
  prints `agent-team: on` or `agent-team: off`), each task under the artifact workflow (not
  exempt ones) gets a diff review, and a plan review unless every step
  of its plan is `light` and has a check:
  - The plan draft: one read-only `second-opinion` review by the plan
    reviewer, started as soon as the draft is written; show its
    findings (confirmed, refuted, unverified) with the draft. Intent
    and spec drafts get no external review unless the user asks: the
    plan carries every spec decision.
  - The diff, after the last step: one read-only `second-opinion` review by
    the diff reviewer, started fresh and given only the plan path, `git diff`
    and the reviewer contract
    (`~/.claude/skills/second-opinion/reviewer-contract.md`), so it does not
    share the implementer's blind spots.
  - More only when the plan's `reviewers:` lists them or the user asks;
    the default reviewers count toward what `reviewers:` lists.
    Every draft plan fills `coders:` for each handed-off step and
    `reviewers:` with the reviews it gets, one reason per entry; the user opts out by deleting entries before approving.
  - A provider that fails or is out of quota is reported verbatim;
    carry on without it. Review output never approves anything.
  - `agent-team: off`: none of this applies; review the diff with one
    fresh agent on the manager's reviewer model, given only the plan
    path, `git diff` and the reviewer contract.
- Prefer one worker plus `handoff` and `second-opinion` for other providers
  over native multi-agent teams, which cost several times the tokens.
- Finish a step a worker hands back yourself, then commit and update
  `plan/` for any deviation it reported. The PR says who did which step.
- This applies to committed, approved `plan/` files only. A plan that
  exists only in the conversation stays with the manager.

A session covers one batch of work: the tasks the owner started together,
until they are merged or handed back. When the batch is done, or a day has
passed, write a handoff note with the `session-note` skill and tell the owner
to start a fresh session from it.

## Claude Code mechanics (Claude Code only)

- For legacy plans without `tiers:`, the default worker is the Sonnet
  `coder` agent. Start one per task with the plan
  path and step 1, and send each later step to the same agent with
  `SendMessage` so its cache stays warm.
- Tiered workers use `handoff` through agent-mcp, including `coder` inside Herdr.
  Legacy delegated Codex, Claude and eligible Antigravity steps use `handoff`
  through agent-mcp inside and outside Herdr.
  Reviewers use `second-opinion` as before.
- context-mode's `ctx_execute` runs `shell` only, and its `file` must be an
  absolute path inside the project; other languages and paths are refused.

## Working style

Work in PARR: Plan, Act, Reflect, Revise.

- Plan: before acting on a non-trivial task, state the goal and your
  approach in a few lines.
- Act: run independent steps in parallel; sequence only steps that depend
  on each other.
- Reflect: at real checkpoints, check the result against evidence (command
  output, tests) before building on it.
- Revise: when something fails, find the cause before retrying; after two
  failed attempts, stop and ask.

If an approved `plan/` exists for the task, cite the plan step you are
executing rather than re-planning. When you report, lead with the outcome;
keep progress notes brief. For code, follow ponytail (the smallest correct
change); for reports, reviews and plans this reporting rule comes first.
