#!/usr/bin/env python3
"""Run the Rune side of Sati's stress comparison without editing the Rune checkout."""

import argparse
import csv
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import random
import re
import shutil
import statistics

from run import HERE, capture, fixtures, nearest, run_bounded

EXAMPLE = "sati_rune_stress"
WINDOW_EXAMPLE = "sati_rune_window"
CASES = {
    "targets": (128, 512, 2_000, 4_096, 8_000, 10_000),
    "list": (10_000, 100_000),
    "table-warm": (10_000, 100_000),
    "table-sort": (10_000, 100_000),
    "tree-warm": (10_000, 100_000),
    "tree-uncached": (10_000, 100_000),
    "tree-expand": (10_000, 100_000),
    "images-decode": (144,),
    "mixed-cpu": (16, 64, 128, 180, 192, 256),
    "mixed-window": (16, 64, 128, 180, 192, 256),
}
FIELDS = ("sample", "ns", "built", "layout_nodes", "commits", "glyphs")
WINDOW_FIELDS = ("submit_gap_ns", "update_ns", "encode_ns", "skipped")


def summarize(rows, outcomes, path):
    records = []
    for case, size in sorted({(row["case"], row["size"]) for row in outcomes}):
        runs = [row for row in outcomes if (row["case"], row["size"]) == (case, size)]
        successful = {row["repeat"] for row in runs if row["status"] == "pass"}
        samples = [row for row in rows if (row["case"], row["size"]) == (case, size) and row["repeat"] in successful]
        times = sorted(row["ns"] for row in samples)
        record = dict(case=case, size=size, passed=len(successful), runs=len(runs), samples=len(samples))
        for field, stat in (("median_ms", statistics.median), ("p95_ms", lambda xs: nearest(xs, .95)),
                            ("p99_ms", lambda xs: nearest(xs, .99))):
            record[field] = round(stat(times) / 1e6, 6) if times else ""
        for field in ("built", "layout_nodes", "commits", "glyphs"):
            record[field + "_max"] = max((row[field] for row in samples), default="")
        for field in WINDOW_FIELDS[:-1]:
            vals = [row[field] for row in samples if field in row]
            record[field.replace("_ns", "_median_ms")] = round(statistics.median(vals) / 1e6, 6) if vals else ""
        record["skipped"] = sum(row["skipped"] for row in samples) if samples and case == "mixed-window" else ""
        record["rss_max_kib"] = max((row["rss_kib"] for row in runs if row["rss_kib"] is not None), default="")
        record["outcome"] = "; ".join(sorted({row["detail"] for row in runs if row["status"] != "pass"}))
        records.append(record)
    with path.open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(records[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--rune", type=Path, help="read-only source; copy into the output directory")
    source.add_argument("--staged-rune", type=Path, help="explicitly disposable workspace copy, for fast iteration")
    parser.add_argument("--target-dir", type=Path, help="optional reusable Cargo target directory")
    parser.add_argument("--case", nargs="+", choices=tuple(CASES))
    parser.add_argument("--size", nargs="+", type=int, help="filter selected cases by size")
    parser.add_argument("--warm", type=int, default=12)
    parser.add_argument("--samples", type=int, default=120)
    parser.add_argument("--repeat", type=int, default=3)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--timeout", type=float, default=60)
    parser.add_argument("--seed", type=int, default=141)
    parser.add_argument("--online-rune", action="store_true", help="allow Cargo to fetch missing Rune dependencies")
    parser.add_argument("--strict", action="store_true")
    opts = parser.parse_args()
    if min(opts.warm, opts.samples, opts.repeat, opts.timeout, opts.jobs) < 1:
        parser.error("warm, samples, repeat, timeout and jobs must be positive")
    cases = {
        (case, size): min(opts.samples, 40) if case == "images-decode" else opts.samples
        for case in (opts.case or (name for name in CASES if name != "mixed-window"))
        for size in CASES[case] if opts.size is None or size in opts.size
    }
    if not cases:
        parser.error("no cases selected")
    out = opts.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    logs = out / "logs"
    logs.mkdir()
    if opts.rune:
        rune = out / "rune"
        shutil.copytree(opts.rune, rune, ignore=shutil.ignore_patterns(".git", "target"))
    else:
        rune = opts.staged_rune.resolve()
    manifest = rune / "Cargo.toml"
    lock = rune / "Cargo.lock"
    drivers = {}
    for name, filename, needed in (
        (EXAMPLE, "rune.rs", any(case != "mixed-window" for case, _ in cases)),
        (WINDOW_EXAMPLE, "rune_window.rs", any(case == "mixed-window" for case, _ in cases)),
    ):
        if needed:
            drivers[name] = (HERE / filename).read_bytes()
            (rune / "crates" / "rune" / "examples" / (name + ".rs")).write_bytes(drivers[name])
    fixtures(out / "fixtures")
    target = (opts.target_dir or out / "target").resolve()
    cargo = ["cargo", "build", "--locked", "--profile", "perf", "-p", "rune",
             "--manifest-path", str(manifest), "--target-dir", str(target), "--jobs", str(opts.jobs)]
    for name in drivers:
        cargo.extend(["--example", name])
    if not opts.online_rune:
        cargo.append("--offline")
    status, _, expired = run_bounded(cargo, logs / "build.stdout", logs / "build.stderr", max(opts.timeout, 600))
    if status or expired:
        raise SystemExit(f"Rune build failed (exit {status}, timeout={expired}); see {logs / 'build.stderr'}")
    env = os.environ.copy()
    env["RUNE_PERF"] = "0"
    env["RUST_BACKTRACE"] = "0"
    if WINDOW_EXAMPLE in drivers:
        env["WINIT_UNIX_BACKEND"] = "wayland"
        env.pop("DISPLAY", None)
    metadata = dict(
        cargo_lock_sha256=hashlib.sha256(lock.read_bytes()).hexdigest(),
        driver_sha256={name: hashlib.sha256(driver).hexdigest() for name, driver in drivers.items()},
        rune_core_sha256=hashlib.sha256(b"".join(
            file.read_bytes() for file in sorted((rune / "crates" / "rune" / "src").rglob("*.rs"))
        )).hexdigest(), rustc=capture(["rustc", "--version"]), profile="perf", compiler_mode="optimized",
        warm=opts.warm, repeat=opts.repeat, samples=opts.samples, seed=opts.seed, timeout_seconds=opts.timeout,
        cases=[dict(case=case, size=size, samples=count) for (case, size), count in sorted(cases.items())],
    )
    (out / "env.json").write_text(json.dumps(metadata, indent=2) + "\n")
    rng = random.Random(opts.seed)
    rows, outcomes = [], []
    for repeat in range(opts.repeat):
        order = list(cases)
        rng.shuffle(order)
        for case, size in order:
            base = logs / f"{case}-{size}-{repeat}"
            stdout, stderr = base.with_suffix(".stdout"), base.with_suffix(".stderr")
            expected = cases[case, size]
            binary = target / "perf" / "examples" / (WINDOW_EXAMPLE if case == "mixed-window" else EXAMPLE)
            fields = FIELDS + WINDOW_FIELDS if case == "mixed-window" else FIELDS
            status, _, expired = run_bounded([str(binary), case, str(size), str(opts.warm), str(expected),
                                              str(out / "fixtures")], stdout, stderr, opts.timeout, env)
            text = stdout.read_text(errors="replace")
            errors = stderr.read_text(errors="replace")
            tag = dict(case=case, size=size, repeat=repeat)
            found = []
            for line in text.splitlines():
                if line.startswith("sample "):
                    values = [int(value) for value in line.split()[1:]]
                    if len(values) == len(fields):
                        found.append(dict(**tag, **dict(zip(fields, values))))
            complete = "complete" in text.splitlines() and [row["sample"] for row in found] == list(range(expected))
            result, detail = "pass", ""
            if expired:
                result, detail = "timeout", "process group exceeded timeout"
            elif status or not complete:
                result = "failed"
                panic = re.search(r"panicked at [^\n]+\n([^\n]+)", errors)
                detail = panic[1] if panic else f"incomplete sample stream (exit {status})"
            peak = re.search(r"^memory (\d+)\s+kB$", text, re.M)
            gpu = re.search(r"^rune: GPU (.+)$", errors, re.M)
            outcomes.append(dict(**tag, status=result, detail=detail, exit=status, samples=len(found),
                                 rss_kib=int(peak[1]) if peak else None, device=gpu[1] if gpu else None))
            rows.extend(found)
            print(f"Rune {case:13} {size:7,}  {repeat+1}/{opts.repeat}  {result}" + (f": {detail}" if detail else ""), flush=True)
    (out / "outcomes.json").write_text(json.dumps(outcomes, indent=2) + "\n")
    with (out / "raw.jsonl.gz").open("wb") as f, gzip.GzipFile(fileobj=f, mode="wb", mtime=0, filename="") as zipped:
        with io.TextIOWrapper(zipped) as stream:
            for row in rows:
                stream.write(json.dumps(row, separators=(",", ":")) + "\n")
    summarize(rows, outcomes, out / "summary.csv")
    if opts.strict and any(run["status"] != "pass" for run in outcomes):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
