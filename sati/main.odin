package sati

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

Context :: struct {
	internal: rawptr,
}

@(private)
default_ui: Context

@(private)
sdl_context_count: u32

Options :: struct {

	title:         cstring,
	width:         i32,
	height:        i32,
	window_flags:  SDL.WindowFlags,
	allocator:     mem.Allocator,
	scratch_bytes: u32,

	headless:      bool,
	layout_size:   CLAY.Dimensions,
}

Error :: enum {
	None,
	Invalid_Options,
	Out_Of_Memory,
	SDL_Init,
	Window_Create,
	Window_Size,
	Font_Init,
	Font_Load,
	Font_Table_Full,
	Font_Not_Loaded,
	Layout_Init,
	Renderer_Init,
}

init :: proc(options: Options = {}, ui: ^Context = nil) -> Error {
	target := ui != nil ? ui : &default_ui
	assert(target.internal == nil, "Sati: context is already initialized")
	allocator := options.allocator
	if allocator.procedure == nil {
		allocator = context.allocator
	}
	memory, allocation_error := mem.alloc_bytes(
		size_of(State), alignment = align_of(State), allocator = allocator,
	)
	if allocation_error != nil || memory == nil {
		log_error("Sati: failed to allocate context state",
			"the allocator could not provide the context's memory",
			"check the supplied allocator and available memory")
		return .Out_Of_Memory
	}

	mem.zero(raw_data(memory), len(memory))
	state := cast(^State)raw_data(memory)
	state.owner = target
	state.allocator = allocator
	state.memory = memory
	state.headless = options.headless
	state.layout.pixel_density = 1
	state.layout.ui_clip_count = 1

	state.fonts.next_font_handle = 1
	state.renderer.allocator = allocator
	target.internal = state
	succeeded := false
	defer if !succeeded {
		deinit(target)
	}
	if error := init_platform(state, options); error != .None {
		return error
	}
	scratch_bytes := options.scratch_bytes > 0 ? options.scratch_bytes : u32(2 * 1024 * 1024)
	scratch_memory, scratch_error := mem.alloc_bytes(
		int(scratch_bytes), alignment = 16, allocator = allocator,
	)
	if scratch_error != nil || scratch_memory == nil {
		log_error("Sati: failed to allocate frame scratch",
			"the allocator could not provide the requested scratch buffer",
			"check Options.scratch_bytes, the allocator and available memory")
		return .Out_Of_Memory
	}
	mem.arena_init(&state.scratch, scratch_memory)
	if error := init_layout(state, options); error != .None {
		return error
	}
	if !options.headless {
		if !gpu_init(&state.renderer, state.platform_window) {
			return .Renderer_Init
		}
	}
	succeeded = true
	return .None
}

@(private)
init_platform :: proc(state: ^State, options: Options) -> Error {
	assert(state.platform_window == nil)
	assert(!state.sdl_acquired)
	if options.headless {
		return .None
	}
	if options.width < 0 || options.height < 0 {
		log_error("Sati: invalid window dimensions",
			"window width and height cannot be negative",
			"use positive dimensions or zero for the default size")
		return .Invalid_Options
	}
	assert(sdl_context_count < 0xffff_ffff, "Sati: too many live SDL contexts")
	if sdl_context_count == 0 {
		if !SDL.Init({.VIDEO}) {
			log_error("SDL: failed to initialize video", sdl_error(),
				"check the display server and SDL video driver")
			SDL.Quit()
			return .SDL_Init
		}
	}
	sdl_context_count += 1
	state.sdl_acquired = true
	title := options.title != nil ? options.title : cstring("Sati")
	width := options.width > 0 ? options.width : i32(900)
	height := options.height > 0 ? options.height : i32(600)
	flags := options.window_flags
	if flags == (SDL.WindowFlags{}) {
		flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
	}
	state.platform_window = SDL.CreateWindow(title, c.int(width), c.int(height), flags)
	if state.platform_window == nil {
		log_error("SDL: failed to create the window", sdl_error(),
			"check the requested dimensions and window flags")
		return .Window_Create
	}
	return .None
}

@(private)
deinit_platform :: proc(state: ^State) {
	assert(state != nil)
	if state.platform_window != nil {
		assert(state.sdl_acquired)
		SDL.DestroyWindow(state.platform_window)
		state.platform_window = nil
	}
	if state.sdl_acquired {
		assert(sdl_context_count > 0)
		state.sdl_acquired = false
		sdl_context_count -= 1
		if sdl_context_count == 0 {
			SDL.Quit()
		}
	}
}

