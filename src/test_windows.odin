#+build windows
package sati

import "core:fmt"
import "core:mem"
import "core:testing"
import "core:time"
import plat "platform"
import render "renderer"

@(test)
win32_directwrite_fallback_resolves_cjk_and_synthetic_styles :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// Load ONLY Segoe UI (no manual CJK fallbacks attached) to prove DirectWrite fallback works.
	font, err := load_font(`C:\Windows\Fonts\segoeui.ttf`, ctx = &ctx)
	if !testing.expect_value(t, err, Error.None) {return}

	// Shape CJK + Latin: DirectWrite IDWriteFontFallback must resolve '漢' and '字'.
	run, ok := shape_text(&state.fonts, font, 16, 1.0, 0, "Hi 漢字", context.temp_allocator, positions = true)
	testing.expect(t, ok, "shaping mixed Latin + CJK should succeed")
	testing.expect(t, run.width > 0 && len(run.glyphs) >= 4, "should produce glyphs for both Latin and CJK")

	has_fallback_font := false
	for g in run.glyphs {
		if g.key.font != font {
			has_fallback_font = true
			break
		}
	}
	testing.expect(t, has_fallback_font, "DirectWrite fallback should map CJK to a fallback font")

	// Verify outline-level synthetic bold and italic rasterization via Sati CPU rasterizer.
	pixels := make([dynamic]u8, context.allocator)
	defer delete(pixels)
	base_key := run.glyphs[0].key
	plain_bm, plain_ok := font_rasterize(&state.fonts, base_key, &pixels)
	testing.expect(t, plain_ok && plain_bm.width > 0 && plain_bm.height > 0, "plain glyph should rasterize")
	plain_w := plain_bm.width

	bold_key := base_key
	bold_key.style = {.Bold}
	bold_bm, bold_ok := font_rasterize(&state.fonts, bold_key, &pixels)
	testing.expect(t, bold_ok && bold_bm.width >= plain_w && bold_bm.height > 0, "synthetic bold should rasterize wider/equal")

	italic_key := base_key
	italic_key.style = {.Italic}
	italic_bm, italic_ok := font_rasterize(&state.fonts, italic_key, &pixels)
	testing.expect(t, italic_ok && italic_bm.width > 0 && italic_bm.height > 0, "synthetic italic should rasterize")
}

@(test)
win32_colr_color_emoji_renders_rgba :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	font, err := load_font(`C:\Windows\Fonts\seguiemj.ttf`, ctx = &ctx)
	if !testing.expect_value(t, err, Error.None) {return}

	run, ok := shape_text(&state.fonts, font, 24, 1.0, 0, "😀", context.temp_allocator, positions = true)
	if !testing.expect(t, ok && len(run.glyphs) == 1, "should shape grinning face emoji") {return}

	pixels := make([dynamic]u8, context.allocator)
	defer delete(pixels)
	bm, bok := font_rasterize(&state.fonts, run.glyphs[0].key, &pixels)
	testing.expect(t, bok && bm.color && bm.width > 0 && bm.height > 0, "COLR emoji should rasterize as color bitmap")
	testing.expect_value(t, len(bm.pixels), bm.width * bm.height * 4)

	// Verify we actually have non-grayscale colored pixels (yellow face has R != B).
	has_chromatic := false
	for i := 0; i + 3 < len(bm.pixels); i += 4 {
		r, g, b, a := bm.pixels[i], bm.pixels[i + 1], bm.pixels[i + 2], bm.pixels[i + 3]
		if a > 128 && (r != b || g != b) {
			has_chromatic = true
			break
		}
	}
	testing.expect(t, has_chromatic, "COLR emoji bitmap should contain chromatic pixels")
}

@(test)
win32_modal_frame_reentrancy_guards :: proc(t: ^testing.T) {
	// Verify run_modal_frame_once is a safe no-op when no native windows exist or in_modal_frame is set.
	w1 := run_modal_frame_once(nil)
	testing.expect(t, w1 == -1, "no native windows should return -1")
	testing.expect(t, !in_modal_frame, "in_modal_frame should remain false")

	in_modal_frame = true
	w2 := run_modal_frame_once(nil)
	testing.expect(t, w2 == -1, "re-entrant modal frame should return -1")
	in_modal_frame = false
}

