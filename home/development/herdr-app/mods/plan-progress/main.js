// Plan progress: the focused pane's task plan, read through `plan-status` (a store copy of the checker from main).
import { View, div } from "gpui-kit";
import { v_flex } from "gpui-base";
import { focused, panes, exec, watchFolder, theme, checking } from "herdr";
import { rowsOf } from "./rows.js";

const READ = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false"];
const NO_PLAN = [{ kind: "msg", text: "no plan for this pane", tone: "dim" }];

export default class PlanProgress extends View {
  init(_props, cx) {
    this.rows = NO_PLAN; this.key = null; this.watched = null; this.cache = new Map();
    if (!checking()) { this.refresh(cx); cx.timer.every(5000, (cx) => this.refresh(cx)); }
  }

  refresh(cx) {
    const f = focused(), cwd = (f?.pane ? panes().find((p) => p.pane === f.pane)?.cwd : null) || f?.cwd;
    if (!cwd || this.busy) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      try {
        const git = (args) => exec("git", [...READ, ...args], { cwd });
        const top = await git(["rev-parse", "--show-toplevel"]), br = await git(["rev-parse", "--abbrev-ref", "HEAD"]);
        const n = br.stdout.match(/\d+/)?.[0], root = top.stdout.trim();
        const found = top.code === 0 && n ? await exec("sh", ["-c", 'ls -1 "$1"/plan/*-"$2"-*.md 2>/dev/null | sort | tail -n 1', "sh", root, n]) : null;
        const plan = found?.stdout.trim();
        if (!plan) { this.rows = NO_PLAN; return; }
        if (this.watched !== root) { this.watched = root; this.watch(root, cx); }
        this.rows = this.cache.get(root) ?? this.rows;
        const r = await exec("plan-status", [plan]).catch((e) => ({ error: e }));
        this.cache.set(root, this.rows = rowsOf(r));
      } catch (e) { this.rows = rowsOf({ error: e }); }
      finally { this.busy = false; cx.notify(); }
    });
  }

  watch(root, cx) {
    cx.spawn(async (cx) => {
      try { while (this.watched === root) { await watchFolder(`${root}/plan`); this.refresh(cx); } } catch { this.watched = null; }
    });
  }

  render() {
    const t = theme(), tone = { fg: t.foreground, dim: t.dim, error: t.ansi1 };
    return v_flex().id("plan-progress").size_full().min_h(0).overflow_hidden().p(8).gap(3).text_size(12)
      .children(this.rows.map((r, i) => div().id(`plan-row-${i}`).truncate().text_color(tone[r.tone]).when(r.kind === "head", (el) => el.font_semibold()).child(r.text)));
  }
}
