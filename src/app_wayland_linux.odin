#+build linux
package sati

import plat "platform"
import "core:mem"
import "core:os"
import "core:sync"

when ODIN_PLATFORM_SUBTARGET != .Android {
	@(private)
	init_native_wayland :: proc(
		state: ^State,
		title: cstring,
		width, height: i32,
		options: Window_Options,
		owner: ^State,
		popup: bool,
		popup_anchor: [4]i32,
		popup_placement: plat.Popup_Placement,
	) -> Error {
		if width < 0 || height < 0 {return .Invalid_Options}
		backend: plat.Backend
		if native_windows != nil {
			if !on_window_thread(native_windows) {return .Invalid_Options}
			backend = native_windows.platform_backend
		} else {
			wayland, connected := plat.wayland_backend_init(state.allocator)
			if !connected {return .Window_Create}
			backend = plat.wayland_backend(wayland)
		}
		desc := plat.Window_Desc{
			title = title != nil ? string(title) : "Sati",
			app_id = options.app_id,
			width = width > 0 ? width : 900,
			height = height > 0 ? height : 600,
		}
		if .TRANSPARENT in options.window_flags {desc.flags += {.Transparent}}
		if .HIDDEN in options.window_flags {desc.flags += {.Hidden}}
		if .BORDERLESS in options.window_flags {desc.flags += {.Borderless}}
		if .RESIZABLE in options.window_flags {desc.flags += {.Resizable}}
		if owner != nil {desc.parent = owner.native_window; desc.role = .Dialog}
		if popup {
			desc.role = .TOOLTIP in options.window_flags ? .Tooltip : .Popup
			desc.popup_anchor = {popup_anchor[0], popup_anchor[1], max(popup_anchor[2], i32(1)), max(popup_anchor[3], i32(1))}
			desc.popup_placement = popup_placement
		}
		handle, ok := backend.create_window(backend.data, desc)
		if !ok {
			if native_windows == nil {backend.shutdown(backend.data)}
			return .Window_Create
		}
		state.platform_backend = backend
		state.native_window = handle
		state.native_thread = sync.current_thread_id()
		state.native_hidden = .Hidden in desc.flags
		state.native_transparent = .Transparent in desc.flags
		state.show_on_first_frame = !state.native_hidden
		state.images.loader.wake_fn = image_loader_wake_state
		state.images.loader.wake_data = state
		state.fonts.text_backend = hb_ft_text_backend(&state.fonts)
		state.metrics.ui_scale = 1
		state.metrics.font_scale = 1
		state.metrics.system_theme = .Dark
		native_context_count += 1
		state.platform = {
			data = state,
			capabilities = proc(data: rawptr) -> Platform_Capabilities {
				b := &(cast(^State)data).platform_backend
				return b.capabilities(b.data)
			},
			apply_output = native_wayland_apply_output,
			drain_async = portal_theme_watcher_drain,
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
			set_primary_selection = proc(data: rawptr, text: string) -> bool {
				b := &(cast(^State)data).platform_backend
				return b.clipboard_set_text(b.data, .Primary, text)
			},
			get_primary_selection = proc(data: rawptr, allocator: mem.Allocator) -> (string, bool) {
				b := &(cast(^State)data).platform_backend
				return b.clipboard_get_text(b.data, .Primary, allocator)
			},
			has_primary_selection = proc(data: rawptr) -> bool {
				b := &(cast(^State)data).platform_backend
				return b.clipboard_has_text(b.data, .Primary)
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
			show_file_dialog = portal_show_file_dialog,
			show_color_picker = portal_show_color_picker,
			tray_create = portal_tray_create,
			tray_sync = portal_tray_sync,
			tray_destroy = portal_tray_destroy,
			open_url = portal_open_uri,
			start_external_drag = linux_start_external_drag,
			set_external_drop_enabled = proc(state: ^State, enabled: bool) -> bool {
				return plat.wayland_set_external_drop_enabled(state.platform_backend.data, state.native_window, enabled)
			},
		}
		wayland_dnd_init(state)
		portal_theme_watcher_start(state)
		return .None
	}

	@(private)
	native_wayland_apply_output :: proc(state: ^State) {
		b := &state.platform_backend
		desired := state.platform_output
		input := desired.text_input
		output := plat.Output{
			cursor = desired.cursor,
			capture_pointer = desired.capture_pointer,
			text_input = {
				active = input.active,
				x = input.bounds.x,
				y = input.bounds.y,
				w = input.bounds.width,
				h = input.bounds.height,
				cursor_x = input.cursor_x,
				input_kind = input.input_kind,
				capitalization = input.capitalization,
				autocorrect = input.autocorrect,
				multiline = input.multiline,
				return_key = input.return_key,
				clear_composition = desired.clear_composition,
				owner = input.owner.id,
				surrounding = input.surrounding,
				has_surrounding = input.has_surrounding,
				cursor = input.cursor,
				anchor = input.anchor,
				ime_changed_text = input.ime_changed_text,
			},
		}
		if desired.custom_cursor != 0 {
			if slot, ok := custom_cursor_slot(&state.cursors, desired.custom_cursor); ok && len(slot.frames) > 0 {
				frame := slot.frames[0]
				if len(slot.frames) > 1 {
					total_ms: u64
					for f in slot.frames {total_ms += u64(max(f.duration_ms, u32(16)))}
					if total_ms > 0 {
						t_ms := (state.frame_time_ns / 1_000_000) % total_ms
						acc: u64
						for f in slot.frames {
							acc += u64(max(f.duration_ms, u32(16)))
							if t_ms < acc {frame = f; break}
						}
					}
				}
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
}