@(test)
win32_backend_window_dib_and_clipboard :: proc(t: ^testing.T) {
	wb, ok := plat.win32_backend_init(context.allocator)
	if !testing.expect(t, ok, "win32_backend_init should succeed") {return}
	b := plat.win32_backend(wb)
	defer b.shutdown(b.data)

	// Create a hidden window and verify geometry + DIB presenter acquire/present.
	h, wok := b.create_window(b.data, {
		title  = "Sati Test Window",
		width  = 320,
		height = 240,
		flags  = {.Hidden, .Resizable},
	})
	if !testing.expect(t, wok && h != plat.INVALID_WINDOW, "create_window should succeed") {return}
	defer b.destroy_window(b.data, h)

	geom := b.window_geometry(b.data, h)
	testing.expect(t, geom.pixel_w > 0 && geom.pixel_h > 0 && geom.scale >= 1.0, "geometry should be valid")

	pres, pok := b.create_presenter(b.data, h)
	if !testing.expect(t, pok, "create_presenter should succeed") {return}
	defer pres.destroy(pres.data)

	buf, _, slot_dirty, full_paint, aok := pres.acquire_target(pres.data, int(geom.pixel_w), int(geom.pixel_h))
	testing.expect(t, aok && full_paint && len(slot_dirty) == 0 && len(buf.pixels) == int(geom.pixel_w * geom.pixel_h), "first acquire should require full_paint")

	dmg := [1]plat.Damage_Rect{{0, 0, int(geom.pixel_w), int(geom.pixel_h)}}
	res := pres.present_target(pres.data, buf, dmg[:], false)
	testing.expect_value(t, res, plat.Presenter_Result.Presented)

	// Second acquire at same size: full_paint must be false (DIB stays intact across synchronous BitBlt).
	_, _, _, full_paint2, aok2 := pres.acquire_target(pres.data, int(geom.pixel_w), int(geom.pixel_h))
	testing.expect(t, aok2 && !full_paint2, "second acquire at same size should not require full_paint")

	// Resize acquire: full_paint must be true again.
	_, _, _, full_paint3, aok3 := pres.acquire_target(pres.data, int(geom.pixel_w) + 40, int(geom.pixel_h) + 20)
	testing.expect(t, aok3 && full_paint3, "resized acquire should require full_paint")

	// Verify text clipboard round-trip with LF <-> CRLF normalization + custom MIME clipboard.
	if b.clipboard_set_text(b.data, .Clipboard, "line1\nline2") {
		got, gok := b.clipboard_get_text(b.data, .Clipboard, context.allocator)
		defer delete(got)
		testing.expect(t, gok && got == "line1\nline2", "clipboard text should round-trip with LF normalization")
	}

	mimes := [1]string{"application/x-sati-test-mime"}
	provide :: proc(mime: string, _: rawptr, alloc: mem.Allocator) -> ([]u8, bool) {
		_ = mime
		buf, err := make([]u8, 4, alloc)
		if err != nil {return nil, false}
		buf[0], buf[1], buf[2], buf[3] = 0xDE, 0xAD, 0xBE, 0xEF
		return buf, true
	}
	if b.clipboard_set(b.data, .Clipboard, mimes[:], provide, nil) {
		data, dok := b.clipboard_get(b.data, .Clipboard, "application/x-sati-test-mime", context.allocator)
		defer delete(data)
		testing.expect(t, dok && len(data) == 4 && data[0] == 0xDE && data[3] == 0xEF, "custom MIME clipboard should round-trip")
	}
}

