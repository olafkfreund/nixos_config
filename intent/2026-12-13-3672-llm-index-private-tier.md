---
status: approved
issue: 3672
author: olafkfreund
---

# Intent: keep the private llm-index tier away from agents that have a shell

## Problem

The private tier of llm-index indexes `~/Documents`, which holds bank details
and contracts. It must never reach a hosted model. Today that holds only by
registration. Claude Code, Codex and agy get `llm-index mcp --tier public`, and
only llm-docs (#3022) gets `--tier private`, inside its own sandbox with a
local model.

Nothing enforces this. On p620 and razer, every agent runs as `olafkfreund`,
and agent-mcp workers run unrestricted (#2812). Any agent with a shell,
interactive or delegated, can do any of these and send the result to its
hosted model:

- start `llm-index mcp --tier private` itself;
- open `~/.local/state/llm-index/private.db` (mode 0600, owned by the same
  user) with `sqlite3`;
- read `~/Documents` directly (mode 0755).

So "the private tier never reaches a hosted model" depends on agents following
instructions. Codex found this in its diff review of #3670. It predates #3670,
and #3670 does not make it worse.

## Proposed outcome

- **O1.** A hosted agent process (Claude Code, Codex or agy, interactive or
  started by agent-mcp) that runs `llm-index mcp --tier private` gets a
  refusal, not a working server.
- **O2.** The same agent process cannot read `private.db`, `private.db-wal` or
  `private.db-shm`. Opening them, for example with `sqlite3`, fails with
  permission denied.
- **O3.** llm-docs still answers a question about a document in `~/Documents`
  with its local model, as before (#3022).
- **O4.** The public tier is unchanged. Claude, Codex, agy and agent-mcp
  children still search the public roots through `llm-index mcp --tier public`.
- **O5.** The indexer still updates `private.db` when a file in `~/Documents`
  changes.

## Affected users and systems

- Hosts: p620 and razer, where llm-index runs. p510 does not run it.
- `hosts/common/nixos/llm-index.nix`, `hosts/common/nixos/llm-docs.nix`, the
  llm-index indexer user service, and possibly the nixarchy-llm-index flake
  input (olafkfreund/nixarchy-llm-index#25).
- Every agent launch path: interactive Claude, Codex and agy; agent-mcp
  children; herdr team members.

## Constraints

- Must not give any hosted-model process a path to the private tier, the
  database files or the private MCP server.
- Must not break llm-docs or the public tier (O3, O4).
- Agent sandboxing must not break agents that legitimately work in
  `~/Documents`. Whether any such agents exist is an open question below.
- Secrets rules apply: nothing from the private tier goes into the Nix store.
- Services follow the repo hardening rules (DynamicUser, ProtectSystem,
  ProtectHome, NoNewPrivileges) unless an exception is documented.
- p510 is not involved. If that changes, build or deploy there only with the
  owner's OK.

## Open questions

1. **How far must enforcement go?** There are three levels, from weakest to
   strongest:
   - **(a)** Only `--tier private` refuses to start outside the llm-docs
     sandbox. This is defence in depth only, because `sqlite3` still works.
   - **(b)** Also move `private.db` to a separate Unix user that the agents'
     user cannot read. llm-docs reaches it over a socket, the way it already
     reaches the model proxy.
   - **(c)** Also hide `~/Documents` itself from agent processes.

   O1 needs (a), O2 needs (b), and hiding `~/Documents` needs (c).
2. **Must raw `~/Documents` be hidden too?** If an agent can read the files
   directly, protecting the index does not stop the data leaking. Hiding them
   needs a Landlock or bwrap wrapper around every agent launch, or moving the
   files. Do agents ever need `~/Documents` (for example to write reports or
   meeting notes there)?
3. **Is a separate service user acceptable** for the private indexer, given
   it must read `~/Documents`? That would need group read access or an ACL on
   `~/Documents`.
4. **Fix in this repo or upstream?** Should the tier check and the user split
   land in nixarchy-llm-index (#25) or in this repo's modules?
