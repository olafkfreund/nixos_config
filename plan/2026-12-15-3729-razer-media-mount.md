---
status: approved
issue: 3729
spec: spec/2026-12-15-3729-razer-media-mount.md
tiers:
  1: "light — one config block in one file, checked by eval and the razer build"
reviewers:
  - codex-diff  # agent-team diff review; Codex, since the manager (Claude) implements
files:
  - hosts/razer/configuration.nix
  - plan/2026-12-15-3729-razer-media-mount.md
dependencies: []
---

# Plan: mount p510's media share on razer

razer gets the same `/mnt/media` NFS automount as p620, but pointed at p510's
Tailscale address `fleet.p510.tailnet` (100.118.96.32) so it works away from
home. Options are copied from p620: `noauto`, `x-systemd.automount`,
`x-systemd.idle-timeout=300`, `soft`, `timeo=50`, `retrans=3`, `bg`,
`noatime`, `rsize=1048576`, `wsize=1048576`. The `nfs` fsType makes NixOS
install `mount.nfs` and run `rpc-statd`. p620 and p510 are not touched.

The only step is light with a check, so there is no plan review. The diff
review runs, because agent-team mode is on.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 listing /mnt/media on razer shows p510's share over Tailscale | after the switch `ls /mnt/media` on razer lists entries and `findmnt -n -o SOURCE /mnt/media` is `100.118.96.32:/mnt/media` | post-merge |
| O2 razer does not hang when p510 is unreachable | eval of razer's `fileSystems."/mnt/media".options` has noauto, x-systemd.automount, soft, timeo=50, retrans=3; after the switch `mnt-media.automount` is active | pre-merge |
| O3 p620 and p510 unchanged | `git diff origin/main --stat` lists no p620 or p510 file; p620's evaluated device is `192.168.1.64:/mnt/media` | pre-merge |

## Steps

1. hosts/razer/configuration.nix, after the `networking.hosts` block
   (~line 272): add `fileSystems."/mnt/media"` with
   `device = "${fleet.p510.tailnet}:/mnt/media"`, `fsType = "nfs"` and the
   options above, with a one-line comment pointing at p620's block →
   verify by `nix eval .#nixosConfigurations.razer.config.fileSystems."/mnt/media".device`
   and `just test-host razer`
   Deps: none
   Traps: `fleet` is already in scope (line 10); no services inline; p510
   is never built.
   Skills: none

## Post-merge

1. Announce on the bus, then `AGENT_BUS_ANNOUNCED=1 just deploy-via-p620 razer`.
2. If the switch exits 4 on `mnt-media.automount`, stop `mnt-media.mount` and
   start `mnt-media.automount` on razer.
3. Check O1 and O2 on razer.

## Tests

- `nix eval` of razer's device → `"100.118.96.32:/mnt/media"`.
- `just test-host razer` → builds.
- `nix eval` of p620's device → `"192.168.1.64:/mnt/media"`.

## Rollback

Revert the PR and redeploy razer; nothing outside razer changes.

## Deviations

- Step 1: `bg` replaced by `x-systemd.mount-timeout=15`. systemd.mount(5)
  turns `bg` into `x-systemd.mount-timeout=infinity,retry=10000`, so first
  access would wait forever while p510 is unreachable, breaking O2. Found by
  the Codex diff review (r1 F1). p620 keeps `bg`; not in scope here.

## Evidence

- 1: 962bd51e7
- 1: 8c2aeb33d
- 1: `AGENT_BUS_ANNOUNCED=1 just test-host razer` → builds; result equals the evaluated toplevel of 8c2aeb33d
- O2: `nix eval .#nixosConfigurations.razer.config.fileSystems."/mnt/media".options` → automount, soft, mount-timeout=15
- O3: `git diff origin/main --stat` → razer config and the artifacts only; p620 device still 192.168.1.64

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] bg gives an infinite mount timeout on first access => fixed (8c2aeb33d)
- codex-diff r1 F2 razer build unverified => rejected: built from the dirty tree; rebuilt at 8c2aeb33d
