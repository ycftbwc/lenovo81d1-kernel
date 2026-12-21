# Progress

Can be resumed from this file alone. Status markers: `done`, `in progress`, `verified by CI`, `unverified`, `pending`.

## Current State

- **Pinned kernel**: Linux `7.3.10` (`pkgrel=1`), base Arch config `7.3.10.arch1-1` (`2f2a49f2b5762d11eab59897d2dc487a53bf70d0`)
- **Target order**: Personal (`linux-lenovo81d1`) first; Portable (`linux-lenovo81d1-portable`) validated in CI now, built only after Personal works.
- **CI workflows location**: `.github/workflows/` (enabled in Phase 3).
- **Build run URL**: none yet.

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
- [x] Curated 13-patch series in `patches/` + `patches/series` + `patches/PATCHES.md` (`done`, CI apply `in progress`)
- [x] `configs/keep-modules.list`, `configs/{common,personal,portable}/*.frag`, `configs/verify/*.required` (`done`, CI `olddefconfig` `unverified`)
- [x] Scripts: `fetch-source.sh`, `apply-patches.sh`, `generate-config.sh`, `verify-config.py`, `bump-release.sh`, `qemu-boot-test.sh`, `benchmark.py` (`done`, CI execution `unverified`)
- [x] PKGBUILDs: `linux-lenovo81d1`, `linux-lenovo81d1-portable`, `lenovo81d1-settings` (`done`, CI build `unverified`)
- [x] CI workflows in `ci-pending/`: `validate.yml`, `build-release.yml`, `check-upstream.yml` (`done`, CI `unverified`)
- [x] Local syntax checks + PII audit (`done`)

## Phase 3: CI — `in progress`

- [x] Create public GitHub repo `ycftbwc/lenovo81d1-kernel` and push `main` (`done`)
- [x] Move `ci-pending/` → `.github/workflows/` (`done`)
- [ ] `validate.yml` green (patches apply cleanly with `--fuzz=0`, Personal + Portable configs survive `olddefconfig`, `verify-config.py` passes) (`in progress`)
- [ ] Dispatch `build-release.yml` (`variant=personal`, `publish_release=true`) and hand live URL back to user without polling
- [ ] After Personal succeeds & user confirms: boot-test report, install/benchmark feedback, then build Portable

## Next Step

Fetch and generate the 15-patch series under `patches/` against verified upstream `v7.3.10` sources, then verify every Kconfig symbol in `configs/` against Arch Linux `7.3.10.arch1-1` `config.x86_64` and the patch diffs.
