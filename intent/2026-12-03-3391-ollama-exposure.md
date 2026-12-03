---
status: draft
issue: 3391
author: olafkfreund
---

# Intent: limit who can reach Ollama on p620

## Problem

Ollama on p620 has no authentication and is reachable by anything that can reach p620:

- it listens on `0.0.0.0:11434`;
- p620 runs with its firewall off (`networking.firewall.enable = lib.mkForce false`).

Anyone on the LAN, or on a network p620 joins, can use the GPU and pull or delete models. When the hosted-cloud key is
set, they can also use Ollama's cloud models on the owner's account.

Who calls it today (p620's Ollama request log, 30 days to 2026-12-03, 1,804 requests):

| Source | Requests | What |
| ------ | -------- | ---- |
| `172.18.0.2`, `172.18.0.3` | 931 | the `k3d-factory` cluster's nodes, on Docker bridge `172.18.0.0/16` |
| `127.0.0.1`, `::1` | 870 | tools on p620: LiteLLM, audiobook import, agent voice, Claude's Ollama MCP |
| anything else | 0 | no LAN or tailnet client in the window |

Two constraints come from the configuration:

- Clients configured as `http://p620:11434` reach p620 by its LAN address from p510: p510 resolves `p620` to
  `192.168.1.222`. These are p510's `meeting-transcribe` default and Claude's Ollama MCP on hosts without a local
  daemon. None of them called it in the window.
- The Ollama daemon itself connects out: model pulls (`ollama-model-loader`) and hosted cloud models. Whisper's fix
  (#3396) used a systemd address filter that applies in both directions, so the same filter would break these.

## Proposed outcome

- From p620's LAN address and any other network, port 11434 is refused.
- These keep working:
  - loopback;
  - the tailnet;
  - the `k3d-factory` cluster's Docker bridge;
  - Ollama's own outbound pulls and cloud requests.
- A check on p620 proves both: a LAN request is refused, and loopback, the k3d cluster and a model pull work.

## Affected users and systems

- p620: the Ollama service (`modules/services/ollama.nix`, `features.ollama-server`) and its network rules.
- Clients:
  - the `k3d-factory` cluster;
  - local tools on p620;
  - p510 and razer clients that use `http://p620:11434`.
- p510 runs the same module only if `features.ollama-server` is enabled there, which it is not today.

## Constraints

- Incoming filter only; outbound traffic from Ollama stays open.
- p620's firewall stays off (`mkForce false` is deliberate); the change must not turn it on.
- No authentication proxy in front of Ollama: its clients do not send credentials.
- p510 is not built or switched without the owner's OK.

## Open questions

- **p510's LAN path to `p620`.** Options:
  - allow p510's LAN address;
  - point p510's clients at p620's tailnet name;
  - leave them refused, since none called in 30 days.

  Recommendation: point them at the tailnet name, which keeps the LAN closed.
- **Docker bridge range.** Options:
  - allow only `k3d-factory`'s `172.18.0.0/16`;
  - allow all Docker bridges (`172.16.0.0/12`).

  Recommendation: only `172.18.0.0/16`, set per host, because a new bridge is a new exposure.
