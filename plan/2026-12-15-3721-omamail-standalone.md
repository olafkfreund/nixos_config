---
status: approved
issue: 3721
spec: spec/2026-12-15-3721-omamail-standalone.md
tiers:
  1: "light — delete one module and two import lines, checked by building both hosts"
  2: "light — two deleted lines and two comment edits, checked by git grep and the host builds"
reviewers:
  - codex-diff  # agent-team diff review; Codex, since the manager (Claude) implements
files:
  - hosts/common/nixos/omarchy-omamail.nix  # deleted
  - hosts/p620/nixos/nixarchy.nix
  - hosts/razer/nixos/nixarchy.nix
  - Users/olafkfreund/p620_home.nix
  - Users/olafkfreund/razer_home.nix
  - Users/olafkfreund/profile.nix
  - home/shell/gogcli/default.nix
  - plan/2026-12-15-3721-omamail-standalone.md
dependencies: []
---

# Plan: remove Omamail from p620 and razer

The owner dropped Omamail for the Gmail PWA. User state (plugin, app, config,
cache, keyring) was already removed by hand on both hosts on 2026-12-15. This
plan removes what the flake still declares: the `omamail-no-restore` user unit
module and its two imports. It also deletes the `mailNotify = false` lines, so
gog's new-mail notification (default `true`) returns, and drops Omamail from
two comments. `libsecret` stays installed. p510 is untouched.

Every step is light with a check, so there is no plan review. The diff review
runs, because agent-team mode is on.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no repo file outside intent, spec and plan names Omamail | `git grep -i omamail -- ':!intent' ':!spec' ':!plan'` prints nothing | pre-merge |
| O2 p620 and razer build and no omamail-no-restore unit exists after the switch | `just test-host p620` and `just test-host razer` pass; after the switch `systemctl --user cat omamail-no-restore` finds no unit on either host | post-merge |
| O3 one notification per new Gmail mail | after the switch `systemctl --user is-active gog-mail-watch.timer` is active on both hosts; the owner confirms no doubles | post-merge |

## Steps

1. Delete `hosts/common/nixos/omarchy-omamail.nix`. Remove line 52
   `../../common/nixos/omarchy-omamail.nix` from `hosts/p620/nixos/nixarchy.nix`
   and line 46 (same text) from `hosts/razer/nixos/nixarchy.nix`.
   → verify by `just test-host p620` and `just test-host razer`.
   Deps: none
   Traps: explicit imports only, with no auto-discovery; razer heavy builds
   run on p620.
   Skills: none
2. Delete line 51 of `Users/olafkfreund/p620_home.nix` and line 54 of
   `Users/olafkfreund/razer_home.nix` (`mailNotify = false; # Omamail …`).
   In `home/shell/gogcli/default.nix:119` change "a mail client (Omamail)"
   to "a mail client". In `Users/olafkfreund/profile.nix:185-187`, change the
   comment to `# secret-tool — libsecret's CLI. The gnome-keyring daemon is
   already running here; only the binary was missing.`
   → verify by the O1 `git grep` and the step 1 builds (run after this step).
   Deps: none
   Traps: no backticks in `git commit -m`.
   Skills: none

## Post-merge

1. Announce on the agent bus, then deploy p620 (`just p620`) and razer
   (`just deploy-via-p620 razer`) from `main`.
2. Run the O2 and O3 runtime checks on both hosts and tick them on #3721.

## Tests

- `git grep -i omamail -- ':!intent' ':!spec' ':!plan'` → no output.
- `just test-host p620` and `just test-host razer` → both build.

## Rollback

Revert the PR, then redeploy p620 and razer. The user-side removal is not
part of this change. Undoing it means installing Omamail again.

## Deviations

None yet.

## Evidence

- 1: b97d3de97
- 1: `just test-host p620` → nixos-system-p620 built, exit 0
- 1: `just test-host razer` → nixos-system-razer built, exit 0
- 2: b97d3de97
- 2: `nix eval home-manager systemd.user (p620, razer)` → omamail-no-restore absent, gog-mail-watch timer present
- O1: `git grep -i omamail -- ':!intent' ':!spec' ':!plan'` → no output, exit 1

## Review triage

- codex-diff r1: 0 findings
