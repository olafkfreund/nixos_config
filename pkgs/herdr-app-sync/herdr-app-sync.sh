#!/usr/bin/env bash

log() {
  systemd-cat -t herdr-app-sync <<<"$*" 2>/dev/null || printf '%s\n' "$*" >&2
}

hash_item() {
  if [[ -d $1 ]]; then
    (cd "$1" && find -L . -type f ! -name gpui-kit.d.ts ! -name jsconfig.json -print0 | sort -z | xargs -0 -r sha256sum | sha256sum | cut -d' ' -f1)
  else
    sha256sum "$1" | cut -d' ' -f1
  fi
}

save_manifest() {
  local temp
  temp=$(mktemp "$state/.manifest.XXXXXX") || return 1
  if jq --arg kind "$1" --arg name "$2" --arg hash "$3" '.[$kind][$name] = $hash' "$manifest" >"$temp"; then
    mv -f "$temp" "$manifest"
  else
    rm -f "${temp:?}"
    return 1
  fi
}

install_item() {
  local kind=$1 name=$2 src=$3 dest=$4 old source_hash disk_hash temp backup_name out
  local -a backup_command=(mv)
  [[ $name =~ ^[a-zA-Z0-9_-]+$ ]] || {
    log "invalid $kind name: $name"
    return 1
  }
  [[ -e $src ]] || {
    log "missing source: $src"
    return 1
  }
  old=$(jq -r --arg kind "$kind" --arg name "$name" '.[$kind][$name] // empty' "$manifest") || return 1
  source_hash=$(hash_item "$src") || return 1
  if [[ -e $dest ]]; then
    disk_hash=$(hash_item "$dest") || return 1
    [[ -n $old && $disk_hash == "$old" && $source_hash == "$old" ]] && return 0
  fi

  if [[ $kind == mods ]]; then
    temp="$app/mods/.sync-$name.$$"
    mkdir -p "$temp" || return 1
    rsync -rL --chmod=u+w "$src/" "$temp/" || {
      rm -rf "${temp:?}"
      return 1
    }
    if ! out=$(herdr-app check "$temp" 2>&1); then
      log "check failed: $src: $out"
      rm -rf "${temp:?}"
      return 1
    fi
  else
    if [[ $kind == themes ]]; then
      temp=$(mktemp "$app/themes/.sync-$name.XXXXXX.json") || return 1
    else
      temp="$app/layouts/.sync-$name.$$.json"
    fi
    if ! cp "$src" "$temp" || ! chmod u+w "$temp"; then
      rm -f "${temp:?}"
      return 1
    fi
    if [[ $kind == themes ]]; then
      if ! jq -es 'length == 1 and (.[0] | type == "object")' "$temp" >/dev/null; then
        log "invalid theme: $src"
        rm -f "${temp:?}"
        return 1
      fi
    elif ! jq -e 'type == "object" and (.id | type == "string") and (.type | type == "string")' "$temp" >/dev/null; then
      log "invalid layout: $src"
      rm -f "${temp:?}"
      return 1
    elif ! jq -e --argjson failed "$failed" '
      (any(.theme | strings; . as $name | $failed.themes | index($name) != null)
       or any(recurse(.children[]? | objects) | select(.type == "block") | .content | objects | .mod | strings;
              . as $name | $failed.mods | index($name) != null)) | not
    ' "$temp" >/dev/null; then
      log "layout prerequisite failed: $src"
      rm -f "${temp:?}"
      return 1
    fi
  fi

  if [[ -e $dest ]]; then
    backup_name=$name
    [[ $kind != mods ]] && backup_name+=.json
    [[ $kind == themes ]] && backup_command=(cp -a)
    if ! mkdir -p "$backup/$kind" || ! "${backup_command[@]}" "$dest" "$backup/$kind/$backup_name"; then
      rm -rf "${temp:?}"
      return 1
    fi
    log "backup: $backup/$kind/$backup_name"
  fi
  if mv -T "$temp" "$dest"; then
    save_manifest "$kind" "$name" "$source_hash"
  else
    log "install failed: $dest"
    rm -rf "${temp:?}"
    return 1
  fi
}

merge_json() {
  local name=$1 src="$source_dir/$1" dest="$app/$1" merged
  [[ -f $src ]] || return 0
  if ! jq -e 'type == "object"' "$src" >/dev/null; then
    log "invalid JSON: $src"
    return 1
  fi
  if [[ -e $dest ]] && ! jq -e 'type == "object"' "$dest" >/dev/null; then
    log "invalid JSON: $dest"
    return 1
  fi
  merged=$(mktemp "$app/.sync-$name.XXXXXX") || return 1
  if [[ -e $dest ]]; then
    jq -s '.[0] * .[1]' "$dest" "$src" >"$merged" || {
      rm -f "${merged:?}"
      return 1
    }
    if cmp -s <(jq -S . "$dest") <(jq -S . "$merged"); then
      rm -f "${merged:?}"
      return 0
    fi
    mkdir -p "$backup" || return 1
    cp "$dest" "$backup/$name" || return 1
    log "backup: $backup/$name"
  else
    cp "$src" "$merged" || return 1
  fi
  mv "$merged" "$dest"
}

