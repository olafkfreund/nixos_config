// node test.mjs: fixtures for rows.js (#3588). Not loaded by the app.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, utimesSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseWorktrees, pickTask, scanArgs, FRONT_STATUS, statusMap, stageOf, leftOf, panelRows, issueOf, rowsOf, wantsReport, tickDue, sameRows } from "./rows.js";

const now = 1_800_000_000, day = 86400;
const rec = (t, p) => `${t} ${p}\0`;

assert.equal(tickDue(11, false), false);
assert.equal(tickDue(12, false), true);
assert.equal(tickDue(1, true), true);
assert.equal(sameRows(undefined, panelRows()), false);
assert.equal(sameRows(panelRows(), panelRows()), true);
assert.equal(sameRows(panelRows(), panelRows({ remote: true })), false);

// parseWorktrees
const wts = parseWorktrees(["worktree /r", "HEAD a", "branch refs/heads/main", "", "worktree /r-1", "HEAD b",
  "branch refs/heads/feat/1-x", "", "worktree /r 2", "HEAD c", "branch refs/heads/fix/2-y", "", "worktree /r-d",
  "HEAD d", "detached", "", "worktree /r-12", "HEAD e", "branch refs/heads/feat/12-z", "", ""].join("\0"));
assert.deepEqual(wts.map((w) => [w.path, w.branch]),
  [["/r", "main"], ["/r-1", "feat/1-x"], ["/r 2", "fix/2-y"], ["/r-d", null], ["/r-12", "feat/12-z"]]);
assert.equal(issueOf("main"), null);

// pickTask: the newer numbered worktree wins; main and detached ignored; another issue's file ignored
const scan = rec(now - 100, "/r/plan/2026-12-01-9-main.md") + rec(now - 50, "/r-1/plan/2026-12-01-1-x.md")
  + rec(now - 10, "/r 2/intent/2026-12-02-2-y.md") + rec(now - 5, "/r 2/plan/2026-12-02-7-other.md")
  + rec(now - 1, "/r-d/plan/2026-12-02-3-d.md");
let t = pickTask(wts, scan, now, null);
assert.equal(t.path, "/r 2"); assert.equal(t.n, "2"); assert.equal(t.followed, true);
assert.deepEqual(t.files, { intent: "/r 2/intent/2026-12-02-2-y.md", spec: null, plan: null });
// 12 never matches a December date of another issue
t = pickTask(wts, rec(now, "/r-12/plan/2026-12-10-3588-x.md"), now, null);
assert.equal(t, null);
t = pickTask(wts, rec(now, "/r-12/plan/2026-12-10-12-z.md"), now, null);
assert.equal(t.n, "12");
// 8 days old → null
assert.equal(pickTask(wts, rec(now - 8 * day, "/r-1/plan/2026-12-01-1-x.md"), now, null), null);
// own wins over a newer task and ignores age; newest per stage
const own = { path: "/r-1", branch: "feat/1-x", n: "1" };
t = pickTask(wts, rec(now - 30 * day, "/r-1/plan/2026-11-01-1-x.md") + rec(now - 20 * day, "/r-1/plan/2026-11-02-1-x2.md")
  + rec(now - 40 * day, "/r-1/plan/2026-11-03-1-x3.md") + rec(now, "/r 2/intent/2026-12-02-2-y.md"), now, own);
assert.equal(t.path, "/r-1"); assert.equal(t.followed, false); assert.equal(t.files.plan, "/r-1/plan/2026-11-02-1-x2.md");
assert.equal(pickTask(wts, "", now, own), null);

// stageOf
assert.equal(stageOf({ intent: "approved", spec: "draft", plan: null }).text, "intent ✓ · spec draft · plan —");
assert.equal(stageOf({}).text, "intent — · spec — · plan —");
assert.equal(stageOf({ plan: "approved" }).text, "plan ✓");

// leftOf
const status = { plan: "plan/2026-12-10-1-x.md", steps: [{ n: 1, text: "a", state: "done" },
  { n: 2, text: "b", state: "in-progress" }, { n: 3, text: "c", state: "left" }],
  outcomes: [{ id: "O1", text: "x", when: "pre-merge", evidence: ["y"] }, { id: "O2", text: "x", when: "pre-merge", evidence: [] },
    { id: "O3", text: "x", when: "post-merge", evidence: ["z"] }, { id: "O4", text: "x", when: "post-merge", evidence: [] }] };
assert.equal(leftOf(status).text, "left: 2 of 3 steps · 1 outcome before merge · 2 after merge");
const doneAll = { steps: [{ state: "done" }], outcomes: [{ when: "pre-merge", evidence: ["e"] }, { when: "post-merge", evidence: [] }] };
assert.equal(leftOf(doneAll).text, "left: nothing before merge · 1 after merge");

// Loose plan-status results (#3592): unknown counts never read as "nothing before merge".
assert.equal(leftOf({ steps: null, outcomes: [] }).text, "left: steps unknown · 0 outcomes before merge · 0 after merge");
assert.equal(leftOf({ steps: [{ state: "unknown" }], outcomes: [] }).text, "left: steps unknown · 0 outcomes before merge · 0 after merge");
assert.equal(leftOf({ steps: [{ state: "done" }], outcomes: [], skipped: ["steps"] }).text,
  "left: steps unknown · 0 outcomes before merge · 0 after merge");
