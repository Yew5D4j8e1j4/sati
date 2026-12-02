package sati

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import SDL "vendor:sdl3"

@(private)
FRAME_DELTA_MAX_MS :: 100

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
	ui_context:          ^Context,
	allocator:           mem.Allocator,
	memory:              []u8,
	scratch, text_scratch: Frame_Scratch,
	in_frame:            bool,
	frame_prepared:      bool,
	presentation_stale:  bool,
	headless:            bool,
	platform_window:     ^SDL.Window,
	window_id:           SDL.WindowID,
	close_requested:     bool,
	redraw_frames_remaining: u8,
	frame_number:        u64,
	fps:                 i32,
	fps_deadline_ns:     u64,
	frame_wake_at_ns:    u64,
	frame_retry_at_ns:   u64,
	frame_failures:      u32,
	gamepad:             ^SDL.Gamepad,
	gamepad_navigation:  bool,
	gamepad_acquired:    bool,
	cursors:             [Cursor_Style]^SDL.Cursor,
	cursor_retired:      ^SDL.Cursor,
	cursor_override:     Maybe(Cursor_Style),
	show_on_first_frame: bool,
	sdl_acquired:        bool,
	fonts:               Fonts,
	layout:              Layout,
	theme_name:          Theme_Name,
	theme_mode:          Theme_Mode,
	widgets:             Widget_Settings,
	tooltip_shown:       Element_ID,
	tooltip_hover_since_ns, tooltip_grace_until_ns: u64,
	tab_focus_root:      Element_ID,
	tab_focus_index:     int,
	slider_drag, slider_drag_next: Slider_Drag,
	list_metrics:        [dynamic]List_Metrics,
	tree_models:         [dynamic]Tree_Model,
	table_models:        [dynamic]Table_Model,
	frame_delta_ms:      f32,
	last_frame_at_ns:    u64,
	interaction:         Interaction,
	anims:               Anim_Table,
	text_fields: map[u32]Text_Field,
	renderer:            Renderer,
	images:              Images,
	text_paints:         [dynamic]Text_Paint_Style,
	overlay_paints:      [dynamic]Overlay_Paint_Style,
	paint:               Paint_Frame,
}

@(private)
default_ui: Context

@(private)
frame_wake_event: u32

@(private)
native_context_count: int

// Which physical GPU Sati should use when a system has more than one.
GPU_Preference :: enum {
	// Leave the choice to SDL and the Vulkan loader.
	Default,
	// Prefer the integrated, power-saving GPU.
	Integrated,
	// Prefer the discrete, high-performance GPU.
	Discrete,
}

