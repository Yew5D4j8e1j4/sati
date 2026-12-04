package sati

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import SDL "vendor/sdl3"

@(private)
Frame_Scratch :: struct {
	blocks: [dynamic]mem.Arena,
	current, initial_bytes: int,
}

@(private)
scratch_allocator :: proc(scratch: ^Frame_Scratch) -> mem.Allocator {
	return {procedure = scratch_allocate, data = scratch}
}

@(private)
scratch_grow :: proc(scratch: ^Frame_Scratch, bytes: int) -> mem.Allocator_Error {
	allocator := scratch.blocks.allocator
	memory, error := mem.alloc_bytes_non_zeroed(bytes, allocator = allocator)
	if error != nil {return error}
	if len(memory) != bytes {
		delete(memory, allocator)
		return .Out_Of_Memory
	}
	block: mem.Arena
	mem.arena_init(&block, memory)
	if _, error = append(&scratch.blocks, block); error != nil {
		delete(memory, allocator)
		return error
	}
	if len(scratch.blocks) > 1 || bytes > scratch.initial_bytes && scratch.initial_bytes > 0 {
		log_note(fmt.tprintf("Sati: frame scratch added a %v-byte block", bytes))
	}
	return nil
}

@(private)
scratch_reset :: proc(scratch: ^Frame_Scratch) {
	for &block in scratch.blocks {mem.arena_free_all(&block)}
	scratch.current = 0
}

@(private)
scratch_destroy :: proc(scratch: ^Frame_Scratch) {
	for block in scratch.blocks {delete(block.data, scratch.blocks.allocator)}
	delete(scratch.blocks)
}

@(private)
scratch_allocate :: proc(allocator_data: rawptr, mode: mem.Allocator_Mode, size, alignment: int,
	old_memory: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	scratch := cast(^Frame_Scratch)allocator_data
	zeroed: bool
	switch mode {
	case .Alloc, .Resize: zeroed = true
	case .Alloc_Non_Zeroed, .Resize_Non_Zeroed:
	case .Free_All:
		scratch_reset(scratch)
		return nil, nil
	case .Query_Features:
		if old_memory != nil {
			(cast(^mem.Allocator_Mode_Set)old_memory)^ = {.Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed, .Free_All, .Query_Features}
		}
		return nil, nil
	case .Free, .Query_Info: return nil, .Mode_Not_Implemented
	}
	if size == 0 {return nil, nil}
	if size < 0 || alignment <= 0 || size > max(int) - alignment {return nil, .Invalid_Argument}
	old_memory, old_size := old_memory, old_size
	if (mode == .Resize || mode == .Resize_Non_Zeroed) && old_memory != nil {
		if size <= old_size {return mem.byte_slice(old_memory, size), nil}
	} else {
		old_memory, old_size = nil, 0
	}
	first := scratch.current
	for index in first ..< len(scratch.blocks) {
		block := &scratch.blocks[index]
		if size > len(block.data) - block.offset || size + alignment > max(int) - block.offset {continue}
		memory, error := mem.arena_alloc_bytes_non_zeroed(block, size, alignment, loc)
		if error != nil {continue}
		scratch.current = index
		if old_memory != nil {copy(memory, mem.byte_slice(old_memory, old_size))}
		if zeroed {mem.zero_slice(memory[old_size:])}
		return memory, nil
	}
	bytes := max(scratch.initial_bytes, size + alignment)
	if len(scratch.blocks) > 0 {
		last := len(scratch.blocks[len(scratch.blocks) - 1].data)
		bytes = max(bytes, last <= max(int) / 2 ? last * 2 : last)
	}
	if error := scratch_grow(scratch, bytes); error != nil {return nil, error}
	scratch.current = len(scratch.blocks) - 1
	return scratch_allocate(allocator_data, mode, size, alignment, old_memory, old_size, loc)
}

Context :: struct {
	internal: rawptr,
}

@(private)
State :: struct {
	ctx:          ^Context,
	allocator:           mem.Allocator,
	state_memory:        []u8,
	scratch, text_scratch: Frame_Scratch,
	is_frame_open:            bool,
	is_frame_prepared:      bool,
	headless:            bool,
	platform_window:     ^SDL.Window,
	window_id:           SDL.WindowID,
	next_native_window:  ^State,
	build_ui:            proc(ctx: ^Context),
	close_requested:     bool,
	close_after_frame:   bool,
	redraw_frames: u8,
	frame_sequence:        u64,
	fps:                 Frame_Rate,
	fps_deadline_ns:     u64,
	frame_wake_at_ns:    u64,
	frame_retry_at_ns:   u64,
	frame_failures:      u32,
	sdl_acquired:        bool,
	fonts:               Fonts,
	layout:              Layout,
	theme:               Theme,
	theme_mode:          Theme_Mode,
	last_frame_at_ns:    u64,
	interaction:         Interaction,
	spare_registrations: Input_Registrations,
	focus_before_build:  Focus,
	renderer:            Renderer,
	images:              Images,
	render_commands:     Render_Commands,
}

