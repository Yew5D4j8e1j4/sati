# Sati and Rune under the same workloads

**Rune passed all 93 runs:** 75 headless or decode processes (8,760 samples) and 18 windowed processes (1,800 samples). The local GPUI checkout did not build offline, so there are **no GPUI timings**. Nothing was changed in either library checkout.

Same Ryzen 5 8645HS / Radeon 760M machine as the [Sati baseline](../findings.md). Rune used its optimized `perf` profile with Rust 1.99.1; Sati used Odin `-o:speed`. The Rune source came from the local `rune-dev` snapshot; its source and lock hashes are in the metadata.

[Rune CPU summary](summary.csv) · [Outcomes](outcomes.json) · [Environment](env.json) · [Raw samples](raw.jsonl.gz) · [Sati baseline](../findings.md)

[Rune windowed summary](window/summary.csv) · [Window outcomes and GPU](window/outcomes.json) · [Window environment](window/env.json) · [Raw window samples](window/raw.jsonl.gz)

## The short version

- **Rune got past Sati's layout limit:** all 10,000 Rune targets were laid out and the last one accepted both Tab focus and clicks. At that size Rune took **35.10 ms** median before GPU work. Sati's 10k layout was rejected by Clay.
- **Sati built fewer rows on a large seek:** the 100k-row list took **0.020 ms** median in Sati and **0.759 ms** in Rune. Sati built at most 22 rows. Rune did up to four commits per seek and up to 280 row-builder calls across those commits, including overscan. This measures a jump to a distant row, not ordinary wheel scrolling.
- **Warm caches helped both.** Without changing row keys, both warm tree runs remained essentially flat between 10k and 100k nodes. Rune also got through the 100k uncached tree projection with its normal runtime allocations; Sati's default scratch budget did not. Rune's tree benchmark uses application code to project the flat tree into a virtual list, not a direct equivalent of Sati's tree widget.
- **Rune submitted all 256 mixed tiles in a real Niri window.** Sati hit its 2,048-instance cap at 192 tiles. The Rune sample at 256 tiles took **2.22 ms** median CPU update + encode; submission cadence was about **16.7 ms**. Those measure different things.

## Hit targets

Each sample alternates between clicking the last item and pressing Tab from the penultimate item. These are actual UI layouts, not array-reservation or isolated lookup tests. Rune forces a view rebuild on each measured sample; the framework can commit more than once while handling an event.

| Targets | Sati median / p95 | Rune median / p95 | Rune peak RSS |
| ---: | ---: | ---: | ---: |
| 128 | 0.034 / 0.049 ms | 0.159 / 0.186 ms | 11.6 MiB |
| 512 | 0.166 / 0.175 ms | 0.711 / 0.773 ms | 13.4 MiB |
| 2,000 | 1.359 / 1.400 ms | 2.905 / 3.674 ms | 21.6 MiB |
| 4,096 | 4.871 / 5.087 ms | 9.685 / 15.878 ms | 34.7 MiB |
| 8,000 | 17.023 / 17.803 ms | 27.344 / 37.552 ms | 54.8 MiB |
| 10,000 | Clay rejected layout | 35.100 / 47.619 ms | 66.7 MiB |

Both cross the 16.67 ms CPU budget for a 60 Hz frame by 8k controls. The memory column is whole-process peak RSS, not bytes per control. No Rune ratio is reported for Sati's isolated internal ID lookup: Rune's public `find` does different work, including reading geometry.

## 100,000-row data workloads

| Workload | Sati median | Rune median | Rune p95 |
| --- | ---: | ---: | ---: |
| List, seek across source | 0.020 ms | 0.759 ms | 0.801 ms |
| Table, reuse sorted order | 0.056 ms | 2.146 ms | 2.325 ms |
| Table, re-sort each update | 22.632 ms | 51.973 ms | 58.575 ms |
| Tree, warm expanded projection | 0.014 ms | 0.046 ms | 0.053 ms |
| Tree, rebuild expanded projection | 0.322 ms | 0.123 ms | 0.138 ms |
| Tree, alternate expand/collapse | 0.279 ms | 16.781 ms | 33.972 ms |

