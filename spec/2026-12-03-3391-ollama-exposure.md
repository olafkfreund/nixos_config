---
status: approved
issue: 3391
intent: intent/2026-12-03-3391-ollama-exposure.md
---

# Spec: limit who can reach Ollama on p620

## Design

An incoming-only nftables filter for Ollama's port, owned by `modules/services/ollama.nix`. It is loaded by its own
systemd unit, not by `networking.nftables`, so p620's firewall and Docker's rules are untouched.

### The filter

A separate table, `inet ollama_guard`, with one base chain on the `input` hook (priority `filter`, policy `accept`).
Only packets to TCP port 11434 are judged:

```text
tcp dport 11434 ip  saddr 127.0.0.0/8                       accept
tcp dport 11434 ip6 saddr ::1                               accept
tcp dport 11434 ip  saddr 100.64.0.0/10                     accept   # tailnet
tcp dport 11434 ip6 saddr fd7a:115c:a1e0::/48               accept   # tailnet
tcp dport 11434 ip  saddr { <allowedSubnets, IPv4> }        accept
tcp dport 11434 ip6 saddr { <allowedSubnets, IPv6> }        accept
tcp dport 11434                                             reject with tcp reset
```

- **Incoming only:** an `input` hook never sees Ollama's outbound pulls or cloud requests. Their replies are not new
  connections to port 11434, so they are unaffected.
- **Source address, not interface:** this matches whisper's filter (#3396). A request from p620 to its own LAN
  address arrives with the LAN address as its source, so it is refused like any LAN client.
- **Rule placement:** a separate table runs alongside Docker's iptables rules and p620's disabled firewall. In
  netfilter, a packet passes only if every base chain on the hook accepts it, so this table can only refuse more; it
  never opens anything.
- **`reject with tcp reset`:** a refused client fails at once instead of hanging until its timeout.

### The unit

`ollama-ingress-guard.service`:

- **Lifecycle:**
  - a oneshot with `RemainAfterExit=true`;
  - `ExecStart` is `nft -f <generated file>`, which first deletes any old copy of the table, so a restart is
    idempotent;
  - `ExecStop` is `nft delete table inet ollama_guard`.
- **Ordering:** `ollama.service` `requires` the unit and is ordered after it. Ollama never listens without the filter;
  if the filter fails to load, Ollama does not start.
- **Hardening (AGENTS.md rule 2):**
  - `DynamicUser = true`, `ProtectSystem = "strict"`, `ProtectHome = true`, `NoNewPrivileges = true`;
  - `AmbientCapabilities` and `CapabilityBoundingSet` hold `CAP_NET_ADMIN` only;
  - `RestrictAddressFamilies = [ "AF_NETLINK" ]`.

  `nft` needs only netlink and `CAP_NET_ADMIN`.
- **Package:** `pkgs.nftables` is used by store path. Nothing is added to the system profile.

### Options

- New `features.ollama-server.allowedSubnets` (list of CIDR strings, default `[]`), with the same meaning as
  whisper's option: extra source ranges allowed past loopback and the tailnet. The module splits the IPv4 and IPv6
  entries itself.
- p620 sets `allowedSubnets = [ "172.18.0.0/16" ]`, the `k3d-factory` bridge, with a comment naming the cluster.
- The `host` option's description says the filter, not the bind address, decides who may connect.

### Clients

No client changes:

- p510 has no client of `p620:11434`: neither Claude's Ollama MCP nor `OLLAMA_ENDPOINT` is configured there, and
  `meeting-transcribe` is a razer client. The owner's decision to point p510 clients at the tailnet name has nothing to
  act on. Any future p510 client must use the tailnet, because p510 runs Tailscale with `--accept-dns=false` and
  resolves `p620` to the LAN.
- razer's `OLLAMA_ENDPOINT`, the meeting client and Claude's MCP resolve `p620` to `100.69.100.115` over MagicDNS, as
  the whisper rollout showed.

### Docs

The Ollama page in `docs/ai/` gains the filter, `allowedSubnets` and the test commands. The configuration table lists
the new option.

## Alternatives rejected

- **The systemd address filter (`IPAddressAllow`/`IPAddressDeny`) used for whisper.** It applies to traffic in both
  directions, so it would block Ollama's model pulls and cloud requests to public addresses.
- **Binding Ollama to the tailnet address.** Ollama binds one address, and the k3d cluster and loopback clients would
  lose it.
- **Turning on p620's firewall.** The intent keeps it off.
- **`networking.nftables.enable` with a declared table.** It switches the whole host to the nftables service, which
  flushes the ruleset on start by default and can remove Docker's rules.
- **An authentication proxy.** The clients send no credentials.
- **Allowing all Docker bridges (`172.16.0.0/12`).** The owner chose only `k3d-factory`'s bridge.

## Risks

- **k3d-factory loses Ollama** if its bridge changes subnet when the cluster is recreated. Its requests are then
  refused, which shows in its logs and in Ollama's request log. The fix is updating `allowedSubnets`.
- **A failed guard keeps Ollama down.** That is the safe direction; the unit's journal names the cause.
- **A switch reloads the unit,** which removes and reloads the table. That opens a moment without the filter, but
  Ollama restarts with it, because the unit is required.
- **Other hosts:** only p620 enables `features.ollama-server`. p510 imports the module with it off, so nothing
  changes there.

## Verification

- **Eval:** the generated rule file on p620 contains the tailnet ranges and `172.18.0.0/16`, and ends with the reject
  rule. The unit has the four rule-2 settings and `CAP_NET_ADMIN`. `ollama.service` requires the guard.
- **Build:** `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` pass.
- **Rule syntax:** `nft -c -f <generated file>`, run on p620 before the switch, exits 0.
- **After the switch, on p620:**
  - `curl -m 5 http://127.0.0.1:11434/api/version` returns 200;
  - from inside `k3d-factory-server-0`, a request to `http://172.18.0.1:11434/api/version` succeeds;
  - an `ollama pull` of a small model completes, then the model is removed.
- **From p510** (read-only `curl`, no build): `http://192.168.1.222:11434/api/version` is refused (`000`). It was
  `200` before the change.
- **From razer:** `http://p620:11434/api/version` returns 200 over the tailnet.
- Ollama's request log shows k3d and loopback requests continuing after the switch.
