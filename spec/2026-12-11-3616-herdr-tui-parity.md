---
status: approved
issue: 3616
intent: intent/2026-12-11-3616-herdr-tui-parity.md
---

# Spec: the herdr TUI with the same features as our herdr-app mods

## Findings that shape the design

- **Two separate terminal sets.** The TUI runs its own server (`herdr status`: server running, 2 panes in
  `herdr api snapshot`). herdr-app's agents live in the hc core (`hc ls`: 13 live terminals, including razer's).
  Opening the TUI today shows none of the owner's agents.
- **What TUI plugins can do** (herdr 0.9.5, from `herdr api schema --json` and the installed manifests):
  - `[[panes]]` that run a command, placed as `split`, `popup` or `overlay`;
  - `[[actions]]` (command palette entries) and `[[link_handlers]]`;
  - the socket API, with events (`events.subscribe`: `pane.focused`, `tab.focused`, `workspace.focused`, and
    others), and `pane.report_metadata` and `workspace.report_metadata`.

  There is no stacked sidebar panel like herdr-app's: each feature is a pane (approved by the owner: "a pane per
  feature" is fine).
- **15 plugins are installed on p620** (`herdr plugin list`), including herdr-radar (an agent overview), reviewr,
  herdr-file-viewer, herdr-splits, auto-title, command-palette, sessionizer and plan-progress (ours, Nix-packaged).
  `docs/applications/herdr.md` lists eleven, so the docs have drifted.

## Design

### 1. The owner's agents in the TUI (O4)

A TUI action **"hc: attach terminal"** (`[[actions]]`, palette) picks an hc terminal with fzf over `hc ls`, showing
each terminal's place, agent and status. It opens a TUI tab named after the terminal's place (for example
`nixos / 1`), whose pane runs `hc attach <address>`. A second action, **"hc: attach all"**, opens one tab per live
terminal not yet attached, grouped into one TUI workspace per herdr-app space.

- Detaching (closing the pane) leaves the hc terminal running, so herdr-app still has it. Both can be attached at
  once, as hc allows.
- Agent status in the TUI: hc already knows each terminal's agent and status (`hc ls`). The attach pane reports it
  to the TUI with `pane.report_agent`, so the TUI's agent indicators work. Whether the TUI accepts that for a pane
  running `hc attach` is the main risk (see Risks).

### 2. Mod by mod (O1)

| herdr-app mod | Decision | TUI counterpart |
| --- | --- | --- |
| spaces | built in | TUI workspaces; "hc: attach all" groups by space |
| freund-tabs | built in | TUI tabs |
| splits | built in plus installed plugin | TUI splits; herdr-splits for Neovim |
| workspace-chrome | dropped (owner to confirm) | app-only window chrome; the TUI draws its own |
| terminal-ids | built in plus installed plugin | TUI pane titles; auto-title |
| freund-agents | installed plugin | herdr-radar, plus the agent status from design 1 |
| workspace-status | built in | the tab-bar command `home/development/herdr.nix` already sets |
| herdr-nvim | built in plus installed plugin | Neovim in a pane; herdr-splits |
| plan-progress | installed (ours) | `nixos.plan-progress`; gains the herdr-app rule for unnumbered branches |
| gitview | installed plugin plus an action | herdr-file-viewer, plus "git: lazygit" as a popup |
| markdown-browser | rebuilt (small) | "markdown: browse" popup: fzf over `*.md`, preview rendered with `glow` |
| issues | rebuilt | `issues` pane |
| actions | rebuilt | `actions` pane |
| gitlab | rebuilt | `gitlab` pane |
| reviewer | rebuilt (owner decision) | `reviewer` pane |
| agent-plans | rebuilt | `agent-plans` pane |

### 3. The rebuilt panes (O2)

One new plugin, `nixos.freund`, beside plan-progress in `home/development/herdr-plugins/freund/`, packaged the same
way: Nix substitutes its own `PATH` into the scripts and links it on every switch (O3). Each rebuilt mod is a
`[[panes]]` entry placed as `split` beside the focused pane, plus an `[[actions]]` entry that opens it.

- Each pane works on the repository of the folder it was opened from (its `cwd`), like plan-progress, not the focused
  pane. Opening it again beside another agent shows that agent's repository. Following focus through
  `events.subscribe` is left for later: it would need a long-running subscriber per pane.
