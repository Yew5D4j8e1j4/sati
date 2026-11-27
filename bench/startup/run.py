#!/usr/bin/env python3
"""Linux startup ladder. All generated sources, builds and samples go under --out."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import random
import shutil
import subprocess as sp
import tempfile
import time

from cases import CASES, program

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def change(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise ValueError(f"benchmark probe anchor changed in {path}: {old!r}")
    path.write_text(text.replace(old, new))


def instrument(base):
    # Instrument a private copy of the real app, not a reimplementation of its phases.
    for rel, pkg in (("sati/app.odin", "sati"), ("sati/renderer_gpu.odin", "sati"),
                     ("sati/renderer_frame.odin", "sati"), ("demo/main.odin", "main")):
        change(base/rel, f"package {pkg}\n", f'package {pkg}\nimport "../meter"\n')
    app = base/"sati/app.odin"
    for anchor, label in (
        ("state := cast(^State)raw_data(memory)", "state"),
        ("sdl_context_count += 1", "sdl"),
        ("scratch_bytes := options.scratch_bytes", "platform"),
        ("if error := init_layout(state, options);", "scratch"),
        ("if !options.headless {\n\t\tif !gpu_init", "clay"),
        ("state.show_on_first_frame = false", "show"),
        ("commands := CLAY.EndLayout(state.delta_seconds)", "end_layout_start"),
        ("state.in_frame = false\n\tui_hits_resolve", "end_layout_end"),
    ):
        if label:
            change(app, anchor, f'meter.mark("{label}")\n\t{anchor}')
    gpu = base/"sati/renderer_gpu.odin"
    a = 'if !SDL.ClaimWindowForGPUDevice(renderer.gpu.device, window)'
    change(gpu, a, f'meter.mark("device")\n\t{a}')
    a = 'renderer.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat'
    change(gpu, a+'(renderer.gpu.device, window)', 'meter.mark("claim")\n\t'+a+'(renderer.gpu.device, window)')
    a = """if !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) ||
