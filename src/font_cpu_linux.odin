#+build linux
package sati

import "core:c"
import "core:math"
import "core:mem"
import "core:strings"
import render "renderer"

// Backend-agnostic text shaping & rasterization vtable.
Text_Backend :: struct {
	data:            rawptr,
	shape_run:       proc(data: rawptr, fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16, density, spacing: f32,
	                      value: string, allocator: mem.Allocator, positions: bool, editable: ^Text_Run_Buffer,
	                      right_to_left: bool) -> (Text_Run, bool),
	rasterize_glyph: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool),
	evict_font:      proc(data: rawptr, font: Font),
	shutdown:        proc(data: rawptr),
}

// Native Linux HarfBuzz + FreeType bindings (zero SDL_ttf dependency).
foreign import harfbuzz "system:harfbuzz"

@(private)
HB_Glyph_Info :: struct {
	codepoint: u32,
	mask:      u32,
	cluster:   u32,
	var1:      u32,
	var2:      u32,
}

@(private)
HB_Glyph_Position :: struct {
	x_advance: i32,
	y_advance: i32,
	x_offset:  i32,
	y_offset:  i32,
	var1:      u32,
}

@(private)
HB_DIRECTION_LTR :: c.int(4)
@(private)
HB_DIRECTION_RTL :: c.int(5)

@(private)
foreign harfbuzz {
	hb_ft_font_create_referenced :: proc "c" (ft_face: rawptr) -> rawptr ---
	hb_font_destroy :: proc "c" (font: rawptr) ---
	hb_buffer_create :: proc "c" () -> rawptr ---
	hb_buffer_destroy :: proc "c" (buf: rawptr) ---
	hb_buffer_clear_contents :: proc "c" (buf: rawptr) ---
	hb_buffer_add_utf8 :: proc "c" (buf: rawptr, text: [^]u8, text_length: c.int, item_offset: c.uint, item_length: c.int) ---
	hb_buffer_guess_segment_properties :: proc "c" (buf: rawptr) ---
	hb_buffer_set_direction :: proc "c" (buf: rawptr, dir: c.int) ---
	hb_shape :: proc "c" (font: rawptr, buf: rawptr, features: rawptr, num_features: c.uint) ---
	hb_buffer_get_glyph_infos :: proc "c" (buf: rawptr, length: ^c.uint) -> [^]HB_Glyph_Info ---
	hb_buffer_get_glyph_positions :: proc "c" (buf: rawptr, length: ^c.uint) -> [^]HB_Glyph_Position ---
}

@(private)
CPU_Font_Key :: struct {
	font:       Font,
	pixel_size: u16,
}

@(private)
CPU_Font_Face :: struct {
	ft: ^render.FT_Font,
	hb: rawptr,
}

@(private)
CPU_Font_Cache :: struct {
	faces:  map[CPU_Font_Key]CPU_Font_Face,
	hb_buf: rawptr,
}

@(private)
cpu_font_cache_get :: proc(fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16) -> (CPU_Font_Face, bool) {
	if fonts == nil || entry == nil || pixel_size == 0 {return {}, false}
	if entry.path == nil && len(entry.memory_bytes) == 0 {return {}, false}
	key := CPU_Font_Key{font = entry.handle, pixel_size = pixel_size}
	if face, exists := fonts.cpu_ft_cache.faces[key]; exists {
		return face, true
	}
	alloc := fonts.fonts.allocator
	if alloc.procedure == nil {alloc = context.allocator}
	if cap(fonts.cpu_ft_cache.faces) == 0 {
		fonts.cpu_ft_cache.faces = make(map[CPU_Font_Key]CPU_Font_Face, 16, alloc)
	}
	ft_font: ^render.FT_Font
	ok: bool
	if entry.path != nil {
		ft_font, ok = render.ft_open(entry.path, int(pixel_size) * 64, entry.face_index, alloc)
	} else {
		ft_font, ok = render.ft_open_memory(entry.memory_bytes, int(pixel_size) * 64, entry.face_index, alloc)
	}
	if !ok {return {}, false}
	hb_font := hb_ft_font_create_referenced(render.ft_face_raw(ft_font))
	face := CPU_Font_Face{ft = ft_font, hb = hb_font}
	fonts.cpu_ft_cache.faces[key] = face
	return face, true
}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {
	if state == nil || len(state.cpu_ft_cache.faces) == 0 {return}
	to_remove := make([dynamic]CPU_Font_Key, 0, len(state.cpu_ft_cache.faces), context.temp_allocator)
	for key, face in state.cpu_ft_cache.faces {
		if key.font == font {
			if face.hb != nil {hb_font_destroy(face.hb)}
			render.ft_close(face.ft)
			append(&to_remove, key)
		}
	}
	for key in to_remove {
		delete_key(&state.cpu_ft_cache.faces, key)
	}
}

