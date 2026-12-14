# The agent user

On p620, Claude Code, Codex and agy run as their own user, `agent`, without sudo (Issue #3677). Their access ends
where the `agent` user's access ends; instructions alone no longer have to hold the boundary. The module is
`modules/security/agent-user.nix`, switched on with `features.agentUser.enable` in the host. razer and p510 do not
enable it.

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

## Switching it off

Set `features.agentUser.enable = false` in the host and deploy. The wrappers, the guard and the agent's units go
away, and the CLIs run as the owner again. `/home/agent` stays until it is deleted by hand.
