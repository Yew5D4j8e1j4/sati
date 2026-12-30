#+build windows
package platform

import "base:runtime"
import "core:math"
import "core:mem"
import "core:strings"
import "core:time"
import "core:unicode/utf16"
import "core:unicode/utf8"
import win32 "core:sys/windows"

WIN32_CLASS_NAME       :: "SatiWindowClass"
WIN32_POPUP_CLASS_NAME :: "SatiPopupClass"

Win32_Window :: struct {
	backend:          ^Win32_Backend,
	handle:           Window_Handle,
	hwnd:             win32.HWND,
	parent_hwnd:      win32.HWND,
	modal_child:      ^Win32_Window,
	role:             Window_Role,
	flags:            Window_Flags,
	geom:             Window_Geometry,
	dpi:              u32,
	min_w, min_h:     i32,
	max_w, max_h:     i32,
	visible:          bool,
	focused:          bool,
	transparent:      bool,
	borderless:       bool,
	is_modal:         bool,
	created:          bool,
	in_size_move:       bool,
	in_nc_modal:        bool,
	modal_tick_posted:  bool,
	modal_timer_active: bool,
	modal_timer_ms:     u32,
	tracking_mouse:   bool,
	pointer_inside:   bool,
	last_mouse_px:    i16,
	last_mouse_py:    i16,
	has_last_mouse:   bool,
	high_surrogate:   u16,
	ime_disabled:     bool,
	in_ime_end_comp:  bool,
	current_cursor:   Cursor_Kind,
	current_hcursor:  win32.HCURSOR,
	custom_hcursor:   win32.HCURSOR,
	custom_cur_ptr:   rawptr,
	custom_cur_len:   int,
	custom_cur_w:     u32,
	custom_cur_h:     u32,
	custom_cur_hot_x: i32,
	custom_cur_hot_y: i32,
	custom_cur_dpi:   u32,
	paint_dc:         win32.HDC, // Non-nil only inside WM_PAINT BeginPaint..EndPaint
	presenter:        ^Win32_DIB_Presenter,
	drop_target:      ^Win32_Drop_Target,
	drop_enabled:     bool,
	hit_test:         Window_Hit_Test,
	hit_user:    rawptr,
}

WIN32_TRAY_CALLBACK_MSG :: win32.WM_APP + 100
WIN32_MODAL_TICK_MSG :: win32.WM_APP + 101
WIN32_MODAL_TICK_TIMER_ID :: win32.UINT_PTR(0x53415449) // 'SATI'

Win32_Tray_Msg_Proc :: #type proc(hwnd: win32.HWND, tray_id: u32, mouse_msg: win32.UINT)
Win32_Tray_Recreate_Proc :: #type proc(hwnd: win32.HWND)

win32_tray_msg_handler: Win32_Tray_Msg_Proc
win32_tray_recreate_handler: Win32_Tray_Recreate_Proc
Win32_UIA_Get_Object_Proc :: #type proc(hwnd: win32.HWND, wparam: win32.WPARAM, lparam: win32.LPARAM) -> (win32.LRESULT, bool)
win32_uia_get_object_handler: Win32_UIA_Get_Object_Proc

win32_set_uia_get_object_handler :: proc(handler: Win32_UIA_Get_Object_Proc) {
	win32_uia_get_object_handler = handler
}
win32_msg_taskbar_created: win32.UINT

Win32_Backend :: struct {
	dcomp_devices:    ^Win32_Shared_DComp,
	allocator:        mem.Allocator,
	hinstance:        win32.HINSTANCE,
	class_atom:       win32.ATOM,
	wake_event:       win32.HANDLE,
	ole_inited:       bool,
	windows:          [dynamic]^Win32_Window,
	active_sink:      Event_Sink,
	has_active_sink:  bool,
	deferred_events:  [dynamic]Event,
	modal_frame_hook: proc(user: rawptr) -> i32,
	modal_frame_user: rawptr,
	in_dispatch:      bool,
	seen_altgr:       bool,
	system_theme:     Theme_Mode,
	captured_hwnd:    win32.HWND,
	outbound_drag:    win32.HWND,
}

win32_backend_init :: proc(allocator := context.allocator) -> (^Win32_Backend, bool) {
	// Per-Monitor v2 DPI awareness before any window creation (matches Qt).
	_ = win32.SetProcessDpiAwarenessContext(win32.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)

	hinst := win32.HINSTANCE(win32.GetModuleHandleW(nil))
	class_w := win32.utf8_to_wstring(WIN32_CLASS_NAME, context.temp_allocator)

	// CS_DBLCLKS only — NO CS_HREDRAW / CS_VREDRAW (matches Qt qwindowswindowclassdescription.cpp:67).
	// hCursor = nil so DefWindowProc leaves client SetCursor intact while applying NC resize cursors.
	wc := win32.WNDCLASSEXW{
		cbSize        = size_of(win32.WNDCLASSEXW),
		style         = win32.CS_DBLCLKS,
		lpfnWndProc   = win32_wnd_proc,
		hInstance     = hinst,
		hCursor       = nil,
		lpszClassName = class_w,
	}
	atom := win32.RegisterClassExW(&wc)
	ERROR_CLASS_ALREADY_EXISTS :: win32.DWORD(1410)
	if atom == 0 && win32.GetLastError() != ERROR_CLASS_ALREADY_EXISTS {
		return nil, false
	}

	// Popup/Tooltip class with CS_DROPSHADOW | CS_SAVEBITS (Qt qwindowswindowclassdescription.cpp:73-82).
	popup_class_w := win32.utf8_to_wstring(WIN32_POPUP_CLASS_NAME, context.temp_allocator)
	wc_popup := wc
	wc_popup.style = win32.CS_DBLCLKS | win32.CS_DROPSHADOW | win32.CS_SAVEBITS
	wc_popup.lpszClassName = popup_class_w
	_ = win32.RegisterClassExW(&wc_popup)

	wake := win32.CreateEventW(nil, true, false, nil) // manual-reset event
	if wake == nil {
		return nil, false
	}

	if win32_msg_taskbar_created == 0 {
		win32_msg_taskbar_created = win32.RegisterWindowMessageW(win32.utf8_to_wstring("TaskbarCreated", context.temp_allocator))
	}

	b := new(Win32_Backend, allocator)
	b.allocator = allocator
	b.hinstance = hinst
	b.class_atom = atom
	b.wake_event = wake
	b.ole_inited = OleInitialize(nil) >= 0
	b.windows.allocator = allocator
	b.deferred_events.allocator = allocator
	b.system_theme = win32_read_system_theme()
	return b, true
}

win32_backend :: proc(b: ^Win32_Backend) -> Backend {
	return {
		data                 = b,
		capabilities         = win32_capabilities,
		metrics              = win32_metrics,
		poll_events          = win32_poll_events,
		wait_events          = win32_wait_events,
		wake_up              = win32_wake_up,
		set_modal_frame_hook = win32_set_modal_frame_hook,
		create_window        = win32_create_window,
		destroy_window       = win32_destroy_window,
		window_geometry      = win32_window_geometry,
		set_client_size      = win32_set_client_size,
		window_position      = win32_get_window_position,
		set_window_position  = win32_set_window_position,
		is_window_focused    = win32_is_window_focused,
		set_visible          = win32_set_visible,
		set_title            = win32_set_title,
		set_size_hints       = win32_set_size_hints,
		set_modal            = win32_set_modal,
		set_window_state     = win32_set_window_state,
		set_window_hit_test  = win32_set_window_hit_test,
		capture_pointer      = win32_capture_pointer,
		set_pointer_lock     = win32_set_pointer_lock,
		start_system_move    = win32_start_system_move,
		start_system_resize  = win32_start_system_resize,
		apply_output         = win32_apply_output,
		clipboard_get_text   = win32_clipboard_get_text,
		clipboard_set_text   = win32_clipboard_set_text,
		clipboard_has_text   = win32_clipboard_has_text,
		clipboard_get        = win32_clipboard_get,
		clipboard_set        = win32_clipboard_set,
		create_presenter     = win32_create_presenter,
		shutdown             = win32_shutdown,
	}
}

@(private)
win32_now_ns :: proc() -> u64 {
	return u64(time.tick_now()._nsec)
}

@(private)
win32_find_window :: proc(b: ^Win32_Backend, handle: Window_Handle) -> ^Win32_Window {
	if b == nil || handle == INVALID_WINDOW {return nil}
	for w in b.windows {
		if w.handle == handle {return w}
	}
	return nil
}

@(private)
win32_emit :: proc(b: ^Win32_Backend, ev: Event) {
	if b == nil {return}
	if b.has_active_sink && b.active_sink.push != nil {
		b.active_sink.push(b.active_sink.data, ev)
	} else {
		owned := ev
		#partial switch &payload in owned.payload {
		case Event_Drop_File: payload.path = strings.clone(payload.path, b.allocator)
		case Event_Drop_Text: payload.text = strings.clone(payload.text, b.allocator)
		}
		if _, err := append(&b.deferred_events, owned); err != nil {
			win32_free_deferred_drop(b, owned)
		}
	}
}

@(private)
win32_free_deferred_drop :: proc(b: ^Win32_Backend, ev: Event) {
	#partial switch payload in ev.payload {
	case Event_Drop_File: delete(payload.path, b.allocator)
	case Event_Drop_Text: delete(payload.text, b.allocator)
	}
}

@(private)
win32_flush_deferred :: proc(b: ^Win32_Backend, sink: Event_Sink) {
	if b == nil || sink.push == nil || len(b.deferred_events) == 0 {return}
	for ev in b.deferred_events {
		sink.push(sink.data, ev)
		win32_free_deferred_drop(b, ev)
	}
	clear(&b.deferred_events)
}

@(private)
win32_capabilities :: proc(data: rawptr) -> Capabilities {
	return {
		.Native_File_Dialog,
		.Native_Folder_Dialog,
		.Native_Alert,
		.Native_Color_Picker,
		.Native_Context_Menu,
		.System_Tray,
		.Clipboard_MIME,
		.Popup_Windows,
	}
}

@(private)
win32_metrics :: proc(data: rawptr) -> Metrics {
	b := cast(^Win32_Backend)data
	theme: Theme_Mode = b != nil ? b.system_theme : .Unspecified
	anim_enabled: win32.BOOL = true
	_ = win32.SystemParametersInfoW(win32.SPI_GETCLIENTAREAANIMATION, 0, &anim_enabled, 0)
	return Metrics{
		system_theme   = theme,
		ui_scale       = 1,
		font_scale     = 1,
		reduced_motion = !bool(anim_enabled),
	}
}

@(private)
win32_set_modal_frame_hook :: proc(data: rawptr, hook: proc(user: rawptr) -> i32, user: rawptr) {
	b := cast(^Win32_Backend)data
	if b == nil {return}
	b.modal_frame_hook = hook
	b.modal_frame_user = user
}

@(private)
win32_modal_stop_tick :: proc(w: ^Win32_Window) {
	if w == nil {return}
	if w.modal_timer_active && w.hwnd != nil {
		win32.KillTimer(w.hwnd, WIN32_MODAL_TICK_TIMER_ID)
		w.modal_timer_active = false
	}
	w.modal_tick_posted = false
}