@(private)
init_layout :: proc(state: ^State, options: Options) -> Error {
	assert(state != nil)
	assert(state.layout.clay == nil)
	size := options.layout_size
	if options.headless {
		if size.width == 0 && size.height == 0 {
			size = {320, 200}
		}
	} else {
		width, height: c.int
		if !SDL.GetWindowSize(state.platform_window, &width, &height) {
			log_error("SDL: failed to get the initial window size", sdl_error(),
				"check that the window and video driver are available")
			return .Window_Size
		}
		size = {f32(width), f32(height)}
	}
	if !(size.width > 0 && size.height > 0) {
		log_error("Sati: invalid layout dimensions",
			"layout width and height must both be positive",
			"set Options.layout_size to a positive size, or leave it zero for the default")
		return .Invalid_Options
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(nil)
	defer CLAY.SetCurrentContext(previous)
	memory, error := mem.alloc_bytes(
		int(CLAY.MinMemorySize()), alignment = 16, allocator = state.allocator,
	)
	if error != nil || memory == nil {
		log_error("Sati: failed to allocate the Clay arena",
			"the allocator could not provide Clay's minimum memory budget",
			"check the supplied allocator and available memory")
		return .Out_Of_Memory
	}
	state.layout.clay_memory = memory
	arena := CLAY.CreateArenaWithCapacityAndMemory(c.size_t(len(memory)), raw_data(memory))
	state.layout.clay = CLAY.Initialize(arena, size, {handler = clay_error, userData = state})
	if state.layout.clay == nil || state.layout.layout_failed {
		if !state.layout.layout_failed {
			log_error("Clay: failed to initialize the layout context",
				"Clay returned no context",
				"check the arena capacity and Clay binding compatibility")
		}
		return .Layout_Init
	}
	CLAY.SetMeasureTextFunction(measure_text, state)
	return .None
}

deinit :: proc(ui: ^Context = nil) {
	target := ui != nil ? ui : &default_ui
	if target.internal == nil {
		return
	}
	state := get_state(target)
	assert(!state.in_frame, "Sati: end the frame before deinit")
	gpu_shutdown(&state.renderer)
	font_shutdown(&state.fonts)
	if CLAY.GetCurrentContext() == state.layout.clay {
		CLAY.SetCurrentContext(nil)
	}
	allocator := state.allocator
	memory := state.memory
	delete(state.layout.clay_memory, allocator)
	delete(state.scratch.data, allocator)

	deinit_platform(state)
	target.internal = nil
	delete(memory, allocator)
}

feed_event :: proc(event: ^SDL.Event, ui: ^Context = nil) {
	state := get_state(ui)
	assert(!state.in_frame)
	assert(event != nil)
	if !state.headless && event.type != .QUIT {
		window_id: SDL.WindowID
		#partial switch event.type {
		case .KEY_DOWN, .KEY_UP: window_id = event.key.windowID
		case .MOUSE_MOTION: window_id = event.motion.windowID
		case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP: window_id = event.button.windowID
		case .MOUSE_WHEEL: window_id = event.wheel.windowID
		case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_CLOSE_REQUESTED:
			window_id = event.window.windowID
		case: return
		}
		if window_id != SDL.GetWindowID(state.platform_window) {
			return
		}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		input_push(&state.interaction, {kind = .Quit})

	case .KEY_DOWN, .KEY_UP:
		input_push(&state.interaction, {
			kind = event.key.down ? .Key_Down : .Key_Up,
			scancode = event.key.scancode,
			keycode = event.key.key,
			mods = event.key.mod,
			repeat = event.key.repeat,
		})

	case .MOUSE_MOTION:
		state.interaction.input.pointer.pos = {event.motion.x, event.motion.y}
		input_push(&state.interaction, {kind = .Pointer_Move, pos = state.interaction.input.pointer.pos})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		assert(event.button.button != 0)
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up

		state.interaction.input.pointer.pos = {event.button.x, event.button.y}
		if event.button.button == SDL.BUTTON_LEFT {
			state.interaction.input.pointer.down = kind == .Pointer_Down
		}
		input_push(&state.interaction, {
			kind = kind,
			pos = state.interaction.input.pointer.pos,
			button = event.button.button,
			clicks = event.button.clicks,
		})

	case .MOUSE_WHEEL:

		direction : f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := CLAY.Vector2{event.wheel.x, event.wheel.y} * direction
		state.interaction.input.pointer.wheel += delta
		input_push(&state.interaction, {kind = .Pointer_Wheel, wheel = delta})

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
		input_push(&state.interaction, {
			kind = .Window_Focus,
			focused = event.type == .WINDOW_FOCUS_GAINED,
		})

	case:

	}
}

