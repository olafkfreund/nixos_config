---
status: approved
issue: 3391
spec: spec/2026-12-03-3391-ollama-exposure.md
# No coders: step 2 depends on step 1, and both are small, so the manager does them in one session.
tiers:
  1: "heavy — network exposure of an unauthenticated service, and a new privileged unit on p620"
  2: "light — documentation in two files, checked by markdownlint and the strict docs build"
reviewers:
  - codex (plan)  # agent-team plan reviewer; step 1 is heavy, so the plan review runs
  - codex (diff)  # a different provider from the Claude implementer
files:
  - plan/2026-12-03-3391-ollama-exposure.md
  - modules/services/ollama.nix
  - hosts/p620/configuration.nix
  - docs/ai/configuration.md
  - docs/ai/local-models.md
dependencies: []
---

# Plan: limit who can reach Ollama on p620

Implements the approved spec. Decisions carried over:

- **Filter:** an incoming-only nftables table, `inet ollama_guard`. It has one base chain on the `input` hook (priority
  `filter`, policy `accept`) that judges only TCP port 11434 and accepts:
  - by source address: `127.0.0.0/8`, `::1`, `100.64.0.0/10` and `fd7a:115c:a1e0::/48`;
  - the IPv4 and IPv6 entries of `allowedSubnets`.

  Every other packet to 11434 gets `reject with tcp reset`. Ollama's outbound pulls and cloud requests are not
  filtered.
- **Unit:** `ollama-ingress-guard.service`.
  - **Lifecycle:**
    - a oneshot with `RemainAfterExit`;
    - `ExecStart` is `nft -f <file>`. The file opens with `destroy table inet ollama_guard` and then defines the
      table, in one transaction. `destroy` succeeds when the table is absent, so the first start, a restart and a
      start after a stop all work, and no moment without the table is ever committed;
    - `ExecStop` is `nft destroy table inet ollama_guard`, which also tolerates an absent table. This refines the
      spec's "delete", which fails on an absent table (Codex plan review r1).
  - **Ordering:** `ollama.service` has `requires` and `after` on it.
  - **Hardening:**
    - `DynamicUser = true`, `ProtectSystem = "strict"`, `ProtectHome = true`, `NoNewPrivileges = true`;
    - `AmbientCapabilities` and `CapabilityBoundingSet` hold `CAP_NET_ADMIN` only;
    - `RestrictAddressFamilies = [ "AF_NETLINK" ]`.
  - **Package:** `pkgs.nftables`, by store path.
- **Not used:**
  - p620's firewall stays off;
  - Docker's rules are untouched;
  - `networking.nftables` is not enabled, because it flushes the ruleset by default.
- **Options:**
  - New `features.ollama-server.allowedSubnets` (list of CIDR strings, default `[]`).
  - p620 sets `[ "172.18.0.0/16" ]`, the `k3d-factory` bridge.
  - The `host` description says the filter decides who connects.
- **Clients:** none change.
  - p510's `audiobook-import` and `audiobook-mcp` call `http://100.69.100.115:11434` (`fleet.p620.tailnet`), which
    the tailnet rule allows. The spec's "p510 has no client" means no client that uses p620's LAN address.
  - razer resolves `p620` to the tailnet.

## Steps

1. `modules/services/ollama.nix` and `hosts/p620/configuration.nix`:
   - `ollama.nix` options, after `host` (lines 132-141):
     - Add `allowedSubnets`.
     - Reword `host`'s description to say the bind address is not the access control; the filter is.
     - Reword `origins`' description (lines 143-151), which says exposure "is controlled by `host`".
   - `ollama.nix` config (`config = lib.mkIf cfg.enable`, after the model-loader block, line 215):
     - A `let` binding splits `allowedSubnets` into IPv4 and IPv6 lists by whether the entry contains `:`.
     - It renders the rule file with `pkgs.writeText`. An empty set is left out, since nftables rejects `{ }`.
     - Add `systemd.services.ollama-ingress-guard` as decided above.
     - Add `systemd.services.ollama.requires` and `.after` on the guard.
   - `hosts/p620/configuration.nix:128-137`:
     - Set `allowedSubnets = [ "172.18.0.0/16" ];`, with a comment naming `k3d-factory`.
     - Rewrite the "exposure is controlled at the network edge" comment to name the guard.

   → verify by T1 and T2.

   Deps: none

   Traps:
   - AGENTS.md rule 2: the guard gets all four hardening settings.
   - The rule file must not hold an empty set.
   - The guard must not appear on a host that does not enable `features.ollama-server`. It lives inside the
     `mkIf cfg.enable`.
   - The bus guard matches words like "deploy" in command text, so write prose with the file tools.
