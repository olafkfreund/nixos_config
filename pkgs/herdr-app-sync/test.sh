#!/usr/bin/env bash
set -euo pipefail

target=$1
root=$(mktemp -d)
trap 'rm -r "${root:?}"' EXIT
export HOME="$root/home" HERDR_APP_HOME="$root/home/.config/herdr-app"
source_dir="$root/source"
mkdir -p "$root/bin" "$source_dir/mods/demo" "$source_dir/layouts" "$HERDR_APP_HOME" "$root/outside"
printf 'keep\n' >"$root/outside/sentinel"
printf '#!%s\n' "$(command -v bash)" >"$root/bin/herdr-app"
cat >>"$root/bin/herdr-app" <<'EOF'
case $1 in
  check) [[ -f $2/main.js && ! -e $2/BAD ]] || exit 1; touch "$2/gpui-kit.d.ts" "$2/jsconfig.json" ;;
  status) [[ ! -e $HOME/app-down ]] || exit 1; printf '%s\n' "$*" >> "$HOME/calls" ;;
  do) printf '%s\n' "$*" >> "$HOME/calls" ;;
esac
EOF
chmod +x "$root/bin/herdr-app"
export PATH="$root/bin:$PATH"
printf '{"mods":["demo"],"layouts":["freund"],"first_layout":"freund"}\n' >"$source_dir/managed.json"
printf 'original\n' >"$source_dir/mods/demo/mod.js"
printf 'export default {}\n' >"$source_dir/mods/demo/main.js"
printf '{"id":"freund","type":"row"}\n' >"$source_dir/layouts/freund.json"
printf '{"theme":"omarchy"}\n' >"$source_dir/settings.json"
printf '{"global":{"ours":"go"}}\n' >"$source_dir/keys.json"
printf '{"programs":{"herdr-web-browser":{"name":"Browser"}}}\n' >"$source_dir/programs.json"
state="$HOME/.local/state/herdr-app-sync"

# Existing untracked content is backed up on first take-over.
mkdir -p "$HERDR_APP_HOME/mods/demo" "$HERDR_APP_HOME/layouts"
printf 'old\n' >"$HERDR_APP_HOME/mods/demo/mod.js"
printf '{"old":true}\n' >"$HERDR_APP_HOME/layouts/freund.json"
printf '{"global":{"user":"keep"}}\n' >"$HERDR_APP_HOME/keys.json"
printf '{"programs":{"mine":{"name":"Mine"}}}\n' >"$HERDR_APP_HOME/programs.json"
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/mods/demo/mod.js") == original ]]
[[ $(jq -r '.id' "$HERDR_APP_HOME/layouts/freund.json") == freund ]]
[[ $(jq -r '.global.user' "$HERDR_APP_HOME/keys.json") == keep ]]
[[ $(jq -r '.global.ours' "$HERDR_APP_HOME/keys.json") == go ]]
# programs.json (#3782): the owner's programs stay, the managed one is added.
[[ $(jq -r '.programs.mine.name' "$HERDR_APP_HOME/programs.json") == Mine ]]
[[ $(jq -r '.programs."herdr-web-browser".name' "$HERDR_APP_HOME/programs.json") == Browser ]]
[[ -f "$HERDR_APP_HOME/mods/demo/gpui-kit.d.ts" ]]
[[ $(find "$state/backups" -type f | wc -l) -eq 4 ]]
[[ $state != "$HERDR_APP_HOME"/* ]]
[[ $(grep -c '^do layout.switch --name freund$' "$HOME/calls") -eq 1 ]]
before=$(sha256sum "$state/manifest.json")
"$target" "$source_dir"
[[ $(sha256sum "$state/manifest.json") == "$before" ]]
[[ $(grep -c '^do layout.switch --name freund$' "$HOME/calls") -eq 1 ]]
[[ $(find "$state/backups" -type f | wc -l) -eq 4 ]]

# A changed source replaces an unchanged install and backs up the previous version.
printf 'upstream\n' >"$source_dir/mods/demo/mod.js"
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/mods/demo/mod.js") == upstream ]]
[[ $(find "$state/backups" -name demo -type d | wc -l) -eq 2 ]]

# A local edit is backed up even when the source has not changed.
printf 'local\n' >"$HERDR_APP_HOME/mods/demo/mod.js"
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/mods/demo/mod.js") == upstream ]]
[[ $(find "$state/backups" -name mod.js | wc -l) -eq 3 ]]

# An absent item is installed even with a manifest entry.
rm -rf "${HERDR_APP_HOME:?}/mods/demo"
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/mods/demo/mod.js") == upstream ]]

# A failed check keeps the current install and manifest.
touch "$source_dir/mods/demo/BAD"
before=$(sha256sum "$state/manifest.json")
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/mods/demo/mod.js") == upstream ]]
[[ $(sha256sum "$state/manifest.json") == "$before" ]]
rm -f "${source_dir:?}/mods/demo/BAD"

# A malformed layout leaves the installed layout and manifest intact.
printf '[]\n' >"$source_dir/layouts/freund.json"
before=$(sha256sum "$state/manifest.json")
"$target" "$source_dir"
[[ $(jq -r '.id' "$HERDR_APP_HOME/layouts/freund.json") == freund ]]
[[ $(sha256sum "$state/manifest.json") == "$before" ]]
cp "$HERDR_APP_HOME/layouts/freund.json" "$source_dir/layouts/freund.json"

# Invalid installed JSON stays untouched; valid JSON gets a backup before merge.
printf 'broken\n' >"$HERDR_APP_HOME/settings.json"
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/settings.json") == broken ]]
printf 'broken\n' >"$HERDR_APP_HOME/programs.json"
"$target" "$source_dir"
[[ $(cat "$HERDR_APP_HOME/programs.json") == broken ]]
printf '{"programs":{"mine":{"name":"Mine"}}}\n' >"$HERDR_APP_HOME/programs.json"
printf '{"local":true}\n' >"$HERDR_APP_HOME/settings.json"
"$target" "$source_dir"
[[ $(jq -r '.theme' "$HERDR_APP_HOME/settings.json") == omarchy ]]
[[ $(jq -r '.local' "$state"/backups/*/settings.json | tail -1) == true ]]

