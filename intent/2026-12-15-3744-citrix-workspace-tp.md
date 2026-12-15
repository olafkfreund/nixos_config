---
status: approved
issue: 3744
author: olafkfreund
---

# Intent: Citrix Workspace 26.11 tech preview on p620 and razer

## Problem

The owner needs Citrix Workspace app for Linux on p620 and razer, and wants the technical preview from
<https://www.citrix.com/downloads/workspace-app/betas-and-tech-previews/workspace-app-tp-for-linux.html>.

The repo already has everything except a usable tarball. The module is `modules/services/citrix-workspace.nix`, the
overlay is `overlays/citrix-workspace.nix` (pinned to 25.08.10.111), and the toggle is
`services.citrix-workspace` in `hosts/common/nixos/dev-workstation.nix`. That toggle is `enable = false`, because the
overlay uses `requireFile` and the 25.08 tarball was deleted (#1555).

A check on 2026-12-15 found:

- The preview is `linuxx64-26.11.0.53.tar.gz`, dated Nov 25 2026. Its download matched the SHA-256 the page
  publishes.
- With the existing overlay it fails in auto-patchelf. Background blur (`libbgblur.so`) links OpenCV
  `libopencv_*.so.500`, and the tarball ships only `lib/third_party/libopencv_*.so.5.0.0`, without the soname links
  that Citrix's own installer would create.
- Once those links exist, it builds, and `wfica`, `selfservice` and `libbgblur.so` have no unresolved libraries.

`requireFile` means the tarball must already be in the Nix store of every host that builds the system. That
includes razer's nightly guarded upgrade, which builds from GitHub on razer itself. A garbage collection that
deletes the tarball breaks the next build.

## Proposed outcome

- **O1.** On p620 and razer, Citrix Workspace 26.11.0.53 is installed and its launcher (`selfservice`) opens.
- **O2.** An `.ica` file or a store launch opens a session through `wfica` on both hosts.
- **O3.** A rebuild of p620 or razer, including razer's nightly guarded upgrade, does not fail because the tarball
  is missing. If it is missing anyway, the build error says how to restore it.
- **O4.** The setup doc and the fetch helper describe the preview version, where to download it, and how to add it
  to a host's store.

## Affected users and systems

- p620 and razer, through `hosts/common/nixos/dev-workstation.nix`.
- `overlays/citrix-workspace.nix`, `pkgs/citrix-workspace/` (the fetch and hash helpers), and
  `docs/applications/CITRIX-WORKSPACE-SETUP.md`.
- p510 is not affected: it does not import `dev-workstation.nix`.

## Constraints

- The tarball sits behind Citrix's EULA and is not redistributable, so it must not be committed or pushed. It lives
  only in host stores and in a local, gitignored folder.
- The tech preview expires or is replaced by Citrix. Moving to a newer preview or to GA must stay a one-line version
  and hash change.
- p510 is not built or deployed. razer is deployed with `just deploy-via-p620 razer`, after the bus announcement.
- The module keeps its existing service hardening. Citrix runs as a desktop app, not as a system service.

## Open questions

- Keep the tarball from garbage collection with a GC root on each host, or accept a rebuild failure and restore by
  hand? Default: a GC root.
- Tech preview or GA? The owner asked for the preview (26.11.0.53). nixpkgs itself carries GA 26.08.0.225.
  Default: the preview.
- The download URL is session-signed. Is downloading it for the owner acceptable as acceptance of the Citrix EULA,
  as `acceptLicense = true` already records in the host config? Default: yes; the owner asked for the install.
