---
status: approved
issue: 3686
spec: spec/2026-12-13-3686-route-outcome-log.md
tiers:
  1: "standard — new local script with parsing and a test; no secrets, no deploy"
  2: "light — two lines in the Justfile and a skill-tree check, existing CI job"
  3: "light — documentation edits in two rule files and one doc, checked by grep on the built rules"
reviewers:
  - codex # plan review: step 1 is standard
  - codex (diff) # diff review, agent-team mode
files:
  - home/development/claude-code-skills/handoff/route-outcomes.py
  - home/development/claude-code-skills/handoff/route-outcomes.test.py
  - home/development/claude-code-skills/handoff/SKILL.md
  - modules/programs/claude-code-managed-claude.md
  - docs/tooling/token-budget.md
  - Justfile
  - plan/2026-12-13-3686-route-outcome-log.md
dependencies: []
---

# Plan: log tiered step outcomes and use them to pick tiers

The approved spec's decisions:

- **Script.** `home/development/claude-code-skills/handoff/route-outcomes.py` ships in the handoff skill directory,
  so every agent and host with the skill has it. It is standard-library Python 3, run as
  `python3 -I <skill dir>/route-outcomes.py`. It has three commands:
  - **`record RUN_ID --outcome accepted|rejected`:**
    - finds the first attempt (the run, or the run its `escalated_from` names); the attempts are it and every
      `implement` run whose `escalated_from` is it, in `created_at` order. A first run without `tier` exits 1;
    - reads each attempt's `tier`, `request.backend`, `model`, `effort`, `state` and `result.usage.total_tokens` from
      `<store>/<id>/meta.json`;
    - takes the class from an `ask` run with `request.role == "explorer"` whose `escalated_from` is the first attempt:
      the first word of its `final.md`, if it is `capability`, `plan-gap`, `environment` or `flaky`, else null
      (also when `final.md` is missing);
    - reads the issue from `git -C <first cwd> branch --show-current` matching `^[a-z]+/(\d+)-`, else null;
    - sets the kind from the `path` of all attempts' `result.changed_files` (objects) by extension:
      `.nix` gives `nix`; `.sh` and `.bash`
      give `shell`; `.py` gives `python`; `.js`, `.mjs` and `.ts` give `js`; `.md` gives `docs`; others give
      `other`. The kind is the one holding more than half the files, else `mixed`;
    - validates every value: run ids are UUIDs; backend, tier, state, kind, class and outcome come from closed
      lists; model and effort match `[A-Za-z0-9._:-]{1,64}` or become `unknown`; tokens are non-negative integers,
      and a missing `total_tokens` counts 0 and sets `tokens_complete: false`;
    - appends one JSON line to the log under an exclusive `fcntl.flock` that covers the duplicate lookup; it never
      logs a first run id twice;
    - on a missing or unreadable run, exits 1 with the reason and writes nothing.
  - **`report [--days N]`:** one row per kind and starting tier: steps, first-attempt accepted share, accepted
    share, median tokens per accepted step (the sum over attempts, only steps with `tokens_complete`). It also
    counts tiered implement runs in the window that no logged step covers.
  - **`suggest KIND TIER`:**
    - prints `light` and the log lines behind it only when TIER is `standard`, at least two `light` steps of KIND were
      accepted on the first attempt, and no `light` step of KIND had a `capability` class in the last 28 days;
    - otherwise prints TIER, plus `no history` when there are fewer than two `light` steps of KIND;
    - never lowers `heavy` and never raises.
- **Fields.** The log line has exactly: `date`, `issue`, `kind`, `start_tier`, `attempts` (each `run`, `tier`,
  `backend`, `model`, `effort`, `state`, `tokens`), `class`, `outcome`, `first_attempt_accepted`, `tokens_complete`.
  No prompt, answer text, file contents or paths.
- **Locations.** The log is `${ROUTE_OUTCOMES_LOG:-~/.local/state/route-outcomes/outcomes.jsonl}`. The run store is
  `${AGENT_MCP_RUNS:-~/.local/state/agent-mcp/runs}`; the variables exist for the test fixture.
- **Rules.**
  - handoff `SKILL.md`: the triage ask sets `escalated_from` to the first run and asks for the class as the first
    word. After the acceptance check of every tiered step, run `record` on its last run.
  - The managed tier rubric: before writing a `standard` tier, run `suggest`; if it prints `light`, use `light` and
    cite its line.
  - `token-budget.md`: the routing review uses `report --days 28`.
