package sati

import plat "platform"
import render "renderer"
import "base:runtime"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:time"

when ODIN_OS == .JS {
	@(private)
	Platform_Web_Backend :: plat.Web_Backend
	@(private)
	Platform_WGPU_Surface :: render.WGPU_Backend_Surface
	@(private)
	Platform_DOM_Surface :: render.DOM_Backend_Surface
} else {
	@(private)
	Platform_Web_Backend :: struct {}
	@(private)
	Platform_WGPU_Surface :: struct {}
	@(private)
	Platform_DOM_Surface :: struct {}
}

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

Frame_Timings :: struct {
	prepare_us:         f64,
	ui_build_us:        f64,
	layout_solve_us:    f64,
	text_wrap_us:       f64,
	prepare_geom_us:    f64,
	hit_geom_us:        f64,
	paint_build_us:     f64,
	gpu_collect_us:     f64,
	gpu_submit_wait_us: f64,
	backend_wall_us:    f64,
	dirty_hash_us:      f64,
	cpu_raster_us:      f64,
	acquire_us:         f64,
	present_us:         f64,
	post_present_us:    f64,
	damage_area_pct:    f64,
	paint_clip_pct:     f64,
	full_paint:         bool,
	events_in_batch:    u32,
	pointer_moves:      u32,
	redraw_triggered:   bool,
	dropped_stale:      bool,
	render_result:      Maybe(Render_Result),
	cpu_output:         CPU_Frame_Output,
}

CPU_Frame_Output :: enum {None, No_Damage, Progress_Commit, Pixels}

@(private)
Captured_Move_Followup :: enum u8 {None, Pending, Settled}

Paint_Frame_Counts :: struct {
	commands:        u64,
	gradients:       u64,
	overlay_nodes:   u64,
	clip_nodes:      u64,
	polyline_points: u64,
	layer_passes:    u64,
	opaque_backdrop: bool,
}

Internal_Stats :: struct {
	timings:              Frame_Timings,
	elements_total:        u64,
	element_stride_bytes:  u64,
	elements_buffer_bytes: u64,
	extras_count:          u64,
	layout_roots:          u64,
	clips_count:          u64,
	layers_count:         u64,
	id_map_entries:       u64,
	element_states_count: u64,
	frame_scratch_bytes:  u64,
	frame_scratch_blocks: u64,
	text_scratch_bytes:   u64,
	text_scratch_blocks:  u64,
	element_state_bytes:  u64,
	text_elements:        u64,
	text_lines:           u64,
	text_glyphs:          u64,
	run_cache_entries:    u64,
	font_instances:       u64,
	font:                 Font_Stats,
	atlas:                render.Atlas_Stats,
	paint_counts:         Paint_Frame_Counts,
	memory:               render.Renderer_Memory_Stats,
	painter:              Painter_Stats,
}
Render_Result :: render.Render_Result
Painter_Stats :: render.Painter_Stats
Painter_Debug_Config :: render.Painter_Debug_Config
Atlas_Stats :: render.Atlas_Stats
Renderer_Memory_Stats :: render.Renderer_Memory_Stats

@(private)
Render_Backend :: struct {
	data:                 rawptr,
	render:               proc(data: rawptr, paint_frame: ^render.Paint_Frame, fonts: ^Fonts, reveal_window, force_present: bool) -> Render_Result,
	set_present_mode:     proc(data: rawptr, mode: Frame_Mode, capped: bool) -> bool,
	wait_swapchain:       proc(data: rawptr) -> bool,
	set_frames_in_flight: proc(data: rawptr, frames: u32) -> bool,
	ensure_ready:         proc(data: rawptr) -> (ready: bool, recovered: bool),
	device_lost:          proc(data: rawptr) -> (lost: bool, retry_not_before_ns: u64),
	suspend_surface:      proc(data: rawptr),
	resume_surface:       proc(data: rawptr) -> bool,
	trim_memory:          proc(data: rawptr, fonts: ^Fonts),
	shutdown:             proc(data: rawptr),
}

@(private)
Pending_External_Drag :: struct {
	active:            bool,
	elem_id:           u64,
	offers:            [dynamic]External_Drag_Offer,
	provide_cb:        External_Drag_Provide_Proc,
	provide_user_data: rawptr,
	actions:           External_Drag_Actions,
	hotspot:           [2]i32,
	icon_rgba:         []u8,
	icon_size:         [2]i32,
	icon_scale:        f32,
}

@(private)
clear_pending_external_drag :: proc(state: ^State) {
	if state == nil {return}
	p := &state.pending_external_drag
	for o in p.offers {
		if o.mime_type != "" {delete(o.mime_type, state.allocator)}
		if o.payload != nil {delete(o.payload, state.allocator)}
	}
	delete(p.offers)
	delete(p.icon_rgba, state.allocator)
	p^ = {}
}

@(private)
set_external_drag_state :: proc(
	state: ^State,
	status: External_Drag_Status,
	action: External_Drag_Action,
	accepted_mime: string,
	emit_result := false,
) {
	if state == nil {return}
	if state.external_drag_state.accepted_mime != "" {
		delete(state.external_drag_state.accepted_mime, state.allocator)
		state.external_drag_state.accepted_mime = ""
	}
	state.external_drag_state.status = status
	state.external_drag_state.action = action
	if accepted_mime != "" {
		state.external_drag_state.accepted_mime = strings.clone(accepted_mime, state.allocator)
	}
	if emit_result {
		state.external_drag_result_ready = true
	}
}

@(private)
clear_external_drag_state :: proc(state: ^State) {
	if state == nil {return}
	if state.external_drag_state.accepted_mime != "" {
		delete(state.external_drag_state.accepted_mime, state.allocator)
		state.external_drag_state.accepted_mime = ""
	}
	state.external_drag_state = {}
	state.external_drag_result_ready = false
}

@(private)
State :: struct {
	ctx:          ^Context,
	allocator:           mem.Allocator,
	state_memory:        []u8,
	frame_scratch:        [2]Frame_Scratch, // Stable addresses for the building and published frames' allocators.
	text_scratch:         Frame_Scratch,
	is_frame_open:            bool,
	is_frame_prepared:      bool,
	headless:            bool,
	native_window:       plat.Window_Handle,
	native_thread:       int,
	native_hidden:       bool,
	native_transparent:  bool,
	native_frame_wake:   bool,
	platform_backend:    plat.Backend,
	event_queue:         plat.Event_Queue,
	next_native_window:  ^State,
	popup_parent: ^State,
	modal_parent:        ^State,
	build_ui:            proc(ctx: ^Context),
	close_requested:     bool,
	close_after_frame:   bool,
	redraw_frames: u8,
	captured_move_followup: Captured_Move_Followup,
	frame_sequence:        u64,
	fps:                 Frame_Rate,
	fps_deadline_ns:     u64,
	frame_wake_at_ns:    u64,
	frame_retry_at_ns:   u64,
	frame_failures:          u32,
	show_on_first_frame:     bool,
	gpu_expose_pending:      bool,
	present_skip_transient:  bool,
	hit_test_installed:      bool,
	hit_test_engaged:        bool,
	late_input_sampling:     bool,
	fonts:               Fonts,
	layout:              Layout,
	theme:                  Theme,
	theme_mode:             Theme_Mode,
	palette_override:       Maybe(Theme_Palette),
	widget_theme:           Widget_Theme,
	resolved_widget_styles: [Widget_Kind]Resolved_Widget_Style,
	resolved_styles_ready:  bool,
	locale:                 Locale,
	last_frame_at_ns:    u64,
	frame_time_ns:       u64,
	headless_time_ns:    u64,
	frame_dt:            f32,
	interaction:         Interaction,
	spare_registrations: Input_Registrations,
	focus_before_build:  Focus,
	scroll_step:         f32,
	element_states:      Element_State_Store,
	locals:              Local_Store,
	shaders:             Shader_Store,
	semantics:           Semantics_Store,
	a11y_bridge:         Platform_A11y_Bridge,
	web_backend:         Platform_Web_Backend,
	wgpu_surface:        Platform_WGPU_Surface,
	dom_surface:         Platform_DOM_Surface,
	active_web_renderer: Web_Renderer_Mode,
	shared_elements:     map[u64]Shared_Element_Record,
	text_edit:           Text_Edit_State,
	text_bridge:         Text_Bridge_State,
	selection_scope:     Selection_Scope_Frame,
	dnd:                 Drag_State,
	touch:               Touch_State,
	gamepad_mgr:         plat.Gamepad_Manager,
	gamepads:            [plat.GAMEPAD_MAX]plat.Gamepad_State,
	gamepad_enabled:     bool,
	gamepad_ui_nav:      bool,
	pointer_locked:      bool,
	pointer_delta:       [2]f32,
	pointer_pressure:    f32,
	pointer_tilt:        [2]f32,
	dialogs:             Dialog_Manager,
	menus:               Menu_Manager,
	platform_output:     Platform_Output,
	text_output_canvas:  int,
	cursors:             Platform_Cursors,
	text_input_platform: Platform_Text_Input,
	platform:             Platform_Services,
	headless_platform:    Headless_Platform_State,
	headless_surface:     Headless_Surface,
	wayland_dnd:          rawptr,
	portal_theme_watcher: rawptr,
	portal_dialog_owner:  rawptr,
	portal_trays:         [dynamic]rawptr,
	metrics:              Platform_Metrics,
	text_size_curve:     [101]f32,
	app_backgrounded:    bool,
	surface_suspended:   bool,
	app_handles_back:    bool,
	render_backend:      Render_Backend,
	gpu_preference:      GPU_Preference,
	transparent_window:  bool,
	using_cpu_backend:        bool,
	allowed_frames_in_flight: u32,
	cpu_surface:              CPU_Backend_Surface,
	vk_surface:               VK_Backend_Surface,
	painter_stats:       Painter_Stats,
	painter_debug:       Painter_Debug_Config,
	images:              Images,
	paint_frame:         render.Paint_Frame,
	paint_scratch:       Paint_Scratch,
	frame_begin_tick:    time.Tick,
	frame_timings:       Frame_Timings,
	prev_frame_timings:  Frame_Timings,
	last_paint_counts:   Paint_Frame_Counts,
	benchmark_viewport:  [2]f32,
	pixel_capture_out:         ^[dynamic]u8,
	pixel_capture_size:        [2]u32,
	pixel_capture_ok:          bool,
	pixel_capture_transparent:  bool,
	pending_external_drag:      Pending_External_Drag,
	external_drag_state:        External_Drag_Result,
	external_drag_result_ready: bool,
}

