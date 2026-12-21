# lenovo81d1-kernel

Maintainable custom Arch Linux kernel series — **patches, config fragments, PKGBUILDs, settings package, and CI workflows** (no vendored kernel source tree) — tuned for the **Lenovo IdeaPad 330-15IGM (81D1, Intel Pentium Silver N5000 / Gemini Lake, no AVX)**.

> **Important**: Never replaces your installed kernel. All packages install alongside `linux` / `linux-cachyos`. Performance claims are intentionally withheld until you run `scripts/benchmark.py` on the real hardware.

## Architecture

```
versions.env                 # Pinned upstream kernel tarball + Arch config SHA256
patches/
  series                     # Ordered zero-fuzz patch list (15 patches)
  PATCHES.md                 # Provenance, origin commit/version, and GPL-2.0 license table
  01-arch-base/              # Arch unprivileged userns sysctl + i915 eDP DPCD wake fix
  02-compiler-cpu/           # x86-64-v2 / goldmont-plus targets, -O3 + LLVM pipeliner, AutoFDO Profi fix
  03-scheduler/              # BORE 7.0.4, inline finish_task_switch, detach_tasks fix
  04-memory-zram/            # 17 zram stream/zstd commits (7.3/zram), evdev call_rcu
  05-io-storage/             # ADIOS 3.3.0r3 I/O scheduler (built as module for benchmarking)
  06-networking/             # TCP BBRv3 congestion control (default)
  07-boot-laptop/            # Clear ATA-before-GPU, PCI PME timeout, xHCI OS ownership
configs/
  keep-modules.list          # Version-controlled keep list (live lsmod + modprobed.db + workflow essentials)
  common/*.frag              # Shared compiler, scheduler, memory/IO, network, security fragments
  personal/*.frag            # Goldmont Plus, 81D1 hardware, workflow keep assertions
  portable/*.frag            # x86-64-v2, broad Lenovo laptop drivers, NUMA/schedutil
  verify/*.required          # Post-olddefconfig invariants enforced by scripts/verify-config.py
pkgbuilds/
  linux-lenovo81d1/          # Personal kernel + headers PKGBUILD
  linux-lenovo81d1-portable/ # Portable kernel + headers PKGBUILD (build after Personal works)
  lenovo81d1-settings/       # sysctl, udev I/O scheduler rules, MGLRU/THP tmpfiles, zram-generator drop-in
scripts/
  fetch-source.sh            # Downloads & SHA256-verifies upstream source (CI-guarded)
  apply-patches.sh           # Applies patches/series with --fuzz=0
  generate-config.sh         # localmodconfig (personal) + merge_config.sh + olddefconfig + verify
  verify-config.py           # Fails if required symbols drift or AVX/native CPU leaks in
  qemu-boot-test.sh          # Boots built vmlinuz in QEMU using a CPU model WITHOUT AVX
  bump-release.sh            # Updates versions.env + PKGBUILDs to a new upstream stable release
  benchmark.py               # Zero-extra-dependency local comparison script (medians across runs)
```

## Personal vs Portable

| Property | Personal (`linux-lenovo81d1`) | Portable (`linux-lenovo81d1-portable`) |
|---|---|---|
| CPU target | `-march=goldmont-plus -mtune=goldmont-plus` (no AVX) | `-march=x86-64-v2 -mtune=generic` (no AVX) |
| Modules | Trimmed via `configs/keep-modules.list` + explicit workflow keep rules | Broad Lenovo laptop/driver support |
| `NR_CPUS` / `NUMA` | `4` / disabled | `64` / enabled |
| Default cpufreq gov | `performance` | `schedutil` |
| CPU mitigations | Compiled in, switchable (`mitigations=off` in boot entry) | Compiled in, **ON** by default |
| Compiler / LTO / Opt | Clang + LLD + ThinLTO + `-O3` + LLVM pipeliner | Same |
| Scheduler / HZ / Preempt | EEVDF + BORE 7.0.4 + `sched_ext`, `1000 Hz`, `NO_HZ_FULL`, `PREEMPT_DYNAMIC` (`full`) | Same |
| Memory / IO / Net | MGLRU (`min_ttl_ms=100`), zram zstd+lz4, THP `madvise`, BFQ (HDD) + ADIOS (`=m`), BBRv3 default | Same |

## Installing Alongside Your Existing Kernel

Download `*.pkg.tar.zst` and `SHA256SUMS` from the GitHub Release, verify checksums, and install (never removes your current kernel):

```bash
sha256sum -c SHA256SUMS
sudo pacman -U ./linux-lenovo81d1-*.pkg.tar.zst ./linux-lenovo81d1-headers-*.pkg.tar.zst
# Optional settings package (installs strictly under /usr/lib/, no /etc/ conflicts):
sudo pacman -U ./lenovo81d1-settings-*.pkg.tar.zst
```

### Option A: `booster` + `ukify` + `sbctl` UKI (Recommended for Secure Boot)

Replace `<ROOT_UUID>` with your root partition UUID (`findmnt -no UUID /`) and `<KVER>` with the installed module directory (`ls /usr/lib/modules | grep lenovo81d1`):

