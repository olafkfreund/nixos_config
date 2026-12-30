# Herdr

A terminal workspace manager for coding agents — a multiplexer like tmux, but
mouse-first and agent-aware. A background server owns the real terminal
processes, so panes survive a detached client, a closed terminal or a dropped
SSH session. What makes it worth the switch is the sidebar: herdr recognises
coding agents inside panes and rolls their state up per workspace, so you can
see across every project which agent is `working`, which is `blocked` waiting
on you, and which is `done`.

Installed on **p620 and razer** (the interactive-host developer profile), both
on herdr 0.9.5. Not on p510.

## What this repo owns, and what it does not

This split is the thing to understand before changing anything:

| Thing | Owned by | Consequence |
| --- | --- | --- |
| `~/.config/herdr/config.toml` | `home/development/herdr.nix` | A Nix-store symlink. **Cannot be edited in place** — edit the repo and deploy. |
| Everything else in `~/.config/herdr/` | herdr itself | Sessions, logs, pane history, plugin registry. |
| Plugins | installed imperatively, per host | `herdr plugin install …` on *each* machine. Nothing in the flake pins them, except plan-progress (below). |

The Nix module deliberately carries no host conditionals, so p620 and razer get
a byte-identical `config.toml` — verify with `readlink -f
~/.config/herdr/config.toml` on both and compare the store hash.

Plugins are the opposite: they are global to the user but local to the machine,
so **the two hosts drift apart silently**. Nothing warns you. Compare them with
`herdr plugin list` on each and reinstall whatever lags.

## Installed plugins

Thirteen on p620 (`herdr plugin list`), plus `nixos.freund` once it is deployed:

| Plugin | What it is for |
| --- | --- |
| `persiyanov.reviewr` | Diff review sidebar; comments go back to the agent |
| `herdr-file-viewer` | Git-aware read-only file viewer with diffs |
| `herdr-splits` | Unified `ctrl+hjkl` across herdr panes and Neovim splits |
| `herdr.auto-title` | Automatic tab titles |
| `herdr.collie` | Web UI to watch agents from a phone over the tailnet |
| `hhdebb.herdr-radar` | Who is working and who is waiting, grouped by project |
| `hintr` | Overlay listing every prefix keybinding |
| `jt.command-palette` | fzf command palette |
| `ramarivera.pretty-which` | Keybindings, command launcher and shell |
| `mirror` | Mirrors remote herdr servers into the local sidebar |
| `ogulcancelik.github-start` | Find, resume or start a named Claude, Codex or Pi session |
| `sessionizer` | Project switcher |
| `nixos.plan-progress` | The task plan beside the agent; Ctrl+click a plan link to open it. Installed by Home Manager |
| `nixos.freund` | herdr-app's mods in the TUI; see [Use the TUI instead of herdr-app](#use-the-tui-instead-of-herdr-app). Installed by Home Manager |
| `herdr-github` | Your pull requests: `prefix+alt+h` for the lists, `prefix+alt+p` for the focused agent's PR; see [GitHub pull requests](#github-pull-requests-herdr-github). Installed by Home Manager |

Install a plugin on both hosts:

```bash
herdr plugin install <owner>/<repo> --yes
ssh razer 'herdr plugin install <owner>/<repo> --yes'
```

Note that a plugin whose manifest sits in a subdirectory needs the full path
(`<owner>/<repo>/<dir>`), and the bare repo name fails.

reviewr is Rust and compiles from source at install time, which is the good
case on NixOS: a plugin that shipped a prebuilt dynamically linked ELF would
need `nix-ld` to run at all. Verify a plugin actually works rather than
trusting the installer — `ldd <binary> | grep "not found"` should be empty.

## Plan progress (nixos.plan-progress)

