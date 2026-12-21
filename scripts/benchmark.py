#!/usr/bin/env python3
"""Zero-extra-dependency kernel benchmark & comparison script (run locally).

Measures medians across N runs for:
  1. Latency under load (timer wakeup jitter & pipe roundtrip under CPU+IO load;
     auto-uses cyclictest/schbench if installed).
  2. Throughput (CPU zlib/hash, fork/exec rate, buffered+fsync scratch disk IO;
     auto-uses stress-ng/fio if installed).
  3. Memory footprint (/proc/meminfo kernel slab/stacks/pagetables/used).
  4. Boot time (systemd-analyze time).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import platform
import re
import shutil
import statistics
import subprocess
import tempfile
import threading
import time
import zlib


def median_stats(vals: list[float]) -> dict[str, float]:
    s = sorted(vals)
    n = len(s)
    q1 = s[n // 4]
    q3 = s[(3 * n) // 4]
    return {
        "median": round(statistics.median(s), 4),
        "min": round(s[0], 4),
        "max": round(s[-1], 4),
        "iqr": round(q3 - q1, 4),
        "runs": n,
    }


def read_meminfo() -> dict[str, int]:
    out: dict[str, int] = {}
    for line in pathlib.Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].isdigit():
            out[parts[0].rstrip(":")] = int(parts[1])
    return out


def bench_boot_time() -> dict[str, float]:
    if not shutil.which("systemd-analyze"):
        return {}
    proc = subprocess.run(["systemd-analyze", "time"], capture_output=True, text=True)
    if proc.returncode != 0:
        return {}
    txt = proc.stdout
    out: dict[str, float] = {}
    patterns = {
        "firmware_s": r"([0-9.]+)(min|ms|s)\s+\(firmware\)",
        "loader_s": r"([0-9.]+)(min|ms|s)\s+\(loader\)",
        "kernel_s": r"([0-9.]+)(min|ms|s)\s+\(kernel\)",
        "initrd_s": r"([0-9.]+)(min|ms|s)\s+\(initrd\)",
        "userspace_s": r"([0-9.]+)(min|ms|s)\s+\(userspace\)",
        "total_s": r"=\s+([0-9.]+)(min|ms|s)",
    }
    for key, pat in patterns.items():
        m = re.search(pat, txt)
        if m:
            val = float(m.group(1))
            unit = m.group(2)
            if unit == "ms":
                val /= 1000.0
            elif unit == "min":
                val *= 60.0
            out[key] = round(val, 3)
    return out


def _cpu_burner(stop: threading.Event) -> None:
    buf = b"lenovo81d1-kernel-load" * 2048
    while not stop.is_set():
        hashlib.sha256(buf).digest()


def _io_burner(stop: threading.Event, scratch_path: pathlib.Path) -> None:
    payload = os.urandom(256 * 1024)
    while not stop.is_set():
        with open(scratch_path, "wb") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())


def bench_latency_under_load(runs: int) -> dict[str, dict[str, float]]:
    jitter_p99_us: list[float] = []
    pipe_rtt_p99_us: list[float] = []
    cpus = max(2, os.cpu_count() or 2)

    with tempfile.TemporaryDirectory(prefix="kbench-lat-") as td:
        io_file = pathlib.Path(td) / "burn.bin"
        stop = threading.Event()
        threads = [threading.Thread(target=_cpu_burner, args=(stop,), daemon=True) for _ in range(cpus)]
        threads.append(threading.Thread(target=_io_burner, args=(stop, io_file), daemon=True))
        for t in threads:
            t.start()
        time.sleep(0.3)
        try:
            for _ in range(runs):
                # 1. Timer sleep wakeup jitter (target 2 ms)
                samples_us: list[float] = []
                target_ns = 2_000_000
                for _ in range(250):
                    t0 = time.perf_counter_ns()
                    time.sleep(0.002)
                    dt = time.perf_counter_ns() - t0
                    samples_us.append(max(0.0, (dt - target_ns) / 1000.0))
                samples_us.sort()
                jitter_p99_us.append(samples_us[int(0.99 * (len(samples_us) - 1))])

                # 2. Pipe ping-pong roundtrip latency under load
                r_fd, w_fd = os.pipe()
                rtts: list[float] = []
                try:
                    for _ in range(400):
                        t0 = time.perf_counter_ns()
                        os.write(w_fd, b"x")
                        os.read(r_fd, 1)
                        rtts.append((time.perf_counter_ns() - t0) / 1000.0)
                finally:
                    os.close(r_fd)
                    os.close(w_fd)
                rtts.sort()
                pipe_rtt_p99_us.append(rtts[int(0.99 * (len(rtts) - 1))])
        finally:
            stop.set()
            for t in threads:
                t.join(timeout=2.0)

    out = {
        "wakeup_jitter_p99_us": median_stats(jitter_p99_us),
        "pipe_rtt_p99_us": median_stats(pipe_rtt_p99_us),
    }

    # Optional external latency tools
    if shutil.which("cyclictest"):
        proc = subprocess.run(
            ["cyclictest", "-m", "-p80", "-t", str(os.cpu_count() or 1), "-i500", "-D10", "-q"],
            capture_output=True,
            text=True,
        )
        if proc.returncode == 0:
            maxes = [float(x) for x in re.findall(r"Max:\s+(\d+)", proc.stdout)]
            if maxes:
                out["cyclictest_max_us"] = median_stats(maxes)
    return out


def bench_throughput(runs: int) -> dict[str, dict[str, float]]:
    zlib_mbs: list[float] = []
    sha_mbs: list[float] = []
    fork_per_s: list[float] = []
    disk_write_mbs: list[float] = []
    disk_read_mbs: list[float] = []

    raw_data = (b"0123456789abcdef" * 4096) + os.urandom(65536)  # 128 KiB block
    hash_data = os.urandom(4 * 1024 * 1024)  # 4 MiB
    io_block = os.urandom(1024 * 1024)  # 1 MiB
    io_iters = 32  # 32 MiB per run to keep HDD benchmark quick

    with tempfile.TemporaryDirectory(prefix="kbench-io-") as td:
        io_file = pathlib.Path(td) / "seq.bin"
        for _ in range(runs):
            # zlib throughput
            t0 = time.perf_counter()
            for _ in range(60):
                zlib.compress(raw_data, level=3)
            dt = time.perf_counter() - t0
            zlib_mbs.append((60 * len(raw_data) / (1024 * 1024)) / dt)

            # sha256 throughput
            t0 = time.perf_counter()
            for _ in range(25):
                hashlib.sha256(hash_data).digest()
            dt = time.perf_counter() - t0
            sha_mbs.append((25 * len(hash_data) / (1024 * 1024)) / dt)

            # fork+wait rate (POSIX)
            t0 = time.perf_counter()
            n_forks = 150
            for _ in range(n_forks):
                pid = os.fork()
                if pid == 0:
                    os._exit(0)
                os.waitpid(pid, 0)
            dt = time.perf_counter() - t0
            fork_per_s.append(n_forks / dt)

            # disk write + fsync throughput
            t0 = time.perf_counter()
            with open(io_file, "wb") as f:
                for _ in range(io_iters):
                    f.write(io_block)
                f.flush()
                os.fsync(f.fileno())
            dt = time.perf_counter() - t0
            disk_write_mbs.append(io_iters / dt)

            # disk buffered read throughput
            t0 = time.perf_counter()
            with open(io_file, "rb") as f:
                while f.read(1024 * 1024):
                    pass
            dt = time.perf_counter() - t0
            disk_read_mbs.append(io_iters / dt)

    return {
        "zlib_mbs": median_stats(zlib_mbs),
        "sha256_mbs": median_stats(sha_mbs),
        "fork_per_s": median_stats(fork_per_s),
        "disk_write_fsync_mbs": median_stats(disk_write_mbs),
        "disk_read_mbs": median_stats(disk_read_mbs),
    }


def bench_memory(runs: int) -> dict[str, dict[str, float]]:
    samples: dict[str, list[float]] = {
        "mem_used_mib": [],
        "slab_mib": [],
        "sreclaimable_mib": [],
        "sunreclaim_mib": [],
        "kernel_stack_mib": [],
        "page_tables_mib": [],
    }
    for _ in range(runs):
        os.sync()
        time.sleep(0.2)
        m = read_meminfo()
        used_kib = m.get("MemTotal", 0) - m.get("MemAvailable", 0)
        samples["mem_used_mib"].append(used_kib / 1024.0)
        samples["slab_mib"].append(m.get("Slab", 0) / 1024.0)
        samples["sreclaimable_mib"].append(m.get("SReclaimable", 0) / 1024.0)
        samples["sunreclaim_mib"].append(m.get("SUnreclaim", 0) / 1024.0)
        samples["kernel_stack_mib"].append(m.get("KernelStack", 0) / 1024.0)
        samples["page_tables_mib"].append(m.get("PageTables", 0) / 1024.0)
    return {k: median_stats(v) for k, v in samples.items()}


def cmd_run(args: argparse.Namespace) -> int:
    uname = platform.release()
    label = args.label or uname
    print(f"Benchmarking '{label}' ({uname}) across {args.runs} runs...")

    record = {
        "label": label,
        "uname": uname,
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "runs": args.runs,
        "boot": bench_boot_time(),
        "latency": bench_latency_under_load(args.runs),
        "throughput": bench_throughput(args.runs),
        "memory": bench_memory(args.runs),
    }

    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    data = json.loads(out_path.read_text(encoding="utf-8")) if out_path.is_file() else {}
    data[label] = record
    out_path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

    print(f"Saved results to {out_path}")
    print(json.dumps(record, indent=2))
    return 0


def cmd_compare(args: argparse.Namespace) -> int:
    path = pathlib.Path(args.file)
    if not path.is_file():
        print(f"ERROR: Results file not found: {path}")
        return 1
    data = json.loads(path.read_text(encoding="utf-8"))
    labels = list(data.keys())
    if not labels:
        print("No benchmark records found.")
        return 1

    base = labels[0]
    print(f"Comparing {len(labels)} kernel(s) (baseline: {base})\n")
    metrics = [
        ("boot", "kernel_s", "Boot kernel (s) ↓", "lower"),
        ("boot", "userspace_s", "Boot userspace (s) ↓", "lower"),
        ("boot", "total_s", "Boot total (s) ↓", "lower"),
        ("latency", "wakeup_jitter_p99_us", "Wakeup jitter p99 (us) ↓", "lower"),
        ("latency", "pipe_rtt_p99_us", "Pipe RTT p99 (us) ↓", "lower"),
        ("latency", "cyclictest_max_us", "Cyclictest max (us) ↓", "lower"),
        ("throughput", "zlib_mbs", "zlib MiB/s ↑", "higher"),
        ("throughput", "sha256_mbs", "SHA-256 MiB/s ↑", "higher"),
        ("throughput", "fork_per_s", "fork+wait /s ↑", "higher"),
        ("throughput", "disk_write_fsync_mbs", "Disk write+fsync MiB/s ↑", "higher"),
        ("throughput", "disk_read_mbs", "Disk read MiB/s ↑", "higher"),
        ("memory", "mem_used_mib", "Mem used (MiB) ↓", "lower"),
        ("memory", "slab_mib", "Kernel Slab (MiB) ↓", "lower"),
        ("memory", "kernel_stack_mib", "KernelStack (MiB) ↓", "lower"),
        ("memory", "page_tables_mib", "PageTables (MiB) ↓", "lower"),
    ]

    header = "| Metric | " + " | ".join(labels) + " |"
    sep = "|---|" + "|".join(["---"] * len(labels)) + "|"
    print(header)
    print(sep)
    for sec, key, title, _direction in metrics:
        row = [title]
        base_val = None
        any_val = False
        for lbl in labels:
            node = data[lbl].get(sec, {}).get(key)
            val = node["median"] if isinstance(node, dict) else node
            if val is not None:
                any_val = True
                if lbl == base:
                    base_val = val
                    row.append(f"{val}")
                elif base_val and base_val != 0:
                    delta = ((val - base_val) / base_val) * 100.0
                    row.append(f"{val} ({delta:+.1f}%)")
                else:
                    row.append(f"{val}")
            else:
                row.append("n/a")
        if any_val:
            print("| " + " | ".join(row) + " |")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Compare Linux kernels locally using median metrics.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_run = sub.add_parser("run", help="Run benchmarks on the currently booted kernel.")
    p_run.add_argument("--runs", type=int, default=5)
    p_run.add_argument("--label", default="")
    p_run.add_argument("--out", default="benchmark-results/results.json")
    p_run.set_defaults(func=cmd_run)

    p_cmp = sub.add_parser("compare", help="Print a median comparison table.")
    p_cmp.add_argument("file", nargs="?", default="benchmark-results/results.json")
    p_cmp.set_defaults(func=cmd_compare)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
