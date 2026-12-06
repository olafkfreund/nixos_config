---
status: approved
issue: 3463
author: olafkfreund
---

# Intent: compact output for nix-query

## Problem

`scripts/nix-query.py` (#3454) answers "where is this option set" and "what does it resolve to" correctly. On 13
questions about p620 it was right 13 of 13 times, against 5 of 13 for grep plus `nix eval`, and it took the fewest
commands (13, against 17 for an expert's hand-written `nix eval` and 37 for grep plus eval).

It prints the most bytes, though: 3526, against 2268 for the expert route. Agents pay for every byte as tokens (#3361).
The output repeats what the caller already knows or rarely needs:

- the attribute name it asked for;
- `effective_only: true` on every `where` line;
- the declaring files, which are mostly nixpkgs or Home Manager internals;
- `hm: false` on every system value;
- the host on single-host queries;
- `{"hm": …, "value": …}` wrappers around plain values.

Today's output:

```text
{"host":"p620","attr":"services.greetd.enable","hm":false,"value":true,"declarations":["nixpkgs:nixos/modules/services/display-managers/greetd.nix"],"effective_only":true,"definitions":[{"file":"nixarchy:modules/nixos.nix","value":true}]}
{"host":"p620","values":{"services.openssh.enable":{"hm":false,"value":true},"networking.hostName":{"hm":false,"value":"p620"}}}
```

## Proposed outcome

By default, nix-query prints only what answers the question. On the same 13 questions it prints fewer bytes than the
expert `nix eval` route, while staying right on all 13. The full current output stays available behind a flag for
whoever needs the declarations or the flags.

## Affected users and systems

- Agents and the owner using `scripts/nix-query.py` on p620 and razer (and evaluating p510).
- `scripts/test_nix_query.py`, `docs/guides/plain-nix-commands.md`, and the AGENTS.md line if the usage changes.

## Constraints

- **Nothing is lost:**
  - a compact answer still says when an answer came from Home Manager;
  - a compact answer still shows errors, truncation and `«nq: …»` markers;
  - the full output stays available.
- Read-only and the three allowed command shapes are unchanged.
- The output stays machine-readable: JSON, one line per host.
- Measured with the same 13-question script as #3454, for a like-for-like comparison.

## Open questions

1. **Default or opt-in:** compact by default with `--full` for today's output, or today's output by default with
   `--compact`? My recommendation is compact by default: agents are the main users, and they rarely need declarations.
2. **Declarations in `where`:** drop them from the compact output entirely, or keep them only when they are in this
   repository or an input (not nixpkgs or Home Manager)?
