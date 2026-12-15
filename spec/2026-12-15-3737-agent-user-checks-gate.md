---
status: approved
issue: 3737
intent: intent/2026-12-15-3737-agent-user-checks-gate.md
---

# Spec: flake check: agent-user checks fail while the agent user is off

## Design

In `checks/agent-user-closure.nix`, wrap the two p620 checks (`agent-user-nixi`, `agent-user-closure`) in
`lib.optionalAttrs p620.features.agentUser.enable { … }` and merge the fixture checks after it with `//`. The fixture
checks stay as they are: they build their own stubs through `overlays/agent-guard.nix` (lines 91-98) and read nothing
from p620's flag.

`flake.nix` (lines 631-634) is unchanged. `nixiPlugin` and `p620` stay `let` bindings, so with the flag off they are
never forced. Reading `features.agentUser.enable` only evaluates p620's module system to that option, which the
flake's other checks already do.

When the owner turns the agent user back on, both checks are present again with no edit (O3).

## Alternatives rejected

- **Read `nixos.pkgs.nixi-claude or …` with a fallback:** the check would pass or fail against a stand-in while the
  feature is off, which tests nothing, and `agent-user-closure` would still fail on its premise.
- **Point the checks at an `extendModules` copy of p620 with the agent user forced on:** it checks a configuration
  no host runs, and doubles p620's evaluation in every flake check.
- **Remove the two checks:** they protect the #3677 guarantee and must come back when the feature does (constraint).

## Risks

- A check hidden behind the flag can't fail while the flag is off. That is the intended behaviour: the owner turned
  the feature off (#3714). No host or deploy changes.
- `nix flake check` may then stop at another, unrelated failure. O1 reports that separately instead of fixing it here.

## Verification

- O1: `nix flake check --no-build` on the branch gets past `agent-user-*`; any later failure is named and filed.
  Red: the same on origin/main stops at `agent-user-nixi` with `attribute 'nixi-claude' missing`.
- O2: `nix eval .#checks.x86_64-linux --apply 'c: builtins.filter (n: builtins.match "agent-user.*" n != null)
  (builtins.attrNames c)'` lists only the six fixtures.
- O3: the same eval with p620 forced to `features.agentUser.enable = true` (an `extendModules` copy passed to the
  check file in a `nix eval --impure --expr`) lists all eight names, with the file unchanged.
