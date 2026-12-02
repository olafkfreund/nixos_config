---
status: draft
issue: 3360
spec: spec/2026-12-02-3360-plan-evidence-gates.md
coders:
  1: "codex — small tricky parsing and git logic, the default route for it"
  2: "claude — two short workflow files, routine"
  3: "claude — skill text, routine"
tiers:
  1: "heavy — a CI gate that reads untrusted PR bodies from forks; the gate itself is the critical invariant"
  2: "standard — two new workflow files, with no existing check except their first run"
  3: "standard — three skill files, more than the light limit of two"
  4: "standard — manager verification: builds and runs every check, edits no file"
reviewers:
  - "codex (plan) — default plan reviewer"
  - "agy (plan) — second plan read, at the owner's request for two views"
  - "agy (diff) — a provider that implements no step; through agy-review until agent-mcp#23 is fixed"
files:
  - plan/2026-12-02-3360-plan-evidence-gates.md
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - .github/workflows/plan-gates.yml
  - .github/workflows/guard-tests.yml
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - home/development/claude-code-skills/handoff/SKILL.md
dependencies:
  - .github/workflows/plan-gates.yml   # new uses: actions/checkout@v5
  - .github/workflows/guard-tests.yml  # new uses: actions/checkout@v5, cachix/install-nix-action@v31.11.1
---

# Plan: Evidence and triage gates for plan/ in CI

Implements approved spec revision 3. The decisions it carries over:

- **Covered plans.** A plan is covered when the issue number in its file name
  is 3360 or higher. `issue:` in its frontmatter must end in that number.
  Plans for older issues are never checked, so open PRs (such as 3306) stay
  green.
- **Two kinds of check.** Structure checks always apply to a covered plan.
  Completion checks (evidence, red lines, triage, the PR block) apply only
  when the PR changes a file outside `intent/`, `spec/` and `plan/`.
- **Plan shape.** `## Post-merge` holds the approved steps that cannot run on
  a branch (deploys). The record sections `## Evidence` and `## Review triage`
  follow `## Deviations`. The approval digest ignores all three record
  sections.
- **Evidence:** one item per line, `- <n>: <item>`, where the item is one
  of:
  - a commit (`git cat-file -t` = commit);
  - a file that exists in the head commit;
  - `` `cmd` → result ``, with a non-empty result.
  Heavy steps also need `- <n> red: `` `cmd` → result ``. The checker never
  runs commands.
- **Triage:**
  - A round line looks like `- <key> r<k>: <m> finding(s)` or
    `- <key> r<k>: not obtained (<reason>)`.
  - A finding line looks like `- <key> r<k> F<i> [blocker]? <text> => <outcome>`.
    The outcome is `fixed (<evidence>)`, `rejected: <reason>` or
    `deferred: #<n>`. A deferred blocker fails.
  - A key is the provider, plus `-<gate>` when the `reviewers:` entry names
    `(<gate>)`. A key listed N times needs N distinct rounds.
- **Selection:** read the PR event (`--event`), and run
  `git diff --name-status -M base...head` once.
  - Plans are read with `git show head:path`.
  - The branch's plan (from `<type>/<issue>-…`) is checked even when this PR
    does not change it.
  - A covered plan deleted or renamed out next to implementation fails.
  - A malformed changed plan name exits 2.
  - A draft plan next to implementation fails.
- **Step format:** top-level `<n>.` items under `## Steps`, numbered
  1 to n, outside fenced code. Tiers come from `tiers:`, with quotes of
  either kind stripped, kept apart from `coders:`. Each step has exactly one
  tier.
- **PR body:**
  - `--pr-body <plan>` prints a block marked
    `<!-- plan-gate:start <slug> -->` and `<!-- plan-gate:end <slug> -->`.
  - The body needs exactly one current block per checked plan. A stale,
    duplicated or unknown-slug block fails.
  - The body is compared after CRLF becomes LF and trailing whitespace is
    trimmed.
- **CI:**
  - `plan-gates.yml` runs on opened, synchronize, reopened and edited, with
    `contents: read`. It runs the tests, then the checker on the event file.
  - `guard-tests.yml` runs on opened, synchronize, reopened and push to
    main. It checks out, installs Nix with `ci.yml`'s pin and
    `extra_nix_config`, then runs
    `nix shell nixpkgs#just nixpkgs#jq nixpkgs#gawk -c just test-guards`.
- **Exit codes:** 0 means pass, 1 means a refusal, 2 means malformed input.

This plan is covered by its own gate (issue 3360). Its PR must carry
`## Evidence` for steps 1 to 4, a red line for step 1, triage for every
review, and a current PR block.

## Steps

