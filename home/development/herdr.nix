# herdr — terminal workspace manager for AI coding agents (agent multiplexer).
#
# The binary comes from the flake input (see overlays/default.nix) and is
# installed on the interactive hosts only (Users/olafkfreund/profile.nix).
# This module owns its config so p620 and razer stay identical; ~/.config/herdr
# is NOT syncthing-managed (only ~/.claude and ~/.gemini are), so without this
# razer would run on stock defaults.
#
# Every option below was taken from `herdr --default-config` — the schema
# embedded in the installed binary. Do NOT copy config from herdr.dev/docs:
# that site documents the master branch and disagrees with 0.7.5 on ~12 keys
# (`herdr config check` rejects the documented `keys.split_right` outright).
# Validate any change with:
#   HERDR_CONFIG_PATH=<file> herdr config check   # must print "config: ok"
#
# Trade-off: herdr's in-app settings UI (prefix+s) and `herdr config reset-keys`
# cannot write to a Nix store symlink. Config changes go through this file.
# Only config.toml is a symlink — herdr still owns the directory for its
# sockets, logs, session.json and .plugins.lock.
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.herdrSkill;
  planPlugin = "herdr/plugins/nixos.plan-progress";
  planCommands = import ./plan-commands.nix { inherit pkgs; };
  # herdr runs plugin commands with a minimal PATH, so the scripts carry their own.
  planPluginPath = lib.makeBinPath [
    pkgs.coreutils
    pkgs.gnugrep
    pkgs.findutils
    pkgs.git
    pkgs.jq
    pkgs.ncurses
    pkgs.python3
    pkgs.herdr
    pkgs.util-linux
    pkgs.gnused
    planCommands.status
    planCommands.report
  ];
  planProgressPlugin = pkgs.runCommand "herdr-plan-progress" { } ''
    plugin="$out/share/${planPlugin}"
    mkdir -p "$plugin"
    cp ${./herdr-plugins/plan-progress}/{herdr-plugin.toml,plan-pane.sh,open.sh,open-plan.sh,plan-sidebar.sh} "$plugin/"
    chmod u+w "$plugin"/*
    substituteInPlace "$plugin/herdr-plugin.toml" --replace-fail '@bash@' '${lib.getExe pkgs.bash}'
    for script in plan-pane open open-plan plan-sidebar; do
      substituteInPlace "$plugin/$script.sh" --replace-fail '@path@' '${planPluginPath}'
    done
    if grep -rqE '@[A-Za-z0-9_]+@' "$out"; then
      echo "herdr-plan-progress: a placeholder is left" >&2
      exit 1
    fi
  '';
  # nixos.freund (#3616): herdr-app's mods in the TUI, packaged like plan-progress.
  freundPlugin = "herdr/plugins/nixos.freund";
  vis = cfg.enable && cfg.visibility.enable;
  herdrPlusPlugin = "herdr/plugins/cloudmanic.herdr-plus";
  # radar's frozen sidebar block (below in config.toml); with the visibility option (#3634) every rows list gains the
  # plan-progress `$plan` line before its trailing gap. A radar regeneration must keep this wrapper.
  radarSidebar = lib.replaceStrings (lib.optional vis ''["$gap"]]'')
    (lib.optional vis ''[{ token = "$plan", fg = "#95bba2", bold = false, dim = false }], ["$gap"]]'') ''
    [ui.sidebar.agents]
    # logo glyphs: font
    rows = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#c78a1f", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]

    [ui.sidebar.agents.rows_by_agent]
    claude = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#d97757", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }, "$agents"], ["$gap"]]
    codex = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#c78a1f", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }, "$agents"], ["$gap"]]
    gemini = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#4285f4", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]
    kimi = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#1783ff", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]
    qwen = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#615ced", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]
    kiro = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#9046ff", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]
    cline = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#586876", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]
    kilo = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#9a9808", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]
    muse = [[{ token = "$group_parent", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$group", fg = "#a8abbd", bold = true, dim = false }, { token = "$group_stale", fg = "#8b8e9c", bold = true, dim = false }], [{ token = "$split_mark", fg = "#8b8e9c", bold = false, dim = false }, { token = "$logo", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_working", fg = "#e9e9f0", bold = false, dim = false, rules = [{ contains = "", fg = "#d97757" }, { contains = "", fg = "#4285f4" }, { contains = "", fg = "#1783ff" }, { contains = "", fg = "#4d6bfe" }, { contains = "", fg = "#615ced" }, { contains = "", fg = "#9046ff" }, { contains = "", fg = "#586876" }, { contains = "", fg = "#9a9808" }, { contains = "", fg = "#ff521d" }, { contains = "", fg = "#0082fb" }, { contains = "", fg = "#ff388b" }] }, { token = "$logo_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_working", fg = "#0082fb", bold = true, dim = false }, { token = "$title_done", fg = "#4c9a5a", bold = false, dim = false }, { token = "$title_blocked", fg = "#c04a4a", bold = false, dim = false }, { token = "$title_idle_fresh", fg = "#95bba2", bold = false, dim = false }, { token = "$title_idle", fg = "#a99e92", bold = false, dim = false }, { token = "$title_idle_stale", fg = "#8b8e9c", bold = false, dim = false }, { token = "$title_unknown", fg = "#907aa9", bold = false, dim = false }], ["$gap"]]'';
  # herdr-plus projects (#3634). Add one: name, dir and GitHub repo; agent defaults to claude.
  # A repo can commit .herdr-plus/layout.toml (only [[tabs]]) to replace the default layout.
  herdrPlusProjects = [
    { name = "nixos_config"; dir = "~/.config/nixos"; repo = "olafkfreund/nixos_config"; }
    { name = "Factory"; dir = "/mnt/code/Source-home/GitHub/Factory"; repo = "olafkfreund/Factory"; }
    { name = "agent-mcp"; dir = "/mnt/code/Source-home/GitHub/agent-mcp"; repo = "olafkfreund/agent-mcp"; }
    { name = "AIFactory"; dir = "/mnt/code/Source-home/GitHub/AIFactory"; repo = "olafkfreund/AIFactory"; }
    { name = "CFactory"; dir = "/mnt/code/Source-home/GitHub/CFactory"; repo = "olafkfreund/CFactory"; }
    { name = "nixarchy"; dir = "/mnt/code/Source-home/GitHub/nixarchy"; repo = "olafkfreund/nixarchy"; }
    { name = "ai-mirror"; dir = "/mnt/code/Source-home/GitHub/ai-mirror"; repo = "olafkfreund/ai-mirror"; }
  ];
  # The agent on top, issues and Actions runs side by side below. The freund scripts are mode 444, so bash runs them.
  herdrPlusTabs = agent: [{
    name = "agent";
    panes = [
      { command = agent; }
      { split = "down"; ratio = 0.3; command = "${lib.getExe pkgs.bash} ${freundPluginPkg}/share/${freundPlugin}/issues.sh"; }
      { split = "right"; command = "${lib.getExe pkgs.bash} ${freundPluginPkg}/share/${freundPlugin}/actions.sh"; }
    ];
  }];
  herdrPlusJson = pkgs.writeText "herdr-plus-projects.json" (builtins.toJSON {
    projects = map
      (p: {
        inherit (p) name dir repo;
        slug = lib.toLower (lib.replaceStrings [ "_" "." " " ] [ "-" "-" "-" ] p.name);
        tabs = herdrPlusTabs (p.agent or "claude");
      })
      herdrPlusProjects;
  });
  # #3634: the Claude Code hook that maps an agent's pane to its task; it must never fail, so no errexit.
  herdrPlanTask = pkgs.writeShellApplication {
    name = "herdr-plan-task";
    runtimeInputs = [ pkgs.jq pkgs.git pkgs.coreutils pkgs.gnugrep ];
    bashOptions = [ ];
    text = lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ./herdr-plan-task.sh);
  };
  herdrPlusSync = pkgs.writeShellApplication {
    name = "herdr-plus-sync";
    runtimeInputs = [ pkgs.python3 pkgs.git pkgs.coreutils pkgs.herdr ];
    text = lib.replaceStrings [ "@projects@" ] [ "${herdrPlusJson}" ]
      (lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ./herdr-plus-sync.sh));
  };
  freundPluginPath = lib.makeBinPath [
    pkgs.coreutils
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gawk
    pkgs.findutils
    pkgs.jq
    pkgs.fzf
    pkgs.curl
    pkgs.gh
    pkgs.glab
    pkgs.git
    pkgs.delta
    pkgs.glow
    pkgs.lazygit
    pkgs.wl-clipboard
    pkgs.xdg-utils
    pkgs.herdr
    pkgs.customPkgs.herdr-core
  ];
  freundPluginPkg = pkgs.runCommand "herdr-freund" { } ''
    plugin="$out/share/${freundPlugin}"
    mkdir -p "$plugin"
    cp ${./herdr-plugins/freund}/{herdr-plugin.toml,*.sh} "$plugin/"
    rm "$plugin/test.sh"
    chmod u+w "$plugin"/*
    substituteInPlace "$plugin/herdr-plugin.toml" --replace-fail '@bash@' '${lib.getExe pkgs.bash}'
    for script in "$plugin"/*.sh; do
      [ "$(basename "$script")" = lib.sh ] || substituteInPlace "$script" --replace-fail '@path@' '${freundPluginPath}'
    done
    if grep -rqE '@[A-Za-z0-9_]+@' "$out"; then
      echo "herdr-freund: a placeholder is left" >&2
      exit 1
    fi
  '';
  # herdr-github (#3625): the store binary, and upstream's manifest without its build step or label events.
  githubPlugin = "herdr/plugins/herdr-github";
  githubPluginPkg = pkgs.runCommand "herdr-github-plugin" { } ''
    plugin="$out/share/${githubPlugin}"
    mkdir -p "$plugin/bin"
    cp ${pkgs.customPkgs.herdr-github}/share/herdr-github/herdr-plugin.toml "$plugin/"
    chmod u+w "$plugin/herdr-plugin.toml"
    (cd "$plugin" && ${lib.getExe pkgs.patch} -p1 --no-backup-if-mismatch < ${./herdr-plugins/herdr-github/manifest.patch})
    ln -s ${lib.getExe pkgs.customPkgs.herdr-github} "$plugin/bin/herdr-github"
  '';
  managedRuns = config.features.development.enable && config.features.development.agentMcp;
  runViewer = pkgs.writeShellScriptBin "herdr-runs" ''
    export PATH="${lib.makeBinPath [ pkgs.agent-mcp pkgs.herdr ]}:$PATH"
    exec ${pkgs.python3}/bin/python3 -I ${./herdr-runs.py} "$@"
  '';
  herdrSkill = pkgs.runCommand "herdr-skill" { } ''
    mkdir -p $out
    ${pkgs.herdr}/bin/herdr --skill > $out/SKILL.md
  '';
  # Each pane's shell runs in its own transient systemd scope (#2959). Without
  # it every pane shares the cgroup of the terminal that started herdr, so when
  # one pane runs away systemd-oomd kills that whole cgroup: the herdr server
  # and every other agent with it. systemd-run --scope execs the shell in
  # place, so herdr still sees the same process. No user bus (SSH, remote):
  # plain shell.
  paneShell = pkgs.writeShellScript "herdr-pane-shell" ''
    if [ -S "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus" ]; then
      exec ${pkgs.systemd}/bin/systemd-run --user --scope --quiet --collect \
        --unit="herdr-pane-$$" -- ${pkgs.bashInteractive}/bin/bash "$@"
    fi
    exec ${pkgs.bashInteractive}/bin/bash "$@"
  '';
  # An hc terminal copies its environment from whoever started it, often a TUI
  # pane or a Claude session (#2978). Drop those identities so claude() and
  # herdr-team see the app, not a TUI they are not in.
  hcShell = pkgs.writeShellScript "hc-shell" ''
    for v in $(${pkgs.coreutils}/bin/env | ${pkgs.gnused}/bin/sed -n 's/^\(HERDR_[A-Z0-9_]*\|CLAUDE_CODE_CHILD_SESSION\|CLAUDE_CODE_SESSION_[A-Z0-9_]*\|CLAUDE_CODE_MESSAGING_[A-Z0-9_]*\|CLAUDE_CODE_BRIDGE_SESSION_ID\|CLAUDE_CODE_ENTRYPOINT\|CLAUDE_CODE_EXECPATH\|TMUX\|TMUX_PANE\)=.*/\1/p'); do
      [ "$v" = HERDR_APP_HOME ] || unset "$v"
    done
    exec ${paneShell} "$@"
  '';
  hcArgvGuard = pkgs.runCommand "hc-argv-guard" { } ''
    bash -n ${./hc-argv-guard.bash}
    ${lib.getExe pkgs.shellcheck-minimal} -s bash ${./hc-argv-guard.bash}
    ${lib.getExe pkgs.shellcheck-minimal} ${./herdr-argv-guard-test.sh}
    PATH=${lib.makeBinPath [ pkgs.bash pkgs.coreutils pkgs.diffutils pkgs.gnugrep pkgs.gnused pkgs.python3 ]} \
      bash ${./herdr-argv-guard-test.sh} ${./hc-argv-guard.bash} </dev/null
    substitute ${./hc-argv-guard.bash} $out --replace-fail @hcShell@ ${hcShell}
  '';
  # herdr-here (#3573): panes beside the calling agent, never the focused pane. The test runs
  # against a fake herdr-app in the build, and the installed package depends on it passing.
  herdrHereRaw = pkgs.writeShellApplication {
    name = "herdr-here";
    runtimeInputs = [ pkgs.jq pkgs.coreutils ];
    text = lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ./herdr-here.sh);
  };
  herdrHereCheck = pkgs.runCommand "herdr-here-check" { } ''
    bash -n ${./herdr-here.test.sh}
    ${lib.getExe pkgs.shellcheck-minimal} ${./herdr-here.test.sh}
    PATH=${lib.makeBinPath [ pkgs.bash pkgs.coreutils pkgs.jq pkgs.gnugrep pkgs.gnused pkgs.diffutils ]} \
      bash ${./herdr-here.test.sh} ${lib.getExe herdrHereRaw} </dev/null
    touch $out
  '';
  herdrHere = pkgs.symlinkJoin {
    name = "herdr-here";
    paths = [ herdrHereRaw ];
    postBuild = "echo ${herdrHereCheck} > /dev/null";
    meta.mainProgram = "herdr-here";
  };
  claudeLauncher = ''
    claude() {
      # Inside the TUI, or a herdr-app terminal (hc backend, #2978).
      if [[ ''${HERDR_ENV:-} == 1 && -n ''${HERDR_SOCKET_PATH:-} ]] \
        || [[ ''${HERDR_ENV:-} != 1 && -n ''${HC_TERMINAL_ID:-} ]]; then
        command herdr-claude-teams "$@"
      else
        command claude "$@"
      fi
    }
  '';