- **The shape: fzf.** Each pane is an fzf list with a preview, reloaded on a timer through `fzf --listen` and on
  `ctrl-r`. The keys are shown in the header. Enter shows the item in the preview, `ctrl-o` opens it in the browser,
  and `ctrl-y` copies its link.
  - `issues`: `gh issue list` for open issues, `alt-c` for closed and `alt-m` for mine; the preview is
    `gh issue view`. Every 60 s.
  - `actions`: `gh run list` for the repo, the current branch first; the preview is the run's jobs and, for a failed
    one, the failed log tail (the #3605 viewer's content). Every 10 s while a run is going, else 60 s, like the
    herdr-app mod.
  - `gitlab`: the same with `glab`, for repositories whose remote is GitLab.
  - `reviewer`: the uncommitted and branch diff of the repository: files on the left, the diff on the right
    (`git diff` through `delta` when installed). `ctrl-s` stages or unstages the file. Agent turn tracking (the
    herdr-app mod's turn snapshots) is dropped: it needs the app's agent events.
  - `agent-plans`: the newest agent plan for that folder's terminal, from the files the plan hook writes. If the
    hook writes them only under herdr-app's home, the pane reads them there.
- No loop faster than 5 s (intent constraint); gh calls only while the pane is open.

### 4. Order

First the attach actions (design 1), because nothing else is useful in the TUI without the owner's agents. Then the
panes in this order: issues, actions, reviewer, plan-progress's unnumbered-branch rule, gitlab, agent-plans,
markdown-browser. The owner skipped the question of which mods matter most; this order is my guess, from the layout
and this week's use. Each pane is a plan step of its own, so the order can change at plan review.

### 5. Docs (O5)

`docs/applications/herdr.md` gets the table from design 2 and a short "Use the TUI instead of herdr-app" section:
start `herdr`, then "hc: attach all". The installed plugin list is corrected to the 15 that `herdr plugin list` shows.

## Alternatives rejected

- **Run herdr-app's JavaScript mods in the TUI.** The TUI has no JavaScript runtime or GPUI views. A shim would be a
  second app.
- **Move the agents into the TUI's own server.** It would split the owner's agents across two places. hc stays the
  one home of every terminal; both front ends attach to it.
- **One pane with every feature in tabs.** That is herdr-app's sidebar again, inside a terminal; separate panes
  compose better with TUI splits and are what the owner chose.
- **Install community plugins for issues and runs.** None of the 15 installed covers issues or Actions with a
  preview. `github-start` only opens GitHub pages.

## Risks

- **Agent status in the TUI for attached hc terminals.** If `pane.report_agent` is not honoured for a pane running
  `hc attach`, the TUI shows them as plain shells. herdr-radar and the agent sidebar would be blank for them. The
  first plan step checks this. If it fails, the fallback is a `hc: agents` pane listing `hc ls` statuses.
- **Keys inside `hc attach`.** The TUI's prefix keys and hc's detach key must not clash. Checked in the first step.
- **gh rate use.** Three panes per repository could each poll `gh`. The timers above are the herdr-app mods' own,
  and a pane polls only while it is open.
- **Two front ends, one terminal.** Typing in both at once interleaves input; this is the owner's choice per use.
- **razer and p510.** razer gets the same packages. p510 runs herdr too, but needs the owner's OK before a build.

## Verification

- **O1:** the design 2 table is in `docs/applications/herdr.md`, with all 16 mods from the layout and the owner's
  confirmation for every "dropped" row.
- **O2:** for each rebuilt pane, a `test.sh` like plan-progress's renders it once (`--once`) against fixture `gh`,
  `glab` and `git` output. A live check on p620 opens each beside an agent in this repo, with a screenshot of each.
- **O3:** `herdr plugin list` on p620 and razer shows `nixos.freund` and `nixos.plan-progress` as local Nix store
  paths. The p620 and razer builds pass.
- **O4:** on p620, "hc: attach all" opens every live hc terminal in the TUI. Typing in one shows in herdr-app's view of
  the same terminal. Closing the TUI leaves `hc ls` unchanged.
- **O5:** markdownlint passes on the docs, and the docs table matches the design 2 table.
