---
status: approved
issue: 3634
intent: intent/2026-12-11-3634-herdr-visibility.md
---

# Spec: plan progress in the Agents sidebar, project layouts with issues and runs panes

## Approved intent decisions

The intent was approved with every open-question default:

- **D1.** No subagent or worker line in this task.
- **D2.** Projects are a list in `herdr.nix`, generated into one herdr-plus template each.
- **D3.** The layout reuses the freund plugin's issues and actions panes, with their refresh changed to the O6 rule.
- **D4.** No fourth sidebar row.
- **D5.** Owner, at spec review: the layout comes from the central default for every listed repo. A repo that ships
  `.herdr-plus/layout.toml` overrides it.

## Design

### A. The sidebar line (O1–O3)

**A1. Token and rows.** The `nixos.plan-progress` plugin reports one pane token, `plan`, with
`herdr pane report-metadata --source plugin:nixos.plan-progress --token plan=<text> <pane>` (Herdr 0.9.5,
`pane.report_metadata`; display only, so agent state, waits and notifications do not change). An empty value clears it.
`home/development/herdr.nix` keeps radar's frozen sidebar block (`[ui.sidebar.agents]` `rows`, and the ten
`rows_by_agent` entries). A Nix `lib.replaceStrings` inserts one row before each trailing `["$gap"]`:

```toml
[{ token = "$plan", fg = "#95bba2", bold = false, dim = false }]
```

Herdr shows no line when the token is absent, which satisfies O2.

**A2. The text.** The task is an issue number plus a git worktree root. The text comes from the newest
`plan/`, `spec/` or `intent/` file for `*-<n>-*.md` in that root:

| Files present | Text |
| --- | --- |
| Plan approved | `#<n> plan <done>/<total> · next: <k> <first words of step k>` (`plan-status` JSON, steps with `state == "done"`) |
| Plan approved, all steps done | `#<n> plan <t>/<t> ✓` |
| Plan draft | `#<n> plan draft` |
| Spec only | `#<n> spec draft` or `#<n> spec approved` |
| Intent only | `#<n> intent draft` or `#<n> intent approved` |
| Nothing | no token |

Herdr caps a token at 80 characters, so the step's words are cut at 80 characters total. `plan-status`
(`home/development/plan-commands.nix`) runs the store copy of `scripts/check_plan_evidence.py`, so a task branch's own
code never runs in the reporter.

**A3. Which task an agent works on.** Two sources, in this order:

1. **A hook map.** A manager Claude session keeps its process working directory (the main checkout) while it works in
   a task worktree. `herdr agent list` gives `foreground_cwd = ~/.config/nixos` for this very session. A new Claude
   Code `PostToolUse` hook, `herdr-plan-task` (matcher `Edit|Write|MultiEdit|Bash`), runs only when `HERDR_PANE_ID`
   is set:
   - It reads the hook JSON (`cwd`, `tool_input.file_path`) and resolves the git root of the file's directory, or else
     of `cwd`.
   - The map file is `$XDG_STATE_HOME/herdr-plan-task/<hash of HERDR_SOCKET_PATH>/<HERDR_PANE_ID>`. Pane IDs such as
     `w1:p1` repeat across Herdr servers, so the server's socket is part of the key.
   - If that root's branch name has a number, it writes `<root>\t<n>`.
   - If the root is a git repository whose branch has no number (the main checkout, unrelated work), it deletes the
     map. The agent has moved off the task.
   - A path outside any git repository leaves the map as it is.
   - One `git` call, no network, always exits 0.
2. **The pane's own directory.** Otherwise the pane's `foreground_cwd`: its git root and the first number in its
   branch name. This is plan-pane's rule, and it covers workers and herdr-team members started in a worktree.

A map entry older than 12 hours is ignored. Without either source, the pane gets no token (O2). The plan pane's "follow
the newest task" fallback is not used, because it would label every unrelated agent with someone else's task.

**A4. The reporter process.** `plan-sidebar.sh` is a new plugin script. A new `[[startup]]` hook starts it when the
Herdr server starts, the way herdr-radar runs its daemon. A new action, `sidebar`, starts it on demand, and the Home
Manager link step calls that action after each switch.

- **One per server.** It takes `flock` on `$HERDR_PLUGIN_STATE_DIR/sidebar-<hash of HERDR_SOCKET_PATH>.lock`. A second
  copy exits. A newer copy (different `HERDR_PLUGIN_ROOT`) sends `TERM` to the older one before taking the lock, so a
  deploy replaces the code.
