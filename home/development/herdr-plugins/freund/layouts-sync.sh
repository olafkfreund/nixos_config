#!/usr/bin/env bash
# herdr-plus layouts (#3634): a no-op where herdr-plus-sync is not installed (p510, visibility off).
export PATH=@path@:$PATH:/etc/profiles/per-user/${USER:-$(id -un)}/bin:$HOME/.nix-profile/bin
command -v herdr-plus-sync >/dev/null || exit 0
exec herdr-plus-sync
