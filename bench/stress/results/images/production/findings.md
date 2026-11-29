# Production image batching and atlas

**The 128-icon burst now took 16 upload submissions instead of 128.** On the same Wayland/Vulkan setup as the [original run](../findings.md), p95 enqueue-to-first-submitted-draw fell from **846 ms to 107 ms**. In the new binary with atlas placement disabled but upload batching still enabled, p95 was also about **107 ms**. The faster appearance comes from batching uploads, not sharing a texture.

## What shipped

- Image registry, pending job queue and GPU lookup start at 128 when first needed, then grow by doubling. Freed slots are reused first. Image identity encodes the slot and its generation independently of the current capacity, so growth does not change live handles.
- The worker keeps up to **16 decoded results / 16 MiB** queued, with one additional result possibly held by the worker. The UI consumes up to **eight results per frame**, with an approximately **4 MiB** budget before transfer alignment. A single oversized result can proceed alone. Successful images in a batch share one SDL transfer buffer and GPU submission. This is a throughput limit, not an absolute memory cap.
- Small single-level images (`mipmaps = false`, both dimensions at most **126 px**) share **512×512** RGBA pages in size classes. A one-pixel replicated border isolates linear sampling. New pages are added on demand, freed cells are reusable, and empty pages are released. This follows GPUI's page and tile lifecycle without copying its wgpu implementation. For mixed-size images, Sati uses size classes rather than GPUI's rectangle allocator. Large or mipmapped images retain standalone textures. If a page allocation fails, Sati tries a standalone texture; upload failures do not publish ready handles.

## Measurements

35 successful runs, five processes per case, 8,134 frame attempts, 6,990 queued jobs. Radeon 760M, Vulkan, Niri/Wayland at 144 Hz. The standalone control disables only atlas placement in the benchmark copy.

| Workload | Standalone with batched uploads → production atlas |
|---|---:|
| 128 icons, settled textures / draw batches | 128 / 8 → 1 / 1 |
| 128 icons, p95 enqueue to first submitted draw | 106.5 → 106.7 ms |
| 128 icons, median CPU collection | 13.60 → 11.87 µs |
| 128 icons, p95 redraw wall time | 7.676 → 7.677 ms |
| 96-icon churn, textures / draw batches | 96 / 6 → 1 / 1 |
| 96-icon churn, p95 / p99 frame wall time | 7.560 / 8.041 → 7.498 / 7.991 ms |
| 96-icon churn, peak logical image texture payload | 384 KiB → 1 MiB |

Atlas and standalone scene readbacks matched after both redraw and churn. The atlas reused 240 cells per churn run and uploaded **4,624 bytes** per 32×32 icon, versus **4,096 bytes** standalone (the extra bytes are the replicated border). A whole page is reserved even if only some cells are used, so the atlas trades more image texel storage in this fixture for fewer bindings and texture objects. Logical texture bytes are not measured VRAM.

All five limit runs loaded **272 unique images** without refusal; registry, job ring and GPU lookup each reached **512**. The run also re-requested live paths, canceled 64 pending/decoded loads, checked a missing file, and drew a valid replacement afterward. The large PNGs continued to upload one at a time because each was larger than the byte budget.

These are CPU and submission-side measurements, not GPU execution or scanout. The old and new cold-loader results are from separate runs. The atlas-vs-standalone control is from the same new build, with identical fixtures and nearest sampling for comparison; a separate Vulkan test checks the replicated edge pixels needed by production's linear sampling.

## Reproduce

```sh
python3 -B bench/stress/run_images.py \
  --out /tmp/opencode/sati-image-production-repro --repeat 5 --frames 360
```

Use a fresh output directory. Raw [frames](frames.csv.gz), [loads](loads.csv.gz), [per-process counters](runs.csv), [percentiles](summary.csv), and [metadata](metadata.json) accompany this report. The metadata Git revision is the baseline HEAD at run time; the measured library and harness changes are in the commit adding this report.
