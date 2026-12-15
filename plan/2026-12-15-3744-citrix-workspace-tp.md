---
status: draft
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
  - .gitignore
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
  - `.gitignore` ignores `pkgs/citrix-workspace/*.tar.gz`.
- **Docs:** the setup doc describes the preview, the one-time `nix-store --add-fixed` on p620, and why razer
  needs nothing.

The tarball is already in p620's store: `/nix/store/k2n182jamx05lnglcdz2nhr7mdfklx3g-linuxx64-26.11.0.53.tar.gz`.
It is never committed: Citrix does not allow redistribution.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Citrix Workspace 26.11.0.53 is installed on p620 and razer and `selfservice` opens | test-host for both hosts and the closure contains `citrix-workspace-26.11.0.53`; after the deploy `selfservice` opens on each | post-merge |
| O2 an `.ica` file or store launch opens a session through `wfica` on both hosts | after the deploy, the owner opens a session on each host | post-merge |
| O3 a rebuild of p620 or razer, including razer's nightly upgrade, does not fail for a missing tarball | both built closures contain the tarball; after the deploy `nix path-info` of the tarball succeeds on razer, and the next nightly upgrade on razer succeeds | post-merge |
| O4 the setup doc and fetch helper describe the preview and how to add it to a store | markdownlint on the doc; shellcheck on both helpers; an `update-hashes.sh` dry run on a copy replaces the hash | pre-merge |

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

   → verify: `nix build` of `pkgs.citrix-workspace` with this overlay and only `allowUnfree` gives
   `citrix-workspace-26.11.0.53`; `ldd` on `wfica`, `selfservice` and `lib/libbgblur.so` shows no `not found`.
   Deps: none
   Traps: nixpkgs' rename warning; an overlay on a deep package poisons the cache (it does not apply here, because
   only this leaf package changes).
   Skills: nix-language

2. `modules/services/citrix-workspace.nix`: `default = pkgs.citrix-workspace` (line 13). Delete the
   `nixpkgs.config` block's `allowBroken` and `permittedInsecurePackages` (lines 30-42, keeping `allowUnfree`). Delete
   the `networking.firewall` block (lines 107-117). Add `system.extraDependencies = [ cfg.package.src ];` with a
   one-line why.
   → verify, red before the change with the module enabled in an eval and green after:
   - `nix eval .#nixosConfigurations.p620.config.networking.firewall.allowedTCPPorts` no longer contains 1494.
   - `config.nixpkgs.config.allowBroken` is not true.
   - `config.system.extraDependencies` contains the tarball path.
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
   - `pkgs/citrix-workspace/fetch-citrix.sh`: `VERSION="26.11.0.53"` and the tech-preview URL.
   - `update-hashes.sh:44`: replace any `sha256 = "…";` in the overlay.
   - `pkgs/citrix-workspace/README.md`: the version and URL.
   - `.gitignore`: `pkgs/citrix-workspace/*.tar.gz`.
   → verify:
   - `bash -n` and shellcheck on both scripts.
   - `update-hashes.sh` run on a copy of the overlay with a dummy hash replaces it (check the diff).
   - `git check-ignore pkgs/citrix-workspace/linuxx64-26.11.0.53.tar.gz` prints the path.
   Deps: 1
   Traps: the script edits the overlay in place, so the dry run must use a copy (`ROOT_DIR` pointed at a temp
   folder).
   Skills: none

5. `docs/applications/CITRIX-WORKSPACE-SETUP.md`: replace the 25.08 version, download page and the per-host
   `nix-store --add-fixed` steps (lines 4-52, 431-460) with the preview, the one-time add on p620, and a note that
   razer gets the tarball with the deploy.
   → verify: `npx --no-install markdownlint-cli2 docs/applications/CITRIX-WORKSPACE-SETUP.md` → 0 issues.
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
- Step 4: shellcheck, the `update-hashes.sh` dry run, `git check-ignore`.
- Step 5: markdownlint.
- `python3 -I scripts/check_plan_evidence.py --base origin/main --head HEAD` passes.

## Rollback

Set `enable = false` in `dev-workstation.nix` and deploy; the overlay and module changes are harmless while it is
off. A full revert of the PR restores the 25.08 pin, which then needs its own tarball again.

## Deviations

None yet.

## Evidence

## Review triage
