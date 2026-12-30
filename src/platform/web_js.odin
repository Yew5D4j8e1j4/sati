#+build js
package platform

import "base:runtime"
import "core:mem"
import "core:strings"

// ============================================================================
// Web / WASM Platform Backend & HTML5 Canvas2D Dirty-Rect Surface Presenter
// ============================================================================

foreign import sati_web "sati_web"

@(private)
foreign sati_web {
	@(link_name = "canvas_init")
	js_canvas_init :: proc "contextless" (w, h: i32, title_ptr: rawptr, title_len: i32) ---
	@(link_name = "canvas_present_rgba")
	js_canvas_present_rgba :: proc "contextless" (rgba_ptr: rawptr, w, h, dirty_x, dirty_y, dirty_w, dirty_h: i32) ---
	@(link_name = "request_frame")
	js_request_frame :: proc "contextless" () ---
	@(link_name = "schedule_frame_in")
	js_schedule_frame_in :: proc "contextless" (delay_ms: f64) ---
	@(link_name = "set_cursor")
	js_set_cursor :: proc "contextless" (cursor: i32) ---
	@(link_name = "set_pointer_lock")
	js_set_pointer_lock :: proc "contextless" (locked: i32) -> i32 ---
	@(link_name = "clipboard_write")
	js_clipboard_write :: proc "contextless" (ptr: rawptr, n: i32) ---
	@(link_name = "clipboard_read")
	js_clipboard_read :: proc "contextless" (out_ptr: rawptr, cap: i32) -> i32 ---
	@(link_name = "open_url")
	js_open_url :: proc "contextless" (ptr: rawptr, n: i32) -> i32 ---
	@(link_name = "trigger_haptic")
	js_trigger_haptic :: proc "contextless" (ms: i32) -> i32 ---
	@(link_name = "ime_sync")
	js_ime_sync :: proc "contextless" (visible: i32, x, y, w, h: f32) ---
	@(link_name = "get_metrics")
	js_get_metrics :: proc "contextless" (out_i32: [^]i32, out_f32: [^]f32) ---
}

WEB_MAIN_WINDOW :: Window_Handle(1)

Web_Frame_Callback :: #type proc(user_data: rawptr, now_ms: f64)

Web_Backend :: struct {
	allocator:      mem.Allocator,
	events:         Event_Queue,
	argb:           [dynamic]u32,
	rgba:           [dynamic]u8,
	width:          int,
	height:         int,
	logical_w:      i32,
	logical_h:      i32,
	dpr:            f32,
	focused:        bool,
	dark_mode:      bool,
	touch_capable:  bool,
	pointer_locked: bool,
	frame_cb:       Web_Frame_Callback,
	frame_user:     rawptr,
	owned_texts:    [dynamic]string,
}

@(private = "file")
g_web_backend: ^Web_Backend

web_backend_init :: proc(wb: ^Web_Backend, title: string, width, height: i32, allocator: mem.Allocator) -> bool {
	if wb == nil {return false}
	wb^ = {
		allocator = allocator,
		logical_w = max(width, 1),
		logical_h = max(height, 1),
		dpr       = 1,
		focused   = true,
	}
	queue_init(&wb.events, 128, allocator)
	wb.owned_texts.allocator = allocator
	wb.argb.allocator = allocator
	wb.rgba.allocator = allocator
	g_web_backend = wb

	tptr := len(title) > 0 ? raw_data(title) : nil
	js_canvas_init(wb.logical_w, wb.logical_h, tptr, i32(len(title)))
	web_refresh_metrics(wb)
	return true
}

web_backend_destroy :: proc(wb: ^Web_Backend) {
	if wb == nil {return}
	if g_web_backend == wb {g_web_backend = nil}
	queue_destroy(&wb.events)
	web_backend_clear_owned_texts(wb)
	delete(wb.owned_texts)
	delete(wb.argb)
	delete(wb.rgba)
	wb^ = {}
}

web_backend_set_frame_callback :: proc(wb: ^Web_Backend, cb: Web_Frame_Callback, user: rawptr) {
	if wb == nil {return}
	wb.frame_cb = cb
	wb.frame_user = user
}

web_backend_clear_owned_texts :: proc(wb: ^Web_Backend) {
	if wb == nil {return}
	for s in wb.owned_texts {
		delete(s, wb.allocator)
	}
	clear(&wb.owned_texts)
}

web_refresh_metrics :: proc(wb: ^Web_Backend) {
	if wb == nil {return}
	mi: [4]i32 // [logical_w, logical_h, dark_mode, touch_capable]
	mf: [2]f32 // [dpr, unused]
	js_get_metrics(raw_data(&mi), raw_data(&mf))
	if mi[0] > 0 {wb.logical_w = mi[0]}
	if mi[1] > 0 {wb.logical_h = mi[1]}
	wb.dark_mode = mi[2] != 0
	wb.touch_capable = mi[3] != 0
	if mf[0] > 0 {wb.dpr = mf[0]}
}

