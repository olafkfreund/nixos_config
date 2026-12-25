---
status: approved
issue: 3954
author: olafkfreund
---

# Intent: deploys stop writing the GitHub token to the system log

## Problem

Login shells and the update script put the GitHub token itself into the `NIX_CONFIG` environment variable, so that Nix
can download from GitHub without hitting the limit for anonymous users (#2773). During a deploy, `nh` passes that
variable on the `sudo` command line, and `sudo` writes its command line to the system log. The token is then readable in
plain text by anyone who can read the log.

On p620, 11 log lines from the last 14 days contain it, all with the same token. The latest are from 2026-12-25.

## Proposed outcome

- **O1.** After a deploy with `nh`, the system log contains no GitHub token.
- **O2.** `NIX_CONFIG` in a login shell and in the update script does not contain the token.
- **O3.** Nix still signs in to GitHub, so updating all flake inputs does not hit the anonymous limit.

## Affected users and systems

- `modules/secrets/api-keys.nix`, which sets the variable in login shells, and `scripts/update-commit-deploy.sh`, which
  sets it for a deploy.
- p620, razer and p510. Only p620's log was checked.
- Agent sessions started from a login shell, which inherit the variable.

## Constraints

- The token never enters the Nix store, and loads only at runtime.
- The user's Nix commands and root's Nix commands during a deploy both keep working.
- Existing tests that keep the token away from agents keep passing.
- p510 is neither built nor deployed without the owner's OK.
- `GITHUB_API_TOKEN` also holds the token in login shells. `sudo` does not log it, so it is out of scope here.

## Open questions

- The owner replaces the token on GitHub, because the old one stays in the logs. Before or after this fix? Recommended:
  revoke the old one now, and avoid `nh` deploys with the new one until the fix is live.
- Should the old log entries be deleted? Recommended: no. A revoked token is harmless, and the log cannot drop single
  lines, only whole periods.
