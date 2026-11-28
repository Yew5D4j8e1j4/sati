#!/usr/bin/env python3
"""Run Sati steady-state workloads on Linux. All outputs go to a new --out directory."""

import argparse
import csv
import gzip
import hashlib
import io
import json
import math
import os
from pathlib import Path
import platform
import random
import re
import shutil
import signal
import statistics
import struct
import subprocess
import time
import zlib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
FIELDS = ("sample", "begin_ns", "build_ns", "end_ns", "built", "targets", "clips", "instances", "batches", "submissions", "skipped", "collect_ns")
GPU = {"images", "mixed"}
QUICK = {
    "targets": (128, 512), "lookup": (10_000,), "input": (1,),
    "list": (10_000,), "table-warm": (10_000,), "table-sort": (10_000,),
    "tree-uncached": (10_000,), "tree-warm": (10_000,), "tree-expand": (10_000,),
    "images": (144,), "mixed": (16, 64),
}
FULL = {
    "targets": (128, 512, 2_000, 4_096, 8_000, 10_000),
    "lookup": (128, 10_000, 100_000), "input": (1,),
    "list": (10_000, 100_000), "table-warm": (10_000, 100_000), "table-sort": (10_000, 100_000),
    "tree-uncached": (10_000, 100_000), "tree-warm": (10_000, 100_000),
    "tree-cold": (10_000, 100_000), "tree-expand": (10_000, 100_000), "tree-default": (100_000,),
    "images": (144,), "mixed": (16, 64, 128, 180, 192, 256),
}


def capture(args):
    return subprocess.check_output(args, cwd=ROOT, text=True, timeout=10).strip()


def run_bounded(args, out, err, timeout, env=None):
    with out.open("wb") as stdout, err.open("wb") as stderr:
        with subprocess.Popen(args, cwd=ROOT, env=env, stdout=stdout, stderr=stderr, start_new_session=True) as child:
            def stop(sig):
                try:
                    os.killpg(child.pid, sig)
                except ProcessLookupError:
                    pass

            def wait_until(deadline):
                while True:
                    pid, status, usage = os.wait4(child.pid, os.WNOHANG)
                    if pid:
                        child.returncode = os.waitstatus_to_exitcode(status)
                        return child.returncode, usage.ru_maxrss
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        return None
                    time.sleep(min(remaining, .02))

            try:
                result = wait_until(time.monotonic() + timeout)
                if result is not None:
                    return *result, False
                stop(signal.SIGTERM)
                result = wait_until(time.monotonic() + 1)
                # The group can outlive its leader.
                stop(signal.SIGKILL)
                if result is None:
                    _, status, usage = os.wait4(child.pid, 0)
                    child.returncode = os.waitstatus_to_exitcode(status)
                    result = child.returncode, usage.ru_maxrss
                return *result, True
            except BaseException:
                stop(signal.SIGKILL)
                raise


def png_chunk(label, data):
    return struct.pack(">I", len(data)) + label + data + struct.pack(">I", zlib.crc32(label + data))


def fixtures(directory):
    directory.mkdir()
    header = png_chunk(b"IHDR", struct.pack(">IIBBBBB", 32, 32, 8, 6, 0, 0, 0))
    for index in range(144):
        row = b"\0" + bytes((index, 255 - index, index ^ 42, 255)) * 32
        image = b"\x89PNG\r\n\x1a\n" + header + png_chunk(b"IDAT", zlib.compress(row * 32)) + png_chunk(b"IEND", b"")
        (directory / f"{index:03}.png").write_bytes(image)


def prepare(out):
    work = out / "work"
    work.mkdir()
    shutil.copytree(ROOT / "sati", work / "sati")
    for name in ("clay", "shaders"):
        (work / name).symlink_to(ROOT / name, target_is_directory=True)
    (work / "driver").mkdir()
    shutil.copyfile(HERE / "driver.odin.in", work / "driver" / "main.odin")
    shutil.copyfile(HERE / "probe.odin.in", work / "sati" / "stress_probe.odin")
    source = work / "sati" / "renderer_frame.odin"
    text = source.read_text()
    collect = "\tinstance_count := gpu_collect_instances(renderer, paint_frame, viewport, scale, fonts)"
    if text.count(collect) != 1:
        raise ValueError("renderer collection probe anchor changed")
    text = text.replace(collect, "\tstress_collect_start := SDL.GetTicksNS()\n" + collect +
                        "\n\tstress_collect_ns = SDL.GetTicksNS() - stress_collect_start")
    needle = "\tif !SDL.SubmitGPUCommandBuffer(command_buffer) {\n\t\tgpu_mark_device_lost"
    if text.count(needle) != 1:
        raise ValueError("renderer submission probe anchor changed")
    text = text.replace(needle, "\tstress_instances = instance_count\n" + needle)
    end = '\t\t\t"the device is in an error state; it is rebuilt before the next frame",\n\t\t)\n\t}'
    if text.count(end) != 1:
        raise ValueError("renderer success probe anchor changed")
    source.write_text(text.replace(end, end + " else if !renderer.gpu.device_lost && !renderer.gpu.instance_overflow {\n\t\tstress_submissions += 1\n\t}"))
    fixtures(out / "fixtures")
    return work / "driver"


