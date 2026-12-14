---
status: approved
issue: 3686
intent: intent/2026-12-13-3686-route-outcome-log.md
---

# Spec: log tiered step outcomes and use them to pick tiers

Revision 2, after the Codex plan review r1. Changes are marked **(r2)**.

## Design

### What agent-mcp already records

Every agent-mcp run has a `meta.json` under `~/.local/state/agent-mcp/runs/<id>/` with the request (`backend`, `kind`,
`role`, `cwd`), `tier`, `escalated_from`, `model`, `effort`, `state`, `verdict`, `created_at`, and
`result.usage.total_tokens` and `result.changed_files`. On p620, 2026-11-30 to 2026-12-13:

| Starting tier | Runs | Failed | Mean tokens per succeeded run |
|---|---|---|---|
| heavy | 258 | 14 | 3.9 M |
| standard | 154 | 13 | 1.9 M |
| light | 62 | 8 | 0.17 M |

Three things are missing, and `docs/tooling/token-budget.md` says so ("Escalations, acceptance and rework are not in
the run records"):

- whether the manager accepted the step: a `succeeded` run can still fail its acceptance check;
- the task's issue and the kind of work;
- the failure class of the triage rung.

agent-mcp also prunes runs older than its `retain_days`, so its store cannot hold history on its own.

### The log

`home/development/claude-code-skills/handoff/route-outcomes.py` (new) ships beside the handoff `SKILL.md`, so every
agent and host that has the skill also has the script (`~/.claude/skills/handoff/`, `~/.agents/skills/handoff/`). It
is standard-library Python, run as `python3 -I <skill dir>/route-outcomes.py`. It has three commands:

- **`record RUN_ID --outcome accepted|rejected`.** The manager runs it once per tiered step, after its own
  acceptance check, on any run of the step. The script:
  - **(r2)** finds the first attempt: the run itself, or the run its `escalated_from` names. The handoff ladder sets
    `escalated_from` to the first run on every retry, so a step's attempts form a star, not a chain. Its attempts are
    the first run and every `implement` run whose `escalated_from` is the first run, in `created_at` order;
  - **(r2)** refuses, with exit 1, a first run without a `tier`. An admission refusal stores no tier and ran nothing,
    so it is not a tiered step;
  - reads each attempt's tier, backend, model, effort, state and tokens from the run store;
  - takes the failure class from an explorer `ask` whose `escalated_from` names the first attempt: the first word of
    its final text, if it is one of `capability`, `plan-gap`, `environment` or `flaky`. A missing answer gives null;
  - reads the issue from the first attempt's `cwd` branch name (`<type>/<n>-...`, else none);
  - sets the kind from the `path` of all attempts' changed files by extension: `nix`, `shell`, `python`, `js`,
    `docs`, **(r2)** `other` for any other extension, or `mixed` when no kind holds a majority.

  It then appends one JSON line to `~/.local/state/route-outcomes/outcomes.jsonl`. A step already logged (same first
  run id) is not logged again; **(r2)** an exclusive lock on the log covers the lookup and the append. A missing or
  unreadable run makes it exit 1 with the reason and write nothing.

  **(r2) Every value is checked, not only the keys.** Run ids must be UUIDs. The backend, tier, state, kind, class and
  outcome come from closed lists. Model and effort must match `[A-Za-z0-9._:-]{1,64}`; any other value is logged as
  `unknown`. Tokens are non-negative integers. Paths, prompts and answer text are never logged; only the class word
  is taken from the triage answer.

  **(r2) Missing usage.** An attempt without `total_tokens` counts as 0, and the line gets `tokens_complete: false`.
- **`report [--days N]`** prints one row per kind and starting tier: steps, first-attempt accepted share, accepted
  share, and median tokens per accepted step. **(r2)** A step's tokens are the sum over its attempts; only steps with
  `tokens_complete` count toward the median. It also prints how many tiered implement runs in the window no logged
  step covers.
- **`suggest KIND TIER`** prints the tier to start a step on, with the log lines behind it. It lowers `standard` to
  `light` only when the log has at least two `light` steps of that kind accepted on the first attempt, and no `light`
  step of that kind with a `capability` failure in the last 28 days. It never lowers `heavy` and never suggests a
  higher tier. With too little data it prints the given tier and `no history`.

### The rules

- **`handoff/SKILL.md`, "Verify and retry a tiered step".** The triage ask sets `escalated_from` to the first run's
  ID and asks for the class as the first word of its answer. A new last paragraph says: after the acceptance check of
  every tiered step, run `record` on its last run, with `accepted` or `rejected`.
- **`modules/programs/claude-code-managed-claude.md`, the tier rubric.** One sentence: before writing a `standard`
  tier, run `suggest <kind> standard`; when it prints `light`, use `light` and cite its line in the `tiers:` reason.
  Codex and agy get the same text, because `agent-rules.nix` builds their rules from this file.
- **`docs/tooling/token-budget.md`, the Routing paragraph.** The routing review adds `route-outcomes.py report
  --days 28` for acceptance and escalation. The sentence saying they are not in the run records is replaced.

Reviews and asks are not tiered steps and are never logged. Floors are unchanged: reviewers keep their role model,
and the rubric's `heavy` causes never come from history.

## Alternatives rejected

- **A log the manager writes by hand (bossy's way).** The model would spend tokens composing each line, and the
  fields could drift. A script that reads the run store costs one short command.
- **Reading agent-mcp's run store directly, with no log.** Runs are pruned after `retain_days`. Acceptance and the
  issue are not in it, and the worktree a `cwd` names is removed after merge.
- **Changing agent-mcp to store acceptance.** It is an external package. The log can be added here and moved upstream
  later.
- **Lowering `heavy` steps by history.** That is where most tokens go (3.9 M per run), but the approved intent keeps
  `heavy` causes, such as security and deployment, off limits.
- **A kind chosen by the manager per step.** It would need a list to keep consistent. File extensions are coarse, but
  they are free and the same for every agent.
- **Packaging `route-outcomes` on PATH through `agent-usage.nix`.** That module is on p620 only; razer managers need
  it too. The skill directory already reaches every agent and host.
- **bossy's full effort ladder, from Haiku low to Opus xhigh.** The handoff ladder already raises effort, then the
  tier, by failure class.

## Risks

- **Coarse kinds.** `nix` mixes a one-line option with a new module. The suggestion needs two first-attempt accepts
  and no recent `light` capability failure. A wrong `light` start costs one failed light run (about 0.17 M tokens),
  then the ladder climbs as today.
- **Forgotten `record`.** A step without a line is missing from the report, but nothing breaks. The report prints how
  many tiered runs in the window have no line, so a gap shows.
- **Branch lookup.** A removed worktree or a detached HEAD gives no issue; the line keeps `issue: null`.
- **Codex and agy managers** follow the same skill text; whether they run `record` is not enforced. It is
  instruction-only, like the rest of the handoff ladder.
- No host is restarted. The change reaches hosts through the Home Manager skill files on the next deploy. p510 is
  deployed by the owner.

## Verification

- **O1.** `route-outcomes.test.py` (new, beside the script) builds a fixture run store in a temp directory:
  - a first-attempt accept;
  - **(r2)** a step with a first worker, a resumed worker, an explorer triage and a higher-tier worker;
  - a rejected step that ends after triage;
  - an admission refusal (no tier);
  - a missing run;
  - **(r2)** synthetic secret markers in model, effort, changed-file paths and the triage answer.

  Pass: one line per step with the three worker ids in order, the class read from the triage, no second line on a
  repeated or concurrent `record`, exit 1 and no line for the refusal and the missing run, and no marker anywhere in
  the log.
- **O2.** The same test runs `report` on the fixture log and checks the rows, shares, the exact median and zero
  uncovered runs for logged steps.
- **O3.** The same test runs `suggest`:
  - two light accepts lower `standard`, citing those two lines;
  - one gives `no history`;
  - a light capability failure 27 days old blocks it, and one 29 days old does not;
  - `heavy` never changes.

  A `grep` of the built managed rules for Claude, and of `.codex/AGENTS.md`, finds the `suggest` sentence.
- **O4.** `docs/tooling/token-budget.md` names `route-outcomes.py report`; the routing review on about 2026-12-31 uses
  it (post-merge).