- **Not logged.** Reviews and asks. Floors are unchanged.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Each finished tiered step adds one log line with the listed fields | `route-outcomes.test.py` record cases | pre-merge |
| O2 One command prints steps, first-attempt share and tokens per kind and tier | `route-outcomes.test.py` report case | pre-merge |
| O3 A kind with two first-attempt light passes starts light; floors hold | test suggest cases; grep of built rules | pre-merge |
| O4 The routing review reads its numbers from the log | `token-budget.md` names report; review around 2026-12-31 | post-merge |

## Steps

1. `home/development/claude-code-skills/handoff/route-outcomes.py` and `route-outcomes.test.py` (both new): the
   script as above, and a test that builds a fixture run store and log in a temp directory, with
   `AGENT_MCP_RUNS` and `ROUTE_OUTCOMES_LOG` set. The fixture's cwd is a scratch git repo on branch `feat/42-x`.
   → verify by `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py`:
   - a first-attempt accept gives one line with `first_attempt_accepted: true`, `issue: 42`, `kind: nix`;
   - a step with first worker (light, failed), resumed worker (light, failed), explorer triage
     (`capability ...`) and higher-tier worker (standard, succeeded), all naming the first: `record` on the last
     worker gives one line with the three worker ids in `created_at` order, `class: capability`,
     `start_tier: light`, `first_attempt_accepted: false`;
   - a rejected step that ends after triage: `record` on the explorer run gives `outcome: rejected`;
   - an explorer with no `final.md` gives `class: null`;
   - an admission refusal (no `tier`, no `result`) exits 1 and adds no line;
   - a second `record`, and two concurrent `record` processes, of the same step leave one complete line;
   - a missing run exits 1 and adds no line;
   - with markers `SECRET-M`, `SECRET-E`, `SECRET-P` and `SECRET-A` in model, effort, a changed-file path and the
     triage answer, no marker appears in the log, model and effort read `unknown`, and only the class word survives;
   - an attempt without `total_tokens` gives `tokens_complete: false`;
   - every line's keys equal the documented set;
   - `report`: rows and shares match, the median of complete accepted steps is exact (a multi-attempt accepted step,
     a rejected step and an incomplete one in the fixture), and uncovered runs are 0 for logged steps and 1 for an
     unlogged tiered run;
   - `suggest nix standard` gives `light` citing the two accepted first runs, `standard` with `no history` with one
     accept, `standard` with a light capability failure 27 days old, `light` when it is 29 days old, and
     `suggest nix heavy` gives `heavy`.
   Write the test first and run it red.
   Deps: none
   Traps: run with `-I`; do not read prompt files from the run store; no third-party modules.
   Skills: python-development:python-testing-patterns
2. `Justfile:169` (`test-guards`, which CI runs): add
   `@python3 -I ./home/development/claude-code-skills/handoff/route-outcomes.test.py`.
   → verify by `just test-guards` passing, and the built p620 home generation listing
   `.claude/skills/handoff/route-outcomes.py` and `.agents/skills/handoff/route-outcomes.py`.
   Deps: 1
   Traps: the skill directory is installed whole (`handoff = { src = ./handoff; ... }`), so no Nix change is needed.
   Skills: none
3. Rules and docs:
   - `home/development/claude-code-skills/handoff/SKILL.md`, "Verify and retry a tiered step":
     - in rung 2, the triage ask sets `escalated_from` to the first run's ID, and the class is the first word of
       its answer;
     - a closing paragraph: after the acceptance check of every tiered step, run
       `python3 -I <this skill's directory>/route-outcomes.py record <last run id> --outcome accepted|rejected`.
   - `modules/programs/claude-code-managed-claude.md`, after the rubric (line 67): "Before writing a `standard` tier,
     run `python3 -I <handoff skill dir>/route-outcomes.py suggest <kind> standard`; when it prints `light`, use
     `light` and cite its line in the reason."
   - `docs/tooling/token-budget.md:35-40`: the Routing paragraph names `route-outcomes.py report --days 28` for
     acceptance and escalation, and drops the sentence that they are not recorded.
   → verify by `grep -c 'route-outcomes.py suggest'` on the built managed Claude rules and `.codex/AGENTS.md` (1 each),
   and markdownlint on the three files.
   Deps: 1
   Traps: a line starting with `#` becomes a heading; managed-claude.md feeds Codex and agy rules through
   agent-rules.nix.
   Skills: none

