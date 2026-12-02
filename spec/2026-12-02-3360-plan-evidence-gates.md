---
status: draft
issue: 3360
intent: intent/2026-12-02-3360-plan-evidence-gates.md
---

# Spec: Evidence and triage gates for plan/ in CI

Revision 3. The approved revision 1 was reopened after Codex and agy reviews
(both NOT READY, cause: spec). Revision 2 added a post-merge section, closed
the draft, cutoff and missing-tier loopholes, required one step format,
tightened evidence, counted triage findings, checked the PR body, and ran the
checker's tests and GNU awk in CI. Revision 3 answers the Codex and agy
reviews of revision 2:

- the event file supplies the PR body, base and head, with CRLF normalised;
- each evidence item gets its own line, and triage outcomes follow `=>`;

- the plan scope is decided by the plan's name alone;
- the guard tests live in a workflow that a body edit cannot re-run;
- `reviewers:` says which review rounds must be recorded;
- one shared selection uses the event's base and head;
- drafts and plans with nothing implemented get structure checks only;
- the PR body holds exactly one current block per plan.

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
- **`## Evidence`** has one item per line, `- <n>: <item>`, and a step may
  have several lines. A step on the `heavy` tier also has
  `- <n> red: <item>`, showing how its check failed before the fix. Tier and
  evidence keys cover `## Steps` only, never `## Post-merge`.
- **`## Review triage`** records each review round, then each finding in it:

```markdown
## Review triage

- codex r1: 2 findings
- codex r1 F1 [blocker] scripts/x.py:12 missing guard => fixed (a1b2c3d)
- codex r1 F2 the path is unchecked => rejected: checked on line 11
- agy r1: 1 finding
- agy r1 F1 docs typo => deferred: #3361
- claude r1: 0 findings
- agy r2: not obtained (denied_actions, agent-mcp#23)
```

  A round line ends in `<m> finding` or `<m> findings`, or in
  `not obtained (<reason>)`. The last one is how the `second-opinion` skill
  already reports a failed review. A finding line names its round, and the
  outcome follows the last `=>`, so colons inside the finding text
  (`file:line`) never confuse the parser. A finding with no round line, or a
  missing or empty section, follows the rules below. Each reviewer named in the plan's
  `reviewers:` frontmatter needs at least one round line, so a whole round
  cannot go missing unnoticed. A plan with no `reviewers:` needs none.

The `artifact-workflow` skill says that the approval digest ignores
`## Deviations`. It will name all three record sections. This repo has no
`scripts/check_artifact_approvals.py`, so no code changes for that.

### What counts as evidence

Each line holds exactly one item, and it must have one of these forms:

- **Commit:** 7 to 40 hex characters where
  `git cat-file -t <sha>` prints `commit`. A tree or blob does not count.
- **File:** a path relative to the repository with no `..`, existing in the
  checkout.
- **Command with its result:** `` `<command>` → <result> `` with a non-empty
  result. The checker never runs the command: command text stays inert.
- **Red line:** must be a command with its result. The checker enforces only
  that form. Whether the result really shows a failure is the diff review's
  call.

The checker proves only that evidence points at something real. A result
typed by hand can still lie, and the diff review judges that.

### The checker: `scripts/check_plan_evidence.py`

Standard library only, run with `python3 -I`.

**One selection, shared by every check.** CI calls the checker once, as
`--event "$GITHUB_EVENT_PATH"`. Python reads the PR body and the base and head
SHAs from that JSON file. No body text passes through the shell or an
environment variable. A null body counts as empty. For local use,
`--base <sha> --head <sha> [--body-file <file>]` does the same. The checker
runs
`git diff --name-status -M <base>...<head>` once. The three-dot diff leaves out
work merged on main after the branch began.

- **Changed files** are every path in that diff: added, modified and deleted,
  and both sides of a rename. They decide whether the PR implements anything.
- **Changed plans** are the `plan/*.md` paths that exist at head: added,
  modified, or the new side of a rename.

**Which plans fall under the gate** is decided by the plan's name alone, so
the answer is the same on every PR and for every later edit. A plan is
covered when **its issue number is 3360 or higher, or its date is 2026-12-03
or later.**

- Issue numbers only grow, and 185 of the 186 current plans carry one in
  their name. Plans for older issues, including open PRs that add one (such as
  `plan/2026-11-30-3306-remove-pocket.md`), stay outside, so they stay green.
