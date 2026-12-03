# Claude Code MCP Configuration
#
# Renders ~/.claude/settings.local.json with the per-host MCP server set.
# As of issue #398 this file is *seeded* (init-template) rather than
# managed as a nix-store symlink — Claude Code mutates it at runtime
# (`claude mcp add`, accepted permissions) and a read-only symlink would
# break with EACCES.
#
# Tradeoff: once Claude Code or the user edits the file, subsequent
# `nixos-rebuild switch` runs will NOT push new declarative MCP servers
# into it. To resync to the Nix-declared set, delete the file and
# re-activate (e.g. `home-manager switch` or any `nixos-rebuild switch`).
#
# Follows docs/NIXOS-ANTI-PATTERNS.md security patterns.
{ config, lib, pkgs, osConfig, ... }:
let
  # Access system-level MCP configuration via osConfig
  mcpCfg = osConfig.features.ai.mcp or { };
  enabled = mcpCfg.enable or false;
  obsidianEnabled = mcpCfg.obsidian.enable or false;
  linkedinEnabled = mcpCfg.linkedin.enable or false;
  whatsappEnabled = mcpCfg.whatsapp.enable or false;
  notebooklmEnabled = mcpCfg.notebooklm.enable or false;
  dev = config.features.development;
  retiredMcpServers = [ "atlassian" ];

  reconcileJq = ''
    .mcpServers as $m
    | if $mode == "retired" then
        ([ $retired[] as $key | select($m | has($key)) ] | length == 0)
      elif $mode == "matches" then
        ($d[0].mcpServers | to_entries | all(.value == $m[.key]))
        and ([ $retired[] as $key | select($m | has($key)) ] | length == 0)
      elif $mode == "shared" then
        .mcpServers = ((.mcpServers // {}) + $d[0].mcpServers | del(.[$retired[]]))
      else
        .mcpServers |= del(.[$retired[]])
      end
  '';
  reconcileJqFile = pkgs.writeText "claude-mcp-reconcile.jq" reconcileJq;
  sharedMcpDesired =
    pkgs.writeText "claude-shared-mcp.json" (builtins.toJSON {
      mcpServers = {
        # stdio rather than a shared SSE daemon, and that is the whole
        # point: Claude Code spawns one of these per session, so the
        # process inherits CLAUDE_CODE_SESSION_ID and can derive an
        # identity of its own. A network daemon serves every session
        # through one connection and cannot tell them apart.
        #
        # A wrapper rather than an `env` block, matching the github entry:
        # the wrapper inherits whatever environment Claude Code hands it,
        # so the session id survives regardless of how `env` is merged.
        agent-bus = {
          type = "stdio";
          command = "${mkWrapper "agent-bus-mcp-wrapper" ''
            export MATRIX_HOMESERVER=https://matrix.freundcloud.org.uk
            export MATRIX_SERVER_NAME=freundcloud.org.uk
            export MATRIX_REGISTRATION_TOKEN_FILE=${osConfig.age.secrets."matrix-registration-token".path}
            # Room administration. `#agents` is invite-only, so a session
            # registered a moment ago has to invite itself before it can
            # join; this is the credential that permits that, and the one
            # an outside agent is never given (#1687).
            export MATRIX_ADMIN_TOKEN_FILE=${osConfig.age.secrets."agent-bus-matrix-token".path}
            exec ${pkgs.customPkgs.agent-bus-mcp}/bin/agent-bus-mcp "$@"
          ''}";
          args = [ ];
        };

        # Declared here as well as in the seed template, because the seed
        # is never re-read. This is the copy that keeps the registration
        # pointing at the current build after a package change (#1933).
        ollama-code = {
          type = "stdio";
          command = "${pkgs.customPkgs.ollama-mcp}/bin/ollama-mcp";
          args = [ ];
          env = {
            OLLAMA_HOST =
              if osConfig.networking.hostName == "p620"
              then "http://localhost:11434"
              else "http://p620:11434";
          };
        };
      }
      # The Craft servers are reconciled here so their store paths follow
      # each rebuild, like the two above (#1933). The jq merge only adds
      # and replaces: an app dropped later needs `claude mcp remove <app>`.
      // lib.mapAttrs (_: s: s // { type = "stdio"; })
        (osConfig.programs.craftapps.mcp.servers or { })
      # Dropping the flag needs "graphify" in retiredMcpServers.
      // lib.optionalAttrs (dev.enable && dev.graphify) {
        graphify = {
          type = "stdio";
          command = "${pkgs.customPkgs.graphify}/bin/graphify-mcp";
          args = [ ];
        };
      }
      # Profile path: ~/.claude syncs between hosts. Dropping the flag needs
      # "agent-mcp" in retiredMcpServers (#3316).
      // lib.optionalAttrs (dev.enable && dev.agentMcp) {
        agent-mcp = {
          type = "stdio";
          command = "${config.home.profileDirectory}/bin/agent-mcp";
          args = [ "serve" ];
          # Claude expands these from the launching pane. Empty defaults also work outside Herdr.
          env = lib.genAttrs
            [ "HERDR_ENV" "HERDR_SESSION" "HERDR_SOCKET_PATH" "HERDR_PANE_ID" "CLAUDE_CODE_SESSION_ID" ]
            (name: "\${" + name + ":-}");
        };
      };
    });

  # Helper function to create shell script wrappers
  mkWrapper = name: script: pkgs.writeShellScript name script;

  sharedMcpActivation = ''
    target="$HOME/.claude.json"
    desired=${sharedMcpDesired}
    retired='${builtins.toJSON retiredMcpServers}'
    program=${reconcileJqFile}

    if [ ! -e "$target" ]; then
      $DRY_RUN_CMD install -m 0600 "$desired" "$target"
    else
      # `+` on .mcpServers replaces each declared server wholesale, rather
      # than `*` which recurses into it. That matters when a server changes
      # transport: deep-merging {type:"sse",url} with {type:"stdio",command}
      # leaves the dead `url` behind. Undeclared servers are untouched.
      if ! ${pkgs.jq}/bin/jq -e --slurpfile d "$desired" --argjson retired "$retired" \
           --arg mode matches -f "$program" \
           "$target" >/dev/null 2>&1; then
        # Same dir as the target and 0600 from the start: the copy holds the target's credentials.
        tmp=$(mktemp "$HOME/.claude.json.XXXXXX")
        if ${pkgs.jq}/bin/jq --slurpfile d "$desired" --argjson retired "$retired" \
             --arg mode shared -f "$program" "$target" > "$tmp" 2>/dev/null \
           && [ -s "$tmp" ]; then
          $DRY_RUN_CMD cp --preserve=mode "$target" "$target.bak"
          $DRY_RUN_CMD mv "$tmp" "$target"
          if [ -n "$DRY_RUN_CMD" ]; then rm -f "$tmp"; fi
          $DRY_RUN_CMD echo "Reconciled shared MCP servers into $target"
        else
          rm -f "$tmp"
          $DRY_RUN_CMD echo "WARNING: could not merge MCP servers into $target; left unchanged"
        fi
      fi
    fi

    local_settings="$HOME/.claude/settings.local.json"
    if [ -f "$local_settings" ] &&
       ! ${pkgs.jq}/bin/jq -e --slurpfile d "$desired" --argjson retired "$retired" \
         --arg mode retired -f "$program" "$local_settings" >/dev/null 2>&1; then
      tmp=$(mktemp "$HOME/.claude/.settings.local.json.XXXXXX")
      if ${pkgs.jq}/bin/jq --slurpfile d "$desired" --argjson retired "$retired" \
           --arg mode local -f "$program" "$local_settings" > "$tmp" 2>/dev/null \
         && [ -s "$tmp" ]; then
        $DRY_RUN_CMD chmod --reference="$local_settings" "$tmp"
        $DRY_RUN_CMD mv "$tmp" "$local_settings"
        if [ -n "$DRY_RUN_CMD" ]; then rm -f "$tmp"; fi
        $DRY_RUN_CMD echo "Removed retired MCP servers from $local_settings"
      else
        rm -f "$tmp"
        $DRY_RUN_CMD echo "WARNING: could not remove retired MCP servers from $local_settings; left unchanged"
      fi
    fi
  '';

  mcpRetireTest = pkgs.runCommand "claude-mcp-retire-test" { nativeBuildInputs = [ pkgs.jq ]; } ''
    ${pkgs.bash}/bin/bash ${./claude-code-mcp-retire-test.sh} ${sharedMcpDesired} ${pkgs.writeShellScript "claude-shared-mcp-activation" sharedMcpActivation}
    touch "$out"
  '';

  mcpSettingsTemplate = pkgs.writeText "claude-mcp-settings.local.json"
    (builtins.toJSON {
      mcpServers =
        # Always enabled MCP servers
        {
          # Playwright MCP for browser automation
          playwright = {
            command = "${pkgs.nodejs}/bin/npx";
            args = [ "-y" "@playwright/mcp@latest" ];
            env = {
              PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers-chromium}";
              PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
            };
            description = "Browser automation using Playwright - AI-powered web testing, form filling, and DOM interaction";
          };

          # BrowserMCP for privacy-focused browser automation
          browsermcp = {
            command = "${pkgs.nodejs}/bin/npx";
            args = [ "@browsermcp/mcp@latest" ];
            description = "Browser automation with privacy - AI-powered web automation (requires Chrome extension)";
          };

          # Context7 for up-to-date library documentation
          context7 = {
            type = "stdio";
            command = "${pkgs.nodejs}/bin/npx";
            args = [ "-y" "@upstash/context7-mcp@latest" ];
            description = "Up-to-date library documentation - prevents coding hallucinations with current docs";
          };

          # Sequential Thinking for systematic problem-solving
          sequential-thinking = {
            command = "${pkgs.nodejs}/bin/npx";
            args = [ "-y" "@modelcontextprotocol/server-sequential-thinking" ];
            description = "Dynamic and reflective problem-solving through systematic thinking - helps break down complex problems into steps";
          };

          # Ollama code-delegation: hand isolated, well-specified coding tasks
          # to a local qwen2.5-coder model and review the output. Claude stays
          # the supervisor; Ollama is the junior worker. Default backend is
          # per-host — p620 has local Ollama; other hosts reach p620 over the
          # tailnet. The tools also accept host="p510" for the bigctx coder.
          ollama-code = {
            command = "${pkgs.customPkgs.ollama-mcp}/bin/ollama-mcp";
            args = [ ];
            env = {
              OLLAMA_HOST =
                if osConfig.networking.hostName == "p620"
                then "http://localhost:11434"
                else "http://p620:11434";
            };
            # NOTE: this whole entry is the SEED copy, used only on a machine
            # that has no ~/.claude/settings.local.json yet. After first run
            # the authoritative declaration is the ollama-code entry in the
            # claudeSharedMcpServers activation block below, which is what
            # keeps the registration current (#1933).
            #
            # This string is also documentation for whoever reads this file,
            # NOT the tool description the model sees. The model-facing text
            # is the ollama_code docstring in pkgs/ollama-mcp/server.py —
            # change it there (#1931).
            description = "Delegate isolated coding tasks to local Ollama coder models (qwen2.5-coder on p620/p510) and review the output — Claude supervises, Ollama drafts";
          };

          # Terraform MCP for Infrastructure as Code
          terraform = {
            command = if pkgs ? terraform-mcp-server then "${pkgs.terraform-mcp-server}/bin/terraform-mcp-server" else "${pkgs.writeShellScript "terraform-mcp-placeholder" "echo 'Terraform MCP not available'"}";
            args = [ ];
            description = "Terraform Infrastructure as Code - manage and query terraform configurations";
          };

          # Plex MCP server on p510 (SSE via mcp-proxy). Remote daemon —
          # reachable over LAN/tailnet; no local secret needed on the client.
          plex-mcp = {
            type = "sse";
            url = "http://p510:3010/sse";
            description = "Plex library, watch stats, recommendations, and Sonarr/Radarr control (p510)";
          };

          # *arr suite MCP on p510 (SSE via mcp-proxy). Sonarr/Radarr/Prowlarr/
          # Overseerr automation; NZBGeek is reached through Prowlarr.
          arr-suite = {
            type = "sse";
            url = "http://p510:3011/sse";
            description = "Sonarr/Radarr/Prowlarr/Overseerr automation; NZBGeek via Prowlarr (p510)";
          };

          # Audiobook MCP on p510 (SSE via mcp-proxy). AudioBookBay search/add
          # (torrent) + NZBGeek search/grab (Usenet) + Audiobookshelf library.
          audiobook = {
            type = "sse";
            url = "http://p510:3012/sse";
            description = "Audiobook acquisition: AudioBookBay + NZBGeek search/grab, Audiobookshelf library (p510)";
          };
        }
        # NotebookLM — research notebooks as tools. Gated because the package
        # only ships on the hosts that import profile.nix (p620, razer) while
        # this module is evaluated for every host.
        // (lib.optionalAttrs notebooklmEnabled {
          notebooklm = {
            type = "stdio";
            command = "${pkgs.customPkgs.notebooklm-mcp-cli}/bin/notebooklm-mcp";
            args = [ ];
            description = "Google NotebookLM: query notebooks, add sources, generate and download artifacts (unofficial; needs a one-time `nlm auth` per host)";
          };
        })
        # Obsidian MCP - conditional configuration based on implementation
        // (lib.optionalAttrs obsidianEnabled {
          "obsidian-rest" =
            if mcpCfg.obsidian.implementation == "zero-dependency"
            then {
              command = if pkgs ? obsidian-mcp then "${pkgs.obsidian-mcp}/bin/obsidian-mcp" else "${pkgs.writeShellScript "obsidian-mcp-placeholder" "echo 'Obsidian MCP not available'"}";
              args = [ mcpCfg.obsidian.vaultPath ];
              description = "Obsidian vault knowledge base (zero-dependency, read-only)";
            }
            else {
              command = "${mkWrapper "obsidian-mcp-rest-wrapper" ''
                export OBSIDIAN_API_KEY_FILE=${mcpCfg.obsidian.restApi.apiKeyFile}
                export OBSIDIAN_HOST=${mcpCfg.obsidian.restApi.host}
                export OBSIDIAN_PORT=${toString mcpCfg.obsidian.restApi.port}
                export VERIFY_SSL=${if mcpCfg.obsidian.restApi.verifySsl then "true" else "false"}
                ${if pkgs ? obsidian-mcp-rest then ''
                  exec ${pkgs.obsidian-mcp-rest}/bin/obsidian-mcp-rest "$@"
                '' else ''
                  echo "Obsidian MCP REST not available" >&2
                  exit 1
                ''}
              ''}";
              args = [ ];
              description = "Obsidian vault with full CRUD via REST API plugin - requires Local REST API plugin installed";
            };
        })
        # GitHub MCP server (if GitHub token available)
        // (lib.optionalAttrs (osConfig.age.secrets."api-github-token" or null != null) {
          github = {
            command = "${mkWrapper "github-mcp-wrapper" ''
              # github-mcp-server only reads GITHUB_PERSONAL_ACCESS_TOKEN (not
              # GITHUB_TOKEN_FILE) and needs the `stdio` subcommand to start.
              export GITHUB_PERSONAL_ACCESS_TOKEN="$(cat ${osConfig.age.secrets."api-github-token".path})"
              exec ${pkgs.github-mcp-server}/bin/github-mcp-server stdio "$@"
            ''}";
            args = [ ];
            description = "GitHub repository integration - PR automation, issue management, repository queries";
          };
        })
        # LinkedIn MCP server (if LinkedIn cookie available)
        // (lib.optionalAttrs linkedinEnabled {
          linkedin = {
            command = "${mkWrapper "linkedin-mcp-wrapper" ''
              export LINKEDIN_COOKIE_FILE=${lib.escapeShellArg (toString mcpCfg.linkedin.cookieFile)}
              exec ${pkgs.docker}/bin/docker run --rm -i \
                --read-only \
                --security-opt=no-new-privileges \
                --cap-drop=ALL \
                -e LINKEDIN_COOKIE="$(cat "$LINKEDIN_COOKIE_FILE")" \
                stickerdaniel/linkedin-mcp-server:latest "$@"
            ''}";
            args = [ ];
            description = "LinkedIn professional networking and job search";
          };
        })
        # WhatsApp MCP server
        // (lib.optionalAttrs whatsappEnabled {
          whatsapp = {
            command = "${mkWrapper "whatsapp-mcp-wrapper" ''
              # Ensure WhatsApp bridge service is running
              if ! systemctl is-active --quiet whatsapp-bridge; then
                echo "ERROR: WhatsApp bridge service is not running" >&2
                echo "Start service: systemctl start whatsapp-bridge" >&2
                echo "View QR code for authentication: journalctl -u whatsapp-bridge -f" >&2
                exit 1
              fi

              # Launch MCP server
              exec ${pkgs.customPkgs.whatsapp-mcp.whatsappMcpServer}/bin/whatsapp-mcp-server "$@"
            ''}";
            args = [ ];
            description = "WhatsApp messaging integration - AI-assisted WhatsApp send/receive, message history queries (requires bridge service + QR auth)";
          };
        })
        # Grafana MCP server (if enabled in servers configuration)
        // (lib.optionalAttrs (mcpCfg.servers.grafana or false) {
          grafana = {
            command = if pkgs ? mcp-grafana then "${pkgs.mcp-grafana}/bin/mcp-grafana" else "${pkgs.writeShellScript "grafana-mcp-placeholder" "echo 'Grafana MCP not available'"}";
            args = [
              "--url"
              "http://p620:3001" # P620 is the monitoring server
              "--token"
              "\${GRAFANA_API_TOKEN}"
            ];
            description = "Grafana dashboard and metrics integration - query monitoring data from P620";
          };
        });
    });
