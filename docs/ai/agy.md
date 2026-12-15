# agy (Antigravity) and Gemini

## What it is

`agy` is the Google Antigravity CLI. It replaced the Gemini CLI, which Google retired on 2026-06-18. It reads the
same `GEMINI_API_KEY` and `GEMINI_MODEL` variables, but Antigravity itself is login-only: no API key is declared for
it here. The Gemini models are also available as a provider in the provider layer (`ai.providers.gemini`), next to
OpenAI and Anthropic.

Four pieces make up the setup:

- **The CLI.** [`modules/ai/antigravity-cli.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/antigravity-cli.nix)
  installs `agy`, wrapped so that non-Nix binaries still find the nix-ld loader inside agy's sandbox, adds an `ai`
  alias and a desktop entry.
- **The configuration bridge.** [`antigravity-config.nix`](https://github.com/olafkfreund/nixos_config/blob/main/home/development/antigravity-config.nix)
  makes the reproducible parts of agy's configuration declarative. Global rules come from the shared agent rules
  file. Agent-managed state, such as its memory file, credentials and history, is left alone. `syncMcp` adds a few
  secret-free MCP servers to agy's MCP file, including `agent-mcp`; a server that is already there always wins and
  nothing is removed. `secureGithubMcp` replaces a GitHub MCP entry that holds a plaintext token with a wrapper that
  reads the agenix secret `api-github-token` at run time.
- **The provider.** [`modules/ai/providers/gemini.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/ai/providers/gemini.nix)
  holds the internal flag of the Gemini provider; its model list, default model and priority are declared in
  `providers/default.nix`.
- **The guard.** agy runs with `--dangerously-skip-permissions` here (owner decision, Issue #2812), so a managed
  PreToolUse hook is what fences an agy worker. The bridge registers two entries in agy's hooks file: `coder-guard`,
  which acts only when agent-mcp sets `AGY_CODER=1`, and `host-guard`, which checks shell commands. Both are skipped
  on a host that lacks `/etc/antigravity/hooks`. What the guard allows and denies is in
  [agy coder guard](../tooling/agy-coder-guard.md).

`agyTarget`, in [`modules/programs/agent-team.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/programs/agent-team.nix),
decides whether agy is an agent-mcp backend, whether the routing text sends work to it and whether the worker-tier
table lists it; the role table always lists agy. The module
sets it to `true` at the time of writing, so agy has a model per role and `backends.agy.enabled` follows it. Some
older pages still describe it as off; the module is authoritative. Even with the target on, an agy implementation run
is refused until two checks pass for the installed agy version: `agy-guard-probe`, run by the owner in an agy
session, and `agent-mcp doctor --probe --backend agy`. A deploy that installs a new agy version runs both once by itself
([agy coder guard](../tooling/agy-coder-guard.md#after-an-update), #3440).

## Enable it

The CLI is behind two flags in `features.ai`. The desktop host template sets both with `mkDefault`:

```nix
features.ai.enable = lib.mkDefault true;
features.ai.antigravity-cli = lib.mkDefault true;
```

The configuration bridge, `programs.antigravityConfig`, defaults to on in Home Manager. The Gemini provider needs
`ai.providers.enable = true` and `ai.providers.gemini.enable = true`; p620 sets both.

## Options

The agy and Gemini options, with defaults and source files, are in the
[agy and Gemini section of the configuration reference](configuration.md#agy-and-gemini). `agyTarget` is not an
option; the reference describes it under Delegation.

## Check it works

```bash
agy --version
ls /etc/antigravity/hooks           # coder-guard and host-guard
agy-guard-probe                     # owner session only; records the probed version
journalctl --user -u agent-mcp-reprobe     # the automatic run after an update (agent-mcp #124)
agent-mcp doctor --probe --backend agy
```

If `agyTarget` is on and the probe has not passed, the agy route is unavailable and the step goes back to the manager.
