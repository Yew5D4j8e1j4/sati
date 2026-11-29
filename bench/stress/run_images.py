#!/usr/bin/env python3
"""Compare Sati image phases and a fixed-cell atlas on an actual SDL GPU window."""

import argparse
import csv
import gzip
import io
import json
import os
from pathlib import Path
import platform
import random
import shutil
import struct
import subprocess
import zlib

from run import HERE, ROOT, capture, nearest, png_chunk, prepare, run_bounded

CASES = ("icons", "photos", "redraw-standalone", "redraw-atlas", "churn-standalone", "churn-atlas", "limits")
FRAME = "frame phase begin_ns build_ns end_ns change_ns collect_ns submit_gap_ns ready instances batches textures submitted frame_ns".split()
LOAD = "handle queued started decoded taken uploaded drawn bytes placement_ns".split()
RESOURCES = "peak_texture_payload_bytes atlas_reuses canceled_queued canceled_mailbox stale_results".split()
OUTCOMES = "attempts refused failed canceled".split()
LOAD_PHASES = {
    "queue_ns": ("queued", "started"), "decode_ns": ("started", "decoded"),
    "mailbox_ns": ("decoded", "taken"), "upload_cpu_ns": ("taken", "uploaded"),
    "upload_to_draw_ns": ("uploaded", "drawn"), "queued_to_draw_ns": ("queued", "drawn"),
}


def make_fixtures(directory):
    def png(path, w, h, channels, rows):
        header = struct.pack(">IIBBBBB", w, h, 8, 2 if channels == 3 else 6, 0, 0, 0)
        path.write_bytes(b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", header)
                         + png_chunk(b"IDAT", zlib.compress(rows, 3)) + png_chunk(b"IEND", b""))

    for index in range(192):
        # Nonuniform, distinct opaque icons make UV and slot mix-ups visible in readback.
        rows = b"".join(b"\0" + bytes(value for x in range(32)
                        for value in (index, (x * 8 + index) % 256, (y * 8) ^ index, 255))
                        for y in range(32))
        png(directory / f"icon-{index:03d}.png", 32, 32, 4, rows)
    rng = random.Random(862)
    for index in range(4):
        w, h = 1920, 1080
        rows = b"".join(b"\0" + rng.randbytes(w * 3) for _ in range(h))
        png(directory / f"photo-{index:03d}.png", w, h, 3, rows)


