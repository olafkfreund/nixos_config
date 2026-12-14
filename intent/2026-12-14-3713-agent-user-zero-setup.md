---
status: approved
issue: 3713
author: olafkfreund
---

# Intent: the agent user with no manual setup, on every host

## Problem

The agent user (#3677) is the only enforced barrier between coding agents and the owner's private data.
Without it, every agent runs as `olafkfreund`, who has passwordless sudo and the Docker group. An agent that
ignores the rules, or is tricked by text in a file it reads, can then read `~/Documents` and the private
llm-index tier (`private.db`). Today only instructions stop it.

As built, the agent user needs manual work before anything runs:

- each CLI (Claude Code, Codex, agy) must be logged in again as `agent`;
- each repository needs its own clone under `/home/agent/src`, or the wrappers refuse with
  `agent-as: no clone named …`;
- herdr and hc team members refuse to start while it is on (#3695).

Until that is done, reviews, handoffs and agent-mcp runs fail (`auth_required`). On p620 this broke the owner's
most-used features, so it was switched off (#3712). It is also built for p620 only.

## Proposed outcome

- **O1.** With the feature on, a deploy leaves Claude Code, Codex, agy and agent-mcp working on each enabled host, in
  any repository the owner works in, with no owner step on that host or for that repository.
- **O2.** The boundary from #3677 still holds on each enabled host: an agent process cannot read `~/Documents` or
  `private.db*`, directly, through `sudo` or through the Docker socket.
- **O3.** The owner's daily workflow is unchanged: `ask`, `review` and `implement` runs, plan handoffs and
  second-opinion reviews, the agent bus, Nixi, and herdr and hc team members all work as they do with the feature off.
- **O4.** p620, razer and p510 can all enable it. p510 is deployed only with the owner's OK.
- **O5.** `docs/architecture/agent-user.md` records the decision: what the agent user protects, what it costs, the
  #3712 switch-off and why, and how to switch it on or off per host.
- **O6.** Switching it off stays a one-line change per host.

## Affected users and systems

- Hosts p620, razer and p510; the owner `olafkfreund` and the `agent` user.
- `modules/security/agent-user.nix`, the `claude`, `codex` and `agy` wrappers, agent-mcp children, the agy guard
  probe units, herdr and hc team members, Nixi, llm-index tiers, and the agent bus identity.
- agent-mcp (separate repository), if its runs need to know about the agent user.

## Constraints

- Must not weaken O2. A design that hands the agent a way back to the owner's uid (for example, the owner's tools
  running files the agent wrote) does not count. #3677 rejected a shared ACL write tree for this reason.
- Never put decrypted secrets in prompts or logs. Credentials stay in agenix or the CLIs' own stores.
- Subscription logins only, no API keys (#1831).
- #3677 and #3695 belong to another session's plan. This task builds on them and does not rewrite them silently.
- p510 builds and deploys need the owner's OK.

## Open questions

1. **Logins.** "No manual step" for logins has two forms:
   - the agent uses the owner's existing CLI logins, shared read-only with live refresh, with no step at all;
   - one enrolment per account (stored in agenix and reused on every host), done once and never per host.

   Sharing has a token-refresh race between the two users, and agy keeps its login in the desktop keyring.
   Recommended: the spec tests sharing for each CLI and falls back to one-time enrolment only where sharing
   cannot work.
2. **Where the agent works.** The agent needs to edit the repository the owner is in. Options:
   - an agent-owned worktree or clone made automatically on first use, with changes reaching the owner as a git
     branch;
   - the owner's checkout itself, which #3677 rejected.

   Recommended: automatic, agent-owned worktrees, with the branch fetched into the owner's checkout, because they
   keep O2.
3. **herdr and hc team members and Nixi.** Fold #3695 into this task, or keep it separate and leave them as they
   are (owner-run) when the feature is on? Recommended: keep them owner-run in this task and say so in the docs.
4. **Turning it back on.** Should p620 get it back first and the other hosts after a week of use, or should all
   three switch together? Recommended: p620 first.
