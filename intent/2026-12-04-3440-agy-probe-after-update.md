---
status: draft
issue: 3440
author: olafkfreund
---

<!-- markdownlint-disable MD013 -->

# Intent: run the agy guard probe automatically after an agy update

## Problem

- **What blocks:** agent-mcp refuses every agy implement run with `guard_unprobed` until the owner has run `agy-guard-probe` for the installed agy version (#2453).
- **When:** an update that bumps agy (an auto-update PR such as #3420) therefore breaks delegated agy work on every host, until someone runs the probe by hand on each host.
- **Example:** 2026-12-04, agy 1.5.22 → 1.5.23. Nobody noticed until a smoke test failed. The probe then passed all its checks at the first run.
- **Why it can be automated:** "owner session" means the probe runs as the owner, with the owner's agy login. It does not need a person at the keyboard. A Home Manager user unit runs as the owner.

## Proposed outcome

- **After a deploy that changes the agy version** on a host, the probe runs once by itself for that version, followed by `agent-mcp doctor --probe --backend agy`.
- **If both pass,** agy implement runs work without any manual step.
- **If either fails,** the gate stays closed, as today. The failure is visible:
  - the unit fails and shows in `systemctl --user --failed`;
  - the probe files its own GitHub issue, as it already does.
- **A deploy that doesn't change agy** runs nothing and spends no model turn.

## Affected users and systems

- `home/development/antigravity-config.nix`: where `agy-guard-probe` and the version stamp are defined.
- Hosts with agy enabled: p620 and razer. p510 only if its profile enables agy, and never built or deployed without the owner's OK.
- The owner's agy subscription: one probe costs a few model turns per agy version per host.

## Constraints

- **The probe and the gate do not change:** the same checks, the same stamp file, and the same refusal until it passes. Only the trigger changes.
- **No API key** (#1831): the unit uses the owner's subscription login, like the manual run.
- **The unit is a user unit that needs `$HOME` and the owner's login,** so it is an exception to AGENTS.md rule 2, like the other owner user units. The exception must be recorded in AGENTS.md and the docs.
- **It must not hold up or fail a deploy:** activation only starts the unit and does not wait for it, and a failed probe never rolls back a switch.
- **Runs at most once per agy version per host.** It doesn't run again on every activation or retry in a loop.

## Open questions

1. **No network or no agy login at deploy time.** Should the unit retry, for example on a timer until it passes once? Or fail and leave the manual `agy-guard-probe` as the fallback? I recommend failing visibly with no retry loop, to keep it simple and avoid burning quota.
2. **`agent-mcp doctor --probe`:** should it run in the same unit after the guard probe? I recommend yes, because both gates must pass before agy works.
