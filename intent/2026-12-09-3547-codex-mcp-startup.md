---
status: approved
issue: 3547
author: olafkfreund
---

# Intent for restoring Codex MCP startup on p620

## Problem

Codex reports eight startup failures. Four launch commands reference missing Nix store binaries. AIFactory and TFactory
exit before initialization, Atlassian needs sign-in, and the configured BrowserOS endpoint refuses connections.

## Proposed outcome

- **O1.** A fresh Codex session on p620 initializes the NixOS, GitHub, AIFactory, TFactory and Atlassian MCP servers.
- **O2.** Codex skips startup for the optional fetch, git and BrowserOS registrations on p620.
- **O3.** The declaratively managed NixOS and GitHub launchers resolve to binaries retained by the active system
  generation after a rebuild.

## Affected users and systems

The Codex CLI and its MCP integrations on p620, including the NixOS flake that manages system packages.

## Constraints

Preserve existing runtime credential handling and working MCP registrations. Keep durable system configuration in the
flake. Verify the retained integrations in a fresh session after activation without requiring a destructive garbage
collection run. Atlassian sign-in may require the owner.

## Open questions

None.
