# Design & Engineering Decisions

This document records the target hardware profile, version pin, audit of the previous `linux-tkg` build, subsystem evaluations, security/privacy trade-offs, AutoFDO/Propeller assessment, and GitHub Actions runner limits for `lenovo81d1-kernel`.

Priorities (strict order): **boots and keeps workflow working > performance (desktop responsiveness under load, throughput, memory footprint) > security > privacy** (battery life last).

---

## 1. Target Hardware Profile (Sanitized)

Read directly from the target PC (no serial numbers, MAC addresses, UUIDs, hostnames, or usernames stored):

| Component | Detected Hardware / State | Kernel Driver / Note |
|---|---|---|
| Machine / BIOS | Lenovo IdeaPad 330-15IGM (81D1), InsydeH2O BIOS `7XCN41WW` (2021-06-17) | `ideapad_laptop`, `platform_profile` |
| CPU | Intel Pentium Silver N5000 (Gemini Lake / Goldmont Plus, Family 6 Model 122 Stepping 1), 4C/4T, 800–2700 MHz, 24 KiB L1d / 32 KiB L1i / 4 MiB shared L2, **NO AVX**, SSE4.2, SHA-NI, AES-NI, RDPID, CLFLUSHOPT, `movbe`, `fsgsbase`, `rdrand`, `rdseed` | `-march=goldmont-plus -mtune=goldmont-plus` (Personal); `-march=x86-64-v2` (Portable); never `x86-64-v3+`, never `-march=native` |
| PMU / LBR | `pmu_name=goldmont_plus`, 32-entry LBR (`branches=32`), PEBS (`max_precise=3`) | Viable for future AutoFDO/Propeller profiling |
| RAM / Swap | 3.6 GiB RAM + 6 GiB `zram0` (zstd, prio 100) + 6 GiB swapfile (prio 10) | Memory footprint and reclaim latency are critical |
| Disk | 500 GB SATA **rotational HDD** (`TOSHIBA MQ01ABF050`, `ROTA=1`) | `ahci`, `ext4` root, `vfat` ESP; BFQ + byte-capped dirty writeback |
| GPU / Display | Intel UHD Graphics 605 (`8086:3184`), HDMI output | `i915` (with GuC/HuC & FBC via cmdline), `drm_display_helper`, `cec` |
| Audio | Intel HDA (`8086:3198`), Realtek ALC269 + HDMI audio, PipeWire + WirePlumber | `snd_hda_intel`, `snd_hda_codec_alc269`, `snd_hda_codec_hdmi`, SOF APL |
| Ethernet | Realtek RTL810xE Fast Ethernet (`10ec:8136`) | `r8169`, `realtek` |
| Wi-Fi | Qualcomm Atheros QCA9377 802.11ac (`168c:0042`) | `ath10k_pci`, `ath10k_core`, `mac80211`, `cfg80211` |
| Bluetooth | Qualcomm Atheros USB BT (`0cf3:e500`) | `btusb`, `bluetooth`, `rfcomm`, `bnep`, `hidp` |
| Touchpad / Input | ELAN I2C touchpad, I2C HID ACPI, Lenovo Legion M600s wireless USB mouse (`17ef:6138`) | `elan_i2c`, `i2c_hid_acpi`, `intel_lpss_pci`, `pinctrl_geminilake`, `usbhid`, `uhid`, `uinput` |
| Other SoC | LPC, SMBus, SPI, Intel MEI, WDAT watchdog | `lpc_ich`, `i2c_i801`, `mei_me`, `mei_hdcp`, `mei_pxp`, `spi_intel_platform`, `wdat_wdt` |
| Boot / Secure Boot | Custom `sbctl` keys, `booster` + `ukify` UKI + password-protected GRUB fallback | Keep `CONFIG_EFI_STUB=y` and non-forced Lockdown; **must sign `vmlinuz` and UKI with `sbctl sign -s` after install** |
| DKMS | Not installed | Zero DKMS breakage risk |
| Active Security / Net Stack | AppArmor (enforcing), Landlock, Yama, Lockdown, BPF/BTF (`bcc`), nftables + NFQUEUE (`zapret2`), `usbguard`, `wireguard-tools`, `sch_cake`, `kvm`, `ntsync`, KSM | All kept in Personal and Portable |

