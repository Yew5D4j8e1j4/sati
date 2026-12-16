package platform

import "base:runtime"
import "core:c"
import "core:mem"
import "core:strings"
import SDL "../../vendor/sdl3"

// SDL3 CPU window presenter: uses native Wayland wl_shm ring on Linux Wayland
// (zero swapchain, zero vkDeviceWaitIdle) and falls back to SDL window surfaces
// on X11, Windows, macOS, and Android.
SDL_CPU_Presenter :: struct {
	allocator:    mem.Allocator,
	window:       ^SDL.Window,
	wayland_ext:  rawptr, // ^External_Surface on Linux Wayland
	pending_slot: int,
	sdl_scratch:  [dynamic]u32,
	sdl_w, sdl_h: int,
	revealed:     bool,
}

sdl_cpu_presenter_create :: proc(window: ^SDL.Window, transparent: bool, allocator: mem.Allocator) -> (Surface_Presenter, bool) {
	if window == nil {return {}, false}
	p, err := new(SDL_CPU_Presenter, allocator)
	if err != nil {return {}, false}
	p.allocator = allocator
	p.window = window
	p.pending_slot = -1
	p.sdl_scratch.allocator = allocator

	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		driver := SDL.GetCurrentVideoDriver()
		if driver != nil && string(driver) == "wayland" {
			props := SDL.GetWindowProperties(window)
			if props != 0 {
				display := SDL.GetPointerProperty(props, SDL.PROP_WINDOW_WAYLAND_DISPLAY_POINTER, nil)
				surface := SDL.GetPointerProperty(props, SDL.PROP_WINDOW_WAYLAND_SURFACE_POINTER, nil)
				if display != nil && surface != nil {
					if ext, ok := attach_external(display, surface, transparent, allocator); ok {
						p.wayland_ext = ext
					}
				}
			}
		}
	}

	return {
		data           = p,
		acquire_target = sdl_cpu_presenter_acquire,
		present_target = sdl_cpu_presenter_present,
		commit_noop    = sdl_cpu_presenter_commit_noop,
		destroy        = sdl_cpu_presenter_destroy,
	}, true
}

@(private)
sdl_cpu_presenter_destroy :: proc(data: rawptr) {
	p := cast(^SDL_CPU_Presenter)data
	if p == nil {return}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if p.wayland_ext != nil {
			detach_external(cast(^External_Surface)p.wayland_ext)
			p.wayland_ext = nil
		}
	}
	delete(p.sdl_scratch)
	free(p, p.allocator)
}

@(private)
sdl_cpu_presenter_commit_noop :: proc(data: rawptr) {
	p := cast(^SDL_CPU_Presenter)data
	if p == nil {return}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if p.wayland_ext != nil {
			_ = external_commit_noop(cast(^External_Surface)p.wayland_ext)
		}
	}
}

@(private)
sdl_cpu_presenter_acquire :: proc(data: rawptr, width, height: int) -> (Pixel_Buffer, Damage_Rect, bool, bool) {
	p := cast(^SDL_CPU_Presenter)data
	if p == nil || width <= 0 || height <= 0 {return {}, {}, true, false}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if p.wayland_ext != nil {
			if !p.revealed {
				_ = SDL.ShowWindow(p.window)
				p.revealed = true
			}
			pixels, slot, dirty, needs_full, ok := external_acquire(cast(^External_Surface)p.wayland_ext, i32(width), i32(height))
			if !ok {return {}, {}, true, false}
			p.pending_slot = slot
			return {pixels = pixels, width = width, height = height, stride = width},
			       {int(dirty.left), int(dirty.top), int(dirty.right), int(dirty.bottom)},
			       needs_full,
			       true
		}
	}
	full := p.sdl_w != width || p.sdl_h != height
	if resize(&p.sdl_scratch, width * height) != nil {return {}, {}, true, false}
	p.sdl_w, p.sdl_h = width, height
	return {pixels = p.sdl_scratch[:width * height], width = width, height = height, stride = width},
	       full ? Damage_Rect{0, 0, width, height} : Damage_Rect{},
	       full,
	       true
}

