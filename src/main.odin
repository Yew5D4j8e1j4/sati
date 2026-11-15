package main

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"
import SDL_TTF "vendor:sdl3/ttf"

WINDOW_WIDTH  :: 900
WINDOW_HEIGHT :: 600

window      : ^SDL.Window
renderer    : ^SDL.Renderer
text_engine : ^SDL_TTF.TextEngine

t0, t1 : u64

FONT_ID    :: 0
FONT_PATH  :: "assets/NotoSans-Regular.ttf"
FONT_SIZE  :: 20
FONT_COLOR :: CLAY.Color{255, 255, 255, 255}

PHOTO_PATH :: "assets/Graves.png"

// Long enough to wrap several times inside the demo's card, and split across
// two literals so that no source line breaks the 100-column rule.
PARAGRAPH_TEXT :: "Clay measures this paragraph once, then breaks it at word boundaries " +
                  "to fit the card, so the renderer only draws whole lines."

// Device pixels per layout unit. Layout, element sizes and font sizes are all
// written in layout units, so the interface keeps its physical size when the
// display density changes. Only the SDL_GPU backend converts on output;
// SDL_Renderer scales its own coordinate space, so its density stays 1.
pixel_density : f32 = 1

// True once gpu_init has succeeded. The photo helpers below choose their backend
// from this, not from whether the GPU device is alive right now: a device that
// is lost and not yet rebuilt is nil, but the images still belong to the GPU
// backend.
gpu_active : bool

MouseState :: struct {
	pos      : CLAY.Vector2,
	wheel    : CLAY.Vector2,
	down     : bool,
	double   : bool,
	pressed  : bool,
	released : bool,
}

UIState :: struct {
	mouse : MouseState,
}
UI : UIState

// Diagnostics ----------------------------------------------------------------
//
// A message is only actionable when it says three things: what was attempted,
// what the layer underneath reported, and what to change. Cargo's error format
// is the model. Every message goes through these procs so the shape cannot
// drift per call site, and so an SDL error string is never printed apart from
// the operation that produced it.
//
//   error: SDL_GPU: failed to create the graphics pipeline
//     cause: Vulkan: ...
//     help: the instance attributes disagree with shaders/quad.vert; run ./build.sh

