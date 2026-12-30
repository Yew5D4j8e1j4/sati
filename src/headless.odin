package sati

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import plat "platform"
import render "renderer"

// ============================================================================
// First-Class Headless Surface, Renderer & Input Harness
// ============================================================================
// Headless contexts run the EXACT SAME pipeline as native windows:
//   begin_frame -> build_ui -> layout -> prepaint -> build_paint_frame -> render
// backed by a real persistent offscreen framebuffer (CPU dirty-tile rasterizer
// or Vulkan compute offscreen when `Headless_Options.gpu != .CPU`), real builtin
// font shaping, and uniform sRGB image decoding.

@(private)
Headless_Surface :: struct {
	allocator:        mem.Allocator,
	argb:             [dynamic]u32, // Persistent premultiplied 0xAARRGGBB buffer (preserves dirty tiles & scroll blits)
	rgba:             [dynamic]u8,  // RGBA8 readback buffer synced on demand
	width:            int,
	height:           int,
	present_revision: u64,
	rgba_revision:    u64,
	vk_active:        bool,
	vk_images:        render.Image_Resolver,
}

@(private)
headless_surface_init :: proc(s: ^Headless_Surface, allocator: mem.Allocator) {
	s^ = {allocator = allocator}
	s.argb.allocator = allocator
	s.rgba.allocator = allocator
}

@(private)
headless_surface_presenter :: proc(s: ^Headless_Surface) -> plat.Surface_Presenter {
	return {
		data           = s,
		ready          = headless_presenter_ready,
		acquire_target = headless_presenter_acquire,
		present_target = headless_presenter_present,
		commit_noop    = headless_presenter_commit_noop,
		destroy        = headless_presenter_destroy,
	}
}

@(private = "file")
headless_presenter_ready :: proc(_: rawptr) -> bool {
	return true
}

@(private = "file")
headless_presenter_acquire :: proc(
	data: rawptr,
	width, height: int,
) -> (buf: plat.Pixel_Buffer, front: plat.Pixel_Buffer, slot_dirty: []plat.Damage_Rect, full_paint: bool, ok: bool) {
	s := cast(^Headless_Surface)data
	if s == nil || width <= 0 || height <= 0 {return {}, {}, nil, false, false}
	needed := width * height
	resized := s.width != width || s.height != height || len(s.argb) != needed
	if resized {
		if resize(&s.argb, needed) != nil {return {}, {}, nil, false, false}
		mem.zero_slice(s.argb[:])
		s.width = width
		s.height = height
	}
	buf = {
		pixels = s.argb[:needed],
		width  = width,
		height = height,
		stride = width,
	}
	return buf, buf, nil, resized, true
}

@(private = "file")
headless_presenter_present :: proc(
	data: rawptr,
	_: plat.Pixel_Buffer,
	_: []plat.Damage_Rect,
	_: bool,
) -> plat.Presenter_Result {
	s := cast(^Headless_Surface)data
	if s == nil {return .Failed}
	s.present_revision += 1
	return .Presented
}

@(private = "file")
headless_presenter_commit_noop :: proc(_: rawptr) {}

@(private = "file")
headless_presenter_destroy :: proc(data: rawptr) {
	s := cast(^Headless_Surface)data
	if s == nil {return}
	delete(s.argb)
	delete(s.rgba)
	s^ = {}
}