2. Docs:
   - `docs/ai/configuration.md:158-167`: add a row for `features.ollama-server.allowedSubnets`, and reword the `host`
     row to say the guard decides who connects.
   - `docs/ai/local-models.md`: one paragraph in the Ollama section on the guard, what it allows, how to add a client
     range, and the T3 commands.

   → verify by T4.

   Deps: 1

   Traps: prose lines stay within 120 characters; the table rows follow the existing convention.

## Post-merge

1. **Before switching p620:**
   - p620 is on generation 3327, built at 16:03 from another agent's nixi #155 rollout branch. That branch predates
     #3399.
   - Read the agent bus. Coordinate with that agent so its nixi pin is on `main` or re-applied before p620 switches to
     `main`, because switching to `main` would remove a pin that is not on it.
   - Then announce, and switch p620 from a worktree detached at the new `origin/main` (`AGENT_BUS_ANNOUNCED=1 just
     p620`).
   - The switch restarts Ollama, so pick a moment with no request in flight. Ollama's request log shows recent ones.
2. Run T3 on p620 and from p510 and razer.
3. razer has no Ollama change, but takes `main` on its next update. Nothing on p510 is built or switched.

## Tests

- **T1 (eval, exact):** the rendered rule file is compared in full, not searched, for three configurations:
  - p620 as configured (`[ "172.18.0.0/16" ]`);
  - a p620 fixture with `allowedSubnets = [ ]`;
  - a p620 fixture with `[ "10.9.0.0/16" "fd00:1::/64" ]`.

  Each must equal this text, with the `allowedSubnets` lines present only for a non-empty family:

  ```text
  destroy table inet ollama_guard
  table inet ollama_guard {
    chain input {
      type filter hook input priority filter; policy accept;
      tcp dport 11434 ip saddr 127.0.0.0/8 accept
      tcp dport 11434 ip6 saddr ::1 accept
      tcp dport 11434 ip saddr 100.64.0.0/10 accept
      tcp dport 11434 ip6 saddr fd7a:115c:a1e0::/48 accept
      tcp dport 11434 ip saddr { <IPv4 allowedSubnets> } accept
      tcp dport 11434 ip6 saddr { <IPv6 allowedSubnets> } accept
      tcp dport 11434 reject with tcp reset
    }
  }
  ```

  The guard unit has these exact values:
  - `Type=oneshot`, `RemainAfterExit=true`;
  - `DynamicUser=true`, `ProtectSystem=strict`, `ProtectHome=true`, `NoNewPrivileges=true`;
  - `AmbientCapabilities` and `CapabilityBoundingSet` both exactly `CAP_NET_ADMIN`;
  - `RestrictAddressFamilies=AF_NETLINK`;
  - `ExecStart` and `ExecStop` use the store path of `pkgs.nftables`.

  `ollama.service` has the guard in `requires` and `after`. razer's and p510's configs have no
  `ollama-ingress-guard`.