## Post-merge

1. Deploy p620 and razer (p510 by the owner). Check that `~/.claude/skills/handoff/route-outcomes.py report` runs.
2. At the routing review (about 2026-12-31), run `report --days 28` and tick O4.

## Tests

- `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py` → all cases pass.
- `just test-guards` → passes.
- `just test-host p620` → builds.

## Rollback

Revert the PR. The log file stays in `~/.local/state/route-outcomes/` and is read by nothing else.

## Deviations

- Step 1, `record`: the live run store has chains as well as stars (run `c7a59366` names `c434aa90`, which names
  `01e30bd2`). `record` follows `escalated_from` to the root and takes every `implement` run below it, which equals
  the spec's rule for a star and also covers a chain; test case `chained_step`.
- Step 1, `date`: the spec names the field but not its value; it is the UTC day of the first attempt's `created_at`.
- Step 1, `kind` (after Codex PR review r1): a step with no changed files gets `unknown`, and a recent light
  `capability` failure of kind `unknown` blocks `suggest` from lowering any kind.
- Step 1, after diff review r1: `report` adds an `escalated` column (steps with an attempt above the starting tier),
  so the routing review can read escalations; `record` exits 1 when a named earlier run is missing; `suggest` cites
  at most the two accepted lines or the one capability line that decide it; an unreadable log exits 1.

## Evidence

- 1 red: `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py` → 0/14 passed (script missing)
- 1: `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py` → 18/18 passed
- 1: `ruff check route-outcomes.py route-outcomes.test.py` → All checks passed
- 2: `just test-guards` → rc 0 after merging main; route-outcomes 14/14 (18/18 after reviews)
- 2: `ls $HF/.claude/skills/handoff/route-outcomes.py` → present in p620 home-files
- 2: `ls $HF/.agents/skills/handoff/route-outcomes.py` → present in p620 home-files
- 3: `grep -c 'route-outcomes.py suggest' <managed CLAUDE.md>` → 1
- 3: `grep -c 'route-outcomes.py suggest' $HF/.codex/AGENTS.md` → 1
- 3: `markdownlint-cli2 <the three edited files>` → 0 errors
- O1: `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py` → record cases pass
- O2: `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py` → report case passes
- O3: `python3 -I home/development/claude-code-skills/handoff/route-outcomes.test.py` → suggest cases pass

## Review triage

- codex r1: 6 findings
- codex r1 F1 [blocker] retries name the first run, so a backward walk skipped the resume => fixed (spec/2026-12-13-3686-route-outcome-log.md)
- codex r1 F2 [blocker] key checks let free text into model and effort => fixed (spec/2026-12-13-3686-route-outcome-log.md)
- codex r1 F3 the report median had no rule for missing usage or exact test => fixed (spec/2026-12-13-3686-route-outcome-log.md)
- codex r1 F4 admission refusals have no tier or result => fixed (spec/2026-12-13-3686-route-outcome-log.md)
- codex r1 F5 sequential dedup did not cover concurrent writers => fixed (plan/2026-12-13-3686-route-outcome-log.md)
- codex r1 F6 suggest citations and the 28-day edge were untested => fixed (plan/2026-12-13-3686-route-outcome-log.md)
- codex-diff r1: 7 findings
- codex-diff r1 F1 [blocker] model and effort pattern admits token-shaped secrets => rejected: agent-mcp config sets both
- codex-diff r1 F2 [blocker] a retry with a missing ancestor became its own first run => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
- codex-diff r1 F3 report median rounded away .5 => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
- codex-diff r1 F4 uncovered runs used a millisecond cutoff, steps a UTC day => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
- codex-diff r1 F5 an unreadable log read as empty history => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
- codex-diff r1 F6 report had no escalation count => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
- codex-diff r1 F7 suggest printed every matching line => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
- codex-pr r1: 1 finding
- codex-pr r1 F1 a failed step with no edits logged as mixed hid its capability failure => fixed (home/development/claude-code-skills/handoff/route-outcomes.py)
