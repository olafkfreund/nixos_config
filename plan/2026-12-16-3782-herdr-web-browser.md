---
status: draft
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
  - pkgs/herdr-web-browser/no-login-import.patch
  - pkgs/herdr-web-browser/settings-no-logins.patch
  - pkgs/default.nix
  - pkgs/herdr-app-sync/herdr-app-sync.sh
  - pkgs/herdr-app-sync/test.sh
  - home/development/herdr-app.nix
  - home/development/herdr.nix
  - home/development/agent-rules.nix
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
- `import-logins` refuses before it reads anything; the settings mod drops its login
  section.
- The binary is wrapped with `HERDR_PLUGIN_ROOT=$out/share/herdr-web-browser`
  (`desktop/`, `extension/`, and the extracted `agents/SKILL.md` and
  `agents/codex-note.md`).
- Five desktop mods, with `"__HERDR_BROWSER_BIN__"` replaced by the wrapped binary.
- `config.toml`: `chrome_path` = `pkgs.chromium`, `install_agents = false`,
  `control = "pipe"`, `stop_when_idle = true`. No downloads, no TCP port, nothing in
  `~/.local/bin`.
- herdr-app-sync merges a managed `programs.json` (Browser in the + menu);
  `ctrl-alt-b` opens the browser menu.
- Claude Code skill in `.claude/skills/herdr-web-browser/`; Codex note in
  `.codex/AGENTS.md`. p620 and razer only (`programs.herdrSkill`).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 herdr-app's + menu has Browser and it shows a local page beside the agent | after the deploy on p620: `herdr-app status` clean for the five mods, `programs.json` has Browser, and `herdr-web-browser open` of a local page then `screenshot` gives a PNG; razer status clean | post-merge |
| O2 program, mods and key come from the repository; no runtime downloads or self-install; nixpkgs Chromium | `herdr-app check` passes on the five built mods; built `config.toml` has the store Chromium, `install_agents = false`, `control = "pipe"`; the patched `import-logins` refuses on a fake profile; the herdr-app-sync test covers `programs.json` | pre-merge |
| O3 agents' access installed from the repository | the built home has `.claude/skills/herdr-web-browser/SKILL.md`; `.codex/AGENTS.md` has the herdr-web-browser section and builds under 32 KiB | pre-merge |

## Steps

1. `pkgs/herdr-web-browser/default.nix` (new), the two patches, and
   `pkgs/default.nix` (next to `herdr-gitview`, line ~142): the package as above.
   - `no-login-import.patch` on `src/main.rs`: the first statement of the
     `Cmd::ImportLogins { .. } =>` arm (line ~815) returns
     `Err("import-logins is disabled in this build (#3782)".into())`, so
     `logins::profiles`, `logins::sites`, `logins::import` and `snapshot()` never run.
   - `settings-no-logins.patch` on `desktop/herdr-web-browser-settings/main.js`:
     remove the "Sign in with your Google Chrome logins" section and the
     `import-logins` calls (lines ~59, ~78, ~117-126, ~177-188), so the view still
     loads.
   - `postInstall`: copy `desktop/` and `extension/` to `$out/share/herdr-web-browser`,
     replace `"__HERDR_BROWSER_BIN__"` in each mod's `main.js` with the JSON-quoted
     wrapped binary path, and extract the `SKILL` and `NOTE` raw strings from
     `src/agent_setup.rs` into `$out/share/herdr-web-browser/agents/`, failing the
     build if either is empty. `wrapProgram` sets `HERDR_PLUGIN_ROOT`.
   - `passthru.mods` lists the five mod names.
   → verify: build the package; `herdr-web-browser --help` lists commands; red/green
   on a **fake** profile only: a throwaway `HOME` with a fake
   `.config/google-chrome/Local State` and `Default/Cookies` (one made-up row),
   `XDG_STATE_HOME` and `XDG_CONFIG_HOME` in it too. The unpatched build lists the
   made-up site (red); the patched one exits non-zero with "disabled in this build"
   and leaves no `chrome-cookies.sqlite` in the state folder (green). Never run
   `import-logins` against the real home.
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
   `home/development/agent-rules.nix`: a `webBrowserRule` list next to `steerRule`
   (line ~19), present only when `config.programs.herdrSkill.enable`, holding the
   extracted `codex-note.md`, appended to the Codex list only (line ~72).
   → verify: the built home has the skill file; the built `.codex/AGENTS.md`
   contains "herdr-web-browser" and the 32 KiB assert passes (build succeeds);
   `.gemini/AGENTS.md` does not contain it.
   Deps: 1
   Traps: agy is not part of this (not asked for).
   Skills: none

## Post-merge

1. Deploy p620 (`just p620`), then razer (`just deploy-via-p620 razer`).
2. On p620: `herdr-app status` clean for the five mods; `programs.json` has Browser;
   serve a test page on localhost, `herdr-web-browser open http://localhost:<port> --show`,
   log a console error after it loads, then `console` shows it and `screenshot`
   writes a PNG; `herdr-web-browser stop`. Nothing new in `~/.local/bin`, no
   `chrome-for-testing` under the state folder. razer: `herdr-app status` clean.

## Tests

- `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → rc 0
- the herdr-app-sync test derivation → passes
- `herdr-app check` on each of the five mods → passes
- the fake-profile `import-logins` check → refuses (patched)

## Rollback

Revert the merge commit and deploy. Remove `~/.config/herdr-app/mods/herdr-web-browser*`
and the `herdr-web-browser` entry in `~/.config/herdr-app/programs.json` by hand if
they remain; the browser profile is under `~/.local/state/herdr/plugins/herdr-web-browser`.

## Deviations

None yet.

## Evidence

## Review triage
