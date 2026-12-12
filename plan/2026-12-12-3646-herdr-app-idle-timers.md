---
status: approved
issue: 3646
spec: spec/2026-12-12-3646-herdr-app-idle-timers.md
coders:
  2: "codex — the owner asked for Codex to code; steps 2-4 are independent JS edits with their own checks"
  3: "codex — same handoff as step 2"
  4: "codex — same handoff as step 2"
tiers:
  1: "light — one substituteInPlace in a package's postInstall; check greps the built mod"
  2: "standard — timer cadence and a notify-on-change guard; check is the existing test.mjs"
  3: "light — one interval constant; check is herdr-app check"
  4: "standard — a visibility gate with a catch-up refresh; check is herdr-app check plus a grep"
  5: "light — delete one JSON block; check is jq"
  6: "light — documentation; check is markdownlint"
  7: "light — two one-line element swaps; check is herdr-app check plus a grep"
  8: "light — one visibility gate on the folder watch; check is herdr-app check plus a grep"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review; Codex implements steps 2-4, so its review is of the whole diff by a fresh run"
files:
  - pkgs/herdr-gitview/default.nix
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/rows.js
  - home/development/herdr-app/mods/plan-progress/test.mjs
  - home/development/herdr-app/mods/freund-agents/main.js
  - home/development/herdr-app/mods/reviewer/main.js
  - home/development/herdr-app/layouts/freund.json
  - home/development/herdr-app/mods/freund-tabs/main.js  # step 5: its GitLab button must follow the layout
  - docs/applications/herdr.md
  - plan/2026-12-12-3646-herdr-app-idle-timers.md
dependencies: []
---

# Plan: herdr-app idle mod timers

Cut idle timer work on herdr-app's UI thread in the `freund` layout, keeping every view the owner uses up to date.
Approved decisions (spec): gitview drops its 100 ms follow timer (the 300 ms `stale()` already checks follow);
plan-progress falls back to 30 s with unchanged focus and notifies only on changed rows; freund-agents redraws every
30 s; the reviewer panel skips timer refreshes while hidden and catches up when shown; the `gitlab` block leaves the
`freund` layout; the 250 ms spaces scan (inside the herdr-app binary) goes upstream as a drafted report.
Follow-up after merge (frame timing on p620): with the sidebar hidden, frames over 16 ms fell from 32 to 5 per 15 s
and p90 from 16.8 to 5.7 ms; hiding the right panel changed nothing. The sidebar draws one native 30 fps spinner per
working agent and tab, so the working mark becomes a static dot in the two sidebar mods we own (step 7), and the
reviewer's folder watch gets the same hidden-panel gate as its timer (step 8).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the UI thread does less idle work than 171 wakeups/s and 13% CPU | the same 10 s main-thread measurement on p620 after the switch | post-merge |
| O2 nothing the owner sees stops updating | after the switch: switch gitview tabs, change an agent's state, edit a watched plan, reopen Review after a hidden tick | post-merge |
| O3 the owner no longer notices typing lag | the owner's report | post-merge |

## Steps

1. `pkgs/herdr-gitview/default.nix` postInstall: after the `cp`, `substituteInPlace
   $out/share/herdr-gitview/herdr-app/mods/gitview/main.js --replace-fail` the block that starts
   `if (this.follow) cx.timer.every(100, (cx) => {` and its four following lines (through `});`) with nothing.
   → verify: build `.#nixosConfigurations.p620.pkgs.customPkgs.herdr-gitview`; on the built `main.js`,
   `grep -c 'every(100,'` → 0 and `grep -c 'every(300,'` → 1 (`every(100` alone also matches `every(10000`).
   Deps: none
   Traps: `--replace-fail` must match the text exactly, so a package bump that changes it fails the build loudly.
