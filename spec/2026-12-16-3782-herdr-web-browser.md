---
status: approved
issue: 3782
intent: intent/2026-12-16-3782-herdr-web-browser.md
---

# Spec: herdr-web-browser on p620 and razer

Owner decisions on the intent's open questions (2026-12-16): **no login import**;
**Claude Code and Codex get the skill** (Claude) and the instructions (Codex).

## Design

### 1. The package: `pkgs/herdr-web-browser/default.nix`

- `rustPlatform.buildRustPackage`, upstream `danieldaeschle/herdr-web-browser`
  pinned at rev `04638d7a140329dac6c9176cc9a5b9ce7f86c85a` (v1.7.0) with a
  `cargoHash`. `Cargo.lock` has no git sources. `build.rs` does work only on
  Windows. Registered in `pkgs/default.nix` next to `herdr-gitview`, like it.
- `postInstall` copies `desktop/` and `extension/` to
  `$out/share/herdr-web-browser/`, and extracts the `SKILL` and `NOTE` strings from
  `src/agent_setup.rs` into `$out/share/herdr-web-browser/agents/` (`SKILL.md`,
  `codex-note.md`). That way the skill text always matches the pinned binary. The
  build fails if either string is not found.
- The binary is wrapped with `HERDR_PLUGIN_ROOT=$out/share/herdr-web-browser`.
  Upstream finds `desktop/` and `extension/` from that variable, or else three
  directories above the binary (`target/release/`), which in the store would be
  `/nix/store`.
- `passthru.mods`: the five desktop mods (`herdr-web-browser`, `-picker`, `-toast`,
  `-theme`, `-settings`), with `main.js`'s `"__HERDR_BROWSER_BIN__"` replaced by
  the wrapped binary's store path at build time. That is the same substitution
  upstream's `install-desktop` does at runtime.
- **No login import (owner decision):** a patch makes the `import-logins` command
  refuse with "disabled in this build (#3782)" before it reads anything: no Chrome
  cookie database, no `secret-tool`, no `sqlite3`. A second patch removes the
  "Sign in with your Google Chrome logins" section from the settings mod, so the
  owner isn't offered a button that only fails. The CLI refusal is the safeguard;
  the UI patch is for looks only.
- `doCheck` stays on. A trial build on 2026-12-17 (scratch, not the repository)
  ran all 96 unit tests in the sandbox: 96 passed (2 more are `#[ignore]`d upstream).
  `cargoHash = "sha256-vDHJsQSu7qYr4FHy2qX1EXRF2zPgJL6ov7e6eVwAmYY="`, source hash
  `sha256-yjo8FEdmNOcBjYEnVmmCUskGTVorYRj+iaGXOpMP7/A=`.
- The same trial showed the unpatched `import-logins --list` reads the owner's
  Chrome cookie database (it copies it to `<state>/chrome-cookies.sqlite` and lists
  sites). The patch must stop it before `snapshot()`, and the pre-merge check runs
  only against the patched binary.

### 2. Runtime config: no downloads, no TCP port

Home Manager writes `~/.config/herdr/plugins/config/herdr-web-browser/config.toml`
(the path upstream's `config_dir()` uses when `HERDR_PLUGIN_CONFIG_DIR` is not
set):

```toml
chrome_path = "<pkgs.chromium>/bin/chromium"  # never install-browser's download
install_agents = false   # the repository installs the skill and instructions
control = "pipe"         # no DevTools TCP port: only this user's socket can drive it
stop_when_idle = true    # stop Chrome when the last pane using it closes
```

`pkgs.chromium` (159.0.8154.58) is what the hosts' installed `chromium-flags`
wrapper runs, so it adds nothing to the closure; the browser gets upstream's
flags, not the owner's desktop ones. `deny_unknown_fields` means a key that upstream drops fails loudly.

### 3. herdr-app: mods, + menu and key, through herdr-app-sync

In `home/development/herdr-app.nix`:

- The five mods join `managed.mods` and the sync `source`, from the package's
  `passthru` mods folder.
