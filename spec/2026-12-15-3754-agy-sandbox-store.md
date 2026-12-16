---
status: approved
issue: 3754
intent: intent/2026-12-15-3754-agy-sandbox-store.md
---

# Spec: agy's terminal sandbox can run commands on NixOS

## Measurement (owner's answer to open question 1)

Measured on p620 on 2026-12-16 with agy 1.5.30. Each run used `agy -p` in a scratch git repo, with
`command(touch)` added to `permissions.allow` so the call was not soft-denied. `settings.json` was backed up first and
restored byte-for-byte after (`cmp` clean).

| Run | Extra grant | Sandboxed command | Result |
| --- | --- | --- | --- |
| baseline | none | `touch <scratch>/ok-base` | `sandbox setup: exec /proc/self/exe: no such file or directory`, no file |
| grant | `read_file(/nix/store)` | `touch <scratch>/ok-grant` | exit 0, file created |
| grant | `read_file(/nix/store)` | `touch /nix/store/agy-write-test-3754` | exit 1, `Read-only file system`, no file |

So the grant is enough on 1.5.30, and the store stays read-only inside the sandbox. No fallback fix is needed.

## Design

`home/development/antigravity-config.nix`, `home.activation.antigravityReadOnlyAllow` (lines 519-539) already merges
`$want` into `antigravity-cli/settings.json` `permissions.allow`:

- it adds entries and removes duplicates (`unique`);
- it removes only the entries in `readOnlyRemove`;
- it writes the file only when the result changes.

Add `"read_file(/nix/store)"` to the list passed as `$want`:

- Put it in a new `let` binding, `sandboxReadGrant`, next to `readOnlyAllow`.
- Give it a one-line comment that names google-antigravity/antigravity-cli#1753 and says to drop the grant once agy
  binds the interpreter itself.
- Append it to `$want` beside `readOnlyAllow`.

Owner's answer to open question 2: the grant applies wherever `programs.antigravityConfig` is on. That is the same
switch that already gates the allow-list, so no new option is needed.

Existing entries stay (O3) because the merge only adds and removes `readOnlyRemove`. Nothing else in the module
changes.

## Alternatives rejected

- **Patch agy's sandbox, or wrap it with a static loader.** The intent rules out patching the binary. The grant is
  enough, as measured above.
- **Bind `/nix` into the sandbox from outside agy.** agy builds its own root, so we can't add a bind to it.
- **Grant `/nix` or `/`.** This is wider than needed. `/nix/store` alone works and is already world-readable.
- **Set `BypassSandbox` for every command.** That drops the sandbox entirely, which is the protection we want back.

## Risks

- **The grant lets agy read any store path.** The store is world-readable already, and secrets are never in it
  (Non-negotiable 3), so this exposes nothing new.
- **`~/.gemini` syncs across hosts.** The merge writes only on change, so p620 and razer converge on the same file
  without fighting each other.
- **A future agy may change the grant syntax or the sandbox.** O1's command checks for that after each agy bump. The
  comment says when to remove the grant.
- **p510:** not deployed without the owner's OK.

## Verification

- **O1:** after the switch on p620, run the measurement's grant run with only the merged settings (no extra grant
  added). The sandboxed `touch` exits 0 and creates the file, with no `exec /proc/self/exe` error.
- **O2:** on p620 after the switch, a sandboxed `touch /nix/store/agy-write-test-3754` fails with `Read-only file
  system`, and the path does not exist.
- **O3:** before merging, build the HM activation and run its merge on a copy of the current `settings.json`. All 15
  existing `permissions.allow` entries remain, plus `read_file(/nix/store)`. After the switch, the live file has them
  too: check with `jq`.
