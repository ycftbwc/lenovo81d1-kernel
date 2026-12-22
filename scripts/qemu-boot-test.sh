#!/usr/bin/env bash
set -euo pipefail

# Boot-test a built kernel image in QEMU with a CPU model that has NO AVX.
# Uses a tiny freestanding (-nostdlib, no-SSE, no-AVX) C /init so the host
# distro's busybox/glibc ISA baseline can never cause a false Ring-3 SIGILL.
VARIANT="${1:?Usage: qemu-boot-test.sh <personal|portable> <path/to/vmlinuz>}"
VMLINUZ="${2:?Usage: qemu-boot-test.sh <personal|portable> <path/to/vmlinuz>}"

if [[ ! -f "$VMLINUZ" ]]; then
  echo "ERROR: vmlinuz not found: $VMLINUZ" >&2
  exit 1
fi
command -v qemu-system-x86_64 >/dev/null || { echo "ERROR: qemu-system-x86_64 missing" >&2; exit 1; }
command -v cpio >/dev/null || { echo "ERROR: cpio missing" >&2; exit 1; }
command -v gcc >/dev/null || { echo "ERROR: gcc missing (needed to build freestanding no-AVX /init)" >&2; exit 1; }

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

mkdir -p "$WORK/initramfs/"{proc,sys,dev}

cat > "$WORK/init.c" <<'EOF'
#define SYS_read       0
#define SYS_write      1
#define SYS_close      3
#define SYS_uname      63
#define SYS_syslog     103
#define SYS_mount      165
#define SYS_reboot     169
#define SYS_exit_group 231
#define SYS_openat     257

#define AT_FDCWD (-100)
#define O_RDONLY 0
#define SYSLOG_ACTION_READ_ALL 3
#define LINUX_REBOOT_MAGIC1 0xfee1deadUL
#define LINUX_REBOOT_MAGIC2 0x28121969UL
#define LINUX_REBOOT_CMD_POWER_OFF 0x4321fedcUL

struct utsname_x64 {
    char sysname[65];
    char nodename[65];
    char release[65];
    char version[65];
    char machine[65];
    char domainname[65];
};

static char cpuinfo_buf[16384];
static char klog_buf[65536];
static char file_buf[4096];

static long sc6(long n, long a1, long a2, long a3, long a4, long a5, long a6) {
    long ret;
    register long r10 __asm__("r10") = a4;
    register long r8  __asm__("r8")  = a5;
    register long r9  __asm__("r9")  = a6;
    __asm__ volatile(
        "syscall"
        : "=a"(ret)
        : "a"(n), "D"(a1), "S"(a2), "d"(a3), "r"(r10), "r"(r8), "r"(r9)
        : "rcx", "r11", "memory"
    );
    return ret;
}

static long sc0(long n) { return sc6(n, 0, 0, 0, 0, 0, 0); }
static long sc1(long n, long a1) { return sc6(n, a1, 0, 0, 0, 0, 0); }
static long sc3(long n, long a1, long a2, long a3) { return sc6(n, a1, a2, a3, 0, 0, 0); }
static long sc4(long n, long a1, long a2, long a3, long a4) { return sc6(n, a1, a2, a3, a4, 0, 0); }
static long sc5(long n, long a1, long a2, long a3, long a4, long a5) { return sc6(n, a1, a2, a3, a4, a5, 0); }

static unsigned long slen(const char *s) {
    unsigned long n = 0;
    while (s[n]) n++;
    return n;
}

static void writes(const char *s) {
    unsigned long len = slen(s);
    unsigned long off = 0;
    while (off < len) {
        long w = sc3(SYS_write, 1, (long)(s + off), (long)(len - off));
        if (w <= 0) break;
        off += (unsigned long)w;
    }
}

static int scontains(const char *hay, const char *needle) {
    unsigned long nlen = slen(needle);
    if (nlen == 0) return 1;
    for (unsigned long i = 0; hay[i]; i++) {
        unsigned long j = 0;
        while (j < nlen && hay[i + j] == needle[j]) j++;
        if (j == nlen) return 1;
    }
    return 0;
}

static int has_flag(const char *flags_line, const char *flag) {
    unsigned long flen = slen(flag);
    const char *p = flags_line;
    while (*p && *p != '\n') {
        while (*p == ' ' || *p == '\t' || *p == ':') p++;
        const char *start = p;
        while (*p && *p != ' ' && *p != '\t' && *p != '\n') p++;
        if ((unsigned long)(p - start) == flen) {
            unsigned long j = 0;
            while (j < flen && start[j] == flag[j]) j++;
            if (j == flen) return 1;
        }
    }
    return 0;
}

static long read_file_all(const char *path, char *buf, unsigned long cap) {
    long fd = sc4(SYS_openat, AT_FDCWD, (long)path, O_RDONLY, 0);
    if (fd < 0) return fd;
    unsigned long total = 0;
    while (total + 1 < cap) {
        long r = sc3(SYS_read, fd, (long)(buf + total), (long)(cap - 1 - total));
        if (r <= 0) break;
        total += (unsigned long)r;
    }
    sc1(SYS_close, fd);
    buf[total] = '\0';
    return (long)total;
}