// Optional offscreen Vulkan headless backend (when Headless_Options.gpu != .CPU).
when ODIN_OS == .Linux || ODIN_OS == .Windows {
	@(private)
	headless_init_vk_backend :: proc(state: ^State, gpu: GPU_Preference) -> bool {
		if state == nil {return false}
		pref: render.VK_GPU_Preference = .Default
		switch gpu {
		case .Default:    pref = .Default
		case .Integrated: pref = .Integrated
		case .Discrete:   pref = .Discrete
		case .CPU:        return false
		}
		if !render.vk_painter_init(&state.vk_surface.vk, pref, state.native_transparent, state.allocator) {
			return false
		}
		state.headless_surface.vk_active = true
		state.headless_surface.vk_images = {&state.images, image_resolve_cpu}
		state.using_cpu_backend = false
		state.render_backend = {
			data             = state,
			render           = headless_vk_render,
			set_present_mode = proc(_: rawptr, _: Frame_Mode, _: bool) -> bool {return true},
			ensure_ready     = proc(_: rawptr) -> (bool, bool) {return true, false},
			trim_memory      = proc(data: rawptr, fonts: ^Fonts) {
				st := cast(^State)data
				if st != nil {font_runs_prune(fonts, release_all = true)}
			},
			shutdown = proc(data: rawptr) {
				st := cast(^State)data
				if st == nil {return}
				render.vk_painter_destroy(&st.vk_surface.vk)
				headless_presenter_destroy(&st.headless_surface)
			},
		}
		return true
	}

	@(private = "file")
	headless_vk_render :: proc(
		data: rawptr,
		paint_frame: ^render.Paint_Frame,
		fonts: ^Fonts,
		_: bool,
		_: bool,
	) -> Render_Result {
		state := cast(^State)data
		if state == nil || paint_frame == nil {return .Failed}
		s := &state.headless_surface
		scale := paint_frame.pixel_density > 0 ? paint_frame.pixel_density : f32(1)
		w := int(max(math.round(paint_frame.viewport.x * scale), 1))
		h := int(max(math.round(paint_frame.viewport.y * scale), 1))
		if resize(&s.rgba, w * h * 4) != nil {return .Failed}
		s.width = w
		s.height = h
		if !render.vk_render_to_pixels(&state.vk_surface.vk, paint_frame, cpu_glyph_rasterizer(fonts), s.vk_images, s.rgba[:]) {
			return .Failed
		}
		s.present_revision += 1
		s.rgba_revision = s.present_revision
		return .Presented
	}
}

// Return the already-rendered RGBA8 framebuffer from the last `end_frame()`.
// Zero re-rendering; converts ARGB32 -> RGBA8 lazily only when a new frame was presented.
headless_pixels :: proc(ctx: ^Context = nil) -> (rgba: []u8, width, height: u32, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return nil, 0, 0, false}
	s := &state.headless_surface
	if s.width <= 0 || s.height <= 0 {return nil, 0, 0, false}
	if !s.vk_active {
		needed := s.width * s.height * 4
		if len(s.argb) < s.width * s.height {return nil, 0, 0, false}
		if s.rgba_revision != s.present_revision || len(s.rgba) != needed {
			if resize(&s.rgba, needed) != nil {return nil, 0, 0, false}
			for px, i in s.argb[:s.width * s.height] {
				off := i * 4
				s.rgba[off + 0] = u8((px >> 16) & 0xFF)
				s.rgba[off + 1] = u8((px >> 8) & 0xFF)
				s.rgba[off + 2] = u8(px & 0xFF)
				s.rgba[off + 3] = u8((px >> 24) & 0xFF)
			}
			s.rgba_revision = s.present_revision
		}
	}
	return s.rgba[:], u32(s.width), u32(s.height), true
}

// Read the RGBA8 pixel at device pixel `(x, y)` from the last rendered headless frame.
headless_pixel_at :: proc(x, y: int, ctx: ^Context = nil) -> (rgba: [4]u8, ok: bool) {
	pix, w, h, pok := headless_pixels(ctx)
	if !pok || x < 0 || y < 0 || x >= int(w) || y >= int(h) {return {}, false}
	off := (y * int(w) + x) * 4
	return {pix[off + 0], pix[off + 1], pix[off + 2], pix[off + 3]}, true
}

