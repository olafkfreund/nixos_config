---
status: draft
issue: 3713
intent: intent/2026-12-14-3713-agent-user-zero-setup.md
---

# Spec: the agent user with no manual setup, on every host

## Design

This builds on `modules/security/agent-user.nix` (#3677) and keeps its boundary:

- the `agent` user, without sudo, Docker or the owner's groups;
- the owner's home stays `0700`;
- the `claude`, `codex` and `agy` wrappers (`agent-as` → `agent-enter`);
- `agent-deploy.service` for deploys of `main`.

It removes the four manual steps that broke it on 2026-12-14: logins, clones, the bus identity and per-host files.
It also adds a self-check, so a broken setup is reported instead of failing silently in someone's run.

### 1. Logins: one shared credential file per CLI

The agent uses the owner's existing subscription logins, not logins of its own. Each CLI's credential file moves
out of the owner's home into a shared directory, and both users' config points at that one file:

| CLI | File today | Shared file |
|---|---|---|
| Claude Code | `~/.claude/.credentials.json` | `/var/lib/agent-logins/claude/.credentials.json` |
| Codex | `~/.codex/auth.json` | `/var/lib/agent-logins/codex/auth.json` |
| agy | desktop keyring | `/var/lib/agent-logins/agy/` (agy's file token store) |

- `/var/lib/agent-logins` is owned by root, group `agent-logins` (the owner and `agent`), mode `2770`. The files
  are `0660`. No other user can read them.
- One file means one refresh-token chain. Two users refreshing at once is the same case as two owner sessions
  refreshing today, which the CLIs already handle.
- On first activation a root oneshot (`agent-logins-migrate`) moves each existing owner file into place and leaves
  a symlink behind. If the shared file already exists, it does nothing. No one logs in again.
- How each CLI is pointed at the file depends on how it writes it. Plan step 1 is a time-boxed check per CLI, with
  these fixed rules:
  1. If the CLI rewrites the file in place, or follows the symlink when it replaces it, use a symlink from each
     user's usual path.
  2. If it replaces the symlink with a regular file, use the CLI's own setting for the credential location
     (`CLAUDE_CONFIG_DIR` for a credentials-only directory, `CODEX_HOME` or Codex's
     `cli_auth_credentials_store`), set the same way for both users.
  3. agy keeps its login in the desktop keyring, which `agent` cannot reach. Use agy's file token store (the one
     it uses over ssh), forced the way the check finds. If agy has no supported way to force it, agy runs as the
     owner while the feature is on. That exception is listed in the docs and in the self-check output, and the
     owner decides on it before the plan is approved.

What this gives the agent: the tokens of the accounts it already uses, and nothing else. The same accounts are
used today, so the agent gains no new account access.

### 2. Clones: made automatically on first use

When `/home/agent/src/<name>` is missing, `agent-enter` makes it instead of refusing:

- The owner-side wrapper passes the checkout's `origin` URL along with the name. `agent-enter` accepts only
  `https://github.com/<owner>/<repo>(.git)` and `git@github.com:<owner>/<repo>(.git)`, rewritten to https.
- It clones as `agent` with the agent's GitHub token (`agent-github-token`, already deployed), then checks out the
  owner's current branch if that branch exists on `origin`, else the default branch.
- An existing clone whose `origin` names a different repository is refused, naming both. Two repositories with the
  same name never share a clone.
- A checkout without an `origin` is still refused, with a message that says why: the agent cannot read the
  owner's home and nothing can be fetched.
- A later start in an existing clone runs `git fetch origin` first, so the agent starts from the owner's pushed
  work.

The agent's work reaches the owner as pushed branches and pull requests, which is how sessions already work. The
owner's working tree is never written by the agent. The owner's uncommitted edits are not visible to agent
sessions.

### 3. Bus identity: enrolled automatically per host

The agent-bus login stops being a per-host agenix secret that the owner mints. A root oneshot
(`agent-bus-enrol`) runs on activation when `/var/lib/agent-bus/credentials` is missing:

- it enrols `@agent-agent-<host>` with the existing `matrix-registration-token`;
- it writes the login to that file, owned by `agent` with mode `0400`;
- it never runs as `agent`, so the agent itself still cannot enrol identities.

p620's existing `agent-bus.age` stays valid and is used when present.

### 4. Every host

- `Users/agent/p620_home.nix` becomes `Users/agent/home.nix`, which is host-agnostic.
- The module has no p620-only paths: `deploy.repo` and `deploy.host` already default per host.
- Each host enables the feature with its own line, `features.agentUser.enable = true;`, and turns it off with the
  same line. Rollout order: p620 first, then razer and p510 after a week without a regression. p510 is built and
  deployed only with the owner's OK.

### 5. Team members and Nixi stay owner-run

herdr and hc team members and Nixi's Claude run as the owner while the feature is on, as they do with it off.
`herdr-team up` stops refusing. Moving them to `agent` stays in #3695. The docs list them as the exceptions.

### 6. Self-check

`agent-user-selfcheck`, a oneshot run as `agent` after each activation and daily, checks the following and posts one
line to the agent bus:

- each CLI answers `--version`;
- each CLI reports logged in (`claude auth status`, `codex login status`, and agy's equivalent or a one-turn
  `ask`, capped to once per agy version);
- the shared credential files exist with the right owner and mode;
- the bus login works.

On failure it also opens one issue per host and failure, with the same de-duplication as `agy-guard-probe`, and
names the fix. It never prints a token.

### 7. Documentation

`docs/architecture/agent-user.md` gains a decision record:

- what the agent user protects, and what it does not;
- what it costs;
- why it was switched off on 2026-12-14 (#3714) and what changed so it could come back;
- what is automatic now;
- how to switch it on or off for one host;
- the exceptions: team members, Nixi, and agy if the check in section 1 fails.

What it does not protect: code the agent writes and the owner later runs. That is review, as it is today. The
agent also sees the shared login tokens.

## Alternatives rejected

- **A separate login per CLI for `agent`** (#3677 as built): the manual step the owner rejected.
- **Copying the owner's credential files to `agent`:** two refresh chains from one refresh token. The first
  refresh rotates the token, and reuse detection can log the owner out.
- **One long-lived token per account in agenix** (`claude setup-token` and the like): this needs a manual step per
  account and a yearly renewal, and Codex and agy have no equivalent. It is kept only as the fallback for a CLI
  that fails the check in section 1.
- **The agent writing in the owner's checkout:** the owner's tools would run agent-written hooks and `.envrc` files
  as the owner. This was rejected in #3677 and stays rejected.
- **Isolating only headless and agent-mcp runs, and leaving interactive sessions as the owner:** this breaks
  approved intent outcome O2, because an interactive agent session reads untrusted files too.
- **API keys:** not allowed (#1831).

## Risks

- **A CLI update changes how credentials are written.** The symlink is then replaced and the two users drift
  apart. The self-check catches it (logged out, or the file is no longer a symlink) and opens an issue the same
  day.
- **agy may have no forced file store.** agy then stays owner-run, which is the documented exception, and the owner
  decides before plan approval.
- **Workflow change.** Interactive sessions the owner starts run in the agent's clone:
  - they see the owner's pushed work, not unpushed edits;
  - they cannot `sudo`, and they deploy only `main`, through `agent-deploy`;
  - a deploy of a branch, or reading root-only logs, needs an owner command (`claude-owner` and the like).
- **Clone time and disk.** Each repository is cloned once per host. Large repositories take a while on first use.
- **Moving the credential files.** The migration is idempotent and leaves symlinks, and the rollback in the plan
  moves the files back. A failure in the middle leaves the owner's file in one of the two places, never deleted.
- **Hosts.** p620, then razer and p510. p510 needs the owner's OK for any build or deploy.

## Verification

- **O1.** On a host where the feature was just enabled, with no owner step:
  - `claude`, `codex` and `agy` each answer one prompt in a repository the agent had no clone of;
  - the clone appears under `/home/agent/src`;
  - `agent-mcp doctor --probe` is ok for all three;
  - an `ask`, a `review` and an `implement` succeed through agent-mcp;
  - the self-check posts ok.
- **O2.** As `agent`, these each fail with a permission error: reading `~/Documents`, reading `private.db`,
  `sudo -n true`, and `docker -H unix:///run/docker.sock ps`. `ps -o user=` during a run shows `agent`.
- **O3.** A plan handoff and a second-opinion review run end to end. Then:
  - the agent bus answers;
  - Nixi opens;
  - `herdr-team up` starts a member as the owner;
  - the owner's `ask` from the terminal works.
- **O4.** All three toplevels build. p620 and razer are deployed; p510 is deployed with the owner's OK. O1 and O2
  pass on each deployed host.
- **O5.** The doc has the decision record sections listed in Design section 7. The docs link check passes.
- **O6.** Setting the host line to `false` and deploying gives the CLIs back as the owner's, with the owner's
  logins still working. The credential symlinks stay valid, so no login is lost.