@(private)
sdl_cpu_presenter_present :: proc(data: rawptr, buf: Pixel_Buffer, damage: Damage_Rect, reveal_window: bool) -> Presenter_Result {
	p := cast(^SDL_CPU_Presenter)data
	if p == nil {return .Failed}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if p.wayland_ext != nil {
			if reveal_window && !p.revealed {
				_ = SDL.ShowWindow(p.window)
				p.revealed = true
			}
			slot := p.pending_slot
			p.pending_slot = -1
			if slot < 0 {return .Failed}
			dmg := SHM_Damage_Rect{i32(damage.left), i32(damage.top), i32(damage.right), i32(damage.bottom)}
			if !external_commit(cast(^External_Surface)p.wayland_ext, slot, i32(buf.width), i32(buf.height), dmg) {
				return .Failed
			}
			return .Presented
		}
	}
	if reveal_window && !p.revealed {
		_ = SDL.ShowWindow(p.window)
		p.revealed = true
	}
	sdl_surf := SDL.GetWindowSurface(p.window)
	if sdl_surf == nil {return .Failed}
	if !SDL.LockSurface(sdl_surf) {return .Failed}
	dmg := damage
	if dmg.left >= dmg.right || dmg.top >= dmg.bottom {
		dmg = {0, 0, buf.width, buf.height}
	}
	copy_w := min(buf.width, int(sdl_surf.w))
	copy_h := min(buf.height, int(sdl_surf.h))
	x0 := clamp(dmg.left, 0, copy_w)
	x1 := clamp(dmg.right, 0, copy_w)
	y0 := clamp(dmg.top, 0, copy_h)
	y1 := clamp(dmg.bottom, 0, copy_h)
	if x0 < x1 && y0 < y1 {
		dst_bytes := cast([^]u8)sdl_surf.pixels
		row_bytes := (x1 - x0) * 4
		for y in y0..<y1 {
			dst_row := dst_bytes[y * int(sdl_surf.pitch) + x0 * 4:]
			src_row := raw_data(buf.pixels[y * buf.stride + x0:])
			mem.copy(dst_row, src_row, row_bytes)
		}
	}
	SDL.UnlockSurface(sdl_surf)
	if !SDL.UpdateWindowSurface(p.window) {return .Failed}
	return .Presented
}

// -----------------------------------------------------------------------------
// SDL3 Platform Backend (Event translation, Window ops, Clipboard/Primary)
// -----------------------------------------------------------------------------

SDL_Backend_State :: struct {
	allocator:       mem.Allocator,
	wake_event_type: u32,
	wake_sentinel:   rawptr,
	ui_scale_for:    proc(win: Window_Handle) -> f32,
}

sdl_backend :: proc(state: ^SDL_Backend_State) -> Backend {
	return {
		data               = state,
		poll_events        = sdl_poll_events,
		wait_events        = sdl_wait_events,
		wake_up            = sdl_wake_up,
		is_window_focused  = sdl_is_window_focused,
		set_title          = sdl_set_title,
		set_size_hints     = sdl_set_size_hints,
		set_modal          = sdl_set_modal,
		capture_pointer    = sdl_capture_pointer,
		clipboard_get_text = sdl_clipboard_get_text,
		clipboard_set_text = sdl_clipboard_set_text,
		clipboard_has_text = sdl_clipboard_has_text,
		clipboard_get      = sdl_clipboard_get,
		clipboard_set      = sdl_clipboard_set,
	}
}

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
	case .LSHIFT:       return .Left_Shift
	case .RSHIFT:       return .Right_Shift
	case .LCTRL:        return .Left_Ctrl
	case .RCTRL:        return .Right_Ctrl
	case .LALT:         return .Left_Alt
	case .RALT:         return .Right_Alt
	case .LGUI:         return .Left_Super
	case .RGUI:         return .Right_Super
	case .APPLICATION:  return .Menu
	}
	return .None
}

