---
status: approved
issue: 3804
tiers:
  1: "light — drop one label in herdr-run.sh and assert it in herdr-run-test.sh, checked by the package's own test"
  2: "light — one docs paragraph, checked by the markdown lint"
reviewers:
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-17-3804-herdr-run-bg-tab.md
  - home/development/herdr-run.sh
  - home/development/herdr-run-test.sh
  - docs/applications/herdr.md
dependencies: []
---

# Plan: agent-mcp runs open in a background tab, not a split

## Why

In the Herdr app, a Codex, agy or Claude run that an agent starts through agent-mcp opens as a split on the right
of the calling agent's tab. It squeezes the caller's pane. The run should sit in its own tab and leave the caller's
tab alone.

## Proposed outcome

- **O1.** `herdr-run`'s hc path starts the run with `--label herdr.space=<space>` and without a `herdr.tab` label,
  and still selects the caller's tab afterwards.
- **O2.** On p620, a run started through agent-mcp from a Herdr app agent opens in a new tab in the same space; the
  caller's tab keeps one pane and stays selected.

## Design

`home/development/herdr-run.sh:279-280` runs
`hc run --bg --keep --name … --parent "$HC_TERMINAL_ID" --no-notify --label "herdr.space=$space" --label "herdr.tab=$tab"`.
herdr-app's guide (`~/.claude/skills/herdr-app/SKILL.md:148-149`): `herdr.tab=<id>` chooses the terminal's tab;
without it, Herdr creates a tab in that space. So dropping the `herdr.tab` label gives each run its own tab. That
matches the TUI path, which already makes a `--no-focus` tab per run.

Keep `herdr-app 'do' tab.select --id "$tab"` on line 282: if the new tab takes focus, this puts the caller's tab
back. `--parent` stays, so the Agents panel still nests the run under the caller.

Rejected:

- No labels at all: the run would be hidden, with no live progress to watch.
- `herdr-team.sh:931` also sets `herdr.tab`, but there the members belong in the team tab on purpose. Unchanged.

Risk: whether the run's tab closes when the run ends depends on herdr-app closing a tab whose last terminal is
removed (`hc rm`). O2's check looks at that; if it stays open, record a deviation and a follow-up.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 herdr-run's hc path sets herdr.space, no herdr.tab, and reselects the caller's tab | herdr-run-test.sh in the package check, via `just test-host p620` | pre-merge |
| O2 an agent-mcp run opens in its own tab and the caller's tab keeps one pane | `herdr-app ls` while a run is live on p620 | post-merge |

## Steps

1. `home/development/herdr-run.sh:280`: remove `--label "herdr.tab=$tab"`; keep `tab` (still used by `tab.select`).
   `home/development/herdr-run-test.sh` after line 553 (`--parent … lead`): assert `herdr.space=s1` is in
   `hc-argv` and no line starts with `herdr.tab=`. → verify by `just test-host p620` (the herdr-run package check
   runs the test), exit 0.
   Deps: none
   Traps: the script is built with writeShellApplication, so ShellCheck runs in the check; an unused `tab` would
   warn, but it is still used.
   Skills: none
2. `docs/applications/herdr.md:300-302`: say the run opens in its own tab in the caller's space, not as a split.
   → verify by `markdownlint-cli2 docs/applications/herdr.md`, 0 errors.
   Deps: 1
   Traps: never start a markdown line with an issue number.
   Skills: none

## Post-merge

1. `just quick-deploy p620`, then `just deploy-via-p620 razer`. p510 only with the owner's OK.
2. From a Claude agent in the Herdr app on p620, start an agent-mcp ask; run `herdr-app ls` while it is live and
   check O2. Check the tab is gone after the run ends.

## Tests

- `just test-host p620` → exit 0 (includes herdr-run-test.sh).
- `markdownlint-cli2 docs/applications/herdr.md` → 0 errors.

## Rollback

Revert the PR; runs go back to splitting the caller's tab.

## Deviations

None yet.

## Evidence

- 1: `bash home/development/herdr-run-test.sh herdr-run` → exit 0 with the new script
- 1: `bash home/development/herdr-run-test.sh herdr-run` → exit 0 after the codex-diff F1 fix; origin/main still exit 1
- 1 red: `bash home/development/herdr-run-test.sh herdr-run` → exit 1 on origin/main: hc run must not pin herdr.tab
- O1: `just test-host p620` → exit 0, the herdr-run package check runs the test
- 2: `markdownlint-cli2 docs/applications/herdr.md` → Summary: 0 error(s)

## Review triage
- codex-diff r1: 1 finding
- codex-diff r1 F1 the herdr.space check is a regex on the value only => fixed (test: literal value after --label)
