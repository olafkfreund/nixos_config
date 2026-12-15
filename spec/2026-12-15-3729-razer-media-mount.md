---
status: approved
issue: 3729
intent: intent/2026-12-15-3729-razer-media-mount.md
---

# Spec: mount p510's media share on razer

## Design

Add a `fileSystems."/mnt/media"` entry to `hosts/razer/configuration.nix`,
next to the existing `networking.hosts` block that already uses `fleet`.

- `device = "${fleet.p510.tailnet}:/mnt/media"` (100.118.96.32), so the
  mount works at home and away. Tailscale routes it either way.
- `fsType = "nfs"`. NixOS adds `nfs` to `boot.supportedFilesystems` from the
  entry, which installs `mount.nfs` and starts `rpc-statd`. Those were the
  two pieces missing in the manual test.
- The same options as p620: `noauto`, `x-systemd.automount`,
  `x-systemd.idle-timeout=300`, `soft`, `timeo=50`, `retrans=3`, `bg`,
  `noatime`, `rsize=1048576`, `wsize=1048576`. The client negotiates NFSv3,
  as on p620.
- A one-line comment pointing at p620's block for the reasons behind the
  options, instead of copying the long comment.

## Alternatives rejected

- LAN address (192.168.1.64): fails when razer is away from home. Owner chose
  Tailscale.
- Shared module for both hosts: two hosts, one block each; a module adds a
  file and an option for no gain.
- The `p510` host name (pinned in `networking.hosts`): the IP from `fleet` is
  what p620 uses and avoids a resolver dependency.

## Risks

- razer only. An unreachable p510 makes an access fail after about 15 s
  (soft, 5 s × 3), not hang. `noauto` keeps boot unaffected.
- The first switch may hit the same exit 4 as p620 if something mounts the
  path during activation; fix with stop mount, start automount.

## Verification

- O1: after deploy, `ls /mnt/media` on razer lists the share's entries and
  `findmnt /mnt/media` shows `100.118.96.32:/mnt/media`.
- O2: eval of razer's `fileSystems."/mnt/media".options` contains `noauto`,
  `x-systemd.automount`, `soft`, `timeo=50`, `retrans=3`;
  `mnt-media.automount` is active after deploy.
- O3: `git diff origin/main --stat` touches no p620 or p510 host file; p620's
  evaluated device is still `192.168.1.64:/mnt/media`.