// Dump the last rendered headless framebuffer to a binary PPM (P6) image file for visual inspection.
headless_save_ppm :: proc(path: string, ctx: ^Context = nil) -> bool {
	pix, w, h, ok := headless_pixels(ctx)
	if !ok || w == 0 || h == 0 {return false}
	hdr := fmt.tprintf("P6\n%d %d\n255\n", w, h)
	rgb := make([]u8, len(hdr) + int(w) * int(h) * 3, context.temp_allocator)
	copy(rgb[:len(hdr)], transmute([]u8)hdr)
	dst := len(hdr)
	for i := 0; i < int(w) * int(h); i += 1 {
		rgb[dst + 0] = pix[i * 4 + 0]
		rgb[dst + 1] = pix[i * 4 + 1]
		rgb[dst + 2] = pix[i * 4 + 2]
		dst += 3
	}
	return os.write_entire_file(path, rgb) == nil
}

// Advance virtual time by `dt_seconds` and execute one complete headless frame
// (`begin_frame` -> `build_ui` -> `end_frame` including layout, paint, and render).
headless_step :: proc(build_ui: proc(ctx: ^Context), dt_seconds: f32 = 1.0 / 60.0, ctx: ^Context = nil) -> bool {
	if dt_seconds > 0 {advance_time(dt_seconds, ctx)}
	if !begin_frame(ctx) {return false}
	if build_ui != nil {build_ui(ctx)}
	return end_frame(ctx)
}

// Clean first-class headless input injection helpers.
headless_pointer_move :: proc(pos: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = pos, timestamp_ns = state.headless_time_ns})
}

headless_pointer_down :: proc(pos: [2]f32, button: Mouse_Button = .Left, clicks: u8 = 1, mods: Modifiers = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = pos, timestamp_ns = state.headless_time_ns})
	input_push(&state.interaction, {kind = .Pointer_Down, button = button, position = pos, click_count = max(clicks, 1), modifiers = mods, timestamp_ns = state.headless_time_ns})
}

headless_pointer_up :: proc(pos: [2]f32, button: Mouse_Button = .Left, clicks: u8 = 1, mods: Modifiers = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Pointer_Move, position = pos, timestamp_ns = state.headless_time_ns})
	input_push(&state.interaction, {kind = .Pointer_Up, button = button, position = pos, click_count = max(clicks, 1), modifiers = mods, timestamp_ns = state.headless_time_ns})
}

headless_click :: proc(pos: [2]f32, build_ui: proc(ctx: ^Context), ctx: ^Context = nil) -> bool {
	headless_pointer_down(pos, .Left, 1, {}, ctx)
	if !headless_step(build_ui, 0.016, ctx) {return false}
	headless_pointer_up(pos, .Left, 1, {}, ctx)
	return headless_step(build_ui, 0.016, ctx)
}

headless_wheel :: proc(pos, delta: [2]f32, mods: Modifiers = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Wheel, position = pos, wheel_delta = delta, modifiers = mods, timestamp_ns = state.headless_time_ns})
}

headless_key_down :: proc(key: Key, mods: Modifiers = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Key_Down, key = key, modifiers = mods, timestamp_ns = state.headless_time_ns})
}

headless_key_up :: proc(key: Key, mods: Modifiers = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Key_Up, key = key, modifiers = mods, timestamp_ns = state.headless_time_ns})
}

headless_text :: proc(str: string, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push_text(&state.interaction, str, {}, 0, 0, state.headless_time_ns)
}

headless_touch_down :: proc(finger_id: u64, pos: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Touch_Down, pointer_id = finger_id, position = pos, timestamp_ns = state.headless_time_ns})
}

headless_touch_move :: proc(finger_id: u64, pos: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Touch_Move, pointer_id = finger_id, position = pos, timestamp_ns = state.headless_time_ns})
}

headless_touch_up :: proc(finger_id: u64, pos: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Touch_Up, pointer_id = finger_id, position = pos, timestamp_ns = state.headless_time_ns})
}

headless_pinch :: proc(pos: [2]f32, scale: f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	input_push(&state.interaction, {kind = .Pinch, position = pos, pinch_scale = scale, timestamp_ns = state.headless_time_ns})
}
