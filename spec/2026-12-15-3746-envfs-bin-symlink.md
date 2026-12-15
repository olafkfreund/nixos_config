---
status: approved
issue: 3746
intent: intent/2026-12-15-3746-envfs-bin-symlink.md
---

# Spec: p620 and razer evaluate again now that envfs makes /bin a symlink

## Design

One change, in `modules/programs/claude-code-managed.nix:1311-1327`, the `#2298` block. Today it does two things for
`/bin`:

- it adds `suid dev` to `fileSystems."/bin".options`, which applies on a switch;
- the `envfs-bin-suid` oneshot remounts `/bin` with `suid,dev` at boot, because envfs ignores its own options.

The block picks its target by the envfs layout nixpkgs provides:

```nix
# nixpkgs >= 39b5f66: /bin is a tmpfiles symlink to usr/bin, and only /usr/bin is mounted.
binIsLink = (config.systemd.tmpfiles.settings."50-envfs" or { }) ? "/bin";
suidMount = if binIsLink then "/usr/bin" else "/bin";
```

- `fileSystems.${suidMount}.options = lib.mkIf envfs [ "suid" "dev" ]`. On new nixpkgs this adds options to the
  `/usr/bin` mount nixpkgs already defines, so there is no longer a `/bin` filesystem with no type. On old nixpkgs it
  is today's `/bin` line.
- The oneshot keeps its name, and remounts `${suidMount}` with `ConditionPathIsMountPoint = suidMount`. On old
  nixpkgs it is byte-for-byte today's unit, so the old system's closure is unchanged.

**Why the marker.** `systemd.tmpfiles.settings."50-envfs"."/bin"` exists only in the new module. The old module uses
`50-envfs` only under `boot.initrd.systemd.tmpfiles.settings`, and checked 2026-12-15, it has no `/bin` rule. Reading
the tmpfiles settings cannot recurse into `fileSystems`, and this module sets no tmpfiles rule of that name. It is
the module's own behaviour that decides, not a version comparison that a backport would break.

**Why `/usr/bin` on the new layout.** agy's sandbox bind-mounts `/bin` and remounts the bind read-only
(`spec/2026-10-14-2298-agy-sandbox-bypass.md`, lines 18-22). mount(2) follows a symlink in its source. With `/bin`
a symlink, the bind is of `/usr/bin`, which carries FUSE's `nosuid,nodev` (measured on p620 today). A user namespace
locks those flags, so the same EPERM would follow. #2298 tested exactly this fix: `/bin` and `/usr/bin` remounted
`suid,dev`, after which the sandbox ran (that spec, lines 36-37 and 66-73). On the new layout `/usr/bin` is the only
mount, so it alone gets the treatment. #2298 also explains why that is harmless: envfs serves symlinks, so suid and dev
follow each target's own mount.

The comment above the block is updated in the same edit: the two layouts and why the target follows the marker.

## Alternatives rejected

- **Delete the block.** It evaluates, but by #2298's own evidence agy's sandbox then fails with EPERM on the new
  layout. That breaks O3 on purpose.
- **Hold nixpkgs at a349d4b in the deploy.** It only postpones this to the next deploy, and holds every other fix in
  nixpkgs back with it.
- **`lib.versionAtLeast` on nixpkgs' version.** A backport of the envfs change would carry an older version string,
  and the check would pick the wrong target.
- **Remount both paths on the new layout.** `/bin` is a symlink there, and `mount -o remount /bin` would act on
  `/usr/bin` a second time. One mount, one remount.
- **Change nixarchy.** It sets nothing under `/bin`; the defect is this module's.

## Risks

- **The remount may not apply on the switch** that changes the layout. The switch replaces the `/bin` mount with a
  symlink (tmpfiles `L+`), and `/usr/bin` gains the options. If `switch-to-configuration` does not remount
  `/usr/bin`, the oneshot covers it: it is a new unit on the new layout, so the switch starts it. Checked on p620
  after the switch (O3), and fixed by `systemctl start envfs-bin-suid` if needed, before any reboot.
- **The live `/bin` mount on p620 during the switch.** tmpfiles' `L+` removes the directory to put the symlink in
  its place, and the old envfs `/bin` mount is still mounted there. nixpkgs' own comment says `L+` "replaces the /bin
  directory of older generations". If the switch cannot replace it live, the symlink appears at the next boot, and
  `/bin` keeps working through the old mount until then. Checked after the switch with `ls -ld /bin` and
  `findmnt /bin`.
- **razer** reboots nightly through its guarded upgrade. It gets the same evaluation, and the initrd rule makes the
  symlink at boot.
- **Hosts.** p620 and razer. p510 is out of scope and needs the owner's OK.

## Verification

- **O1:**
  - `nix eval` of `nixosConfigurations.{p620,razer}.config.system.build.toplevel.drvPath`, with nixpkgs 39b5f66 and
    nixarchy edge db2ece4d: both print a path. Before the fix, both fail with the `fsType` error (the red run).
  - `nix build` of both toplevels.
  - Post-merge: `just update-commit-deploy p620 nixarchy` exits 0, then the same for razer.
- **O2:**
  - With nixpkgs a349d4b, both toplevels' `drvPath`s equal the ones built from `main`. This is evaluated in the same
    tree, the old module copied beside the new one, so the commit is not the difference.
  - On new nixpkgs: `config.fileSystems ? "/bin"` is false, and `config.fileSystems."/usr/bin".options` contains
    `suid` and `dev`.
- **O3:** post-merge, on p620:
  - `findmnt -no OPTIONS /usr/bin` shows no `nosuid`/`nodev`, and `ls -ld /bin` shows the symlink (or the old
    mount, until the next boot; see Risks).
  - A sandboxed `agy --sandbox` `run_command` (a harmless `true` in a scratch directory) completes with no `EPERM`
    and no "connection reset by peer".
  - If it fails, the error and `/proc/self/mountinfo` go on #3746 before any further workaround.
