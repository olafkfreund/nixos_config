// Pure: what `plan-status` printed (or how it failed) → display rows { kind, text, tone }.
const MARK = { done: "✓", "in-progress": "●", unknown: "?" };
const clip = (s, n = 60) => (s.length > n ? `${s.slice(0, n - 1)}…` : s);
const slugOf = (plan) => String(plan ?? "").split("/").pop().replace(/\.md$/, "");

export const tickDue = (tick, focusChanged) => focusChanged || tick % 12 === 0;
export const sameRows = (a, b) => a !== undefined && JSON.stringify(a) === JSON.stringify(b);

export function rowsOf(r) {
  // r is the exec result: { code, stdout, stderr }, or { error } when the command did not start.
  if (r.error) return [{ kind: "msg", text: clip(String(r.error)), tone: "error" }];
  let s;
  try { s = JSON.parse(r.stdout); } catch { return [{ kind: "msg", text: clip(r.stderr || "plan-status printed no JSON"), tone: "error" }]; }
  if (s.error) return [{ kind: "msg", text: clip(String(s.error)), tone: "error" }];
  const rows = [{ kind: "head", text: slugOf(s.plan), tone: "fg" }];
  if (s.skipped?.length) rows.push({ kind: "msg", text: clip(`skipped: ${s.skipped.join(", ")}`), tone: "dim" });
  if (s.steps === null) rows.push({ kind: "msg", text: "steps could not be read", tone: "dim" });
  for (const st of s.steps ?? []) rows.push({ kind: "step", text: `${MARK[st.state] ?? "○"} ${st.n} ${clip(st.text)}`, tone: st.state === "done" ? "dim" : "fg" });
  for (const o of s.outcomes ?? []) {
    // An early Evidence line never closes a post-merge outcome (check_plan_evidence.py does the same).
    const post = o.when === "post-merge";
    const state = post ? "after merge" : o.evidence?.length ? "✓" : "○";
    rows.push({ kind: "outcome", text: `${state} ${o.id} ${clip(o.text, 48)}`, tone: !post && o.evidence?.length ? "dim" : "fg" });
  }
  return rows;
}

// `git worktree list --porcelain -z` → [{ path, branch }]; branch is null when detached.
export function parseWorktrees(z) {
  const out = [];
  for (const f of String(z ?? "").split("\0")) {
    if (f.startsWith("worktree ")) out.push({ path: f.slice(9), branch: null });
    else if (f.startsWith("branch refs/heads/") && out.length) out[out.length - 1].branch = f.slice(18);
  }
  return out;
}

export const issueOf = (branch) => String(branch ?? "").match(/\d+/)?.[0] ?? null;

// find argv listing intent/spec/plan/*.md under each root as NUL-separated "<secs> <path>"; recent: last 7 days only.
export const scanArgs = (roots, recent) => [...roots, "-mindepth", "2", "-maxdepth", "2", "-type", "f",
  ...(recent ? ["-mmin", "-10080"] : []), "(", "-path", "*/intent/*.md", "-o", "-path", "*/spec/*.md", "-o", "-path", "*/plan/*.md", ")", "-printf", "%T@ %p\\0"];

const WEEK = 7 * 86400;

// The task to show: own ({ path, branch, n, followed? }) → that checkout at any age; else the numbered worktree with
// the newest task file, null past 7 days. files: the newest path per stage, or null.
export function pickTask(worktrees, scan, now, own) {
  const cands = own ? [own] : worktrees.map((w) => ({ ...w, n: issueOf(w.branch) })).filter((w) => w.n);
  const recs = String(scan ?? "").split("\0").filter(Boolean).map((r) => {
    const i = r.indexOf(" ");
    return { t: parseFloat(r.slice(0, i)), p: r.slice(i + 1) };
  });
  let best = null;
  for (const w of cands) {
    const re = new RegExp(`^(intent|spec|plan)/\\d{4}-\\d{2}-\\d{2}-${w.n}-[^/]*\\.md$`);
    const files = { intent: null, spec: null, plan: null }, times = {};
    let newest = -Infinity;
    for (const { t, p } of recs) {
      if (!p.startsWith(`${w.path}/`)) continue;
      const m = p.slice(w.path.length + 1).match(re);
      if (!m || (times[m[1]] ?? -Infinity) >= t) continue;
      files[m[1]] = p; times[m[1]] = t; newest = Math.max(newest, t);
    }
    if (newest > -Infinity && (!best || newest > best.newest))
      best = { path: w.path, branch: w.branch, n: w.n, followed: !!own?.followed || !own, files, newest };
  }
  if (!best || (!own && now - best.newest > WEEK)) return null;
  return best;
}

// The checkout's own last task (#4021), for a pane with no numbered worktree to follow. The file name's date decides,
// not the modification time: a pull gives many merged plans the same one. Today and the 6 days before, local time.
const lastDates = (now) => Array.from({ length: 7 }, (_, i) => {
  const d = new Date(now * 1000);
  d.setHours(12, 0, 0, 0); d.setDate(d.getDate() - i);  // noon, so a clock change never skips a day
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
});

export const recentArgs = (root, now) => [root, "-mindepth", "2", "-maxdepth", "2", "-type", "f", "(",
  ...lastDates(now).flatMap((d) => ["intent", "spec", "plan"].flatMap((k) => ["-o", "-path", `*/${k}/${d}-*.md`])).slice(1),
  ")", "-printf", "%T@ %p\\0"];

