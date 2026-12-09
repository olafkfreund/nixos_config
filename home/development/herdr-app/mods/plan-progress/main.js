// Plan progress: the focused pane's task plan, read through `plan-status` (a store copy of the checker from main).
import { View, div } from "gpui-kit";
import { v_flex } from "gpui-base";
import { focused, panes, spaces, exec, watchFolder, theme, checking, props, openOverlay, closeOverlay } from "herdr";
import { rowsOf } from "./rows.js";

const READ = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false"];
const NO_PLAN = [{ kind: "msg", text: "no plan for this pane", tone: "dim" }];
const REMOTE = [{ kind: "msg", text: "no plan (remote pane)", tone: "dim" }];

// The focused pane's folder and machine (null when local), as the reviewer mod finds them.
function location() {
  const space = spaces().find((s) => s.active), f = focused();
  const pane = f?.pane ? panes().find((p) => p.pane === f.pane) : null;
  const on = f?.pane === null ? (f.terminal?.includes("/") ? f.terminal.split("/")[0] : null) : space?.machine ?? null;
  return { cwd: pane?.cwd || f?.cwd || null, on };
}

export default class PlanProgress extends View {
  init(_props, cx) {
    if (props()?.report) return;  // the report dialog: render() shows props().report
    this.rows = NO_PLAN; this.key = null; this.watched = null; this.cache = new Map();
    if (!checking()) { this.refresh(cx); cx.timer.every(5000, (cx) => this.refresh(cx)); }
  }

  refresh(cx) {
    const { cwd, on } = location(), seq = (this.seq = (this.seq ?? 0) + 1);
    const show = (rows) => { if (seq === this.seq) { this.rows = rows; cx.notify(); } };
    if (on) return show(REMOTE);
    if (!cwd) return show(NO_PLAN);
    cx.spawn(async (cx) => {
      try {
        const git = (args) => exec("git", [...READ, ...args], { cwd });
        const top = await git(["rev-parse", "--show-toplevel"]), br = await git(["rev-parse", "--abbrev-ref", "HEAD"]);
        const n = br.stdout.match(/\d+/)?.[0], root = top.stdout.trim();
        const found = top.code === 0 && n ? await exec("sh", ["-c", 'ls -1 "$1"/plan/*-"$2"-*.md 2>/dev/null | sort | tail -n 1', "sh", root, n]) : null;
        const plan = found?.stdout.trim();
        if (!plan) return show(NO_PLAN);
        if (this.watched !== root) { this.watched = root; this.watch(root, cx); }
        if (this.cache.has(root)) show(this.cache.get(root));
        const status = await exec("plan-status", [plan]).catch((e) => ({ error: e }));
        const rows = rowsOf(status);
        let steps = [];
        try { steps = JSON.parse(status.stdout ?? "").steps ?? []; } catch { /* rowsOf already shows the error */ }
        if (steps.length && steps.every((st) => st.state === "done")) {
          // Every step done: the report's gap count, opened on click (plan-report runs git, so cwd is the worktree).
          const r = await exec("plan-report", [plan], { cwd: root }).catch((e) => ({ error: e }));
          const gaps = r.stdout?.trimEnd().split("\n").pop().match(/^Gaps: (\d+)$/)?.[1];  // the report's last line
          rows.push(gaps == null
            ? { kind: "msg", text: `report: ${String(r.error ?? r.stderr ?? "no output").slice(0, 60)}`, tone: "error" }
            : { kind: "gaps", text: `Gaps: ${gaps} — open report`, tone: gaps === "0" ? "dim" : "fg", report: r.stdout });
        }
        this.cache.set(root, rows);
        show(rows);
      } catch (e) { show(rowsOf({ error: e })); }
    });
  }

  watch(root, cx) {
    cx.spawn(async (cx) => {
      try { while (this.watched === root) { await watchFolder(`${root}/plan`); this.refresh(cx); } } catch { this.watched = null; }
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
      .children(this.rows.map((r, i) => div().id(`plan-row-${i}`).truncate().text_color(tone[r.tone]).when(r.kind === "head", (el) => el.font_semibold())
        .when(r.kind === "gaps", (el) => el.cursor_pointer().on_click(open(r))).child(r.text)));
  }
}
