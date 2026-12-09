---
status: approved
issue: 3539
spec: spec/2026-12-09-3539-plan-block-post-merge.md
tiers:
  1: "light — two lines in one file, with a node check of the pure rowsOf"
reviewers:
  - codex (diff) # a different provider from the implementer (Claude, the manager); no plan review: the only step is light with a check
files:
  - home/development/herdr-app/mods/plan-progress/rows.js
  - plan/2026-12-09-3539-plan-block-post-merge.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: herdr-app Plan block shows post-merge outcomes as pending until proven

In `rowsOf` (`home/development/herdr-app/mods/plan-progress/rows.js`), test an outcome's `when` before its Evidence, as
`scripts/check_plan_evidence.py` and the herdr TUI pane (#3535) do. A `post-merge` outcome shows "after merge" with
the `fg` tone whatever its Evidence. A pre-merge outcome shows ✓ (tone `dim`) with Evidence and ○ (tone `fg`) without.
Nothing else in the block changes. p510 is not built or deployed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a post-merge outcome shows after merge whatever its Evidence; pre-merge shows ✓ with Evidence and ○ without | the node check in step 1 and herdr-app check | pre-merge |
| O2 on p620 after the deploy, a post-merge outcome with early Evidence shows as after merge | the Plan block in the herdr-app window | post-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/rows.js:14-17`: replace the outcome loop body with
   `const post = o.when === "post-merge";`, then `const state = post ? "after merge" : o.evidence?.length ? "✓" : "○";`,
   and the push with tone `!post && o.evidence?.length ? "dim" : "fg"`.
   → verify by the node check below → `✓ ○ after merge after merge` (before the fix: `✓ ○ ✓ after merge`), and
   `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed.
   Deps: none
   Traps: keep `rowsOf` pure (no imports); `herdr-app check` runs the mod once, so it must still load.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, pull `main` into `~/.config/nixos`, `just p620`, then
   `just deploy-via-p620 razer` (once main builds again after the nixarchy `omarchy-voice` fix, nixarchy #2200).
2. O2: in the herdr-app window on p620, focus a worktree whose plan has an Evidence line for a post-merge outcome;
   the Plan block shows it as "after merge". Tick O2 on #3539 and close it.

## Tests

The node check, from the repository root:

```bash
node --input-type=module -e '
import { rowsOf } from "./home/development/herdr-app/mods/plan-progress/rows.js";
const o = (id, when, evidence) => ({ id, text: id, when, evidence });
const s = { plan: "plan/x.md", steps: [], outcomes: [o("O1", "pre-merge", ["a"]), o("O2", "pre-merge", []), o("O3", "post-merge", ["a"]), o("O4", "post-merge", [])] };
console.log(rowsOf({ stdout: JSON.stringify(s) }).filter(r => r.kind === "outcome").map(r => r.text.split(" O")[0]).join(" "));'
```

Expected: `✓ ○ after merge after merge`.

## Rollback

Revert the PR and deploy; only the block's marks change.

## Deviations

None yet.

## Evidence

- 1: da3a2dde3
- 1: `node check of rowsOf with four outcomes (plan Tests)` → ✓ ○ after merge after merge
- 1 red: `the same node check before the fix` → ✓ ○ ✓ after merge
- 1: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- O1: `node check of rowsOf with four outcomes (plan Tests)` → ✓ ○ after merge after merge

## Review triage

- codex-diff r1: 0 findings
