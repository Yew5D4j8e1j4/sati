#+private
package sati

import "core:mem"
import "core:time"
import plat "platform"
import render "renderer"
import SDL "../vendor/sdl3"

CPU_Backend_Surface :: struct {
	cpu:                   render.CPU_Renderer,
	presenter:             plat.Surface_Presenter,
	images:                render.Image_Resolver,
	expose_commit_pending: bool,
	offscreen_pixels:      [dynamic]u32,
	offscreen_w:           int,
	offscreen_h:           int,
}

// Backend-agnostic CPU surface initialization: accepts any plat.Surface_Presenter
// (native Wayland SHM, SDL3, Raylib Texture2D, or offscreen).
init_cpu_presenter_backend :: proc(
	surface: ^CPU_Backend_Surface,
	presenter: plat.Surface_Presenter,
	images: ^Images,
	allocator: mem.Allocator,
) -> bool {
	if surface == nil {return false}
	surface^ = {
		cpu       = render.cpu_init(allocator),
		presenter = presenter,
		images    = {images, image_resolve_cpu},
	}
	return true
}

init_cpu_window_backend :: proc(
	surface: ^CPU_Backend_Surface,
	window: ^SDL.Window,
	images: ^Images,
	transparent: bool,
	allocator: mem.Allocator,
) -> bool {
	if surface == nil || window == nil {return false}
	presenter, ok := plat.sdl_cpu_presenter_create(window, transparent, allocator)
	if !ok {return false}
	return init_cpu_presenter_backend(surface, presenter, images, allocator)
}

cpu_render_backend :: proc(surface: ^CPU_Backend_Surface) -> Render_Backend {
	return {
		data             = surface,
		render           = cpu_backend_render,
		set_present_mode = cpu_backend_set_present_mode,
		ensure_ready     = cpu_backend_ensure_ready,
		trim_memory      = cpu_backend_trim_memory,
		shutdown         = cpu_backend_shutdown,
	}
}

@(private)
union_clip :: proc(a, b: render.Clip) -> render.Clip {
	if a.left >= a.right || a.top >= a.bottom {return b}
	if b.left >= b.right || b.top >= b.bottom {return a}
	return {min(a.left, b.left), min(a.top, b.top), max(a.right, b.right), max(a.bottom, b.bottom)}
}

cpu_backend_render :: proc(
	data: rawptr,
	paint_frame: ^render.Paint_Frame,
	fonts: ^Fonts,
	reveal_window: bool,
) -> Render_Result {
	surface := cast(^CPU_Backend_Surface)data
	if surface == nil || paint_frame == nil || surface.presenter.acquire_target == nil {return .Failed}
	scale := paint_frame.pixel_density > 0 ? paint_frame.pixel_density : 1.0
	w := int(paint_frame.viewport.x * scale + 0.5)
	h := int(paint_frame.viewport.y * scale + 0.5)
	if w <= 0 || h <= 0 {return .Skipped_Transient}

	damage, has_damage := render.cpu_compute_dirty_rect(&surface.cpu, paint_frame, w, h)
	if !has_damage && !reveal_window {
		if surface.expose_commit_pending {
			surface.expose_commit_pending = false
			if surface.presenter.commit_noop != nil {surface.presenter.commit_noop(surface.presenter.data)}
		}
		return .Presented
	}
	surface.expose_commit_pending = false
	if reveal_window && !has_damage {
		damage = {0, 0, w, h}
	}

	buf, slot_dirty_dmg, full_paint, ok := surface.presenter.acquire_target(surface.presenter.data, w, h)
	if !ok {
		render.cpu_invalidate_tiles(&surface.cpu)
		return .Swapchain_Busy
	}
	slot_dirty := render.Clip{slot_dirty_dmg.left, slot_dirty_dmg.top, slot_dirty_dmg.right, slot_dirty_dmg.bottom}
	paint_clip := full_paint ? render.Clip{0, 0, w, h} : union_clip(damage, slot_dirty)
	target := render.Target{pixels = buf.pixels, width = buf.width, height = buf.height, stride = buf.stride}
	glyphs := cpu_glyph_rasterizer(fonts)
	if !render.cpu_render_frame(&surface.cpu, target, paint_frame, glyphs, surface.images, paint_clip) {
		render.cpu_invalidate_tiles(&surface.cpu)
		return .Failed
	}
	if surface.presenter.present_target != nil {
		dmg := plat.Damage_Rect{damage.left, damage.top, damage.right, damage.bottom}
		switch surface.presenter.present_target(surface.presenter.data, buf, dmg, reveal_window) {
		case .Presented:         return .Presented
		case .Skipped_Transient: return .Skipped_Transient
		case .Busy:              return .Swapchain_Busy
		case .Failed:            return .Failed
		}
	}
	return .Presented
}