web_request_frame :: proc() {
	js_request_frame()
}

web_schedule_frame_in :: proc(delay_ms: f64) {
	js_schedule_frame_in(delay_ms)
}

web_set_cursor :: proc(cursor: i32) {
	js_set_cursor(cursor)
}

web_set_pointer_lock :: proc(wb: ^Web_Backend, locked: bool) -> bool {
	if wb == nil {return false}
	ok := js_set_pointer_lock(locked ? 1 : 0) != 0
	if ok {wb.pointer_locked = locked}
	return ok
}

web_clipboard_write :: proc(text: string) {
	ptr := len(text) > 0 ? raw_data(text) : nil
	js_clipboard_write(ptr, i32(len(text)))
}

web_clipboard_read :: proc(allocator: mem.Allocator) -> (string, bool) {
	buf := make([]u8, 65536, context.temp_allocator)
	n := js_clipboard_read(raw_data(buf), i32(len(buf)))
	if n <= 0 {return "", false}
	out, err := make([]u8, int(n), allocator)
	if err != nil {return "", false}
	copy(out, buf[:n])
	return string(out), true
}

web_open_url :: proc(url: string) -> bool {
	if len(url) == 0 {return false}
	return js_open_url(raw_data(url), i32(len(url))) != 0
}

web_trigger_haptic :: proc(ms: i32) -> bool {
	return js_trigger_haptic(ms) != 0
}

web_ime_sync :: proc(visible: bool, x, y, w, h: f32) {
	js_ime_sync(visible ? 1 : 0, x, y, w, h)
}

web_window_geometry :: proc(wb: ^Web_Backend) -> Window_Geometry {
	if wb == nil {return {}}
	return {
		logical_w  = wb.logical_w,
		logical_h  = wb.logical_h,
		pixel_w   = i32(f32(wb.logical_w) * wb.dpr + 0.5),
		pixel_h   = i32(f32(wb.logical_h) * wb.dpr + 0.5),
		scale      = wb.dpr > 0 ? wb.dpr : 1,
	}
}

web_surface_presenter :: proc(wb: ^Web_Backend) -> Surface_Presenter {
	return {
		data           = wb,
		ready          = proc(_: rawptr) -> bool {return true},
		acquire_target = web_presenter_acquire,
		present_target = web_presenter_present,
		commit_noop    = proc(_: rawptr) {},
		destroy        = proc(_: rawptr) {},
	}
}

@(private = "file")
web_presenter_acquire :: proc(
	data: rawptr,
	width, height: int,
) -> (buf: Pixel_Buffer, front: Pixel_Buffer, slot_dirty: []Damage_Rect, full_paint: bool, ok: bool) {
	wb := cast(^Web_Backend)data
	if wb == nil || width <= 0 || height <= 0 {return {}, {}, nil, false, false}
	needed := width * height
	resized := wb.width != width || wb.height != height || len(wb.argb) != needed
	if resized {
		if resize(&wb.argb, needed) != nil {return {}, {}, nil, false, false}
		if resize(&wb.rgba, needed * 4) != nil {return {}, {}, nil, false, false}
		mem.zero_slice(wb.argb[:])
		wb.width = width
		wb.height = height
	}
	buf = {pixels = wb.argb[:needed], width = width, height = height, stride = width}
	return buf, buf, nil, resized, true
}

@(private = "file")
web_presenter_present :: proc(
	data: rawptr,
	buf: Pixel_Buffer,
	damage: []Damage_Rect,
	_: bool,
) -> Presenter_Result {
	wb := cast(^Web_Backend)data
	if wb == nil || buf.width <= 0 || buf.height <= 0 {return .Failed}
	w, h := buf.width, buf.height
	if len(wb.rgba) < w * h * 4 {return .Failed}

	// Compute bounding dirty rect and convert ONLY dirty rows ARGB32 -> RGBA8!
	x0, y0, x1, y1 := 0, 0, w, h
	if len(damage) > 0 {
		x0, y0, x1, y1 = w, h, 0, 0
		for d in damage {
			x0 = min(x0, clamp(d.left, 0, w))
			y0 = min(y0, clamp(d.top, 0, h))
			x1 = max(x1, clamp(d.right, 0, w))
			y1 = max(y1, clamp(d.bottom, 0, h))
		}
		if x0 >= x1 || y0 >= y1 {return .Presented}
	}

	for row in y0 ..< y1 {
		src_row := buf.pixels[row * buf.stride:]
		dst_off := (row * w + x0) * 4
		for col in x0 ..< x1 {
			px := src_row[col]
			wb.rgba[dst_off + 0] = u8((px >> 16) & 0xFF)
			wb.rgba[dst_off + 1] = u8((px >> 8) & 0xFF)
			wb.rgba[dst_off + 2] = u8(px & 0xFF)
			wb.rgba[dst_off + 3] = u8((px >> 24) & 0xFF)
			dst_off += 4
		}
	}

	js_canvas_present_rgba(raw_data(wb.rgba[:]), i32(w), i32(h), i32(x0), i32(y0), i32(x1 - x0), i32(y1 - y0))
	return .Presented
}