@(private)
default_ui_context: Context

@(private)
native_context_count: int

@(private)
native_windows: ^State

GPU_Preference :: enum {
	Default,
	Integrated,
	Discrete,
	CPU,
}

Web_Renderer_Mode :: enum {
	Auto,   // Default: WebGPU compute (iGPU low-power when gpu == .Integrated) with Canvas2D fallback
	WebGPU, // Prefer WebGPU compute (falls back to Canvas2D if browser lacks WebGPU)
	Canvas, // Force HTML5 Canvas2D dirty-rect CPU rasterizer
	DOM,    // HTML + CSS keyed DOM reconciler (native browser text & CSS styling)
}

Frame_Mode :: enum {Vsync, Adaptive, Uncapped, OnDemand, LowLatency}
Frame_Rate :: union {f32, Frame_Mode}

Window_Flag :: enum u32 {
	RESIZABLE,
	BORDERLESS,
	TRANSPARENT,
	HIDDEN,
	HIGH_PIXEL_DENSITY,
	ALWAYS_ON_TOP,
	POPUP_MENU,
	TOOLTIP,
	UTILITY,
	MODAL,
}

Window_Flags :: bit_set[Window_Flag; u32]
Window_ID :: plat.Window_Handle

Window_Options :: struct {
	window_flags:             Window_Flags,
	allocator:                mem.Allocator,
	scratch_bytes:            u32,
	fps:                      Frame_Rate,
	gpu:                      GPU_Preference,
	web_renderer:             Web_Renderer_Mode,
	allowed_frames_in_flight: u32,
	late_input_sampling:      Maybe(bool),
	vulkan_driver:            cstring,
	vulkan_driver_filter:     cstring,
	// An existing native context that owns this modal top-level window.
	modal_parent:             ^Context,
	native_wayland:           bool,
	app_id:                   string,
}

DEFAULT_WINDOW :: Window_Options{
	window_flags             = {.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT},
	gpu                      = .Integrated,
	fps                      = .LowLatency,
	allowed_frames_in_flight = 3,
}

Headless_Options :: struct {
	allocator:         mem.Allocator,
	scratch_bytes:     u32,
	fps:               Frame_Rate,
	gpu:               GPU_Preference, // Default .CPU; pass .Integrated/.Discrete for offscreen Vulkan headless.
	pixel_density:     f32,            // Default 1.0.
	transparent:       bool,           // Transparent clear backdrop.
	skip_default_font: bool,           // False by default: loads builtin font identically to windowed mode.
}

Error :: enum {
	None,
	Invalid_Options,
	Out_Of_Memory,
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
	wopts := Window_Options{
		allocator     = options.allocator,
		scratch_bytes = options.scratch_bytes,
		fps           = options.fps,
		gpu           = options.gpu == .Default ? .CPU : options.gpu,
	}
	if options.transparent {
		wopts.window_flags += {.TRANSPARENT}
	}
	err := init_context(nil, 0, 0, true, {width, height}, wopts, ctx = ctx)
	if err != .None {return err}
	state := get_context_state(ctx)
	if state != nil {
		if options.pixel_density > 0 && !math.is_inf(options.pixel_density) && !math.is_nan(options.pixel_density) {
			state.layout.pixel_density = options.pixel_density
		}
		if !options.skip_default_font {
			_ = init_builtin_font(state)
		}
	}
	return .None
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
	popup_anchor: [4]i32 = {},
	popup_placement: plat.Popup_Placement = .Below_Start,
	native_popup_parent: ^State = nil) -> Error {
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
			"use .Default, .Integrated, .Discrete, or .CPU")
		return .Invalid_Options
	}
	modal_parent: ^State
	if options.modal_parent != nil {
		modal_parent = window_state(options.modal_parent)
		if headless || modal_parent == nil || modal_parent.close_requested {
			return .Invalid_Options
		}
	}
	owner := modal_parent != nil ? modal_parent : native_popup_parent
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
	local_store_init(&state.locals, allocator)
	shader_store_init(&state.shaders, allocator)
	semantics_store_init(&state.semantics, allocator)
	state.shared_elements = make(map[u64]Shared_Element_Record, 16, allocator)
	text_edit_state_init(&state.text_edit, allocator)
	text_bridge_init(&state.text_bridge, allocator)
	dnd_state_init(&state.dnd, allocator)
	dialog_manager_init(&state.dialogs, allocator)
	menu_manager_init(&state.menus, allocator)
	state.cursors.custom.allocator = allocator
	for regs in ([2]^Input_Registrations{&state.interaction.registrations, &state.spare_registrations}) {
		regs.targets.allocator = allocator
		regs.target_index_by_id = make(map[Element_ID]int, allocator)
	}
	for frame in ([2]^Element_Frame{&state.layout.completed, &state.layout.building}) {
		frame.clips.allocator = allocator
		frame.order.allocator = allocator
		frame.elements.allocator = allocator
		frame.extras.allocator = allocator
		frame.borders.allocator = allocator
		frame.shadows.allocator = allocator
		frame.gradients.allocator = allocator
		frame.layers.allocator = allocator
		frame.indices = make(map[u64]int, allocator)
	}
	state.layout.completed.scratch = &state.frame_scratch[0]
	state.layout.building.scratch = &state.frame_scratch[1]
	state.layout.roots.allocator = allocator
	state.layout.reuse_match.allocator = allocator
	state.paint_frame.commands.allocator        = allocator
	state.paint_frame.layer_passes.allocator    = allocator
	state.paint_frame.layer_commands.allocator  = allocator
	state.paint_frame.gradients.allocator       = allocator
	state.paint_frame.overlay_nodes.allocator   = allocator
	state.paint_frame.clip_nodes.allocator      = allocator
	state.paint_frame.polyline_points.allocator = allocator
	state.paint_frame.path_verbs.allocator = allocator
	state.paint_frame.shaders = shader_resolver(&state.shaders)
	state.paint_scratch.clip_rects.allocator    = allocator
	state.paint_scratch.clip_nodes.allocator    = allocator
	state.paint_scratch.overlay_stack.allocator = allocator
	state.state_memory = memory
	state.theme = DEFAULT_THEME
	state.scroll_step = DEFAULT_SCROLL_STEP
	state.headless = headless
	state.fps = -1
	state.late_input_sampling = options.late_input_sampling.? or_else true
	state.allowed_frames_in_flight = clamp(options.allowed_frames_in_flight > 0 ? options.allowed_frames_in_flight : u32(1), u32(1), u32(3))
	state.frame_time_ns = headless ? 0 : monotonic_now_ns()
	state.layout.pixel_density = 1

	state.fonts.fonts.allocator = allocator
	state.fonts.runs = make(map[Font_Run_Key]Font_Run_Entry, allocator)
	state.fonts.paragraphs = make(map[Paragraph_Key]Paragraph_Entry, allocator)
	when ODIN_OS == .Linux {
		if headless {
			state.fonts.text_backend = hb_ft_text_backend(&state.fonts)
		}
	} else when ODIN_OS == .Windows {
		if headless {
			state.fonts.text_backend = win32_text_backend(&state.fonts)
		}
	} else when ODIN_OS == .JS {
		state.fonts.text_backend = web_text_backend(&state.fonts)
	}
	state.images.allocator = allocator
	target.internal = state
	state.redraw_frames = max(state.redraw_frames, 1)
	succeeded := false
	defer if !succeeded {
		deinit(target)
	}
	if headless {
		state.platform = headless_platform_init(&state.headless_platform, state.allocator)
		state.metrics = state.headless_platform.metrics
		headless_surface_init(&state.headless_surface, state.allocator)
		state.native_transparent = .TRANSPARENT in options.window_flags
		vk_ready := false
		when ODIN_OS == .Linux || ODIN_OS == .Windows {
			if options.gpu != .CPU {
				vk_ready = headless_init_vk_backend(state, options.gpu)
			}
		}
		if !vk_ready {
			if !init_cpu_presenter_backend(&state.cpu_surface, headless_surface_presenter(&state.headless_surface), &state.images, state.allocator) {
				return .Renderer_Init
			}
			state.using_cpu_backend = true
			state.render_backend = cpu_render_backend(&state.cpu_surface)
		}
	} else {
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
			if error := init_native_wayland(state, title, width, height, options, owner, native_popup_parent != nil, popup_anchor, popup_placement); error != .None {
				return error
			}
		} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
			if error := init_native_android(state, title, width, height, options, owner, native_popup_parent != nil, popup_anchor, popup_placement); error != .None {
				return error
			}
		} else when ODIN_OS == .Windows {
			if error := init_native_win32(state, title, width, height, options, owner, native_popup_parent != nil, popup_anchor, popup_placement); error != .None {
				return error
			}
		} else when ODIN_OS == .JS {
			if error := init_native_web(state, title, width, height, options); error != .None {
				return error
			}
		} else {
			return .Window_Create
		}
	}
	scratch_bytes := options.scratch_bytes > 0 ? options.scratch_bytes : u32(2 * 1024 * 1024)
	state.text_scratch.blocks.allocator = allocator
	state.text_scratch.initial_bytes = 64 * 1024
	if u64(scratch_bytes) > u64(max(int)) {
		log_error("Sati: invalid frame scratch capacity",
			fmt.tprintf("%d bytes exceed the platform's supported size", scratch_bytes),
			"choose a smaller scratch_bytes value")
		return .Invalid_Options
	}
	for &scratch in state.frame_scratch {
		scratch.blocks.allocator = allocator
		scratch.initial_bytes = int(scratch_bytes)
	}
	if scratch_grow(state.layout.building.scratch, int(scratch_bytes)) != nil {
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
	// Keep decoded images in uniform sRGB RGBA8 for both windowed and headless modes
	// so CPU SHM, headless offscreen, and Vulkan DMA-BUF share identical color behavior.
	state.images.loader.skip_linear_premultiply = true
	if !headless {
		if error := init_builtin_font(state); error != .None {
			return error
		}
		state.transparent_window = .TRANSPARENT in options.window_flags
		vk_started := false
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
			if options.gpu != .CPU && state.platform_backend.create_dmabuf_presenter != nil {
				if dmabuf_pres, dmabuf_ok := state.platform_backend.create_dmabuf_presenter(state.platform_backend.data, state.native_window); dmabuf_ok {
					if init_vk_presenter_backend(&state.vk_surface, dmabuf_pres, options.gpu, state.transparent_window, &state.images, state.allocator) {
						state.using_cpu_backend = false
						state.gpu_preference = options.gpu
						state.render_backend = vk_render_backend(&state.vk_surface)
						vk_started = true
					}
				}
			}
		} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
			if options.gpu != .CPU {
				if init_vk_android_backend(&state.vk_surface, options.gpu, state.transparent_window, &state.images, state.allocator) {
					state.using_cpu_backend = false
					state.gpu_preference = options.gpu
					state.render_backend = vk_render_backend(&state.vk_surface)
					vk_started = true
				}
			}
		} else when ODIN_OS == .Windows {
			if options.gpu != .CPU {
				if init_vk_win32_dcomp_backend(&state.vk_surface, state.platform_backend.data, state.native_window, options.gpu, state.transparent_window, &state.images, state.allocator) {
					state.using_cpu_backend = false
					state.gpu_preference = options.gpu
					state.render_backend = vk_render_backend(&state.vk_surface)
					vk_started = true
				}
			}
		}
		if !vk_started && state.render_backend.render == nil {
			presenter, ok := state.platform_backend.create_presenter(state.platform_backend.data, state.native_window)
			if !ok || !init_cpu_presenter_backend(&state.cpu_surface, presenter, &state.images, state.allocator) {
				return .Renderer_Init
			}
			state.using_cpu_backend = true
			state.gpu_preference = .CPU
			state.render_backend = cpu_render_backend(&state.cpu_surface)
		}
	}
	if !set_fps(options.fps, target) {
		log_error("Sati: failed to configure presentation",
			fmt.tprintf("the requested frame rate or presentation mode %v could not be configured", options.fps),
			"choose a supported presentation mode")
		return .Renderer_Init
	}
	plat.queue_init(&state.event_queue, 64, state.allocator)
	if state.platform_backend.set_window_hit_test != nil {
		backend := &state.platform_backend
		backend.set_window_hit_test(backend.data, state.native_window, state, proc(user: rawptr, position: [2]f32) -> plat.Window_Hit_Region {
			return hit_test_window_region(cast(^State)user, position)
		})
	}
	state.popup_parent = native_popup_parent
	if modal_parent != nil {
		if !state.platform_backend.set_modal(
			state.platform_backend.data,
			window_handle(state),
			window_handle(modal_parent),
			true,
		) {
			log_error("Sati: failed to make a modal window", "", "")
			return .Window_Create
		}
		state.modal_parent = modal_parent
	}
	if !headless {
		state.next_native_window = native_windows
		native_windows = state
	}
	succeeded = true
	return .None
}

