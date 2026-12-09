---
status: approved
issue: 3539
intent: intent/2026-12-09-3539-plan-block-post-merge.md
---

# Spec: herdr-app Plan block shows post-merge outcomes as pending until proven

## Design

In `home/development/herdr-app/mods/plan-progress/rows.js`, `rowsOf` decides each outcome's mark and tone by testing
Evidence first. Test `when` first instead, the order `scripts/check_plan_evidence.py` and the herdr TUI pane
(`home/development/herdr-plugins/plan-progress/plan-pane.sh`, #3535) use:

```js
const post = o.when === "post-merge";
const state = post ? "after merge" : o.evidence?.length ? "✓" : "○";
rows.push({ kind: "outcome", text: `${state} ${o.id} ${clip(o.text, 48)}`, tone: !post && o.evidence?.length ? "dim" : "fg" });
```

A post-merge outcome keeps the bright `fg` tone, so it reads as open, like an unproven pre-merge outcome. Nothing else
in the block changes.

## Alternatives rejected

- **Show ✓ for a post-merge outcome once its issue checklist is ticked.** The block reads only the plan, not
  GitHub, and the post-merge proof lives on the issue. Out of scope.
- **A separate mark for "has early evidence".** The workflow treats early evidence as not proving the outcome, so the
  block should not suggest progress either.

## Risks

- `main.js` shows the gap line when every *step* is done, not every outcome, so this change does not affect it.
- Only the herdr-app window on p620 and razer is affected. p510 is not built or deployed.

## Verification

- O1: `node --input-type=module` imports `rowsOf` and feeds it a `plan-status` JSON with four outcomes: pre-merge with
  and without Evidence, post-merge with and without Evidence. It expects `✓`, `○`, `after merge` and `after merge`.
  Before the fix the same check prints `✓` for the post-merge outcome with Evidence. Also
  `herdr-app check home/development/herdr-app/mods/plan-progress` passes.
- O2: on p620 after the deploy, in a worktree whose plan has an early Evidence line for a post-merge outcome, the
  Plan block shows that outcome as "after merge".
