package sati

import "base:runtime"
import "core:c"
import "core:math"
import "core:strings"
import SDL "../vendor/sdl3"

@(private)
platform_ui_scale :: proc(window: ^SDL.Window) -> f32 {
	when ODIN_PLATFORM_SUBTARGET == .Android {
		// Android reports window and pointer coordinates in pixels. Use density-independent UI units.
		if window != nil {
			scale := SDL.GetDisplayContentScale(SDL.GetDisplayForWindow(window))
			if scale > 0 && !math.is_inf(scale) {return scale}
		}
	}
	return 1
}

@(private)
platform_layout_metrics :: proc(window: ^SDL.Window) -> (size: [2]f32, pixel_density: f32, ok: bool) {
	width, height: c.int
	if !SDL.GetWindowSize(window, &width, &height) {return {}, 0, false}
	ui_scale := platform_ui_scale(window)
	pixel_density = SDL.GetWindowPixelDensity(window)
	if !(pixel_density > 0) || math.is_inf(pixel_density) {pixel_density = 1}
	return [2]f32{f32(width), f32(height)} / ui_scale, pixel_density * ui_scale, true
}

@(private)
Platform_Cursors :: struct {
	handles:     [Cursor_Kind]^SDL.Cursor,
	applied:     Cursor_Kind,
	has_applied: bool,
}

@(private)
Platform_Text_Input :: struct {
	active: bool,
	area:   SDL.Rect,
	cursor: c.int,
	owner:  Element_ID,
}
@(private)
platform_cursors_destroy :: proc(cursors: ^Platform_Cursors) {
	for &handle in cursors.handles {
		if handle != nil {
			SDL.DestroyCursor(handle)
			handle = nil
		}
	}
	cursors.applied = .Default
	cursors.has_applied = false
}

@(private)
sdl_system_cursor :: proc(cursor: Cursor_Kind) -> SDL.SystemCursor {
	switch cursor {
	case .Default:           return .DEFAULT
	case .Pointer:           return .POINTER
	case .Text:              return .TEXT
	case .Resize_Horizontal: return .EW_RESIZE
	case .Resize_Vertical:   return .NS_RESIZE
	// SDL 3.4.20 lacks SDL_SYSTEM_CURSOR_GRAB/GRABBING (added in SDL 3.6.0);
	// fall back to DEFAULT rather than the misleading 4-way MOVE cursor.
	case .Grab, .Grabbing:   return .DEFAULT
	case .Not_Allowed:       return .NOT_ALLOWED
	}
	return .DEFAULT
}
@(private)
platform_apply_output :: proc(state: ^State) {
	if state == nil || state.headless || state.platform_window == nil {return}
	desired := state.platform_output.cursor
	if !state.cursors.has_applied || state.cursors.applied != desired {
		handle := state.cursors.handles[desired]
		if handle == nil {
			handle = SDL.CreateSystemCursor(sdl_system_cursor(desired))
			if handle != nil {state.cursors.handles[desired] = handle}
		}
		if handle != nil && SDL.SetCursor(handle) {
			state.cursors.applied = desired
			state.cursors.has_applied = true
		}
	}

	desired_input := state.platform_output.text_input
	if desired_input.active {
		if !state.text_input_platform.active {
			if SDL.StartTextInput(state.platform_window) {
				state.text_input_platform.active = true
			}
		} else if desired_input.owner != state.text_input_platform.owner {
			_ = SDL.ClearComposition(state.platform_window)
		}
		if state.text_input_platform.active {
			state.text_input_platform.owner = desired_input.owner
			scale := platform_ui_scale(state.platform_window)
			rect := SDL.Rect{
				x = c.int(math.floor(desired_input.bounds.x * scale)),
				y = c.int(math.floor(desired_input.bounds.y * scale)),
				w = max(c.int(math.ceil(desired_input.bounds.width * scale)), 1),
				h = max(c.int(math.ceil(desired_input.bounds.height * scale)), 1),
			}
			cursor := c.int(math.round(desired_input.cursor_x * scale))
			if rect != state.text_input_platform.area || cursor != state.text_input_platform.cursor {
				_ = SDL.SetTextInputArea(state.platform_window, &rect, cursor)
				state.text_input_platform.area = rect
				state.text_input_platform.cursor = cursor
			}
		}
	} else if state.text_input_platform.active {
		_ = SDL.StopTextInput(state.platform_window)
		state.text_input_platform = {}
	}

	want_hit_test := state.layout.completed.has_window_hit_regions
	if want_hit_test != state.hit_test_installed {
		if SDL.SetWindowHitTest(
			state.platform_window,
			want_hit_test ? sdl_window_hit_test : nil,
			want_hit_test ? state : nil,
		) {
			state.hit_test_installed = want_hit_test
		}
	}
}

