---
status: approved
issue: 3744
spec: spec/2026-12-15-3744-citrix-workspace-tp.md
tiers:
  1: "light — one overlay file, about 15 lines, checked by a test build"
  2: "heavy — firewall and nixpkgs.config changes are security changes; red/green eval checks"
  3: "light — a two-line toggle, checked by test-host"
  4: "standard — three files and new sed logic in update-hashes.sh, with a dry-run check"
  5: "light — documentation, checked by markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review (step 2 is heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - overlays/citrix-workspace.nix
  - modules/services/citrix-workspace.nix
  - hosts/common/nixos/dev-workstation.nix
  - pkgs/citrix-workspace/fetch-citrix.sh
  - pkgs/citrix-workspace/update-hashes.sh
  - pkgs/citrix-workspace/README.md
  - docs/applications/CITRIX-WORKSPACE-SETUP.md
  - plan/2026-12-15-3744-citrix-workspace-tp.md
dependencies:
  - overlays/citrix-workspace.nix  # step 1: Citrix Workspace source moves to the 26.11.0.53 tech-preview tarball
---

# Plan: Citrix Workspace 26.11 tech preview on p620 and razer

Turn the existing Citrix Workspace module back on for p620 and razer, using the 26.11.0.53 tech preview. The
approved spec's decisions:

- **Overlay:** override `prev.citrix-workspace`, nixpkgs' current name (`citrix_workspace` only warns that it was
  renamed). Set `version = "26.11.0.53"` and hash `sha256-Fkqmjr4veehosPikyRI04/xbStfFrb2GUcO1IjllaZw=`, which is the
  page's published SHA-256 `164aa68e…699c` and matched the download. Point the `requireFile` URL and message at the
  tech-preview page. In `postInstall`, link each `lib/third_party/libopencv_*.so.5.0.0` to its `.so.500` soname so
  auto-patchelf resolves `libbgblur.so`.
- **Module:**
  - Default the package to `pkgs.citrix-workspace`.
  - Add `system.extraDependencies = [ cfg.package.src ]`. The tarball is then in the system closure: kept from
    garbage collection, and copied to razer by `just deploy-via-p620 razer`.
  - Remove `allowBroken` and the two `permittedInsecurePackages` entries. A build with only `allowUnfree` gave the
    same store path.
  - Remove the inbound firewall rules (TCP 1494 and 2598, UDP 1604 and 16500): a client only connects out.
- **Toggle:** `enable = true` in `hosts/common/nixos/dev-workstation.nix` (p620 and razer; p510 does not import it).
- **Helpers:**
  - `fetch-citrix.sh` moves to the preview.
  - `update-hashes.sh` replaces whatever hash is there, not only an all-zero one.
  - The spec's `.gitignore` entry already exists: `pkgs/citrix-workspace/.gitignore` has `*.tar.gz`
    (`git check-ignore` confirms it), so no file changes for it.
- **Docs:** the setup doc describes the preview, the one-time `nix-store --add-fixed` on p620, and why razer
  needs nothing.

The tarball is already in p620's store: `/nix/store/k2n182jamx05lnglcdz2nhr7mdfklx3g-linuxx64-26.11.0.53.tar.gz`.
It is never committed: Citrix does not allow redistribution.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Citrix Workspace 26.11.0.53 is installed on p620 and razer and `selfservice` opens | test-host for both hosts and the closure contains `citrix-workspace-26.11.0.53`; after the deploy `selfservice` opens on each | post-merge |
| O2 an `.ica` file or store launch opens a session through `wfica` on both hosts | after the deploy, the owner opens a session on each host | post-merge |
| O3 a rebuild of p620 or razer, including the nightly upgrade, does not fail for a missing tarball, and if it is missing the error says how to restore it | both closures contain the tarball; the evaluated requireFile message names the preview URL, the filename and `nix-store --add-fixed sha256`; after the deploy the tarball is in razer's store and razer's next nightly upgrade succeeds | post-merge |
| O4 the setup doc and fetch helper describe the preview and how to add it to a store | markdownlint; shellcheck on both helpers; the `update-hashes.sh` dry run on a copied tree sets the approved hash; greps find the preview URL, filename, the p620 store add and `deploy-via-p620 razer`, and no stale firewall, insecure-permit or `quick-deploy razer` text | pre-merge |

## Steps

