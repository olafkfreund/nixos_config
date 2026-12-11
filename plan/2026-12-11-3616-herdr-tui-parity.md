---
status: approved
issue: 3616
spec: spec/2026-12-11-3616-herdr-tui-parity.md
coders:  # owner asked on 2026-12-11 to use Codex and agy; each step below is independent (Deps: 1, done)
  2: codex   # independent; gh pane, same shape as 3 and 6
  3: codex   # independent; gh pane
  6: codex   # independent; glab pane, the issues pane's shape
  4: claude  # independent; reviewer pane in a temp git repo
  7: claude  # independent; agent-plans pane
  8: agy     # independent, light; two popup actions
tiers:
  1: "standard — the attach actions, the plugin skeleton and its Nix packaging; fixture test.sh plus a live probe"
  2: "standard — the issues pane script with fzf; fixture test against a stub gh"
  3: "standard — the actions pane with its active-run cadence; fixture test against a stub gh"
  4: "standard — the reviewer pane (diff and staging); fixture test in a temp git repo"
  5: "standard — plan-progress follows the newest task on an unnumbered branch; its existing test.sh grows a case"
  6: "light — the gitlab pane, the issues pane's shape with glab; fixture test"
  7: "standard — the agent-plans pane, which finds its terminal through the TUI; fixture test"
  8: "light — two popup actions (markdown browser, lazygit); fixture test of the commands they open"
  9: "light — docs only; markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review of the steps Claude and agy implemented (1, 4, 5, 7, 8, 9)"
  - "claude (diff) — a fresh Claude review of steps 2, 3 and 6, which Codex implemented"
files:
  - home/development/herdr-plugins/freund/herdr-plugin.toml
  - home/development/herdr-plugins/freund/lib.sh
  - home/development/herdr-plugins/freund/attach.sh
  - home/development/herdr-plugins/freund/attach-pane.sh
  - home/development/herdr-plugins/freund/attach-all.sh
  - home/development/herdr-plugins/freund/open.sh
  - home/development/herdr-plugins/freund/issues.sh
  - home/development/herdr-plugins/freund/actions.sh
  - home/development/herdr-plugins/freund/reviewer.sh
  - home/development/herdr-plugins/freund/gitlab.sh
  - home/development/herdr-plugins/freund/agent-plans.sh
  - home/development/herdr-plugins/freund/markdown.sh
  - home/development/herdr-plugins/freund/lazygit.sh
  - home/development/herdr-plugins/freund/test.sh
  - home/development/herdr-plugins/plan-progress/plan-pane.sh
  - home/development/herdr-plugins/plan-progress/test.sh
  - home/development/herdr.nix
  - docs/applications/herdr.md
  - plan/2026-12-11-3616-herdr-tui-parity.md
dependencies: []
---

# Plan: the herdr TUI with the same features as our herdr-app mods

The approved spec's decisions, carried over:

- **D1. Agents in the TUI.** The TUI's server and herdr-app's hc core hold separate terminals. A plugin action
  "hc: attach terminal" picks one hc terminal (fzf over `hc ls`: place, agent, status) and opens a TUI tab named
  after its place, whose pane runs `hc attach <address>`. "hc: attach all" opens one tab per live hc terminal not
  yet attached, one TUI workspace per herdr-app space. Closing a tab leaves the hc terminal running. Each attach pane
  reports its agent to the TUI, if the TUI honours that for such a pane (the main risk; step 1 checks it first).
  How, in herdr 0.9.5 terms (checked with `--help`, codex-plan r1):
  - `herdr tab create --label <place> --workspace <id>` has no command flag. The new tab's root pane then gets
    `herdr pane run <pane> attach-pane.sh <address>`.
  - A pane's command line is not in `herdr api snapshot`. `herdr pane process-info` gives `argv`, and an attached pane
    is one whose argv ends in `attach-pane.sh <address>`, matched exactly, so `t3` and `razer/t3` stay apart.
  - `attach-pane.sh` runs `hc attach <address>` in the foreground. A background loop reads that terminal's status from
    `hc ls` every 5 s and reports changes with `herdr pane report-agent <pane> --source nixos.freund --agent <agent>
    --state <state>`. The states map as hc `working` → `working`, `blocked` → `blocked`, `idle` and `done` →
    `idle`, `error` and anything else → `unknown`. A terminal without an agent (a shell) gets no report. When
    `hc attach` returns (detached, or the terminal ended), the loop stops and runs `herdr pane release-agent <pane>
    --source nixos.freund`.
  - The fzf picker needs a terminal. A palette action has none, so "hc: attach terminal" opens a `popup` plugin pane
    running the picker, which closes itself after the pick.