@(test)
win32_vulkan_dcomp_igpu_and_dgpu :: proc(t: ^testing.T) {
	wb, ok := plat.win32_backend_init(context.allocator)
	if !testing.expect(t, ok, "win32_backend_init should succeed") {return}
	b := plat.win32_backend(wb)
	defer b.shutdown(b.data)

	imgs: Images
	fonts: Fonts
	prefs := [2]GPU_Preference{.Integrated, .Discrete}
	handles: [2]plat.Window_Handle
	surfaces: [2]VK_Backend_Surface
	defer for handle, i in handles {
		vk_backend_shutdown(&surfaces[i])
		if handle != plat.INVALID_WINDOW {b.destroy_window(b.data, handle)}
	}
	for pref, i in prefs {
		start := time.tick_now()
		handle, created := b.create_window(b.data, {
			title = "Sati Vulkan DComp Test", width = 320, height = 240, flags = {.Hidden, .Resizable},
		})
		if !testing.expect(t, created) {return}
		handles[i] = handle
		if !testing.expectf(t, init_vk_win32_dcomp_backend(&surfaces[i], b.data, handle, pref, false, &imgs, context.allocator),
			"initialize parent on %v", pref) {return}
		fmt.printf("%v parent init: %.3f ms\n", pref, f64(time.tick_since(start))/1e6)
	}

	// Both preferences remain live throughout: using a device-specific global
	// Vulkan dispatch table would break the first parent after the second init.
	for pref, i in prefs {
		surf := &surfaces[i]
		dev_name := render.vk_device_name(&surf.vk.shared.dev)
		testing.expectf(t, len(dev_name) > 0, "device name should be non-empty for %v", pref)
		testing.expectf(t, surf.vk.shared.dev.has_win32_ext_mem, "VK_KHR_external_memory_win32 should be enabled for %v (%s)", pref, dev_name)
		testing.expectf(t, surf.vk.shared.dev.device_luid_valid, "device LUID should be valid for %v (%s)", pref, dev_name)

		pf := render.Paint_Frame{
			viewport      = {320, 240},
			pixel_density = 1.0,
			clear_color   = {0.2, 0.4, 0.8, 1.0},
		}
		// Render 3 frames (including a resize) through the zero-swapchain DComp ring.
		res1 := vk_backend_render(surf, &pf, &fonts, true, false)
		testing.expectf(t, res1 == .Presented, "first DComp render on %v (%s) should return .Presented, got %v", pref, dev_name, res1)

		pf.clear_color = {0.8, 0.3, 0.2, 1.0}
		pf.viewport = {400, 300}
		res2 := vk_backend_render(surf, &pf, &fonts, false, false)
		testing.expectf(t, res2 == .Presented, "resized DComp render on %v (%s) should return .Presented, got %v", pref, dev_name, res2)

		dialog_start := time.tick_now()
		dialog, created := b.create_window(b.data, {
			title = "Sati shared-device dialog", width = 240, height = 180,
			role = .Dialog, parent = handles[i], flags = {.Hidden},
		})
		if !testing.expect(t, created) {return}
		defer if dialog != plat.INVALID_WINDOW {b.destroy_window(b.data, dialog)}
		child: VK_Backend_Surface
		if !testing.expectf(t, init_vk_win32_dcomp_backend(&child, b.data, dialog, pref, false, &imgs, context.allocator),
			"initialize dialog on %v", pref) {return}
		defer vk_backend_shutdown(&child)
		fmt.printf("%v dialog init: %.3f ms\n", pref, f64(time.tick_since(dialog_start))/1e6)
		if !testing.expect(t, surf.vk.shared == child.vk.shared) {return}
		testing.expect(t, surf.vk.cmd_pool != child.vk.cmd_pool)
		testing.expect_value(t, surf.vk.shared.ref_count, 2)
		dialog_frame := render.Paint_Frame{viewport = {240, 180}, pixel_density = 1, clear_color = {0.1, 0.2, 0.3, 1}}
		testing.expect_value(t, vk_backend_render(&child, &dialog_frame, &fonts, true, false), Render_Result.Presented)
		vk_backend_shutdown(&child)
		b.destroy_window(b.data, dialog)
		dialog = plat.INVALID_WINDOW
		testing.expect_value(t, surf.vk.shared.ref_count, 1)
		pf.clear_color = {0.2, 0.3, 0.8, 1}
		testing.expect_value(t, vk_backend_render(surf, &pf, &fonts, false, false), Render_Result.Presented)
		pf.clear_color = {0.8, 0.3, 0.2, 1}

		// Also verify offscreen RGBA readback produces the cleared color.
		rgba := make([]u8, 400 * 300 * 4)
		defer delete(rgba)
		rok := vk_backend_render_to_rgba(surf, &pf, &fonts, rgba)
		testing.expectf(t, rok, "vk_backend_render_to_rgba on %v (%s) should succeed", pref, dev_name)
		if rok {
			// Linear {0.8, 0.3, 0.2, 1.0} encoded to sRGB = (231, 149, 124, 255).
			testing.expectf(t, abs(int(rgba[0]) - 231) <= 2 && abs(int(rgba[1]) - 149) <= 2 && abs(int(rgba[2]) - 124) <= 2 && rgba[3] == 255,
				"readback pixel on %v (%s) mismatch: got (%d,%d,%d,%d)", pref, dev_name, rgba[0], rgba[1], rgba[2], rgba[3])
		}
	}
	vk_backend_shutdown(&surfaces[1])
	testing.expect(t, wb.dcomp_devices != nil, "the integrated composition device must survive discrete shutdown")
	parent_frame := render.Paint_Frame{viewport = {320, 240}, pixel_density = 1, clear_color = {0.3, 0.2, 0.1, 1}}
	testing.expect_value(t, vk_backend_render(&surfaces[0], &parent_frame, &fonts, false, false), Render_Result.Presented)
	vk_backend_shutdown(&surfaces[0])
	testing.expect(t, wb.dcomp_devices == nil, "last presenter must release its shared composition device")
}
