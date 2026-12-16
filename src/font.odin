package sati

import render "renderer"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import SDL "../vendor/sdl3"
import SDL_TTF "../vendor/sdl3/ttf"
import "core:dynlib"

Font :: render.Font
DEFAULT_FONT :: 0
INVALID_FONT :: max(u16)
@(private)
SYSTEM_EMOJI_FONT :: max(u16) - 1

DEFAULT_FONT_POINT_SIZE :: 20

Font_Hinting :: enum {Default, Light}

@(private)
Font_Entry :: struct {
	handle:     Font,
	font:       ^SDL_TTF.Font,
	path:       cstring,
	face_index: int,

	stream: ^SDL.IOStream,

	instances: [dynamic]Font_Instance,
	fallbacks: [dynamic]Font,
}

@(private)
Font_Instance :: struct {
	font: ^SDL_TTF.Font,
	pixel_size: u16,
	last_frame: u64,
}

@(private)
Font_Run_Key :: struct {
	text: string,
	font: Font,
	pixel_size: u16,
	density, spacing: u32,
	right_to_left: bool,
}

@(private)
Font_Run_Entry :: struct {
	run: Text_Run,
	last_frame: u64,
	positioned: bool,
}

Font_Stats :: struct {
	shape_calls:     u64,
	measure_calls:   u64,
	position_calls:  u64,
	cache_hits:      u64,
	cache_misses:    u64,
	cache_evictions: u64,
	editable_calls:  u64,
}

@(private)
Fonts :: struct {
	frame: u64,
	runs: map[Font_Run_Key]Font_Run_Entry,
	runs_revision: u64,
	fonts: [dynamic]Font_Entry,
	builtin_font: Font,
	font_default: Font,
	ttf_initialized: bool,
	measure_cache_dirty: bool,
	revision: u64,
	engine: SDL_TTF.TextEngine,
	system_emojis: map[u32]string,
	system_emoji_ids: map[string]u32,
	cpu_ft_cache: CPU_Font_Cache,
	text_backend: Text_Backend,
	stats: Font_Stats,
}

@(private)
Glyph_Key :: render.Glyph_Key

@(private)
Text_Glyph :: render.Text_Glyph

@(private)
Text_Cluster :: struct {
	first, last: int,
	visual_index: int,
	left, right: f32,
	rtl: bool,
}

@(private)
Text_Run_Buffer :: struct {
	glyphs: [dynamic]Text_Glyph,
	clusters: [dynamic]Text_Cluster,
	visual_order: [dynamic]int,
}

@(private)
Text_Run :: struct {
	clusters: []Text_Cluster,
	visual_order: []int,
	glyphs: []Text_Glyph,
	width, height, ascent: f32,
}

@(private)
Glyph_Bitmap :: render.Glyph_Bitmap

@(private)
font_engine_create :: proc "c" (data: rawptr, text: ^SDL_TTF.Text) -> bool {
	text.internal.engine_text = data
	return true
}

@(private)
font_engine_destroy :: proc "c" (data: rawptr, text: ^SDL_TTF.Text) {
	text.internal.engine_text = nil
}

@(private)
font_cluster_index :: proc(clusters: []SDL_TTF.SubString, offset: int) -> int {
	if offset >= 0 && offset < len(clusters) && int(clusters[offset].offset) == offset {
		return offset
	}
	left, right := 0, len(clusters)
	for left < right {
		middle := left + (right - left) / 2
		cluster_offset := int(clusters[middle].offset)
		if cluster_offset == offset {return middle}
		if cluster_offset < offset {left = middle + 1} else {right = middle}
	}
	return -1
}

@(private)
TEXT_PRESENTATION_SELECTOR :: "\uFE0E"

@(private)
EMOJI_PRESENTATION_SELECTOR :: "\uFE0F"

@(private)
COMBINING_ENCLOSING_KEYCAP :: "\u20E3"

@(private)
Text_Presentation :: enum {Default, Text, Emoji}

@(private)
Text_Cluster_Fallback :: struct {
	text: ^SDL_TTF.Text,
	source_font: ^SDL_TTF.Font,
	font: Font,
	owner, count: int,
	text_offset: i32,
	source_index: u32,
	system_emoji_id: u32,
	source_count: int,
	width, shift: f32,
	bitmap_scale, bitmap_y: f32,
	incomplete, emitted: bool,
}

@(private)
font_intern_system_emoji :: proc(fonts: ^Fonts, value: string) -> (u32, bool) {
	if fonts == nil || len(value) == 0 {return 0, false}
	if id, exists := fonts.system_emoji_ids[value]; exists {
		return id, true
	}
	alloc := fonts.fonts.allocator
	if alloc.procedure == nil {alloc = context.allocator}
	if cap(fonts.system_emojis) == 0 {
		fonts.system_emojis = make(map[u32]string, alloc)
		fonts.system_emoji_ids = make(map[string]u32, alloc)
	}
	cloned, err := strings.clone(value, alloc)
	if err != nil {return 0, false}
	id := u32(len(fonts.system_emojis) + 1)
	fonts.system_emojis[id] = cloned
	fonts.system_emoji_ids[cloned] = id
	return id, true
}

@(private)
font_grapheme_shape :: proc(fonts: ^Fonts, entry: ^Font_Entry, value: string, rtl: bool,
	presentation: Text_Presentation, pixel_size: u16, density: f32,
) -> (^SDL_TTF.Text, Font, f32) {
	first, _ := utf8.decode_rune(value)
	for index in -1 ..< len(entry.fallbacks) {
		if index < 0 && presentation == .Default {continue}
		face := index < 0 ? entry : font_entry(fonts, entry.fallbacks[index])
		instance := font_instance_find(face, pixel_size)
		if !SDL_TTF.FontHasGlyph(instance, u32(first)) {continue}
		shaped := SDL_TTF.CreateText(&fonts.engine, instance, raw_data(value), c.size_t(len(value)))
		if shaped == nil {continue}
		keep := false
		defer if !keep {SDL_TTF.DestroyText(shaped)}
		if rtl && !SDL_TTF.SetTextDirection(shaped, .RTL) {continue}
		width: c.int
		if !SDL_TTF.GetTextSize(shaped, &width, nil) || shaped.num_lines != 1 {continue}
		valid, visible, color := true, false, false
		for operation in shaped.internal.ops[:int(shaped.internal.num_ops)] {
			if operation.cmd != .COPY {continue}
			copy := operation.copy
			if copy.glyph_font != instance || copy.glyph_index == 0 {
				valid = false
				break
			}
			visible = true
			if presentation != .Default {
				image_type: SDL_TTF.ImageType
				image := SDL_TTF.GetGlyphImageForIndex(instance, copy.glyph_index, &image_type)
				if image == nil {valid = false; break}
				SDL.DestroySurface(image)
				color = color || image_type == .COLOR
			}
		}
		if !valid || !visible ||
		   (presentation == .Text && color) || (presentation == .Emoji && !color) {continue}
		keep = true
		return shaped, face.handle, f32(width) / density
	}
	return nil, DEFAULT_FONT, 0
}

