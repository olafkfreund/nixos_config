---
status: approved
issue: 3923
tiers:
  1: "standard — an input update and one removed patch, checked by the package's own tests and three host builds"
  2: "standard — the run view loses its grouping, with its existing tests adjusted"
  3: "light — documentation"
reviewers:
  - codex (plan) # agent-team policy: not every step is light
  - codex (diff) # agent-team policy: diff review by another provider
files:
  - flake.lock
  - overlays/default.nix
  - pkgs/agent-mcp/herdr-observation.patch
  - home/development/herdr-runs.py
  - home/development/herdr-runs.test.py
  - home/development/herdr.nix
  - docs/applications/herdr.md
  - docs/tooling/agent-mcp.md
  - plan/2026-12-23-3923-drop-agent-mcp-patch.md
dependencies:
  - flake.lock # agent-mcp only
---

# Plan: drop the agent-mcp herdr patch

## Why

`overlays/default.nix` applies a 400-line patch to every agent-mcp build. It goes stale when nearby lines change, and
then no host builds until someone refreshes it (#3500, #3741, #3790, #3815, #3916). agent-mcp now has `runs observe`
itself (olafkfreund/agent-mcp#235), with the output the run view reads.

The patch's other half stored which herdr pane started a run, so the view could group runs by pane. On 2026-12-23,
none of the 1474 runs p620 made since 14 December had it, and no run on razer or p510 ever did. agent-mcp leaves it
out.

## Proposed outcome

- **O1.** agent-mcp builds from its own source without a patch, and p620, razer and p510 build.
- **O2.** `herdr-runs` lists all runs under the hostname and shows a run's timeline.
- **O3.** The documentation describes the view without grouping by pane.

## Design

- Update the agent-mcp input to a `main` that contains agent-mcp#235, and delete the patch and its line in the
  overlay, in one commit: the old patch does not apply to the new source.
- Keep the overlay's check phase and its extra check inputs. They run agent-mcp's tests in the sandbox and are not
  part of the patch.
- In `herdr-runs.py`, remove `live_group` and the `herdr pane get` lookups. Every row shows the hostname, as rows
  without an origin do today. The list is newest first already, and `reviewing` now counts as active, as in `runs
  --active`.
- Remove `herdr` from the `PATH` of the `herdr-runs` wrapper in `herdr.nix`: only those lookups used it.
- Leave the `HERDR_*` names in `codex-agent-mcp.sh` alone. agent-mcp still uses `HERDR_ENV` and `HERDR_SOCKET_PATH` to
  start agents in panes. `HERDR_SESSION` and `HERDR_PANE_ID` lose their use, but removing them means migrating every
  host's Codex config for no gain.

Rejected: keeping only the origin half as a smaller patch. It would still touch `RunManager.start` and break on updates,
for data nobody has recorded since 8 December.

Risk: if a host cannot take the new agent-mcp, the revert must bring back the input, the patch and the view together.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no patch, three hosts build | the agent-mcp package builds with its tests; toplevel builds of p620, razer and p510 | pre-merge |
| O2 list and timeline | `python3 home/development/herdr-runs.test.py`; after the deploy, the timeline `herdr-runs` shows on p620 for a finished run with more than 100 events equals the types read straight from that run's `events.ndjson` | post-merge |
| O3 docs | read both documents: no grouping by parent pane, no pane matching for Codex, and `reviewing` in the list of active states | pre-merge |

## Steps

1. `flake.lock`: `nix flake update agent-mcp`; delete `pkgs/agent-mcp/herdr-observation.patch` and the `patches` line at
   `overlays/default.nix:28` → verify by building `pkgs.agent-mcp` and the three toplevels, checking exit codes
   Deps: agent-mcp#235 is merged
   Traps: only the agent-mcp node may change in `flake.lock`; building p510 needs the owner's OK, asked for with this
   plan.
   Skills: none
2. `home/development/herdr-runs.py` and its test: remove the grouping; the test checks that a stored origin is
   ignored, that a `reviewing` run counts as active, and that 101 different events over two pages each appear once and
   in order. `home/development/herdr.nix:165`: drop `herdr` from the wrapper's `PATH` → verify by `python3
   home/development/herdr-runs.test.py`
   Deps: none
   Traps: none
   Skills: none
3. `docs/applications/herdr.md:201` and `docs/tooling/agent-mcp.md:84-86,159-160`: describe the view without grouping,
   and add `reviewing` to the active states at `docs/applications/herdr.md:204` → verify by reading both, and the
   documentation checks in CI
   Deps: 2
   Traps: none
   Skills: none

## Post-merge

1. Deploy p620 and razer, and p510 if the owner approves it with this plan.
2. Prove O2 on p620.

## Tests

The commands above, and the PR's CI.

## Rollback

Revert the PR and deploy.

## Deviations

- Step 2: the older test of the key binding already failed on `main`, because its stand-in config had no `programs.herdrSkill`.
  It is repaired here, since this step is checked with the same file.

## Evidence

- 1: `nix build .#nixosConfigurations.p620.pkgs.agent-mcp` → exit 0, unpatched, with its full test suite
- 1: `nix build .#nixosConfigurations.<p620|razer|p510>.config.system.build.toplevel` → exit 0 for all three
- 2: `python3 home/development/herdr-runs.test.py` → 4 tests, OK; before the change, the listing test failed
- 3: docs/applications/herdr.md
- 3: docs/tooling/agent-mcp.md
- O1: `nix build .#nixosConfigurations.<p620|razer|p510>.config.system.build.toplevel` → exit 0 for all three
- O3: docs/applications/herdr.md

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] nothing proves that a timeline over two pages is complete => fixed
  (plan/2026-12-23-3923-drop-agent-mcp-patch.md)
- codex-plan r1 F2 the guide's list of active states would be wrong => fixed
  (plan/2026-12-23-3923-drop-agent-mcp-patch.md)
- codex-plan r1 F3 two of the four `HERDR_*` names are not used by the pane wrapper => fixed
  (plan/2026-12-23-3923-drop-agent-mcp-patch.md)
- codex-plan r1 F4 the view's `PATH` keeps `herdr` only for the removed lookup => fixed
  (plan/2026-12-23-3923-drop-agent-mcp-patch.md)
