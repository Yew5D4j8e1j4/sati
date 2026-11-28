# Sati under load

Steady-state stress testing, separate from the [startup timings](../../startup/results/timings.md).

**Baseline:** Ryzen 5 8645HS / Radeon 760M (RADV), Linux, SDL 3.4.20, Niri on Wayland at 144 Hz, Odin `-o:speed`. Sati source: `ec963ca`. **32 workload/size pairs, 96 processes, 40,620 accepted samples.** Eighty-four runs passed; twelve hit the same four limit cases below. None timed out.

[Summary CSV](summary.csv) · [Run outcomes](outcomes.json) · [Environment](env.json) · [Raw samples, gzipped JSONL](raw.jsonl.gz)

## At a glance

| Area | What held up | What broke or slowed first |
| --- | --- | --- |
| Hit targets | **8,000 live controls** still delivered both Tab and clicks to the last control | 8k cost **17.02 ms** median before rendering; 10k was rejected by Clay |
| Virtualized lists | **100k rows** cost **0.020 ms** median and built at most **22 rows** | No limit reached in this workload |
| Trees | **100k cached nodes** cost **0.014 ms** median and built at most **21 rows** | Uncached at 100k aborted with the default scratch budget |
| Tables | **100k cached sorted rows** cost **0.056 ms** median | Re-sorting that table cost **22.63 ms** median on the UI thread |
| Renderer | **180 mixed tiles** (1,981 instances) submitted successfully | 192 and 256 tiles exceeded the **2,048-instance** limit |
| Images and input | All image churn and synthetic input checks passed | Tested eight live images at once; this was not a memory soak or physical-device test |

## Input targets: the scans show up before the cap

**Median headless frame time** (each block ≈ 1 ms):

```text
  128   0.034 ms  ·
  512   0.166 ms  ·
2,000   1.359 ms  █
4,096   4.871 ms  █████
8,000  17.023 ms  █████████████████
```

| Registered targets | Median | p95 | p99 | Median composition |
| ---: | ---: | ---: | ---: | ---: |
| 128 | 0.034 ms | 0.049 ms | 0.087 ms | 0.016 ms |
| 512 | 0.166 ms | 0.175 ms | 0.240 ms | 0.107 ms |
| 2,000 | 1.359 ms | 1.400 ms | 1.553 ms | 1.129 ms |
| 4,096 | 4.871 ms | 5.087 ms | 5.873 ms | 4.346 ms |
| 8,000 | 17.023 ms | 17.803 ms | 18.695 ms | 15.661 ms |

Composition includes repeated, linear ID searches during registration. Nearly doubling target count from 4,096 to 8,000 took **3.5×** as long overall. The 8k case was already over a 60 Hz frame budget (16.67 ms) without rendering. The 10k case raised Sati's capacity successfully, then failed layout with Clay's `UnbalancedOpenClose` error. That is consistent with exhausting Clay's separate element budget; this run brackets the failure between 8k and 10k targets, not an exact target ceiling.

Isolated fixed-size batches of **128 lookups** took **0.0045 ms**, **0.260 ms**, and **2.967 ms** at 128, 10k, and 100k entries respectively. The synthetic wheel/touch/keyboard/gamepad replay passed at **0.008 ms** median; this only establishes that the routed actions worked on the test layout.

## Large datasets: virtualizing rows works; rebuilding models still costs

| Case | 10k median | 100k median | 100k p95 | Max rows built at 100k |
| --- | ---: | ---: | ---: | ---: |
| List, seeking viewport | 0.020 ms | 0.020 ms | 0.020 ms | 22 |
| Sorted table, warm cache | 0.044 ms | 0.056 ms | 0.062 ms | 20 |
| Table, re-sort each frame | 1.799 ms | 22.632 ms | 23.439 ms | 20 |
| Tree, uncached | 0.044 ms | 0.322 ms | 0.359 ms | 21 |
| Tree, warm cache | 0.014 ms | 0.014 ms | 0.020 ms | 21 |
| Tree, invalidate and rebuild each frame | 0.041 ms | 0.291 ms | 0.334 ms | 21 |
| Tree, alternate expand/collapse | 0.038 ms | 0.279 ms | 0.325 ms | 21 |

The **100k warm tree was about 23× faster** than the uncached tree. At default scratch size, all three uncached 100k attempts aborted on the first bounds check in the tree model builder: the workspace slice was empty. The same workload passed with **8 MiB** of scratch. That makes scratch exhaustion a correctness issue, not a frame-time spike.

The warm sorted table still scans the sorted order for the current row, but re-sorting is by far the larger cost in this run. These numbers are for simple callbacks; actual row content can cost more.

## Renderer and image churn

| Mixed tiles | Draw instances | CPU instance collection, median | Submitted frame, median / p95 |
| ---: | ---: | ---: | ---: |
| 16 | 177 | 0.010 ms | 6.916 / 7.298 ms |
| 64 | 705 | 0.035 ms | 6.920 / 7.254 ms |
| 128 | 1,409 | 0.073 ms | 6.916 / 7.261 ms |
| 180 | 1,981 | 0.101 ms | 6.918 / 7.264 ms |
| 192 / 256 | Over 2,048 | — | Rejected in all runs |