The list and table jump to deterministic positions in a **480-point viewport** with **24-point rows**. Rune uses its versioned `virtual_rows`; built-row counters include repeated callbacks, not just distinct visible rows. A sort uses the same deterministic key function in both adapters, but Rune's adapter sorts and versions its row projection, while Sati sorts inside the table widget. The forced sort also changes row identities for the layout, so the timings are **whole workloads**, not sorter timings.

The uncached tree row demonstrates why equal source counts aren't always equal work: the Rune adapter projects visible row indices and skips key validation when the order hasn't changed; Sati rebuilds its richer tree model. Conversely, Rune revalidates keys on expand/collapse after the projection changes. Treat these as end-to-end examples, not isolated rankings of layout engines.

## Images and CPU scene construction

- **Rune decode:** **0.048 ms median / 0.082 ms p95** for eight 32×32 PNGs from the same 144-path pool as Sati. This stops after Rune's decode handles are ready. Dropping and re-requesting can share an in-flight decode; this does not test Sati-style explicit cancellation or GPU upload. Do **not** compare it with Sati's **62.48 ms** windowed decode/poll/upload burst as a speed ratio.
- **Rune CPU mixed scene:** **0.326 ms** median at 128 tiles, **0.650 ms** at 256 tiles. This exercises the headless runtime with the same text/image tile pattern. It does not prove that the GPU draws every tile or establish a renderer limit.

## Windowed rendering on Niri

Same GPU as Sati: Radeon 760M, Vulkan. Rune used its normal window path with the public `on_frame_encoded` callback. The workload alternates the background slightly to force submission rather than measuring a static scene that can sleep. The runner verifies the tile layout and glyph count in drawn frames.

| Mixed tiles | Sati submitted? | Rune CPU update + encode, median / p95 | Rune median gap between submissions |
| ---: | --- | ---: | ---: |
| 16 | Yes | 0.569 / 1.083 ms | 16.719 ms |
| 64 | Yes | 1.000 / 1.639 ms | 16.705 ms |
| 128 | Yes | 1.569 / 2.266 ms | 16.727 ms |
| 180 | Yes | 1.886 / 2.767 ms | 16.732 ms |
| 192 | Instance cap | 1.923 / 2.917 ms | 16.725 ms |
| 256 | Instance cap | 2.221 / 3.284 ms | 16.678 ms |

Rune's CPU number starts after acquiring the drawable and ends at submission; Sati's published frame interval includes frame acquisition and pacing. **Don't divide one by the other.** Rune's measured cadence was close to 60 Hz on this workload; Sati's earlier 6.92 ms CPU frame interval was close to this output's 144 Hz period. Neither is a measurement of compositor scanout or GPU execution time. Rune's renderer ceiling was not reached in the tested range.

## GPUI: blocked offline

The local Zed checkout at `e2f00a4` is sparse. Its root Cargo workspace references absent crates such as `acp_thread`, and GPUI's own dependency graph needs local crates such as `collections`, `ztracing`, `zlog`, and `util_macros`. A temporary partial source extraction had more of the tree but still lacked required crates. The local Cargo checkout cache also did not have the pinned GPUI Git dependencies. `cargo build --offline --locked -p gpui` failed before compiling GPUI. By request, no further Zed downloads were attempted. A complete local checkout at the same revision plus its Cargo dependency cache would unblock an exact comparison; using a different published version would be a separate run.

## Reproduce Rune

From Sati's root, with the local Rune workspace and its Cargo dependencies already cached:

```sh
python3 -B bench/stress/run_rune.py \
  --rune /home/mom/Projects/lib/rune-dev \
  --out /tmp/opencode/rune-cpu-new --warm 40 --samples 120 --repeat 3 --strict

# Wayland windowed rendering on Niri (or another mapped Wayland session).
python3 -B bench/stress/run_rune.py \
  --rune /home/mom/Projects/lib/rune-dev \
  --out /tmp/opencode/rune-window-new --case mixed-window \
  --warm 30 --samples 100 --repeat 3 --strict
```

The runner copies Rune into the output directory, stages standalone examples, and builds with `--offline --locked` unless asked otherwise. As with the Sati benchmark, the cases are shuffled, warmup is discarded, and a process-group timeout keeps failed runs from hanging around. The summary includes p99, high-water RSS, draw counters where collected, and per-case outcomes. Synthetic input covered mouse and keyboard on the Rune side; touch, gamepad, and physical hardware are not cross-framework comparisons here.
