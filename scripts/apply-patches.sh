#!/usr/bin/env bash
set -euo pipefail

# Apply patches/series strictly with zero fuzz.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${1:?Usage: apply-patches.sh <kernel_src_dir>}"
SERIES="$REPO_ROOT/patches/series"

if [[ ! -d "$SRC_DIR" ]]; then
  echo "ERROR: Kernel source directory not found: $SRC_DIR" >&2
  exit 1
fi
if [[ ! -f "$SERIES" ]]; then
  echo "ERROR: Patch series file not found: $SERIES" >&2
  exit 1
fi

count=0
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%%#*}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [[ -z "$line" ]] && continue
  patch_file="$REPO_ROOT/patches/$line"
  if [[ ! -f "$patch_file" ]]; then
    echo "ERROR: Missing patch file: $patch_file" >&2
    exit 1
  fi
  echo "Applying patch: $line"
  patch --batch --forward -Np1 --fuzz=0 -d "$SRC_DIR" < "$patch_file"
  count=$((count + 1))
done < "$SERIES"

echo "Applied ${count} patches cleanly (--fuzz=0)."