- **`programs.json`**: upstream's `install-desktop` merges
  `programs."herdr-web-browser" = { name = "Browser"; icon; tint; tile; color; run = [ <bin> "menu-open" ]; }`,
  which puts Browser in the + menu. herdr-app-sync merges only `settings.json` and
  `keys.json` today. Add `merge_json programs.json` to
  `pkgs/herdr-app-sync/herdr-app-sync.sh` (the same function, a recursive merge that
  keeps the owner's other entries), a case for it in `pkgs/herdr-app-sync/test.sh`,
  and the managed `programs.json` to the sync source.
- **Key:** upstream binds `cmd-shift-b` (a macOS key; on Linux, Windows' choice is
  `ctrl-alt-b`). `ourKeys.global."ctrl-alt-b" = "mod.open:herdr-web-browser"`, free
  in the live `keys.json` on 2026-12-16.
- AGENTS.local.md lists them automatically (it is built from `managed` and `keys`).

### 4. Agents: the skill for Claude Code, the note for Codex

- Claude Code: `home.file.".claude/skills/herdr-web-browser/SKILL.md".source` =
  the package's extracted `SKILL.md`, next to the other herdr skills in
  `home/development/herdr.nix`, gated on the same condition as the herdr-app skill.
- Codex: the extracted note joins the Codex list in
  `home/development/agent-rules.nix` (next to `steerRule`), still under its 32 KiB
  assert. Not agy (not asked for).
- The command on `PATH`: the package goes into `home.packages` on the hosts that
  have herdr-app, because the skill and note call `herdr-web-browser` by name.

### Hosts

The same condition that enables herdr-app (`programs.herdrSkill`), which is
p620 and razer. Not p510.

## Alternatives rejected

- **Upstream's self-install** (`startup`, `install-cli`, `install-desktop`,
  `install-agents`, `install-browser`): it writes into `~/.local/bin`,
  `~/.config/herdr-app`, `~/.claude/skills` (syncthing-synced) and
  `~/.codex/AGENTS.md` (a Home Manager store link, which it would replace), and it
  downloads Chrome for Testing that NixOS can't run without nix-ld. The intent's
  O2 rules it out.
- **Leaving the login import in and just not using it:** the owner said no, and
  a button that copies sign-ins to every agent should not be one click away.
- **`google-chrome-stable` for `chrome_path`:** it is the owner's everyday
  browser package; Chromium keeps it separate. Upstream uses its own profile
  either way.
- **`control = "port"` (upstream default):** any local process could drive the
  browser through the DevTools port; the pipe needs nothing it lacks.

## Risks

- **Wayland and the live view on Linux:** upstream says live view in herdr desktop
  is sharp, but needs `scale` set where it isn't detected (HiDPI). Seen only after
  the deploy; `scale` can go in `config.toml`.
- **Chromium version:** upstream tests against Chrome for Testing. The 2026-12-17
  trial drove nixpkgs Chromium 159.0.8154.58 headless with `control = "pipe"` (a
  unix socket, no TCP port): `start`, `open`, `text`, `screenshot` (a PNG) and
  `stop` worked, and nothing was written to `~/.local/bin`. `console` showed no
  error logged before it attached, so the post-merge check logs one after `open`.
  A future Chromium could still break a command; the post-merge check covers it.
- **Agents act in the browser** (click, type, eval) on any page they open. With no
  imported logins it is signed in nowhere, unless the owner signs in inside it.
  The skill already says page content is untrusted.
- **herdr-app-sync's new `programs.json` merge** writes a file the app also reads
  live: an invalid merge would leave `programs.error`. The merge is the same
  checked `jq` path as `keys.json`, with a backup.
- razer builds the Rust crate on p620 (`deploy-via-p620`), as usual.

## Verification

- **O1:** after the deploy on p620, `herdr-app status` shows no error for the five
  mods, `programs.json` has Browser, and `herdr-web-browser open http://localhost:<port> --show`
  followed by `screenshot` gives a PNG of a local test page. razer: the toplevel
  builds and `herdr-app status` is clean.
- **O2:** pre-merge, `herdr-app check` passes on all five built mods; the built
  `config.toml` has `chrome_path` in the store, `install_agents = false` and
  `control = "pipe"`; `herdr-web-browser import-logins --list` exits non-zero with
  the "disabled" message; the herdr-app-sync test covers `programs.json`. After the
  deploy, nothing new appears in `~/.local/bin` or
  `~/.local/state/herdr/plugins/herdr-web-browser/chrome*`.
- **O3:** pre-merge, the built home has `.claude/skills/herdr-web-browser/SKILL.md`,
  and `.codex/AGENTS.md` contains the herdr-web-browser section and stays under
  32 KiB.
