---
status: approved
issue: 3782
spec: spec/2026-12-16-3782-herdr-web-browser.md
tiers:
  1: "heavy — new package whose patch removes a secret-reading path (the Chrome login import); red/green check on a fake profile"
  2: "standard — one new merge in herdr-app-sync with a regression case in its test"
  3: "standard — wires mods, programs.json, key, config.toml and the command into the herdr-app module; checked by build, herdr-app check and the built files"
  4: "light — two agent-instruction entries, checked by the built home files and the 32 KiB assert"
reviewers:
  - "codex (plan) — agent-team plan review (heavy step 1)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3782-herdr-web-browser.md
  - pkgs/herdr-web-browser/default.nix
  - pkgs/herdr-web-browser/nixos-managed.patch
  - pkgs/herdr-web-browser/settings-no-logins.patch
  - pkgs/default.nix
  - pkgs/herdr-app-sync/herdr-app-sync.sh
  - pkgs/herdr-app-sync/test.sh
  - home/development/herdr-app.nix
  - home/development/herdr.nix
  - home/development/agent-rules.nix
  - home/development/agent-rules/herdr-web-browser.md
dependencies:
  - pkgs/herdr-web-browser/default.nix  # new pinned source and cargo vendor hash
---

# Plan: herdr-web-browser on p620 and razer

Carries every approved spec decision. Owner decisions: no login import; Claude
Code gets the skill, Codex the instructions.

- Package `danieldaeschle/herdr-web-browser` rev
  `04638d7a140329dac6c9176cc9a5b9ce7f86c85a` (v1.7.0) with `rustPlatform`: source hash
  `sha256-yjo8FEdmNOcBjYEnVmmCUskGTVorYRj+iaGXOpMP7/A=`, `cargoHash`
  `sha256-vDHJsQSu7qYr4FHy2qX1EXRF2zPgJL6ov7e6eVwAmYY=`, `doCheck` on (96 tests pass in
  the sandbox).
- The CLI refuses `import-logins` before it reads anything, and refuses the
  self-install commands (`startup`, `install-cli`, `install-desktop`, `install-agents`,
  `install-browser`, `uninstall`, `uninstall-agents`), so nothing can install into the
  home at runtime, whatever calls it. The settings mod drops its login section and its
  "Set up agents" button (codex-plan r1 F3).
- The binary is wrapped with `HERDR_PLUGIN_ROOT=$out/share/herdr-web-browser`
  (`desktop/`, `extension/`, and the extracted `agents/SKILL.md`).
- The Codex note lives in the repository (`home/development/agent-rules/herdr-web-browser.md`,
  the decoded upstream `NOTE`), read at evaluation like the other rule files: no
  import from derivation. The package build decodes upstream's `NOTE` and fails if it
  differs from that file, so an upstream change cannot drift silently.
- Five desktop mods, with `"__HERDR_BROWSER_BIN__"` replaced by the wrapped binary.
- `config.toml`: `chrome_path` = `pkgs.chromium`, `install_agents = false`,
  `control = "pipe"`, `stop_when_idle = true`. No downloads, no TCP port, nothing in
  `~/.local/bin`.
- herdr-app-sync merges a managed `programs.json` (Browser in the + menu);
  `ctrl-alt-b` opens the browser menu.
- Claude Code skill in `.claude/skills/herdr-web-browser/`; Codex note in
  `.codex/AGENTS.md`. p620 and razer only (`programs.herdrSkill.enable or false`; the
  p620 `agent` profile imports the rules without that option).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 herdr-app's + menu has Browser and it shows a local page beside the agent | after the deploy, on each host whose app is running: run the + menu's Browser entry (its `programs.json` `run` argv), open a served page with a marker, and `herdr-app shot` shows the marker in a pane | post-merge |
