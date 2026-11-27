# Sati startup benchmarks (Linux)

See [measured timings](results/timings.md) for the compile and launch ladder and a breakdown of the actual demo. [summary.csv](results/summary.csv) includes sample counts, first observation, median and p95 in milliseconds, including shutdown. [Raw samples](results/raw.jsonl.gz) store nanoseconds.

## Finding on this machine

On Wayland, with an AMD Ryzen 5 8645HS / Radeon 760M, SDL 3.4.20 and both NVIDIA and Radeon Vulkan manifests installed, the default `-o:none` demo took **162.06 ms** from process launch to first frame submission. Device setup accounted for **133.19 ms**; Clay initialization took **0.08 ms** and its first demo layout took **1.72 ms**. A window without GPU setup was shown in **6.61 ms**.

Running **the same demo binary** with `VK_DRIVER_FILES=/usr/share/vulkan/icd.d/radeon_icd.json` brought first submission down to **55.23 ms** (p95 **59.41 ms**, versus **169.19 ms** by default). Both runs logged `AMD Radeon 760M Graphics (RADV PHOENIX)` and the same swapchain format. Restricting driver discovery saved about **107 ms** without changing the UI or choosing a different rendering GPU. The rendered device never changed: this machine also has an NVIDIA RTX 4050, and default discovery initializes both ICDs and enumerates both physical devices before SDL's low-power preference selects the Radeon. Isolating each ICD on one probe measured **35 ms** (Radeon only), **148 ms** (both, default) and **175 ms** (NVIDIA only, which really renders on the RTX 4050). This A/B identifies driver discovery, not what either driver does internally. The manifest path is machine-specific; treat it as an opt-in override, not a portable default.

The same gain is available from inside the process: setting `VK_DRIVER_FILES` at the top of `main()` before `init()` measured **29.99 ms** for device setup and **52.06 ms** to first submission (12 launches, median). Sati exposes this as the opt-in `Options.vulkan_driver` manifest path. `Options.show_before_first_frame` shows the created window at roughly **4 ms** instead of holding it hidden until the first frame; first pixels still wait for the renderer. A probe using both options initialized in **35.04 ms** and submitted its first frame in **37.69 ms**; that probe did less than the demo, so compare it with the ladder rather than the demo row.

A manifest path is machine-specific, so `Options.vulkan_driver_filter` sets `VK_LOADER_DRIVERS_SELECT` instead. Its comma-separated globs match **installed driver manifest filenames** (`radeon_icd.x86_64.json`, `nv-vk64.json`, ...), load only the matching driver, and leave the install location to the loader. The same probe measured **34.93 / 37.92 ms** with `*radeon*` and **176.39 / 179.63 ms** with `*nvidia*` (init / submit), rendering on the Radeon and RTX 4050 respectively. If a filter matches nothing, Sati warns and retries once with loader defaults, so a machine-specific filter degrades to slower startup rather than a failed window.

The mechanism exists in the Vulkan loader on Windows, Linux and macOS (loader 1.3.234+), but the patterns are not portable: Linux uses names like `*radeon*`/`*nvidia*`, while Windows NVIDIA installs a manifest like `nv-vk64.json`. Pick the pattern for the platform and vendor you target; `Options.vulkan_driver` remains available for an exact manifest path.

There is no single portable "integrated or discrete" switch. SDL 3.4 offers `PREFERLOWPOWER` (already on, which is why the Radeon is chosen) and a *backend* name property (`"vulkan"`, `"d3d12"`), not physical-device selection. And SDL's choice happens after the loader has initialized every ICD, so the device preference alone cannot skip the cost. A vendor glob makes the choice by *removing* the other GPU, which both selects it and avoids its driver initialization.

For development, `-o:none` built the demo in **213 ms** versus **2,477 ms** for `-o:speed`, with only **1.53 ms** separating their default-driver median launch times. Recompiling shaders would add another **459 ms**, but `build.sh` already keeps that opt-in.

## Reproduce

From the project root, with Odin, SDL3, a C compiler, `glslc`, `readelf`, Python 3 and a running graphical session:

```sh
SDL_VIDEO_DRIVER=wayland python3 -B bench/startup/run.py --out /tmp/opencode/startup-new
python3 -B bench/startup/report.py /tmp/opencode/startup-new/raw.jsonl /tmp/opencode/startup-new
```

To reproduce the optional GPU-driver comparison on a machine with the same AMD ICD, append `--compare-icd /usr/share/vulkan/icd.d/radeon_icd.json` to `run.py`. Use a new output directory each time. To do a quick subset, e.g. add `--cases empty hello clay --modes none --builds 2 --runs 5`. For an offscreen run, set `SDL_VIDEO_DRIVER=offscreen` and label the results separately.

## What the numbers mean

- Each stage is a **separate compiled program**. Browse their generated Odin sources under `OUT/work/clean/case-*`. The `clean/demo` package is a copy of the actual demo. Build timing is a fresh `odin build`, including linking, with any prior output removed; no runtime probes, no shader recompilation. Outputs in this measurement were on tmpfs. The separate shader timing runs the same four `glslc` invocations as `build.sh --shaders`.
- Runtime builds use the same programs with a first-in-`main` timestamp and milestone probes. Python's clock starts immediately before `subprocess.run`; the child uses Linux `CLOCK_MONOTONIC`. Launch-to-main includes process creation, executable/shared-library loading, and Odin startup. It is **not** a pure dynamic-linker measurement. Probes buffer timestamps until exit. Plain, completely uninstrumented empty and hello process lifetimes (`plain-exit`) provide a baseline.
- `sdl-linked` forces `libSDL3` to remain a direct ELF dependency without calling it. `readelf` checks both build flavors. For Clay without SDL it verifies that no SDL library is a direct dependency. `sdl-init` initializes *video*. `window` creates a hidden 900×600 window like Sati; `show` also shows it. `gpu` uses Sati's SPIR-V/low-power device properties and claims the window. `gpu-clear` submits a clear to a real swapchain texture, without Sati's shaders. Real pipeline creation is timed inside Sati.
- `clay` sets up just the Clay arena/context. `clay-layout` adds one empty begin/end layout; it does not measure a complex UI. `window-clay` adds the same Clay initialization to an SDL window. The Sati cases progress from a headless frame through a blank GPU frame, a font/text frame and the current demo. The demo requests its normal images asynchronously; **first frame does not mean every image has finished loading**.
- For Sati's runtime instrumentation the script inserts probes into a **private copy**. It measures the successful submit path, waits for GPU idle *after* that timestamp, and stops the demo after one frame. A run with no submitted frame fails validation. The GPU-idle timestamp is an upper bound on completion when the wait returns. Neither it nor `ShowWindow` measures compositor scanout or the instant a user sees photons.
- Serial execution, seeded shuffled order within each round, both compiler modes, first observation saved separately. No OS/GPU cache eviction; **round zero is not a cold boot**. Millisecond-scale differences between programs can be noise. Use paired timestamps *within* a process to attribute individual stages. The p95 uses nearest rank; with seven warm builds this is the largest observation, not a precise tail estimate. Output is captured rather than printed to a terminal during samples.