@(private)
default_ui_context: Context

@(private)
frame_wake_event: u32

@(private)
native_context_count: int

@(private)
native_windows: ^State

GPU_Preference :: enum {
	Default,
	Integrated,
	Discrete,
}

Frame_Mode :: enum {Vsync, Mailbox, Uncapped, OnDemand}
Frame_Rate :: union {f32, Frame_Mode}

Window_Options :: struct {
	window_flags:  SDL.WindowFlags,
	allocator:     mem.Allocator,
	scratch_bytes: u32,
	fps:           Frame_Rate,
	gpu: GPU_Preference,
	vulkan_driver: cstring,
	vulkan_driver_filter: cstring,
}

WINDOW_DEFAULT :: Window_Options{window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT}, gpu = .Integrated}

Headless_Options :: struct {
	allocator: mem.Allocator,
	scratch_bytes: u32,
	fps: Frame_Rate,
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
	Already_Initialized,
}

init :: proc(title: cstring = "Sati",
	width: i32 = 900,
	height: i32 = 600,
	options: Window_Options = WINDOW_DEFAULT,
	build_ui: proc(ctx: ^Context) = nil,
	ctx: ^Context = nil) -> Error {
	return init_context(title, width, height, false, {}, options, build_ui, ctx)
}

open_window :: proc(build_ui: proc(ctx: ^Context),
	title: cstring = "Sati",
	width: i32 = 900,
	height: i32 = 600,
	options: Window_Options = WINDOW_DEFAULT,
	ctx: ^Context = nil) -> Error {
	if build_ui == nil {
		log_error("Sati: cannot open window", "missing UI function", "")
		return .Invalid_Options
	}
	return init_context(title, width, height, false, {}, options, build_ui, ctx)
}

init_headless :: proc(width: f32 = 320, height: f32 = 200, options: Headless_Options = {}, ctx: ^Context = nil) -> Error {
	return init_context(nil, 0, 0, true, {width, height}, {allocator = options.allocator, scratch_bytes = options.scratch_bytes, fps = options.fps}, ctx = ctx)
}

