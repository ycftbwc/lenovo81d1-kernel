#!/usr/bin/env bash
set -euo pipefail

# Download and SHA256-verify pinned Linux kernel tarball + Arch base config.
# Guarded so it cannot accidentally download the kernel source on the local PC.
if [[ "${ALLOW_KERNEL_DOWNLOAD:-0}" != "1" ]]; then
  echo "ERROR: Refusing to download kernel source locally." >&2
  echo "Set ALLOW_KERNEL_DOWNLOAD=1 only in CI or an authorized build environment." >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "$REPO_ROOT/versions.env"

DEST_DIR="${1:-$REPO_ROOT/work}"
CACHE_DIR="${CACHE_DIR:-$DEST_DIR/cache}"
mkdir -p "$DEST_DIR" "$CACHE_DIR"

TARBALL="$CACHE_DIR/linux-${KERNEL_VERSION}.tar.xz"
BASE_CONFIG="$CACHE_DIR/config.x86_64-${ARCH_CONFIG_REF}"
SRC_DIR="$DEST_DIR/linux-${KERNEL_VERSION}"

if [[ ! -f "$TARBALL" ]]; then
  echo "Downloading Linux ${KERNEL_VERSION} tarball..."
  curl -fSL --retry 3 -o "$TARBALL.tmp" "$KERNEL_TARBALL_URL"
  mv "$TARBALL.tmp" "$TARBALL"
fi
echo "${KERNEL_TARBALL_SHA256}  ${TARBALL}" | sha256sum -c -

if [[ ! -f "$BASE_CONFIG" ]]; then
  echo "Downloading Arch base config (${ARCH_CONFIG_REF})..."
  curl -fSL --retry 3 -o "$BASE_CONFIG.tmp" "$ARCH_CONFIG_URL"
  mv "$BASE_CONFIG.tmp" "$BASE_CONFIG"
fi
echo "${ARCH_CONFIG_SHA256}  ${BASE_CONFIG}" | sha256sum -c -

rm -rf "$SRC_DIR"
echo "Extracting ${TARBALL} into ${DEST_DIR}..."
tar -xf "$TARBALL" -C "$DEST_DIR"
cp "$BASE_CONFIG" "$DEST_DIR/config.x86_64"
echo "Ready: $SRC_DIR"