static void print_kv_file(const char *label, const char *path) {
    writes(label);
    writes(": ");
    long n = read_file_all(path, file_buf, sizeof(file_buf));
    if (n <= 0) {
        writes("missing\n");
        return;
    }
    while (n > 0 && (file_buf[n - 1] == '\n' || file_buf[n - 1] == '\r')) {
        file_buf[--n] = '\0';
    }
    writes(file_buf);
    writes("\n");
}

static int run_init(void) {
    sc5(SYS_mount, (long)"proc", (long)"/proc", (long)"proc", 0, 0);
    sc5(SYS_mount, (long)"sysfs", (long)"/sys", (long)"sysfs", 0, 0);

    writes("=== QEMU BOOT DIAGNOSTICS ===\n");

    struct utsname_x64 u;
    if (sc1(SYS_uname, (long)&u) == 0) {
        writes("uname: ");
        writes(u.sysname);
        writes(" ");
        writes(u.release);
        writes(" ");
        writes(u.version);
        writes(" ");
        writes(u.machine);
        writes("\n");
    }

    int avx_found = 0;
    long cn = read_file_all("/proc/cpuinfo", cpuinfo_buf, sizeof(cpuinfo_buf));
    if (cn > 0) {
        /* Terminate first flags line cleanly so writes() prints just one line. */
        char *p = cpuinfo_buf;
        while (*p) {
            char *line = p;
            while (*p && *p != '\n') p++;
            char saved = *p;
            *p = '\0';
            if (line[0] == 'f' && line[1] == 'l' && line[2] == 'a' &&
                line[3] == 'g' && line[4] == 's') {
                writes(line);
                writes("\n");
                if (has_flag(line, "avx") || has_flag(line, "avx2")) {
                    avx_found = 1;
                }
                *p = saved;
                break;
            }
            *p = saved;
            if (*p == '\n') p++;
        }
    } else {
        writes("flags: /proc/cpuinfo unreadable\n");
    }

    print_kv_file("sched_bore", "/proc/sys/kernel/sched_bore");
    print_kv_file("tcp_cc", "/proc/sys/net/ipv4/tcp_congestion_control");
    print_kv_file("lru_gen", "/sys/kernel/mm/lru_gen/enabled");
    print_kv_file("lsm", "/sys/kernel/security/lsm");

    int failed = 0;
    if (avx_found) {
        writes("LENOVO81D1_BOOT_TEST_FAIL: AVX unexpectedly exposed in QEMU CPU model\n");
        failed = 1;
    } else {
        writes("CPU check OK: no AVX exposed.\n");
    }

    long kn = sc3(SYS_syslog, SYSLOG_ACTION_READ_ALL, (long)klog_buf, (long)(sizeof(klog_buf) - 1));
    if (kn > 0) {
        klog_buf[kn] = '\0';
        if (scontains(klog_buf, "BUG:") ||
            scontains(klog_buf, "Oops:") ||
            scontains(klog_buf, "Kernel panic") ||
            scontains(klog_buf, "Invalid opcode") ||
            scontains(klog_buf, "general protection fault")) {
            writes("LENOVO81D1_BOOT_TEST_FAIL: fatal kernel message in dmesg\n");
            writes(klog_buf);
            writes("\n");
            failed = 1;
        }
    }

    if (!failed) {
        writes("LENOVO81D1_BOOT_TEST_PASS\n");
    }

    sc4(SYS_reboot, (long)LINUX_REBOOT_MAGIC1, (long)LINUX_REBOOT_MAGIC2,
        (long)LINUX_REBOOT_CMD_POWER_OFF, 0);
    return failed ? 1 : 0;
}

__attribute__((noreturn))
void _start(void) {
    int rc = run_init();
    sc1(SYS_exit_group, rc);
    for (;;) {
        sc0(SYS_exit_group);
    }
}
EOF

echo "Compiling freestanding no-SSE/no-AVX /init..."
gcc -nostdlib -ffreestanding -fno-builtin -static -Os \
  -fno-stack-protector -fno-asynchronous-unwind-tables -fno-pie -no-pie \
  -march=x86-64 -mno-sse -mno-sse2 -mno-mmx -mno-avx -mno-avx2 \
  -Wall -Werror -o "$WORK/initramfs/init" "$WORK/init.c"

if command -v objdump >/dev/null; then
  if objdump -d "$WORK/initramfs/init" | grep -qE ':\s+([0-9a-f]{2} )+\s+v[a-z0-9]'; then
    echo "ERROR: AVX/VEX instruction detected in freestanding /init!" >&2
    objdump -d "$WORK/initramfs/init" | grep -E ':\s+([0-9a-f]{2} )+\s+v[a-z0-9]' >&2
    exit 1
  fi
  echo "Verified /init contains zero AVX/VEX instructions."
fi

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
