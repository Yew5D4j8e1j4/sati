package sati

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

// Initialize in place and do not copy a live context. Sati owns SDL's lifetime,
// every window it creates, and its layout, scratch, fonts, images, and GPU resources.
Context :: struct {
	internal: rawptr,
}

// Convenience for single-window applications. It has the same explicit lifetime
// as a caller-owned context; no resource is initialized merely by importing Sati.
@(private)
default_ui: Context

// SDL is process-wide. Keep it alive until the last window context is released,
// including contexts whose initialization must unwind after joining the session.
@(private)
sdl_context_count: u32

Options :: struct {
	// Zero creation values select the documented defaults. Fonts are loaded with
	// load_font after startup; no face is implied by initialization.
	title:         cstring,
	width:         i32,
	height:        i32,
	window_flags:  SDL.WindowFlags,
	allocator:     mem.Allocator,
	scratch_bytes: u32,
	// Headless mode creates real layout/input state without SDL or a GPU.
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
	// Every field starts at zero: fonts, warnings, frame flags, and the renderer
	// all rely on their empty representation being all-zero bits.
	mem.zero(raw_data(memory), len(memory))
	state := cast(^State)raw_data(memory)
	state.owner = target
	state.allocator = allocator
	state.memory = memory
	state.headless = options.headless
	state.pixel_density = 1
	state.ui_clip_count = 1
	// Handles are never reused, so they count up from one. Zero stays the alias
	// for the context default.
	state.next_font_handle = 1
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
		if !gpu_init(state, state.platform_window) {
			return .Renderer_Init
		}
	} else {
		gpu_build_color_tables(state)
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
	assert(state.clay == nil)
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
	state.clay_memory = memory
	arena := CLAY.CreateArenaWithCapacityAndMemory(c.size_t(len(memory)), raw_data(memory))
	state.clay = CLAY.Initialize(arena, size, {handler = clay_error, userData = state})
	if state.clay == nil || state.layout_failed {
		if !state.layout_failed {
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
	gpu_shutdown(state)
	font_shutdown(state)
	if CLAY.GetCurrentContext() == state.clay {
		CLAY.SetCurrentContext(nil)
	}
	allocator := state.allocator
	memory := state.memory
	delete(state.clay_memory, allocator)
	delete(state.scratch.data, allocator)
	// The renderer must release its claim before a library-owned window dies.
	deinit_platform(state)
	target.internal = nil
	delete(memory, allocator)
}

// Events are copied immediately; SDL's transient text pointers are not retained.
// The application polls once and can feed the same event to multiple contexts.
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
		case .TEXT_INPUT: window_id = event.text.windowID
		case .TEXT_EDITING: window_id = event.edit.windowID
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
		input_push(state, {kind = .Quit})

	case .KEY_DOWN, .KEY_UP:
		input_push(state, {
			kind = event.key.down ? .Key_Down : .Key_Up,
			scancode = event.key.scancode,
			keycode = event.key.key,
			mods = event.key.mod,
			repeat = event.key.repeat,
		})

	case .MOUSE_MOTION:
		state.input.pointer.pos = {event.motion.x, event.motion.y}
		input_push(state, {kind = .Pointer_Move, pos = state.input.pointer.pos})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		assert(event.button.button != 0)
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up
		// Button events also repair a pointer level that missed its last motion.
		state.input.pointer.pos = {event.button.x, event.button.y}
		if event.button.button == SDL.BUTTON_LEFT {
			state.input.pointer.down = kind == .Pointer_Down
		}
		input_push(state, {
			kind = kind,
			pos = state.input.pointer.pos,
			button = event.button.button,
			clicks = event.button.clicks,
		})

	case .MOUSE_WHEEL:
		// SDL flips the axes when the system's natural scrolling is on. The
		// sign is corrected once, here, so every consumer sees one
		// convention: positive is up and right.
		direction : f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := CLAY.Vector2{event.wheel.x, event.wheel.y} * direction
		state.input.pointer.wheel += delta
		input_push(state, {kind = .Pointer_Wheel, wheel = delta})

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
		input_push(state, {
			kind = .Window_Focus,
			focused = event.type == .WINDOW_FOCUS_GAINED,
		})

	case .TEXT_INPUT:
		input_push_text(state, .Text_Input, string(event.text.text))

	case .TEXT_EDITING:
		input_push_text(state, .Text_Editing, string(event.edit.text))

	case:
		// Everything else is an event the frame loop does not read. Leaving
		// them out keeps a full queue meaning a real input burst rather than
		// a stream of device hotplug and window manager chatter.
	}
}