@(private)
init_context :: proc(title: cstring,
	width,
	height: i32,
	headless: bool,
	layout_size: [2]f32,
	options: Window_Options,
	build_ui: proc(ctx: ^Context) = nil,
	ctx: ^Context) -> Error {
	target := ctx != nil ? ctx : &default_ui_context
	if target.internal != nil {
		log_error("Sati: cannot initialize context", "the context is already initialized",
			"deinitialize it first, or use a different context")
		return .Already_Initialized
	}
	if cap, capped := options.fps.(f32); capped && (!(cap > 0) || math.is_inf(cap)) {
		log_error("Sati: invalid frame rate", "use a positive finite frame cap or a named frame mode", "")
		return .Invalid_Options
	}
	if !headless && (options.gpu < min(GPU_Preference) || options.gpu > max(GPU_Preference)) {
		log_error("Sati: invalid GPU preference", fmt.tprintf("GPU preference %d is not supported", int(options.gpu)),
			"use .Default, .Integrated, or .Discrete")
		return .Invalid_Options
	}
	allocator := options.allocator
	if allocator.procedure == nil {
		allocator = context.allocator
	}
	memory, allocation_error := mem.alloc_bytes(
		size_of(State),
		alignment = align_of(State),
		allocator = allocator,
	)
	if allocation_error != nil || memory == nil {
		log_error(
			"Sati: failed to allocate context state",
			"the allocator could not provide the context's memory",
			"check the supplied allocator and available memory",
		)
		return .Out_Of_Memory
	}

	mem.zero(raw_data(memory), len(memory))
	state := cast(^State)raw_data(memory)
	state.ctx = target
	state.build_ui = build_ui
	state.allocator  = allocator
	state.interaction.input.events.allocator = allocator
	state.interaction.drag.payload.allocator = allocator
	state.interaction.input.text_bytes.allocator = allocator
	state.interaction.activations.allocator = allocator
	state.interaction.results = make(map[Element_ID]Interaction_Result, allocator)
	for regs in ([2]^Input_Registrations{&state.interaction.registrations, &state.spare_registrations}) {
		regs.offers.allocator = allocator
		regs.shortcuts.allocator = allocator
		regs.targets.allocator = allocator
		regs.target_index_by_id = make(map[Element_ID]int, allocator)
	}
	for frame in ([2]^Element_Frame{&state.layout.completed, &state.layout.building}) {
		frame.clips.allocator = allocator
		frame.order.allocator = allocator
		frame.elements.allocator = allocator
		frame.indices = make(map[u64]int, allocator)
	}
	state.layout.roots.allocator = allocator
	state.render_commands.commands.allocator      = allocator
	state.render_commands.gradients.allocator     = allocator
	state.render_commands.overlay_nodes.allocator = allocator
	state.render_commands.clip_rects.allocator    = allocator
	state.render_commands.overlay_stack.allocator = allocator
	state.state_memory = memory
	state.theme = GRUVBOX
	state.headless = headless
	state.fps = -1
	state.layout.pixel_density = 1

	state.fonts.fonts.allocator = allocator
	state.fonts.runs = make(map[Font_Run_Key]Font_Run_Entry, allocator)
	state.renderer.allocator             = allocator
	state.renderer.instances.allocator   = allocator
	state.renderer.batches.allocator     = allocator
	state.renderer.gradients.allocator   = allocator
	state.renderer.atlas.pages.allocator = allocator
	state.renderer.atlas.raster_pixels.allocator = allocator
	state.renderer.atlas.glyphs = make(map[Glyph_Key]Glyph, allocator)
	state.images.allocator = allocator
	target.internal = state
	state.redraw_frames = 2
	succeeded := false
	defer if !succeeded {
		deinit(target)
	}
	if error := init_platform(state, title, width, height, options); error != .None {
		return error
	}
	scratch_bytes := options.scratch_bytes > 0 ? options.scratch_bytes : u32(2 * 1024 * 1024)
	state.scratch.blocks.allocator = allocator
	state.text_scratch.blocks.allocator = allocator
	state.text_scratch.initial_bytes = 64 * 1024
	if u64(scratch_bytes) > u64(max(int)) {
		log_error("Sati: invalid frame scratch capacity",
			fmt.tprintf("%d bytes exceed the platform's supported size", scratch_bytes),
			"choose a smaller scratch_bytes value")
		return .Invalid_Options
	}
	if scratch_grow(&state.scratch, int(scratch_bytes)) != nil {
		log_error(
			"Sati: failed to allocate frame scratch",
			"the allocator could not provide the requested scratch buffer",
			"check Options.scratch_bytes, the allocator and available memory",
		)
		return .Out_Of_Memory
	}
	if error := init_layout(state, layout_size); error != .None {
		return error
	}
	if !headless {
		if error := init_builtin_font(state); error != .None {
			return error
		}
		filter := options.vulkan_driver_filter
		if filter == nil && options.vulkan_driver == nil {filter = gpu_preference_filter(options.gpu)}
		requested := [2]cstring{options.vulkan_driver, filter}
		for value, index in requested {
			if value == nil {continue}
			owned, err := strings.clone_to_cstring(string(value), state.allocator)
			if err != nil {
				log_error("Sati: failed to copy Vulkan driver selection",
					"the allocator could not copy the requested driver configuration",
					"check the supplied allocator and available memory")
				return .Out_Of_Memory
			}
			state.renderer.vulkan_environment[index] = owned
		}
		prefer_low_power := options.gpu == .Integrated
		if !gpu_init(&state.renderer, state.platform_window, prefer_low_power) {
			if options.vulkan_driver == nil && filter == nil {return .Renderer_Init}
			log_warning("Sati: GPU initialization failed with the requested Vulkan selection", "retrying with the application environment", "")
			for &value in state.renderer.vulkan_environment {
				if value != nil {delete(value, state.allocator)}
				value = nil
			}
			if !gpu_init(&state.renderer, state.platform_window, prefer_low_power) {return .Renderer_Init}
		}
	}
	if !set_fps(options.fps, target) {
		log_error("Sati: failed to configure presentation",
			fmt.tprintf("the requested frame rate or presentation mode %v could not be configured", options.fps),
			"choose a supported presentation mode and check the GPU driver")
		return .Renderer_Init
	}
	if !headless {
		state.next_native_window = native_windows
		native_windows = state
	}
	succeeded = true
	return .None
}

@(private)
gpu_preference_filter :: proc(preference: GPU_Preference) -> cstring {
	switch preference {
	case .Default:
		return nil
	case .Integrated:
		when ODIN_OS == .Linux {
			return "*radeon*,*intel*"
		} else when ODIN_OS == .Windows {
			return "*amd*,*igvk*,*igx*"
		}
	case .Discrete:
		when ODIN_OS == .Linux {
			return "*nvidia*"
		} else when ODIN_OS == .Windows {
			return "*nv-vk*"
		}
	}
	return nil
}

@(private)
init_sdl_video :: proc() -> bool {
	if .VIDEO not_in SDL.WasInit({.VIDEO}) {
		if SDL.GetHint(SDL.HINT_IME_IMPLEMENTED_UI) == nil {
			if !SDL.SetHint(SDL.HINT_IME_IMPLEMENTED_UI, "composition") {log_warning("SDL: could not request inline composition", sdl_error(), "")}
		}
		when ODIN_OS == .Linux {
			if SDL.GetHint(SDL.HINT_VIDEO_DRIVER) == nil &&
			   (string(SDL.getenv("WAYLAND_DISPLAY")) != "" || string(SDL.getenv("XDG_SESSION_TYPE")) == "wayland") {
				if SDL.SetHint(SDL.HINT_VIDEO_DRIVER, "wayland") {
					initialized := SDL.InitSubSystem({.VIDEO})
					_ = SDL.ResetHint(SDL.HINT_VIDEO_DRIVER)
					if initialized {return true}
				}
			}
		}
	}
	return SDL.InitSubSystem({.VIDEO})
}

