// Plan progress: the focused pane's task plan, read through `plan-status` (a store copy of the checker from main).
import { View, div } from "gpui-kit";
import { v_flex } from "gpui-base";
import { focused, panes, spaces, exec, watchFolder, theme, checking, props, shared, setShared, openOverlay, closeOverlay, window } from "herdr";
import { panelRows, parseWorktrees, pickTask, lastTask, recentArgs, taskPlan, withTask, scanArgs, FRONT_STATUS, statusMap, issueOf, wantsReport, tickDue, sameRows } from "./rows.js";

const READ = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false"];

// find argv for each worktree's own task files only ([path, issue] pairs): pickTask ignores the rest, and a scan of
// every artifact in 42 worktrees returned 1.6 MB every 5 s, which herdr-app never frees (#3606, herdr-app#1953).
const DATE = "[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]";
const ownFiles = (args, pairs) => {
  const lit = (path) => path.replace(/[[\]*?\\]/g, "\\$&");  // the root is a literal path, not a pattern
  const pats = pairs.flatMap(([path, n], i) => [...(i ? ["-o"] : []), "-path", `${lit(path)}/*/${DATE}-${n}-*.md`]);
  args.splice(args.length - 2, 0, "(", ...pats, ")");  // before "-printf", fmt
  return args;
};

// The focused pane's folder and machine (null when local), as the reviewer mod finds them.
// The focus key: machine and folder of the focused pane, from app state only (no command).
const locKey = () => { const { cwd, on } = location(); return `${on}|${cwd}`; };

function location() {
  const space = spaces().find((s) => s.active), f = focused();
  const pane = f?.pane ? panes().find((p) => p.pane === f.pane) : null;
  const on = f?.pane === null ? (f.terminal?.includes("/") ? f.terminal.split("/")[0] : null) : space?.machine ?? null;
  return { cwd: pane?.cwd || f?.cwd || null, on };
}

export default class PlanProgress extends View {
  init(_props, cx) {
    if (props()?.report) return;  // the report dialog: render() shows props().report
    this.watched = null; this.cache = new Map(); this.byLoc = new Map(); this.tick = 0;
    if (!checking()) { this.refresh(cx); cx.timer.every(2500, (cx) => this.onTick(cx)); }
  }

  // Check focus every 2.5 s and fall back to a 30 s refresh to reduce idle work (#3646).
  onTick(cx) {
    if (window()?.visible === false) return;  // no timed work while the window is hidden (#3739)
    if (tickDue(++this.tick, locKey() !== this.loc)) this.refresh(cx);
  }