assert.equal(leftOf({ steps: [{ state: "done" }], outcomes: null }).text, "left: 0 of 1 steps · outcomes unknown");
const loose = { plan: "plan/2026-12-10-9-x.md", strict: false, skipped: ["reviewers", "tiers"],
  steps: [{ n: 1, text: "a", state: "unknown" }], outcomes: null };
assert.deepEqual(rowsOf({ stdout: JSON.stringify(loose) }).map((r) => [r.kind, r.text]),
  [["head", "2026-12-10-9-x"], ["msg", "skipped: reviewers, tiers"], ["step", "? 1 a"]]);
assert.deepEqual(rowsOf({ stdout: JSON.stringify({ ...loose, skipped: [], steps: null }) }).map((r) => r.text),
  ["2026-12-10-9-x", "steps could not be read"]);
// plan-report only for a strict, all-done plan.
const allDone = { steps: [{ state: "done" }], outcomes: [] };
assert.equal(wantsReport({ ...allDone, strict: true }), true);
assert.equal(wantsReport({ ...allDone, strict: false }), false);
assert.equal(wantsReport({ steps: [{ state: "done" }, { state: "left" }], strict: true }), false);
assert.equal(wantsReport({ steps: null, strict: true }), false);
assert.equal(wantsReport(null), false);

// panelRows: remote, none, intent only, followed with plan, plan-status error
assert.deepEqual(panelRows({ remote: true }).map((r) => r.text), ["no plan (remote pane)"]);
assert.deepEqual(panelRows({}).map((r) => r.text), ["no plan for this pane"]);
const intentOnly = { branch: "fix/2-y", followed: true, files: { intent: "/r 2/intent/2026-12-02-2-y.md", spec: null, plan: null } };
assert.deepEqual(panelRows({ task: intentOnly, stages: { intent: "draft" } }).map((r) => r.text),
  ["following fix/2-y", "intent draft · spec — · plan —"]);
assert.deepEqual(panelRows({ task: { ...intentOnly, followed: false }, stages: {} }).map((r) => [r.kind, r.text])[0], ["head", "fix/2-y"]);
const withPlan = { branch: "feat/1-x", followed: false, files: { intent: "i", spec: "s", plan: "/r-1/plan/2026-12-10-1-x.md" } };
const rows = panelRows({ task: withPlan, stages: { intent: "approved", spec: "approved", plan: "approved" },
  status: { code: 0, stdout: JSON.stringify(status) }, gaps: { kind: "gaps", text: "Gaps: 0 — open report", tone: "dim" } });
assert.deepEqual(rows.map((r) => r.kind), ["head", "stage", "left", "step", "step", "step", "outcome", "outcome", "outcome", "outcome", "gaps"]);
assert.equal(rows[0].text, "2026-12-10-1-x");
const err = panelRows({ task: withPlan, stages: {}, status: { code: 1, stdout: "", stderr: "boom" } });
assert.deepEqual(err.map((r) => [r.kind, r.text]).slice(2), [["msg", "boom"]]);

// command level: find over a root with a space and no spec/; awk reads only the opening frontmatter
const dir = mkdtempSync(join(tmpdir(), "plan-progress-"));
try {
  const root = join(dir, "work\ttree");
  for (const d of ["intent", "plan", "docs"]) mkdirSync(join(root, d), { recursive: true });
  const fm = (st) => `---\nstatus: ${st}\nissue: 5\n---\n\n# x\n`;
  writeFileSync(join(root, "intent/2026-12-01-5-a.md"), fm("approved"));
  writeFileSync(join(root, "plan/2026-12-01-5-a.md"), "# no frontmatter\n\nstatus: approved\n");
  writeFileSync(join(root, "docs/2026-12-01-5-a.md"), fm("draft"));
  mkdirSync(join(root, "spec/2026-12-01-5-dir.md"), { recursive: true });  // a directory never counts
  const old = join(root, "plan/2026-01-01-5-old.md");
  writeFileSync(old, fm("draft")); utimesSync(old, now / 1000, now / 1000);  // far in the past
  const out = (recent) => execFileSync("find", [...scanArgs([root, join(dir, "missing")], recent)].slice(0), { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
  let all;
  try { all = out(false); } catch (e) { all = e.stdout; }  // the missing root makes find exit 1
  const paths = all.split("\0").filter(Boolean).map((r) => r.slice(r.indexOf(" ") + 1)).sort();
  assert.deepEqual(paths, [join(root, "intent/2026-12-01-5-a.md"), join(root, "plan/2026-01-01-5-old.md"), join(root, "plan/2026-12-01-5-a.md")]);
  let recent;
  try { recent = out(true); } catch (e) { recent = e.stdout; }
  assert.ok(!recent.includes("5-old"));
  const task = pickTask([], all, Date.now() / 1000, { path: root, branch: "feat/5-a", n: "5" });
  assert.equal(task.files.plan, join(root, "plan/2026-12-01-5-a.md"));
  assert.equal(task.files.spec, null);
  const st = execFileSync("awk", [FRONT_STATUS, task.files.intent, task.files.plan], { encoding: "utf8" });
  assert.deepEqual([...statusMap(st)], [[task.files.intent, "approved"]]);
} finally { rmSync(dir, { recursive: true, force: true }); }

console.log("ok");