def prepare_image_bench(out):
    driver = prepare(out)
    shutil.copyfile(HERE / "image_driver.odin.in", driver / "main.odin")
    source = driver.parent / "sati" / "image.odin"
    shutil.copyfile(HERE / "image_probe.odin.in", source.parent / "stress_image_probe.odin")
    text = source.read_text()

    def hook(old, new):
        nonlocal text
        if text.count(old) != 1:
            raise ValueError(f"image probe anchor changed: {old!r}")
        text = text.replace(old, new)

    hook("surface: ^SDL.Surface,\n}", "surface: ^SDL.Surface,\n\tstress_started, stress_decoded: u64,\n}")
    hook("\t\tsurface := image_decode(cstring(&job.path[0]))",
         "\t\tstarted := SDL.GetTicksNS()\n\t\tsurface := image_decode(cstring(&job.path[0]))\n\t\tdecoded := SDL.GetTicksNS()")
    hook("loader.result = {job.handle, surface}", "loader.result = {job.handle, surface, started, decoded}")
    hook("\tloader.jobs[tail] = {handle, entry.path}", "\tstress_queued(handle)\n\tloader.jobs[tail] = {handle, entry.path}")
    hook("\t\tloader.count -= 1\n\t\tbreak", "\t\tloader.count -= 1\n\t\tstress_cancel_queued += 1\n\t\tbreak")
    hook("\tif loader.result.handle == handle {", "\tif loader.result.handle == handle {\n\t\tstress_cancel_ready += 1")
    hook("\tresult := image_take_result(&images.loader)", "\tresult := image_take_result(&images.loader)\n\tstress_taken(result)")
    hook("\t\t\tentry.status = .Failed\n\t\t}\n\t}", "\t\t\tentry.status = .Failed\n\t\t}\n\t} else if result.handle != INVALID_IMAGE_HANDLE {\n\t\tstress_cancel_stale += 1\n\t}")
    hook("texture: ^SDL.GPUTexture, level_count: u32) -> bool {",
         "texture: ^SDL.GPUTexture, level_count: u32, x: u32 = 0, y: u32 = 0) -> bool {")
    hook("gpu_submit_image_copy(renderer, transfer_buffer, texture, width, height, level_count)",
         "gpu_submit_image_copy(renderer, transfer_buffer, texture, width, height, level_count, x, y)")
    hook("\tlevel_count: u32,\n) -> bool {", "\tlevel_count: u32,\n\tx, y: u32,\n) -> bool {")
    hook("\t\t\tmip_level = 0,", "\t\t\tmip_level = 0,\n\t\t\tx = x, y = y,")
    hook("    _ = gpu_append_instance(renderer, {\n        bounds", """    i := image_handle_index(data.handle)
    stress_drawn[i] = data.handle
    uv := data.uv
    if stress_atlas_mode {
        x, y := f32(i % STRESS_ATLAS_COLS), f32(i / STRESS_ATLAS_COLS)
        uv = {(uv.x + x) / STRESS_ATLAS_COLS, (uv.y + y) / STRESS_ATLAS_ROWS,
              (uv.z + x) / STRESS_ATLAS_COLS, (uv.w + y) / STRESS_ATLAS_ROWS}
    }
    _ = gpu_append_instance(renderer, {
        bounds""")
    hook("uv_rect = data.uv, clip = clip,", "uv_rect = uv, clip = clip,")
    hook("\tif entry.texture != nil && renderer.gpu.device != nil {", """\ti := image_handle_index(handle)
\tstress_texture_bytes -= stress_slot_bytes[i]
\tstress_slot_bytes[i] = 0
\tif !stress_atlas_mode && entry.texture != nil && renderer.gpu.device != nil {""")
    hook("\twidth, height := u32(image.width), u32(image.height)",
         "\tif stress_atlas_mode {return stress_atlas_store(renderer, handle, image, mipmaps)}\n\twidth, height := u32(image.width), u32(image.height)")
    hook("\tentry^ = {handle = handle, texture = texture}",
         "\tentry^ = {handle = handle, texture = texture}\n\tstress_uploaded(handle, width, height, level_count)")
    source.write_text(text)
    make_fixtures(out / "fixtures")
    return driver


def records(text, case, repeat):
    result = {"frame": [], "load": []}
    meta = {"case": case, "repeat": repeat}
    for line in text.splitlines():
        kind, _, rest = line.partition(" ")
        if kind in ("frame", "load", "resources", "outcomes"):
            fields = {"frame": FRAME, "load": LOAD, "resources": RESOURCES, "outcomes": OUTCOMES}[kind]
            row = {k: v if k == "phase" else int(v) for k, v in zip(fields, rest.split(), strict=True)}
            if kind in result:
                result[kind].append({"case": case, "repeat": repeat, **row})
            else:
                meta.update(row)
        elif kind in ("memory", "video", "checksum"):
            meta[kind] = rest if kind == "video" else int(rest.split()[0])
    assert text.endswith("complete\n") and result["frame"] and result["load"] and "attempts" in meta
    for load in result["load"]:
        times = [load[k] for k in LOAD[1:7] if load[k]]
        if times != sorted(times) or (load["drawn"] and not load["uploaded"]):
            raise ValueError(f"invalid load timeline: {load}")
    return result["frame"], result["load"], meta


def csv_out(path, rows, compressed=False):
    with path.open("wb") as raw:
        target = gzip.GzipFile(fileobj=raw, mode="wb", mtime=0) if compressed else raw
        with io.TextIOWrapper(target, encoding="utf-8", newline="") as text:
            writer = csv.DictWriter(text, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)


