#!/usr/bin/env bash

# GNU find returns nonzero if traversal or any parser batch fails.
find . \( -name .git -o -regex './result[^/]*' \) -prune -o \
  -type f -name '*.nix' -exec bash -c '
    status=0
    for file; do
      nix-instantiate --store dummy:// --parse "$file" >/dev/null || status=1
    done
    exit "$status"
  ' bash {} +
