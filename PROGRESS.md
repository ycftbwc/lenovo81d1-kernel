# Progress

Can be resumed from this file alone. Status markers: `done`, `in progress`, `verified by CI`, `unverified`, `pending`.

## Current State

- **Pinned kernel**: Linux `7.3.10` (`pkgrel=1`), base Arch config `7.3.10.arch1-1` (`2f2a49f2b5762d11eab59897d2dc487a53bf70d0`)
- **Target order**: Personal (`linux-lenovo81d1`) first; Portable (`linux-lenovo81d1-portable`) validated in CI now, built only after Personal works.
- **CI workflows location**: `.github/workflows/` (enabled in Phase 3).
- **Validate run URL**: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50863596935 (`verified by CI` on `075afea`)
- **Build run URL**: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50863942958 (`variant=personal`, `commit=075afea`, `in progress`)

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
- [x] Scripts: `fetch-source.sh`, `apply-patches.sh`, `generate-config.sh`, `verify-config.py`, `bump-release.sh`, `qemu-boot-test.sh`, `benchmark.py` (`fetch`/`apply`/`generate`/`verify` `verified by CI`; `bump-release`/`qemu-boot-test`/`benchmark` `unverified`)
- [x] PKGBUILDs: `linux-lenovo81d1`, `linux-lenovo81d1-portable`, `lenovo81d1-settings` (`done`, CI build `in progress` / `unverified`)
- [x] CI workflows in `ci-pending/`: `validate.yml`, `build-release.yml`, `check-upstream.yml` (`done`, CI `unverified`)
- [x] Local syntax checks + PII audit (`done`)

## Phase 3: CI — `in progress`

- [x] Create public GitHub repo `ycftbwc/lenovo81d1-kernel` and push `main` (`done`)
- [x] Move `ci-pending/` → `.github/workflows/` (`done`)
- [x] `validate.yml` green — PII scan (52 files), 13/13 patches (`--fuzz=0`), Personal (109/109) + Portable (91/91) configs (`verified by CI`: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50863596935)
- [~] Dispatch `build-release.yml` (`variant=personal`, `publish_release=true`) — **started**, awaiting user wakeup (`in progress`: https://github.com/ycftbwc/lenovo81d1-kernel/actions/runs/50863942958)
- [ ] Full compilation, QEMU no-AVX boot test, and GitHub Release publishing (`unverified` — pending build completion)
- [ ] After Personal succeeds & user confirms: boot-test report, install/benchmark feedback, then build Portable

## Next Step

Wait for user to report that Personal build run `50863942958` has finished (do NOT poll). Then inspect the result/logs, fix any failure or deliver final report with build time, verified artifacts, install/sign/rollback commands, and benchmark instructions.