@(private)
font_graphemes_resolve :: proc(fonts: ^Fonts, entry: ^Font_Entry, line: string,
	source: []SDL_TTF.SubString, run: ^Text_Run, replacements: []Text_Cluster_Fallback, pixel_size: u16, density: f32,
) -> (merged, added_ops: int, ok: bool) {
	iterator := utf8.decode_grapheme_iterator_make(line)
	for value, grapheme in utf8.decode_grapheme_iterate(&iterator) {
		first, size := utf8.decode_rune(value)
		is_single_rune := len(value) <= size
		is_android_emoji := false
		when ODIN_PLATFORM_SUBTARGET == .Android {
			is_android_emoji = utf8.is_emoji_extended_pictographic(first) || utf8.is_regional_indicator(first)
		}
		unqualified_keycap := (first >= '0' && first <= '9' || first == '#' || first == '*') &&
			value[size:] == COMBINING_ENCLOSING_KEYCAP
		presentation: Text_Presentation
		if strings.contains(value, TEXT_PRESENTATION_SELECTOR) {
			presentation = .Text
		} else if unqualified_keycap || strings.contains(value, EMOJI_PRESENTATION_SELECTOR) {
			presentation = .Emoji
		}
		index := font_cluster_index(source, grapheme.byte_index)
		if index < 0 {continue}
		last := grapheme.byte_index + len(value)
		end, min_visual, max_visual := index, len(run.visual_order), -1
		incomplete := false
		has_unmapped := false
		source_font: ^SDL_TTF.Font
		for end < len(source) && run.clusters[end].first < last {
			cluster := run.clusters[end]
			if cluster.visual_index < 0 {
				has_unmapped = true
			} else {
				min_visual = min(min_visual, cluster.visual_index)
				max_visual = max(max_visual, cluster.visual_index)
			}
			replacement := &replacements[end]
			incomplete = incomplete || replacement.incomplete
			if replacement.source_font != nil {
				if source_font == nil {source_font = replacement.source_font}
				else if source_font != replacement.source_font {incomplete = true}
			}
			end += 1
		}
		if has_unmapped || end == index || run.clusters[end - 1].last != last ||
		   max_visual - min_visual + 1 != end - index {continue}
		fixed_fallback := source_font != nil && source_font != font_instance_find(entry, pixel_size) &&
			!SDL_TTF.FontIsScalable(source_font)
		if is_single_rune && !is_android_emoji && !fixed_fallback {continue}
		if presentation == .Default && !incomplete && !is_android_emoji {
			if !fixed_fallback && (source_font == nil || source_font == font_instance_find(entry, pixel_size) ||
			   (!utf8.is_emoji_extended_pictographic(first) && !utf8.is_regional_indicator(first))) {continue}
		}
		shaping_value := value
		qualified: [1 + len(EMOJI_PRESENTATION_SELECTOR) + len(COMBINING_ENCLOSING_KEYCAP)]u8
		if unqualified_keycap {
			qualified[0] = value[0]
			offset := 1 + copy(qualified[1:], EMOJI_PRESENTATION_SELECTOR)
			copy(qualified[offset:], COMBINING_ENCLOSING_KEYCAP)
			shaping_value = string(qualified[:])
		}
		shaped, handle, width := font_grapheme_shape(fonts, entry, shaping_value, run.clusters[index].rtl, presentation, pixel_size, density)
		when ODIN_PLATFORM_SUBTARGET == .Android {
			if shaped == nil && (presentation == .Emoji || (presentation == .Default && (is_android_emoji || unqualified_keycap))) {
				if eid, eok := font_intern_system_emoji(fonts, shaping_value); eok {
					if 1 > max(int) - added_ops {
						return merged, added_ops, false
					}
					w := f32(pixel_size) / density
					replacements[index] = {
						font            = SYSTEM_EMOJI_FONT,
						system_emoji_id = eid,
						count           = end - index,
						width           = w,
						text_offset     = i32(grapheme.byte_index),
					}
					for &replacement in replacements[index:end] {replacement.owner = index + 1}
					merged += end - index - 1
					added_ops += 1
				}
				continue
			}
		}
		if shaped == nil {continue}
		ops := int(shaped.internal.num_ops)
		original := &replacements[index]
		bitmap_scale, bitmap_y: f32
		fallback := font_instance_find(font_entry(fonts, handle), pixel_size)
		if fallback != font_instance_find(entry, pixel_size) && !SDL_TTF.FontIsScalable(fallback) {
			// SDL_ttf 3.2 treats point size as a strike index for bitmap-only
			// faces. Keep the strike pixels for the atlas, but scale its metrics.
			strike_height := f32(SDL_TTF.GetFontHeight(fallback))
			if strike_height > 0 {
				bitmap_scale = f32(pixel_size) / strike_height
				bitmap_y = (f32(SDL_TTF.GetFontHeight(font_instance_find(entry, pixel_size))) - f32(pixel_size)) / (2 * density)
				width *= bitmap_scale
			}
		}
		if bitmap_scale == 0 && end == index + 1 && !original.incomplete && original.source_count == 1 &&
		   ops == 1 && shaped.internal.ops[0].cmd == .COPY {
			copy := shaped.internal.ops[0].copy
			if copy.glyph_font == original.source_font && copy.glyph_index == original.source_index {
				SDL_TTF.DestroyText(shaped)
				continue
			}
		}
		if ops > max(int) - added_ops {
			SDL_TTF.DestroyText(shaped)
			return merged, added_ops, false
		}
		replacements[index] = {text = shaped, font = handle, count = end - index, width = width, text_offset = i32(grapheme.byte_index)}
		replacements[index].bitmap_scale = bitmap_scale
		replacements[index].bitmap_y = bitmap_y
		for &replacement in replacements[index:end] {replacement.owner = index + 1}
		merged += end - index - 1
		added_ops += ops
	}
	return merged, added_ops, true
}

@(private)
font_graphemes_place :: proc(run: ^Text_Run, replacements: []Text_Cluster_Fallback, count: int, spacing: f32) {
	delta: f32
	read := 0
	for visual in 0 ..< count {
		index := run.visual_order[read]
		owner := replacements[index].owner
		left := run.clusters[index].left
		shift := delta + f32(visual) * spacing
		gap := visual + 1 < count ? spacing : 0
		if owner != 0 {
			index = owner - 1
			replacement := &replacements[index]
			read += replacement.count
			right := run.clusters[run.visual_order[read - 1]].right
			replacement.shift = left + shift
			delta += replacement.width - (right - left)
			run.clusters[index].left = replacement.shift
			run.clusters[index].right = replacement.shift + replacement.width + gap
			run.clusters[index].last = run.clusters[index + replacement.count - 1].last
		} else {
			read += 1
			replacements[index].shift = shift
			run.clusters[index].left += shift
			run.clusters[index].right += shift + gap
		}
		run.clusters[index].visual_index = visual
		run.visual_order[visual] = index
	}
	run.visual_order = run.visual_order[:count]
	run.width += delta + f32(max(count - 1, 0)) * spacing
}

@(private)
font_copy_glyph :: proc(copy: SDL_TTF.CopyOperation, handle: Font, pixel_size: u16, density, shift: f32) -> Text_Glyph {
	return {
		key = {handle, copy.glyph_index, pixel_size, {}},
		text_offset = i32(copy.text_offset),
		source = {f32(copy.src.x), f32(copy.src.y), f32(copy.src.w), f32(copy.src.h)},
		bounds = {f32(copy.dst.x) / density + shift, f32(copy.dst.y) / density,
			f32(copy.dst.w) / density, f32(copy.dst.h) / density},
	}
}

@(private)
font_grapheme_glyphs :: proc(replacement: ^Text_Cluster_Fallback, glyphs: []Text_Glyph, pixel_size: u16, density: f32) -> int {
	if replacement.emitted {return 0}
	replacement.emitted = true
	if replacement.system_emoji_id != 0 {
		px := f32(pixel_size)
		glyphs[0] = {
			key = {font = SYSTEM_EMOJI_FONT, index = replacement.system_emoji_id, pixel_size = pixel_size},
			source = {0, 0, px, px},
			bounds = {replacement.shift, 0, replacement.width, replacement.width},
			text_offset = replacement.text_offset,
		}
		return 1
	}
	count := 0
	for operation in replacement.text.internal.ops[:int(replacement.text.internal.num_ops)] {
		if operation.cmd != .COPY {continue}
		glyphs[count] = font_copy_glyph(operation.copy, replacement.font, pixel_size, density, replacement.shift)
		if scale := replacement.bitmap_scale; scale != 0 {
			b := &glyphs[count].bounds
			b.x = replacement.shift + (b.x - replacement.shift) * scale
			b.y = replacement.bitmap_y + b.y * scale
			b.width *= scale
			b.height *= scale
		}
		glyphs[count].text_offset = replacement.text_offset
		count += 1
	}
	return count
}

