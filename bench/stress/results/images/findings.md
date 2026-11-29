# Sati image pipeline: standalone textures vs. a fixed-cell atlas

This report records the original single-upload baseline and benchmark-only prototype at `bbf1d8f`. See [production follow-up](production/findings.md) for the shipped atlas and batched uploads.

**Recommendation: keep standalone textures for now.** The atlas reduced draw batches from eight to one on redraw and six to one under churn, with identical readback pixels. It saved a few microseconds collecting instances and about 79 µs per replacement upload on the CPU, but replacements did not reach a submitted frame sooner. The larger problem is the loader's one-result-per-frame cadence for bursts of small images.

## Results

35 successful runs (seven cases, five fresh processes each), 18,334 frame attempts and 8,670 queued jobs. Measured on Niri/Wayland at 144 Hz, scale 1, with Vulkan on a Radeon 760M. Each steady-state comparison has 3,600 frame samples per path.

| Workload | Standalone → atlas |
|---|---:|
| Redraw: textures / draw batches | 128 / 8 → 1 / 1 |
| Redraw: median CPU instance collection | 14.58 → 11.58 µs |
| Redraw: p95 / p99 frame wall time | 7.719 / 8.129 → 7.680 / 8.029 ms |
| Churn: median textures / draw batches | 93 / 6 → 1 / 1 |
| Churn: median CPU instance collection | 10.67 → 8.85 µs |
| Churn: p95 / p99 frame wall time | 7.774 / 8.156 → 7.665 / 8.156 ms |
| Churn replacements only: median CPU upload | 0.368 → 0.290 ms |
| Churn replacements only: p95 enqueue-to-first-submit | 62.587 → 62.660 ms |
| Churn: peak logical image texture payload | 384 → 512 KiB |

The redraw frame-time result varied by repeat. Churn p95 was lower in all five atlas repeats, but the pooled medians and p99 were effectively unchanged. Submission intervals stayed near 6.94 ms median in both paths. The atlas reused 480 cells per run, with no failed or refused loads; it still uploaded 4 KiB per replacement. Its small upload saving includes avoiding a new texture allocation for each replacement, not avoiding the pixel copy.

| Cold context, per image | Icons p50 / p95 | Large PNGs p50 / p95 |
|---|---:|---:|
| Enqueue to decode start | 430.828 / 833.122 ms | 17.221 / 48.000 ms |
| Decode and RGBA conversion | 0.148 / 0.222 ms | 10.272 / 14.487 ms |
| Decoded result waiting for UI pickup | 6.741 / 8.066 ms | 3.339 / 5.381 ms |
| CPU upload through submission | 0.298 / 0.469 ms | 4.549 / 6.963 ms |
| Enqueue to first frame submitted with image | 443.452 / 845.666 ms | 41.182 / 68.692 ms |

Sati's worker waits when the single decoded-result slot is occupied, and the UI consumes at most one result per frame. At 144 Hz, 128 frames take about 889 ms; the last icon took **895 ms** in the slowest cold run, despite sub-millisecond decode and upload. The large-image run instead uploaded **7.91 MiB per image** before GPU mip generation and peaked at **42.2 MiB** of logical texture payload for four textures.

The limit case refused exactly 16 of 144 unique live images per run. All 32 duplicate requests succeeded at capacity. Across five runs, 315 queued jobs were canceled and five stale worker results were discarded. One missing file per run failed as expected; a valid replacement still drew afterward.

## What to change next

1. **Test a small, bounded decoded-result queue and a per-frame upload budget** for bursts of small images. Bound bytes as well as job count so large images cannot pile up; remeasure cold-grid visibility and churn p99 to catch upload bursts. Keep the current path until that test shows a gain.
2. **Use appropriately sized source images** for thumbnails. The large-image test paid to decode and upload full-size pixels for a 256 px display; merely clipping or scaling the draw saves neither cost.
3. **Treat the slot limit separately.** A build-time capacity setting would address more than 128 simultaneous distinct images, not load latency. The measured atlas did not change that limit.

## What was compared

- **Cold context:** queue 128 unique 32×32 RGBA PNG icons, or four 1920×1080 RGB PNGs with mipmaps enabled. The large fixtures are deterministic, noise-heavy PNGs, not typical compressed photos. The filesystem cache was not flushed.
- **Steady redraw:** draw the same 128 opaque icons, first with 128 textures and then with one populated atlas. All timed redraws start after the images are visible and after 30 warm-up frames.
- **Churn:** draw a 96-icon grid, rotate row order and replace eight visible icons every 12 frames, alternating between two banks of files. This simulates viewport changes and replacement; it does not benchmark the scroll widget. Both paths use the real Sati decoder, per-frame upload path, and renderer. The atlas chooses a cell from Sati's recycled slot index and uploads the new pixels into that cell. It does not batch uploads, repack, or evict.
- **Limits:** request 144 unique icons, request 32 already-live paths at capacity, cancel/reissue 64 times, then exercise a missing file and confirm a valid replacement reaches the screen.

The prototype lives only in the harness's disposable copy of Sati. This is the easy case for an atlas: equal-size opaque icons, nearest sampling, no gutters or mipmaps. It does not cover mixed sizes, filtered edges, fragmentation, or device recovery. Both paths use the same sampler in the icon runs. An untimed readback compares the **entire rendered scene** after steady redraw and after churn; it is not a GPU timing measurement.

## Reproduce

```sh
git worktree add --detach /tmp/opencode/sati-image-baseline-src bbf1d8f
cd /tmp/opencode/sati-image-baseline-src
python3 -B bench/stress/run_images.py \
  --out /tmp/opencode/sati-image-repro --repeat 5 --frames 720
```

Use a new output directory. This opens real Wayland windows using SDL GPU and requests the integrated device. Use `--case` to repeat just a subset (pass it once per case). The runner bounds each child, retains its stdout/stderr in the output directory, and validates pixel checksums across matched runs.

The checked-in data includes [frame attempts](frames.csv.gz), [individual load timelines](loads.csv.gz), [per-process resource and outcome counts](runs.csv), [pooled percentiles](summary.csv), and [run configuration](metadata.json). The generated images, binaries, and private compiled source copy are not checked in.

### Reading the numbers

- Image milestones are **enqueue → decode start → decode + conversion done → UI takes result → CPU upload submission → first submitted frame that contains the image**. The last milestone is not GPU completion or scanout. Queue timing starts when a new job is enqueued, so it excludes the outer `load_image` lookup and first-worker creation. Zero timestamps in raw rows mean that milestone was not observed.
- `collect_ns` isolates CPU conversion from paint commands to GPU instances, including sampler/batch bookkeeping. `frame_ns` measures wall time inside the frame calls and UI build, including any drawable wait; it excludes event pumping, logging, and the separately measured replacement work (`change_ns`). `submit_gap_ns` is elapsed time between successful frame submissions, not GPU execution. SDL GPU execution timestamps were not available through this harness.
- `peak_texture_payload_bytes` counts logical live image texels (including allocated mip levels or the whole atlas page). It excludes driver overhead, in-flight allocations, transfer buffers, scene/swapchain textures, and glyph storage. `memory` is Linux process peak RSS in KiB, **not VRAM**.
- Summary percentiles use nearest rank over pooled raw samples across independent processes. Startup and final drain frames are not pooled into steady redraw/churn. With only four large images per process, the photo tail percentiles are descriptive, not stable estimates.