def nearest(xs, percentile):
    return xs[max(math.ceil(len(xs) * percentile) - 1, 0)]


def summary(rows, outcomes, path):
    records = []
    for case, size in sorted({(row["case"], row["size"]) for row in outcomes}):
        runs = [row for row in outcomes if (row["case"], row["size"]) == (case, size)]
        successful = {run["repeat"] for run in runs if run["status"] == "pass"}
        samples = [row for row in rows if (row["case"], row["size"]) == (case, size) and row["repeat"] in successful]
        totals = sorted(sum(row[key] for key in ("begin_ns", "build_ns", "end_ns")) for row in samples)
        record = dict(case=case, size=size, passed=len(successful), runs=len(runs), samples=len(samples))
        for key, fn in (("median_ms", statistics.median), ("p95_ms", lambda xs: nearest(xs, .95)),
                        ("p99_ms", lambda xs: nearest(xs, .99))):
            record[key] = round(fn(totals) / 1e6, 6) if totals else ""
        for key in ("begin_ns", "build_ns", "end_ns", "collect_ns"):
            record[key.replace("_ns", "_median_ms")] = round(statistics.median(row[key] for row in samples) / 1e6, 6) if totals else ""
        for key in ("built", "targets", "clips", "instances", "batches"):
            record[key + "_max"] = max((row[key] for row in samples), default="")
        record["skipped_attempts"] = sum(row["skipped"] for row in samples) if samples else ""
        record["rss_max_kib"] = max((run["rss_kib"] for run in runs if run["rss_kib"] is not None), default="")
        record["outcome"] = "; ".join(sorted({run["detail"] for run in runs if run["status"] != "pass"}))
        records.append(record)
    with path.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(records[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--preset", choices=("quick", "full"), default="quick")
    parser.add_argument("--case", nargs="+", choices=tuple(FULL))
    parser.add_argument("--no-gpu", action="store_true")
    parser.add_argument("--video", choices=("offscreen", "wayland", "x11"), default=(
        "wayland" if os.environ.get("WAYLAND_DISPLAY") else "x11" if os.environ.get("DISPLAY") else "offscreen"
    ))
    parser.add_argument("--mode", choices=("none", "speed"), default="speed")
    parser.add_argument("--samples", type=int)
    parser.add_argument("--repeat", type=int)
    parser.add_argument("--warm", type=int)
    parser.add_argument("--timeout", type=float, default=45)
    parser.add_argument("--seed", type=int, default=141)
    parser.add_argument("--strict", action="store_true", help="exit nonzero if any workload fails")
    opts = parser.parse_args()
    full = opts.preset == "full"
    samples = opts.samples if opts.samples is not None else (500 if full else 60)
    repeat = opts.repeat if opts.repeat is not None else (3 if full else 1)
    warm = opts.warm if opts.warm is not None else (40 if full else 8)
    if min(samples, repeat, opts.timeout) <= 0 or warm < 2:
        parser.error("need positive samples, repeat, timeout and at least two warm samples")
    out = opts.out.resolve()
    cases = {
        (case, size): min(samples, 40) if case == "images" else samples
        for case in (opts.case or (FULL if full else QUICK))
        if not (opts.no_gpu and case in GPU)
        if not (opts.case is None and opts.video == "offscreen" and case == "mixed")
        for size in (FULL if full else QUICK).get(case, FULL[case])
    }
    if not cases:
        parser.error("no cases selected")
    out.mkdir(parents=True, exist_ok=False)
    logs = out / "logs"
    logs.mkdir()
    binary = out / "stress"
    source = prepare(out)
    compiler = ["odin", "build", str(source), f"-o:{opts.mode}", f"-out:{binary}"]
    status, _, expired = run_bounded(compiler, logs / "build.stdout", logs / "build.stderr", max(opts.timeout, 60))
    if status or expired:
        raise SystemExit(f"build failed (exit {status}, timeout={expired}); see {logs / 'build.stderr'}")

    metadata = dict(commit=capture(["git", "rev-parse", "HEAD"]), sati_source_sha256=hashlib.sha256(
        b"".join(path.read_bytes() for path in sorted((ROOT / "sati").glob("*.odin")))
    ).hexdigest(), system=platform.platform(), cpu=next(
        (line.split(":", 1)[1].strip() for line in Path("/proc/cpuinfo").read_text().splitlines() if line.startswith("model name")), "unknown"
    ), cpu_threads=os.cpu_count(), odin=capture(["odin", "version"]),
        video_requested=opts.video, mode=opts.mode, warm=warm, repeat=repeat, samples=samples, seed=opts.seed,
        timeout_seconds=opts.timeout, cases=[dict(case=case, size=size, samples=count) for (case, size), count in sorted(cases.items())])
    rng = random.Random(opts.seed)
    env = os.environ.copy()
    env["SDL_VIDEO_DRIVER"] = opts.video
    # Pin video selection but keep inherited GPU variables visible in metadata.
    metadata["driver_env"] = {key: env[key] for key in ("SDL_VIDEO_DRIVER", "VK_DRIVER_FILES", "VK_LOADER_DRIVERS_SELECT") if key in env}
    rows, outcomes = [], []
    for iteration in range(repeat):
        order = list(cases)
        rng.shuffle(order)
        for case, size in order:
            base = logs / f"{case}-{size}-{iteration}"
            stdout, stderr = (base.with_suffix(ext) for ext in (".stdout", ".stderr"))
            args = [str(binary), case, str(size), str(warm), str(cases[case, size]), str(out / "fixtures")]
            status, _, expired = run_bounded(args, stdout, stderr, opts.timeout, env)
            text = stdout.read_text(errors="replace")
            errors = stderr.read_text(errors="replace")
            tag = dict(case=case, size=size, repeat=iteration)
            samples_found = []
            for line in text.splitlines():
                if line.startswith("sample "):
                    vals = [int(item) for item in line.split()[1:]]
                    if len(vals) == len(FIELDS):
                        samples_found.append(dict(**tag, **dict(zip(FIELDS, vals))))
            complete = (re.search(r"^complete$", text, re.M) is not None and
                        [row["sample"] for row in samples_found] == list(range(cases[case, size])))
            detail = ""
            if expired:
                result, detail = "timeout", "process group exceeded timeout"
            elif not status and complete:
                result = "pass"
            else:
                result = "failed"
                limit = re.search(r"^limit (.+)$", text, re.M)
                assertion = re.search(r"((?:bounds check failed|runtime assertion|runtime panic|error): .+)", errors + "\n" + text, re.I)
                detail = limit[1] if limit else assertion[1] if assertion else f"incomplete sample stream (exit {status})"
                if limit:
                    result = "limit"
            device = re.search(r"^SDL_GPU: (.+)$", text + "\n" + errors, re.M)
            video = re.search(r"^video (.+)$", text, re.M)
            peak = re.search(r"^memory (\d+)\s+kB$", text, re.M)
            outcomes.append(dict(**tag, status=result, detail=detail, exit=status, samples=len(samples_found),
                                 rss_kib=int(peak[1]) if peak else None,
                                 device=device[1] if device else None, video=video[1] if video else None))
            rows.extend(samples_found)
            print(f"{case:13} {size:7,}  {iteration + 1}/{repeat}  {result}" + (f": {detail}" if detail else ""), flush=True)
    (out / "env.json").write_text(json.dumps(metadata, indent=2) + "\n")
    (out / "outcomes.json").write_text(json.dumps(outcomes, indent=2) + "\n")
    with (out / "raw.jsonl.gz").open("wb") as stream:
        with gzip.GzipFile(fileobj=stream, mode="wb", mtime=0, filename="") as compressed:
            with io.TextIOWrapper(compressed) as wire:
                for row in rows:
                    wire.write(json.dumps(row, separators=(",", ":")) + "\n")
    summary(rows, outcomes, out / "summary.csv")
    if opts.strict and any(run["status"] != "pass" for run in outcomes):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
