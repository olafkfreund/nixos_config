#!/usr/bin/env bash
# Run: bash modules/programs/claude-coder-guard.test.sh   (needs jq on PATH)
# Checks the coder guard (#2079) against commands it must block and commands
# it must let through. Exit 1 on any mismatch.
here=$(dirname "$0")
guard=$(mktemp)
trap 'rm -f "$guard"' EXIT
sed 's#@jq@#jq#' "$here/claude-coder-guard.sh" >"$guard"

fail=0
t() {
  printf '{"tool_input":{"command":%s}}' "$(jq -Rn --arg c "$2" '$c')" | bash "$guard" 2>/dev/null
  r=$?
  if [ "$r" != "$1" ]; then
    echo "FAIL got=$r want=$1: $2"
    fail=1
  fi
}

while IFS= read -r c; do t 2 "$c"; done <<'BLOCK'
nixos-rebuild switch --flake .#p620
nixos-rebuild --help
sudo nh os switch .
nhs p620
/nix/var/nix/profiles/system/activate
sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
nix-env -p /nix/var/nix/profiles/system --set /nix/store/x
just quick-deploy p620
just deploy-via-p620 razer
just p510
just --justfile Justfile p620
just update-commit-deploy
just gc
just cleanup
just GENERATIONS=3 cleanup
just -f Justfile gc
just boot-space-clean razer
just fix-agenix-remote razer
just p510-clear-sessions
just update
just update-commit
just build-on-p620 razer
just _sign-drv razer
AGENT_BUS_ANNOUNCED=1 just gc
just --set GENERATIONS 3 cleanup
just --justfile=Justfile gc
just -q gc
nix-collect-garbage -d
nix store gc
nix store optimise
nix-store --gc
nix-store --optimise
nix-store --delete /nix/store/x
reboot
sudo reboot
sudo -n reboot
env reboot
timeout 5 reboot
bash -c reboot
bash -c 'sudo reboot'
(reboot)
true; poweroff
x && reboot
/run/current-system/sw/bin/reboot
shutdown -h now
halt
systemctl reboot
systemctl halt
systemctl kexec
systemctl restart foo
systemctl --user stop x
systemctl try-restart foo
systemctl reload-or-restart foo
systemctl enable --now foo
git commit -m x
cd x && git commit -qa -F -
git -C . push
git -c user.name=x commit -m y
git checkout main
git switch -c x
git stash
git stash push
git stash pop
git reset --hard HEAD
git rebase main
git merge x
git branch -D x
git update-ref refs/heads/x HEAD
git restore file
git clean -fdx
./scripts/sync-remote-checkout.sh sync razer abc
bash scripts/sync-remote-checkout.sh around razer -- true
just status _x sync-remote-checkout
git add -A
git -C . add -- file
git rm -- file
git mv old new
git update-index --assume-unchanged file
git read-tree HEAD
git apply --index patch.diff
git apply --cached patch.diff
git apply --3way patch.diff
git apply -3 patch.diff
git apply -v3 patch.diff
git apply --intent-to-add patch.diff
git apply -N patch.diff
git apply -vN patch.diff
git apply --check --apply --index patch.diff
git apply --index --apply --check patch.diff
git apply --check --no-check --index patch.diff
git apply --exclude --check --index patch.diff
git apply --summary --apply --cached patch.diff
BLOCK

while IFS= read -r c; do t 0 "$c"; done <<'ALLOW'
just check-syntax
just test-host razer
just test-host p620
just validate
just boot-space
just check-updates
just status
just --list
nix build .#x
nix eval --raw .#x
nix flake check
git status
git diff
git diff --cached
git diff HEAD -- switch.nix
git log --oneline -3
git log --grep commit
git log -- stash.nix
git apply patch.diff
git apply --check --index patch.diff
git apply --check --intent-to-add patch.diff
git apply -N --no-intent-to-add patch.diff
git apply --stat --cached patch.diff
git apply --numstat --3way patch.diff
git apply --summary --index patch.diff
git apply --index --no-index patch.diff
git apply -- --index
git apply -p3 patch.diff
git stash list
git branch --show-current
systemctl status foo
systemctl --user list-units
systemctl is-active x && echo started
grep -rn restart modules/
rg 'git push' docs/
grep -rn "git commit" .
rg reboot docs/
rg -n nhs docs/
ls | grep nhs
echo nhs-config
cat plan/x.md
nix-env -iA nixpkgs.systemd
ALLOW

# /etc/claude-code/hooks/coder-guard runs as `hook-log coder closed 3 <guard>` inside a 5 s hook (herdr-team,
# agent-mcp; #3769): a guard that hangs is denied and logged before that deadline.
hlx=$(mktemp -d)
sed -e '1i #!/usr/bin/env bash' -e 's#@coreutils@/bin/##g' -e 's#@jq@#jq#g' -e 's#@sed@#sed#g' -e 's#@flock@#flock#g' \
  "$here/hook-log.sh" >"$hlx/hook-log"
printf '%s\n' '#!/usr/bin/env bash' 'cat >/dev/null; sleep 20' >"$hlx/slow"
chmod +x "$hlx/hook-log" "$hlx/slow"
rc=0
printf '%s' '{"tool_name":"Bash","tool_input":{"command":"git status"}}' \
  | XDG_STATE_HOME="$hlx/state" timeout 5 "$hlx/hook-log" coder closed 3 "$hlx/slow" 2>/dev/null || rc=$?
outcome=$(jq -r .outcome "$hlx/state/claude-hooks/blocks.jsonl" 2>/dev/null)
if [ "$rc" != 2 ] || [ "$outcome" != timeout ]; then
  echo "FAIL coder under hook-log in a 5 s hook: rc $rc, logged ${outcome:-nothing}"
  fail=1
fi
rm -rf "$hlx"

[ "$fail" = 0 ] && echo "coder guard: all cases pass"
exit $fail
