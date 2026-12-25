---
status: approved
issue: 3954
spec: spec/2026-12-25-3954-token-in-sudo-log.md
# coders: none. The steps are short and build on each other, so the manager does them all.
tiers:
  1: "heavy — writes a secret to a file at activation"
  2: "heavy — changes how login shells receive a secret"
  3: "heavy — changes the scripts every deploy goes through"
  4: "light — wording in docs and comments, covered by lint and an existing test"
reviewers:
  - codex (plan)  # default plan reviewer; the steps are heavy
  - codex (diff)  # default diff reviewer, another provider than the implementer
files:
  - intent/2026-12-25-3954-token-in-sudo-log.md
  - spec/2026-12-25-3954-token-in-sudo-log.md
  - plan/2026-12-25-3954-token-in-sudo-log.md
  - modules/secrets/api-keys.nix
  - checks/nix-github-token.nix
  - flake.nix  # registers the check
  - scripts/nix-token-env.sh
  - scripts/deploy-hold.sh
  - scripts/update-commit-deploy.sh
  - scripts/test-nhs-checkout-sync.sh
  - scripts/test_guarded_upgrade.py  # holds the DeployHold tests
  - scripts/runner-drain-test/run-test.py  # copies deploy-hold.sh on its own
  - AGENTS.md
  - docs/applications/herdr.md
  - home/development/agent-env.sh  # comment only
  - home/development/herdr-run-test.sh  # comment only
dependencies: []
---

# Plan: deploys no longer log the GitHub token

`nh` copies `NIX_CONFIG` onto the `sudo` command line and `sudo` logs it. Today `NIX_CONFIG` holds the GitHub token.
After this change it holds `!include /run/nix-github-token.conf`, and the token sits in that file, readable by the owner's
user and root only.

Approved decisions carried over from the spec:

- The file is written at activation from `/run/agenix/api-github-token`: mode 0600, the user as owner, in memory only.
- `NIX_CONFIG` stays an environment variable, so agents that start with a cleaned environment still get no token from it.
- Deploy scripts remove a token they inherit, because p620 is not rebooted and old programs keep the old value.
- `sudo` logging and the use of `nh` do not change. `GITHUB_API_TOKEN` in login shells is out of scope.
- The token is replaced in this order: fix live, new token stored, deployed again, old token revoked.
- The old `access-tokens` line in p620's `~/.config/nix/nix.conf` goes once the fix is live.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 After a deploy with `nh`, the system log contains no GitHub token | a real `nh` deploy on p620, then a count of `sudo` log lines with a Nix token since it started: 0 | post-merge |
| O2 `NIX_CONFIG` in a login shell and in the update script does not contain the token | the VM check for the shell, the script tests for the deploy scripts | pre-merge |
| O3 Nix still signs in to GitHub | the token Nix resolves from the new file gets GitHub's signed-in limit on p620 and razer | post-merge |

## Steps

1. `modules/secrets/api-keys.nix:332-339`: replace the commented-out activation script with
   `system.activationScripts.nix-github-token`, `deps = [ "agenixChown" ]`. If `/run/agenix/api-github-token` is not
   empty: create a temporary file in `/run` with `install -m 0600 -o <username> -g users /dev/null`, write
   `access-tokens = github.com=<token>` into it with the shell's own `printf`, then `mv -f` it to
   `/run/nix-github-token.conf`. Otherwise remove that file. New `checks/nix-github-token.nix`, registered in
   `flake.nix`
   after `keep-desktop-on-switch` (line 630): a VM that imports the real module with host name `p620`, a stand-in
   for the
   `age` options and for `agenixChown`, and a decoy token. It checks:
   - (a) mode and owner of the file;
   - (b) the user and root get the decoy through `nix config show access-tokens`, another user does not;
   - (c) a second activation with a changed secret updates the file;
   - (d) with the secret gone, the activation exits 0 and the file is gone;
   - (e) the decoy is not in the system's store closure.

   → verify by `nix build .#checks.x86_64-linux.nix-github-token`; it fails before the change.
   Deps: none
   Traps: the token must not appear in a program's arguments, so only shell built-ins handle it; never `readFile` a
   secret;
   no real secret in the test; a new file must be `git add`ed before a flake build sees it.
   Skills: none
2. `modules/secrets/api-keys.nix:276-284`: `load-api-keys` prints
   `export NIX_CONFIG='!include /run/nix-github-token.conf'` in its own `if [ -r … ]` block, and the comment
   explains why.
   The VM check gets two more cases: (f) an interactive bash of the user has exactly that value and no decoy in
   `NIX_CONFIG`; (g) without the file, `NIX_CONFIG` is not set.
   → verify by the same check; case (f) fails before the change.
   Deps: 1
   Traps: `!` is special in interactive shells, keep the single quotes; the plain-assignment limit in the comment
   stays true.
   Skills: none
