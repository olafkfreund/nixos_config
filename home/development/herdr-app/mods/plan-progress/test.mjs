// node test.mjs: fixtures for rows.js (#3588). Not loaded by the app.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, utimesSync, rmSync } from "node:fs";
import { registerHooks } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseWorktrees, pickTask, scanArgs, FRONT_STATUS, statusMap, stageOf, leftOf, panelRows, issueOf, rowsOf, wantsReport, tickDue, sameRows, recentArgs, lastTask, taskPlan, withTask } from "./rows.js";

const now = 1_800_000_000, day = 86400;
const rec = (t, p) => `${t} ${p}\0`;

assert.equal(tickDue(11, false), false);
assert.equal(tickDue(12, false), true);
assert.equal(tickDue(1, true), true);
assert.equal(sameRows(undefined, panelRows()), false);
assert.equal(sameRows(panelRows(), panelRows()), true);
assert.equal(sameRows(panelRows(), [{ kind: "msg", text: "x", tone: "dim" }]), false);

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

// panelRows: none, intent only, followed with plan, plan-status error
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

// lastTask (#4021): the file name's date decides, then the highest issue number; 7 calendar days, today included.
const dateOf = (ago) => {
  const d = new Date(now * 1000);
  d.setHours(12); d.setDate(d.getDate() - ago);
  return [d.getFullYear(), d.getMonth() + 1, d.getDate()].map((v) => String(v).padStart(2, "0")).join("-");
};
const last = (...recs) => lastTask("/r", "main", recs.map(([time, p]) => rec(time, `/r/${p}`)).join(""), now);
t = last([now, `plan/${dateOf(3)}-90-old.md`], [now - 9 * day, `plan/${dateOf(1)}-9-new.md`], [now - 1, `plan/${dateOf(1)}-10-tie.md`],
  [now - 2, `spec/${dateOf(1)}-10-tie.md`], [now - 3, `intent/${dateOf(1)}-10-tie.md`],
  [now, `intent/${dateOf(2)}-10-other.md`]);  // an older task of the same issue stays apart
assert.equal(t.n, "10"); assert.equal(t.last, true); assert.equal(t.newest, now - 1);
assert.deepEqual(t.files, { intent: `/r/intent/${dateOf(1)}-10-tie.md`, spec: `/r/spec/${dateOf(1)}-10-tie.md`, plan: `/r/plan/${dateOf(1)}-10-tie.md` });
assert.equal(last([now, `plan/${dateOf(6)}-1-x.md`]).n, "1");
assert.equal(last([now, `plan/${dateOf(7)}-1-x.md`]), null);
assert.equal(last([now, `plan/${dateOf(-1)}-1-x.md`]), null);
assert.equal(lastTask("/r", "main", "", now), null);
assert.equal(panelRows({ task: t, stages: {} })[0].text, `last task · ${dateOf(1)}-10-tie`);
const dir2 = mkdtempSync(join(tmpdir(), "plan progress-"));
try {
  mkdirSync(join(dir2, "plan")); mkdirSync(join(dir2, "docs"));
  for (const f of [`plan/${dateOf(0)}-7-a.md`, `plan/${dateOf(7)}-8-b.md`, `docs/${dateOf(0)}-9-c.md`]) writeFileSync(join(dir2, f), "x");
  const out = execFileSync("find", recentArgs(dir2, now), { encoding: "utf8" });
  assert.equal(out.split("\0").filter(Boolean).length, 1);
  assert.equal(lastTask(dir2, "main", out, now).files.plan, join(dir2, `plan/${dateOf(0)}-7-a.md`));
} finally { rmSync(dir2, { recursive: true, force: true }); }

// taskPlan: the right panel's entry
const threeSteps = [{ n: 1, text: "a → verify by `x`", state: "done" }, { n: 2, text: "b".repeat(300), state: "in-progress" }, { n: 3, text: "c", state: "unknown" }];
const entry = taskPlan({ task: { ...withPlan, newest: 5 }, stages: { intent: "approved", spec: "draft", plan: null },
  status: { stdout: JSON.stringify({ steps: threeSteps }) } });
assert.deepEqual(entry.steps.map((x) => [x.text.slice(0, 14), x.status]), [["Intent", "completed"], ["Spec (draft)", "in_progress"], ["Plan", "pending"],
  ["1. a", "completed"], ["2. bbbbbbbbbbb", "in_progress"], ["3. c", "pending"]]);
assert.equal(entry.steps[4].text.length, 200); assert.equal(entry.title, "2026-12-10-1-x");
assert.equal(entry.updated, 5000); assert.equal(entry.last, false);
assert.deepEqual(taskPlan({ task: { ...withPlan, newest: 5 }, stages: { plan: "approved" }, status: { error: "x" } }).steps, [{ text: "Plan", status: "completed" }]);

