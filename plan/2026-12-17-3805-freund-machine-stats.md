---
status: approved
issue: 3805
tiers:
  1: "light — one layout JSON edit (swap a block's mod, add one block), checked by jq, the p620 build and a live layout switch"
reviewers:
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-17-3805-freund-machine-stats.md
  - home/development/herdr-app/layouts/freund.json
dependencies: []
---

# Plan: machine stats in the freund layout's Spaces sidebar

## Why

Power Tools' machine-stats mod (CPU, GPU, RAM and disk under each machine in the Spaces sidebar) has been
packaged and synced to every host since the Power Tools work, but the `freund` layout never shows it. freund uses
herdr's built-in `spaces` sidebar, which does not draw the stats row, and has no collector block.

## Proposed outcome

- **O1.** `freund.json`'s `spaces` block uses the `spaces-sidebar` mod, and the `sidebar-lists` column has a 0 px
  `machine-stats` block with props `{"headless": true}`.
- **O2.** On p620, after the deploy and a herdr-app sync, a stats row shows under "This computer" and under each
  connected machine header (p510, razer).

## Design

Do what the shipped `herdr-powertools` layout does: its `spaces` block is
`{"id":"spaces","type":"block","size":{"weight":1},"min":90,"content":{"mod":"spaces-sidebar"}}`, and a sibling
`{"id":"machine-stats","type":"block","size":{"px":0},"content":{"mod":"machine-stats","props":{"headless":true}}}`
collects the figures. In `home/development/herdr-app/layouts/freund.json:28-38` change only `"mod": "spaces"` to
`"mod": "spaces-sidebar"`, and append the collector block as the last child of `sidebar-lists`.

Both mods are already in the managed list (`pkgs/herdr-powertools/default.nix`, `ptMods`), so nothing else changes.
`spaces-sidebar` takes no props; it reads `layoutOptions().machine_stats` and stats are on while that is not `false`.
freund sets no such option, so stats are on and refresh every 10 s, only while Herdr is the active window.

Rejected:

- Clone herdr's `spaces` and add the stats-row lines: keeps herdr's sidebar look, but we would maintain a copy of a
  shipped mod that herdr updates.
- A non-headless machine-stats panel next to the sidebar: works with any sidebar, but not under the machine names.

Risks: the sidebar becomes Power Tools' (same machine and space rows, its own look and unread marks). GPU shows only
for NVIDIA (razer); p620's AMD GPU and p510 show CPU, RAM and disk. Rollback is the one-line revert.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 freund uses spaces-sidebar and has the headless machine-stats block | jq on freund.json, and `just test-host p620` | pre-merge |
| O2 the stats row shows under each machine on p620 | screenshot of the Spaces sidebar after the deploy | post-merge |

## Steps

1. `home/development/herdr-app/layouts/freund.json:32`: `"mod": "spaces"` → `"mod": "spaces-sidebar"`; add the
   collector block as the last child of the `sidebar-lists` column. → verify by
   `jq -e '[.. | objects | select(.content?.mod? == "spaces-sidebar" or .content?.props?.headless)] | length == 2'`
   on the file (true), and `just test-host p620` (exit 0).
   Deps: none
   Traps: layouts in `managed` are replaced whole on each sync, so edit the repo file, never the live copy.
   Skills: none

## Post-merge

1. `just quick-deploy p620`, then `just deploy-via-p620 razer`. p510 only with the owner's OK.
2. Let herdr-app sync (or `layout.switch {"name":"freund"}`), then check O2 in the Spaces sidebar.

## Tests

- The jq check above → `true`.
- `just test-host p620` → exit 0.

## Rollback

Revert the PR; the next sync restores herdr's `spaces` sidebar.

## Deviations

None yet.

## Evidence

- 1: `jq -e "spaces-sidebar plus headless block count == 2" freund.json` → true (the Step 1 filter)
- 1: `jq '.. | select(.id? == "sidebar-lists") | .children' freund.json` → spaces-sidebar first, collector last
- 1: `jq '[.. | .id? // empty] | length == (unique | length)' freund.json` → true
- O1: `just test-host p620` → exit 0

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 the step 1 jq check only counts matches => fixed (stricter check in Evidence: ids unique, both blocks in place)