@(private)
shape_text :: proc(fonts: ^Fonts, id: Font, size: u16, density, spacing: f32,
	value: string, allocator: mem.Allocator, positions: bool = true, editable: ^Text_Run_Buffer = nil, right_to_left := false) -> (Text_Run, bool) {
	entry, handle := resolve_font(fonts, id)
	requested_size := math.round(f32(size) * density)
	if entry == nil || size == 0 || !(density > 0 && requested_size <= f32(max(u16))) {return {}, false}
	pixel_size := u16(max(requested_size, 1))
	if fonts.runs_revision != fonts.revision {font_runs_prune(fonts, release_all = true)}
	fonts.stats.shape_calls += 1
	if positions {
		fonts.stats.position_calls += 1
	} else {
		fonts.stats.measure_calls += 1
	}
	if editable != nil {
		fonts.stats.editable_calls += 1
		fonts.stats.cache_misses += 1
		return font_shape_uncached(fonts, entry, pixel_size, density, spacing, value, allocator, positions, editable, right_to_left)
	}
	key := Font_Run_Key{
		text = value, font = handle, pixel_size = pixel_size,
		density = transmute(u32)density, spacing = transmute(u32)spacing, right_to_left = right_to_left,
	}
	cached := &fonts.runs[key]
	if cached != nil {
		cached.last_frame = fonts.frame
		if !positions || cached.positioned {
			fonts.stats.cache_hits += 1
			return cached.run, true
		}
	}
	fonts.stats.cache_misses += 1
	run, ok := font_shape_uncached(fonts, entry, pixel_size, density, spacing, value, allocator,
		positions, nil, right_to_left)
	if !ok {return run, false}
	persistent := fonts.fonts.allocator
	glyphs: []Text_Glyph
	if len(run.glyphs) != 0 {
		var_error: mem.Allocator_Error
		glyphs, var_error = non_zero_make([]Text_Glyph, len(run.glyphs), persistent)
		if var_error != nil {return run, true}
		copy(glyphs, run.glyphs)
	}
	if cached == nil {
		text, text_error := strings.clone(value, persistent)
		if text_error != nil {delete(glyphs, persistent); return run, true}
		key.text = text
		_, slot, _, entry_error := map_entry(&fonts.runs, key)
		if entry_error != nil {
			delete(glyphs, persistent)
			delete(text, persistent)
			return run, true
		}
		cached = slot
	}
	run.glyphs = glyphs
	cached^ = {run = run, last_frame = fonts.frame, positioned = positions}
	return run, true
}

@(private)
font_runs_prune :: proc(fonts: ^Fonts, release_all := false) {
	allocator := fonts.fonts.allocator
	if release_all || fonts.runs_revision != fonts.revision {
		fonts.stats.cache_evictions += u64(len(fonts.runs))
		for key, entry in fonts.runs {
			delete(key.text, allocator)
			delete(entry.run.glyphs, allocator)
		}
		clear(&fonts.runs)
		fonts.runs_revision = fonts.revision
		return
	}
	for key, entry in fonts.runs {
		if fonts.frame - entry.last_frame <= 1 {continue}
		fonts.stats.cache_evictions += 1
		delete_key(&fonts.runs, key)
		delete(key.text, allocator)
		delete(entry.run.glyphs, allocator)
	}
}