Options :: struct {
	title:         cstring,
	width:         i32,
	height:        i32,
	window_flags:  SDL.WindowFlags,
	allocator:     mem.Allocator,
	scratch_bytes: u32,
	fps:           i32,
	headless:      bool,
	gamepad_navigation: bool, // Opt in to a controller: shoulders move focus, D-pad navigates.
	layout_size:   CLAY.Dimensions,
	theme:         Theme_Name, // Defaults to Gruvbox.
	theme_mode:    Theme_Mode, // Defaults to Dark.

	// Preferred physical GPU. Integrated and Discrete also skip loading
	// drivers that only serve the other kind, which avoids their startup cost.
	// Availability varies by platform, so a preference that cannot be served
	// falls back to normal driver discovery.
	gpu: GPU_Preference,
	// Vulkan ICD manifest to use, for example an absolute path to an
	// `*_icd.json` file. Sets the process-wide VK_DRIVER_FILES before the GPU
	// device is created; nil leaves the loader's defaults alone. Overrides gpu.
	vulkan_driver: cstring,
	// Comma-separated glob patterns for VK_LOADER_DRIVERS_SELECT, such as
	// `"*radeon*"` or `"*nvidia*"`. Overrides the filter chosen by gpu, and is
	// useful when the platform's default patterns do not fit; nil keeps the
	// gpu preference (or every installed driver for Default). Only matching
	// ICDs are loaded, and a filter that matches nothing falls back to the
	// loader defaults.
	vulkan_driver_filter: cstring,
	// Show the window as soon as it is created instead of waiting for the first
	// frame. The window may be blank while the renderer initializes.
	show_before_first_frame: bool,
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

init :: proc(options: Options = {}, ui: ^Context = nil) -> Error {
	target := ui != nil ? ui : &default_ui
	if target.internal != nil {return .Already_Initialized}
	if options.fps < -3 {return .Invalid_Options}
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
	state.ui_context = target
	state.allocator = allocator
	state.interaction.input.events.allocator = allocator
	state.interaction.drag.payload.allocator = allocator
	state.interaction.drag.offers.allocator = allocator
	state.interaction.shortcuts.allocator = allocator
	state.interaction.input.text_bytes.allocator = allocator
	state.interaction.targets.allocator = allocator
	state.interaction.activations.allocator = allocator
	state.interaction.results = make(map[Element_ID]Interaction_Result, allocator)
	state.interaction.target_index_by_id = make(map[Element_ID]int, allocator)
	state.layout.hit_clip_geometry.allocator = allocator
	state.layout.box_stack.allocator = allocator
	state.layout.ui_clips.allocator = allocator
	state.layout.clip_index_by_element_id = make(map[u32]u32, allocator)
	state.text_paints.allocator = allocator
	state.overlay_paints.allocator = allocator
	state.paint.commands.allocator = allocator
	state.paint.gradients.allocator = allocator
	state.paint.overlay_nodes.allocator = allocator
	state.paint.clip_stack.allocator = allocator
	state.paint.overlay_stack.allocator = allocator
	state.text_fields = make(map[u32]Text_Field, allocator)
	state.anims.compact = make(map[Anim_Key]Anim_Slot, allocator)
	state.anims.colors = make(map[Anim_Key]Anim_Color_Slot, allocator)
	state.list_metrics.allocator = allocator
	state.tree_models.allocator = allocator
	state.table_models.allocator = allocator
	state.memory = memory
	state.headless = options.headless
	state.fps = -1
	state.theme_name = options.theme
	state.theme_mode = options.theme_mode
	state.layout.pixel_density = 1
	state.layout.scroll_snapshot.allocator = allocator

	state.fonts.fonts.allocator = allocator
	state.fonts.runs = make(map[Font_Run_Key]Font_Run_Entry, allocator)
	state.renderer.allocator = allocator
	state.renderer.instances.allocator = allocator
	state.renderer.batches.allocator = allocator
	state.renderer.clips.allocator = allocator
	state.renderer.gradients.allocator = allocator
	state.renderer.atlas.pages.allocator = allocator
	state.renderer.atlas.raster_pixels.allocator = allocator
	state.renderer.atlas.glyphs = make(map[Glyph_Key]Glyph, allocator)
	state.images.allocator = allocator
	target.internal = state
	state.widgets = WIDGETS_DEFAULT
	state.redraw_frames_remaining = 2
	succeeded := false
	defer if !succeeded {
		deinit(target)
	}
	if error := init_platform(state, options); error != .None {
		return error
	}
	scratch_bytes := options.scratch_bytes > 0 ? options.scratch_bytes : u32(2 * 1024 * 1024)
	state.scratch.blocks.allocator = allocator
	state.text_scratch.blocks.allocator = allocator
	state.text_scratch.initial_bytes = 64 * 1024
	if u64(scratch_bytes) > u64(max(int)) {return .Invalid_Options}
	if scratch_grow(&state.scratch, int(scratch_bytes)) != nil {
		log_error(
			"Sati: failed to allocate frame scratch",
			"the allocator could not provide the requested scratch buffer",
			"check Options.scratch_bytes, the allocator and available memory",
		)
		return .Out_Of_Memory
	}
	if error := init_layout(state, options); error != .None {
		return error
	}
	if !options.headless {
		filter := options.vulkan_driver_filter
		if filter == nil && options.vulkan_driver == nil {filter = gpu_preference_filter(options.gpu)}
		requested := [2]cstring{options.vulkan_driver, filter}
		for value, index in requested {
			if value == nil {continue}
			owned, err := strings.clone(string(value), state.allocator)
			if err != nil {return .Out_Of_Memory}
			state.renderer.vulkan_environment[index] = owned
		}
		prefer_low_power := options.gpu != .Discrete
		if !gpu_init(&state.renderer, state.platform_window, prefer_low_power) {
			if options.vulkan_driver == nil && filter == nil {return .Renderer_Init}
			log_warning("Sati: GPU initialization failed with the requested Vulkan selection", "retrying with the application environment", "")
			for &value in state.renderer.vulkan_environment {
				if owned, ok := value.?; ok {delete(owned, state.allocator)}
				value = nil
			}
			if !gpu_init(&state.renderer, state.platform_window, prefer_low_power) {return .Renderer_Init}
		}
	}
	if !set_fps(options.fps, target) {return .Renderer_Init}
	succeeded = true
	return .None
}

@(private)
gpu_preference_filter :: proc(preference: GPU_Preference) -> cstring {
	// Patterns match installed driver manifest filenames, so they differ by
	// platform. Keep the list conservative: a wrong guess matches nothing and
	// the caller retries with every installed driver.
	switch preference {
	case .Default:
		return nil
	case .Integrated:
		when ODIN_OS == .Linux {
			// RADV (radeon_icd) serves AMD GPUs and intel_icd serves Intel;
			// NVIDIA is the usual discrete-only vendor.
			return "*radeon*,*intel*"
		} else when ODIN_OS == .Windows {
			return "*amd*,*igvk*,*igx*"
		}
	case .Discrete:
		when ODIN_OS == .Linux {
			// AMD and Intel share one driver for integrated and discrete GPUs,
			// so a discrete AMD or Intel GPU falls back to normal discovery.
			return "*nvidia*"
		} else when ODIN_OS == .Windows {
			return "*nv-vk*"
		}
	}
	return nil
}

@(private)
start_hidden :: proc(options: Options, flags: SDL.WindowFlags) -> bool {
	if .HIDDEN in flags || .MINIMIZED in flags {return false}
	return !options.show_before_first_frame
}

@(private)
init_platform :: proc(state: ^State, options: Options) -> Error {
	if state.platform_window != nil || state.sdl_acquired {return .Already_Initialized}
	state.gamepad_navigation = options.gamepad_navigation
	if options.headless {
		return .None
	}
	if options.width < 0 || options.height < 0 {
		log_error(
			"Sati: invalid window dimensions",
			"window width and height cannot be negative",
			"use positive dimensions or zero for the default size",
		)
		return .Invalid_Options
	}
	if .VIDEO not_in SDL.WasInit({.VIDEO}) && SDL.GetHint(SDL.HINT_IME_IMPLEMENTED_UI) == nil {
		if !SDL.SetHint(SDL.HINT_IME_IMPLEMENTED_UI, "composition") {log_warning("SDL: could not request inline composition", sdl_error(), "")}
	}
	if !SDL.InitSubSystem({.VIDEO}) {
		log_error("SDL: failed to initialize video", sdl_error(), "check the display server and SDL video driver")
		return .SDL_Init
	}
	state.sdl_acquired = true
	if native_context_count == 0 {
		frame_wake_event = SDL.RegisterEvents(1)
	}
	native_context_count += 1
	if options.gamepad_navigation {
		if !SDL.InitSubSystem({.GAMEPAD}) {
			log_error("SDL: failed to initialize gamepad input", sdl_error(), "disable Options.gamepad_navigation to continue without a controller")
			return .SDL_Init
		}
		state.gamepad_acquired = true
		gamepad_open_available(state)
	}
	title := options.title != nil ? options.title : cstring("Sati")
	width := options.width > 0 ? options.width : i32(900)
	height := options.height > 0 ? options.height : i32(600)
	flags := options.window_flags
	if flags == (SDL.WindowFlags{}) {
		flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
	}
	if start_hidden(options, flags) {
		flags += {.HIDDEN}
		state.show_on_first_frame = true
	}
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
	if state.window_id == 0 {return .Window_Create}
	state.interaction.input.gamepad_focused = SDL.GetKeyboardFocus() == state.platform_window
	return .None
}

@(private)
deinit_platform :: proc(state: ^State) {
	if state == nil {return}
	if state.gamepad != nil {SDL.CloseGamepad(state.gamepad); state.gamepad = nil}
	if state.gamepad_acquired {SDL.QuitSubSystem({.GAMEPAD}); state.gamepad_acquired = false}
	if state.platform_window != nil {
		if state.cursor_retired != nil {SDL.DestroyCursor(state.cursor_retired)}
		for cursor in state.cursors {
			if cursor != nil {SDL.DestroyCursor(cursor)}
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
init_layout :: proc(state: ^State, options: Options) -> Error {
	if state == nil {return .Invalid_Options}
	if state.layout.clay != nil {return .Already_Initialized}
	size := options.layout_size
	if options.headless {
		if size.width == 0 && size.height == 0 {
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
	if !(size.width > 0 && size.height > 0) || math.is_inf(size.width) || math.is_inf(size.height) {
		log_error(
			"Sati: invalid layout dimensions",
			"layout width and height must both be positive",
			"set Options.layout_size to a positive size, or leave it zero for the default",
		)
		return .Invalid_Options
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(nil)
	state.layout.viewport = {size.width, size.height}
	defer CLAY.SetCurrentContext(previous)
	required := CLAY.MinMemorySize()
	if required == 0 || u64(required) > u64(max(int)) {
		log_error("Clay: failed to size the initial arena", "the required arena exceeds the supported size range", "")
		return .Layout_Init
	}
	memory, error := mem.alloc_bytes(
		int(required),
		alignment = 64,
		allocator = state.allocator,
	)
	if error != nil || memory == nil {
		log_error(
			"Sati: failed to allocate the Clay arena",
			"the allocator could not provide Clay's minimum memory budget",
			"check the supplied allocator and available memory",
		)
		return .Out_Of_Memory
	}
	state.layout.clay_memory = memory
	arena := CLAY.CreateArenaWithCapacityAndMemory(c.size_t(len(memory)), raw_data(memory))
	state.layout.clay = CLAY.Initialize(arena, size, {handler = clay_error, userData = state})
	if state.layout.clay == nil || state.layout.layout_failed {
		if !state.layout.layout_failed {
			log_error(
				"Clay: failed to initialize the layout context",
				"Clay returned no context",
				"check the arena capacity and Clay binding compatibility",
			)
		}
		return .Layout_Init
	}
	CLAY.SetMeasureTextFunction(measure_text, state)
	return .None
}

@(private)
clay_grow :: proc(state: ^State) -> bool {
	layout := &state.layout
	if !layout.grow_elements && !layout.grow_words {return true}
	old := layout.clay
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(old)
	elements, words := CLAY.GetMaxElementCount(), CLAY.GetMaxMeasureTextCacheWordCount()
	CLAY.SetCurrentContext(previous)
	next_elements, next_words := elements, words
	if layout.grow_elements {
		if elements <= 0 || elements > max(i32) / 2 {
			log_error("Sati: cannot grow Clay elements", "element count exceeds Clay's integer range", "")
			return false
		}
		next_elements *= 2
	}
	if layout.grow_words {
		if words <= 0 || words > max(i32) / 2 {
			log_error("Sati: cannot grow Clay text cache", "word count exceeds Clay's integer range", "")
			return false
		}
		next_words *= 2
	}
	old_bytes := len(layout.clay_memory)
	required := CLAY.MinMemorySizeForCounts(next_elements, next_words)
	if u64(required) <= u64(old_bytes) || u64(required) > u64(max(int)) {
		log_error("Sati: cannot grow Clay arena", "the required arena exceeds Clay's size range", "")
		return false
	}
	bytes := int(required)
	memory, error := mem.alloc_bytes(bytes, alignment = 64, allocator = state.allocator)
	if error != nil || memory == nil {
		log_error("Sati: cannot grow Clay arena", fmt.tprintf("allocation of %v bytes failed", bytes), "the old arena was retained")
		return false
	}
	arena := CLAY.CreateArenaWithCapacityAndMemory(c.size_t(len(memory)), raw_data(memory))
	replacement := CLAY.InitializeWithCounts(arena, {layout.viewport.x, layout.viewport.y},
		{handler = clay_error, userData = state}, next_elements, next_words)
	if replacement == nil {
		CLAY.SetCurrentContext(previous)
		delete(memory, state.allocator)
		log_error("Sati: cannot grow Clay arena", "replacement context initialization failed", "the old arena was retained")
		return false
	}
	CLAY.SetMeasureTextFunction(measure_text, state)
	CLAY.SetCurrentContext(previous == old ? replacement : previous)
	old_memory := layout.clay_memory
	layout.clay, layout.clay_memory = replacement, memory
	delete(old_memory, state.allocator)
	layout.grow_elements, layout.grow_words = false, false
	layout.restore_scroll = true
	clear(&layout.ui_clips)
	clear(&layout.clip_index_by_element_id)
	layout.clip_current_index = 0
	clear(&state.interaction.targets)
	clear(&state.interaction.target_index_by_id)
	clear(&layout.hit_clip_geometry)
	log_note(fmt.tprintf("Sati: Clay arena grew: elements %v -> %v, text cache words %v -> %v, bytes %v -> %v",
		elements, next_elements, words, next_words, old_bytes, bytes))
	return true
}

deinit :: proc(ui: ^Context = nil) {
	target := ui != nil ? ui : &default_ui
	if target.internal == nil {
		return
	}
	state := get_context_state(target)
	if state == nil || state.in_frame {
		log_error("Sati: cannot deinitialize context", "the context was copied or has an open frame", "end the frame on the original context")
		return
	}
	input_text_session(state, false)
	delete(state.interaction.input.events)
	delete(state.interaction.drag.payload)
	delete(state.interaction.drag.offers)
	delete(state.interaction.shortcuts)
	delete(state.interaction.input.text_bytes)
	delete(state.interaction.targets)
	delete(state.interaction.activations)
	delete(state.interaction.results)
	delete(state.interaction.target_index_by_id)
	delete(state.layout.hit_clip_geometry)
	delete(state.layout.box_stack)
	delete(state.layout.ui_clips)
	delete(state.layout.clip_index_by_element_id)
	delete(state.text_paints)
	delete(state.overlay_paints)
	delete(state.paint.commands)
	delete(state.paint.gradients)
	delete(state.paint.overlay_nodes)
	delete(state.paint.clip_stack)
	delete(state.paint.overlay_stack)
	text_fields_prune(state, release_all = true)
	delete(state.text_fields)
	widget_models_prune(state, release_all = true)
	delete(state.list_metrics)
	delete(state.tree_models)
	delete(state.table_models)
	delete(state.anims.compact)
	delete(state.anims.colors)
	images_shutdown(&state.images)
	gpu_shutdown(&state.renderer)
	font_shutdown(&state.fonts)
	if CLAY.GetCurrentContext() == state.layout.clay {
		CLAY.SetCurrentContext(nil)
	}
	allocator := state.allocator
	memory := state.memory
	delete(state.layout.clay_memory, allocator)
	delete(state.layout.scroll_snapshot)
	scratch_destroy(&state.scratch)
	scratch_destroy(&state.text_scratch)

	deinit_platform(state)
	target.internal = nil
	delete(memory, allocator)
}

@(private)
get_context_state :: proc(ui: ^Context) -> ^State {
	target := ui != nil ? ui : &default_ui
	state := cast(^State)target.internal
	return state != nil && state.ui_context == target ? state : nil
}

@(private)
require_frame_state :: proc(ui: ^Context) -> ^State {
	state := get_context_state(ui)
	if state == nil || !state.in_frame {
		log_error("Sati: cannot submit layout", "no frame is open on this context", "submit between begin_frame and end_frame")
		return nil
	}
	return state
}

@(private)
window_state :: proc(ui: ^Context) -> ^State {
	state := get_context_state(ui)
	return state != nil && state.platform_window != nil && SDL.IsMainThread() ? state : nil
}

get_window_id :: proc(ui: ^Context = nil) -> SDL.WindowID {
	state := window_state(ui)
	return state != nil ? state.window_id : 0
}

next_frame :: proc(ui: ^Context = nil) -> bool {
	state := get_context_state(ui)
	if state == nil || state.close_requested {return false}
	if state.headless || state.in_frame {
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
	if state.frame_prepared {return true}
	for {
		event: SDL.Event
		for SDL.PollEvent(&event) {handle_event(&event, ui)}
		if state.close_requested {return false}
		deadline, scheduled := get_frame_deadline(state)
		now := SDL.GetTicksNS()
		if scheduled && deadline <= now {
			if prepare_frame(state, SDL.GetTicksNS) {return true}
			if state.close_requested {return false}
			continue
		}
		timeout: i32 = -1
		if scheduled {
			remaining := deadline - now
			timeout = i32(min(remaining / 1_000_000 + u64(remaining % 1_000_000 != 0), u64(max(i32))))
		}
		_ = SDL.ClearError()
		if SDL.WaitEventTimeout(&event, timeout) {
			handle_event(&event, ui)
		} else if message := sdl_error(); len(message) != 0 {
			log_error("SDL: event wait failed", message, "")
			state.close_requested = true
			return false
		}
	}
}

request_close :: proc(ui: ^Context = nil) {
	if state := window_state(ui); state != nil {state.close_requested = true}
}

set_window_title :: proc(title: cstring, ui: ^Context = nil) -> bool {
	state := window_state(ui)
	return state != nil && title != nil && SDL.SetWindowTitle(state.platform_window, title)
}

get_window_size :: proc(ui: ^Context = nil) -> (size: [2]i32, ok: bool) {
	if state := window_state(ui); state != nil {
		ok = SDL.GetWindowSize(state.platform_window, &size.x, &size.y)
	}
	return
}

set_window_size :: proc(size: [2]i32, ui: ^Context = nil) -> bool {
	state := window_state(ui)
	return state != nil && size.x > 0 && size.y > 0 && SDL.SetWindowSize(state.platform_window, size.x, size.y)
}

get_window_position :: proc(ui: ^Context = nil) -> (position: [2]i32, ok: bool) {
	if state := window_state(ui); state != nil && string(SDL.GetCurrentVideoDriver()) != "wayland" {
		ok = SDL.GetWindowPosition(state.platform_window, &position.x, &position.y)
	}
	return
}

set_window_position :: proc(position: [2]i32, ui: ^Context = nil) -> bool {
	state := window_state(ui)
	return state != nil && string(SDL.GetCurrentVideoDriver()) != "wayland" &&
		SDL.SetWindowPosition(state.platform_window, position.x, position.y)
}

show_window :: proc(ui: ^Context = nil) -> bool {
	state := window_state(ui)
	if state == nil || !SDL.ShowWindow(state.platform_window) {return false}
	state.show_on_first_frame = false
	return true
}

hide_window :: proc(ui: ^Context = nil) -> bool {
	state := window_state(ui)
	if state == nil || !SDL.HideWindow(state.platform_window) {return false}
	state.show_on_first_frame = false
	return true
}

raise_window :: proc(ui: ^Context = nil) -> bool {
	state := window_state(ui)
	return state != nil && SDL.RaiseWindow(state.platform_window)
}

maximize_window :: proc(ui: ^Context = nil) -> bool {
	state := window_state(ui)
	return state != nil && SDL.MaximizeWindow(state.platform_window)
}

minimize_window :: proc(ui: ^Context = nil) -> bool {
	state := window_state(ui)
	return state != nil && SDL.MinimizeWindow(state.platform_window)
}

restore_window :: proc(ui: ^Context = nil) -> bool {
	state := window_state(ui)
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

request_frame :: proc(ui: ^Context = nil) {
	state := get_context_state(ui)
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
	state.redraw_frames_remaining = 2
}

set_fps :: proc(fps: i32, ui: ^Context = nil) -> bool {
	state := get_context_state(ui)
	if state == nil || fps < -3 {return false}
	if !state.headless {
		if !SDL.IsMainThread() {return false}
		renderer := &state.renderer
		if !gpu_available(renderer) {return false}
		mode := SDL.GPUPresentMode.VSYNC
		if fps == -3 || fps > 0 {
			if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .IMMEDIATE) {
				mode = .IMMEDIATE
			} else if fps == -3 {
				log_warning("Sati: uncapped presentation unavailable", "IMMEDIATE is unsupported", "keeping the current mode")
				return false
			}
		} else if fps == -2 {
			if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .MAILBOX) {
				mode = .MAILBOX
			} else {
				log_warning("Sati: adaptive presentation unavailable", "MAILBOX is unsupported", "using VSYNC")
			}
		}
		if !gpu_present_mode_set(renderer, mode) {return false}
	}
	if state.fps != fps {
		state.fps = fps
		state.fps_deadline_ns = 0
		state.redraw_frames_remaining = max(state.redraw_frames_remaining, 1)
	}
	return true
}

@(private)
get_frame_deadline :: proc(state: ^State) -> (deadline_ns: u64, scheduled: bool) {
	now := SDL.GetTicksNS()
	input := &state.interaction.input
	if state.close_requested {return now, true}
	if !state.headless && !state.show_on_first_frame {
		if SDL.GetWindowFlags(state.platform_window) & {.HIDDEN, .MINIMIZED} != {} {return}
	}
	if state.fps != -1 {
		deadline := state.fps <= 0 || state.fps_deadline_ns == 0 ? now : state.fps_deadline_ns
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
	if state.redraw_frames_remaining != 0 || state.frame_retry_at_ns != 0 || state.fonts.measure_cache_dirty {return now, true}
	deadline_ns = state.frame_wake_at_ns
	if state.anims.active {
		delay_ns := u64(min(state.anims.delay_remaining_s * 1e9, f64(max(i64))))
		animation_ns := state.last_frame_at_ns + delay_ns
		if deadline_ns == 0 || animation_ns < deadline_ns {deadline_ns = animation_ns}
	}
	results, decoding := image_loader_pending(&state.images.loader)
	if results {return now, true}
	if decoding && (deadline_ns == 0 || deadline_ns > now + IMAGE_WAKE_FALLBACK_NS) {
		deadline_ns = now + IMAGE_WAKE_FALLBACK_NS
	}
	return deadline_ns, deadline_ns != 0
}

begin_frame :: proc(ui: ^Context = nil) -> bool {
	state := get_context_state(ui)
	if state == nil || state.in_frame || !state.headless && !SDL.IsMainThread() {
		log_error("Sati: cannot begin frame", "the context is unavailable or already in a frame", "initialize the context and end any open frame")
		return false
	}
	if !state.frame_prepared && !prepare_frame(state, SDL.GetTicksNS) {return false}
	state.frame_prepared = false
	state.in_frame = true
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if state.fonts.measure_cache_dirty {
		CLAY.ResetMeasureTextCache()
		state.fonts.measure_cache_dirty = false
	}
	CLAY.BeginLayout()
	state.layout.element_count = 1
	state.layout.element_limit = CLAY.GetMaxElementCount() - 1
	clear(&state.layout.clip_index_by_element_id)
	clear(&state.layout.ui_clips)
	append(&state.layout.ui_clips, UI_Clip{})
	return true
}

@(private)
prepare_frame :: proc(state: ^State, $ticks_ns: proc "c" () -> u64) -> bool {
	if state.close_requested {return false}
	state.cursor_override = nil
	state.slider_drag_next = {}
	defer if !state.frame_prepared {
		if !state.close_requested {schedule_frame_retry(state, 100_000_000, ticks_ns())}
		if state.platform_window != nil && SDL.GetMouseFocus() == state.platform_window {
			previous := CLAY.GetCurrentContext()
			CLAY.SetCurrentContext(state.layout.clay)
			state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.interaction.input.pointer.position)
			CLAY.SetCurrentContext(previous)
		}
		apply_cursor(state)
	}
	if state.redraw_frames_remaining > 0 {state.redraw_frames_remaining -= 1}
	state.frame_wake_at_ns = 0
	state.frame_retry_at_ns = 0
	if len(state.interaction.input.events) != 0 {state.redraw_frames_remaining = max(state.redraw_frames_remaining, 1)}
	if !clay_grow(state) {return false}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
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
		CLAY.SetLayoutDimensions({f32(window_width_units), f32(window_height_units)})
		state.layout.viewport = {f32(window_width_units), f32(window_height_units)}
		pixel_density := SDL.GetWindowPixelDensity(state.platform_window)
		if !(pixel_density > 0) || math.is_inf(pixel_density) {
			pixel_density = 1
		}
		if pixel_density != state.layout.pixel_density {
			state.layout.pixel_density = pixel_density
			CLAY.ResetMeasureTextCache()
		}
	}
	state.interaction.input.window_focused = state.headless || SDL.GetKeyboardFocus() == state.platform_window
	if reserve(&state.layout.ui_clips, 1) != nil || reserve(&state.layout.scroll_snapshot, len(state.layout.ui_clips)) != nil {
		log_error("Sati: cannot begin frame", "could not allocate the clip registry", "")
		return false
	}
	if state.presentation_stale || state.layout.restore_scroll {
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
	// Don't make the first visible frame wait for an image upload.
	if !state.show_on_first_frame && images_sync(&state.images, &state.renderer) {
		state.redraw_frames_remaining = max(state.redraw_frames_remaining, 1)
	}
	frame_ticks_ns := ticks_ns()
	elapsed_ms := f64(0)
	if state.last_frame_at_ns != 0 && frame_ticks_ns >= state.last_frame_at_ns {
		elapsed_ms = f64(frame_ticks_ns - state.last_frame_at_ns) / 1e6
	}
	state.frame_delta_ms = f32(min(elapsed_ms, FRAME_DELTA_MAX_MS))
	state.last_frame_at_ns = frame_ticks_ns
	if state.fps > 0 {
		interval_ns := 1 + (u64(1_000_000_000) - 1) / u64(state.fps)
		deadline := state.fps_deadline_ns
		if deadline == 0 || frame_ticks_ns < deadline {
			state.fps_deadline_ns = frame_ticks_ns + interval_ns
		} else {
			state.fps_deadline_ns = deadline + ((frame_ticks_ns - deadline) / interval_ns + 1) * interval_ns
		}
	}
	if !state.layout.restore_scroll {
		CLAY.SetPointerState(state.interaction.input.pointer.position, state.interaction.input.pointer.down)
	}
	CLAY.UpdateScrollContainers(false, {}, state.frame_delta_ms / 1000)
	// Clay keeps the scroll containers alive and clamps their extents. Sati
	// routes the wheel so a clip on the wrong axis cannot swallow a delta.
	if !state.layout.restore_scroll {
		wheel_route_scroll(state)
	}
	if !scroll_snapshot_save(&state.layout) {input_reset_batch(&state.interaction.input); input_text_session(state, false); return false}
	previous_tooltip := state.interaction.tooltip_target_id
	state.interaction.hovered_target_id, _ = get_target_at_pointer(state, state.interaction.input.pointer.position,
		tooltip_hover = &state.interaction.tooltip_target_id)
	if state.interaction.tooltip_target_id != previous_tooltip {
		state.tooltip_hover_since_ns = frame_ticks_ns
		if previous_tooltip.id != 0 && previous_tooltip == state.tooltip_shown {
			state.tooltip_grace_until_ns = frame_ticks_ns + TOOLTIP_GRACE_NS
		}
	}
	state.interaction.registration_scope_id, state.interaction.active_scope_id = {}, {}
	state.interaction.focus_restore = {}
	clear(&state.interaction.drag.offers)
	clear(&state.interaction.shortcuts)
	clear(&state.interaction.targets)
	clear(&state.interaction.target_index_by_id)
	state.interaction.input.text_area_owner = {}
	state.interaction.input.text_area_caret_y, state.interaction.input.text_area_caret_height = 0, 0
	state.interaction.registration_failed = false
	scratch_reset(&state.scratch)
	clear(&state.text_paints)
	clear(&state.overlay_paints)
	state.layout.layout_failed = false
	state.frame_number += 1
	anim_begin_frame(&state.anims, state.frame_number, elapsed_ms / 1000)
	state.fonts.frame = state.frame_number
	font_instances_prune(&state.fonts)
	font_runs_prune(&state.fonts)
	widget_models_prune(state)
	text_fields_prune(state)
	state.frame_prepared = true
	return true
}

end_frame :: proc(ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || !state.headless && !SDL.IsMainThread() {return false}
	layout_published := false
	defer apply_cursor(state)
	defer if !layout_published {
		schedule_frame_retry(state, state.layout.grow_elements || state.layout.grow_words ? 0 : 100_000_000, SDL.GetTicksNS())
		state.layout.restore_scroll = true
		state.presentation_stale = !state.headless
		state.cursor_override = nil
		state.tooltip_shown, state.tooltip_grace_until_ns = {}, 0
		input_targets_clear(&state.interaction)
		if field := &state.text_fields[state.interaction.input.text_owner.id]; field != nil {text_preedit_clear(field)}
		input_text_session(state, false)
		clear(&state.layout.hit_clip_geometry)
	}
	// Consumers may inspect this frame's events until layout/composition finishes.
	defer input_reset_batch(&state.interaction.input)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	if layout_box_depth(&state.layout) != 0 {
		layout_submit_failed(state, "a box scope is still open")
		state.layout.box_count_skipped = 0
		for len(state.layout.box_stack) != 0 {box_close_current(&state.layout)}
	}
	commands := CLAY.EndLayout(state.frame_delta_ms / 1000)
	state.in_frame = false
	interaction := &state.interaction
	if state.layout.layout_failed || interaction.registration_failed || !publish_hit_geometry(&state.layout, interaction) {return false}
	state.layout.restore_scroll = false
	if interaction.focus_restore.id != 0 {
		set_focus(CLAY.ElementId{id = interaction.focus_restore.id}, ui = state.ui_context)
		interaction.focus_restore = {}
	}
	input_targets_reconcile(interaction)
	if interaction.focus.id != state.tab_focus_root {state.tab_focus_root = {}}
	if state.slider_drag_next.id.id != 0 {state.slider_drag = state.slider_drag_next}
	if interaction.pointer_gesture.captured_target_id != state.slider_drag.id {state.slider_drag = {}}
	layout_published = true
	defer input_text_session(state, true)
	if !state.headless {
		rendered := false
		defer if !rendered {
			state.cursor_override = nil
			state.presentation_stale = true
			if state.show_on_first_frame || SDL.GetWindowFlags(state.platform_window) & {.HIDDEN, .MINIMIZED} == {} {
				schedule_frame_retry(state, 32_000_000, SDL.GetTicksNS())
			}
		} else {
			if state.presentation_stale {state.redraw_frames_remaining = max(state.redraw_frames_remaining, 1)}
			state.presentation_stale = false
			state.frame_failures = 0
			interaction.hovered_target_id, _ = get_target_at_pointer(state, interaction.input.pointer.position)
		}
		was_lost := state.renderer.gpu.device_lost
		if !ensure_gpu_device(&state.renderer) {
			if .Frame_Skipped not_in state.renderer.warnings {
				state.renderer.warnings += {.Frame_Skipped}
				log_warning("Sati: frame skipped", "the renderer was not ready", "layout and input advanced")
			}
			return false
		}
		state.renderer.warnings -= {.Frame_Skipped}
		if was_lost {
			images_sync(&state.images, &state.renderer)
			images_recover(&state.images, &state.renderer)
		}
		window_width_units, window_height_units: c.int
		if !SDL.GetWindowSize(state.platform_window, &window_width_units, &window_height_units) {
			log_error("SDL: could not get the window size", sdl_error(), "")
			return false
		}
		if window_width_units <= 0 || window_height_units <= 0 {return false}
		frame := &state.paint
		defer clear(&frame.commands)
		defer frame.clips = nil
		viewport := Clip_Rect{0, 0, f32(window_width_units), f32(window_height_units)}
		if !build_paint_frame(state, &commands, frame, viewport, state.layout.hit_clip_geometry[:]) {
			return false
		}
		// Some backends cannot acquire a swapchain texture until the window is visible.
		if state.show_on_first_frame {
			if !SDL.ShowWindow(state.platform_window) {
				log_error(
					"SDL: failed to show the first frame",
					sdl_error(),
					"check the window and video driver",
				)
				return false
			}
			state.show_on_first_frame = false
		}
		rendered = gpu_render(&state.renderer, frame, {0, 0, 0, 1}, state.layout.pixel_density, &state.fonts)
		return rendered
	}
	state.frame_failures = 0
	return true
}

@(private)
clay_error :: proc "c" (error: CLAY.ErrorData) {
	context = runtime.default_context()
	state := cast(^State)error.userData
	if state == nil {return}
	message := string(error.errorText.chars[:int(error.errorText.length)])
	if state.in_frame {
		state.layout.layout_failed = true
		state.fonts.measure_cache_dirty = true
		switch error.errorType {
		case .ElementsCapacityExceeded, .HashMapCapacityExceeded:
			if !state.layout.grow_elements {log_warning("Sati: Clay element capacity reached", message, "the arena will grow before the next frame")}
			state.layout.grow_elements = true
			return
		case .TextMeasurementCapacityExceeded:
			if !state.layout.grow_words {log_warning("Sati: Clay text cache capacity reached", message, "the arena will grow before the next frame")}
			state.layout.grow_words = true
			return
		case .TextMeasurementFunctionNotProvided, .ArenaCapacityExceeded, .DuplicateId,
		     .FloatingContainerParentNotFound, .PercentageOver1, .InternalError, .UnbalancedOpenClose:
			log_error(fmt.tprintf("Clay: %v", error.errorType), message, "the frame is rejected")
			return
		}
	}
	log_error(fmt.tprintf("Clay: %v", error.errorType), message, "")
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
