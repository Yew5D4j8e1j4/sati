# Sati

Sati is a **zero-SDL**, immediate-mode GUI library for Odin. Declare your interface each frame, keep application values in your own Odin structs, and compose UIs from Sati's standalone 2-pass layout engine, SDF vector primitives, Qt-ported SVG rasterizer, native HarfBuzz/FreeType & DirectWrite typography, built-in widgets, and optional KDE Breeze widget kit.

## Documentation

Open [docs/index.html](docs/index.html) directly in any browser (works straight over `file://` with zero server or build step):

- **General Guide** ([docs/guide/guide.js](docs/guide/guide.js)) — Concise handbook covering every multi-way API (`box` vs `open_box` vs `open_control`+`configure_box`), all sizing/ID/frame-rate/GPU modes, and all `Response` / `Text_Input_Result` output cases with examples.
- **Verbose Deep-Dive** ([docs/verbose/](docs/verbose/)) — 14 architecture chapters explaining how and why every subsystem works (linear premultiplied color space, 2-pass layout, touch state machine, HarfBuzz/glyph atlas, CPU dirty-tile rasterizer, 3-stage Vulkan compute tile pipeline, GPU 2-pass separable Gaussian `backdrop_blur.comp`, zero-swapchain 5-slot Wayland DMA-BUF + explicit sync, Win32 DirectComposition, Android Choreographer/Vulkan/JNI bridge, XDG Portals, and Qt-ported SVG engine), with interactive diagrams.
- **Complete API Reference** ([docs/api/](docs/api/)) — SDL3-style categorized index of all **2,887** public and private declarations across all 54 Odin files, 6 GLSL shaders, and 4 Android Java bridge classes, with instant `/` fuzzy search and Public/Private/Platform/Kind filters.
- **Agent Index** ([docs/llms.txt](docs/llms.txt)) — Compact, source-verified architectural map for coding agents.

## Architecture At a Glance

- **Zero SDL:** Native `libwayland-client` + `xkbcommon` + D-Bus XDG Portals on Linux; native Win32 + DirectComposition + DirectWrite + OLE DnD on Windows; single UI-thread `Choreographer` + JNI + `SatiActivity` Java bridge on Android.
- **Dual Renderers:**
  - **Vulkan Compute Tile Renderer (default: `.Integrated` GPU):** `bin_coarse.comp` (128px) → `bin_fine.comp` (16px + dirty tile hash) → indirect `paint_tiles.comp` + `backdrop_blur.comp` (2-pass separable Gaussian). Uses a **5-slot zero-swapchain DMA-BUF ring** with explicit `wp_linux_drm_syncobj_v1` timelines on Wayland, DirectComposition external memory on Windows, and `VK_KHR_android_surface` (`MAILBOX` preferred) on Android.
  - **CPU Dirty-Tile Rasterizer (automatic fallback or `.CPU`):** 1:1 visual parity with Vulkan, spatial tile hashing, and Qt-style front-buffer copy-back over Wayland SHM / Win32 DIB.
- **Standard sRGB Color Space (Qt / CSS Parity):** `sati.RGBA` is plain sRGB `[4]f32` in `[0, 1]` (plus `sati.rgba8(r, g, b, a)` and `sati.color_hex(0xRRGGBB, a)`), blended in premultiplied sRGB (`ARGB32_Premultiplied`) identically to Qt `QPainter`, CSS, GTK, Dear ImGui, and egui.

## Quick Start

Import `src/` via `-collection:sati=/path/to/sati/src`:

```odin
package main

import sati "sati:."

count: int

draw_ui :: proc(ctx: ^sati.Context) {
	if sati.box({width = sati.grow(), height = sati.grow(), padding = sati.insets(24), child_gap = 12}, "root", ctx) {
		if sati.button("Click me", id = "btn", ctx = ctx) {
			count += 1
		}
	}
}

main :: proc() {
	opts := sati.DEFAULT_WINDOW
	opts.fps = .LowLatency
	opts.allowed_frames_in_flight = 3
	opts.app_id = "org.example.app"
	if err := sati.init("Hello Sati", 900, 600, opts, draw_ui); err != .None { return }
	defer sati.deinit()
	sati.run()
}
```

## Building, Testing & Examples

```sh
# Run all test suites
odin test src/layout -linker:lld
odin test src/platform -linker:lld
odin test src/renderer -linker:lld
odin test src -linker:lld

# Run the KDE Breeze widget showcase
odin run examples/kde_showcase -linker:lld

# Recompile Vulkan GLSL compute shaders (requires Nushell + glslc)
nu shaders.nu
```
