// Plan progress: the focused pane's task plan, read through `plan-status` (a store copy of the checker from main).
import { View, div } from "gpui-kit";
import { v_flex } from "gpui-base";
import { focused, panes, spaces, exec, watchFolder, theme, checking } from "herdr";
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
        const rows = rowsOf(await exec("plan-status", [plan]).catch((e) => ({ error: e })));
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
    return v_flex().id("plan-progress").size_full().min_h(0).overflow_y_scrollbar().p(8).gap(3).text_size(12)
      .children(this.rows.map((r, i) => div().id(`plan-row-${i}`).truncate().text_color(tone[r.tone]).when(r.kind === "head", (el) => el.font_semibold()).child(r.text)));
  }
}
