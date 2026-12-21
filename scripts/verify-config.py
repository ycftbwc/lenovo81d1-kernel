#!/usr/bin/env python3
"""Verify post-olddefconfig .config invariants for personal or portable builds."""

from __future__ import annotations

import pathlib
import sys


def parse_dot_config(path: pathlib.Path) -> dict[str, str]:
    cfg: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("# CONFIG_") and line.endswith(" is not set"):
            sym = line.split()[1]
            cfg[sym] = "n"
        elif line.startswith("CONFIG_") and "=" in line:
            k, v = line.split("=", 1)
            cfg[k] = v
    return cfg


def parse_required(path: pathlib.Path) -> list[tuple[str, str]]:
    rules: list[tuple[str, str]] = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if "=" not in line:
            raise ValueError(f"Invalid rule in {path}: {line!r}")
        k, v = line.split("=", 1)
        rules.append((k.strip(), v.strip()))
    return rules


def matches(actual: str, expected: str) -> bool:
    if "|" in expected:
        return actual in [opt.strip() for opt in expected.split("|")]
    return actual == expected


def main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] not in {"personal", "portable"}:
        print("Usage: verify-config.py <personal|portable> <path/to/.config>", file=sys.stderr)
        return 2

    variant = argv[1]
    dot_config = pathlib.Path(argv[2])
    repo_root = pathlib.Path(__file__).resolve().parent.parent

    if not dot_config.is_file():
        print(f"ERROR: Config file not found: {dot_config}", file=sys.stderr)
        return 2

    cfg = parse_dot_config(dot_config)
    failures: list[str] = []

    # Hard architecture safety invariants (Gemini Lake has NO AVX; CI host CPU != target CPU).
    native_val = cfg.get("CONFIG_X86_NATIVE_CPU", "n")
    if native_val != "n":
        failures.append(f"SAFETY: CONFIG_X86_NATIVE_CPU={native_val} (MUST be n)")
    ver_val = cfg.get("CONFIG_X86_64_VERSION")
    if ver_val in {"3", "4"}:
        failures.append(f"SAFETY: CONFIG_X86_64_VERSION={ver_val} (MUST NOT be >= 3 / AVX)")

    checked = 0
    for req_file in [
        repo_root / "configs" / "verify" / "common.required",
        repo_root / "configs" / "verify" / f"{variant}.required",
    ]:
        for sym, expected in parse_required(req_file):
            checked += 1
            actual = cfg.get(sym, "<absent>")
            # Absent tristate/bool treated as 'n' when expected is 'n'.
            effective = "n" if actual == "<absent>" and expected == "n" else actual
            if not matches(effective, expected):
                failures.append(f"{req_file.name}: {sym} expected={expected} actual={actual}")

    if failures:
        print(f"FAIL: {len(failures)}/{checked} config assertions failed for '{variant}':", file=sys.stderr)
        for msg in failures:
            print(f"  - {msg}", file=sys.stderr)
        return 1

    print(f"PASS: All {checked} config assertions + safety invariants satisfied for '{variant}'.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