frame_begin :: proc(ui: ^Context = nil) -> bool {
	state := get_state(ui)
	assert(!state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if !state.headless {
		width, height: c.int
		if !SDL.GetWindowSize(state.platform_window, &width, &height) {
			log_error("SDL: failed to get the window size for a frame", sdl_error(),
				"the frame was not started; stop rendering and release the context")
			return false
		}
		CLAY.SetLayoutDimensions({f32(width), f32(height)})
		density := SDL.GetWindowPixelDensity(state.platform_window)
		if density <= 0 {
			density = 1
		}
		if density != state.layout.pixel_density {
			state.layout.pixel_density = density
			CLAY.ResetMeasureTextCache()
		}
	}
	running := true
	ui_resolve_pointer_targets(state)
	input_route(&state.interaction, &running)
	if !running {
		state.interaction.input.event_count = 0
		return false
	}
	now := SDL.GetTicksNS()
	delta_seconds := f32(0)
	if state.last_frame_ticks_ns != 0 && now >= state.last_frame_ticks_ns {
		delta_seconds = f32(f64(now - state.last_frame_ticks_ns) / 1e9)
	}
	state.last_frame_ticks_ns = now
	CLAY.SetPointerState(state.interaction.input.pointer.pos, state.interaction.input.pointer.down)
	CLAY.UpdateScrollContainers(false, state.interaction.input.pointer.wheel, delta_seconds)
	state.interaction.input.pointer.wheel = {}
	state.interaction.focus.hovered = {focus_candidate_under_pointer(state, state.interaction.input.pointer.pos).id}
	focus_begin_frame(&state.interaction)
	free_all(mem.arena_allocator(&state.scratch))
	state.layout.layout_failed = false
	state.delta_seconds = delta_seconds
	state.in_frame = true
	layout_sync_fonts(state)
	CLAY.BeginLayout()
	ui_begin_frame(state)
	return true
}

frame_end :: proc(ui: ^Context = nil) -> bool {
	state := get_state(ui)
	assert(state.in_frame)
	// Consumers may inspect this frame's events until layout/composition finishes.
	defer state.interaction.input.event_count = 0
	assert(state.layout.ui_box_depth == 0, "Sati: a box scope outlived its frame")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(state.delta_seconds)
	state.in_frame = false
	ui_resolve_hits(state)
	if state.layout.layout_failed {
		state.interaction.focus = {}
		state.interaction.pointer_gesture = {}
		return false
	}
	if !state.headless {
		width, height: c.int
		if !SDL.GetWindowSize(state.platform_window, &width, &height) ||
		   width <= 0 || height <= 0 {
			return false
		}
		frame := new(Paint_Frame, mem.arena_allocator(&state.scratch))
		if frame == nil {
			log_error("Sati: failed to allocate paint frame", "scratch exhausted",
				"increase Options.scratch_bytes")
			return false
		}
		viewport := ClipRect{0, 0, f32(width), f32(height)}
		if !ui_paint_build(state, &commands, frame, viewport) {
			return false
		}
		if gpu_prepare(&state.renderer) {
			images_sync(&state.images, &state.renderer)
			gpu_render(&state.renderer, frame, {0, 0, 0, 1}, state.layout.pixel_density, &state.fonts)
		}
	}
	return true
}

text :: proc(value: string, config: CLAY.TextElementConfig, ui: ^Context = nil) {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	CLAY.Text(value, config)
}

scroll_offset :: proc(id: CLAY.ElementId, ui: ^Context = nil) -> CLAY.Vector2 {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(id)
	if !data.found || data.scrollPosition == nil {
		return {}
	}
	return data.scrollPosition^
}


@(private)
get_state :: proc(ui: ^Context) -> ^State {
	target := ui != nil ? ui : &default_ui
	assert(target.internal != nil, "Sati: init must succeed first")
	state := cast(^State)target.internal
	assert(state.owner == target, "Sati: a live context was copied or moved")
	return state
}

@(private)
clay_error :: proc "c" (error: CLAY.ErrorData) {
	context = runtime.default_context()
	state := cast(^State)error.userData
	state.layout.layout_failed = true
	message := string(error.errorText.chars[:int(error.errorText.length)])
	log_error(fmt.tprintf("Clay: %v", error.errorType), message, "the frame is rejected")
}
