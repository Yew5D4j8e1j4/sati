#+build windows
package sati

import plat "platform"
import "core:mem"
import "core:os"
import "core:sync"
import win32 "core:sys/windows"

@(private)
init_native_win32 :: proc(
	state: ^State,
	title: cstring,
	width, height: i32,
	options: Window_Options,
	owner: ^State,
	popup: bool,
	offset: [2]i32,
) -> Error {
	if width < 0 || height < 0 {return .Invalid_Options}
	backend: plat.Backend
	if native_windows != nil {
		if !on_window_thread(native_windows) {return .Invalid_Options}
		backend = native_windows.platform_backend
	} else {
		wb, ok := plat.win32_backend_init(state.allocator)
		if !ok {return .Window_Create}
		backend = plat.win32_backend(wb)
		if backend.set_modal_frame_hook != nil {
			backend.set_modal_frame_hook(backend.data, run_modal_frame_once, nil)
		}
	}

	desc := plat.Window_Desc{
		title  = title != nil ? string(title) : "Sati",
		app_id = options.app_id,
		width  = width > 0 ? width : 900,
		height = height > 0 ? height : 600,
	}
	if .TRANSPARENT in options.window_flags {desc.flags += {.Transparent}}
	if .HIDDEN in options.window_flags {desc.flags += {.Hidden}}
	if .BORDERLESS in options.window_flags {desc.flags += {.Borderless}}
	if .RESIZABLE in options.window_flags {desc.flags += {.Resizable}}
	if owner != nil {desc.parent = owner.native_window; desc.role = .Dialog}
	if popup {
		desc.role = .TOOLTIP in options.window_flags ? .Tooltip : .Popup
		desc.popup_anchor = {offset.x, offset.y - 1, 1, 1}
	}

	handle, ok := backend.create_window(backend.data, desc)
	if !ok {
		if native_windows == nil {backend.shutdown(backend.data)}
		return .Window_Create
	}

	state.platform_backend = backend
	state.native_window = handle
	plat.win32_set_move_hit_test(backend.data, handle, state, proc(user: rawptr, position: [2]f32) -> bool {
		return hit_test_window_region(cast(^State)user, position) == .Draggable
	})
	state.native_thread = sync.current_thread_id()
	state.native_hidden = .Hidden in desc.flags
	state.native_transparent = .Transparent in desc.flags
	state.show_on_first_frame = !state.native_hidden
	state.images.loader.wake_fn = image_loader_wake_state
	state.images.loader.wake_data = state
	state.fonts.text_backend = win32_text_backend(&state.fonts)
	bm := backend.metrics(backend.data)
	state.metrics.ui_scale = bm.ui_scale > 0 ? bm.ui_scale : 1
	state.metrics.font_scale = bm.font_scale > 0 ? bm.font_scale : 1
	state.metrics.system_theme = Theme_Mode(bm.system_theme)
	native_context_count += 1

	state.platform = {
		data = state,
		capabilities = proc(data: rawptr) -> Platform_Capabilities {
			b := &(cast(^State)data).platform_backend
			return b.capabilities(b.data)
		},
		apply_output = native_win32_apply_output,
		set_clipboard_text = proc(data: rawptr, text: string) -> bool {
			b := &(cast(^State)data).platform_backend
			return b.clipboard_set_text(b.data, .Clipboard, text)
		},
		get_clipboard_text = proc(data: rawptr, allocator: mem.Allocator) -> (string, bool) {
			b := &(cast(^State)data).platform_backend
			return b.clipboard_get_text(b.data, .Clipboard, allocator)
		},
		has_clipboard_text = proc(data: rawptr) -> bool {
			b := &(cast(^State)data).platform_backend
			return b.clipboard_has_text(b.data, .Clipboard)
		},
		set_clipboard_data = proc(data: rawptr, mime: []string, provide: Clipboard_Provide_Proc, user: rawptr) -> bool {
			b := &(cast(^State)data).platform_backend
			return b.clipboard_set(b.data, .Clipboard, mime, provide, user)
		},
		get_clipboard_data = proc(data: rawptr, mime: string, allocator: mem.Allocator) -> ([]u8, bool) {
			b := &(cast(^State)data).platform_backend
			return b.clipboard_get(b.data, .Clipboard, mime, allocator)
		},
		file_read_all = proc(_: rawptr, path: string, allocator: mem.Allocator) -> ([]u8, bool) {
			bytes, err := os.read_entire_file(path, allocator)
			return bytes, err == nil
		},
		file_write_all = proc(_: rawptr, path: string, bytes: []u8) -> bool {
			return os.write_entire_file(path, bytes) == nil
		},
		show_file_dialog  = win32_show_file_dialog,
		show_alert        = win32_show_alert,
		show_color_picker = win32_show_color_picker,
		show_popup_menu   = win32_show_popup_menu,
		tray_create         = win32_tray_create,
		tray_sync           = win32_tray_sync,
		tray_destroy        = win32_tray_destroy,
		open_url            = win32_open_url,
		start_external_drag = win32_start_external_drag,
		set_external_drop_enabled = proc(state: ^State, enabled: bool) -> bool {
			return plat.win32_set_external_drop_enabled(state.platform_backend.data, state.native_window, enabled)
		},
	}
	return .None
}

