# AI and agents

This section explains how AI models and coding agents are configured and used in this NixOS flake: which
agents run on which host, how they hand work to each other, and which option changes what. It is written
for the owner and for anyone who wants to build something similar on NixOS.

The modules are authoritative. Every option on these pages links to the file that declares it, so when
a page and a module disagree, the module wins.

## How it fits together

One session leads each task: the **manager**, which is the session the owner drives. That can be Claude
Code, Codex or agy. The manager writes the intent, spec and plan, and it reviews, commits and deploys.
It hands well-specified steps to **workers** and asks **reviewers** for a read-only second opinion, both
through [agent-mcp](../tooling/agent-mcp.md). Agents leave notes and announce disruptive work on the
[agent bus](../applications/agent-bus.md), a Matrix room they all share.

```mermaid
flowchart LR
  owner([Owner]) --> manager[Manager session]
  manager -->|handoff| mcp[agent-mcp]
  manager -->|second opinion| mcp
  mcp --> workers[Workers]
  mcp --> reviewers[Reviewers]
  manager <--> bus[(Agent bus)]
  workers --> bus
  manager -.-> local[Local models: Ollama, whisper]
  manager -.-> tools[MCP servers]
```

Each role can be filled by any of the three providers. The role models are set in
[`modules/programs/agent-team.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-team.nix):

| Role | Claude Code | Codex | agy |
| ---- | ----------- | ----- | --- |
| Manager | opus (high) | gpt-6.2-astra (high) | gemini-4-neon (high) |
| Reviewer | opus (medium) | gpt-6.2-astra (medium) | gemini-4-neon (medium) |
| Worker | sonnet (medium) | gpt-6.2-sol (medium) | gemini-4-hydrogen (medium) |
| Explorer | haiku (low) | gpt-6-luna (low) | gemini-4-hydrogen (low) |

agy is a delegation target while `agyTarget = true` in that file. Reviews and asks run on any backend version.
Implementation runs are stricter: agent-mcp wants a passing `agent-mcp doctor --probe` for the installed version of the
backend, and agy also needs the owner's guard probe. See [agy coder guard](../tooling/agy-coder-guard.md). How a task
moves through intent, spec, plan, handoff and review is described in [Working with agents](working-with-agents.md).

## What runs where

What each host enables, from its evaluated configuration. A dash means the module is not imported on
that host.

| Piece | p620 | razer | p510 |
| ----- | ---- | ----- | ---- |
| Claude Code managed policy | on | on | on |
| Claude Code mods | on | on | off |
| claude-router CLI | on | on | off |
| Codex CLI | on | on | on |
| agy (Antigravity) config | on | on | on |
| agent-mcp | on | on | off |
| herdr agent skill | on | on | off |
| Desktop MCP servers (`features.ai.mcp`) | on | on | off |
| Media MCP services (Plex, arr-suite, audiobook) | — | — | on |
| Agent voice | on | on | — |
| Usage review (`agent-usage`, run by hand; weekly timer off) | on | — | — |
| Ollama | on | — | off |
| whisper server | on | — | — |
| LiteLLM router | off | — | — |

p620 is the workstation with the AMD GPU, so it runs the local models. razer is a laptop. p510 is a media
server and desktop, and it is never built or deployed without the owner's approval.

## Where it is configured

| Area | Page | Options |
| ---- | ---- | ------- |
| Claude Code: managed policy, hooks, skills, mods, router | [Claude Code](claude-code.md) | [reference](configuration.md#claude-code) |
| Codex | [Codex](codex.md) | [reference](configuration.md#codex) |
| agy and the Gemini provider | [agy and Gemini](agy.md) | [reference](configuration.md#agy-and-gemini) |
| Ollama, LiteLLM, whisper | [Local models](local-models.md) | [reference](configuration.md#local-models) |
| MCP servers | [MCP Servers guide](../MCP-GUIDE.md) | [reference](configuration.md#mcp) |
| agent-mcp, roles, herdr | [Working with agents](working-with-agents.md) | [reference](configuration.md#delegation) |
| Agent voice, usage review | [Token budget](../tooling/token-budget.md) | [reference](configuration.md#voice-and-usage) |

Every option, with its default and source, is in the [Configuration reference](configuration.md).

## Related pages

- [agent-mcp](../tooling/agent-mcp.md): cross-agent runs, handoff and review.
- [Agent bus](../applications/agent-bus.md): the shared Matrix room and its MCP server.
- [Herdr](../applications/herdr.md): the terminal multiplexer for coding agents.
- [Agent voice](../applications/agent-voice.md): spoken summaries of agent turns.
- [MCP Servers guide](../MCP-GUIDE.md): setting up and using MCP servers.
- [Token budget](../tooling/token-budget.md): command-output limits and the weekly usage review.
- [agy coder guard](../tooling/agy-coder-guard.md): the guard and probe for agy workers.
- [Nix LSP for agents](../tooling/nix-lsp-agents.md): nixd for coding agents.
- [Agent delegation (legacy sandbox)](../architecture/agent-delegation.md): the sandbox setup kept for a
  revert.
- [Ollama and LiteLLM design note](../plans/2026-05-22-ollama-p620-litellm-design.md): the local-model
  design.