- **Loop every 10 s.** Each pass:
  - `herdr agent list` gives the agent panes.
  - Each pane's task is resolved by A3.
  - The text is rebuilt only when the task files' mtimes changed, using a cache keyed on root and `n`.
  - Herdr is told only about changed tokens: set, or cleared with an empty value.
  - With 10 s passes and the cache, O3's 30 s is met without running `plan-status` for idle tasks.
- **Lifetime.** It exits when the socket is gone or `herdr` answers `server_not_running`.
- **Detach.** Herdr 0.9.5 pipes a plugin command's stdout and stderr, and waits for both readers to close before it
  records the command as finished (`src/app/api/plugins/runtime.rs`). The launcher therefore starts the loop with
  `setsid -f`, with stdin from `/dev/null`, and stdout and stderr redirected to `$HERDR_PLUGIN_STATE_DIR/sidebar.log`.
  The startup hook and the `sidebar` action then finish at once.

### B. herdr-plus layouts (O4–O5)

**B1. Package.** `pkgs/herdr-plus/default.nix` uses `buildGoModule`:

- **Source:** `cloudmanic/herdr-plus`, pinned to `f38df3570bea8f7ca71dc1ba11bce3b123d14402` (main, 2026-09-04,
  MIT). `go.mod` needs Go 1.26.2.
- **Plugin tree:** installs the binary and a plugin directory, `share/herdr/plugins/cloudmanic.herdr-plus`, holding
  the upstream `herdr-plugin.toml`.
- **Manifest patch:** drops the `[[build]]` steps, which call `scripts/build.sh` (it downloads a release binary when Go
  is missing) and the Windows entries. It points `./bin/herdr-plus` at the store binary.

`pkgs/default.nix` exposes `customPkgs.herdr-plus`.

**B2. Install.** `home/development/herdr.nix` links the plugin like zoetrope and plan-progress do:

- `xdg.configFile` puts the plugin tree in place.
- A `home.activation` step runs `herdr plugin link` when the registered manifest path differs.
- When herdr is not running it only warns, as plan-progress's step does.

**B3. Templates.** herdr-plus reads project and worktree layouts only from its config dir,
`~/.config/herdr/plugins/config/cloudmanic.herdr-plus` (`config.go`, `configBaseDir`). A repo can ship only quick
actions there (`<repo>/.herdr-plus/quick-actions/`). The layouts therefore take effect only inside the herdr TUI, when
the herdr-plus picker or a Herdr worktree event uses them. A plain terminal and herdr-app never see them.

`herdr.nix` holds one list, `herdrPlusProjects` (D2). Each entry is `{ name; dir; repo; agent ? "claude"; }`. The first
list is the 20 current workspace directories that are GitHub repositories. Home Manager writes two read-only store
files: the list as JSON, and the shared default tab below.

The default is one tab with three panes:

```toml
name = "NixOS"
working_dir = "~/.config/nixos"

[[tabs]]
name = "work"

[[tabs.panes]]
command = "claude"

[[tabs.panes]]
split = "down"
ratio = 0.3
command = "<store bash> <store>/nixos.freund/issues.sh"

[[tabs.panes]]
split = "right"
command = "<store bash> <store>/nixos.freund/actions.sh"
```

The two freund scripts are installed mode `444`, and the plugin manifest runs them through bash. The template does
the same, with the store bash path.

**B3a. Per-repo override (D5).** A listed repo may commit `.herdr-plus/layout.toml` at its root, holding only
`[[tabs]]` in the same format. When that file exists it replaces the default for that repo. Only repos in the list
are read: a layout runs commands when opened, so an unlisted clone's file is never used.

**B3b. Sync.** A new script, `herdr-plus-sync` (`home/development/herdr-plus-sync.sh`, on `PATH`), writes the
effective files as plain files in the config dir:

- **What it writes.** For each list entry, `projects/nix-<slug>.toml` (the tabs plus `name` and `working_dir`) and
  `worktrees/nix-<slug>.toml` (the tabs plus `repo = "<repo name>"`).
- **Which tabs.** The override if the repo has one, else the default.
- **What it changes.** Ownership is a marker, not the file name. Every file it writes starts with the line
  `# managed-by: herdr-plus-sync`:
  - It overwrites or deletes only files that carry the marker. A marked file whose project has left the list is
    deleted.
  - When the target name exists without the marker, it skips that project with a warning and leaves the file alone.
  - A hand-made `nix-*.toml` is never touched.