# Add themes and layouts to the existing source and state manifests.
managed=$(jq '.themes = ["palette"] | .layouts += ["themed", "with-mod", "independent"]' "$source_dir/managed.json")
printf '%s\n' "$managed" >"$source_dir/managed.json"
mkdir -p "$source_dir/themes"
printf '{"name":"managed"}\n' >"$source_dir/themes/palette.json"
printf '{"name":"local"}\n' >"$HERDR_APP_HOME/themes/palette.json"
printf '{"id":"themed","type":"row","theme":"palette"}\n' >"$source_dir/layouts/themed.json"
cat >"$source_dir/layouts/with-mod.json" <<'EOF'
{"id":"with-mod","type":"row","children":[{"type":"column","children":[{"type":"block","content":{"mod":"demo"}}]}]}
EOF
cat >"$source_dir/layouts/independent.json" <<'EOF'
{"id":"independent","type":"row","theme":"builtin","children":[{"type":"block","theme":"palette","content":{"mod":"builtin","props":{"type":"block","content":{"mod":"demo"}}}}]}
EOF
printf '{"global":{"ours":"go"},"layout:tui":{"ctrl-b":"mod.open:tui"}}\n' >"$source_dir/keys.json"
"$target" "$source_dir"
cmp "$source_dir/themes/palette.json" "$HERDR_APP_HOME/themes/palette.json"
[[ $(jq -r '.name' "$state"/backups/*/themes/palette.json) == local ]]
jq -e '.themes.palette and .layouts.themed and .layouts["with-mod"] and .layouts.independent' "$state/manifest.json" >/dev/null
jq -e '.global == {user:"keep",ours:"go"} and .["layout:tui"]["ctrl-b"] == "mod.open:tui"' "$HERDR_APP_HOME/keys.json" >/dev/null
before=$(sha256sum "$state/manifest.json")
backups=$(find "$state/backups" -type f | wc -l)
"$target" "$source_dir"
[[ $(sha256sum "$state/manifest.json") == "$before" ]]
[[ $(find "$state/backups" -type f | wc -l) -eq $backups ]]

# A failed theme and a failed mod each hold back only their dependent layout.
printf '[]\n' >"$source_dir/themes/palette.json"
printf 'rejected\n' >"$source_dir/mods/demo/mod.js"
touch "$source_dir/mods/demo/BAD"
for name in themed with-mod independent; do
  layout=$(jq '.id += "-updated"' "$source_dir/layouts/$name.json")
  printf '%s\n' "$layout" >"$source_dir/layouts/$name.json"
done
before=$(jq -c 'del(.layouts.independent)' "$state/manifest.json")
"$target" "$source_dir"
[[ $(jq -r '.name' "$HERDR_APP_HOME/themes/palette.json") == managed ]]
[[ $(cat "$HERDR_APP_HOME/mods/demo/mod.js") == upstream ]]
[[ $(jq -r '.id' "$HERDR_APP_HOME/layouts/themed.json") == themed ]]
[[ $(jq -r '.id' "$HERDR_APP_HOME/layouts/with-mod.json") == with-mod ]]
cmp "$source_dir/layouts/independent.json" "$HERDR_APP_HOME/layouts/independent.json"
independent_hash=$(sha256sum "$source_dir/layouts/independent.json")
[[ $(jq -r '.layouts.independent' "$state/manifest.json") == "${independent_hash%% *}" ]]
[[ $(jq -c 'del(.layouts.independent)' "$state/manifest.json") == "$before" ]]

printf '{"name":"updated"}\n' >"$source_dir/themes/palette.json"
printf 'retried\n' >"$source_dir/mods/demo/mod.js"
rm -f "$source_dir/mods/demo/BAD"
"$target" "$source_dir"
cmp "$source_dir/themes/palette.json" "$HERDR_APP_HOME/themes/palette.json"
cmp "$source_dir/mods/demo/mod.js" "$HERDR_APP_HOME/mods/demo/mod.js"
for name in themed with-mod; do
  cmp "$source_dir/layouts/$name.json" "$HERDR_APP_HOME/layouts/$name.json"
done
jq -e --argjson before "$before" '
  .mods.demo != $before.mods.demo and .themes.palette != $before.themes.palette
  and .layouts.themed != $before.layouts.themed and .layouts["with-mod"] != $before.layouts["with-mod"]
' "$state/manifest.json" >/dev/null

# A failed theme replacement leaves the occupied path and no staged file.
mkdir "$HERDR_APP_HOME/themes/occupied.json"
printf '{}\n' >"$source_dir/themes/occupied.json"
jq '.themes += ["occupied"]' <<<"$managed" >"$source_dir/managed.json"
"$target" "$source_dir"
[[ -d "$HERDR_APP_HOME/themes/occupied.json" ]]
[[ -z $(find "$HERDR_APP_HOME/themes" -name '.sync-occupied.*' -print -quit) ]]
jq -e '.themes | has("occupied") | not' "$state/manifest.json" >/dev/null

# An executable addons script runs with the app home when the app answers, and not when it is down.
# shellcheck disable=SC2016 # expanded when the addons script runs
printf '#!%s\nprintf "%%s\\n" "$HERDR_APP_HOME" >>"$HOME/addons-ran"\nexit 3\n' "$(command -v bash)" >"$source_dir/addons"
chmod +x "$source_dir/addons"
"$target" "$source_dir"
[[ $(cat "$HOME/addons-ran") == "$HERDR_APP_HOME" ]]
touch "$HOME/app-down"
"$target" "$source_dir"
[[ $(wc -l <"$HOME/addons-ran") -eq 1 ]]
rm "$HOME/app-down" "$source_dir/addons"

# AGENTS.local.md: a real 0644 copy; local edits, a symlink or another mode are backed up and replaced.
printf 'notes\n' >"$source_dir/AGENTS.local.md"
"$target" "$source_dir"
dest=$HERDR_APP_HOME/AGENTS.local.md
check_copy() { [[ -f $dest && ! -L $dest && $(stat -c %a "$dest") == 644 ]] && cmp -s "$source_dir/AGENTS.local.md" "$dest"; }
check_copy
backups() { find "$state/backups" -name AGENTS.local.md | wc -l; }
printf 'local edit\n' >"$dest"
"$target" "$source_dir"
check_copy
[[ $(backups) -eq 1 && $(cat "$(find "$state/backups" -name AGENTS.local.md)") == 'local edit' ]]
ln -sf "$source_dir/AGENTS.local.md" "$dest"
"$target" "$source_dir"
check_copy
chmod 600 "$dest"
"$target" "$source_dir"
check_copy
mkdir "$root/linked-dir"
rm "$dest"
ln -s "$root/linked-dir" "$dest"
"$target" "$source_dir"
check_copy
[[ -z $(ls -A "$root/linked-dir") ]]
n=$(backups)
"$target" "$source_dir"
[[ $(backups) -eq $n ]]
rm "$source_dir/AGENTS.local.md"

[[ -f "$root/outside/sentinel" ]]
[[ ! -e "$root/outside/manifest.json" ]]
HERDR_APP_HOME="$root/absent-home" "$target" "$source_dir"
[[ ! -e "$root/absent-home" ]]