- **D2. Mod by mod** (all 16 mods in the owner's layout):

  | herdr-app mod | Decision | TUI counterpart |
  | --- | --- | --- |
  | spaces | built in | TUI workspaces; "hc: attach all" groups by space |
  | freund-tabs | built in | TUI tabs |
  | splits | built in plus installed plugin | TUI splits; herdr-splits for Neovim |
  | workspace-chrome | dropped (owner approved the spec) | app-only window chrome |
  | terminal-ids | built in plus installed plugin | TUI pane titles; auto-title |
  | freund-agents | installed plugin | herdr-radar, plus D1's agent status |
  | workspace-status | built in | the tab-bar command `home/development/herdr.nix` already sets |
  | herdr-nvim | built in plus installed plugin | Neovim in a pane; herdr-splits |
  | plan-progress | installed (ours) | `nixos.plan-progress`, plus the unnumbered-branch rule (step 5) |
  | gitview | installed plugin plus an action | herdr-file-viewer, plus "git: lazygit" popup (step 8) |
  | markdown-browser | rebuilt (small) | "markdown: browse" popup (step 8) |
  | issues | rebuilt | `issues` pane (step 2) |
  | actions | rebuilt | `actions` pane (step 3) |
  | reviewer | rebuilt (owner decision) | `reviewer` pane (step 4) |
  | gitlab | rebuilt | `gitlab` pane (step 6) |
  | agent-plans | rebuilt | `agent-plans` pane (step 7) |

- **D3. One new plugin, `nixos.freund`,** in `home/development/herdr-plugins/freund/`, packaged and registered like
  plan-progress (`home/development/herdr.nix:39-53` and `:463-490`):
  - `runCommand` copies the files, substitutes `@bash@` and `@path@` (its own `PATH`: herdr runs plugin commands with
    a minimal one), and fails on a leftover `@name@`;
  - `xdg.configFile."herdr/plugins/nixos.freund"` links it when `programs.herdrSkill.enable`;
  - a `home.activation.herdrFreund` step, a copy of `herdrPlanProgress`, runs `herdr plugin link` unless
    `herdr plugin list --json` already shows `nixos.freund` enabled, local, with this store path's manifest. A herdr
    failure only warns.
  - `hc` comes from `pkgs.customPkgs.herdr-core` (`home/development/herdr-app.nix:34`).
- **D4. Rebuilt panes:** each is a `[[panes]]` entry (placement `split`, opened to the right of the focused pane in
  its folder by `open.sh <entrypoint>`, the plan-progress `open.sh` pattern) plus an `[[actions]]` entry.
  - A pane works on the repository of the folder it opened in, not the focused pane.
  - Its shape is fzf: a list, a preview, the keys in the header, reloaded by a background timer through
    `fzf --listen` and by `ctrl-r`. Enter previews; `ctrl-o` opens the item in the browser; `ctrl-y` copies its link.
  - Every pane script has `--rows` (the list it feeds fzf) and `--preview <item>` (the preview text), so tests render
    both without fzf. `--once` prints the rows and the first item's preview.
  - Popup panes (step 8, and D1's picker) set `placement = "popup"` in the manifest. `open.sh` opens them without a
    `--placement` flag, because `herdr plugin pane open --placement` accepts only overlay, split, tab and zoomed.
  - No loop faster than 5 s. A pane polls only while it is open.
- **D5. Shared code** in `lib.sh`: the repository and its host (`git remote get-url origin`, GitHub or GitLab), the
  fzf reload timer, the clipboard copy (`wl-copy`) and the browser opener (`xdg-open`). Each pane script sources it
  from `$HERDR_PLUGIN_ROOT`.

## Done when

| Outcome | Proven by | When |
| --- | --- | --- |
| O1 every mod in the owner's herdr-app layout has a recorded decision | step 9's docs table, all 16 mods, matching D2 | pre-merge |
| O2 each rebuilt mod works in the TUI on p620 with the same information and main actions | steps 2-8 fixture tests (`--once`, `--rows`, `--preview`) pre-merge; Post-merge 2 live check with a screenshot each | post-merge |
| O3 the TUI plugins are installed by Home Manager on p620 and razer | `herdr plugin list` on both shows local Nix store paths | post-merge |
| O4 the owner can switch between herdr-app and the TUI the same day without losing terminals or agents | Post-merge 3: attached set equals `hc ls`'s live set, twice; shared input; `hc ls` unchanged after closing | post-merge |
| O5 the docs have the mod-to-TUI table | step 9, markdownlint | pre-merge |

## Steps

1. The plugin skeleton and the attach actions (D1, D3, D5).
   - `herdr-plugin.toml`: `id = "nixos.freund"`, `min_herdr_version = "0.9.0"`, `platforms = [ "linux" ]`.
     - Actions `attach` ("hc: attach terminal", which opens the `picker` popup pane) and `attach-all` ("hc: attach
       all"), contexts `pane` and `workspace`.
     - A `[[panes]]` entry `picker`, `placement = "popup"`, running `attach.sh --pick`.
   - `lib.sh`: D5's helpers.
   - `attach.sh`:
     - `--pick` runs fzf over `hc ls`'s live terminals (`place · agent · status · address`, razer's included) and
       attaches the pick;
     - `attach <address>` finds or creates the workspace named after the space, creates the tab
       (`herdr tab create --label <place> --workspace <id>`), then
       `herdr pane run <root pane> attach-pane.sh <address>`.
   - `attach-pane.sh`: D1's foreground `hc attach`, the 5 s status loop with the state mapping, and the
     `release-agent` on exit.
   - `attach-all.sh`: `attach` for every live address in `hc ls` that no TUI pane's `herdr pane process-info` argv
     already ends in (exact address match).
   - `test.sh`: stubs for `hc`, `herdr` and `fzf` on `PATH`, as plan-progress's `test.sh` does, recording each call.
     It asserts:
     - one pick: the tab create, then the `pane run` with the exact address;
     - attach-all with `t3`, `razer/t3` and `t5` live, `t3` already attached: it attaches `razer/t3` and `t5`, and a
       second run attaches nothing;
     - `attach-pane.sh` with a stub `hc attach` that returns after one status loop: hc `done` is reported as `idle`,
       `error` as `unknown`, a shell gets no report, and `release-agent` runs on exit.

     It prints `ok`.
   - `home/development/herdr.nix`: `freundPlugin`, its link and the `herdrFreund` activation, per D3. `PATH` has
     coreutils, gnugrep, gnused, jq, fzf, curl, gh, glab, git, delta, glow, lazygit, wl-clipboard, xdg-utils, herdr and
     `pkgs.customPkgs.herdr-core`.
   - Verify:
     - `bash home/development/herdr-plugins/freund/test.sh` → ok;
     - `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activationPackage` builds;
     - registration: running that generation's activation on p620 links `nixos.freund` (`herdr plugin list --json`
       shows it enabled, local, with the store path's manifest). After a second build with a changed script (a new
       store path), activation relinks it. This is checked with the real activation, never a hand link;
     - **the risk probe, on p620, before any other step:**
       - Start a disposable agent: `hc run` a Claude Code session in a scratch folder.
       - In a TUI in its own terminal window, "hc: attach terminal" on it. Then send it a one-line prompt through hc
         (`hc send`), not by typing in the TUI.
       - `herdr api snapshot` (or the TUI's agent indicator) shows `working` and then `idle` for that pane.
       - The TUI's prefix keys still work inside `hc attach`, and hc's detach key ends `attach-pane.sh` and releases
         the agent.
       - Then stop the disposable agent.
       - If the state is not honoured, stop and return to the owner with the spec's fallback (a `hc: agents` pane).
   Deps: none
   Traps:
   - Never run bare `herdr` from inside a herdr-app pane (`docs/applications/herdr.md:375`). Do the live probe in a
     TUI launched in its own terminal window, and never `herdr server stop`.
   - The probe uses only the disposable agent: never attach to, type into or send to the owner's agents.
2. `issues.sh` and its `[[panes]]`/`[[actions]]` entries: `gh issue list --json number,title,state,author,updatedAt`
   rows; `alt-o` open (default), `alt-c` closed, `alt-m` mine (`--assignee @me`); preview `gh issue view <n>`;
   `ctrl-o` and `ctrl-y` per D4; reload every 60 s.
   - Verify: `test.sh` grows an issues case with a stub `gh` returning fixture JSON:
     - `issues.sh --once` prints the rows and the first issue's preview;
     - `--rows --state closed` passes `--state closed` to `gh`;
     - in a folder whose remote is GitLab, `--once` prints the "not a GitHub repository" line.
   Deps: 1
   Traps: `gh` reads the repository from the folder.
3. `actions.sh`: `gh run list --json databaseId,displayTitle,status,conclusion,headBranch,event,createdAt,url`,
   the current branch's runs first; preview `gh run view <id>`, plus `gh run view <id> --log-failed | tail -n 40`
   for a failed run. Reload every 10 s while any run is queued or in progress, else every 60 s: the timer reads
   `--rows`' first line, a `#active` marker.
   - Verify: `test.sh` grows an actions case with a stub `gh`:
     - the order (own branch first);
     - the marker for an active fixture, and none for an all-done fixture;
     - `--preview <failed run>` includes the stub's failed-log tail, and `--preview <passed run>` calls no
       `--log-failed`.
   Deps: 1
   Traps: none
4. `reviewer.sh`: rows are the files changed against the merge base with `origin/main` plus uncommitted ones, each
   marked `committed`, `staged` or `unstaged`. Previews by mark (through `delta` when on `PATH`):
   - `unstaged`: `git diff -- <file>`;
   - `staged`: `git diff --cached -- <file>`;
   - `committed`: `git diff <merge-base> HEAD -- <file>`.

   `ctrl-s` toggles staging for that file (`git add` or `git restore --staged`), then reloads. Agent turn snapshots
   are dropped (spec).
   - Verify: `test.sh` grows a reviewer case in a temp repository with an `origin/main` ref:
     - one committed, one staged and one unstaged change give three rows with the right marks;
     - each `--preview` shows its own change only;
     - `--toggle <unstaged file>` stages it, and `--toggle` again unstages it.
   Deps: 1
   Traps: never stage from a reload; staging happens only on `ctrl-s`.
5. `home/development/herdr-plugins/plan-progress/plan-pane.sh`: on a branch with no number, follow the newest task
   across the repository's worktrees changed in the last 7 days, as the herdr-app mod does (`pickTask` in
   `home/development/herdr-app/mods/plan-progress/rows.js`): the worktree whose `intent/`, `spec/` or `plan/` file
   for its issue was modified most recently. Show `following <branch>` in the header.
   - Verify: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok, with a new case: `main` plus a
     worktree on `feat/43-x` with a fresh plan shows that plan and "following feat/43-x".
   Deps: none
   Traps: the plan-progress test runs the real `check_plan_evidence.py`; keep its fixtures valid.
6. `gitlab.sh`: issues and merge requests through `glab issue list` and `glab mr list` (`alt-i` and `alt-r` switch),
   preview `glab issue view` and `glab mr view`. A GitHub folder shows one line saying so.
   - Verify: `test.sh` grows a gitlab case: a temp repository whose `origin` is a GitLab URL, with a stub `glab`.
     `--once` renders issue rows and a preview, `alt-r`'s `--rows --mr` renders merge requests, and in a GitHub
     folder `--once` prints the "not a GitLab repository" line.
   Deps: 1
   Traps: none
7. `agent-plans.sh`: the plan of the agent in the pane it opened beside.
   - `open.sh` passes the focused pane's `herdr pane process-info` argv. When it ends in `attach-pane.sh <address>`,
     that address names the terminal.
   - A local address (`t3`) maps to `${HERDR_APP_HOME:-~/.config/herdr-app}/data/agent-plans/<key>.json`, where the
     key is the hook's `safe_key` (`[^A-Za-z0-9_-]` → `_`, `mods/agent-plans/hook/plan.py:57`).
   - A remote address (`razer/t3`) shows "plan on razer: not shown". The hook wrote it on razer, and reading it there
     is out of scope.
   - The pane renders that file every 5 s: the plan's title, then its items marked done or open. No attach pane, or
     no file: one line saying so.
   - Verify: `test.sh` grows an agent-plans case, end to end from the argv:
     - a stub `process-info` argv for `t3`, with a fixture `t3.json` under a temp `HERDR_APP_HOME`, renders its title
       and marks;
     - `razer/t3` prints the remote line, even when a local `t3.json` exists;
     - a missing file prints the "no plan" line.
   Deps: 1
   Traps: read the hook's JSON shape from `~/.config/herdr-app/mods/agent-plans/hook/plan.py` before writing the
     renderer; never write to that folder.
8. Two popup actions: "markdown: browse" (`markdown.sh`: fzf over the repository's `*.md` files, preview
   `glow -s dark`, Enter opens the file in `glow -p` inside the popup) and "git: lazygit" (`lazygit.sh`: `lazygit`
   in the folder). Both are `[[panes]]` with `placement = "popup"` in the manifest, opened without a `--placement`
   flag (D4).
   - Verify: `test.sh` grows a case:
     - both scripts, with stub `glow` and `lazygit`, call them with the folder;
     - `open.sh markdown` and `open.sh lazygit` call `herdr plugin pane open` with the entrypoint and `--cwd`, and no
       `--placement`.
   Deps: 1
   Traps: none
9. `docs/applications/herdr.md`:
   - D2's table;
   - a "Use the TUI instead of herdr-app" section: start `herdr` in its own terminal window, then "hc: attach all";
   - the installed plugin list corrected to what `herdr plugin list` shows (15 on p620), with `nixos.freund` added.
   - Verify:
     - `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues;
     - the docs table has the same 16 mods and decisions as D2: a `diff` of the two tables' first two columns,
       extracted with `awk`, is empty.
   Deps: 1-8
   Traps: line-initial issue numbers become headings; keep them mid-line.

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`), announcing on the agent bus first. p510 only
   with the owner's go.