3. New `scripts/nix-token-env.sh`, to be sourced: it drops `access-tokens` and `extra-access-tokens` lines and an
   earlier
   copy of the include line from `NIX_CONFIG`, keeps the others, adds the include line if the file is readable, and
   unsets `NIX_CONFIG` if nothing is left. `NIX_TOKEN_CONF` overrides the path for tests only.
   - `scripts/deploy-hold.sh:33`: source it before the lease logic, so also before the `exec` for a nested run.
   - `scripts/update-commit-deploy.sh:52-67`: source it instead of the current block.
   - `scripts/runner-drain-test/run-test.py:841` and `:956`: copy the new file next to `deploy-hold.sh`.
   - `scripts/test-nhs-checkout-sync.sh`: copy the new file into each test tree; every case starts with a decoy
     token plus
     `cores = 3` in `NIX_CONFIG`; the stand-in `nh` fails the case if it sees the decoy, misses `cores = 3`, or
     misses the
     include line.
   - `scripts/test_guarded_upgrade.py`, class `DeployHold`: the same three checks on the command that `deploy-hold.sh`
     runs, first and nested, and one without the file, where `NIX_CONFIG` holds only `cores = 3`.

   → verify by `bash scripts/test-nhs-checkout-sync.sh` and
   `python3 -m unittest scripts.test_guarded_upgrade.DeployHold`; the new assertions fail before the change.
   Deps: none
   Traps: both scripts run with `set -euo pipefail`, and `grep` exits 1 when no line is left; find the file through
   the
   script's own path, not the working directory; `just test-guards` must stay green.
   Skills: none
4. Correct the text that says the login shell's `NIX_CONFIG` holds the token: `AGENTS.md:94`,
   `docs/applications/herdr.md:342`, the comments at `home/development/agent-env.sh:10` and
   `home/development/herdr-run-test.sh:480`. It now names a file that holds it, which is still off-limits to agents.
   → verify by `python3 -I scripts/test-rule-text.py` and markdownlint
   Deps: 2
   Traps: comments only in the two shell files, the code that drops `NIX_CONFIG` stays; markdown lines up to 120
   characters.
   Skills: none

## Post-merge

p510 is not touched without the owner's OK. p620 is not rebooted.

1. Deploy p620 with `just p620`; the owner deploys razer on razer itself with `just deploy-via-p620 razer`.
2. O2 on both hosts: a new interactive shell has the include line, and a count of token lines in `NIX_CONFIG` is 0.
3. O3 on both hosts, ignoring the user's own Nix settings file: pass the token Nix resolves to GitHub's
   `rate_limit` page
   through standard input, and print only the limit. Expected: 5000.
4. O1: run `just deploy` on p620, then count the `sudo` log lines since its start that contain `access-tokens`.
   Expected: 0,
   and more than 0 lines that contain the include path, which proves the check looks at the right lines.
5. Delete `~/.config/nix/nix.conf` on p620, after checking again that its one line is `access-tokens`. Repeat step 3.
6. The owner creates the new token and stores it with `./scripts/manage-secrets.sh`; that change is merged; p620
   and razer
   are deployed again, p510 with the owner's OK. Repeat step 3, then the owner revokes the old token, and the one from
   step 5 if it is a different one.

## Tests

```bash
nix build .#checks.x86_64-linux.nix-github-token
bash scripts/test-nhs-checkout-sync.sh
python3 -m unittest scripts.test_guarded_upgrade.DeployHold
just test-guards
just check-syntax
just test-host p620
just test-host razer
```

All pass. p510 is only evaluated, not built. `scripts/runner-drain-test` needs its own VM setup; if it cannot run here,
the PR says so.

## Rollback

Revert the merge and deploy. Shells then get the token in `NIX_CONFIG` again, and `nh` deploys log it again, so use
`just p620` until it is fixed. `/run/nix-github-token.conf` disappears at the next boot, or can be deleted.

## Deviations

- Steps 1 and 3, tests: `python3 -m unittest scripts.test_guarded_upgrade.DeployHold` cannot import its neighbour from
  the repository root. It is run from `scripts/` as `python3 -m unittest test_guarded_upgrade.DeployHold`.
- Step 1: the temporary file is made with `mktemp`, which also gives mode 0600, and then `chown`, instead of `install`.
- `scripts/runner-drain-test` was not run: it registers a real CI runner. Its change was only checked for syntax.
- After the review by a separate Claude session: a failed write keeps the old token file, and (e) has a control search.
- The commit hook also reformatted one unrelated statement in `scripts/runner-drain-test/run-test.py`.

## Evidence

- 1: `nix build .#checks.x86_64-linux.nix-github-token` → all 7 subtests pass, (a) to (e) cover this step
- 1 red: `nix build .#checks.x86_64-linux.nix-github-token` → before the change, (a) fails: no such file
- 2: `nix build .#checks.x86_64-linux.nix-github-token` → (f) and (g) pass
- 2 red: `nix build .#checks.x86_64-linux.nix-github-token` → with step 1 only, (f) fails: not the include line
- 3: `python3 -m unittest test_guarded_upgrade.DeployHold` → 21 of 21 pass
- 3: `bash scripts/test-nhs-checkout-sync.sh` → 15 of 15 cases ok
- 3: `just test-guards` → pass
- 3 red: `python3 -m unittest test_guarded_upgrade.DeployHold` → the new test fails 4 times with the decoy token
- 3 red: `bash scripts/test-nhs-checkout-sync.sh` → FAIL no_pr: nh got a wrong NIX_CONFIG
- 4: `python3 -I scripts/test-rule-text.py` → pass
- O2: `nix build .#checks.x86_64-linux.nix-github-token` → (f) the shell's value is the include line
- O2: `bash scripts/test-nhs-checkout-sync.sh` → nh receives the include line and no token, 15 of 15 cases
- O3: `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → both build; p510 evaluates

## Review triage

- codex-plan r1: not obtained (quota_exhausted, agent-mcp run 84c60ba8)
- codex-diff r1: not obtained (quota_exhausted, agent-mcp run 5732a821)