```bash
KVER="$(ls /usr/lib/modules | grep -E 'lenovo81d1$' | sort -V | tail -n 1)"
ROOT_UUID="$(findmnt -no UUID /)"

# Recommended Personal cmdline (note: omits dis_ucode_ldr so intel-ucode applies errata fixes)
FLAGS="root=UUID=${ROOT_UUID} rw rootfstype=ext4 zswap.enabled=0 loglevel=0 quiet \
intel_pstate=passive split_lock_detect=off mitigations=off processor.ignore_ppc=1 \
nowatchdog nmi_watchdog=0 intel_idle.max_cstate=1 cryptomgr.notests intel_iommu=igfx_off \
no_timer_check noreplace-smp page_alloc.shuffle=1 rcupdate.rcu_expedited=1 tsc=reliable \
nohz_full=1-3 preempt=full libahci.ignore_sss=1 skew_tick=1 random.trust_cpu=on \
rootdelay=0 8250.nr_uarts=0 scsi_mod.scan=async audit=0 numa=off page_poison=off \
i915.enable_fbc=1 i915.enable_guc=3 slub_debug=- \
lsm=landlock,lockdown,yama,integrity,apparmor,bpf apparmor=1 security=apparmor"

sudo booster build --kernel-version "$KVER" --config /etc/booster.yaml /boot/booster-linux-lenovo81d1.img --force
sudo ukify build \
  --linux=/boot/vmlinuz-linux-lenovo81d1 \
  --initrd=/boot/booster-linux-lenovo81d1.img \
  --cmdline="$FLAGS" \
  --uname="$KVER" \
  --output=/boot/EFI/Linux/lenovo81d1.efi

# Required if Secure Boot is enabled with custom sbctl keys:
sudo sbctl sign -s /boot/EFI/Linux/lenovo81d1.efi
sudo sbctl sign -s /boot/vmlinuz-linux-lenovo81d1

# Add EFI boot entry (keep existing default untouched until verified!)
# Replace /dev/sdX and -p N with your ESP disk and partition (e.g. lsblk -o NAME,MOUNTPOINTS).
sudo efibootmgr --create --disk /dev/sdX --part 1 \
  --label "Arch-lenovo81d1" \
  --loader '\EFI\Linux\lenovo81d1.efi'
```

Use `BootNext` for a safe one-shot test reboot:

```bash
sudo efibootmgr | grep lenovo81d1
sudo efibootmgr --bootnext XXXX   # replace XXXX with the 4-digit hex ID
```

For the **Portable** package (`linux-lenovo81d1-portable`), omit `mitigations=off` so CPU mitigations stay ON.

### Option B: `mkinitcpio` + GRUB Fallback

```bash
sudo mkinitcpio -p linux-lenovo81d1   # or create /etc/mkinitcpio.d/linux-lenovo81d1.preset first
sudo grub-mkconfig -o /boot/grub/grub.cfg
# If Secure Boot is enabled:
sudo sbctl sign -s /boot/vmlinuz-linux-lenovo81d1
```

## Rollback

If the new kernel fails to boot, simply pick your previous kernel entry in UEFI firmware or GRUB (since `BootNext` only affects one boot). Then clean up:

```bash
# Find and remove EFI entry (optional)
sudo efibootmgr | grep lenovo81d1
sudo efibootmgr -b XXXX -B

# Remove UKI / initramfs artifacts and packages
sudo rm -f /boot/EFI/Linux/lenovo81d1.efi /boot/booster-linux-lenovo81d1.img
sudo pacman -Rns linux-lenovo81d1 linux-lenovo81d1-headers lenovo81d1-settings
```

## Running Benchmarks Locally

Run on each booted kernel (e.g., stock Arch `linux`, `linux-cachyos`, `linux-lenovo81d1`). Requires only Python 3 stdlib; automatically uses `cyclictest`, `schbench`, `stress-ng`, or `fio` if installed.

```bash
python3 scripts/benchmark.py run --runs 5 --label stock-arch
# reboot into linux-cachyos
python3 scripts/benchmark.py run --runs 5 --label cachyos
# reboot into linux-lenovo81d1
python3 scripts/benchmark.py run --runs 5 --label lenovo81d1
# compare medians
python3 scripts/benchmark.py compare benchmark-results/results.json
```

## Adding a Patch

1. Place a clean GPL-2.0-compatible `git format-patch` / unified diff under the appropriate `patches/0X-<category>/` directory, including author, origin URL/commit, and license header.
2. Append its relative path to `patches/series` in apply order.
3. Document it in `patches/PATCHES.md`.
4. If it adds Kconfig options, set them in `configs/common/*.frag` (or variant `.frag`) and assert them in `configs/verify/*.required`.
5. Push to trigger `.github/workflows/validate.yml` (`--fuzz=0` + `olddefconfig` + `verify-config.py`).

## Cutting a New Stable Release

```bash
./scripts/bump-release.sh 7.3.11
git commit -am "chore: bump Linux to 7.3.11"
git push origin main
# Wait for validate.yml to pass, then trigger build-release.yml via Actions UI/API or push a tag:
git tag v7.3.11-1
git push origin v7.3.11-1
```

A scheduled weekly workflow (`.github/workflows/check-upstream.yml`) also checks `kernel.org` for newer stable releases, tests `patches/series` against them, and opens/updates an issue listing any patch failures.

## License

Repository scripts, PKGBUILDs, configs, and documentation are licensed under **GPL-2.0-only** (see [LICENSE](LICENSE)). Individual patches retain their original upstream authors and GPL-2.0-compatible licenses (see [patches/PATCHES.md](patches/PATCHES.md)).