2. `home/development/herdr-app/mods/plan-progress/rows.js`: export two pure helpers, `tickDue(tick, focusChanged)`
   (true on a focus change or when `tick % 12 === 0`, i.e. 30 s at 2.5 s ticks) and `sameRows(a, b)` (`a !==
   undefined` and equal `JSON.stringify`). `main.js:37-46`: `onTick` uses `tickDue(++this.tick, …)` instead of every
   2nd tick (update its comment); `show()` stores and notifies only when `!sameRows(this.byLoc.get(key), rows)`, so
   the first rows of a key always render and a watch-triggered refresh (which calls `refresh` directly) still shows
   changes. `test.mjs`: cases for first rows (undefined → render), identical rows (no render), changed rows, the
   12th tick and a focus change.
   → verify: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok;
   `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed.
   Deps: none
   Traps: render() shows only the focused key's rows; a first visit must still render.
3. `home/development/herdr-app/mods/freund-agents/main.js:105`: `cx.timer.every(5000, …)` → `30000`, with a one-line
   comment why (#3646).
   → verify: `herdr-app check home/development/herdr-app/mods/freund-agents` → check passed.
   Deps: none
   Traps: none
4. `home/development/herdr-app/mods/reviewer/main.js:164`: the 10 s timer calls `this.refresh(cx)` only when the
   panel is visible: add a `visible()` like the gitlab mod's (layout `panel`/`panel-body`, `!panel.hidden &&
   body.active === "review"`, true when the reviewer is not in a panel). When it skips, set `this.behind = true`.
   `refresh(cx)` clears `this.behind` only after its `loading`/`busy` guard, when a load really starts. In `render`,
   when visible and `this.behind`, call `this.refresh(cx)`: during an in-flight load it returns at once and `behind`
   stays set; the load's completion notifies, so the next render starts exactly one catch-up. The turn tracker
   (`initTracker`), the dialog copy and explicit commands are unchanged.
   → verify: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed; `grep -n 'behind'` shows the
   gate and the catch-up.
   Deps: none
   Traps: render must not start a load on every frame: only while `behind` is set, and the guard keeps it to one.
5. `home/development/herdr-app/layouts/freund.json`: delete the `{ "id": "gitlab", "type": "block", "content": {
   "mod": "gitlab" } }` element from the panel body list.
   → verify: `jq empty` on the file passes and `jq '[..|objects|select(.mod?=="gitlab")]|length'` → 0.
   Deps: none
   Also `home/development/herdr-app/mods/freund-tabs/main.js:161`: list `gitlab` in `enabled` only when
   `find(body, "gitlab")` finds the block, so the GitLab button and the space restore follow the layout.
   → verify also: `herdr-app check home/development/herdr-app/mods/freund-tabs` → check passed.
   Traps: keep `gitlab` in herdr-app.nix's `mods` list; other layouts may use it.
6. `docs/applications/herdr.md`, herdr-app section: a short "Idle cost" note listing the cadences above and that
   spaces' 250 ms scan is upstream.
   → verify: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors.
   Deps: 1-5
7. `home/development/herdr-app/mods/freund-agents/main.js:280` and `mods/freund-tabs/main.js:150`: replace the
   `svg("mods/workspace-chrome/spinner.svg")…spin(900)` working mark with a static 6 px dot in `t.working`, the same
   shape the blocked and done marks use (`div().size(6).rounded(3).bg(...)`), keeping the existing margins.
   → verify: `herdr-app check` on both mods → check passed; `grep -c 'spin(' <file>` on both → 0.
   Deps: none
   Traps: `actions/viewer.js` keeps its spinner (shown only while a run view refreshes).
8. `home/development/herdr-app/mods/reviewer/main.js`, the `watchFolder` callback that calls `this.refresh(cx)`:
   `if (this.visible()) this.refresh(cx); else this.behind = true;`, as the 10 s timer does.
   → verify: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed; `grep -n behind` shows the
   watch gate.
   Deps: none

## Post-merge

1. Announce on the bus, then `just p620` and `just deploy-via-p620 razer`. p510 only with the owner's OK.
2. herdr-app reloads mods on sync; reopen the window if a mod shows the old code (owner's choice).
   O2: switch gitview tabs, change an agent's state, edit a watched plan, hide Review past a 10 s tick and reopen it.
3. O1: measure the UI thread for 10 s (`voluntary_ctxt_switches`, main-thread `utime+stime`), compare with 171/s, 13%.
4. Draft the spaces report with `herdr-app feedback "spaces mod: checkNew runs every 250 ms …"` for the owner.
5. O3: ask the owner.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (tickDue and sameRows cases)
- `herdr-app check` on plan-progress, freund-agents and reviewer → check passed
- p620 toplevel build succeeds

## Rollback

Revert the merge commit and switch; herdr-app-sync restores the previous mods and layout.

## Deviations

- Step 4: `this.behind` is cleared after the loading/busy guard but before the `!cwd` return, not only when a load
  starts: with no folder there is nothing to catch up on, and render would otherwise re-enter refresh each time.
- Step 7: in freund-agents the working dot is `size(7).mx(3)`, the idle ring's and done dot's geometry there, not 6 px
  with the spinner's margins; freund-tabs uses the 6 px dot of its blocked and done marks.

## Evidence

- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-gitview` → mjr2fh7q…-herdr-gitview-0.7.0
- 1: `grep -c 'every(100,' <built gitview main.js>; grep -c 'every(300,'` → 0 and 1
- 5: `jq '[..|objects|select(.mod?=="gitlab")]|length' home/development/herdr-app/layouts/freund.json` → 0
- 2: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (tickDue, sameRows cases)
- 2: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 3: `herdr-app check home/development/herdr-app/mods/freund-agents` → check passed
- 4: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed
- 4: `grep -n behind home/development/herdr-app/mods/reviewer/main.js` → set on skip, cleared in refresh, render
- 6: `markdownlint-cli2 docs/applications/herdr.md` → 0 errors; section "Idle cost of mod timers"
- 5: `herdr-app check home/development/herdr-app/mods/freund-tabs` → check passed (GitLab button follows the layout)
- 6: `the doc's two-sample command on p620 before the switch` → wakeups/s 69, cpu 5%
- O2: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` → zffbll1k…-nixos-system-p620
- 7: `herdr-app check` on freund-agents and freund-tabs → check passed; `grep -c 'spin('` → 0 in both
- 8: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed; `grep -n behind` → the watch gate, line 280
- O3: `perf uprobe on gpui Window::draw, 15 s, p620` → sidebar shown: p90 16.8 ms, 32 frames over 16 ms; hidden: 5.7, 5

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] step 1 grep matches every(10000 => fixed (plan/2026-12-12-3646-herdr-app-idle-timers.md)
- codex-plan r1 F2 [blocker] O2 had no pre-merge proof => fixed (plan/2026-12-12-3646-herdr-app-idle-timers.md)
- codex-plan r1 F3 [blocker] reviewer catch-up lost during a load => fixed (plan/2026-12-12-3646-herdr-app-idle-timers.md)
- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] freund-tabs keeps a GitLab button => fixed (home/development/herdr-app/mods/freund-tabs/main.js)
- codex-diff r1 F2 doc measurement reads counters once => fixed (docs/applications/herdr.md)
- codex-diff r1 F3 spaces "reported upstream" unverified => fixed (docs/applications/herdr.md)
- codex-diff r2: 1 finding
- codex-diff r2 F1 freund-agents dot is 7 px with mx(3), not the planned 6 px => fixed (plan/2026-12-12-3646-herdr-app-idle-timers.md)
