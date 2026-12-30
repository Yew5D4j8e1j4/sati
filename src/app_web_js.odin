#+build js
package sati

import plat "platform"
import "core:mem"

// Web/WASM native initialization & requestAnimationFrame loop integration.

@(private)
init_native_web :: proc(
	state: ^State,
	title: cstring,
	width, height: i32,
	options: Window_Options,
) -> Error {
	if state == nil {return .Window_Create}
	title_str := title != nil ? string(title) : "Sati"
	if !plat.web_backend_init(&state.web_backend, title_str, width, height, state.allocator) {
		return .Window_Create
	}
	state.native_window = plat.WEB_MAIN_WINDOW
	state.native_transparent = .TRANSPARENT in options.window_flags
	state.interaction.input.window_focused = state.web_backend.focused
	state.fonts.text_backend = web_text_backend(&state.fonts)

	if !init_cpu_presenter_backend(
		&state.cpu_surface,
		plat.web_surface_presenter(&state.web_backend),
		&state.images,
		state.allocator,
	) {
		plat.web_backend_destroy(&state.web_backend)
		return .Renderer_Init
	}
	state.using_cpu_backend = true
	state.render_backend = cpu_render_backend(&state.cpu_surface)

	state.metrics = {
		system_theme  = state.web_backend.dark_mode ? .Dark : .Light,
		ui_scale      = 1.0,
		font_scale    = 1.0,
	}

	state.platform = {
		data = state,
		capabilities = proc(data: rawptr) -> Platform_Capabilities {
			st := cast(^State)data
			caps: Platform_Capabilities = {.Haptics, .Accessibility}
			if st != nil && st.web_backend.touch_capable {
				caps += {.Touch_Screen}
			}
			return caps
		},
		metrics = proc(data: rawptr) -> Platform_Metrics {
			st := cast(^State)data
			if st == nil {return {ui_scale = 1, font_scale = 1}}
			plat.web_refresh_metrics(&st.web_backend)
			return {
				system_theme = st.web_backend.dark_mode ? .Dark : .Light,
				ui_scale     = 1.0,
				font_scale   = 1.0,
			}
		},
		set_clipboard_text = proc(_: rawptr, text: string) -> bool {
			plat.web_clipboard_write(text)
			return true
		},
		get_clipboard_text = proc(_: rawptr, allocator: mem.Allocator) -> (string, bool) {
			return plat.web_clipboard_read(allocator)
		},
		open_url = proc(_: rawptr, url: string) -> bool {
			return plat.web_open_url(url)
		},
		trigger_haptic = proc(_: rawptr, kind: Haptic_Kind) -> bool {
			ms: i32 = 15
			switch kind {
			case .Tap:              ms = 12
			case .Selection_Tick:   ms = 8
			case .Text_Handle_Move: ms = 6
			case .Long_Press:       ms = 30
			case .Confirm:          ms = 22
			case .Reject:           ms = 40
			}
			return plat.web_trigger_haptic(ms)
		},
		text_bridge_sync = proc(st: ^State, snap: ^Text_Bridge_Snapshot) {
			if st == nil || snap == nil {return}
			b := snap.field_bounds_px
			d := st.layout.pixel_density > 0 ? st.layout.pixel_density : f32(1)
			plat.web_ime_sync(snap.active && snap.editable, b[0] / d, b[1] / d, b[2] / d, b[3] / d)
		},
		apply_output = proc(st: ^State) {
			if st == nil {return}
			plat.web_set_cursor(i32(st.cursors.applied))
		},
		shutdown = proc(data: rawptr) {
			st := cast(^State)data
			if st != nil {plat.web_backend_destroy(&st.web_backend)}
		},
	}

	plat.web_backend_set_frame_callback(&state.web_backend, web_on_animation_frame, state)
	return .None
}

@(private = "file")
web_on_animation_frame :: proc(user_data: rawptr, now_ms: f64) {
	state := cast(^State)user_data
	if state == nil || state.close_requested {return}
	state.frame_time_ns = u64(max(now_ms, 0) * 1_000_000.0)

	// Drain browser events from Web_Backend into Sati's interaction queue.
	drained := make([dynamic]plat.Event, 0, 32, context.temp_allocator)
	plat.queue_drain(&state.web_backend.events, &drained)
	for ev in drained {
		handle_platform_event(ev, state.ctx)
	}
	plat.web_backend_clear_owned_texts(&state.web_backend)
	if state.gamepad_enabled {
		_, _ = plat.gamepad_manager_poll(&state.gamepad_mgr, &state.gamepads)
	}

	if state.build_ui != nil {
		if prepare_frame(state) {
			if begin_frame(state.ctx) {
				state.build_ui(state.ctx)
				_ = end_frame(state.ctx)
			}
		}
	}
	if state.redraw_frames > 0 {
		plat.web_request_frame()
	}
}

@(private)
web_start_loop :: proc(state: ^State) {
	if state == nil {return}
	state.redraw_frames = max(state.redraw_frames, 1)
	plat.web_request_frame()
}
