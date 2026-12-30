package sati

import render "renderer"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:dynlib"

Font :: render.Font
DEFAULT_FONT :: 0
INVALID_FONT :: max(u16)
@(private)
SYSTEM_EMOJI_FONT :: max(u16) - 1

DEFAULT_FONT_POINT_SIZE :: 20

Font_Hinting :: enum {Default, Light}

Font_Weight :: enum u16 {
	Thin     = 100,
	Light    = 300,
	Regular  = 400,
	Medium   = 500,
	SemiBold = 600,
	Bold     = 700,
	Black    = 900,
}

Font_Style :: enum u8 {
	Normal,
	Italic,
}

@(private)
Font_Style_Key :: struct {
	base:   Font,
	weight: Font_Weight,
	style:  Font_Style,
}

@(private)
Font_Entry :: struct {
	handle:       Font,
	path:         cstring,
	face_index:   int,
	memory_bytes: []u8,
	fallbacks:    [dynamic]Font,
}

@(private)
Font_Run_Key :: struct {
	text: string,
	font: Font,
	pixel_size: u16,
	density, spacing: u32,
	right_to_left: bool,
	editable:      bool,
}

@(private)
Font_Run_Entry :: struct {
	run:            Text_Run,
	last_frame:     u64,
	positioned:     bool,
	has_max_word:   bool,
	max_word_width: f32,
}

@(private)
FONT_RUN_CACHE_TTL_FRAMES :: 300
@(private)
FONT_RUN_CACHE_SOFT_CAP   :: 4096

@(private)
Paragraph_Key :: struct {
	text:          string,
	font:          Font,
	pixel_size:    u16,
	density:       u32,
	spacing:       u32,
	line_height:   u16,
	wrap_mode:     Text_Wrap_Mode,
	ellipsis:      bool,
	right_to_left: bool,
	width_q:       i32, // quantized to 1/4 px, or -1 when width-independent
}

@(private)
Paragraph_Entry :: struct {
	lines:      []Text_Run,
	height:     f32,
	last_frame: u64,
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
	paragraphs: map[Paragraph_Key]Paragraph_Entry,
	runs_revision: u64,
	fonts: [dynamic]Font_Entry,
	builtin_font: Font,
	font_default: Font,
	measure_cache_dirty: bool,
	revision: u64,
	system_emojis: map[u32]string,
	system_emoji_ids: map[string]u32,
	cpu_ft_cache: CPU_Font_Cache,
	text_backend: Text_Backend,
	style_variants: map[Font_Style_Key]Font,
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
	}
	key := Font_Run_Key{
		text = value, font = handle, pixel_size = pixel_size,
		density = transmute(u32)density, spacing = transmute(u32)spacing, right_to_left = right_to_left,
		editable = editable != nil,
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
		positions, editable, right_to_left)
	if !ok {return run, false}
	persistent := fonts.fonts.allocator
	owned, copied := font_run_clone(run, persistent)
	if !copied {return run, true}
	if cached == nil {
		text, text_error := strings.clone(value, persistent)
		if text_error != nil {font_run_free(owned, persistent); return run, true}
		key.text = text
		_, slot, _, entry_error := map_entry(&fonts.runs, key)
		if entry_error != nil {
			font_run_free(owned, persistent)
			delete(text, persistent)
			return run, true
		}
		cached = slot
	} else {
		font_run_free(cached.run, persistent)
	}
	cached^ = {run = owned, last_frame = fonts.frame, positioned = positions}
	return owned, true
}

@(private)
font_run_clone :: proc(run: Text_Run, allocator: mem.Allocator) -> (owned: Text_Run, ok: bool) {
	owned = {width = run.width, height = run.height, ascent = run.ascent}
	defer if !ok {font_run_free(owned, allocator); owned = {}}
	err: mem.Allocator_Error
	owned.glyphs, err = slice.clone(run.glyphs, allocator)
	if err != nil {return}
	owned.clusters, err = slice.clone(run.clusters, allocator)
	if err != nil {return}
	owned.visual_order, err = slice.clone(run.visual_order, allocator)
	ok = err == nil
	return
}

@(private)
font_run_free :: proc(run: Text_Run, allocator: mem.Allocator) {
	delete(run.glyphs, allocator)
	delete(run.clusters, allocator)
	delete(run.visual_order, allocator)
}

@(private)
paragraph_entry_free :: proc(entry: Paragraph_Entry, allocator: mem.Allocator) {
	for run in entry.lines {
		font_run_free(run, allocator)
	}
	delete(entry.lines, allocator)
}

