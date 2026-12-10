package sati

import render "renderer"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import SDL "../vendor/sdl3"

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
Render_Result :: render.Render_Result

@(private)
Render_Backend :: struct {
	data:             rawptr,
	render:           proc(data: rawptr, paint_frame: ^render.Paint_Frame, fonts: ^Fonts, reveal_window: bool) -> Render_Result,
	set_present_mode: proc(data: rawptr, mode: Frame_Mode, capped: bool) -> bool,
	ensure_ready:     proc(data: rawptr) -> (ready: bool, recovered: bool),
	device_lost:      proc(data: rawptr) -> (lost: bool, retry_not_before_ns: u64),
	suspend_surface:  proc(data: rawptr),
	resume_surface:   proc(data: rawptr) -> bool,
	trim_memory:      proc(data: rawptr, fonts: ^Fonts),
	shutdown:         proc(data: rawptr),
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
	frame_failures:          u32,
	show_on_first_frame:     bool,
	present_skip_transient:  bool,
	hit_test_installed:      bool,
	sdl_acquired:            bool,
	fonts:               Fonts,
	layout:              Layout,
	theme:               Theme,
	theme_mode:          Theme_Mode,
	last_frame_at_ns:    u64,
	frame_time_ns:       u64,
	headless_time_ns:    u64,
	frame_dt:            f32,
	interaction:         Interaction,
	spare_registrations: Input_Registrations,
	focus_before_build:  Focus,
	scroll_step:         f32,
	element_states:      Element_State_Store,
	text_edit:           Text_Edit_State,
	text_bridge:         Text_Bridge_State,
	dnd:                 Drag_State,
	touch:               Touch_State,
	dialogs:             Dialog_Manager,
	menus:               Menu_Manager,
	platform_output:     Platform_Output,
	cursors:             Platform_Cursors,
	text_input_platform: Platform_Text_Input,
	platform:            Platform_Services,
	headless_platform:   Headless_Platform_State,
	sdl_platform:        SDL_Platform_State,
	metrics:             Platform_Metrics,
	text_size_curve:     [101]f32,
	app_backgrounded:    bool,
	surface_suspended:   bool,
	app_handles_back:    bool,
	render_backend:      Render_Backend,
	renderer:            render.Renderer,
	images:              Images,
	paint_frame:         render.Paint_Frame,
	paint_scratch:       Paint_Scratch,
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

Frame_Mode :: enum {Vsync, Adaptive, Uncapped, OnDemand}
Frame_Rate :: union {f32, Frame_Mode}

Window_Options :: struct {
	window_flags:  SDL.WindowFlags,
	allocator:     mem.Allocator,
	scratch_bytes: u32,
	fps:           Frame_Rate,
	gpu:           GPU_Preference,
	vulkan_driver: cstring,
	vulkan_driver_filter: cstring,
}

DEFAULT_WINDOW :: Window_Options{window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT}, gpu = .Integrated, fps = .Vsync}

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
	options: Window_Options = DEFAULT_WINDOW,
	build_ui: proc(ctx: ^Context) = nil,
	ctx: ^Context = nil) -> Error {
	return init_context(title, width, height, false, {}, options, build_ui, ctx)
}