@(private)
init_platform :: proc(state: ^State, title: cstring, width, height: i32, options: Window_Options) -> Error {
	if state.platform_window != nil || state.sdl_acquired {return .Already_Initialized}
	if state.headless {
		return .None
	}
	if width < 0 || height < 0 {
		log_error(
			"Sati: invalid window dimensions",
			"window width and height cannot be negative",
			"use positive dimensions or zero for the default size",
		)
		return .Invalid_Options
	}
	if !init_sdl_video() {
		log_error("SDL: failed to initialize video", sdl_error(), "check the display server and SDL video driver")
		return .SDL_Init
	}
	state.sdl_acquired = true
	if native_context_count == 0 {
		frame_wake_event = SDL.RegisterEvents(1)
	}
	native_context_count += 1
	title := title != nil ? title : cstring("Sati")
	width := width > 0 ? width : i32(900)
	height := height > 0 ? height : i32(600)
	flags := options.window_flags + {.HIDDEN}
	state.platform_window = SDL.CreateWindow(title, c.int(width), c.int(height), flags)
	if state.platform_window == nil {
		log_error(
			"SDL: failed to create the window",
			sdl_error(),
			"check the requested dimensions and window flags",
		)
		return .Window_Create
	}
	state.window_id = SDL.GetWindowID(state.platform_window)
	state.images.loader.window_id = state.window_id
	state.images.loader.wake_event = frame_wake_event
	if state.window_id == 0 {
		log_error("SDL: failed to get the window ID", sdl_error(),
			"check the SDL window and video driver")
		return .Window_Create
	}
	return .None
}

@(private)
deinit_platform :: proc(state: ^State) {
	if state == nil {return}
	if state.platform_window != nil {
		SDL.DestroyWindow(state.platform_window)
		state.platform_window = nil
	}
	if state.sdl_acquired {
		state.sdl_acquired = false
		native_context_count -= 1
		SDL.QuitSubSystem({.VIDEO})
	}
}

@(private)
init_layout :: proc(state: ^State, layout_size: [2]f32) -> Error {
	if state == nil {return .Invalid_Options}
	size := layout_size
	if state.headless {
		if size.x == 0 && size.y == 0 {
			size = {320, 200}
		}
	} else {
		width, height: c.int
		if !SDL.GetWindowSize(state.platform_window, &width, &height) {
			log_error(
				"SDL: failed to get the initial window size",
				sdl_error(),
				"check that the window and video driver are available",
			)
			return .Window_Size
		}
		size = {f32(width), f32(height)}
	}
	if !(size.x > 0 && size.y > 0) || math.is_inf(size.x) || math.is_inf(size.y) {
		log_error(
			"Sati: invalid layout dimensions",
			"layout width and height must both be positive",
			"pass positive dimensions to init_headless",
		)
		return .Invalid_Options
	}
	state.layout.viewport = size
	return .None
}

deinit :: proc(ctx: ^Context = nil) {
	target := ctx != nil ? ctx : &default_ui_context
	if target.internal == nil {
		return
	}
	state := get_context_state(target)
	if state == nil || state.is_frame_open {
		log_error("Sati: cannot deinitialize context", "the context was copied or has an open frame", "end the frame on the original context")
		return
	}
	if state.sdl_acquired {
		for link := &native_windows; link^ != nil; link = &link^.next_native_window {
			if link^ == state {
				link^ = state.next_native_window
				break
			}
		}
	}
	input_text_session(state, false)
	delete(state.interaction.input.events)
	delete(state.interaction.drag.payload)
	delete(state.interaction.input.text_bytes)
	delete(state.interaction.activations)
	delete(state.interaction.results)
	for regs in ([2]^Input_Registrations{&state.interaction.registrations, &state.spare_registrations}) {
		delete(regs.target_index_by_id)
		delete(regs.targets)
		delete(regs.shortcuts)
		delete(regs.offers)
	}
	for frame in ([2]^Element_Frame{&state.layout.completed, &state.layout.building}) {
		delete(frame.clips)
		delete(frame.order)
		delete(frame.elements)
		delete(frame.indices)
	}
	delete(state.layout.roots)
	delete(state.render_commands.commands)
	delete(state.render_commands.gradients)
	delete(state.render_commands.overlay_nodes)
	delete(state.render_commands.clip_rects)
	delete(state.render_commands.overlay_stack)
	images_shutdown(&state.images)
	gpu_shutdown(&state.renderer)
	font_shutdown(&state.fonts)
	allocator := state.allocator
	memory := state.state_memory
	scratch_destroy(&state.scratch)
	scratch_destroy(&state.text_scratch)

	deinit_platform(state)
	target.internal = nil
	delete(memory, allocator)
}

