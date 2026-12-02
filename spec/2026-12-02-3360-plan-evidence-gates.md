---
status: draft
issue: 3360
intent: intent/2026-12-02-3360-plan-evidence-gates.md
---

# Spec: Evidence and triage gates for plan/ in CI

Revision 2. The approved revision 1 was reopened after Codex and agy reviews
(both NOT READY, cause: spec). Changes: post-merge steps get their own section;
the draft, cutoff and missing-tier loopholes are closed; one step format is
required; evidence rules are tighter; triage counts its findings; the PR body
is checked; CI runs the checker's tests and uses GNU awk.

## Design

One offline Python script with a test, one new workflow file, and text in three
skills. No MCP server, no service, no new dependency.

### The plan's shape

An approved plan must not change, except in its record sections. The template
gains one approved section and two record sections:

```markdown
## Steps            (approved: work that can be proven before merge)
## Post-merge       (approved: deploy, switch, close; not checked by CI)
## Tests
## Rollback
## Deviations       (record)
## Evidence         (record)
## Review triage    (record)
```

- **`## Post-merge`** holds the steps that cannot run on a branch: deploys,
  which `_require-main` refuses from a branch (`Justfile:10`), switches, and
  issue closing. The checker ignores this section. The manager reports their
  outcome in the PR after merge.
- **`## Evidence`** has one line per step, `- <n>: <evidence>`. A step on the
  `heavy` tier also has `- <n> red: <evidence>`, showing how its check failed
  before the fix.
- **`## Review triage`** records each review round, then each finding in it:

```markdown
## Review triage

- codex r1: 2 findings
- codex r1 F1 [blocker] scripts/x.py:12 missing guard: fixed (a1b2c3d)
- codex r1 F2 the path is unchecked: rejected: checked on line 11
- agy r1: 1 findings
- agy r1 F1 docs typo: deferred: #3361
```

The `artifact-workflow` skill says that the approval digest ignores
`## Deviations`. It will name all three record sections. This repo has no
`scripts/check_artifact_approvals.py`, so no code changes for that.

### What counts as evidence

A line counts only when every item in it can be checked. Each line needs at
least one item.

- **Commit:** 7 to 40 hex characters where
  `git cat-file -t <sha>` prints `commit`. A tree or blob does not count.
- **File:** a path relative to the repository with no `..`, existing in the
  checkout.
- **Command with its result:** `` `<command>` → <result> `` with a non-empty
  result. The checker never runs the command: command text stays inert.
- **Red line:** must be a command with its result, and the result describes
  the failure.

The checker proves only that evidence points at something real. A result
typed by hand can still lie, and the diff review judges that.

### The checker: `scripts/check_plan_evidence.py`

Standard library only, run with `python3 -I`.

**Which plans it checks.** With `--changed <base>`, the plans come from
`git diff --name-only --diff-filter=AM <base>...HEAD -- 'plan/*.md'`. The
three-dot diff leaves out plans merged on main after the branch began, and the
filter leaves out deleted plans. Plans can also be named as arguments.

- A plan **added** by the branch is always checked, whatever date its name
  carries. Dating a new plan in the past does not dodge the check.
- A plan **modified** by the branch is checked when the date in its name is on
  or after `CUTOFF`. `CUTOFF` is one constant: the day after this change
  merges. Older plans keep their own formats, and open PRs built on them stay
  green. This task's plan is added by its own PR, so it is checked.

**Draft plans.** A checked plan with `status: draft` passes only when every
file the branch changes is under `intent/`, `spec/` or `plan/`. A draft plan
next to implementation fails: "implementation with a draft plan".

**One step format for checked plans:**

- **Steps** are top-level `<n>.` list items under `## Steps`, outside fenced
  code. They are numbered 1 to n with no gaps or repeats. Zero steps, `###`
  steps, `- **Step n:**` steps, or bad numbering exit 2 with "unsupported
  step format".
- **Tiers** come from the `tiers:` block in the frontmatter, read as
  `<n>: "<value>"` or `<n>: <value>`, with the quotes stripped. The first word
  must be `light`, `standard` or `heavy`. Every step needs a tier, and every
  tier key needs a step. A missing `tiers:` exits 1 and a mismatch exits 2.
  The `coders:` block repeats the same keys, so it is read separately and
  never mistaken for `tiers:`.
- **`status:`** must be `draft` or `approved`. Anything else exits 2.

**Refusals (exit 1),** one line each:

- a step has no evidence line;
- an evidence item cannot be checked;
- a heavy step has no red line;
- the triage findings of a review round do not match its stated count, or
  their IDs repeat or skip;
- a finding has no outcome or is `open`;
- a `[blocker]` finding is deferred;
- a draft plan sits next to implementation;
- a checked plan has no `tiers:`.

**Outcomes** are `fixed (<evidence>)` with checkable evidence,
`rejected: <reason>` with a non-empty reason, or `deferred: #<issue>`. The
manager marks a finding `[blocker]` when the reviewer called it blocking or
severe. The count line catches a finding that was left out by accident. It
does not stop the manager from leaving one out on purpose, and the diff review
covers that.

**`--pr-body <plan>`** prints a block between `<!-- plan-gate:start -->` and
`<!-- plan-gate:end -->`. It holds links to the intent, spec and plan, then
each step with its evidence and red line, then the triage. The PR keeps its
own text around the block (`Closes #`, who did which step).

**`--check-body <file> <plan>...`** fails when the PR body does not contain
the current block for each checked plan.

