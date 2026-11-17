package sati

// Fonts ----------------------------------------------------------------------
//
// Every context owns a registry of loaded faces. Clay addresses a face with a
// u16 id in each text config, so the registry is the single authority on what an
// id means: measurement and drawing both resolve through it.
//
// Id zero is not a face. It means "the context's default", so text declared
// without a font follows set_default_font and an application can change its
// body face at runtime. Registration hands out nonzero ids that are never
// reused: a destroyed face stops resolving instead of silently naming whichever
// face is registered next, which is also why the glyph atlas keys on the handle
// rather than on a font pointer.
//
// The table is fixed-size, like every other bounded resource in the renderer,
// so loading a font never allocates after startup.

import CLAY "../clay"
import "core:fmt"
import SDL "vendor:sdl3"
import SDL_TTF "vendor:sdl3/ttf"

// The id Clay stores in a text config. Zero is the sentinel for the context's
// default face, never a registered handle.
Font :: distinct u16

FONT_DEFAULT :: Font(0)

// Sixteen faces cover a body font, a display font, a mono face, and room to
// swap them while the application runs. A full table is reported, not grown.
MAX_FONTS :: 16

// Zero and the maximum are reserved: handles count up from one and the next
// value after the maximum would not fit in Clay's u16 id.
@(private)
FONT_HANDLE_LIMIT :: 0xffff

// SDL_ttf requires a size when a face is opened, but Sati sets the real size for
// every measurement and draw, so this only has to be a value SDL_ttf accepts.
FONT_POINT_SIZE_DEFAULT :: f32(20)

Font_Options :: struct {
	// Exactly one source. `data` is read lazily through an SDL IOStream, so the
	// bytes must stay valid until destroy_font; embed them with #load for a
	// binary that does not depend on the working directory.
	path:       cstring,
	data:       []u8,
	point_size: f32,
}

@(private)
Font_Entry :: struct {
	handle: Font,
	font:   ^SDL_TTF.Font,
	// Present only for data-backed faces, where Sati owns the stream because
	// SDL_ttf was told not to close it.
	stream: ^SDL.IOStream,
	// The size currently applied to this face. Cached per face so alternating
	// between fonts no longer flushes each other's SDL_ttf glyph cache.
	pixel_size: u16,
}

// Registers a face. The first face loaded becomes the default, which keeps a
// one-font application from having to call set_default_font at all.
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
		// Each context owns one SDL_ttf Init/Quit reference.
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
		// Sati owns the stream: it is closed after SDL_ttf closes the face, so
		// destroy_font has exactly one owner to release in exactly one order.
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
	// An id that was unknown when Clay last measured now has metrics, so any
	// text that used it must be measured again.
	font_reset_measure_cache(state)
	return handle, .None
}

// Releases a face. Text configs still carrying its id fail to resolve and draw
// nothing; they never fall through to another face. Destroying the default
// clears the default, so text with id zero draws nothing until a new default is
// set.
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

// Changes the face behind id zero. Text that explicitly names a face keeps it.
// Passing FONT_DEFAULT clears the default, which is allowed but draws no text
// until another face is set.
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
	// Every string using id zero may change width and height, so the next
	// layout must measure them again.
	font_reset_measure_cache(state)
	return .None
}

// The face currently behind id zero, or FONT_DEFAULT when none is set.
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

// Resolves a Clay id to its entry and the concrete handle it named. Both
// measurement and drawing call this, so they always agree about the face and
// the atlas key. A nil entry means the id is not loaded.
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


// SDL_ttf flushes a face's glyph cache on every SetFontSize, so the size is set
// only when it changes. The cache is per face: two faces no longer evict each
// other merely because the renderer alternates between them.
@(private)
font_ensure_pixel_size :: proc(entry: ^Font_Entry, pixel_size: u16) -> bool {
	assert(entry != nil)
	assert(pixel_size > 0, "font_ensure_pixel_size: size must be positive")
	if entry.pixel_size == pixel_size {
		return true
	}
	if !SDL_TTF.SetFontSize(entry.font, f32(pixel_size)) {
		// After a failure the face is left at an unknown size.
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

// Closes every face before the context releases SDL_ttf itself. Called from
// deinit after the renderer has stopped using glyphs.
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