export function lastTask(root, branch, scan, now) {
  const dates = lastDates(now), tasks = new Map();
  for (const r of String(scan ?? "").split("\0")) {
    const i = r.indexOf(" "), p = r.slice(i + 1);
    const m = p.startsWith(`${root}/`) && p.slice(root.length + 1).match(/^(intent|spec|plan)\/(\d{4}-\d{2}-\d{2})-(\d+)-[^/]*\.md$/);
    if (!m || !dates.includes(m[2])) continue;
    const [, kind, date, n] = m;
    const t = tasks.get(n) ?? { path: root, branch, n, followed: false, last: true, files: { intent: null, spec: null, plan: null }, newest: 0, date: "" };
    if (!t.files[kind] || p > t.files[kind]) t.files[kind] = p;
    t.newest = Math.max(t.newest, parseFloat(r.slice(0, i)));
    if (date > t.date) t.date = date;
    tasks.set(n, t);
  }
  return [...tasks.values()].sort((a, b) => b.date.localeCompare(a.date) || b.n - a.n)[0] ?? null;
}

// awk program: NUL-separated "<file>" "<status>" pairs from each file's opening frontmatter only.
export const FRONT_STATUS = 'FNR == 1 { if ($0 != "---") nextfile; next } $0 == "---" { nextfile } ' +
  '/^status:/ { s = $0; sub(/^status:[ \\t]*/, "", s); printf "%s%c%s%c", FILENAME, 0, s, 0; nextfile }';

// FRONT_STATUS output → Map(file → status).
export function statusMap(out) {
  const f = String(out ?? "").split("\0"), m = new Map();
  for (let i = 0; i + 1 < f.length; i += 2) m.set(f[i], f[i + 1]);
  return m;
}

// A single-file plan (#3767) has no intent or spec: show the plan alone.
const kindsOf = (st) => (st.plan != null && st.intent == null && st.spec == null ? ["plan"] : ["intent", "spec", "plan"]);

export function stageOf(st) {
  const mark = (v) => (v == null ? "—" : v === "approved" ? "✓" : v || "?");
  return { kind: "stage", text: kindsOf(st).map((k) => `${k} ${mark(st[k])}`).join(" · "), tone: "fg" };
}

export function leftOf(s) {
  const steps = s.steps ?? [], outs = s.outcomes ?? [];
  const stepsKnown = s.steps !== null && !steps.some((st) => st.state === "unknown") && !s.skipped?.includes("steps");
  const outsKnown = s.outcomes !== null;
  const a = steps.filter((st) => st.state !== "done").length;
  const pre = outs.filter((o) => o.when !== "post-merge" && !o.evidence?.length).length;
  const post = outs.filter((o) => o.when === "post-merge").length;
  const after = outsKnown ? ` · ${post} after merge` : "";
  const text = stepsKnown && outsKnown && a === 0 && pre === 0
    ? `left: nothing before merge${after}`
    : `left: ${stepsKnown ? `${a} of ${steps.length} steps` : "steps unknown"} · ${
      outsKnown ? `${pre} outcome${pre === 1 ? "" : "s"} before merge` : "outcomes unknown"}${after}`;
  return { kind: "left", text, tone: "fg" };
}

// The same task for the right Plan panel, as an agent-plans plan (#4021): the stages, then the plan's steps.
const STEP = { done: "completed", "in-progress": "in_progress" };
const taskSlug = (f) => slugOf(f.plan ?? f.spec ?? f.intent);

export function taskPlan({ task, stages = {}, status }) {
  let s = null;
  try { s = JSON.parse(status?.stdout ?? ""); } catch { /* no plan yet, or plan-status failed: the stages alone */ }
  const steps = kindsOf(stages).map((k) => ({
    text: `${k[0].toUpperCase()}${k.slice(1)}${stages[k] && stages[k] !== "approved" ? ` (${stages[k]})` : ""}`,
    status: stages[k] == null ? "pending" : stages[k] === "approved" ? "completed" : "in_progress" }));
  for (const st of s?.steps ?? [])
    steps.push({ text: clip(`${st.n}. ${String(st.text).split("→ verify by")[0].trim()}`, 200), status: STEP[st.state] ?? "pending" });
  return { title: taskSlug(task.files), last: !!task.last, updated: Math.round(task.newest * 1000), steps };
}

// The shared map, location key → entry, with this key's entry set, or removed when null. The same map when unchanged.
export function withTask(map, key, entry) {
  const old = map?.[key];
  if (entry ? JSON.stringify(old) === JSON.stringify(entry) : !old) return map;
  const rest = Object.entries(map ?? {}).filter(([k]) => k !== key);
  return Object.fromEntries([...rest, ...(entry ? [[key, entry]] : [])].slice(-8));
}

// Run plan-report only for a plan the strict checker accepts and whose steps are all done.
export function wantsReport(s) {
  return s?.strict === true && Array.isArray(s.steps) && s.steps.length > 0 && s.steps.every((st) => st.state === "done");
}

// The whole panel. task: pickTask's or lastTask's result; stages: { intent, spec, plan } status values (null = missing);
// status: plan-status's exec result (absent without a plan); gaps: the report row or null.
export function panelRows({ task, stages, status, gaps } = {}) {
  if (!task) return [{ kind: "msg", text: "no plan for this pane", tone: "dim" }];
  const f = task.files, rows = [];
  // One header: the last task, the followed branch, else the plan's slug, else the branch.
  rows.push(task.last ? { kind: "msg", text: `last task · ${taskSlug(f)}`, tone: "dim" }
    : task.followed ? { kind: "msg", text: `following ${task.branch}`, tone: "dim" }
    : { kind: "head", text: f.plan ? slugOf(f.plan) : task.branch, tone: "fg" }, stageOf(stages ?? {}));
  if (!status) return rows;
  const r = rowsOf(status);
  if (r[0]?.kind !== "head") return [...rows, ...r];
  rows.push(leftOf(JSON.parse(status.stdout)), ...r.slice(1));
  if (gaps) rows.push(gaps);
  return rows;
}