Exit codes: 0 means pass, 1 means a refusal, and 2 means a malformed plan or
bad arguments.

### CI: `.github/workflows/plan-gates.yml`

The gates get a new workflow file, so `ci.yml` and its three host evaluations
are untouched. It runs on `pull_request` with types `opened`, `synchronize`,
`reopened` and `edited`, so an edit to the PR body re-checks the block.

- **`plan-evidence` job:**
  1. Check out with `fetch-depth: 0`.
  2. Run `python3 -I scripts/test_check_plan_evidence.py`, the checker's own
     tests, on every PR.
  3. Run `python3 -I scripts/check_plan_evidence.py --changed origin/main`.
  4. Write the PR body to a file from `env: BODY: ${{ github.event.pull_request.body }}`,
     never interpolated into the script, then run `--check-body` on it.
- **`guard-tests` job,** skipped when the action is `edited`:
  1. Install Nix with the same `cachix/install-nix-action@v31.11.1` pin as
     `ci.yml`.
  2. Run `nix shell nixpkgs#just nixpkgs#jq nixpkgs#gawk -c just test-guards`.
     GNU awk is needed because `claude-guard-prepare.sh` uses `RS = "^$"` and
     the tests remove the Nix awk path (`scripts/test-p510-deploy-guard.py:31`).
     Ubuntu's default awk is mawk.

All 12 `test-guards` scripts pass locally in 46 s. A script that still fails
on the runner moves to a `test-guards-local` recipe only after its host
dependency is named, and the plan's Deviations record it.

### Skill text

- **`artifact-workflow/SKILL.md`:** the plan template gains `## Post-merge`
  and the three record sections. A rule covers the step format, the evidence
  forms, red lines for heavy steps, the triage lines with their count, and the
  PR block. The digest note names the record sections. The skill is inlined
  into the Codex and agy `AGENTS.md` (`home/development/agent-rules.nix`),
  which must stay under its 32,768 B cap.
- **`second-opinion/SKILL.md`:** after each review, the manager writes the
  round's count line and one triage line per finding before the PR is ready.
  Review output stays advice.
- **`handoff/SKILL.md`, `## After`:** the manager writes the step's evidence
  line from checks the manager ran, not from the worker's report. A heavy
  step's prompt asks the worker for the red run, and the manager reruns it.

## Alternatives rejected

- **An MCP server, or a new agent-mcp tool.** An agent can skip calling a
  tool, while CI binds every agent at the PR. An agent-mcp tool that wraps
  this script can come later.
- **Installing or vendoring the 100x skill suite.** Its pipeline competes with
  intent, spec and plan.
- **A hash-stamped property ledger (100x `verify/ledger.tsv`).** Running
  `test-guards` in CI reaches the same goal with no new format.
- **Evidence inline under each step.** It edits the approved part of the plan.
- **A `post-merge` marker in `## Evidence`.** The step would still sit in
  `## Steps` and look unproven. A separate section keeps `## Steps` fully
  provable before merge.
- **Saving raw review output and comparing finding IDs** (Codex's stronger
  option). It adds a file per review. The count line catches accidental loss,
  and deliberate loss is the diff reviewer's to catch.
- **An allow-list for this one plan.** "Added plans are always checked" covers
  it with no special case.
- **Adding the gates to `ci.yml`.** Re-running on PR body edits would also
  re-run the three host evaluations.
- **A red run on `standard` steps.** The intent scoped it to `heavy`.

## Risks

- **CI red is advice unless the check is required.** Branch protection
  settings were not checked. Making `plan-gates` a required check is the
  owner's choice after merge.
- **`test-guards` may differ on a GitHub runner** (another user, no NixOS
  paths). CI shows it. This affects CI only, no host.
- **The `edited` trigger runs on every body edit.** Only the fast
  `plan-evidence` job runs then.
- **The stricter skill text grows the inlined `AGENTS.md`** toward its cap.
  The build check in `agent-rules.nix` fails if it crosses.
- **A PR body from a fork is untrusted input.** It reaches the script only as
  file data through `env:`, and is only compared, never run.
- **Skill text reaches agents on the next Home Manager switch** on p620 and
  razer. p510 is not deployed without the owner's OK, and keeping the old text
  there breaks nothing.

## Verification

- `python3 -I scripts/test_check_plan_evidence.py` covers:
  - each refusal, and a passing plan;
  - an added plan with an old date (checked);
  - a modified plan from before the cutoff (skipped);
  - a draft plan, alone (passes) and next to code (fails);
  - a missing `tiers:`, and tier values with and without quotes;
  - the `coders:` block repeating the step keys;
  - a tree SHA given as a commit, and a command with no result;
  - a triage round with one finding missing, and a deferred blocker;
  - unsupported step formats, using excerpts from real plans (exit 2);
  - `--pr-body` output, and `--check-body` with the block stale or missing.
- Red run: each refusal test is shown failing against the checker with that
  rule removed, and the output is recorded in this task's own `## Evidence`.
- This task's PR: the `plan-evidence` job log shows this plan as checked, not
  skipped. `guard-tests` passes. The PR body holds a current block.
- `just check-syntax` passes, markdownlint passes on the changed skill files,
  and p620's Home Manager build passes, which covers the `AGENTS.md` size cap.
- After the deploy to p620 (a post-merge step), the deployed
  `artifact-workflow` skill and the Codex and agy copies contain the new
  sections.