| O2 program, mods and key come from the repository; no runtime downloads or self-install; nixpkgs Chromium | pre-merge: `herdr-app check` on the five built mods; built `config.toml`; the patched CLI refuses `import-logins` and every self-install command without opening the fake profile (strace); the herdr-app-sync test covers `programs.json`. Post-merge: no new `~/.local/bin/herdr-web-browser` and no Chrome for Testing in the state folder after use | post-merge |
| O3 agents' access installed from the repository | the built home has `.claude/skills/herdr-web-browser/SKILL.md`; the owner's `.codex/AGENTS.md` contains the whole note file and stays under 32 KiB; the p620 `agent` account's does not contain it | pre-merge |

## Steps

1. `pkgs/herdr-web-browser/default.nix` (new), the two patches, and
   `pkgs/default.nix` (next to `herdr-gitview`, line ~142): the package as above.
   - `no-login-import.patch` on `src/main.rs`: in `run()`, before `Config::load()` and
     the `match cli.cmd`, refuse `Cmd::ImportLogins` with
     `Err("import-logins is disabled in this build (#3782)".into())` and the
     self-install commands (`Startup`, `InstallCli`, `InstallDesktop`, `InstallAgents`,
     `InstallBrowser`, `Uninstall`, `UninstallAgents`; use the real variant names)
     with "managed by the NixOS configuration (#3782)". `logins::*` and `snapshot()`
     are then unreachable.
   - `settings-no-logins.patch` on `desktop/herdr-web-browser-settings/main.js`:
     remove the "Sign in with your Google Chrome logins" section, the
     `import-logins` calls (lines ~59, ~78, ~117-126, ~177-188) and the "Set up
     agents" button (line ~169), so the view still loads and offers neither.
   - `postInstall`: copy `desktop/` and `extension/` to `$out/share/herdr-web-browser`,
     replace `"__HERDR_BROWSER_BIN__"` in each mod's `main.js` with the JSON-quoted
     wrapped binary path (fail if any placeholder remains), and extract the `SKILL`
     raw string (`r#"…"#`, line 8) from `src/agent_setup.rs` into
     `$out/share/herdr-web-browser/agents/SKILL.md`, failing if empty. `NOTE` (lines
     34-40) is an ordinary string with escapes: decode it (`\"` and `\n`
     continuation) with a small script and compare it with the repository's
     `home/development/agent-rules/herdr-web-browser.md` (passed in as an argument),
     failing the build on any difference. `wrapProgram` sets `HERDR_PLUGIN_ROOT`.
   - `passthru.mods` lists the five mod names.
   → verify: build the package; read the patched `run()` and record that the refusal
   comes before `Config::load()` and the `match` (acceptance check by review). Then
   red/green on a **fake** profile only: a throwaway `HOME` with a fake
   `.config/google-chrome/Local State` and `Default/Cookies` (one made-up row), and
   `XDG_STATE_HOME`, `XDG_CONFIG_HOME`, `HERDR_PLUGIN_STATE_DIR` and
   `HERDR_PLUGIN_CONFIG_DIR` all inside it (the plugin variables win over XDG).
   Red: the unpatched build's `import-logins --list` lists the made-up site. Green:
   `strace -f -e trace=openat,open` of the patched build's `import-logins --list` and
   of each self-install command shows no open of any path under the fake
   `.config/google-chrome`, and each exits non-zero with its message. Never run either
   build's `import-logins` against the real home.
   Deps: none
   Traps: never `builtins.readFile` anything secret; the cookie path is runtime
   only. `cargoHash` changes if the patch touches `Cargo.lock` (it must not).
   Skills: nixpkgs-development

2. `pkgs/herdr-app-sync/herdr-app-sync.sh` line ~200: add
   `merge_json programs.json || log "sync failed: programs.json"` after
   `keys.json`. `pkgs/herdr-app-sync/test.sh`: a case like the `keys.json` one
   (lines 25-38): the owner's `programs.json` entry is kept, the managed
   `herdr-web-browser` entry is added, and an invalid destination is left alone
   with a log line.
   → verify: the package's test (the derivation that runs `test.sh`) passes.
   Deps: none
   Traps: the merge must not drop the owner's programs; same backup path as
   `keys.json`.
   Skills: none