// False means stop: quit requests are silent; failures are reported by Sati.
// Only a successful begin_frame must be paired with end_frame.
begin_frame :: proc(delta_seconds: f32, ui: ^Context = nil) -> bool {
	state := get_state(ui)
	assert(!state.in_frame)
	assert(delta_seconds >= 0)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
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
		if density != state.pixel_density {
			state.pixel_density = density
			CLAY.ResetMeasureTextCache()
		}
	}
	running := true
	input_route(state, &running)
	state.input.event_count = 0
	state.input.text_count = 0
	if !running {
		return false
	}
	CLAY.SetPointerState(state.input.pointer.pos, state.input.pointer.down)
	CLAY.UpdateScrollContainers(false, state.input.pointer.wheel, delta_seconds)
	state.input.pointer.wheel = {}
	state.focus.hovered = focus_candidate_under_pointer(state, state.input.pointer.pos)
	focus_begin_frame(state)
	free_all(mem.arena_allocator(&state.scratch))
	state.layout_failed = false
	state.delta_seconds = delta_seconds
	state.in_frame = true
	CLAY.BeginLayout()
	ui_begin_frame(state)
	button_begin_frame(state)
	return true
}

// A failed layout has already been reported by clay_error. Always closes the
// active frame so the caller can safely deinit after a false result.
end_frame :: proc(ui: ^Context = nil) -> bool {
	state := get_state(ui)
	assert(state.in_frame)
	assert(state.ui_box_depth == 0, "Sati: a box scope outlived its frame")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(state.delta_seconds)
	state.in_frame = false
	if state.layout_failed {
		state.focus = {}
		state.pointer_gesture = {}
		state.scrollbar_drag = {}
		state.buttons.key_owner = {}
		return false
	}
	if !state.headless {
		gpu_render(state, &commands, {0, 0, 0, 1}, state.pixel_density)
	}
	return true
}

text :: proc(value: string, config: CLAY.TextElementConfig, ui: ^Context = nil) {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	CLAY.Text(value, config)
}

// A scroll container's current offset, looked up by the container's own id.
// Clay's Clay_GetScrollOffset only names the element that is open at the call
// site. Odin builds a box config before the box is opened, so calling it inside
// `clip` would read the parent and always return zero. The id lookup has no
// such ordering requirement, and works for several containers in one frame.
// A container that has not been laid out yet reports zero.
scroll_offset :: proc(id: CLAY.ElementId, ui: ^Context = nil) -> CLAY.Vector2 {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetScrollContainerData(id)
	if !data.found || data.scrollPosition == nil {
		return {}
	}
	return data.scrollPosition^
}

// Exact paths are cached per context, including failures. The first request
// reads and uploads synchronously; deinit releases the remaining textures.
img :: load_image

load_image :: proc(path: cstring, ui: ^Context = nil) -> rawptr {
	state := get_state(ui)
	assert(!state.headless)
	assert(path != nil, "load_image: path must not be nil")
	source := string(path)
	for index in 0 ..< state.image_count {
		entry := &state.image_pool[index]
		if entry.path_length > 0 && string(entry.path[:entry.path_length]) == source {
			if entry.texture == nil {
				return nil
			}
			return entry
		}
	}

	// A failed device rebuild is retried at end_frame; do not cache that outage
	// as a failed file load or prevent layout from reaching the recovery attempt.
	if state.gpu.device == nil {
		return nil
	}

	if state.image_count == GPU_IMAGE_CAPACITY {
		log_error(
			fmt.tprintf("SDL_GPU: no room for %s", path),
			fmt.tprintf("GPU_IMAGE_CAPACITY holds %d images", GPU_IMAGE_CAPACITY),
			"raise GPU_IMAGE_CAPACITY; batching keeps the shader's sampler array unchanged",
		)
		return nil
	}

	entry := &state.image_pool[state.image_count]
	if !gpu_store_image_path(entry, path) {
		return nil
	}
	texture, width, height, ok := gpu_create_image_texture(state, path)
	if !ok {
		state.image_count += 1
		return nil
	}

	entry.texture = texture
	entry.width = width
	entry.height = height
	state.image_count += 1
	log_note(fmt.tprintf("SDL_GPU: %s is %vx%v", path, width, height))
	return entry
}

// Releases a texture the layout is finished with. The pool slot is cleared but
// not compacted: a live image handle is an address into the array, and moving
// entries would invalidate it, while a hole costs one comparison to skip.
destroy_image :: proc(image: rawptr, ui: ^Context = nil) {
	state := get_state(ui)
	assert(!state.in_frame)
	entry := gpu_image_entry(state, image)
	if entry == nil {
		return
	}
	if entry.texture != nil && state.gpu.device != nil {
		SDL.ReleaseGPUTexture(state.gpu.device, entry.texture)
	}
	entry^ = {}
}

image_size :: proc(image: rawptr, ui: ^Context = nil) -> (width: f32, height: f32) {
	entry := gpu_image_entry(get_state(ui), image)
	if entry == nil {
		return 0, 0
	}
	return f32(entry.width), f32(entry.height)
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
	state.layout_failed = true
	message := string(error.errorText.chars[:int(error.errorText.length)])
	log_error(fmt.tprintf("Clay: %v", error.errorType), message, "the frame is rejected")
}