@(private)
font_runs_prune :: proc(fonts: ^Fonts, release_all := false) {
	allocator := fonts.fonts.allocator
	if release_all || fonts.runs_revision != fonts.revision {
		fonts.stats.cache_evictions += u64(len(fonts.runs))
		for key, entry in fonts.runs {
			delete(key.text, allocator)
			font_run_free(entry.run, allocator)
		}
		clear(&fonts.runs)
		for pkey, pentry in fonts.paragraphs {
			delete(pkey.text, allocator)
			paragraph_entry_free(pentry, allocator)
		}
		clear(&fonts.paragraphs)
		fonts.runs_revision = fonts.revision
		return
	}
	ttl: u64 = len(fonts.runs) > FONT_RUN_CACHE_SOFT_CAP ? 1 : FONT_RUN_CACHE_TTL_FRAMES
	for key, entry in fonts.runs {
		if fonts.frame - entry.last_frame <= ttl {continue}
		fonts.stats.cache_evictions += 1
		delete_key(&fonts.runs, key)
		delete(key.text, allocator)
		font_run_free(entry.run, allocator)
	}
	pttl: u64 = len(fonts.paragraphs) > FONT_RUN_CACHE_SOFT_CAP ? 1 : FONT_RUN_CACHE_TTL_FRAMES
	for pkey, pentry in fonts.paragraphs {
		if fonts.frame - pentry.last_frame <= pttl {continue}
		delete_key(&fonts.paragraphs, pkey)
		delete(pkey.text, allocator)
		paragraph_entry_free(pentry, allocator)
	}
}

@(private)
font_shape_uncached :: proc(fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16, density, spacing: f32,
	value: string, allocator: mem.Allocator, positions: bool, editable: ^Text_Run_Buffer,
	right_to_left: bool,
) -> (Text_Run, bool) {
	if fonts.text_backend.shape_run != nil {
		return fonts.text_backend.shape_run(fonts.text_backend.data, fonts, entry, pixel_size, density, spacing, value, allocator, positions, editable, right_to_left)
	}
	return {}, false
}

@(private)
font_rasterize :: proc(fonts: ^Fonts, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool) {
	if fonts != nil && fonts.text_backend.rasterize_glyph != nil {
		return fonts.text_backend.rasterize_glyph(fonts.text_backend.data, key, pixels)
	}
	return {}, false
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
	if !context_state.headless && !on_window_thread(context_state) {
		log_error("Sati: cannot load font from this thread", "native font loading must run on the main thread", "load the font on the main thread between frames")
		return INVALID_FONT, .Invalid_Options
	}
	state := &context_state.fonts
	size := point_size > 0 ? point_size : DEFAULT_FONT_POINT_SIZE
	when ODIN_OS == .Linux {
		if state.text_backend.shape_run != nil {
			// Native HarfBuzz + FreeType path: zero SDL_ttf / SDL_IOStream overhead.
			ft_check: ^render.FT_Font
			ft_ok: bool
			if path != nil {
				ft_check, ft_ok = render.ft_open(path, int(size) * 64, face_index, context.temp_allocator)
			} else {
				ft_check, ft_ok = render.ft_open_memory(data, int(size) * 64, face_index, context.temp_allocator)
			}
			if !ft_ok {
				if !quiet {
					help := path != nil ? "check the font path relative to the working directory" : "check that the font bytes are a complete font file"
					log_error(path != nil ? fmt.tprintf("FreeType: failed to open font %s", string(path)) : "FreeType: failed to open embedded font", "", help)
				}
				return INVALID_FONT, .Font_Load
			}
			render.ft_close(ft_check)
			handle, error := font_add(state, path, face_index, data)
			if error != .None {return INVALID_FONT, error}
			if !quiet {
				if state.builtin_font == DEFAULT_FONT {_ = init_builtin_font(context_state)}
				inherit_builtin_fallbacks(state, handle)
			}
			if state.font_default == DEFAULT_FONT {state.font_default = handle}
			state.measure_cache_dirty = true
			state.revision += 1
			request_frame(ctx)
			return handle, .None
		}
	} else when ODIN_OS == .Windows {
		if state.text_backend.shape_run != nil {
			if !win_validate_font_source(path, data, face_index) {
				if !quiet {
					help := path != nil ? "check the font path relative to the working directory" : "check that the font bytes are a complete font file"
					log_error(path != nil ? fmt.tprintf("Font: failed to open font %s", string(path)) : "Font: failed to open embedded font", "", help)
				}
				return INVALID_FONT, .Font_Load
			}
			handle, error := font_add(state, path, face_index, data)
			if error != .None {return INVALID_FONT, error}
			if !quiet {
				if state.builtin_font == DEFAULT_FONT {_ = init_builtin_font(context_state)}
				inherit_builtin_fallbacks(state, handle)
			}
			if state.font_default == DEFAULT_FONT {state.font_default = handle}
			state.measure_cache_dirty = true
			state.revision += 1
			request_frame(ctx)
			return handle, .None
		}
	} else when ODIN_OS == .JS {
		if state.text_backend.shape_run != nil {
			if path == nil && len(data) == 0 {
				if !quiet {
					log_error("WebFont: empty font source", "", "pass a CSS family name or embedded font bytes")
				}
				return INVALID_FONT, .Font_Load
			}
			handle, error := font_add(state, path, face_index, data)
			if error != .None {return INVALID_FONT, error}
			if !quiet {
				if state.builtin_font == DEFAULT_FONT {_ = init_builtin_font(context_state)}
				inherit_builtin_fallbacks(state, handle)
			}
			if state.font_default == DEFAULT_FONT {state.font_default = handle}
			state.measure_cache_dirty = true
			state.revision += 1
			request_frame(ctx)
			return handle, .None
		}
	}
	return INVALID_FONT, .Font_Init
}