3. `home/development/herdr-app.nix`:
   - `webBrowser = pkgs.customPkgs.herdr-web-browser;` the five mods join
     `managed.mods` and `source` (`mods/<name>` from
     `${webBrowser}/share/herdr-web-browser/desktop/<name>`);
   - a managed `programs.json` in `source`, entry `programs."herdr-web-browser"`:
     `name = "Browser"`, `icon = "mods/herdr-web-browser/icon.svg"`, `tint = true`,
     `tile = "#1a73e8"`, `color = "#ffffff"`, `run = [ (lib.getExe webBrowser) "menu-open" ]`;
   - `ourKeys.global."ctrl-alt-b" = "mod.open:herdr-web-browser";`
   - in the `lib.mkIf cfg.enable` block (line ~309): `home.packages` gains
     `webBrowser`, and `xdg.configFile."herdr/plugins/config/herdr-web-browser/config.toml"`
     holds the four settings, with `chrome_path = "${pkgs.chromium}/bin/chromium"`.
   → verify: p620 and razer toplevels build; `herdr-app check` passes on writable
   copies of the five built mods; the built `config.toml` and `programs.json` read
   as intended; AGENTS.local.md lists the mods and `ctrl-alt-b`.
   Deps: 1, 2
   Traps: herdr-app-sync owns `~/.config/herdr-app`; never write there from Home
   Manager. `ctrl-alt-b` was free on 2026-12-16; recheck the live `keys.json`.
   Skills: none

4. `home/development/herdr.nix` (the `home.file = lib.mkIf cfg.enable` block, line
   ~240): `".claude/skills/herdr-web-browser/SKILL.md".source =
   "${pkgs.customPkgs.herdr-web-browser}/share/herdr-web-browser/agents/SKILL.md";`.
   `home/development/agent-rules/herdr-web-browser.md` (new): the decoded upstream
   `NOTE`. `home/development/agent-rules.nix`: a `webBrowserRule` list next to
   `steerRule` (line ~19), `lib.optional (config.programs.herdrSkill.enable or false)
   (builtins.readFile ./agent-rules/herdr-web-browser.md)`, appended to the Codex list
   only (line ~72), so the existing 32 KiB assert covers it.
   → verify: the built home has the skill file; the owner's built `.codex/AGENTS.md`
   contains the note file's whole text (`grep -F -f` over its lines, or a Python
   `in` check) and is under 32768 bytes; `.gemini/AGENTS.md` and the p620 `agent`
   account's `.codex/AGENTS.md` do not contain "herdr-web-browser".
   Deps: 1
   Traps: agy is not part of this (not asked for). Never `builtins.readFile` a package
   output (import from derivation).
   Skills: none

## Post-merge

