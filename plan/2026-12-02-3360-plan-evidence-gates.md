---
status: approved
issue: 3360
spec: spec/2026-12-02-3360-plan-evidence-gates.md
coders:
  1: "codex — small tricky parsing and git logic, the default route for it"
  2: "claude — two short workflow files"
  3: "claude — skill text, routine"
tiers:
  1: "heavy — a CI gate that reads untrusted PR bodies from forks; the gate itself is the critical invariant"
  2: "heavy — sets the event boundary and token permissions for fork PRs"
  3: "standard — three skill files, more than the light limit of two"
  4: "standard — manager verification: builds and runs every check, edits no file"
reviewers:
  - "codex (plan) — default plan reviewer"
  - "agy (plan) — second plan read, at the owner's request for two views"
  - "agy (diff) — a provider that implements no step; through agy-review until agent-mcp 23 is fixed"
files:
  - plan/2026-12-02-3360-plan-evidence-gates.md
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - .github/workflows/plan-gates.yml
  - .github/workflows/guard-tests.yml
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - home/development/claude-code-skills/handoff/SKILL.md
  - Justfile   # only if a guard test needs the host (fallback in step 2)
dependencies:
  - .github/workflows/plan-gates.yml   # new uses: actions/checkout@v5
  - .github/workflows/guard-tests.yml  # new uses: actions/checkout@v5, cachix/install-nix-action@v31.11.1
---

# Plan: Evidence and triage gates for plan/ in CI

Implements approved spec revision 3. Everything a coder needs is below; the
spec is background only.

## Rules the checker enforces

`scripts/check_plan_evidence.py`, standard library only, run as `python3 -I`.
The exit codes are 0 for a pass, 1 for a refusal, and 2 for malformed input.
Each problem prints one line.

**R1. Input.**

- **CI:** `--event <path>` reads the event JSON. It takes
  `pull_request.body` (null counts as empty), `pull_request.base.sha`,
  `pull_request.head.sha` and `pull_request.head.ref`.
- **Local:** `--base <rev> --head <rev> [--body-file <file>] [--branch <name>]`.
  Without `--body-file`, the body check is skipped and the output says so.
- **Plan paths given as arguments:** only those plans are checked, with the
  same rules.
- **Git:** every call goes through `subprocess.run([...])` with a list,
  never `shell=True`. Text from a plan or a body is never run or evaluated.

**R2. Selection.**

- Run `git diff --name-status -M <base>...<head>` once.
- **Changed files** are all of its paths: `A`, `M` and `D`, and both the old
  and the new side of `R<score>`.
- **Changed plans** are `plan/*.md` paths that exist at head: an `A` or `M`
  path, or the new side of an `R`.
- **The branch's plan:** when the head ref matches `<type>/<n>-…` and a file
  `plan/*-<n>-*.md` exists at head, that plan is checked even if it did not
  change.
  - If n ≥ 3360 and no plan exists for it, print the warning
    `no plan for #<n>` and do not fail.
- **Reading:** plans are read with `git show <head>:<path>`, never from the
  working tree.
- **Implementation:** the PR implements something when any changed file lies
  outside `intent/`, `spec/` and `plan/`.

**R3. Scope.**

- A changed plan's name must match `^\d{4}-\d{2}-\d{2}-(\d+)-[a-z0-9-]+\.md$`.
  Otherwise the checker exits 2.
- A plan is **covered** when that number is 3360 or higher. The checker
  prints `covered: <path>` or `skipped: <path>` for every plan it selects.
- In a covered plan, `issue:` must end in the same number. Otherwise the
  checker exits 2.
- **Fails (1):** a covered plan that is deleted (`D`), or renamed to an
  uncovered name, while the PR implements something. An artifact-only PR may
  delete a plan.

**R4. Structure, for every covered plan.**

- **`status:`** must be `draft` or `approved`. Otherwise the checker exits 2.
- **Draft plans:** a draft plan in a PR that implements something fails (1)
  with `implementation with a draft plan`.
- **Steps** are top-level `^(\d+)\.` lines under `## Steps`, up to the next
  `##` heading, outside fenced code.
  - They must be numbered 1 to n, with no gaps or repeats, and n ≥ 1.
  - Anything else exits 2 with `unsupported step format`. That includes
    `### 1.` steps, `- **Step 1:**` steps, and zero steps.
