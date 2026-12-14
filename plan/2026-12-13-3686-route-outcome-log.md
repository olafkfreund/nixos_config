---
status: draft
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
  - **`record LAST_RUN_ID --outcome accepted|rejected`:**
    - walks `escalated_from` back from the last run to the first attempt;
    - reads each attempt's `tier`, `request.backend`, `model`, `effort`, `state` and `result.usage.total_tokens` from
      `<store>/<id>/meta.json`;
    - takes the class from an `ask` run with `request.role == "explorer"` whose `escalated_from` is the first attempt:
      the first word of its `final.md`, if it is `capability`, `plan-gap`, `environment` or `flaky`, else null;
    - reads the issue from `git -C <first cwd> branch --show-current` matching `^[a-z]+/(\d+)-`, else null;
    - sets the kind from all attempts' `result.changed_files` by extension: `.nix` gives `nix`; `.sh` and `.bash`
      give `shell`; `.py` gives `python`; `.js`, `.mjs` and `.ts` give `js`; `.md` gives `docs`; others give
      `other`. The kind is the one holding more than half the files, else `mixed`;
    - appends one JSON line to the log; it never logs a first run id twice;
    - on a missing or unreadable run, exits 1 with the reason and writes nothing.
  - **`report [--days N]`:** one row per kind and starting tier: steps, first-attempt accepted share, accepted
    share, median tokens per accepted step. It also counts tiered implement runs in the window that no logged chain
    covers.
  - **`suggest KIND TIER`:**
    - prints `light` and the log lines behind it only when TIER is `standard`, at least two `light` steps of KIND were
      accepted on the first attempt, and no `light` step of KIND had a `capability` class in the last 28 days;
    - otherwise prints TIER, plus `no history` when there are fewer than two `light` steps of KIND;
    - never lowers `heavy` and never raises.
- **Fields.** The log line has exactly: `date`, `issue`, `kind`, `start_tier`, `attempts` (each `run`, `tier`,
  `backend`, `model`, `effort`, `state`, `tokens`), `class`, `outcome`, `first_attempt_accepted`. No prompt, file
  contents or paths.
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
   - a three-attempt chain (light failed, explorer triage `capability ...`, standard succeeded) gives one line, three
     attempts, `class: capability`, `start_tier: light`, `first_attempt_accepted: false`;
   - a rejected step gives `outcome: rejected`;
   - a second `record` of the same chain adds no line;
   - a missing run exits 1 and adds no line;
   - every line's keys equal the documented set;
   - `report` rows and shares match the fixture, and it counts one uncovered tiered run;
   - `suggest nix standard` gives `light` with two light accepts, `standard` with one, `standard` after a recent
     light capability failure, and `heavy` for `suggest nix heavy`.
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

None yet.

## Evidence

## Review triage