- The date clause covers new work picked up on an old issue.
- In a covered plan, the issue in the name must match `issue:` in the
  frontmatter. Otherwise it exits 2.
- What stays open: a new plan given both an old issue number and an old date
  would escape. That is a deliberate lie in a file name, and the diff review
  sees it.

**What a covered plan must pass:**

- **Structure, always:** the step format, `tiers:` and `status:` rules below.
- **Completion: evidence, red lines, triage and the PR block.** These apply
  only when the PR implements something, meaning it changes a file outside
  `intent/`, `spec/` and `plan/`. A PR that changes artifacts only, such as a
  plan opened for review, gets structure checks alone. Nothing is built yet,
  so there is nothing to prove.
- **A draft plan next to implementation fails:** "implementation with a draft
  plan".
- **Deleting a covered plan, or renaming it to a name outside the gate,
  fails.** Otherwise removing the plan would dodge its checks.

**One step format for checked plans:**

- **Steps** are top-level `<n>.` list items under `## Steps`, outside fenced
  code. They are numbered 1 to n with no gaps or repeats. Zero steps, `###`
  steps, `- **Step n:**` steps, or bad numbering exit 2 with "unsupported
  step format".
- **Tiers** come from the `tiers:` block in the frontmatter, read as
  `<n>: "<value>"`, `<n>: '<value>'` or `<n>: <value>`, with the quotes
  stripped. The first word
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
- a reviewer in `reviewers:` has no round line, including when
  `## Review triage` is missing or empty;
- a finding line names a round that has no round line;
- a finding has no outcome or is `open`;
- a `[blocker]` finding is deferred;
- a draft plan sits next to implementation;
- a covered plan is deleted or renamed out of the gate;
- a covered plan has no `tiers:`;
- the PR body is missing the block for a plan, holds a stale one, or holds
  more than one.

**Outcomes**, after the last `=>`, are `fixed (<evidence>)` with checkable evidence,
`rejected: <reason>` with a non-empty reason, or `deferred: #<issue>`. The
manager marks a finding `[blocker]` when the reviewer called it blocking or
severe. The count line catches a finding that was left out by accident. It
does not stop the manager from leaving one out on purpose, and the diff review
covers that.

**`--pr-body <plan>`** prints a block between
`<!-- plan-gate:start <slug> -->` and `<!-- plan-gate:end <slug> -->`. It holds
links to the intent, spec and plan, then each step with its evidence and red
line, then the triage. The PR keeps its own text around the block (`Closes #`,
who did which step).

**`--body-file`** checks the body once completion checks apply. Each covered,
changed plan needs exactly one block with its slug, and that block must equal
what `--pr-body` prints now, compared after turning CRLF into LF and trimming
trailing whitespace on each line. A web edit stores CRLF. A stale block, a
second block, or a block whose slug names no changed plan fails. Text outside
the markers is never read.

Exit codes: 0 means pass, 1 means a refusal, and 2 means a malformed plan or
bad arguments.

### CI: two new workflow files

`ci.yml` and its three host evaluations stay untouched. Two workflows keep
their triggers apart, so a body edit can never re-run (and skip) the guard
tests.

- **`.github/workflows/plan-gates.yml`** runs on `pull_request` to `main`,
  with types `opened`, `synchronize`, `reopened` and `edited`. It needs
  `contents: read` only, and never uses `pull_request_target`.
  1. Check out with `fetch-depth: 0`.
  2. Run `python3 -I scripts/test_check_plan_evidence.py`, the checker's own
     tests, on every run.
  3. Run `python3 -I scripts/check_plan_evidence.py --event "$GITHUB_EVENT_PATH"`.
- **`.github/workflows/guard-tests.yml`** runs on `pull_request` to `main`,
  with types `opened`, `synchronize` and `reopened`, and on `push` to `main`.
  1. Install Nix with the same `cachix/install-nix-action@v31.11.1` pin and
     `extra_nix_config` (flakes and the `access-tokens` line) as `ci.yml`.
  2. Run `nix shell nixpkgs#just nixpkgs#jq nixpkgs#gawk -c just test-guards`.

GNU awk makes CI match the hosts. A local run of the three awk-dependent tests
with mawk 1.3.4, Ubuntu's default awk, also passed (2026-12-02), so mawk is
not a known failure. All 12 `test-guards` scripts pass locally in 46 s. A
script that still fails on the runner moves to a `test-guards-local` recipe
only after its host dependency is named, and the plan's Deviations record it.

