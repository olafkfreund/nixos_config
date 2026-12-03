# Configuration reference

This page lists every option that configures AI models and agents in this repository, grouped by what it
configures. The modules are authoritative: the defaults below were read from the evaluated p620 configuration, and
every option links to the file that declares it. When this page and a module disagree, the module is right.

Options declared only in a module that p620 does not import are not in the tables. Each area says so where it
applies. Secrets are named, never shown: a `...File` option takes a runtime path, and the agenix secret behind it is
named in the host file, so no value enters the Nix store.

For what each component is and how to check it, see the [overview](index.md).

## Claude Code

The managed settings, the guards and hooks they install, the mods, the router and the Home Manager pieces that curate
Claude Code. A guard matches the text of the command, so it also fires on prose that contains the words; write that
prose to a file.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `features.ai.claude-desktop` | `true` | Install the Claude Desktop GUI application. | [modules/common/features.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/common/features.nix) |
| `features.claude-hooks.enable` | `false` | Desktop notification hooks for Claude Code. | [modules/development/claude-hooks.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/development/claude-hooks.nix) |
| `features.claude-hooks.enablePermissionNotifications` | `true` | Notify when Claude needs a permission. | [modules/development/claude-hooks.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/development/claude-hooks.nix) |
| `features.claude-hooks.enableReadyNotifications` | `true` | Notify when Claude is ready for input. | [modules/development/claude-hooks.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/development/claude-hooks.nix) |
| `features.claudeSwarmReaper.dryRun` | `true` | Log what would be killed and kill nothing. | [modules/programs/claude-swarm-reaper.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-swarm-reaper.nix) |
| `features.claudeSwarmReaper.enable` | `false` | Reap orphaned and idle Claude Code swarm tmux servers. | [modules/programs/claude-swarm-reaper.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-swarm-reaper.nix) |
| `features.claudeSwarmReaper.idleMinutes` | `10` | Minutes a teammate may sit idle before its pane is killed. | [modules/programs/claude-swarm-reaper.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-swarm-reaper.nix) |
| `features.claudeSwarmReaper.intervalMinutes` | `2` | How often the reaper runs, in minutes. | [modules/programs/claude-swarm-reaper.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-swarm-reaper.nix) |
| `modules.programs.claude-code-managed.baselineAllow.enable` | `true` | Auto-approve a curated list of safe read, build, test and format commands. Deploys, `git commit`, `git push`, `sudo` and `rm` still prompt. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.busAnnounceGuard.enable` | `true` | PreToolUse guard: deny a deploy, garbage collection, store optimise, service restart or reboot until the agent has announced it on the bus. The text `AGENT_BUS_ANNOUNCED=1` in the command lifts it. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.busPeekWake.enable` | `true` | Stop hook: wake an agent at the end of its turn when a bus message names it. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.deployGuard.enable` | `true` | PreToolUse guard: deny a command that would activate a generation on p510. The text `P510_DEPLOY_APPROVED=1` in the command asserts the owner's approval. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.enable` | `false` | Write the read-only managed settings in `/etc/claude-code`: the highest-precedence scope, which Claude Code never writes back. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.extraHooks` | `{ }` | Hooks that other modules add per event, concatenated into the managed `hooks` setting. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.formatOnEdit.enable` | `true` | PostToolUse hook: format every `.nix` file Claude Code edits with the repository's formatter. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.desktopToasts` | `true` | Send a desktop notification for Notification events. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.enable` | `false` | Notification, Stop and SubagentStop hooks that run `claude-notify`. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.events.notification` | `true` | Fire `claude-notify` when Claude wants attention, for example waiting on a permission. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.events.stop` | `true` | Fire `claude-notify` at the end of every turn, subject to the rate limit. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.events.subagentStop` | `true` | Fire `claude-notify` when a spawned subagent finishes, subject to the rate limit. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.rateLimitSeconds` | `10` | Seconds within which a repeated Stop or SubagentStop event is dropped. Notification events are never limited. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.terminalBell` | `true` | Ring the terminal bell in Claude's own pane so tmux can flag its window. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.notifications.tmuxPopups` | `true` | Show a tmux popup for Notification events and a status flash for Stop events. Does nothing outside tmux. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.parrProtocol.enable` | `true` | Inject the PARR (Plan, Act, Reflect, Revise) reminder on every prompt. The hosts here turn it off because PARR is in the managed CLAUDE.md. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.settings` | `{ }` | Extra settings merged into the managed settings file. Anything set here cannot be changed from the CLI or UI. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.sharedCheckoutGuard.enable` | `true` | PreToolUse guard: deny a command that would change the branch checked out in the shared deploy checkout. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.tmuxCcm.enable` | `true` | Render the tmux-ccm (Claude Code Monitor) lifecycle hooks into managed scope. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.tmuxCcm.package` | `pkgs.customPkgs.tmux-ccm` | Package that provides the tmux-ccm hook scripts. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-mods.enable` | `false` | Install the Claude Code mods plugin directory under `/etc/claude-code/plugins`. | [modules/programs/claude-code-mods.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-mods.nix) |
| `modules.programs.claude-code-mods.fleetGuard.enable` | `true` | Load the fleet-guard plugin from managed settings. It needs `claude-code-managed` and guards the bus band, `/announce`, commits and Home Manager. | [modules/programs/claude-code-mods.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-mods.nix) |
| `modules.programs.claude-code-mods.nixFlavour.enable` | `true` | Point `CLAUDE_CODE_PLUGIN_DIRS` at the nix-flavour plugin: NixOS spinner words and a host, generation and theme status line. | [modules/programs/claude-code-mods.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-mods.nix) |
| `modules.programs.claude-router-cli.enable` | `false` | Install the `claude-router` CLI and the `apiKeyHelper` that switches Claude Code between local Ollama and cloud Anthropic. | [modules/programs/claude-router-cli.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-router-cli.nix) |
| `modules.programs.claude-router-cli.routerHostKey` | `"api-router-p620"` | Name of the agenix secret provisioned for this host's router bearer key. The `claude-router-key` helper reads that secret's runtime path (`/run/agenix/<this name>` by default). | [modules/programs/claude-router-cli.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-router-cli.nix) |
| `programs.claude-powerline.enable` | `false` | Claude Code status line, coloured from the active base16 scheme. | [home/development/claude-powerline.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-powerline.nix) |
| `programs.claudeCode.agentCuration.disabledAgents` | `[ "business-analyst" "content-marketer" "customer-support" "legal-advisor" "payment-integration" "quant-analyst" "risk-manager" "sales-automator" "c-pro" "cpp-pro" "csharp-pro" "elixir-pro" "java-pro" "php-pro" "scala-pro" "ios-developer" "mobile-developer" "unity-developer" "minecraft-bukkit-pro" "api-documenter" "data-engineer" "data-scientist" "ml-engineer" "mlops-engineer" "graphql-architect" "legacy-modernizer" "frontend-developer" "ui-ux-designer" ]` | Agent names, without the .md suffix, that activation moves into a disabled folder. The agents folder itself stays synced and mutable. | [home/development/claude-code-agents.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-agents.nix) |
| `programs.claudeCode.agentCuration.enable` | `true` | Keep the listed agents out of the user's Claude agents directory on every activation, so Claude Code does not offer them. | [home/development/claude-code-agents.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-agents.nix) |
| `programs.claudeCode.enable` | `false` | Zsh helper functions that send a question to Claude Code and show the answer in a terminal window. | [home/shell/claude-integration.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/shell/claude-integration.nix) |
| `programs.claudeCode.keybindings` | `{ complete = { altKey = "^X^C"; key = "\\ec"; }; help = { altKey = "^X^H"; key = "\\eh"; }; }` | Zsh key sequences (and fallbacks) bound to the helper's complete and help functions. | [home/shell/claude-integration.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/shell/claude-integration.nix) |
| `programs.claudeCode.lsp.customMarketplacePath` | `"${config.home.homeDirectory}/.claude/plugins/custom-marketplace"` | Where the local plugin marketplace lives. The default is under the user's home directory (`config.home.homeDirectory`). | [home/development/claude-code-lsp.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-lsp.nix) |
| `programs.claudeCode.lsp.enable` | `false` | Configure the Claude Code LSP plugin and its local marketplace. | [home/development/claude-code-lsp.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-lsp.nix) |
| `programs.claudeCode.lsp.enableNixLsp` | `true` | Add the Nix language server plugin to that marketplace. | [home/development/claude-code-lsp.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-lsp.nix) |
| `programs.claudeCode.model` | `"claude-4-sonnet-20250522"` | Model the zsh helper functions ask for. | [home/shell/claude-integration.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/shell/claude-integration.nix) |
| `programs.claudeCode.outputStyles.enable` | `true` | Install the declarative output styles `nix-architect` and `security-auditor`. | [home/development/claude-code-output-styles.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-output-styles.nix) |
| `programs.claudeCode.tempDir` | `"/tmp"` | Directory where the zsh helpers write their temporary answer files. | [home/shell/claude-integration.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/shell/claude-integration.nix) |
| `programs.claudeCode.terminals` | `{ foot = "/nix/store/33xwgy70q32b8aqj3xizi1nfvg1ww3kf-foot-1.28.0/bin/foot"; kitty = "/nix/store/bds7hfsvbxzmwmx55x9ndnsgnqvi7yc3-kitty-0.51.1/bin/kitty"; }` | Terminal emulators the helper can open to show a help answer, with their binaries. | [home/shell/claude-integration.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/shell/claude-integration.nix) |

Example, from [`hosts/common/nixos/dev-workstation.nix`](https://github.com/olafkfreund/nixos_config/blob/main/hosts/common/nixos/dev-workstation.nix):

```nix
      claude-code-managed = {
        enable = true;
        parrProtocol.enable = false;
        # tmux-ccm handles notifications, so the unthrottled hooks stay off.
        notifications.enable = false;
        subagentMetadata.codex = true;
      };
      claude-code-mods.enable = true;
      claude-router-cli.enable = true;