@(private)
font_shape_uncached :: proc(fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16, density, spacing: f32,
	value: string, allocator: mem.Allocator, positions: bool, editable: ^Text_Run_Buffer,
	right_to_left: bool,
) -> (Text_Run, bool) {
	if fonts.text_backend.shape_run != nil {
		if run, ok := fonts.text_backend.shape_run(fonts.text_backend.data, fonts, entry, pixel_size, density, spacing, value, allocator, positions, editable, right_to_left); ok {
			return run, true
		}
	}
	handle := entry.handle
	instance := font_instance_get(fonts, entry, pixel_size)
	if instance == nil {return {}, false}
	if fonts.engine.version == 0 {
		fonts.engine = {
			version = u32(size_of(SDL_TTF.TextEngine)), userdata = fonts,
			CreateText = font_engine_create, DestroyText = font_engine_destroy,
		}
	}
	geometry := editable != nil
	ascent := f32(SDL_TTF.GetFontAscent(instance)) / density
	if len(value) == 0 {return {height = f32(SDL_TTF.GetFontHeight(instance)) / density, ascent = ascent}, true}
	if geometry && len(value) > int(max(i32)) {return {}, false}
	line := value
	flattened: []u8
	defer if flattened != nil {delete(flattened, allocator)}
	for i in 0 ..< len(value) {
		ch := value[i]
		if ch != '\r' && ch != '\n' {continue}
		if geometry {return {}, false}
		error: mem.Allocator_Error
		flattened, error = make([]u8, len(value), allocator)
		if error != nil {return {}, false}
		copy(flattened, value[:i])
		at := i
		for j := i; j < len(value); j += 1 {
			c := value[j]
			if c == '\r' || c == '\n' {
				if c == '\r' && j + 1 < len(value) && value[j + 1] == '\n' {j += 1}
				c = ' '
			}
			flattened[at] = c
			at += 1
		}
		line = string(flattened[:at])
		break
	}
	text := SDL_TTF.CreateText(&fonts.engine, instance, raw_data(line), c.size_t(len(line)))
	if text == nil { return {}, false }
	defer SDL_TTF.DestroyText(text)
	if right_to_left && !SDL_TTF.SetTextDirection(text, .RTL) {return {}, false}
	if (geometry || spacing != 0) && len(line) > 0 {
		last := line[len(line) - 1]
		if (last == ' ' || last == '\t') && !SDL_TTF.SetTextWrapWhitespaceVisible(text, true) {
			return {}, false
		}
	}
	if !SDL_TTF.UpdateText(text) { return {}, false }
	width, height: c.int
	if !SDL_TTF.GetTextSize(text, &width, &height) { return {}, false }
	run := Text_Run{width = f32(width) / density, height = f32(height) / density, ascent = ascent}
	data := text.internal
	clusters: []SDL_TTF.SubString
	replacements: []Text_Cluster_Fallback
	defer {
		for replacement in replacements {
			if replacement.text != nil {SDL_TTF.DestroyText(replacement.text)}
		}
		delete(replacements, allocator)
	}
	requests_presentation := strings.contains(line, TEXT_PRESENTATION_SELECTOR) || strings.contains(line, EMOJI_PRESENTATION_SELECTOR) ||
		strings.contains(line, COMBINING_ENCLOSING_KEYCAP)
	if (geometry || spacing != 0 || len(entry.fallbacks) != 0 || requests_presentation || ODIN_PLATFORM_SUBTARGET == .Android) && text.num_lines == 1 {
		clusters = data.clusters[:int(data.num_clusters)]
		for len(clusters) > 0 && clusters[len(clusters) - 1].length == 0 {
			clusters = clusters[:len(clusters) - 1]
		}
	}
	inspect_graphemes := requests_presentation
	if !inspect_graphemes && (len(entry.fallbacks) != 0 || ODIN_PLATFORM_SUBTARGET == .Android) {
		for operation in data.ops[:int(data.num_ops)] {
			if operation.cmd == .COPY && (operation.copy.glyph_font != instance || operation.copy.glyph_index == 0) {
				inspect_graphemes = true
				break
			}
		}
	}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		if !inspect_graphemes {
			for r in line {
				if utf8.is_emoji_extended_pictographic(r) || utf8.is_regional_indicator(r) {
					inspect_graphemes = true
					break
				}
			}
		}
	}
	if inspect_graphemes && len(clusters) != 0 {
		error: mem.Allocator_Error
		replacements, error = make([]Text_Cluster_Fallback, len(clusters), allocator)
		if error != nil {return {}, false}
		for operation in data.ops[:int(data.num_ops)] {
			if operation.cmd != .COPY {continue}
			copy := operation.copy
			index := font_cluster_index(clusters, int(copy.text_offset))
			if index < 0 {continue}
			replacement := &replacements[index]
			replacement.incomplete = replacement.incomplete || copy.glyph_index == 0 ||
				(replacement.source_font != nil && replacement.source_font != copy.glyph_font)
			replacement.source_font = copy.glyph_font
			replacement.source_index = copy.glyph_index
			replacement.source_count += 1
		}
	}
	temporary: Text_Run_Buffer
	defer if !geometry {
		delete(temporary.clusters)
		delete(temporary.visual_order)
	}
	buffer := editable
	if !geometry {
		temporary.clusters.allocator = allocator
		temporary.visual_order.allocator = allocator
		buffer = &temporary
	}
	added_ops := 0
	bitmap_y_shift: f32
	if replacements != nil {
		if !font_cluster_advances(&run, buffer, clusters, len(line), density, 0) {return {}, false}
		merged, extra, ok := font_graphemes_resolve(fonts, entry, line, clusters, &run, replacements, pixel_size, density)
		if !ok {return {}, false}
		added_ops = extra
		if added_ops != 0 {font_graphemes_place(&run, replacements, len(run.visual_order) - merged, spacing)}
		for replacement in replacements {
			if replacement.bitmap_scale == 0 {continue}
			// The original strike enlarged the line and shifted every glyph
			// down. Restore the line origin for glyphs we did not replace.
			bitmap_y_shift = f32(clusters[0].rect.y) / density
			run.height = f32(SDL_TTF.GetFontHeight(instance)) / density
			for op in data.ops[:int(data.num_ops)] {
				if op.cmd != .COPY {continue}
				index := font_cluster_index(clusters, int(op.copy.text_offset))
				if index >= 0 && replacements[index].owner != 0 {continue}
				run.height = max(run.height, f32(op.copy.dst.y + op.copy.dst.h) / density - bitmap_y_shift)
			}
			break
		}
	}
	if added_ops == 0 {
		run.width += f32(max(len(clusters) - 1, 0)) * spacing
		if geometry {
			if len(clusters) == 0 {return {}, false}
			if (replacements == nil || spacing != 0) &&
			   !font_cluster_advances(&run, buffer, clusters, len(line), density, spacing) {return {}, false}
		}
	}
	if !positions {
		if !geometry {run.clusters, run.visual_order = nil, nil}
		return run, true
	}
	if added_ops > max(int) / size_of(Text_Glyph) - int(data.num_ops) {return {}, false}
	op_count := int(data.num_ops) + added_ops
	glyphs: []Text_Glyph
	if geometry {
		if non_zero_resize(&editable.glyphs, op_count) != nil {return {}, false}
		glyphs = editable.glyphs[:]
	} else {
		error: mem.Allocator_Error
		glyphs, error = make([]Text_Glyph, op_count, allocator)
		if error != nil {return {}, false}
	}
	glyph_count := 0
	text_offset_previous := c.int(-1)
	cluster_shift: f32
	cluster_index := -1
	for operation_index in 0 ..< int(data.num_ops) {
		operation := data.ops[operation_index]
		if operation.cmd != .COPY { continue }
		copy := operation.copy
		if (spacing != 0 || added_ops != 0) && len(clusters) != 0 && copy.text_offset != text_offset_previous {
			text_offset_previous = copy.text_offset
			cluster_index = font_cluster_index(clusters, int(copy.text_offset))
			cluster_shift = 0
			if cluster_index >= 0 {
				if added_ops != 0 {
					cluster_shift = replacements[cluster_index].shift
				} else {
					visual_index := cluster_index
					if geometry {
						visual_index = max(buffer.clusters[cluster_index].visual_index, 0)
					} else if clusters[cluster_index].flags.direction == u8(SDL_TTF.Direction.RTL) {
						visual_index = len(clusters) - 1 - cluster_index
					}
					cluster_shift = f32(visual_index) * spacing
				}
			}
		}
		if added_ops != 0 && cluster_index >= 0 {
			owner := replacements[cluster_index].owner
			if owner != 0 {
				glyph_count += font_grapheme_glyphs(&replacements[owner - 1], glyphs[glyph_count:], pixel_size, density)
				continue
			}
		}
		glyph_handle := handle
		if copy.glyph_font != instance {
			found := false
			for &candidate in fonts.fonts {
				if font_instance_find(&candidate, pixel_size) == copy.glyph_font {
					glyph_handle = candidate.handle
					found = true
					break
				}
			}
			if !found {
				if !geometry {delete(glyphs, allocator)}
				return {}, false
			}
		}
		glyphs[glyph_count] = font_copy_glyph(copy, glyph_handle, pixel_size, density, cluster_shift)
		glyphs[glyph_count].bounds.y -= bitmap_y_shift
		glyph_count += 1
	}
	if added_ops != 0 {
		for index in run.visual_order {
			if replacements[index].text == nil && replacements[index].system_emoji_id == 0 {continue}
			glyph_count += font_grapheme_glyphs(&replacements[index], glyphs[glyph_count:], pixel_size, density)
		}
		if geometry {
			write := 0
			for cluster, index in run.clusters {
				owner := replacements[index].owner
				if owner != 0 && owner != index + 1 {continue}
				run.clusters[write] = cluster
				if cluster.visual_index >= 0 {
					run.visual_order[cluster.visual_index] = write
				}
				write += 1
			}
			run.clusters = run.clusters[:write]
		}
	}
	if !geometry {run.clusters, run.visual_order = nil, nil}
	run.glyphs = glyphs[:glyph_count]
	return run, true
}

@(private)
font_cluster_advances :: proc(run: ^Text_Run, editable: ^Text_Run_Buffer, clusters: []SDL_TTF.SubString,
	length: int, density, spacing: f32) -> bool {
	if non_zero_resize(&editable.clusters, len(clusters)) != nil ||
	   non_zero_resize(&editable.visual_order, len(clusters)) != nil {return false}
	output := editable.clusters[:]
	order := editable.visual_order[:]
	count := 0
	for cluster, index in clusters {
		first, size := int(cluster.offset), int(cluster.length)
		if first < 0 || size < 0 || first > length || size > length - first {return false}
		output[index] = {first = first, last = first + size, left = f32(cluster.rect.x) / density,
			visual_index = -1, rtl = cluster.flags.direction == u8(SDL_TTF.Direction.RTL)}
		if size == 0 {continue}
		order[count] = index
		count += 1
	}
	order = order[:count]
	slice.sort_by_with_data(order, proc(a, b: int, data: rawptr) -> bool {
		cells := (cast([^]Text_Cluster)data)
		left, right := cells[a], cells[b]
		if left.left != right.left {return left.left < right.left}
		if left.rtl != right.rtl {return !left.rtl}
		return left.rtl ? a > b : a < b
	}, raw_data(output))

	edge: f32
	for index, visual_index in order {
		next_edge := run.width
		if visual_index + 1 < len(order) {
			next := output[order[visual_index + 1]]
			next_edge = clamp(next.left + f32(visual_index + 1) * spacing, edge, run.width)
		}
		output[index].left, output[index].right = edge, next_edge
		output[index].visual_index = visual_index
		edge = next_edge
	}
	run.clusters = output
	run.visual_order = order
	return true
}