sdl_keymod_to_modifiers :: proc(mod: SDL.Keymod) -> Modifiers {
	result: Modifiers
	if (mod & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {result += {.Shift}}
	if (mod & SDL.KMOD_CTRL)  != SDL.KMOD_NONE {result += {.Ctrl}}
	if (mod & SDL.KMOD_ALT)   != SDL.KMOD_NONE {result += {.Alt}}
	if (mod & SDL.KMOD_GUI)   != SDL.KMOD_NONE {result += {.Super}}
	return result
}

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

sdl_translate_event :: proc(
	event: SDL.Event,
	wake_event_type: u32,
	wake_sentinel: rawptr,
	ui_scale_for: proc(win: Window_Handle) -> f32,
	sink: Event_Sink,
) {
	if sink.push == nil {return}
	scale_of :: proc(win: Window_Handle, fn: proc(Window_Handle) -> f32) -> f32 {
		if fn == nil {return 1.0}
		s := fn(win)
		return s > 0 ? s : 1.0
	}

	if wake_event_type != 0 && u32(event.type) == wake_event_type && event.user.data1 == wake_sentinel {
		sink.push(sink.data, Event{window = Window_Handle(event.user.windowID), payload = Event_Wake{}})
		return
	}

	#partial switch event.type {
	case .QUIT:
		sink.push(sink.data, Event{payload = Event_App_Quit{}})

	case .WINDOW_CLOSE_REQUESTED:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Window_Close{}})

	case .WINDOW_EXPOSED:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Window_Expose{}})

	case .WINDOW_MOVED:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Window_Moved{}})

	case .WINDOW_HIT_TEST:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Window_Hit_Test{}})

	case .WINDOW_MINIMIZED:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Window_Minimized{}})

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST:
		sink.push(sink.data, Event{
			window  = Window_Handle(event.window.windowID),
			payload = Event_Window_Focus{focused = event.type == .WINDOW_FOCUS_GAINED},
		})

	case .WINDOW_MOUSE_ENTER:
		win := Window_Handle(event.window.windowID)
		mx, my: f32
		if SDL.GetWindowFromID(event.window.windowID) == SDL.GetMouseFocus() {
			_ = SDL.GetMouseState(&mx, &my)
			s := scale_of(win, ui_scale_for)
			mx /= s; my /= s
		}
		sink.push(sink.data, Event{window = win, payload = Event_Pointer_Enter{x = mx, y = my, kind = .Mouse}})

	case .WINDOW_MOUSE_LEAVE:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Pointer_Leave{kind = .Mouse}})

	case .WINDOW_RESIZED:
		win := Window_Handle(event.window.windowID)
		sink.push(sink.data, Event{
			window  = win,
			payload = Event_Window_Resize{geometry = {logical_w = event.window.data1, logical_h = event.window.data2, scale = scale_of(win, ui_scale_for)}},
		})

	case .SYSTEM_THEME_CHANGED, .DISPLAY_CONTENT_SCALE_CHANGED:
		sink.push(sink.data, Event{payload = Event_Metrics_Changed{}})

	case .WINDOW_SAFE_AREA_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED:
		sink.push(sink.data, Event{window = Window_Handle(event.window.windowID), payload = Event_Metrics_Changed{}})

	case .SCREEN_KEYBOARD_SHOWN, .SCREEN_KEYBOARD_HIDDEN:
		sink.push(sink.data, Event{payload = Event_Screen_Keyboard{visible = event.type == .SCREEN_KEYBOARD_SHOWN}})

	case .KEY_DOWN:
		win := Window_Handle(event.key.windowID)
		if event.key.scancode == .AC_BACK {
			sink.push(sink.data, Event{window = win, timestamp_ns = event.key.timestamp, payload = Event_Navigation_Back{}})
			return
		}
		key := sdl_scancode_to_key(event.key.scancode)
		if key == .None {return}
		sink.push(sink.data, Event{
			window       = win,
			timestamp_ns = event.key.timestamp,
			payload      = Event_Key{
				key      = key,
				scancode = Scancode(event.key.scancode),
				mods     = sdl_keymod_to_modifiers(event.key.mod),
				pressed  = true,
				repeat   = event.key.repeat,
			},
		})

	case .KEY_UP:
		key := sdl_scancode_to_key(event.key.scancode)
		if key == .None {return}
		sink.push(sink.data, Event{
			window       = Window_Handle(event.key.windowID),
			timestamp_ns = event.key.timestamp,
			payload      = Event_Key{
				key      = key,
				scancode = Scancode(event.key.scancode),
				mods     = sdl_keymod_to_modifiers(event.key.mod),
				pressed  = false,
			},
		})

	case .TEXT_INPUT:
		if event.text.text != nil {
			sink.push(sink.data, Event{
				window  = Window_Handle(event.text.windowID),
				payload = Event_Text_Commit{text = string(event.text.text)},
			})
		}

	case .TEXT_EDITING:
		preedit := event.edit.text != nil ? string(event.edit.text) : ""
		sink.push(sink.data, Event{
			window  = Window_Handle(event.edit.windowID),
			payload = Event_Text_Preedit{text = preedit, cursor_begin = event.edit.start, cursor_end = event.edit.length},
		})

	case .MOUSE_MOTION:
		if event.motion.which == SDL.TOUCH_MOUSEID {return}
		win := Window_Handle(event.motion.windowID)
		s := scale_of(win, ui_scale_for)
		sink.push(sink.data, Event{
			window       = win,
			timestamp_ns = event.motion.timestamp,
			payload      = Event_Pointer_Move{
				x         = event.motion.x / s,
				y         = event.motion.y / s,
				kind      = .Mouse,
				left_down = .LEFT in event.motion.state,
			},
		})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		if event.button.which == SDL.TOUCH_MOUSEID {return}
		btn, valid := sdl_button_to_mouse_button(event.button.button)
		if !valid {return}
		win := Window_Handle(event.button.windowID)
		s := scale_of(win, ui_scale_for)
		sink.push(sink.data, Event{
			window       = win,
			timestamp_ns = event.button.timestamp,
			payload      = Event_Pointer_Button{
				x       = event.button.x / s,
				y       = event.button.y / s,
				button  = btn,
				mods    = sdl_keymod_to_modifiers(SDL.GetModState()),
				pressed = event.type == .MOUSE_BUTTON_DOWN,
				clicks  = event.button.clicks,
				kind    = .Mouse,
			},
		})

	case .MOUSE_WHEEL:
		if event.wheel.which == SDL.TOUCH_MOUSEID {return}
		direction: f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		dx := event.wheel.x * direction
		dy := event.wheel.y * direction
		if dx == 0 && dy == 0 {return}
		win := Window_Handle(event.wheel.windowID)
		s := scale_of(win, ui_scale_for)
		sink.push(sink.data, Event{
			window  = win,
			payload = Event_Pointer_Wheel{
				x    = event.wheel.mouse_x / s,
				y    = event.wheel.mouse_y / s,
				dx   = dx,
				dy   = dy,
				mods = sdl_keymod_to_modifiers(SDL.GetModState()),
			},
		})

	case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		phase: Touch_Phase = .Move
		#partial switch event.type {
		case .FINGER_DOWN:     phase = .Down
		case .FINGER_MOTION:   phase = .Move
		case .FINGER_UP:       phase = .Up
		case .FINGER_CANCELED: phase = .Cancel
		}
		sink.push(sink.data, Event{
			window       = Window_Handle(event.tfinger.windowID),
			timestamp_ns = event.tfinger.timestamp,
			payload      = Event_Touch{
				id         = u64(event.tfinger.fingerID),
				x          = event.tfinger.x,
				y          = event.tfinger.y,
				normalized = true,
				phase      = phase,
			},
		})

	case .PINCH_UPDATE:
		sink.push(sink.data, Event{
			window       = Window_Handle(event.pinch.windowID),
			timestamp_ns = event.pinch.timestamp,
			payload      = Event_Pinch{scale = event.pinch.scale},
		})

	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		win := Window_Handle(event.drop.windowID)
		s := scale_of(win, ui_scale_for)
		x, y := event.drop.x / s, event.drop.y / s
		data_str := event.drop.data != nil ? string(event.drop.data) : ""
		payload: Event_Payload
		#partial switch event.type {
		case .DROP_BEGIN:    payload = Event_Drop_Begin{x = x, y = y}
		case .DROP_POSITION: payload = Event_Drop_Motion{x = x, y = y}
		case .DROP_FILE:     payload = Event_Drop_File{x = x, y = y, path = data_str}
		case .DROP_TEXT:     payload = Event_Drop_Text{x = x, y = y, text = data_str}
		case .DROP_COMPLETE: payload = Event_Drop_Complete{x = x, y = y}
		}
		sink.push(sink.data, Event{window = win, payload = payload})
	}
}