@(private)
deinit_platform :: proc(state: ^State) {
	if state == nil {return}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		portal_trays_shutdown(state)
		portal_theme_watcher_stop(state)
		wayland_dnd_shutdown(state)
	} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
		android_platform_shutdown(state)
	} else when ODIN_OS == .Windows {
		win32_trays_shutdown(state)
	}
	if state.native_window != plat.INVALID_WINDOW {
		backend := state.platform_backend
		backend.destroy_window(backend.data, state.native_window)
		if native_windows == nil {backend.shutdown(backend.data)}
		native_context_count -= 1
	}
	platform_cursors_destroy(&state.cursors)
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
		viewport, pixel_density, ok := window_layout_metrics(state)
		if !ok {
			log_error(
				"Sati: failed to get the initial window size",
				"window geometry is not available",
				"check that the display server and window are available",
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
	if state.native_window != plat.INVALID_WINDOW {
		// Destroy children before tearing down their parent window.
		for child := native_windows; child != nil; child = child.next_native_window {
			if !child.is_frame_open {continue}
			for parent := window_owner(child); parent != nil; parent = window_owner(parent) {
				if parent == state {
					state.close_requested = true
					return
				}
			}
		}
		for child := native_windows; child != state && child != nil; {
			next := child.next_native_window
			if child.modal_parent == state || child.popup_parent == state {deinit(child.ctx)}
			child = next
		}
		for link := &native_windows; link^ != nil; link = &link^.next_native_window {
			if link^ == state {
				link^ = state.next_native_window
				break
			}
		}
	}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		portal_dialogs_shutdown(state)
	}
	plat.queue_destroy(&state.event_queue)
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
		delete(frame.extras)
		delete(frame.borders)
		delete(frame.shadows)
		delete(frame.gradients)
		delete(frame.layers)
		delete(frame.indices)
	}
	delete(state.layout.roots)
	delete(state.layout.reuse_match)
	delete(state.paint_frame.commands)
	delete(state.paint_frame.layer_passes)
	delete(state.paint_frame.layer_commands)
	delete(state.paint_frame.gradients)
	delete(state.paint_frame.overlay_nodes)
	delete(state.paint_frame.clip_nodes)
	delete(state.paint_frame.polyline_points)
	delete(state.paint_frame.path_verbs)
	delete(state.paint_scratch.clip_rects)
	delete(state.paint_scratch.clip_nodes)
	delete(state.paint_scratch.overlay_stack)
	images_shutdown(&state.images)
	if state.render_backend.shutdown != nil {
		state.render_backend.shutdown(state.render_backend.data)
	}
	if state.render_backend.data != &state.cpu_surface {
		cpu_backend_shutdown(&state.cpu_surface)
	}
	font_shutdown(&state.fonts)
	dnd_state_destroy(&state.dnd)
	text_bridge_destroy(&state.text_bridge)
	delete(state.selection_scope.items)
	text_edit_state_destroy(&state.text_edit)
	element_state_store_destroy(&state.element_states)
	local_store_destroy(&state.locals)
	shader_store_destroy(&state.shaders)
	semantics_store_destroy(&state.semantics)
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		linux_atspi_shutdown(&state.a11y_bridge)
	} else when ODIN_OS == .Windows {
		windows_uia_shutdown(&state.a11y_bridge)
	}
	delete(state.shared_elements)
	plat.gamepad_manager_destroy(&state.gamepad_mgr)
	menu_manager_destroy(&state.menus, state)
	dialog_manager_destroy(&state.dialogs)
	if state.platform.shutdown != nil {
		state.platform.shutdown(state.platform.data)
	}
	clear_pending_external_drag(state)
	clear_external_drag_state(state)
	allocator := state.allocator
	memory := state.state_memory
	for &scratch in state.frame_scratch {scratch_destroy(&scratch)}
	scratch_destroy(&state.text_scratch)

	deinit_platform(state)
	if state.modal_parent != nil {request_frame(state.modal_parent.ctx)}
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
	return state != nil && window_handle(state) != plat.INVALID_WINDOW && on_window_thread(state) ? state : nil
}