- **Tiers** come from the frontmatter block `tiers:`. Each line is
  `<n>: "<v>"`, `<n>: '<v>'` or `<n>: <v>`, with the quotes stripped. The
  `coders:` block is a separate block with the same keys, and must never be
  read as tiers.
  - The first word of a tier must be `light`, `standard` or `heavy`.
    Otherwise the checker exits 2.
  - A missing `tiers:` fails (1).
  - A step with no tier, or a tier key with no step, exits 2.
- **`## Post-merge`** is never read. Tiers and evidence cover `## Steps`
  only.

**R5. Evidence.** This applies only when the PR implements something.

- **Format:** the `## Evidence` section holds lines `- <n>: <item>` and
  `- <n> red: <item>`. A step may have several lines.
- **Items:** one item per line, in one of these forms:
  - **commit:** 7 to 40 hex characters, where `git cat-file -t` prints
    `commit` (a tree or blob fails);
  - **file:** a repository-relative path with no `..`, where
    `git cat-file -e <head>:<path>` succeeds;
  - **command:** `` `<cmd>` → <result> ``, with a non-empty result, which may
    contain commas and colons.
- **Fails (1):**
  - a step with no evidence line;
  - an item that matches no form, or does not resolve;
  - a heavy step with no `red` line;
  - a `red` line that is not a command form.

**R6. Triage.** This applies only when the PR implements something.

- **Review keys:** each `reviewers:` entry becomes a key.
  - Remove a `#` comment only when it falls outside quotes, then strip the
    quotes.
  - The provider is the first word. A `(<gate>)` right after it adds
    `-<gate>`. So `"agy (diff) — …"` becomes `agy-diff`, and `- codex`
    becomes `codex`.
  - A key that is listed N times needs N distinct round numbers.
- **Round lines:** `- <key> r<k>: <m> finding` or `- <key> r<k>: <m> findings`,
  or `- <key> r<k>: not obtained (<reason>)`.
- **Finding lines:** `- <key> r<k> F<i> <text> => <outcome>`.
  - The outcome follows the **last** `=>`.
  - A `[blocker]` tag before the text marks a blocker.
  - Outcomes are:
    - `fixed (<item>)`, where the item must pass R5;
    - `rejected: <reason>`, with a non-empty reason;
    - `deferred: #<n>`.
- **Fails (1):**
  - a key with fewer rounds than required, including when the
    `## Review triage` section is missing or empty;
  - a finding whose round has no round line;
  - a round whose `F` IDs are not exactly 1 to m;
  - an outcome that is missing, `open`, or malformed;
  - a deferred blocker.
- A plan with no `reviewers:` needs no triage.

**R7. PR block.**

- `--pr-body <plan>` prints:

  ```text
  <!-- plan-gate:start <slug> -->
  [Intent](<base>/intent/<slug>.md) · [Spec](<base>/spec/<slug>.md) · [Plan](<base>/plan/<slug>.md)
  Steps:
  1. <first line of step 1> — evidence: <items>; red: <items>
  ...
  Review triage:
  <each round and finding line, verbatim>
  <!-- plan-gate:end <slug> -->
  ```

- `<base>` is `https://github.com/<repo>/blob/<head ref>`. The repository
  name comes from `repository.full_name` in the event, or from `--repo`
  locally (default: the `origin` remote). Links use the branch name, not the
  SHA, so the block stays stable across pushes.
- When the PR implements something and a body was given, the body must
  contain exactly one block per checked plan, equal to what `--pr-body`
  prints for the head revision. Both are compared after CRLF becomes LF and
  trailing whitespace is trimmed on each line.
- **Fails (1):** a block that is missing, stale or duplicated, or a block
  whose slug names no checked plan.
- Text outside the markers is never read.

## Steps

