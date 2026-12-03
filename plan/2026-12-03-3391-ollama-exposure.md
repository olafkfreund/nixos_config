---
status: draft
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
  - **Lifecycle:** a oneshot with `RemainAfterExit`. `ExecStart` is `nft -f <file>`; the file first deletes any old
    copy of the table, so starts are idempotent. `ExecStop` deletes the table.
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
- **Clients:** none change. p510 has no client of `p620:11434`; razer resolves `p620` to the tailnet.

## Steps

1. `modules/services/ollama.nix` and `hosts/p620/configuration.nix`:
   - `ollama.nix` options, after `host` (lines 132-141):
     - Add `allowedSubnets`.
     - Reword `host`'s description to say the bind address is not the access control; the filter is.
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

- **T1 (eval):** on p620 the rule file holds:
  - the tailnet ranges and `172.18.0.0/16`;
  - one `reject with tcp reset` as the last rule;
  - no empty set.

  The guard unit has `DynamicUser`, `ProtectSystem=strict`, `ProtectHome`, `NoNewPrivileges` and `CAP_NET_ADMIN`
  only. `ollama.service` requires and comes after it. razer's and p510's configs have no `ollama-ingress-guard`.
- **T2 (syntax and build):**
  - `nix shell nixpkgs#nftables -c sudo nft -c -f <the p620 rule file>` exits 0. `-c` only checks; nothing is
    loaded.
  - `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` exit 0.
- **T3 (runtime, after the switch):**
  - **On p620:**
    - `curl -m 5 -s -o /dev/null -w '%{http_code}' http://127.0.0.1:11434/api/version` returns 200;
    - `docker exec k3d-factory-server-0 wget -qO- -T 5 http://172.18.0.1:11434/api/version` prints a version;
    - `ollama pull all-minilm` completes, then `ollama rm all-minilm`;
    - `systemctl is-active ollama-ingress-guard ollama` prints `active` twice.
  - **From p510:** `curl -m 5 http://192.168.1.222:11434/api/version` returns `000`. It returned `200` before step 1
    (red).
  - **From razer:** `curl -m 5 http://p620:11434/api/version` returns 200 over the tailnet.
  - Ollama's request log shows `172.18.0.x` and loopback requests after the switch.
- **T4 (docs):**
  - `markdownlint docs/ai/configuration.md docs/ai/local-models.md`;
  - `nix develop .#docs --command mkdocs build --strict -f mkdocs-full.yml` with 0 warnings.

## Rollback

- **Quick:** `nix shell nixpkgs#nftables -c sudo nft delete table inet ollama_guard` removes the filter at once, and
  Ollama keeps running. Do not stop the guard unit: `requires` stops Ollama with it.
- **Full:** revert the merge commit and switch p620 again.

## Deviations

None yet.

## Evidence

## Review triage
