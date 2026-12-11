// node test.mjs: GitHub CLI fixtures for rows.js (#3601).
import { strict as assert } from "node:assert";
import {
  ghTarget, markOf, ageOf, runRows, active, intervalOf, finished, logTail, messageOf,
  durationOf, runHeader, jobBlocks, dialogOf, logsToFetch, shouldPoll,
} from "./rows.js";

const now = Date.parse("2026-12-10T12:00:00Z"), branch = "feat/3601-actions";
const ago = (minutes) => new Date(now - minutes * 60000).toISOString();
const run = (databaseId, fields = {}) => ({
  databaseId, workflowName: "CI", displayTitle: `Check ${databaseId}`, headBranch: branch,
  status: "completed", conclusion: "success", createdAt: ago(3), startedAt: ago(2), updatedAt: ago(1),
  url: `https://github.com/owner/repo/actions/runs/${databaseId}`, event: "push", ...fields,
});

// ghTarget
const target = { owner: "owner", repo: "some.repo" };
assert.deepEqual(ghTarget("https://github.com/owner/some.repo"), target);
assert.deepEqual(ghTarget("https://github.com/owner/some.repo.git\n"), target);
assert.deepEqual(ghTarget("git@github.com:owner/some.repo.git"), target);
assert.deepEqual(ghTarget("ssh://git@github.com/owner/some.repo.git"), target);
assert.deepEqual(ghTarget("https://user@github.com/owner/some.repo"), target);
for (const origin of ["", "https://gitlab.com/owner/repo", "git@github.example:owner/repo",
  "https://github.com.evil.example/owner/repo", "https://github.com/owner/repo/issues"]) {
  assert.equal(ghTarget(origin), null, origin);
}

// markOf and ageOf
for (const [status, mark] of [["in_progress", "●"], ["queued", "◌"], ["waiting", "◌"],
  ["requested", "◌"], ["pending", "◌"]]) {
  assert.equal(markOf(status, ""), mark, status);
}
for (const [conclusion, mark] of [["success", "✓"], ["failure", "✗"], ["timed_out", "✗"],
  ["startup_failure", "✗"], ["cancelled", "⊘"], ["skipped", "·"], ["neutral", "·"], ["stale", "·"]]) {
  assert.equal(markOf("completed", conclusion), mark, conclusion);
}
assert.equal(ageOf(ago(3), now), "3m");
assert.equal(ageOf(ago(120), now), "2h");
assert.equal(ageOf(ago(7200), now), "5d");
assert.equal(ageOf(ago(-1), now), "0m");

// runRows: only the other branch belongs in Recent, even with a sixth focused-branch run.
const running = run(1, { status: "in_progress", conclusion: "" });
const failed = run(2, { conclusion: "timed_out", displayTitle: "x".repeat(80) });
const other = run(7, { headBranch: "main", createdAt: ago(120) });
const branchRuns = [running, failed, run(3), run(4), run(5)];
const recentRuns = [...branchRuns, run(6), other, other];
const jobs = new Map([[1, { jobs: [
  { name: "Build", status: "completed", conclusion: "success", steps: [
    { status: "completed", conclusion: "success" },
  ] },
  { name: "Test", status: "in_progress", conclusion: "", steps: [
    { status: "completed", conclusion: "success" },
    { status: "completed", conclusion: "skipped" },
    { status: "in_progress", conclusion: "" },
    { status: "pending", conclusion: "" },
  ] },
  { name: "Publish", status: "queued", conclusion: "", steps: [] },
] }]]);
const rows = runRows({ branchRuns, recentRuns, jobs, branch, now });
assert.deepEqual(rows.map(({ kind }) => kind), ["section", "run", "job", "job", "job", "run", "run", "run", "run", "section", "run"]);
assert.deepEqual(rows.filter(({ kind }) => kind === "section").map(({ text }) => text), ["This branch", "Recent"]);
assert.deepEqual(rows.filter(({ kind }) => kind === "run").map(({ id }) => id), [1, 2, 3, 4, 5, 7]);
assert.deepEqual(rows[1], { kind: "run", id: 1, url: running.url, title: "Check 1", failed: false, text: "● CI · Check 1 · 3m" });
assert.deepEqual(rows.slice(2, 5).map(({ text }) => text), ["  ✓ Build", "  ● Test · steps 2/4", "  ◌ Publish"]);
assert.deepEqual(rows[5], { kind: "run", id: 2, url: failed.url, title: "x".repeat(80), failed: true, text: `✗ CI · ${"x".repeat(59)}… · 3m` });
assert.equal(rows.at(-1).text, "✓ CI · Check 7 · main · 2h");
const detached = runRows({ branchRuns, recentRuns, branch: "", now });
assert.deepEqual(detached.filter(({ kind }) => kind === "section").map(({ text }) => text), ["Recent"]);
assert.deepEqual(detached.filter(({ kind }) => kind === "run").map(({ id }) => id), [1, 2, 3, 4, 5, 6, 7]);

