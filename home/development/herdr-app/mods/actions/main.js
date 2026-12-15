// Actions: GitHub Actions runs for the focused pane's repository, read through `gh` (read-only, #3601).
import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { focused, panes, spaces, exec, theme, checking, props, openOverlay, notify, layout, window } from "herdr";
import { ghTarget, runRows, active, intervalOf, finished, messageOf, dialogOf } from "./rows.js";
import { RunViewer } from "./viewer.js";

const READ = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false"];
const FIELDS = "databaseId,workflowName,displayTitle,headBranch,status,conclusion,createdAt,startedAt,updatedAt,url,event";

// The focused pane's folder and machine (null when local), from app state only, as plan-progress finds them.
function location() {
  const space = spaces().find((s) => s.active), f = focused();
  const pane = f?.pane ? panes().find((p) => p.pane === f.pane) : null;
  const on = f?.pane === null ? (f.terminal?.includes("/") ? f.terminal.split("/")[0] : null) : space?.machine ?? null;
  return { cwd: pane?.cwd || f?.cwd || null, on };
}
const locKey = () => { const { cwd, on } = location(); return `${on}|${cwd}`; };

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) { const found = find(child, id); if (found) return found; }
  return null;
}

// Shown only while the side panel is open on the actions block: this mod lives nowhere else.
function visible() {
  const root = layout(), panel = find(root, "panel"), body = find(root, "panel-body");
  return !!panel && !!body && !panel.hidden && body.active === "actions";
}

const json = (r) => { try { return JSON.parse(r.stdout ?? ""); } catch { return null; } };

export default class Actions extends View {
  init(_props, cx) {
    if (props()?.run) { this.viewer = new RunViewer(props().run, props().overlay, cx); return; }  // the run dialog
    this.byKey = new Map(); this.branches = new Map(); this.seen = new Map(); this.tick = 0; this.at = 0; this.busy = false;
    if (!checking()) { this.refresh(cx); cx.timer.every(2500, (cx) => this.onTick(cx)); }
  }

  // Every 2.5 s (timer callbacks cost the app memory and CPU, #3606), while the panel shows: a new focus refreshes at
  // once; every second tick (5 s) the branch is read and a change refreshes; otherwise the interval decides (10 s with a run going, 60 s idle). Hidden, only the 300 s
  // interval runs (for notifications), and opening the panel refreshes at once.
  onTick(cx) {
    if (window()?.visible === false) return;  // no timed work while the window is hidden (#3739)
    const hidden = !visible(), opened = this.hidden && !hidden;
    this.hidden = hidden;
    if (!hidden && (opened || locKey() !== this.loc)) return this.refresh(cx);
    if (!hidden && ++this.tick % 2 === 0) this.checkBranch(cx);
    const shown = this.byKey.get(this.key);
    if (!this.busy && Date.now() - this.at >= intervalOf({ anyActive: !!shown?.anyActive, hidden })) this.refresh(cx);
  }

  checkBranch(cx) {
    const { cwd, on } = location(), loc = `${on}|${cwd}`;
    if (on || !cwd) return;
    cx.spawn(async (cx) => {
      const r = await exec("git", [...READ, "branch", "--show-current"], { cwd }).catch(() => ({}));
      if (r.code === 0 && loc === this.loc && r.stdout.trim() !== this.branches.get(loc)) this.refresh(cx);
    });
  }

