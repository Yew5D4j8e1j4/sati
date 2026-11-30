package sati

import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import SDL "vendor:sdl3"
import SDL_TTF "vendor:sdl3/ttf"

Font :: distinct u16

FONT_DEFAULT :: Font(0)

FONT_COUNT_MAX :: 16

@(private)
FONT_HANDLE_LIMIT :: 0xffff

FONT_POINT_SIZE_DEFAULT :: f32(20)

Font_Options :: struct {

	path:       cstring,
	data:       []u8,
	point_size: f32,
}

@(private)
Font_Entry :: struct {
	handle: Font,
	font:   ^SDL_TTF.Font,

	stream: ^SDL.IOStream,

	pixel_size: u16,
	fallbacks: [FONT_COUNT_MAX]^Font_Entry,
}

Fonts :: struct {
	fonts: [FONT_COUNT_MAX]Font_Entry,
	font_count: u32,
	font_default: Font,
	font_handle_next: u16,
	ttf_initialized: bool,
	measure_cache_dirty: bool,
	revision: u64,
	engine: SDL_TTF.TextEngine,
}

Glyph_Key :: struct {
	font: Font,
	index: u32,
	pixel_size: u16,
}

Text_Glyph :: struct {
	key: Glyph_Key,
	source: Bounds,
	bounds: Bounds,
}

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

Text_Run :: struct {
	clusters: []Text_Cluster,
	visual_order: []int,
	glyphs: []Text_Glyph,
	width, height: f32,
}

Glyph_Bitmap :: struct {
	pixels: []u8,
	width, height: int,
}

// SDL_ttf supplies the same shaped draw operations for measuring and painting.
// This engine captures positions only; it never allocates GPU resources.
font_engine_create :: proc "c" (data: rawptr, text: ^SDL_TTF.Text) -> bool {
	text.internal.engine_text = data
	return true
}

font_engine_destroy :: proc "c" (data: rawptr, text: ^SDL_TTF.Text) {
	text.internal.engine_text = nil
}