---

## 2. Version Pin Rationale

- **Pinned release**: **Linux `7.3.10`** (`2026-12-19`, stable), paired with **Arch Linux `config.x86_64` from `7.3.10.arch1-1`** (`2f2a49f2b5762d11eab59897d2dc487a53bf70d0`).
- **Why `7.3.10` over `7.4.0`**: Linux `7.4` was released one day prior (`2026-12-20`) as a brand-new `.0` release. At pinning time, Arch Linux still ships `7.3.10.arch1-1`, CachyOS's stable branch and patches target `cachyos-7.3.10-1`, `firelzrd/bore-scheduler` provides stable `7.0.4` against `7.3`, `firelzrd/adios` provides stable `3.3.0r3` against `7.3`, and `zen-kernel` targets `7.3.10-zen1`. `7.3.10` is the newest stable release with full patch-ecosystem alignment.
- **License compliance**: The kernel is `GPL-2.0-only`. Every patch in `patches/` comes from GPL-2.0-compatible upstream sources (`kernel.org`, `archlinux/linux`, `CachyOS/linux`, `firelzrd/bore-scheduler`, `firelzrd/adios`, `graysky2/kernel_compiler_patch`, `Frogging-Family/linux-tkg` / Clear Linux kernel patches).

---

## 3. Audit of Previous `linux-tkg` Attempt (Linux `7.0.1`)

Every non-default customization from the archived `linux-tkg` `customization.cfg` was audited:

| # | Setting / Customization | Old Value | Decision | Reason |
|---|---|---|---|---|
| 1 | `_distro` | `"Arch"` | **Keep** | Target distro is Arch/CachyOS. |
| 2 | `_custom_pkgbase` | custom name | **Update** | Use clear side-by-side package names: `linux-lenovo81d1` (Personal) and `linux-lenovo81d1-portable` (Portable). |
| 3 | `_modprobeddb` | `"true"` (`~/.config/modprobed.db`) | **Update** | **Critical bug found**: stale `modprobed.db` (130 entries) missed **27 currently loaded modules** (including `ath10k_pci`, `btusb`, `bluetooth`, `zram`, `sch_cake`, `tcp_bbr`, `uhid`, `uinput`) and caused `kernelconfig.new` to drop `AppArmor`, `ZRAM`, `WireGuard`, `btrfs`, `exfat`, `ntfs3`, and `usb_storage`! Replaced with a version-controlled `configs/keep-modules.list` + explicit `.frag` / `.required` assertions verified by CI. |
| 4 | `_cpusched` | `"bore"` (`_bore_min_base_slice_ns="2000000"`) | **Keep** | Upgraded to BORE `7.0.4` on top of upstream EEVDF with `CONFIG_MIN_BASE_SLICE_NS=2000000`. |
| 5 | `_compiler` / `_llvm_ias` / `_lto_mode` | `"llvm"` / `"1"` / `"thin"` | **Keep** | Clang + LLD + ThinLTO gives cross-TU inlining and faster parallel CI link than Full LTO. |
| 6 | `_compileroptlevel` | `"2"` (`-O3`) | **Keep (benchmark `-O2` later)** | Matches CachyOS default; guarded with `-fno-tree-vectorize` and `-mno-avx2`. Flagged for A/B benchmarking against `-O2` because Goldmont Plus has a 32 KiB L1i cache. |
| 7 | `_processor_opt` | `"goldmont-plus"` | **Keep (explicit)** | Explicit `CONFIG_MGOLDMONTPLUS=y` in Personal (`-march=goldmont-plus -mtune=goldmont-plus`); `CONFIG_X86_64_VERSION=2` in Portable. `CONFIG_X86_NATIVE_CPU=n` enforced by CI. |
| 8 | `_timer_freq` | `"1000"` | **Keep** | 1 ms tick improves interactive desktop scheduling granularity. |
| 9 | `_tickless` | `"2"` (`NO_HZ_FULL`) | **Update (enable cleanly)** | In the old build `NO_HZ_FULL` silently ended up `n` (prepare log showed `Disabled NO_HZ_FULL`, `Enabled NO_HZ_IDLE`). Now explicitly enabled (`CONFIG_NO_HZ_FULL=y`) and verified in CI; defaults to `nohz_idle` behavior unless `nohz_full=1-3` is passed on the cmdline. |
| 10 | `_default_cpu_gov` | `"performance"` | **Keep (Personal) / Update (Portable)** | Personal keeps `performance` (battery last); Portable uses `schedutil` for other Lenovo laptops. |
| 11 | `_aggressive_ondemand` | `"true"` | **Drop** | Obsolete on Intel Gemini Lake (`intel_pstate=passive` / `intel_cpufreq` with `performance` or `schedutil`). |
| 12 | `_numadisable` | `"true"` | **Keep (Personal) / Off (Portable)** | Single-socket 4-core CPU has no NUMA; removing NUMA shrinks hot structs/paths in Personal. Kept enabled in Portable. |
| 13 | `_debugdisable` / `_STRIP` | `"true"` / `"true"` | **Update** | Strip debug symbols from modules (`INSTALL_MOD_STRIP=1`, `llvm-strip`) and disable heavy runtime debug (`SCHED_DEBUG`, `SCHEDSTATS`, `DEBUG_PREEMPT`, `SLUB_DEBUG_ON`), while **keeping `DEBUG_INFO_BTF=y` and `DEBUG_INFO_BTF_MODULES=y`** required by `bcc` and `sched_ext`. |
| 14 | `_ftracedisable` | `"false"` | **Keep** | `CONFIG_FTRACE=y` and `KPROBES=y` are needed for `bcc` / tracing tools. |
| 15 | `_clear_patches` | `"true"` | **Update (selective)** | Clear Linux was archived by Intel. Keep only `ata-before-graphics` (helps parallel SATA HDD + `i915` boot) and `pci-pme-wakeup` (reduces pointless PME polling wakeups). Drop `rwsem` spin-without-`cpu_relax()` (wastes execution resources on 4-core non-SMT Goldmont Plus) and server-oriented `accept()` LIFO + TCP buffer patches. |
| 16 | `_glitched_base` / `_zenify` | `"true"` / `"true"` | **Drop (replace selectively)** | Monolithic mega-patch with fuzz and hardcoded `vm_dirty_ratio=50` (catastrophic stalls on a 5400 RPM rotational HDD!). Replaced with clean, small upstream patches + userspace `lenovo81d1-settings` package (runtime tunable without rebuilding). |
| 17 | `_misc_adds` | `"true"` | **Drop (replace selectively)** | Contained unrelated AMD/Apple Trackpad/OpenRGB/GUD patches. Replaced with the single relevant Arch/upstream `i915` eDP DPCD wake fix. |
| 18 | `_mglru` | `"true"` | **Keep** | Upstream in `7.3.10` (`CONFIG_LRU_GEN=y`, `CONFIG_LRU_GEN_ENABLED=y`), plus `min_ttl_ms=100` in `lenovo81d1-settings` to stop thrashing in 3.6 GiB RAM. |
| 19 | `_ntsync` | `"false"` | **Update** | Upstream in `7.3.10` and already in `modprobed.db`; enable as module (`CONFIG_NTSYNC=m`). |
| 20 | `_fsync_backport` / `_fsync_legacy` / `_fsync_futex2` | `"true"` / `"true"` / `"false"` | **Drop** | `futex_waitv()` is already upstream; legacy fsync backports are obsolete on Linux 7.3. |
| 21 | `_zfsfix` | `"true"` | **Drop** | No ZFS used on this machine. |
| 22 | `_openrgb` / `_acs_override` / `_irq_threading` | `"false"` | **Drop** | Not used; ACS override weakens PCIe DMA isolation with no performance benefit. |
| 23 | `_custom_commandline` | `intel_pstate=passive split_lock_detect=off` | **Keep (via boot entry docs)** | Applied via bootloader/UKI cmdline rather than baked into kernel defaults; full recommended cmdline documented in `README.md`. |
| 24 | Interactive flags (`_menunconfig`, `_diffconfig`, `_install_after_building`, `_NUKR`) | interactive | **Drop** | Replaced with fully reproducible, non-interactive CI builds. |