- **Validation.** An override replaces the default only when it passes the pinned herdr-plus layout rules:
  - it parses with `tomllib`;
  - its only top-level key is `tabs`, a non-empty list;
  - each tab has only `name`, `command`, `working_dir` or `panes`, and has `command` or `panes`, not both;
  - a tab has at most 4 panes, each with only `command`, `working_dir`, `split` and `ratio`;
  - `split` is `down` or `right`, and `ratio` is above 0 and below 1.

  Anything else is skipped with a warning, and the default is used for that repo. herdr-plus fails a whole layout
  load on one bad file (`worktree.go`), so a bad override must never reach its directory.
- **When it runs:**
  - at the Home Manager switch (activation step after the plugin link);
  - at Herdr server start (a `[[startup]]` hook in the freund plugin);
  - on demand, through the action `nixos.freund.layouts-sync`.

  A changed override therefore takes effect after a switch, a Herdr restart or that action.

Herdr-plus fills a herdr-created worktree from the worktree file on `worktree.created` and `worktree.opened`. The panes
run in the project or worktree directory, so `gh` follows that repo (O5). `prefix+alt+o` is bound to
`cloudmanic.herdr-plus.projects`. It is free in the 0.9.5 defaults and in the current custom keys.

**B4. The freund panes outside the plugin.** `issues.sh` and `actions.sh` already fall back to their own directory when
`HERDR_PLUGIN_ROOT` is unset. A template runs them with the store bash, by store path, the same files the freund plugin
links.

**B5. Hosts.** A new option, `programs.herdrSkill.visibility.enable` (default `false`), gates everything in A and B
and the herdr-plus key. It is set in `Users/olafkfreund/p620_home.nix` and `razer_home.nix` only. p510 imports the same
`Users/olafkfreund/herdr.nix` and keeps today's behaviour until the owner enables it there. The refresh change (C) is
inside the freund plugin and reaches every host that has it, p510 included. It only lowers API use.

### C. Refresh (O6)

`home/development/herdr-plugins/freund/lib.sh` changes `pane_timer` and `freund_rows`. Both panes and the existing
`prefix+alt+i` panes follow the same rule:

- **Every 60 s, a change probe.** The probe is a conditional `gh api` request with the last `ETag` (`If-None-Match`):
  - issues: `repos/{owner}/{repo}/issues?state=all&sort=updated&direction=desc&per_page=20`
  - runs: `repos/{owner}/{repo}/actions/runs?per_page=20`

  A `304` costs no quota and changes nothing. A new `ETag` triggers the existing `ctrl-r` reload through the pane's
  fzf socket. An issue opening or closing changes the first page of issues sorted by update time. A run starting
  changes the first page of runs.
- **Active runs.** A run can finish after 20 newer ones have started, outside page one. Each reload therefore records
  the IDs of runs not yet `completed`. Every probe also makes a conditional GET of `repos/{owner}/{repo}/actions/runs/<id>`
  for each of them, with its own ETag. A finished run changes that answer and triggers the reload. The pane then
  reloads within about 60 s of any start or finish (O6 asks for 2 minutes).
- **Repo lookup.** The repository (`owner/repo`) is resolved once when the pane starts, not on every probe.
- **Every 300 s, a full reload anyway.** This replaces today's 60 s, and the 10 s while a run is active. The
  active-run case is covered by the probe, because a running run's `updated_at` moves.
- **Probe failure.** Network or auth errors fall back to the 300 s reload and never stop the pane.

Cost for 20 projects with two panes: about 2,400 probes an hour, nearly all `304`, plus 480 full reloads an hour.

## Alternatives rejected

- **Plain `gh issue list` / `gh run list` panes run under `watch`, as in the screenshot.** The owner chose the freund
  panes (D3). `watch` would also lose their filter, preview and open-in-browser.
- **`herdr plugin install cloudmanic/herdr-plus` on each host.** Unpinned, its build step downloads a binary, and it
  differs per host. It breaks the flake-install constraint.
- **Home Manager writing the layout files directly as store symlinks.** It cannot read a repo's override at build time,
  because that would be an impure read of the working tree. herdr-plus also needs the files in a writable directory it
  shares with hand-made ones. The sync script handles both.
- **Templates only in each repo (no central default).** It needs a commit in all 20 repos and gives nothing to repos
  the owner does not control. The owner chose the central default plus override (D5).
- **A systemd user unit for the reporter.** It would need a new exception to the service hardening rule (AGENTS.md
  rule 2) and does not know which Herdr servers exist. The startup hook ties one reporter to each server.