@(private)
inherit_builtin_fallbacks :: proc(state: ^Fonts, handle: Font) {
	if state == nil || state.builtin_font == DEFAULT_FONT || handle == state.builtin_font {return}
	builtin := font_entry(state, state.builtin_font)
	target := font_entry(state, handle)
	if builtin == nil || target == nil {return}
	// Copy system fallback chain (symbols, emoji, CJK, etc.) so user-loaded fonts never show tofu boxes.
	for fb in builtin.fallbacks {
		if fb == handle {continue}
		exists := false
		for cur in target.fallbacks {
			if cur == fb {exists = true; break}
		}
		if !exists {
			append(&target.fallbacks, fb)
		}
	}
}

register_font_style :: proc(base: Font, weight: Font_Weight, style: Font_Style, variant: Font, ctx: ^Context = nil) -> bool {
	context_state := get_context_state(ctx)
	if context_state == nil || variant == INVALID_FONT {return false}
	resolved_base := base
	if resolved_base == DEFAULT_FONT {
		resolved_base = context_state.fonts.font_default != DEFAULT_FONT ? context_state.fonts.font_default : context_state.fonts.builtin_font
	}
	context_state.fonts.style_variants[{resolved_base, weight, style}] = variant
	return true
}

resolve_font_style :: proc(base: Font, weight: Font_Weight, style: Font_Style, ctx: ^Context = nil) -> Font {
	context_state := get_context_state(ctx)
	if context_state == nil {return base}
	resolved_base := base
	if resolved_base == DEFAULT_FONT {
		resolved_base = context_state.fonts.font_default != DEFAULT_FONT ? context_state.fonts.font_default : context_state.fonts.builtin_font
	}
	if v, ok := context_state.fonts.style_variants[{resolved_base, weight, style}]; ok {
		return v
	}
	if style == .Italic {
		if v, ok := context_state.fonts.style_variants[{resolved_base, .Regular, .Italic}]; ok {return v}
	}
	if weight >= .SemiBold {
		if v, ok := context_state.fonts.style_variants[{resolved_base, .Bold, .Normal}]; ok {return v}
	}
	return base
}

load_system_font :: proc(
	family: string,
	weight: Font_Weight = .Regular,
	style: Font_Style = .Normal,
	point_size: f32 = DEFAULT_FONT_POINT_SIZE,
	ctx: ^Context = nil,
) -> (Font, Error) {
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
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
				w_str := "regular"
				switch weight {
				case .Thin:     w_str = "thin"
				case .Light:    w_str = "light"
				case .Regular:  w_str = "regular"
				case .Medium:   w_str = "medium"
				case .SemiBold: w_str = "semibold"
				case .Bold:     w_str = "bold"
				case .Black:    w_str = "black"
				}
				s_str := style == .Italic ? "italic" : "roman"
				fam := len(family) > 0 ? family : "sans-serif"
				q := fmt.ctprintf("%s:weight=%s:slant=%s", fam, w_str, s_str)
				if p, pok := fc_match_path(&api, cfg, q); pok {
					if c_path, err := strings.clone_to_cstring(p, context.temp_allocator); err == nil {
						return load_font(c_path, point_size, ctx)
					}
				}
			}
		}
		return INVALID_FONT, .Font_Load
	} else {
		_ = family; _ = weight; _ = style; _ = point_size; _ = ctx
		return INVALID_FONT, .Font_Load
	}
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
	if context_state == nil || context_state.is_frame_open || context_state.is_frame_prepared || !context_state.headless && !on_window_thread(context_state) {return .Invalid_Options}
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
	for &primary in state.fonts {
		for fallback, index in primary.fallbacks {
			if fallback == font {
				ordered_remove(&primary.fallbacks, index)
				break
			}
		}
	}
	if entry.path != nil {
		delete(entry.path, state.fonts.allocator)
	}
	cpu_font_cache_evict(state, font)
	delete(entry.fallbacks)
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
	if context_state == nil || context_state.is_frame_open || context_state.is_frame_prepared || !context_state.headless && !on_window_thread(context_state) {return false}
	entry, _ := resolve_font(&context_state.fonts, primary)
	other := font_entry(&context_state.fonts, fallback)
	if entry == nil || other == nil || entry == other {return false}
	for current in entry.fallbacks {if current == fallback {return true}}
	if font_fallback_reaches(&context_state.fonts, fallback, entry.handle) {return false}
	if _, error := append(&entry.fallbacks, fallback); error != nil {
		log_error("Sati: could not register a fallback font", "allocation failed", "")
		return false
	}
	context_state.fonts.measure_cache_dirty = true
	context_state.fonts.revision += 1
	request_frame(ctx)
	return true
}