@(private)
sdl_window_hit_test :: proc "c" (_: ^SDL.Window, area: ^SDL.Point, data: rawptr) -> SDL.HitTestResult {
	context = runtime.default_context()
	state := cast(^State)data
	if state == nil || area == nil {return .NORMAL}
	switch hit_test_window_region(state, {f32(area.x), f32(area.y)}) {
	case .Normal:              return .NORMAL
	case .Draggable:           return .DRAGGABLE
	case .Resize_Top_Left:     return .RESIZE_TOPLEFT
	case .Resize_Top:          return .RESIZE_TOP
	case .Resize_Top_Right:    return .RESIZE_TOPRIGHT
	case .Resize_Right:        return .RESIZE_RIGHT
	case .Resize_Bottom_Right: return .RESIZE_BOTTOMRIGHT
	case .Resize_Bottom:       return .RESIZE_BOTTOM
	case .Resize_Bottom_Left:  return .RESIZE_BOTTOMLEFT
	case .Resize_Left:         return .RESIZE_LEFT
	}
	return .NORMAL
}

@(private)
sdl_scancode_to_key :: proc(scancode: SDL.Scancode) -> Key {
	#partial switch scancode {
	case .A:            return .A
	case .B:            return .B
	case .C:            return .C
	case .D:            return .D
	case .E:            return .E
	case .F:            return .F
	case .G:            return .G
	case .H:            return .H
	case .I:            return .I
	case .J:            return .J
	case .K:            return .K
	case .L:            return .L
	case .M:            return .M
	case .N:            return .N
	case .O:            return .O
	case .P:            return .P
	case .Q:            return .Q
	case .R:            return .R
	case .S:            return .S
	case .T:            return .T
	case .U:            return .U
	case .V:            return .V
	case .W:            return .W
	case .X:            return .X
	case .Y:            return .Y
	case .Z:            return .Z
	case ._0:           return .Num_0
	case ._1:           return .Num_1
	case ._2:           return .Num_2
	case ._3:           return .Num_3
	case ._4:           return .Num_4
	case ._5:           return .Num_5
	case ._6:           return .Num_6
	case ._7:           return .Num_7
	case ._8:           return .Num_8
	case ._9:           return .Num_9
	case .F1:           return .F1
	case .F2:           return .F2
	case .F3:           return .F3
	case .F4:           return .F4
	case .F5:           return .F5
	case .F6:           return .F6
	case .F7:           return .F7
	case .F8:           return .F8
	case .F9:           return .F9
	case .F10:          return .F10
	case .F11:          return .F11
	case .F12:          return .F12
	case .RETURN:       return .Enter
	case .KP_ENTER:     return .Keypad_Enter
	case .ESCAPE:       return .Escape
	case .BACKSPACE:    return .Backspace
	case .TAB:          return .Tab
	case .SPACE:        return .Space
	case .DELETE:       return .Delete
	case .INSERT:       return .Insert
	case .LEFT:         return .Left
	case .RIGHT:        return .Right
	case .UP:           return .Up
	case .DOWN:         return .Down
	case .HOME:         return .Home
	case .END:          return .End
	case .PAGEUP:       return .Page_Up
	case .PAGEDOWN:     return .Page_Down
	case .MINUS:        return .Minus
	case .EQUALS:       return .Equal
	case .LEFTBRACKET:  return .Left_Bracket
	case .RIGHTBRACKET: return .Right_Bracket
	case .BACKSLASH:    return .Backslash
	case .SEMICOLON:    return .Semicolon
	case .APOSTROPHE:   return .Apostrophe
	case .GRAVE:        return .Grave
	case .COMMA:        return .Comma
	case .PERIOD:       return .Period
	case .SLASH:        return .Slash
	}
	return .None
}

