// RunViewer: in-app GitHub Actions run detail dialog (#3605).
import { div, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { exec, theme, closeOverlay, notify, window } from "herdr";
import { runHeader, jobBlocks, logsToFetch, shouldPoll, logTail, messageOf } from "./rows.js";

const FIELDS = "databaseId,number,workflowName,displayTitle,headBranch,event,status,conclusion,createdAt,startedAt,updatedAt,url,jobs";

const PILL_COLORS = (t) => ({
  ok: "#238636",
  bad: t.ansi1,
  live: "#8957e5",
  dim: "#6e7681",
});

export class RunViewer {
  constructor({ id, repo, root, url, title }, overlay, cx) {
    this.id = id;
    this.repo = repo;
    this.root = root;
    this.url = url;
    this.title = title;
    this.overlay = overlay;
    this.run = null;
    this.error = null;
    this.loading = false;
    this.closed = false;
    this.lastEnd = 0;
    this.asked = new Set();
    this.logs = new Map();

    this.load(cx);
    cx.timer.every(1000, (cx) => {
      if (window()?.visible !== false && shouldPoll({ run: this.run, loading: this.loading, closed: this.closed, lastEnd: this.lastEnd, now: Date.now() })) {
        this.load(cx);
      }
    });
  }

  load(cx) {
    if (this.loading || this.closed) return;
    this.loading = true;
    this.error = null;
    cx.spawn(async (cx) => {
      try {
        const r = await exec("gh", ["run", "view", String(this.id), "--repo", this.repo, "--json", FIELDS], { cwd: this.root });
        if (this.closed) return;
        if (r.code !== 0) {
          this.error = messageOf({ ghStderr: r.stderr || "failed" });
        } else {
          this.run = JSON.parse(r.stdout ?? "");
          this.error = null;
          this.loadLogs(cx);
        }
      } catch (e) {
        if (!this.closed) this.error = messageOf({ ghStderr: String(e) });
      } finally {
        this.loading = false;
        this.lastEnd = Date.now();
        if (!this.closed) cx.notify();
      }
    });
  }

  loadLogs(cx) {
    const blocks = jobBlocks(this.run?.jobs ?? [], Date.now());
    for (const jobId of logsToFetch(blocks, this.asked)) {
      this.asked.add(jobId);
      cx.spawn(async (cx) => {
        try {
          const r = await exec("gh", ["run", "view", "--job", String(jobId), "--log-failed", "--repo", this.repo], { cwd: this.root });
          if (this.closed) return;
          if (r.code !== 0) {
            this.logs.set(jobId, { ok: false, text: messageOf({ ghStderr: r.stderr || "failed" }) });
          } else {
            const tail = logTail(r.stdout ?? "");
            this.logs.set(jobId, tail ? { ok: true, text: tail } : { ok: false, text: "(the failed steps wrote no log)" });
          }
        } catch (e) {
          if (this.closed) return;
          this.logs.set(jobId, { ok: false, text: messageOf({ ghStderr: String(e) }) });
        }
        cx.notify();
      });
    }
  }

  button(id, label, t, onClick) {
    return h_flex().id(id).h(32).px(12).gap(6).flex_none().items_center().justify_center().rounded(6).text_size(13).font_medium()
      .bg(t.raised).border_1().border_color(t.border).text_color(t.foreground)
      .cursor_pointer().hover((s) => s.bg(t.hover)).on_click(onClick)
      .child(label);
  }

  renderJob(job, t) {
    const markColor = (mark) => mark === "✗" ? t.ansi1 : mark === "✓" ? "#238636" : t.dim;
    const log = this.logs.get(job.id);
    return v_flex().id(`job-${job.id}`).gap(6).p(12).rounded(6).bg(t.raised).border_1().border_color(t.border)
      .child(h_flex().id(`job-${job.id}-head`).gap(8).items_center()
        .child(div().text_color(markColor(job.mark)).child(job.mark))
        .child(div().flex_1().min_w(0).font_semibold().truncate().child(job.name))
        .when(Boolean(job.took), (e) => e.child(div().text_size(12).text_color(t.dim).child(job.took))))
      .when(job.steps.length > 0, (e) => e.child(v_flex().id(`job-${job.id}-steps`).pl(16).gap(3)
        .children(job.steps.map((step, i) => h_flex().id(`job-${job.id}-step-${i}`).gap(8).items_center().text_size(13)
          .child(div().text_color(markColor(step.mark)).child(step.mark))
          .child(div().flex_1().min_w(0).text_color(step.mark === "✗" ? t.foreground : t.muted).truncate().child(step.text))))))
      .when(job.failed && job.done && !log && this.asked.has(job.id), (e) => e.child(
        div().id(`job-${job.id}-log-loading`).pl(16).pt(4).text_size(12).text_color(t.dim).child("Loading failed log…")))
      .when(job.failed && job.done && log && !log.ok, (e) => e.child(
        div().id(`job-${job.id}-log-empty`).pl(16).pt(4).text_size(12).text_color(t.dim).child(log.text)))
      .when(job.failed && job.done && log && log.ok, (e) => e.child(
        v_flex().id(`job-${job.id}-log`).mt(6).p(10).rounded(4).bg(t.background).border_1().border_color(t.border).gap(1)
          .children(log.text.split("\n").map((line, i) => div().id(`job-${job.id}-log-${i}`).text_size(12).text_color(t.muted).child(line || " ")))));
  }

  render(_cx) {
    const t = theme();
    const url = this.run?.url || this.url;
    const bar = h_flex().h(32).gap(8).items_center()
      .child(div().text_size(13).text_color(t.muted).child(this.repo))
      .child(div().flex_1().min_w(0).text_size(12).text_color(t.ansi1).truncate().child(this.error ?? ""))
      .when(this.loading, (e) => e.child(h_flex().gap(6).items_center().text_size(12).text_color(t.muted)
        .child(svg("mods/workspace-chrome/spinner.svg").size(12).text_color(t.working).spin(900)).child("Refreshing")))
      .when(!this.loading, (e) => e.child(this.button("run-refresh", "Refresh", t, (_e, cx) => { this.load(cx); cx.notify(); })))
      .when(Boolean(url), (e) => e.child(this.button("run-copy", "Copy", t, (_e, cx) => {
        cx.write_to_clipboard(url);
        notify({ title: "Copied", body: url, level: "success", timeout: 2500 });
      })))
      .when(Boolean(url), (e) => e.child(this.button("run-open", "Open on GitHub", t, (_e, cx) => {
        cx.open_url(url);
      })))
      .child(this.button("run-close", "✕", t, () => {
        this.closed = true;
        closeOverlay(this.overlay);
      }));

    if (!this.run) {
      return v_flex().id("run").size_full().min_h(0).bg(t.background).text_color(t.foreground).text_size(14)
        .child(v_flex().flex_none().px(32).pt(14).pb(18).gap(14).border_b(1).border_color(t.border)
          .child(bar)
          .child(div().text_size(30).child(this.title ?? ""))
          .child(div().text_size(13).text_color(t.muted).child(this.loading ? "Loading run…" : "Not loaded: press Refresh")))
        .child(v_flex().id("run-body").flex_1().min_h(0).overflow_y_scrollbar().px(32).py(20));
    }

    const now = Date.now();
    const header = runHeader(this.run, now);
    const pillColor = PILL_COLORS(t)[header.tone] ?? "#6e7681";
    const blocks = jobBlocks(this.run.jobs ?? [], now);

    return v_flex().id("run").size_full().min_h(0).bg(t.background).text_color(t.foreground).text_size(14)
      .child(v_flex().flex_none().px(32).pt(14).pb(18).gap(14).border_b(1).border_color(t.border)
        .child(bar)
        .child(h_flex().flex_wrap().gap_x(8).text_size(30).child(header.title ?? "").child(div().text_color(t.muted).child(`#${header.number}`)))
        .child(h_flex().items_center().child(
          h_flex().h(32).px(12).gap(6).items_center().rounded(16).bg(pillColor).text_color("#ffffff").text_size(14).font_semibold().child(header.state)))
        .when(Boolean(header.meta), (e) => e.child(div().text_size(13).text_color(t.muted).child(header.meta))))
      .child(v_flex().id("run-body").flex_1().min_h(0).overflow_y_scrollbar().px(32).py(20).gap(12)
        .children(blocks.map((job) => this.renderJob(job, t))));
  }
}
