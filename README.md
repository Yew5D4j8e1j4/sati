# Sati

Sati is a **zero-SDL**, immediate-mode GUI library for Odin. Declare your interface each frame, keep application values in your own Odin structs, and compose UIs from Sati's standalone 2-pass layout engine, SDF vector primitives, `Path_2D` boolean ops, box-level compute shaders, Qt-ported SVG rasterizer, native HarfBuzz/FreeType & DirectWrite typography with UAX #9 BiDi, built-in widgets & virtualized containers, cross-platform accessibility (`Semantics_Tree`), and optional Material 3 Expressive, Libadwaita, and KDE Breeze widget kits.

## Documentation

Open [docs/index.html](docs/index.html) directly in any browser (works straight over `file://` with zero server or build step):

- **General Guide** ([docs/guide/guide.js](docs/guide/guide.js)) — Concise handbook covering `box` vs `rich_box` vs `open_box`+`configure_box`, all sizing/ID/frame-rate/GPU modes, and all `Response` / `Text_Input_Result` output cases with examples.
- **Verbose Deep-Dive** ([docs/verbose/](docs/verbose/)) — 14 architecture chapters explaining how and why every subsystem works (sRGB premultiplied color space, 2-pass layout, touch state machine, HarfBuzz/glyph atlas, CPU dirty-tile rasterizer, 3-stage Vulkan compute tile pipeline, GPU 2-pass separable Gaussian `backdrop_blur.comp`, zero-swapchain 5-slot Wayland DMA-BUF + explicit sync, Win32 DirectComposition, Android Choreographer/Vulkan/JNI bridge, XDG Portals, and Qt-ported SVG engine), with interactive diagrams.
- **Complete API Reference** ([docs/api/](docs/api/)) — SDL3-style categorized index of declarations across Sati's Odin packages, GLSL compute shaders, and Android Java bridge classes, with instant `/` fuzzy search and Public/Private/Platform/Kind filters.
- **Agent Index** ([docs/llms.txt](docs/llms.txt)) — Compact, source-verified architectural map for coding agents.

## Architecture At a Glance

- **Zero SDL:** Native `libwayland-client` + `xkbcommon` + D-Bus XDG Portals + `evdev`/`inotify` gamepads + `zwp_tablet_v2` pen/stylus + `zwp_relative_pointer_v1` pointer-lock + lazy AT-SPI2 on Linux; native Win32 + DirectComposition + DirectWrite + OLE DnD + XInput/`winmm` gamepads + lazy UI Automation on Windows; single UI-thread `Choreographer` + JNI + `SatiActivity` Java bridge + TalkBack on Android (NDK 28 `arm64`/`x86_64`); and full **WebAssembly (`-target:js_wasm32`)** via zero-dependency `src/web/sati_web.js` with **WebGPU compute (iGPU `low-power` default)**, automatic **HTML5 Canvas2D dirty-rect CPU fallback**, and an optional **keyed HTML/CSS DOM renderer** (`Window_Options.web_renderer` / `set_web_renderer`), plus OffscreenCanvas + `FontFace` typography, Pointer/Pen/Multi-Touch/Wheel/Pinch/Keyboard/IME, Gamepad API + rumble, Clipboard, Haptics, DPR/ResizeObserver, Dark Mode, and ARIA live-region accessibility.
- **Dual Renderers (1:1 Visual Parity):**
  - **Vulkan Compute Tile Renderer (default: `.Integrated` GPU):** `bin_coarse.comp` (128px) → `bin_fine.comp` (16px + dirty tile hash + scroll-blit skip) → indirect `paint_tiles.comp` (linear/radial/sweep gradients, CSG shape groups, 3x3 homography transforms, subpixel rounded-rect SDFs) + `backdrop_blur.comp` (2-pass separable Gaussian) + custom box-level SPIR-V `Runtime_Shader` compute pipelines. Uses a **5-slot zero-swapchain DMA-BUF ring** with explicit `wp_linux_drm_syncobj_v1` timelines on Wayland, DirectComposition external memory on Windows, and `VK_KHR_android_surface` (`MAILBOX` preferred) on Android.
  - **CPU Dirty-Tile Rasterizer (automatic fallback or `.CPU`):** 1:1 visual parity with Vulkan (including CSG shape groups, linear/radial/sweep gradients, `Transform_2D`/`3D`, 9-slice drop-shadow cache, 8-wide SIMD alpha-mask blitting, O(1) Qt-style exponential blur, and `QBackingStore::scroll` pixel blitting) over Wayland SHM / Win32 DIB.
- **Compose-Class IMGUI Primitives:** Scoped locals (`provide_local`/`use_local`), IMGUI transitions (`animated_visibility`, `animate_content_size`, `shared_element_transform`), GPU stretch overscroll, sticky section headers (`sticky_top`), virtualized `virtual_list`/`virtual_grid` and snap-fling `pager`, `intrinsic_min`/`intrinsic_max` & `available_constraints`, char-accurate `selection_scope`, on-demand Linux Fontconfig fallback, `auto_size_min`, `\uFFFC` inline embeds, UAX #9 mixed BiDi, 2-finger pan/zoom/rotate `transform_gesture`, parent `intercept_drag`/`drag_slop`, and cross-platform `Semantics_Tree`.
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
# Strict compiler check
odin check src -no-entry-point -vet -strict-style -vet-tabs -disallow-do -warnings-as-errors

# Run all test suites (190 core + fuzz/soak tests, layout, and widget kits)
odin test src -o:speed -define:ODIN_TEST_TRACK_MEMORY=true
odin test src/layout -o:speed
odin test src/widgets/material -o:speed
odin test src/widgets/adwaita -o:speed
odin test src/widgets/kde -o:speed

# Run showcases
odin run examples/sati_showcase -o:speed
odin run examples/material_showcase -o:speed
odin run examples/adwaita_showcase -o:speed
odin run examples/kde_showcase -o:speed

# Build Web / WASM showcase (serve repo root with any static HTTP server and open /examples/web_showcase/)
odin build examples/web_showcase -target:js_wasm32 -out:examples/web_showcase/sati_web.wasm -o:speed

# Cross-check Android arm64 / x86_64 (requires ODIN_ANDROID_NDK)
ODIN_ANDROID_NDK=/path/to/android-ndk odin check src -no-entry-point -target:linux_arm64 -subtarget:android
ODIN_ANDROID_NDK=/path/to/android-ndk odin check src -no-entry-point -target:linux_amd64 -subtarget:android

# Recompile Vulkan GLSL compute shaders (requires glslc)
glslc --target-env=vulkan1.1 -O src/renderer/shaders/paint_tiles.comp -o src/renderer/shaders/paint_tiles.comp.spv
glslc --target-env=vulkan1.1 -O src/renderer/shaders/bin_fine.comp -o src/renderer/shaders/bin_fine.comp.spv
```
