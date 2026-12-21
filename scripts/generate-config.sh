#!/usr/bin/env bash
set -euo pipefail

# Generate and verify .config for either 'personal' or 'portable'.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VARIANT="${1:?Usage: generate-config.sh <personal|portable> <kernel_src_dir> <arch_base_config>}"
KSRC="${2:?Usage: generate-config.sh <personal|portable> <kernel_src_dir> <arch_base_config>}"
BASE_CFG="${3:?Usage: generate-config.sh <personal|portable> <kernel_src_dir> <arch_base_config>}"

if [[ "$VARIANT" != "personal" && "$VARIANT" != "portable" ]]; then
  echo "ERROR: Unknown variant '$VARIANT' (expected personal or portable)" >&2
  exit 1
fi

cp "$BASE_CFG" "$KSRC/.config"

# For Personal, prune unused hardware modules using the version-controlled keep list.
if [[ "$VARIANT" == "personal" ]]; then
  TMP_LSMOD="$(mktemp)"
  trap 'rm -f "$TMP_LSMOD"' EXIT
  {
    printf '%-24s %8s %2s\n' "Module" "Size" "Used"
    awk 'NF && $1 !~ /^#/ { printf "%-24s %8d %2d\n", $1, 16384, 0 }' "$REPO_ROOT/configs/keep-modules.list"
  } > "$TMP_LSMOD"
  echo "Running localmodconfig for personal using configs/keep-modules.list..."
  # Avoid SIGPIPE (141) from `yes` under `set -o pipefail` while preserving make's exit code.
  { yes "" || true; } | make -C "$KSRC" LLVM=1 LLVM_IAS=1 LSMOD="$TMP_LSMOD" localmodconfig >/dev/null
fi

shopt -s nullglob
FRAGS=("$REPO_ROOT/configs/common/"*.frag "$REPO_ROOT/configs/${VARIANT}/"*.frag)
shopt -u nullglob

echo "Merging ${#FRAGS[@]} config fragments for ${VARIANT}..."
"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KSRC" "$KSRC/.config" "${FRAGS[@]}"

echo "Running make LLVM=1 LLVM_IAS=1 olddefconfig..."
make -C "$KSRC" LLVM=1 LLVM_IAS=1 olddefconfig

echo "Verifying surviving Kconfig options..."
python3 "$REPO_ROOT/scripts/verify-config.py" "$VARIANT" "$KSRC/.config"