@(private)
win32_start_external_drag :: proc(state: ^State, req: External_Drag_Request) -> bool {
	if state == nil || !on_window_thread(state) {return false}
	offers := make([dynamic]plat.External_Drag_Offer, 0, max(len(req.offers), 1), context.temp_allocator)
	requested := req.offers
	single := [1]External_Drag_Offer{{mime_type = req.mime_type, payload = req.payload}}
	if len(requested) == 0 && req.mime_type != "" {requested = single[:]}
	for offer in requested {
		if offer.mime_type == "" {continue}
		payload := offer.payload
		if len(payload) == 0 && req.provide_cb != nil {
			provided, ok := req.provide_cb(offer.mime_type, req.provide_user_data, context.temp_allocator)
			if !ok {continue}
			payload = provided
		}
		if len(payload) > 0 {append(&offers, {mime_type = offer.mime_type, payload = payload})}
	}
	if len(offers) == 0 {return false}
	state.external_drag_result_ready = false
	set_external_drag_state(state, .Active, .None, "")
	result := plat.win32_do_drag_drop(state.platform_backend.data, state.native_window, offers[:], req.actions,
		req.icon_rgba, {req.icon_w, req.icon_h}, req.icon_scale, req.hotspot)
	set_external_drag_state(state, result.status, result.action, result.accepted_mime, emit_result = true)
	request_frame(state.ctx)
	return true
}

@(private)
win32_open_url :: proc(_: rawptr, url: string) -> bool {
	if len(url) == 0 {return false}
	verb := win32.utf8_to_wstring("open", context.temp_allocator)
	target := win32.utf8_to_wstring(url, context.temp_allocator)
	res := win32.ShellExecuteW(nil, verb, target, nil, nil, win32.SW_SHOWNORMAL)
	return uintptr(res) > 32
}

@(private)
native_win32_apply_output :: proc(state: ^State) {
	b := &state.platform_backend
	desired := state.platform_output
	input := desired.text_input
	output := plat.Output{
		cursor          = desired.cursor,
		capture_pointer = desired.capture_pointer,
		text_input      = {
			active            = input.active,
			x                 = input.bounds.x,
			y                 = input.bounds.y,
			w                 = input.bounds.width,
			h                 = input.bounds.height,
			cursor_x          = input.cursor_x,
			input_kind        = input.input_kind,
			capitalization    = input.capitalization,
			autocorrect       = input.autocorrect,
			multiline         = input.multiline,
			return_key        = input.return_key,
			clear_composition = desired.clear_composition,
		},
	}
	if desired.custom_cursor != 0 {
		if slot, ok := custom_cursor_slot(&state.cursors, desired.custom_cursor); ok && len(slot.frames) > 0 {
			frame := slot.frames[0]
			output.custom_cursor = {
				pixels = frame.rgba,
				width  = frame.width,
				height = frame.height,
				hot_x  = slot.hot_x,
				hot_y  = slot.hot_y,
				active = true,
			}
		}
	}
	b.apply_output(b.data, state.native_window, &output)
}
