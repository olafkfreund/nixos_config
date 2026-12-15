---
status: approved
issue: 3744
intent: intent/2026-12-15-3744-citrix-workspace-tp.md
---

# Spec: Citrix Workspace 26.11 tech preview on p620 and razer

## Design

Reuse the existing module, overlay and toggle, and change four things.

1. **Overlay** (`overlays/citrix-workspace.nix`):
   - Override `prev.citrix-workspace`, nixpkgs' current name; `citrix_workspace` now only warns that it was
     renamed. Set `version = "26.11.0.53"` and the hash `sha256-Fkqmjr4veehosPikyRI04/xbStfFrb2GUcO1IjllaZw=`
     (the page's published SHA-256 `164aa68e…699c`).
   - Point the `requireFile` URL and message at the tech-preview page, with the local path
     `~/.config/nixos/pkgs/citrix-workspace/linuxx64-26.11.0.53.tar.gz`.
   - In `postInstall`, before the existing webkit step, link each `lib/third_party/libopencv_*.so.5.0.0` to its
     soname `libopencv_*.so.500`, so auto-patchelf resolves background blur (`libbgblur.so`). A test build on
     2026-12-15 succeeded this way, and `wfica`, `selfservice` and `libbgblur.so` showed no `not found` in `ldd`.
2. **Module** (`modules/services/citrix-workspace.nix`):
   - Default `package` to `pkgs.citrix-workspace`.
   - Add `system.extraDependencies = [ cfg.package.src ]`. This puts the tarball in the system closure, which does
     three things:
     - The current system profile is a GC root for it, so a garbage collection keeps it while any generation
       still uses it.
     - `just deploy-via-p620 razer` copies the closure to razer, so razer's own nightly guarded upgrade finds
       the tarball in its store.
     - Only p620, the build host, needs the tarball added by hand, once.
   - Remove `allowBroken = true` and the two `permittedInsecurePackages` entries (`libsoup-2.74.3`,
     `webkitgtk-2.42.4`). The 2026-12-15 build with only `allowUnfree` produced the same store path, and
     `allowBroken` lets every broken package in the system through.
   - Remove the inbound firewall rules (TCP 1494 and 2598, UDP 1604 and 16500). Those are ports for servers and
     the ICA browser. A Workspace client only connects out, so they open the hosts for nothing.
3. **Toggle** (`hosts/common/nixos/dev-workstation.nix`): `services.citrix-workspace.enable = true`, and drop the
   "Off" comment. This covers p620 and razer; p510 does not import the file.
4. **Helpers and docs**:
   - `pkgs/citrix-workspace/fetch-citrix.sh`: `VERSION` and the URL move to the preview.
   - `update-hashes.sh`: its `sed` only replaces an all-zero hash, so it would never update this overlay. Make it
     replace the existing `sha256 = "…"` line.
   - `.gitignore`: `pkgs/citrix-workspace/*.tar.gz`, so the EULA tarball is never committed.
   - `docs/applications/CITRIX-WORKSPACE-SETUP.md`: the preview, the one-time `nix-store --add-fixed` on p620, why
     razer needs nothing, and how to move to a newer build (version and hash only).

## Alternatives rejected

- **A manual GC root per host** (`nix-store --add-root`): it needs a step on each host and drifts from the
  configuration. `system.extraDependencies` is declarative and carries the tarball to razer at no extra cost.
- **Fetch from Citrix at build time:** the URL is session-signed and expires, and the file sits behind the EULA.
- **Commit the tarball or put it in a binary cache we publish:** Citrix does not allow redistribution.
- **GA 26.08 from nixpkgs:** the owner asked for the preview. Going back is a version and hash change.
- **Skip background blur with `autoPatchelfIgnoreMissingDeps`:** the libraries are in the tarball. Linking them
  keeps the feature at no cost.

## Risks

- **p620 store:** a store without the tarball fails the build with the `requireFile` message. This happens on a
  fresh install, or after a `nix-store --delete` of the path. The message names the URL and the command.
- **razer:** razer's nightly upgrade builds from GitHub. If it runs before razer has received the tarball through
  a deploy, it fails the same way. The guarded upgrade then keeps the old generation, so razer keeps working. The
  first deploy after the merge closes this gap.
- **Preview builds:** they are replaced, and the next one may change bundled libraries again. A failing build
  only affects the Citrix overlay and is visible at `just test-host`.
- **Wayland:** both hosts run Hyprland with `services.xserver.enable = true`, so the module's assertion holds.
  Citrix runs through XWayland. Display or input issues there are upstream's, and O1 and O2 check them by hand.
- **The removed firewall rules and `allowBroken`:** a package that only built because of `allowBroken` fails
  `just test-host`. The builds catch it before any deploy.

## Verification

- O1:
  - `just test-host p620` and `just test-host razer` pass.
  - `nix path-info -r` on each system contains `citrix-workspace-26.11.0.53`.
  - After the deploy, `selfservice` opens on p620 and on razer (manual, post-merge).
- O2: after the deploy, an `.ica` file or a store launch opens a session through `wfica` on both hosts (manual,
  post-merge, with the owner's store).
- O3:
  - `nix path-info -r` of each built system contains `linuxx64-26.11.0.53.tar.gz` (through
    `system.extraDependencies`).
  - After the razer deploy, `nix path-info /nix/store/k2n182jamx05lnglcdz2nhr7mdfklx3g-linuxx64-26.11.0.53.tar.gz`
    succeeds on razer.
  - The next nightly upgrade on razer succeeds (post-merge).
- O4: markdownlint on the doc, and `bash -n` plus shellcheck on both helpers. A dry run of `update-hashes.sh` on a
  copy of the overlay replaces the hash.
