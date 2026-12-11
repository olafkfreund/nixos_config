#!/usr/bin/env bash
# Popup markdown browser (#3616): fzf over *.md in the repository, preview with glow, Enter opens glow -p.
export PATH=@path@:$PATH
set -euo pipefail
dir=${1:-$PWD}
dir=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || echo "$dir")
cd "$dir"
file=$(find . -name '*.md' -not -path '*/.git/*' | sed 's|^\./||' | sort | fzf --preview 'glow -s dark {}' --header 'Enter: open in glow') || exit 0
[ -n "$file" ] || exit 0
exec glow -p "$dir/$file"