set_default_font :: proc(font: Font, ctx: ^Context = nil) -> Error {
	context_state := get_context_state(ctx)
	if context_state == nil || context_state.is_frame_open || context_state.is_frame_prepared || !context_state.headless && !on_window_thread(context_state) {return .Invalid_Options}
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
font_add :: proc(state: ^Fonts, path: cstring = nil, face_index: int = 0, memory_bytes: []u8 = nil) -> (Font, Error) {
	if state == nil || (path == nil && len(memory_bytes) == 0) {return INVALID_FONT, .Invalid_Options}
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
	entry := Font_Entry{handle = handle, path = cloned_path, face_index = face_index, memory_bytes = memory_bytes}
	entry.fallbacks.allocator = state.fonts.allocator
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
	if index < 0 || index >= len(state.fonts) || state.fonts[index].handle == DEFAULT_FONT ||
	   (state.fonts[index].path == nil && len(state.fonts[index].memory_bytes) == 0) {return nil}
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
font_shutdown :: proc(state: ^Fonts) {
	if state == nil {return}
	font_runs_prune(state, release_all = true)
	delete(state.runs)
	delete(state.paragraphs)
	cpu_font_cache_shutdown(state)
	for &entry in state.fonts {
		if entry.handle == DEFAULT_FONT {
			continue
		}
		if entry.path != nil {
			alloc := state.fonts.allocator
			if alloc.procedure == nil {alloc = context.allocator}
			delete(entry.path, alloc)
		}
		delete(entry.fallbacks)
	}
	for _, emoji_str in state.system_emojis {
		delete(emoji_str, state.fonts.allocator)
	}
	delete(state.system_emojis)
	delete(state.system_emoji_ids)
	delete(state.style_variants)
	state.system_emojis = {}
	state.system_emoji_ids = {}
	delete(state.fonts)
	state.fonts = {}
	state.builtin_font = DEFAULT_FONT
	state.font_default = DEFAULT_FONT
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
					"Noto Sans Symbols 2",
					"Noto Sans Symbols",
					"DejaVu Sans",
					"emoji",
					"sans-serif:lang=ja",
					"sans-serif:lang=zh-cn",
					"sans-serif:lang=ko",
					"sans-serif:lang=ar",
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
		// Prefer the system UI font from SPI_GETNONCLIENTMETRICS (Qt qwindowsfontdatabasebase.cpp:779-788).
		if spi_path, spi_ok := win32_resolve_default_ui_font_path(context.temp_allocator); spi_ok {
			if c_path, err := strings.clone_to_cstring(spi_path, context.temp_allocator); err == nil {
				if h, hok := try_load_system_font(state, c_path); hok {
					primary = h
					primary_path = spi_path
				}
			}
		}
		if primary == INVALID_FONT {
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
} else when ODIN_OS == .JS {
	@(private)
	init_system_fonts :: proc(state: ^State) -> (Font, bool) {
		handle, err := load_font_source("system-ui", nil, DEFAULT_FONT_POINT_SIZE, state.ctx, quiet = true)
		if err != .None || handle == INVALID_FONT {return INVALID_FONT, false}
		if state.fonts.font_default == handle {
			state.fonts.font_default = DEFAULT_FONT
		}
		return handle, true
	}
} else {
	@(private)
	init_system_fonts :: proc(_: ^State) -> (Font, bool) {
		return INVALID_FONT, false
	}
}