sdl_poll_events :: proc(data: rawptr, sink: Event_Sink) {
	st := cast(^SDL_Backend_State)data
	wake_type := st != nil ? st.wake_event_type : 0
	wake_sent := st != nil ? st.wake_sentinel : nil
	scale_fn := st != nil ? st.ui_scale_for : nil
	ev: SDL.Event
	for SDL.PollEvent(&ev) {
		sdl_translate_event(ev, wake_type, wake_sent, scale_fn, sink)
	}
}

sdl_wait_events :: proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool {
	st := cast(^SDL_Backend_State)data
	wake_type := st != nil ? st.wake_event_type : 0
	wake_sent := st != nil ? st.wake_sentinel : nil
	scale_fn := st != nil ? st.ui_scale_for : nil
	ev: SDL.Event
	if !SDL.WaitEventTimeout(&ev, timeout_ms) {return false}
	sdl_translate_event(ev, wake_type, wake_sent, scale_fn, sink)
	return true
}

sdl_wake_up :: proc(data: rawptr) {
	st := cast(^SDL_Backend_State)data
	if st == nil || st.wake_event_type == 0 {return}
	ev: SDL.Event
	ev.type = SDL.EventType(st.wake_event_type)
	ev.user.data1 = st.wake_sentinel
	_ = SDL.PushEvent(&ev)
}