@(private)
font_rasterize :: proc(fonts: ^Fonts, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool) {
	when ODIN_PLATFORM_SUBTARGET == .Android {
		if fonts != nil && pixels != nil && key.pixel_size > 0 && key.font == SYSTEM_EMOJI_FONT {
			emoji_utf8, found := fonts.system_emojis[key.index]
			if !found {return {}, false}
			raw_px, rw, rh, rok := android_rasterize_system_emoji(emoji_utf8, i32(key.pixel_size), context.temp_allocator)
			if !rok || rw <= 0 || rh <= 0 {return {}, false}
			if non_zero_resize(pixels, len(raw_px)) != nil {return {}, false}
			copy(pixels^[:], raw_px)
			for i := 0; i < len(pixels^); i += 4 {
				alpha := f32(pixels^[i + 3])
				if alpha == 0 {
					pixels^[i], pixels^[i + 1], pixels^[i + 2] = 0, 0, 0
				} else if alpha < 255 {
					for c_idx in 0 ..< 3 {
						straight := min(f32(pixels^[i + c_idx]) / alpha, 1)
						premul_linear := srgb_to_linear_f32(straight) * (alpha / 255)
						pixels^[i + c_idx] = u8(math.round(linear_to_srgb_f32(premul_linear) * 255))
					}
				}
			}
			return {pixels = pixels^[:], width = int(rw), height = int(rh), color = true}, true
		}
	}
	entry := font_entry(fonts, key.font)
	if entry == nil {return {}, false}
	instance := font_instance_get(fonts, entry, key.pixel_size)
	if instance == nil {return {}, false}
	style := SDL_TTF.GetFontStyle(instance)
	if key.style != {} {
		styled := style
		if .Bold in key.style {styled += {.BOLD}}
		if .Italic in key.style {styled += {.ITALIC}}
		SDL_TTF.SetFontStyle(instance, styled)
	}
	defer if key.style != {} {SDL_TTF.SetFontStyle(instance, style)}
	image_type: SDL_TTF.ImageType
	image := SDL_TTF.GetGlyphImageForIndex(instance, key.index, &image_type)
	if image == nil {return {}, false}
	defer SDL.DestroySurface(image)
	surface := image
	if image.format != .ARGB8888 {
		surface = SDL.ConvertSurface(image, .ARGB8888)
		if surface == nil {return {}, false}
	}
	defer if surface != image {SDL.DestroySurface(surface)}
	color := image_type == .COLOR
	stride := color ? 4 : 1
	width, height := int(surface.w), int(surface.h)
	if width <= 0 || height <= 0 ||
	   u64(width) * u64(height) > min(u64(max(int)), u64(max(u32))) / u64(stride) {return {}, false}
	if non_zero_resize(pixels, width * height * stride) != nil {return {}, false}
	if !SDL.LockSurface(surface) {return {}, false}
	defer SDL.UnlockSurface(surface)
	source := cast([^]u8)surface.pixels
	for y in 0 ..< height {
		row := (cast([^]u32)source[y * int(surface.pitch):])[:width]
		if !color {
			dest := pixels^[y * width:][:width]
			for pixel, x in row {dest[x] = u8(pixel >> 24)}
			continue
		}
		dest := pixels^[y * width * stride:][:width * stride]
		for pixel, x in row {
			channels := [4]u8{u8(pixel >> 16), u8(pixel >> 8), u8(pixel), u8(pixel >> 24)}
			alpha := f32(channels[3])
			if alpha == 0 {
				channels = {}
			} else if alpha < 255 {
				for &channel in channels[:3] {
					straight := min(f32(channel) / alpha, 1)
					premul_linear := srgb_to_linear_f32(straight) * (alpha / 255)
					channel = u8(math.round(linear_to_srgb_f32(premul_linear) * 255))
				}
			}
			copy(dest[x * stride:], channels[:])
		}
	}
	return {pixels = pixels^[:], width = width, height = height, color = color}, true
}

load_font :: proc(path: cstring, point_size: f32 = DEFAULT_FONT_POINT_SIZE, ctx: ^Context = nil,
                  hinting: Font_Hinting = .Default) -> (Font, Error) {
	return load_font_face(path, 0, point_size, ctx, hinting)
}

load_font_face :: proc(path: cstring, face_index: int, point_size: f32 = DEFAULT_FONT_POINT_SIZE,
                       ctx: ^Context = nil, hinting: Font_Hinting = .Default) -> (Font, Error) {
	if path == nil || (cast(^u8)path)^ == 0 {
		log_error("Sati: load_font needs a path", "the font path is empty", "pass a path to a TrueType or OpenType font")
		return INVALID_FONT, .Invalid_Options
	}
	if face_index < 0 {return INVALID_FONT, .Invalid_Options}
	return load_font_source(path, nil, point_size, ctx, face_index = face_index, hinting = hinting)
}

load_font_data :: proc(data: []u8, point_size: f32 = DEFAULT_FONT_POINT_SIZE, ctx: ^Context = nil) -> (Font, Error) {
	if len(data) == 0 {
		log_error("Sati: load_font_data needs font bytes", "the font data is empty", "pass a complete TrueType or OpenType font file")
		return INVALID_FONT, .Invalid_Options
	}
	return load_font_source(nil, data, point_size, ctx)
}

@(private)
load_font_source :: proc(path: cstring, data: []u8, point_size: f32, ctx: ^Context, quiet := false,
                         face_index: int = 0, hinting: Font_Hinting = .Default) -> (Font, Error) {
	context_state := get_context_state(ctx)
	if context_state == nil {
		log_error("Sati: cannot load font", "the context is unavailable", "initialize the context before loading fonts")
		return INVALID_FONT, .Invalid_Options
	}
	if context_state.is_frame_open || context_state.is_frame_prepared {
		log_error("Sati: cannot load font during a frame", "font resources cannot be changed while a frame is active or prepared", "load fonts between frames")
		return INVALID_FONT, .Invalid_Options
	}
	if !context_state.headless && !SDL.IsMainThread() {
		log_error("Sati: cannot load font from this thread", "native font loading must run on the SDL main thread", "load the font on the main thread between frames")
		return INVALID_FONT, .Invalid_Options
	}
	state := &context_state.fonts
	if !state.ttf_initialized {
		if !SDL_TTF.Init() {
			log_error(
				"SDL_ttf: failed to initialize",
				sdl_error(),
				"check the SDL_ttf installation",
			)
			return INVALID_FONT, .Font_Init
		}
		state.ttf_initialized = true
	}

	size := point_size > 0 ? point_size : DEFAULT_FONT_POINT_SIZE
	font: ^SDL_TTF.Font
	stream: ^SDL.IOStream
	if path != nil {
		if face_index == 0 {
			font = SDL_TTF.OpenFont(path, size)
		} else {
			properties := SDL.CreateProperties()
			if properties != 0 {
				defer SDL.DestroyProperties(properties)
				if SDL.SetStringProperty(properties, SDL_TTF.PROP_FONT_CREATE_FILENAME_STRING, path) &&
				   SDL.SetFloatProperty(properties, SDL_TTF.PROP_FONT_CREATE_SIZE_FLOAT, size) &&
				   SDL.SetNumberProperty(properties, SDL_TTF.PROP_FONT_CREATE_FACE_NUMBER, i64(face_index)) {
					font = SDL_TTF.OpenFontWithProperties(properties)
				}
			}
		}
	} else {
		stream = SDL.IOFromConstMem(raw_data(data), uint(len(data)))
		if stream == nil {
			log_error(
				"SDL: failed to open the embedded font bytes",
				sdl_error(),
				"the read-only IOStream could not be allocated",
			)
			return INVALID_FONT, .Out_Of_Memory
		}

		font = SDL_TTF.OpenFontIO(stream, false, size)
	}
	if font == nil {
		if !quiet {
			help := "check that the font bytes are a complete font file"
			if path != nil {help = "check the font path relative to the working directory"}
			log_error(
				path != nil ? fmt.tprintf("SDL_ttf: failed to open font %s", string(path)) : "SDL_ttf: failed to open embedded font",
				sdl_error(),
				help,
			)
		}
		if stream != nil {SDL.CloseIO(stream)}
		return INVALID_FONT, .Font_Load
	}

	if hinting == .Light {SDL_TTF.SetFontHinting(font, .LIGHT)}
	handle, error := font_add(state, font, stream, path, face_index)
	if error != .None {
		log_error(
			"Sati: could not register the font",
			error == .Font_Table_Full ? "the context exhausted the font ID range" : "allocation failed",
			"",
		)
		SDL_TTF.CloseFont(font)
		if stream != nil {
			SDL.CloseIO(stream)
		}
		return INVALID_FONT, error
	}
	if state.font_default == DEFAULT_FONT {
		state.font_default = handle
	}

	state.measure_cache_dirty = true
	state.revision += 1
	request_frame(ctx)
	return handle, .None
}