// Schedule the next frame tick while Windows' modal move/size loop owns the thread.
// Mirrors Qt QEventDispatcherWin32 (WM_QT_SENDPOSTEDEVENTS + SendPostedEventsTimerId):
// uses PostMessage when the input queue is clear for uncapped speed, and falls back
// to SetTimer when input/mouse events are queued or a future deadline is requested.
@(private)
win32_modal_schedule_tick :: proc(w: ^Win32_Window, wait_ms: i32) {
	if w == nil || w.hwnd == nil || (!w.in_size_move && !w.in_nc_modal) {return}
	if wait_ms < 0 {
		win32_modal_stop_tick(w)
		return
	}
	// Never PostMessage a custom WM_APP during DefWindowProcW's modal size/move loop:
	// an undispatched posted message starves Win32's low-priority WM_TIMER synthesis.
	// Instead, keep a single repeating WM_TIMER armed (USER_TIMER_MINIMUM = 10ms) for
	// the duration of the modal loop (matches SDL_windowsevents.c:1925).
	delay := u32(max(wait_ms, 10))
	if !w.modal_timer_active || delay != w.modal_timer_ms {
		w.modal_timer_active = win32.SetTimer(w.hwnd, WIN32_MODAL_TICK_TIMER_ID, delay, nil) != 0
		w.modal_timer_ms = delay
	}
}

@(private)
win32_poll_events :: proc(data: rawptr, sink: Event_Sink) {
	b := cast(^Win32_Backend)data
	if b == nil {return}
	prev_sink := b.active_sink
	prev_has := b.has_active_sink
	b.active_sink = sink
	b.has_active_sink = true
	defer {
		b.active_sink = prev_sink
		b.has_active_sink = prev_has
	}

	win32_flush_deferred(b, sink)

	msg: win32.MSG
	for win32.PeekMessageW(&msg, nil, 0, 0, win32.PM_REMOVE) {
		if msg.message == win32.WM_QUIT {
			win32_emit(b, Event{timestamp_ns = win32_now_ns(), payload = Event_App_Quit{}})
			break
		}
		win32.TranslateMessage(&msg)
		prev_disp := b.in_dispatch
		b.in_dispatch = true
		win32.DispatchMessageW(&msg)
		b.in_dispatch = prev_disp
	}
}

@(private)
win32_wait_events :: proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool {
	b := cast(^Win32_Backend)data
	if b == nil {return false}

	// If messages are already queued, drain immediately without blocking.
	msg: win32.MSG
	if win32.PeekMessageW(&msg, nil, 0, 0, win32.PM_NOREMOVE) || len(b.deferred_events) > 0 {
		win32_poll_events(data, sink)
		return true
	}

	wait_ms: win32.DWORD = timeout_ms < 0 ? win32.INFINITE : win32.DWORD(timeout_ms)
	res := MsgWaitForMultipleObjectsEx(1, &b.wake_event, wait_ms, win32.QS_ALLINPUT, MWMO_ALERTABLE | MWMO_INPUTAVAILABLE)

	woke := false
	if res == win32.WAIT_OBJECT_0 {
		win32.ResetEvent(b.wake_event)
		if sink.push != nil {
			sink.push(sink.data, Event{timestamp_ns = win32_now_ns(), payload = Event_Wake{}})
		}
		woke = true
	} else if res == win32.WAIT_OBJECT_0 + 1 {
		woke = true
	}

	win32_poll_events(data, sink)
	return woke
}

@(private)
win32_wake_up :: proc(data: rawptr) {
	b := cast(^Win32_Backend)data
	if b == nil || b.wake_event == nil {return}
	win32.SetEvent(b.wake_event)
}

@(private)
win32_read_system_theme :: proc() -> Theme_Mode {
	subkey := win32.utf8_to_wstring(`Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`, context.temp_allocator)
	value := win32.utf8_to_wstring("AppsUseLightTheme", context.temp_allocator)
	val: win32.DWORD = 1
	size: win32.DWORD = size_of(win32.DWORD)
	if win32.RegGetValueW(win32.HKEY_CURRENT_USER, subkey, value, win32.RRF_RT_REG_DWORD, nil, &val, &size) == 0 {
		return val == 0 ? .Dark : .Light
	}
	return .Unspecified
}

@(private)
win32_apply_dark_titlebar :: proc(hwnd: win32.HWND, theme: Theme_Mode) {
	if hwnd == nil {return}
	dark: win32.BOOL = theme == .Dark ? true : false
	_ = win32.DwmSetWindowAttribute(hwnd, win32.DWORD(win32.DWMWINDOWATTRIBUTE.DWMWA_USE_IMMERSIVE_DARK_MODE), &dark, size_of(dark))
}

@(private)
win32_update_geometry :: proc(w: ^Win32_Window) -> (changed: bool, shrank: bool) {
	if w == nil || w.hwnd == nil {return false, false}
	rc: win32.RECT
	if !win32.GetClientRect(w.hwnd, &rc) {return false, false}
	dpi := u32(win32.GetDpiForWindow(w.hwnd))
	if dpi == 0 {dpi = 96}
	w.dpi = dpi
	scale := f32(dpi) / 96.0
	pw := max(i32(rc.right - rc.left), 0)
	ph := max(i32(rc.bottom - rc.top), 0)
	lw := i32(math.round(f32(pw) / scale))
	lh := i32(math.round(f32(ph) / scale))
	next := Window_Geometry{
		logical_w = lw,
		logical_h = lh,
		pixel_w   = pw,
		pixel_h   = ph,
		scale     = scale,
	}
	prev := w.geom
	if next == prev {return false, false}
	grew := next.pixel_w > prev.pixel_w || next.pixel_h > prev.pixel_h
	size_changed := next.pixel_w != prev.pixel_w || next.pixel_h != prev.pixel_h
	w.geom = next
	return true, size_changed && !grew
}

@(private)
win32_create_window :: proc(data: rawptr, desc: Window_Desc) -> (Window_Handle, bool) {
	b := cast(^Win32_Backend)data
	if b == nil {return INVALID_WINDOW, false}

	w := new(Win32_Window, b.allocator)
	w.backend = b
	w.role = desc.role
	w.flags = desc.flags
	w.min_w = desc.min_w
	w.min_h = desc.min_h
	w.max_w = desc.max_w
	w.max_h = desc.max_h
	w.transparent = .Transparent in desc.flags
	w.borderless = .Borderless in desc.flags || desc.role == .Popup || desc.role == .Tooltip
	w.dpi = 96
	w.current_cursor = .Default
	w.current_hcursor = win32.LoadCursorW(nil, win32_make_int_resource(32512))

	if desc.parent != INVALID_WINDOW {
		if pw := win32_find_window(b, desc.parent); pw != nil {
			w.parent_hwnd = pw.hwnd
		}
	}

	style: win32.DWORD
	ex_style: win32.DWORD = win32.WS_EX_APPWINDOW
	if w.borderless {
		style = win32.WS_POPUP | win32.WS_CLIPSIBLINGS | win32.WS_CLIPCHILDREN
		if desc.role == .Popup || desc.role == .Tooltip {
			ex_style = win32.WS_EX_TOOLWINDOW | win32.WS_EX_NOACTIVATE
		}
	} else {
		style = win32.WS_OVERLAPPED | win32.WS_CAPTION | win32.WS_SYSMENU | win32.WS_MINIMIZEBOX | win32.WS_CLIPSIBLINGS | win32.WS_CLIPCHILDREN
		if .Resizable in desc.flags {
			style |= win32.WS_THICKFRAME | win32.WS_MAXIMIZEBOX
		}
	}
	if w.transparent {
		ex_style |= win32.WS_EX_LAYERED
	}
	if .Always_On_Top in desc.flags || desc.role == .Tooltip {
		ex_style |= win32.WS_EX_TOPMOST
	}

	req_w := desc.width > 0 ? desc.width : 900
	req_h := desc.height > 0 ? desc.height : 600

	x: win32.c_int = win32.CW_USEDEFAULT
	y: win32.c_int = win32.CW_USEDEFAULT
	adj := win32.RECT{0, 0, win32.LONG(req_w), win32.LONG(req_h)}
	if w.parent_hwnd != nil && (desc.role == .Popup || desc.role == .Tooltip) {
		pdpi := u32(win32.GetDpiForWindow(w.parent_hwnd))
		if pdpi == 0 {pdpi = 96}
		pscale := f32(pdpi) / 96.0
		pt := win32.POINT{
			win32.LONG(math.round(f32(desc.popup_anchor[0]) * pscale)),
			win32.LONG(math.round(f32(desc.popup_anchor[1]) * pscale)),
		}
		win32.ClientToScreen(w.parent_hwnd, &pt)
		aw_px := i32(max(math.round(f32(max(desc.popup_anchor[2], i32(1))) * pscale), 1.0))
		ah_px := i32(max(math.round(f32(max(desc.popup_anchor[3], i32(1))) * pscale), 1.0))
		pw_px := i32(math.round(f32(req_w) * pscale))
		ph_px := i32(math.round(f32(req_h) * pscale))
		work := [4]i32{min(i32) / 4, min(i32) / 4, max(i32) / 4, max(i32) / 4}
		mon := win32.MonitorFromWindow(w.parent_hwnd, .MONITOR_DEFAULTTONEAREST)
		if mon != nil {
			mi := win32.MONITORINFO{cbSize = size_of(win32.MONITORINFO)}
			if win32.GetMonitorInfoW(mon, &mi) {
				work = {i32(mi.rcWork.left), i32(mi.rcWork.top), i32(mi.rcWork.right), i32(mi.rcWork.bottom)}
			}
		}
		placed := popup_place_in_work_area({i32(pt.x), i32(pt.y), aw_px, ah_px}, {pw_px, ph_px}, desc.popup_placement, work)
		x = win32.c_int(placed[0])
		y = win32.c_int(placed[1])
		adj.right = win32.LONG(pw_px)
		adj.bottom = win32.LONG(ph_px)
	} else {
		win32.AdjustWindowRectExForDpi(&adj, style, false, ex_style, 96)
	}

	title_w := win32.utf8_to_wstring(len(desc.title) > 0 ? desc.title : "Sati", context.temp_allocator)
	class_name := (desc.role == .Popup || desc.role == .Tooltip) ? WIN32_POPUP_CLASS_NAME : WIN32_CLASS_NAME
	class_w := win32.utf8_to_wstring(class_name, context.temp_allocator)

	hwnd := win32.CreateWindowExW(
		ex_style,
		class_w,
		title_w,
		style,
		x, y,
		win32.c_int(adj.right - adj.left),
		win32.c_int(adj.bottom - adj.top),
		w.parent_hwnd,
		nil,
		b.hinstance,
		w,
	)
	if hwnd == nil {
		free(w, b.allocator)
		return INVALID_WINDOW, false
	}

	w.hwnd = hwnd
	w.handle = Window_Handle(uintptr(hwnd))

	// Adjust size for actual monitor DPI if different from 96.
	actual_dpi := u32(win32.GetDpiForWindow(hwnd))
	if actual_dpi > 0 && actual_dpi != 96 && !w.borderless {
		scale := f32(actual_dpi) / 96.0
		r2 := win32.RECT{0, 0, win32.LONG(math.round(f32(req_w) * scale)), win32.LONG(math.round(f32(req_h) * scale))}
		win32.AdjustWindowRectExForDpi(&r2, style, false, ex_style, win32.UINT(actual_dpi))
		win32.SetWindowPos(hwnd, nil, 0, 0, win32.c_int(r2.right - r2.left), win32.c_int(r2.bottom - r2.top),
			win32.SWP_NOMOVE | win32.SWP_NOZORDER | win32.SWP_NOACTIVATE)
	}

	win32_apply_dark_titlebar(hwnd, b.system_theme)
	if win32_msg_taskbar_created != 0 {
		_ = ChangeWindowMessageFilterEx(hwnd, win32_msg_taskbar_created, MSGFLT_ALLOW, nil)
	}
	w.drop_enabled = true
	win32_drop_target_register(w)
	if w.drop_target == nil {
		win32.DragAcceptFiles(hwnd, true)
	}
	win32_update_geometry(w)
	w.created = true
	append(&b.windows, w)
	return w.handle, true
}

