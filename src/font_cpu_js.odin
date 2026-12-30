#+build js
package sati

import "core:math"
import "core:mem"
import "core:unicode/utf8"
import render "renderer"

// Web/WASM Browser-Backed Typography Backend.
// Uses the browser's native Canvas2D / FontFace engine for crisp, zero-bloat
// shaping & glyph rasterization (supporting full system fonts, CJK/Arabic/Hebrew,
// color emoji, and custom `#load` TTF bytes registered via `FontFace`), while
// caching every rasterized glyph inside Sati's CPU_Renderer glyph cache.

Text_Backend :: struct {
	data:            rawptr,
	shape_run:       proc(data: rawptr, fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16, density, spacing: f32,
	                      value: string, allocator: mem.Allocator, positions: bool, editable: ^Text_Run_Buffer,
	                      right_to_left: bool) -> (Text_Run, bool),
	rasterize_glyph: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool),
	evict_font:      proc(data: rawptr, font: Font),
	shutdown:        proc(data: rawptr),
}

foreign import sati_web_font "sati_web"

@(private)
foreign sati_web_font {
	@(link_name = "font_register_data")
	js_font_register_data :: proc "contextless" (font_id: u32, data: rawptr, data_len: i32) -> i32 ---
	@(link_name = "font_measure_glyph")
	js_font_measure_glyph :: proc "contextless" (font_id: u32, codepoint: u32, pixel_size: u32, out_metrics: [^]f32) ---
	@(link_name = "font_rasterize_glyph")
	js_font_rasterize_glyph :: proc "contextless" (font_id: u32, codepoint: u32, pixel_size: u32, out_buf: rawptr, buf_cap: i32, out_meta: [^]i32) -> i32 ---
}

@(private)
CPU_Font_Cache :: struct {
	registered: map[Font]bool,
}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {
	if state == nil {return}
	delete_key(&state.cpu_ft_cache.registered, font)
}

@(private)
cpu_font_cache_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	delete(state.cpu_ft_cache.registered)
	state.cpu_ft_cache = {}
}

@(private)
web_text_backend :: proc(fonts: ^Fonts) -> Text_Backend {
	return {
		data            = fonts,
		shape_run       = web_shape_run,
		rasterize_glyph = web_rasterize_glyph,
		evict_font      = proc(data: rawptr, font: Font) {cpu_font_cache_evict(cast(^Fonts)data, font)},
		shutdown        = proc(data: rawptr) {cpu_font_cache_shutdown(cast(^Fonts)data)},
	}
}

@(private)
cpu_glyph_rasterizer :: proc(fonts: ^Fonts) -> render.Glyph_Rasterizer {
	return {fonts, web_rasterize_glyph}
}

@(private = "file")
web_ensure_font_registered :: proc(fonts: ^Fonts, entry: ^Font_Entry) {
	if fonts == nil || entry == nil || len(entry.memory_bytes) == 0 {return}
	if fonts.cpu_ft_cache.registered[entry.handle] {return}
	if cap(fonts.cpu_ft_cache.registered) == 0 {
		alloc := fonts.fonts.allocator
		if alloc.procedure == nil {alloc = context.allocator}
		fonts.cpu_ft_cache.registered = make(map[Font]bool, 8, alloc)
	}
	_ = js_font_register_data(u32(entry.handle), raw_data(entry.memory_bytes), i32(len(entry.memory_bytes)))
	fonts.cpu_ft_cache.registered[entry.handle] = true
}