@(private)
get_context_state :: proc(ctx: ^Context) -> ^State {
	target := ctx != nil ? ctx : &default_ui_context
	state  	:= cast(^State)target.internal
	return state != nil && state.ctx == target ? state : nil
}

@(private)
window_state :: proc(ctx: ^Context) -> ^State {
	state := get_context_state(ctx)
	return state != nil && state.platform_window != nil && SDL.IsMainThread() ? state : nil
}

get_window_id :: proc(ctx: ^Context = nil) -> SDL.WindowID {
	state := window_state(ctx)
	return state != nil ? state.window_id : 0
}

next_frame :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.close_requested {return false}
	if state.headless || state.is_frame_open {
		log_error("Sati: invalid automatic window loop", "the context is headless or a frame is already open", "use explicit begin_frame and end_frame for headless contexts")
		return false
	}
	if native_context_count != 1 {
		log_error("Sati: next_frame supports exactly one native context", "several native contexts are open", "distribute events manually and check begin_frame and end_frame")
		return false
	}
	if !SDL.IsMainThread() {
		log_error("Sati: next_frame must run on the SDL main thread", "called from another thread", "")
		return false
	}
	if state.is_frame_prepared {return true}
	for {
		event: SDL.Event
		for SDL.PollEvent(&event) {handle_event(&event, ctx)}
		if state.close_requested {return false}
		deadline, scheduled := get_frame_deadline(state)
		now := SDL.GetTicksNS()
		if scheduled && deadline <= now {
			if prepare_frame(state, SDL.GetTicksNS) {return true}
			if state.close_requested {return false}
			continue
		}
		_ = SDL.ClearError()
		if SDL.WaitEventTimeout(&event, frame_wait_timeout(deadline, scheduled, now)) {
			handle_event(&event, ctx)
		} else if message := sdl_error(); len(message) != 0 {
			log_error("SDL: event wait failed", message, "")
			state.close_requested = true
			return false
		}
	}
}

next_window_frame :: proc() -> ^Context {
	return next_window_frame_internal(false)
}

run :: proc() -> bool {
	if !window_loop_valid(true) {return false}
	defer {
		for state := native_windows; state != nil; {
			next := state.next_native_window
			if state.build_ui != nil && !state.is_frame_open {deinit(state.ctx)}
			state = next
		}
	}
	for {
		temp := runtime.default_temp_allocator_temp_begin()
		defer runtime.default_temp_allocator_temp_end(temp)
		ctx := next_window_frame_internal(true)
		if ctx == nil {return native_windows == nil}
		if !begin_frame(ctx) {continue}
		get_context_state(ctx).build_ui(ctx)
		end_frame(ctx)
	}
}

@(private)
window_loop_valid :: proc(require_ui: bool) -> bool {
	if native_windows == nil {return true}
	if !SDL.IsMainThread() {
		log_error("Sati: the window loop must run on the SDL main thread", "called from another thread", "")
		return false
	}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.is_frame_open || state.is_frame_prepared {
			log_error("Sati: cannot advance the window loop", "a window has an unfinished frame", "call begin_frame and end_frame before advancing")
			return false
		}
		if require_ui && state.build_ui == nil {
			log_error("Sati: cannot run window loop", "a native window has no UI function", "supply build_ui to init or use open_window")
			return false
		}
	}
	return true
}

@(private)
next_window_frame_internal :: proc(require_ui: bool) -> ^Context {
	if native_windows == nil || !window_loop_valid(require_ui) {return nil}
	for {
		event: SDL.Event
		for SDL.PollEvent(&event) {route_window_event(&event)}
		ready: ^State
		deadline: u64
		scheduled := false
		for state := native_windows; state != nil; {
			next := state.next_native_window
			if state.close_requested {
				deinit(state.ctx)
			} else if window_deadline, wants_frame := get_frame_deadline(state); wants_frame {
				if !scheduled || window_deadline < deadline {
					deadline, scheduled = window_deadline, true
				}
				if window_deadline <= SDL.GetTicksNS() &&
				   (ready == nil || state.last_frame_at_ns < ready.last_frame_at_ns) {
					ready = state
				}
			}
			state = next
		}
		if ready != nil {
			if prepare_frame(ready, SDL.GetTicksNS) {return ready.ctx}
			continue
		}
		if native_windows == nil {return nil}
		_ = SDL.ClearError()
		if SDL.WaitEventTimeout(&event, frame_wait_timeout(deadline, scheduled, SDL.GetTicksNS())) {
			route_window_event(&event)
		} else if message := sdl_error(); len(message) != 0 {
			log_error("SDL: event wait failed", message, "")
			return nil
		}
	}
}