@(private)
win32_destroy_window :: proc(data: rawptr, handle: Window_Handle) {
	b := cast(^Win32_Backend)data
	if b == nil {return}
	for w, idx in b.windows {
		if w.handle == handle {
			unordered_remove(&b.windows, idx)
			if w.hwnd != nil {
				win32_modal_stop_tick(w)
				// Re-enable modal parent BEFORE destroying the modal child so Windows
				// restores focus to the parent instead of sending it behind other apps.
				if w.is_modal && w.parent_hwnd != nil {
					for pw in b.windows {
						if pw.hwnd == w.parent_hwnd && pw.modal_child == w {
							pw.modal_child = nil
							break
						}
					}
					win32.EnableWindow(w.parent_hwnd, true)
					win32.SetForegroundWindow(w.parent_hwnd)
					w.is_modal = false
				}
				win32_drop_target_revoke(w)
				win32.SetWindowLongPtrW(w.hwnd, win32.GWLP_USERDATA, 0)
				win32.DestroyWindow(w.hwnd)
				w.hwnd = nil
			}
			if w.custom_hcursor != nil {
				win32.DestroyCursor(w.custom_hcursor)
				w.custom_hcursor = nil
			}
			free(w, b.allocator)
			return
		}
	}
}

@(private)
win32_window_geometry :: proc(data: rawptr, handle: Window_Handle) -> Window_Geometry {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil {return {}}
	return w.geom
}

@(private)
win32_set_client_size :: proc(data: rawptr, handle: Window_Handle, size: [2]i32) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil || size.x <= 0 || size.y <= 0 {return false}
	width := clamp(size.x, max(w.min_w, 1), w.max_w > 0 ? max(w.max_w, w.min_w) : max(i32))
	height := clamp(size.y, max(w.min_h, 1), w.max_h > 0 ? max(w.max_h, w.min_h) : max(i32))
	dpi := max(w.dpi, 96)
	scale := f64(dpi) / 96
	pixel_w, pixel_h := math.round(f64(width) * scale), math.round(f64(height) * scale)
	if pixel_w >= f64(max(i32)) || pixel_h >= f64(max(i32)) {return false}
	rect := win32.RECT{0, 0, win32.LONG(pixel_w), win32.LONG(pixel_h)}
	style := win32.DWORD(win32.GetWindowLongPtrW(w.hwnd, win32.GWL_STYLE))
	ex_style := win32.DWORD(win32.GetWindowLongPtrW(w.hwnd, win32.GWL_EXSTYLE))
	if !win32.AdjustWindowRectExForDpi(&rect, style, false, ex_style, win32.UINT(dpi)) {return false}
	return bool(win32.SetWindowPos(w.hwnd, nil, 0, 0, rect.right - rect.left, rect.bottom - rect.top,
		win32.SWP_NOMOVE | win32.SWP_NOZORDER | win32.SWP_NOACTIVATE))
}

@(private)
win32_get_window_position :: proc(data: rawptr, handle: Window_Handle) -> ([2]i32, bool) {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return {}, false}
	rect: win32.RECT
	if !win32.GetWindowRect(w.hwnd, &rect) {return {}, false}
	return {i32(rect.left), i32(rect.top)}, true
}

@(private)
win32_set_window_position :: proc(data: rawptr, handle: Window_Handle, position: [2]i32) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return false}
	return bool(win32.SetWindowPos(w.hwnd, nil, position.x, position.y, 0, 0,
		win32.SWP_NOSIZE | win32.SWP_NOZORDER | win32.SWP_NOACTIVATE))
}

@(private)
win32_is_window_focused :: proc(data: rawptr, handle: Window_Handle) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil {return false}
	return w.focused
}

@(private)
win32_set_visible :: proc(data: rawptr, handle: Window_Handle, visible: bool) {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return}
	w.visible = visible
	if visible {
		cmd: win32.c_int = (w.role == .Tooltip || w.role == .Popup) ? win32.SW_SHOWNOACTIVATE : win32.SW_SHOW
		win32.ShowWindow(w.hwnd, cmd)
		// Layered windows never receive WM_PAINT; synthesize expose on show (Qt qwindowswindow.cpp:1866).
		if w.transparent && w.backend != nil {
			win32_emit(w.backend, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Expose{}})
		}
	} else {
		win32.ShowWindow(w.hwnd, win32.SW_HIDE)
	}
}

@(private)
win32_set_title :: proc(data: rawptr, handle: Window_Handle, title: string) {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return}
	title_w := win32.utf8_to_wstring(title, context.temp_allocator)
	win32.SetWindowTextW(w.hwnd, title_w)
}

@(private)
win32_set_size_hints :: proc(data: rawptr, handle: Window_Handle, min_w, min_h, max_w, max_h: i32) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil {return false}
	w.min_w = min_w
	w.min_h = min_h
	w.max_w = max_w
	w.max_h = max_h
	return true
}

@(private)
win32_set_modal :: proc(data: rawptr, handle: Window_Handle, parent: Window_Handle, modal: bool) -> bool {
	b := cast(^Win32_Backend)data
	w := win32_find_window(b, handle)
	pw := win32_find_window(b, parent)
	if pw == nil || pw.hwnd == nil {return false}
	if w != nil {
		w.is_modal = modal
		w.parent_hwnd = pw.hwnd
		pw.modal_child = modal ? w : nil
	}
	if modal && b.captured_hwnd == pw.hwnd {
		win32.ReleaseCapture()
		b.captured_hwnd = nil
	}
	win32.EnableWindow(pw.hwnd, !modal)
	return true
}

@(private)
win32_set_window_state :: proc(data: rawptr, handle: Window_Handle, action: Window_State_Action) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return false}
	switch action {
	case .Maximize: win32.ShowWindow(w.hwnd, win32.SW_MAXIMIZE)
	case .Restore:  win32.ShowWindow(w.hwnd, win32.SW_RESTORE)
	case .Minimize: win32.ShowWindow(w.hwnd, win32.SW_MINIMIZE)
	case .Raise:
		win32.SetForegroundWindow(w.hwnd)
		win32.BringWindowToTop(w.hwnd)
	}
	return true
}

@(private)
win32_capture_pointer :: proc(data: rawptr, enabled: bool) -> bool {
	b := cast(^Win32_Backend)data
	if b == nil {return false}
	if enabled {
		target: win32.HWND
		for w in b.windows {
			if w.focused && w.hwnd != nil {target = w.hwnd; break}
		}
		if target == nil && len(b.windows) > 0 {target = b.windows[0].hwnd}
		if target != nil {
			win32.SetCapture(target)
			b.captured_hwnd = target
			return true
		}
		return false
	}
	if b.captured_hwnd != nil {
		win32.ReleaseCapture()
		b.captured_hwnd = nil
	}
	return true
}

@(private)
win32_set_pointer_lock :: proc(data: rawptr, handle: Window_Handle, locked: bool) -> bool {
	b := cast(^Win32_Backend)data
	if b == nil {return false}
	if !locked {
		_ = win32.ClipCursor(nil)
		win32.ShowCursor(true)
		return true
	}
	w := win32_find_window(b, handle)
	if w == nil || w.hwnd == nil {return false}
	rc: win32.RECT
	if !win32.GetClientRect(w.hwnd, &rc) {return false}
	tl := win32.POINT{rc.left, rc.top}
	br := win32.POINT{rc.right, rc.bottom}
	_ = win32.ClientToScreen(w.hwnd, &tl)
	_ = win32.ClientToScreen(w.hwnd, &br)
	screen_rc := win32.RECT{tl.x, tl.y, br.x, br.y}
	if !win32.ClipCursor(&screen_rc) {return false}
	win32.ShowCursor(false)
	return true
}

@(private)
win32_set_window_hit_test :: proc(
	data: rawptr, handle: Window_Handle, user: rawptr, hit_test: Window_Hit_Test,
) {
	if w := win32_find_window(cast(^Win32_Backend)data, handle); w != nil {
		w.hit_user = user
		w.hit_test = hit_test
	}
}

@(private)
win32_start_system_move :: proc(data: rawptr, handle: Window_Handle) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return false}
	point: win32.POINT
	if !win32.GetCursorPos(&point) {return false}
	win32.ReleaseCapture()
	pos := win32.LPARAM(u32(u16(i16(point.x))) | (u32(u16(i16(point.y))) << 16))
	win32.SendMessageW(w.hwnd, win32.WM_NCLBUTTONDOWN, win32.HTCAPTION, pos)
	return true
}

@(private)
win32_start_system_resize :: proc(data: rawptr, handle: Window_Handle, edge: Resize_Edge) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil || w.hwnd == nil {return false}
	ht: win32.WPARAM
	switch edge {
	case .Left:         ht = win32.HTLEFT
	case .Right:        ht = win32.HTRIGHT
	case .Top:          ht = win32.HTTOP
	case .Bottom:       ht = win32.HTBOTTOM
	case .Top_Left:     ht = win32.HTTOPLEFT
	case .Top_Right:    ht = win32.HTTOPRIGHT
	case .Bottom_Left:  ht = win32.HTBOTTOMLEFT
	case .Bottom_Right: ht = win32.HTBOTTOMRIGHT
	}
	win32.ReleaseCapture()
	win32.SendMessageW(w.hwnd, win32.WM_NCLBUTTONDOWN, ht, 0)
	return true
}

