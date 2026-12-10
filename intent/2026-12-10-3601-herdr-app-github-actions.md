---
status: approved
issue: 3601
author: olafkfreund
---

# Intent: follow GitHub Actions workflow runs in the Herdr app

## Problem

The owner wants to watch GitHub Actions workflow runs, and how far along they are, from the Herdr app. Right now
that means switching to a browser or running `gh run watch` in a terminal. The app has a GitLab mod (`gitlab`, from
`olafkfreund/herdr-mods`) that shows a repository's pipelines, polls faster while one runs and notifies when one
the owner started finishes. GitHub has nothing like it, and most of the owner's repositories, this one included,
are on GitHub. The `issues` mod shows GitHub issues only.

The owner wants it on p620, razer and p510. herdr-app itself is not on p510 today: the package and its mod sync
(`programs.herdrSkill.enable`, `home/development/herdr-app.nix`) come from `Users/olafkfreund/profile.nix`, which
only p620 and razer import. p510 runs a desktop session (Omarchy) and has `gh`.

## Proposed outcome

- **O1.** In the Herdr app, a GitHub panel for the focused pane's repository lists the current branch's latest
  workflow runs and the repository's recent runs, each with workflow name, branch, status or conclusion, and age.
- **O2.** A running workflow shows its progress: its jobs with their state (queued, running, passed, failed),
  updated while it runs without the owner refreshing.
- **O3.** When a run on the owner's branch finishes, the app shows a notification with its result.
- **O4.** From a run the owner can open it in the browser and see the failed job's log tail, without leaving the
  app.
- **O5.** The mod is installed and works on p620, razer and p510; on p510 this includes the Herdr app itself.
- **O6.** The panel says plainly when there is nothing to show: not a GitHub repository, `gh` not logged in, or
  no workflow runs; it never shows a raw error alone.

## Affected users and systems

The owner, on p620, razer and p510. A new mod under `home/development/herdr-app/mods/`, listed in `ours` in
`home/development/herdr-app.nix`. For p510: `Users/olafkfreund/p510_home.nix` (or a shared file) to install
herdr-app and enable its mod sync there. `docs/applications/herdr.md`.

## Constraints

- Reads through `gh` and its existing login on each host (subscription login, no new token, no API key, #1831).
- Read-only by default: no re-run, cancel or approve actions in this task (they could be a follow-up).
- Polling stays light: slower while nothing runs or the panel is hidden, so `gh` API limits are not hit.
- p510 is never built or deployed without the owner's OK at that moment (the owner asked for p510 on 2026-12-10;
  the deploy still waits for a go).
- Mods run in the app's JS runtime (no Node APIs), as the existing mods do.
- The owner asked for agy and Codex to take part in reviews and implementation (2026-12-10).

## Open questions

1. Our own mod in this repository (`ours`), or a mod in `olafkfreund/herdr-mods` beside `gitlab`? Recommended:
   this repository, like `plan-progress`, so it ships and is reviewed with the hosts that use it.
2. p510: install herdr-app there by importing the herdr parts of `profile.nix`, or move the herdr-app package and
   `programs.herdrSkill.enable` into a small shared file all three hosts import? Recommended: the shared file, so
   `profile.nix`'s other contents do not reach p510.
