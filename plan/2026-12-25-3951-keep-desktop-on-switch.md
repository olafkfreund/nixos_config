---
status: approved
issue: 3951
tiers:
  1: "standard — a small VM test, new logic"
  2: "standard — one setting with a precedent in the same file, but it changes what a deploy restarts"
reviewers:
  - codex (plan) # the change decides whether a deploy ends the desktop
  - codex (diff) # fresh diff review; the manager (Claude Code) implements
files:
  - checks/keep-desktop-on-switch.nix
  - flake.nix # registers the test; no input changes
  - modules/system-utils/system_util.nix
  - plan/2026-12-25-3951-keep-desktop-on-switch.md
dependencies: []
---

# Plan: a deploy leaves the running desktop alone

## Why

On 2026-12-25 at 13:28 a deploy on p620 ended the logged-in desktop, and remote desktop (gliff) had nothing to show. The
owner was away.

- The deploy brought a new Omarchy build. Its store path is written in the user service `omarchy-hyprland.service`, so
  the service counted as changed. The log says: `stopping the following user units: omarchy-crash-watch.service,
  omarchy-hyprland.service, omarchy-sleep-lock.service`.
- That service is the desktop, so the open apps closed with it.
- The deploy then started it again outside a login. Hyprland could not open the graphics card
  (`Couldn't open device at /dev/dri/card1`) and crashed.

The issue first blamed `greetd`. The log says otherwise: `NOT restarting the following changed units: greetd.service`.

## Proposed outcome

- **O1.** A deploy that changes `omarchy-hyprland.service` does not stop it.
- **O2.** The first deploy that contains this fix keeps the desktop it runs under.

## Design

Set `restartIfChanged = false` for the user service `omarchy-hyprland`, next to the three audio services that already
have it so that a deploy leaves them running (`modules/system-utils/system_util.nix`). NixOS writes this as
`X-RestartIfChanged=false` into the service's existing drop-in. The deploy tool then skips the service
(`switch-to-configuration-ng`, `handle_modified_unit`). It reads the flag from the new configuration, so the first
deploy with the fix is covered too.

`modules/core.nix` imports the file, so p620, razer and p510 all get the setting. All three define this service.

Consequence: a new Omarchy or Hyprland version reaches the running desktop at the next login, not during the deploy.

Alternatives rejected:

- `greetd.restartIfChanged = false`, as the issue first proposed: greetd is already left running.
- The same setting in nixarchy only: right for its other users, but it reaches these hosts later, through a release and
  a lock bump. It can follow as a separate nixarchy issue.
- Also covering `omarchy-crash-watch` and `omarchy-sleep-lock`: they are small helpers, and should run the new version.

Risk: after a deploy the running desktop still uses the old version while newly started commands come from the new one.
The audio services already work this way. Logging in again ends it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 A deploy that changes `omarchy-hyprland.service` does not stop it | the VM test, second switch | pre-merge |
| O2 The first deploy that contains this fix keeps the desktop it runs under | the VM test, first switch; confirmed on p620 after the merge by an unchanged `MainPID` | pre-merge |

## Steps

1. `checks/keep-desktop-on-switch.nix`, registered in `flake.nix` next to `hm-boot-skip`: a VM with a logged-in user and
   a stand-in `omarchy-hyprland` user service, built like the real one (a packaged service plus a drop-in). The start
   configuration lacks the setting; two further configurations change the service and take `restartIfChanged` from
   p620's real configuration. The test switches to both and checks that the service keeps its process ID and that the
   log names it as not restarted. → verify by `nix build .#checks.x86_64-linux.keep-desktop-on-switch`, which must fail
   at the first switch before step 2.
   Deps: none
   Traps: the test switches only inside a disposable VM. A dry run on p620 cannot replace it: the deploy tool's dry run
   ends before it looks at user services.
   Skills: none
2. `modules/system-utils/system_util.nix`: add `omarchy-hyprland.restartIfChanged = false;` to the
   `systemd.user.services` block of the audio services, and extend its comment. → verify by the same test passing,
   `nix eval` of the option on all three hosts, and full builds of p620 and razer.
   Deps: 1
   Traps: p510 is evaluated, not built.
   Skills: none

## Post-merge

1. Until this is merged, deploy neither p620 nor razer: a new Omarchy build would end the desktop.
2. Note the service's `MainPID`, deploy p620 with `just p620`, and compare.
3. Deploy razer from razer itself with `just deploy-via-p620 razer`, once
   the other work on its `flake.lock` is finished.
4. If the p620 desktop does end, log in again over SSH with the command on issue 3951. No reboot is needed.

## Tests

- `nix build .#checks.x86_64-linux.keep-desktop-on-switch`: fails before step 2, passes after it.
- `nix eval` of `systemd.user.services.omarchy-hyprland.restartIfChanged`: `false` on p620, razer and p510.
- `just test-host p620` and `just test-host razer`: pass.
- `statix check` and `deadnix` on the changed files: no new findings.

## Rollback

Revert the commit and deploy. That deploy changes the service again, so it ends the desktop once.

## Deviations

None yet.

## Evidence

- 1: `nix build .#checks.x86_64-linux.keep-desktop-on-switch` → before step 2: exit 1, the service was stopped
- 2: `nix build .#checks.x86_64-linux.keep-desktop-on-switch` → exit 0, both switches kept the process ID
- 2: `nix eval` → `restartIfChanged` is false on p620, razer and p510
- 2: `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → exit 0 for both
- O1: `nix build .#checks.x86_64-linux.keep-desktop-on-switch` → second switch passes
- O2: `nix build .#checks.x86_64-linux.keep-desktop-on-switch` → first switch passes

## Review triage

- codex-plan r1: not obtained (quota_exhausted)
- codex-diff r1: not obtained (quota_exhausted)