- **The plan pane's "follow the newest task" rule for the sidebar.** It would put one task on every agent.
- **`pane.report_agent` with a state message.** That takes over lifecycle authority from Herdr's own Claude and
  Codex integration. Metadata tokens are the documented display-only path.
- **Webhooks for O6.** There is no public endpoint on the hosts. Conditional polling is free when nothing changed.

## Risks

- **Radar regeneration.** A radar bump that regenerates the frozen sidebar block drops the `$plan` row unless the
  `replaceStrings` still matches. The build check in the plan asserts that the row is present in every rows list.
- **A repo override runs commands when its project opens.** Only repos in `herdrPlusProjects` are read, and a change
  takes effect only at the next sync, so a pulled override is live after the owner's next switch, Herdr restart or
  `layouts-sync`. That is the same trust herdr-plus already gives a repo's own quick actions.
- **The sync and hand-made files.** The sync owns only `nix-*.toml`. A hand-made project with the same `name` shows
  twice in the picker.
- **Worktree layouts fire for every herdr-created worktree** of a listed repo, which starts a `claude` there. Our own
  tools create worktrees with `git worktree add`, which emits no Herdr event, so only Herdr's worktree UI and
  sessionizer trigger it. That is the intended use.
- **herdr-plus's path assumptions.** The README names `~/.config/herdr-plus/worktrees/` for layouts and the plugin
  config dir for projects. The plan checks the real path the binary reads (`HERDR_PLUGIN_CONFIG_DIR` first) before
  writing files there.
- **ETag stability.** GitHub may return a new ETag without a visible change, which only costs an extra reload.
- **`gh api` and `304`.** `gh api` may exit non-zero on a `304`. The probe reads the status line from
  `gh api -i` output rather than the exit code.
- **Reporter load.** It costs one `herdr agent list` per 10 s per server, and `plan-status` only on file changes.
- **Hosts.** p620 and razer only, by the B5 option. p510 is not deployed without the owner's OK.

## Verification

Pre-merge runtime checks run against the p620 branch build in the owner's Herdr session, as for #3630. The rest is
post-merge.

- **O1:** `test.sh` runs plan-progress with a fixture worktree for each row of the A2 table and asserts the token text.
  Live, on the branch build: `herdr pane get <pane>` shows `tokens.plan` for this manager's pane while it works in the
  #3634 worktree, and a screenshot of the sidebar shows the line under its row.
- **O2:** the no-task fixture asserts no `--token plan=` call. Two more fixtures:
  - a pane whose map points at a task, then has its hook see main-branch work, is cleared;
  - two sockets with the same pane ID keep separate maps.
- **O3:** a test starts the reporter on a fixture, appends an Evidence line, and asserts the new count is reported
  within 30 s of elapsed time.
- **O4:** `nix build .#…customPkgs.herdr-plus`. After the deploy, on p620 and razer:
  - `herdr plugin list` shows `cloudmanic.herdr-plus` enabled from the store;
  - the project names the picker lists match `herdrPlusProjects`.

  p510's built home configuration has no herdr-plus link and no `$plan` row (a read-only `nix eval`).
- **O5:** a `herdr-plus-sync` test with fixture repos asserts each of these:
  - without an override, the default's three panes (`down`, then `right`, each command the store bash plus a freund
    script);
  - a valid override replaces the default;
  - an override that parses but breaks the layout rules, such as `command` with `panes`, falls back to the default
    with a warning, and a healthy project beside it is still written;
  - a removed project's marked file is deleted;
  - an unmarked `nix-*.toml` and an unmarked file at a generated name are left alone.

  Every written file must parse with `tomllib`. The two pane commands, run in a fixture repo with a stub `gh`, start
  and print rows. Live, post-merge: open `NixOS` from the picker, and open a worktree of the repo with Herdr's
  worktree UI. Both give the layout.
- **O6:** `freund/test.sh` stubs `gh api -i`, and asserts each of these:
  - `304`, then `200` with a new ETag, gives one reload;
  - a recorded active run whose own GET changes gives one reload, while page one is `304`;
  - the repo lookup runs once per pane.

  Live, post-merge: the time from opening and from closing a test issue to the pane's reload, measured, is under
  2 minutes.
- **O7:** markdownlint passes on `docs/applications/herdr.md`. The doc names `$plan`, the hook, herdr-plus,
  `prefix+alt+o`, the host option, and how to add a project to `herdrPlusProjects`.
