#+private
package sati

import "core:mem"
import "core:time"
import plat "platform"
import render "renderer"

CPU_Backend_Surface :: struct {
	cpu:                   render.CPU_Renderer,
	presenter:             plat.Surface_Presenter,
	images:                render.Image_Resolver,
	expose_commit_pending: bool,
	offscreen_pixels:      [dynamic]u32,
	offscreen_w:           int,
	offscreen_h:           int,
	slot_clips_scratch:    [dynamic]render.Clip,
	repair_clips_scratch:  [dynamic]render.Clip,
	scroll_clips_scratch:  [dynamic]render.Clip,
	plat_damage_scratch:   [dynamic]plat.Damage_Rect,
	last_dirty_hash_us:    f64,
	last_acquire_us:       f64,
	last_raster_us:        f64,
	last_present_us:       f64,
	last_damage_pct:       f64,
	last_paint_clip_pct:   f64,
	last_full_paint:        bool,
	last_output:           CPU_Frame_Output,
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
	surface.slot_clips_scratch.allocator = allocator
	surface.repair_clips_scratch.allocator = allocator
	surface.scroll_clips_scratch.allocator = allocator
	surface.plat_damage_scratch.allocator = allocator
	return true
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

cpu_backend_render :: proc(
	data: rawptr,
	paint_frame: ^render.Paint_Frame,
	fonts: ^Fonts,
	reveal_window: bool,
	_: bool,
) -> Render_Result {
	surface := cast(^CPU_Backend_Surface)data
	if surface == nil || paint_frame == nil || surface.presenter.acquire_target == nil {return .Failed}
	surface.last_output = .None
	surface.last_dirty_hash_us = 0
	surface.last_acquire_us = 0
	surface.last_raster_us = 0
	surface.last_present_us = 0
	surface.last_damage_pct = 0
	surface.last_paint_clip_pct = 0
	surface.last_full_paint = false

	scale := paint_frame.pixel_density > 0 ? paint_frame.pixel_density : 1.0
	w := int(paint_frame.viewport.x * scale + 0.5)
	h := int(paint_frame.viewport.y * scale + 0.5)
	if w <= 0 || h <= 0 {return .Skipped_Transient}

	prev_tiles_valid := surface.cpu.tiles_valid && surface.cpu.tile_w == w && surface.cpu.tile_h == h
	t_hash := time.tick_now()
	damage_clips, has_damage := render.cpu_compute_dirty_rects(&surface.cpu, paint_frame, w, h)
	surface.last_dirty_hash_us = f64(time.tick_since(t_hash)) / 1000.0
	if !has_damage && !reveal_window {
		surface.last_output = .No_Damage
		if surface.expose_commit_pending {
			surface.expose_commit_pending = false
			if surface.presenter.commit_noop != nil {
				surface.presenter.commit_noop(surface.presenter.data)
				surface.last_output = .Progress_Commit
			}
		}
		return .Presented
	}
	surface.expose_commit_pending = false
	full_rect := [1]render.Clip{{0, 0, w, h}}
	if reveal_window && !has_damage {
		damage_clips = full_rect[:]
	}
	total_px := f64(w * h)
	dmg_px: f64
	for rc in damage_clips {
		dmg_px += f64(max(0, rc.right - rc.left) * max(0, rc.bottom - rc.top))
	}
	surface.last_damage_pct = total_px > 0 ? (dmg_px * 100.0 / total_px) : 0

	if surface.presenter.ready != nil && !surface.presenter.ready(surface.presenter.data) {return .Swapchain_Busy}
	t_acq := time.tick_now()
	buf, front, slot_dirty_dmg, full_paint, ok := surface.presenter.acquire_target(surface.presenter.data, w, h)
	surface.last_acquire_us = f64(time.tick_since(t_acq)) / 1000.0
	surface.last_full_paint = full_paint
	if !ok {
		render.cpu_invalidate_tiles(&surface.cpu)
		if surface.presenter.ready != nil {return .Failed}
		return .Swapchain_Busy
	}

	target := render.Target{pixels = buf.pixels, width = buf.width, height = buf.height, stride = buf.stride}
	glyphs := cpu_glyph_rasterizer(fonts)
	paint_clips := full_paint ? full_rect[:] : damage_clips

	// QBackingStore::scroll parity: shift preserved scroll pixels from front buffer and
	// subtract the preserved rect from paint_clips so only newly exposed strips rasterize.
	did_scroll_blit := false
	t_rast := time.tick_now()
	if !full_paint && prev_tiles_valid && len(front.pixels) > 0 && paint_frame.scroll_blit.active {
		if pres, dx, dy, sb_ok := render.scroll_blit_pixel_bounds(paint_frame, w, h); sb_ok {
			pres_clip := [1]render.Clip{{pres[0], pres[1], pres[2], pres[3]}}
			front_target := render.Target{pixels = front.pixels, width = front.width, height = front.height, stride = front.stride}
			render.cpu_scroll_blit_rect(target, front_target, pres_clip[0], dx, dy)
			render.cpu_subtract_rects(paint_clips, pres_clip[:], w, h, &surface.scroll_clips_scratch)
			paint_clips = surface.scroll_clips_scratch[:]
			did_scroll_blit = true
		}
	}

	clip_px: f64
	for rc in paint_clips {
		clip_px += f64(max(0, rc.right - rc.left) * max(0, rc.bottom - rc.top))
	}
	surface.last_paint_clip_pct = total_px > 0 ? (clip_px * 100.0 / total_px) : 0

	if len(paint_clips) > 0 {
		if !render.cpu_render_frame_rects(&surface.cpu, target, paint_frame, paint_clips, glyphs, surface.images) {
			render.cpu_invalidate_tiles(&surface.cpu)
			return .Failed
		}
	}
	// Qt QWaylandShmBackingStore::finalizeBackBuffer parity:
	// copy unchanged stale pixels from the front buffer instead of re-rasterizing them.
	if !full_paint && len(front.pixels) > 0 && len(slot_dirty_dmg) > 0 {
		clear(&surface.slot_clips_scratch)
		for sd in slot_dirty_dmg {
			append(&surface.slot_clips_scratch, render.Clip{sd.left, sd.top, sd.right, sd.bottom})
		}
		covered_clips := did_scroll_blit ? damage_clips : paint_clips
		render.cpu_subtract_rects(surface.slot_clips_scratch[:], covered_clips, w, h, &surface.repair_clips_scratch)
		if len(surface.repair_clips_scratch) > 0 {
			front_target := render.Target{pixels = front.pixels, width = front.width, height = front.height, stride = front.stride}
			render.cpu_copy_rects(target, front_target, surface.repair_clips_scratch[:])
		}
	}
	surface.last_raster_us = f64(time.tick_since(t_rast)) / 1000.0
	if surface.presenter.present_target != nil {
		t_pres := time.tick_now()
		clear(&surface.plat_damage_scratch)
		for rc in damage_clips {
			append(&surface.plat_damage_scratch, plat.Damage_Rect{rc.left, rc.top, rc.right, rc.bottom})
		}
		pres_res := surface.presenter.present_target(surface.presenter.data, buf, surface.plat_damage_scratch[:], reveal_window)
		surface.last_present_us = f64(time.tick_since(t_pres)) / 1000.0
		switch pres_res {
		case .Presented:
			surface.last_output = .Pixels
			return .Presented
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
	delete(surface.slot_clips_scratch)
	delete(surface.repair_clips_scratch)
	delete(surface.scroll_clips_scratch)
	delete(surface.plat_damage_scratch)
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

	prev_tiles_valid := !force_uncached && !resized && surface.cpu.tiles_valid && surface.cpu.tile_w == w && surface.cpu.tile_h == h
	t0 := time.tick_now()
	damage_clips, has_damage := render.cpu_compute_dirty_rects(&surface.cpu, paint_frame, w, h)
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
	full_clip := [1]render.Clip{{0, 0, w, h}}
	paint_clips := (force_uncached || resized) ? full_clip[:] : damage_clips

	t1 := time.tick_now()
	target := render.Target{pixels = surface.offscreen_pixels[:w * h], width = w, height = h, stride = w}
	if prev_tiles_valid && paint_frame.scroll_blit.active {
		if pres, dx, dy, sb_ok := render.scroll_blit_pixel_bounds(paint_frame, w, h); sb_ok {
			pres_clip := [1]render.Clip{{pres[0], pres[1], pres[2], pres[3]}}
			render.cpu_scroll_blit_rect(target, target, pres_clip[0], dx, dy)
			render.cpu_subtract_rects(paint_clips, pres_clip[:], w, h, &surface.scroll_clips_scratch)
			paint_clips = surface.scroll_clips_scratch[:]
		}
	}

	painted: u32
	for pc in paint_clips {
		pcols := max(0, (pc.right - pc.left + render.CPU_TILE_SIZE - 1) / render.CPU_TILE_SIZE)
		prows := max(0, (pc.bottom - pc.top + render.CPU_TILE_SIZE - 1) / render.CPU_TILE_SIZE)
		painted += u32(pcols * prows)
	}
	painted = min(total_tiles, painted)
	stats.tiles_painted = painted
	stats.tiles_cached = total_tiles - painted
	stats.cache_hit_ratio = total_tiles > 0 ? f32(stats.tiles_cached) / f32(total_tiles) : 0

	glyphs := cpu_glyph_rasterizer(fonts)
	ok = len(paint_clips) == 0 || render.cpu_render_frame_rects(&surface.cpu, target, paint_frame, paint_clips, glyphs, surface.images)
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

rasterize_renderer_glyph :: proc(data: rawptr, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool) {
	return font_rasterize(cast(^Fonts)data, key, pixels)
}

when ODIN_OS == .Windows {
	VK_Backend_Surface :: struct {
		vk:              render.VK_Painter,
		dcomp_presenter: plat.Win32_DComp_Presenter,
		images:          render.Image_Resolver,
	}
} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
	VK_Backend_Surface :: struct {
		vk:     render.VK_Painter,
		swap:   render.VK_Android_Swapchain,
		images: render.Image_Resolver,
	}
} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	VK_Backend_Surface :: struct {
		vk:        render.VK_Painter,
		presenter: plat.DMABUF_Presenter,
		images:    render.Image_Resolver,
	}
}

when ODIN_OS == .Linux || ODIN_OS == .Windows {

	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		init_vk_presenter_backend :: proc(
			surface: ^VK_Backend_Surface,
			presenter: plat.DMABUF_Presenter,
			pref: GPU_Preference,
			transparent: bool,
			images: ^Images,
			allocator: mem.Allocator,
		) -> bool {
			if surface == nil || presenter.import_buffer == nil {return false}
			vk_pref: render.VK_GPU_Preference = .Default
			#partial switch pref {
			case .Integrated: vk_pref = .Integrated
			case .Discrete:   vk_pref = .Discrete
			}
			surface^ = {
				presenter = presenter,
				images    = {images, image_resolve_cpu},
			}
			if !render.vk_painter_init(&surface.vk, vk_pref, transparent, allocator) ||
			   !render.vk_dmabuf_init_readiness(&surface.vk, presenter) {
				render.vk_painter_destroy(&surface.vk)
				surface^ = {}
				return false
			}
			return true
		}
	}

	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
		init_vk_android_backend :: proc(
			surface: ^VK_Backend_Surface,
			pref: GPU_Preference,
			transparent: bool,
			images: ^Images,
			allocator: mem.Allocator,
		) -> bool {
			if surface == nil {return false}
			vk_pref: render.VK_GPU_Preference = .Default
			#partial switch pref {
			case .Integrated: vk_pref = .Integrated
			case .Discrete:   vk_pref = .Discrete
			}
			surface^ = {
				images = {images, image_resolve_cpu},
			}
			if !render.vk_painter_init(&surface.vk, vk_pref, transparent, allocator) {
				surface^ = {}
				return false
			}
			return true
		}
	}

	when ODIN_OS == .Windows {
		init_vk_win32_dcomp_backend :: proc(
			surface: ^VK_Backend_Surface,
			backend_data: rawptr,
			handle: plat.Window_Handle,
			pref: GPU_Preference,
			transparent: bool,
			images: ^Images,
			allocator: mem.Allocator,
		) -> bool {
			if surface == nil {return false}
			vk_pref: render.VK_GPU_Preference = .Default
			#partial switch pref {
			case .Integrated: vk_pref = .Integrated
			case .Discrete:   vk_pref = .Discrete
			}
			surface^ = {
				images = {images, image_resolve_cpu},
			}
			if !render.vk_painter_init(&surface.vk, vk_pref, transparent, allocator) {
				surface^ = {}
				return false
			}
			if !surface.vk.shared.dev.has_win32_ext_mem {
				render.vk_painter_destroy(&surface.vk)
				surface^ = {}
				return false
			}
			dcomp_pres, dok := plat.win32_create_dcomp_presenter(
				backend_data,
				handle,
				surface.vk.shared.dev.device_luid,
				surface.vk.shared.dev.device_luid_valid,
				transparent,
				allocator,
			)
			if !dok {
				render.vk_painter_destroy(&surface.vk)
				surface^ = {}
				return false
			}
			surface.dcomp_presenter = dcomp_pres
			return true
		}
	}

	vk_render_backend :: proc(surface: ^VK_Backend_Surface) -> Render_Backend {
		return {
			data             = surface,
			render           = vk_backend_render,
			set_present_mode = vk_backend_set_present_mode,
			ensure_ready     = vk_backend_ensure_ready,
			trim_memory      = vk_backend_trim_memory,
			shutdown         = vk_backend_shutdown,
		}
	}

	vk_backend_render :: proc(
		data: rawptr,
		paint_frame: ^render.Paint_Frame,
		fonts: ^Fonts,
		reveal_window: bool,
		_: bool,
	) -> Render_Result {
		surface := cast(^VK_Backend_Surface)data
		if surface == nil || paint_frame == nil {return .Failed}
		glyphs := cpu_glyph_rasterizer(fonts)
		when ODIN_OS == .Windows {
			return render.vk_render_win32_dcomp(&surface.vk, paint_frame, glyphs, surface.images, surface.dcomp_presenter, reveal_window)
		} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
			return render.vk_render_android(&surface.vk, &surface.swap, paint_frame, glyphs, surface.images)
		} else {
			return render.vk_render_dmabuf(&surface.vk, paint_frame, glyphs, surface.images, surface.presenter, reveal_window)
		}
	}

	vk_backend_set_present_mode :: proc(data: rawptr, frame_mode: Frame_Mode, capped: bool) -> bool {
		return true
	}

	vk_backend_ensure_ready :: proc(data: rawptr) -> (ready: bool, recovered: bool) {
		surface := cast(^VK_Backend_Surface)data
		return surface != nil && surface.vk.ready, false
	}

	vk_backend_trim_memory :: proc(data: rawptr, fonts: ^Fonts) {
		if fonts != nil {font_runs_prune(fonts, release_all = true)}
	}

	vk_backend_shutdown :: proc(data: rawptr) {
		surface := cast(^VK_Backend_Surface)data
		if surface == nil {return}
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
			render.vk_android_swapchain_destroy(&surface.vk, &surface.swap)
		}
		render.vk_painter_destroy(&surface.vk)
		when ODIN_OS == .Windows {
			if surface.dcomp_presenter.destroy != nil {
				surface.dcomp_presenter.destroy(surface.dcomp_presenter.data)
			}
		}
		surface^ = {}
	}

	vk_backend_render_to_rgba :: proc(
		surface: ^VK_Backend_Surface,
		paint_frame: ^render.Paint_Frame,
		fonts: ^Fonts,
		out_rgba: []u8,
	) -> bool {
		if surface == nil || paint_frame == nil {return false}
		glyphs := cpu_glyph_rasterizer(fonts)
		return render.vk_render_to_pixels(&surface.vk, paint_frame, glyphs, surface.images, out_rgba)
	}
} else {
	VK_Backend_Surface :: struct {}
}