log_error :: proc(operation: string, cause: string, help: string) {
	fmt.eprintln("error:", operation)
	if len(cause) > 0 {
		fmt.eprintln("  cause:", cause)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

log_warning :: proc(operation: string, detail: string, help: string) {
	fmt.eprintln("warning:", operation)
	if len(detail) > 0 {
		fmt.eprintln("  note:", detail)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

// Used when a warning needs one line per offending item, which fmt cannot do
// through a single string argument.
log_note :: proc(values: ..any) {
	fmt.eprint("  note: ")
	fmt.eprintln(..values)
}

// SDL reports failures through a thread-local string instead of a return value,
// so the cause is read here rather than at every call site.
sdl_error :: proc() -> string {
	return string(SDL.GetError())
}

clay_error :: proc "c" (error : CLAY.ErrorData) {
	context = runtime.default_context()
	message := string(error.errorText.chars[:int(error.errorText.length)])
	log_warning(
		fmt.tprintf("Clay: %v", error.errorType),
		message,
		"Clay keeps the frame; the element named above is laid out with a fallback",
	)
}

// Rasterised text needs a whole number of device pixels per em, because a font
// has no useful meaning at a fractional pixel size. Measuring and drawing both
// go through this proc, so a string's measured width and its drawn width use the
// same rounded size instead of drifting apart by a fraction per glyph.
font_pixel_size :: proc(font_size: u16) -> u16 {
	assert(font_size > 0, "font_pixel_size: font size must be positive")
	assert(pixel_density > 0, "font_pixel_size: pixel density must be positive")
	return max(u16(math.round(f32(font_size) * pixel_density)), 1)
}

// The font's live pixel size. SDL_ttf flushes its own glyph cache on every
// SetFontSize, so the size is set only when it changes, and every caller goes
// through here so the remembered size is always the real one. A caller that set
// the size directly would leave it stale, and the GPU atlas would rasterise
// glyphs at the wrong size and keep them under the right key.
sized_font       : ^SDL_TTF.Font
sized_pixel_size : u16

font_ensure_pixel_size :: proc(font: ^SDL_TTF.Font, pixel_size: u16) -> bool {
	if sized_font == font && sized_pixel_size == pixel_size {
		return true
	}
	if !SDL_TTF.SetFontSize(font, f32(pixel_size)) {
		// After a failure the size the font was left at is unknown.
		sized_font = nil
		return false
	}
	sized_font = font
	sized_pixel_size = pixel_size
	return true
}

measure_text :: proc "c" (
	text      : CLAY.StringSlice,
	config    : ^CLAY.TextElementConfig,
	user_data : rawptr,
) -> CLAY.Dimensions {
	context = runtime.default_context()
	font := cast(^SDL_TTF.Font)user_data
	assert(config.fontId == FONT_ID, "Clay: unsupported font ID")
	assert(config.fontSize > 0, "Clay: font size must be greater than zero")
	assert(pixel_density > 0, "Clay: pixel density must be positive")

	// Measure at the size the glyphs are actually rasterised at, then convert
	// the result back to layout units. Measuring at the layout size instead
	// would let hinting round every advance differently from the raster and
	// drift a long line away from the width Clay reserved for it.
	pixel_size := font_pixel_size(config.fontSize)
	if !font_ensure_pixel_size(font, pixel_size) {
		log_error(
			"SDL_ttf: failed to set the font size while measuring text",
			sdl_error(),
			"Clay receives a zero measurement, so this text is placed at zero height",
		)
		return {}
	}
	height := f32(SDL_TTF.GetFontHeight(font)) / pixel_density
	if text.length == 0 {
		return {0, height}
	}
	width, measured_height : c.int
	if !SDL_TTF.GetStringSize(font, text.chars, c.size_t(text.length), &width, &measured_height) {
		log_error(
			"SDL_ttf: failed to measure a text run",
			sdl_error(),
			"Clay receives zero width and height, so this text overlaps its neighbours",
		)
		return {}
	}
	character_count := 0
	for _ in string(text.chars[:int(text.length)]) {
		character_count += 1
	}
	spacing := f32(max(character_count - 1, 0)) * f32(config.letterSpacing)
	return {f32(width) / pixel_density + spacing, height}
}

log_memory :: proc(stage : string) {
	when ODIN_OS == .Linux {
		data, err := os.read_entire_file("/proc/self/status", context.allocator)
		if err != nil {
			log_warning(
				"sati: cannot read /proc/self/status",
				fmt.tprintf("%v", err),
				"no memory figures are logged for this stage",
			)
			return
		}
		defer delete(data)
		lines := strings.split(string(data), "\n")
		defer delete(lines)
		fmt.eprintln("Memory —", stage)
		for line in lines {
			if strings.has_prefix(line, "VmRSS:") ||
			   strings.has_prefix(line, "RssAnon:") ||
			   strings.has_prefix(line, "RssFile:") ||
			   strings.has_prefix(line, "RssShmem:") {
				fmt.eprintln("  ", line)
			}
		}
	}
}

// Resources that exist on only one of the two paths cannot be released by a
// defer written inside the branch that creates them: an Odin defer runs when
// its enclosing scope exits, which for an if body is the end of that body. The
// guards live here instead, and both procs tolerate a partial initialisation.
destroy_renderer :: proc() {
	if renderer != nil {
		SDL.DestroyRenderer(renderer)
	}
}

destroy_text_engine :: proc() {
	if text_engine != nil {
		SDL_TTF.DestroyRendererTextEngine(text_engine)
	}
}

// The whole demo in one proc, so the frame loop stays about frames and this
// stays about layout. It asks for everything the renderers draw -- fixed and
// grow sizing, padding, gap, three text sizes, a radius per corner, a uniform
// radius, a texture, a per-side border, a wrapped paragraph with its own line
// height and an overlay tint inherited by a child -- because a bug only shows
// up in what the demo draws.

// The layout should not care which backend draws the frame, so the handle it
// carries is opaque: a GPU image under SDL_GPU, an SDL_Texture otherwise.
// Clay stores the pointer verbatim in the image command.
//
// gpu_active covers the GPU build falling back to SDL_Renderer when the GPU
// could not be initialised. It is not the device pointer: a lost device is nil
// until it is rebuilt, and the images still belong to this backend.
load_photo :: proc(path: cstring) -> rawptr {
	when GPU_ENABLED {
		if gpu_active {
			return gpu_load_image(path)
		}
	}
	texture := SDL_IMG.LoadTexture(renderer, path)
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_image: failed to load %s", path),
			sdl_error(),
			"the path is relative to the working directory; run from the project root",
		)
	}
	return rawptr(texture)
}

destroy_photo :: proc(photo: rawptr) {
	if photo == nil {
		return
	}
	when GPU_ENABLED {
		if gpu_active {
			gpu_destroy_image(photo)
			return
		}
	}
	SDL.DestroyTexture(cast(^SDL.Texture)photo)
}

// A photograph's dimensions, so the layout can give its tile the photograph's
// own aspect ratio. Each backend owns its handle type, so each answers here.
photo_size :: proc(photo: rawptr) -> (width: f32, height: f32) {
	when GPU_ENABLED {
		if gpu_active {
			return gpu_image_size(photo)
		}
	}
	w, h: f32
	if !SDL.GetTextureSize(cast(^SDL.Texture)photo, &w, &h) {
		return 0, 0
	}
	return w, h
}

// The largest rectangle with the photograph's aspect ratio that fits inside the
// box. Whichever axis runs out first decides the scale, so a portrait touches
// the box's height and a landscape its width, and neither is squashed.
tile_size :: proc(photo: rawptr, box_width: f32, box_height: f32) -> (width: f32, height: f32) {
	source_width, source_height := photo_size(photo)
	if source_width <= 0 || source_height <= 0 {
		return box_width, box_height
	}
	scale := min(box_width / source_width, box_height / source_height)
	return source_width * scale, source_height * scale
}

layout_demo :: proc(photo: rawptr) {
	surface   : CLAY.Color = {48, 46, 84, 255}
	accent    : CLAY.Color = {255, 230, 255, 255}
	muted     : CLAY.Color = {168, 166, 200, 255}
	page_pad  : u16 = 24
	block_gap : u16 = 20
	shape_px  : f32 = 88
	radii := [4]CLAY.CornerRadius{
		{}, CLAY.CornerRadiusAll(shape_px / 2),
		{topLeft = shape_px / 2, bottomRight = shape_px / 2}, CLAY.CornerRadiusAll(12),
	}
	title : CLAY.TextElementConfig = {textColor = FONT_COLOR, fontId = FONT_ID, fontSize = 28}
	body  : CLAY.TextElementConfig = {textColor = FONT_COLOR, fontId = FONT_ID, fontSize = 16}
	// A line height taller than the font's own gives the wrapped block air
	// between its lines. Clay breaks the paragraph and positions each line.
	paragraph : CLAY.TextElementConfig = {
		textColor = muted, fontId = FONT_ID, fontSize = 15,
		lineHeight = 24, wrapMode = .Words,
	}
	if CLAY.UI_WithId(CLAY.ID("root"))({
		layout = {
			sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
			padding = CLAY.PaddingAll(page_pad), childGap = block_gap,
			layoutDirection = .TopToBottom,
		},
		backgroundColor = {30, 30, 55, 255},
	}) {
		CLAY.Text("Clay, one draw call", title)
		photo_width, photo_height := tile_size(photo, 120, 160)
		tints  := [4]CLAY.Color{accent, accent, accent, {}}
		images := [4]rawptr{nil, nil, nil, photo}
		tiles  := [4]CLAY.Vector2{
			{shape_px, shape_px}, {shape_px, shape_px},
			{shape_px, shape_px}, {photo_width, photo_height},
		}
		if CLAY.UI_AutoId()({
			layout = {sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFit()},
				childGap = 12, childAlignment = {y = .Center}, layoutDirection = .LeftToRight},
		}) {
			for radius, index in radii {
				if CLAY.UI_AutoId()({
					layout = {sizing = {
						width  = CLAY.SizingFixed(tiles[index].x),
						height = CLAY.SizingFixed(tiles[index].y),
					}},
					backgroundColor = tints[index],
					cornerRadius = radius, image = {imageData = images[index]},
				}) {}
			}
		}
		// The tint sits on the container, so the text inside is tinted with it:
		// an overlay is inherited by a whole subtree, not applied to one element.
		if CLAY.UI_AutoId()({
			layout = {sizing = {width = CLAY.SizingFixed(150), height = CLAY.SizingFixed(64)},
				padding = CLAY.PaddingAll(12), layoutDirection = .TopToBottom},
			backgroundColor = surface, cornerRadius = CLAY.CornerRadiusAll(12),
			overlayColor = {255, 150, 10, 90},
		}) {
			CLAY.Text("Overlay", body)
		}
		if CLAY.UI_AutoId()({
			layout = {sizing = {width = CLAY.SizingFixed(340)}, padding = CLAY.PaddingAll(14)},
			backgroundColor = surface, cornerRadius = CLAY.CornerRadiusAll(12),
			border = {color = accent, width = {left = 6}},
		}) {
			CLAY.Text(PARAGRAPH_TEXT, paragraph)
		}
	}
}

// Layout is in window coordinates on both backends. SDL_Renderer draws in that
// same space, and SDL_GPU receives it in points and converts to device pixels
// while building instances, so Clay always sees the window's logical size.
window_layout_size :: proc() -> (width: f32, height: f32, ok: bool) {
	window_width, window_height : c.int
	ok = SDL.GetWindowSize(window, &window_width, &window_height)
	return f32(window_width), f32(window_height), ok
}

main :: proc() {
	log_memory("before SDL initialization")

	if !SDL.Init({.VIDEO}) {
		log_error(
			"SDL: failed to initialize the video subsystem",
			sdl_error(),
			"no display server is reachable; check WAYLAND_DISPLAY or DISPLAY",
		)
		return
	}
	defer SDL.Quit()
	log_memory("after SDL initialization")

	// SDL_GPU cannot claim a transparent window, so that flag exists only on
	// the SDL_Renderer path.
	window_flags : SDL.WindowFlags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
	when !GPU_ENABLED {
		window_flags += {.TRANSPARENT}
	}

	window = SDL.CreateWindow(
		"MOM",
		WINDOW_WIDTH,
		WINDOW_HEIGHT,
		window_flags,
	)
	if window == nil {
		log_error(
			"SDL: failed to create the window",
			sdl_error(),
			"the driver rejected the size or flags; see WINDOW_WIDTH, WINDOW_HEIGHT, window_flags",
		)
		return
	}
	defer SDL.DestroyWindow(window)
	log_memory("after window creation")

	// -define:GPU=true swaps the drawing backend. SDL_GPU owns presentation, so
	// the SDL_Renderer, and the text engine built on it, exist only on the
	// other path. Layout below is identical either way.
	gpu_enabled := gpu_init(window)
	gpu_active = gpu_enabled
	defer gpu_shutdown()
	defer destroy_renderer()

	if !gpu_enabled {
		renderer = SDL.CreateRenderer(window, nil)
		if renderer == nil {
			log_error(
				"SDL: failed to create the SDL_Renderer backend",
				sdl_error(),
				"build the SDL_GPU backend instead: ./build.sh gpu",
			)
			return
		}
		log_memory("after renderer creation")

		_ = SDL.SetRenderVSync(renderer, 0) // 0 => Off | 1 => On | -1 => Adaptive
		fmt.eprintln(
			"\nSDL renderer:", SDL.GetRendererName(renderer),
			"| video:", SDL.GetCurrentVideoDriver(),
		)
		if p := SDL.GL_GetProcAddress("glGetString"); p != nil {
			f := cast(proc "c" (_ : u32) -> cstring)p
			fmt.eprintln(
				"GL vendor:", f(0x1F00),
				"| renderer:", f(0x1F01),
				"| version:", f(0x1F02), "\n",
			)
		}
	}

	if !SDL_TTF.Init() {
		log_error(
			"SDL_ttf: failed to initialize",
			sdl_error(),
			"SDL_ttf needs FreeType at run time; check the sdl3_ttf package",
		)
		return
	}
	defer SDL_TTF.Quit()
	log_memory("after SDL_ttf initialization")

	font_noto_sans := SDL_TTF.OpenFont(FONT_PATH, FONT_SIZE)
	if font_noto_sans == nil {
		log_error(
			fmt.tprintf("SDL_ttf: failed to open %s", FONT_PATH),
			sdl_error(),
			"the path is relative to the working directory; run from the project root",
		)
		return
	}
	defer SDL_TTF.CloseFont(font_noto_sans)
	log_memory("after font loading")

	defer destroy_text_engine()
	if !gpu_enabled {
		text_engine = SDL_TTF.CreateRendererTextEngine(renderer)
		if text_engine == nil {
			log_error(
				"SDL_ttf: failed to create the renderer text engine",
				sdl_error(),
				"this backend measures text through the SDL_Renderer, which must exist first",
			)
			return
		}
		log_memory("after text engine creation")
	}

	photo := load_photo(PHOTO_PATH)
	defer destroy_photo(photo)
	log_memory("after image loading")

	clay_memory := make([]u8, int(CLAY.MinMemorySize()))
	defer delete(clay_memory)
	fmt.eprintln("Clay: arena", len(clay_memory) / (1024 * 1024), "MiB\n")
	log_memory("after Clay arena allocation")

	clay_arena := CLAY.CreateArenaWithCapacityAndMemory(
		c.size_t(len(clay_memory)),
		raw_data(clay_memory),
	)
	layout_width, layout_height, measured := window_layout_size()
	if !measured {
		log_error(
			"SDL: failed to read the window size",
			sdl_error(),
			"Clay needs a size at initialization; without one every element lays out at zero",
		)
		return
	}

	clay_context := CLAY.Initialize(
		clay_arena,
		{layout_width, layout_height},
		{handler = clay_error},
	)
	if clay_context == nil {
		log_error(
			"Clay: failed to initialize",
			"",
			"the arena must hold Clay.MinMemorySize() bytes and an error handler must be set",
		)
		return
	}
	CLAY.SetMeasureTextFunction(measure_text, font_noto_sans)
	log_memory("after Clay initialization")

	event : SDL.Event
	t0 = SDL.GetTicksNS()

	fonts := [1]^SDL_TTF.Font{font_noto_sans}

	render_data = {
		renderer    = renderer,
		text_engine = text_engine,
		fonts       = fonts[:],
	}
	defer render_data = {}

	running := true
	for running {
		t1 = SDL.GetTicksNS()
		dt := f32(t1 - t0) / 1_000_000_000
		t0 = t1
		fps := dt > 0 ? 1.0 / dt : 0

		// Read once per frame because moving the window to a display with a
		// different scale changes it. The SDL_Renderer path draws in window
		// coordinates and scales itself, so its density stays 1.
		pixel_density = 1
		if gpu_enabled {
			pixel_density = SDL.GetWindowPixelDensity(window)
			if pixel_density <= 0 {
				pixel_density = 1
			}
		}

		for SDL.PollEvent(&event) {
			if event.type == .QUIT {
				running = false
			}
			if event.type == .KEY_UP && event.key.scancode == .ESCAPE {
				running = false
			}

			#partial switch event.type {
			case .MOUSE_MOTION:
				UI.mouse.pos.x = event.motion.x
				UI.mouse.pos.y = event.motion.y

			case .MOUSE_BUTTON_DOWN:
				if event.button.button == SDL.BUTTON_LEFT {
					UI.mouse.pressed = true
					UI.mouse.down    = true

					if event.button.clicks == 1 {
						UI.mouse.double = false
					} else if event.button.clicks == 2 {
						UI.mouse.double = true
					} else {
						UI.mouse.double = false
					}
				}

			case .MOUSE_BUTTON_UP:
				if event.button.button == SDL.BUTTON_LEFT {
					UI.mouse.released = true
					UI.mouse.down     = false
				}

			case .MOUSE_WHEEL:
				direction : f32 = event.wheel.direction == .FLIPPED ? -1 : 1
				UI.mouse.wheel += CLAY.Vector2{event.wheel.x, event.wheel.y} * direction
			}
		}

		if width, height, measured := window_layout_size(); measured {
			CLAY.SetLayoutDimensions({width, height})
		}

		CLAY.SetPointerState({UI.mouse.pos.x, UI.mouse.pos.y}, UI.mouse.down)
		CLAY.UpdateScrollContainers(true, UI.mouse.wheel, dt)
		// The wheel is a delta for this frame, not an offset: Clay adds it to
		// the scroll position, so leaving it set would re-apply the same tick
		// every frame and the grid would drift to its clamp on its own.
		UI.mouse.wheel = {}
		CLAY.BeginLayout()

		layout_demo(photo)

		render_commands := CLAY.EndLayout(dt)

		if gpu_enabled {
			gpu_render(&render_commands, fonts[:], {0, 0, 0, 1}, pixel_density)
		} else {
			SDL.SetRenderDrawColor(renderer, 0, 0, 0, 255)
			SDL.RenderClear(renderer)

			render_clay_commands(&render_commands)
			SDL.RenderPresent(renderer)
		}

		@(static) logged_first_frame : bool
		if !logged_first_frame {
			log_memory("after first rendered frame")
			logged_first_frame = true
		}

		free_all(context.temp_allocator)
	} // Frame End
}
