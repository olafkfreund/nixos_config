#!/usr/bin/env bash
set -euo pipefail

# Citrix Workspace Fetch Helper
# This script helps download and prepare Citrix Workspace for NixOS

VERSION="26.11.0.53"
TARBALL="linuxx64-${VERSION}.tar.gz"
DOWNLOAD_DIR="$(cd "$(dirname "$0")" && pwd)"
OVERLAY_FILE="${DOWNLOAD_DIR}/../../overlays/citrix-workspace.nix"
TARBALL_PATH="${DOWNLOAD_DIR}/${TARBALL}"

echo "=== Citrix Workspace Download Helper ==="
echo ""
echo "Version: ${VERSION}"
echo "Target directory: ${DOWNLOAD_DIR}"
echo ""

# Check if tarball exists
if [ -f "${TARBALL_PATH}" ]; then
  echo "✅ Package already exists:"
  echo "   - ${TARBALL_PATH}"
  echo ""
  # Check the download against the overlay's pin; never replace the pin from here.
  SRI_HASH=$(nix hash file "${TARBALL_PATH}")
  PINNED=$(sed -n 's/^ *sha256 = "\(sha256-[^"]*\)";.*/\1/p' "${OVERLAY_FILE}" | head -1)
  echo "SHA256:  ${SRI_HASH}"
  echo "Pinned:  ${PINNED}"
  if [ "${SRI_HASH}" != "${PINNED}" ]; then
    echo ""
    echo "❌ The download does not match the overlay's hash. Download it again; run update-hashes.sh only when you"
    echo "   are moving to a new version on purpose."
    exit 1
  fi
  echo ""
  echo "✅ Matches the overlay. Add it to the build host's store (p620):"
  echo "   nix-store --add-fixed sha256 ${TARBALL_PATH}"
  exit 0
fi

# Show what's missing
echo "❌ Missing Citrix Workspace package!"
echo ""
echo "📥 Manual Download Required:"
echo ""
echo "1. Open your browser and navigate to:"
echo "   https://www.citrix.com/downloads/workspace-app/betas-and-tech-previews/workspace-app-tp-for-linux.html"
echo ""
echo "2. Accept the Citrix End User License Agreement (EULA)"
echo ""
echo "3. Download the Citrix Workspace app for version ${VERSION}:"
echo "   ✗ Citrix Workspace app (Full Package - tar.gz): ${TARBALL}"
echo ""
echo "   Note: USB support is included in the main package."
echo "         Do NOT download the separate .deb USB package."
echo ""
echo "4. Move the downloaded file to:"
echo "   ${DOWNLOAD_DIR}/"
echo ""
echo "5. Add it to the build host's store (p620 only; razer receives it with just deploy-via-p620 razer):"
echo "   nix-store --add-fixed sha256 ${TARBALL_PATH}"
echo ""
echo "6. Run this script again to check the hash"
echo ""
echo "Alternative: If version ${VERSION} is not available, download the latest version"
echo "and update the VERSION variable in this script and the overlay (overlays/citrix-workspace.nix)."
echo ""

exit 1