@(private)
init_builtin_font :: proc(state: ^State) -> Error {
	if state == nil {return .Invalid_Options}
	if state.fonts.builtin_font != DEFAULT_FONT {return .None}
	if sys_handle, ok := init_system_fonts(state); ok {
		state.fonts.builtin_font = sys_handle
		if state.fonts.font_default == sys_handle {
			state.fonts.font_default = DEFAULT_FONT
		}
		return .None
	}
	log_error("Sati: could not find a default system font", "no system sans-serif font could be opened", "install a system sans-serif font or call load_font")
	return .Font_Load
}

destroy_font :: proc(font: Font, ctx: ^Context = nil) -> Error {
	context_state := get_context_state(ctx)
	if context_state == nil || context_state.is_frame_open || context_state.is_frame_prepared || !context_state.headless && !SDL.IsMainThread() {return .Invalid_Options}
	state := &context_state.fonts
	if font == DEFAULT_FONT || (state.builtin_font != DEFAULT_FONT && font == state.builtin_font) {
		log_error(
			"Sati: destroy_font received the default or built-in font",
			"font id zero and the built-in font cannot be destroyed",
			"pass a handle returned by load_font",
		)
		return .Invalid_Options
	}
	entry := font_entry(state, font)
	if entry == nil {
		log_error(
			fmt.tprintf("Sati: font %d is not loaded", font),
			"the handle is zero, was already destroyed, or belongs to another context",
			"use the handle returned by load_font on this context",
		)
		return .Font_Not_Loaded
	}
	font_instances_prune(state, release_all = true)
	for &primary in state.fonts {
		for fallback, index in primary.fallbacks {
			if fallback == font {
				ordered_remove(&primary.fallbacks, index)
				break
			}
		}
	}
	SDL_TTF.CloseFont(entry.font)
	if entry.stream != nil {
		SDL.CloseIO(entry.stream)
	}
	if entry.path != nil {
		delete(entry.path, state.fonts.allocator)
	}
	cpu_font_cache_evict(state, font)
	delete(entry.fallbacks)
	delete(entry.instances)
	entry^ = {}
	if state.font_default == font {
		state.font_default = DEFAULT_FONT
	}
	state.measure_cache_dirty = true
	state.revision += 1
	request_frame(ctx)
	return .None
}

add_font_fallback :: proc(primary, fallback: Font, ctx: ^Context = nil) -> bool {
	context_state := get_context_state(ctx)
	if context_state == nil || context_state.is_frame_open || context_state.is_frame_prepared || !context_state.headless && !SDL.IsMainThread() {return false}
	entry, _ := resolve_font(&context_state.fonts, primary)
	other := font_entry(&context_state.fonts, fallback)
	if entry == nil || other == nil || entry == other {return false}
	for current in entry.fallbacks {if current == fallback {return true}}
	if font_fallback_reaches(&context_state.fonts, fallback, entry.handle) {return false}
	if _, error := append(&entry.fallbacks, fallback); error != nil {
		log_error("Sati: could not register a fallback font", "allocation failed", "")
		return false
	}
	font_instances_prune(&context_state.fonts, release_all = true)
	context_state.fonts.measure_cache_dirty = true
	context_state.fonts.revision += 1
	request_frame(ctx)
	return true
}

set_default_font :: proc(font: Font, ctx: ^Context = nil) -> Error {
	context_state := get_context_state(ctx)
	if context_state == nil || context_state.is_frame_open || context_state.is_frame_prepared || !context_state.headless && !SDL.IsMainThread() {return .Invalid_Options}
	state := &context_state.fonts
	if font != DEFAULT_FONT && font_entry(state, font) == nil {
		log_error(
			fmt.tprintf("Sati: font %d is not loaded", font),
			"the default can only name a face registered on this context",
			"load the font first, or pass DEFAULT_FONT to clear it",
		)
		return .Font_Not_Loaded
	}
	if state.font_default == font {
		return .None
	}
	state.font_default = font

	state.measure_cache_dirty = true
	state.revision += 1
	request_frame(ctx)
	return .None
}

get_default_font :: proc(ctx: ^Context = nil) -> Font {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot read the default font", "the context is unavailable", "")
		return DEFAULT_FONT
	}
	return state.fonts.font_default
}

@(private)
font_add :: proc(state: ^Fonts, font: ^SDL_TTF.Font,
	stream: ^SDL.IOStream, path: cstring = nil, face_index: int = 0) -> (Font, Error) {
	if state == nil || font == nil {return INVALID_FONT, .Invalid_Options}
	if len(state.fonts) >= int(INVALID_FONT) - 1 {return INVALID_FONT, .Font_Table_Full}
	handle := Font(len(state.fonts) + 1)
	cloned_path: cstring
	if path != nil {
		alloc := state.fonts.allocator
		if alloc.procedure == nil {alloc = context.allocator}
		err: mem.Allocator_Error
		cloned_path, err = strings.clone_to_cstring(string(path), alloc)
		if err != nil {return INVALID_FONT, .Out_Of_Memory}
	}
	entry := Font_Entry{handle = handle, font = font, path = cloned_path, face_index = face_index, stream = stream}
	entry.fallbacks.allocator = state.fonts.allocator
	entry.instances.allocator = state.fonts.allocator
	if _, error := append(&state.fonts, entry); error != nil {
		if cloned_path != nil {
			alloc := state.fonts.allocator
			if alloc.procedure == nil {alloc = context.allocator}
			delete(cloned_path, alloc)
		}
		return INVALID_FONT, .Out_Of_Memory
	}
	return handle, .None
}

@(private)
font_entry :: proc(state: ^Fonts, handle: Font) -> ^Font_Entry {
	index := int(handle) - 1
	if index < 0 || index >= len(state.fonts) || (state.fonts[index].font == nil && state.fonts[index].path == nil) {return nil}
	return &state.fonts[index]
}

@(private)
resolve_font :: proc(state: ^Fonts, handle: Font) -> (^Font_Entry, Font) {
	resolved := handle
	if resolved == DEFAULT_FONT {
		resolved = state.font_default != DEFAULT_FONT ? state.font_default : state.builtin_font
	}
	return font_entry(state, resolved), resolved
}

@(private)
font_fallback_reaches :: proc(fonts: ^Fonts, start, target: Font) -> bool {
	allocator := fonts.fonts.allocator
	visited, error := make([]bool, len(fonts.fonts) + 1, allocator)
	if error != nil {return true}
	defer delete(visited, allocator)
	pending: [dynamic]Font
	pending.allocator = allocator
	defer delete(pending)
	if _, err := append(&pending, start); err != nil {return true}
	visited[start] = true
	for len(pending) > 0 {
		handle := pop(&pending)
		if handle == target {return true}
		for fallback in font_entry(fonts, handle).fallbacks {
			if visited[fallback] {continue}
			visited[fallback] = true
			if _, err := append(&pending, fallback); err != nil {return true}
		}
	}
	return false
}

@(private)
font_instance_find :: proc(entry: ^Font_Entry, pixel_size: u16) -> ^SDL_TTF.Font {
	for instance in entry.instances {
		if instance.pixel_size == pixel_size {return instance.font}
	}
	return nil
}