1. `overlays/citrix-workspace.nix`: `version` 26.11.0.53, the hash above, `prev.citrix-workspace`, a `citrix-workspace`
   attribute (keep `citrix_workspace = final.citrix-workspace` so nothing that still names it breaks), the
   tech-preview URL and the `~/.config/nixos/pkgs/citrix-workspace/` path in the message, and the OpenCV soname
   loop at the start of `postInstall`:

   ```nix
   for f in "$out"/opt/citrix-icaclient/lib/third_party/libopencv_*.so.5.0.0; do
     [ -e "$f" ] && ln -s "$(basename "$f")" "''${f%.5.0.0}.500"
   done
   ```

   → verify:
   - `nix build` of `pkgs.citrix-workspace` with this overlay and only `allowUnfree` gives
     `citrix-workspace-26.11.0.53`.
   - In that output, `ldd` on `opt/citrix-icaclient/wfica`, `opt/citrix-icaclient/.selfservice-wrapped` and
     `opt/citrix-icaclient/lib/libbgblur.so` each exits 0 with no `not found`. `bin/selfservice` and
     `opt/citrix-icaclient/selfservice` are wrappers, not payloads.
   - `nix eval` of the `requireFile` source (`pkgs.citrix-workspace.src`) shows a message with the preview URL,
     `linuxx64-26.11.0.53.tar.gz` and `nix-store --add-fixed sha256` (for O3).
   Deps: none
   Traps: nixpkgs' rename warning; an overlay on a deep package poisons the cache (it does not apply here, because
   only this leaf package changes).
   Skills: nix-language

2. `modules/services/citrix-workspace.nix`: `default = pkgs.citrix-workspace` (line 13). Delete the
   `nixpkgs.config` block's `allowBroken` and `permittedInsecurePackages` (lines 30-42, keeping `allowUnfree`). Delete
   the `networking.firewall` block (lines 107-117). Add `system.extraDependencies = [ cfg.package.src ];` with a
   one-line why.
   → verify on p620 and razer, red before the change and green after. Evaluate with Citrix forced on, because the
   toggle stays off until step 3: `nixosConfigurations.<host>.extendModules` with
   `services.citrix-workspace.enable = lib.mkForce true`.
   - `allowedTCPPorts` contains neither 1494 nor 2598, and `allowedUDPPorts` contains neither 1604 nor 16500.
   - `nixpkgs.config.allowBroken or false` is false.
   - `system.extraDependencies` contains the tarball path.
   - `grep -c permittedInsecurePackages modules/services/citrix-workspace.nix` → 0. Both hosts permit
     `libsoup-2.74.3` themselves (`hosts/p620/configuration.nix:620`, `hosts/razer/configuration.nix:430`), so the
     eval cannot show the module's own share.
   Deps: 1
   Traps: `nixpkgs.config` set in a module only takes effect where the host's pkgs are built from it; check the
   eval, not the file. Rule 2 (service hardening) does not apply, because this is not a service.
   Skills: nixos-security

3. `hosts/common/nixos/dev-workstation.nix:133-138`: `enable = true;`, and drop the two "Off" comment lines.
   → verify: `just test-host p620` and `just test-host razer` pass, and `nix path-info -r` of each system contains
   `citrix-workspace-26.11.0.53` and `linuxx64-26.11.0.53.tar.gz`.
   Deps: 2
   Traps: test-host is a heavy build; announce on the bus first. p510 is never built.
   Skills: none

4. Helpers:
   - `pkgs/citrix-workspace/fetch-citrix.sh`:
     - `VERSION="26.11.0.53"` and the tech-preview URL.
     - When the file is missing, print the `nix-store --add-fixed sha256 <path>` step for p620, and that razer gets
       the tarball with `just deploy-via-p620 razer`.
   - `update-hashes.sh`:
     - Take the version from the overlay's `version = "…"` line instead of the hard-coded 25.08 filename
       (`update-hashes.sh:14`).
     - Replace any `sha256 = "…";` in the overlay (`:44`), not only an all-zero one.
   - `pkgs/citrix-workspace/README.md`: the version and URL.
   → verify:
   - `bash -n` and shellcheck on both scripts.
   - Dry run in a temp tree: `<t>/pkgs/citrix-workspace/update-hashes.sh`, a `linuxx64-26.11.0.53.tar.gz` link to
     the p620 store path, and `<t>/overlays/citrix-workspace.nix` (a copy with a dummy hash). The script derives
     `ROOT_DIR` from its own location, so it edits only the copy, which ends with the approved hash; the
     worktree's overlay is unchanged.
   - `git check-ignore -v pkgs/citrix-workspace/linuxx64-26.11.0.53.tar.gz` → `pkgs/citrix-workspace/.gitignore`.
   Deps: 1
   Traps: never run the script in the worktree itself; it edits the overlay in place.
   Skills: none

