#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

parser="$script_dir/check-nix-syntax.sh"
mkdir -p "$tmp/syntax"/{.git,result-old,nested/result-local} "$tmp/bad-find"
printf '{ invalid = ; }\n' >"$tmp/syntax/.git/ignored.nix"
printf '{ invalid = ; }\n' >"$tmp/syntax/result-old/ignored.nix"
printf '{ invalid = ; }\n' >"$tmp/syntax/result-file.nix"
printf '{ valid = true; }\n' >"$tmp/syntax/nested/result-local/a file.nix"

(
  cd "$tmp/syntax"
  bash "$parser" >"$tmp/parse.out" 2>&1 || fail "valid fixture and pruned paths"
  [[ ! -s "$tmp/parse.out" ]] || fail "successful parse printed output"

  printf '{ invalid = ; }\n' >nested/result-local/'bad file.nix'
  if bash "$parser" >"$tmp/parse.out" 2>&1; then
    fail "malformed Nix passed"
  fi
  grep -Fq 'bad file.nix' "$tmp/parse.out" || fail "missing parser diagnostic"

  printf '#!/usr/bin/env bash\nexit 1\n' >"$tmp/bad-find/find"
  chmod +x "$tmp/bad-find/find"
  if PATH="$tmp/bad-find:$PATH" bash "$parser"; then
    fail "find failure passed"
  fi
)

repo="$tmp/repo"
bin="$tmp/bin"
mkdir -p "$repo"/{scripts,hosts,modules,home,Users,secrets} "$bin"
cp "$parser" "$script_dir/validate-config.sh" "$repo/scripts/"
printf '{}\n' >"$repo/flake.nix"
touch "$repo/flake.lock" "$repo/secrets/test.age"

# A restricted PATH keeps quick-mode dependency checks honest and all
# builds, secret probes, and network operations inside the mocks.
for tool in bash env date dirname find nix-instantiate tee; do
  ln -s "$(command -v "$tool")" "$bin/$tool"
done
cat >"$bin/mock" <<'MOCK'
#!/usr/bin/env bash
set -eu
tool="${0##*/}"
printf '%s %s\n' "$tool" "$*" >>"$CALLS"
case "$tool $*" in
  'timeout '*) shift; exec "$@" ;;
  'nix flake check --show-trace' | 'nix build .#nixosConfigurations.'*'.config.system.build.toplevel --show-trace' | \
    'nix eval .#nixosConfigurations.'*'.options.home-manager --json' | \
    'agenix -d secrets/test.age' | 'ping -c 1 -W 2 '*) exit 0 ;;
  'nix eval --raw --no-update-lock-file --option allow-import-from-derivation false .#nixosConfigurations.'*'.config.system.build.toplevel.outPath')
    if [[ "$SCENARIO" == host-eval-fails && "$*" == *'.#nixosConfigurations.p510.'* ]]; then
      echo "Mock evaluation error" >&2
      exit 1
    fi
    printf '/nix/store/mock-system\n'
    ;;
  'nix flake show --json')
    if [[ "$SCENARIO" == empty ]]; then
      printf '{"packages":{"x86_64-linux":{}}}\n'
    else
      printf '{"packages":{"x86_64-linux":{"first":{},"second":{}},"aarch64-linux":{"other":{}}}}\n'
      [[ "$SCENARIO" != enumeration-fails ]]
    fi
    ;;
  'nix build .#first --show-trace') [[ "$SCENARIO" != first-build-fails ]] ;;
  'nix build .#second --show-trace') exit 0 ;;
  *) echo "Unexpected mock call: $tool $*" >&2; exit 99 ;;
esac
MOCK
chmod +x "$bin/mock"
for tool in nix timeout; do
  ln -s mock "$bin/$tool"
done

run_validator() {
  local scenario="$1" expected="$2" status=0
  shift 2
  : >"$tmp/calls"
  PATH="$bin" TMPDIR="$tmp" CALLS="$tmp/calls" SCENARIO="$scenario" bash "$repo/scripts/validate-config.sh" "$@" \
    >"$tmp/validator.out" 2>&1 || status=$?
  if [[ "$status" != "$expected" ]]; then
    cat "$tmp/validator.out" >&2
    fail "$scenario returned $status, expected $expected"
  fi
}

run_validator quick 0 --quick --timeout 17
for host in razer p510 p620; do
  args="eval --raw --no-update-lock-file --option allow-import-from-derivation false .#nixosConfigurations.$host.config.system.build.toplevel.outPath"
  printf 'timeout 17 nix %s\nnix %s\n' "$args" "$args"
done >"$tmp/quick-expected"
diff -u "$tmp/quick-expected" "$tmp/calls"
grep -Eq 'Passed tests \(4\).*check_dependencies validate_flake_structure test_syntax test_host_output_paths$' "$tmp/validator.out"

run_validator host-eval-fails 1 --quick --timeout 17
diff -u "$tmp/quick-expected" "$tmp/calls"
grep -Eq 'Failed tests \(1\).*test_host_output_paths$' "$tmp/validator.out"
grep -Fq 'Mock evaluation error' "$tmp/validator.out"

printf '{ invalid = ; }\n' >"$repo/bad.nix"
run_validator syntax-fails 1 --quick --timeout 17
grep -Eq 'Failed tests \(1\).*test_syntax$' "$tmp/validator.out"
grep -Fq 'bad.nix' "$tmp/validator.out"
rm "$repo/bad.nix"

for tool in agenix ping; do
  ln -s mock "$bin/$tool"
done
for tool in basename jq; do
  ln -s "$(command -v "$tool")" "$bin/$tool"
done

run_validator first-build-fails 1
grep -Eq 'Failed tests \(1\).*test_packages$' "$tmp/validator.out"
grep -Fq 'Package second builds successfully' "$tmp/validator.out"
grep -Fxq 'timeout 60 nix build .#first --show-trace' "$tmp/calls"
grep -Fxq 'timeout 60 nix build .#second --show-trace' "$tmp/calls"
grep -Fxq 'timeout 300 nix flake check --show-trace' "$tmp/calls"
grep -Fxq 'agenix -d secrets/test.age' "$tmp/calls"
for host in razer p510 p620; do
  grep -Fxq "timeout 300 nix build .#nixosConfigurations.$host.config.system.build.toplevel --show-trace" "$tmp/calls"
  grep -Fxq "timeout 300 nix eval .#nixosConfigurations.$host.options.home-manager --json" "$tmp/calls"
  grep -Fxq "ping -c 1 -W 2 $host" "$tmp/calls"
done

run_validator enumeration-fails 1
grep -Eq 'Failed tests \(1\).*test_packages$' "$tmp/validator.out"
grep -Fxq 'nix flake show --json' "$tmp/calls"
if grep -Eq '^nix build \.#[^. ]+ --show-trace$' "$tmp/calls"; then
  fail "package builds ran after enumeration failed"
fi

run_validator empty 0
grep -Fq 'No custom packages found to test' "$tmp/validator.out"
if grep -Eq '^nix build \.#[^. ]+ --show-trace$' "$tmp/calls"; then
  fail "package builds ran for an empty package list"
fi

echo "Validation fixtures passed"
