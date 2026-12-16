---
status: approved
issue: 3754
author: olafkfreund
---

# Intent: agy's terminal sandbox can run commands on NixOS

## Problem

The agy CLI (1.5.30, run through the `agy-nix-ld` wrapper in `modules/ai/antigravity-cli.nix`) can't run any
command in its sandbox on p620. A sandboxed `run_command true` fails with:

```text
sandbox setup: exec /proc/self/exe: no such file or directory
```

Measured on p620 with strace:

- agy's `sbox` builds a new root at `/dev/shm/setup/root`, and `pivot_root` into it succeeds.
- Then it re-executes itself (`execve("/proc/self/exe")`), which returns `ENOENT`.
- The new root binds only four `/nix/store` paths. agy's ELF interpreter is a `/nix/store` glibc, and that glibc is not
  among them.
- The kernel can't find the interpreter, so it reports `ENOENT` for the program itself.
- nix-ld doesn't help: its `/lib64` loader is itself a symlink into `/nix/store`.

The binds are agy's own choice, made upstream. This is google-antigravity/antigravity-cli#1753, which we confirmed on
1.5.30.

**What this breaks:** every agy run that runs a command in its sandbox. That includes agy diff reviews and agy coder
steps, which plans name in `reviewers:` and `coders:`. #3746's O3 (agy runs a sandboxed command) stays open until this
is fixed.

**A possible fix:** upstream's thread reports that a `read_file(/nix/store)` grant makes `sbox` bind the whole
`/nix/store` read-only. `home/development/antigravity-config.nix:519-539` already merges a read-only allow-list into
`antigravity-cli/settings.json` (`permissions.allow`, #2471). We haven't measured this here yet.

## Proposed outcome

- **O1.** On p620, a sandboxed agy `run_command true` exits 0, with no `exec /proc/self/exe` error.
- **O2.** agy's sandbox still can't write to `/nix/store`: a sandboxed `touch /nix/store/x` fails.
- **O3.** A setting already in `antigravity-cli/settings.json` survives the activation, and only the new grant is added.

## Affected users and systems

- p620 and razer: every host whose Home Manager config enables `programs.antigravityConfig`.
- Agent runs that use agy, as reviewer or coder.
- p510 only with the owner's OK.

## Constraints

- **Grant only read access to `/nix/store`.** The store is world-readable already, so a read grant exposes nothing new.
  It must not grant writes, and must not grant `$HOME` or `/run/agenix`.
- **Use the #2471 merge as it is.** The settings file syncs across hosts, so it's written only on change.
- **No patch to agy's binary or its sandbox.** The sandbox fix belongs upstream (#1753). This grant is a workaround, and
  it's removed once upstream binds the interpreter itself.
- **The p620 switch follows the usual gates:** no busy runner, nothing queued, and announce on the bus first.

## Open questions

1. Should the spec first measure whether `read_file(/nix/store)` really changes what `sbox` binds on 1.5.30? If it
   doesn't, the spec moves to another fix, such as a nix-ld-free wrapper with a statically linked loader.
   **Answer (owner, 2026-12-16):** yes, measure first.
2. Should the grant apply only to hosts where `agy` is installed, or wherever `programs.antigravityConfig` is on?
   **Answer (owner, 2026-12-16):** wherever `programs.antigravityConfig` is on, beside the existing allow-list.