@(private)
font_instance_get :: proc(fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16) -> ^SDL_TTF.Font {
	for &instance in entry.instances {
		if instance.pixel_size != pixel_size {continue}
		if instance.last_frame != fonts.frame {
			for fallback in entry.fallbacks {
				if font_instance_get(fonts, font_entry(fonts, fallback), pixel_size) == nil {return nil}
			}
			instance.last_frame = fonts.frame
		}
		return instance.font
	}
	font := SDL_TTF.CopyFont(entry.font)
	if font == nil {return nil}
	keep := false
	defer if !keep {SDL_TTF.CloseFont(font)}
	if !SDL_TTF.SetFontSize(font, f32(pixel_size)) {return nil}
	for fallback in entry.fallbacks {
		other := font_instance_get(fonts, font_entry(fonts, fallback), pixel_size)
		if other == nil || !SDL_TTF.AddFallbackFont(font, other) {return nil}
	}
	if _, error := append(&entry.instances, Font_Instance{
		font = font, pixel_size = pixel_size, last_frame = fonts.frame,
	}); error != nil {return nil}
	keep = true
	return font
}

@(private)
FONT_INSTANCE_IDLE_FRAMES :: 120

@(private)
font_instances_prune :: proc(fonts: ^Fonts, release_all := false) {
	for &entry in fonts.fonts {
		for i := len(entry.instances) - 1; i >= 0; i -= 1 {
			instance := entry.instances[i]
			if !release_all && fonts.frame - instance.last_frame <= FONT_INSTANCE_IDLE_FRAMES {continue}
			SDL_TTF.CloseFont(instance.font)
			unordered_remove(&entry.instances, i)
		}
	}
}

@(private)
font_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	font_runs_prune(state, release_all = true)
	delete(state.runs)
	font_instances_prune(state, release_all = true)
	cpu_font_cache_shutdown(state)
	for &entry in state.fonts {
		if entry.handle == DEFAULT_FONT {
			continue
		}
		SDL_TTF.CloseFont(entry.font)
		if entry.stream != nil {
			SDL.CloseIO(entry.stream)
		}
		if entry.path != nil {
			alloc := state.fonts.allocator
			if alloc.procedure == nil {alloc = context.allocator}
			delete(entry.path, alloc)
		}
		delete(entry.fallbacks)
		delete(entry.instances)
	}
	for _, emoji_str in state.system_emojis {
		delete(emoji_str, state.fonts.allocator)
	}
	delete(state.system_emojis)
	delete(state.system_emoji_ids)
	state.system_emojis = {}
	state.system_emoji_ids = {}
	delete(state.fonts)
	state.fonts = {}
	state.builtin_font = DEFAULT_FONT
	state.font_default = DEFAULT_FONT
	if state.ttf_initialized {
		SDL_TTF.Quit()
		state.ttf_initialized = false
	}
}

// System font discovery

@(private)
try_load_system_font :: proc(state: ^State, path: cstring) -> (Font, bool) {
	if state == nil || path == nil || (cast(^u8)path)^ == 0 {return INVALID_FONT, false}
	handle, err := load_font_source(path, nil, DEFAULT_FONT_POINT_SIZE, state.ctx, quiet = true)
	if err != .None || handle == INVALID_FONT {return INVALID_FONT, false}
	return handle, true
}

