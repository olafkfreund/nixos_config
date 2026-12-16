import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from types import ModuleType
import unittest


CHECKER = Path(__file__).resolve().with_name("check_plan_evidence.py")
BRANCH = "feat/3360-example"
SLUG = "2026-12-02-3360-example"
PLAN = f"plan/{SLUG}.md"
STEPS = """1. First step.
2. Second step.
3. Third step."""
TIERS = """tiers:
  1: light
  2: 'standard — some logic'
  3: "heavy — a gate"
"""
REVIEWS = """reviewers:
  - "agy (plan) — issue #100" # external review
  - 'agy (diff) — independent'
  - codex # second view
"""
RESULT = "`check` → pass, counts: 1"
RED = "`check` → failed"
EVIDENCE = f"""- 1: code
- 1: {RESULT}
- 2: COMMIT
- 3 red: {RED}
- 3: code"""
TRIAGE = """- agy-plan r1: 1 finding
- agy-plan r1 F1 [blocker] script:10 => corner case: missing => fixed (code)
- agy-diff r1: 0 findings
- codex r1: not obtained (unavailable)"""
TEMPLATE = f"""---
issue: 3360
status: approved
coders:
  1: codex
  2: claude
  3: codex
{TIERS}{REVIEWS}---
## Steps

{STEPS}
   ```md
## Ignored
42. Fenced example
   ```

## Post-merge

1. Deploy.

## Evidence

{EVIDENCE}

## Review triage

{TRIAGE}
"""