// active and intervalOf
const queued = run(8, { status: "queued", conclusion: "", createdAt: ago(2) });
const waiting = run(9, { status: "waiting", conclusion: "", createdAt: ago(4) });
const pending = run(10, { status: "pending", conclusion: "", createdAt: ago(5) });
assert.deepEqual(active([pending, running, other, waiting, queued]), [queued, running, waiting]);
assert.deepEqual(active([failed, other]), []);
assert.equal(intervalOf({ anyActive: true, hidden: false }), 10000);
assert.equal(intervalOf({ anyActive: false, hidden: false }), 60000);
assert.equal(intervalOf({ anyActive: true, hidden: true }), 300000);
assert.equal(intervalOf({ anyActive: false, hidden: true }), 300000);

// Viewer data
assert.equal(durationOf(ago(0.75), ago(0), now), "45s");
assert.equal(durationOf(ago(1.2), ago(0), now), "1m 12s");
assert.equal(durationOf(ago(63), ago(0), now), "1h 3m");
assert.equal(durationOf(ago(2), null, now), "2m 0s");
assert.equal(durationOf(null, ago(0), now), "");

assert.deepEqual(runHeader(run(3, { number: 12 }), now), {
  title: "Check 3", number: 12, state: "success", tone: "ok",
  meta: `CI · ${branch} · push · started 2m ago · took 1m 0s`,
});
for (const [sample, state, tone] of [
  [run(3, { conclusion: "failure" }), "failure", "bad"], [failed, "failure", "bad"],
  [run(3, { conclusion: "startup_failure" }), "failure", "bad"],
  [running, "running", "live"], [queued, "queued", "live"], [waiting, "queued", "live"],
  [run(3, { conclusion: "cancelled" }), "cancelled", "dim"],
  [run(3, { conclusion: "neutral" }), "neutral", "dim"],
  [run(3, { conclusion: "" }), "completed", "dim"],
]) {
  const header = runHeader(sample, now);
  assert.deepEqual([header.state, header.tone], [state, tone], `${sample.status}/${sample.conclusion}`);
}
assert.equal(runHeader(running, now).meta, `CI · ${branch} · push · started 2m ago · took 2m 0s`);
assert.equal(runHeader({ ...queued, startedAt: null }, now).meta, `CI · ${branch} · push`);

const runView = { jobs: [
  {
    databaseId: 101, name: "Build", status: "completed", conclusion: "failure", startedAt: ago(3), completedAt: ago(2),
    steps: [
      { number: 1, name: "Check out sources", status: "completed", conclusion: "success", startedAt: ago(3), completedAt: ago(2.75) },
      { number: 2, name: "Compile", status: "completed", conclusion: "failure", startedAt: ago(2.75), completedAt: ago(2) },
    ],
  },
  {
    databaseId: 102, name: "Test", status: "in_progress", conclusion: "", startedAt: ago(0.75), completedAt: "0001-01-01T00:00:00Z",
    steps: [
      { number: 1, name: "Run tests", status: "in_progress", conclusion: "", startedAt: ago(0.75), completedAt: "0001-01-01T00:00:00Z" },
    ],
  },
] };
const blocks = jobBlocks(runView.jobs, now);
assert.deepEqual(blocks, [
  { id: 101, mark: "✗", name: "Build", took: "1m 0s", failed: true, done: true, steps: [
    { mark: "✓", text: "1. Check out sources" }, { mark: "✗", text: "2. Compile" },
  ] },
  { id: 102, mark: "●", name: "Test", took: "45s", failed: false, done: false, steps: [
    { mark: "●", text: "1. Run tests" },
  ] },
]);

