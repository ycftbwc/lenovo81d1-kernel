# Patch Series Provenance & License Table

Base upstream kernel: **Linux `7.3.10`** (`GPL-2.0-only`). Every patch below is `GPL-2.0-only` / `GPL-2.0` compatible.

> Notes:
> - CachyOS commit `7149b93501` (`kbuild: AutoFDO: Disable Profi (-fno-sample-profile-use-profi)`) was verified to be **already merged upstream** in Linux `7.3.10` (`scripts/Makefile.autofdo`) and was omitted.
> - CachyOS commit `4e48bd10fb` (`usb: pci-quirks: always assert xHCI OS ownership`) was verified to be **already merged upstream** in Linux `7.3.10` (`drivers/usb/host/pci-quirks.c` lines 1204–1227) and was omitted.

| # | Patch | Feature / Rationale | Origin (Project & Commit / Version) | License |
|---|---|---|---|---|
| 1 | `01-arch-base/0001-arch-unprivileged-userns-sysctl.patch` | Adds `kernel.unprivileged_userns_clone` sysctl for Arch compatibility. | `archlinux/linux` `d6d26a26df` (`v7.3.10-arch1`) | GPL-2.0 |
| 2 | `01-arch-base/0002-drm-i915-edp-wake-sink-on-dpcd-init.patch` | Wakes eDP DPRx sink before DPCD caps read to prevent AUX_CH failures on Intel `i915`. | `archlinux/linux` `7f514e1bf1` (`v7.3.10-arch1`, author Arun R Murthy) | GPL-2.0 |
| 3 | `02-compiler-cpu/0001-x86-add-march-targets-v2-goldmont-plus.patch` | Adds `CONFIG_GENERIC_CPU` + `CONFIG_X86_64_VERSION` (capped at `range 1 2`, no AVX) and `CONFIG_MGOLDMONTPLUS` (`-march=goldmont-plus -mtune=goldmont-plus`). | Adapted for `7.3.10` from `CachyOS/linux` `71e9c134e7` + `graysky2/kernel_compiler_patch` | GPL-2.0 |
| 4 | `02-compiler-cpu/0002-kbuild-optimize-harder-o3-and-llvm-pipeliner.patch` | Adds `CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3`, enables LLVM machine pipeliner (`-mllvm -enable-pipeliner`), and adds `-mno-avx2 -fno-tree-vectorize` x86 guard. | Adapted for `7.3.10` from `CachyOS/linux` `12d17b523d` & `8f28aedefc` (Makefile hunk only) + `Frogging-Family/linux-tkg` `0013-optimize_harder_O3.patch` | GPL-2.0 |
| 5 | `03-scheduler/0001-bore-7.0.4-scheduler.patch` | BORE `7.0.4` (Burst-Oriented Response Enhancer) on top of EEVDF; runtime toggle via `kernel.sched_bore`. | `firelzrd/bore-scheduler` `0001-linux7.3-rc2-bore-7.0.4.patch` (Masahito S), rebased `requeue_delayed_task` hunks onto `7.3.10` per CachyOS `bore-cachy` | GPL-2.0 |
| 6 | `03-scheduler/0002-sched-inline-finish-task-switch.patch` | Inlines `finish_task_switch()` and helpers to reduce context-switch latency (6.6–7.5% faster unmitigated, 34–44% with `spectre_v2_user=on`). | `CachyOS/linux` `002485ba38` (Xie Yuanbin) | GPL-2.0 |
| 7 | `03-scheduler/0003-sched-fair-avoid-double-scan-detach-tasks.patch` | Sets `env.loop_max` under RQ lock to avoid double-scanning `cfs_tasks` in `detach_tasks()`. | `CachyOS/linux` `d6daf7b093` (Huang Shijie) | GPL-2.0 |
| 8 | `04-memory-zram/0001-zram-shared-decomp-and-zstd-improvements.patch` | 15 remaining upstream-queued zram improvements (2 already in `7.3.10`): separate R/W streams, shared decompression streams, removing empty zstd C/D dictionaries and `kvzalloc()`. | `CachyOS/linux` merge `33ff91e97e` (`7.3/zram`) | GPL-2.0 |
| 9 | `04-memory-zram/0002-evdev-call-rcu-detach-client.patch` | Replaces `synchronize_rcu()` with `call_rcu()` in `evdev_detach_client()` to eliminate input close/VT-switch stalls. | `CachyOS/linux` `1e648d7592` (Kenny Levinsen) | GPL-2.0 |
| 10 | `05-io-storage/0001-adios-3.3.0r3-io-scheduler.patch` | ADIOS `3.3.0r3` Adaptive Deadline I/O scheduler (built as `=m` for optional benchmarking alongside BFQ/Kyber/mq-deadline). | `firelzrd/adios` `0001-linux7.3-rc1-ADIOS-3.3.0r3.patch` (Masahito S) | GPL-2.0 |
| 11 | `06-networking/0001-tcp-bbr3-congestion-control.patch` | Adds Google TCP BBRv3 (`tcp_bbr3`, `CONFIG_DEFAULT_BBR3`) addressing BBRv1 queue buildup/loss behavior. | `CachyOS/linux` merge `34dbffab2d` (`5b121d2f9e`, `a52f724cc5`) | GPL-2.0 |
| 12 | `07-boot-laptop/0001-clear-ata-init-before-graphics.patch` | Initializes `ata/` before `gpu/` in `drivers/Makefile` so async SATA HDD probing overlaps with `i915` init. | Clear Linux via `linux-tkg` `0002-clear-patches.patch` (Arjan van de Ven) | GPL-2.0 |
| 13 | `07-boot-laptop/0002-clear-pci-pme-wakeup-timeout.patch` | Raises `PME_TIMEOUT` from `1000` to `4000` ms to reduce unnecessary laptop PCI PME polling wakeups. | Clear Linux via `linux-tkg` `0002-clear-patches.patch` (Arjan van de Ven) | GPL-2.0 |