open_window :: proc(build_ui: proc(ctx: ^Context),
	title: cstring = "Sati",
	width: i32 = 900,
	height: i32 = 600,
	options: Window_Options = DEFAULT_WINDOW,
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

set_headless_viewport :: proc(size: [2]f32, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.headless || state.is_frame_open ||
	   !(size.x > 0 && size.y > 0) || math.is_inf(size.x) || math.is_inf(size.y) {return false}
	if state.layout.viewport != size {
		state.layout.viewport = size
		request_frame(ctx)
	}
	return true
}

set_headless_pixel_density :: proc(density: f32, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.headless || state.is_frame_open ||
	   !(density > 0) || math.is_inf(density) {return false}
	if state.layout.pixel_density != density {
		state.layout.pixel_density = density
		request_frame(ctx)
	}
	return true
}

@(private)
init_context :: proc(title: cstring,
	width,
	height: i32,
	headless: bool,
	layout_size: [2]f32,
	options: Window_Options,
	build_ui: proc(ctx: ^Context) = nil,
	ctx: ^Context,
	parent_window: ^SDL.Window = nil,
	popup_offset: [2]i32 = {}) -> Error {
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
	state.interaction.input.text_buffer.allocator = allocator
	state.interaction.input.external_drops.allocator = allocator
	state.interaction.input.drop_buffer.allocator = allocator
	state.interaction.input.window_focused = headless
	state.interaction.results = make(map[Element_ID]Interaction_Result, allocator)
	element_state_store_init(&state.element_states, allocator)
	text_edit_state_init(&state.text_edit, allocator)
	text_bridge_init(&state.text_bridge, allocator)
	dnd_state_init(&state.dnd, allocator)
	dialog_manager_init(&state.dialogs, allocator)
	menu_manager_init(&state.menus, allocator)
	for regs in ([2]^Input_Registrations{&state.interaction.registrations, &state.spare_registrations}) {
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
	state.paint_frame.commands.allocator        = allocator
	state.paint_frame.gradients.allocator       = allocator
	state.paint_frame.overlay_nodes.allocator   = allocator
	state.paint_frame.polyline_points.allocator = allocator
	state.paint_scratch.clip_rects.allocator    = allocator
	state.paint_scratch.overlay_stack.allocator = allocator
	state.state_memory = memory
	state.theme = GRUVBOX
	state.scroll_step = DEFAULT_SCROLL_STEP
	state.headless = headless
	state.fps = -1
	state.frame_time_ns = headless ? 0 : SDL.GetTicksNS()
	state.layout.pixel_density = 1

	state.fonts.fonts.allocator = allocator
	state.fonts.runs = make(map[Font_Run_Key]Font_Run_Entry, allocator)
	render.init_storage(&state.renderer, allocator)
	state.images.allocator = allocator
	target.internal = state
	state.redraw_frames = 2
	succeeded := false
	defer if !succeeded {
		deinit(target)
	}
	if error := init_platform(state, title, width, height, options, parent_window, popup_offset); error != .None {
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
		gpu_ok := render.gpu_init(&state.renderer, state.platform_window, prefer_low_power)
		if !gpu_ok && (options.vulkan_driver != nil || filter != nil) {
			log_warning("Sati: GPU initialization failed with the requested Vulkan selection", "retrying with the application environment", "")
			for &value in state.renderer.vulkan_environment {
				if value != nil {delete(value, state.allocator)}
				value = nil
			}
			gpu_ok = render.gpu_init(&state.renderer, state.platform_window, prefer_low_power)
		}
		if !gpu_ok && .TRANSPARENT in options.window_flags {
			log_warning("Sati: transparent GPU window unsupported on this backend", "retrying with an opaque window", "")
			if state.hit_test_installed {
				_ = SDL.SetWindowHitTest(state.platform_window, nil, nil)
				state.hit_test_installed = false
			}
			SDL.DestroyWindow(state.platform_window)
			opaque_flags := options.window_flags - {.TRANSPARENT}
			if state.show_on_first_frame {opaque_flags += {.HIDDEN}}
			win_title := title != nil ? title : cstring("Sati")
			win_w := width > 0 ? width : i32(900)
			win_h := height > 0 ? height : i32(600)
			if parent_window != nil {
				state.platform_window = SDL.CreatePopupWindow(parent_window, c.int(popup_offset.x), c.int(popup_offset.y), c.int(win_w), c.int(win_h), opaque_flags)
			} else {
				state.platform_window = SDL.CreateWindow(win_title, c.int(win_w), c.int(win_h), opaque_flags)
			}
			if state.platform_window == nil {return .Window_Create}
			state.window_id = SDL.GetWindowID(state.platform_window)
			state.images.loader.window_id = state.window_id
			if state.window_id == 0 {return .Window_Create}
			sdl_refresh_metrics(state)
			gpu_ok = render.gpu_init(&state.renderer, state.platform_window, prefer_low_power)
		}
		if !gpu_ok {return .Renderer_Init}
		state.render_backend = sdl_gpu_render_backend(&state.renderer)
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
		when ODIN_PLATFORM_SUBTARGET == .Android {
			return nil
		} else when ODIN_OS == .Linux {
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
start_hidden :: proc(flags: SDL.WindowFlags) -> bool {
	return .HIDDEN not_in flags && .MINIMIZED not_in flags
}

@(private)
init_sdl_video :: proc() -> bool {
	if .VIDEO not_in SDL.WasInit({.VIDEO}) {
		if SDL.GetHint(SDL.HINT_IME_IMPLEMENTED_UI) == nil {
			if !SDL.SetHint(SDL.HINT_IME_IMPLEMENTED_UI, "composition") {log_warning("SDL: could not request inline composition", sdl_error(), "")}
		}
		if SDL.GetHint(SDL.HINT_TOUCH_MOUSE_EVENTS) == nil {
			_ = SDL.SetHint(SDL.HINT_TOUCH_MOUSE_EVENTS, "0")
		}
		when ODIN_PLATFORM_SUBTARGET == .Android {
			if SDL.GetHint(SDL.HINT_ANDROID_TRAP_BACK_BUTTON) == nil {
				_ = SDL.SetHint(SDL.HINT_ANDROID_TRAP_BACK_BUTTON, "1")
			}
		}
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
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
init_platform :: proc(
	state: ^State,
	title: cstring,
	width, height: i32,
	options: Window_Options,
	parent_window: ^SDL.Window = nil,
	popup_offset: [2]i32 = {},
) -> Error {
	if state.platform_window != nil || state.sdl_acquired {return .Already_Initialized}
	if state.headless {
		state.platform = headless_platform_init(&state.headless_platform, state.allocator)
		state.metrics = state.headless_platform.metrics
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
	if frame_wake_event == 0 {
		frame_wake_event = SDL.RegisterEvents(1)
	}
	native_context_count += 1
	title := title != nil ? title : cstring("Sati")
	width := width > 0 ? width : i32(900)
	height := height > 0 ? height : i32(600)
	flags := options.window_flags
	if start_hidden(flags) {
		flags += {.HIDDEN}
		state.show_on_first_frame = true
	}
	if parent_window != nil {
		state.platform_window = SDL.CreatePopupWindow(parent_window, c.int(popup_offset.x), c.int(popup_offset.y), c.int(width), c.int(height), flags)
	} else {
		state.platform_window = SDL.CreateWindow(title, c.int(width), c.int(height), flags)
	}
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
	sdl_platform_init(state)
	return .None
}

@(private)
deinit_platform :: proc(state: ^State) {
	if state == nil {return}
	if !state.headless && state.interaction.input.pointer.down {
		_ = SDL.CaptureMouse(false)
	}
	platform_cursors_destroy(&state.cursors)
	if !state.headless && state.text_input_platform.active && state.platform_window != nil {
		_ = SDL.StopTextInput(state.platform_window)
		state.text_input_platform = {}
	}
	if state.platform_window != nil {
		if state.hit_test_installed {
			_ = SDL.SetWindowHitTest(state.platform_window, nil, nil)
			state.hit_test_installed = false
		}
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
		viewport, pixel_density, ok := platform_layout_metrics(state.platform_window)
		if !ok {
			log_error(
				"SDL: failed to get the initial window size",
				sdl_error(),
				"check that the window and video driver are available",
			)
			return .Window_Size
		}
		size = viewport
		state.layout.pixel_density = pixel_density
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
	delete(state.interaction.input.events)
	delete(state.interaction.input.text_buffer)
	delete(state.interaction.input.external_drops)
	delete(state.interaction.input.drop_buffer)
	delete(state.interaction.results)
	for regs in ([2]^Input_Registrations{&state.interaction.registrations, &state.spare_registrations}) {
		delete(regs.target_index_by_id)
		delete(regs.targets)
	}
	for frame in ([2]^Element_Frame{&state.layout.completed, &state.layout.building}) {
		delete(frame.clips)
		delete(frame.order)
		delete(frame.elements)
		delete(frame.indices)
	}
	delete(state.layout.roots)
	delete(state.paint_frame.commands)
	delete(state.paint_frame.gradients)
	delete(state.paint_frame.overlay_nodes)
	delete(state.paint_frame.polyline_points)
	delete(state.paint_scratch.clip_rects)
	delete(state.paint_scratch.overlay_stack)
	images_shutdown(&state.images)
	if state.render_backend.shutdown != nil {
		state.render_backend.shutdown(state.render_backend.data)
	} else {
		render.gpu_shutdown(&state.renderer)
	}
	font_shutdown(&state.fonts)
	dnd_state_destroy(&state.dnd)
	text_bridge_destroy(&state.text_bridge)
	text_edit_state_destroy(&state.text_edit)
	element_state_store_destroy(&state.element_states)
	menu_manager_destroy(&state.menus, state)
	dialog_manager_destroy(&state.dialogs)
	if state.platform.shutdown != nil {
		state.platform.shutdown(state.platform.data)
	}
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
		if state.platform.drain_async != nil {
			_ = state.platform.drain_async(state)
		}
		if state.close_requested {return false}
		now := SDL.GetTicksNS()
		deadline, scheduled := get_frame_deadline_at(state, now)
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
		for state := native_windows; state != nil; state = state.next_native_window {
			if state.platform.drain_async != nil {
				_ = state.platform.drain_async(state)
			}
		}
		ready: ^State
		deadline: u64
		scheduled := false
		now := SDL.GetTicksNS()
		for state := native_windows; state != nil; {
			next := state.next_native_window
			if state.close_requested {
				deinit(state.ctx)
			} else if window_deadline, wants_frame := get_frame_deadline_at(state, now); wants_frame {
				if !scheduled || window_deadline < deadline {
					deadline, scheduled = window_deadline, true
				}
				if window_deadline <= now &&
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
	state.show_on_first_frame = false
	request_frame(ctx)
	return true
}

hide_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || !SDL.HideWindow(state.platform_window) {return false}
	state.show_on_first_frame = false
	return true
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
		mode, _ := rate.(Frame_Mode)
		if state.render_backend.set_present_mode == nil ||
		   !state.render_backend.set_present_mode(state.render_backend.data, mode, capped) {return false}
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
	return get_frame_deadline_at(state, state.headless ? state.headless_time_ns : SDL.GetTicksNS())
}

@(private)
get_frame_deadline_at :: proc(state: ^State, now: u64) -> (deadline_ns: u64, scheduled: bool) {
	input := &state.interaction.input
	if state.close_requested {return now, true}
	if state.app_backgrounded || state.surface_suspended {return 0, false}
	if !state.headless {
		flags := SDL.GetWindowFlags(state.platform_window)
		if .MINIMIZED in flags || (!state.show_on_first_frame && .HIDDEN in flags) {return}
	}
	lost, retry_not_before_ns := false, u64(0)
	if state.render_backend.device_lost != nil {
		lost, retry_not_before_ns = state.render_backend.device_lost(state.render_backend.data)
	}
	if state.fps != Frame_Mode.OnDemand && !state.layout.layout_failed {
		deadline := state.fps_deadline_ns == 0 ? now : state.fps_deadline_ns
		if lost {
			deadline = max(deadline, retry_not_before_ns)
		}
		return max(deadline, state.frame_retry_at_ns), true
	}
	if lost {
		return max(now, max(retry_not_before_ns, state.frame_retry_at_ns)), true
	}
	if state.frame_retry_at_ns > now {return state.frame_retry_at_ns, true}
	if len(input.events) != 0 || len(input.external_drops) != 0 || input.cancel_pending {return now, true}
	if text_bridge_has_pending_commands(&state.text_bridge) {return now, true}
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
		schedule_frame_retry(state, 100_000_000, state.headless ? state.headless_time_ns : SDL.GetTicksNS())
		return false
	}
	state.platform_output = {}
	state.is_frame_open = true
	state.fonts.measure_cache_dirty = false
	return true
}

@(private)
prepare_frame :: proc(state: ^State, $ticks_ns: proc "c" () -> u64) -> bool {
	if state.platform.drain_async != nil {
		_ = state.platform.drain_async(state)
	}
	if state.close_requested {return false}
	defer if !state.is_frame_prepared {
		if !state.close_requested {schedule_frame_retry(state, 100_000_000, state.headless ? state.headless_time_ns : ticks_ns())}
		if state.platform_window != nil && SDL.GetMouseFocus() == state.platform_window {
			state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.interaction.input.pointer.position)
		}
	}
	if state.redraw_frames > 0 {state.redraw_frames -= 1}
	state.frame_wake_at_ns = 0
	state.frame_retry_at_ns = 0
	if len(state.interaction.input.events) != 0 || len(state.interaction.input.external_drops) != 0 || state.dnd.active {
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	if !state.headless {
		viewport, pixel_density, ok := platform_layout_metrics(state.platform_window)
		if !ok {
			log_error(
				"SDL: failed to get the window size for a frame",
				sdl_error(),
				"the frame was not started; the window size will be queried again",
			)
			return false
		}
		state.layout.viewport = viewport
		state.layout.pixel_density = pixel_density
	}
	if !state.headless {
		state.interaction.input.window_focused = SDL.GetKeyboardFocus() == state.platform_window
	}
	state.layout.geometry_stale = state.layout.viewport != state.layout.completed.viewport ||
		state.layout.pixel_density != state.layout.completed.pixel_density
	if state.layout.geometry_stale {
		input_discard_pointer(&state.interaction)
	}
	previous_focus := state.interaction.focus.id
	text_bridge_drain_commands(state)
	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_accessibility_begin_frame(state)
	}
	if !route_input_events(state) {return false}
	dnd_prepare_frame(state)
	focus := &state.interaction.focus
	if focus.id != previous_focus && focus.visible {
		if index := get_target_index(&state.interaction, focus.id); index >= 0 {
			focus_bounds_reveal(&state.layout, focus.id, state.interaction.targets[index].clip_index, state.metrics.keyboard_inset)
		}
	}
	if state.close_requested {input_reset_batch(&state.interaction.input); return false}
	if sync_image_uploads(state) {
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	frame_ticks_ns := state.headless ? state.headless_time_ns : ticks_ns()
	prev_time_ns := state.frame_time_ns
	state.frame_time_ns = frame_ticks_ns
	if state.frame_sequence > 0 && frame_ticks_ns > prev_time_ns {
		state.frame_dt = min(f32(f64(frame_ticks_ns - prev_time_ns) / 1e9), FRAME_DT_MAX)
	} else {
		state.frame_dt = 0
	}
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
	touch_tick(state, frame_ticks_ns, state.frame_dt)
	if state.interaction.input.pointer.last_kind != .Touch {
		state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.interaction.input.pointer.position)
	} else if state.touch.phase == .Pending_Tap || state.touch.phase == .Long_Pressed || state.touch.phase == .Touch_Track {
		state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.touch.last_pos)
	} else {
		state.interaction.hovered_target_id = {}
	}
	state.focus_before_build = state.interaction.focus
	state.interaction.registrations, state.spare_registrations = state.spare_registrations, state.interaction.registrations
	state.interaction.registration_scope_id = {}
	state.interaction.active_scope_id = {}
	state.interaction.active_scope_z = 0
	clear(&state.interaction.targets)
	clear(&state.interaction.target_index_by_id)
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

@(private)
discard_candidate :: proc(state: ^State) {
	interaction := &state.interaction
	interaction.registrations, state.spare_registrations = state.spare_registrations, interaction.registrations
	interaction.focus = state.focus_before_build
	interaction.registration_scope_id = {}
	element_state_store_discard(&state.element_states)
}

end_frame :: proc(ctx: ^Context = nil) -> bool {
	return end_frame_with_present(ctx, present_frame)
}

@(private)
end_frame_with_present :: proc(ctx: ^Context, present: proc(^State, ^Element_Frame) -> bool) -> (published: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || !state.headless && !SDL.IsMainThread() {return false}
	defer if state.close_after_frame {deinit(state.ctx)}
	defer input_reset_batch(&state.interaction.input)
	defer text_bridge_clear_frame_commands(&state.text_bridge)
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
	state.present_skip_transient = false
	if !present(state, &layout.building) {
		if !state.present_skip_transient {
			schedule_frame_retry(state, 32_000_000, state.headless ? state.headless_time_ns : SDL.GetTicksNS())
		}
		return false
	}
	layout.completed, layout.building = layout.building, layout.completed
	layout.geometry_stale = false
	state.frame_failures = 0
	input_targets_reconcile(interaction, state.spare_registrations.active_scope_id)
	if interaction.input.pointer.last_kind != .Touch {
		interaction.hovered_target_id, _ = get_target_at_pointer(state, interaction.input.pointer.position)
	} else if state.touch.phase == .Pending_Tap || state.touch.phase == .Long_Pressed || state.touch.phase == .Touch_Track {
		interaction.hovered_target_id, _ = get_target_at_pointer(state, state.touch.last_pos)
	} else {
		interaction.hovered_target_id = {}
	}
	element_state_store_publish(&state.element_states)
	text_undo_prune(state)
	text_bridge_publish(state)
	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_accessibility_publish(state, &layout.completed)
	}
	if state.platform.apply_output != nil {
		state.platform.apply_output(state)
	}
	for &event in state.interaction.input.events {
		if event.kind == .Navigation_Back && !event.consumed {
			event.consumed = true
			if state.platform.send_system_back != nil {
				state.platform.send_system_back(state)
			}
			break
		}
	}
	if state.platform.set_back_intercept != nil {
		intercept := state.interaction.active_scope_id.id != 0 || state.app_handles_back
		state.platform.set_back_intercept(state, intercept)
	}
	return true
}

@(private)
platform_lifecycle_suspend :: proc(state: ^State) {
	if state == nil {return}
	state.app_backgrounded = true
	if state.render_backend.suspend_surface != nil {
		state.render_backend.suspend_surface(state.render_backend.data)
	}
	state.surface_suspended = true
}

@(private)
platform_lifecycle_resume :: proc(state: ^State) {
	if state == nil {return}
	if state.render_backend.resume_surface != nil {
		if state.render_backend.resume_surface(state.render_backend.data) {
			state.surface_suspended = false
		}
	} else {
		state.surface_suspended = false
	}
	state.app_backgrounded = false
	state.redraw_frames = 2
	request_frame(state.ctx)
}

@(private)
platform_handle_low_memory :: proc(state: ^State) {
	if state == nil {return}
	if state.render_backend.trim_memory != nil {
		state.render_backend.trim_memory(state.render_backend.data, &state.fonts)
	} else {
		trim_renderer_memory(&state.renderer, &state.fonts)
	}
}

@(private)
present_frame :: proc(state: ^State, candidate: ^Element_Frame) -> bool {
	if state.app_backgrounded || state.surface_suspended {
		state.present_skip_transient = true
		return false
	}
	if state.headless {return true}
	flags := SDL.GetWindowFlags(state.platform_window)
	if .MINIMIZED in flags || (!state.show_on_first_frame && .HIDDEN in flags) {
		state.present_skip_transient = true
		return false
	}
	if state.render_backend.ensure_ready == nil || state.render_backend.render == nil {return false}
	ready, recovered := state.render_backend.ensure_ready(state.render_backend.data)
	if !ready {return false}
	if recovered {
		sync_image_uploads(state)
		recover_image_uploads(state)
	}
	viewport, pixel_density, ok := platform_layout_metrics(state.platform_window)
	if !ok {return false}
	if candidate.viewport != viewport || candidate.pixel_density != pixel_density {
		state.layout.geometry_stale = true
		state.present_skip_transient = true
		state.redraw_frames = max(state.redraw_frames, 1)
		return false
	}
	clear_color := RGBA{0, 0, 0, 1}
	if .TRANSPARENT in flags {clear_color.a = 0}
	defer clear(&state.paint_frame.commands)
	if !build_paint_frame(candidate, &state.images, clear_color, &state.paint_frame, &state.paint_scratch) {return false}
	switch state.render_backend.render(state.render_backend.data, &state.paint_frame, &state.fonts, state.show_on_first_frame) {
	case .Presented:
		state.show_on_first_frame = false
		return true
	case .Skipped_Transient:
		state.present_skip_transient = true
		return false
	case .Failed:
		return false
	}
	return false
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


get_image_status :: proc(handle: Image_Handle, ctx: ^Context = nil) -> Image_Status {
	state := get_context_state(ctx)
	if state == nil {return .Invalid}
	entry := image_entry(&state.images, handle)
	if entry == nil {return .Invalid}
	if entry.status == .Ready &&
	   (!render.gpu_available(&state.renderer) || !render.gpu_image_ready(&state.renderer, handle)) {return .Loading}
	return entry.status
}

destroy_image :: proc(handle: Image_Handle, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || state.is_frame_open || state.is_frame_prepared || !state.headless && !SDL.IsMainThread() {
		log_error("Image: cannot release the image", "release images between frames on a live context", "")
		return
	}
	entry := image_entry(&state.images, handle)
	if entry == nil { return }
	render.gpu_forget_image(&state.renderer, handle)
	image_release(&state.images, entry, handle)
	request_frame(ctx)
}

@(private)
sync_image_uploads :: proc(state: ^State) -> bool {
	images := &state.images
	if len(images.loader.threads) == 0 || !render.gpu_available(&state.renderer) {return false}
	decoded := take_decoded_images(&images.loader, images.allocator)
	if decoded == nil {return false}
	defer delete(decoded, images.allocator)
	defer for result in decoded {
		if result.surface != nil {SDL.DestroySurface(result.surface)}
	}
	requests, err := make([]render.Image_Upload_Request, len(decoded), images.allocator)
	if err != nil {
		log_error("Image: could not allocate upload requests", "out of memory", "")
		for result in decoded {
			if entry := image_entry(images, result.handle); entry != nil {entry.status = .Failed}
		}
		return true
	}
	defer delete(requests, images.allocator)
	for result, i in decoded {
		entry := image_entry(images, result.handle)
		if entry == nil {continue}
		entry.status = .Failed
		surface := result.surface
		if surface == nil {continue}
		if surface.w <= 0 || surface.h <= 0 || !SDL.LockSurface(surface) {
			log_error("Image: could not access decoded pixels", sdl_error(), string(entry.path))
			continue
		}
		requests[i] = {
			handle = result.handle,
			mipmaps = entry.mipmaps,
			pixels = {cast([^]u8)surface.pixels, int(surface.w), int(surface.h), int(surface.pitch)},
		}
	}
	defer for request, i in requests {
		if request.handle != INVALID_IMAGE_HANDLE {SDL.UnlockSurface(decoded[i].surface)}
	}
	render.gpu_store_images(&state.renderer, requests)
	for request in requests {
		if request.result == .Failed {continue}
		entry := image_entry(images, request.handle)
		switch request.result {
		case .Failed:
		case .Retry_After_Recovery:
			entry.status = .Loading
			entry.needs_recovery = true
		case .Uploaded:
			entry.width, entry.height = u32(request.pixels.width), u32(request.pixels.height)
			entry.needs_recovery = false
			entry.status = .Ready
		}
	}
	return true
}

@(private)
recover_image_uploads :: proc(state: ^State) {
	images := &state.images
	for &entry in images.entries[:images.entry_count] {
		if entry.path == nil {continue}
		if (entry.status == .Ready || entry.needs_recovery) && !render.gpu_image_ready(&state.renderer, entry.handle) {
			entry.needs_recovery = false
			queue_image_decode(&images.loader, &entry, entry.handle, images.allocator)
		}
	}
}
