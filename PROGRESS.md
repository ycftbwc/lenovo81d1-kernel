# Progress

Can be resumed from this file alone. Status markers: `done`, `in progress`, `verified by CI`, `unverified`, `pending`.

## Current State

- **Pinned kernel**: Linux `7.3.10` (`pkgrel=1`), base Arch config `7.3.10.arch1-1` (`2f2a49f2b5762d11eab59897d2dc487a53bf70d0`)
- **Target order**: Personal (`linux-lenovo81d1`) first; Portable (`linux-lenovo81d1-portable`) validated in CI now, built only after Personal works.
- **CI workflows location**: `.github/workflows/` (enabled in Phase 3).
- **Validate run URL**: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50863596935 (`verified by CI` on `075afea`; also green on `941a550`: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50869166056)
- **Build run URL (compile + pkg)**: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50869178562 (`941a550`, `build_seconds=1934` / 32m 14s; prior `50863942958` compiled in `1241s` / 20m 41s)
- **QEMU no-AVX boot + Release run URL**: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/51059038635 (`0cb7eab`, `success`)
- **Published Release**: https://github.com/ycftbwc/lenovo81d1-kernel/releases/tag/v7.3.10-1-personal

## Phase 1: Research and Version Pinned — `done`

- Read real hardware, modules, packages, boot setup, Secure Boot (`sbctl` + UKI + GRUB fallback), and DKMS state (none installed) from the target PC.
- Audited previous `linux-tkg` (Linux `7.0.1`) attempt and decided keep/update/drop for every customization in `DECISIONS.md`.
- Compared upstream stable `7.3.10` vs `7.4.0`, Arch Linux `7.3.10-arch1`, CachyOS `cachyos-7.3.10-1`, XanMod, Zen/Liquorix, and Clear Linux patches.
- Verified upstream `v7.3.10` Kconfig/Makefile context (`arch/x86/Kconfig.cpu`, `arch/x86/Makefile`, `Makefile`, `init/Kconfig`, `kernel/Kconfig.preempt`, `kernel/Kconfig.hz`, `drivers/block/zram/Kconfig`, `block/Kconfig.iosched`).
- Verified GitHub Actions 2026 public runner limits (`4 vCPU`, `16 GB RAM`, `6h` job limit, `10 GB` cache, `~14 GB` free SSD before cleanup).
- Verified Intel Goldmont Plus PMU/LBR support (`pmu_name=goldmont_plus`, `branches=32`, `max_precise=3`) for future AutoFDO/Propeller profiling.
- Pinned tarball & Arch config SHA256 checksums in `versions.env`.

## Phase 2: Repository, Patches, Configs, PKGBUILDs, Scripts, Workflows — `in progress`

- [x] Git repo initialized (`main`), noreply commit identity set (`done`)
- [x] `LICENSE` (GPL-2.0-only), `.gitignore` (excludes `TASK.md` and build artifacts), `versions.env` (`done`)
- [x] `PROGRESS.md`, `DECISIONS.md`, `README.md` (`done`, CI sections `unverified`)
- [x] Curated 13-patch series in `patches/` + `patches/series` + `patches/PATCHES.md` (`verified by CI`, `--fuzz=0` in run `50863596935`)
- [x] `configs/keep-modules.list`, `configs/{common,personal,portable}/*.frag`, `configs/verify/*.required` (`verified by CI`, Personal 109/109 + Portable 91/91 in run `50863596935`)
- [x] Scripts: `fetch-source.sh`, `apply-patches.sh`, `generate-config.sh`, `verify-config.py`, `qemu-boot-test.sh` (`verified by CI`); `bump-release.sh`, `benchmark.py` (`unverified`)
- [x] PKGBUILDs: `linux-lenovo81d1`, `lenovo81d1-settings` (`verified by CI` in runs `50869178562` & `51059038635`); `linux-lenovo81d1-portable` (config `verified by CI`, build `pending` until Personal works on hardware)
- [x] CI workflows in `ci-pending/`: `validate.yml`, `build-release.yml`, `check-upstream.yml` (`done`, CI `unverified`)
- [x] Local syntax checks + PII audit (`done`)

## Phase 3: CI — `in progress`

- [x] Create public GitHub repo `ycftbwc/lenovo81d1-kernel` and push `main` (`done`)
- [x] Move `ci-pending/` → `.github/workflows/` (`done`)
- [x] `validate.yml` green — PII scan (52 files), 13/13 patches (`--fuzz=0`), Personal (109/109) + Portable (91/91) configs (`verified by CI`: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50863596935)
- [x] Full compilation & Arch packaging (`linux-lenovo81d1` 26.2 MiB, `-headers` 39.9 MiB, `-settings` 4.1 KiB) (`verified by CI`: `1934s` in run `50869178562`; `1241s` in run `50863942958`)
- [x] QEMU no-AVX boot test (`-cpu Nehalem,+movbe,... -accel tcg`, freestanding `-nostdlib -mno-sse -mno-avx` `/init`) (`verified by CI` in run `51059038635`: `Linux 7.3.10-1-lenovo81d1 #1 SMP PREEMPT_DYNAMIC`, `sched_bore=1`, `tcp_cc=bbr3`, `lru_gen=0x0007`, no AVX, `LENOVO81D1_BOOT_TEST_PASS`)
- [x] GitHub Release `v7.3.10-1-personal` published with 3 `.pkg.tar.zst` assets, `SHA256SUMS`, `build-meta.txt`, and `qemu-boot.log` (`verified by CI`: https://github.com/ycftbwc/lenovo81d1-kernel/releases/tag/v7.3.10-1-personal)
- [ ] Real-hardware boot on IdeaPad 330-15IGM (81D1) + `sbctl` signing + local `scripts/benchmark.py` comparison (`unverified` — user step)
- [ ] Portable build (`linux-lenovo81d1-portable`, `x86-64-v2`) (`pending` — start only after Personal works)

## Next Step

User downloads & verifies `v7.3.10-1-personal`, installs alongside current kernel, builds/signs UKI with `sbctl` (using `BootNext`), tests hardware + workflow, and runs `scripts/benchmark.py` against stock Arch and `linux-cachyos`. Once confirmed working, dispatch `build-release.yml` with `variant=portable`.
