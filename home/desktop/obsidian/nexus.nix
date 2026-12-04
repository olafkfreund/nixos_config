# Feeds for the Nexus vault (#3425): GitHub docs, the NixOS update report, the
# morning repo report and the dashboard. Everything they write is generated and
# read-only.
{ config
, lib
, pkgs
, osConfig ? null
, ...
}:
let
  cfg = config.features.desktop;
  vault = "${config.home.homeDirectory}/Documents/Nexus";
  wakapiPort = if osConfig != null then osConfig.features.wakapi.port or 3456 else 3456;

  # VAULT, NEXUS_GH and NEXUS_GOG are overridden only by the tests.
  preamble = ''
    VAULT="''${VAULT:-${vault}}"
    [ -d "$VAULT" ] || { echo "no vault at $VAULT"; exit 0; }

    # put <target>: stdin becomes the target, 0444, renamed into place.
    put() {
      local dir tmp
      dir=$(dirname "$1")
      mkdir -p "$dir"
      tmp=$(mktemp "$dir/.tmp.XXXXXX")
      cat > "$tmp" || { rm -f "$tmp"; return 1; }
      chmod 0444 "$tmp"
      mv -f "$tmp" "$1"
    }
  '';

  # A Python script whose selftest runs in the build.
  checked = src: pkgs.stdenvNoCC.mkDerivation {
    name = baseNameOf src;
    inherit src;
    dontUnpack = true;
    nativeCheckInputs = [ pkgs.python3 ];
    doCheck = true;
    checkPhase = "python3 -I $src selftest";
    installPhase = "install -m444 $src $out";
  };

  frontmatter = checked ./nexus-frontmatter.py;

  githubDocs = pkgs.writeShellApplication {
    name = "obsidian-github-docs";
    runtimeInputs = with pkgs; [ gh git rsync jq python3 coreutils findutils ];
    text = preamble + ''
      gh="''${NEXUS_GH:-gh}"
      root="$VAULT/70 GitHub"
      root_real="$(realpath "$VAULT")/70 GitHub"
      if [ -L "$root" ] || [ "$(realpath -m "$root")" != "$root_real" ]; then
        echo "refused: $root is a symlink or leaves the vault"
        exit 1
      fi
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/obsidian-github-docs"
      work=$(mktemp -d "''${XDG_RUNTIME_DIR:-/tmp}/obsidian-github-docs.XXXXXX")
      trap 'rm -rf "$work"' EXIT
      mkdir -p "$root" "$cache"

      # Private repositories authenticate through the gh login; never prompt.
      export GIT_TERMINAL_PROMPT=0
      g() { git -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"; }

      fetch() { # fetch <dir> <url> <branch>
        if [ -d "$1/.git" ]; then
          g -C "$1" remote set-url origin "$2" \
            && g -C "$1" fetch --quiet --depth 1 origin "$3" \
            && g -C "$1" reset --quiet --hard FETCH_HEAD
        else
          rm -rf "$1"
          g clone --quiet --depth 1 --filter=blob:limit=5m --branch "$3" "$2" "$1"
        fi
      }

      mirror() { # mirror <name> <url> <branch>
        local dir="$cache/$1" stage="$work/stage/$1" dest="$root/$1"
        fetch "$dir" "$2" "$3" || { echo "failed: $1: fetch"; return 1; }
        mkdir -p "$stage"
        python3 -I ${frontmatter} stage "$dir" "$stage" "$1" "$2" || { echo "failed: $1: stage"; return 1; }
        if [ -L "$dest" ] || [ "$(realpath -m "$dest")" != "$root_real/$1" ]; then
          echo "refused: $dest is a symlink or leaves $root"
          return 1
        fi
        # A repository without documents gets no folder.
        [ -e "$dest" ] || [ -n "$(find "$stage" -type f -print -quit)" ] || return 0
        if ! { mkdir -p "$dest" && rsync -rt --delete --chmod=F444,D755 "$stage/" "$dest/"; }; then
          echo "failed: $1: publish"
          return 1
        fi
        rmdir "$dest" 2>/dev/null || true
      }

      owner=$("$gh" api user --jq .login)
      "$gh" repo list "$owner" --no-archived --limit 500 \
        --json name,url,description,defaultBranchRef > "$work/repos.json"

      total=0
      failed=0
      : > "$work/moc"
      while IFS=$'\t' read -r name url branch; do
        case "$name" in
          "" | . | .. | *[!A-Za-z0-9._-]*) echo "skipped: odd repository name"; continue ;;
        esac
        total=$((total + 1))
        case "$branch" in
          -*) echo "skipped: $name has no default branch" ;;
          *) mirror "$name" "$url" "$branch" || failed=$((failed + 1)) ;;
        esac
        desc=$(jq -r --arg n "$name" '.[] | select(.name == $n) | .description // "" | gsub("\\s+"; " ")' "$work/repos.json")
        if [ ! -L "$root/$name" ] && [ -f "$root/$name/README.md" ]; then
          line="- [[70 GitHub/$name/README|$name]]"
        else
          line="- $name"
        fi
        echo "$line''${desc:+ — $desc}" >> "$work/moc"
      done < <(jq -r '.[] | [.name, .url, (.defaultBranchRef.name // "-")] | @tsv' "$work/repos.json" | sort)

      { printf '# GitHub\n\nGenerated from the documents of each repository. Do not edit.\n\n'; cat "$work/moc"; } \
        | put "$root/GitHub MOC.md"

      echo "$total repositories, $failed failed"
      if [ "$total" -gt 0 ] && [ "$failed" -eq "$total" ]; then exit 1; fi
    '';
  };

  nixosUpdates = pkgs.writeShellApplication {
    name = "obsidian-report-nixos-updates";
    runtimeInputs = with pkgs; [ jq pandoc coreutils ];
    text = preamble + ''
      # The wrapped gog from the profile: the bare package cannot open the keyring without a TTY.
      gog="''${NEXUS_GOG:-${config.home.profileDirectory}/bin/gog}"
      g() { "$gog" --account ${lib.escapeShellArg config.programs.gogDashboard.account} --readonly --no-input -j --results-only "$@"; }

      today=$(date -u +%F)
      work=$(mktemp -d "''${XDG_RUNTIME_DIR:-/tmp}/obsidian-report-nixos-updates.XXXXXX")
      trap 'rm -rf "$work"' EXIT

      # gog 0.48 prints {drafts: [...]} and {draft: {...}}; --results-only may unwrap them.
      g gmail drafts list --all \
        | jq -r '(if type == "array" then . else .drafts // [] end) | .[].id' > "$work/ids"

      best=0
      while read -r id; do
        g gmail drafts get "$id" > "$work/draft.json"
        stamp=$(jq -r --arg today "$today" '
          (.draft // .).message as $m
          | ($m.internalDate // 0 | tonumber) as $ms
          | ([$m.payload.headers[]? | select(.name | ascii_downcase == "subject") | .value][0] // "") as $subject
          | if ($subject | startswith("NixOS updates ready"))
               and (($ms / 1000 | floor | strftime("%Y-%m-%d")) == $today)
            then $ms else empty end' "$work/draft.json")
        if [ -n "$stamp" ] && [ "$stamp" -gt "$best" ]; then
          best=$stamp
          cp "$work/draft.json" "$work/best.json"
        fi
      done < "$work/ids"

      [ -f "$work/best.json" ] || { echo "no draft today"; exit 0; }

      data=$(jq -r '[(.draft // .).message.payload | .. | objects
                     | select(.mimeType? == "text/html") | .body.data // empty][0] // empty' "$work/best.json")
      [ -n "$data" ] || { echo "today's draft has no HTML part"; exit 1; }
      data=$(printf '%s' "$data" | tr '_-' '/+')
      while [ $((''${#data} % 4)) -ne 0 ]; do data="$data="; done
      printf '%s' "$data" | base64 -d > "$work/body.html"
      pandoc -f html -t gfm "$work/body.html" > "$work/body.md"

      { printf -- '---\ntype: report\nsource: nixos-update-check\nreport_date: %s\n---\n\n' "$today"; cat "$work/body.md"; } \
        | put "$VAULT/60 Reports/NixOS-Updates/''${today%%-*}/$today.md"
      echo "wrote the report for $today"
    '';
  };

  morning = pkgs.writeShellApplication {
    name = "obsidian-report-morning";
    runtimeInputs = with pkgs; [ gawk coreutils ];
    text = preamble + ''
      src="''${XDG_CACHE_HOME:-$HOME/.cache}/oma-morning-repo"
      if [ ! -r "$src/rows.tsv" ] || [ ! -r "$src/summary.txt" ]; then
        echo "no morning report in $src"
        exit 0
      fi
      today=$(date +%F)
      stage=$(mktemp)
      trap 'rm -f "$stage"' EXIT

      # rows.tsv: repo, kind, ref, title, state, when, author.
      {
        printf -- '---\ntype: report\nsource: morning-repo\nreport_date: %s\n---\n\n' "$today"
        cat "$src/summary.txt"
        awk -F '\t' '
          {
            for (i = 1; i <= NF; i++) gsub(/\|/, "\\|", $i)
            if (!($1 in rows)) order[++n] = $1
            rows[$1] = rows[$1] "| " $2 " | " $3 " | " $4 " | " $5 " | " $6 " | " $7 " |\n"
          }
          END {
            for (r = 1; r <= n; r++) {
              printf "\n### %s\n\n| Kind | Ref | Title | State | When | Author |\n", order[r]
              printf "| --- | --- | --- | --- | --- | --- |\n%s", rows[order[r]]
            }
          }' "$src/rows.tsv"
      } > "$stage"
      put "$VAULT/60 Reports/Morning-Repo/''${today%%-*}/$today.md" < "$stage"
      echo "wrote the morning report for $today"
    '';
  };

  dashboard = pkgs.writeShellApplication {
    name = "obsidian-dashboard";
    runtimeInputs = with pkgs; [ gh python3 ];
    # The script checks the vault and writes with the put rule itself; it
    # honours NEXUS_GH, HOME and NEXUS_WAKAPI_PORT.
    text = ''
      export VAULT="''${VAULT:-${vault}}"
      export NEXUS_WAKAPI_PORT="''${NEXUS_WAKAPI_PORT:-${toString wakapiPort}}"
      exec python3 -I ${checked ./nexus-dashboard.py}
    '';
  };

  # User units: they need the owner's gh/gog logins and $HOME, so DynamicUser and
  # ProtectHome=true cannot apply (AGENTS.md exception, docs/applications/obsidian-nexus.md).
  hardening = {
    NoNewPrivileges = true;
    PrivateTmp = true;
    ProtectSystem = "strict";
    ProtectHome = "read-only";
    ReadWritePaths = [
      "-${vault}"
      "-%h/.cache"
      "-%t" # $XDG_RUNTIME_DIR: the feeds mktemp their work folder there
      "-%h/.config/gh"
      "-%h/.config/gogcli"
      "-%h/.config/gogmail"
      "-%h/.local/share/gogcli"
      "-%h/.local/state/gh"
    ];
  };
in
{
  config = lib.mkIf (cfg.enable && cfg.obsidian) {
    systemd.user.services.obsidian-github-docs = {
      Unit.Description = "Mirror GitHub repository documents into the Nexus vault";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe githubDocs;
      } // hardening;
    };
    systemd.user.timers.obsidian-github-docs = {
      Unit.Description = "Daily GitHub documents mirror for the Nexus vault";
      Timer = {
        OnCalendar = "*-*-* 06:30";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };

    systemd.user.services.obsidian-report-nixos-updates = {
      Unit = {
        Description = "Write today's NixOS update report into the Nexus vault";
        After = [ "gog-token-import.service" ];
        Wants = [ "gog-token-import.service" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe nixosUpdates;
      } // hardening;
    };
    systemd.user.timers.obsidian-report-nixos-updates = {
      Unit.Description = "Daily NixOS update report for the Nexus vault";
      Timer = {
        OnCalendar = "*-*-* 07:45 UTC";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };

    systemd.user.services.obsidian-report-morning = {
      Unit.Description = "Write the morning repo report into the Nexus vault";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe morning;
      } // hardening;
    };
    systemd.user.paths.obsidian-report-morning = {
      Unit.Description = "Watch for a new morning repo report";
      Path.PathChanged = "%h/.cache/oma-morning-repo/summary.txt";
      Install.WantedBy = [ "paths.target" ];
    };

    systemd.user.services.obsidian-dashboard = {
      Unit.Description = "Write the dashboard notes into the Nexus vault";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe dashboard;
        # Parses ~6 GB of session logs (~1 min CPU): keep it out of the way.
        Nice = 19;
        IOSchedulingClass = "idle";
      } // hardening;
    };
    systemd.user.timers.obsidian-dashboard = {
      Unit.Description = "Hourly dashboard notes for the Nexus vault";
      Timer = {
        OnCalendar = "hourly";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