  refresh(cx) {
    const { cwd, on } = location(), loc = `${on}|${cwd}`, seq = (this.seq = (this.seq ?? 0) + 1);
    this.loc = loc; this.at = Date.now(); this.tick = 0; this.busy = false;
    const show = (key, view, notes = []) => {
      if (seq !== this.seq || locKey() !== loc) return;  // a newer refresh, or focus left this folder
      this.key = key; this.byKey.set(key, view);
      for (const n of notes) notify(n);
      cx.notify();
    };
    const msg = (key, text) => show(key, { rows: [{ kind: "msg", text }] });
    if (on) return msg(loc, messageOf({ remote: true }));
    if (!cwd) return msg(loc, messageOf({ gitError: true }));
    this.busy = true;
    cx.spawn(async () => {
      try {
        const git = (args) => exec("git", [...READ, ...args], { cwd }).catch(() => ({}));
        const top = await git(["rev-parse", "--show-toplevel"]);
        if (top.code !== 0) return msg(loc, messageOf({ gitError: true }));
        const root = top.stdout.trim(), branch = (await git(["branch", "--show-current"])).stdout?.trim() ?? "";
        this.branches.set(loc, branch);
        const key = `${loc}|${branch}`;
        if (this.byKey.has(key)) show(key, this.byKey.get(key));  // the last rows while gh answers
        else if (seq === this.seq && locKey() === loc) { this.key = key; cx.notify(); }  // no stale branch's rows
        const origin = await git(["remote", "get-url", "origin"]);
        const target = origin.code === 0 ? ghTarget(origin.stdout) : null;
        if (!target) return msg(key, messageOf({ notGitHub: true }));
        const repo = `${target.owner}/${target.repo}`;
        const gh = (args) => exec("gh", [...args, "--repo", repo], { cwd: root }).catch((e) => ({ code: 1, stderr: String(e) }));
        const list = ["run", "list", "--json", FIELDS];
        const [b, r] = await Promise.all([
          branch ? gh([...list, "--branch", branch, "--limit", "5"]) : Promise.resolve({ code: 0, stdout: "[]" }),
          gh([...list, "--limit", "10"]),
        ]);
        const bad = [b, r].find((x) => x.code !== 0);
        if (bad) return msg(key, messageOf({ ghStderr: bad.stderr || "failed" }));
        const branchRuns = json(b) ?? [], recentRuns = json(r) ?? [];
        const all = [...branchRuns, ...recentRuns.filter((x) => !branchRuns.some((y) => y.databaseId === x.databaseId))];
        const shown = [...branchRuns, ...recentRuns.filter((x) => !(branch && x.headBranch === branch))];
        const going = active(shown.filter((x, i) => shown.findIndex((y) => y.databaseId === x.databaseId) === i)), jobs = new Map();
        await Promise.all(going.map(async (run) => {
          const v = json(await gh(["run", "view", String(run.databaseId), "--json", "jobs"]));
          if (v) jobs.set(run.databaseId, v);
        }));
        const rows = all.length ? runRows({ branchRuns, recentRuns, jobs, branch, now: Date.now() })
          : [{ kind: "msg", text: messageOf({ empty: true }) }];
        const done = finished(this.seen, all, branch);
        if (seq === this.seq) this.seen = done.seen;
        show(key, { rows, anyActive: going.length > 0, root, repo }, done.notes);
      } catch (e) { msg(loc, `gh: ${String(e).slice(0, 60)}`); }
      finally { if (seq === this.seq) this.busy = false; }
    });
  }

  // Esc and a click beside the dialog close it without its ✕: stop the viewer's polling there too.
  close() { if (this.viewer) this.viewer.closed = true; }

  render(cx) {
    if (this.viewer) return this.viewer.render(cx);
    const t = theme();
    const view = this.key?.startsWith(`${this.loc}|`) || this.key === this.loc ? this.byKey.get(this.key) : null;
    return v_flex().id("actions").size_full().min_h(0).overflow_y_scrollbar().p(8).gap(3).text_size(12)
      .children((view?.rows ?? []).map((r, i) => {
        const id = `actions-row-${i}`;
        if (r.kind === "section") return div().id(id).mt(i ? 6 : 0).font_semibold().text_color(t.dim).child(r.text);
        if (r.kind === "job") return div().id(id).truncate().text_color(t.dim).child(r.text);
        if (r.kind !== "run") return div().id(id).truncate().text_color(t.dim).child(r.text);
        return h_flex().id(id).items_center()
          .child(div().id(`${id}-open`).flex_1().min_w(0).truncate().cursor_pointer().text_color(r.failed ? t.ansi1 : t.foreground)
            .on_click((_e, _cx) => openOverlay(dialogOf(r, view))).child(r.text));
      }));
  }
}