get_window_id :: proc(ctx: ^Context = nil) -> Window_ID {
	state := window_state(ctx)
	return state != nil ? window_handle(state) : plat.INVALID_WINDOW
}

set_window_min_size :: proc(min_w, min_h: i32, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.platform_backend.set_size_hints == nil {return false}
	return state.platform_backend.set_size_hints(state.platform_backend.data, window_handle(state), min_w, min_h, 0, 0)
}

is_window_focused :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	if !state.headless && state.platform_backend.is_window_focused != nil {
		return state.platform_backend.is_window_focused(state.platform_backend.data, window_handle(state))
	}
	return state.interaction.input.window_focused
}

@(private)
drain_state_platform_events :: proc(state: ^State) {
	if state == nil {return}
	if state.native_window != plat.INVALID_WINDOW && sync.atomic_exchange(&state.native_frame_wake, false) {
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	batch := make([dynamic]plat.Event, 0, 16, context.temp_allocator)
	if plat.queue_drain(&state.event_queue, &batch) > 0 {
		for ev in batch {
			handle_platform_event(ev, state.ctx)
		}
	}
	if !state.headless && state.gamepad_enabled {
		poll_state_gamepads(state)
	}
}

@(private)
poll_state_platform_events :: proc(state: ^State) {
	if state == nil {return}
	if state.platform_backend.poll_events != nil {
		sink := plat.Event_Sink{
			data = state.ctx,
			push = proc(data: rawptr, ev: plat.Event) {
				handle_platform_event(ev, cast(^Context)data)
			},
		}
		state.platform_backend.poll_events(state.platform_backend.data, sink)
	}
	drain_state_platform_events(state)
}

@(private)
poll_all_window_platform_events :: proc() {
	if native_windows == nil {return}
	backend := native_windows.platform_backend
	if backend.poll_events != nil {
		sink := plat.Event_Sink{
			push = proc(_: rawptr, ev: plat.Event) {
				route_platform_event(ev)
			},
		}
		backend.poll_events(backend.data, sink)
	}
	for state := native_windows; state != nil; state = state.next_native_window {
		drain_state_platform_events(state)
	}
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
	if !on_window_thread(state) {
		log_error("Sati: next_frame must run on the window thread", "called from another thread", "")
		return false
	}
	if state.is_frame_prepared {return true}
	for {
		poll_state_platform_events(state)
		if state.platform.drain_async != nil {
			_ = state.platform.drain_async(state)
		}
		if state.close_requested {return false}
		now := monotonic_now_ns()
		deadline, scheduled := get_frame_deadline_at(state, now)
		if scheduled && deadline <= now {
			if state.late_input_sampling && !state.headless && !state.show_on_first_frame &&
			   state.render_backend.wait_swapchain != nil {
				lost := false
				if state.render_backend.device_lost != nil {
					lost, _ = state.render_backend.device_lost(state.render_backend.data)
				}
				if !lost && state.render_backend.wait_swapchain(state.render_backend.data) {
					poll_state_platform_events(state)
					if state.close_requested {return false}
				}
			}
			if prepare_frame(state) {return true}
			if state.close_requested {return false}
			continue
		}
		wait_sink := plat.Event_Sink{
			data = state.ctx,
			push = proc(data: rawptr, ev: plat.Event) {
				handle_platform_event(ev, cast(^Context)data)
			},
		}
		if state.platform_backend.wait_events != nil &&
		   state.platform_backend.wait_events(state.platform_backend.data, frame_wait_timeout(deadline, scheduled, now), wait_sink) {
			drain_state_platform_events(state)
		}
	}
}

next_window_frame :: proc() -> ^Context {
	return next_window_frame_internal(false)
}

@(private)
in_modal_frame: bool

// Synchronous single-frame driver invoked by Win32 WndProc during OS modal
// size/move loops (WM_SIZE / WM_PAINT / WM_DPICHANGED / WM_SATI_MODAL_TICK / WM_TIMER).
// Never re-enters PeekMessage/DispatchMessage and skips if any frame is already open.
// Returns the earliest next frame wait in ms (<0 = idle, 0 = immediate/uncapped, >0 = timer ms).
@(private)
run_modal_frame_once :: proc(_: rawptr) -> i32 {
	if in_modal_frame || native_windows == nil {return -1}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.is_frame_open || state.is_frame_prepared {return -1}
	}
	in_modal_frame = true
	defer in_modal_frame = false

	for state := native_windows; state != nil; state = state.next_native_window {
		drain_state_platform_events(state)
	}
	now := monotonic_now_ns()
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.close_requested || state.build_ui == nil || state.render_backend.render == nil {continue}
		if deadline, wants := get_frame_deadline_at(state, now); wants && deadline <= now {
			temp := runtime.default_temp_allocator_temp_begin()
			if prepare_frame(state) && begin_frame(state.ctx) {
				state.build_ui(state.ctx)
				end_frame(state.ctx)
			}
			runtime.default_temp_allocator_temp_end(temp)
		}
	}
	after := monotonic_now_ns()
	min_wait_ms: i32 = -1
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.close_requested || state.build_ui == nil || state.render_backend.render == nil {continue}
		if deadline, wants := get_frame_deadline_at(state, after); wants {
			wait_ms: i32 = 0
			if deadline > after {
				diff_ns := deadline - after
				wait_ms = i32(max(u64(1), (diff_ns + 999_999) / 1_000_000))
			}
			if min_wait_ms < 0 || wait_ms < min_wait_ms {
				min_wait_ms = wait_ms
			}
		}
	}
	return min_wait_ms
}

run :: proc() -> bool {
	if !window_loop_valid(true) {return false}
	when ODIN_OS == .JS {
		for state := native_windows; state != nil; state = state.next_native_window {
			web_start_loop(state)
		}
		return true
	}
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

// Non-blocking single VSync frame step (used by Android Choreographer on the UI thread).
// Returns true if another frame should be scheduled on the next VSync.
step_frame :: proc() -> bool {
	if native_windows == nil || !window_loop_valid(true) {return false}
	temp := runtime.default_temp_allocator_temp_begin()
	defer runtime.default_temp_allocator_temp_end(temp)

	poll_all_window_platform_events()
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.platform.drain_async != nil {
			_ = state.platform.drain_async(state)
		}
	}
	now := monotonic_now_ns()
	for state := native_windows; state != nil; {
		next := state.next_native_window
		if window_chain_closing(state) {
			deinit(state.ctx)
		} else if deadline, wants_frame := get_frame_deadline_at(state, now); wants_frame && deadline <= now {
			if prepare_frame(state) {
				if begin_frame(state.ctx) {
					state.build_ui(state.ctx)
					end_frame(state.ctx)
				}
			}
		}
		state = next
	}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.redraw_frames > 0 || state.frame_retry_at_ns != 0 || state.fps_deadline_ns != 0 || state.frame_wake_at_ns != 0 {
			return true
		}
	}
	return false
}

@(private)
window_loop_valid :: proc(require_ui: bool) -> bool {
	if native_windows == nil {return true}
	if !on_window_thread(native_windows) {
		log_error("Sati: the window loop must run on the window thread", "called from another thread", "")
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
		poll_all_window_platform_events()
		for state := native_windows; state != nil; state = state.next_native_window {
			if state.platform.drain_async != nil {
				_ = state.platform.drain_async(state)
			}
		}
		ready: ^State
		deadline: u64
		scheduled := false
		now := monotonic_now_ns()
		for state := native_windows; state != nil; {
			next := state.next_native_window
			if window_chain_closing(state) {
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
			if ready.late_input_sampling && !ready.headless && !ready.show_on_first_frame &&
			   ready.render_backend.wait_swapchain != nil {
				lost := false
				if ready.render_backend.device_lost != nil {
					lost, _ = ready.render_backend.device_lost(ready.render_backend.data)
				}
				if !lost && ready.render_backend.wait_swapchain(ready.render_backend.data) {
					poll_all_window_platform_events()
					if window_chain_closing(ready) {
						deinit(ready.ctx)
						continue
					}
				}
			}
			if prepare_frame(ready) {return ready.ctx}
			continue
		}
		if native_windows == nil {return nil}
		backend := native_windows.platform_backend
		wait_sink := plat.Event_Sink{
			push = proc(_: rawptr, ev: plat.Event) {
				route_platform_event(ev)
			},
		}
		if backend.wait_events != nil &&
		   backend.wait_events(backend.data, frame_wait_timeout(deadline, scheduled, monotonic_now_ns()), wait_sink) {
			for state := native_windows; state != nil; state = state.next_native_window {
				drain_state_platform_events(state)
			}
		}
	}
}

@(private)
window_chain_closing :: proc(state: ^State) -> bool {
	for owner := state; owner != nil; owner = window_owner(owner) {
		if owner.close_requested {return true}
	}
	return false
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
	if state == nil || title == nil {return false}
	if state.native_window != plat.INVALID_WINDOW && state.platform_backend.set_title != nil {
		state.platform_backend.set_title(state.platform_backend.data, state.native_window, string(title))
		return true
	}
	return false
}

get_window_size :: proc(ctx: ^Context = nil) -> (size: [2]i32, ok: bool) {
	if state := window_state(ctx); state != nil && state.native_window != plat.INVALID_WINDOW {
		geometry := state.platform_backend.window_geometry(state.platform_backend.data, state.native_window)
		return {geometry.logical_w, geometry.logical_h}, geometry.logical_w > 0 && geometry.logical_h > 0
	}
	return
}

set_window_size :: proc(size: [2]i32, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.is_frame_open || state.is_frame_prepared || !on_window_thread(state) {return false}
	backend := &state.platform_backend
	return backend.set_client_size != nil && backend.set_client_size(backend.data, state.native_window, size)
}

get_window_position :: proc(ctx: ^Context = nil) -> (position: [2]i32, ok: bool) {
	state := window_state(ctx)
	if state == nil || !on_window_thread(state) {return}
	backend := &state.platform_backend
	if backend.window_position == nil {return}
	return backend.window_position(backend.data, state.native_window)
}

set_window_position :: proc(position: [2]i32, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.is_frame_open || state.is_frame_prepared || !on_window_thread(state) {return false}
	backend := &state.platform_backend
	return backend.set_window_position != nil && backend.set_window_position(backend.data, state.native_window, position)
}

show_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.native_window == plat.INVALID_WINDOW {return false}
	if !state.native_hidden {return true}
	state.platform_backend.set_visible(state.platform_backend.data, state.native_window, true)
	state.native_hidden = false
	state.show_on_first_frame = true
	request_frame(ctx)
	return true
}

