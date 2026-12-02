---
status: approved
issue: 3360
intent: intent/2026-12-02-3360-plan-evidence-gates.md
---

# Spec: Evidence and triage gates for plan/ in CI

## Design

One offline Python script with a test, one CI job, and text in three skills.
No MCP server, no service, no new dependency.

### Where the new records live

An approved plan must not change, except in `## Deviations`. Evidence and
triage are written during implementation, so they go in two new sections at the
end of the plan, after `## Deviations`. They are records, like Deviations, so
they are not edits to the approved plan.

```markdown
## Evidence

- 1: 4e69c5b01, `just test-guards` passed
- 2: `python3 -I scripts/test_check_plan_evidence.py` passed
- 2 red: before the fix, the same command failed with "step 3 has no evidence"

## Review triage

- codex F1 [blocker] scripts/x.py:12 missing guard: fixed (a1b2c3d)
- codex F2 rejected: the path is checked one line earlier
- agy F1 deferred: #3361
```

- `## Evidence`: one line per step, `- <n>: <evidence>`. A step on the `heavy`
  tier also has `- <n> red: <how its check failed before the fix>`.
- Evidence counts only when it names something a reader can check: a commit
  that exists in the repo (`git cat-file -e`), a file that exists, or a command
  in backticks.
- `## Review triage`: one line per finding from a `second-opinion` review,
  ending in one of `fixed (<evidence>)`, `rejected: <reason>`,
  `deferred: #<issue>` or `open`. The manager marks a finding `[blocker]` when
  the reviewer called it blocking or severe. The reviewer contract has no fixed
  severity words, so the manager decides.

The `artifact-workflow` skill says that the approval digest ignores
`## Deviations`. It will name the two new sections as well. This repo has no
`scripts/check_artifact_approvals.py`, so no code changes for that.

### The checker: `scripts/check_plan_evidence.py`

Standard library only, run with `python3 -I`. It checks each plan named on the
command line. With `--changed <base>`, it checks the `plan/*.md` files the
branch changed against `<base>`.

- **Scope.** It checks only a plan whose file name starts with a date on or
  after `CUTOFF`, a constant set to the merge date. Older plans are skipped and
  named in the output, so open PRs built on them stay green.
- **Steps.** It reads numbered items under `## Steps` and `tiers:` from the
  frontmatter. A tier value starting with `heavy` marks a heavy step.
- **Refusals.** It fails, with one line per problem, when:
  - a step has no evidence line;
  - evidence names nothing checkable;
  - a heavy step has no `red` line;
  - a triage line is `open`, or has no outcome;
  - a `[blocker]` finding is deferred.
- **Draft plans.** A plan with `status: draft` is skipped. Implementation
  starts only after approval, so a draft has nothing to prove yet.
- **`--pr-body <plan>`.** Prints the PR description: links to the intent, spec
  and plan, then each step with its evidence and red run, then the triage. The
  manager pastes it into `gh pr create --body-file`.

Exit codes: 0 means pass, 1 means a problem was found, and 2 means a malformed
plan or bad arguments.

### CI: `.github/workflows/ci.yml`

A new `plan-gates` job, run on `pull_request` only:

1. Run `actions/checkout@v5` with `fetch-depth: 0`, so commits in evidence
   resolve.
2. Run `python3 -I scripts/check_plan_evidence.py --changed origin/main`.
3. Install Nix with the same `cachix/install-nix-action` pin as
   `check-configurations`, then run
   `nix shell nixpkgs#just nixpkgs#jq -c just test-guards`.

All 12 `test-guards` scripts pass locally in 46 s (checked 2026-12-02). They
call `just`, `jq`, `python3` and `nix-instantiate`. Their references to `ssh`,
`/run/current-system` and `/etc/nixos` are test inputs that they feed to the
guards, not real calls. A script that still fails on the runner is moved to a
`test-guards-local` recipe and named in the plan's Deviations. It is not
silenced.

### Skill text

- `artifact-workflow/SKILL.md`: the plan template gains empty `## Evidence` and
  `## Review triage` sections after `## Deviations`. A rule names the line
  formats, the `red` line for heavy steps, and the PR body command. The digest
  note names the two new sections.
- `second-opinion/SKILL.md`: after a review, the manager writes each finding
  into the plan's `## Review triage` before the PR is ready, and marks
  blockers. Review output stays advice.
- `handoff/SKILL.md`, `## After`: the manager writes the step's evidence line
  from the checks the manager ran, not from the worker's report. A heavy
  step's prompt asks the worker for the red run, and the manager reruns it.

## Alternatives rejected

- **An MCP server, or a new agent-mcp tool.** An agent can skip calling a
  tool. CI binds every agent at the PR. An agent-mcp tool that wraps this
  script can come later if an agent needs the check mid-run.
- **Installing or vendoring the 100x skill suite.** Its 8-stage pipeline
  competes with intent, spec and plan, and it is built for one person making
  prototypes.
- **A hash-stamped ledger of properties (100x `verify/ledger.tsv`).** Running
  `just test-guards` in CI reaches the same goal, a guard test that cannot be
  forgotten, with no new format.
- **Evidence inline under each step.** It edits the approved part of the plan,
  which needs re-approval.
- **A frontmatter flag to opt plans in.** It is a new field to forget. The
  date in the file name is already there.
- **A red run on `standard` steps too.** It adds work to routine changes. The
  intent scoped it to `heavy`.
- **A separate triage file.** It is a fourth artifact per task. The plan
  already collects what happened.

## Risks

- **Plans approved before the merge but dated after `CUTOFF` turn red.**
  Plans approved and dated the same day are the edge. Mitigation: set
  `CUTOFF` to the day after merge.
- **`test-guards` behaves differently on a GitHub runner** (no NixOS paths,
  another user). CI shows it, and the fallback is the local recipe above.
  This affects CI only, no host.
- **Evidence a person typed by hand can still lie.** The check proves only
  that the evidence points at something real. The diff review remains the
  judge. This matches 100x, which also only warns on a hand-typed FAIL line.
- **Skill text reaches every agent on the next Home Manager switch.**
  p620 and razer get it on deploy. p510 is not deployed without the owner's
  OK, and nothing breaks if it keeps the old text.

## Verification

- `python3 -I scripts/test_check_plan_evidence.py` covers each refusal, a pass,
  a skipped old plan, a skipped draft, a deferred blocker, a missing commit, a
  malformed plan (exit 2), and `--pr-body` output.
- Red run: each refusal test is shown failing against a checker with that rule
  removed, and the output is recorded in this task's own `## Evidence`. This
  plan checks itself.
- `just test-guards` passes locally. The new CI job passes on this task's PR,
  and its log shows both steps.
- `just check-syntax` passes, and markdownlint passes on the changed skill
  files.
- After a deploy to p620, `~/.claude/skills/artifact-workflow/SKILL.md` and
  the Codex and agy copies contain the new sections.