1. New `scripts/check_plan_evidence.py`, implementing R1 to R7, and
   `scripts/test_check_plan_evidence.py` (unittest).
   → verify by `python3 -I scripts/test_check_plan_evidence.py`.
   - **Test setup:** each test builds a throwaway git repo in a temp dir.
     Event files are written as JSON.
   - **Cases, with their expected exit codes:**
     - **Passing:** an implementation plan that passes everything (0), with
       several evidence lines for one step, a result containing commas and
       colons, and unquoted, single-quoted and double-quoted tiers.
     - **Scope:**
       - issue 3360 (covered);
       - an old issue with a new date (skipped, 0);
       - an old plan added by a PR, like 3306 (skipped, 0);
       - a name that does not match `issue:` (2);
       - a malformed name (2).
     - **The branch's plan:** an implementation PR on `feat/3400-x` whose
       approved plan is unchanged and has no evidence (1), and a branch with
       no plan (warning, 0).
     - **Drafts and deletions:**
       - a draft plan alone (0) and next to code (1);
       - an approved plan in an artifact-only PR (0, structure only);
       - a covered plan deleted next to code (1) and alone (0);
       - a covered plan renamed to an old name next to code (1) and alone
         (0).
     - **Tiers:** a missing `tiers:` (1); a bad tier word (2); a step with
       no tier (2); keys repeated in `coders:` (0).
     - **Status:** a status other than `draft` or `approved` (2).
     - **Steps:** unsupported formats (2), using excerpts from
       `plan/2026-11-16-2973-t3code-theme.md:85` (`###` steps) and
       `plan/2026-11-17-3047-deploy-guard-gaps.md:62` (`- **Step n:**`),
       plus gapped numbering and zero steps.
     - **Evidence:** a tree SHA given as a commit (1); a command with no
       result (1); a file present in the working tree but absent at head
       (1); a heavy step with no red line (1); a red line that is a commit,
       not a command (1).
     - **Triage:**
       - a finding missing from a round (1);
       - a whole round missing (1);
       - `agy-plan` and `agy-diff` with one missing (1);
       - two bare `codex` entries with one round (1);
       - a `#` inside a quoted entry (key parsed correctly, 0);
       - `0 findings` and `not obtained` rounds (0);
       - `1 finding` (0);
       - `=>` inside text with colons (0);
       - a finding with no round line (1);
       - two findings both numbered `F1` in a round of 2 (1);
       - a finding with no outcome (1), and one marked `open` (1);
       - a deferred blocker (1).
     - **Body:**
       - a current block whose links name the repository, branch and three
         paths (0); missing (1); stale (1); duplicated (1);
       - an unknown slug (1);
       - a CRLF copy of a current block (0);
       - a null body (1 when implementing);
       - a multiline body with backticks, `$(…)` and `;`, read from an
         event file, and treated as data.
   - **Red runs (heavy):** the manager disables each fail rule in a scratch
     copy, one at a time, runs the tests, and records in `## Evidence` the
     command and the failing test it shows, as `- 1 red:`…`→ <output>`.
   - **Traps:**
     - No dependency outside the standard library.
     - `scripts/check_edge_promotion.py` is not a model for `-I`, because
       CI runs it without `-I`. Use `-I` anyway.

2. New `.github/workflows/plan-gates.yml` and
   `.github/workflows/guard-tests.yml`.
   → verify by `actionlint` (the pre-commit hook "Lint GitHub Actions"), and
   by both workflows on this task's PR.
   - **`plan-gates.yml`:**
     - `on: pull_request` with `branches: [ main ]` and
       `types: [opened, synchronize, reopened, edited]`;
       `permissions: contents: read`; one job on `ubuntu-latest`.
     - Steps: `actions/checkout@v5` with `fetch-depth: 0`; then
       `run: python3 -I scripts/test_check_plan_evidence.py`; then
       `run: python3 -I scripts/check_plan_evidence.py --event "$GITHUB_EVENT_PATH"`.
     - No `${{ }}` expression appears inside any `run:`, and there is no
       `pull_request_target`.
   - **`guard-tests.yml`:**
     - `on: pull_request` with `branches: [ main ]` and
       `types: [opened, synchronize, reopened]`, plus `push` to `main`;
       `permissions: contents: read`.
     - Steps: `actions/checkout@v5`; the Nix install step copied verbatim
       from `.github/workflows/ci.yml:37-44` (`cachix/install-nix-action@v31.11.1`,
       `nix_path`, and `extra_nix_config` with the `access-tokens` line);
       then `run: nix shell nixpkgs#just nixpkgs#jq nixpkgs#gawk -c just test-guards`.
   - **Red run (heavy), local:** write an event file shaped like GitHub's,
     with this branch's base, head and ref and an empty body. Run the
     workflow's own command on it,
     `python3 -I scripts/check_plan_evidence.py --event <file>`, and record
     its exit 1 and the `missing block` line as `- 2 red: …`. This needs no
     push.
   - **Fallback:** if a guard test fails on the runner because it needs the
     host, name the dependency. Then move that script from `test-guards` to
     a new `test-guards-local` recipe in the `Justfile`, and record it in
     `## Deviations`.
   - **Traps:**
     - `ci.yml` is not edited.
     - The bus guard matches command text, so commit prose goes in a file
       passed with `-F`.

