# Measured startup ladder

Milliseconds. `median / p95` excludes round zero. Each binary starts in a fresh process. GPU endpoints are first nonempty swapchain submissions, not display scanout. `summary.csv` includes first observations, all milestones and process exit.

## `-o:none`

| Program | Full build | Launch → main | Launch → ready¹ |
|---|---:|---:|---:|
| empty | 73.38 / 76.01 | 0.80 / 1.16 | 0.80 / 1.16 |
| hello | 153.00 / 161.06 | 0.87 / 1.19 | 0.88 / 1.20 |
| sdl-linked | 105.78 / 107.92 | 0.98 / 1.40 | 0.98 / 1.40 |
| sdl-init | 103.86 / 107.18 | 1.02 / 1.41 | 3.83 / 4.93 |
| window | 105.55 / 110.64 | 1.08 / 1.51 | 4.04 / 4.79 |
| show | 104.18 / 112.24 | 1.06 / 1.55 | 6.61 / 8.02 |
| gpu | 103.81 / 104.88 | 1.12 / 1.58 | 137.26 / 143.55 |
| gpu-clear | 103.62 / 108.80 | 0.99 / 1.64 | 137.59 / 144.05 |
| clay | 92.58 / 98.22 | 0.93 / 1.17 | 1.00 / 1.27 |
| clay-layout | 93.65 / 94.71 | 0.84 / 1.13 | 1.17 / 1.62 |
| window-clay | 113.41 / 119.90 | 1.11 / 1.50 | 3.92 / 5.19 |
| headless-sati | 208.19 / 215.90 | 2.21 / 3.01 | 2.75 / 4.15 |
| blank-sati | 208.32 / 220.98 | 2.03 / 2.81 | 145.29 / 152.25 |
| text-sati | 207.14 / 210.91 | 2.10 / 2.72 | 147.16 / 155.46 |
| demo | 213.20 / 220.49 | 2.17 / 2.82 | 162.06 / 169.19 |

## `-o:speed`

| Program | Full build | Launch → main | Launch → ready¹ |
|---|---:|---:|---:|
| empty | 139.36 / 145.85 | 0.82 / 1.14 | 0.82 / 1.14 |
| hello | 1219.97 / 1238.47 | 0.87 / 1.23 | 0.88 / 1.23 |
| sdl-linked | 177.37 / 191.67 | 1.07 / 1.42 | 1.07 / 1.42 |
| sdl-init | 181.34 / 185.60 | 1.09 / 1.79 | 4.00 / 4.66 |
| window | 181.44 / 183.89 | 1.12 / 1.59 | 4.20 / 4.99 |
| show | 181.09 / 186.99 | 1.10 / 1.55 | 6.80 / 8.01 |
| gpu | 183.32 / 186.88 | 1.07 / 1.33 | 135.92 / 143.26 |
| gpu-clear | 182.88 / 186.75 | 1.03 / 1.53 | 137.69 / 143.66 |
| clay | 170.22 / 174.40 | 0.90 / 1.27 | 0.95 / 1.31 |
| clay-layout | 169.51 / 176.80 | 0.84 / 1.23 | 1.20 / 1.63 |
| window-clay | 194.39 / 200.12 | 1.05 / 1.30 | 4.08 / 5.36 |
| headless-sati | 2085.00 / 2120.32 | 2.18 / 2.81 | 2.85 / 3.63 |
| blank-sati | 2079.89 / 2096.97 | 1.95 / 2.73 | 145.32 / 151.98 |
| text-sati | 2102.70 / 2114.40 | 2.18 / 2.94 | 147.68 / 156.84 |
| demo | 2476.87 / 2499.88 | 2.24 / 2.65 | 160.53 / 168.59 |

¹ Ready = named operation completed; for the four rendered GPU cases, first frame submitted. `gpu` stops after claiming the hidden window; `window-clay` does not show it. `headless-sati` runs a complete headless frame.

## Demo phase durations

| Phase | `-o:none` | `-o:speed` |
|---|---:|---:|
| Spawn → main | 2.17 / 2.82 | 2.24 / 2.65 |
| Allocate/zero state | 0.34 / 0.57 | 0.34 / 0.57 |
| SDL video init | 2.83 / 3.60 | 2.93 / 3.75 |
| Hidden window | 0.04 / 0.06 | 0.04 / 0.07 |
| Scratch allocation | 0.01 / 0.02 | 0.01 / 0.01 |
| Clay setup | 0.08 / 0.21 | 0.08 / 0.25 |
| Vulkan device setup | 133.19 / 141.74 | 133.24 / 137.94 |
| Claim window | 3.77 / 4.37 | 3.72 / 4.74 |
| Two graphics pipelines | 0.28 / 0.34 | 0.28 / 0.35 |
| Remaining GPU resources/logging | 0.54 / 0.67 | 0.52 / 0.61 |
| Load font | 0.26 / 0.31 | 0.26 / 0.30 |
| Events and begin frame | 0.25 / 0.48 | 0.26 / 0.44 |
| Build demo UI | 5.69 / 6.63 | 5.60 / 6.63 |
| Clay EndLayout | 1.72 / 2.20 | 1.72 / 1.75 |
| Hit tests, paint prep, show window | 5.09 / 5.71 | 5.05 / 5.24 |
| Acquire, render, submit | 4.00 / 7.40 | 3.80 / 7.66 |
| Submit → GPU idle | 0.80 / 0.89 | 0.79 / 0.88 |
| After idle → process exit | 80.25 / 85.46 | 81.58 / 88.04 |

Optional rebuild of all four shaders: **459.31 / 485.08 ms**.

## Vulkan driver discovery A/B

Same executable, interleaved launches. Only the child process's `VK_DRIVER_FILES` differs.

| Endpoint | Mode | Default drivers | Selected ICD |
|---|---|---:|---:|
| gpu: claim | none | 137.26 / 143.55 | 34.58 / 40.64 |
| gpu: claim | speed | 135.92 / 143.26 | 35.04 / 38.12 |
| demo: Vulkan device setup | none | 133.19 / 141.74 | 27.72 / 31.76 |
| demo: Vulkan device setup | speed | 133.24 / 137.94 | 27.39 / 30.28 |
| demo: submit | none | 162.06 / 169.19 | 55.23 / 59.41 |
| demo: submit | speed | 160.53 / 168.59 | 55.59 / 58.60 |
