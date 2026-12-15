#!/usr/bin/env bash
set -euo pipefail

# Citrix Workspace hash helper: sets the overlay's sha256 from the tarball of the overlay's version.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OVERLAY_FILE="${ROOT_DIR}/overlays/citrix-workspace.nix"

VERSION=$(sed -n 's/^ *version = "\([0-9.]*\)";.*/\1/p' "${OVERLAY_FILE}" | head -1)
if [ -z "${VERSION}" ]; then
  echo "❌ No version = \"…\" line in ${OVERLAY_FILE}" >&2
  exit 1
fi
TARBALL="${SCRIPT_DIR}/linuxx64-${VERSION}.tar.gz"

if [ ! -f "${TARBALL}" ]; then
  echo "❌ ${TARBALL} not found. Run ./pkgs/citrix-workspace/fetch-citrix.sh for the download steps." >&2
  exit 1
fi

echo "Computing the SHA256 of ${TARBALL}..."
SRI_HASH=$(nix hash convert --to sri --hash-algo sha256 "$(nix-prefetch-url "file://${TARBALL}" 2>/dev/null)")
echo "SHA256: ${SRI_HASH}"

# Replace whatever hash is there; | is the sed delimiter because SRI hashes contain /.
sed -i "s|sha256 = \"[^\"]*\";|sha256 = \"${SRI_HASH}\";|" "${OVERLAY_FILE}"
echo "✅ Updated ${OVERLAY_FILE}"
echo ""
echo "Next:"
echo "  nix-store --add-fixed sha256 ${TARBALL}   # on p620, the build host"
echo "  git add overlays/citrix-workspace.nix && git commit"
echo "  just p620 && just deploy-via-p620 razer      # razer receives the tarball with the deploy"