3. Skill text.
   → verify by `markdownlint` on the three files (as `.pre-commit-config.yaml`
   does), and by `just test-host p620` for the `default.nix` and
   `AGENTS.md` asserts.
   - **`artifact-workflow/SKILL.md`:**
     - In the plan template (lines 129-168), add `## Post-merge` after
       `## Steps`, and `## Evidence` and `## Review triage` after
       `## Deviations`, each with a one-line example.
     - Line 46: name the three record sections where it says the digest
       ignores `## Deviations`.
     - After line 67, add one rule block: covered plans (issue ≥ 3360), the
       step format and tiers (R4), the evidence forms and red lines (R5),
       the triage grammar and review keys (R6), and the PR block, made with
       `python3 -I scripts/check_plan_evidence.py --pr-body plan/<slug>.md`
       (R7). Keep it to about 3 kB.
   - **`second-opinion/SKILL.md`,** `## Handle the result` (line 146): after
     each review, write the round line and one finding line per finding into
     the plan's `## Review triage`. Tag a finding `[blocker]` whenever the
     reviewer called it blocking or severe, whatever its wording, because a
     deferred blocker is the only deferral that fails.
   - **`handoff/SKILL.md`,** `## After` (line 116): the manager writes the
     step's evidence from checks the manager ran. A heavy step's prompt asks
     for the red run, and the manager reruns it.
   - **Traps:**
     - `default.nix:93-98` asserts that `run_start`, `kind: review` and
       `kind: implement` stay in those skills.
     - `artifact-workflow` is inlined into the Codex and agy `AGENTS.md`
       (`agent-rules.nix:24-33`, with the assert at line 53), which must stay
       under 32,768 B.
     - Never begin a line with `#<number>`.

4. The manager verifies and records. This step edits only this plan's record
   sections. Do these in order:
   1. Run `just check-syntax`, `just test-guards`,
      `python3 -I scripts/test_check_plan_evidence.py` and
      `just test-host p620`, and write each result into `## Evidence`. That
      covers steps 1 to 4, including step 2's `actionlint` pass and its local
      red run.
   2. Run the `agy (diff)` review with `agy-review`. Write its round and its
      findings into `## Review triage`, and fix or answer each one. Add the
      plan reviews' rounds (`codex-plan`, `agy-plan`) too.
   3. Commit the records, including step 2's local red run. Then run
      `python3 -I scripts/check_plan_evidence.py --pr-body plan/2026-12-02-3360-plan-evidence-gates.md`
      into a scratchpad file, add the PR prose around it, and run the checker
      locally with
      `--base origin/main --head HEAD --branch feat/3360-plan-evidence-gates --body-file <that file>`.
      It must print `covered: plan/2026-12-02-3360-plan-evidence-gates.md`
      and exit 0.
   4. Ask the owner before the first push. Push, and open the PR with that
      body.
   5. Observe both workflows green, and confirm that the `plan-gates` log
      prints `covered: plan/2026-12-02-3360-plan-evidence-gates.md`. Then
      make one prose-only body edit and confirm that it re-ran `plan-gates`
      only. These observations go in the PR, not the plan, so the block does
      not change.

## Post-merge

1. On `main`, run `just validate` and `just test-host p620`, announce on the
   agent bus, then deploy p620 (`just p620`) and razer
   (`just deploy-via-p620 razer`).
   - Confirm that `~/.claude/skills/artifact-workflow/SKILL.md`,
     `~/.codex/AGENTS.md` and `~/.gemini/AGENTS.md` each contain
     `## Post-merge`, `## Evidence` and `## Review triage`, and report the
     result in the PR.
   - p510 is not deployed without the owner's OK.
2. The owner decides whether `plan-gates` and `guard-tests` become required
   checks on `main`.

