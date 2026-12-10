// Pure: GitHub CLI JSON → display rows and completion notifications.
const QUEUED = new Set(["queued", "waiting", "requested", "pending"]);
const isActive = (status) => status === "in_progress" || QUEUED.has(status);
const clip = (s, n = 60) => (s.length > n ? `${s.slice(0, n - 1)}…` : s);

export function ghTarget(originUrl) {
  const match = originUrl?.trim().match(/^(?:https:\/\/(?:[^@\/\s]+@)?github\.com\/|(?:ssh:\/\/)?git@github\.com[:\/])([\w-]+)\/([\w.-]+?)(?:\.git)?\/?$/i);
  if (!match || match[2] === "." || match[2] === "..") return null;
  return { owner: match[1], repo: match[2] };
}

export function markOf(status, conclusion) {
  if (status === "in_progress") return "●";
  if (QUEUED.has(status)) return "◌";
  switch (conclusion) {
    case "success": return "✓";
    case "failure":
    case "timed_out":
    case "startup_failure": return "✗";
    case "cancelled": return "⊘";
    case "skipped":
    case "neutral":
    case "stale": return "·";
    default: return "?";
  }
}

// now is milliseconds since the epoch (Date.now()).
export function ageOf(iso, now) {
  const minutes = Math.max(0, Math.floor((now - Date.parse(iso)) / 60000));
  if (!Number.isFinite(minutes)) return "—";
  if (minutes < 60) return `${minutes}m`;
  if (minutes < 1440) return `${Math.floor(minutes / 60)}h`;
  return `${Math.floor(minutes / 1440)}d`;
}

// jobs maps each databaseId to the `gh run view --json jobs` response.
export function runRows({ branchRuns, recentRuns, jobs = new Map(), branch, now }) {
  const rows = [], shown = new Set();
  function addSection(title, runs, recent) {
    rows.push({ kind: "section", text: title });
    for (const run of runs) {
      const id = run.databaseId;
      if (shown.has(id) || (recent && branch && run.headBranch === branch)) continue;
      shown.add(id);
      const mark = markOf(run.status, run.conclusion);
      const branchText = recent ? ` · ${run.headBranch}` : "";
      const text = `${mark} ${run.workflowName} · ${clip(run.displayTitle)}${branchText} · ${ageOf(run.createdAt, now)}`;
      rows.push({ kind: "run", text, id, url: run.url, failed: mark === "✗" });
      if (!isActive(run.status)) continue;
      for (const job of jobs.get(id)?.jobs ?? []) {
        const steps = job.steps ?? [];
        const done = steps.filter((step) => step.status === "completed").length;
        const progress = job.status === "in_progress" ? ` · steps ${done}/${steps.length}` : "";
        rows.push({ kind: "job", text: `  ${markOf(job.status, job.conclusion)} ${job.name}${progress}` });
      }
    }
  }
  if (branch) addSection("This branch", branchRuns, false);
  addSection("Recent", recentRuns, true);
  return rows;
}

export function active(runs) {
  return runs.filter((run) => isActive(run.status))
    .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt)).slice(0, 3);
}

export function intervalOf({ anyActive, hidden }) {
  if (hidden) return 300000;
  return anyActive ? 10000 : 60000;
}

export function finished(seen, runs, branch) {
  const next = new Map(seen), observed = new Set(), notes = [];
  for (const { databaseId: id, headBranch, status, conclusion, workflowName, displayTitle } of runs) {
    if (observed.has(id)) continue;
    observed.add(id);
    next.set(id, status);
    if (!branch || headBranch !== branch || status !== "completed" || !isActive(seen.get(id))) continue;
    const passed = conclusion === "success";
    notes.push({ title: passed ? `✓ ${workflowName} passed` : `✗ ${workflowName} failed`,
      body: `${branch}\n${displayTitle}`, level: passed ? "info" : "error", timeout: 8000 });
  }
  return { seen: next, notes };
}

export function logTail(text, n = 40) {
  if (n <= 0) return "";
  const lines = text.split(/\r?\n/);
  if (lines.at(-1) === "") lines.pop();
  return lines.slice(-n).join("\n");
}

export function messageOf({ remote, gitError, notGitHub, ghStderr, empty } = {}) {
  if (remote) return "no runs (remote pane)";
  if (gitError) return "not a git repository";
  if (notGitHub) return "not a GitHub repository";
  if (/\bgh auth login\b/.test(ghStderr ?? "")) return "gh is not logged in — run gh auth login";
  const line = ghStderr?.trim().split(/\r?\n/, 1)[0];
  if (line) return `gh: ${line}`;
  return empty ? "no workflow runs" : null;
}