@(private)
frame_wait_timeout :: proc(deadline: u64, scheduled: bool, now: u64) -> i32 {
	if !scheduled {return -1}
	if deadline <= now {return 0}
	remaining := deadline - now
	return i32(min(remaining / 1_000_000 + u64(remaining % 1_000_000 != 0), u64(max(i32))))
}

close_window :: proc(ctx: ^Context = nil) {
	state := window_state(ctx)
	if state == nil {return}
	if state.is_frame_open {
		state.close_after_frame = true
	} else {
		deinit(state.ctx)
	}
}

request_close :: proc(ctx: ^Context = nil) {
	if state := window_state(ctx); state != nil {state.close_requested = true}
}

set_window_title :: proc(title: cstring, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && title != nil && SDL.SetWindowTitle(state.platform_window, title)
}

get_window_size :: proc(ctx: ^Context = nil) -> (size: [2]i32, ok: bool) {
	if state := window_state(ctx); state != nil {
		ok = SDL.GetWindowSize(state.platform_window, &size.x, &size.y)
	}
	return
}

set_window_size :: proc(size: [2]i32, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && size.x > 0 && size.y > 0 && SDL.SetWindowSize(state.platform_window, size.x, size.y)
}

get_window_position :: proc(ctx: ^Context = nil) -> (position: [2]i32, ok: bool) {
	if state := window_state(ctx); state != nil && string(SDL.GetCurrentVideoDriver()) != "wayland" {
		ok = SDL.GetWindowPosition(state.platform_window, &position.x, &position.y)
	}
	return
}

set_window_position :: proc(position: [2]i32, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && string(SDL.GetCurrentVideoDriver()) != "wayland" &&
		SDL.SetWindowPosition(state.platform_window, position.x, position.y)
}

show_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || !SDL.ShowWindow(state.platform_window) {return false}
	request_frame(ctx)
	return true
}

hide_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && SDL.HideWindow(state.platform_window)
}

raise_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && SDL.RaiseWindow(state.platform_window)
}

maximize_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && SDL.MaximizeWindow(state.platform_window)
}

minimize_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && SDL.MinimizeWindow(state.platform_window)
}

restore_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && SDL.RestoreWindow(state.platform_window)
}

@(private)
IMAGE_WAKE_FALLBACK_NS :: 250_000_000

@(private)
request_frame_at :: proc(state: ^State, deadline_ns: u64) {
	if state.frame_wake_at_ns == 0 || deadline_ns < state.frame_wake_at_ns {state.frame_wake_at_ns = deadline_ns}
}

@(private)
FRAME_FAILURE_LIMIT :: 50

@(private)
schedule_frame_retry :: proc(state: ^State, delay_ns, now_ns: u64) {
	state.frame_retry_at_ns = now_ns + delay_ns
	state.frame_failures += 1
	if state.frame_failures >= FRAME_FAILURE_LIMIT && !state.close_requested {
		log_error("Sati: frames keep failing", "the retry limit was reached without a valid frame", "closing the window")
		state.close_requested = true
	}
}

request_frame :: proc(ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	if !state.headless && !SDL.IsMainThread() {
		if frame_wake_event == 0 {
			log_warning("Sati: could not request a frame", "the SDL wake event is unavailable", "")
			return
		}
		event: SDL.Event
		event.user = {type = SDL.EventType(frame_wake_event), windowID = state.window_id, data1 = &frame_wake_event}
		if !SDL.PushEvent(&event) {log_warning("Sati: could not request a frame", sdl_error(), "")}
		return
	}
	state.redraw_frames = 2
}

set_fps :: proc(fps: Frame_Rate, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	rate := fps != nil ? fps : Frame_Rate(Frame_Mode.Vsync)
	cap, capped := rate.(f32)
	if capped && (!(cap > 0) || math.is_inf(cap)) {return false}
	if !state.headless {
		if !SDL.IsMainThread() {return false}
		renderer := &state.renderer
		if !gpu_available(renderer) {return false}
		mode := SDL.GPUPresentMode.VSYNC
		if rate == Frame_Mode.Uncapped || capped {
			if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .IMMEDIATE) {
				mode = .IMMEDIATE
			} else if !capped {
				log_warning("Sati: uncapped presentation unavailable", "IMMEDIATE is unsupported", "keeping the current mode")
				return false
			}
		} else if rate == Frame_Mode.Mailbox {
			if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .MAILBOX) {
				mode = .MAILBOX
			} else {
				log_warning("Sati: mailbox presentation unavailable", "MAILBOX is unsupported", "using VSYNC")
			}
		}
		if !gpu_present_mode_set(renderer, mode) {return false}
	}
	if state.fps != rate {
		state.fps = rate
		state.fps_deadline_ns = 0
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	return true
}