cpu_backend_set_present_mode :: proc(data: rawptr, frame_mode: Frame_Mode, capped: bool) -> bool {
	return true
}

cpu_backend_ensure_ready :: proc(data: rawptr) -> (ready: bool, recovered: bool) {
	return data != nil, false
}

cpu_backend_trim_memory :: proc(data: rawptr, fonts: ^Fonts) {
	if fonts != nil {font_runs_prune(fonts, release_all = true)}
}

cpu_backend_shutdown :: proc(data: rawptr) {
	surface := cast(^CPU_Backend_Surface)data
	if surface == nil {return}
	if surface.presenter.destroy != nil {surface.presenter.destroy(surface.presenter.data)}
	delete(surface.offscreen_pixels)
	render.cpu_destroy(&surface.cpu)
	surface^ = {}
}

cpu_backend_render_offscreen :: proc(
	surface: ^CPU_Backend_Surface,
	paint_frame: ^render.Paint_Frame,
	fonts: ^Fonts,
	force_uncached: bool,
) -> (stats: render.Painter_Stats, hash_us: f64, raster_us: f64, ok: bool) {
	if surface == nil || paint_frame == nil {return}
	scale := paint_frame.pixel_density > 0 ? paint_frame.pixel_density : 1.0
	w := int(paint_frame.viewport.x * scale + 0.5)
	h := int(paint_frame.viewport.y * scale + 0.5)
	if w <= 0 || h <= 0 {return}
	resized := surface.offscreen_w != w || surface.offscreen_h != h
	if resized {
		if resize(&surface.offscreen_pixels, w * h) != nil {return}
		surface.offscreen_w, surface.offscreen_h = w, h
		render.cpu_invalidate_tiles(&surface.cpu)
	}
	if force_uncached {
		render.cpu_invalidate_tiles(&surface.cpu)
	}
	cols := (w + render.CPU_TILE_SIZE - 1) / render.CPU_TILE_SIZE
	rows := (h + render.CPU_TILE_SIZE - 1) / render.CPU_TILE_SIZE
	total_tiles := u32(cols * rows)

	t0 := time.tick_now()
	damage, has_damage := render.cpu_compute_dirty_rect(&surface.cpu, paint_frame, w, h)
	hash_us = f64(time.tick_since(t0)) / 1000.0

	stats.tiles_total = total_tiles
	stats.commands_count = u32(len(paint_frame.commands))
	if !has_damage && !force_uncached && !resized {
		stats.tiles_painted = 0
		stats.tiles_cached = total_tiles
		stats.whole_frame_skipped = true
		stats.cache_hit_ratio = 1.0
		return stats, hash_us, 0, true
	}
	paint_clip := (force_uncached || resized) ? render.Clip{0, 0, w, h} : damage
	painted_cols := max(0, (paint_clip.right - paint_clip.left + render.CPU_TILE_SIZE - 1) / render.CPU_TILE_SIZE)
	painted_rows := max(0, (paint_clip.bottom - paint_clip.top + render.CPU_TILE_SIZE - 1) / render.CPU_TILE_SIZE)
	painted := min(total_tiles, u32(painted_cols * painted_rows))
	stats.tiles_painted = painted
	stats.tiles_cached = total_tiles - painted
	stats.cache_hit_ratio = total_tiles > 0 ? f32(stats.tiles_cached) / f32(total_tiles) : 0

	t1 := time.tick_now()
	target := render.Target{pixels = surface.offscreen_pixels[:w * h], width = w, height = h, stride = w}
	glyphs := cpu_glyph_rasterizer(fonts)
	ok = render.cpu_render_frame(&surface.cpu, target, paint_frame, glyphs, surface.images, paint_clip)
	raster_us = f64(time.tick_since(t1)) / 1000.0
	return stats, hash_us, raster_us, ok
}

cpu_backend_render_to_rgba :: proc(
	surface: ^CPU_Backend_Surface,
	paint_frame: ^render.Paint_Frame,
	fonts: ^Fonts,
	w_px, h_px: int,
	out_rgba: []u8,
) -> bool {
	if surface == nil || paint_frame == nil || w_px <= 0 || h_px <= 0 {return false}
	if len(out_rgba) < w_px * h_px * 4 {return false}
	buf, err := make([]u32, w_px * h_px, context.temp_allocator)
	if err != nil {return false}
	target := render.Target{pixels = buf, width = w_px, height = h_px, stride = w_px}
	glyphs := cpu_glyph_rasterizer(fonts)
	if !render.cpu_render_frame(&surface.cpu, target, paint_frame, glyphs, surface.images) {return false}
	for px, i in buf {
		off := i * 4
		out_rgba[off + 0] = u8((px >> 16) & 0xff)
		out_rgba[off + 1] = u8((px >> 8) & 0xff)
		out_rgba[off + 2] = u8(px & 0xff)
		out_rgba[off + 3] = u8((px >> 24) & 0xff)
	}
	return true
}