hide_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.native_window == plat.INVALID_WINDOW {return false}
	if state.native_hidden {return true}
	state.platform_backend.set_visible(state.platform_backend.data, state.native_window, false)
	state.native_hidden = true
	state.show_on_first_frame = false
	request_frame(ctx)
	return true
}

raise_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.platform_backend.set_window_state == nil {return false}
	return state.platform_backend.set_window_state(state.platform_backend.data, window_handle(state), .Raise)
}

maximize_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.platform_backend.set_window_state == nil {return false}
	return state.platform_backend.set_window_state(state.platform_backend.data, window_handle(state), .Maximize)
}

minimize_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.platform_backend.set_window_state == nil {return false}
	return state.platform_backend.set_window_state(state.platform_backend.data, window_handle(state), .Minimize)
}

restore_window :: proc(ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	if state == nil || state.platform_backend.set_window_state == nil {return false}
	return state.platform_backend.set_window_state(state.platform_backend.data, window_handle(state), .Restore)
}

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
	if !state.headless && !on_window_thread(state) {
		if state.native_window != plat.INVALID_WINDOW {
			sync.atomic_store(&state.native_frame_wake, true)
			state.platform_backend.wake_up(state.platform_backend.data)
		}
		return
	}
	state.redraw_frames = max(state.redraw_frames, 1)
	when ODIN_OS == .JS {
		if !state.headless {
			plat.web_request_frame()
		}
	}
}

