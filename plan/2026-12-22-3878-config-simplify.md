---
status: approved
issue: 3878
tiers:
  1: "standard — larger than 40 lines; behaviour-preserving, checked by comparing evaluated values"
  2: "light — two deleted lines, checked by evaluation"
reviewers:
  - codex # plan review, agent-team mode
  - codex (diff) # diff review by a provider other than the implementer
files:
  - home/development/productivity.nix
  - hosts/razer/configuration.nix
  - plan/2026-12-22-3878-config-simplify.md
dependencies: []
---

# Plan: small config simplifications

## Why

The 2026-12-22 config review found dead code in `productivity.nix`, settings on razer that never apply, and
Obsidian installed on p510 although that host turns it off. The review's third item, a scheduled prune of Nix's
download cache, moved to issue 3879 after the plan review.

## Proposed outcome

- **O1.** `productivity.nix` holds no code for tools that are switched off. On p620 and razer the owner keeps the
  same packages, aliases, variables and generated files, except the duplicate Obsidian package.
- **O2.** Obsidian and `quick-note` follow `features.programs.obsidian`: p620 and razer keep both, p510 gets
  neither.
- **O3.** Razer's effective `max-jobs` and `cores` are unchanged after its overridden lines are gone.

## Design

- **productivity.nix.** Replace the private `cfg` switches (lines 11-93) and the seven `optional` lists (95-155)
  with the packages that are switched on, plus the unconditional `jq` and `bc`. Delete the Taskwarrior,
  Timewarrior and Flameshot branches and the scripts only they use (158-342). Keep the outer
  `features.development.productivity` gate.
- Switched on today: slack, discord, telegram, aspell, ranger, fzf, fd, ripgrep, bat, eza, unzip, p7zip, unrar,
  wl-clipboard, asciinema. Everything else but Obsidian is off.
- **Obsidian.** Drop the package here: `modules/obsidian/default.nix` already installs it system-wide where
  `features.programs.obsidian` is on. Gate `quick-note` and the two help lines on that same option.
- **razer.** Delete `max-jobs` and `cores` (`hosts/razer/configuration.nix:211-212`): they are `mkDefault`, and
  `modules/nix/nix.nix:43-44` sets both without it. `keep-outputs` and `keep-derivations` take effect and stay.
- Rejected: turning the switches into real options. Nobody sets them per host.
- Risk: an active alias or file lost in the edit. The before and after comparison covers contents, not only names.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 same owner environment on p620 and razer | evaluated packages, aliases, variables, and each generated file's text and executable flag, before and after | pre-merge |
| O2 Obsidian follows the host setting | system packages, owner packages, the `quick-note` file and the help text, checked separately on all three hosts | pre-merge |
| O3 razer build settings unchanged | evaluated `nix.settings.max-jobs` and `cores` before and after | pre-merge |

## Steps

1. home/development/productivity.nix:1-684: simplify and gate Obsidian as in Design. Save the values named in O1
   first. → verify O1 on p620 and razer, and O2 on all three hosts.
   Deps: none
   Traps: keep every `mkDefault`; the dashboard file stays, minus its disabled sections; `osConfig` must be a
   module argument; p510 is evaluated only.
   Skills: home-manager
2. hosts/razer/configuration.nix:211-212: delete the two overridden lines. → verify O3, then that
   `just test-host p620` and `just test-host razer` build.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`). Ask the owner before p510.

## Tests

- `just check-syntax`, `just validate-quick` → pass.
- `just test-host p620` and `just test-host razer` → build.

## Rollback

`git revert` the squash commit and deploy.

## Deviations

- Step 1 also drops two tips from `productivity-help` that name `task` and `timew`, which are not installed, and
  leftover blank lines and comments in the two generated scripts.
- p510 keeps the Obsidian launcher entry from `home/desktop/com.nix`, which is outside this plan. Issue 3880.
- Review findings F1 to F4 and F7 were settled by moving the cache prune out of this plan to issue 3879.

## Evidence

- 1: `nix eval --json .#nixosConfigurations.HOST.config --apply SNAPSHOT, before and after` → on p620 and razer only the duplicate obsidian package, the two edited scripts and the generated font list differ
- 2: `nix eval --json .#nixosConfigurations.razer.config --apply SNAPSHOT, before and after` → max-jobs auto, cores 0, both times
- 2: `just test-host p620, just test-host razer` → both exit 0
- O1: `diff before-p620.json after-p620.json` → aliases, variables, executable flags and every other file identical, same for razer
- O2: `jq over after-HOST.json` → p620 and razer have the system package, quick-note and the help lines; p510 has none of them
- O3: `jq .nix after-razer.json` → auto and 0, same as before

## Review triage

- codex r1: 7 findings
- codex r1 F1 [blocker] root would prune a folder the owner can replace => fixed (6dd8c650a)
- codex r1 F2 [blocker] a process check does not lock out a running nix => fixed (6dd8c650a)
- codex r1 F3 [blocker] privileged deletion is heavy work => fixed (6dd8c650a)
- codex r1 F4 [blocker] a missing cache folder breaks the sandboxed unit => fixed (6dd8c650a)
- codex r1 F5 [blocker] check the Obsidian package and helpers separately => fixed (6dd8c650a)
- codex r1 F6 [blocker] compare script contents and flags, not only names => fixed (6dd8c650a)
- codex r1 F7 [blocker] a manual start does not prove the timer => fixed (6dd8c650a)
- codex-diff r1: 2 findings
- codex-diff r1 F1 evidence lines for steps 1 and 2 not in the format CI accepts => fixed (plan/2026-12-22-3878-config-simplify.md)
- codex-diff r1 F2 review rounds not recorded => fixed (plan/2026-12-22-3878-config-simplify.md)