1. Deploy p620 (`just p620`), then razer (`just deploy-via-p620 razer`).
2. On each host whose app is running (announce on the bus first; it opens a pane in
   the owner's window, closed afterwards): `herdr-app status` clean for the five mods;
   `programs.json` has Browser; serve a page with a marker on localhost; run the + menu
   entry's `run` argv (`herdr-web-browser menu-open`), open the page, and
   `herdr-app shot` shows the marker in a pane; log a console error after load, then
   `console` shows it; `herdr-web-browser stop`; close the pane. Nothing new in
   `~/.local/bin`, no Chrome for Testing under the state folder.

## Tests

- `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → rc 0
- the herdr-app-sync test derivation → passes
- `herdr-app check` on each of the five mods → passes
- the fake-profile `import-logins` check → refuses (patched)

## Rollback

Revert the merge commit and deploy. Remove `~/.config/herdr-app/mods/herdr-web-browser*`,
the `herdr-web-browser` entry in `~/.config/herdr-app/programs.json`, and the
`ctrl-alt-b` key in `keys.json` if it still says `mod.open:herdr-web-browser` (the
sync keeps destination-only entries); the browser profile is under
`~/.local/state/herdr/plugins/herdr-web-browser`.

## Deviations

- Step 1: the CLI patch is `nixos-managed.patch`, not `no-login-import.patch`. After codex-diff r1 it also
  compiles the share folder into the binary and points the native messaging host at a launcher in the package,
  so there is no `wrapProgram`.

## Evidence

- 1: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-web-browser` → rc 0, 96 tests pass, NOTE matches
- 1 red: `redgreen3782.sh` unpatched `import-logins --list` on a fake profile → lists made-up-3782.example, rc 0
- 1: `redgreen3782.sh` patched, strace of import-logins and 7 self-install commands → rc 1 each, 0 Chrome opens
- 1: `sed -n 518,532p src/main.rs` of the patched source → the refusal match precedes Config::load() and the dispatch
- 2 red: `bash pkgs/herdr-app-sync/test.sh <main herdr-app-sync>` → rc 1 (programs.json not merged)
- 2: `nix build .#nixosConfigurations.p620.pkgs.customPkgs.herdr-app-sync` (its check runs test.sh) → rc 0
- 3: `nix build .#nixosConfigurations.p620.config.system.build.toplevel` and razer → rc 0 each
- 3: `herdr-app check` on writable copies of the five built mods → 5 ok
- 3: `jq` on the built source → programs.json Browser runs the store binary with menu-open; keys ctrl-alt-b
- 3: `cat` of the built herdr-web-browser config.toml → store chromium 159, install_agents false, pipe, idle stop
- 4: `python3` on the built p620 home → owner .codex/AGENTS.md holds the whole note, 27414 bytes; .gemini lacks it
- 4: `nix build --impure` of the agent account Codex file, agentUser forced on → 24426 bytes, 0 herdr-web-browser
- 1: 18b5054bb
- 1 red: `cold3782.sh` on the previous build (the binary a pane runs) → extension not loaded, 1 executable in home
- 1: `cold3782.sh` on the new build, no HERDR_PLUGIN_ROOT → page text, 0 extension errors, console 1, 0 executables
- O2: `redgreen3782.sh` on the new build → import-logins and 7 self-install commands refused, 0 Chrome opens
- O2: `cold3782.sh` → native host manifest points into the store; nothing in .local/bin, no Chrome download
- O3: `ls` of the built p620 home → .claude/skills/herdr-web-browser/SKILL.md, 1481 bytes, from the pinned source
- O3: `python3` on the built p620 home → owner .codex/AGENTS.md has the note; the agent account file does not

## Review triage

- codex-plan r1: 7 findings
- codex-plan r1 F1 [blocker] reading the Codex note from the package output is import from derivation => fixed (59a14bb23)
- codex-plan r1 F2 herdrSkill.enable is undefined in the p620 agent profile => fixed (59a14bb23)
- codex-plan r1 F3 the settings mod still offers Set up agents, which bypasses install_agents = false => fixed (59a14bb23)
- codex-plan r1 F4 an absent cookie snapshot does not prove the refusal came first; plugin dirs override XDG => fixed (59a14bb23)
- codex-plan r1 F5 NOTE is an escaped ordinary string, not raw; compare the whole decoded note => fixed (59a14bb23)
- codex-plan r1 F6 checks pass even if + menu Browser opens nothing; O2 is post-merge => fixed (59a14bb23)
- codex-plan r1 F7 rollback omits the ctrl-alt-b key the sync keeps => fixed (59a14bb23)
- codex-diff r1: 4 findings
- codex-diff r1 F1 a pane runs the hidden wrapped binary, so the extension path is lost => fixed (18b5054bb)
- codex-diff r1 F2 every launch writes an executable native-host script into the state folder => fixed (18b5054bb)
- codex-diff r1 F3 evidence for steps 3, 4 and O3 is missing => fixed (plan/2026-12-16-3782-herdr-web-browser.md)
- codex-diff r1 F4 the settings mod still holds the unused login-import calls => fixed (18b5054bb)