sdl_gpu_render_backend :: proc(renderer: ^render.Renderer) -> Render_Backend {
	return {
		data                 = renderer,
		render               = sdl_gpu_backend_render,
		set_present_mode     = sdl_gpu_backend_set_present_mode,
		wait_swapchain       = sdl_gpu_backend_wait_swapchain,
		set_frames_in_flight = sdl_gpu_backend_set_frames_in_flight,
		ensure_ready         = sdl_gpu_backend_ensure_ready,
		device_lost          = sdl_gpu_backend_device_lost,
		suspend_surface      = sdl_gpu_backend_suspend_surface,
		resume_surface       = sdl_gpu_backend_resume_surface,
		trim_memory          = sdl_gpu_backend_trim_memory,
		shutdown             = sdl_gpu_backend_shutdown,
	}
}

sdl_gpu_backend_render :: proc(
	data: rawptr,
	paint_frame: ^render.Paint_Frame,
	fonts: ^Fonts,
	reveal_window: bool,
) -> Render_Result {
	renderer := cast(^render.Renderer)data
	if renderer == nil {return .Failed}
	return render.gpu_render(renderer, paint_frame, {fonts, rasterize_renderer_glyph}, reveal_window)
}

sdl_gpu_backend_set_present_mode :: proc(data: rawptr, frame_mode: Frame_Mode, capped: bool) -> bool {
	renderer := cast(^render.Renderer)data
	if renderer == nil || !render.gpu_available(renderer) {return false}
	mode := SDL.GPUPresentMode.VSYNC
	if frame_mode == .Uncapped || capped {
		if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .IMMEDIATE) {
			mode = .IMMEDIATE
		} else if !capped {
			log_warning("Sati: uncapped presentation unavailable", "IMMEDIATE is unsupported", "keeping the current mode")
			return false
		}
	} else if frame_mode == .Adaptive || frame_mode == .LowLatency {
		if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .MAILBOX) {
			mode = .MAILBOX
		}
	}
	return render.gpu_present_mode_set(renderer, mode, frame_mode == .LowLatency && mode == .MAILBOX)
}

sdl_gpu_backend_wait_swapchain :: proc(data: rawptr) -> bool {
	renderer := cast(^render.Renderer)data
	return render.gpu_wait_swapchain(renderer)
}

sdl_gpu_backend_set_frames_in_flight :: proc(data: rawptr, frames: u32) -> bool {
	renderer := cast(^render.Renderer)data
	return render.gpu_set_frames_in_flight(renderer, frames)
}

sdl_gpu_backend_ensure_ready :: proc(data: rawptr) -> (ready: bool, recovered: bool) {
	renderer := cast(^render.Renderer)data
	if renderer == nil {return false, false}
	was_lost := renderer.gpu.device_lost
	if !render.ensure_gpu_device(renderer) {return false, false}
	return true, was_lost
}

sdl_gpu_backend_device_lost :: proc(data: rawptr) -> (lost: bool, retry_not_before_ns: u64) {
	renderer := cast(^render.Renderer)data
	if renderer == nil || !renderer.gpu.device_lost {return false, 0}
	return true, renderer.gpu_recovery_not_before_ms * 1_000_000
}

sdl_gpu_backend_suspend_surface :: proc(data: rawptr) {
	renderer := cast(^render.Renderer)data
	render.gpu_suspend_surface(renderer)
}

sdl_gpu_backend_resume_surface :: proc(data: rawptr) -> bool {
	renderer := cast(^render.Renderer)data
	return render.gpu_resume_surface(renderer)
}

sdl_gpu_backend_trim_memory :: proc(data: rawptr, fonts: ^Fonts) {
	renderer := cast(^render.Renderer)data
	trim_renderer_memory(renderer, fonts)
}

sdl_gpu_backend_shutdown :: proc(data: rawptr) {
	renderer := cast(^render.Renderer)data
	if renderer != nil {render.gpu_shutdown(renderer)}
}

rasterize_renderer_glyph :: proc(data: rawptr, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool) {
	return font_rasterize(cast(^Fonts)data, key, pixels)
}

trim_renderer_memory :: proc(gpu: ^render.Renderer, fonts: ^Fonts) {
	render.gpu_trim_memory(gpu)
	if fonts != nil {font_runs_prune(fonts, release_all = true)}
}
