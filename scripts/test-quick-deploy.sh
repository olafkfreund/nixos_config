#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
real_just=$(command -v just)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/scripts"
cp "$repo/Justfile" "$tmp/"

cat >"$tmp/bin/git" <<'MOCK'
#!/usr/bin/env bash
case "$*" in
  'branch --show-current') echo main ;;
  'rev-parse --short HEAD') echo abc123 ;;
  *) exit 1 ;;
esac
MOCK
cat >"$tmp/bin/nix" <<'MOCK'
#!/usr/bin/env bash
echo "nix $*" >>"$TEST_CALLS"
[[ ${EVAL_FAIL:-0} == 0 ]] || exit 1
echo /nix/store/expected-system.drv
MOCK
cat >"$tmp/bin/nix-store" <<'MOCK'
#!/usr/bin/env bash
echo "nix-store $*" >>"$TEST_CALLS"
echo /nix/store/expected-system
MOCK
cat >"$tmp/bin/ssh" <<'MOCK'
#!/usr/bin/env bash
echo "ssh $*" >>"$TEST_CALLS"
echo "$RUNNING_PATH"
exit "${LOOKUP_EXIT:-0}"
MOCK
cat >"$tmp/bin/just" <<'MOCK'
#!/usr/bin/env bash
echo "just $*" >>"$TEST_CALLS"
MOCK
cat >"$tmp/scripts/sync-remote-checkout.sh" <<'MOCK'
#!/usr/bin/env bash
echo "sync $*" >>"$TEST_CALLS"
MOCK
chmod +x "$tmp/bin/"* "$tmp/scripts/sync-remote-checkout.sh"

export PATH="$tmp/bin:$PATH" TEST_CALLS="$tmp/calls"
cd "$tmp"

eval_call='nix path-info --derivation --no-update-lock-file .#nixosConfigurations.razer.config.system.build.toplevel'
output_call='nix-store --query --outputs /nix/store/expected-system.drv'
lookup_call='ssh razer readlink /run/current-system'

assert_calls() {
  printf '%s\n' "$@" | diff -u - "$TEST_CALLS"
  : >"$TEST_CALLS"
}

RUNNING_PATH=/nix/store/expected-system "$real_just" quick-deploy razer
assert_calls "$eval_call" "$output_call" "$lookup_call" 'sync around razer -- true'

RUNNING_PATH=/nix/store/other-system "$real_just" quick-deploy razer
assert_calls "$eval_call" "$output_call" "$lookup_call" 'just razer'

RUNNING_PATH=/nix/store/expected-system LOOKUP_EXIT=1 "$real_just" quick-deploy razer
assert_calls "$eval_call" "$output_call" "$lookup_call" 'just razer'

if EVAL_FAIL=1 "$real_just" quick-deploy razer; then
  echo 'quick-deploy accepted a failed evaluation' >&2
  exit 1
fi
assert_calls "$eval_call"

echo 'quick-deploy tests passed'