// withTask: two windows on two locations, one of them without a task
let map = withTask(undefined, "a", entry);
assert.equal(withTask(map, "a", { ...entry }), map);  // unchanged: nothing to publish
assert.equal(withTask(map, "b", null), map);
assert.equal(withTask(undefined, "b", null), undefined);
map = withTask(map, "b", { ...entry, title: "b" });
assert.deepEqual(Object.keys(map), ["a", "b"]);
assert.deepEqual(Object.keys(withTask(map, "a", null)), ["b"]);
for (let i = 0; i < 9; i++) map = withTask(map, `k${i}`, entry);
assert.equal(Object.keys(map).length, 8); assert.ok(!map.a && map.k8);

// The real refresh() with the app's modules stubbed: remote panes and the local watch
const H = (globalThis.H = { on: null, cwd: "/r", calls: [], watches: [], shared: {}, exec: null });
const stub = {
  herdr: `const H = globalThis.H;
    export const focused = () => ({ pane: "p", cwd: H.cwd }), panes = () => [], spaces = () => [{ active: true, machine: H.on }];
    export const exec = (cmd, args, opts = {}) => { H.calls.push({ cmd, on: opts.on ?? null, timeout: opts.timeout }); return H.exec(cmd, args, opts); };
    export const watchFolder = (path) => {
      let done; const p = new Promise((r) => { done = r; });
      p.path = path; p.fire = p.cancel = () => done([]); H.watches.push(p); return p; };
    export const shared = (k) => H.shared[k], setShared = (k, v) => { H.shared[k] = v; };
    export const theme = () => ({}), checking = () => false, props = () => null, openOverlay = () => {}, closeOverlay = () => {}, window = () => null;`,
  "gpui-kit": "export class View {} export const div = () => {};",
  "gpui-base": "export const v_flex = () => {};",
};
registerHooks({ resolve: (s, c, next) => (stub[s]
  ? { url: `data:text/javascript,${encodeURIComponent(stub[s])}`, format: "module", shortCircuit: true } : next(s, c)) });
const { default: PlanProgress } = await import("./main.js");
const settle = () => new Promise((r) => setTimeout(r, 20));
const cx = { notify() {}, spawn: (f) => { f(cx); }, timer: { every() {} } };
const planFile = "/r/plan/2026-12-01-5-a.md";
const answer = (branch, files, missing) => async (cmd, args) => {
  if (cmd === missing) throw new Error(`${cmd}: not found`);
  if (cmd === "git") return { code: 0, stdout: args.includes("--show-toplevel") ? "/r\n" : args.includes("--abbrev-ref") ? `${branch}\n` : "" };
  if (cmd === "find") return { code: 0, stdout: files.map((f) => rec(1, f)).join("") };
  if (cmd === "awk") return { code: 0, stdout: files.map((f) => `${f}\0approved\0`).join("") };
  return { code: 0, stdout: JSON.stringify({ plan: planFile, steps: [{ n: 1, text: "a", state: "left" }], outcomes: [] }) };
};
const view = new PlanProgress();
const textAt = (key) => view.byLoc.get(key)?.map((x) => x.text);
H.on = "box"; H.exec = answer("main", []);
view.init(null, cx); await settle();
assert.deepEqual(textAt("box|/r"), ["no plan for this pane"]);
assert.ok(H.calls.length && H.calls.every((c) => c.on === "box" && c.timeout === 10_000));
H.exec = async () => { throw new Error("connection refused"); };
view.refresh(cx); await settle();
assert.deepEqual(textAt("box|/r"), ["box: connection refused"]);
H.exec = answer("main", [], "find");  // the scan's own failure is not "no plan"
view.refresh(cx); await settle();
assert.deepEqual(textAt("box|/r"), ["box: find: not found"]);
H.exec = answer("feat/5-a", [planFile], "plan-status");
view.refresh(cx); await settle();
assert.equal(textAt("box|/r").at(-1), "box: plan-status: not found");
assert.equal(H.watches.length, 0);  // never a watch for a remote pane
// local → remote → local
H.exec = answer("feat/5-a", [planFile]);
H.on = null; view.refresh(cx); await settle();
assert.deepEqual(H.watches.map((w) => w.path), ["/r/plan"]);
assert.equal(H.shared["plan.task"]["null|/r"].steps.length, 2);
H.on = "box"; view.refresh(cx); await settle();
H.calls.length = 0; H.watches[0].fire(); await settle();
assert.equal(H.calls.length, 0);  // the late local event starts nothing on the remote machine
H.on = null; view.refresh(cx); await settle();
assert.equal(H.watches.length, 2);
H.calls.length = 0; H.watches[1].fire(); await settle();
assert.ok(H.calls.length > 0 && H.calls.every((c) => c.on === null && c.timeout === 10_000));
assert.deepEqual(Object.keys(H.shared["plan.task"]).sort(), ["box|/r", "null|/r"]);
// a machine that goes away takes its entry out of the right panel
H.on = "box"; H.exec = async () => { throw new Error("connection refused"); };
view.refresh(cx); await settle();
assert.deepEqual(Object.keys(H.shared["plan.task"]), ["null|/r"]);

console.log("ok");