assert.deepEqual(dialogOf(rows[5], { repo: "owner/repo", root: "/repo" }), {
  mod: "actions", kind: "dialog", width: 0.86, height: 0.9,
  props: { run: { id: 2, repo: "owner/repo", root: "/repo", url: failed.url, title: "x".repeat(80) } },
});

const logBlocks = [...blocks, { id: 103, failed: false, done: true }, { id: 104, failed: true, done: false }];
const asked = new Set();
const firstLogs = logsToFetch(logBlocks, asked);
assert.deepEqual(firstLogs, [101]);
for (const id of firstLogs) asked.add(id);
assert.deepEqual(logsToFetch(logBlocks, asked), []);
const updatedBlocks = logBlocks.map((block) => block.id === 104 ? { ...block, done: true } : block);
const nextLogs = logsToFetch(updatedBlocks, asked);
assert.deepEqual(nextLogs, [104]);
for (const id of nextLogs) asked.add(id);
assert.deepEqual(logsToFetch(updatedBlocks, asked), []);

const poll = { run: running, loading: false, closed: false, lastEnd: now - 10000, now };
assert.equal(shouldPoll({ ...poll, run: null }), false);
assert.equal(shouldPoll({ ...poll, loading: true }), false);
assert.equal(shouldPoll({ ...poll, closed: true }), false);
assert.equal(shouldPoll({ ...poll, run: failed }), false);
assert.equal(shouldPoll({ ...poll, lastEnd: now - 9000 }), false);
assert.equal(shouldPoll(poll), true);
assert.equal(shouldPoll({ ...poll, run: queued }), true);

// finished: first sightings, other branches and later polls stay quiet.
const otherRunning = { ...other, status: "in_progress", conclusion: "" };
const first = finished(new Map(), [running, queued, otherRunning, run(3)], branch);
assert.deepEqual(first.notes, []);
assert.deepEqual(first.seen, new Map([[1, "in_progress"], [8, "queued"], [7, "in_progress"], [3, "completed"]]));
const completed = [run(1), { ...queued, status: "completed", conclusion: "failure" }, other, run(4)];
const transitioned = finished(first.seen, [...completed, completed[0]], branch);
assert.deepEqual(transitioned.notes, [
  { title: "✓ CI passed", body: `${branch}\nCheck 1`, level: "info", timeout: 8000 },
  { title: "✗ CI failed", body: `${branch}\nCheck 8`, level: "error", timeout: 8000 },
]);
assert.equal(first.seen.get(1), "in_progress");
assert.equal(transitioned.seen.get(7), "completed");
assert.equal(transitioned.seen.get(3), "completed");
assert.deepEqual(finished(transitioned.seen, completed, branch).notes, []);
assert.deepEqual(finished(first.seen, completed, "").notes, []);
assert.equal(finished(first.seen, [run(1, { conclusion: "cancelled" })], branch).notes[0].title, "✗ CI failed");

// logTail and messageOf
const lines = Array.from({ length: 100 }, (_, i) => `line ${i + 1}`);
assert.equal(logTail(`${lines.join("\n")}\n`), lines.slice(-40).join("\n"));
assert.equal(logTail(lines.join("\r\n"), 2), "line 99\nline 100");
assert.equal(logTail("  last line  \n\n"), "  last line  \n");
assert.equal(logTail("", 40), "");
assert.equal(messageOf({ remote: true }), "no runs (remote pane)");
assert.equal(messageOf({ gitError: true }), "not a git repository");
assert.equal(messageOf({ notGitHub: true }), "not a GitHub repository");
assert.equal(messageOf({ ghStderr: "To get started with GitHub CLI, please run:  gh auth login\nAlternatively, set a token." }),
  "gh is not logged in — run gh auth login");
assert.equal(messageOf({ empty: true }), "no workflow runs");
assert.equal(messageOf({ ghStderr: "HTTP 503: Service Unavailable\nMore details", empty: true }), "gh: HTTP 503: Service Unavailable");
assert.equal(messageOf({}), null);

console.log("ok");
