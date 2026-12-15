# Citrix Workspace tarball

`overlays/citrix-workspace.nix` builds Citrix Workspace app for Linux from a tarball that Citrix only hands out
behind its EULA, so Nix cannot download it (`requireFile`). It is never committed: `.gitignore` here ignores
`*.tar.gz`.

Current version: **26.11.0.53** (technical preview), `linuxx64-26.11.0.53.tar.gz`.

## Add the tarball (p620 only)

1. Download "Citrix Workspace app for Linux (x86_64)" from
   <https://www.citrix.com/downloads/workspace-app/betas-and-tech-previews/workspace-app-tp-for-linux.html>
   and accept the EULA. Check its SHA-256 against the one on the page.
2. Move it here: `mv ~/Downloads/linuxx64-26.11.0.53.tar.gz ~/.config/nixos/pkgs/citrix-workspace/`
3. Add it to p620's store: `nix-store --add-fixed sha256 ~/.config/nixos/pkgs/citrix-workspace/linuxx64-26.11.0.53.tar.gz`

razer needs nothing: the module puts the tarball in the system closure, so `just deploy-via-p620 razer` copies it,
and razer's nightly upgrade then finds it in its own store.

`./fetch-citrix.sh` prints these steps and checks the hash of a downloaded file.

## Move to another build

1. Change `version = "…"` in `overlays/citrix-workspace.nix` and `VERSION` in `fetch-citrix.sh`.
2. Download the new tarball here, then run `./update-hashes.sh`: it reads the version from the overlay and writes the
   new `sha256` into it.
3. Add the tarball to p620's store (above), then build: `just test-host p620` and `just test-host razer`.

Details: `docs/applications/CITRIX-WORKSPACE-SETUP.md`.
