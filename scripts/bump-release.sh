#!/usr/bin/env bash
set -euo pipefail

# Bump versions.env and PKGBUILDs to a new upstream Linux stable release.
NEW_VER="${1:?Usage: bump-release.sh <new_kernel_version> (e.g. 7.3.11)}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! "$NEW_VER" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
  echo "ERROR: Expected X.Y.Z kernel version, got '$NEW_VER'" >&2
  exit 1
fi
MAJOR="${BASH_REMATCH[1]}"
MINOR="${BASH_REMATCH[2]}"
SERIES="${MAJOR}.${MINOR}"
TARBALL_NAME="linux-${NEW_VER}.tar.xz"
TARBALL_URL="https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/${TARBALL_NAME}"
SUMS_URL="https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/sha256sums.asc"

echo "Fetching sha256sums.asc from ${SUMS_URL}..."
SHA256="$(curl -fSL "$SUMS_URL" | awk -v f="$TARBALL_NAME" '$2 == f { print $1; exit }')"
if [[ -z "$SHA256" ]]; then
  echo "ERROR: Could not find SHA256 for ${TARBALL_NAME} in ${SUMS_URL}" >&2
  exit 1
fi
echo "Verified SHA256: ${SHA256}"

# Update versions.env
sed -i \
  -e "s|^KERNEL_VERSION=.*|KERNEL_VERSION=${NEW_VER}|" \
  -e "s|^KERNEL_MAJOR=.*|KERNEL_MAJOR=${MAJOR}|" \
  -e "s|^KERNEL_SERIES=.*|KERNEL_SERIES=${SERIES}|" \
  -e "s|^KERNEL_TARBALL_URL=.*|KERNEL_TARBALL_URL=${TARBALL_URL}|" \
  -e "s|^KERNEL_TARBALL_SHA256=.*|KERNEL_TARBALL_SHA256=${SHA256}|" \
  -e "s|^PKGREL=.*|PKGREL=1|" \
  "$REPO_ROOT/versions.env"

# Sync pkgver/pkgrel/sha256 in both kernel PKGBUILDs
for pb in "$REPO_ROOT/pkgbuilds/linux-lenovo81d1/PKGBUILD" "$REPO_ROOT/pkgbuilds/linux-lenovo81d1-portable/PKGBUILD"; do
  sed -i \
    -e "s|^pkgver=.*|pkgver=${NEW_VER}|" \
    -e "s|^pkgrel=.*|pkgrel=1|" \
    -e "s|^_kernel_sha256=.*|_kernel_sha256='${SHA256}'|" \
    "$pb"
done

echo "Updated versions.env and PKGBUILDs to Linux ${NEW_VER}-1."
echo "Next: check if ARCH_CONFIG_REF should also be bumped, commit, push to run validate.yml, then tag v${NEW_VER}-1."