in
{
  options.programs.herdrSkill.enable = lib.mkEnableOption "herdr skill";
  # #3634: plan progress in the Agents sidebar and herdr-plus project layouts.
  options.programs.herdrSkill.visibility.enable = lib.mkEnableOption "herdr plan-progress sidebar line and herdr-plus layouts";

  config = {
    home.file = lib.mkIf cfg.enable {
      ".claude/skills/herdr".source = herdrSkill;
      ".agents/skills/herdr".source = herdrSkill;
      ".claude/skills/hc".source = pkgs.customPkgs.herdr-core.skill;
      ".agents/skills/hc".source = pkgs.customPkgs.herdr-core.skill;
      ".claude/skills/herdr-app".source = pkgs.customPkgs.herdr-app.skill;
      ".agents/skills/herdr-app".source = pkgs.customPkgs.herdr-app.skill;
      ".claude/skills/herdr-here".source = ./herdr-here;
      ".agents/skills/herdr-here".source = ./herdr-here;
      # From the pinned source; the patched CLI cannot install it itself (#3782).
      ".claude/skills/herdr-web-browser/SKILL.md".source =
        "${pkgs.customPkgs.herdr-web-browser}/share/herdr-web-browser/agents/SKILL.md";
    };

    home.activation.herdrSkillCleanup = lib.mkIf cfg.enable (lib.hm.dag.entryBefore [ "linkGeneration" ] ''
      # Replace only the old source checkout, leaving other user-owned paths alone.
      if [ -d "$HOME/.agents/skills/herdr" ] && [ ! -L "$HOME/.agents/skills/herdr" ] \
        && [ -f "$HOME/.agents/skills/herdr/SKILL.md" ] \
        && [ -f "$HOME/.agents/skills/herdr/Cargo.toml" ]; then
        run rm -rf -- "$HOME/.agents/skills/herdr"
      fi
    '');

    home.packages = [ pkgs.customPkgs.herdr-claude-teams ]
      ++ lib.optionals cfg.enable [ pkgs.customPkgs.hc-core-ensure herdrHere ]
      ++ lib.optional managedRuns runViewer
      ++ lib.optionals vis [ herdrPlusSync herdrPlanTask ];

    # A user oneshot that must act on the user's own hc state, so no system-service hardening applies.
    systemd.user.services.hc-core-ensure = lib.mkIf cfg.enable {
      Unit = {
        Description = "Restart the hc core with a clean environment at login";
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
        RefuseManualStart = true;
        X-RestartIfChanged = false;
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${pkgs.customPkgs.hc-core-ensure}/bin/hc-core-ensure login";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Login shell and herdr panes are bash; zsh gets the same function.
    programs.bash.initExtra = lib.mkMerge [
      claudeLauncher
      (lib.mkIf cfg.enable (lib.mkOrder 50 "source ${hcArgvGuard}"))
    ];
    programs.zsh.initContent = claudeLauncher;

    # herdr-core (hc), the runtime behind herdr-app. hc only reads this file.
    xdg.configFile."herdr-core/config.toml".text = ''
      # Close to the TUI's scrollback_limit_bytes = 50000000 below; hc's default is 5.
      history_mb = 48
      # A recovered terminal keeps its last screen, like the TUI's pane_history.
      restore_screen = true
      # hc puts every terminal in ONE hc-hold-* unit, so the #2959 reason above
      # applies here too: give each shell its own scope (hcShell, which also
      # drops inherited TUI and Claude-session variables).
      shell = ["${hcShell}"]
    '';

    xdg.configFile."herdr/config.toml".text = ''
      onboarding = false

      # The binary is read-only in /nix/store and tracked by the flake input.
      # Left enabled, herdr polls herdr.dev 48x/day and offers to install a
      # binary that the next deploy would silently revert — the same collision
      # the Claude Code self-updater caused in #936. Bump with:
      #   nix flake update herdr
      [update]
      version_check = false
      # Agent-detection manifest only; writes no binary, keeps Claude/codex
      # state detection current between herdr releases.
      manifest_check = true

      # One systemd scope per pane, so systemd-oomd can kill a runaway pane
      # alone instead of the terminal that holds the whole session (#2959).
      [terminal]
      default_shell = "${paneShell}"

      # The built-in "terminal" theme draws herdr's chrome in the host terminal's
      # own colours, so it follows `omarchy theme set` live once kitty reloads.
      # Pinned Stylix colours only changed at the next rebuild (#2370).
      [theme]
      name = "terminal"
      auto_switch = false

      # >>> herdr-radar theme block
      [theme.custom]
      active_row_bg = "#414868"
      # <<< herdr-radar theme block

      # "herdr" delivery only draws a toast while herdr is on screen, so an agent
      # blocked on a question goes unnoticed. "system" hands it to the desktop
      # notification service instead.
      [ui.toast]
      delivery = "system"
      delay_seconds = 1

      [ui.sound]
      enabled = true

      [ui]
      show_agent_labels_on_pane_borders = true
      # "spaces" keeps panes in tab order, so Claude teammates (splits of the
      # lead's tab) sit directly under their lead as "↳ <name>" rows (#2616).
      agent_panel_sort = "spaces"

      # "symbols" gives blocked/working/done/idle/unknown distinct glyphs instead
      # of colour-only dots, so state survives a dim panel or a colourblind read.
      status_indicators = "symbols"

      # Names the focused workspace in Hyprland's window title, which is what the
      # bar and alt-tab show. {hostname} renders on the herdr SERVER, so a mirrored
      # remote session names the host its panes actually run on, not this one.
      window_title = "{hostname}: {workspace}"

      # Must stay byte-identical to radar's own block: any difference reads as
      # stale and its daemon retries the write (EROFS) on every start.
      # >>> herdr-radar tab-bar block
      tab_bar_right_separator = " · "
      tab_bar_right = [
        { type = 'command', command = 'cat "/home/olafkfreund/.local/state/herdr/plugins/hhdebb.herdr-radar/tabbar''${HERDR_SESSION:+-$HERDR_SESSION}.txt"', interval_seconds = 6, timeout_seconds = 2 },
      ]
      # <<< herdr-radar tab-bar block

      # herdr-radar (hhdebb/herdr-radar) blocks, generated once by its
      # `configure --apply` with the dark palette and font glyphs, then frozen
      # here: radar re-writes them on every light/dark switch, which a store
      # symlink cannot take. Keep the >>> / <<< markers — radar treats them as
      # "installed" and skips its own write. Regenerate after a radar bump.
      # >>> herdr-radar sidebar block
      ${radarSidebar}

      [ui.sidebar.spaces]
      row_gap = 0
      rows = [
        [
          { token = "$space_blocked", fg = "#c04a4a", bold = true, dim = false },
          { token = "$space_working_claude", fg = "#d97757", bold = true, dim = false },
          { token = "$space_working_gemini", fg = "#4285f4", bold = true, dim = false },
          { token = "$space_working_kimi", fg = "#1783ff", bold = true, dim = false },
          { token = "$space_working_deepseek", fg = "#4d6bfe", bold = true, dim = false },
          { token = "$space_working_qwen", fg = "#615ced", bold = true, dim = false },
          { token = "$space_working_kiro", fg = "#9046ff", bold = true, dim = false },
          { token = "$space_working_cline", fg = "#586876", bold = true, dim = false },
          { token = "$space_working_kilo", fg = "#9a9808", bold = true, dim = false },
          { token = "$space_working_kimchi", fg = "#ff521d", bold = true, dim = false },
          { token = "$space_working_other", fg = "#c78a1f", bold = true, dim = false },
          { token = "$space_done", fg = "#4c9a5a", bold = true, dim = false },
          { token = "$space_idle", fg = "#8f95ab", bold = false, dim = false },
          { token = "$space_unknown", fg = "#907aa9", bold = false, dim = false },
          { token = "$space_none", fg = "#9a9eb3", bold = false, dim = false },
          { token = "$space_label", fg = "#9a9eb3", bold = false, dim = false }
        ],
        [
          { token = "$space_logo_claude", fg = "#d97757", bold = false, dim = false },
          { token = "$space_logo_gemini", fg = "#4285f4", bold = false, dim = false },
          { token = "$space_logo_kimi", fg = "#1783ff", bold = false, dim = false },
          { token = "$space_logo_deepseek", fg = "#4d6bfe", bold = false, dim = false },
          { token = "$space_logo_qwen", fg = "#615ced", bold = false, dim = false },
          { token = "$space_logo_kiro", fg = "#9046ff", bold = false, dim = false },
          { token = "$space_logo_cline", fg = "#586876", bold = false, dim = false },
          { token = "$space_logo_kilo", fg = "#9a9808", bold = false, dim = false },
          { token = "$space_logo_kimchi", fg = "#ff521d", bold = false, dim = false },
          { token = "$space_logo_muse", fg = "#0082fb", bold = false, dim = false },
          { token = "$space_logo_crush", fg = "#ff388b", bold = false, dim = false },
          { token = "$space_logo_other", fg = "#e9e9f0", bold = false, dim = false }
        ]
      ]
      # <<< herdr-radar sidebar block

      [worktrees]
      directory = "~/.herdr/worktrees"

      # Only bindings that are unset in the shipped defaults are added here, so
      # nothing upstream is shadowed. Re-checked against 0.9.0's
      # `herdr --default-config`: goto=prefix+g, close_tab=prefix+shift+x,
      # close_pane=prefix+x, settings=prefix+s, detach=prefix+q, and also
      # reload_config=prefix+shift+r and prefix+shift+d, both of which ruled out
      # the obvious keys for the reviewr binding below.
      [keys]
      previous_workspace = "prefix+["
      next_workspace = "prefix+]"
      open_worktree = "prefix+shift+o"

      [[keys.command]]
      key = "prefix+alt+g"
      type = "popup"
      command = "lazygit"
      width = "90%"
      height = "90%"

      ${lib.optionalString managedRuns ''
        [[keys.command]]
        key = "prefix+alt+r"
        type = "pane"
        command = "${runViewer}/bin/herdr-runs"
        description = "managed agent runs"
      ''}

      # hintr: which-key style popup listing every binding here by its
      # description; pressing a listed key runs it. prefix+? stays herdr's
      # built-in help modal, which can't run bindings or show custom ones.
      #     herdr plugin install wraithyy/herdr-hintr --yes
      [[keys.command]]
      key = "prefix+k"
      type = "plugin_action"
      command = "hintr.show"
      description = "keybinding cheatsheet"

      # pretty-which: searchable, read-only map of every binding (default vs
      # config vs unset), list/tree views. Unlike hintr it can't run a binding.
      #     herdr plugin install ramarivera/herdr-pretty-which --yes
      [[keys.command]]
      key = "prefix+space"
      type = "plugin_action"
      command = "ramarivera.pretty-which.open"
      description = "binding reference"

      # The palette plugin declares no key, and prefix+p is herdr's previous tab.
      [[keys.command]]
      key = "prefix+shift+p"
      type = "plugin_action"
      command = "jt.command-palette.open"
      description = "command palette"

      # herdr-github (#3625): pull requests; prefix+alt+g stays lazygit.
      [[keys.command]]
      key = "prefix+alt+h"
      type = "plugin_action"
      command = "herdr-github.open"
      description = "GitHub pull requests"

      [[keys.command]]
      key = "prefix+alt+p"
      type = "plugin_action"
      command = "herdr-github.pr"
      description = "this agent's pull request"

      # Local panes (#3630): open issues, the task's intent/spec/plan progress, the hc agent's plan.
      [[keys.command]]
      key = "prefix+alt+i"
      type = "plugin_action"
      command = "nixos.freund.issues"
      description = "GitHub issues"

      [[keys.command]]
      key = "prefix+alt+s"
      type = "plugin_action"
      command = "nixos.plan-progress.open"
      description = "intent/spec/plan progress"

      [[keys.command]]
      key = "prefix+alt+a"
      type = "plugin_action"
      command = "nixos.freund.agent-plans"
      description = "agent plan"
      ${lib.optionalString vis ''

        [[keys.command]]
        key = "prefix+alt+o"
        type = "plugin_action"
        command = "cloudmanic.herdr-plus.projects"
        description = "projects"
      ''}

      # reviewr: diff sidebar whose point is the round trip — select lines with v,
      # comment with c, send with s, and the comments land in the agent's input
      # instead of being retyped into a prompt. Four scopes, including the last
      # agent turn.
      #
      # prefix+alt+d, not shift+d or shift+r: 0.9.0 defaults already use
      # prefix+shift+d and prefix+shift+r (reload_config).
      #     herdr plugin install persiyanov/herdr-reviewr
      [[keys.command]]
      key = "prefix+alt+d"
      type = "plugin_action"
      command = "persiyanov.reviewr.toggle"

      # herdr-splits: unified ctrl+hjkl across herdr panes AND Neovim splits,
      # replacing nvim-tmux-navigation (which crossed into tmux panes that no
      # longer exist). The editor half is
      # home/shell/lazyvim/lazyvim/lua/plugins/herdr-splits.lua; this half needs
      # the plugin itself installed imperatively:
      #     herdr plugin install lmilojevicc/herdr-splits.nvim
      # Action ids come from the plugin's own herdr-plugin.toml (id =
      # "herdr-splits", actions nav-*/resize-*), not from docs.
      [[keys.command]]
      key = "ctrl+h"
      type = "plugin_action"
      command = "herdr-splits.nav-left"

      [[keys.command]]
      key = "ctrl+j"
      type = "plugin_action"
      command = "herdr-splits.nav-down"

      [[keys.command]]
      key = "ctrl+k"
      type = "plugin_action"
      command = "herdr-splits.nav-up"

      [[keys.command]]
      key = "ctrl+l"
      type = "plugin_action"
      command = "herdr-splits.nav-right"

      [[keys.command]]
      key = "alt+h"
      type = "plugin_action"
      command = "herdr-splits.resize-left"

      [[keys.command]]
      key = "alt+j"
      type = "plugin_action"
      command = "herdr-splits.resize-down"

      [[keys.command]]
      key = "alt+k"
      type = "plugin_action"
      command = "herdr-splits.resize-up"

      [[keys.command]]
      key = "alt+l"
      type = "plugin_action"
      command = "herdr-splits.resize-right"

      # Claude Code emits far more output than the 10MB default retains.
      [advanced]
      scrollback_limit_bytes = 50000000

      # Keeps pane screens across herdr server restarts.
      [experimental]
      pane_history = true
    '';

    # nixos.plan-progress (#3535): a herdr failure only warns, so the switch never fails here.
    xdg.configFile.${planPlugin} = lib.mkIf cfg.enable { source = "${planProgressPlugin}/share/${planPlugin}"; };
    home.activation.herdrPlanProgress = lib.mkIf cfg.enable (lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      (
        export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
        herdr=(${pkgs.coreutils}/bin/env -u HERDR_SOCKET_PATH -u HERDR_SESSION ${pkgs.herdr}/bin/herdr)
        jq=${lib.getExe pkgs.jq}
        manifest="${planProgressPlugin}/share/${planPlugin}/herdr-plugin.toml"
        linked=0
        if "''${herdr[@]}" plugin list --plugin nixos.plan-progress --json 2>/dev/null \
            | "$jq" -e --arg manifest "$manifest" \
                '.result.plugins[]? | select(.enabled and .source.kind == "local" and .manifest_path == $manifest)' >/dev/null; then
          linked=1
        elif run "''${herdr[@]}" plugin link "$XDG_CONFIG_HOME/${planPlugin}"; then
          linked=1
        else
          echo "plan-progress: herdr plugin link failed; relinked on the next switch" >&2
        fi
        if [ "$linked" = 1 ] && "''${herdr[@]}" plugin list --plugin local.plan-progress --json 2>/dev/null \
            | "$jq" -e '.result.plugins | length > 0' >/dev/null; then
          run "''${herdr[@]}" plugin unlink local.plan-progress \
            || echo "plan-progress: could not unlink the local.plan-progress prototype" >&2
        fi
        ${lib.optionalString vis ''
          # #3634: (re)start the sidebar reporter; a newer plugin root takes over from the old one. Named sessions
          # (herdr --session) are servers of their own: reload their config for the $plan row and start theirs too.
          if [ "$linked" = 1 ]; then
            run "''${herdr[@]}" plugin action invoke --plugin nixos.plan-progress sidebar >/dev/null 2>&1 \
              || echo "plan-progress: sidebar reporter not started; it starts with the next herdr server" >&2
            for sock in "$XDG_CONFIG_HOME"/herdr/sessions/*/herdr.sock; do
              [ -S "$sock" ] || continue
              HERDR_SOCKET_PATH=$sock run ${pkgs.herdr}/bin/herdr server reload-config >/dev/null 2>&1 \
                || echo "plan-progress: $sock did not reload its config; the \$plan row shows after it restarts" >&2
              HERDR_SOCKET_PATH=$sock run ${pkgs.herdr}/bin/herdr plugin action invoke --plugin nixos.plan-progress sidebar \
                >/dev/null 2>&1 || echo "plan-progress: no sidebar reporter for $sock until it restarts" >&2
            done
          fi
        ''}
      )
    '');

    # nixos.freund (#3616): the same link-and-register step as plan-progress; a herdr failure only warns.
    xdg.configFile.${freundPlugin} = lib.mkIf cfg.enable { source = "${freundPluginPkg}/share/${freundPlugin}"; };
    home.activation.herdrFreund = lib.mkIf cfg.enable (lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      (
        export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
        herdr=(${pkgs.coreutils}/bin/env -u HERDR_SOCKET_PATH -u HERDR_SESSION ${pkgs.herdr}/bin/herdr)
        jq=${lib.getExe pkgs.jq}
        manifest="${freundPluginPkg}/share/${freundPlugin}/herdr-plugin.toml"
        if ! "''${herdr[@]}" plugin list --plugin nixos.freund --json 2>/dev/null \
            | "$jq" -e --arg manifest "$manifest" \
                '.result.plugins[]? | select(.enabled and .source.kind == "local" and .manifest_path == $manifest)' >/dev/null; then
          run "''${herdr[@]}" plugin link "$XDG_CONFIG_HOME/${freundPlugin}" \
            || echo "freund: herdr plugin link failed; relinked on the next switch" >&2
        fi
      )
    '');

    # herdr-github (#3625): the same link step as freund; a herdr failure only warns.
    xdg.configFile.${githubPlugin} = lib.mkIf cfg.enable { source = "${githubPluginPkg}/share/${githubPlugin}"; };
    home.activation.herdrGithub = lib.mkIf cfg.enable (lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      (
        export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
        herdr=(${pkgs.coreutils}/bin/env -u HERDR_SOCKET_PATH -u HERDR_SESSION ${pkgs.herdr}/bin/herdr)
        jq=${lib.getExe pkgs.jq}
        manifest="${githubPluginPkg}/share/${githubPlugin}/herdr-plugin.toml"
        if ! "''${herdr[@]}" plugin list --plugin herdr-github --json 2>/dev/null \
            | "$jq" -e --arg manifest "$manifest" \
                '.result.plugins[]? | select(.enabled and .source.kind == "local" and .manifest_path == $manifest)' >/dev/null; then
          run "''${herdr[@]}" plugin link "$XDG_CONFIG_HOME/${githubPlugin}" \
            || echo "herdr-github: herdr plugin link failed; relinked on the next switch" >&2
        fi
      )
    '');

    # herdr-plus (#3634): the same link step as freund; a herdr failure only warns.
    xdg.configFile.${herdrPlusPlugin} = lib.mkIf vis { source = "${pkgs.customPkgs.herdr-plus}/share/${herdrPlusPlugin}"; };
    home.activation.herdrPlus = lib.mkIf vis (lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      (
        export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
        herdr=(${pkgs.coreutils}/bin/env -u HERDR_SOCKET_PATH -u HERDR_SESSION ${pkgs.herdr}/bin/herdr)
        jq=${lib.getExe pkgs.jq}
        manifest="${pkgs.customPkgs.herdr-plus}/share/${herdrPlusPlugin}/herdr-plugin.toml"
        if ! "''${herdr[@]}" plugin list --plugin cloudmanic.herdr-plus --json 2>/dev/null \
            | "$jq" -e --arg manifest "$manifest" \
                '.result.plugins[]? | select(.enabled and .source.kind == "local" and .manifest_path == $manifest)' >/dev/null; then
          run "''${herdr[@]}" plugin link "$XDG_CONFIG_HOME/${herdrPlusPlugin}" \
            || echo "herdr-plus: herdr plugin link failed; relinked on the next switch" >&2
        fi
      )
    '');
    home.activation.herdrPlusSync = lib.mkIf vis (lib.hm.dag.entryAfter [ "herdrPlus" ] ''
      run ${lib.getExe herdrPlusSync} || echo "herdr-plus-sync failed; it runs again when herdr starts" >&2
    '');

    # radar's own settings. follow_appearance would drive [theme] name and
    # re-colour the frozen blocks above; variant must match the font glyphs
    # their logo rules were generated for. "font", not "auto": auto falls back to
    # text until radar has installed its font, which reads as a stale block.
    xdg.configFile."herdr/plugins/config/hhdebb.herdr-radar/config.toml".text = ''
      follow_appearance = false
      variant = "font"
    '';

    # Keep herdr's agent-state integrations current: its scripts report the pane
    # state the sidebar needs, and a stale one silently stops doing so. Only
    # outdated or missing ones are touched; a failure is logged and ignored.
    home.activation.herdrIntegrations = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      PATH="$HOME/.nix-profile/bin:/etc/profiles/per-user/$USER/bin:$PATH"
      if command -v herdr >/dev/null 2>&1; then
        status=$(herdr integration status 2>/dev/null || true)
        # Each integration only where its agent is installed: target:command.
        for pair in claude:claude codex:codex copilot:copilot opencode:opencode antigravity-cli:agy; do
          target=''${pair%%:*}
          command -v "''${pair#*:}" >/dev/null 2>&1 || continue
          if printf '%s\n' "$status" | grep -E "^$target: (outdated|not installed)" >/dev/null; then
            run herdr integration install "$target" \
              || echo "herdr integration install $target failed; continuing" >&2
          fi
        done
      fi
    '';
  };
}