---

## 4. Subsystem-by-Subsystem Evaluation

### Scheduler: EEVDF + BORE 7.0.4 + `sched_ext`
- **Choice**: Upstream EEVDF + `firelzrd/bore-scheduler` `7.0.4` (`CONFIG_SCHED_BORE=y`, `CONFIG_MIN_BASE_SLICE_NS=2000000`, toggleable at runtime via `kernel.sched_bore`), plus `CONFIG_SCHED_CLASS_EXT=y` (`sched_ext`) compiled in (negligible cost when no SCX scheduler is attached).
- **Also included**: `sched/core: Make finish_task_switch() and its subfunctions always inline` (CachyOS cherry-pick; measured -6.6% to -7.5% task-switch cost on Clang/GCC even with mitigations off, and -34% to -44% with `spectre_v2_user=on`) and `sched/fair: do not scan twice in detach_tasks()`.
- **Rejected**: Project-C (PRJC / BMQ / PDS) — adds larger scheduler divergence and loses compatibility with `sched_ext` and upstream EEVDF improvements; published `scx_rusty`/`scx_lavd` results are mixed vs EEVDF/BORE on low-core CPUs, so `sched_ext` is left opt-in only.

### Preemption Model
- **Choice**: `CONFIG_PREEMPT=y` (Full Low-Latency Desktop) default + `CONFIG_PREEMPT_DYNAMIC=y`.
- **Rationale**: Prioritizes desktop responsiveness under load on a 4-core CPU; `PREEMPT_DYNAMIC=y` lets the user A/B test `preempt=lazy` or `preempt=voluntary` via boot cmdline without recompiling. `PREEMPT_RT` is excluded (lower throughput, unnecessary overhead for desktop).

### Tick Rate & Tickless Mode
- **Choice**: `CONFIG_HZ_1000=y` + `CONFIG_NO_HZ_FULL=y`.
- **Rationale**: `HZ=1000` provides 1 ms preemption ticks for interactive desktop feel. Ubuntu's 2024 `stress-ng` benchmark (`10 × 5 min` runs) showed `HZ=1000` alone dropped pure CPU throughput vs `HZ=250` (`14,866` vs `17,416 bogo ops/s`), while `HZ=1000 + nohz_full` recovered and exceeded it (`18,506 bogo ops/s`). `CONFIG_NO_HZ_FULL=y` behaves identically to `nohz_idle` unless `nohz_full=<cpus>` is passed at boot, so it stays safe for Portable and tunable on Personal (`nohz_full=1-3`).

### Compiler, ThinLTO, and Optimization Level
- **Choice**: `LLVM=1 LLVM_IAS=1` (Clang + LLD + ThinLTO) + `CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y` + `-mllvm -enable-pipeliner` (LLVM machine pipeliner) + `-fno-tree-vectorize` / `-mno-avx2` guard.
- **Rationale**: ThinLTO links in parallel with far less RAM and CI time than Full LTO while delivering cross-TU optimization. `CONFIG_RUST=n` because zero required drivers on this machine use Rust and dropping Rust keeps CI builds faster and avoids Rust+LTO+BTF fragility. `CONFIG_WERROR=n` prevents spurious build failures on newer Arch Clang versions.
- **Caveat to benchmark**: Because Goldmont Plus has a 32 KiB L1i cache, `-O3` code-size growth could either help or slightly hurt instruction-cache misses vs `-O2`. Keep `-O3` for the first release (matching CachyOS) and compare later if benchmarks suggest testing `-O2`.

