#+build linux:android
package sati

import plat "platform"
import "core:mem"
import "core:os"
import "core:sync"

when ODIN_PLATFORM_SUBTARGET == .Android {

@(private)
init_native_android :: proc(
	state: ^State,
	title: cstring,
	width, height: i32,
	options: Window_Options,
	owner: ^State,
	popup: bool,
	popup_anchor: [4]i32,
	popup_placement: plat.Popup_Placement,
) -> Error {
	_ = owner; _ = popup; _ = popup_anchor; _ = popup_placement
	if width < 0 || height < 0 {return .Invalid_Options}

	backend: plat.Backend
	if native_windows != nil {
		if !on_window_thread(native_windows) {return .Invalid_Options}
		backend = native_windows.platform_backend
	} else {
		ok: bool
		backend, ok = plat.android_backend(state.allocator)
		if !ok {return .Window_Create}
	}

	desc := plat.Window_Desc{
		title  = title != nil ? string(title) : "Sati",
		app_id = options.app_id,
		width  = width > 0 ? width : 400,
		height = height > 0 ? height : 800,
	}
	handle, ok := backend.create_window(backend.data, desc)
	if !ok {
		if native_windows == nil {backend.shutdown(backend.data)}
		return .Window_Create
	}

	state.platform_backend = backend
	state.native_window = handle
	state.native_thread = sync.current_thread_id()
	state.show_on_first_frame = true
	state.images.loader.wake_fn = image_loader_wake_state
	state.images.loader.wake_data = state
	state.fonts.text_backend = hb_ft_text_backend(&state.fonts)

	initial_metrics := backend.metrics(backend.data)
	switch initial_metrics.system_theme {
	case .Dark:        state.metrics.system_theme = .Dark
	case .Light:       state.metrics.system_theme = .Light
	case .Unspecified: state.metrics.system_theme = .System
	}
	state.metrics.ui_scale = initial_metrics.ui_scale > 0 ? initial_metrics.ui_scale : 1
	state.metrics.font_scale = initial_metrics.font_scale > 0 ? initial_metrics.font_scale : 1
	state.metrics.is_tablet = initial_metrics.is_tablet

	android_platform_init(state)
	native_context_count += 1

	state.platform = {
		data = state,
		capabilities = proc(_: rawptr) -> Platform_Capabilities {
			return android_platform_capabilities()
		},
		apply_output = proc(state: ^State) {
			if state != nil {
				android_set_pointer_icon(state.platform_output.cursor)
			}
		},
		drain_async = android_sync_text_preferences,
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
		file_read_all = proc(_: rawptr, path: string, allocator: mem.Allocator) -> ([]u8, bool) {
			bytes, err := os.read_entire_file(path, allocator)
			return bytes, err == nil
		},
		file_write_all = proc(_: rawptr, path: string, bytes: []u8) -> bool {
			return os.write_entire_file(path, bytes) == nil
		},
		text_bridge_sync      = android_text_bridge_sync,
		text_bridge_edit_menu = android_text_bridge_edit_menu,
		set_back_intercept    = android_set_back_intercept,
		trigger_haptic        = android_trigger_haptic,
		show_file_dialog      = android_show_file_dialog,
		show_alert            = android_show_alert,
		show_popup_menu       = android_show_popup_menu,
		open_url              = android_open_url,
	}
	return .None
}

} // when ODIN_PLATFORM_SUBTARGET == .Android
