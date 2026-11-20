package sati

import CLAY "../clay"
import "core:fmt"
import SDL "vendor:sdl3"
import SDL_TTF "vendor:sdl3/ttf"

Font :: distinct u16

FONT_DEFAULT :: Font(0)

MAX_FONTS :: 16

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
}

load_font :: proc(options: Font_Options, ui: ^Context = nil) -> (Font, Error) {
	state := get_state(ui)
	assert(!state.in_frame, "Sati: load fonts between frames")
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

	font_reset_measure_cache(state)
	return handle, .None
}

destroy_font :: proc(font: Font, ui: ^Context = nil) -> Error {
	state := get_state(ui)
	assert(!state.in_frame, "Sati: destroy fonts between frames")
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
	SDL_TTF.CloseFont(entry.font)
	if entry.stream != nil {
		SDL.CloseIO(entry.stream)
	}
	entry^ = {}
	state.font_count -= 1
	if state.font_default == font {
		state.font_default = FONT_DEFAULT
	}
	font_reset_measure_cache(state)
	return .None
}

set_default_font :: proc(font: Font, ui: ^Context = nil) -> Error {
	state := get_state(ui)
	assert(!state.in_frame, "Sati: change the default font between frames")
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

	font_reset_measure_cache(state)
	return .None
}

default_font :: proc(ui: ^Context = nil) -> Font {
	return get_state(ui).font_default
}

@(private)
font_add :: proc(state: ^State, font: ^SDL_TTF.Font,
	stream: ^SDL.IOStream) -> (Font, Error) {
	assert(state != nil)
	assert(font != nil)
	if state.font_count == MAX_FONTS {
		return FONT_DEFAULT, .Font_Table_Full
	}
	if u32(state.next_font_handle) >= u32(FONT_HANDLE_LIMIT) {
		return FONT_DEFAULT, .Font_Table_Full
	}
	handle := Font(state.next_font_handle)
	for i in 0 ..< MAX_FONTS {
		if state.fonts[i].handle == FONT_DEFAULT {
			state.fonts[i] = {handle = handle, font = font, stream = stream}
			state.font_count += 1
			state.next_font_handle += 1
			return handle, .None
		}
	}
	assert(false, "font_add: a free slot must exist when font_count < MAX_FONTS")
	return FONT_DEFAULT, .Font_Table_Full
}

@(private)
font_entry :: proc(state: ^State, handle: Font) -> ^Font_Entry {
	if handle == FONT_DEFAULT {
		return nil
	}
	for i in 0 ..< MAX_FONTS {
		if state.fonts[i].handle == handle {
			return &state.fonts[i]
		}
	}
	return nil
}

@(private)
font_resolve :: proc(state: ^State, id: u16) -> (^Font_Entry, Font) {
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
	assert(entry != nil)
	assert(pixel_size > 0, "font_ensure_pixel_size: size must be positive")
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
font_reset_measure_cache :: proc(state: ^State) {
	assert(state != nil)
	if state.clay == nil {
		return
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	CLAY.ResetMeasureTextCache()
}

@(private)
font_shutdown :: proc(state: ^State) {
	assert(state != nil)
	assert(!state.in_frame)
	for i in 0 ..< MAX_FONTS {
		entry := &state.fonts[i]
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