### CPU Architecture Target
- **Personal**: Explicit `CONFIG_MGOLDMONTPLUS=y` (`-march=goldmont-plus -mtune=goldmont-plus`). Enables instruction scheduling and scalar/crypto ISA extensions actually present on Gemini Lake N5000 without AVX.
- **Portable**: Explicit `CONFIG_GENERIC_CPU=y` + `CONFIG_X86_64_VERSION=2` (`-march=x86-64-v2 -mtune=generic`). Compatible with older and newer Lenovo x86-64 laptops, no AVX required.
- **Guardrail**: `patches/02-compiler-cpu/0001-x86-add-march-targets-v2-goldmont-plus.patch` caps `X86_64_VERSION` to `range 1 2`, and `scripts/verify-config.py` hard-fails if `CONFIG_X86_NATIVE_CPU != n` or `X86_64_VERSION >= 3`.

### Memory Reclaim, zram, THP, and KSM
- **MGLRU**: `CONFIG_LRU_GEN=y` + `CONFIG_LRU_GEN_ENABLED=y`, with `lru_gen/min_ttl_ms = 100` applied by `lenovo81d1-settings` (protects the last 100 ms working set against thrashing on 3.6 GiB RAM).
- **zram**: `CONFIG_ZRAM=m` with `zstd` default + `lz4` backend compiled in, `writeback`, and `multi_comp`, plus the 15 remaining upstream-queued CachyOS `7.3/zram` commits (2 fixes already merged in `7.3.10`: separate R/W streams, shared decompression streams, removing empty zstd C/D dictionaries and `kvzalloc`). Note: the user's current `/etc/systemd/zram-generator.conf` uses `zstd(level=8)`, which adds noticeable compression latency on a 4C N5000 compared to default `zstd` (level ~1–3) or `lz4`. `lenovo81d1-settings` ships default `zstd` in `/usr/lib/systemd/zram-generator.conf.d/20-lenovo81d1-zram.conf` (note: `/etc/systemd/zram-generator.conf` overrides `/usr/lib/`, so the user can opt in cleanly).
- **THP**: `CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y` (runtime `madvise`, defrag `defer+madvise`) instead of `always` to avoid unnecessary RSS bloat and compaction stalls on 3.6 GiB RAM.
- **KSM**: `CONFIG_KSM=y` retained (matches user's installed `cachyos-ksm-settings`).
- **Dirty writeback & VM sysctls** (in `lenovo81d1-settings`): `vm.dirty_background_bytes = 16777216` (16 MiB), `vm.dirty_bytes = 67108864` (64 MiB), `vm.swappiness = 100`, `vm.page-cluster = 0`, `vm.watermark_boost_factor = 0`, `vm.compaction_proactiveness = 0`. Byte-capped writeback prevents large RAM write buffers from freezing a 5400 RPM HDD during flushes.

### I/O Schedulers (Rotational HDD Priority)
- **Built-in / Default policy**: `BFQ` (`CONFIG_IOSCHED_BFQ=y`, `CONFIG_BFQ_GROUP_IOSCHED=y`) assigned by udev for rotational disks (`ROTA=1`) with `low_latency=1` and `read_ahead_kb=1024`.
- **Alternatives available**: `kyber` built-in (selected by udev for non-rotational SATA SSDs), `mq-deadline` built-in, `none` for NVMe, and **ADIOS `3.3.0r3`** built as module (`CONFIG_MQ_IOSCHED_ADIOS=m`) for optional HDD/SSD benchmarking (per ADIOS README, set `global_latency_window=72000000`–`96000000` on HDDs if testing throughput vs latency). Note: ADIOS 4.0.0-rc1 is still testing and untested on bare-metal SATA NCQ, so we ship stable `3.3.0r3` only.

### TCP Congestion Control & Qdisc
- **Choice**: **BBRv3** (`tcp_bbr3`, from Google/CachyOS `7.3/bbr3`) built-in and set as default (`CONFIG_DEFAULT_BBR3=y`), alongside `CONFIG_TCP_CONG_BBR=m` and `CONFIG_TCP_CONG_CUBIC=y`.
- **Rationale**: Published 2025 USENIX ATC / IFIP Networking evaluations show BBRv1 can build standing queues and suffer packet-loss/fairness regressions in shallow buffers; BBRv3 incorporates explicit loss/ECN handling and refined ProbeBW gains. `sch_cake` (`m`), `sch_fq_codel` (`y`), and `sch_fq` (`y`) remain available.

### Other Performance Kernels Audited
- **CachyOS**: Cherry-picked `7.3/zram` (17 commits), `7.3/bbr3`, `finish_task_switch` inlining, `detach_tasks` fix, `evdev` `call_rcu`, `i915` eDP wake, `-O3` + LLVM pipeliner, and x86-64 ISA patch design (`xhci` OS ownership fix and AutoFDO Profi fix are already merged upstream in Linux `7.3.10`). Dropped AMD/Nvidia/T2/handheld/v4l2loopback/VHBA/ACS override/POC selector patches.
- **XanMod**: BBRv3, MGLRU, and LLVM pipeliner already covered. Dropped **Polly** (extra compile overhead/fragility with limited kernel gains).
- **Zen / Liquorix**: Runtime-tunable sysctls moved to `lenovo81d1-settings`. Dropped hardcoded `dirty_ratio=50` (stalls HDDs), `dcache_pressure=50` default patch, and PDS/BMQ.
- **Clear Linux** (archived): Kept only `ata-before-graphics` and `pci-pme-wakeup`. Dropped `rwsem` spin-without-pause and server `accept()` LIFO patches.

---

## 5. Security & Privacy Choices

### Zero-cost features KEPT enabled
- `CONFIG_SECURITY_APPARMOR=y`, `CONFIG_SECURITY_LANDLOCK=y`, `CONFIG_SECURITY_YAMA=y`, `CONFIG_SECURITY_LOCKDOWN_LSM=y` (non-forced: `CONFIG_LOCK_DOWN_KERNEL_FORCE_NONE=y` so `sbctl`/kprobes/custom workflows continue working), `CONFIG_BPF_LSM=y`.
- `CONFIG_LSM="landlock,lockdown,yama,integrity,apparmor,bpf"` (includes `apparmor` directly in default LSM list so boot works even without extra `lsm=` arg).
- `CONFIG_ARCH_MMAP_RND_BITS=32` (max x86-64 ASLR entropy, zero runtime cost).
- `CONFIG_STACKPROTECTOR_STRONG=y`, `CONFIG_FORTIFY_SOURCE=y`, `CONFIG_HARDENED_USERCOPY=y`, `CONFIG_SHUFFLE_PAGE_ALLOCATOR=y`, strict kernel RWX (`STRICT_KERNEL_RWX` / `STRICT_MODULE_RWX`).
- `unprivileged_userns_clone` sysctl patch (Arch Linux `d6d26a26df`, opt-in toggle via sysctl with zero hot-path cost).
- `CONFIG_BPF_SYSCALL=y`, `CONFIG_BPF_JIT=y`, `CONFIG_DEBUG_INFO_BTF=y` (required by `bcc` and `sched_ext`).

### Disabled / Opt-in choices and their risk

| Choice | Value | Why Disabled / Opt-in | Risk & Mitigation |
|---|---|---|---|
| CPU vulnerability mitigations (`mitigations=off`) | **Switchable** (`CONFIG_CPU_MITIGATIONS=y`, PTI/Spectre v2/RFDS compiled in); **OFF in Personal boot entry**, **ON in Portable** | Major measurable cost on Goldmont Plus (no PBRSB-eIBRS; Meltdown, Spectre v2, SSB, RFDS affected). | Exposes local/browser speculative-execution side-channels. Acceptable on single-user trusted desktop per priorities; mitigated partially by browser site isolation and AppArmor. Portable keeps mitigations ON by default. |
| `CONFIG_INIT_ON_ALLOC_DEFAULT_ON` / `INIT_ON_FREE_DEFAULT_ON` | `n` | Measurable allocation/free overhead on low-IPC CPU. | Weakens uninitialized-memory / use-after-free leak defense. Can be enabled at boot via `init_on_alloc=1` / `init_on_free=1`. |
| `CONFIG_PAGE_POISONING` / `SLUB_DEBUG_ON` | `n` | Measurable allocator/free overhead and extra memory usage. | Reduces debug detection of freed-page corruption; keep off for desktop. |
| `CONFIG_ZERO_CALL_USED_REGS` | `n` | Extra instructions on function return; measurable overhead on 4-core Atom. | Slightly increases ROP gadget availability in kernel text. |
| `CONFIG_CFI` (Clang kCFI) | `n` | Indirect-call check overhead and occasional out-of-tree/module friction. | Reduces forward-edge CFI hardening against kernel memory-corruption exploits. |
| `audit=0` (Personal boot cmdline) | Documented in boot entry | Avoids audit syscall overhead on desktop. | Disables kernel auditd logs; AppArmor denials still log to `dmesg`/journal. |
| `dis_ucode_ldr` (seen in user's existing cmdline) | **Recommended REMOVE** | Existing boot cmdline disables microcode loading. | Keeping `dis_ucode_ldr` leaves Gemini Lake silicon errata unpatched (`intel-ucode` `20260925` is already installed). Removing it applies stability/errata fixes at **zero runtime cost** when `mitigations=off`. |

---

## 6. AutoFDO & Propeller Assessment (Future v2, Non-Blocking)

- **Hardware feasibility**: Confirmed on the target PC — Intel Goldmont Plus exposes **32-entry LBR** (`/sys/devices/cpu/caps/branches = 32`, `pmu_name = goldmont_plus`, `max_precise = 3`).
- **Kernel readiness**: Linux `7.3.10` already supports `CONFIG_AUTOFDO_CLANG` and `CONFIG_PROPELLER_CLANG`, and already includes the `-fno-sample-profile-use-profi` fix in `scripts/Makefile.autofdo` (which avoids Clang 21+ Profi compile-time hangs and FS-AFDO regressions).
- **Why deferred from v1**: AutoFDO requires booting a training kernel with debug info, recording realistic desktop workloads locally (`perf record -a -b -e br_inst_retired.near_taken:pp`), converting the trace via `create_llvm_prof` / `llvm-profgen`, and feeding the profile into CI. That depends on first shipping and booting v1 (and installing `perf`/`llvm` locally when ready).

---

## 7. GitHub Actions Runner Limits (2026 Public Repo)

- Standard `ubuntu-latest` runner on **public** repositories: **4 vCPU**, **16 GB RAM**, **6-hour** job timeout, **10 GB** cache per repo (7-day eviction), **~14 GB** free SSD before cleanup.
- Cleanup step (`sudo rm -rf /usr/share/dotnet /opt/ghc /usr/local/lib/android /usr/local/share/boost /opt/hostedtoolcache`) reclaims 30+ GB, and the `archlinux:base-devel` container builds on the host-mounted SSD (`BUILDDIR=/work/build-tmp`) rather than tmpfs.
- A single job comfortably fits Personal (~15–25 min est., unverified) and Portable (~45–75 min est., unverified) without splitting.
