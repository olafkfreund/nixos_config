---
status: approved
issue: 3331
intent: intent/2026-12-01-3331-retire-legacy-implementers.md
---

# Spec: Retire the legacy worker launchers

## Design

- Use agent-mcp for delegated Codex implementation in and outside Herdr.
  Preserve existing worker defaults for approved plans without tiers and
  the selected models and retry rules for tiered plans. Keep Herdr's
  read-only review and ordinary terminal functions.
- The current agent-mcp adapter already sets `AGY_WORKTREE` from the
  implementation run's directory. Verify that behavior against the pinned
  version and keep `policy.coder_markers.agy.AGY_CODER` in
  `home/development/agent-mcp.nix`. Add an Antigravity guard registration
  check to the existing agent-mcp probe configuration. Verify that the
  configured hook receives the worktree marker and enforces scope. Keep
  `agyTarget` disabled on the fleet.
- Update active callers, including Handoff, Herdr worker dispatch and the
  Antigravity guard probe, before removing the two launcher packages. Keep
  the Codex and Antigravity guards, and carry forward their registration and
  per-version probe requirements. Update the managed instructions and tests
  with the new entry points. Historical artifacts remain the record of the
  prior design.

## Alternatives rejected

- Keeping both launchers preserves two worker launch paths and leaves the
  migration unfinished.
- Removing the launchers before moving the guard checks would break
  supported handoffs or weaken enforcement.

## Risks

Legacy plans and the Herdr worker path still reach the old launchers. Check
both paths before removal. The Antigravity guard must refuse writes if the
worktree marker or required hook is absent. Live Antigravity verification
belongs to the owner in their own session.

## Verification

Verify a Codex handoff in a linked worktree with a changed file, clean
index and unchanged HEAD. Exercise both tiered and legacy plans. Test
guard registration, marker propagation and refusal with existing adapter
fixtures. Build the managed config for p620 and razer and check that
neither launcher is installed.
