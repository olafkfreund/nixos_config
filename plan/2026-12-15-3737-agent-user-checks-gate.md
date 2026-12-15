---
status: approved
issue: 3737
spec: spec/2026-12-15-3737-agent-user-checks-gate.md
tiers:
  1: "light — one check file, about 10 changed lines, checked by nix eval and nix flake check"
reviewers:
  - codex (diff) — agent-team default diff reviewer; Claude implemented the step
files:
  - checks/agent-user-closure.nix
  - plan/2026-12-15-3737-agent-user-checks-gate.md
dependencies: []
---

# Plan: flake check: agent-user checks fail while the agent user is off

The two p620 checks in `checks/agent-user-closure.nix`, `agent-user-nixi` and `agent-user-closure`, read p620's
agent-user packages and options. Since #3714 turned `features.agentUser.enable` off, `pkgs.nixi-claude` no longer
exists, and `nix flake check` stops there. Gate those two checks on p620's flag with `lib.optionalAttrs`, and keep
the six fixture checks unconditional: they build their own stubs through `overlays/agent-guard.nix`. `flake.nix`
does not change. With the flag back on, both checks return unchanged.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 `nix flake check` gets past the agent-user checks; a later failure is reported separately | `nix flake check --no-build` on the branch | pre-merge |
| O2 with the flag off, the two p620 checks are not in `checks.x86_64-linux` | `nix eval` of the agent-user check names | pre-merge |
| O3 with the flag on, both checks return with no edit; fixtures always stay | `nix eval --impure` with p620 forced on | pre-merge |

## Steps

1. `checks/agent-user-closure.nix:127-146`: wrap `agent-user-nixi` and `agent-user-closure` in
   `lib.optionalAttrs p620.features.agentUser.enable { … }`, then `//` the fixture attribute set (lines 147-164)
   unchanged → verify by the O1, O2 and O3 commands under Tests.
   Deps: none
   Traps: keep `p620` and `nixiPlugin` as `let` bindings so they are not forced while the flag is off; do not touch
   `flake.nix` or turn the agent user on (#3714); never build or deploy p510.
   Skills: none

## Post-merge

1. None: no host configuration changes and nothing is deployed.

## Tests

- O2: `nix eval .#checks.x86_64-linux --apply 'c: builtins.filter (n: builtins.match "agent-user.*" n != null)
  (builtins.attrNames c)'` → the six fixture names only.
- O3: `nix eval --impure --expr` that imports the check file with p620 extended by
  `features.agentUser.enable = lib.mkForce true` → all eight names.
- O1: `nix flake check --no-build` → passes the agent-user checks.

## Rollback

Revert the commit; the checks are evaluation-only and nothing is deployed.

## Deviations

None yet.

## Evidence

## Review triage