set_fps :: proc(fps: Frame_Rate, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	rate := fps != nil ? fps : Frame_Rate(Frame_Mode.Vsync)
	cap, capped := rate.(f32)
	if capped && (!(cap > 0) || math.is_inf(cap)) {return false}
	if !state.headless {
		if !on_window_thread(state) {return false}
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

set_allowed_frames_in_flight :: proc(frames: u32, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	clamped := clamp(frames > 0 ? frames : u32(1), u32(1), u32(3))
	if state.headless {
		state.allowed_frames_in_flight = clamped
		return true
	}
	if !on_window_thread(state) {return false}
	if state.render_backend.set_frames_in_flight == nil {return false}
	return state.render_backend.set_frames_in_flight(state.render_backend.data, clamped)
}

@(private)
monotonic_now_ns :: proc() -> u64 {
	return u64(time.tick_now()._nsec)
}

@(private)
get_frame_deadline :: proc(state: ^State) -> (deadline_ns: u64, scheduled: bool) {
	return get_frame_deadline_at(state, state.headless ? state.headless_time_ns : monotonic_now_ns())
}

@(private)
get_frame_deadline_at :: proc(state: ^State, now: u64) -> (deadline_ns: u64, scheduled: bool) {
	input := &state.interaction.input
	if state.close_requested {return now, true}
	if state.app_backgrounded || state.surface_suspended {return 0, false}
	if state.native_window != plat.INVALID_WINDOW {
		if state.using_cpu_backend {
			presenter := &state.cpu_surface.presenter
			if presenter.ready != nil && !presenter.ready(presenter.data) {return}
		} else {
			when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
				surface := &state.vk_surface
				presenter := &surface.presenter
				if presenter.ready != nil && (!presenter.ready(presenter.data) || !render.vk_dmabuf_can_render(&surface.vk, presenter^)) {return}
			} else when ODIN_OS == .Windows {
				presenter := &state.vk_surface.dcomp_presenter
				if presenter.ready != nil && !presenter.ready(presenter.data) {return}
			}
		}
	}
	lost, retry_not_before_ns := false, u64(0)
	if state.render_backend.device_lost != nil {
		lost, retry_not_before_ns = state.render_backend.device_lost(state.render_backend.data)
	}
	if state.fps != Frame_Mode.OnDemand && state.fps != Frame_Mode.LowLatency && !state.layout.layout_failed {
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
	results, _ := image_loader_pending(&state.images.loader)
	if results {return now, true}
	return deadline_ns, deadline_ns != 0
}

begin_frame :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.is_frame_open || !state.headless && !on_window_thread(state) {
		log_error("Sati: cannot begin frame", "the context is unavailable or already in a frame", "initialize the context and end any open frame")
		return false
	}
	if !state.is_frame_prepared && !prepare_frame(state) {return false}
	state.is_frame_prepared = false
	if !begin_layout(state) {
		discard_candidate(state)
		input_reset_batch(&state.interaction.input)
		schedule_frame_retry(state, 100_000_000, state.headless ? state.headless_time_ns : monotonic_now_ns())
		return false
	}
	state.platform_output = {}
	state.text_output_canvas = 0
	state.is_frame_open = true
	saved_prepare_us := state.frame_timings.prepare_us
	saved_events := state.frame_timings.events_in_batch
	saved_pmoves := state.frame_timings.pointer_moves
	saved_redraw := state.frame_timings.redraw_triggered
	state.frame_timings = {
		prepare_us       = saved_prepare_us,
		events_in_batch  = saved_events,
		pointer_moves    = saved_pmoves,
		redraw_triggered = saved_redraw,
	}
	state.frame_begin_tick = time.tick_now()
	state.fonts.measure_cache_dirty = false
	return true
}

@(private)
prepare_frame :: proc(state: ^State) -> bool {
	t_prep := time.tick_now()
	if state.platform.drain_async != nil {
		_ = state.platform.drain_async(state)
	}
	if state.close_requested {return false}
	defer if !state.is_frame_prepared {
		if !state.close_requested {schedule_frame_retry(state, 100_000_000, state.headless ? state.headless_time_ns : monotonic_now_ns())}
	}
	ev_count := u32(len(state.interaction.input.events))
	pm_count: u32
	for ev in state.interaction.input.events {
		if ev.kind == .Pointer_Move {pm_count += 1}
	}
	was_redraw_only := ev_count == 0 && state.redraw_frames > 0
	if state.redraw_frames > 0 {state.redraw_frames -= 1}
	state.frame_wake_at_ns = 0
	state.frame_retry_at_ns = 0
	state.captured_move_followup = .None
	if len(state.interaction.input.external_drops) != 0 || state.dnd.dropped {
		state.redraw_frames = max(state.redraw_frames, 1)
	} else if ev_count != 0 {
		if ev_count == pm_count && state.interaction.pointer_gesture.captured_target_id.id != 0 &&
		   !state.interaction.pointer_gesture.cancelled && !state.interaction.input.cancel_pending {
			state.captured_move_followup = .Pending
		} else {
			state.redraw_frames = max(state.redraw_frames, 1)
		}
	}

	if state.benchmark_viewport.x > 0 && state.benchmark_viewport.y > 0 {
		state.layout.viewport = state.benchmark_viewport
		state.layout.pixel_density = 1
	} else if !state.headless {
		viewport, pixel_density, ok := window_layout_metrics(state)
		if !ok {
			log_error(
				"Sati: failed to get the window size for a frame",
				"window geometry is not available",
				"the frame was not started; the window size will be queried again",
			)
			return false
		}
		state.layout.viewport = viewport
		state.layout.pixel_density = pixel_density
	}
	if !state.headless {
		state.interaction.input.window_focused = is_window_focused(state.ctx)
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
	semantics_begin_frame(state)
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
	frame_ticks_ns := state.headless ? state.headless_time_ns : monotonic_now_ns()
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
	update_interaction_ancestors(state)
	state.focus_before_build = state.interaction.focus
	state.interaction.registrations, state.spare_registrations = state.spare_registrations, state.interaction.registrations
	state.interaction.registration_scope_id = {}
	state.interaction.active_scope_id = {}
	state.interaction.active_scope_z = 0
	clear(&state.interaction.targets)
	clear(&state.interaction.target_index_by_id)
	state.interaction.registration_failed = false
	scratch_reset(state.layout.building.scratch)
	state.layout.layout_failed = false
	state.frame_sequence += 1
	state.fonts.frame = state.frame_sequence
	state.fonts.stats = {}
	font_runs_prune(&state.fonts)
	state.frame_timings.prepare_us = f64(time.tick_since(t_prep)) / 1000.0
	state.frame_timings.events_in_batch = ev_count
	state.frame_timings.pointer_moves = pm_count
	state.frame_timings.redraw_triggered = was_redraw_only
	state.is_frame_prepared = true
	return true
}

@(private)
discard_candidate :: proc(state: ^State) {
	interaction := &state.interaction
	interaction.registrations, state.spare_registrations = state.spare_registrations, interaction.registrations
	interaction.focus = state.focus_before_build
	interaction.registration_scope_id = {}
	if state.text_bridge.has_pending_snapshot {
		text_bridge_free_snapshot(&state.text_bridge.pending_snapshot, state.text_bridge.allocator)
		state.text_bridge.has_pending_snapshot = false
	}
	element_state_store_discard(&state.element_states)
}

end_frame :: proc(ctx: ^Context = nil) -> bool {
	return end_frame_with_present(ctx, present_frame)
}

end_frame_offscreen :: proc(ctx: ^Context = nil) -> bool {
	return end_frame_with_present(ctx, present_offscreen)
}

end_frame_to_pixels :: proc(out_rgba: ^[dynamic]u8, ctx: ^Context = nil, transparent_clear := false) -> (width, height: u32, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || out_rgba == nil {return 0, 0, false}
	state.pixel_capture_out = out_rgba
	state.pixel_capture_size = {}
	state.pixel_capture_ok = false
	state.pixel_capture_transparent = transparent_clear
	defer {
		state.pixel_capture_out = nil
		state.pixel_capture_transparent = false
	}
	if !end_frame_with_present(ctx, present_offscreen) {
		return 0, 0, false
	}
	return state.pixel_capture_size.x, state.pixel_capture_size.y, state.pixel_capture_ok
}

// Render an already-laid-out element subtree (from the previous completed frame)
// into a tight transparent RGBA8 buffer using the existing GPU device and font atlas.
capture_element_pixels :: proc(
	id: ID,
	out_rgba: ^[dynamic]u8,
	ctx: ^Context = nil,
) -> (width, height: i32, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || out_rgba == nil {return 0, 0, false}
	if state.is_frame_open {
		log_error(
			"Sati: cannot capture_element_pixels while a frame is open",
			"capture after end_frame, when no candidate is being built",
			"call capture_element_pixels after end_frame or pass icon_element to start_external_drag",
		)
		return 0, 0, false
	}
	elem := resolve_element_id(state, id)
	if elem.id == 0 {return 0, 0, false}
	return capture_element_pixels_from_frame(state, &state.layout.completed, elem.id, out_rgba)
}

@(private)
capture_element_pixels_from_frame :: proc(
	state: ^State,
	frame: ^Element_Frame,
	elem_id: u64,
	out_rgba: ^[dynamic]u8,
) -> (width, height: i32, ok: bool) {
	if state == nil || frame == nil || out_rgba == nil || elem_id == 0 {return 0, 0, false}

	sub_frame: render.Paint_Frame
	sub_scratch: Paint_Scratch
	defer {
		delete(sub_frame.commands)
		delete(sub_frame.layer_passes)
		delete(sub_frame.layer_commands)
		delete(sub_frame.gradients)
		delete(sub_frame.overlay_nodes)
		delete(sub_frame.clip_nodes)
		delete(sub_frame.polyline_points)
		delete(sub_frame.path_verbs)
		delete(sub_scratch.clip_rects)
		delete(sub_scratch.clip_nodes)
		delete(sub_scratch.overlay_stack)
	}

	_, built := build_element_paint_frame(
		frame,
		&state.images,
		elem_id,
		RGBA{0, 0, 0, 0},
		&sub_frame,
		&sub_scratch,
	)
	if !built {return 0, 0, false}

	scale := sub_frame.pixel_density > 0 ? sub_frame.pixel_density : 1
	w_px := i32(max(math.round(sub_frame.viewport.x * scale), 1))
	h_px := i32(max(math.round(sub_frame.viewport.y * scale), 1))
	resize(out_rgba, int(w_px) * int(h_px) * 4)

	pix_ok := false
	if state.using_cpu_backend || state.headless {
		pix_ok = cpu_backend_render_to_rgba(
			&state.cpu_surface,
			&sub_frame,
			&state.fonts,
			int(w_px),
			int(h_px),
			out_rgba^[:],
		)
	} else {
		when ODIN_OS == .Linux || ODIN_OS == .Windows {
			pix_ok = vk_backend_render_to_rgba(&state.vk_surface, &sub_frame, &state.fonts, out_rgba^[:])
		}
	}
	if !pix_ok {return 0, 0, false}
	return w_px, h_px, true
}

@(private)
flush_pending_external_drag :: proc(state: ^State, frame: ^Element_Frame) {
	if state == nil || !state.pending_external_drag.active {return}
	defer clear_pending_external_drag(state)
	if state.platform.start_external_drag == nil {return}

	p := &state.pending_external_drag
	icon_buf: [dynamic]u8
	defer delete(icon_buf)

	icon := p.icon_rgba
	size := p.icon_size
	scale := p.icon_scale > 0 ? p.icon_scale : 1
	hotspot := p.hotspot
	if len(icon) == 0 && p.elem_id != 0 {
		if iw, ih, ok := capture_element_pixels_from_frame(state, frame, p.elem_id, &icon_buf); ok {
			icon = icon_buf[:]
			// The renderer reads back premultiplied pixels; the drag API accepts straight RGBA.
			for i := 0; i < len(icon); i += 4 {
				alpha := u32(icon[i+3])
				if alpha == 0 || alpha == 255 {continue}
				for j in i ..< i+3 {icon[j] = u8(min((u32(icon[j])*255 + alpha/2)/alpha, 255))}
			}
			size = {iw, ih}
			scale = frame.pixel_density > 0 ? frame.pixel_density : 1
			if hotspot == {} {hotspot = {i32(f32(iw) / scale) / 2, i32(f32(ih) / scale) / 2}}
		}
	}
	req := External_Drag_Request{
		offers            = p.offers[:],
		provide_cb        = p.provide_cb,
		provide_user_data = p.provide_user_data,
		actions           = p.actions,
		icon_rgba         = icon,
		icon_w            = size.x,
		icon_h            = size.y,
		icon_scale        = scale,
		hotspot           = hotspot,
	}
	if state.platform.start_external_drag(state, req) {
		if !state.headless {release_stuck_pointer(state)}
	} else {
		set_external_drag_state(state, .Cancelled, .None, "", emit_result = true)
		request_frame(state.ctx)
	}
}

@(private)
end_frame_with_present :: proc(ctx: ^Context, present: proc(^State, ^Element_Frame) -> bool) -> (published: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || !state.headless && !on_window_thread(state) {return false}
	defer if state.close_after_frame {deinit(state.ctx)}
	defer input_reset_batch(&state.interaction.input)
	defer text_bridge_clear_frame_commands(&state.text_bridge)
	defer if !published {discard_candidate(state)}
	state.is_frame_open = false
	state.frame_timings.ui_build_us = f64(time.tick_since(state.frame_begin_tick)) / 1000.0
	layout := &state.layout
	interaction := &state.interaction
	if layout.layout_failed || interaction.registration_failed || !prepaint(state) {
		if !layout.layout_failed {layout_submit_failed(state, "could not prepare the frame")}
		state.redraw_frames = 0
		return false
	}
	defer if state.captured_move_followup == .Pending || (!published && state.captured_move_followup == .Settled) {
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	t_hit := time.tick_now()
	prepare_hit_geometry(&layout.building, interaction)
	state.frame_timings.hit_geom_us = f64(time.tick_since(t_hit)) / 1000.0
	state.present_skip_transient = false
	if !present(state, &layout.building) {
		if !state.present_skip_transient {
			schedule_frame_retry(state, 32_000_000, state.headless ? state.headless_time_ns : monotonic_now_ns())
		}
		return false
	}
	t_post := time.tick_now()
	when ODIN_OS != .Windows {flush_pending_external_drag(state, &layout.building)}
	layout.completed, layout.building = layout.building, layout.completed
	layout.geometry_stale = false
	state.frame_failures = 0
	prepaint_record_headless_layers(state)
	previous_hover := interaction.hovered_target_id
	input_targets_reconcile(interaction, state.spare_registrations.active_scope_id)
	if interaction.input.pointer.last_kind != .Touch {
		interaction.hovered_target_id, _ = get_target_at_pointer(state, interaction.input.pointer.position)
	} else if state.touch.phase == .Pending_Tap || state.touch.phase == .Long_Pressed || state.touch.phase == .Touch_Track {
		interaction.hovered_target_id, _ = get_target_at_pointer(state, state.touch.last_pos)
	} else {
		interaction.hovered_target_id = {}
	}
	// A captured splitter already painted its drag state even if its hit strip
	// only moved back under the pointer during this layout.
	if state.captured_move_followup == .Settled && previous_hover != interaction.hovered_target_id &&
	   interaction.hovered_target_id != interaction.pointer_gesture.captured_target_id {
		state.redraw_frames = max(state.redraw_frames, 1)
	}
	element_state_store_publish(&state.element_states)
	text_undo_prune(state)
	text_bridge_publish(state)
	semantics_publish(state, &layout.completed)
	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_accessibility_publish(state, &layout.completed)
	}
	if state.platform.apply_output != nil {
		state.platform.apply_output(state)
	}
	state.frame_timings.post_present_us = f64(time.tick_since(t_post)) / 1000.0
	state.prev_frame_timings = state.frame_timings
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
	when ODIN_OS == .Windows {flush_pending_external_drag(state, &layout.completed)}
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
	state.redraw_frames = max(state.redraw_frames, 1)
	request_frame(state.ctx)
}

@(private)
platform_handle_low_memory :: proc(state: ^State) {
	if state == nil {return}
	if state.render_backend.trim_memory != nil {
		state.render_backend.trim_memory(state.render_backend.data, &state.fonts)
	} else {
		font_runs_prune(&state.fonts, release_all = true)
	}
}

@(private)
present_frame :: proc(state: ^State, candidate: ^Element_Frame) -> bool {
	if state.app_backgrounded || state.surface_suspended {
		state.present_skip_transient = true
		return false
	}
	transparent := state.native_transparent
	if state.render_backend.ensure_ready == nil || state.render_backend.render == nil {return false}
	ready, recovered := state.render_backend.ensure_ready(state.render_backend.data)
	if !ready {return false}
	if recovered {
		sync_image_uploads(state)
	}
	viewport, pixel_density, ok := window_layout_metrics(state)
	if !ok {return false}
	if candidate.viewport != viewport || candidate.pixel_density != pixel_density {
		state.layout.geometry_stale = true
		state.present_skip_transient = true
		state.frame_timings.dropped_stale = true
		state.redraw_frames = max(state.redraw_frames, 1)
		return false
	}
	clear_color := state.pixel_capture_transparent ? RGBA{0, 0, 0, 0} : RGBA{0, 0, 0, 1}
	if transparent {clear_color.a = 0}
	defer clear(&state.paint_frame.commands)
	defer clear(&state.paint_frame.layer_passes)
	defer clear(&state.paint_frame.layer_commands)
	t_paint := time.tick_now()
	if !build_paint_frame(candidate, &state.images, clear_color, &state.paint_frame, &state.paint_scratch) {return false}
	state.frame_timings.paint_build_us = f64(time.tick_since(t_paint)) / 1000.0
	state.last_paint_counts = {
		commands        = u64(len(state.paint_frame.commands)),
		gradients       = u64(len(state.paint_frame.gradients)),
		overlay_nodes   = u64(len(state.paint_frame.overlay_nodes)),
		clip_nodes      = u64(len(state.paint_frame.clip_nodes)),
		polyline_points = u64(len(state.paint_frame.polyline_points)),
		layer_passes    = u64(len(state.paint_frame.layer_passes)),
		opaque_backdrop = state.paint_frame.opaque_backdrop,
	}
	t_render := time.tick_now()
	res := state.render_backend.render(state.render_backend.data, &state.paint_frame, &state.fonts, state.show_on_first_frame, state.gpu_expose_pending)
	state.frame_timings.backend_wall_us = f64(time.tick_since(t_render)) / 1000.0
	state.frame_timings.render_result = res
	if state.using_cpu_backend {
		cs := &state.cpu_surface
		state.frame_timings.dirty_hash_us = cs.last_dirty_hash_us
		state.frame_timings.acquire_us = cs.last_acquire_us
		state.frame_timings.cpu_raster_us = cs.last_raster_us
		state.frame_timings.present_us = cs.last_present_us
		state.frame_timings.damage_area_pct = cs.last_damage_pct
		state.frame_timings.paint_clip_pct = cs.last_paint_clip_pct
		state.frame_timings.full_paint = cs.last_full_paint
		state.frame_timings.cpu_output = cs.last_output
	} else {
		when ODIN_OS == .Linux || ODIN_OS == .Windows {
			vk := &state.vk_surface.vk
			state.frame_timings.gpu_collect_us = vk.last_collect_us
			state.frame_timings.dirty_hash_us = vk.last_dirty_hash_us
			state.frame_timings.acquire_us = vk.last_acquire_us
			state.frame_timings.gpu_submit_wait_us = vk.last_submit_us
			state.frame_timings.present_us = vk.last_present_us
			state.frame_timings.damage_area_pct = vk.last_damage_pct
			state.frame_timings.paint_clip_pct = vk.last_paint_clip_pct
			state.frame_timings.full_paint = vk.last_full_paint
		}
	}
	switch res {
	case .Presented:
		state.gpu_expose_pending = false
		state.show_on_first_frame = false
		return true
	case .Unchanged:
		return true
	case .Skipped_Transient:
		state.present_skip_transient = true
		return false
	case .Swapchain_Busy:
		state.present_skip_transient = true
		state.redraw_frames = max(state.redraw_frames, 1)
		return false
	case .Failed:
		return false
	}
	return false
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
	return entry.status
}

destroy_image :: proc(handle: Image_Handle, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || state.is_frame_open || state.is_frame_prepared || !state.headless && !on_window_thread(state) {
		log_error("Image: cannot release the image", "release images between frames on a live context", "")
		return
	}
	entry := image_entry(&state.images, handle)
	if entry == nil { return }
	image_release(&state.images, entry, handle)
	request_frame(ctx)
}

@(private)
image_loader_wake_state :: proc(data: rawptr) {
	state := cast(^State)data
	if state == nil {return}
	if state.native_window != plat.INVALID_WINDOW && state.platform_backend.wake_up != nil {
		state.platform_backend.wake_up(state.platform_backend.data)
	}
}

@(private)
sync_image_uploads :: proc(state: ^State) -> bool {
	images := &state.images
	if len(images.loader.threads) == 0 {return false}
	decoded := take_decoded_images(&images.loader, images.allocator)
	if decoded == nil {return false}
	defer delete(decoded, images.allocator)
	defer for result in decoded {
		decoded_image_free(result.image)
	}
	for result in decoded {
		entry := image_entry(images, result.handle)
		if entry == nil {continue}
		entry.status = .Failed
		img := result.image
		if img.pixels == nil || img.width <= 0 || img.height <= 0 {continue}
		pixels := render.Image_Pixels{
			pixels          = img.pixels,
			width           = img.width,
			height          = img.height,
			row_pitch_bytes = img.width * IMAGE_BYTES_PER_PIXEL,
			premultiplied   = !images.loader.skip_linear_premultiply,
		}
		_ = image_store_cpu(images, entry, pixels)
	}
	return true
}

get_painter_stats :: proc(ctx: ^Context = nil) -> Painter_Stats {
	state := get_context_state(ctx)
	if state == nil {return {}}
	return state.painter_stats
}

set_painter_debug :: proc(config: Painter_Debug_Config, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	state.painter_debug = config
	request_frame(ctx)
}

get_painter_debug :: proc(ctx: ^Context = nil) -> Painter_Debug_Config {
	state := get_context_state(ctx)
	if state == nil {return {}}
	return state.painter_debug
}

invalidate_paint_cache :: proc(ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	if state.using_cpu_backend || state.headless {
		render.cpu_invalidate_tiles(&state.cpu_surface.cpu)
	} else {
		when ODIN_OS == .Linux || ODIN_OS == .Windows {
			render.vk_invalidate_tiles(&state.vk_surface.vk)
		}
	}
	request_frame(ctx)
}

@(private)
present_offscreen :: proc(state: ^State, candidate: ^Element_Frame) -> bool {
	viewport := candidate.viewport
	pixel_density := candidate.pixel_density
	if state.benchmark_viewport.x > 0 && state.benchmark_viewport.y > 0 {
		viewport = state.benchmark_viewport
		pixel_density = 1
	} else if !state.headless {
		v, d, ok := window_layout_metrics(state)
		if !ok {return false}
		viewport, pixel_density = v, d
	}
	if candidate.viewport != viewport || candidate.pixel_density != pixel_density {
		state.layout.geometry_stale = true
		return false
	}
	clear_color := state.pixel_capture_transparent ? RGBA{0, 0, 0, 0} : RGBA{0, 0, 0, 1}
	defer clear(&state.paint_frame.commands)
	defer clear(&state.paint_frame.layer_passes)
	defer clear(&state.paint_frame.layer_commands)
	t_paint := time.tick_now()
	if !build_paint_frame(candidate, &state.images, clear_color, &state.paint_frame, &state.paint_scratch) {return false}
	state.frame_timings.paint_build_us = f64(time.tick_since(t_paint)) / 1000.0
	state.last_paint_counts = {
		commands        = u64(len(state.paint_frame.commands)),
		gradients       = u64(len(state.paint_frame.gradients)),
		overlay_nodes   = u64(len(state.paint_frame.overlay_nodes)),
		clip_nodes      = u64(len(state.paint_frame.clip_nodes)),
		polyline_points = u64(len(state.paint_frame.polyline_points)),
		layer_passes    = u64(len(state.paint_frame.layer_passes)),
		opaque_backdrop = state.paint_frame.opaque_backdrop,
	}
	if state.pixel_capture_out != nil {
		w_px := u32(max(math.round(viewport.x * pixel_density), 1))
		h_px := u32(max(math.round(viewport.y * pixel_density), 1))
		needed := int(w_px) * int(h_px) * 4
		resize(state.pixel_capture_out, needed)
		t_rast := time.tick_now()
		pix_ok := false
		if state.using_cpu_backend || state.headless {
			if state.cpu_surface.images.resolve == nil {
				state.cpu_surface.images = {&state.images, image_resolve_cpu}
			}
			pix_ok = cpu_backend_render_to_rgba(&state.cpu_surface, &state.paint_frame, &state.fonts, int(w_px), int(h_px), state.pixel_capture_out^[:])
		} else {
			when ODIN_OS == .Linux || ODIN_OS == .Windows {
				pix_ok = vk_backend_render_to_rgba(&state.vk_surface, &state.paint_frame, &state.fonts, state.pixel_capture_out^[:])
			}
		}
		state.frame_timings.gpu_submit_wait_us = f64(time.tick_since(t_rast)) / 1000.0
		state.pixel_capture_size = {w_px, h_px}
		state.pixel_capture_ok = pix_ok
		return pix_ok
	}
	stats, hash_us, raster_us, cpu_ok := cpu_backend_render_offscreen(
		&state.cpu_surface,
		&state.paint_frame,
		&state.fonts,
		state.painter_debug.force_uncached,
	)
	state.painter_stats = stats
	state.frame_timings.gpu_collect_us = hash_us
	state.frame_timings.gpu_submit_wait_us = raster_us
	return cpu_ok
}

@(private)
scratch_used_bytes :: proc(scratch: ^Frame_Scratch) -> (used: u64, blocks: u64) {
	blocks = u64(len(scratch.blocks))
	for block in scratch.blocks {
		used += u64(block.offset)
	}
	return
}

set_benchmark_viewport :: proc(size: [2]f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	state.benchmark_viewport = size
}

has_pending_redraw :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	return state != nil && (state.redraw_frames > 0 || state.frame_retry_at_ns != 0)
}

get_gpu_device_info :: proc(ctx: ^Context = nil) -> (driver_name: string, driver_info: string) {
	state := get_context_state(ctx)
	if state != nil && !state.using_cpu_backend {
		when ODIN_OS == .Linux || ODIN_OS == .Windows {
			return "vulkan", render.vk_device_name(&state.vk_surface.vk.shared.dev)
		}
	}
	return "cpu", "native"
}

get_gpu_preference :: proc(ctx: ^Context = nil) -> GPU_Preference {
	state := get_context_state(ctx)
	return state != nil ? state.gpu_preference : .CPU
}

get_web_renderer :: proc(ctx: ^Context = nil) -> Web_Renderer_Mode {
	state := get_context_state(ctx)
	return state != nil ? state.active_web_renderer : .Canvas
}

set_web_renderer :: proc(mode: Web_Renderer_Mode, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	when ODIN_OS == .JS {
		return web_switch_renderer(state, mode)
	} else {
		_ = mode
		return false
	}
}

get_fps :: proc(ctx: ^Context = nil) -> Frame_Rate {
	state := get_context_state(ctx)
	return state != nil ? state.fps : Frame_Mode.LowLatency
}

// Opt-in hint for the platform display refresh rate in Hz (e.g. 120.0 on Android).
// Pass 0 to restore the system default adaptive refresh rate.
set_preferred_refresh_rate :: proc(hz: f32, ctx: ^Context = nil) {
	_ = ctx
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
		android_set_preferred_refresh_rate(hz)
	}
}