```

## Codex

Codex manages its own `config.toml`, so the module installs the package, a helper script and aliases and generates no
configuration file. Login is by ChatGPT subscription only.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `programs.codex-cli.apiKeyFile` | `null` | File whose content is exported as `OPENAI_API_KEY`. Leave it unset: login is by ChatGPT subscription only (Issue #1831). | [home/development/codex-cli/module.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/codex-cli/module.nix) |
| `programs.codex-cli.enable` | `false` | Install the Codex CLI and its `codex-project` helper script. | [home/development/codex-cli/module.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/codex-cli/module.nix) |
| `programs.codex-cli.package` | `<derivation codex-bin-0.173.0>` | The Codex package. The overlay supplies the upstream release binary. | [home/development/codex-cli/module.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/codex-cli/module.nix) |
| `programs.codex-cli.shellAliases` | `{ ai-code = "codex"; openai-codex = "codex"; }` | Shell aliases added to bash, zsh and fish when that shell is enabled. | [home/development/codex-cli/module.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/codex-cli/module.nix) |

Example, from [`home/development/codex-cli.nix`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/codex-cli.nix):

```nix
  programs.codex-cli = {
    enable = true;
    shellAliases = {
      cx = "codex";
      codex-manager = "codex -p manager";
    };
  };
```

## agy and Gemini

The Antigravity CLI and its configuration bridge, plus the provider layer that holds the Gemini, OpenAI and Anthropic
provider options. Antigravity itself is login-only: no API key is declared here.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `ai.providers.anthropic.defaultModel` | `"claude-sonnet-4-6"` | Model used for this provider by default. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.anthropic.enable` | `false` | Enable the Anthropic provider. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.anthropic.enabled` | `false` | Internal flag the providers module sets from `enable`; do not set it. | [modules/ai/providers/anthropic.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/anthropic.nix) |
| `ai.providers.anthropic.models` | `[ "claude-sonnet-4-6" "claude-haiku-4-5-20251001" "claude-opus-4-6" ]` | Models this provider offers. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.anthropic.priority` | `2` | Fallback order; 1 is tried first. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.costOptimization` | `false` | Written to `/etc/ai-providers.json`. `ai-cli` does no cost-based selection. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.defaultProvider` | `"anthropic"` | Written to the config file and used as `AI_DEFAULT_PROVIDER`'s fallback. A plain `ai-cli` request still tries enabled providers by priority; name one with `--provider`. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.enable` | `false` | Enable the provider layer: provider packages, the unified client and fallback. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.enableFallback` | `true` | Written to the config file, but `ai-cli` does not read it: the client moves to the next provider only when run with `--fallback`. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.gemini.defaultModel` | `"gemini-2.5-flash"` | Model used for this provider by default. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.gemini.enable` | `false` | Enable the Gemini provider. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.gemini.enabled` | `false` | Internal flag the providers module sets from `enable`; do not set it. | [modules/ai/providers/gemini.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/gemini.nix) |
| `ai.providers.gemini.models` | `[ "gemini-2.5-pro" "gemini-2.5-flash" "gemini-2.0-flash" ]` | Models this provider offers. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.gemini.priority` | `3` | Fallback order; 1 is tried first. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.maxRetries` | `3` | Written to the config file and read by `ai-cli`: attempts per provider before it gives up or, with `--fallback`, tries the next one. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.openai.defaultModel` | `"gpt-4o-mini"` | Model used for this provider by default. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.openai.enable` | `false` | Enable the OpenAI provider. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.openai.enabled` | `false` | Internal flag the providers module sets from `enable`; do not set it. | [modules/ai/providers/openai.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/openai.nix) |
| `ai.providers.openai.models` | `[ "gpt-4o" "gpt-4o-mini" "gpt-3.5-turbo" ]` | Models this provider offers. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.openai.priority` | `1` | Fallback order; 1 is tried first. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.timeout` | `30` | Written to the config file. `ai-cli` uses 30 seconds unless run with `--timeout`. | [modules/ai/providers/default.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/default.nix) |
| `ai.providers.unifiedClient.enable` | `true` | Install the `ai-cli` wrapper that talks to every enabled provider. | [modules/ai/providers/unified-client.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/unified-client.nix) |
| `features.ai.antigravity-cli` | `false` | Install the Antigravity CLI (`agy`), wrapped for nix-ld, with an `ai` alias and a desktop entry. | [modules/common/features.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/common/features.nix) |
| `features.ai.enable` | `false` | Gates the AI tools that check it, such as the Antigravity CLI. It does not turn off the MCP servers: those follow `features.ai.mcp.enable` alone. | [modules/common/features.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/common/features.nix) |
| `programs.antigravityConfig.enable` | `true` | Manage the reproducible parts of agy's configuration under the Gemini folder; runtime state is left alone. | [home/development/antigravity-config.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/antigravity-config.nix) |
| `programs.antigravityConfig.secureGithubMcp` | `true` | Replace a plaintext-token GitHub MCP entry with a wrapper that reads the agenix token at run time. Does nothing when the secret is not decrypted. | [home/development/antigravity-config.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/antigravity-config.nix) |
| `programs.antigravityConfig.syncMcp` | `true` | Add a small set of secret-free MCP servers to agy's MCP file. Existing entries always win; nothing is removed. | [home/development/antigravity-config.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/antigravity-config.nix) |

Example, from [`hosts/templates/desktop.nix`](https://github.com/olafkfreund/nixos_config/blob/main/hosts/templates/desktop.nix):

```nix
      features.ai.enable = lib.mkDefault true;
      features.ai.antigravity-cli = lib.mkDefault true;
      features.ai.claude-desktop = lib.mkDefault true;
