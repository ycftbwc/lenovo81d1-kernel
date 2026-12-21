#!/usr/bin/env bash
set -euo pipefail

# Boot-test a built kernel image in QEMU with a CPU model that has NO AVX.
VARIANT="${1:?Usage: qemu-boot-test.sh <personal|portable> <path/to/vmlinuz>}"
VMLINUZ="${2:?Usage: qemu-boot-test.sh <personal|portable> <path/to/vmlinuz>}"

if [[ ! -f "$VMLINUZ" ]]; then
  echo "ERROR: vmlinuz not found: $VMLINUZ" >&2
  exit 1
fi
command -v qemu-system-x86_64 >/dev/null || { echo "ERROR: qemu-system-x86_64 missing" >&2; exit 1; }
command -v cpio >/dev/null || { echo "ERROR: cpio missing" >&2; exit 1; }

BUSYBOX_BIN="$(command -v busybox || true)"
if [[ -x /bin/busybox ]]; then
  BUSYBOX_BIN="/bin/busybox"
fi
if [[ -z "$BUSYBOX_BIN" ]]; then
  echo "ERROR: busybox binary not found (install busybox-static)" >&2
  exit 1
fi

case "$VARIANT" in
  personal)
    # Goldmont Plus scalar feature subset: strictly NO AVX / AVX2 / FMA / BMI.
    CPU_MODEL="Nehalem,+movbe,+fsgsbase,+rdrand,+rdseed,+clflushopt,+rdpid,+3dnowprefetch"
    ;;
  portable)
    # Strict x86-64-v2 baseline: NO AVX / MOVBE / FSGSBASE.
    CPU_MODEL="Nehalem"
    ;;
  *)
    echo "ERROR: Unknown variant '$VARIANT' (expected personal or portable)" >&2
    exit 1
    ;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/initramfs/"{bin,proc,sys,dev}
cp "$BUSYBOX_BIN" "$WORK/initramfs/bin/busybox"
chmod +x "$WORK/initramfs/bin/busybox"
for applet in sh mount umount cat grep dmesg echo sleep poweroff; do
  ln -sf busybox "$WORK/initramfs/bin/$applet"
done

cat > "$WORK/initramfs/init" <<'EOF'
#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "=== QEMU BOOT DIAGNOSTICS ==="
uname -a
echo "flags: $(grep -m1 '^flags' /proc/cpuinfo)"
echo "sched_bore: $(cat /proc/sys/kernel/sched_bore 2>/dev/null || echo missing)"
echo "tcp_cc: $(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo missing)"
echo "lru_gen: $(cat /sys/kernel/mm/lru_gen/enabled 2>/dev/null || echo missing)"
echo "lsm: $(cat /sys/kernel/security/lsm 2>/dev/null || echo missing)"
echo "preempt: $(cat /sys/kernel/debug/sched/preempt 2>/dev/null || cat /proc/version)"

if grep -qE '\bavx\b|\bavx2\b' /proc/cpuinfo; then
  echo "LENOVO81D1_BOOT_TEST_FAIL: AVX unexpectedly exposed in QEMU CPU model"
else
  echo "CPU check OK: no AVX exposed."
fi

if dmesg | grep -qE 'BUG:|Oops:|Kernel panic|Invalid opcode|general protection fault'; then
  echo "LENOVO81D1_BOOT_TEST_FAIL: fatal kernel message in dmesg"
  dmesg
else
  echo "LENOVO81D1_BOOT_TEST_PASS"
fi

poweroff -f || echo o > /proc/sysrq-trigger
sleep 5
EOF
chmod +x "$WORK/initramfs/init"

(cd "$WORK/initramfs" && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$WORK/initramfs.cpio.gz")

# Use deterministic TCG emulation so the no-AVX CPU model is strictly enforced.
ACCEL_ARGS=(-accel tcg)

LOG_FILE="$WORK/qemu.log"
echo "Booting ${VMLINUZ} (${VARIANT}) with -cpu ${CPU_MODEL} ${ACCEL_ARGS[*]}..."
set +e
timeout 180s qemu-system-x86_64 \
  "${ACCEL_ARGS[@]}" \
  -M q35 \
  -cpu "$CPU_MODEL" \
  -m 512M \
  -smp 2 \
  -nographic \
  -no-reboot \
  -kernel "$VMLINUZ" \
  -initrd "$WORK/initramfs.cpio.gz" \
  -append "console=ttyS0 panic=-1 quiet sysrq_always_enabled=1" > "$LOG_FILE" 2>&1
RC=$?
set -e

cat "$LOG_FILE"

if [[ $RC -ne 0 && $RC -ne 124 ]]; then
  echo "ERROR: QEMU exited with status $RC" >&2
  exit 1
fi
if grep -q "LENOVO81D1_BOOT_TEST_FAIL" "$LOG_FILE"; then
  echo "ERROR: Boot test reported failure." >&2
  exit 1
fi
if grep -qE 'BUG:|Oops:|Kernel panic|Invalid opcode|general protection fault' "$LOG_FILE"; then
  echo "ERROR: Fatal kernel error detected in QEMU console log." >&2
  exit 1
fi
if ! grep -q "LENOVO81D1_BOOT_TEST_PASS" "$LOG_FILE"; then
  echo "ERROR: Boot test did not reach LENOVO81D1_BOOT_TEST_PASS." >&2
  exit 1
fi

echo "SUCCESS: QEMU no-AVX boot test passed for '${VARIANT}'."