### Skill text

- **`artifact-workflow/SKILL.md`:** the plan template gains `## Post-merge`
  and the three record sections. A rule covers the step format, the evidence
  forms, red lines for heavy steps, the triage lines with their count, and the
  PR block. The digest note names the record sections. The skill is inlined
  into the Codex and agy `AGENTS.md` (`home/development/agent-rules.nix`),
  which must stay under its 32,768 B cap.
- **`second-opinion/SKILL.md`:** after each review, the manager writes the
  round's line (`<m> findings`, `0 findings` or `not obtained (<reason>)`) and
  one triage line per finding before the PR is ready. Review output stays
  advice.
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
- **Deciding the scope by added or modified (revision 2).** Existing PRs that
  add an old plan show it as added and would turn red, and a plan's scope
  would change between PRs.
- **A cutoff of "the day after merge".** The date cannot be known before
  merge. Issue 3360 and 2026-12-03 are fixed values.
- **A frontmatter opt-in flag.** It is a field to forget. The name already
  carries the issue and the date.
- **Adding the gates to `ci.yml`, or one workflow with a skipped job on
  `edited`.** The first re-runs the three host evaluations on every body
  edit. The second lets a body edit replace a failed guard run with a skipped
  one, which counts as a pass.
- **A red run on `standard` steps.** The intent scoped it to `heavy`.

## Risks

- **CI red is advice unless the check is required.** Branch protection
  settings were not checked. Making `plan-gates` a required check is the
  owner's choice after merge.
- **`test-guards` may differ on a GitHub runner** (another user, no NixOS
  paths). CI shows it. This affects CI only, no host.
- **The `edited` trigger runs on every body edit.** Only the fast
  `plan-gates` workflow runs then.
- **A new plan that fakes both an old issue number and an old date escapes
  the gate.** The diff review sees the mismatch.
- **The count line catches a finding lost by accident, not one left out on
  purpose.** Comparing against the reviewer's raw output stays out of scope.
- **The stricter skill text grows the inlined `AGENTS.md`** toward its cap.
  The build check in `agent-rules.nix` fails if it crosses.
- **A PR body from a fork is untrusted input.** Python reads it from the event
  file and only compares it. It never runs, and it never passes through a
  shell.
- **Skill text reaches agents on the next Home Manager switch** on p620 and
  razer. p510 is not deployed without the owner's OK, and keeping the old text
  there breaks nothing.

## Verification

- `python3 -I scripts/test_check_plan_evidence.py` covers:
  - each refusal, and a passing plan;
  - scope: issue 3360 or later (covered); an old issue with a date of
    2026-12-03 or later (covered); an old issue and an old date, added by a
    PR, like 3306 (not covered); a name that does not match `issue:`
    (exit 2);
  - a draft plan, alone (passes) and next to code (fails);
  - an approved plan in an artifact-only PR (structure checks only);
  - a covered plan deleted, or renamed to an old name, next to code (fails);
  - a missing `tiers:`, and tier values with and without quotes;
  - the `coders:` block repeating the step keys;
  - a tree SHA given as a commit, and a command with no result;
  - triage: one finding missing from a round, a whole round missing for a
    listed reviewer, `0 findings` and `not obtained` rounds, and a deferred
    blocker;
  - unsupported step formats, using excerpts from real plans (exit 2);
  - the body: the block missing, stale, duplicated, or carrying an unknown
    slug; a CRLF body (passes); a null body; and a multiline body with shell
    metacharacters, read from an event file as data;
  - evidence: several lines for one step, and a result containing commas and
    colons; triage: `1 finding`, `=>` inside text with colons, and a finding
    with no round line.
- Red run: each refusal test is shown failing against the checker with that
  rule removed, and the output is recorded in this task's own `## Evidence`.
- This task's PR: the `plan-gates` log shows this plan as covered, and
  `guard-tests` passes. The PR body holds a current block. Editing the body
  re-runs `plan-gates` only, and the `guard-tests` result stays.
- `just check-syntax` passes, markdownlint passes on the changed skill files,
  and p620's Home Manager build passes, which covers the `AGENTS.md` size cap.
- After the deploy to p620 (a post-merge step), the deployed
  `artifact-workflow` skill and the Codex and agy copies contain the new
  sections.
