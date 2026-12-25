# shellcheck shell=bash
# Source this before a deploy: NIX_CONFIG then names the file with the GitHub token instead of holding the token.
# nh copies NIX_CONFIG onto the sudo command line, and sudo logs it (#3954). A token inherited from a program that
# started before that fix is dropped; other settings stay. NIX_TOKEN_CONF exists for the tests only.
nix_token_conf=${NIX_TOKEN_CONF:-/run/nix-github-token.conf}
NIX_CONFIG=$(printf '%s\n' "${NIX_CONFIG:-}" \
  | grep -vE '^[[:space:]]*(extra-)?access-tokens[[:space:]]*=|^[[:space:]]*$' \
  | grep -vxF "!include $nix_token_conf" || true)
if [ -r "$nix_token_conf" ]; then
  NIX_CONFIG="${NIX_CONFIG:+$NIX_CONFIG
}!include $nix_token_conf"
fi
if [ -n "$NIX_CONFIG" ]; then export NIX_CONFIG; else unset NIX_CONFIG; fi
unset nix_token_conf