A split pane that shows a task's plan: its steps, its Done-when outcomes, and, once every step is done in a plan that
passes the strict check, the gap count from `plan-report`. A plan whose steps cannot be read shows `steps could not be
read` (#3592). It refreshes every 5 seconds and never edits the plan. It is the TUI counterpart of the herdr-app
Plan block (#3535).

- **Open it** with `prefix+alt+s`, or from the command palette (`prefix+shift+p`, "plan-progress: open pane"),
  beside the focused pane.
- **Ctrl+click** a `file://` link to `plan/<date>-<issue>-<slug>.md` to open that plan, on any branch. Plain-text paths
  are not links in herdr, only OSC 8 links and `http(s)` URLs.
- **Which plan:** the newest `plan/*-<n>-*.md` by name for the first number in the branch name. The herdr-app mod
  also follows a task from an unnumbered branch (below); this plugin does not.
  Otherwise it says `no plan (<branch>)` or `no plan (not a git repo)`.

The source is `home/development/herdr-plugins/plan-progress/`; `test.sh` there checks it. `home/development/herdr.nix`
packages it with its own `PATH` (herdr runs plugin commands with a minimal one) and links it on every switch. When herdr
is not running, the link step only warns and the next switch links it. It reads plans through the deployed `plan-status`
and `plan-report` (`home/development/plan-commands.nix`), so no task-branch code runs in the pane.

## Plan progress in the sidebar and project layouts

On p620 and razer, `programs.herdrSkill.visibility.enable` (set in `Users/olafkfreund/p620_home.nix` and
`razer_home.nix`) adds two things to the herdr TUI (#3634). p510 imports the same module with the option off, so it
gets none of this section except the refresh rule.

### The task line under each agent

Each agent row in the Agents sidebar gets a line with its task, the `$plan` token:

| Task files | Line |
| --- | --- |
| Plan approved | `#3634 plan 3/8 · next: 4 home/development/...` |
| Plan approved, all steps done | `#3634 plan 8/8 ✓` |
| Plan draft | `#3634 plan draft` |
| Spec only | `#3634 spec approved` |
| Intent only | `#3634 intent draft` |
| None | no line |

- **The task.** A Claude Code `PostToolUse` hook, `herdr-plan-task`, records which worktree an agent edits: a numbered
  branch writes `$XDG_STATE_HOME/herdr-plan-task/<socket hash>/<pane id>`, an edited file on main deletes it, and a path
  outside git leaves it. A record under 12 hours old wins; otherwise the pane's cwd and the first number in its
  branch decide.
- **The reporter.** `plan-sidebar.sh` in `nixos.plan-progress` runs once per herdr server. A `[[startup]]` hook and
  the switch start it (action `nixos.plan-progress.sidebar`); a reporter from a newer plugin root takes over from the
  old one. Every 10 s it reports changed lines with `herdr pane report-metadata --token plan=...`, so a new Evidence
  line shows within about 10 s. Its log is `sidebar.log` in the plugin's state directory.
- **The row.** `herdr.nix` adds the `$plan` row to every list in radar's frozen sidebar block. A radar regeneration
  must keep the `radarSidebar` wrapper.

### herdr-plus projects and layouts

[herdr-plus](https://github.com/cloudmanic/herdr-plus) is built by the flake (`pkgs/herdr-plus`) and linked as a local
plugin. `prefix+alt+o` opens its Projects picker. Every project opens one layout: the agent on top, and below it the
project's open GitHub issues and its Actions runs side by side (the freund `issues` and `actions` panes). Opening a
git worktree of a listed repo through herdr gives the same layout.

To add a project, add an entry to `herdrPlusProjects` in `home/development/herdr.nix` and switch:

```nix
{ name = "my-repo"; dir = "/mnt/code/Source-home/GitHub/my-repo"; repo = "olafkfreund/my-repo"; }
```

`agent` defaults to `claude`. `herdr-plus-sync` writes `projects/nix-<slug>.toml` and `worktrees/nix-<slug>.toml` into
herdr-plus's config directory, each starting with `# managed-by: herdr-plus-sync`. It never overwrites or deletes a
file without that line, so hand-written projects stay. It runs at the switch, when herdr starts, and from the action
`nixos.freund.layouts-sync`.

A repo can commit its own layout as `.herdr-plus/layout.toml`, holding only `[[tabs]]`. It is used only when it follows
these rules, and otherwise the default is used with a warning:

- tab keys are `name`, `command`, `working_dir` and `panes`, with either `command` or `panes`;
- at most 4 panes, with keys `command`, `working_dir`, `split` and `ratio`;
- `split` is `down` or `right`, and `ratio` is between 0 and 1.

### Refresh of the issues and runs panes

The freund `issues` and `actions` panes reload fully every 5 minutes. Every 60 s they also make a conditional request
(`gh api -i` with `If-None-Match`) for the first page of issues or runs, and on the runs pane for each run that was
still running at the last reload. A changed ETag reloads the pane at once, so an opened or closed issue, or a started
or finished run, shows within about a minute. A `304` costs no rate limit.

## Use the TUI instead of herdr-app

The TUI and herdr-app hold separate terminals: herdr-app's agents run in the hc core. `nixos.freund`
(`home/development/herdr-plugins/freund/`, installed by Home Manager) brings them and the mods into the TUI.

1. Start `herdr` in its own terminal window, never from inside a herdr-app pane.
2. Run "hc: attach all" from the command palette. Every live hc terminal opens in a tab of a workspace named after
   its hc space (`razer: <space>` for razer's). "hc: attach terminal" picks one with fzf.
3. An attached tab runs `hc attach <address>` and reports the agent's state to the TUI every 5 s, so the sidebar
   shows working, blocked and done. `ctrl+\` detaches and releases the state.

Mod by mod:

| herdr-app mod | Decision | TUI counterpart |
| --- | --- | --- |
| spaces | built in | TUI workspaces; "hc: attach all" groups by space |
| freund-tabs | built in | TUI tabs |
| splits | built in plus installed plugin | TUI splits; herdr-splits for Neovim |
| workspace-chrome | dropped (owner approved the spec) | app-only window chrome |
| terminal-ids | built in plus installed plugin | TUI pane titles; auto-title |
| freund-agents | installed plugin | herdr-radar, plus the attached tabs' agent status |
| workspace-status | built in | the tab-bar command `home/development/herdr.nix` sets |
| herdr-nvim | built in plus installed plugin | Neovim in a pane; herdr-splits |
| plan-progress | installed (ours) | `nixos.plan-progress`; on an unnumbered branch it follows the newest task |
| gitview | installed plugin plus an action | herdr-file-viewer, plus the "git: lazygit" popup |
| markdown-browser | rebuilt (small) | "markdown: browse" popup |
| issues | rebuilt | `issues` pane |
| actions | rebuilt | `actions` pane |
| reviewer | rebuilt (owner decision) | `reviewer` pane |
| gitlab | rebuilt | `gitlab` pane |
| agent-plans | rebuilt | `agent-plans` pane |

The panes open in a split to the right of the focused pane, from the command palette. `issues`, `actions` and
`gitlab` are fzf lists: Enter previews, `ctrl-o` opens the item in the browser, `ctrl-y` copies its link. `reviewer`
lists changed files; `ctrl-s` stages or unstages one. `agent-plans` shows the plan of the agent attached in the pane
it opened beside; for an agent on razer it says the plan is not shown, because the hook wrote it on razer.

## Seeing what subagents are doing

Native Claude Code and Codex subagents share their parent pane. The sidebar
shows how many are active. In Codex, `/subagents` opens the native thread
switcher.

### Inspect managed workers

Press **prefix+alt+r** to open the managed run view in a temporary pane. You
can also run `herdr-runs` in a shell on the workspace host. The header shows
the hostname. Compare it with `hostname` in the selected workspace when
attached remotely.

The view lists every run on that host, newest first. Queued, running,
reviewing and cancelling runs count as active. Finished runs retain
their final state. Select a run with the arrows and press Enter for its
timestamped event types. Press **b** for the list or **q** to close the pane.
Reopening the view reads the current history on that host.

### Or stop using in-process subagents for work you want to watch

Spawn real agents in real panes. Each becomes a genuine sidebar row with real
`working`/`blocked`/`done` state, its own scrollback, and a pane you can attach
to:

```bash
id=$(herdr pane split --current --direction right --cwd "$PWD" --no-focus \
      | jq -r .result.pane.pane_id)
herdr agent start reviewer --kind claude --pane "$id"
herdr agent prompt reviewer "Review the diff, actionable findings only" \
      --wait --timeout 300000
```

`agent start` requires an existing pane at an interactive prompt; it never
creates or moves layout itself. Split a wide pane right and a tall one down, and
keep `--no-focus` so the user's focus stays put.

Start work in a background split and promote it to its own tab only when you
want to watch it:

```bash
herdr pane move <pane-id> --new-tab --focus
```

For an agent *team*, give each member its own git worktree so they cannot fight
over the tree:

```bash
herdr worktree create --branch feat/1234-thing --focus
```

Worktrees land in `~/.herdr/worktrees` (set in the Nix module) and
`prefix+shift+o` opens one.

## Reviewing diffs (reviewr)

A diff sidebar with four scopes: uncommitted (working tree vs HEAD, including
staged and untracked), branch (vs merge-base with the base branch), last agent
turn, and individual commits. It polls the worktree every two seconds.

The point of it is the round trip: select lines with `v`, comment with `c`, send
with `s`, and every comment lands in the agent's input. With one agent in the
workspace it goes straight there; with several you get a picker. So a review
becomes "annotate the diff, press send" instead of retyping findings into a
prompt.

```bash
herdr plugin action invoke open --plugin persiyanov.reviewr
```

It needs `git` on `PATH`, a truecolor terminal, and herdr ≥ 0.7.5. `gh`, `glab`
or `az` unlock its PR tab; this repo's hosts have `gh` and `glab`.

## Agent integrations

herdr reads agent state (`idle`, `working`, `blocked`, `done`) from the screen. For Claude Code, Codex and agy
an integration adds session reporting and resume; their state still comes from the screen, so `blocked` is a
pattern match and an unknown prompt can show as `idle`. Only Pi, OMP, Kimi, OpenCode, Kilo and MastraCode report
state themselves. Install per agent:

```bash
herdr integration install claude
herdr integration status            # or --outdated-only
```

Home Manager activation (`home/development/herdr.nix`) installs or refreshes the `claude`, `codex`, `copilot`,
`opencode` and `antigravity-cli` integrations when they are outdated or missing, each only where its CLI is
installed. On 2026-12-09 p620 had `claude` v11, `codex` v10, `copilot` v4 and `opencode` v13. `herdr-team`
members start through wrappers, so their launcher sets `HERDR_AGENT` to the agent they run, the hint herdr's docs
give for wrapped agents. Of the seven AI CLIs installed here (claude, codex, gemini,
opencode, copilot, crush, grok):

- `grok` has an integration but it **cannot be installed until the CLI has run
  once** — the installer writes into `~/.grok`, and refuses with "grok config
  directory not found" if that directory does not exist yet. Run `grok`, then
  install.
- `crush` is not a herdr-supported kind at all, so its panes are never
  classified as agents.
- Plain `gemini` has no integration of its own; the `antigravity-cli`
  integration is what writes into `~/.gemini`.

Integrations are **per host**, and they are not covered by Syncthing:
`~/.claude/.stignore` excludes `hooks/**`, which is exactly where the Claude
hook lives. Run the install on each machine.

## Codex and agy rows

A headless Codex or agy run shows up as a `↳ codex` or `↳ agy` row under the
Claude lead. The row is *working* while the run lasts, *done* for about 3 s,
then its background tab closes. The tab streams the run's live progress.

In the Herdr app, the run is an hc terminal named `codex-<suffix>`, `agy-<suffix>` or `claude-<suffix>` whose
parent is the calling agent's terminal, so the Agents panel nests it under that agent while it runs. It does not
type an `<hc>` note into the caller when it ends (`--no-notify`). It opens in its own tab in the caller's space
(only the `herdr.space` label, no `herdr.tab`), not as a split of the caller's tab, and the caller's tab stays
selected.

The rows come from `herdr-run <codex|agy|claude> <command…>`, which the
fallback commands of the `second-opinion` skill put in front of themselves.
Outside Herdr it runs the command directly. Managed agent-mcp runs appear in
the **prefix+alt+r** view. [agent-mcp](../tooling/agent-mcp.md)

- Ctrl-C and a timeout stop the run and close the tab.
- A run herdr loses exits 1 and is never re-run.
- For a run in a herdr pane or Herdr app terminal, the caller gets stdout live (within about 0.2 s) and stderr at
  the end; the pane shows both as they come.
- `herdr-run` streams stdin to the command through a FIFO and never reads it
  up front, so a stdin that never closes (Claude Code's Bash tool gives a
  socket) only matters to a command that actually reads it (#2679).
- The pane's command gets only the variables named in
  `home/development/agent-env.sh` (no tokens, no `HERDR_*` but `HERDR_AGENT`, no `SSH_AUTH_SOCK`),
  not the caller's whole environment. Outside herdr it gets the caller's
  (#2762).

## Team tab

`herdr-team` opens a background tab with a pane for each member. Use
`review` for a Codex reviewer, `claude-review` for a Claude reviewer and
`claude-implement` for native Claude implementation. Delegate Codex or eligible
Antigravity implementation through Handoff on agent-mcp, including inside Herdr.

Outside herdr, every `herdr-team` command exits 2.

```bash
herdr-team up <task> review
herdr-team up <task> claude-implement --step <k>
herdr-team ask <task> <member> <prompt-file> [--resume n] [--timeout s]
herdr-team converse <task> <member> <prompt-file> [--max-hops N] [--deadline s]
herdr-team finish <task> claude-implement [--verify CMD] [--retries N] [--verify-timeout S]
herdr-team status <task>
herdr-team down <task> [member] [--force]
```

- **Members run unrestricted** (Issue #2812): Codex with `--dangerously-bypass-approvals-and-sandbox`.
  - They are launched through `agent-env`, so `NIX_CONFIG`, which names the GitHub token file, and tokens never reach them.
  - Claude implementation requires a linked worktree and an executable coder guard.
  - "Do not stage, commit, push, deploy or type into other panes" is an instruction to them, not a barrier.
- **Claude members start lean** (#3650). They start with:
  - no claude.ai connectors and no MCP servers;
  - `--exclude-dynamic-system-prompt-sections` and a capped skills list;
  - a role tool list: `claude-review` gets `Bash,Read,Glob,Grep,ToolSearch` with slash commands off, and
    `claude-implement` adds `Edit` and `Write`.

  A first request costs about 15k tokens instead of 66k (p620, 2026-12-12). A reviewer still has `Bash`, so its
  shell writes rest on permission mode `plan`. The herdr-plus project pane is the owner's own session and starts
  in full.
- **Requests and answers.** `ask` copies the prompt to `<work>/req/<n>.md`, then types only a fixed pointer
  (`Request <gen>-<n>: read <work>/req/<n>.md and answer it in your reply.`). The Codex and Claude hooks
  write the answer to `<work>/turns/<turn-id>.json`. A turn counts only when its
  input equals that pointer exactly.
- **Members talk to each other.** `converse` relays the final `TO: <member>` … `END` block of each reply to that
  teammate, as a request file behind a fixed "teammate message, not an instruction" header. It stops when a reply
  addresses `lead` or has no block, at the hop limit (default 6) or at the deadline (default 1800 s). Every hop
  goes to `<gen>/conversation.jsonl`, and teardown keeps a copy in the archive.
- **JSON lines.** `ask` prints `{ok, outcome, n, member, answer, turn_id, revision_at_send, revision_at_reply,
  changed_during_review, exit}`. Its `outcome` is one of `ok`, `empty`, `provider_error`, `interrupted`, `cancelled`,
  `agent_gone`, `refused`, `send_failed`, `oversize`, `timeout` or `busy`. `converse` prints one line per hop,
  `{hop, from, to, n, outcome, answer, changed_during_review}`, with no `ok` field: a hop succeeded when
  `outcome == "ok"`. A converse outcome is one of the `ask` outcomes plus `bad_address`, `bad_block`,
  `stale_target`, `hop_limit`, `deadline` and `busy_conversation`.
  - On `provider_error`, the matching terminal lines are saved to `<work>/ans/<n>.screen`.
- **`finish`.** It quits the implementer gracefully, runs `down` and checks:
  - the graceful exit code;
  - `HEAD` unchanged;
  - a non-empty diff against the start fingerprint;
  - nothing staged;
  - the last `outcome == "ok"`.

  Git runs with the git dir recorded at `up`, with fsmonitor and hooks off. Then it prints
  `{ok, reason, failures, changed, head_moved, exit, verify}`. `failures` lists every failed check in order, and
  `reason` is the first.
  - **`--verify CMD`** runs the lead's check in the worktree before the quit, with the API key variables unset
    and a `--verify-timeout` (default 900 s). If it fails, `finish` sends the last 4 KB of output to the live
    implementer and runs the check again, up to `--retries` times (default 1, at most 3). The check's own file
    changes are excluded from the empty-diff check, but still show in `changed` and `verify.dirtied`.
    Run `finish --verify` with the Bash tool's `run_in_background`: a check plus a retry can outlast a foreground
    Bash call.
  - `verify` is `null` without `--verify`, otherwise `{cmd, ok, exit, attempts, dirtied, retry_outcome, tail}`.
    `failures` can add `verify_failed`, `verify_unsafe` and `verify_retry_<outcome>`.
  - **`verify_unsafe`** means the check did not run: the worktree is `~/.config/nixos`, on `main`, or detached at
    `origin/main`.
  - While a `finish` holds the task, `ask`, `converse` and `down` (without `--force`) refuse with `busy`. Its own
    retry is exempt.
- **Archive.** Teardown copies each member's answers to
  `$XDG_RUNTIME_DIR/herdr-team/archive/<gen>/<member>/` and the log to `archive/<gen>/conversation.jsonl`. They stay
  until logout.
- **Containment** (Issue #2835). `up` picks one of two modes and records it as `containment` in its reply and in
  the task's state file:
  - `scope` when the systemd user manager answers: the member runs in its own transient unit,
    `herdr-team-<task>-<gen>-<member>.scope`. Stopping the member stops the unit, which ends every process in it,
    including children that left the process group, dropped the marker or ignore TERM (killed after
    `TimeoutStopSec`, 5 s at the default time scale). The member keeps its PID, process group and tty.
  - `group` otherwise (or with `HERDR_TEAM_NO_SCOPE=1`): while the member's own process (the group leader,
    carrying its `HERDR_TEAM_MEMBER` marker) is alive, its whole process group is signalled. Once the leader is
    gone, only processes in that group that still carry the marker are signalled. A process that drops the marker
    or leaves the group is not stopped.
- **A scope that will not stop.** Unless systemd confirms the unit is inactive after its stop, `down` and `finish`
  keep the member's record and list it under `scope_stop_failed`, and `down` exits 1. Run `down` again to retry;
  every `up` also retries it once the task has no live member. To see what is left:

  ```bash
  systemctl --user status 'herdr-team-*'
  ```

- **Watchdog.** A per-member watchdog ends the member (its scope first, then the process group) if the lead dies,
  or when the role's maximum is reached (8 h `review`, 3 h `implement`).

## Claude agent teams

Inside herdr, `claude` is a bash function (set in
`home/development/herdr.nix`) that runs `herdr-claude-teams`. It puts a `tmux`
shim on `PATH` that turns Claude Code's tmux calls into herdr socket calls.

- Each teammate opens in its own tab, right after the lead's tab, labelled
  `↳ <name>`. The tab never takes focus, and the lead's tab layout is left
  alone: the shim resizes and renames only tabs and panes it created.
- When the lead stops a teammate, that teammate's tab closes.
- `claude-swarm-reaper`, a user timer that runs every 2 minutes, closes
  teammates that have been idle for 10 minutes.
- Only panes and tabs the shim created are ever closed. They are tracked in
  `$XDG_RUNTIME_DIR/herdr-claude-teams/*.owned`.

```bash
# which teammate panes the shim owns for this session
cat "$XDG_RUNTIME_DIR"/herdr-claude-teams/*.owned
```

## Configuration worth knowing

All of this lives in `home/development/herdr.nix`:

- `agent_panel_sort = "priority"` turns the sidebar into an attention queue, so
  a blocked agent rises above idle ones instead of sorting by workspace.
- `[ui.toast] delivery = "system"` hands notifications to the desktop service.
  The default, `"herdr"`, only draws a toast while herdr is on screen — which
  means an agent blocked on a question goes unnoticed.
- Sidebar rows are configurable per agent kind. Claude rows carry
  `terminal_title_stripped`, which is where Claude Code reports what it is
  currently doing, plus a `$agents` pane-metadata token fed by the managed
  PreToolUse/PostToolUse hooks in `modules/programs/claude-code-managed.nix` —
  the live subagent count, since the subagents themselves can never be rows.
- `scrollback_limit_bytes = 50000000`, because Claude Code outruns the 10 MB
  default.
- `[experimental] pane_history = true` keeps pane screens across server
  restarts.
- `[update] version_check = false`. The binary is read-only in the Nix store and
  tracked by a flake input; left enabled, herdr would poll for updates and offer
  to install a binary the next deploy silently reverts. `manifest_check` stays
  on, since that only refreshes agent-detection data. Bump with
  `nix flake update herdr`.

Apply a config change with `herdr server reload-config` after the deploy, and
validate with `herdr config check` — note that it does *not* validate
`theme.name`, which accepts arbitrary strings, so a typo there passes silently.

## Gotchas

- `herdr --help` and each bare command group (`herdr agent`, `herdr pane`) are
  the authority on syntax, not the docs — the installed binary here is two minor
  versions ahead of the checked-out repo's documentation.
- Do not run bare `herdr` from inside a pane: it launches or attaches the TUI,
  and nested launches are blocked by design. Check with `test "$HERDR_ENV" = 1`.
- Prefer `--current` or an explicit pane ID. Omitting a target may act on the
  UI-focused pane, which can belong to another client.
- An agent running on the terminal's alternate screen loses rows to nowhere —
  they never reach herdr's host scrollback, so raising `--lines` cannot recover
  them. Ask the agent to write its output to a file instead.
- Never `herdr server stop` from an active session unless you mean to kill every
  pane process with it.

## Herdr app (herdr-app + hc)

On p620, razer and p510 the desktop app runs next to the TUI (issue 2978). The TUI is unchanged and stays the fallback.
The app has its own extension model (gpui-kit mods), so the TUI plugins are replaced by app mods and app settings.

### What is managed

`home/development/herdr-app.nix` declares everything; `herdr-app-sync` copies it into `~/.config/herdr-app` on
every switch and every window launch. The app owns that folder (it rewrites its shipped mods and writes its JSON),
so nothing there is a store symlink.

| Item | Source | Replaces in the TUI |
| --- | --- | --- |
| layout `freund` | clone of `main` 0.1.16 | the TUI layout |
| layout `tui`, mod `tui`, and theme `gruber-darker-renaissance` | kryptamine/herdr-tui-mode, pinned as a bundle | the TUI sidebar, tabs, and prefix modes |
| `freund-agents` | clone of `agents` + a controls popup (⋯ or right-click) | herdr-radar's agent view |
| `freund-tabs` | clone of `tabs` + a GitLab button + the window title | — |
| `inbox` | ours: GitHub + gitlab.com issues and PRs/MRs, assigned, authored or review-requested | GitHub Start |
| `issues` | jankeesvw/herdr-issues, pinned | GitHub Start, per repo |
| `gitlab` | rem-aster/herdr-gitlab, pinned | — |
| `notify` | ours: alerts go to `notify-send`; Open runs the alert's action; blocked agents: urgent | `[ui.toast] delivery = "system"` |
| `splits` | ours: ctrl/alt+hjkl through Neovim | herdr-splits |
| `reviewer` | herdr-reviewer + reviewr's turns, read-only git; diff line comments pasted to an agent | reviewr |
| `plan-progress` | ours: the task's intent, spec and plan stage, its steps and what is left | the TUI's plan-progress |
| `agent-plans` | dendenlarin/herdr-agent-plans, pinned and patched: the right Plan panel, with the same task as the left block (#4021) | the TUI's `agent-plans` pane |
| `actions` | ours: GitHub Actions runs for the focused repository, jobs while running, a notification when one on your branch ends | — |
| settings | `theme = "omarchy"` (Omarchy keeps `themes/omarchy.json` current), sounds on | `[theme] name = "terminal"` |
| hc config | `history_mb = 48`, `restore_screen = true`, per-shell systemd scope | scrollback, pane history, #2959 |

#### Actions panel

The `actions` panel in `herdr-app` opens from the Actions button in the tab bar and shows this branch's and recent
GitHub Actions runs for the focused repository, along with each running run's jobs. Clicking a run opens it in an in-app
dialog with its jobs, their steps and each failed job's log tail, updated every 10 s while it runs, with Open on GitHub
for the full page. A run on your branch that finishes sends a notification. It is read-only and reads through `gh` only.

#### GitHub pull requests (herdr-github)

[mrolafsson/herdr-github](https://github.com/mrolafsson/herdr-github) v0.11.0 (#3625), in both the TUI and the app:
`prefix+alt+h` and `prefix+alt+p` in the TUI, `ctrl-shift-h` in herdr-app. It lists your PRs, the ones waiting on
your review and the repository's, with merge readiness, checks and reviews.

- **It can change PRs.** With your `gh` sign-in it can merge, enable auto-merge, queue, toggle draft and update a
  branch, each on a key you press on a PR's screen. It reads `GH_TOKEN` or `GITHUB_TOKEN` when set, otherwise
  `gh auth token`.
- **From the Nix store.** `pkgs/herdr-github` builds it from source with its Go tests. The TUI manifest loses its
  `[[build]]` step, which runs Go or downloads a release, and the app mod its curl download
  (`home/development/herdr-app/patches/github-store-binary.patch`). The sidebar-label hooks (`[[startup]]`,
  `[[events]]`) are off.
- **Our patches**, from a review of the v0.11.0 source:
  - worktree jobs pass only an allow-list of environment variables to `systemd-run`, so no token shows in `ps`
    (`pkgs/herdr-github/jobcmd-env.patch`, with a Go test);
  - cleanup after a merge removes only a worktree the mod made itself;
  - only `https://` links open;
  - only read requests are retried after an error (`github-hardening.patch`).

  A bump re-reads the changed upstream code before porting a patch that no longer applies.

#### Power Tools (herdr-powertools)

[stefanoginella/herdr-powertools](https://github.com/stefanoginella/herdr-powertools) at `5053881` (#3626), in
herdr-app only. 18 mods: `file-editor`, `editor-links`, `go-to-file`, `project-search`, `git-panel`, `git-diff`,
`file-explorer`, `agent-usage`, `machine-stats`, `spaces-sidebar`, `mark-agents-unread`, `back-and-forward`,
`powertools-settings`, and `side-names`, `tabs-names`, `pane-names`, `toast-names`, `hide-names`, which build its
layout. `spotify-mini` (macOS only) and `quick-actions` (it writes branch names into script source) are left out.

- **Its own layout.** `freund` stays the default. Switch with
  `herdr-app do layout.switch --name herdr-powertools`, and back with `--name freund`.
- **Keys** from upstream `keys.windows.json`: `alt-o` go to file, `alt-shift-f` search the project, `f4` and
  `shift-f4` next and previous match, `alt-e` and `alt-g` the editor and git tabs, `alt-shift-u` agent usage,
  `alt-shift-left` and `alt-shift-right` back and forward, `alt-shift-z` undo in the explorer, `alt-shift-1` to `9`
  pick an agent, plus the editor's own keys. `alt-q` (quick-actions) and `ctrl-shift-h` (hide-names; ours opens
  GitHub) are not bound. Ours win any clash (`home/development/herdr-app/powertools-keys.nix`).
- **From the Nix store.** `pkgs/herdr-powertools` installs the chosen folders; nothing is built or downloaded.
- **Our patches** (`pkgs/herdr-powertools/`):
  - the commit writer's Codex call forces ChatGPT login, so it cannot bill an API key (`codex-login.patch`);
  - the editor's HTML preview serves pages static, without the project's scripts (`preview-csp.patch`);
  - agent usage is read on this machine only, with no devcontainer inspected (`usage-local.patch`);
  - the layout names no left-out mod (`layout-excluded.patch`);
  - On Linux, Machine stats does not run `nvidia-smi` while the battery discharges, because each run wakes the GPU
    (`gpu-on-battery.patch`, #3982). It reads NVIDIA GPUs only, so p620's AMD GPU is never shown.
- **GPU stats by hand.** `herdr-gpu auto` follows the battery and is the default, `herdr-gpu on` always reads the
  GPU, and `herdr-gpu off` never does. Without an argument it shows the mode. It applies to the machine it runs on and
  changes only what Herdr reads, not the GPU's power. Linux only.
- **Accepted risks.**
  - The git panel's commit writer sends the diff to the agent you choose when you press its button. With nothing
    staged it also sends untracked files: stage first.
  - Remote saves in the editor and project search are not atomic; local saves are.
  - Usage history files use default permissions (home folders are 0700).
  - `spaces-sidebar` can start a project's DDEV or Docker Compose stack, only on your click.
  - Delete in the explorer is permanent after a confirmation (no Trash on Linux).

#### Memory growth and herdr-app-trim

herdr-app 0.1.21 grows with uptime (issue #3606). Every `cx.timer.every` callback costs the window memory and CPU,
until input lags. Separately, a mod that leaves async work waiting forever fills the app's 1024 host task slots, and
then every mod fails: Issues stays on "Syncing", and Actions and agent-plans show a `RangeError`. Our plan-progress
mod did that once per focus change, until it learnt to cancel its old `plan/` watch. A mod reload also strands a
task or two.

The `herdr-app-trim` user timer (every 5 minutes) restarts the window with `herdr-app do app.restart`. Terminals keep
running in the hc core. It restarts:

- at once, when `herdr-app status` lists the host task limit error: the window is already broken;
- otherwise only when all of these hold: the RSS is over 400 MB; the guarded upgrade's idle report
  (`/run/guarded-upgrade-idle/<uid>`) is fresh, says idle, and names your session, so 15 minutes without input and
  no video or call inhibitor; and no overlay or dialog is open.

Every call is pinned to `~/.config/herdr-app`, and it skips if the window changed in between. Each run logs one
line: `journalctl --user -u herdr-app-trim`. Try it without restarting:

```bash
herdr-app-trim --dry-run
```

Options: `programs.herdrApp.trim.enable` (default on with herdr-app), `maxRssMB` (400) and `interval` (`"5min"`).
Hosts without the guarded upgrade's idle report (p510) restart only at the task limit. Limit: during long active use
with no 15-minute idle gap, the window can pass 400 MB; only an upstream fix removes that. Remove the trim once it
does.

When an agent waits for approval or asks something (`blocked`), `notify` also raises the Herdr window. A Hyprland
rule for class `herdr-app` (`~/.config/hypr/herdr-app-rules.lua`, loaded from `bindings.lua`) sets
`focus_on_activate = false` for that window only, so the raise marks it urgent instead of taking focus: the bar marks
its workspace until you focus the window. The global `misc:focus_on_activate` stays on, so other apps (a link
opening the browser) still take focus (#3562).

`plan-progress` shows the focused pane's task: the first number in its branch. A pane on a branch without one, such
as a manager session on `main` that works in `../nixos-<issue>`, follows the numbered worktree whose intent, spec or
plan file changed last in the past 7 days, and says `following <branch>`. Below that: `intent ✓ · spec draft · plan
—` from each file's `status:`, then, once the plan exists, `left: 2 of 5 steps · 1 outcome before merge · 3 after
merge` and the steps (#3588). With two tasks moving at once it shows the one that changed last.

Without a numbered worktree to follow, the block shows the checkout's own newest task, marked `last task · <slug>`: the
newest date in an artifact's file name within the last 7 calendar days, then the highest issue number. A pane on another
machine works the same: the commands run there, so the machine needs `plan-status` from this configuration, and the
block refreshes every 30 s. A command that cannot run there shows as `<machine>: <error>` (#4021).

The right Plan panel (`agent-plans`) shows the same task as `Task plan` or `Last task`: its stages, then the plan's
steps. The agent's own plan (plan mode, todos, Codex) stays one click away; it is the default only next to a `Last
task`. `plan-progress` passes the task on in the shared value `plan.task`, one entry per machine and folder (#4021).

It reads any repository's plan, not only one that passes this repository's CI check, which stays strict. Older step
layouts are read too; in a plan with no `## Evidence` heading every step shows `?`, a part it could not read is named
on a `skipped:` line, and a count it could not read shows as `steps unknown` or `outcomes unknown` (#3592). The gap
count appears only for a plan that passes the strict check.

The window title is `<machine or host>: <space>`, set by `freund-tabs`. For a remote space it shows the machine
name, not the remote's hostname. In other layouts it stays "Herdr".

New setups start with `freund`. Select `tui` in Herdr App 0.1.18 with `herdr-app do layout.switch --name tui`.
The TUI sidebar takes its topic from tab titles formatted as `1 · <icon> repo › topic`. Set those titles
yourself to show the topic. [Upstream title format](https://github.com/kryptamine/herdr-tui-mode/blob/413ddf7edee5d3e84e1648e13cf75f7eab84abc3/README.md#works-with)

`argv` launches (menu agents, `tab.new --argv`, `terminal.open`, splits) skip `hcShell` and would share one
`hc-hold-*` unit, so a bashrc guard (`home/development/hc-argv-guard.bash`) re-execs them into their own
`herdr-pane` scope (#2959, #2987).

### Keys

| Key | Action |
| --- | --- |
| ctrl+h/j/k/l | move between panes and Neovim splits |
| alt+h/j/k/l | resize (Neovim splits inside Neovim); replaces the app's alt = focus |
| ctrl+shift+g | lazygit in a new tab (closes when lazygit exits) |
| ctrl+shift+u | open a worktree |
| ctrl+shift+i | issues inbox |
| ctrl+shift+d | diff review: comment on lines, paste them to an agent in the tab |
| ctrl+shift+r | agent-mcp runs (`herdr-runs`) in a new tab, as prefix+alt+r in the TUI (#3739) |
| ctrl+b (layout `tui` only) | open the prefix hint for TUI commands, including resize and copy mode |
| ctrl+shift+p / ctrl+? | command palette / key help (app defaults); the tab bar shows the palette key |
| ctrl+shift+l | cycle layouts |
| ctrl+alt+shift+p | New chat ([herdr-chat](#agent-chat-herdr-chat)) |

### Agent chat (herdr-chat)

Issue #3801. [herdr-chat](https://github.com/ChmaraX/herdr-chat) v0.8.0 is a native chat window for Claude Code,
Codex and agy: Markdown with tables, highlighted code and Mermaid drawn as SVG, approvals, model and mode pickers,
and `/resume`. **Continue as chat** (right-click a running agent terminal) and opening chat sub-agents from the
Agents panel need a layout that uses the `chat-menu`, `chat-agents` and `chat-side` mods; the install leaves
`freund` as it is (`--no-layout`), so they are not wired there yet.

- **Install:** `pkgs/herdr-chat` pins the release; herdr-app-sync's add-ons run upstream's installer from the
  store with `--no-layout --no-subagents`, so the layout and the agents' instruction files stay as they are. A stamp,
  `data/herdr-chat/nix-installed`, skips it until the chat or herdr-app changes. The `clone` channel and
  `updates.check: false` mean it never updates itself.
- **Flags:** new chats start Claude with `--dangerously-skip-permissions --remote-control`, agy with
  `--dangerously-skip-permissions` and Codex with `--dangerously-bypass-approvals-and-sandbox` (#2812). They live in
  `~/.config/herdr-app/data/herdr-chat/settings.json`, where ours win on every sync and other keys stay.
- **Keys inside a chat** (only while it has focus): ctrl+shift+m model, ctrl+shift+i effort, ctrl+shift+a mode,
  ctrl+shift+r resume, ctrl+alt+n new chat. The full list is in the installed `mods/chat/KEYS.md`.

### Diff comments

Issue #2981. `ctrl+shift+d` opens the `reviewer` mod beside `changes`. Select a diff line or range, write a
comment, repeat, then send all comments in one paste into an agent in the same tab.

- Scopes: Uncommitted, Branch, Last agent turn and one picked Commit. Each scope keeps its own drafts.
- Paste only: the text is pasted into the agent's input and never submitted; press Enter there yourself.
- A send is refused when the tab has no agent or the agent is not idle (`working` and `blocked` are refused with
  the status shown). With several agents in the tab, pick one in the dialog.
- Drafts live in the app's shared state, per repo and scope, and survive closing the panel and restarting the app.
  Comments whose lines changed since they were written are labelled and sent with a note.
- Confirmation is a screen heuristic: the mod compares the agent's screen before and after. If it cannot confirm
  the paste, the comments are kept and the review stays on the clipboard.
- The clipboard is restored after a confirmed paste, as text only; an image or other clipboard content is lost.

### Sync, backups and rollback

`herdr-app-sync` keeps a manifest in `~/.local/state/herdr-app-sync/` and installs a mod only after
`herdr-app check` passes (layouts and themes are checked with `jq`). Anything it replaces, including a hand-edited managed
mod and the previous `settings.json` / `keys.json`, goes to `~/.local/state/herdr-app-sync/backups/<time>/`.
Declared keys and settings win; everything else in those files stays yours. Logs:
`journalctl --user -t herdr-app-sync`.

To leave `tui` immediately, run `herdr-app do layout.switch --name freund`. For a configuration rollback,
revert the TUI declaration and reactivate the previous generation. Remove `mods/tui`, `layouts/tui.json`,
`themes/gruber-darker-renaissance.json`, and the `ctrl-b` entry under `layout:tui` in `keys.json`. Remove the
corresponding entries from the sync manifest and restore matching backups if present. When restoring a backed-up
`keys.json`, restore only the previous value of that binding.

To undo it on a host: remove `~/.config/herdr-app-sync/source` and close the app, delete the managed items that have
no backup, copy the backups back (oldest first), delete `manifest.json`, and start the app. `ctrl+alt+shift+esc`
always returns the app to its default layout and keys.

### Omarchy bar widget

The `nixarchy.herdr` bar widget (nixarchy-herdr 1.1.0, pinned through nixarchy) shows herdr-app agents next to
classic Herdr sessions:

- An app agent is a live hc terminal that reports a status. Each herdr-app space is one row; agents on other
  machines show in the menu only, never in the bar counts.
- On an app row, Enter focuses the agent (opening the window if needed), `a` sends it a prompt, `i` interrupts it
  and `K` ends it after a confirmation that names every sub-agent ending with it.
- "Done" follows herdr-app's own seen-turn label, so a finished turn you have not looked at stays visible with the
  window closed. An error while the window is closed counts as blocked.
- When herdr-core cannot be reached the rows read "not live" and the badge carries a `!` mark, while classic
  session counts stay visible. A failed list is retried a few times, then waits for the next event.

New bar code loads after `omarchy-restart-shell` (a plugin reload keeps the old QML types) or a logout and login.

### Idle cost of mod timers

Mod JS runs on herdr-app's UI thread, so a timer that fires while nothing changes still competes with typing. In the
`freund` layout, the idle cadences are (#3646):

| Mod | Idle work |
| --- | --- |
| plan-progress | checks focus every 2.5 s; refreshes at once on a focus change or a plan edit (local panes only), otherwise every 30 s, and redraws only when its rows change |
| freund-agents | redraws the sidebar every 30 s; agent state changes redraw it at once |
| reviewer | the 10 s refresh skips while the Review panel is hidden and catches up when it is shown |
| gitview | one 300 ms check; the separate 100 ms follow timer is patched out in `pkgs/herdr-gitview` |
| gitlab | not in the `freund` layout (the mod stays installed) |
| spaces | a 250 ms scan inside the herdr-app binary, to be reported upstream (#3646) |
| actions, plan-progress, agent-plans, ci-dash | no timed work while the window is hidden (`window()?.visible`, #3739) |
| file-explorer, git-panel | their own checks: on-screen panel or active window only |

To measure the UI thread, take two samples of the main thread 10 s apart:

```bash
P=$(pgrep -x .herdr-app-wrap); s() { awk '/^voluntary_ctxt/{v=$2} END{printf "%s ", v}' /proc/$P/task/$P/status
  awk '{print $14+$15}' /proc/$P/task/$P/stat; }
read -r w1 c1 < <(s); sleep 10; read -r w2 c2 < <(s)
echo "wakeups/s $(( (w2 - w1) / 10 ))  cpu $(( (c2 - c1) * 100 / ($(getconf CLK_TCK) * 10) ))%"
```

### Panels, trim ceiling and finished runs (#3739)

- The `freund` tab bar has **Explorer** (Power Tools `file-explorer`), **Git** (`git-panel`) and **CI** (`ci-dash`,
  GitHub Actions runs, dispatch and artifacts) beside Files (herdr-nvim) and Changes (gitview). ci-dash is pinned in
  `herdr-app.nix` and downloads artifacts into `<repo>/.ci-dash/`, which `.gitignore` excludes.
- `herdr-app-trim` also acts above `programs.herdrApp.trim.ceilingMB` (default 800 MB) without waiting for idle, still
  never with a dialog open. Its journal line is `restart: ceiling rss <n> MB pid <pid>`.
- `herdr-run` removes a run's hc terminal when the run exits 0 (`hc rm`); a failed run's terminal stays for reading.
- `just worktrees-prune` lists task worktrees whose branch has a merged PR and that are clean;
  `just worktrees-prune apply` removes them and their local branches. Everything else is listed under `inspect`.

### Known gaps

| Gap | Issue |
| --- | --- |
| hintr's run-a-listed-key: use the palette (`ctrl-shift-p`), which lists and runs commands with their keys; mod commands (lazygit) are not in it | #2982 (won't fix) |
| Collie is not wired to hc | #2985 |
| lazygit opens as a tab, not a float | #2986 |
| herdr-team's provider-error scan can match its own source on screen | #2988 |
| an hc command before login can still start a core with a dirty environment (see below) | #2989 |

### herdr-here: panes beside the calling agent

`herdr-app do pane.split`, `pane.close`, `pane.zoom`, `pane.resize` and `terminal.open --place right|down` act on the
focused pane when no pane is given, which is usually the owner's, often in another space (#3573). `herdr-here`
(`home/development/herdr-here.sh`, installed on p620 and razer with the `herdr-here` skill for Claude, Codex and agy)
finds the caller's own pane from `$HC_TERMINAL_ID` in `herdr-app ls` and names it in every call:

```bash
herdr-here pane                          # my pane ID
herdr-here split right -- just test      # a terminal right of me running `just test`
herdr-here show t8 down                  # a pane below me showing terminal t8; prints {"pane": ...}
herdr-here close <pane>                  # a pane in my tab, not mine: puts back its terminal, then closes
herdr-here zoom
```

It fails closed: with no `HC_TERMINAL_ID`, no pane for it, a failing `herdr-app ls`, or a `null` or empty ID, it
exits 1 and makes no `herdr-app do` call. `herdr-here.test.sh` runs in the build against a fake `herdr-app`.
Tested live in 0.1.18: a `split` in a space the owner was not viewing left the view alone; `show` followed by
`close` moved the view to that space.

### Upstream requests

Gaps in herdr-app 0.1.18 that `herdr-here` works around, each with the herdr TUI feature it mirrors. For the owner
to send with `herdr-app feedback`:

1. A caller-relative default: when the command comes from a terminal (`HC_TERMINAL_ID` set), pane commands target
   that terminal's pane, or accept `--pane self`. TUI: `HERDR_PANE_ID` and `--current`.
2. `focus: false` on `pane.split`, `terminal.show`, `terminal.open` and `terminal.keep`, so background work does
   not move the owner. TUI: `pane split --no-focus`.
3. A `pane` argument on `terminal.open` and `terminal.keep`; both only place beside the focused pane today.
4. A current-pane lookup (`herdr-app current`), so an agent need not parse `herdr-app ls`. TUI: `pane.current`.
5. Pane geometry and neighbours in the CLI, so an agent can choose right or down without making slivers.
   TUI: `pane.layout`, `pane.neighbor`.

### hc keeps the environment of whoever started it first

The core saves the environment of the process that first started it and reuses it across `hc server restart`
and updates. If that was a herdr TUI pane or a Claude session, every app terminal inherits `HERDR_ENV=1` and that
session's variables, and `claude()` / `herdr-team` then act as if they were in the TUI. Plain app shells drop those
variables (`hcShell` in `home/development/herdr.nix`), and `argv` launches drop them too, through the guard
in interactive bash with a user bus. That cleans identities in shells, not credentials or the core's own saved
environment.

`hc-core-ensure` (package `pkgs/hc-core-ensure`) keeps the core's environment clean. It re-runs itself through
`systemd-run --user`, so the work happens in the user manager's environment, and it never fails the caller:

- `login` (the `hc-core-ensure` user unit, once per graphical session): restarts a running core with
  `hc server restart --fresh`, or starts one.
- `launch` (every `herdr-app` window launch, before the sync): starts the core only if it is not running.

The unit refuses manual starts and is not restarted by a Home Manager switch. Its journal lines are in
`journalctl --user -t hc-core-ensure`. To repair a polluted core by hand, from any shell:

```bash
hc-core-ensure login
```

Limit: an hc command run before login, or after the core exits and before the next app launch, can start a core
from a dirty environment. It stays that way until the next login.

### Bumping herdr-app or herdr-core

1. Version and sha256 from `https://releases.herdr.dev/{app,core}/latest.json`.
2. No `herdr-app.svg` beside the binary (that keeps the self-updater off).
3. Diff the new default `keys.json` (`herdrdev/herdr-app`, `defaults/keys.json` at the tag) against ours.
4. Re-clone `tabs` → `freund-tabs` and `agents` → `freund-agents` and re-apply the changes listed in each mod's
   `NIXOS.md`.
5. Check the inbox, the GitHub and GitLab panels, notifications, ctrl/alt+hjkl and the agent controls.