@(private)
win32_cursor_resource_id :: proc(kind: Cursor_Kind) -> uintptr {
	switch kind {
	case .Default:                                               return 32512 // IDC_ARROW
	case .Pointer:                                               return 32649 // IDC_HAND
	case .Text, .Vertical_Text:                                  return 32513 // IDC_IBEAM
	case .Resize_Horizontal, .Resize_East, .Resize_West, .Resize_Column: return 32644 // IDC_SIZEWE
	case .Resize_Vertical, .Resize_North, .Resize_South, .Resize_Row:    return 32645 // IDC_SIZENS
	case .Resize_Northwest_Southeast, .Resize_Northwest, .Resize_Southeast: return 32642 // IDC_SIZENWSE
	case .Resize_Northeast_Southwest, .Resize_Northeast, .Resize_Southwest: return 32643 // IDC_SIZENESW
	case .Move, .All_Scroll:                                     return 32646 // IDC_SIZEALL
	case .Grab, .Grabbing:                                       return 32512 // IDC_ARROW (no native Windows grab cursor)
	case .Not_Allowed, .No_Drop:                                 return 32648 // IDC_NO
	case .Wait:                                                  return 32514 // IDC_WAIT
	case .Progress:                                              return 32650 // IDC_APPSTARTING
	case .Crosshair, .Cell:                                      return 32515 // IDC_CROSS
	case .Help:                                                  return 32651 // IDC_HELP
	case .Context_Menu, .Alias, .Copy, .Zoom_In, .Zoom_Out:      return 32512 // IDC_ARROW
	case .None:                                                  return 0
	}
	return 32512
}

@(private)
win32_create_custom_cursor :: proc(img: Custom_Cursor_Image) -> win32.HCURSOR {
	if !img.active || img.width == 0 || img.height == 0 || len(img.pixels) < int(img.width * img.height * 4) {
		return nil
	}
	w := int(img.width)
	h := int(img.height)
	screen_dc := win32.GetDC(nil)
	if screen_dc == nil {return nil}
	defer win32.ReleaseDC(nil, screen_dc)

	bmi: win32.BITMAPINFO
	bmi.bmiHeader.biSize = size_of(win32.BITMAPINFOHEADER)
	bmi.bmiHeader.biWidth = win32.LONG(w)
	bmi.bmiHeader.biHeight = -win32.LONG(h)
	bmi.bmiHeader.biPlanes = 1
	bmi.bmiHeader.biBitCount = 32
	bmi.bmiHeader.biCompression = win32.BI_RGB

	raw_bits: win32.PVOID
	color_bmp := win32.CreateDIBSection(screen_dc, &bmi, win32.DIB_RGB_COLORS, &raw_bits, nil, 0)
	if color_bmp == nil || raw_bits == nil {return nil}
	defer win32.DeleteObject(win32.HGDIOBJ(color_bmp))

	dst := cast([^]u8)raw_bits
	for i in 0 ..< w * h {
		dst[i * 4 + 0] = img.pixels[i * 4 + 2]
		dst[i * 4 + 1] = img.pixels[i * 4 + 1]
		dst[i * 4 + 2] = img.pixels[i * 4 + 0]
		dst[i * 4 + 3] = img.pixels[i * 4 + 3]
	}

	mask_bmp := win32.CreateBitmap(win32.c_int(w), win32.c_int(h), 1, 1, nil)
	if mask_bmp == nil {return nil}
	defer win32.DeleteObject(win32.HGDIOBJ(mask_bmp))

	ii := win32.ICONINFO{
		fIcon    = false,
		xHotspot = win32.DWORD(clamp(img.hot_x, 0, i32(w - 1))),
		yHotspot = win32.DWORD(clamp(img.hot_y, 0, i32(h - 1))),
		hbmMask  = mask_bmp,
		hbmColor = color_bmp,
	}
	return win32.HCURSOR(win32.CreateIconIndirect(&ii))
}

@(private)
win32_apply_output :: proc(data: rawptr, handle: Window_Handle, out: ^Output) {
	b := cast(^Win32_Backend)data
	w := win32_find_window(b, handle)
	if w == nil || out == nil {return}

	if out.custom_cursor.active {
		c := out.custom_cursor
		same := w.custom_hcursor != nil &&
			w.custom_cur_ptr == raw_data(c.pixels) &&
			w.custom_cur_len == len(c.pixels) &&
			w.custom_cur_w == c.width &&
			w.custom_cur_h == c.height &&
			w.custom_cur_hot_x == c.hot_x &&
			w.custom_cur_hot_y == c.hot_y &&
			w.custom_cur_dpi == w.dpi
		if !same {
			if hcur := win32_create_custom_cursor(c); hcur != nil {
				if w.custom_hcursor != nil {win32.DestroyCursor(w.custom_hcursor)}
				w.custom_hcursor = hcur
				w.current_hcursor = hcur
				w.custom_cur_ptr = raw_data(c.pixels)
				w.custom_cur_len = len(c.pixels)
				w.custom_cur_w = c.width
				w.custom_cur_h = c.height
				w.custom_cur_hot_x = c.hot_x
				w.custom_cur_hot_y = c.hot_y
				w.custom_cur_dpi = w.dpi
				if w.pointer_inside {win32.SetCursor(hcur)}
			}
		}
	} else if out.cursor != w.current_cursor || w.custom_hcursor != nil {
		if w.custom_hcursor != nil {
			win32.DestroyCursor(w.custom_hcursor)
			w.custom_hcursor = nil
			w.custom_cur_ptr = nil
			w.custom_cur_len = 0
		}
		w.current_cursor = out.cursor
		if out.cursor == .None {
			w.current_hcursor = nil
		} else {
			w.current_hcursor = win32.LoadCursorW(nil, win32_make_int_resource(win32_cursor_resource_id(out.cursor)))
		}
		if w.pointer_inside {
			win32.SetCursor(w.current_hcursor)
		}
	}

	// Update IME enable/disable (disabled in password fields, Qt qwindowsinputcontext.cpp:266-277)
	// and composition/candidate position when text input is active.
	if w.hwnd != nil {
		want_ime_disabled := out.text_input.active && out.text_input.input_kind == .Password
		if want_ime_disabled != w.ime_disabled {
			w.ime_disabled = want_ime_disabled
			if want_ime_disabled {
				_ = ImmAssociateContext(w.hwnd, nil)
			} else {
				_ = ImmAssociateContextEx(w.hwnd, nil, IACE_DEFAULT)
			}
		}
		if out.text_input.clear_composition {
			if himc := ImmGetContext(w.hwnd); himc != nil {
				ImmNotifyIME(himc, NI_COMPOSITIONSTR, CPS_CANCEL, 0)
				ImmReleaseContext(w.hwnd, himc)
			}
		}
		if out.text_input.active {
			if himc := ImmGetContext(w.hwnd); himc != nil {
				scale := w.geom.scale > 0 ? w.geom.scale : 1.0
				px := win32.LONG(math.round(out.text_input.cursor_x * scale))
				py := win32.LONG(math.round((out.text_input.y + out.text_input.h) * scale))
				cf := COMPOSITIONFORM{
					dwStyle      = CFS_POINT,
					ptCurrentPos = {px, py},
				}
				ImmSetCompositionWindow(himc, &cf)
				cand := CANDIDATEFORM{
					dwIndex      = 0,
					dwStyle      = CFS_EXCLUDE,
					ptCurrentPos = {px, py},
					rcArea       = {
						win32.LONG(math.round(out.text_input.x * scale)),
						win32.LONG(math.round(out.text_input.y * scale)),
						win32.LONG(math.round((out.text_input.x + out.text_input.w) * scale)),
						py,
					},
				}
				ImmSetCandidateWindow(himc, &cand)
				ImmReleaseContext(w.hwnd, himc)
			}
		}
	}
}

// -----------------------------------------------------------------------------
// Clipboard (CF_UNICODETEXT)
// -----------------------------------------------------------------------------

@(private)
win32_clipboard_owner :: proc(b: ^Win32_Backend) -> win32.HWND {
	if b != nil && len(b.windows) > 0 {return b.windows[0].hwnd}
	return nil
}

@(private)
win32_open_clipboard_retry :: proc(owner: win32.HWND) -> bool {
	for _ in 0 ..< 3 {
		if win32.OpenClipboard(owner) {return true}
		win32.Sleep(5)
	}
	return false
}

@(private)
win32_clipboard_format_for_mime :: proc(mime: string) -> (fmt_id: win32.UINT, is_unicode_text: bool) {
	if mime == "text/plain" || mime == "text/plain;charset=utf-8" || mime == "UTF8_STRING" {
		return win32.CF_UNICODETEXT, true
	}
	if len(mime) == 0 {return 0, false}
	return win32.RegisterClipboardFormatW(win32.utf8_to_wstring(mime, context.temp_allocator)), false
}

@(private)
win32_clipboard_has_text :: proc(data: rawptr, kind: Clipboard_Kind) -> bool {
	if kind != .Clipboard {return false}
	return bool(win32.IsClipboardFormatAvailable(win32.CF_UNICODETEXT))
}

@(private)
win32_clipboard_get_text :: proc(data: rawptr, kind: Clipboard_Kind, alloc: mem.Allocator) -> (string, bool) {
	if kind != .Clipboard {return "", false}
	b := cast(^Win32_Backend)data
	if !win32_open_clipboard_retry(win32_clipboard_owner(b)) {return "", false}
	defer win32.CloseClipboard()

	h := win32.GetClipboardData(win32.CF_UNICODETEXT)
	if h == nil {return "", false}
	ptr := cast([^]u16)win32.GlobalLock(win32.HGLOBAL(h))
	if ptr == nil {return "", false}
	defer win32.GlobalUnlock(win32.HGLOBAL(h))

	n := 0
	for ptr[n] != 0 {n += 1}
	if n == 0 {return "", true}
	raw_utf8, err := win32.utf16_to_utf8_alloc(ptr[:n], context.temp_allocator)
	if err != nil {return "", false}
	// Normalize \r\n -> \n (Qt qwindowsmimeregistry.cpp:377-520).
	out, was_alloc := strings.replace_all(raw_utf8, "\r\n", "\n", alloc)
	if !was_alloc {
		cloned, cerr := strings.clone(out, alloc)
		if cerr != nil {return "", false}
		return cloned, true
	}
	return out, true
}

@(private)
win32_clipboard_set_text :: proc(data: rawptr, kind: Clipboard_Kind, text: string) -> bool {
	if kind != .Clipboard {return false}
	b := cast(^Win32_Backend)data
	if !win32_open_clipboard_retry(win32_clipboard_owner(b)) {return false}
	defer win32.CloseClipboard()

	win32.EmptyClipboard()
	return win32_clipboard_put_unicode(text)
}

@(private)
win32_unicode_transfer_text :: proc(text: string) -> []u16 {
	// Normalize lone \n -> \r\n for Windows apps (Notepad, Win32 edit controls).
	norm := strings.builder_make(0, len(text) + 16, context.temp_allocator)
	for i := 0; i < len(text); i += 1 {
		if text[i] == '\n' && (i == 0 || text[i - 1] != '\r') {
			strings.write_byte(&norm, '\r')
		}
		strings.write_byte(&norm, text[i])
	}
	return win32.utf8_to_utf16(strings.to_string(norm), context.temp_allocator)
}

@(private)
win32_clipboard_put_unicode :: proc(text: string) -> bool {
	wbuf := win32_unicode_transfer_text(text)
	byte_len := (len(wbuf) + 1) * size_of(u16)
	hmem := win32.GlobalAlloc(win32.GMEM_MOVEABLE, win32.SIZE_T(byte_len))
	if hmem == nil {return false}
	dst := cast([^]u16)win32.GlobalLock(win32.HGLOBAL(hmem))
	if dst == nil {
		win32.GlobalFree(hmem)
		return false
	}
	if len(wbuf) > 0 {copy(dst[:len(wbuf)], wbuf)}
	dst[len(wbuf)] = 0
	win32.GlobalUnlock(win32.HGLOBAL(hmem))

	if win32.SetClipboardData(win32.CF_UNICODETEXT, win32.HANDLE(hmem)) == nil {
		win32.GlobalFree(hmem)
		return false
	}
	return true
}