@(private)
get_frame_deadline :: proc(state: ^State) -> (deadline_ns: u64, scheduled: bool) {
	now := SDL.GetTicksNS()
	input := &state.interaction.input
	if state.close_requested {return now, true}
	if !state.headless {
		if SDL.GetWindowFlags(state.platform_window) & {.HIDDEN, .MINIMIZED} != {} {return}
	}
	if state.fps != Frame_Mode.OnDemand && !state.layout.layout_failed {
		deadline := state.fps_deadline_ns == 0 ? now : state.fps_deadline_ns
		if state.renderer.gpu.device_lost {
			deadline = max(deadline, state.renderer.gpu_recovery_not_before_ms * 1_000_000)
		}
		return max(deadline, state.frame_retry_at_ns), true
	}
	if state.renderer.gpu.device_lost {
		retry := state.renderer.gpu_recovery_not_before_ms * 1_000_000
		return max(now, max(retry, state.frame_retry_at_ns)), true
	}
	if state.frame_retry_at_ns > now {return state.frame_retry_at_ns, true}
	if len(input.events) != 0 || input.cancel_pending {return now, true}
	if state.redraw_frames != 0 || state.frame_retry_at_ns != 0 || state.fonts.measure_cache_dirty {return now, true}
	deadline_ns = state.frame_wake_at_ns
	results, decoding := image_loader_pending(&state.images.loader)
	if results {return now, true}
	if decoding && (deadline_ns == 0 || deadline_ns > now + IMAGE_WAKE_FALLBACK_NS) {
		deadline_ns = now + IMAGE_WAKE_FALLBACK_NS
	}
	return deadline_ns, deadline_ns != 0
}

begin_frame :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.is_frame_open || !state.headless && !SDL.IsMainThread() {
		log_error("Sati: cannot begin frame", "the context is unavailable or already in a frame", "initialize the context and end any open frame")
		return false
	}
	if !state.is_frame_prepared && !prepare_frame(state, SDL.GetTicksNS) {return false}
	state.is_frame_prepared = false
	if !begin_layout(state) {
		discard_candidate(state)
		input_reset_batch(&state.interaction.input)
		schedule_frame_retry(state, 100_000_000, SDL.GetTicksNS())
		return false
	}
	state.is_frame_open = true
	state.fonts.measure_cache_dirty = false
	return true
}

@(private)
prepare_frame :: proc(state: ^State, $ticks_ns: proc "c" () -> u64) -> bool {
	if state.close_requested {return false}
	defer if !state.is_frame_prepared {
		if !state.close_requested {schedule_frame_retry(state, 100_000_000, ticks_ns())}
		if state.platform_window != nil && SDL.GetMouseFocus() == state.platform_window {
			state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.interaction.input.pointer.position)
		}
	}
	if state.redraw_frames > 0 {state.redraw_frames -= 1}
	state.frame_wake_at_ns = 0
	state.frame_retry_at_ns = 0
	if len(state.interaction.input.events) != 0 {state.redraw_frames = max(state.redraw_frames, 1)}
	if !state.headless {
		window_width_units, window_height_units: c.int
		if !SDL.GetWindowSize(state.platform_window, &window_width_units, &window_height_units) {
			log_error(
				"SDL: failed to get the window size for a frame",
				sdl_error(),
				"the frame was not started; the window size will be queried again",
			)
			return false
		}
		state.layout.viewport = {f32(window_width_units), f32(window_height_units)}
		pixel_density := SDL.GetWindowPixelDensity(state.platform_window)
		if !(pixel_density > 0) || math.is_inf(pixel_density) {
			pixel_density = 1
		}
		if pixel_density != state.layout.pixel_density {
			state.layout.pixel_density = pixel_density
		}
	}
	state.interaction.input.window_focused = state.headless || SDL.GetKeyboardFocus() == state.platform_window
	state.layout.geometry_stale = state.layout.viewport != state.layout.completed.viewport ||
		state.layout.pixel_density != state.layout.completed.pixel_density
	if state.layout.geometry_stale {
		input_discard_pointer(&state.interaction)
	}
	previous_focus := state.interaction.focus.id
	if !route_input_events(state) {input_text_session(state, false); return false}
	focus := &state.interaction.focus
	if focus.id != previous_focus && focus.visible {
		if index := get_target_index(&state.interaction, focus.id); index >= 0 {
			focus_bounds_reveal(&state.layout, focus.id, state.interaction.targets[index].clip_index)
		}
	}
	if state.close_requested {input_reset_batch(&state.interaction.input); input_text_session(state, false); return false}
	if images_sync(&state.images, &state.renderer) {
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	frame_ticks_ns := ticks_ns()
	state.last_frame_at_ns = frame_ticks_ns
	if cap, capped := state.fps.(f32); capped {
		interval_ns := u64(clamp(math.ceil(1e9 / f64(cap)), 1, f64(max(i64))))
		deadline := state.fps_deadline_ns
		if deadline == 0 || frame_ticks_ns < deadline {
			state.fps_deadline_ns = frame_ticks_ns + interval_ns
		} else {
			state.fps_deadline_ns = deadline + ((frame_ticks_ns - deadline) / interval_ns + 1) * interval_ns
		}
	}
	if !state.layout.geometry_stale {
		wheel_route_scroll(state)
	}
	state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.interaction.input.pointer.position)
	state.focus_before_build = state.interaction.focus
	state.interaction.registrations, state.spare_registrations = state.spare_registrations, state.interaction.registrations
	state.interaction.registration_scope_id, state.interaction.active_scope_id = {}, {}
	state.interaction.focus_restore = {}
	clear(&state.interaction.offers)
	clear(&state.interaction.shortcuts)
	clear(&state.interaction.targets)
	clear(&state.interaction.target_index_by_id)
	state.interaction.input.text_area_owner = {}
	state.interaction.input.text_area_caret_y, state.interaction.input.text_area_caret_height = 0, 0
	state.interaction.registration_failed = false
	scratch_reset(&state.scratch)
	state.layout.layout_failed = false
	state.frame_sequence += 1
	state.fonts.frame = state.frame_sequence
	font_instances_prune(&state.fonts)
	font_runs_prune(&state.fonts)
	state.is_frame_prepared = true
	return true
}

