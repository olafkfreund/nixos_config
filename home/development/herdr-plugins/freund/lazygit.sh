#!/usr/bin/env bash
# Popup lazygit (#3616): opens lazygit in the focused pane's folder.
export PATH=@path@:$PATH
set -euo pipefail
dir=${1:-$PWD}
exec lazygit -p "$dir"