@(private = "file")
web_shape_run :: proc(
	_: rawptr,
	fonts: ^Fonts,
	entry: ^Font_Entry,
	pixel_size: u16,
	density, spacing: f32,
	value: string,
	allocator: mem.Allocator,
	positions: bool,
	editable: ^Text_Run_Buffer,
	right_to_left: bool,
) -> (Text_Run, bool) {
	if fonts == nil || pixel_size == 0 {return {}, false}
	font_handle := entry != nil ? entry.handle : DEFAULT_FONT
	if entry != nil {web_ensure_font_registered(fonts, entry)}

	d := density > 0 ? density : f32(1)
	ascent_px := f32(pixel_size) * 0.82
	height_px := f32(pixel_size) * 1.2
	run := Text_Run{
		height = height_px / d,
		ascent = ascent_px / d,
	}
	if len(value) == 0 {return run, true}

	glyphs_dyn: [dynamic]Text_Glyph
	if positions {
		if editable != nil {
			clear(&editable.glyphs)
		} else {
			glyphs_dyn.allocator = allocator
		}
	}
	if editable != nil {
		clear(&editable.clusters)
		clear(&editable.visual_order)
	}

	has_bidi := bidi_has_rtl(value)
	runs_slice: []Bidi_Run
	single_run := [1]Bidi_Run{{start = 0, end = len(value), rtl = right_to_left}}
	if has_bidi {
		runs_slice = bidi_resolve_visual_runs(value, right_to_left, context.temp_allocator)
	} else {
		runs_slice = single_run[:]
	}

	pen_x_px: f32 = 0
	for br in runs_slice {
		sub := value[br.start:br.end]
		// Decode runes of this run; reverse visual order if RTL.
		R_Item :: struct {r: rune, byte_start, byte_end: int}
		ritems := make([dynamic]R_Item, 0, len(sub), context.temp_allocator)
		idx := 0
		for idx < len(sub) {
			r, sz := utf8.decode_rune_in_string(sub[idx:])
			if sz <= 0 {sz = 1}
			append(&ritems, R_Item{r = r, byte_start = br.start + idx, byte_end = br.start + idx + sz})
			idx += sz
		}
		if br.rtl && len(ritems) > 1 {
			lo, hi := 0, len(ritems) - 1
			for lo < hi {
				ritems[lo], ritems[hi] = ritems[hi], ritems[lo]
				lo += 1
				hi -= 1
			}
		}

		for item, ri in ritems {
			metrics: [5]f32 // [advance_px, left_px, top_px, width_px, height_px]
			is_tab := item.r == '\t'
			if is_tab {
				js_font_measure_glyph(u32(font_handle), u32(' '), u32(pixel_size), raw_data(&metrics))
				metrics[0] *= 4.0
			} else {
				js_font_measure_glyph(u32(font_handle), u32(item.r), u32(pixel_size), raw_data(&metrics))
			}
			adv_px := metrics[0] > 0 ? metrics[0] : f32(pixel_size) * 0.55
			if positions && !is_tab && item.r > ' ' && metrics[3] > 0 && metrics[4] > 0 {
				gx := (math.round(pen_x_px) + metrics[1]) / d
				gy := (math.round(ascent_px) - metrics[2]) / d
				tg := Text_Glyph{
					key         = {font = font_handle, index = u32(item.r), pixel_size = pixel_size},
					text_offset = i32(item.byte_start),
					source      = {0, 0, metrics[3], metrics[4]},
					bounds      = {gx, gy, metrics[3] / d, metrics[4] / d},
				}
				if editable != nil {append(&editable.glyphs, tg)} else {append(&glyphs_dyn, tg)}
			}
			if editable != nil {
				vis_idx := len(editable.clusters)
				append(&editable.clusters, Text_Cluster{
					first        = item.byte_start,
					last         = item.byte_end,
					visual_index = vis_idx,
					left         = pen_x_px / d,
					right        = (pen_x_px + adv_px) / d,
					rtl          = br.rtl,
				})
				append(&editable.visual_order, vis_idx)
			}
			pen_x_px += adv_px
			if ri + 1 < len(ritems) {pen_x_px += spacing * d}
		}
	}

	run.width = pen_x_px / d
	if positions {
		run.glyphs = editable != nil ? editable.glyphs[:] : glyphs_dyn[:]
	}
	if editable != nil && len(editable.clusters) > 0 {
		if (right_to_left || has_bidi) && len(editable.clusters) > 1 {
			for a in 0 ..< len(editable.clusters) {
				for b := a + 1; b < len(editable.clusters); b += 1 {
					if editable.clusters[b].first < editable.clusters[a].first {
						editable.clusters[a], editable.clusters[b] = editable.clusters[b], editable.clusters[a]
					}
				}
			}
			for cl, log_i in editable.clusters {
				if cl.visual_index >= 0 && cl.visual_index < len(editable.visual_order) {
					editable.visual_order[cl.visual_index] = log_i
				}
			}
		}
		run.clusters = editable.clusters[:]
		run.visual_order = editable.visual_order[:]
	}
	return run, true
}

@(private = "file")
web_rasterize_glyph :: proc(_: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool) {
	if pixels == nil || key.pixel_size == 0 || key.index == 0 {return {}, false}
	// Reserve generous scratch buffer for glyph bitmap (RGBA or A8).
	max_dim := max(int(key.pixel_size) * 2, 64)
	cap_bytes := max_dim * max_dim * 4
	if len(pixels) < cap_bytes {
		if resize(pixels, cap_bytes) != nil {return {}, false}
	}
	meta: [3]i32 // [width, height, is_color]
	written := js_font_rasterize_glyph(u32(key.font), key.index, u32(key.pixel_size), raw_data(pixels^), i32(len(pixels)), raw_data(&meta))
	if written <= 0 || meta[0] <= 0 || meta[1] <= 0 {return {}, false}
	return render.Glyph_Bitmap{
		pixels = pixels[:written],
		width  = int(meta[0]),
		height = int(meta[1]),
		color  = meta[2] != 0,
	}, true
}
