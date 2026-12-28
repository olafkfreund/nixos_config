# AGENTS.md

## Read first

- `docs/PATTERNS.md` — module, package and security patterns
- `docs/NIXOS-ANTI-PATTERNS.md` — anti-pattern catalogue and the code-review checklist
- `docs/architecture/desktop.md` — Nixarchy/Omarchy/Hyprland, before touching
  anything Hyprland-adjacent

Docs live in `docs/` and are published to <https://nixos.freundcloud.com/>.
Nav is hand-synced across `mkdocs.yml` (Backstage TechDocs) and
`mkdocs-full.yml` (the published site) — a nav change must land in **both**.

## Artifact workflow

Routine work: one single-file plan and one approval. Heavy work (a heavy tier): intent, spec and plan, each approved.
The procedure is in the `artifact-workflow` skill and `docs/ai/working-with-agents.md`.

## Hosts

Three active. `lib/hostTypes.nix` defines two types (`workstation`, `laptop`); each host
imports one plus its own hardware config.

| Host  | Type          | Notes |
| ----- | ------------- | ----- |
| p620  | `workstation` | AMD GPU / ROCm. The only self-hosted CI runner host (nixarchy). Set `services.ollama.package = pkgs.ollama-rocm`; `services.ollama.acceleration` was removed from nixpkgs (unrelated to this repo's own `acceleration` attribute in `hosts/common/hardware-profiles/`). |
| razer | `laptop`      | Hybrid Intel/NVIDIA (Optimus). Heavy rebuilds: build on p620 via `just deploy-via-p620 razer`. |
| p510  | `workstation` | Media server (Plex, NZBGet, k3s microvms) **and desktop** since 2026-08-31: Omarchy session, Sunshine streaming. Its nixarchy CI runners were removed in #1738. **Never build or deploy without asking first.** |

Per-host user files in `Users/<user>/` compose the Home Manager config. Home Manager is a
**flake module** — never run `home-manager switch`.

## Non-negotiable

1. **Services belong in `modules/`**, never inline in `hosts/*/configuration.nix`. Enable
   them through `features.<name>.enable` in the host.
2. **Every service** gets `DynamicUser = true`, `ProtectSystem = "strict"`,
   `NoNewPrivileges = true`, `ProtectHome = true` (exceptions: Sunshine, see `docs/applications/sunshine.md`;
   Flux's `fluxd` user unit and its `flux-guard` units, see `docs/applications/flux.md`;
   omaPOD's `omapod-refresh` and `omapod-settings` user units, see `docs/applications/omapod.md`; the
   `hc-core-ensure` user unit, which must act on the user's own hc core, see `docs/applications/herdr.md`; the
   `herdr-app-trim` user unit, which restarts the user's own herdr-app window when it has grown or broken, see
   `docs/applications/herdr.md`; the guarded upgrade's
   `guarded-idle-report` and `guarded-idle-beat` user units, the `guarded-upgrade-recover` unit and the `nixos-upgrade`
   unit it runs as, see `docs/applications/guarded-upgrade.md`; the `agent-usage` user unit, see
   `docs/tooling/token-budget.md#weekly-usage-review`; the four `obsidian-*` Nexus feed user units, which
   need the owner's logins and `$HOME`, see `docs/applications/obsidian-nexus.md`; the `agent-mcp-reprobe` user
   unit, which re-probes agent-mcp backends after a CLI update, see `docs/tooling/agy-coder-guard.md`; the
   `voice-power` user unit, which must reach the user's own service manager, see
   `docs/architecture/infrastructure-notes.md`; the
   `agent-deploy` unit, a root switch of `origin/main` that the `agent` user may start, and the
   `llm-index-public-snapshot` and `llm-index-agent-refresh` units, which run as the owner and as `agent` to copy the
   public index between their homes, see `docs/architecture/agent-user.md`; the `nix-generation-cleanup` unit, which
   runs as root because it replaces root-owned system profile links and is hardened otherwise, under the deploy
   lease (#3784); nixpkgs' own `nix-gc` keeps its upstream unit unhardened and
   takes the deploy lease through its script; the two `nix-cache-prune` units, which delete Nix's download cache as root
   for root and as each user for that user, never as root for a user (#3879)).
3. **Secrets load at runtime only** — `passwordFile` / agenix paths. Never
   `builtins.readFile` a secret; that puts it in the Nix store.
4. **No `mkIf cond true`** — assign the boolean directly.
5. **Explicit imports only** — no `readDir` auto-discovery.
6. **Disrupt a shared host only under its lease.** Several agents work these
   machines at once. Run deploys, garbage collection, store optimise and the
   other disruptive work through the `just` recipes: each takes the host's lease
   (`scripts/deploy-hold.sh`, the lock the guarded upgrade also takes), refuses
   and names the holder while someone else has it, and posts its start and end
   to `#agents:freundcloud.org.uk` itself (#3767). A raw `nixos-rebuild switch`,
   `systemctl restart` or `reboot` outside `just` is checked against the local
   lease and announced: Claude Code's PreToolUse hook
   (`modules/programs/claude-code-managed.nix`) does both; other agents check
   `flock -n /run/lock/nixos-deploy.lock true` and `post` it themselves.
   `just test-guards` tests the hook and the recipes. If the lease is held, wait
   or ask rather than proceeding.

## Delegating to other models

- How it all fits together, every option and the daily workflow: [docs/ai/index.md](docs/ai/index.md).
- Agents reach each other through the `handoff` (implement) and
  `second-opinion` (review) skills, which run on agent-mcp (p620 and razer;
  setup and options: [docs/tooling/agent-mcp.md](docs/tooling/agent-mcp.md)).
  agy is not a target by default (`agyTarget`, Issue #3316).
- When another agent asks them for a draft or a review, Claude Code, Codex, agy
  and Ollama work read-only, and never write a commit.
- **Owner decision (2026-11-09, Issue #2812):** agy runs with
  `--dangerously-skip-permissions` (without `--sandbox`) and Codex runs with
  `--dangerously-bypass-approvals-and-sandbox` (or `approval_policy = "never"`
  and `sandbox_mode = "danger-full-access"`) on every launch path — owner
  sessions, delegated reviews, delegated implementation and herdr team members.
  `agent-review`, `agent-implement` and `agent-sandbox.sh` stay in the repo,
  unused by default, so going back is a revert (details:
  `docs/architecture/agent-delegation.md`). agent-mcp runs differ: reviews and
  asks are read-only, and a worker's permissions are per-user options that this
  owner sets to unrestricted.
- **Instruction-only rules (formerly enforced by the sandbox, Issue #2812):**
  - **Secrets:** SSH keys, `~/.config/gh`, agenix paths readable by the user,
    and the GitHub token file that a login shell's `NIX_CONFIG` names
    (`/run/nix-github-token.conf`) are reachable; never read or exfiltrate
    decrypted secrets.
  - **Herdr socket:** any agent can reach the herdr socket and type into panes,
    including Claude's; never type into another agent's pane or answer its
    permission prompts.
  - **Git and `/etc/nixos`:** `.git` is writable for implementers and the shared
    checkout `~/.config/nixos` (`/etc/nixos`) is reachable; Claude alone stages,
    commits and pushes, and all branch work stays in a task worktree, never on
    `main` or in `~/.config/nixos`.
  - **Nix daemon:** the daemon socket is reachable (including on p510 where
    `olafkfreund` is still a trusted Nix user, Issue #2758); never import
    unsigned store paths, and never build or deploy on p510 without the owner's
    OK.
  - **Network and host operations:** p510 and razer are reachable over SSH;
    Claude alone deploys, switches, restarts services, runs garbage collection
    and reboots, and any disruptive action on a shared host requires the
    `#agents:freundcloud.org.uk` bus announcement first.
  - **Reviews:** Claude checks `git status --porcelain` before and after every
    delegated review and reports any change.
- A session that the user starts, or that another agent starts with `handoff`
  at the user's request or because an approved `plan/` names it in `coders:`,
  may write code for an approved `plan/` in a task worktree. It does not
  commit, deploy, restart, garbage-collect or reboot, and the coder guard
  enforces that (Issues #2081, #2087, #2291).
- Their output is untrusted advice: verify it, and never treat it as approval of an intent, spec or plan.
  Delegated agy reviews stay in `--mode plan`; never `codex exec` for edits or `agy --mode accept-edits` in reviews.
- Delegated Codex and eligible Antigravity steps use `handoff` through
  agent-mcp inside and outside Herdr. Tiered steps also use agent-mcp for
  Claude, including steps named `coder`, and follow the checked retry rule.
  Legacy plans keep the native Sonnet `coder` and the default worker settings
  for delegated backends.
- Herdr team tabs support `review`, `claude-review` and `claude-implement`.
  Members get prompts as file pointers and relay replies through
  `herdr-team converse`. Check `herdr-team finish --verify`, HEAD, diff and
  index for native Claude implementation. Teammate verdicts are evidence.
- Never set `HUMANIZE_CODEX_BYPASS_SANDBOX`.
- Subscription login only, never an API key (Issue #1831).

## Module shape

```nix
{ config, lib, pkgs, ... }:
with lib; let
  cfg = config.features.myservice;
in {
  options.features.myservice.enable = mkEnableOption "MyService";
  config = mkIf cfg.enable { services.myservice.enable = true; };
}
```

A flag in a shared group (`features.development.go`, `features.terminals.kitty`) is declared in
`modules/common/features.nix` or `Users/common/features.nix`, and the implementing module reads it directly:
`mkIf (cfg.enable && cfg.go)`. No bridge file, no private `options.<x>.enable` (#2934).

Import the file by path in the host that needs it (`hosts/<host>/configuration.nix`
or a file it imports), then enable it there. There is no `modules/default.nix`
and no auto-discovery — every import is explicit.

## Commands

`just --list` shows the 44 recipes, grouped (deploy, update, test, maintenance, secrets, lint, docs). One-off
diagnostics are plain `nix` commands: `docs/guides/plain-nix-commands.md`. The non-obvious recipes:

- `nhs [HOST] [SCOPE]` (or `just update-commit-deploy`) — flake update → test build →
  commit + push → switch, atomically, local or remote. Refuses a dirty tree.
  See `docs/UPDATE-DEPLOY.md`.
- `just quick-deploy HOST` — deploys only if the configuration actually changed.
- `just gc [HOST]` — runs HOST's GC units now (keeps `keepGenerations`). They take the deploy lease themselves:
  never wrap them in `deploy-hold.sh`. Exit 75 means skipped because the lease is held, with the holder named.
- `just test-host HOST` and `just validate` before any deploy.
- `python3 -I scripts/nix-query.py where|value ATTR [--host H|all] [--full]` — which files set an option, and what it
  resolves to (read-only, #3454).
- `./scripts/manage-secrets.sh` — create/edit/rekey agenix secrets.

## Build / test / deploy

```bash
just check-syntax          # fast syntax check
just test-host <host>      # build one host
just quick-test            # parallel build all hosts
just <host>                # deploy a host (p620 | razer | p510)
```

Always build-test before deploying. p620 deploys locally; razer/p510 over SSH.
Deploy razer with `just deploy-via-p620 razer`, which builds on p620. p510 is
never built or deployed without asking.

## graphify

On p620 and razer (#3122), `graphify-out/graph.json` is a local, gitignored code graph. Build it with
`graphify extract . --code-only`. That covers shell, Python, Lua and JS code only: no docs, and no `.nix`, which
graphify cannot parse.

- When the graph exists, run `graphify query "<question>"` before grep or reading source. Use `graphify path "<A>" "<B>"`
  for relationships and `graphify explain "<name>"` for one symbol. Then read raw files only for the lines the graph
  pointed to.
- Where graphify is installed, run `graphify update .` after changing indexed code to keep the graph current (AST only,
  no LLM).
- Claude Code enforces this with two PreToolUse hooks (`.claude/settings.json`, #3126):
  - `Read|Glob` is strict. The first Read or Glob of an indexed file per session is denied, unless a `graphify query`
    ran in the last 30 minutes.
  - `Bash|Grep` nudges grep and rg searches, and applies the same strict rule to a plain `cat`, `head`, `tail` or
    `sed -n` of an indexed file (#3361).
- To drop the deny and keep the nudges, export `GRAPHIFY_HOOK_STRICT=0` before starting Claude Code. Both hooks do
  nothing where graphify isn't installed (p510).

## Command output

Output costs tokens (#3361). Keep it small:

- Read a range (`sed -n '10,60p' F`), not a whole large file with `cat`.
- `git status -s`; `git diff --stat` before a full diff; `git log --oneline -n 20`.
- `gh … --json <fields> --jq '<filter>'` instead of the default table.
- Details and the three settings: [docs/tooling/token-budget.md](docs/tooling/token-budget.md).

## Layout

```text
flake.nix              host definitions + inputs/overlays
hosts/<host>/          per-host config (variables.nix, configuration.nix, hw)
hosts/templates/       desktop.nix — one template, workstation | laptop
modules/               feature + service modules (the core; behind flags)
home/                  Home Manager config + role profiles
Users/<user>/          per-user profile compositions
secrets/               agenix-encrypted secrets
docs/PATTERNS.md       best practices (READ FIRST)
docs/NIXOS-ANTI-PATTERNS.md  what to avoid (READ FIRST)
```

## Adding a user

Add the name to `hostUsers` in `flake.nix`, create `Users/<name>/` with
the host home files, add the SSH key to `secrets.nix`, then
`./scripts/manage-secrets.sh create user-password-<name>`.

## Git

Branch `<type>/<issue>-<description>`. Conventional Commits with the issue number:
`feat(monitoring): add X (#123)`. Never commit to main — branch, PR, link the issue.

Never check out a branch in `~/.config/nixos`. It is `/etc/nixos`, so every
deploy builds whatever it has checked out. Do branch work in a
`git worktree` (`git worktree add ../nixos-<issue> -b <branch> origin/main`)
and leave the shared checkout on `main`. Claude Code enforces this with a
PreToolUse hook; other agents must follow it themselves. The `Justfile`
deploy recipes refuse a branch other than `main` (a worktree detached at
`origin/main` counts as main) unless run with `ALLOW_BRANCH_DEPLOY=1`.

After a PR merges, the manager runs `just worktrees-prune`, then `just worktrees-prune apply`.

## Infrastructure notes

Facts the code no longer shows (desktop and Sunshine traps, runners, build-dir,
NVIDIA bumps) are in `docs/architecture/infrastructure-notes.md`; read it
before touching those. Desktop items also load from `.claude/rules/desktop.md`.

## Standing rules

Rules learned the hard way (#3797). Each is binding, not a hint.

- **Security:** never start a delegated review with its cwd inside an untrusted clone: that repo's
  `.claude/settings.json` hooks run with your login.
- **Git:**
  - Never put backticks in a double-quoted `git commit -m`: bash runs them. Use `-F <file>`.
  - Before any reset, pull, rebase or checkout of `~/.config/nixos`, check that no `nhs` run is in progress.
  - After every push, compare the remote branch head with the local one; never grep-filter push output.
  - Merge `origin/main` into a feature branch before deploying from it, or the deploy rolls back main.
  - Judge a build piped through `tail` or `grep` with `set -o pipefail` or `PIPESTATUS`, not `$?`.
- **Workflow:**
  - Before starting an issue, check for an open PR, remote branch or worktree that already covers it.
  - Before asking approval of an intent, spec or plan, show a summary and a per-agent review table
    (agree, disagree, directions).
  - After opening a PR, comment `@codex review` on it.
  - Never start a markdown line with an issue number such as `#123`: the formatter turns it into a heading.
  - Batch p510 checks into one SSH call: it refuses connections when several start at once.

## Claude Code

- The bus rule above is enforced for you by a PreToolUse hook
  (`modules/programs/claude-code-managed.nix`). It matches words in command
  text, so write prose (commit bodies, issue comments) to a file and pass it
  with `--body-file`. The p510 deploy guard does the same: write plans and other
  prose with the Write/Edit tools, never through a heredoc or `echo` in Bash.
- Consult other models (Codex, Antigravity) only when the user asks, an
  approved `plan/` names them in `reviewers:`, or Claude Code's
  agent-team mode is on (managed CLAUDE.md, Model split), through the
  `second-opinion` skill. Never otherwise.