- **T2 (syntax under the unit's own sandbox, and build):**
  - `sudo systemd-run --wait --pipe -p DynamicUser=yes -p AmbientCapabilities=CAP_NET_ADMIN
    -p CapabilityBoundingSet=CAP_NET_ADMIN -p NoNewPrivileges=yes -p RestrictAddressFamilies=AF_NETLINK
    <store nft> -c -f <p620 rule file>` exits 0. It uses the store binary the unit uses, and the same identity and
    capabilities; `-c` checks without loading anything.
  - `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` exit 0.
- **T3 (runtime, after the switch):**
  - **On p620:**
    - `curl -m 5 -s -o /dev/null -w '%{http_code}' http://127.0.0.1:11434/api/version` returns 200;
    - `docker exec k3d-factory-server-0 wget -qO- -T 5 http://172.18.0.1:11434/api/version` prints a version;
    - Outbound pulls work. Confirm with `ollama list` that `smollm2:135m` is absent, run
      `ollama pull smollm2:135m`, then `ollama rm smollm2:135m`. The removal runs only because this test added the
      model.
    - `systemctl is-active ollama-ingress-guard ollama` prints `active` twice.
    - `nft list table inet ollama_guard` shows the rules from T1.
    - `ss -ltn 'sport = :11434'` shows the listener.
    - **Lifecycle:** `systemctl restart ollama-ingress-guard` restarts Ollama too (`requires`). Afterwards the table
      is present exactly once and both units are active. A failed guard start blocking Ollama is systemd's
      documented `requires` behaviour; it is not forced at runtime, because that would take Ollama down.
  - **From p510** (proxy-free, read-only):
    - `curl -sS -m 5 --noproxy '*' http://192.168.1.222:11434/api/version` exits 7 with "Connection refused", not
      28 (timeout);
    - `curl -s -m 5 --noproxy '*' -o /dev/null -w '%{http_code}' http://100.69.100.115:11434/api/version` returns
      200, the path its audiobook clients use.
    - **Red,** before step 1: the LAN request returned 200.
  - **From razer:** `curl -s -m 5 -o /dev/null -w '%{remote_ip} %{http_code}' http://p620:11434/api/version` prints
    `100.69.100.115 200`.
  - Ollama's request log shows `172.18.0.x` and loopback requests after the switch.
- **T4 (docs):**
  - `grep -F 'features.ollama-server.allowedSubnets' docs/ai/configuration.md` finds the new row;
  - `grep -F ollama-ingress-guard docs/ai/local-models.md` and `grep -F 'ollama_guard' docs/ai/local-models.md`
    find the paragraph and its check commands;
  - `markdownlint docs/ai/configuration.md docs/ai/local-models.md`;
  - `nix develop .#docs --command mkdocs build --strict -f mkdocs-full.yml` with 0 warnings.

## Rollback

- **Quick:** `nix shell nixpkgs#nftables -c sudo nft destroy table inet ollama_guard` removes the filter at once,
  and Ollama keeps running. Do not stop the guard unit: `requires` stops Ollama with it.
  - Afterwards the guard unit still reports `active` while Ollama is open. Check the real state with
    `nft list table inet ollama_guard`.
  - To re-arm, run `systemctl restart ollama-ingress-guard`, which also restarts Ollama, then check the table again.
- **Full:** revert the merge commit and switch p620 again.

## Deviations

None yet.

## Evidence

- 1: 8fa1b09d3
- 1: `T1, rendered rule file for p620, [ ] and [ "10.9.0.0/16" "fd00:1::/64" ]` → all three equal the plan text
- 1: `T1, nix eval of the guard unit and ollama requires/after` → exact values; no guard on razer or p510
- 1: `T2, systemd-run DynamicUser CAP_NET_ADMIN AF_NETLINK store nft -c -f, three rule files` → exit 0, no table loaded
- 1: `T2, just check-syntax, just validate, just test-host p620, just test-host razer` → all exit 0
- 1 red: `curl from p510 to http://192.168.1.222:11434/api/version before step 1` → 200
- 1 red: `T2 negative control, an empty set under the same sandbox` → exit 1
- 2: 01c5cad6f
- 2: docs/ai/local-models.md
- 2: `T4, grep checks, markdownlint, mkdocs build --strict` → found, exit 0, 0 warnings

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] start and the quick undo failed on an absent table => fixed (c7b5c2e88)
- codex-plan r1 F2 [blocker] T3 could not tell a refusal from a timeout => fixed (c7b5c2e88)
- codex-plan r1 F3 [blocker] T1 and T2 could pass a wrong guard => fixed (c7b5c2e88)
- codex-plan r1 F4 the spec missed p510's two tailnet clients => fixed (c7b5c2e88)
- codex-plan r1 F5 the pull test could drop an existing model => fixed (c7b5c2e88)
- codex-plan r1 F6 T4 checked format only, and origins still named host => fixed (c7b5c2e88)
- codex-diff r1: 2 findings
- codex-diff r1 F1 the docs used nft, which p620 does not have on PATH => fixed (docs/ai/local-models.md)
- codex-diff r1 F2 the docs checked only the refused path, without --noproxy => fixed (docs/ai/local-models.md)