2. O3: `herdr plugin list --json` on p620 and razer lists `nixos.freund` and `nixos.plan-progress`, enabled, with
   Nix store manifests.
3. O2: on p620, in a TUI in its own window, open each rebuilt pane beside an attached terminal in this repository,
   with a screenshot each, and use its main keys:
   - issues and actions: Enter and `ctrl-o`; for actions, a failed run's preview shows its log tail;
   - reviewer: Enter on each mark, and `ctrl-s` twice on a scratch file (staged, then unstaged again);
   - agent-plans: beside an attached local agent that has a plan;
   - gitlab: in a GitLab repository if the owner has one checked out on p620; otherwise its GitHub-folder line, and
     the fixture test stands for the rest;
   - markdown and lazygit popups open and close.
4. O4, on p620:
   - Before: the set of live addresses from `hc ls`, razer's included.
   - "hc: attach all", then the set of attached addresses (the panes' `process-info` argv). The two sets are equal.
   - A second "hc: attach all" adds no pane.
   - Type a harmless character into a shell terminal (not an agent) and see it in herdr-app's view of the same
     terminal.
   - Close the TUI window. `hc ls` lists the same live set as before.

## Tests

- `bash home/development/herdr-plugins/freund/test.sh` → ok
- `bash home/development/herdr-plugins/plan-progress/test.sh` → ok
- `nix build` of p620's and razer's toplevels
- `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues

## Rollback

Revert the merge. The TUI loses `nixos.freund`; hc terminals are untouched, since the plugin only attaches to them.

## Deviations

- Step 6: Codex's light-tier `gitlab.sh` had no fzf mode or Alt-I/Alt-R switch, dropped `--output json` and passed a
  folder to `glab --repo`; its test passed only because the stub ignored that. The manager rewrote it on `issues.sh`'s
  pattern (`repo_host`, `pane_once`, `pane_fzf`) with a test that checks the rows, previews and both kinds.
- Step 4: the reviewer pane keeps its own 10 s fzf reload instead of `lib.sh`'s `pane_timer` (written in parallel),
  and has no `ctrl-o`/`ctrl-y`: a changed file has no web link.
- Step 7: the hook's JSON shape was read from the pinned `pkgs/herdr-agent-plans` source; `agent-plans.sh` is a 5 s
  redraw pane like `plan-pane.sh`, so it has `--once` but no `--rows` or `--preview`.
- Handed-off steps run each in its own agent-mcp worktree branch from `feat/3616-herdr-tui-parity`; the manager
  merges them, resolving the shared `herdr-plugin.toml` and `test.sh`, and reruns every check.

- Step 1, D1: `herdr pane run` runs its command outside the pane's terminal, so `hc attach` got no tty.
  `attach.sh` types the command into the new pane's shell with `herdr pane send-text` and `send-keys Enter`,
  after waiting (up to 5 s) for the prompt; text sent earlier was lost. Found by the risk probe.
- Step 1: a terminal started with `hc run` has no `where` field; its label falls back to its name, then its address.
- Step 1: the registration check needs the generation's real activation, which is a deploy; the owner asked for no
  deploy until the open issues are done, so it runs at the deploy, before the post-merge checks.

## Evidence

- 1: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 1: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activationPackage` → built
- 1: `herdr pane get w1:p7` in an isolated server, attached to a disposable `hc run` Claude given a prompt by `hc send`
  → working, then done, tracking `hc ls`; after detach → unknown, agent released
- 5: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok
- 2: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 3: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 4: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 6: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 7: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 8: `bash home/development/herdr-plugins/freund/test.sh` → ok
- 2: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activationPackage` → built
- 9: `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues
- 9: `diff` of the D2 table and the docs table, first two columns → empty
- O1: `diff` of the D2 table and the docs table, first two columns → empty, 16 mods
- O5: `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues

## Review triage

- codex-plan r1: 7 findings
- codex-plan r1 F1 [blocker] tab create has no command flag, and the snapshot has no argv => fixed (5cafab4f2)
- codex-plan r1 F2 [blocker] one idle report cannot prove live agent state => fixed (5cafab4f2)
- codex-plan r1 F3 [blocker] O3 misses the activation that registers the plugin => fixed (5cafab4f2)
- codex-plan r1 F4 agent-plans file name and host for a remote address => fixed (5cafab4f2)
- codex-plan r1 F5 O2 checks miss previews, staging both ways and a GitLab fixture => fixed (5cafab4f2)
- codex-plan r1 F6 O4 can pass with one terminal attached => fixed (5cafab4f2)
- codex-plan r1 F7 the CLI rejects --placement popup => fixed (5cafab4f2)
- codex-diff r1: 7 findings
- codex-diff r1 F1 [blocker] local tabs open without the terminal's folder => fixed (71f06cef6)
- codex-diff r1 F2 [blocker] reviewer ctrl-s on a partly staged file's staged row stages instead of unstaging => fixed (71f06cef6)
- codex-diff r1 F3 reviewer passes Git-quoted names and pathspec characters back to Git => fixed (71f06cef6)
- codex-diff r1 F4 another program's attach argv counts as an attached hc terminal => fixed (71f06cef6)
- codex-diff r1 F5 the first tab of a new workspace has no place label => fixed (71f06cef6)
- codex-diff r1 F6 a refused report-agent is cached and never retried => fixed (71f06cef6)
- codex-diff r1 F7 markdown browse lists only the folder's subtree => fixed (71f06cef6)
- claude-diff r1: 3 findings
- claude-diff r1 F1 pane_timer stops for good after one slow fzf answer => fixed (71f06cef6)
- claude-diff r1 F2 timed_out and startup_failure runs get no failed-log tail => fixed (71f06cef6)
- claude-diff r1 F3 each actions preview calls gh run view twice => rejected: one extra call per Enter, harmless