@(private)
sdl_keymod_to_modifiers :: proc(mod: SDL.Keymod) -> Modifiers {
	result: Modifiers
	if (mod & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {result += {.Shift}}
	if (mod & SDL.KMOD_CTRL)  != SDL.KMOD_NONE {result += {.Ctrl}}
	if (mod & SDL.KMOD_ALT)   != SDL.KMOD_NONE {result += {.Alt}}
	if (mod & SDL.KMOD_GUI)   != SDL.KMOD_NONE {result += {.Super}}
	return result
}

@(private)
sdl_button_to_mouse_button :: proc(button: u8) -> (Mouse_Button, bool) {
	switch button {
	case SDL.BUTTON_LEFT:   return .Left, true
	case SDL.BUTTON_MIDDLE: return .Middle, true
	case SDL.BUTTON_RIGHT:  return .Right, true
	case SDL.BUTTON_X1:     return .X1, true
	case SDL.BUTTON_X2:     return .X2, true
	}
	return .Left, false
}

@(private)
route_window_event :: proc(event: ^SDL.Event) {
	if frame_wake_event != 0 &&
	   u32(event.type) == frame_wake_event &&
	   event.user.data1 == &frame_wake_event {
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested && state.window_id == event.user.windowID {
				handle_event(event, state.ctx)
				return
			}
		}
		return
	}
	#partial switch event.type {
	case .QUIT:
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested {handle_event(event, state.ctx)}
		}
		return
	}
	window := SDL.GetWindowFromEvent(event^)
	if window == nil {return}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.platform_window == window {
			if !state.close_requested {handle_event(event, state.ctx)}
			return
		}
	}
}