discard_candidate :: proc(state: ^State) {
	interaction := &state.interaction
	interaction.registrations, state.spare_registrations = state.spare_registrations, interaction.registrations
	interaction.focus = state.focus_before_build
	interaction.focus_restore, interaction.registration_scope_id = {}, {}
}

end_frame :: proc(ctx: ^Context = nil) -> bool {
	return end_frame_with_present(ctx, present_frame)
}

end_frame_with_present :: proc(ctx: ^Context, present: proc(^State, ^Element_Frame) -> bool) -> (published: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || !state.headless && !SDL.IsMainThread() {return false}
	defer if state.close_after_frame {deinit(state.ctx)}
	defer input_reset_batch(&state.interaction.input)
	defer if !published {discard_candidate(state)}
	state.is_frame_open = false
	layout := &state.layout
	interaction := &state.interaction
	if layout.layout_failed || interaction.registration_failed || !prepaint(state) {
		if !layout.layout_failed {layout_submit_failed(state, "could not prepare the frame")}
		state.redraw_frames = 0
		return false
	}
	prepare_hit_geometry(&layout.building, interaction)
	if !present(state, &layout.building) {
		schedule_frame_retry(state, 32_000_000, SDL.GetTicksNS())
		return false
	}
	layout.completed, layout.building = layout.building, layout.completed
	layout.geometry_stale = false
	state.frame_failures = 0
	if interaction.focus_restore.id != 0 {
		set_focus(interaction.focus_restore, ctx = state.ctx)
		interaction.focus_restore = {}
	}
	input_targets_reconcile(interaction)
	interaction.hovered_target_id, _ = get_target_at_pointer(state, interaction.input.pointer.position)
	input_text_session(state, true)
	return true
}

present_frame :: proc(state: ^State, candidate: ^Element_Frame) -> bool {
	if state.headless {return true}
	if SDL.GetWindowFlags(state.platform_window) & {.HIDDEN, .MINIMIZED} != {} {return false}
	was_lost := state.renderer.gpu.device_lost
	if !ensure_gpu_device(&state.renderer) {return false}
	if was_lost {
		images_sync(&state.images, &state.renderer)
		images_recover(&state.images, &state.renderer)
	}
	width, height: c.int
	if !SDL.GetWindowSize(state.platform_window, &width, &height) {return false}
	if candidate.viewport != ([2]f32{f32(width), f32(height)}) {
		state.layout.geometry_stale = true
		return false
	}
	commands := &state.render_commands
	defer clear(&commands.commands)
	viewport := Clip_Rect{0, 0, candidate.viewport.x, candidate.viewport.y}
	if !build_render_commands(state, commands, viewport, candidate) {return false}
	clear_color := SDL.FColor{0, 0, 0, 1}
	if .TRANSPARENT in SDL.GetWindowFlags(state.platform_window) {clear_color.a = 0}
	return gpu_render(&state.renderer, commands, clear_color, candidate.pixel_density, &state.fonts)
}

@(private)
sdl_error :: proc() -> string {
	return string(SDL.GetError())
}

@(private)
log_error :: proc(operation, cause, help: string) {
	fmt.eprintln("error:", operation)
	if len(cause) > 0 {
		fmt.eprintln("  cause:", cause)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

@(private)
log_warning :: proc(operation, detail, help: string) {
	fmt.eprintln("warning:", operation)
	if len(detail) > 0 {
		fmt.eprintln("  note:", detail)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

@(private)
log_note :: proc(values: ..any) {
	fmt.eprint("  note: ")
	fmt.eprintln(..values)
}