@(private)
font_cluster_index :: proc(clusters: []SDL_TTF.SubString, offset: int) -> int {
	// The byte offset is usually also the index for ASCII without ligatures.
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

font_shape :: proc(fonts: ^Fonts, id: u16, size: u16, density, spacing: f32,
	value: string, allocator: mem.Allocator, positions: bool = true, editable: ^Text_Run_Buffer = nil, right_to_left := false) -> (Text_Run, bool) {
	entry, handle := font_resolve(fonts, id)
	requested_size := math.round(f32(size) * density)
	if entry == nil || size == 0 || !(density > 0 && requested_size <= f32(max(u16))) {return {}, false}
	pixel_size := u16(max(requested_size, 1))
	if !font_ensure_pixel_size(entry, pixel_size) { return {}, false }
	for fallback in entry.fallbacks {
		if fallback != nil && !font_ensure_pixel_size(fallback, pixel_size) {return {}, false}
	}
	if fonts.engine.version == 0 {
		fonts.engine = {
			version = u32(size_of(SDL_TTF.TextEngine)), userdata = fonts,
			CreateText = font_engine_create, DestroyText = font_engine_destroy,
		}
	}
	geometry := editable != nil
	if geometry && len(value) == 0 {return {height = f32(SDL_TTF.GetFontHeight(entry.font)) / density}, true}
	if geometry && len(value) > int(max(i32)) {return {}, false}
	line := value
	flattened: []u8
	defer if flattened != nil {delete(flattened, allocator)}
	for i in 0 ..< len(value) {
		ch := value[i]
		if ch != '\r' && ch != '\n' {continue}
		if geometry {return {}, false}
		// Clay only leaves line breaks in a draw run for no-wrap text. SDL_ttf
		// would split the run again, so display each hard break as one space.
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
	text := SDL_TTF.CreateText(&fonts.engine, entry.font, raw_data(line), c.size_t(len(line)))
	if text == nil { return {}, false }
	defer SDL_TTF.DestroyText(text)
	if right_to_left && !SDL_TTF.SetTextDirection(text, .RTL) {return {}, false}
	if (geometry || spacing != 0) && len(line) > 0 {
		last := line[len(line) - 1]
		// SDL_ttf otherwise combines an entire trailing whitespace run into
		// one cluster, even though those spaces still contribute to its width.
		if (last == ' ' || last == '\t') && !SDL_TTF.SetTextWrapWhitespaceVisible(text, true) {
			return {}, false
		}
	}
	if !SDL_TTF.UpdateText(text) { return {}, false }
	width, height: c.int
	if !SDL_TTF.GetTextSize(text, &width, &height) { return {}, false }
	run := Text_Run{width = f32(width) / density, height = f32(height) / density}
	data := text.internal
	clusters: []SDL_TTF.SubString
	// Clay passes one laid-out line at a time; glyph offsets are line-relative.
	if (geometry || spacing != 0) && text.num_lines == 1 {
		clusters = data.clusters[:int(data.num_clusters)]
		// SDL_ttf keeps spaces in the shaped clusters even when there is no
		// glyph to draw. The zero-length caret entries at the end are not gaps.
		for len(clusters) > 0 && clusters[len(clusters) - 1].length == 0 {
			clusters = clusters[:len(clusters) - 1]
		}
		run.width += f32(max(len(clusters) - 1, 0)) * spacing
	}
	if geometry {
		if text.num_lines != 1 || len(clusters) == 0 {return {}, false}
		if !font_cluster_advances(&run, editable, clusters, len(line), density, spacing) {return {}, false}
	}
	if !positions { return run, true }
	op_count := int(data.num_ops)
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
	for operation_index in 0 ..< int(data.num_ops) {
		operation := data.ops[operation_index]
		if operation.cmd != .COPY { continue }
		copy := operation.copy
		if len(clusters) > 1 && copy.text_offset != text_offset_previous {
			text_offset_previous = copy.text_offset
			cluster_index := font_cluster_index(clusters, int(copy.text_offset))
			cluster_shift = 0
			if cluster_index >= 0 {
				if geometry {
					cluster_index = run.clusters[cluster_index].visual_index
				} else if clusters[cluster_index].flags.direction == u8(SDL_TTF.Direction.RTL) {
					cluster_index = len(clusters) - 1 - cluster_index
				}
				cluster_shift = f32(cluster_index) * spacing
			}
		}
		// All fonts available through Sati are registered here; no backend font pointers escape.
		glyph_handle := handle
		if copy.glyph_font != entry.font {
			found := false
			for candidate in fonts.fonts {
				if candidate.font == copy.glyph_font {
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
		glyphs[glyph_count] = {
			key = {glyph_handle, copy.glyph_index, pixel_size},
			source = {f32(copy.src.x), f32(copy.src.y), f32(copy.src.w), f32(copy.src.h)},
			bounds = {
				f32(copy.dst.x) / density + cluster_shift,
				f32(copy.dst.y) / density,
				f32(copy.dst.w) / density, f32(copy.dst.h) / density,
			},
		}
		glyph_count += 1
	}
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
			rtl = cluster.flags.direction == u8(SDL_TTF.Direction.RTL)}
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

font_rasterize :: proc(fonts: ^Fonts, key: Glyph_Key,
	allocator: mem.Allocator) -> (Glyph_Bitmap, bool) {
	entry := font_entry(fonts, key.font)
	if entry == nil || !font_ensure_pixel_size(entry, key.pixel_size) { return {}, false }
	image := SDL_TTF.GetGlyphImageForIndex(entry.font, key.index, nil)
	if image == nil { return {}, false }
	defer SDL.DestroySurface(image)
	surface := SDL.ConvertSurface(image, .ARGB8888)
	if surface == nil { return {}, false }
	defer SDL.DestroySurface(surface)
	pixels, error := make([]u8, int(surface.w) * int(surface.h), allocator)
	if error != nil { return {}, false }
	if !SDL.LockSurface(surface) { delete(pixels, allocator); return {}, false }
	defer SDL.UnlockSurface(surface)
	source := cast([^]u8)surface.pixels
	for y in 0 ..< int(surface.h) {
		for x in 0 ..< int(surface.w) {
			pixel := (cast([^]u32)source[y * int(surface.pitch):])[x]
			pixels[y * int(surface.w) + x] = u8(pixel >> 24)
		}
	}
	return {pixels, int(surface.w), int(surface.h)}, true
}

load_font :: proc(options: Font_Options, ui: ^Context = nil) -> (Font, Error) {
	owner := state_find(ui)
	if owner == nil || owner.in_frame {return FONT_DEFAULT, .Invalid_Options}
	state := &owner.fonts
	has_path := options.path != nil
	has_data := len(options.data) > 0
	if has_path == has_data {
		log_error(
			"Sati: load_font needs exactly one source",
			"set Font_Options.path or Font_Options.data, not both and not neither",
			"use path for a file beside the executable, data for embedded bytes",
		)
		return FONT_DEFAULT, .Invalid_Options
	}
	if !state.ttf_initialized {

		if !SDL_TTF.Init() {
			log_error(
				"SDL_ttf: failed to initialize",
				sdl_error(),
				"check the SDL_ttf installation",
			)
			return FONT_DEFAULT, .Font_Init
		}
		state.ttf_initialized = true
	}

	point_size := options.point_size > 0 ? options.point_size : FONT_POINT_SIZE_DEFAULT
	font: ^SDL_TTF.Font
	stream: ^SDL.IOStream
	if has_path {
		font = SDL_TTF.OpenFont(options.path, point_size)
	} else {
		stream = SDL.IOFromConstMem(raw_data(options.data), uint(len(options.data)))
		if stream == nil {
			log_error(
				"SDL: failed to open the embedded font bytes",
				sdl_error(),
				"the read-only IOStream could not be allocated",
			)
			return FONT_DEFAULT, .Out_Of_Memory
		}

		font = SDL_TTF.OpenFontIO(stream, false, point_size)
		if font == nil {
			SDL.CloseIO(stream)
		}
	}
	if font == nil {
		help := "check that Font_Options.data is a complete font file"
		if has_path {
			help = "check Font_Options.path relative to the working directory"
		}
		log_error(
			"SDL_ttf: failed to open a font face",
			sdl_error(),
			help,
		)
		return FONT_DEFAULT, .Font_Load
	}

	handle, error := font_add(state, font, stream)
	if error != .None {
		log_error(
			"Sati: could not register the font",
			fmt.tprintf("%d faces are already loaded", state.font_count),
			"destroy a font that is no longer in use before loading another",
		)
		SDL_TTF.CloseFont(font)
		if stream != nil {
			SDL.CloseIO(stream)
		}
		return FONT_DEFAULT, error
	}
	if state.font_default == FONT_DEFAULT {
		state.font_default = handle
	}

	state.measure_cache_dirty = true
	state.revision += 1
	return handle, .None
}

destroy_font :: proc(font: Font, ui: ^Context = nil) -> Error {
	owner := state_find(ui)
	if owner == nil || owner.in_frame {return .Invalid_Options}
	state := &owner.fonts
	if font == FONT_DEFAULT {
		log_error(
			"Sati: destroy_font received the default sentinel",
			"font id zero is an alias for the context default, not a loaded face",
			"pass a handle returned by load_font",
		)
		return .Invalid_Options
	}
	entry := font_entry(state, font)
	if entry == nil {
		log_error(
			fmt.tprintf("Sati: font %d is not loaded", u32(font)),
			"the handle is zero, was already destroyed, or belongs to another context",
			"use the handle returned by load_font on this context",
		)
		return .Font_Not_Loaded
	}
	for &primary in state.fonts {
		for &fallback in primary.fallbacks {
			if fallback == entry {
				SDL_TTF.RemoveFallbackFont(primary.font, entry.font)
				fallback = nil
			}
		}
	}
	SDL_TTF.ClearFallbackFonts(entry.font)
	SDL_TTF.CloseFont(entry.font)
	if entry.stream != nil {
		SDL.CloseIO(entry.stream)
	}
	entry^ = {}
	state.font_count -= 1
	if state.font_default == font {
		state.font_default = FONT_DEFAULT
	}
	state.measure_cache_dirty = true
	state.revision += 1
	return .None
}

// Try the fallback when the primary face lacks a glyph. Add faces in priority
// order, between frames. FONT_DEFAULT may name the currently loaded primary.
font_fallback_add :: proc(primary, fallback: Font, ui: ^Context = nil) -> bool {
	owner := state_find(ui)
	if owner == nil || owner.in_frame {return false}
	entry, _ := font_resolve(&owner.fonts, u16(primary))
	other := font_entry(&owner.fonts, fallback)
	if entry == nil || other == nil || entry == other {return false}
	for current in entry.fallbacks {if current == other {return true}}
	for &slot in entry.fallbacks {
		if slot == nil {
			if !SDL_TTF.AddFallbackFont(entry.font, other.font) {return false}
			slot = other
			owner.fonts.measure_cache_dirty = true
			owner.fonts.revision += 1
			return true
		}
	}
	return false
}

set_default_font :: proc(font: Font, ui: ^Context = nil) -> Error {
	owner := state_find(ui)
	if owner == nil || owner.in_frame {return .Invalid_Options}
	state := &owner.fonts
	if font != FONT_DEFAULT && font_entry(state, font) == nil {
		log_error(
			fmt.tprintf("Sati: font %d is not loaded", u32(font)),
			"the default can only name a face registered on this context",
			"load the font first, or pass FONT_DEFAULT to clear it",
		)
		return .Font_Not_Loaded
	}
	if state.font_default == font {
		return .None
	}
	state.font_default = font

	state.measure_cache_dirty = true
	state.revision += 1
	return .None
}

default_font :: proc(ui: ^Context = nil) -> Font {
	return get_state(ui).fonts.font_default
}

@(private)
font_add :: proc(state: ^Fonts, font: ^SDL_TTF.Font,
	stream: ^SDL.IOStream) -> (Font, Error) {
	if state == nil || font == nil {return FONT_DEFAULT, .Invalid_Options}
	if state.font_count == FONT_COUNT_MAX {
		return FONT_DEFAULT, .Font_Table_Full
	}
	if u32(state.font_handle_next) >= u32(FONT_HANDLE_LIMIT) {
		return FONT_DEFAULT, .Font_Table_Full
	}
	handle := Font(state.font_handle_next)
	for font_index in 0 ..< FONT_COUNT_MAX {
		if state.fonts[font_index].handle == FONT_DEFAULT {
			state.fonts[font_index] = {handle = handle, font = font, stream = stream}
			state.font_count += 1
			state.font_handle_next += 1
			return handle, .None
		}
	}
	return FONT_DEFAULT, .Font_Table_Full
}

@(private)
font_entry :: proc(state: ^Fonts, handle: Font) -> ^Font_Entry {
	if handle == FONT_DEFAULT {
		return nil
	}
	for font_index in 0 ..< FONT_COUNT_MAX {
		if state.fonts[font_index].handle == handle {
			return &state.fonts[font_index]
		}
	}
	return nil
}

@(private)
font_resolve :: proc(state: ^Fonts, id: u16) -> (^Font_Entry, Font) {
	handle := Font(id)
	if handle == FONT_DEFAULT {
		handle = state.font_default
	}
	if handle == FONT_DEFAULT {
		return nil, FONT_DEFAULT
	}
	return font_entry(state, handle), handle
}

@(private)
font_ensure_pixel_size :: proc(entry: ^Font_Entry, pixel_size: u16) -> bool {
	if entry == nil || pixel_size == 0 {return false}
	if entry.pixel_size == pixel_size {
		return true
	}
	if !SDL_TTF.SetFontSize(entry.font, f32(pixel_size)) {

		entry.pixel_size = 0
		return false
	}
	entry.pixel_size = pixel_size
	return true
}

@(private)
font_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	for entry in state.fonts {
		if entry.font != nil {SDL_TTF.ClearFallbackFonts(entry.font)}
	}
	for font_index in 0 ..< FONT_COUNT_MAX {
		entry := &state.fonts[font_index]
		if entry.handle == FONT_DEFAULT {
			continue
		}
		SDL_TTF.CloseFont(entry.font)
		if entry.stream != nil {
			SDL.CloseIO(entry.stream)
		}
		entry^ = {}
	}
	state.font_count = 0
	state.font_default = FONT_DEFAULT
	if state.ttf_initialized {
		SDL_TTF.Quit()
		state.ttf_initialized = false
	}
}