class GateCase(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="Tester",
            GIT_COMMITTER_NAME="Tester",
            GIT_AUTHOR_EMAIL="test@example.org",
            GIT_COMMITTER_EMAIL="test@example.org",
        )
        self.git("init", "--template=", "-b", BRANCH)
        self.git("remote", "add", "origin", "git@github.com:owner/project.git")
        self.base = self.commit()
        self.plan = TEMPLATE.replace("COMMIT", self.base[:10])

    def git(self, *args):
        return subprocess.run(
            [
                "git",
                "-c",
                "commit.gpgsign=false",
                "-c",
                "core.hooksPath=/dev/null",
                *args,
            ],
            cwd=self.root,
            env=self.env,
            capture_output=True,
            check=True,
            text=True,
        ).stdout.strip()

    def write(self, path, content):
        dest = self.root / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(content)

    def commit(self, message="fixture", *args):
        self.git("add", "-A")
        self.git("commit", "--allow-empty", "-m", message, *args)
        return self.git("rev-parse", "HEAD")

    def record(self, source=None, code=True, path=PLAN):
        self.write(path, self.plan if source is None else source)
        if code:
            self.write("code", "implementation")
        return self.commit()

    def cli(self, expected, *args):
        result = subprocess.run(
            [sys.executable, "-I", CHECKER, *args],
            cwd=self.root,
            env=self.env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def check(self, expected, *args):
        return self.cli(expected, "--base", self.base, "--head", "HEAD", *args)


class PlanGate(GateCase):
    def test_implementation(self):
        self.record()
        output = self.check(0)
        self.assertIn("covered: " + PLAN, output)
        self.assertIn("body check skipped", output)

    def test_explicit_selection_reads_head(self):
        self.record()
        self.record(
            self.plan.replace("3360", "3361").replace("approved", "draft"),
            path=PLAN.replace("3360", "3361"),
        )
        self.write(PLAN, "uncommitted edit")
        self.check(1)
        self.check(0, PLAN)

    def test_scope(self):
        for path, expected in [
            (PLAN.replace("3360", "3359"), 0),
            ("plan/2026-11-30-3306-remove-pocket.md", 0),
            (PLAN.replace("3360", "3361"), 2),
            ("plan/bad-name.md", 2),
        ]:
            with self.subTest(path=path):
                self.record(path=path)
                output = self.check(expected, "--branch", "maintenance")
                (self.root / path).unlink()
                if not expected:
                    self.assertIn("skipped: " + path, output)

    def test_branch_plan(self):
        path = PLAN.replace("3360", "3400")
        self.base = self.record(
            self.plan.replace("3360", "3400").split("## Evidence")[0],
            code=False,
            path=path,
        )
        self.write("code", "implementation")
        self.commit()
        self.assertIn("missing evidence", self.check(1, "--branch", "feat/3400-x"))
        self.assertIn("no plan for #3401", self.check(0, "--branch", "feat/3401-x"))
        self.check(0, "--branch", "feat/12-x")  # "-12-" in the date is not issue 12

    def test_draft(self):
        draft = self.plan.replace("approved", "draft")
        self.record(draft, code=False)
        self.check(0)
        self.record(draft)
        self.assertIn("implementation with a draft plan", self.check(1))

    def test_artifacts_only(self):
        self.record(self.plan.split("## Evidence")[0], code=False)
        self.check(0)

    def removal(self, rename):
        self.base = self.record(code=False)
        path = self.root / PLAN
        if rename:
            path.rename(self.root / PLAN.replace("3360", "3359"))
        else:
            path.unlink()
        self.commit()
        self.check(0)
        self.write("code", "implementation")
        self.commit()
        self.assertIn("removed covered plan", self.check(1))

    def test_deleted(self):
        self.removal(False)

    def test_renamed(self):
        self.removal(True)

    def test_structure(self):
        for old, new, code in [
            (TIERS, "", 1),
            ("1: light", "1: lightweight", 2),
            ("  1: light\n", "", 2),
            ("1: light", "1: light\n  4: heavy", 2),
            ("approved", "done", 2),
            (STEPS, "### 1. Script builder (codex)", 2),
            (STEPS, "- **Step 1:** `modules/programs/claude-guard-prepare.sh`", 2),
            (STEPS, "1. First\n3. Third", 2),
            (STEPS, "1. First\n1. Again", 2),
            (STEPS, "", 2),
        ]:
            with self.subTest(old=old, new=new):
                self.record(self.plan.replace(old, new), code=False)
                output = self.check(code)
                if old == STEPS:
                    self.assertIn("unsupported step format", output)

    def test_bad_evidence(self):
        for old, new in [
            (self.base[:10], self.git("rev-parse", "HEAD^{tree}")),
            (RESULT, "`test` → "),
            ("- 1: code", "- 1: untracked"),
            ("- 1: code", "- 1: /code"),
            ("- 1: code", "- 1: ../code"),
            ("- 3 red: " + RED, ""),
            ("\n- 3: code", ""),
            (RED, self.base[:10]),
        ]:
            with self.subTest(old=old, new=new):
                self.record(self.plan.replace(old, new))
                self.write("untracked", "worktree only")
                self.check(1)
                (self.root / "untracked").unlink()

    def test_triage(self):
        finding = TRIAGE.splitlines()[1]
        for reviewers, lines, expected in [
            (REVIEWS, TRIAGE.replace(finding, ""), 1),
            (REVIEWS, "", 1),
            (REVIEWS, TRIAGE.replace("- agy-diff r1: 0 findings", ""), 1),
            (REVIEWS, TRIAGE.replace("- agy-plan r1: 1 finding", ""), 1),
            (REVIEWS, TRIAGE.replace("1 finding", "2 findings") + "\n" + finding, 1),
            (REVIEWS, TRIAGE.replace(finding, "- agy-plan r1 F1 missing guard"), 1),
            (REVIEWS, TRIAGE.replace(" => fixed (code)", ""), 1),
            (REVIEWS, TRIAGE.replace("fixed (code)", "open"), 1),
            (REVIEWS, TRIAGE.replace("fixed (code)", "deferred: #7"), 1),
            (REVIEWS, TRIAGE.replace("fixed (code)", "fixed (missing)"), 1),
            (REVIEWS, TRIAGE.replace("fixed (code)", "rejected: verified"), 0),
            (
                REVIEWS,
                TRIAGE.replace("[blocker] ", "").replace(
                    "fixed (code)", "deferred: #7"
                ),
                0,
            ),
            (REVIEWS + "  - codex\n", TRIAGE, 1),
            (REVIEWS + "  - codex\n", TRIAGE + "\n- codex r2: 0 findings", 0),
            ("", "", 0),
        ]:
            with self.subTest(reviewers=reviewers, lines=lines):
                self.record(
                    self.plan.replace(REVIEWS, reviewers).replace(TRIAGE, lines)
                )
                self.check(expected)

    def test_pr_body(self):
        head = self.record()
        block = self.cli(0, "--pr-body", PLAN)
        base = f"https://github.com/owner/project/blob/{BRANCH}"
        links = " · ".join(
            f"[{kind.title()}]({base}/{kind}/{SLUG}.md)"
            for kind in ("intent", "spec", "plan")
        )
        self.assertEqual(
            block,
            f"""<!-- plan-gate:start {SLUG} -->
{links}
Steps:
1. First step. — evidence: code, {RESULT}; red:
2. Second step. — evidence: {self.base[:10]}; red:
3. Third step. — evidence: code; red: {RED}
Review triage:
{TRIAGE}
<!-- plan-gate:end {SLUG} -->
""",
        )
        self.write("body", block)
        self.check(
            0, "--repo", "owner/project", "--branch", BRANCH, "--body-file", "body"
        )
        for body, expected in [
            (block, 0),
            ("", 1),
            (None, 1),
            (block.replace("First step.", "Old step."), 1),
            (block + block, 1),
            (block + block.replace(SLUG, "unknown"), 1),
            (block.replace("\n", "  \r\n"), 0),
            ("`touch injected`\n$(touch injected);\n" + block + "after", 0),
        ]:
            with self.subTest(body=body):
                self.write(
                    "event.json",
                    json.dumps(
                        {
                            "repository": {"full_name": "owner/project"},
                            "pull_request": {
                                "base": {"sha": self.base},
                                "head": {"sha": head, "ref": BRANCH},
                                "body": body,
                            },
                        }
                    ),
                )
                output = self.cli(expected, "--event", "event.json")
                self.assertFalse((self.root / "injected").exists())
                if body and "unknown" in body:
                    self.assertIn("unknown block: unknown", output)


SLUG17 = "2026-12-02-3517-example"
PLAN17 = f"plan/{SLUG17}.md"
INTENT17 = """---
status: approved
issue: 3517
---

# Intent: example

## Proposed outcome

- **O1.** a
- **O2.** b

## Constraints

- **O9.** not an outcome
"""
SPEC17 = f"""---
status: approved
issue: 3517
intent: intent/{SLUG17}.md
---

# Spec: example
"""
DONE = """| Outcome | Proven by | When |
|---|---|---|
| O1 a | t | pre-merge |
| O2 b | t | post-merge |"""


def load_checker(path=CHECKER):
    module = ModuleType("check_plan_evidence")
    exec(compile(path.read_bytes(), path, "exec"), module.__dict__)
    return module


def plan17(plan):
    return (
        plan.replace("issue: 3360", f"issue: 3517\nspec: spec/{SLUG17}.md")
        .replace("## Steps", f"## Done when\n\n{DONE}\n\n## Steps")
        .replace("- 3: code", "- 3: code\n- O1: code")
    )


class DoneWhen(GateCase):
    def setUp(self):
        super().setUp()
        self.plan = plan17(self.plan)

    def record17(self, plan=None, intent=INTENT17, code=True):
        self.write(f"intent/{SLUG17}.md", intent)
        self.write(f"spec/{SLUG17}.md", SPEC17)
        return self.record(plan, code=code, path=PLAN17)

    def test_done_when_ids(self):
        self.record17()
        self.check(0)
        self.record17(
            intent=INTENT17.replace(
                "## Constraints", "```md\n- example\n```\n\n## Constraints"
            )
        )
        self.check(0)  # a fenced example is not an outcome
        for intent in [
            INTENT17.replace("**O2.**", "**O3.**"),
            INTENT17.replace("**O2.**", "**O1.**"),
            INTENT17.replace("- **O2.** b", "- b"),
            INTENT17.replace("- **O2.** b", "* b"),
            INTENT17.replace("- **O2.** b", "- **O2.** b\n  - c"),
            INTENT17.replace("- **O2.** b", "- **O2.**"),
        ]:
            with self.subTest(intent=intent):
                self.record17(intent=intent)
                self.check(2)

    def test_done_when_table(self):
        for old, new, message, code in [
            (f"## Done when\n\n{DONE}\n\n", "", "missing Done when", 1),
            (
                "| O2 b | t | post-merge |",
                "",
                "Done when ids do not match the intent",
                1,
            ),
            (
                "| O2 b | t | post-merge |",
                "| O2 b | t | post-merge |\n| O3 c | t | pre-merge |",
                "Done when ids do not match the intent",
                1,
            ),
            ("| t | post-merge |", "| t | later |", "invalid Done when row", 2),
            (
                "| t | post-merge |",
                "| t | pre-merge | post-merge |",
                "invalid Done when row",
                2,
            ),
        ]:
            with self.subTest(old=old, new=new):
                self.record17(self.plan.replace(old, new), code=False)
                self.assertIn(message, self.check(code))

    def test_done_when_evidence(self):
        self.record17(self.plan.replace("\n- O1: code", ""), code=False)
        self.check(0)  # nothing implemented yet
        self.record17(self.plan.replace("\n- O1: code", ""))
        self.assertIn("missing evidence for outcome O1", self.check(1))
        self.record17(self.plan.replace("- O1: code", "- O1: missing"))
        self.check(1)
        self.record17(self.plan.replace("- O1: code", "- O1: code\n- O3: code"))
        self.check(1)
        self.record17(self.plan.replace("- O1: code", "- O1: code\n- O2: code"))
        self.check(0)

    def test_done_when_pr_body(self):
        self.record17()
        block = self.cli(0, "--pr-body", PLAN17)
        self.assertIn(
            "Done when:\nO1 a — evidence: code\n- [ ] O2 b — after merge\n", block
        )

    def test_done_when_rows(self):
        checker = load_checker()
        sections = checker.parse_plan(self.plan)[4]
        self.assertEqual(
            checker.done_when(sections),
            [("O1", "a", "pre-merge"), ("O2", "b", "post-merge")],
        )

    def test_older_plans_unchanged(self):
        # the 3360 fixture: no Done when, no intent needed
        self.record(TEMPLATE.replace("COMMIT", self.base[:10]))
        self.check(0)


class Locked(GateCase):
    slug = "2026-12-09-3522-example"
    path = f"plan/{slug}.md"
    subject = f"docs(plan): approve {slug} (#3522)"

    def setUp(self):
        super().setUp()
        self.plan = (
            self.plan.replace("issue: 3360", f"issue: 3522\nspec: spec/{self.slug}.md")
            .replace("## Steps", f"## Done when\n\n{DONE}\n\n## Steps")
            .replace("- 3: code", "- 3: code\n- O1: code")
            .replace("## Evidence", "## Deviations\n\nNone yet.\n\n## Evidence")
        )
        self.write(f"intent/{self.slug}.md", INTENT17.replace("3517", "3522"))
        self.write(
            f"spec/{self.slug}.md",
            SPEC17.replace(SLUG17, self.slug).replace("3517", "3522"),
        )
        self.record(
            self.plan.replace("status: approved", "status: draft"),
            code=False,
            path=self.path,
        )

    def approve(self):
        self.write(self.path, self.plan)
        self.commit(self.subject)

    def test_locked_edit_fails(self):
        self.approve()
        self.record(self.plan.replace("First step.", "Edited step."), path=self.path)
        self.assertIn(
            f"plan changed after approval: {self.path}; re-approve", self.check(1)
        )

    def test_locked_record_sections_free(self):
        self.approve()
        plan = self.plan
        for old, new in [
            (RESULT, "`check` → passed again"),
            ("None yet.", "```md\n## Fenced example\n```\n\nA deviation."),
            ("unavailable", "timed out"),
        ]:
            plan = plan.replace(old, new)
            self.record(plan, path=self.path)
            self.check(0)

    def test_locked_reapproval_passes(self):
        self.approve()
        self.record(self.plan.replace("First step.", "Edited step."), path=self.path)
        self.commit(self.subject)
        self.check(0)

    def test_locked_no_approval_commit(self):
        self.record(path=self.path, code=False)
        for quote_subject in (False, True):
            with self.subTest(quote_subject=quote_subject):
                if quote_subject:
                    self.commit("Ordinary commit", "-m", self.subject)
                self.assertIn(
                    f"approved without an approval commit: {self.path}", self.check(1)
                )


class Single(GateCase):
    """Routine plans from 3767 stand alone: no intent or spec, one approval (#3767)."""

    slug = "2026-12-16-3767-example"
    path = f"plan/{slug}.md"
    subject = f"docs(plan): approve {slug} (#3767)"

    def setUp(self):
        super().setUp()
        self.plan = (
            self.plan.replace("issue: 3360", "issue: 3767\nfiles:\n  - code")
            .replace("heavy — a gate", "standard — a gate")
            .replace(
                "## Steps",
                "## Why\n\nA problem.\n\n## Proposed outcome\n\n- **O1.** a\n- **O2.** b\n\n"
                f"## Design\n\nA design.\n\n## Done when\n\n{DONE}\n\n## Steps",
            )
            .replace("- 3: code", "- 3: code\n- O1: code")
        )
        self.record(
            self.plan.replace("status: approved", "status: draft"),
            code=False,
            path=self.path,
        )

    def approve(self, plan=None):
        self.write(self.path, plan or self.plan)
        self.commit(self.subject)

    def test_single_file_passes(self):
        self.approve()
        self.record(path=self.path)
        self.check(0)
        block = self.cli(0, "--pr-body", self.path)
        self.assertIn(
            f"[Plan](https://github.com/owner/project/blob/{BRANCH}/plan/", block
        )
        self.assertNotIn("[Intent]", block)

    def test_single_file_needs_approval(self):
        self.record(path=self.path)
        self.assertIn(
            f"approved without an approval commit: {self.path}", self.check(1)
        )

    def test_undeclared_file_fails(self):
        self.approve()
        self.record(path=self.path)
        self.write("other", "not in files:")
        self.commit()
        self.assertIn(f"not declared in files: other ({self.path})", self.check(1))

    def test_renamed_undeclared_source_fails(self):
        self.write("seed", "a file from main, not in files:\n" * 20)
        self.base = self.commit()
        plan = self.plan.replace("files:\n  - code", "files:\n  - code\n  - moved")
        self.approve(plan)
        self.record(plan, path=self.path)
        self.git("mv", "seed", "moved")
        self.commit()
        self.assertIn(f"not declared in files: seed ({self.path})", self.check(1))

    def test_two_plans_share_one_scope(self):
        other = "plan/2026-12-16-3768-other.md"
        self.approve()
        self.write(
            other,
            self.plan.replace("issue: 3767", "issue: 3768").replace(
                "files:\n  - code", "files:\n  - extra"
            ),
        )
        self.commit("docs(plan): approve 2026-12-16-3768-other (#3768)")
        self.record(path=self.path)
        self.write("extra", "declared by the other plan")
        self.commit()
        out = self.check(0)
        self.assertIn("covered: " + other, out)
        self.assertNotIn("not declared in files:", out)

    def test_heavy_needs_intent_and_spec(self):
        plan = self.plan.replace("standard — a gate", "heavy — a gate")
        self.approve(plan)
        self.record(plan, path=self.path)
        self.assertIn("heavy plan needs intent and spec", self.check(1))

    def test_missing_sections(self):
        for heading in ("## Why", "## Design"):
            with self.subTest(heading=heading):
                plan = self.plan.replace(heading, "## Other")
                self.approve(plan)
                self.record(plan, path=self.path)
                self.assertIn("single-file plan needs", self.check(1))


class StatusJson(GateCase):
    def setUp(self):
        super().setUp()
        self.plan = plan17(self.plan)
        self.empty = self.root / "no-git"
        self.empty.mkdir()

    def status(self, source, expected=0):
        self.write(PLAN17, source)
        result = subprocess.run(
            [sys.executable, "-I", CHECKER, "--status-json", PLAN17],
            cwd=self.root,
            env={**self.env, "PATH": str(self.empty)},  # any git call fails
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
        return json.loads(result.stdout)

    def test_status_json(self):
        step = {"tier": None, "state": "done", "evidence": [], "red": []}
        self.assertEqual(
            self.status(self.plan),
            {
                "plan": PLAN17,
                "issue": 3517,
                "status": "approved",
                "steps": [
                    {
                        **step,
                        "n": 1,
                        "text": "First step.",
                        "tier": "light",
                        "evidence": ["code", RESULT],
                    },
                    {
                        **step,
                        "n": 2,
                        "text": "Second step.",
                        "tier": "standard",
                        "evidence": [self.base[:10]],
                    },
                    {
                        **step,
                        "n": 3,
                        "text": "Third step.",
                        "tier": "heavy",
                        "evidence": ["code"],
                        "red": [RED],
                    },
                ],
                "outcomes": [
                    {
                        "id": "O1",
                        "text": "a",
                        "when": "pre-merge",
                        "evidence": ["code"],
                    },
                    {"id": "O2", "text": "b", "when": "post-merge", "evidence": []},
                ],
                "deviations": [],
                "triage": TRIAGE.splitlines(),
                "strict": True,
                "skipped": [],
            },
        )

    def test_status_states(self):
        plan = TEMPLATE.replace("COMMIT", self.base[:10])
        states = lambda s: [step["state"] for step in self.status(s)["steps"]]  # noqa: E731
        none = plan.replace(
            EVIDENCE.replace("COMMIT", self.base[:10]), f"- 3 red: {RED}"
        )
        self.assertEqual(
            states(none), ["in-progress", "left", "left"]
        )  # a red line alone is not done
        self.assertEqual(
            states(none.replace("- 3 red", "- 1: code\n- 3 red")),
            ["done", "in-progress", "left"],
        )
        self.assertEqual(states(plan), ["done", "done", "done"])
        self.assertEqual(self.status(plan)["outcomes"], [])

    def test_status_paths_and_keys(self):
        self.write(PLAN17, self.plan.replace("- 1: code", "- 01: code"))
        result = subprocess.run(
            [sys.executable, "-I", CHECKER, "--status-json", str(self.root / PLAN17)],
            cwd=self.root,
            env=self.env,
            capture_output=True,
            text=True,
        )
        data = json.loads(result.stdout)
        self.assertEqual(data["issue"], 3517)  # absolute path
        self.assertEqual(
            data["steps"][0]["evidence"], ["code", RESULT]
        )  # "01" is step 1

    def test_status_errors(self):
        result = self.status("no frontmatter\n", expected=2)
        self.assertEqual(result, {"plan": PLAN17, "error": "missing frontmatter"})


class LooseStatus(GateCase):
    layouts = {
        "heading with period": "### Step 3. First",
        "heading with label": "### Step 3 (lead): First",
        "numbered heading": "### 3. First",
        "bold bullet": "- **Step 3:** First",
        "bold bullet with label": "- **Step 3 (lead):** First",
        "bold line": "**Step 3:** First",
        "numbered list with gap": "3. First",
    }

    def fixtures(self):
        strict = plan17(self.plan)
        minimal = f"---\nstatus: draft\n---\n## Done when\n{DONE}\n"
        return {
            "agent-mcp": """---
status: approved
tiers:
  1: "standard: parsing"
  2: standard, work # inline comment
  3: standard— logic
  4: light
  5: light
  6: light
  7: light
---
## Steps
1. First
2. Second
3. Third
4. Fourth
5. Fifth
6. Sixth
7. Seventh
## Evidence
- 1 green: check passed
- 2: plain evidence
- 3 (failed, retry later): failure
- 3 red: expected failure
- 4 (not needed): no change
- 5 (passed, with notes (two checks)): both passed
- 6 (blocked): waiting
- 7 (done, wrapped
  onto two lines): completed
""",
            "bad tier word": strict.replace(
                "'standard — some logic'", '"fast — logic"'
            ),
            "bad tier quote": strict.replace("'standard — some logic'", '"standard'),
            "bad tier entry": strict.replace("reviewers:", "  wrong\nreviewers:"),
            "bad tier keys": strict.replace("  2: 'standard", "  8: 'standard"),
            "bad reviewer": strict.replace("  - codex # second view", "  - @codex"),
            "bad reviewer quote": strict.replace(
                "  - codex # second view", '  - "codex'
            ),
            "bad Done when": strict.replace("| post-merge |", "| later |"),
            **{
                name: f"{minimal}## Steps\n{step}\n## Evidence\n- 3: code\n"
                for name, step in self.layouts.items()
            },
            "heading with numbered body": (
                f"{minimal}## Steps\n### Step 2: First\n1. In the body\n"
                "2. Also in the body\n### Step 4: Second\n## Evidence\n- 4: code\n"
            ),
            "restart": f"{minimal}## Steps\n2. First\n4. Second\n2. Restart\n5. Ignored\n",
            "no Evidence heading": strict.replace("## Evidence", "## Notes"),
            "empty Evidence": f"{minimal}## Steps\n1. First\n2. Second\n## Evidence\n",
            "no Steps heading": f"{minimal}## Work\n1. First\n",
            "no readable steps": f"{minimal}## Steps\nFirst\n",
            "all done loose": strict.replace("  - codex # second view", "  - @codex"),
            "all done strict": strict,
            "green with strict structure": strict.replace("- 1:", "- 1 green:"),
        }

    def statuses(self):
        for name, source in self.fixtures().items():
            self.write(PLAN17, source)
            yield name, json.loads(self.cli(0, "--status-json", PLAN17))

    def test_loose_status(self):
        statuses = dict(self.statuses())
        agent = statuses["agent-mcp"]
        self.assertFalse(agent["strict"])
        self.assertEqual(agent["skipped"], [])
        self.assertEqual(
            [step["tier"] for step in agent["steps"]], ["standard"] * 3 + ["light"] * 4
        )
        self.assertEqual(
            [step["state"] for step in agent["steps"]],
            ["done", "done", "in-progress", "done", "done", "left", "done"],
        )
        self.assertEqual(
            [step["evidence"] for step in agent["steps"]],
            [
                ["check passed"],
                ["plain evidence"],
                [],
                ["no change"],
                ["both passed"],
                [],
                ["wrapped"],
            ],
        )
        self.assertEqual(agent["steps"][2]["red"], ["expected failure"])
        for names, skipped, tiers in [
            (["bad tier word", "bad tier quote"], "tiers", ["light", None, "heavy"]),
            (["bad tier entry", "bad tier keys"], "tiers", [None, None, None]),
            (
                ["bad reviewer", "bad reviewer quote"],
                "reviewers",
                ["light", "standard", "heavy"],
            ),
        ]:
            for name in names:
                with self.subTest(name=name):
                    data = statuses[name]
                    self.assertFalse(data["strict"])
                    self.assertEqual(data["skipped"], [skipped])
                    self.assertEqual([step["tier"] for step in data["steps"]], tiers)
                    self.assertEqual(
                        data["outcomes"], statuses["all done strict"]["outcomes"]
                    )
        data = statuses["bad Done when"]
        self.assertFalse(data["strict"])
        self.assertEqual(data["skipped"], ["done-when"])
        self.assertIsNone(data["outcomes"])
        self.assertEqual(data["steps"], statuses["all done strict"]["steps"])

        for name in self.layouts:
            with self.subTest(name=name):
                data = statuses[name]
                self.assertEqual(data["skipped"], [])
                self.assertEqual(
                    data["steps"],
                    [
                        {
                            "n": 3,
                            "text": "First",
                            "tier": None,
                            "state": "done",
                            "evidence": ["code"],
                            "red": [],
                        },
                    ],
                )
        headings = statuses["heading with numbered body"]
        self.assertTrue(headings["strict"])
        self.assertEqual(headings["skipped"], [])
        self.assertEqual(
            [(s["n"], s["text"], s["state"]) for s in headings["steps"]],
            [(2, "First", "in-progress"), (4, "Second", "done")],
        )
        restart = statuses["restart"]
        self.assertEqual(restart["skipped"], ["steps"])
        self.assertEqual(
            [(s["n"], s["text"]) for s in restart["steps"]],
            [(2, "First"), (4, "Second")],
        )
        self.assertEqual(
            [s["state"] for s in statuses["no Evidence heading"]["steps"]],
            ["unknown"] * 3,
        )
        self.assertEqual(
            [s["state"] for s in statuses["empty Evidence"]["steps"]],
            ["in-progress", "left"],
        )
        for name in ("no Steps heading", "no readable steps"):
            self.assertIsNone(statuses[name]["steps"])
            self.assertEqual(statuses[name]["skipped"], [])
        for name, strict in [("all done loose", False), ("all done strict", True)]:
            self.assertEqual(statuses[name]["strict"], strict)
            self.assertEqual(
                [s["state"] for s in statuses[name]["steps"]], ["done"] * 3
            )
        green = statuses["green with strict structure"]
        self.assertTrue(green["strict"])
        self.assertEqual(green["steps"], statuses["all done strict"]["steps"])

    def test_strict_main_parity(self):
        repo = CHECKER.parent.parent
        ref = subprocess.run(
            ["git", "rev-parse", "--verify", "origin/main"],
            cwd=repo,
            env=self.env,
            capture_output=True,
        )
        if ref.returncode:
            self.skipTest("origin/main is missing")
        original = subprocess.check_output(
            ["git", "show", "origin/main:scripts/check_plan_evidence.py"],
            cwd=repo,
            env=self.env,
        )
        main_path = self.root / "main_checker.py"
        main_path.write_bytes(original)
        main = load_checker(main_path)
        current = load_checker()

        def parse(checker, source):
            try:
                plan = checker.parse_plan(source)
                return plan, checker.done_when(plan[4])
            except ValueError as error:
                return str(error)

        def report(path):
            result = subprocess.run(
                [sys.executable, "-I", path, "--report", PLAN17, "--base", self.base],
                cwd=self.root,
                env=self.env,
                capture_output=True,
            )
            return result.returncode, result.stdout, result.stderr

        for name, source in self.fixtures().items():
            with self.subTest(name=name):
                self.assertEqual(parse(current, source), parse(main, source))
                self.write(PLAN17, source)
                self.assertEqual(report(CHECKER), report(main_path))


class Report(GateCase):
    def setUp(self):
        super().setUp()
        self.plan = (
            plan17(self.plan)
            .replace(
                "\n---\n## Done when",
                f"\nfiles:\n  - {PLAN17}\n  - code  # the code\n  - two words\n---\n## Done when",
            )
            .replace("## Evidence", "## Deviations\n\n- Step 1: x\n\n## Evidence")
            .replace(
                "- codex r1: not obtained (unavailable)",
                "- codex r1: not obtained (unavailable)\n- codex r2: 2 findings\n"
                "- codex r2 F1 rename => rejected: x\n- codex r2 F2 later => deferred: #7",
            )
        )
        self.write(f"intent/{SLUG17}.md", INTENT17)
        self.write(f"spec/{SLUG17}.md", SPEC17)
        self.start = self.record(code=False, path=PLAN17)
        self.write("code", "implementation")
        self.write("extra", "undeclared")
        self.write("two words", "declared")
        self.write(
            f"spec/{SLUG17}.md", SPEC17 + "\nedited\n"
        )  # own artifact: not a gap
        self.commit()

    def report(self, source=None):
        if source is not None:
            self.write(PLAN17, source)
        return self.cli(0, "--report", PLAN17, "--base", self.start)

    def test_report_sections(self):
        out = self.report()
        self.assertIn(f"{SLUG17} (base {self.start})", out.splitlines()[0])
        for row in [
            f"| 1 | light | done | code; {RESULT} |  |  |",
            f"| 2 | standard | done |  |  | {self.base[:10]} |",
            f"| 3 | heavy | done | code | {RED} |  |",
            "| O1 a | proven |",
            "| O2 b | after merge |",
            "- not declared: `extra`",
            "- Step 1: x",
            "- codex r2 F1 rename => rejected: x",
            "- codex r2 F2 later => deferred: #7",
        ]:
            self.assertIn(row, out)
        self.assertNotIn("not declared: `code`", out)
        self.assertNotIn("`two`", out)  # a path with a space stays one path

    def test_report_gaps(self):
        gaps = lambda source=None: self.report(source).strip().splitlines()[-1]  # noqa: E731
        self.assertEqual(gaps(), "Gaps: 2")  # extra + the deferred finding
        self.assertEqual(
            gaps(self.plan.replace(f"- 2: {self.base[:10]}\n", "")), "Gaps: 3"
        )
        self.assertEqual(gaps(self.plan.replace("- O1: code\n", "")), "Gaps: 3")
        self.assertEqual(
            gaps(self.plan.replace("  - code  # the code", "  - code\n  - extra")),
            "Gaps: 1",
        )

    def test_report_errors(self):
        self.write(PLAN, TEMPLATE.replace("COMMIT", self.base[:10]))
        self.assertIn(
            "## Done when\n\nNone (no Done when table).",
            self.cli(0, "--report", PLAN, "--base", self.start),
        )
        self.write(PLAN17, "no frontmatter\n")
        self.assertIn(
            "missing frontmatter", self.cli(2, "--report", PLAN17, "--base", self.start)
        )


class PostMerge(GateCase):
    ROWS = """| Outcome | Proven by | When |
|---|---|---|
| O1 a | t | pre-merge |
| O2 pass | `cmd: echo one; echo two` | post-merge |
| O3 fail | `cmd: echo hi; false` | post-merge |
| O4 busy | `cmd: exit 75` | post-merge |
| O5 slow | `cmd: sleep 5` | post-merge |
| O6 remote | `cmd@h: echo 'a b'; exit 3` | post-merge |
| O7 owner | the owner checks | post-merge |"""

    def setUp(self):
        super().setUp()
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        self.log = self.root / "fake.log"
        # The fake ssh drops its options, -- and the host, then runs the rest like a remote shell would.
        self.fake(
            "ssh",
            'echo "ssh $*" >>"$LOG"\nwhile [ "$1" != -- ]; do shift; done\nshift 2\nexec sh -c "$*"',
        )
        self.env.update(PATH=f"{bin_dir}:{self.env['PATH']}", LOG=str(self.log))

    def fake(self, name, body):
        path = self.root / "bin" / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    def source(self, rows):
        return plan17(self.plan).replace(DONE, rows)

    def test_rows(self):
        old = os.environ.copy()
        os.environ.update(PATH=self.env["PATH"], LOG=str(self.log))
        try:
            lines, ok = load_checker().post_merge(self.source(self.ROWS), timeout=1)
        finally:
            os.environ.clear()
            os.environ.update(old)
        self.assertFalse(ok)
        self.assertEqual(
            lines,
            [
                "- [x] O2 pass — `echo one; echo two` → exit 0: two",
                "- [ ] O3 fail — `echo hi; false` → exit 1: hi",
                "- [ ] O4 busy — `exit 75` → unknown (exit 75)",
                "- [ ] O5 slow — `sleep 5` → unknown (timeout)",
                "- [ ] O6 remote — `echo 'a b'; exit 3` on h → exit 3: a b",
                "- [ ] O7 owner — manual: the owner checks",
            ],
        )
        self.assertIn("ssh -o BatchMode=yes -- h bash -c", self.log.read_text())

    def test_cli(self):
        rows = (
            "| Outcome | Proven by | When |\n|---|---|---|\n| O1 a | `cmd: true` | post-merge |\n"
            "| O2 b | t | pre-merge |"
        )
        self.record(self.source(rows), code=False, path=PLAN17)
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")
        marker = self.root / "marker"
        self.write(
            PLAN17, self.source(rows.replace("`cmd: true`", f"`cmd: touch {marker}`"))
        )
        self.fake("gh", 'echo "gh $*" >>"$LOG"\ncat >>"$LOG"')
        out = self.cli(0, "--post-merge", PLAN17, "--tick", "9")
        self.assertEqual(out, "- [x] O1 a — `true` → exit 0: \n")
        self.assertEqual(
            self.log.read_text(), "gh issue comment 9 --body-file -\n" + out
        )
        self.assertFalse(marker.exists(), "a working-tree edit ran")
        self.fake("gh", "exit 1")
        self.cli(2, "--post-merge", PLAN17, "--tick", "9")

    def test_unchecked_and_stderr(self):
        marker = self.root / "marker"
        rows = (
            f"| Outcome | Proven by | When |\n|---|---|---|\nO1 stray | `cmd: touch {marker}` | post-merge |\n"
            "| O2 err | `cmd: echo diagnostic >&2; exit 3` | post-merge |"
        )
        lines, ok = load_checker().post_merge(self.source(rows))
        self.assertFalse(marker.exists(), "a row the validator skipped ran")
        self.assertEqual(
            lines, ["- [ ] O2 err — `echo diagnostic >&2; exit 3` → exit 3: diagnostic"]
        )
        self.assertFalse(ok)

    def test_timeout_stops_children(self):
        marker = self.root / "late"
        rows = (
            "| Outcome | Proven by | When |\n|---|---|---|\n"
            f"| O1 slow | `cmd: (sleep 1; touch {marker}) ; true` | post-merge |"
        )
        lines, ok = load_checker().post_merge(self.source(rows), timeout=0.2)
        self.assertEqual(
            lines,
            [f"- [ ] O1 slow — `(sleep 1; touch {marker}) ; true` → unknown (timeout)"],
        )
        time.sleep(1.5)
        self.assertFalse(marker.exists(), "a timed-out check's child kept running")

    def test_malformed_runs_nothing(self):
        marker = self.root / "marker"
        rows = (
            f"| Outcome | Proven by | When |\n|---|---|---|\n| O1 a | `cmd: touch {marker}` | post-merge |\n"
            "| O2 b | t | someday |"
        )
        self.record(self.source(rows), code=False, path=PLAN17)
        self.cli(2, "--post-merge", PLAN17, "--base", "HEAD")
        self.assertFalse(marker.exists())


if __name__ == "__main__":
    unittest.main()