in
{
  config = lib.mkIf enabled {
    # Seed ~/.claude/settings.local.json from a Nix-rendered template
    # ONLY if the file is missing or a legacy nix-store symlink. After
    # that, Claude Code owns it (claude mcp add etc.). To resync to the
    # Nix-declared MCP set, delete the file and re-activate. See #398.
    home.activation.claudeMcpSettingsInit = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      target="$HOME/.claude/settings.local.json"
      mkdir -p "$HOME/.claude"

      if [ -L "$target" ]; then
        $DRY_RUN_CMD rm -f "$target"
      fi

      if [ ! -e "$target" ]; then
        $DRY_RUN_CMD install -m 0644 ${mcpSettingsTemplate} "$target"
        $DRY_RUN_CMD echo "Seeded $target from Nix template"
      fi
    '';

    # Reconcile the shared MCP servers into ~/.claude.json on every activation.
    #
    # This exists because the seed above no longer reaches Claude Code. It
    # writes ~/.claude/settings.local.json, and Claude Code reads its MCP
    # servers from ~/.claude.json -- a different file, one directory up. On
    # p620 the seeded file holds zero servers while ~/.claude.json holds
    # fifteen, so anything added to the Nix template alone lands nowhere.
    #
    # Merge rather than seed, because that file is Claude Code's: it rewrites
    # it constantly (accepted permissions, `claude mcp add`, caches). Adding
    # one key and leaving the rest untouched is the only safe edit. It is also
    # idempotent and self-healing -- if the entry is deleted or its URL drifts,
    # the next rebuild puts it back.
    #
    # Per-host on purpose: syncthing replicates ~/.claude/, and ~/.claude.json
    # sits beside that directory rather than inside it, so every host has to be
    # told separately. This is what does the telling.
    #
    # A server declared HERE follows a rebuild. A server declared only in the
    # seed template above does NOT: the seed is written once, when
    # ~/.claude/settings.local.json is missing (#398), and never re-read. That
    # cost us two changes that shipped inert before anyone noticed (#1928,
    # #1931) — the Nix attribute changed, CI was green, and the running system
    # kept the build it was first pointed at. If a server is built from this
    # repo, declare it here (#1933).
    #
    # Takes effect on the NEXT SESSION, not on the rebuild. Claude Code spawns
    # these processes at session start and holds their tool schemas for the
    # life of the session, so a running session keeps the old binary and the
    # old descriptions. Rebuild, then restart the session, THEN check. Judging
    # this from a still-running session is how it gets mistaken for inert.
    home.activation.claudeSharedMcpServers = lib.hm.dag.entryAfter [ "writeBoundary" "claudeMcpSettingsInit" ]
      (sharedMcpActivation + "\n: ${mcpRetireTest}\n");

    # Documentation file: Claude Code never reads it, never writes it,
    # so a nix-store symlink is fine.
    home.file.".claude/MCP-README.md".text = ''
      # Claude Code MCP Configuration

      As of issue #398 ~/.claude/settings.local.json is SEEDED ONCE from
      this Nix module and then owned by Claude Code (so `claude mcp add`
      and runtime permission prompts work). To resync to the Nix-declared
      MCP servers, delete the file and re-run `nixos-rebuild switch`.

      ## Configuration Location

      Source: ${config.home.homeDirectory}/.config/nixos/home/development/claude-code-mcp.nix
      Generated: ~/.claude/settings.local.json (seed-only after #398)

      ## Enabled MCP Servers

      ### Always Enabled

      #### Playwright
      - Browser automation using Playwright accessibility tree
      - NixOS-compatible browser paths configured
      - Supports web testing, form filling, and DOM interaction
      - Example: "Open browser to example.com and take a screenshot"

      #### BrowserMCP
      - Privacy-focused browser automation
      - Requires Chrome extension installation
      - AI-powered web automation

      #### Context7
      - Up-to-date library documentation
      - Prevents coding hallucinations with current documentation

      #### Sequential Thinking
      - Dynamic and reflective problem-solving
      - Breaks down complex problems into systematic steps
      - Example: "Think through the architecture for this feature step by step"

      #### Terraform
      - Infrastructure as Code support
      - Manage and query Terraform configurations

      ### Conditionally Enabled

      ${lib.optionalString obsidianEnabled ''
      #### Obsidian (${mcpCfg.obsidian.implementation})
      ${if mcpCfg.obsidian.implementation == "rest-api" then ''
      - Mode: REST API (full CRUD operations)
      - Plugin Required: Obsidian Local REST API
      - Host: ${mcpCfg.obsidian.restApi.host}
      - Port: ${toString mcpCfg.obsidian.restApi.port}
      - SSL Verification: ${if mcpCfg.obsidian.restApi.verifySsl then "Enabled" else "Disabled"}
      '' else ''
      - Mode: Zero-dependency (read-only)
      - Vault Path: ${mcpCfg.obsidian.vaultPath}
      - No plugin required
      ''}
      ''}

      ${lib.optionalString (osConfig.age.secrets."api-github-token" or null != null) ''
      #### GitHub
      - Repository integration
      - PR automation and issue management
      - Token loaded from: ${osConfig.age.secrets."api-github-token".path}
      ''}

      ${lib.optionalString linkedinEnabled ''
      #### LinkedIn
      - Professional networking and job search
      - Profile scraping and company research
      - Job searches with keyword/location filters
      - Note: Cookie expires ~30 days, requires periodic refresh
      ''}

      ${lib.optionalString whatsappEnabled ''
      #### WhatsApp
      - AI-assisted WhatsApp messaging
      - Send/receive messages via natural language
      - Query message history and conversations
      - Group chat support
      - Media file support${lib.optionalString mcpCfg.whatsapp.enableVoiceMessages " (voice messages enabled)"}
      - Requires: whatsapp-bridge service running
      - Authentication: QR code scan (expires ~20 days)
      - View QR: journalctl -u whatsapp-bridge -f
      ''}

      ${lib.optionalString (mcpCfg.servers.grafana or false) ''
      #### Grafana
      - Dashboard and metrics integration
      - Query monitoring data from P620 server
      - Requires GRAFANA_API_TOKEN environment variable
      ''}

      ## Resync after manual edits

      To replace whatever is currently at ~/.claude/settings.local.json
      with the Nix-declared baseline:

      ```
      rm ~/.claude/settings.local.json
      home-manager switch  # or nixos-rebuild switch
      ```

      ## Security Notes

      - API keys and tokens loaded at runtime (not in Nix store)
      - Secrets managed via agenix
      - Shell wrappers generated with proper paths
    '';
  };
}