sdl_is_window_focused :: proc(_: rawptr, handle: Window_Handle) -> bool {
	if handle == INVALID_WINDOW || !SDL.IsMainThread() {return false}
	w := SDL.GetWindowFromID(SDL.WindowID(handle))
	return w != nil && .INPUT_FOCUS in SDL.GetWindowFlags(w)
}

sdl_set_title :: proc(_: rawptr, handle: Window_Handle, title: string) {
	if handle == INVALID_WINDOW || !SDL.IsMainThread() {return}
	w := SDL.GetWindowFromID(SDL.WindowID(handle))
	if w == nil {return}
	cstr, err := strings.clone_to_cstring(title, context.temp_allocator)
	if err == nil {_ = SDL.SetWindowTitle(w, cstr)}
}

sdl_set_size_hints :: proc(_: rawptr, handle: Window_Handle, min_w, min_h, max_w, max_h: i32) -> bool {
	if handle == INVALID_WINDOW || !SDL.IsMainThread() {return false}
	w := SDL.GetWindowFromID(SDL.WindowID(handle))
	if w == nil {return false}
	ok := true
	if min_w > 0 || min_h > 0 {
		ok = SDL.SetWindowMinimumSize(w, c.int(min_w), c.int(min_h)) && ok
	}
	if max_w > 0 || max_h > 0 {
		ok = SDL.SetWindowMaximumSize(w, c.int(max_w), c.int(max_h)) && ok
	}
	return ok
}

sdl_set_modal :: proc(_: rawptr, handle: Window_Handle, parent: Window_Handle, modal: bool) -> bool {
	if handle == INVALID_WINDOW || !SDL.IsMainThread() {return false}
	w := SDL.GetWindowFromID(SDL.WindowID(handle))
	if w == nil {return false}
	p := parent != INVALID_WINDOW ? SDL.GetWindowFromID(SDL.WindowID(parent)) : nil
	if p != nil && !SDL.SetWindowParent(w, p) {return false}
	return SDL.SetWindowModal(w, modal)
}

sdl_capture_pointer :: proc(_: rawptr, enabled: bool) -> bool {
	if !SDL.IsMainThread() {return false}
	return SDL.CaptureMouse(enabled)
}

sdl_clipboard_set_text :: proc(_: rawptr, kind: Clipboard_Kind, text: string) -> bool {
	if !SDL.IsMainThread() {return false}
	cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
	if err != nil {return false}
	defer delete(cstr, context.temp_allocator)
	switch kind {
	case .Clipboard: return SDL.SetClipboardText(cstr)
	case .Primary:   return SDL.SetPrimarySelectionText(cstr)
	}
	return false
}

