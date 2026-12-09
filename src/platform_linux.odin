#+build linux
package sati

import "core:mem"
import "core:strings"
import SDL "../vendor/sdl3"

when ODIN_PLATFORM_SUBTARGET != .Android {
	@(private)
	linux_platform_capabilities :: proc() -> Platform_Capabilities {
		return {
			.Native_File_Dialog,
			.Native_Folder_Dialog,
			.System_Tray,
			.Primary_Selection,
			.Clipboard_MIME,
			.Popup_Windows,
		}
	}

	@(private)
	linux_set_primary_selection :: proc(_: rawptr, text: string) -> bool {
		if !SDL.IsMainThread() {return false}
		cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
		if err != nil {return false}
		defer delete(cstr, context.temp_allocator)
		return SDL.SetPrimarySelectionText(cstr)
	}

	@(private)
	linux_get_primary_selection :: proc(_: rawptr, allocator: mem.Allocator) -> (string, bool) {
		if !SDL.IsMainThread() {return "", false}
		raw := SDL.GetPrimarySelectionText()
		if raw == nil {return "", false}
		defer SDL.free(raw)
		text := string(cstring(raw))
		if text == "" {return "", true}
		cloned, err := strings.clone(text, allocator)
		return cloned, err == nil
	}

	@(private)
	linux_has_primary_selection :: proc(_: rawptr) -> bool {
		if !SDL.IsMainThread() {return false}
		return SDL.HasPrimarySelectionText()
	}

	open_popup_window :: proc(
		parent: ^Context,
		offset: [2]i32,
		size: [2]i32,
		build_ui: proc(ctx: ^Context),
		tooltip := false,
		ctx: ^Context = nil,
	) -> Error {
		parent_state := window_state(parent)
		if parent_state == nil || build_ui == nil {return .Invalid_Options}
		if size.x <= 0 || size.y <= 0 {return .Invalid_Options}
		opts := DEFAULT_WINDOW
		opts.window_flags = {.HIGH_PIXEL_DENSITY, .TRANSPARENT}
		if tooltip {
			opts.window_flags += {.TOOLTIP}
		} else {
			opts.window_flags += {.POPUP_MENU}
		}
		return init_context(
			nil,
			size.x,
			size.y,
			false,
			{},
			opts,
			build_ui,
			ctx,
			parent_window = parent_state.platform_window,
			popup_offset = offset,
		)
	}
}