## Tests

| Command | Expected |
|---|---|
| `python3 -I scripts/test_check_plan_evidence.py` | All tests pass |
| `just test-guards` | Exit 0 |
| `just check-syntax` | Clean |
| `just test-host p620` | Builds, and the skill and `AGENTS.md` asserts hold |
| Local checker with `--body-file` | This plan covered, exit 0 |
| Local `--event` with an empty body | Exit 1, `missing block` (step 2 red) |
| PR checks | `plan-gates` and `guard-tests` green; the log shows this plan covered |

## Rollback

Revert the merge commit. The workflows, the script and the skill text go
together. No host state changes until the post-merge deploy, and redeploying
the previous generation restores the old skill text.

## Deviations

- R5 is read strictly: each step needs at least one plain `- <n>: <item>`
  line; a `red` line alone no longer counts (agy diff review F1).
- R2 matches the branch's plan by the slug form
  `YYYY-MM-DD-<n>-*.md`, so a short issue number cannot match the date
  (agy diff review F2).

<!-- markdownlint-disable MD013 -->

## Evidence

- 1: cf90b108c
- 1: 36f0d4301
- 1: `python3 -I scripts/test_check_plan_evidence.py` → OK, 12 tests
- 1 red: `python3 -I red/test_check_plan_evidence.py` → FAILED (failures=2): the new tests against the checker at f1cd80fd7
- 2: 4753de90f
- 2: `actionlint .github/workflows/plan-gates.yml .github/workflows/guard-tests.yml` → exit 0, no findings
- 2: `just test-guards` → ALL PASSED, safe recipe arities passed (10)
- 2 red: `python3 -I scripts/check_plan_evidence.py --base origin/main --head HEAD --branch feat/3360-plan-evidence-gates --body-file /dev/null` → exit 1, missing block: 2026-12-02-3360-plan-evidence-gates
- 3: f1cd80fd7
- 3: `markdownlint-cli2 home/development/claude-code-skills/*/SKILL.md` → 0 errors on the three changed files
- 4: `just check-syntax` → All Nix files have valid syntax
- 4: `just test-host p620` → nixos-system-p620 built, exit 0 (skill size asserts hold)

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] empty PR block accepted as current => fixed (4b1385459)
- codex-plan r1 F2 [blocker] step 1 dropped rules that decide acceptance => fixed (4b1385459)
- codex-plan r1 F3 [blocker] selection and test cases left undecided => fixed (4b1385459)
- codex-plan r1 F4 [blocker] step 4 sequence the gate could not pass => fixed (4b1385459)
- codex-plan r1 F5 step 2 omitted CI decisions and understated its tier => fixed (4b1385459)
- codex-plan r1 F6 post-merge missed one consumer and two headings => fixed (4b1385459)
- codex-plan r2: 4 findings
- codex-plan r2 F1 [blocker] step 4 needed evidence from a future CI run => fixed (e3d7208f0)
- codex-plan r2 F2 test matrix left required refusals unproven => fixed (e3d7208f0)
- codex-plan r2 F3 generated PR block lacked artifact links => fixed (e3d7208f0)
- codex-plan r2 F4 skills omitted who tags a finding as blocker => fixed (e3d7208f0)
- agy-plan r1: 4 findings
- agy-plan r1 F1 [blocker] plan not self-contained => fixed (4b1385459)
- agy-plan r1 F2 step 3 verified with npx --no-install => fixed (4b1385459)
- agy-plan r1 F3 reviewers entry carried a hash => fixed (4b1385459)
- agy-plan r1 F4 post-merge checked one skill path only => fixed (4b1385459)
- agy-plan r2: 2 findings
- agy-plan r2 F1 [blocker] step 4 sequence still open => fixed (0edba3b29)
- agy-plan r2 F2 three R5 and R6 refusals partly open => fixed (e3d7208f0)
- agy-diff r1: 3 findings
- agy-diff r1 F1 [blocker] a red line alone satisfied R5 => fixed (36f0d4301)
- agy-diff r1 F2 short issue number matched the slug date => fixed (36f0d4301)
- agy-diff r1 F3 yamllint line length warning in plan-gates.yml => rejected: the repo lints workflows with actionlint, which passes; yamllint is not a repo check and exits 0
