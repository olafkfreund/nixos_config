# The agent user

> **Status: off on every host** (owner decision, 2026-12-14). Claude Code, Codex, agy and agent-mcp run as the
> owner, with the owner's logins, in the owner's checkouts. Keeping the agents away from `~/Documents` and the
> private llm-index is left to the rules, as it was before #3677. See [Status and decision](#status-and-decision).

When it is on, Claude Code, Codex and agy run as their own user, `agent`, without sudo (Issue #3677). Their access
ends where the `agent` user's access ends; instructions alone no longer have to hold the boundary. The module is
`modules/security/agent-user.nix`, switched on with `features.agentUser.enable` in the host. It was built for p620.

## Status and decision

The agent user was switched on for p620 on 2026-12-14 (#3706, #3709), and off again the same day (#3714).

**What it protects.** With it on, an agent cannot read `~/Documents` or the private llm-index tier
(`private.db`): not directly, not through `sudo`, and not through the Docker socket. That holds even if a file the
agent reads tricks it into trying. With it off, only the rules (`~/.claude/CLAUDE.md` and the managed instructions)
keep agents away from that data.

**Why it is off.** Turning it on changed the owner's daily work:

- Each CLI needed a second login as `agent`. Until then every Claude Code, Codex, agy and agent-mcp run failed
  with `auth_required`.
- Each repository needed its own clone under `/home/agent/src`. Without one, a run failed with
  `agent-as: no clone named <repo>`.
- Sessions ran in the agent's clone, where they see only pushed work, and they cannot `sudo`. They can deploy only
  `main`, through `agent-deploy`.
- herdr and hc team members refused to start.

A redesign that would remove the manual steps (#3713) was considered and not built. The separation itself is what
changes the workflow, so no version of it leaves today's setup unchanged. The owner chose to keep today's setup.

## The trust boundary

`agent` is a normal user with its own home, `/home/agent`, and no `wheel`, `docker` or other privileged groups.

- The owner's home is not readable to it: `~/Documents` is `0700`, and so are the llm-index state, the shells'
  history and the credentials.
- `sudo -l -U agent` lists nothing. A polkit rule (`00-agent.rules`) answers NO to every action `agent` asks for,
  except starting `agent-deploy.service`.
- The owner's rootful Docker socket refuses `agent`. The agent has its own rootless Docker daemon (a user unit
  limited to `agent` with `ConditionUser`).
- The owner's agenix secrets stay with the owner. The agent gets only its own: `agent-github-token` (the existing
  GitHub token, readable by `agent` only) and `agent-bus` (its own Matrix login on the agent bus).

## Starting an agent

As the owner, `claude`, `codex` and `agy` are wrappers (`agent-as`). Each one starts the CLI as `agent` in the same
directory, with a fixed environment, through `agent-enter`. Nothing else changes for the owner: the commands, panes
and herdr integrations keep their names.

The real CLIs are guarded (`overlays/agent-guard.nix`). A guarded binary started by anyone but `agent` refuses with
exit 126 and names the command to use. Every start, allowed or refused, is logged:

```bash
journalctl -t agent-guard --since today
```

Each line carries the route it came by in `via=`: `owner` for the `-owner` commands, `nixi` for Nixi's Claude,
`activation` for Home Manager activations, and empty for the agent itself.

When the owner needs a CLI as themselves, there are three named escapes:

| Command | Use |
| ------- | --- |
| `claude-owner`, `codex-owner`, `agy-owner` | Run the CLI as the owner, for example to log in to the owner's account |
| Nixi's Claude card and WhatsApp companion | Run Claude as the owner until #3695 moves them; Codex is not offered in Nixi |
| Home Manager activations | Register MCP servers and plugins in the owner's config by store path |

The closure check (`checks/agent-user-closure.nix`) proves that p620 ships no unguarded copy of a CLI that the
owner could start by accident. The nixarchy microVM guests are exempt: their CLIs run inside the guest.

## The owner's one-time setup

After the first deploy, the owner logs each CLI in to the agent's account once, with the subscription login (never
an API key, Issue #1831):

```bash
sudo -u agent -i claude auth login
sudo -u agent -i codex login
sudo -u agent -i agy
```

Then they enrol the agent on the agent bus, from the worktree that has the script:

```bash
scripts/agent-bus-enrol.sh
```

It registers `agent-p620`, joins `#agents` and writes the login into `secrets/agent-bus.age`. Commit that file
and deploy again.

The agent clones `olafkfreund/nixos_config` into `/home/agent/src/nixos_config` as `agent`. It works there and in
worktrees under it, never in the owner's `~/.config/nixos`.

## Deploying from the agent

`agent` cannot run `nixos-rebuild`. It can start one unit, `agent-deploy.service`. That service takes no arguments:
it fetches `main` from the public repository, builds that commit and switches p620 to it. It refuses while a
guarded-upgrade runner drain is unfinished. A branch, a dirty tree or a local commit cannot reach the system this
way; the owner deploys anything else.

## The llm-index public tier

The agent's llm-index server reads a copy of the owner's public index only. `private.db` and `~/Documents` never
leave the owner's home.

- `llm-index-public-snapshot.service` runs as the owner every 30 minutes. It writes a consistent copy of
  `public.db` with `sqlite3 .backup` into `/var/lib/llm-index-public`, which only the `agent` group can read.
- On success it starts `llm-index-agent-refresh.service`. That runs as `agent` and restores the snapshot into the
  agent's own copy in place, so a server holding the copy open keeps working. When the copy is busy, it skips that
  round.

## What still runs as the owner

- herdr and hc team members (`herdr-team up` refuses while this is on); #3695 moves them.
- Nixi's Claude, as above.
- The owner's own sessions started with a `-owner` command.

## Switching it on or off

The switch is one line in the host's `configuration.nix`, then a deploy:

```nix
features.agentUser.enable = true; # or false
```

**On.** Before the agents work again, the owner must:

1. Do [the one-time setup](#the-owners-one-time-setup): log each CLI in as `agent`, and enrol the agent on the bus.
2. Clone every repository the agents work in, as `agent`:

   ```bash
   agent-as - git clone https://github.com/olafkfreund/<repo>
   ```

3. Run `agy-guard-probe` and `agent-mcp doctor --probe` as `agent`.

Until then, runs fail as described in [Status and decision](#status-and-decision). The `-owner` commands
(`claude-owner`, `codex-owner`, `agy-owner`) run a CLI as the owner in the meantime.

**Off.** The wrappers, the guard and the agent's units go away, and the CLIs run as the owner again, with the
owner's logins. After switching off:

- reconnect agent-mcp in each running session (`/mcp`), so it stops using the wrapped paths;
- `/home/agent` stays until it is deleted by hand, and `~/Documents` keeps mode `0700`;
- the switch may exit 4 because the agent's own user units (its rootless Docker and its Home Manager activation)
  stop. The owner's units are not affected; check with `systemctl --failed`.