\t   !gpu_create_buffers(renderer) || !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {"""
    change(gpu, a+"\n\t\tgpu_shutdown", '''if !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) {panic("pipelines")}
    meter.mark("pipelines")
    if !gpu_create_buffers(renderer) || !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {
        gpu_shutdown''')
    frame = base/"sati/renderer_frame.odin"
    a = '\n}\n\ngpu_render_target ::'
    change(frame, a, '''
    assert(!renderer.gpu.device_lost)
    meter.mark("submit")
    assert(SDL.WaitForGPUIdle(renderer.gpu.device))
    meter.mark("idle")''' + a)
    demo = base/"demo/main.odin"
    for a, b in (
        ("main :: proc() {", 'main :: proc() {\n\tmeter.mark("main"); defer meter.dump()'),
        ("defer sati.deinit()", 'defer sati.deinit(); meter.mark("init")'),
        ("running := true", 'meter.mark("font"); running := true'),
        ("\t\trender_frame()", '\t\tmeter.mark("frame_begin"); render_frame()'),
        ("free_all(context.temp_allocator)", 'meter.mark("done"); break'),
    ):
        change(demo, a, b)


def command(*args):
    return sp.check_output(args, cwd=ROOT, text=True).strip()


def prepare(work, cases):
    for flavor in ("clean", "probe"):
        base = work/flavor
        base.mkdir()
        shutil.copytree(ROOT/"sati", base/"sati")
        shutil.copytree(ROOT/"src", base/"demo")
        for name in ("clay", "shaders"):
            (base/name).symlink_to(ROOT/name, target_is_directory=True)
        for case in cases:
            if case != "demo":
                (base/("case-"+case)).mkdir()
                (base/("case-"+case)/"main.odin").write_text(program(case, flavor == "probe"))
    meter = work/"probe/meter"
    meter.mkdir()
    sp.run(["cc", "-O2", "-c", HERE/"meter.c", "-o", meter/"meter.o"], check=True)
    (meter/"meter.odin").write_text('''package meter
foreign import clock "meter.o"
foreign clock {
    @(link_name="bench_mark") mark :: proc "c" (name: cstring) ---
    @(link_name="bench_dump") dump :: proc "c" () ---
}
''')
    instrument(work/"probe")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path)
    p.add_argument("--builds", type=int, default=7, help="warm samples per cell")
    p.add_argument("--runs", type=int, default=30, help="warm samples per cell")
    p.add_argument("--modes", nargs="+", choices=("none", "speed"), default=["none", "speed"])
    p.add_argument("--cases", nargs="+", choices=CASES, default=CASES)
    p.add_argument("--compare-icd", type=Path, help="also run the same GPU/demo binaries with VK_DRIVER_FILES set")
    args = p.parse_args()
    if min(args.builds, args.runs) < 1:
        p.error("need at least one warm sample")
    out = args.out or Path(tempfile.mkdtemp(prefix="sati-startup-"))
    out.mkdir(parents=True, exist_ok=True)
    work = out.resolve()/"work"
    work.mkdir()  # refuse to overwrite a previous snapshot
    prepare(work, args.cases)
    env = dict(os.environ)
    rng = random.Random(7183)
    cells = [(case, opt) for case in args.cases for opt in args.modes]
    meta = dict(odin=command("odin", "version"), system=platform.platform(), cpu=command("lscpu"),
                rev=command("git", "rev-parse", "HEAD"), local=command("git", "status", "--short"),
                demo_sha256={f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in (ROOT/"src").glob("*.odin")},
                env={k:v for k,v in env.items() if k.startswith(("SDL_", "MESA_", "VK_", "WAYLAND_", "DISPLAY", "XDG_SESSION_TYPE"))},
                builds=args.builds, runs=args.runs, seed=7183, linkage={},
                icd=str(args.compare_icd) if args.compare_icd else None)
    def binary(case, opt, flavor):
        return work/f"{case}-{opt}-{flavor}"
    def build(case, opt, flavor):
        exe = binary(case, opt, flavor)
        exe.unlink(missing_ok=True)
        package = "demo" if case == "demo" else "case-"+case
        cmd = ["odin", "build", str(work/flavor/package), f"-o:{opt}", f"-out:{exe}"]
        if case == "sdl-linked":
            cmd.append("-extra-linker-flags:-Wl,--no-as-needed -lSDL3 -Wl,--as-needed")
        t = time.monotonic_ns()
        sp.run(cmd, check=True, cwd=ROOT, env=env, stdout=sp.DEVNULL)
        return time.monotonic_ns()-t
    with (out/"raw.jsonl").open("w", buffering=1) as raw:
        def save(**row):
            raw.write(json.dumps(row)+"\n")
        for i in range(args.builds+1):
            rng.shuffle(cells)
            for case, opt in cells:
                ns = build(case, opt, "clean")
                save(kind="build", i=i, case=case, opt=opt, ns=ns)
            t = time.monotonic_ns()
            for shader in ("quad.vert","quad.frag","present.vert","present.frag"):
                sp.run(["glslc", "--target-env=vulkan1.0", ROOT/"shaders"/shader,
                        "-o", work/(shader+".spv")], check=True)
            save(kind="shader-build", i=i, case="4 shaders", opt="glslc", ns=time.monotonic_ns()-t)
            print(f"build round {i} complete", flush=True)
        for case, opt in cells:
            build(case, opt, "probe")
            for flavor in ("probe", "clean"):
                libs = command("readelf", "-d", str(binary(case,opt,flavor)))
                needed = [s.split("[")[-1].split("]")[0] for s in libs.splitlines() if "(NEEDED)" in s]
                if case == "sdl-linked":
                    assert any("libSDL3.so" in s for s in needed), needed
                if case in ("empty","hello","clay","clay-layout"):
                    assert not any("libSDL" in s for s in needed), needed
                meta["linkage"][f"{case}/{opt}/{flavor}"] = needed
        (out/"env.json").write_text(json.dumps(meta, indent=2)+"\n")
        launches = [(case,opt,"default") for case,opt in cells]
        if args.compare_icd:
            assert args.compare_icd.is_file()
            launches.extend((case,opt,"icd") for case,opt in cells if case in ("demo","gpu"))
        for i in range(args.runs+1):
            rng.shuffle(launches)
            for case, opt, variant in launches:
                exe = binary(case,opt,"probe")
                run_env = env if variant=="default" else dict(env, VK_DRIVER_FILES=str(args.compare_icd))
                t = time.monotonic_ns()
                proc = sp.run([exe], cwd=ROOT, env=run_env, capture_output=True, timeout=20)
                end = time.monotonic_ns()
                stderr = proc.stderr.decode()
                if proc.returncode:
                    raise RuntimeError(f"{case}: {stderr}")
                marks = {name: int(ns)-t for _,name,ns in
                         (s.split() for s in stderr.splitlines() if s.startswith("BENCH "))}
                assert {"main","done"} <= marks.keys(), (case,stderr)
                if case in ("blank-sati","text-sati","demo","gpu-clear"):
                    assert "idle" in marks and "submit" in marks, (case, stderr)
                if case == "hello":
                    assert proc.stdout == b"hello world\n"
                if i == 0:
                    (out/f"{case}-{opt}-{variant}.log").write_text(stderr)
                save(kind="run", i=i, case=case, opt=opt, variant=variant, ns=end-t, marks=marks)
                if case in ("empty", "hello"):
                    t = time.monotonic_ns()
                    sp.run([binary(case,opt,"clean")], cwd=ROOT, env=env, capture_output=True, check=True)
                    save(kind="plain-exit", i=i, case=case, opt=opt, ns=time.monotonic_ns()-t)
            if i % 5 == 0:
                print(f"launch round {i} complete", flush=True)
    print(out.resolve())


if __name__ == "__main__":
    main()