@(private)
attach_system_fallbacks :: proc(state: ^State, primary: Font, primary_path: string, candidates: []string) {
	if state == nil || primary == INVALID_FONT {return}
	seen := make(map[string]struct{}, context.temp_allocator)
	if primary_path != "" {
		seen[primary_path] = {}
	}
	for cand in candidates {
		if cand == "" || cand in seen {continue}
		seen[cand] = {}
		c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
		if err != nil {continue}
		if fb, ok := try_load_system_font(state, c_path); ok {
			_ = add_font_fallback(primary, fb, state.ctx)
		}
	}
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(private)
	FcPattern :: struct {}
	@(private)
	FcResult :: enum c.int {
		Match = 0,
		NoMatch,
		TypeMismatch,
		NoId,
		OutOfMemory,
	}

	@(private)
	Fontconfig_API :: struct {
		lib:                 dynlib.Library,
		FcInitLoadConfigAndFonts: proc "c" () -> rawptr,
		FcNameParse:         proc "c" (name: cstring) -> ^FcPattern,
		FcConfigSubstitute:  proc "c" (config: rawptr, p: ^FcPattern, kind: c.int) -> c.int,
		FcDefaultSubstitute: proc "c" (p: ^FcPattern),
		FcFontMatch:         proc "c" (config: rawptr, p: ^FcPattern, result: ^FcResult) -> ^FcPattern,
		FcPatternGetString:  proc "c" (p: ^FcPattern, object: cstring, n: c.int, s: ^cstring) -> FcResult,
		FcPatternDestroy:    proc "c" (p: ^FcPattern),
		FcConfigDestroy:     proc "c" (config: rawptr),
	}

	@(private)
	fc_match_path :: proc(api: ^Fontconfig_API, cfg: rawptr, query: cstring) -> (string, bool) {
		if api == nil || api.FcNameParse == nil {return "", false}
		pat := api.FcNameParse(query)
		if pat == nil {return "", false}
		defer api.FcPatternDestroy(pat)
		_ = api.FcConfigSubstitute(cfg, pat, 0) // FcMatchPattern = 0
		api.FcDefaultSubstitute(pat)
		res: FcResult
		matched := api.FcFontMatch(cfg, pat, &res)
		if matched == nil {return "", false}
		defer api.FcPatternDestroy(matched)
		file: cstring
		if api.FcPatternGetString(matched, "file", 0, &file) != .Match || file == nil {return "", false}
		cloned, err := strings.clone(string(file), context.temp_allocator)
		return cloned, err == nil && cloned != ""
	}

	@(private)
	init_system_fonts :: proc(state: ^State) -> (primary: Font, ok: bool) {
		primary = INVALID_FONT
		primary_path := ""
		fallback_paths := make([dynamic]string, 0, 8, context.temp_allocator)

		if lib, lib_ok := dynlib.load_library("libfontconfig.so.1"); lib_ok {
			defer dynlib.unload_library(lib)
			api := Fontconfig_API{
				lib                      = lib,
				FcInitLoadConfigAndFonts = cast(proc "c" () -> rawptr)(dynlib.symbol_address(lib, "FcInitLoadConfigAndFonts") or_else nil),
				FcNameParse              = cast(proc "c" (cstring) -> ^FcPattern)(dynlib.symbol_address(lib, "FcNameParse") or_else nil),
				FcConfigSubstitute       = cast(proc "c" (rawptr, ^FcPattern, c.int) -> c.int)(dynlib.symbol_address(lib, "FcConfigSubstitute") or_else nil),
				FcDefaultSubstitute      = cast(proc "c" (^FcPattern))(dynlib.symbol_address(lib, "FcDefaultSubstitute") or_else nil),
				FcFontMatch              = cast(proc "c" (rawptr, ^FcPattern, ^FcResult) -> ^FcPattern)(dynlib.symbol_address(lib, "FcFontMatch") or_else nil),
				FcPatternGetString       = cast(proc "c" (^FcPattern, cstring, c.int, ^cstring) -> FcResult)(dynlib.symbol_address(lib, "FcPatternGetString") or_else nil),
				FcPatternDestroy         = cast(proc "c" (^FcPattern))(dynlib.symbol_address(lib, "FcPatternDestroy") or_else nil),
				FcConfigDestroy          = cast(proc "c" (rawptr))(dynlib.symbol_address(lib, "FcConfigDestroy") or_else nil),
			}
			if api.FcInitLoadConfigAndFonts != nil && api.FcFontMatch != nil && api.FcPatternGetString != nil && api.FcPatternDestroy != nil {
				cfg := api.FcInitLoadConfigAndFonts()
				defer if cfg != nil && api.FcConfigDestroy != nil {api.FcConfigDestroy(cfg)}
				if p, pok := fc_match_path(&api, cfg, "sans-serif:weight=regular:slant=roman"); pok {
					if c_path, err := strings.clone_to_cstring(p, context.temp_allocator); err == nil {
						if h, hok := try_load_system_font(state, c_path); hok {
							primary = h
							primary_path = p
						}
					}
				}
				for q in ([?]cstring{
					"emoji",
					"sans-serif:lang=ja",
					"sans-serif:lang=zh-cn",
					"sans-serif:lang=ko",
					"sans-serif:lang=ar",
					"Noto Sans Symbols 2",
				}) {
					if p, pok := fc_match_path(&api, cfg, q); pok {
						append(&fallback_paths, p)
					}
				}
			}
		}

		if primary == INVALID_FONT {
			static_primaries := [?]string{
				"/usr/share/fonts/noto/NotoSans-Regular.ttf",
				"/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
				"/usr/share/fonts/TTF/DejaVuSans.ttf",
				"/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
				"/usr/share/fonts/liberation/LiberationSans-Regular.ttf",
				"/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
			}
			for cand in static_primaries {
				c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
				if err != nil {continue}
				if h, hok := try_load_system_font(state, c_path); hok {
					primary = h
					primary_path = cand
					break
				}
			}
		}
		if primary == INVALID_FONT {return INVALID_FONT, false}

		for extra in ([?]string{
			"/usr/share/fonts/noto/NotoColorEmoji.ttf",
			"/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf",
		}) {
			append(&fallback_paths, extra)
		}
		attach_system_fallbacks(state, primary, primary_path, fallback_paths[:])
		if state.fonts.font_default == primary {
			state.fonts.font_default = DEFAULT_FONT
		}
		return primary, true
	}
} else when ODIN_PLATFORM_SUBTARGET == .Android {
	@(private)
	AFontMatcher_Create_Proc :: #type proc "c" () -> rawptr
	@(private)
	AFontMatcher_Destroy_Proc :: #type proc "c" (matcher: rawptr)
	@(private)
	AFontMatcher_SetStyle_Proc :: #type proc "c" (matcher: rawptr, weight: u16, italic: bool)
	@(private)
	AFontMatcher_Match_Proc :: #type proc "c" (matcher: rawptr, family_name: cstring, text: [^]u16, text_length: u32, run_length_out: ^u32) -> rawptr
	@(private)
	AFont_GetFontFilePath_Proc :: #type proc "c" (font: rawptr) -> cstring
	@(private)
	AFont_Close_Proc :: #type proc "c" (font: rawptr)

	@(private)
	android_match_font_path :: proc(
		matcher: rawptr,
		match_fn: AFontMatcher_Match_Proc,
		get_path_fn: AFont_GetFontFilePath_Proc,
		close_fn: AFont_Close_Proc,
		sample: []u16,
	) -> string {
		if matcher == nil || match_fn == nil || get_path_fn == nil || close_fn == nil || len(sample) == 0 {
			return ""
		}
		run_len: u32 = 0
		afont := match_fn(matcher, "sans-serif", raw_data(sample), u32(len(sample)), &run_len)
		if afont == nil {return ""}
		defer close_fn(afont)
		c_path := get_path_fn(afont)
		if c_path == nil {return ""}
		path, err := strings.clone_from_cstring(c_path, context.temp_allocator)
		if err != nil {return ""}
		return path
	}

	@(private)
	init_system_fonts :: proc(state: ^State) -> (primary: Font, ok: bool) {
		primary = INVALID_FONT
		primary_path := ""

		fallback_paths := make([dynamic]string, 0, 16, context.temp_allocator)

		if lib, lib_ok := dynlib.load_library("libandroid.so"); lib_ok {
			defer dynlib.unload_library(lib)
			create_fn := cast(AFontMatcher_Create_Proc)dynlib.symbol_address(lib, "AFontMatcher_create")
			destroy_fn := cast(AFontMatcher_Destroy_Proc)dynlib.symbol_address(lib, "AFontMatcher_destroy")
			set_style_fn := cast(AFontMatcher_SetStyle_Proc)dynlib.symbol_address(lib, "AFontMatcher_setStyle")
			match_fn := cast(AFontMatcher_Match_Proc)dynlib.symbol_address(lib, "AFontMatcher_match")
			get_path_fn := cast(AFont_GetFontFilePath_Proc)dynlib.symbol_address(lib, "AFont_getFontFilePath")
			close_fn := cast(AFont_Close_Proc)dynlib.symbol_address(lib, "AFont_close")

			if create_fn != nil && destroy_fn != nil && match_fn != nil && get_path_fn != nil && close_fn != nil {
				matcher := create_fn()
				if matcher != nil {
					defer destroy_fn(matcher)
					if set_style_fn != nil {
						set_style_fn(matcher, 400, false)
					}

					latin_sample := [?]u16{'A', 'a'}
					matched_primary := android_match_font_path(matcher, match_fn, get_path_fn, close_fn, latin_sample[:])
					if matched_primary != "" {
						c_path, err := strings.clone_to_cstring(matched_primary, context.temp_allocator)
						if err == nil {
							if h, hok := try_load_system_font(state, c_path); hok {
								primary = h
								primary_path = matched_primary
							}
						}
					}

					// Query non-emoji script fallbacks via AFontMatcher so Samsung/AOSP system fonts are resolved dynamically.
					script_samples := [?][2]u16{
						{'\u2605', ' '}, // Symbols (★)
						{0xAC00, ' '},   // Hangul (가)
						{0x3042, ' '},   // Hiragana (あ)
						{0x4E2D, ' '},   // CJK (中)
						{0x0627, ' '},   // Arabic (ا)
						{0x05D0, ' '},   // Hebrew (א)
						{0x0905, ' '},   // Devanagari (अ)
						{0x0414, ' '},   // Cyrillic (Д)
						{0x03A9, ' '},   // Greek (Ω)
						{0x0E01, ' '},   // Thai (ก)
					}
					for &sample in script_samples {
						if p := android_match_font_path(matcher, match_fn, get_path_fn, close_fn, sample[:1]); p != "" {
							append(&fallback_paths, p)
						}
					}
				}
			}
		}

		// Last-resort static fallback for Android < API 29 where AFontMatcher is unavailable.
		if primary == INVALID_FONT {
			primaries := [?]string{
				"/system/fonts/RobotoStatic-Regular.ttf",
				"/system/fonts/Roboto-Regular.ttf",
				"/system/fonts/DroidSans.ttf",
			}
			for cand in primaries {
				c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
				if err != nil {continue}
				if h, hok := try_load_system_font(state, c_path); hok {
					primary = h
					primary_path = cand
					break
				}
			}
		}
		if primary == INVALID_FONT {return INVALID_FONT, false}

		attach_system_fallbacks(state, primary, primary_path, fallback_paths[:])
		if state.fonts.font_default == primary {
			state.fonts.font_default = DEFAULT_FONT
		}
		return primary, true
	}
} else when ODIN_OS == .Windows {
	@(private)
	init_system_fonts :: proc(state: ^State) -> (primary: Font, ok: bool) {
		primary = INVALID_FONT
		primary_path := ""
		primaries := [?]string{
			`C:\Windows\Fonts\segoeui.ttf`,
			`C:\Windows\Fonts\arial.ttf`,
		}
		for cand in primaries {
			c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
			if err != nil {continue}
			if h, hok := try_load_system_font(state, c_path); hok {
				primary = h
				primary_path = cand
				break
			}
		}
		if primary == INVALID_FONT {return INVALID_FONT, false}

		fallbacks := [?]string{
			`C:\Windows\Fonts\seguiemj.ttf`,
			`C:\Windows\Fonts\seguisym.ttf`,
			`C:\Windows\Fonts\YuGothR.ttc`,
			`C:\Windows\Fonts\msyh.ttc`,
			`C:\Windows\Fonts\malgun.ttf`,
		}
		attach_system_fallbacks(state, primary, primary_path, fallbacks[:])
		if state.fonts.font_default == primary {
			state.fonts.font_default = DEFAULT_FONT
		}
		return primary, true
	}
} else {
	@(private)
	init_system_fonts :: proc(_: ^State) -> (Font, bool) {
		return INVALID_FONT, false
	}
}