```

## Local models

Ollama serves the models, LiteLLM puts an Anthropic-style API in front of it and whisper.cpp transcribes speech.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `features.litellm-router.allowedSubnets` | `[ ]` | Extra CIDR ranges (for example `10.9.0.0/16`) the router answers, beyond loopback and the tailnet. | [modules/services/litellm-router.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/litellm-router.nix) |
| `features.litellm-router.enable` | `false` | Run the LiteLLM proxy in front of Ollama, with Anthropic-style model aliases for Claude Code. | [modules/services/litellm-router.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/litellm-router.nix) |
| `features.litellm-router.listenLanInterface` | `null` | LAN interface that also gets a firewall allow rule. Needs `allowedSubnets` (an assertion enforces it), because the unit's address filter answers only loopback, the tailnet and `allowedSubnets`, whatever the host firewall does. | [modules/services/litellm-router.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/litellm-router.nix) |
| `features.litellm-router.port` | `4000` | Port the proxy binds. The firewall opens it on the tailnet interface and the LAN interface below; the unit's address filter limits who is answered. | [modules/services/litellm-router.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/litellm-router.nix) |
| `features.ollama-server.allowedSubnets` | `[ ]` | Extra CIDR ranges (IPv4 or IPv6) that may reach port 11434, beyond loopback and the tailnet. `ollama-ingress-guard` refuses everything else. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.cloudApiKeyFile` | `null` | Runtime path of a file holding the Ollama cloud key. Read at service start; it never enters the Nix store. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.contextLength` | `null` | Value of `OLLAMA_CONTEXT_LENGTH`. Ollama's own default is small, whatever the model supports. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.enable` | `false` | Run Ollama as a coding-model server. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.gpuOverhead` | `null` | Bytes of VRAM per GPU to leave free; layers that do not fit run on the CPU. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.host` | `"127.0.0.1"` | Bind address of the HTTP API. It is not the access control: `ollama-ingress-guard` lets only loopback, the tailnet and `allowedSubnets` connect. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.keepAlive` | `"5m"` | Idle time after which a model is unloaded, so the GPU is free for desktop work. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.modelsDir` | `null` | Where model blobs are stored. When null, the NixOS default under `/var/lib/ollama` applies. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.onDemandModels` | `[ "gemma4:26b" ]` | Pulled at activation with `persistentModels`; kept as a separate list only for readability. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.origins` | `"*"` | Value of `OLLAMA_ORIGINS`: browser origins allowed by CORS. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.package` | `pkgs.ollama-rocm` | Ollama build. The ROCm build is for AMD GPUs; use the CUDA build on NVIDIA hosts. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.persistentModels` | `[ "qwen3.8:27b" ]` | Pulled by the model loader at activation, together with `onDemandModels`. It selects no default; the client names the model. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.ollama-server.rocrVisibleDevices` | `"0"` | ROCm device indices Ollama may use; the default is the first discrete GPU. | [modules/services/ollama.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| `features.whisper-server.allowedSubnets` | `[ ]` | Extra CIDR ranges (for example `10.9.0.0/16`) the server answers, beyond loopback and the tailnet. | [modules/services/whisper-server.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |
| `features.whisper-server.enable` | `false` | Run the whisper.cpp HTTP transcription server. | [modules/services/whisper-server.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |
| `features.whisper-server.model` | `"base.en"` | ggml model name; larger models are more accurate and slower. | [modules/services/whisper-server.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |
| `features.whisper-server.openFirewallOnTailscale` | `true` | Open the port on the tailscale0 interface only. | [modules/services/whisper-server.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |
| `features.whisper-server.port` | `9300` | TCP port of the inference endpoint. | [modules/services/whisper-server.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |
| `features.whisper-server.vulkan` | `false` | Use the Vulkan build on the GPU. Without device access it falls back to the CPU. | [modules/services/whisper-server.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |

Example, from [`hosts/p620/configuration.nix`](https://github.com/olafkfreund/nixos_config/blob/main/hosts/p620/configuration.nix):

```nix
  features.ollama-server = {
    enable = true;
    host = "0.0.0.0";
    modelsDir = "/mnt/data/ollama/models";
    persistentModels = [ "qwen3.8:27b" ];
  };

  features.whisper-server = {
    enable = true;
    model = "base.en";
    vulkan = true;
  };