CPU collection grew with the number of tiles, but windowed frame intervals stayed near the display's **6.94 ms** refresh period. The end-to-end CPU interval is consistent with presentation pacing and does not isolate GPU execution. All successful mixed frames used one batch, so this case does not establish scaling with many textures or batches.

Image churn passed **120 measured eight-image bursts** across the three processes, recycling **144 distinct paths per process**. Median burst time was **62.48 ms** (p95 **62.87 ms**), with a maximum host RSS of **53.5 MiB**. That burst time includes the frame/poll cadence; it is not the PNG decoder's standalone throughput. The cancelled handle stayed invalid after replacement, and all surviving requests uploaded successfully.

## What to fix next

1. **Make tree workspace exhaustion safe.** A virtualized viewport shouldn't hide an allocation failure until the tree indexes an empty buffer. Handle the failed allocation first; then reduce uncached workspace or let the tree reuse storage across frames.
2. **Index hit targets by ID without losing registration order.** [Registration and lookup](../../../sati/input.odin) currently scan the candidate list. Keep the ordered list for Tab traversal, but give ID lookups an index. Also report Clay capacity exhaustion distinctly from an unbalanced layout.
3. **Avoid rebuilding large sorted tables on the UI thread.** Reuse the existing sort cache for routine frames. For large changing data, measure preparing the order separately and support applying it without sorting again during composition.
4. **Treat a renderer overflow as a measurable limit, not a fast frame.** Keep the rejection check, then benchmark whether increasing the instance buffer or splitting the draw workload is a better fix.

## How to reproduce

From the project root, on Linux with Odin, Python 3.9+, SDL3 and a Wayland or X11 session for the windowed cases:

```sh
# Quick run: a small matrix, a single process per case.
python3 -B bench/stress/run.py --out /tmp/opencode/sati-stress-quick

# Full matrix, including the measured renderer cases.
python3 -B bench/stress/run.py --preset full --video wayland --out /tmp/opencode/sati-stress-full

# CPU-only regression check; select workloads not expected to hit limits.
python3 -B bench/stress/run.py --preset quick --no-gpu --strict \
  --case targets lookup list tree-warm --out /tmp/opencode/sati-stress-cpu
```

Use a fresh output directory each time. The runner builds a private copy of Sati and keeps binaries, fixture PNGs, and stdout/stderr logs under that directory. It does not modify the library. Each case runs in a new process group; timeouts stop the group and keep the logs. `--strict` makes any failed case a nonzero exit, so don't use it for the full matrix when deliberately probing limits.

The windowed baseline used Niri's ordinary column placement. No benchmark-specific compositor rule is required. Keep the benchmark window mapped; if you use a rule to resize or move it to a different output, note that when comparing results.

## Reading the numbers

- **Headless frame:** `frame_begin` + widget composition + `frame_end`, including Clay and resolving hit targets. Synthetic event creation and programmatic viewport seeks are outside the timed frame. Real hit-target layouts alternate last-target mouse and keyboard checks; the input replay exercises wheel, touch, keyboard shortcuts and gamepad navigation, not physical hardware.
- **Isolated lookup:** one sample is 128 calls to Sati's actual focus ID lookup (every eighth query is a miss). The arrays are populated ahead of time; no controls are laid out. This measures lookup scaling, not the cost of building an equally large UI.
- **Collections:** fixed-height rows in a 480-unit viewport. Lists and tables seek across the source. The table re-sort case flips sort direction and invalidates the sorted index buffer each frame. Trees use one expanded root with many sibling children and a draw callback that only counts built rows. Warm-cache results do not include the initial build. Tree comparisons use an 8 MiB scratch budget except for the explicitly default-budget probe.
- **Windowed frame:** an 800×640 window with clipped rows of tiles; tiles reuse one texture and one short label. The timed CPU work ends when Sati returns from `frame_end` on a successfully submitted frame. A probe also times the CPU work inside `gpu_collect_instances`, including text shaping and drawing-instance preparation. Non-submitting attempts are counted separately, and retry delays are outside the sample. These are **not** GPU execution times, sustained FPS, or display latency. The quick preset omits this case with SDL's offscreen driver because it does not guarantee a window swapchain.
- **Image burst:** eight live 32×32 PNGs at a time, plus cancellation and replacement of one request. Includes decode, polling, upload, and release. The full preset cycles through all 144 paths in each process; timings are per burst, not per frame. Peak RSS is a process high-water measurement, not a heap profile or a long-duration leak test.
- **Statistics:** serial runs with seeded case order, warmup discarded, raw times in nanoseconds, median and nearest-rank p95/p99. Timings from incomplete runs stay in the raw data but are excluded from the summary. Peak RSS comes from `/proc/self/status` (`VmHWM`) before teardown, including the runtime and, for GPU workloads, host-side driver memory. It does not measure VRAM; processes that abort before the memory report have no RSS value.