@(private)
cpu_font_cache_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	for _, face in state.cpu_ft_cache.faces {
		if face.hb != nil {hb_font_destroy(face.hb)}
		render.ft_close(face.ft)
	}
	delete(state.cpu_ft_cache.faces)
	if state.cpu_ft_cache.hb_buf != nil {
		hb_buffer_destroy(state.cpu_ft_cache.hb_buf)
		state.cpu_ft_cache.hb_buf = nil
	}
	state.cpu_ft_cache.faces = {}
}

// Native HarfBuzz + FreeType Text_Backend (zero SDL_ttf calls).
hb_ft_text_backend :: proc(fonts: ^Fonts) -> Text_Backend {
	return {
		data            = fonts,
		shape_run       = hb_ft_shape_run,
		rasterize_glyph = rasterize_cpu_glyph,
		evict_font      = proc(data: rawptr, font: Font) {cpu_font_cache_evict(cast(^Fonts)data, font)},
		shutdown        = proc(data: rawptr) {cpu_font_cache_shutdown(cast(^Fonts)data)},
	}
}

// Shape a single-line text run directly with HarfBuzz + FreeType (zero SDL_ttf).
hb_ft_shape_run :: proc(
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
	face, ok := cpu_font_cache_get(fonts, entry, pixel_size)
	if !ok || face.hb == nil || face.ft == nil {return {}, false}

	ascent_px, height_px := render.ft_metrics(face.ft)
	ascent := ascent_px / density
	height := height_px / density
	if len(value) == 0 {
		return {height = height, ascent = ascent}, true
	}

	if fonts.cpu_ft_cache.hb_buf == nil {
		fonts.cpu_ft_cache.hb_buf = hb_buffer_create()
	}
	buf := fonts.cpu_ft_cache.hb_buf
	if buf == nil {return {}, false}

	// Segment into contiguous runs by font coverage (matching Qt QTextEngine::shapeTextWithHarfbuzzNG).
	HB_Seg :: struct {
		start, end: int,
		handle:     Font,
		face:       CPU_Font_Face,
	}
	segs: [dynamic]HB_Seg
	segs.allocator = context.temp_allocator
	pure_ascii := true
	for b in transmute([]u8)value {
		if b >= 0x80 {
			pure_ascii = false
			break
		}
	}
	if len(entry.fallbacks) == 0 || pure_ascii {
		append(&segs, HB_Seg{0, len(value), entry.handle, face})
	} else {
		resolve_rune_face :: proc(fonts: ^Fonts, entry: ^Font_Entry, primary: CPU_Font_Face, pixel_size: u16, r: rune) -> (Font, CPU_Font_Face) {
			if r <= 0x20 || render.ft_glyph_index(primary.ft, r) != 0 {
				return entry.handle, primary
			}
			for fb_handle in entry.fallbacks {
				fb_entry := font_entry(fonts, fb_handle)
				if fb_entry == nil {continue}
				if fb_face, fb_ok := cpu_font_cache_get(fonts, fb_entry, pixel_size); fb_ok && fb_face.ft != nil && fb_face.hb != nil {
					if render.ft_glyph_index(fb_face.ft, r) != 0 {
						return fb_handle, fb_face
					}
				}
			}
			return entry.handle, primary
		}
		cur_start := 0
		cur_handle := entry.handle
		cur_face := face
		have_cur := false
		for r, byte_idx in value {
			h, f := resolve_rune_face(fonts, entry, face, pixel_size, r)
			if !have_cur {
				cur_start, cur_handle, cur_face, have_cur = byte_idx, h, f, true
			} else if h != cur_handle {
				append(&segs, HB_Seg{cur_start, byte_idx, cur_handle, cur_face})
				cur_start, cur_handle, cur_face = byte_idx, h, f
			}
		}
		if have_cur && cur_start < len(value) {
			append(&segs, HB_Seg{cur_start, len(value), cur_handle, cur_face})
		}
	}

	run := Text_Run{height = height, ascent = ascent}
	pen_x_px: f32 = 0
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

	for seg, seg_i in segs {
		hb_buffer_clear_contents(buf)
		hb_buffer_add_utf8(buf, raw_data(value), c.int(len(value)), c.uint(seg.start), c.int(seg.end - seg.start))
		hb_buffer_set_direction(buf, right_to_left ? HB_DIRECTION_RTL : HB_DIRECTION_LTR)
		hb_buffer_guess_segment_properties(buf)
		hb_shape(seg.face.hb, buf, nil, 0)

		count: c.uint
		infos := hb_buffer_get_glyph_infos(buf, &count)
		pos_arr := hb_buffer_get_glyph_positions(buf, &count)
		n := int(count)
		seg_x0 := pen_x_px
		bm_scale := render.ft_bitmap_scale(seg.face.ft)
		scale_f := bm_scale > 0 ? bm_scale : 1.0

		// Precompute 4-space tab advance once per segment when any tab is present
		tab_adv_px: f32 = 0
		if strings.index_byte(value[seg.start:seg.end], '\t') >= 0 {
			sp_gid := render.ft_glyph_index(seg.face.ft, ' ')
			if sp_gid != 0 {
				if sg, sok := render.ft_glyph(seg.face.ft, sp_gid); sok && sg.advance_26_6 > 0 {
					tab_adv_px = (f32(sg.advance_26_6) / 64.0) * scale_f * 4.0
				}
			}
			if tab_adv_px <= 0 {
				tab_adv_px = f32(pixel_size) * 2.0
			}
		}

		for i in 0 ..< n {
			cl_idx := int(infos[i].cluster)
			is_tab := cl_idx >= 0 && cl_idx < len(value) && value[cl_idx] == '\t'
			gid := infos[i].codepoint
			gp := pos_arr[i]
			adv_px := is_tab ? tab_adv_px : (f32(gp.x_advance) / 64.0) * scale_f
			ox_px := (f32(gp.x_offset) / 64.0) * scale_f
			oy_px := (f32(gp.y_offset) / 64.0) * scale_f

			if positions && !is_tab {
				if g, gok := render.ft_glyph(seg.face.ft, gid); gok && g.mask.width > 0 && g.mask.height > 0 {
					gw := f32(g.mask.width) * scale_f
					gh := f32(g.mask.height) * scale_f
					gx := (math.round(pen_x_px + ox_px) + f32(g.left) * scale_f) / density
					gy := (math.round(ascent_px - oy_px) - f32(g.top) * scale_f) / density
					tg := Text_Glyph{
						key         = {font = seg.handle, index = gid, pixel_size = pixel_size},
						text_offset = i32(infos[i].cluster),
						source      = {0, 0, f32(g.mask.width), f32(g.mask.height)},
						bounds      = {gx, gy, gw / density, gh / density},
					}
					if editable != nil {append(&editable.glyphs, tg)} else {append(&glyphs_dyn, tg)}
				}
			}
			pen_x_px += adv_px
			if i + 1 < n || seg_i + 1 < len(segs) {pen_x_px += spacing * density}
		}

		if editable != nil && n > 0 {
			x_px := seg_x0
			i := 0
			for i < n {
				cl_start := int(infos[i].cluster)
				cl_adv: f32 = 0
				j := i
				for j < n && int(infos[j].cluster) == cl_start {
					is_tab_j := cl_start >= 0 && cl_start < len(value) && value[cl_start] == '\t'
					cl_adv += is_tab_j ? tab_adv_px : (f32(pos_arr[j].x_advance) / 64.0) * scale_f
					if j + 1 < n || seg_i + 1 < len(segs) {cl_adv += spacing * density}
					j += 1
				}
				cl_end := seg.end
				if j < n {
					next_cl := int(infos[j].cluster)
					if !right_to_left && next_cl > cl_start {
						cl_end = next_cl
					} else if right_to_left && i > 0 {
						prev_cl := int(infos[i - 1].cluster)
						if prev_cl > cl_start {cl_end = prev_cl}
					}
				}
				vis_idx := len(editable.clusters)
				append(&editable.clusters, Text_Cluster{
					first        = cl_start,
					last         = clamp(cl_end, cl_start, len(value)),
					visual_index = vis_idx,
					left         = x_px / density,
					right        = (x_px + cl_adv) / density,
					rtl          = right_to_left,
				})
				append(&editable.visual_order, vis_idx)
				x_px += cl_adv
				i = j
			}
		}
	}

	run.width = pen_x_px / density
	if positions {
		run.glyphs = editable != nil ? editable.glyphs[:] : glyphs_dyn[:]
	}
	if editable != nil && len(editable.clusters) > 0 {
		if right_to_left && len(editable.clusters) > 1 {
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

@(private)
cpu_glyph_rasterizer :: proc(fonts: ^Fonts) -> render.Glyph_Rasterizer {
	return {fonts, rasterize_cpu_glyph}
}

@(private)
rasterize_cpu_glyph :: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool) {
	fonts := cast(^Fonts)data
	if fonts == nil || pixels == nil {return {}, false}

	if key.font == SYSTEM_EMOJI_FONT {
		when ODIN_PLATFORM_SUBTARGET == .Android {
			emoji_str, has := fonts.system_emojis[key.index]
			if !has || len(emoji_str) == 0 || key.pixel_size == 0 {return {}, false}
			rgba, w, h, ok := android_rasterize_system_emoji(emoji_str, i32(key.pixel_size), context.temp_allocator)
			if !ok || w <= 0 || h <= 0 || len(rgba) == 0 {return {}, false}
			if non_zero_resize(pixels, len(rgba)) != nil {return {}, false}
			copy(pixels^[:], rgba)
			return {pixels = pixels^[:], width = int(w), height = int(h), color = true}, true
		} else {
			return {}, false
		}
	}
	if key.pixel_size == 0 {
		return {}, false
	}
	entry := font_entry(fonts, key.font)
	if entry == nil || (entry.path == nil && len(entry.memory_bytes) == 0) {
		return {}, false
	}

	face, ok := cpu_font_cache_get(fonts, entry, key.pixel_size)
	if !ok {
		return {}, false
	}

	g, gok := render.ft_glyph_styled(face.ft, key.index, .Bold in key.style, .Italic in key.style)
	if !gok {
		return {}, false
	}
	if g.mask.width <= 0 || g.mask.height <= 0 || len(g.mask.pixels) == 0 {
		return {}, false
	}
	if non_zero_resize(pixels, len(g.mask.pixels)) != nil {
		return {}, false
	}
	copy(pixels^[:], g.mask.pixels)
	return {pixels = pixels^[:], width = g.mask.width, height = g.mask.height, color = g.color}, true
}
