# agy coder guard

Antigravity implementation uses agent-mcp when `agyTarget` is enabled.
The fleet defaults to disabled. The managed PreToolUse hook fences writes
to the linked worktree.

The private backend launcher in `home/development/antigravity-config.nix`
requires an executable `/etc/antigravity/hooks/coder-guard`, an exact match
for its managed entry in `~/.gemini/config/hooks.json`, and a successful
owner probe for the installed version. agent-mcp sets `AGY_CODER=1` and
`AGY_WORKTREE` to the run directory. The launcher checks that the worktree
marker matches its working directory.

## What the guard allows and denies

The guard is `modules/programs/agy-guard-adapter.sh`. It only acts when `AGY_CODER=1`, so plain agy is
unaffected. It denies by default.

| Tool                                                                      | Rule                                                                                  |
| ------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| `view_file`, `read_file`, `grep_search`, `list_dir`, `find_by_name`, `ask_question`, `list_permissions` | Allowed.                                      |
| `write_to_file`, `replace_file_content`, `multi_replace_file_content`, `write_file`, `edit_file` | Allowed only for absolute, unencoded paths inside `AGY_WORKTREE`. |
| `run_command`                                                             | Passed to the shared coder guard; `BypassSandbox` is denied.                          |
| `invoke_subagent`                                                         | Allowed only with one `TypeName`, `image-generator` (#3602).                          |
| `generate_image`                                                          | Only `Prompt`, `AspectRatio`, `ImagePaths`, `ImageName`; each `ImagePaths` entry passes the file-write checks, because reference images are uploaded with the prompt. |
| `send_message`                                                            | Only string `Recipient` and `Message`. It writes no file.                             |
| Any other tool                                                            | Denied.                                                                               |

Denied for every tool:

- any argument that mentions `.gemini`, so a session cannot edit agy's own settings or hooks. `send_message` is
  exempt: the image subagent's reply names the image under `~/.gemini/antigravity-cli/brain/`;
- non-ASCII key names, and duplicate keys compared case-insensitively (agy's Go decoder folds case);
- for `invoke_subagent`, `generate_image` and `send_message`, a missing or non-object `args` (an `Args` key would
  hide its strings from the checks above).

Denied for file writes:

- paths under `.git`, `.claude`, `.envrc`, `.direnv` or `.githooks`, and `.pre-commit-config.yaml` and
  `devenv.nix`, because they run code outside the sandbox;
- hard-linked targets, empty paths and extra string arguments named like a path.

## Version checks

Run `agy-guard-probe` from your own Antigravity owner session on the host
after upgrading. It uses scratch Git repositories to check an allowed edit,
an out-of-tree write refusal, an allowed Git status, and refusals of Git
restore and stash. It checks HEAD and the working tree afterward, and
verifies that the ACP session remembers a value across two turns.

The command writes the installed version with the `acp2` suffix to
`${XDG_CACHE_HOME:-$HOME/.cache}/agy-implement/probed` after all checks pass.
On failure, read the PASS/FAIL lines and check for the issue titled
`agy <version>: coder guard probe failed on <host>`.

With `agyTarget` enabled, run `agent-mcp doctor --probe --backend agy` after
the owner probe passes. agent-mcp has a separate per-version gate and
checks the hook registration and owner stamp before dispatch.

### After an update

The deploy runs both checks by itself (#3440). When an activation finds an agy version that is neither stamped nor
already tried, it queues the `agy-guard-probe-auto` user unit without waiting for it. The unit runs, in the manual
order:

1. `agy-guard-probe`. It is skipped when the stamp already matches the installed version.
2. `agent-mcp doctor --probe --backend agy`, where agent-mcp is installed.

Each version is tried once per host. The unit appends the version to
`${XDG_CACHE_HOME:-$HOME/.cache}/agy-implement/auto-attempted` before probing, and never retries a listed version,
including after a rollback. A deploy never waits for the probe or fails because of it. Activation prints whether the
unit was queued.

- **Result:** `journalctl --user -u agy-guard-probe-auto`. A failure also shows in `systemctl --user --failed`.
- **The guard probe failed:** run `agy-guard-probe` by hand, then `agent-mcp doctor --probe --backend agy`.
- **Only `doctor` failed:** run `agent-mcp doctor --probe --backend agy` by hand.
- **One more automatic try:** remove the version's line from `auto-attempted`, then run
  `systemctl --user start agy-guard-probe-auto`.

The unit runs as the owner, with the owner's agy and gh logins. That makes it an exception to AGENTS.md rule 2. It has
`NoNewPrivileges` and `ProtectSystem = "strict"`. Its only persistent writes are to `$HOME` and `$XDG_RUNTIME_DIR`.
`PrivateTmp` gives it a private, writable `/tmp` and `/var/tmp` for the probe's scratch repositories. It stops after
30 minutes.

## Files

- `home/development/antigravity-config.nix`: the private agent-mcp backend, registration check and owner probe.
- `home/development/agy-guard-probe-auto.sh`, `agy-guard-probe-auto.test.sh`: the automatic run after an update.
- `modules/programs/agy-guard-adapter.sh`: the hook adapter, installed at `/etc/antigravity/hooks/coder-guard`.
- `modules/programs/agy-guard-adapter.test.sh`: the guard's test cases.
- `modules/programs/claude-code-managed.nix`: builds the adapter and the shared coder guard.
- `home/development/agent-sandbox.sh`, `agent-implement.sh`, `agent-implement.test.sh`: the sandbox.
- `home/development/claude-code-skills/handoff/SKILL.md`: how Claude hands a plan to agy.
- `.claude/commands/update-antigravity.md`: the update procedure.

After an agy update, run the guard tests first:

```bash
bash modules/programs/agy-guard-adapter.test.sh
```

## Known gaps

- The path-argument rule only checks string values whose key contains path or file. A `Destination` or an
  array-valued argument is not covered.
- Some files that run code are not on the deny list: `devenv.local.nix`, `devenv.yaml`, `.mcp.json` and
  `.vscode/tasks.json`. `flake.nix` is allowed on purpose.
- The gate keys on the agy version only. A change to the guard does not force a new probe.
- A parallel command can race the hook’s path check by swapping a symlink after validation.

## History

- #2087: `agy-implement` and the first guard.
- #2291: nothing may touch `~/.gemini`.
- #2296, #2298: write fencing to the worktree under `--dangerously-skip-permissions`, and case-insensitive
  `BypassSandbox`.
- #2453: hardening, `agy-guard-probe`, and the refuse-until-probed gate.
- #2463: the gate runs the probe by itself.
- #3602: image work (the `image-generator` subagent).