5. `docs/applications/CITRIX-WORKSPACE-SETUP.md`: the preview version, URL and filename; the one-time
   `nix-store --add-fixed` on p620; razer receiving the tarball with `just deploy-via-p620 razer` (lines 4-52,
   84-85, 309 and 431-473). Remove the firewall-rule lines and troubleshooting (156, 259, 321-324) and the
   insecure-package guidance (about 378-390), which no longer apply.
   → verify:
   - `npx --no-install markdownlint-cli2 docs/applications/CITRIX-WORKSPACE-SETUP.md` → 0 issues.
   - `grep -c` finds `26.11.0.53`, `workspace-app-tp-for-linux`, `nix-store --add-fixed` and `deploy-via-p620 razer`.
   - `grep -cE '1494|2598|16500|permittedInsecurePackages|quick-deploy razer|25\.08\.10'` → 0.
   Deps: 3
   Traps: docs nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` stay as they are.
   Skills: none

## Post-merge

1. Announce on the bus, then `just p620` and `just deploy-via-p620 razer`. p510 is not touched.
2. On razer: `nix path-info /nix/store/k2n182jamx05lnglcdz2nhr7mdfklx3g-linuxx64-26.11.0.53.tar.gz` succeeds (O3).
3. On each host the owner launches `selfservice` (O1) and opens a session through their store or an `.ica` (O2).
4. The next morning: razer's nightly guarded upgrade log shows success (O3).

## Tests

- Step 1: the overlay build and `ldd`.
- Step 2: the red/green evals.
- Step 3: `just test-host p620`, `just test-host razer`, and the closure greps.
- Step 4: shellcheck, the `update-hashes.sh` dry run on a temp tree, `git check-ignore`.
- Step 5: markdownlint and the content greps.
- `python3 -I scripts/check_plan_evidence.py --base origin/main --head HEAD` passes.

## Rollback

Set `enable = false` in `dev-workstation.nix` and deploy; the overlay and module changes are harmless while it is
off. A full revert of the PR restores the 25.08 pin, which then needs its own tarball again.

## Deviations

- Step 3 (found by `just test-host p620`): with `allowBroken` gone, evaluation refused `gtk+-2.24.33`, which nixpkgs
  now marks broken ahead of its removal. The module put `gtk2` in `systemPackages` itself; the client links gtk3
  only (its closure has `gtk+3`, no `gtk+-2`). Step 2's module change also drops `gtk2` from that list, instead of
  adding a `problems.handlers` exception. The global `allowBroken` was hiding this.
- After codex-diff r1 (F3): the overlay drops the webkit2gtk-4.0 bundle extraction and its ten extra build
  inputs and `libwoff2dec` ignore, because 26.11 links nixpkgs' webkitgtk 4.1; `ldd` still finds nothing missing.
  F1 and F2: `fetch-citrix.sh` compares a download with the overlay's pin (`nix hash file`), and only
  `update-hashes.sh` rewrites it. F4: `ICAROOT` points at `opt/citrix-icaclient` (`modules/services/citrix-workspace.nix`).

## Evidence

- 1: `nix build <citrix-workspace, allowUnfree only>` → 2dpbxl3a…-citrix-workspace-26.11.0.53
- 1: `ldd opt/citrix-icaclient/{wfica,.selfservice-wrapped,lib/libbgblur.so}` → rc 0 each, 0 not found
- 2 red: `bash sec-eval.sh # before` → both hosts allowBroken true, tcp [1494,2598], udp [1604,16500]
- 2: `bash sec-eval.sh` → both hosts allowBroken false, tcp [], udp [], tarball true; module permits 0
- 3: `just test-host p620 && just test-host razer` → exit 0
- O1: `nix path-info -r <p620 and razer toplevel> | grep citrix-workspace-26.11.0.53` → 1 each; gtk+-2 → 0 each
- O3: `nix path-info -r <p620 and razer toplevel> | grep linuxx64-26.11.0.53.tar.gz` → 1 each
- 4: `shellcheck pkgs/citrix-workspace/*.sh` → clean; `git check-ignore -v <tarball>` → pkgs/citrix-workspace/.gitignore:2
- O4: `bash <tmp>/pkgs/citrix-workspace/update-hashes.sh` → copy gets the approved hash, only that line; worktree unchanged
- 5: `markdownlint-cli2 docs/applications/CITRIX-WORKSPACE-SETUP.md` → 0 issues
- O4: `grep -cE '1494|2598|16500|permittedInsecure|quick-deploy razer|25.08.10' <setup doc>` → 0; TP URL 2, deploy-via 3
- 3: `just test-host p620 && just test-host razer # after codex-diff r1 fixes` → exit 0; ICAROOT dir exists on both
- O3: `grep <restrict-message builder of the src>` → TP URL, tarball name, add-fixed sha256, deploy-via-p620

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] update-hashes exits on the 25.08 filename; its ROOT_DIR dry run is invalid => fixed (99c25b463)
- codex-plan r1 F2 [blocker] O3 lost the missing-tarball recovery criterion => fixed (99c25b463)
- codex-plan r1 F3 [blocker] security checks: one port, disabled eval, host libsoup permits => fixed (99c25b463)
- codex-plan r1 F4 doc and fetch helper keep stale firewall, permit and deploy instructions => fixed (99c25b463)
- codex-plan r1 F5 ldd must target payloads, not wrappers => fixed (99c25b463)
- codex-diff r1: 4 findings
- codex-diff r1 F1 update-hashes after fetch-citrix could replace the trusted pin with a bad download => fixed (86e7222e6)
- codex-diff r1 F2 fetch-citrix builds file://./… from a relative dirname; nix-prefetch-url rejects it => fixed (86e7222e6)
- codex-diff r1 F3 26.11 has no bundled webkit2gtk-4.0; the extraction and its libraries are dead code => fixed (86e7222e6)
- codex-diff r1 F4 ICAROOT points at opt/Citrix/ICAClient, which the package does not have => fixed (86e7222e6)