// Hot-swap the active render backend (CPU SHM vs Vulkan iGPU/dGPU) on a live window.
set_gpu_preference :: proc(pref: GPU_Preference, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.headless || state.native_window == plat.INVALID_WINDOW {return false}
	if state.gpu_preference == pref {return true}

	// Shut down current backend cleanly before creating the replacement.
	if state.render_backend.shutdown != nil {
		state.render_backend.shutdown(state.render_backend.data)
	}
	if state.render_backend.data != &state.cpu_surface {
		cpu_backend_shutdown(&state.cpu_surface)
	}
	state.render_backend = {}

	started := false
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if pref != .CPU && state.platform_backend.create_dmabuf_presenter != nil {
			if dmabuf_pres, dmabuf_ok := state.platform_backend.create_dmabuf_presenter(state.platform_backend.data, state.native_window); dmabuf_ok {
				if init_vk_presenter_backend(&state.vk_surface, dmabuf_pres, pref, state.transparent_window, &state.images, state.allocator) {
					state.using_cpu_backend = false
					state.gpu_preference = pref
					state.render_backend = vk_render_backend(&state.vk_surface)
					started = true
				}
			}
		}
	} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
		if pref != .CPU {
			if init_vk_android_backend(&state.vk_surface, pref, state.transparent_window, &state.images, state.allocator) {
				state.using_cpu_backend = false
				state.gpu_preference = pref
				state.render_backend = vk_render_backend(&state.vk_surface)
				started = true
			}
		}
	} else when ODIN_OS == .Windows {
		if pref != .CPU {
			if init_vk_win32_dcomp_backend(&state.vk_surface, state.platform_backend.data, state.native_window, pref, state.transparent_window, &state.images, state.allocator) {
				state.using_cpu_backend = false
				state.gpu_preference = pref
				state.render_backend = vk_render_backend(&state.vk_surface)
				started = true
			}
		}
	}
	if !started {
		presenter, ok := state.platform_backend.create_presenter(state.platform_backend.data, state.native_window)
		if !ok || !init_cpu_presenter_backend(&state.cpu_surface, presenter, &state.images, state.allocator) {
			return false
		}
		state.using_cpu_backend = true
		state.gpu_preference = .CPU
		state.render_backend = cpu_render_backend(&state.cpu_surface)
	}
	state.redraw_frames = max(state.redraw_frames, 2)
	return started || pref == .CPU
}