@(private)
win32_clipboard_get :: proc(data: rawptr, kind: Clipboard_Kind, mime: string, alloc: mem.Allocator) -> ([]u8, bool) {
	if kind != .Clipboard {return nil, false}
	fmt_id, is_text := win32_clipboard_format_for_mime(mime)
	if fmt_id == 0 {return nil, false}
	if is_text {
		s, ok := win32_clipboard_get_text(data, kind, alloc)
		if !ok {return nil, false}
		return transmute([]u8)s, true
	}
	b := cast(^Win32_Backend)data
	if !win32_open_clipboard_retry(win32_clipboard_owner(b)) {return nil, false}
	defer win32.CloseClipboard()

	h := win32.GetClipboardData(fmt_id)
	if h == nil {return nil, false}
	sz := int(win32.GlobalSize(win32.HGLOBAL(h)))
	if sz <= 0 {return nil, false}
	ptr := cast([^]u8)win32.GlobalLock(win32.HGLOBAL(h))
	if ptr == nil {return nil, false}
	defer win32.GlobalUnlock(win32.HGLOBAL(h))

	out, err := make([]u8, sz, alloc)
	if err != nil {return nil, false}
	copy(out, ptr[:sz])
	return out, true
}

@(private)
win32_clipboard_set :: proc(data: rawptr, kind: Clipboard_Kind, mimes: []string, provide: Clipboard_Provide_Proc, user_data: rawptr) -> bool {
	if kind != .Clipboard || len(mimes) == 0 || provide == nil {return false}
	b := cast(^Win32_Backend)data
	if !win32_open_clipboard_retry(win32_clipboard_owner(b)) {return false}
	defer win32.CloseClipboard()

	win32.EmptyClipboard()
	wrote_any := false
	for mime in mimes {
		fmt_id, is_text := win32_clipboard_format_for_mime(mime)
		if fmt_id == 0 {continue}
		payload, ok := provide(mime, user_data, context.temp_allocator)
		if !ok {continue}
		if is_text {
			if win32_clipboard_put_unicode(string(payload)) {wrote_any = true}
		} else if len(payload) > 0 {
			hmem := win32.GlobalAlloc(win32.GMEM_MOVEABLE, win32.SIZE_T(len(payload)))
			if hmem == nil {continue}
			dst := cast([^]u8)win32.GlobalLock(win32.HGLOBAL(hmem))
			if dst == nil {
				win32.GlobalFree(hmem)
				continue
			}
			copy(dst[:len(payload)], payload)
			win32.GlobalUnlock(win32.HGLOBAL(hmem))
			if win32.SetClipboardData(fmt_id, win32.HANDLE(hmem)) != nil {
				wrote_any = true
			} else {
				win32.GlobalFree(hmem)
			}
		}
	}
	return wrote_any
}

@(private)
win32_shutdown :: proc(data: rawptr) {
	b := cast(^Win32_Backend)data
	if b == nil {return}
	for len(b.windows) > 0 {
		win32_destroy_window(b, b.windows[len(b.windows) - 1].handle)
	}
	delete(b.windows)
	for ev in b.deferred_events {win32_free_deferred_drop(b, ev)}
	delete(b.deferred_events)
	if b.wake_event != nil {
		win32.CloseHandle(b.wake_event)
		b.wake_event = nil
	}
	if b.ole_inited {
		OleUninitialize()
		b.ole_inited = false
	}
	alloc := b.allocator
	free(b, alloc)
}

// -----------------------------------------------------------------------------
// Input helpers
// -----------------------------------------------------------------------------

@(private)
win32_current_modifiers :: proc(b: ^Win32_Backend = nil) -> Modifiers {
	mods: Modifiers
	if (u16(win32.GetKeyState(win32.VK_SHIFT)) & 0x8000) != 0   {mods += {.Shift}}
	ctrl_down := (u16(win32.GetKeyState(win32.VK_CONTROL)) & 0x8000) != 0
	alt_down := (u16(win32.GetKeyState(win32.VK_MENU)) & 0x8000) != 0
	ralt_down := (u16(win32.GetKeyState(win32.VK_RMENU)) & 0x8000) != 0
	rctrl_down := (u16(win32.GetKeyState(win32.VK_RCONTROL)) & 0x8000) != 0
	// AltGr on Windows synthesizes LCtrl+RAlt; suppress Ctrl when AltGr is active
	// (matches Qt qwindowskeymapper.cpp:963-966).
	if b != nil && b.seen_altgr && ralt_down && !rctrl_down {
		ctrl_down = false
	}
	if ctrl_down {mods += {.Ctrl}}
	if alt_down  {mods += {.Alt}}
	if ((u16(win32.GetKeyState(win32.VK_LWIN)) | u16(win32.GetKeyState(win32.VK_RWIN))) & 0x8000) != 0 {
		mods += {.Super}
	}
	return mods
}

// Check if a mouse message was synthesized by Windows from touch/pen input
// (matches Qt qwindowspointerhandler.cpp:729-737).
@(private)
win32_is_synthesized_mouse :: proc() -> bool {
	extra := u32(uintptr(win32.GetMessageExtraInfo()))
	return (extra & 0xFFFFFF00) == 0xFF515700
}

// Populate Event_Key.text without mutating the OS dead-key state (flag 0x4 on Win10 1607+).
@(private)
win32_key_text :: proc(vk: win32.WPARAM, sc: u32, out: ^[32]u8) -> u8 {
	kbd: [256]win32.BYTE
	if !win32.GetKeyboardState(&kbd[0]) {return 0}
	wbuf: [8]u16
	// Bit 2 (0x4): do not change keyboard state (preserves dead-key buffer).
	n := win32.ToUnicode(win32.UINT(vk), win32.UINT(sc), &kbd[0], raw_data(wbuf[:]), win32.INT(len(wbuf)), 0x4)
	if n == 0 && (kbd[win32.VK_CONTROL] & 0x80) != 0 {
		// Retry with Ctrl cleared so Ctrl+key still resolves base character (Qt :563-568).
		kbd[win32.VK_CONTROL] = 0
		kbd[win32.VK_LCONTROL] = 0
		kbd[win32.VK_RCONTROL] = 0
		n = win32.ToUnicode(win32.UINT(vk), win32.UINT(sc), &kbd[0], raw_data(wbuf[:]), win32.INT(len(wbuf)), 0x4)
	}
	if n <= 0 {return 0}
	if n == 1 && (wbuf[0] < 0x20 || wbuf[0] == 0x7F) {return 0}
	s, err := win32.utf16_to_utf8_alloc(wbuf[:int(n)], context.temp_allocator)
	if err != nil || len(s) == 0 || len(s) > len(out) {return 0}
	copy(out[:len(s)], s)
	return u8(len(s))
}

@(private)
win32_lparam_pos :: proc(w: ^Win32_Window, lparam: win32.LPARAM) -> (x, y: f32) {
	px := i16(win32.LOWORD(u32(lparam)))
	py := i16(win32.HIWORD(u32(lparam)))
	scale := w.geom.scale > 0 ? w.geom.scale : 1.0
	return f32(px) / scale, f32(py) / scale
}

@(private)
win32_vk_to_key :: proc(vk: win32.WPARAM, lparam: win32.LPARAM) -> Key {
	extended := (u32(lparam) & (1 << 24)) != 0
	sc := (u32(lparam) >> 16) & 0xFF
	switch vk {
	case win32.VK_SPACE:     return .Space
	case win32.VK_RETURN:    return extended ? .Keypad_Enter : .Enter
	case win32.VK_TAB:       return .Tab
	case win32.VK_BACK:      return .Backspace
	case win32.VK_DELETE:    return .Delete
	case win32.VK_INSERT:    return .Insert
	case win32.VK_ESCAPE:    return .Escape
	case win32.VK_LEFT:      return .Left
	case win32.VK_RIGHT:     return .Right
	case win32.VK_UP:        return .Up
	case win32.VK_DOWN:      return .Down
	case win32.VK_HOME:      return .Home
	case win32.VK_END:       return .End
	case win32.VK_PRIOR:     return .Page_Up
	case win32.VK_NEXT:      return .Page_Down
	case win32.VK_SHIFT:
		mapped := win32.MapVirtualKeyW(win32.UINT(sc), win32.MAPVK_VSC_TO_VK_EX)
		return mapped == win32.VK_RSHIFT ? .Right_Shift : .Left_Shift
	case win32.VK_CONTROL:   return extended ? .Right_Ctrl : .Left_Ctrl
	case win32.VK_MENU:      return extended ? .Right_Alt : .Left_Alt
	case win32.VK_LWIN:      return .Left_Super
	case win32.VK_RWIN:      return .Right_Super
	case win32.VK_APPS:      return .Menu
	case win32.VK_F1:        return .F1
	case win32.VK_F2:        return .F2
	case win32.VK_F3:        return .F3
	case win32.VK_F4:        return .F4
	case win32.VK_F5:        return .F5
	case win32.VK_F6:        return .F6
	case win32.VK_F7:        return .F7
	case win32.VK_F8:        return .F8
	case win32.VK_F9:        return .F9
	case win32.VK_F10:       return .F10
	case win32.VK_F11:       return .F11
	case win32.VK_F12:       return .F12
	case 'A': return .A; case 'B': return .B; case 'C': return .C; case 'D': return .D
	case 'E': return .E; case 'F': return .F; case 'G': return .G; case 'H': return .H
	case 'I': return .I; case 'J': return .J; case 'K': return .K; case 'L': return .L
	case 'M': return .M; case 'N': return .N; case 'O': return .O; case 'P': return .P
	case 'Q': return .Q; case 'R': return .R; case 'S': return .S; case 'T': return .T
	case 'U': return .U; case 'V': return .V; case 'W': return .W; case 'X': return .X
	case 'Y': return .Y; case 'Z': return .Z
	case '0', win32.VK_NUMPAD0: return .Num_0
	case '1', win32.VK_NUMPAD1: return .Num_1
	case '2', win32.VK_NUMPAD2: return .Num_2
	case '3', win32.VK_NUMPAD3: return .Num_3
	case '4', win32.VK_NUMPAD4: return .Num_4
	case '5', win32.VK_NUMPAD5: return .Num_5
	case '6', win32.VK_NUMPAD6: return .Num_6
	case '7', win32.VK_NUMPAD7: return .Num_7
	case '8', win32.VK_NUMPAD8: return .Num_8
	case '9', win32.VK_NUMPAD9: return .Num_9
	case win32.VK_OEM_MINUS, win32.VK_SUBTRACT: return .Minus
	case win32.VK_OEM_PLUS, win32.VK_ADD:       return .Equal
	case win32.VK_OEM_4:      return .Left_Bracket
	case win32.VK_OEM_6:      return .Right_Bracket
	case win32.VK_OEM_5:      return .Backslash
	case win32.VK_OEM_1:      return .Semicolon
	case win32.VK_OEM_7:      return .Apostrophe
	case win32.VK_OEM_3:      return .Grave
	case win32.VK_OEM_COMMA:  return .Comma
	case win32.VK_OEM_PERIOD, win32.VK_DECIMAL: return .Period
	case win32.VK_OEM_2, win32.VK_DIVIDE:       return .Slash
	}
	return .None
}

