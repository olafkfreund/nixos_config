#!/usr/bin/env bash
# Mint the agent user's bus identity and store it as secrets/agent-bus.age (#3677 step 6).
# Run as the owner on p620, from the repository: it reads the owner's registration and admin tokens, registers
# one Matrix account, invites it to #agents, and pipes MATRIX_USER_ID and MATRIX_ACCESS_TOKEN into agenix.
# Nothing secret is printed. Usage: scripts/agent-bus-enrol.sh [name]   (default: agent-p620)
set -euo pipefail
name=${1:-agent-p620}
cd "$(git rev-parse --show-toplevel)"
out=secrets/agent-bus.age
[ ! -e "$out" ] || {
  echo "$out exists; remove it first to mint a new identity" >&2; exit 1
}
for f in /run/agenix/matrix-registration-token /run/agenix/agent-bus-matrix-token; do
  [ -r "$f" ] || {
    echo "cannot read $f (run as the owner on p620)" >&2; exit 1
  }
done
bus=$(nix build --no-link --print-out-paths .#nixosConfigurations.p620.pkgs.customPkgs.agent-bus-mcp)
python=$(sed -n 's/^exec "\([^"]*\)".*/\1/p' "$bus/bin/agent-bus-mcp")

creds=$(MATRIX_HOMESERVER=https://matrix.freundcloud.org.uk MATRIX_SERVER_NAME=freundcloud.org.uk \
  MATRIX_REGISTRATION_TOKEN_FILE=/run/agenix/matrix-registration-token \
  MATRIX_ADMIN_TOKEN_FILE=/run/agenix/agent-bus-matrix-token \
  PYTHONPATH="$bus/share/agent-bus-mcp" "$python" -I -c '
import os, sys
sys.path.insert(0, os.environ["PYTHONPATH"])
import agent_bus_mcp as bus
name = sys.argv[1]
user_id, token = bus._register(name)
os.environ["MATRIX_USER_ID"], os.environ["MATRIX_ACCESS_TOKEN"] = user_id, token
client = bus._client(name)
bus._join(client, bus._resolve(client, "#agents"))
print(f"MATRIX_USER_ID={user_id}\nMATRIX_ACCESS_TOKEN={token}")
' "$name")

# agenix writes stdin when it is not a terminal.
printf '%s\n' "$creds" | agenix -e "$out"
unset creds
git add -N "$out"
echo "Stored $out for $name and joined it to #agents. Deploy p620 to give it to the agent user."
