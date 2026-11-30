---
status: approved
issue: 3310
author: olafkfreund
---

# Reliable headless Agy review results

## Problem

The ai-mirror release reviews sometimes hit Agy's print deadline or lost a
tool request to headless permission handling. Some denied calls returned
`SUCCESS` with an empty response and a populated `denied_actions` field.
The managed second-opinion review instructions duplicate invocation and
result handling. Their current success checks would accept a nonempty
response even if the same run reported a denied action.

## Proposed outcome

Agy plan and diff reviews use one managed headless invocation with the
owner's existing review mode and a bounded deadline. Callers receive a
verdict only after the tool exits successfully, returns valid JSON with
`SUCCESS`, includes a nonblank response, and reports no denied actions.
Failures report their concrete cause and leave the review visibly
incomplete. Tests exercise the success and failure results and a real
read-only review through the managed path.

## Affected users and systems

The owner and manager sessions that run the declaratively installed
second-opinion workflows from task worktrees.

## Constraints

Preserve the owner's existing Agy launch policy, subscription login, and
review-only instructions. Keep review execution separate from approval
and implementation. Validate the managed tool in an isolated worktree
and test changes before any activation.

## Open questions

None.
