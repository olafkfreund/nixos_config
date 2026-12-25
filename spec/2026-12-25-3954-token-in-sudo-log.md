---
status: draft
issue: 3954
intent: intent/2026-12-25-3954-token-in-sudo-log.md
---

# Spec: deploys no longer log the GitHub token

## Design

`NIX_CONFIG` names a file that holds the token, instead of holding the token itself. `nh` still copies `NIX_CONFIG` onto
the `sudo` command line, and `sudo` still logs it, but the log then shows only a path.

1. **A file for Nix, made at activation.** `modules/secrets/api-keys.nix` gets an activation script that runs after
   `agenixChown`. It writes `/run/nix-github-token.conf` with one line, `access-tokens = github.com=<token>`, from the
   decrypted secret `/run/agenix/api-github-token`. The file has mode 0600 and belongs to the owner's user, the same
   rights as the secret. It is written to a temporary file and moved into place. `/run` is in memory, so the token never
   enters the Nix store, and every boot and deploy writes the file again. If the secret is missing, the script removes the
   file and the activation continues.
2. **Login shells.** `load-api-keys` prints `export NIX_CONFIG='!include /run/nix-github-token.conf'` when that file is
   readable. The single quotes matter: `!` is special in an interactive shell.
3. **Deploy scripts.** `scripts/deploy-hold.sh`, which every `just` recipe that calls `nh` goes through, and
   `scripts/update-commit-deploy.sh` both remove any `access-tokens` line they inherit in `NIX_CONFIG` and add the
   `!include` line if the file is readable. Other lines stay. This matters because p620 is not rebooted: programs started
   before the fix keep the old value for days. The few lines live in one small file that both scripts source.
4. **Text that describes the old behaviour.** `AGENTS.md`, `docs/applications/herdr.md` and the comments in
   `home/development/agent-env.sh` and `herdr-run-test.sh` are corrected. The code there that keeps `NIX_CONFIG` away
   from agents stays as it is.

### Checked while writing this

With Nix 2.35.6 on p620 and a fake token:

- `NIX_CONFIG="!include <file>"` gives Nix the token, also together with other lines.
- Root can read a 0600 file of the user this way, which a deploy needs.
- A missing or unreadable file is skipped without an error.
- Interactive bash keeps the `!` when the value is in single quotes. zsh was not checked; the setting is only loaded in
  bash.
- `nh` 4.5.2 always passes `NIX_CONFIG` on when it is set; its list is fixed in the source and has no switch.
- All three hosts unpack secrets in activation scripts, so `agenixChown` exists on each.

### A second copy of a token on p620

`~/.config/nix/nix.conf` on p620 holds an `access-tokens` line. The file dates from 2026-02-20, is not managed by this
repository and has mode 0644, but the home directory is closed to other users. Nix uses it whenever `NIX_CONFIG` has no
token. It never reaches the `sudo` log, so it does not affect O1 or O2. It would hide a failure of O3, so the O3 check
ignores that file. razer has no such file. The owner decides what happens to it, see below.

### Replacing the token

Correction to the intent's recommendation to revoke the old token first: Nix sends whatever token it has, and GitHub
refuses a revoked one, so revoking first would break GitHub downloads on every host until each has the new token. p620's
CI runners and the guarded upgrade read the same secret. The safe order is:

1. Merge this fix and deploy p620 and razer.
2. The owner creates a new token on GitHub and stores it with `./scripts/manage-secrets.sh`.
3. Deploy p620 and razer again, and p510 with the owner's OK.
4. Revoke the old token on GitHub.

Until step 4 the old token stays usable by anyone who can read p620's system log or a transcript that shows it.
Revoking at once is the safer choice if that risk weighs more than some failing downloads.

## Alternatives rejected

- **Put the `!include` in `/etc/nix/nix.conf` or the user's `nix.conf`, and drop the variable.** Agents get a cleaned
  environment without `NIX_CONFIG`; a settings file would hand Nix the token there too.
- **Unset `NIX_CONFIG` only around `nh`.** The update script needs the token for the flake update, and hand-typed `nh`
  commands would still leak.
- **Stop using `nh`.** `nixos-rebuild` did not log the token, but the update script depends on `nh` for its build,
  boot and switch steps.
- **Tell `sudo` not to log, or to log less.** This loses the record of who ran what.
- **Store a second secret in Nix's format.** Two copies must then be replaced together each time.
- **Write the file from `load-api-keys`.** Scripts that do not start from a login shell would not have it.

## Risks

- **First deploy with the update script on a host without the fix:** the file does not exist yet, so Nix is not signed
  in and a full flake update may hit GitHub's limit. A plain `just p620` or a razer deploy does not update inputs.
- **Old shells and `nh` typed by hand:** a shell opened before the fix still holds the token, and an `nh` command typed
  there still logs it. Opening a new terminal fixes that. After the old token is revoked it no longer matters.
- **Activation:** a failing script could mark a deploy as failed. It therefore handles a missing secret, and a test
  covers that.
- **Remote deploys:** the path must exist on the target too. It does once that host has the fix; before that Nix skips it.
- `GITHUB_API_TOKEN` still holds the token in login shells. `sudo` does not log it. Out of scope, as approved.

## Verification

- O1: before merge, the update script's test (`scripts/test-nhs-checkout-sync.sh`) starts with a decoy token in
  `NIX_CONFIG` and fails if the stand-in `nh` receives it; a matching test covers `deploy-hold.sh`. Both must fail
  without the fix. After merge, a real `nh` deploy on p620, then a count of `sudo` log lines with a token since it
  started: 0.
- O2: a test runs `load-api-keys` against a decoy file and checks that `NIX_CONFIG` holds only the path. After the
  deploy, a new login shell on p620 and razer is checked by counting, never by printing.
- O3: a VM test runs the activation script with a decoy secret, then checks the file's rights, that the user and root
  get the token through Nix, that another user does not, and that a missing secret does not fail the activation. After
  the deploy, GitHub reports the signed-in limit (5000 an hour) for the token Nix uses on p620 and razer.

## Decisions for the owner

- **The order for replacing the token.** Recommended: the four steps above.
- **The old line in `~/.config/nix/nix.conf` on p620.** Recommended: remove the line when the fix is live, and revoke
  that token too if it is a different one. Whether it is the same token was not compared.