def summaries(frames, loads):
    def row(case, phase, metric, values):
        values = sorted(values)
        if values:
            yield dict(case=case, phase=phase, metric=metric, samples=len(values),
                       p50=nearest(values, .50), p95=nearest(values, .95),
                       p99=nearest(values, .99), maximum=values[-1])

    for case in sorted({x["case"] for x in frames}):
        fs = [x for x in frames if x["case"] == case]
        for phase in sorted({x["phase"] for x in fs} - {"warm"}):
            group = [x for x in fs if x["phase"] == phase]
            for metric in ("frame_ns", "begin_ns", "end_ns", "collect_ns", "change_ns",
                           "submit_gap_ns", "instances", "textures", "batches", "ready", "submitted"):
                selected = group if metric not in ("submit_gap_ns", "instances", "textures", "batches") else [
                    x for x in group if x["submitted"] and (metric != "submit_gap_ns" or x[metric])]
                yield from row(case, phase, metric, (x[metric] for x in selected))
        ls = [x for x in loads if x["case"] == case]
        for name, (start, end) in LOAD_PHASES.items():
            yield from row(case, "images", name, (x[end] - x[start] for x in ls if x[start] and x[end]))
        for name in ("placement_ns", "bytes"):
            yield from row(case, "images", name, (x[name] for x in ls if x[name]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=lambda p: Path(p).resolve())
    parser.add_argument("--repeat", type=int, default=3)
    parser.add_argument("--frames", type=int, default=360)
    parser.add_argument("--case", action="append", choices=CASES)
    parser.add_argument("--timeout", type=int, default=90)
    opt = parser.parse_args()
    if min(opt.repeat, opt.frames, opt.timeout) < 1:
        parser.error("repeat, frames and timeout must be positive")
    opt.out.mkdir()
    driver = prepare_image_bench(opt.out)
    binary = opt.out / "image-stress"
    subprocess.run(["odin", "build", str(driver), "-o:speed", f"-out:{binary}"], cwd=ROOT, check=True)
    cases = opt.case or CASES
    env = {**os.environ, "SDL_VIDEO_DRIVER": "wayland"}
    (opt.out / "metadata.json").write_text(json.dumps({
        "odin": capture(["odin", "version"]), "revision": capture(["git", "rev-parse", "HEAD"]),
        "repeat": opt.repeat, "frames": opt.frames, "cases": list(cases),
        "video_driver": env["SDL_VIDEO_DRIVER"], "kernel": platform.release(),
    }, indent=2) + "\n")
    frames, loads, runs = [], [], []
    for repeat in range(opt.repeat):
        # Reverse every other round to reduce systematic warm-up/order effects.
        for case in (cases if repeat % 2 == 0 else reversed(cases)):
            print(f"{case} repeat {repeat + 1}/{opt.repeat}", flush=True)
            base = opt.out / f"{case}-{repeat}"
            stdout, stderr = base.with_suffix(".stdout"), base.with_suffix(".stderr")
            code, _, timeout = run_bounded(
                [str(binary), case, str(opt.frames), str(opt.out / "fixtures")], stdout, stderr, opt.timeout, env)
            if code or timeout:
                raise RuntimeError(f"{case} exited {code}, timeout={timeout}; see {stdout} and {stderr}")
            fs, ls, meta = records(stdout.read_text(), case, repeat)
            meta["gpu"] = next((line for line in stderr.read_text().splitlines() if line.startswith("SDL_GPU: vulkan |")), "")
            frames.extend(fs)
            loads.extend(ls)
            runs.append(meta)
    for prefix in ("redraw", "churn"):
        checksums = {x["checksum"] for x in runs if x["case"].startswith(prefix)}
        if len(checksums) > 1:
            raise ValueError(f"{prefix} rendered different pixels across runs or backends: {checksums}")
    csv_out(opt.out / "frames.csv.gz", frames, compressed=True)
    csv_out(opt.out / "loads.csv.gz", loads, compressed=True)
    csv_out(opt.out / "summary.csv", list(summaries(frames, loads)))
    fields = dict.fromkeys(key for row in runs for key in row)
    csv_out(opt.out / "runs.csv", [{key: row.get(key, "") for key in fields} for row in runs])


if __name__ == "__main__":
    main()
