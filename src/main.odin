package main

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:os"
import "core:strings"
import SDL "vendor:sdl3"
//import SDL_IMG "vendor:sdl3/image"
import SDL_TTF "vendor:sdl3/ttf"

WINDOW_WIDTH  :: 900
WINDOW_HEIGHT :: 600

window   : ^SDL.Window
renderer : ^SDL.Renderer

t0, t1 : u64

FONT_ID    :: 0
FONT_PATH  :: "assets/NotoSans-Regular.ttf"
FONT_SIZE  :: 20
FONT_COLOR :: CLAY.Color{255, 255, 255, 255}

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

clay_error :: proc "c" (error : CLAY.ErrorData) {
	context = runtime.default_context()
	message := string(error.errorText.chars[:int(error.errorText.length)])
	fmt.eprintln("Clay:", message)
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

	if !SDL_TTF.SetFontSize(font, f32(config.fontSize)) {
		fmt.eprintln("Failed to set font size:", SDL.GetError())
		return {}
	}
	height := f32(SDL_TTF.GetFontHeight(font))
	if text.length == 0 {
		return {0, height}
	}
	width, measured_height : c.int
	if !SDL_TTF.GetStringSize(font, text.chars, c.size_t(text.length), &width, &measured_height) {
		fmt.eprintln("Failed to measure text:", SDL.GetError())
		return {}
	}
	character_count := 0
	for _ in string(text.chars[:int(text.length)]) {
		character_count += 1
	}
	spacing := f32(max(character_count - 1, 0)) * f32(config.letterSpacing)
	return {f32(width) + spacing, height}
}

log_memory :: proc(stage : string) {
	when ODIN_OS == .Linux {
		data, err := os.read_entire_file("/proc/self/status", context.allocator)
		if err != nil {
			fmt.eprintln("Failed to read memory usage:", err)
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

main :: proc() {
	log_memory("before SDL initialization")

	if !SDL.Init({.VIDEO}) {
		fmt.eprintln("Failed to initialize Video", SDL.GetError())
		return
	}
	defer SDL.Quit()
	log_memory("after SDL initialization")

	window = SDL.CreateWindow(
		"MOM",
		WINDOW_WIDTH,
		WINDOW_HEIGHT,
		{.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT},
	)
	if window == nil {
		fmt.eprintln("Failed to create window", SDL.GetError())
		return
	}
	defer SDL.DestroyWindow(window)
	log_memory("after window creation")

	renderer = SDL.CreateRenderer(window, nil)
	if renderer == nil {
		fmt.eprintln("Failed to create renderer", SDL.GetError())
		return
	}
	defer SDL.DestroyRenderer(renderer)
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

	if !SDL_TTF.Init() {
		fmt.eprintln("Failed to initialize SDL_ttf:", SDL.GetError())
		return
	}
	defer SDL_TTF.Quit()
	log_memory("after SDL_ttf initialization")

	font_noto_sans := SDL_TTF.OpenFont(FONT_PATH, FONT_SIZE)
	if font_noto_sans == nil {
		fmt.eprintln("Failed to load font:", FONT_PATH, SDL.GetError())
		return
	}
	defer SDL_TTF.CloseFont(font_noto_sans)
	log_memory("after font loading")

	text_engine := SDL_TTF.CreateRendererTextEngine(renderer)
	if text_engine == nil {
		fmt.eprintln("Failed to create text engine:", FONT_PATH, SDL.GetError())
		return
	}
	defer SDL_TTF.DestroyRendererTextEngine(text_engine)
	log_memory("after text engine creation")

	clay_memory := make([]u8, int(CLAY.MinMemorySize()))
	defer delete(clay_memory)
	fmt.eprintln("Clay arena:", len(clay_memory) / (1024 * 1024), "MIB\n")
	log_memory("after Clay arena allocation")

	clay_arena := CLAY.CreateArenaWithCapacityAndMemory(
		c.size_t(len(clay_memory)),
		raw_data(clay_memory),
	)
	width, height : c.int
	if !SDL.GetWindowSize(window, &width, &height) {
		fmt.eprintln("Failed to get window size:", SDL.GetError())
		return
	}

	clay_context := CLAY.Initialize(
		clay_arena,
		{f32(width), f32(height)},
		{handler = clay_error},
	)
	if clay_context == nil {
		fmt.eprintln("Failed to initialize Clay")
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

		if SDL.GetWindowSize(window, &width, &height) {
			CLAY.SetLayoutDimensions({f32(width), f32(height)})
		}

		CLAY.SetPointerState({UI.mouse.pos.x, UI.mouse.pos.y}, UI.mouse.down)
		CLAY.UpdateScrollContainers(true, UI.mouse.wheel, dt)
		CLAY.BeginLayout()

		if CLAY.UI_WithId(CLAY.ID("root"))({
			layout = {
				sizing = {
					width  = CLAY.SizingGrow(),
					height = CLAY.SizingGrow(),
				},
				padding         = CLAY.PaddingAll(16),
				childGap        = 12,
				layoutDirection = .TopToBottom,
			},
			backgroundColor = {30, 30, 255, 255},
		}) {
			CLAY.Text(
				"Hello Clay",
				CLAY.TextElementConfig {
					textColor     = FONT_COLOR,
					fontId        = FONT_ID,
					fontSize      = 20,
					letterSpacing = 0,
					lineHeight    = 0,
				},
			)
		}

		render_commands := CLAY.EndLayout(dt)

		SDL.SetRenderDrawColor(renderer, 0, 0, 0, 255)
		SDL.RenderClear(renderer)

		render_clay_commands(&render_commands)
		SDL.RenderPresent(renderer)

		@(static) logged_first_frame : bool
		if !logged_first_frame {
			log_memory("after first rendered frame")
			logged_first_frame = true
		}

		free_all(context.temp_allocator)
	} // Frame End
}