sdl_clipboard_get_text :: proc(_: rawptr, kind: Clipboard_Kind, allocator: mem.Allocator) -> (string, bool) {
	if !SDL.IsMainThread() {return "", false}
	raw: [^]u8
	switch kind {
	case .Clipboard: raw = SDL.GetClipboardText()
	case .Primary:   raw = SDL.GetPrimarySelectionText()
	}
	if raw == nil {return "", false}
	defer SDL.free(raw)
	text := string(cstring(raw))
	if text == "" {return "", true}
	cloned, err := strings.clone(text, allocator)
	return cloned, err == nil
}

sdl_clipboard_has_text :: proc(_: rawptr, kind: Clipboard_Kind) -> bool {
	if !SDL.IsMainThread() {return false}
	switch kind {
	case .Clipboard: return SDL.HasClipboardText()
	case .Primary:   return SDL.HasPrimarySelectionText()
	}
	return false
}

@(private)
SDL_Clipboard_Job :: struct {
	allocator: mem.Allocator,
	entries:   map[string][]u8,
}

@(private)
sdl_clipboard_data_cb :: proc "c" (userdata: rawptr, mime_type: cstring, size: ^uint) -> rawptr {
	context = runtime.default_context()
	job := cast(^SDL_Clipboard_Job)userdata
	if job == nil || mime_type == nil || size == nil {return nil}
	buf, ok := job.entries[string(mime_type)]
	if !ok {
		size^ = 0
		return nil
	}
	size^ = uint(len(buf))
	return len(buf) > 0 ? raw_data(buf) : nil
}

@(private)
sdl_clipboard_cleanup_cb :: proc "c" (userdata: rawptr) {
	context = runtime.default_context()
	job := cast(^SDL_Clipboard_Job)userdata
	if job == nil {return}
	alloc := job.allocator
	for k, v in job.entries {
		delete(k, alloc)
		delete(v, alloc)
	}
	delete(job.entries)
	free(job, alloc)
}

sdl_clipboard_set :: proc(
	data: rawptr,
	kind: Clipboard_Kind,
	mime_types: []string,
	provide: Clipboard_Provide_Proc,
	user_data: rawptr,
) -> bool {
	st := cast(^SDL_Backend_State)data
	if kind != .Clipboard || !SDL.IsMainThread() || provide == nil || len(mime_types) == 0 {return false}
	alloc := st != nil && st.allocator.procedure != nil ? st.allocator : context.allocator
	job, jerr := new(SDL_Clipboard_Job, alloc)
	if jerr != nil {return false}
	job.allocator = alloc
	job.entries = make(map[string][]u8, alloc)
	c_mimes := make([dynamic]cstring, 0, len(mime_types), context.temp_allocator)
	for mt in mime_types {
		if mt == "" {continue}
		bytes, ok := provide(mt, user_data, alloc)
		if !ok {continue}
		k, kerr := strings.clone(mt, alloc)
		if kerr != nil {
			delete(bytes, alloc)
			continue
		}
		job.entries[k] = bytes
		cm, cerr := strings.clone_to_cstring(mt, context.temp_allocator)
		if cerr == nil {append(&c_mimes, cm)}
	}
	if len(c_mimes) == 0 {
		sdl_clipboard_cleanup_cb(job)
		return false
	}
	ok := SDL.SetClipboardData(sdl_clipboard_data_cb, sdl_clipboard_cleanup_cb, job, raw_data(c_mimes), uint(len(c_mimes)))
	if !ok {sdl_clipboard_cleanup_cb(job)}
	return ok
}

sdl_clipboard_get :: proc(_: rawptr, kind: Clipboard_Kind, mime_type: string, allocator: mem.Allocator) -> ([]u8, bool) {
	if kind != .Clipboard || !SDL.IsMainThread() || mime_type == "" {return nil, false}
	c_mime, err := strings.clone_to_cstring(mime_type, context.temp_allocator)
	if err != nil {return nil, false}
	defer delete(c_mime, context.temp_allocator)
	sz: uint
	raw := SDL.GetClipboardData(c_mime, &sz)
	if raw == nil {return nil, false}
	defer SDL.free(raw)
	if sz == 0 {return nil, true}
	out, oerr := make([]u8, int(sz), allocator)
	if oerr != nil {return nil, false}
	mem.copy(raw_data(out), raw, int(sz))
	return out, true
}
