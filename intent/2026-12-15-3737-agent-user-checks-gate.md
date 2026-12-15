---
status: approved
issue: 3737
author: Olaf K-Freund
---

# Intent: flake check: agent-user checks fail while the agent user is off

## Problem

`nix flake check` (`just validate`) fails on main. It stops at
`checks.x86_64-linux.agent-user-nixi` with `attribute 'nixi-claude' missing`
(`checks/agent-user-closure.nix:133`).

Cause:

- `pkgs.nixi-claude` comes from `overlays/agent-guard.nix`.
  `modules/security/agent-user.nix` adds that overlay only while
  `features.agentUser.enable` is on.
- The owner turned the agent user off on every host on 2026-12-14 (#3714,
  documented in #3719). p620 now evaluates `features.agentUser.enable = false`.
- Two checks in `checks/agent-user-closure.nix` test p620's real configuration
  and assume the feature is on:
  - `agent-user-nixi` reads `nixos.pkgs.nixi-claude`;
  - `agent-user-closure` (`run "p620"`) reads `features.agentUser.launch.allowed`
    and the guarded packages, and checks that no unguarded CLI is on the owner's
    side.

  With the feature off, neither can pass: the first fails at evaluation, and the
  second's premise is false by the owner's decision.
- The fixture checks in the same file (`agent-user-closure-profile-ok`, `-raw-ref`,
  `-second-cli`, `-guest`, `-nested`, `-libexec`) build their own guarded stubs
  from the overlay. They don't depend on p620's feature flag.

Because `nix flake check` stops at the first error, this one failure hides every
check after it. It also makes `just validate`, the pre-deploy gate, useless until
fixed. It already got in the way while validating #3736.

## Proposed outcome

- **O1.** `nix flake check` on the fix branch gets past the agent-user checks.
  Any failure that remains is a different, pre-existing check, reported
  separately.
- **O2.** While p620 has `features.agentUser.enable = false`, the two p620 checks
  (`agent-user-nixi`, `agent-user-closure`) are not in `checks.x86_64-linux`.
- **O3.** When p620 turns the agent user back on, both checks return unchanged,
  with no edit to the check file. The fixture checks always stay.

## Affected users and systems

- `checks/agent-user-closure.nix` and the flake `checks` output. CI and
  `just validate` on any host.
- No host configuration changes. Nothing is deployed.

## Constraints

- Don't weaken the checks for when the feature is on. They protect the #3677
  guarantee and must come back intact.
- Don't turn the agent user back on: that's the owner's decision (#3714).
- p510 is evaluated by `nix flake check` but never built or deployed.

## Open questions

1. Gate the two p620 checks on p620's `features.agentUser.enable` (recommended:
   they come back when it is switched on), or delete them outright, given the
   decision not to plan the agent user (#3713 closed as not planned)?
   Recommended: gate. It's a smaller diff, and the checks stay ready if the
   decision is reversed.