get_internal_stats :: proc(ctx: ^Context = nil) -> Internal_Stats {
	state := get_context_state(ctx)
	if state == nil {return {}}
	completed := &state.layout.completed
	text_elems, text_lines, text_glyphs: u64
	for &elem in completed.elements {
		if elem.text == nil {continue}
		text_elems += 1
		text_lines += u64(len(elem.text.lines))
		for line in elem.text.lines {
			text_glyphs += u64(len(line.glyphs))
		}
	}
	f_used, f_blocks := scratch_used_bytes(completed.scratch)
	t_used, t_blocks := scratch_used_bytes(&state.text_scratch)
	es_used, _ := scratch_used_bytes(&state.element_states.prev.arena)
	return {
		timings              = state.is_frame_open ? state.prev_frame_timings : state.frame_timings,
		elements_total        = u64(max(len(completed.elements) - 1, 0)),
		element_stride_bytes  = size_of(Element),
		elements_buffer_bytes = u64(len(completed.elements)) * size_of(Element) + u64(len(completed.extras)) * size_of(Element_Extras),
		extras_count          = u64(len(completed.extras)),
		layout_roots          = u64(max(len(state.layout.roots) - 1, 0)),
		clips_count          = u64(max(len(completed.clips) - 1, 0)),
		layers_count         = u64(len(completed.layers)),
		id_map_entries       = u64(len(completed.indices)),
		element_states_count = u64(len(state.element_states.prev.entries)),
		frame_scratch_bytes  = f_used,
		frame_scratch_blocks = f_blocks,
		text_scratch_bytes   = t_used,
		text_scratch_blocks  = t_blocks,
		element_state_bytes  = es_used,
		text_elements        = text_elems,
		text_lines           = text_lines,
		text_glyphs          = text_glyphs,
		run_cache_entries    = u64(len(state.fonts.runs)),
		font                 = state.fonts.stats,
		paint_counts         = state.last_paint_counts,
		painter              = state.painter_stats,
	}
}


@(private)
window_handle :: proc(state: ^State) -> plat.Window_Handle {
	return state.native_window
}

@(private)
window_owner :: proc(state: ^State) -> ^State {
	return state.modal_parent != nil ? state.modal_parent : state.popup_parent
}

@(private)
on_window_thread :: proc(state: ^State) -> bool {
	return state.native_window != plat.INVALID_WINDOW ? sync.current_thread_id() == state.native_thread : true
}

@(private)
window_layout_metrics :: proc(state: ^State) -> ([2]f32, f32, bool) {
	if state.headless {
		vp := state.layout.viewport
		d := state.layout.pixel_density > 0 ? state.layout.pixel_density : f32(1)
		return vp, d, vp.x > 0 && vp.y > 0
	}
	if state.native_window == plat.INVALID_WINDOW {return {}, 1, false}
	when ODIN_OS == .JS {
		geometry := plat.web_window_geometry(&state.web_backend)
		return {f32(geometry.logical_w), f32(geometry.logical_h)}, geometry.scale, geometry.logical_w > 0 && geometry.logical_h > 0
	} else {
		geometry := state.platform_backend.window_geometry(state.platform_backend.data, state.native_window)
		return {f32(geometry.logical_w), f32(geometry.logical_h)}, geometry.scale, geometry.logical_w > 0 && geometry.logical_h > 0
	}
}