// -----------------------------------------------------------------------------
// Exported WASM Callbacks Invoked by sati_web.js
// -----------------------------------------------------------------------------

@(export)
sati_web_on_frame :: proc "c" (now_ms: f64) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb != nil && wb.frame_cb != nil {
		wb.frame_cb(wb.frame_user, now_ms)
	}
}

@(export)
sati_web_on_resize :: proc "c" (w, h: i32, dpr: f32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil || w <= 0 || h <= 0 {return}
	wb.logical_w = w
	wb.logical_h = h
	if dpr > 0 {wb.dpr = dpr}
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Window_Resize{geometry = web_window_geometry(wb)},
	})
	js_request_frame()
}

@(export)
sati_web_on_pointer_move :: proc "c" (x, y: f32, kind: u32, pressure, tx, ty: f32, left_down: i32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	pk := Pointer_Kind(clamp(kind, 0, u32(max(Pointer_Kind))))
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Pointer_Move{
			x = x, y = y, kind = pk,
			left_down = left_down != 0,
			pressure  = pressure,
			tilt_x    = tx,
			tilt_y    = ty,
		},
	})
	js_request_frame()
}

@(export)
sati_web_on_pointer_relative :: proc "c" (dx, dy: f32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Pointer_Relative{dx = dx, dy = dy, dx_unaccel = dx, dy_unaccel = dy},
	})
	js_request_frame()
}

@(export)
sati_web_on_pointer_button :: proc "c" (x, y: f32, btn: u32, pressed: i32, clicks: u32, mods: u32, kind: u32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	mb := Mouse_Button(clamp(btn, 0, u32(max(Mouse_Button))))
	pk := Pointer_Kind(clamp(kind, 0, u32(max(Pointer_Kind))))
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Pointer_Button{
			x = x, y = y, button = mb,
			mods    = transmute(Modifiers)u8(mods & 0xFF),
			pressed = pressed != 0,
			clicks  = u8(max(clicks, 1)),
			kind    = pk,
		},
	})
	js_request_frame()
}

@(export)
sati_web_on_wheel :: proc "c" (x, y, dx, dy: f32, mods: u32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Pointer_Wheel{
			x = x, y = y, dx = dx, dy = dy,
			mods = transmute(Modifiers)u8(mods & 0xFF),
		},
	})
	js_request_frame()
}

@(export)
sati_web_on_pinch :: proc "c" (_, _, scale: f32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil || !(scale > 0) {return}
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Pinch{scale = scale},
	})
	js_request_frame()
}

@(export)
sati_web_on_touch :: proc "c" (phase: u32, finger_id: u32, x, y: f32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	tp: Touch_Phase
	switch phase {
	case 0: tp = .Down
	case 1: tp = .Move
	case 2: tp = .Up
	case 3: tp = .Cancel
	case:   return
	}
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Touch{id = u64(finger_id), x = x, y = y, phase = tp},
	})
	js_request_frame()
}

@(export)
sati_web_on_key :: proc "c" (key: u32, pressed: i32, repeat: i32, mods: u32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	k := Key(clamp(key, 0, u32(max(Key))))
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Key{
			key     = k,
			mods    = transmute(Modifiers)u8(mods & 0xFF),
			pressed = pressed != 0,
			repeat  = repeat != 0,
		},
	})
	js_request_frame()
}

@(export)
sati_web_on_text :: proc "c" (ptr: rawptr, n: i32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil || ptr == nil || n <= 0 {return}
	s := string(([^]u8)(ptr)[:n])
	cloned, err := strings.clone(s, wb.allocator)
	if err != nil {return}
	append(&wb.owned_texts, cloned)
	queue_push(&wb.events, Event{window = WEB_MAIN_WINDOW, payload = Event_Text_Commit{text = cloned}})
	js_request_frame()
}

@(export)
sati_web_on_focus :: proc "c" (focused: i32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	wb.focused = focused != 0
	queue_push(&wb.events, Event{
		window  = WEB_MAIN_WINDOW,
		payload = Event_Window_Focus{focused = wb.focused},
	})
	js_request_frame()
}

@(export)
sati_web_on_theme :: proc "c" (dark: i32) {
	context = runtime.default_context()
	wb := g_web_backend
	if wb == nil {return}
	wb.dark_mode = dark != 0
	js_request_frame()
}

// Allocate / free helpers so JS can pass UTF-8 strings cleanly into WASM memory.
@(export)
sati_web_alloc :: proc "c" (size: i32) -> rawptr {
	context = runtime.default_context()
	if size <= 0 {return nil}
	p, err := mem.alloc(int(size))
	if err != nil {return nil}
	return p
}

@(export)
sati_web_free :: proc "c" (ptr: rawptr) {
	context = runtime.default_context()
	if ptr != nil {mem.free(ptr)}
}
