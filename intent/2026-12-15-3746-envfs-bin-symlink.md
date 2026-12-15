---
status: approved
issue: 3746
author: olafkfreund
---

# Intent: p620 and razer evaluate again now that envfs makes /bin a symlink

## Problem

p620 and razer no longer evaluate on nixpkgs 39b5f66 (2026-12-13). The p620 deploy on 2026-12-15 stopped at its
freshness check, before switching anything:

```text
error: The option `fileSystems."/bin".fsType' was accessed but has no value defined.
```

nixpkgs changed its envfs module (`nixos/modules/tasks/filesystems/envfs.nix`) between a349d4b and 39b5f66:

- **a349d4b:** it mounts envfs at `/usr/bin` and bind-mounts `/bin` (`fsType = "none"`).
- **39b5f66:** it mounts only `/usr/bin`. `/bin` becomes a symlink to `usr/bin`, created by tmpfiles rule `50-envfs`
  in the initrd and on a switch.

`modules/programs/claude-code-managed.nix:1316` sets `fileSystems."/bin".options = [ "suid" "dev" ]` whenever envfs is
on. It also has a oneshot, `envfs-bin-suid`, that remounts `/bin` with `suid,dev` at boot. Both exist for agy's
terminal sandbox (#2298):

- the sandbox remounts `/bin` read-only;
- a user namespace locks envfs's FUSE `nosuid,nodev` flags, so a remount that leaves them out fails with `EPERM`.

On the new nixpkgs, the option alone declares a `/bin` filesystem with no type, so evaluation fails. nixarchy turns
envfs on by default, so every host importing this module is affected.

Measured on p620's toplevel:

| nixarchy | nixpkgs | Result |
|---|---|---|
| edge db2ece4d | a349d4b | evaluates |
| edge db2ece4d | 39b5f66 | fails |
| edge 1bc1fde9 (the previous edge) | 39b5f66 | fails |

The new nixarchy edge is not the cause.

On p620 today, on the old nixpkgs:

- `/bin` is a FUSE mount with `ro` and no `nosuid,nodev`, because the oneshot has run;
- `/usr/bin` is FUSE with `ro,nosuid,nodev`.

## Proposed outcome

- **O1.** p620 and razer evaluate and build on nixpkgs 39b5f66 or newer, with nixarchy's edge, and
  `just update-commit-deploy` succeeds for both.
- **O2.** No `/bin` mount option or `/bin` remount is declared once nixpkgs' envfs no longer mounts `/bin`. On a host
  still on an older nixpkgs, today's behaviour is unchanged.
- **O3.** agy's terminal sandbox works on p620 after the switch: a sandboxed `run_command` (`agy --sandbox`) completes
  with no `EPERM` and no "connection reset by peer". If it does not, the cause is named on #3746 before any
  workaround is added.

## Affected users and systems

- p620 and razer, and any other host that imports `modules/programs/claude-code-managed.nix` with envfs on (nixarchy
  turns it on by default).
- agy's terminal sandbox, the reason for the existing workaround.
- The deploy pipeline: `just update-commit-deploy` moves nixpkgs forward on every deploy, so p620 and razer cannot
  take any nixarchy release until this is fixed.

## Constraints

- No change to nixarchy: it sets nothing under `/bin`.
- p510 is not involved, and needs the owner's OK before any build or deploy.
- Deploy p620 only with no self-hosted runner busy and nothing queued, announced on the agent bus.

## Open questions

- If agy's sandbox still needs `suid,dev` once `/bin` is a symlink, does the fix belong in this repo, or does
  `/usr/bin`, which now carries `nosuid,nodev`, need the same remount? O3's check answers which. A remount of
  `/usr/bin` would be a new workaround, so the spec decides it, not this intent.
