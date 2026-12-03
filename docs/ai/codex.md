# Codex

## What it is

Codex is OpenAI's coding agent. Here it fills three roles besides being a manager of its own sessions: plan
reviewer, diff reviewer and worker. The reviewer and worker runs go through agent-mcp, the local MCP server that lets
the agents start each other. Inside herdr, Codex reviews go through `herdr-team ask` instead; those members run
unrestricted, so the manager checks the repository before and after. See [Working with
agents](working-with-agents.md). The role models are set in
[`modules/programs/agent-team.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-team.nix):
`gpt-6.2-astra` for the manager and reviewer roles, `gpt-6.2-sol` for the worker and `gpt-6-luna` for the explorer.

Login is by ChatGPT subscription only. No API key is used (Issue #1831): the helper script and the reviewer fallback
command unset the OpenAI, Gemini, Google and Anthropic key variables before they start Codex, and the review
fallback passes `forced_login_method=chatgpt`. Logins are per host.

Codex writes its own `config.toml`, so the module generates none.
[`codex-cli.nix`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/codex-cli.nix) adds what is
reproducible:

- the `manager` and `review` profile files, with the model and effort from the role map;
- the subagent limits (`max_threads`, `max_depth`) from the same file;
- a `PostToolUse` hook that formats every `.nix` file an edit touches;
- the `nixd` MCP server and the `agent-mcp` registration, added to `config.toml` on activation.

The managed guard is separate.
[`claude-code-managed.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/claude-code-managed.nix)
registers `/etc/codex/hooks/coder-guard` in `/etc/codex/requirements.toml`, where Codex trusts it by policy. The guard
acts only when agent-mcp sets `CODEX_CODER=1`, so a plain Codex session can still commit in other repositories.

Worker permissions are an owner decision (Issue #2812). `features.development.agentMcpCodexWorker` defaults to
`workspace-write`; the owner's profile sets `danger-full-access`. Reviews and questions stay read-only whatever it
says. The rules a worker must follow (never commit, deploy or restart; stay out of the shared checkout; ask before
touching p510) are instructions, not a sandbox, for that reason.

## Enable it

`home/development/codex-cli.nix` turns the module on for every Home Manager profile that imports the development
profile:

```nix
programs.codex-cli.enable = true;
```

To let Codex start and be started by other agents, enable agent-mcp with `features.development.agentMcp = true`;
the owner's profile does, and so do p620 and razer. See [Configuration reference](configuration.md#codex) for the
flags.

## Options

The four `programs.codex-cli` options, their defaults and their source are in the
[Codex section of the configuration reference](configuration.md#codex). The worker sandbox option is under
Delegation on the same page.

## Check it works

```bash
codex --version
codex login status        # signed in with ChatGPT
codex mcp get nixd        # the MCP server the module registers
agent-mcp doctor          # backends, versions and guard registration
```

`agent-mcp doctor --probe --backend codex` spends one model turn to test an installed version the first time.