```

## MCP

MCP servers that run on a desktop host. The arr-suite, audiobook and Plex servers
([arr-suite](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/arr-suite-mcp.nix),
[audiobook](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/audiobook-mcp.nix) and
[Plex](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/plex-mcp.nix)) are declared only for
p510, whose option tree this reference does not cover; read their options in the source.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `features.ai.mcp.enable` | `false` | Turn on the MCP server module. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.enableAll` | `false` | Fallback for servers without their own flag (`servers.<name>` not set). Servers with a declared flag (Obsidian, LinkedIn, WhatsApp, NotebookLM) keep their own setting. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.linkedin.cookieFile` | `config.age.secrets."api-linkedin-cookie".path` | Path to the `li_at` cookie file, read at run time. The Claude Desktop wrapper exports it quoted as `LINKEDIN_COOKIE_FILE`; the Claude Code wrapper is a seed Claude Code no longer reads (#3393). A `null` value fails an assertion while LinkedIn is enabled. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.linkedin.enable` | `false` | LinkedIn MCP server for networking and job search. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.notebooklm.enable` | `false` | Google NotebookLM MCP server. Enabled per host, because the package comes from the desktop user profile. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.enable` | `false` | Obsidian vault MCP server. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.implementation` | `"zero-dependency"` | `rest-api` uses the Local REST API plugin and can write; `zero-dependency` needs no plugin and is read-only. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.restApi.apiKeyFile` | `null` | Runtime path of the REST API key file; REST API mode only. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.restApi.host` | `"localhost"` | Host of the Obsidian REST API. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.restApi.port` | `27123` | Port of the Obsidian REST API. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.restApi.verifySsl` | `true` | Verify TLS certificates on HTTPS connections. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.obsidian.vaultPath` | `null` | Vault directory; `zero-dependency` mode only. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.servers` | `{ }` | Set of server names to switch on individually, each `true`. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.whatsapp.dataDir` | `"/var/lib/whatsapp-mcp"` | Where the bridge keeps its state: sets the unit's `WorkingDirectory` and `StateDirectory`, so it must be under `/var/lib/` (an assertion enforces it). The MCP server's reader does not follow it yet (#3392). | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.whatsapp.enable` | `false` | WhatsApp MCP server for assisted messaging. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `features.ai.mcp.whatsapp.enableVoiceMessages` | `false` | Add FFmpeg to convert voice messages to Ogg Opus. | [modules/ai/mcp-servers.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/mcp-servers.nix) |
| `services.rescreenshot-mcp.autoConfigureClaudeDesktop` | `true` | Add the server to Claude Desktop's configuration automatically. | [modules/services/rescreenshot-mcp.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/rescreenshot-mcp.nix) |
| `services.rescreenshot-mcp.enable` | `false` | Screenshot MCP server for Claude Desktop. | [modules/services/rescreenshot-mcp.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/rescreenshot-mcp.nix) |
| `services.rescreenshot-mcp.logLevel` | `"info"` | Log level: trace, debug, info, warn or error. | [modules/services/rescreenshot-mcp.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/rescreenshot-mcp.nix) |
| `services.rescreenshot-mcp.package` | `<derivation rescreenshot-mcp-0.6.0-unstable-2025-01-08>` | The rescreenshot-mcp package. | [modules/services/rescreenshot-mcp.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/rescreenshot-mcp.nix) |
| `services.rescreenshot-mcp.user` | `"olafkfreund"` | User whose Claude Desktop is configured. | [modules/services/rescreenshot-mcp.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/rescreenshot-mcp.nix) |

Example, from [`hosts/common/nixos/dev-workstation.nix`](https://github.com/olafkfreund/nixos_config/blob/main/hosts/common/nixos/dev-workstation.nix):

```nix
    ai.mcp = {
      enable = true;
      notebooklm.enable = true;
      obsidian = {
        enable = true;
        implementation = "rest-api";
        restApi.apiKeyFile = config.age.secrets."obsidian-api-key".path;
      };
    };
```

## Delegation

The options behind agent-mcp, herdr and the agent-team switch. The role map itself is not an option:
[`modules/programs/agent-team.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-team.nix)
declares none. It holds the role models, the worker tiers and `agyTarget` in a `let` block, and the managed policy and
agent-mcp's config are built from it. `agyTarget` is `true` in the module as it stands, so agy is an agent-mcp
backend; the [agy page](agy.md) says what that needs.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `features.development.agentMcp` | `false` | Install agent-mcp and register it in Claude Code, Codex and agy, so they can start each other (Issue #3316). | [Users/common/features.nix](https://github.com/olafkfreund/nixos_config/blob/main/Users/common/features.nix) |
| `features.development.agentMcpClaudeWorker` | `"acceptEdits"` | Permission mode of agent-mcp's Claude Code workers (`roles.worker.claude.permission_mode`). | [Users/common/features.nix](https://github.com/olafkfreund/nixos_config/blob/main/Users/common/features.nix) |
| `features.development.agentMcpCodexWorker` | `"workspace-write"` | Sandbox of agent-mcp's Codex workers (`roles.worker.codex.sandbox`). | [Users/common/features.nix](https://github.com/olafkfreund/nixos_config/blob/main/Users/common/features.nix) |
| `modules.programs.claude-code-managed.agentTeam.enable` | `true` | Install the `agent-team` switch and the per-prompt hook that reports `agent-team: on` or `off`. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.subagentMetadata.codex` | `false` | Do the same for Codex worker turns. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `modules.programs.claude-code-managed.subagentMetadata.enable` | `true` | Publish the live count of Claude Code subagents to herdr as a pane metadata token. | [modules/programs/claude-code-managed.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix) |
| `programs.herdrSkill.enable` | `false` | Install the herdr, hc and herdr-app skills for Claude Code and the agents skill folder. | [home/development/herdr.nix](https://github.com/olafkfreund/nixos_config/blob/main/home/development/herdr.nix) |

Example, from [`Users/olafkfreund/profile.nix`](https://github.com/olafkfreund/nixos_config/blob/main/Users/olafkfreund/profile.nix):

```nix
    development = {
      enable = true;
      agentMcp = true;
      # Unrestricted workers: owner decision (#2812).
      agentMcpClaudeWorker = "bypassPermissions";
      agentMcpCodexWorker = "danger-full-access";
    };
```

## Voice and usage

Spoken summaries of finished turns, and the weekly review of how agents were used.

| Option | Default | What it does | Source |
| ------ | ------- | ------------ | ------ |
| `features.agent-usage.enable` | `false` | Install `agent-usage`, the weekly review of agent sessions. | [modules/programs/agent-usage.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-usage.nix) |
| `features.agent-usage.timer` | `false` | Run the review every Monday morning from a user timer. | [modules/programs/agent-usage.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-usage.nix) |
| `features.agentVoice.agents.agy.enable` | `true` | Hook agy's Stop event in its hooks file. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.agents.claude.enable` | `true` | Hook Claude Code's Stop event. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.agents.codex.enable` | `true` | Hook Codex's Stop event through a managed hook. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.enable` | `false` | Spoken summaries when Claude Code, Codex or agy finishes a turn. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.microphoneGate.enable` | `true` | Stay silent while an application is capturing the microphone. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.microphoneGate.ignore` | `[ "Echo-Cancel Capture" "Echo-Cancel Sink" "parecord" ]` | Capture streams that do not count as a call. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.minTurnSeconds` | `60` | Turns shorter than this stay silent. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.moreKey` | `"SUPER + ALT + I"` | Hyprland key that speaks the long version of the last turn. Empty disables it. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.package` | `pkgs.customPkgs.agent-say.override { omarchyVoice = <omarchy-voice package>; }` | The `agent-say` package. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.speaker` | `"agent-say"` | Who speaks: `agent-say` itself, or Nixi, falling back to `agent-say` when Nixi is not running. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.startEnabled` | `true` | Speak by default; `agent-say off` mutes at run time. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.summary.backend` | `"ollama"` | What writes the summary: local `ollama`, or `claude`. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.summary.claudeModel` | `"haiku"` | Model used by the `claude` backend. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.summary.model` | `"qwen3:14b"` | Ollama model that writes the summary. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.summary.ollamaUrl` | `"http://127.0.0.1:11434"` | Ollama endpoint that writes the summary. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.toggleKey` | `"SUPER + SHIFT + ALT + V"` | Hyprland key that toggles speech. Empty disables it. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.voice.elevenLabsKeyFile` | `null` | Runtime path of the ElevenLabs key file. When set, the narrator uses ElevenLabs with that key. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |
| `features.agentVoice.voice.elevenLabsVoiceId` | `"pFZP5JQG7iQjIQuC4Bku"` | ElevenLabs voice used by the narrator. | [modules/programs/agent-voice.nix](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-voice.nix) |

Example, from [`hosts/common/nixos/dev-workstation.nix`](https://github.com/olafkfreund/nixos_config/blob/main/hosts/common/nixos/dev-workstation.nix):

```nix
    agentVoice = {
      enable = true;
      speaker = "nixi";
      voice.elevenLabsKeyFile = config.age.secrets."api-elevenlabs".path;
    };
```