// -----------------------------------------------------------------------------
// WndProc
// -----------------------------------------------------------------------------

@(private)
win32_wnd_proc :: proc "system" (hwnd: win32.HWND, msg: win32.UINT, wparam: win32.WPARAM, lparam: win32.LPARAM) -> win32.LRESULT {
	context = runtime.default_context()

	if msg == win32.WM_NCCREATE {
		cs := cast(^win32.CREATESTRUCTW)rawptr(uintptr(lparam))
		if cs != nil && cs.lpCreateParams != nil {
			win32.SetWindowLongPtrW(hwnd, win32.GWLP_USERDATA, win32.LONG_PTR(uintptr(cs.lpCreateParams)))
		}
		if win32_msg_taskbar_created != 0 && msg == win32_msg_taskbar_created {
		if win32_tray_recreate_handler != nil {
			win32_tray_recreate_handler(hwnd)
		}
		return 0
	}

	return win32.DefWindowProcW(hwnd, msg, wparam, lparam)
	}

	w := cast(^Win32_Window)rawptr(uintptr(win32.GetWindowLongPtrW(hwnd, win32.GWLP_USERDATA)))
	if w == nil || w.backend == nil {
		if win32_msg_taskbar_created != 0 && msg == win32_msg_taskbar_created {
		if win32_tray_recreate_handler != nil {
			win32_tray_recreate_handler(hwnd)
		}
		return 0
	}

	return win32.DefWindowProcW(hwnd, msg, wparam, lparam)
	}
	b := w.backend

	switch msg {
	case win32.WM_GETOBJECT:
		if win32_uia_get_object_handler != nil {
			if res, handled := win32_uia_get_object_handler(hwnd, wparam, lparam); handled {
				return res
			}
		}

	case win32.WM_ERASEBKGND:
		// Never let GDI erase background (matches Qt qwindowswindow.cpp:2556 & Rune frame.rs:247).
		return 1

	case win32.WM_WINDOWPOSCHANGING:
		// Add SWP_NOCOPYBITS during resize to eliminate GDI bit-blit jitter (Qt qwindowswindow.cpp:2985-2986).
		wp := cast(^win32.WINDOWPOS)rawptr(uintptr(lparam))
		if wp != nil && (wp.flags & win32.SWP_NOSIZE) == 0 {
			wp.flags |= win32.SWP_NOCOPYBITS
		}
		if win32_msg_taskbar_created != 0 && msg == win32_msg_taskbar_created {
		if win32_tray_recreate_handler != nil {
			win32_tray_recreate_handler(hwnd)
		}
		return 0
	}

	return win32.DefWindowProcW(hwnd, msg, wparam, lparam)

	case win32.WM_INPUTLANGCHANGE:
		b.seen_altgr = false
		if win32_msg_taskbar_created != 0 && msg == win32_msg_taskbar_created {
		if win32_tray_recreate_handler != nil {
			win32_tray_recreate_handler(hwnd)
		}
		return 0
	}

	return win32.DefWindowProcW(hwnd, msg, wparam, lparam)

	case win32.WM_CAPTURECHANGED:
		if b.captured_hwnd == hwnd {
			b.captured_hwnd = nil
		}
		return 0

	case win32.WM_NCLBUTTONDOWN:
		// DefWindowProcW stalls for ~500ms on titlebar/border press waiting for a WM_MOUSEMOVE
		// before entering WM_ENTERSIZEMOVE (where WM_TIMER/modal ticks run). Posting a zero-delta
		// WM_MOUSEMOVE at the exact current cursor position eliminates that stall immediately
		// without moving or resizing the window (same technique as SDL_windowsevents.c:1689).
		is_nc_drag := wparam == win32.HTCAPTION || (wparam >= win32.HTLEFT && wparam <= win32.HTBOTTOMRIGHT)
		if is_nc_drag && w.created && b.modal_frame_hook != nil {
			pt: win32.POINT
			if win32.GetCursorPos(&pt) {
				win32.ScreenToClient(hwnd, &pt)
				lp := win32.LPARAM(u32(u16(i16(pt.x))) | (u32(u16(i16(pt.y))) << 16))
				_ = win32.PostMessageW(hwnd, win32.WM_MOUSEMOVE, 0, lp)
			}
			prev_nc := w.in_nc_modal
			w.in_nc_modal = true
			win32_modal_schedule_tick(w, 0)
			res := win32.DefWindowProcW(hwnd, msg, wparam, lparam)
			w.in_nc_modal = prev_nc
			if !w.in_nc_modal && !w.in_size_move {
				win32_modal_stop_tick(w)
			}
			return res
		}
		return win32.DefWindowProcW(hwnd, msg, wparam, lparam)

	case win32.WM_ENTERSIZEMOVE:
		w.in_size_move = true
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Hit_Test{}})
		if w.created && b.modal_frame_hook != nil {
			win32_modal_schedule_tick(w, 0)
		}
		return 0

	case win32.WM_EXITSIZEMOVE:
		w.in_size_move = false
		if !w.in_nc_modal {win32_modal_stop_tick(w)}
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Moved{}})
		return 0

	case WIN32_MODAL_TICK_MSG:
		w.modal_tick_posted = false
		if (!w.in_size_move && !w.in_nc_modal) || !w.created || b.modal_frame_hook == nil {
			win32_modal_stop_tick(w)
			return 0
		}
		qs := win32.GetQueueStatus(win32.QS_INPUT)
		if (qs >> 16) != 0 {
			w.modal_timer_active = win32.SetTimer(w.hwnd, WIN32_MODAL_TICK_TIMER_ID, 10, nil) != 0
			return 0
		}
		next_ms := b.modal_frame_hook(b.modal_frame_user)
		win32_modal_schedule_tick(w, next_ms)
		return 0

	case win32.WM_TIMER:
		if wparam == WIN32_MODAL_TICK_TIMER_ID {
			if (!w.in_size_move && !w.in_nc_modal) || !w.created || b.modal_frame_hook == nil {
				win32_modal_stop_tick(w)
				return 0
			}
			next_ms := b.modal_frame_hook(b.modal_frame_user)
			win32_modal_schedule_tick(w, next_ms)
			return 0
		}

	case win32.WM_SIZE:
		if wparam == win32.SIZE_MINIMIZED {
			win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Minimized{}})
			win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_State{states = {.Minimized}}})
			return 0
		}
		states: Window_State_Flags
		if wparam == win32.SIZE_MAXIMIZED {states += {.Maximized}}
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_State{states = states}})

		changed, shrank := win32_update_geometry(w)
		if changed {
			win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Resize{geometry = w.geom}})
			if shrank {
				// QTBUG-32121: Windows does not send WM_PAINT when shrinking; synthesize expose.
				win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Expose{}})
			}
			// Synchronous live resize inside Windows' modal size/move loop (matches Qt qwindowswindow.cpp:2455 & egui #903).
			if w.created && b.modal_frame_hook != nil {
				next_ms := b.modal_frame_hook(b.modal_frame_user)
				if w.in_size_move {
					win32_modal_schedule_tick(w, next_ms)
				}
			}
		}
		return 0

	case win32.WM_PAINT:
		// QTBUG-75455: suppress WM_PAINT sent to invisible WS_EX_LAYERED windows.
		if !w.visible && w.transparent {return 0}
		if !win32.GetUpdateRect(hwnd, nil, false) {
			return 0
		}
		ps: win32.PAINTSTRUCT
		paint_dc := win32.BeginPaint(hwnd, &ps)
		w.paint_dc = paint_dc
		defer {
			w.paint_dc = nil
			win32.EndPaint(hwnd, &ps)
		}
		if w.created && b.modal_frame_hook != nil && w.in_size_move {
			win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Expose{}})
			next_ms := b.modal_frame_hook(b.modal_frame_user)
			win32_modal_schedule_tick(w, next_ms)
		} else if w.presenter != nil && w.presenter.has_presented && !w.transparent {
			// Blit the already-rendered DIB into the invalidated region immediately.
			dirty := [1]Damage_Rect{{
				left   = int(ps.rcPaint.left),
				top    = int(ps.rcPaint.top),
				right  = int(ps.rcPaint.right),
				bottom = int(ps.rcPaint.bottom),
			}}
			_ = win32_dib_blit_to_dc(w.presenter, paint_dc, dirty[:])
			// If a manual-loop app without build_ui grew past the DIB size, fill
			// uncovered margin with the DIB's edge pixel rather than black.
			if int(ps.rcPaint.right) > w.presenter.width || int(ps.rcPaint.bottom) > w.presenter.height {
				edge_argb := w.presenter.bits[w.presenter.width * w.presenter.height - 1]
				r := (edge_argb >> 16) & 0xFF
				g := (edge_argb >> 8) & 0xFF
				bl := edge_argb & 0xFF
				brush := win32.CreateSolidBrush(win32.COLORREF(r | (g << 8) | (bl << 16)))
				if brush != nil {
					if int(ps.rcPaint.right) > w.presenter.width {
						rr := win32.RECT{win32.LONG(w.presenter.width), ps.rcPaint.top, ps.rcPaint.right, ps.rcPaint.bottom}
						win32.FillRect(paint_dc, &rr, brush)
					}
					if int(ps.rcPaint.bottom) > w.presenter.height {
						rb := win32.RECT{ps.rcPaint.left, win32.LONG(w.presenter.height), ps.rcPaint.right, ps.rcPaint.bottom}
						win32.FillRect(paint_dc, &rb, brush)
					}
					win32.DeleteObject(win32.HGDIOBJ(brush))
				}
			}
		} else {
			win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Expose{}})
		}
		return 0

	case win32.WM_NCACTIVATE:
		// Prevent DefWindowProc from painting a ghost title bar on borderless windows (QTBUG-127116).
		if w.borderless {return 1}

	case win32.WM_MOUSEACTIVATE:
		if w.role == .Tooltip || w.role == .Popup {
			return MA_NOACTIVATE
		}

	case win32.WM_ACTIVATE:
		if win32.LOWORD(u32(wparam)) != 0 && w.modal_child != nil && w.modal_child.hwnd != nil {
			win32.SetForegroundWindow(w.modal_child.hwnd)
			fwi := FLASHWINFO{
				cbSize  = size_of(FLASHWINFO),
				hwnd    = w.modal_child.hwnd,
				dwFlags = FLASHW_ALL,
				uCount  = 2,
			}
			_ = FlashWindowEx(&fwi)
			return 0
		}

	case win32.WM_GETMINMAXINFO:
		mmi := cast(^win32.MINMAXINFO)rawptr(uintptr(lparam))
		if mmi != nil {
			// QTBUG-129791: clamp maximized borderless WS_POPUP windows to monitor work area.
			if w.borderless && w.role == .Toplevel {
				if mon := win32.MonitorFromWindow(hwnd, .MONITOR_DEFAULTTONEAREST); mon != nil {
					mi := win32.MONITORINFO{cbSize = size_of(win32.MONITORINFO)}
					if win32.GetMonitorInfoW(mon, &mi) {
						mmi.ptMaxPosition.x = mi.rcWork.left - mi.rcMonitor.left
						mmi.ptMaxPosition.y = mi.rcWork.top - mi.rcMonitor.top
						mmi.ptMaxSize.x = mi.rcWork.right - mi.rcWork.left
						mmi.ptMaxSize.y = mi.rcWork.bottom - mi.rcWork.top
					}
				}
			}
			if w.min_w > 0 || w.min_h > 0 || w.max_w > 0 || w.max_h > 0 {
				scale := w.geom.scale > 0 ? w.geom.scale : 1.0
				style := win32.DWORD(win32.GetWindowLongPtrW(hwnd, win32.GWL_STYLE))
				ex_style := win32.DWORD(win32.GetWindowLongPtrW(hwnd, win32.GWL_EXSTYLE))
				dpi := w.dpi > 0 ? win32.UINT(w.dpi) : 96
				if w.min_w > 0 || w.min_h > 0 {
					r := win32.RECT{0, 0, win32.LONG(math.round(f32(w.min_w) * scale)), win32.LONG(math.round(f32(w.min_h) * scale))}
					win32.AdjustWindowRectExForDpi(&r, style, false, ex_style, dpi)
					if w.min_w > 0 {mmi.ptMinTrackSize.x = r.right - r.left}
					if w.min_h > 0 {mmi.ptMinTrackSize.y = r.bottom - r.top}
				}
				if w.max_w > 0 || w.max_h > 0 {
					r := win32.RECT{0, 0, win32.LONG(math.round(f32(w.max_w) * scale)), win32.LONG(math.round(f32(w.max_h) * scale))}
					win32.AdjustWindowRectExForDpi(&r, style, false, ex_style, dpi)
					if w.max_w > 0 {mmi.ptMaxTrackSize.x = r.right - r.left}
					if w.max_h > 0 {mmi.ptMaxTrackSize.y = r.bottom - r.top}
				}
			}
			return 0
		}

	case win32.WM_GETDPISCALEDSIZE:
		sz := cast(^win32.SIZE)rawptr(uintptr(lparam))
		new_dpi := u32(wparam)
		if sz != nil && new_dpi > 0 && w.geom.logical_w > 0 && w.geom.logical_h > 0 {
			new_scale := f32(new_dpi) / 96.0
			r := win32.RECT{
				0, 0,
				win32.LONG(math.round(f32(w.geom.logical_w) * new_scale)),
				win32.LONG(math.round(f32(w.geom.logical_h) * new_scale)),
			}
			if !w.borderless {
				style := win32.DWORD(win32.GetWindowLongPtrW(hwnd, win32.GWL_STYLE))
				ex_style := win32.DWORD(win32.GetWindowLongPtrW(hwnd, win32.GWL_EXSTYLE))
				win32.AdjustWindowRectExForDpi(&r, style, false, ex_style, win32.UINT(new_dpi))
			}
			sz.cx = r.right - r.left
			sz.cy = r.bottom - r.top
			return 1
		}

	case win32.WM_DISPLAYCHANGE:
		win32_emit(b, Event{window = INVALID_WINDOW, timestamp_ns = win32_now_ns(), payload = Event_Metrics_Changed{}})
		return 0

	case win32.WM_DPICHANGED:
		suggested := cast(^win32.RECT)rawptr(uintptr(lparam))
		if suggested != nil {
			win32.SetWindowPos(hwnd, nil,
				win32.c_int(suggested.left), win32.c_int(suggested.top),
				win32.c_int(suggested.right - suggested.left), win32.c_int(suggested.bottom - suggested.top),
				win32.SWP_NOZORDER | win32.SWP_NOACTIVATE)
		}
		_, _ = win32_update_geometry(w)
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Metrics_Changed{}})
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Resize{geometry = w.geom}})
		if w.created && b.modal_frame_hook != nil {
			next_ms := b.modal_frame_hook(b.modal_frame_user)
			if w.in_size_move {
				win32_modal_schedule_tick(w, next_ms)
			}
		}
		return 0

	case win32.WM_CLOSE:
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Close{}})
		return 0

	case win32.WM_SETFOCUS:
		if w.modal_child != nil && w.modal_child.hwnd != nil {
			win32.SetForegroundWindow(w.modal_child.hwnd)
			return 0
		}
		w.focused = true
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Focus{focused = true}})
		return 0

	case win32.WM_KILLFOCUS:
		w.focused = false
		w.high_surrogate = 0
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Window_Focus{focused = false}})
		return 0

	case win32.WM_SETCURSOR:
		if win32.LOWORD(u32(lparam)) == win32.HTCLIENT && w.current_hcursor != nil {
			win32.SetCursor(w.current_hcursor)
			return 1
		}

	case win32.WM_MOUSEMOVE:
		if win32_is_synthesized_mouse() {return 0}
		px := i16(win32.LOWORD(u32(lparam)))
		py := i16(win32.HIWORD(u32(lparam)))
		if wparam == 0 && w.pointer_inside && w.has_last_mouse && px == w.last_mouse_px && py == w.last_mouse_py {
			return 0
		}
		w.last_mouse_px = px
		w.last_mouse_py = py
		w.has_last_mouse = true
		x, y := win32_lparam_pos(w, lparam)
		if !w.tracking_mouse {
			tme := win32.TRACKMOUSEEVENT{
				cbSize    = size_of(win32.TRACKMOUSEEVENT),
				dwFlags   = win32.TME_LEAVE,
				hwndTrack = hwnd,
			}
			win32.TrackMouseEvent(&tme)
			w.tracking_mouse = true
			if !w.pointer_inside {
				w.pointer_inside = true
				win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Pointer_Enter{x = x, y = y, kind = .Mouse}})
			}
		}
		left_down := (wparam & win32.MK_LBUTTON) != 0
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Pointer_Move{x = x, y = y, kind = .Mouse, left_down = left_down}})
		return 0

	case win32.WM_MOUSELEAVE:
		w.tracking_mouse = false
		w.pointer_inside = false
		w.has_last_mouse = false
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Pointer_Leave{kind = .Mouse}})
		return 0

	case win32.WM_LBUTTONDOWN, win32.WM_LBUTTONDBLCLK, win32.WM_LBUTTONUP,
	     win32.WM_RBUTTONDOWN, win32.WM_RBUTTONDBLCLK, win32.WM_RBUTTONUP,
	     win32.WM_MBUTTONDOWN, win32.WM_MBUTTONDBLCLK, win32.WM_MBUTTONUP,
	     win32.WM_XBUTTONDOWN, win32.WM_XBUTTONDBLCLK, win32.WM_XBUTTONUP:
		if win32_is_synthesized_mouse() {return 0}
		x, y := win32_lparam_pos(w, lparam)
		mods := win32_current_modifiers(b)
		if msg == win32.WM_LBUTTONDOWN && mods == {} && w.hit_test != nil &&
		   (wparam & (win32.MK_RBUTTON | win32.MK_MBUTTON | win32.MK_XBUTTON1 | win32.MK_XBUTTON2)) == 0 &&
		   b.captured_hwnd == nil {
			region := w.hit_test(w.hit_user, {x, y})
			if region == .Draggable && win32_start_system_move(b, w.handle) {return 0}
			if edge, resize := window_hit_resize_edge(region); resize && .Resizable in w.flags &&
			   win32_start_system_resize(b, w.handle, edge) {return 0}
		}
		btn: Mouse_Button
		pressed: bool
		clicks: u8 = 1
		switch msg {
		case win32.WM_LBUTTONDOWN:   btn, pressed = .Left, true
		case win32.WM_LBUTTONDBLCLK: btn, pressed, clicks = .Left, true, 2
		case win32.WM_LBUTTONUP:     btn, pressed = .Left, false
		case win32.WM_RBUTTONDOWN:   btn, pressed = .Right, true
		case win32.WM_RBUTTONDBLCLK: btn, pressed, clicks = .Right, true, 2
		case win32.WM_RBUTTONUP:     btn, pressed = .Right, false
		case win32.WM_MBUTTONDOWN:   btn, pressed = .Middle, true
		case win32.WM_MBUTTONDBLCLK: btn, pressed, clicks = .Middle, true, 2
		case win32.WM_MBUTTONUP:     btn, pressed = .Middle, false
		case win32.WM_XBUTTONDOWN:   btn, pressed = (win32.HIWORD(u32(wparam)) == 1 ? .X1 : .X2), true
		case win32.WM_XBUTTONDBLCLK: btn, pressed, clicks = (win32.HIWORD(u32(wparam)) == 1 ? .X1 : .X2), true, 2
		case win32.WM_XBUTTONUP:     btn, pressed = (win32.HIWORD(u32(wparam)) == 1 ? .X1 : .X2), false
		}
		win32_emit(b, Event{
			window       = w.handle,
			timestamp_ns = win32_now_ns(),
			payload      = Event_Pointer_Button{
				x       = x,
				y       = y,
				button  = btn,
				mods    = mods,
				pressed = pressed,
				clicks  = clicks,
				kind    = .Mouse,
			},
		})
		return 0

	case win32.WM_MOUSEWHEEL, win32.WM_MOUSEHWHEEL:
		pt := win32.POINT{
			win32.LONG(i16(win32.LOWORD(u32(lparam)))),
			win32.LONG(i16(win32.HIWORD(u32(lparam)))),
		}
		win32.ScreenToClient(hwnd, &pt)
		scale := w.geom.scale > 0 ? w.geom.scale : 1.0
		scroll_lines: win32.UINT = 3
		_ = win32.SystemParametersInfoW(win32.SPI_GETWHEELSCROLLLINES, 0, &scroll_lines, 0)
		lines_mult := scroll_lines > 0 && scroll_lines < 100 ? f32(scroll_lines) / 3.0 : 1.0
		delta := (f32(i16(win32.HIWORD(u32(wparam)))) / 120.0) * lines_mult
		dx, dy: f32
		mods := win32_current_modifiers(b)
		if msg == win32.WM_MOUSEHWHEEL {
			// Win32 WM_MOUSEHWHEEL sign is opposite to Qt/Wayland (qwindowspointerhandler.cpp:754-755).
			dx = -delta
		} else if .Alt in mods {
			dx = delta
		} else {
			dy = delta
		}
		win32_emit(b, Event{
			window       = w.handle,
			timestamp_ns = win32_now_ns(),
			payload      = Event_Pointer_Wheel{
				x    = f32(pt.x) / scale,
				y    = f32(pt.y) / scale,
				dx   = dx,
				dy   = dy,
				mods = mods,
			},
		})
		return 0

	case win32.WM_KEYDOWN, win32.WM_SYSKEYDOWN, win32.WM_KEYUP, win32.WM_SYSKEYUP:
		// Detect Windows' synthetic LCtrl+RAlt AltGr sequence (qwindowskeymapper.cpp:908-926).
		if wparam == win32.VK_CONTROL && (u32(lparam) & (1 << 24)) == 0 {
			next_msg: win32.MSG
			if win32.PeekMessageW(&next_msg, hwnd, win32.WM_KEYFIRST, win32.WM_KEYLAST, win32.PM_NOREMOVE) {
				if next_msg.wParam == win32.VK_MENU && (u32(next_msg.lParam) & (1 << 24)) != 0 {
					b.seen_altgr = true
					return 0
				}
			}
		}
		pressed := msg == win32.WM_KEYDOWN || msg == win32.WM_SYSKEYDOWN
		repeat := pressed && ((u32(lparam) & (1 << 30)) != 0)
		sc := (u32(lparam) >> 16) & 0xFF
		key := win32_vk_to_key(wparam, lparam)
		ev_key := Event_Key{
			key      = key,
			scancode = Scancode(sc),
			mods     = win32_current_modifiers(b),
			pressed  = pressed,
			repeat   = repeat,
		}
		if pressed {
			ev_key.text_len = win32_key_text(wparam, sc, &ev_key.text)
		}
		win32_emit(b, Event{
			window       = w.handle,
			timestamp_ns = win32_now_ns(),
			payload      = ev_key,
		})
		if msg == win32.WM_SYSKEYDOWN && (wparam == win32.VK_F4 || wparam == win32.VK_SPACE) {
			if win32_msg_taskbar_created != 0 && msg == win32_msg_taskbar_created {
		if win32_tray_recreate_handler != nil {
			win32_tray_recreate_handler(hwnd)
		}
		return 0
	}

	return win32.DefWindowProcW(hwnd, msg, wparam, lparam)
		}
		return 0

	case win32.WM_CHAR:
		code := u16(wparam)
		if code >= 0xD800 && code <= 0xDBFF {
			w.high_surrogate = code
			return 0
		}
		r: rune
		if code >= 0xDC00 && code <= 0xDFFF {
			if w.high_surrogate != 0 {
				pair := [2]u16{w.high_surrogate, code}
				w.high_surrogate = 0
				runes: [2]rune
				n := utf16.decode_to_utf8(nil, pair[:])
				_ = n
				// Decode surrogate pair directly.
				r = rune(0x10000 + ((u32(pair[0]) - 0xD800) << 10) + (u32(pair[1]) - 0xDC00))
			} else {
				return 0
			}
		} else {
			w.high_surrogate = 0
			r = rune(code)
		}
		if r < 0x20 || r == 0x7F {return 0}
		encoded, enc_len := utf8.encode_rune(r)
		if enc_len > 0 {
			text := strings.clone(string(encoded[:enc_len]), context.temp_allocator)
			win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Text_Commit{text = text}})
		}
		return 0

	case win32.WM_IME_COMPOSITION:
		if himc := ImmGetContext(hwnd); himc != nil {
			defer ImmReleaseContext(hwnd, himc)
			if (win32.DWORD(lparam) & GCS_RESULTSTR) != 0 {
				byte_len := ImmGetCompositionStringW(himc, GCS_RESULTSTR, nil, 0)
				if byte_len > 0 {
					wbuf := make([]u16, int(byte_len) / 2, context.temp_allocator)
					ImmGetCompositionStringW(himc, GCS_RESULTSTR, raw_data(wbuf), win32.DWORD(byte_len))
					if s, err := win32.utf16_to_utf8_alloc(wbuf, context.temp_allocator); err == nil && len(s) > 0 {
						win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Text_Commit{text = s}})
					}
				}
				win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Text_Preedit{text = "", cursor_begin = 0, cursor_end = 0}})
			}
			if (win32.DWORD(lparam) & GCS_COMPSTR) != 0 {
				byte_len := ImmGetCompositionStringW(himc, GCS_COMPSTR, nil, 0)
				if byte_len > 0 {
					wbuf := make([]u16, int(byte_len) / 2, context.temp_allocator)
					ImmGetCompositionStringW(himc, GCS_COMPSTR, raw_data(wbuf), win32.DWORD(byte_len))
					cursor_utf16 := int(ImmGetCompositionStringW(himc, GCS_CURSORPOS, nil, 0))
					if s, err := win32.utf16_to_utf8_alloc(wbuf, context.temp_allocator); err == nil {
						utf16_to_byte :: proc(ws: []u16, idx: int, fallback: int) -> int {
							if idx <= 0 {return 0}
							if idx >= len(ws) {return fallback}
							if p, perr := win32.utf16_to_utf8_alloc(ws[:idx], context.temp_allocator); perr == nil {
								return len(p)
							}
							return fallback
						}
						cursor_begin := utf16_to_byte(wbuf, cursor_utf16, len(s))
						cursor_end := cursor_begin
						// Korean IME CS_INSERTCHAR | CS_NOMOVECARET selects full preedit (Qt :501-505).
						if (win32.DWORD(lparam) & (CS_INSERTCHAR | CS_NOMOVECARET)) == (CS_INSERTCHAR | CS_NOMOVECARET) {
							cursor_begin = 0
							cursor_end = len(s)
						} else if (win32.DWORD(lparam) & GCS_COMPATTR) != 0 {
							// Highlight active ATTR_TARGET_CONVERTED clause (Qt :368-386).
							attr_len := ImmGetCompositionStringW(himc, GCS_COMPATTR, nil, 0)
							if attr_len > 0 {
								attrs := make([]u8, int(attr_len), context.temp_allocator)
								ImmGetCompositionStringW(himc, GCS_COMPATTR, raw_data(attrs), win32.DWORD(attr_len))
								sel_start := -1
								sel_end := -1
								for a, ai in attrs {
									if (a & ATTR_TARGET_CONVERTED) != 0 {
										if sel_start < 0 {sel_start = ai}
										sel_end = ai + 1
									} else if sel_start >= 0 {
										break
									}
								}
								if sel_start >= 0 && sel_end > sel_start {
									cursor_begin = utf16_to_byte(wbuf, sel_start, len(s))
									cursor_end = utf16_to_byte(wbuf, sel_end, len(s))
								}
							}
						}
						win32_emit(b, Event{
							window       = w.handle,
							timestamp_ns = win32_now_ns(),
							payload      = Event_Text_Preedit{
								text         = s,
								cursor_begin = i32(cursor_begin),
								cursor_end   = i32(cursor_end),
							},
						})
					}
				} else {
					win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Text_Preedit{text = "", cursor_begin = 0, cursor_end = 0}})
				}
			}
		}
		return 0

	case win32.WM_IME_ENDCOMPOSITION:
		if w.in_ime_end_comp {return 0}
		w.in_ime_end_comp = true
		defer w.in_ime_end_comp = false
		win32_emit(b, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Text_Preedit{text = "", cursor_begin = 0, cursor_end = 0}})
		return 0

	case win32.WM_POINTERDOWN, win32.WM_POINTERUPDATE, win32.WM_POINTERUP, win32.WM_POINTERCAPTURECHANGED:
		ptr_id := win32.UINT(win32.LOWORD(u32(wparam)))
		pi: win32.POINTER_INFO
		if win32.GetPointerInfo(ptr_id, &pi) {
			if pi.pointerType == .PT_TOUCH {
				pt := pi.ptPixelLocation
				win32.ScreenToClient(hwnd, &pt)
				scale := w.geom.scale > 0 ? w.geom.scale : 1.0
				phase: Touch_Phase = .Move
				switch msg {
				case win32.WM_POINTERDOWN:           phase = .Down
				case win32.WM_POINTERUPDATE:         phase = .Move
				case win32.WM_POINTERUP:             phase = .Up
				case win32.WM_POINTERCAPTURECHANGED: phase = .Cancel
				}
				win32_emit(b, Event{
					window       = w.handle,
					timestamp_ns = win32_now_ns(),
					payload      = Event_Touch{
						id         = u64(pi.pointerId),
						x          = f32(pt.x) / scale,
						y          = f32(pt.y) / scale,
						normalized = false,
						phase      = phase,
					},
				})
				_ = SkipPointerFrameMessages(ptr_id)
				return 0
			} else if pi.pointerType == .PT_PEN {
				pt := pi.ptPixelLocation
				win32.ScreenToClient(hwnd, &pt)
				scale := w.geom.scale > 0 ? w.geom.scale : 1.0
				px := f32(pt.x) / scale
				py := f32(pt.y) / scale
				switch msg {
				case win32.WM_POINTERDOWN, win32.WM_POINTERUP:
					win32_emit(b, Event{
						window       = w.handle,
						timestamp_ns = win32_now_ns(),
						payload      = Event_Pointer_Button{
							x       = px,
							y       = py,
							button  = .Left,
							mods    = win32_current_modifiers(b),
							pressed = msg == win32.WM_POINTERDOWN,
							clicks  = 1,
							kind    = .Pen,
						},
					})
				case win32.WM_POINTERUPDATE:
					win32_emit(b, Event{
						window       = w.handle,
						timestamp_ns = win32_now_ns(),
						payload      = Event_Pointer_Move{
							x         = px,
							y         = py,
							kind      = .Pen,
							left_down = .in_contact in pi.pointerFlags,
						},
					})
				}
				return 0
			}
		}

	case WIN32_TRAY_CALLBACK_MSG:
		if win32_tray_msg_handler != nil {
			win32_tray_msg_handler(hwnd, u32(wparam), win32.UINT(win32.LOWORD(u32(lparam))))
		}
		return 0

	case win32.WM_DROPFILES:
		hdrop := win32.HDROP(wparam)
		defer win32.DragFinish(hdrop)
		if !w.drop_enabled || w.drop_target != nil {return 0}
		pt: win32.POINT
		if !win32.DragQueryPoint(hdrop, &pt) {return 0}
		scale := w.geom.scale > 0 ? w.geom.scale : 1.0
		x, y := f32(pt.x) / scale, f32(pt.y) / scale
		now := win32_now_ns()
		win32_emit(b, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_Begin{x = x, y = y}})
		if win32_emit_dropped_files(w, hdrop, x, y, now) {
			win32_emit(b, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_Complete{x = x, y = y}})
		} else {
			win32_emit(b, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_Leave{}})
		}
		return 0

	case win32.WM_SETTINGCHANGE:
		if lparam != 0 {
			if param_str, err := win32.wstring_to_utf8(win32.wstring(rawptr(uintptr(lparam))), -1, context.temp_allocator); err == nil {
				if param_str == "ImmersiveColorSet" {
					mode := win32_read_system_theme()
					if mode != b.system_theme {
						b.system_theme = mode
						for win in b.windows {
							win32_apply_dark_titlebar(win.hwnd, mode)
						}
						win32_emit(b, Event{window = INVALID_WINDOW, timestamp_ns = win32_now_ns(), payload = Event_Theme_Changed{mode = mode}})
					}
				}
			}
		}
	}

	if win32_msg_taskbar_created != 0 && msg == win32_msg_taskbar_created {
		if win32_tray_recreate_handler != nil {
			win32_tray_recreate_handler(hwnd)
		}
		return 0
	}

	return win32.DefWindowProcW(hwnd, msg, wparam, lparam)
}