# A plain file the app never writes (AGENTS.local.md): a real 0644 copy of the source.
copy_file() {
  local name=$1 src="$source_dir/$1" dest="$app/$1" temp
  [[ -f $src ]] || return 0
  if [[ -f $dest && ! -L $dest && $(stat -c %a "$dest") == 644 ]] && cmp -s "$src" "$dest"; then
    return 0
  fi
  if [[ -e $dest || -L $dest ]]; then
    mkdir -p "$backup" || return 1
    cp -P "$dest" "$backup/$name" || return 1
    log "backup: $backup/$name"
  fi
  temp=$(mktemp "$app/.sync-$name.XXXXXX") || return 1
  if ! install -m 0644 "$src" "$temp" || ! mv -fT "$temp" "$dest"; then
    rm -f "${temp:?}"
    return 1
  fi
}

main() {
  local source_dir=${1:-"$HOME/.config/herdr-app-sync/source"}
  local app=${HERDR_APP_HOME:-"$HOME/.config/herdr-app"}
  local state="$HOME/.local/state/herdr-app-sync"
  local manifest="$state/manifest.json" backup kind name suffix waiter=
  local failed='{"mods":[],"themes":[]}'
  [[ -d $app ]] || return 0
  [[ -f $source_dir/managed.json ]] || {
    log "missing managed.json: $source_dir"
    return 0
  }
  if ! jq -e '.mods | type == "array"' "$source_dir/managed.json" >/dev/null \
    || ! jq -e '.layouts | type == "array"' "$source_dir/managed.json" >/dev/null \
    || ! jq -e '(has("themes") | not) or (.themes | type == "array")' "$source_dir/managed.json" >/dev/null; then
    log "invalid managed.json: $source_dir/managed.json"
    return 0
  fi
  mkdir -p "$app/mods" "$app/layouts" "$app/themes" "$state" || return 1
  # Activation, a window launch and the post-launch waiter can overlap.
  exec 8>"$state/.lock" || return 1
  if ! flock -w 60 8; then
    log "another sync is still running"
    return 0
  fi
  [[ -f $manifest ]] || printf '{"mods":{},"layouts":{},"layout_switched":false}\n' >"$manifest"
  jq -e 'type == "object"' "$manifest" >/dev/null || {
    log "invalid manifest: $manifest"
    return 0
  }
  backup="$state/backups/$(date -u +%Y%m%dT%H%M%S.%N)-$$"

  for kind in mods themes; do
    suffix=
    [[ $kind == themes ]] && suffix=.json
    while IFS= read -r name; do
      if ! install_item "$kind" "$name" "$source_dir/$kind/$name$suffix" "$app/$kind/$name$suffix"; then
        log "sync failed: ${kind%s} $name"
        failed=$(jq --arg kind "$kind" --arg name "$name" '.[$kind] += [$name]' <<<"$failed") || return 1
      fi
    done < <(jq -r --arg kind "$kind" '.[$kind][]?' "$source_dir/managed.json")
  done
  while IFS= read -r name; do
    install_item layouts "$name" "$source_dir/layouts/$name.json" "$app/layouts/$name.json" || log "sync failed: layout $name"
  done < <(jq -r '.layouts[]' "$source_dir/managed.json")
  merge_json settings.json || log "sync failed: settings.json"
  merge_json keys.json || log "sync failed: keys.json"
  merge_json programs.json || log "sync failed: programs.json"
  copy_file AGENTS.local.md || log "sync failed: AGENTS.local.md"

  name=$(jq -r '.first_layout // empty' "$source_dir/managed.json")
  if [[ -n $name && $(jq -r '.layout_switched // false' "$manifest") == false && -f $app/layouts/$name.json ]] \
    && jq -e --arg name "$name" '.layouts[$name] != null' "$manifest" >/dev/null; then
    if herdr-app status >/dev/null 2>&1; then
      if herdr-app "do" layout.switch --name "$name"; then
        local temp
        temp=$(mktemp "$state/.manifest.XXXXXX") || return 1
        jq '.layout_switched = true' "$manifest" >"$temp" && mv "$temp" "$manifest"
      fi
    elif [[ -n ${HERDR_APP_SYNC_RUNNING:-} ]]; then
      waiter=1
    fi
  fi
  # Add-on installers (herdr-nvim, herdr-gitview) refuse unless the app answers.
  if [[ -x $source_dir/addons ]]; then
    if herdr-app status >/dev/null 2>&1; then
      HERDR_APP_HOME="$app" timeout 120 "$source_dir/addons" || log "addons failed"
    elif [[ -n ${HERDR_APP_SYNC_RUNNING:-} ]]; then
      waiter=1
    fi
  fi
  if [[ -n $waiter ]]; then
    # Window launch: the app is not up yet, so sync again once it answers.
    # shellcheck disable=SC2016 # expanded by the inner sh
    setsid -f sh -c 'for _ in $(seq 60); do herdr-app status >/dev/null 2>&1 && exec "$0" "$1"; sleep 1; done' \
      "$0" "$source_dir" >/dev/null 2>&1 || :
  fi
}

main "$@" || log "sync failed"
exit 0
