# Claude Code

## What it is

Claude Code is the Anthropic coding agent. In this repository it is usually the manager: the session the owner
drives, which writes the intent, spec and plan, reviews, commits and deploys. The modules do four things for it.

**Managed policy.** [`claude-code-managed.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix)
writes `/etc/claude-code/managed-settings.json`, the highest-precedence settings scope, which Claude Code never
writes back. It also writes `/etc/claude-code/CLAUDE.md` from
[`claude-code-managed-claude.md`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed-claude.md),
filling the role table and the routing text from `modules/programs/agent-team.nix`. The policy file holds the
artifact workflow, the team policy and the PARR working style; [Working with agents](working-with-agents.md)
explains them.

**Guards and hooks.** Each guard is a hook in the managed settings. A guard reads the text of the command, so it can
also fire on prose that contains the words it looks for. Write such prose to a file and pass the file.

| Guard | What it blocks |
| ----- | -------------- |
| `busAnnounceGuard` | A deploy, garbage collection, store optimise, service restart or reboot, until the agent has announced it on the agent bus. |
| `deployGuard` | A command that would activate a generation on p510, unless the owner has approved it. |
| `sharedCheckoutGuard` | A command that would change the branch checked out in the shared deploy checkout. |
| coder guard | For the `coder` subagent and for agent-mcp workers: staging, commits, deploys, restarts, store GC and power changes. The step goes back to the manager. |

Other hooks format every `.nix` file Claude Code edits (`formatOnEdit`), wake an agent when a bus message names it
(`busPeekWake`), publish the subagent count to herdr (`subagentMetadata`) and, where enabled, send notifications.
`baselineAllow` pre-approves read, build, test and format commands so that routine work does not prompt.

**Skills and commands.** Home Manager links skills into the agents' skill folders from
[`home/development/claude-code-skills/`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-skills/default.nix).
The directories there are `1password`, `agent-bus`, `artifact-workflow`, `ask-ollama-cloud`, `backstage-patterns`,
`cosmic-ui-design-skill`, `dns`, `fides`, `gog`, `handoff`, `linkedin-post`, `nixos-standards`, `notebooklm`,
`obsidian`, `reddit-post` and `second-opinion`. With `features.development.agentMcp` the agent-mcp package adds
`agent-mcp-delegate`, `agent-mcp-review` and `agent-mcp-configure`. Slash commands come from
[`home/development/claude-code-commands/`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/claude-code-commands/default.nix):
`/team`, `/agent-team`, `/crew`, `/blog` and `/dns`.

**Mods, curation and routing.**

- `claude-code-mods` installs plugins from `/etc/claude-code/plugins`: `fleet-guard` (managed scope: the bus band,
  `/announce`, commit and Home Manager guards) and `nix-flavour` (spinner words and a status line).
- `agentCuration` moves the agents listed in `disabledAgents` out of the user's agents folder on every activation.
- `claude-router` switches a repository between local Ollama, through the LiteLLM router, and cloud Anthropic, and
  installs the `apiKeyHelper` that picks the matching bearer key. See [Local models](local-models.md).

Login is by subscription only. No API key is exported into the environment (Issue #1831).

## Enable it

Hosts get the managed policy from the shared development profile, `hosts/common/nixos/dev-workstation.nix`, which p620
and razer import. p510 enables `modules.programs.claude-code-managed` in its own `configuration.nix` and does not
import the profile.

```nix
modules.programs = {
  claude-code-managed.enable = true;
  claude-code-mods.enable = true;
  claude-router-cli.enable = true;
};
```

Of the Home Manager pieces, `agentCuration` and `outputStyles` default to on and `lsp` to off; the skills and
commands are linked by the development profile. The flags are in the [reference](configuration.md#claude-code).

## Options

Every Claude Code option, with its default and source file, is in the
[Claude Code section of the configuration reference](configuration.md#claude-code). The agent-team switch and the
subagent count are under Delegation in the same page.

## Check it works

```bash
ls /etc/claude-code                                  # CLAUDE.md, managed-settings.json, hooks, commands
jq '.hooks | keys' /etc/claude-code/managed-settings.json
agent-team status                                    # agent-team: on or off
claude-router status                                 # which backend the current repository uses
```

Inside a session, `/status` shows which settings sources are active, and `/hooks` lists the registered hooks.