1. New `scripts/check_plan_evidence.py` and
   `scripts/test_check_plan_evidence.py` (unittest, standard library only).
   → verify by `python3 -I scripts/test_check_plan_evidence.py`.
   - **The checker:** `argparse` with `--event`, `--base`/`--head`,
     `--body-file`, `--pr-body`, and plan paths. Git runs through
     `subprocess.run([...], check=False)`, as a list and never through a
     shell. A `THRESHOLD = 3360` constant sets the scope.
   - **The tests:** each builds a throwaway git repo in a temp dir and
     covers every case in the spec's Verification list:
     - scope: 3306 not covered, an old issue with a new date not covered, a
       name that does not match `issue:`;
     - draft alone and next to code;
     - an artifact-only approved plan, the branch's plan left unchanged,
       delete or rename-out next to code and alone, a malformed name;
     - missing `tiers:`, quoted tiers, keys repeated in `coders:`;
     - a tree SHA as a commit, a command with no result, file evidence
       present in the checkout but absent at head;
     - triage: a missing finding, a missing round, `agy-plan`/`agy-diff`, two
       bare `codex` entries, `0 findings`, `not obtained`, `1 finding`, `=>`
       inside text with colons, a finding with no round line, a deferred
       blocker;
     - unsupported step formats, using excerpts from
       `plan/2026-11-16-2973-t3code-theme.md:85` (`###` steps) and
       `plan/2026-11-17-3047-deploy-guard-gaps.md:62` (`- **Step n:**`);
     - the body: missing, stale, duplicated, unknown slug, CRLF, null, and
       shell metacharacters read from an event file.
   - **Red runs (heavy):** for each refusal rule, the manager comments the
     rule out in a scratch copy, runs the tests and records the failing test
     name.
   - **Traps:**
     - Run Python with `-I`, as `scripts/check_edge_promotion.py` does.
     - No dependency outside the standard library.
     - Never use `shell=True`, and never evaluate text from a plan or body.

2. New `.github/workflows/plan-gates.yml` and
   `.github/workflows/guard-tests.yml`, as in the spec's CI section.
   → verify by `actionlint` through the pre-commit hook ("Lint GitHub
   Actions") on commit, and by both workflows passing on this task's PR.
   - Copy the `cachix/install-nix-action@v31.11.1` step and its
     `extra_nix_config` block from `.github/workflows/ci.yml:37-44`.
   - `plan-gates`: `permissions: contents: read`, `actions/checkout@v5` with
     `fetch-depth: 0`, then two `run:` lines. Neither line interpolates
     `${{ }}` into a shell; the checker reads `$GITHUB_EVENT_PATH` itself.
   - **Traps:**
     - The bus guard matches command text, so commit prose goes in a file
       passed with `-F`.
     - `ci.yml` is not edited.

3. Skill text. → verify by `npx --no-install markdownlint-cli2` on the three
   files, and by `just test-host p620`, which runs the `default.nix`
   assertions and the `AGENTS.md` size assert.
   - **`artifact-workflow/SKILL.md`:**
     - In the plan template (lines 129-168), add `## Post-merge` after
       `## Steps`, and `## Evidence` and `## Review triage` after
       `## Deviations`, each with a one-line example.
     - Line 46: name the three record sections where it says the digest
       ignores `## Deviations`.
     - After line 67, add one rule block: the step format, `tiers:` covering
       `## Steps` only, the evidence forms, red lines for heavy steps, the
       triage grammar with review keys, covered issue ≥ 3360, and
       `python3 -I scripts/check_plan_evidence.py --pr-body plan/<slug>.md`
       for the PR body.
   - **`second-opinion/SKILL.md`,** `## Handle the result` (line 146): after
     each review, write the round line and one triage line per finding into
     the plan, and mark blockers.
   - **`handoff/SKILL.md`,** `## After` (line 116): the manager writes the
     step's evidence from checks the manager ran. A heavy step's prompt asks
     for the red run, and the manager reruns it.
   - **Traps:**
     - `default.nix:94-98` asserts that `run_start`, `kind: review` and
       `kind: implement` stay in those skills.
     - `artifact-workflow` is inlined into the Codex and agy `AGENTS.md`
       (`agent-rules.nix:24-34`), whose text must stay under 32,768 B. It is
       about 17.7 kB now, so keep the addition near 3 kB.
     - Keep the house prose style, and never begin a line with `#<number>`.

4. The manager verifies; this step edits no files.
   - Run `just check-syntax`, `just test-guards`, and
     `python3 -I scripts/test_check_plan_evidence.py`.
   - Run `python3 -I scripts/check_plan_evidence.py --base origin/main --head HEAD plan/2026-12-02-3360-plan-evidence-gates.md`.
     It must report this plan as covered.
   - Run `just test-host p620`.
   - Push, open the PR with the `--pr-body` block, and confirm that
     `plan-gates` and `guard-tests` pass. Edit the body once and confirm that
     only `plan-gates` re-runs.
   - **Traps:**
     - Pushing is outward-facing, so ask the owner before the first push.
     - Run the diff review (`agy (diff)`) before marking the PR ready.

## Post-merge

1. Deploy p620 (`just p620`), and razer via `just deploy-via-p620 razer`,
   after the agent bus announcement. Then confirm that
   `~/.claude/skills/artifact-workflow/SKILL.md` and `~/.codex/AGENTS.md`
   contain `## Review triage`.
   - p510 is not deployed without the owner's OK.
2. The owner decides whether `plan-gates` and `guard-tests` become required
   checks on `main`.

## Tests

| Command | Expected |
|---|---|
| `python3 -I scripts/test_check_plan_evidence.py` | All tests pass |
| `just test-guards` | `ALL PASSED`, exit 0 |
| `just check-syntax` | Clean |
| `just test-host p620` | Builds, and the skill and `AGENTS.md` asserts hold |
| PR checks | `plan-gates` and `guard-tests` green, with this plan reported as covered |

## Rollback

Revert the merge commit. The workflows, the script and the skill text go
together. No host state changes until the post-merge deploy, and redeploying
the previous generation restores the old skill text.

## Deviations

None yet.

## Evidence

## Review triage