  refresh(cx) {
    const { cwd, on } = location(), seq = (this.seq = (this.seq ?? 0) + 1), key = `${on}|${cwd}`;
    if (key !== this.loc) { this.loc = key; this.tick = 0; }  // timer and watcher refreshes alike
    const show = (rows) => {
      if (seq === this.seq && !sameRows(this.byLoc.get(key), rows)) {
        this.byLoc.set(key, rows);
        cx.notify();
      }
    };
    // The right Plan panel (agent-plans, patched) shows this entry; null removes it (#4021).
    const publish = (entry) => {
      if (seq !== this.seq || checking()) return;
      const old = shared("plan.task"), next = withTask(old, key, entry);
      if (next !== old) setShared("plan.task", next);
    };
    const none = () => { publish(null); show(panelRows()); };
    if (on) this.unwatch();  // watchFolder is local only: a remote pane has the 30 s refresh
    if (!cwd) return none();
    // Runs on the pane's machine. A rejection there carries the machine's name: it can be the connection, a missing
    // program or a missing folder.
    const run = (cmd, args, opts = {}) => (on
      ? exec(cmd, args, { ...opts, on, timeout: 10_000 }).catch((e) => { throw `${on}: ${e?.message ?? e}`; })
      : exec(cmd, args, { ...opts, timeout: 10_000 }));
    const lenient = (e) => { if (on) throw e; return {}; };  // on a remote pane, empty output would read as "no plan"
    cx.spawn(async (cx) => {
      try {
        const git = (args) => run("git", [...READ, ...args], { cwd });
        const top = await git(["rev-parse", "--show-toplevel"]);
        if (top.code !== 0) return none();
        const br = (await git(["rev-parse", "--abbrev-ref", "HEAD"])).stdout.trim(), n = issueOf(br);
        // find exits 1 on a missing folder; its records still count.
        const scan = async (pairs, recent) =>
          (await run("find", ownFiles(scanArgs(pairs.map(([path]) => path), recent), pairs)).catch(lenient)).stdout ?? "";
        const now = Date.now() / 1000;
        const root0 = top.stdout.trim();
        let own = n ? { path: root0, branch: br, n } : null, task = null;
        if (!own) {
          // A pane on an unnumbered branch follows the newest task across the worktrees (last 7 days only).
          const wts = parseWorktrees((await git(["worktree", "list", "--porcelain", "-z"])).stdout).filter((w) => issueOf(w.branch));
          const pick = wts.length ? pickTask(wts, await scan(wts.map((w) => [w.path, issueOf(w.branch)]), true), now, null) : null;
          if (pick) own = { path: pick.path, branch: pick.branch, n: pick.n, followed: true };
          else task = lastTask(root0, br, (await run("find", recentArgs(root0, now)).catch(lenient)).stdout, now);
        }
        if (own) task = pickTask([], await scan([[own.path, own.n]], false), now, own);
        if (!task) return none();
        const root = task.path, plan = task.files.plan, found = Object.values(task.files).filter(Boolean);
        const st = await run("awk", [FRONT_STATUS, ...found]).catch(lenient);
        const byFile = statusMap(st.stdout);
        const stages = Object.fromEntries(Object.entries(task.files).map(([k, f]) => [k, f ? byFile.get(f) ?? "" : null]));
        if (!on && this.watched !== root && seq === this.seq) { this.watched = root; this.watch(root, cx); }
        if (!plan) { publish(taskPlan({ task, stages })); return show(panelRows({ task, stages })); }
        const cacheKey = `${on}\0${task.followed}\0${task.last}\0${plan}`;  // the header differs per kind of view
        if (this.cache.has(cacheKey)) show(this.cache.get(cacheKey));
        const status = await run("plan-status", [plan]).catch((e) => ({ error: e }));
        publish(taskPlan({ task, stages, status }));
        let parsed = null;
        try { parsed = JSON.parse(status.stdout ?? ""); } catch { /* panelRows shows the error */ }
        let gaps = null;
        if (wantsReport(parsed)) {
          // Every step done: the report's gap count, opened on click (plan-report runs git, so cwd is the worktree).
          const r = await run("plan-report", [plan], { cwd: root }).catch((e) => ({ error: e }));
          const g = r.stdout?.trimEnd().split("\n").pop().match(/^Gaps: (\d+)$/)?.[1];  // the report's last line
          gaps = g == null
            ? { kind: "msg", text: `report: ${String(r.error ?? r.stderr ?? "no output").slice(0, 60)}`, tone: "error" }
            : { kind: "gaps", text: `Gaps: ${g} — open report`, tone: g === "0" ? "dim" : "fg", report: r.stdout };
        }
        const rows = panelRows({ task, stages, status, gaps });
        this.cache.set(cacheKey, rows);
        show(rows);
      } catch (e) { publish(null); show([{ kind: "msg", text: String(e).slice(0, 60), tone: "error" }]); }
    });
  }

  // Cancel the old task's watch: left waiting, each focus change held a host task slot until the app ran out (#3606).
  unwatch() { this.watchId = this.watched = null; this.pending?.cancel(); }

  watch(root, cx) {
    this.pending?.cancel();
    const me = (this.watchId = {});  // a late cancellation of an older watch must not touch this one
    cx.spawn(async (cx) => {
      try {
        while (this.watchId === me) { this.pending = watchFolder(`${root}/plan`); await this.pending; if (this.watchId === me) this.refresh(cx); }
      } catch { if (this.watchId === me) this.watched = null; }
    });
  }

  render() {
    const t = theme(), tone = { fg: t.foreground, dim: t.dim, error: t.ansi1 };
    if (props()?.report) {
      return v_flex().id("plan-report").size_full().min_h(0).p(12).gap(2).text_size(12).bg(t.background).text_color(t.foreground)
        .child(div().id("plan-report-close").cursor_pointer().text_color(t.dim).on_click(() => closeOverlay(props().overlay)).child("✕ close"))
        .child(v_flex().id("plan-report-body").flex_1().min_h(0).overflow_y_scrollbar()
          .children(props().report.split("\n").map((line, i) => div().id(`report-${i}`).child(line || " "))));
    }
    const open = (r) => () => openOverlay({ mod: "plan-progress", kind: "dialog", width: 760, height: 560, props: { report: r.report } });
    return v_flex().id("plan-progress").size_full().min_h(0).overflow_y_scrollbar().p(8).gap(3).text_size(12)
      .children((this.byLoc.get(locKey()) ?? []).map((r, i) => div().id(`plan-row-${i}`).truncate().text_color(tone[r.tone]).when(r.kind === "head", (el) => el.font_semibold())
        .when(r.kind === "gaps", (el) => el.cursor_pointer().on_click(open(r))).child(r.text)));
  }
}