handle_event :: proc(event: ^SDL.Event, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil ||
	   state.is_frame_open ||
	   state.is_frame_prepared ||
	   event == nil ||
	   !state.headless && !SDL.IsMainThread() {
		log_error(
			"Sati: cannot feed event",
			"missing event or context, or a frame is prepared or open",
			"feed events between frames",
		)
		return
	}
	if !state.headless &&
	   frame_wake_event != 0 &&
	   u32(event.type) == frame_wake_event &&
	   event.user.data1 == &frame_wake_event {
		if event.user.windowID == state.window_id {state.redraw_frames = max(state.redraw_frames, 1)}
		return
	}
	if !state.headless &&
	   event.type >= .WINDOW_FIRST &&
	   event.type <= .WINDOW_LAST &&
	   event.window.windowID == state.window_id {
		request_frame(ctx)
		pointer := &state.interaction.input.pointer
		if event.type == .WINDOW_MOUSE_LEAVE && !pointer.down {
			pointer.position = {-1, -1}
		} else if event.type == .WINDOW_MOUSE_ENTER && SDL.GetMouseFocus() == state.platform_window {
			_ = SDL.GetMouseState(&pointer.position.x, &pointer.position.y)
			pointer.position /= platform_ui_scale(state.platform_window)
		} else if event.type == .WINDOW_MINIMIZED && pointer.down {
			pointer.down = false
			_ = SDL.CaptureMouse(false)
		}
	}
	if !state.headless && event.type != .QUIT {
		window_id: SDL.WindowID
		#partial switch event.type {
		case .KEY_DOWN, .KEY_UP:
			window_id = event.key.windowID
		case .TEXT_INPUT:
			window_id = event.text.windowID
		case .TEXT_EDITING:
			window_id = event.edit.windowID
		case .MOUSE_MOTION:
			window_id = event.motion.windowID
		case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
			window_id = event.button.windowID
		case .MOUSE_WHEEL:
			window_id = event.wheel.windowID
		case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
			window_id = event.drop.windowID
		case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_MINIMIZED, .WINDOW_CLOSE_REQUESTED:
			window_id = event.window.windowID
		case:
			return
		}
		if window_id != state.window_id {return}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		state.close_requested = true

	case .KEY_DOWN:
		key := sdl_scancode_to_key(event.key.scancode)
		if key == .None {return}
		input_push(&state.interaction, {
			kind      = .Key_Down,
			key       = key,
			modifiers = sdl_keymod_to_modifiers(event.key.mod),
			repeat    = event.key.repeat,
		})

	case .KEY_UP:
		key := sdl_scancode_to_key(event.key.scancode)
		if activation_key(key) != .None {
			input_push(&state.interaction, {kind = .Key_Up, key = key})
		}

	case .TEXT_INPUT:
		if event.text.text != nil {
			input_push_text(&state.interaction, string(event.text.text))
		}

	case .TEXT_EDITING:
		preedit := event.edit.text != nil ? string(event.edit.text) : ""
		input_push_text_edit(&state.interaction, preedit, event.edit.start, event.edit.length)

	case .MOUSE_MOTION:
		if event.motion.which == SDL.TOUCH_MOUSEID {return}
		state.interaction.input.pointer.position = [2]f32{event.motion.x, event.motion.y} / platform_ui_scale(state.platform_window)
		input_push(&state.interaction, {
			kind     = .Pointer_Move,
			position = state.interaction.input.pointer.position,
		})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		if event.button.which == SDL.TOUCH_MOUSEID {return}
		btn, valid := sdl_button_to_mouse_button(event.button.button)
		if !valid {return}
		state.interaction.input.pointer.position = [2]f32{event.button.x, event.button.y} / platform_ui_scale(state.platform_window)
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up
		if btn == .Left {
			state.interaction.input.pointer.down = kind == .Pointer_Down
			if !state.headless {
				_ = SDL.CaptureMouse(kind == .Pointer_Down)
			}
		}
		input_push(&state.interaction, {
			kind        = kind,
			position    = state.interaction.input.pointer.position,
			button      = btn,
			modifiers   = sdl_keymod_to_modifiers(SDL.GetModState()),
			click_count = event.button.clicks,
		})

	case .MOUSE_WHEEL:
		if event.wheel.which == SDL.TOUCH_MOUSEID {return}
		direction: f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := [2]f32{event.wheel.x, event.wheel.y} * direction
		if delta != {} {
			input_push(&state.interaction, {
				kind        = .Wheel,
				wheel_delta = delta,
				position    = [2]f32{event.wheel.mouse_x, event.wheel.mouse_y} / platform_ui_scale(state.platform_window),
			})
		}

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_MINIMIZED:
		if event.type == .WINDOW_FOCUS_LOST || event.type == .WINDOW_MINIMIZED {
			state.interaction.input.pointer.down = false
			if !state.headless {
				_ = SDL.CaptureMouse(false)
			}
		}
		input_push(&state.interaction, {
			kind    = .Window_Focus,
			focused = event.type == .WINDOW_FOCUS_GAINED,
		})

	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		kind: External_Drop_Kind
		#partial switch event.type {
		case .DROP_BEGIN:    kind = .Begin
		case .DROP_POSITION: kind = .Position
		case .DROP_FILE:     kind = .File
		case .DROP_TEXT:     kind = .Text
		case .DROP_COMPLETE: kind = .Complete
		}
		data := event.drop.data != nil ? string(event.drop.data) : ""
		position := [2]f32{event.drop.x, event.drop.y} / platform_ui_scale(state.platform_window)
		input_push_external_drop(&state.interaction, kind, position, data)
	}
}

set_clipboard_text :: proc(text: string, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state != nil && state.headless {
		if state.headless_clipboard != "" {
			delete(state.headless_clipboard, state.allocator)
			state.headless_clipboard = ""
		}
		if text == "" {return true}
		cloned, err := strings.clone(text, state.allocator)
		if err != nil {return false}
		state.headless_clipboard = cloned
		return true
	}
	if !SDL.IsMainThread() {return false}
	cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
	if err != nil {return false}
	defer delete(cstr, context.temp_allocator)
	return SDL.SetClipboardText(cstr)
}

get_clipboard_text :: proc(allocator := context.allocator, ctx: ^Context = nil) -> (string, bool) {
	state := get_context_state(ctx)
	if state != nil && state.headless {
		if state.headless_clipboard == "" {return "", true}
		cloned, err := strings.clone(state.headless_clipboard, allocator)
		return cloned, err == nil
	}
	if !SDL.IsMainThread() {return "", false}
	raw := SDL.GetClipboardText()
	if raw == nil {return "", false}
	defer SDL.free(raw)
	text := string(cstring(raw))
	if text == "" {return "", true}
	cloned, err := strings.clone(text, allocator)
	return cloned, err == nil
}
