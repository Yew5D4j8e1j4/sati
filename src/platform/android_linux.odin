#+build linux:android
package platform

import "base:runtime"
import "core:c"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:time"
import "core:unicode/utf8"

when ODIN_PLATFORM_SUBTARGET == .Android {

foreign import android_ndk "system:android"

@(private)
ANativeWindow :: struct {}

@(private)
ARect :: struct {
	left, top, right, bottom: i32,
}

@(private)
ANativeWindow_Buffer :: struct {
	width:    i32,
	height:   i32,
	stride:   i32,
	format:   i32,
	bits:     rawptr,
	reserved: [6]u32,
}

@(private)
WINDOW_FORMAT_RGBA_8888 :: i32(1)

@(private)
foreign android_ndk {
	ANativeWindow_fromSurface        :: proc "c" (env: rawptr, surface: rawptr) -> ^ANativeWindow ---
	ANativeWindow_acquire            :: proc "c" (window: ^ANativeWindow) ---
	ANativeWindow_release            :: proc "c" (window: ^ANativeWindow) ---
	ANativeWindow_getWidth           :: proc "c" (window: ^ANativeWindow) -> i32 ---
	ANativeWindow_getHeight          :: proc "c" (window: ^ANativeWindow) -> i32 ---
	ANativeWindow_setBuffersGeometry :: proc "c" (window: ^ANativeWindow, width, height, format: i32) -> i32 ---
	ANativeWindow_lock               :: proc "c" (window: ^ANativeWindow, out_buffer: ^ANativeWindow_Buffer, in_out_dirty_bounds: ^ARect) -> i32 ---
	ANativeWindow_unlockAndPost      :: proc "c" (window: ^ANativeWindow) -> i32 ---
}

// Minimal JNI bindings for platform clipboard + activity/VM lifecycle.
@(private)
JNI_OK :: i32(0)
@(private)
JNI_VERSION_1_6 :: i32(0x00010006)
@(private)
JNI_TRUE :: u8(1)

@(private)
jvalue :: struct #raw_union {
	z: u8,
	b: i8,
	c: u16,
	s: i16,
	i: i32,
	j: i64,
	f: f32,
	d: f64,
	l: rawptr,
}
#assert(size_of(jvalue) == 8)

@(private)
JNINativeInterface :: struct {
	table: [232]rawptr,
}

@(private)
JNIEnv :: ^JNINativeInterface

@(private)
p_jni_exception_clear :: proc "c" (env: ^JNIEnv) {
	fn := cast(proc "c" (^JNIEnv))env^.table[17]
	fn(env)
}
@(private)
p_jni_new_global_ref :: proc "c" (env: ^JNIEnv, obj: rawptr) -> rawptr {
	fn := cast(proc "c" (^JNIEnv, rawptr) -> rawptr)env^.table[21]
	return fn(env, obj)
}
@(private)
p_jni_delete_global_ref :: proc "c" (env: ^JNIEnv, obj: rawptr) {
	fn := cast(proc "c" (^JNIEnv, rawptr))env^.table[22]
	fn(env, obj)
}
@(private)
p_jni_delete_local_ref :: proc "c" (env: ^JNIEnv, obj: rawptr) {
	fn := cast(proc "c" (^JNIEnv, rawptr))env^.table[23]
	fn(env, obj)
}
@(private)
p_jni_get_object_class :: proc "c" (env: ^JNIEnv, obj: rawptr) -> rawptr {
	fn := cast(proc "c" (^JNIEnv, rawptr) -> rawptr)env^.table[31]
	return fn(env, obj)
}
@(private)
p_jni_get_method_id :: proc "c" (env: ^JNIEnv, cls: rawptr, name, sig: cstring) -> rawptr {
	fn := cast(proc "c" (^JNIEnv, rawptr, cstring, cstring) -> rawptr)env^.table[33]
	return fn(env, cls, name, sig)
}
@(private)
p_jni_call_object_method_a :: proc "c" (env: ^JNIEnv, obj, mid: rawptr, args: [^]jvalue) -> rawptr {
	fn := cast(proc "c" (^JNIEnv, rawptr, rawptr, [^]jvalue) -> rawptr)env^.table[36]
	return fn(env, obj, mid, args)
}
@(private)
p_jni_call_boolean_method_a :: proc "c" (env: ^JNIEnv, obj, mid: rawptr, args: [^]jvalue) -> u8 {
	fn := cast(proc "c" (^JNIEnv, rawptr, rawptr, [^]jvalue) -> u8)env^.table[39]
	return fn(env, obj, mid, args)
}
@(private)
p_jni_call_void_method_a :: proc "c" (env: ^JNIEnv, obj, mid: rawptr, args: [^]jvalue) {
	fn := cast(proc "c" (^JNIEnv, rawptr, rawptr, [^]jvalue))env^.table[63]
	fn(env, obj, mid, args)
}
@(private)
p_jni_new_string_utf :: proc "c" (env: ^JNIEnv, bytes: cstring) -> rawptr {
	fn := cast(proc "c" (^JNIEnv, cstring) -> rawptr)env^.table[167]
	return fn(env, bytes)
}
@(private)
p_jni_get_string_utf_chars :: proc "c" (env: ^JNIEnv, str: rawptr, is_copy: ^u8) -> cstring {
	fn := cast(proc "c" (^JNIEnv, rawptr, ^u8) -> cstring)env^.table[169]
	return fn(env, str, is_copy)
}
@(private)
p_jni_release_string_utf_chars :: proc "c" (env: ^JNIEnv, str: rawptr, chars: cstring) {
	fn := cast(proc "c" (^JNIEnv, rawptr, cstring))env^.table[170]
	fn(env, str, chars)
}
@(private)
p_jni_get_java_vm :: proc "c" (env: ^JNIEnv, vm: ^^JavaVM) -> i32 {
	fn := cast(proc "c" (^JNIEnv, ^^JavaVM) -> i32)env^.table[219]
	return fn(env, vm)
}
@(private)
p_jni_exception_check :: proc "c" (env: ^JNIEnv) -> u8 {
	fn := cast(proc "c" (^JNIEnv) -> u8)env^.table[228]
	return fn(env)
}

@(private)
JNIInvokeInterface :: struct {
	reserved: [3]rawptr,
	DestroyJavaVM: rawptr,
	AttachCurrentThread: proc "c" (vm: ^JavaVM, env: ^^JNIEnv, args: rawptr) -> i32,
	DetachCurrentThread: proc "c" (vm: ^JavaVM) -> i32,
	GetEnv: proc "c" (vm: ^JavaVM, env: ^rawptr, version: i32) -> i32,
	AttachCurrentThreadAsDaemon: rawptr,
}

@(private)
JavaVM :: ^JNIInvokeInterface

@(private)
Android_Host :: struct {
	mutex: sync.Mutex,
	cond:  sync.Cond,

	java_vm:              ^JavaVM,
	activity:             rawptr, // Global ref to org.sati.SatiActivity
	mid_get_clipboard:    rawptr,
	mid_set_clipboard:    rawptr,
	mid_has_clipboard:    rawptr,
	mid_request_frame:    rawptr,

	window:      ^ANativeWindow,
	surface_gen: u64,
	pixel_w:     i32,
	pixel_h:     i32,
	density:     f32,
	dark_mode:   bool,
	is_tablet:   bool,
	focused:     bool,
	suspended:   bool,
	quit:        bool,

	main_window:   Window_Handle,
	wake_read_fd:  posix.FD,
	wake_write_fd: posix.FD,
	pipe_ready:    bool,

	events:      Event_Queue,
	owned_texts: [dynamic]string,
}

@(private)
g_android_host: Android_Host

@(private)
android_now_ns :: proc() -> u64 {
	return u64(time.tick_now()._nsec)
}

@(private)
android_ensure_pipe_locked :: proc() {
	if g_android_host.pipe_ready {return}
	fds: [2]posix.FD
	if posix.pipe(&fds) == .OK {
		_ = posix.fcntl(fds[0], .SETFL, posix.O_NONBLOCK)
		_ = posix.fcntl(fds[1], .SETFL, posix.O_NONBLOCK)
		g_android_host.wake_read_fd = fds[0]
		g_android_host.wake_write_fd = fds[1]
		g_android_host.pipe_ready = true
	}
}

@(private)
android_wake_locked :: proc() {
	if g_android_host.pipe_ready {
		b: u8 = 1
		_ = posix.write(g_android_host.wake_write_fd, &b, 1)
	}
	sync.cond_broadcast(&g_android_host.cond)
}

@(private)
android_drain_pipe :: proc() {
	if !g_android_host.pipe_ready {return}
	buf: [64]u8
	for {
		n := posix.read(g_android_host.wake_read_fd, &buf[0], len(buf))
		if n <= 0 {break}
	}
}

@(private)
android_push_event_locked :: proc(ev: Event) {
	queue_push(&g_android_host.events, ev)
	android_wake_locked()
}

@(private)
android_geometry_locked :: proc() -> Window_Geometry {
	scale := g_android_host.density > 0 ? g_android_host.density : 1.0
	pw := max(g_android_host.pixel_w, 1)
	ph := max(g_android_host.pixel_h, 1)
	lw := max(i32(math.round(f32(pw) / scale)), 1)
	lh := max(i32(math.round(f32(ph) / scale)), 1)
	return {
		logical_w = lw,
		logical_h = lh,
		pixel_w   = pw,
		pixel_h   = ph,
		scale     = scale,
	}
}

@(private)
android_jni_env :: proc(vm: ^JavaVM) -> ^JNIEnv {
	if vm == nil || vm^ == nil {return nil}
	raw_env: rawptr
	if vm^.GetEnv(vm, &raw_env, JNI_VERSION_1_6) == JNI_OK && raw_env != nil {
		return cast(^JNIEnv)raw_env
	}
	env: ^JNIEnv
	if vm^.AttachCurrentThread(vm, &env, nil) == JNI_OK {
		return env
	}
	return nil
}

@(private)
android_clear_exception :: proc(env: ^JNIEnv) -> bool {
	if env == nil || env^ == nil {return false}
	if p_jni_exception_check(env) != 0 {
		p_jni_exception_clear(env)
		return true
	}
	return false
}

// Exposed to package sati (src/platform.odin) so Sati's original Android services
// attach to the exact same JavaVM and SatiActivity without SDL.
android_get_java_vm_and_activity :: proc() -> (rawptr, rawptr) {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	return rawptr(g_android_host.java_vm), g_android_host.activity
}

// Acquire a refcounted ANativeWindow handle without holding g_android_host.mutex
// across Vulkan swapchain or CPU present calls (prevents UI-thread touch stalls).
android_acquire_native_window :: proc() -> (win: rawptr, gen: u64, w, h: i32, ok: bool) {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	if g_android_host.window == nil || g_android_host.suspended {
		return nil, 0, 0, 0, false
	}
	ANativeWindow_acquire(g_android_host.window)
	return rawptr(g_android_host.window), g_android_host.surface_gen, g_android_host.pixel_w, g_android_host.pixel_h, true
}

android_release_native_window :: proc(win: rawptr) {
	if win != nil {
		ANativeWindow_release(cast(^ANativeWindow)win)
	}
}

// -----------------------------------------------------------------------------
// JNI Callbacks from org.sati.SatiActivity
// -----------------------------------------------------------------------------

@(export, link_name = "Java_org_sati_SatiActivity_nativeAttachActivity")
android_jni_attach_activity :: proc "c" (env: ^JNIEnv, _cls: rawptr, activity: rawptr, density: f32, dark_mode: u8, is_tablet: u8) {
	context = runtime.default_context()
	if env == nil || env^ == nil || activity == nil {return}

	vm: ^JavaVM
	_ = p_jni_get_java_vm(env, &vm)
	global_act := p_jni_new_global_ref(env, activity)

	cls := p_jni_get_object_class(env, activity)
	mid_get := cls != nil ? p_jni_get_method_id(env, cls, "getClipboardText", "()Ljava/lang/String;") : nil
	mid_set := cls != nil ? p_jni_get_method_id(env, cls, "setClipboardText", "(Ljava/lang/String;)Z") : nil
	mid_has := cls != nil ? p_jni_get_method_id(env, cls, "hasClipboardText", "()Z") : nil
	mid_req := cls != nil ? p_jni_get_method_id(env, cls, "requestChoreographerFrame", "()V") : nil
	_ = android_clear_exception(env)
	if cls != nil {p_jni_delete_local_ref(env, cls)}

	sync.mutex_lock(&g_android_host.mutex)
	if g_android_host.activity != nil {
		p_jni_delete_global_ref(env, g_android_host.activity)
	}
	g_android_host.java_vm = vm
	g_android_host.activity = global_act
	g_android_host.mid_get_clipboard = mid_get
	g_android_host.mid_set_clipboard = mid_set
	g_android_host.mid_has_clipboard = mid_has
	g_android_host.mid_request_frame = mid_req
	g_android_host.density = density > 0 ? density : 1.0
	g_android_host.dark_mode = dark_mode != 0
	g_android_host.is_tablet = is_tablet != 0
	g_android_host.quit = false
	g_android_host.suspended = false
	android_ensure_pipe_locked()
	android_wake_locked()
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnSurfaceCreated")
android_jni_surface_created :: proc "c" (env: ^JNIEnv, _cls: rawptr, surface: rawptr, width, height: i32, density: f32) {
	context = runtime.default_context()
	if env == nil || surface == nil {return}
	nw := ANativeWindow_fromSurface(rawptr(env), surface)
	if nw == nil {return}

	w := width > 0 ? width : ANativeWindow_getWidth(nw)
	h := height > 0 ? height : ANativeWindow_getHeight(nw)

	sync.mutex_lock(&g_android_host.mutex)
	if g_android_host.window != nil {
		ANativeWindow_release(g_android_host.window)
	}
	g_android_host.window = nw
	g_android_host.surface_gen += 1
	g_android_host.pixel_w = max(w, 1)
	g_android_host.pixel_h = max(h, 1)
	if density > 0 {g_android_host.density = density}
	if g_android_host.main_window != INVALID_WINDOW {
		geom := android_geometry_locked()
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Window_Resize{geometry = geom},
		})
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Window_Expose{},
		})
	}
	android_wake_locked()
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnSurfaceChanged")
android_jni_surface_changed :: proc "c" (_env: ^JNIEnv, _cls: rawptr, width, height: i32, density: f32) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	g_android_host.pixel_w = max(width, 1)
	g_android_host.pixel_h = max(height, 1)
	if density > 0 {g_android_host.density = density}
	if g_android_host.main_window != INVALID_WINDOW {
		geom := android_geometry_locked()
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Window_Resize{geometry = geom},
		})
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Window_Expose{},
		})
	}
	android_wake_locked()
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnSurfaceDestroyed")
android_jni_surface_destroyed :: proc "c" (_env: ^JNIEnv, _cls: rawptr) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	if g_android_host.window != nil {
		ANativeWindow_release(g_android_host.window)
		g_android_host.window = nil
		g_android_host.surface_gen += 1
	}
	android_wake_locked()
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnTouchEvent")
android_jni_touch_event :: proc "c" (_env: ^JNIEnv, _cls: rawptr, pointer_id, action: i32, x_px, y_px: f32, _ts_ns: i64) {
	context = runtime.default_context()
	phase: Touch_Phase
	switch action {
	case ANDROID_TOUCH_DOWN:   phase = .Down
	case ANDROID_TOUCH_MOVE:   phase = .Move
	case ANDROID_TOUCH_UP:     phase = .Up
	case ANDROID_TOUCH_CANCEL: phase = .Cancel
	case: return
	}

	sync.mutex_lock(&g_android_host.mutex)
	win := g_android_host.main_window
	scale := g_android_host.density > 0 ? g_android_host.density : 1.0
	if win != INVALID_WINDOW {
		android_push_event_locked({
			window       = win,
			timestamp_ns = android_now_ns(),
			payload      = Event_Touch{
				id         = u64(pointer_id) + 1,
				x          = x_px / scale,
				y          = y_px / scale,
				normalized = false,
				phase      = phase,
			},
		})
	}
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnMouseEvent")
android_jni_mouse_event :: proc "c" (
	_env: ^JNIEnv, _cls: rawptr,
	action: i32, x_px, y_px: f32, button, button_state, meta_state: i32,
	hscroll, vscroll: f32, _ts_ns: i64, pointer_kind_raw: i32,
) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	win := g_android_host.main_window
	if win == INVALID_WINDOW {return}
	scale := g_android_host.density > 0 ? g_android_host.density : 1.0
	lx := x_px / scale
	ly := y_px / scale
	mods := android_meta_to_mods(meta_state)
	now := android_now_ns()
	pkind: Pointer_Kind = pointer_kind_raw == 2 ? .Pen : .Mouse

	switch action {
	case ANDROID_MOUSE_ENTER:
		android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Pointer_Enter{x = lx, y = ly, kind = pkind}})
	case ANDROID_MOUSE_LEAVE:
		android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Pointer_Leave{kind = pkind}})
	case ANDROID_MOUSE_MOVE:
		left_down := (button_state & ANDROID_BUTTON_PRIMARY) != 0
		android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Pointer_Move{x = lx, y = ly, kind = pkind, left_down = left_down}})
	case ANDROID_MOUSE_PRESS:
		android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Pointer_Button{
			x = lx, y = ly, button = android_button_to_mouse(button), mods = mods, pressed = true, clicks = 1, kind = pkind,
		}})
	case ANDROID_MOUSE_RELEASE:
		android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Pointer_Button{
			x = lx, y = ly, button = android_button_to_mouse(button), mods = mods, pressed = false, clicks = 1, kind = pkind,
		}})
	case ANDROID_MOUSE_SCROLL:
		android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Pointer_Wheel{
			x = lx, y = ly, dx = hscroll, dy = vscroll, mods = mods, phase = .None,
		}})
	}
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnKeyEvent")
android_jni_key_event :: proc "c" (
	_env: ^JNIEnv, _cls: rawptr,
	keycode, scancode, meta_state, unicode_char: i32,
	pressed, repeat: u8, _ts_ns: i64,
) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	win := g_android_host.main_window
	if win == INVALID_WINDOW {return}

	now := android_now_ns()
	key := android_keycode_to_key(keycode)
	mods := android_meta_to_mods(meta_state)

	ev_key := Event_Key{
		key      = key,
		scancode = Scancode(u32(max(scancode, 0))),
		mods     = mods,
		pressed  = pressed != 0,
		repeat   = repeat != 0,
	}
	if unicode_char >= 0x20 && unicode_char != 0x7F {
		encoded, n := utf8.encode_rune(rune(unicode_char))
		if n > 0 && n <= len(ev_key.text) {
			copy(ev_key.text[:n], encoded[:n])
			ev_key.text_len = u8(n)
		}
	}
	android_push_event_locked({window = win, timestamp_ns = now, payload = ev_key})

	// Also emit Event_Text_Commit for printable hardware key presses when no Ctrl/Alt/Super shortcut is active.
	if pressed != 0 && ev_key.text_len > 0 && (.Ctrl not_in mods) && (.Alt not_in mods) && (.Super not_in mods) {
		cloned := strings.clone(string(ev_key.text[:ev_key.text_len]))
		append(&g_android_host.owned_texts, cloned)
		android_push_event_locked({
			window       = win,
			timestamp_ns = now,
			payload      = Event_Text_Commit{text = cloned},
		})
	}
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnBackPressed")
android_jni_back_pressed :: proc "c" (_env: ^JNIEnv, _cls: rawptr) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	if g_android_host.main_window != INVALID_WINDOW {
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Navigation_Back{},
		})
	}
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnFocusChanged")
android_jni_focus_changed :: proc "c" (_env: ^JNIEnv, _cls: rawptr, focused: u8) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	g_android_host.focused = focused != 0
	if g_android_host.main_window != INVALID_WINDOW {
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Window_Focus{focused = focused != 0},
		})
	}
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnLifecycleChanged")
android_jni_lifecycle_changed :: proc "c" (_env: ^JNIEnv, _cls: rawptr, state: i32) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	win := g_android_host.main_window
	now := android_now_ns()
	switch state {
	case ANDROID_LIFECYCLE_RESUMED:
		g_android_host.suspended = false
		if win != INVALID_WINDOW {
			android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Window_State{states = {}}})
			android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Window_Expose{}})
		}
	case ANDROID_LIFECYCLE_PAUSED, ANDROID_LIFECYCLE_STOPPED:
		g_android_host.suspended = true
		if win != INVALID_WINDOW {
			android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Window_State{states = {.Suspended}}})
		}
	case ANDROID_LIFECYCLE_DESTROYED:
		g_android_host.quit = true
		if win != INVALID_WINDOW {
			android_push_event_locked({window = win, timestamp_ns = now, payload = Event_Window_Close{}})
		}
		android_push_event_locked({window = INVALID_WINDOW, timestamp_ns = now, payload = Event_App_Quit{}})
	}
	android_wake_locked()
	sync.mutex_unlock(&g_android_host.mutex)
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeOnThemeChanged")
android_jni_theme_changed :: proc "c" (_env: ^JNIEnv, _cls: rawptr, dark_mode: u8, is_tablet: u8, density: f32) {
	context = runtime.default_context()
	sync.mutex_lock(&g_android_host.mutex)
	g_android_host.dark_mode = dark_mode != 0
	g_android_host.is_tablet = is_tablet != 0
	if density > 0 {g_android_host.density = density}
	if g_android_host.main_window != INVALID_WINDOW {
		mode: Theme_Mode = g_android_host.dark_mode ? .Dark : .Light
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Theme_Changed{mode = mode},
		})
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Metrics_Changed{},
		})
	}
	sync.mutex_unlock(&g_android_host.mutex)
}

// -----------------------------------------------------------------------------
// ANativeWindow Surface_Presenter
// -----------------------------------------------------------------------------

@(private)
Android_Presenter :: struct {
	allocator:      mem.Allocator,
	pixels:         []u32,
	width:          int,
	height:         int,
	configured_w:   i32,
	configured_h:   i32,
	configured_gen: u64,
}

@(private)
android_presenter_ready :: proc(_data: rawptr) -> bool {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	return g_android_host.window != nil && !g_android_host.suspended && g_android_host.pixel_w > 0 && g_android_host.pixel_h > 0
}

@(private)
android_presenter_acquire :: proc(data: rawptr, width, height: int) -> (
	buf: Pixel_Buffer,
	front: Pixel_Buffer,
	slot_dirty: []Damage_Rect,
	full_paint: bool,
	ok: bool,
) {
	p := cast(^Android_Presenter)data
	if p == nil || width <= 0 || height <= 0 {return}

	sync.mutex_lock(&g_android_host.mutex)
	has_window := g_android_host.window != nil && !g_android_host.suspended
	gen := g_android_host.surface_gen
	sync.mutex_unlock(&g_android_host.mutex)
	if !has_window {return}

	need := width * height
	resized := p.width != width || p.height != height || len(p.pixels) < need || p.configured_gen != gen
	if len(p.pixels) < need {
		if p.pixels != nil {delete(p.pixels, p.allocator)}
		arr, err := make([]u32, need, p.allocator)
		if err != nil {return}
		p.pixels = arr
	}
	p.width = width
	p.height = height

	buf = Pixel_Buffer{
		pixels = p.pixels[:need],
		width  = width,
		height = height,
		stride = width,
	}
	return buf, buf, nil, resized, true
}

@(private)
android_presenter_present :: proc(data: rawptr, buf: Pixel_Buffer, damage: []Damage_Rect, _reveal_window: bool) -> Presenter_Result {
	p := cast(^Android_Presenter)data
	if p == nil || buf.width <= 0 || buf.height <= 0 || len(buf.pixels) == 0 {
		return .Skipped_Transient
	}

	nw_raw, surface_gen, _, _, has_win := android_acquire_native_window()
	if !has_win || nw_raw == nil {
		return .Skipped_Transient
	}
	defer android_release_native_window(nw_raw)
	nw := cast(^ANativeWindow)nw_raw

	w := i32(buf.width)
	h := i32(buf.height)
	if p.configured_w != w || p.configured_h != h || p.configured_gen != surface_gen {
		_ = ANativeWindow_setBuffersGeometry(nw, w, h, WINDOW_FORMAT_RGBA_8888)
		p.configured_w = w
		p.configured_h = h
		p.configured_gen = surface_gen
	}

	dl, dt, dr, db, has_dmg := android_damage_bounds(damage, buf.width, buf.height)
	if !has_dmg {return .Presented}

	dirty := ARect{left = i32(dl), top = i32(dt), right = i32(dr), bottom = i32(db)}
	locked: ANativeWindow_Buffer
	if ANativeWindow_lock(nw, &locked, &dirty) != 0 {
		return .Skipped_Transient
	}
	defer _ = ANativeWindow_unlockAndPost(nw)

	if locked.bits == nil || locked.stride <= 0 || locked.width <= 0 || locked.height <= 0 {
		return .Skipped_Transient
	}

	copy_l := clamp(int(dirty.left), 0, min(buf.width, int(locked.width)))
	copy_t := clamp(int(dirty.top), 0, min(buf.height, int(locked.height)))
	copy_r := clamp(int(dirty.right), copy_l, min(buf.width, int(locked.width)))
	copy_b := clamp(int(dirty.bottom), copy_t, min(buf.height, int(locked.height)))
	android_swizzle_argb_to_rgba(
		cast([^]u32)locked.bits,
		int(locked.stride),
		buf.pixels,
		buf.stride,
		copy_l, copy_t, copy_r, copy_b,
	)
	return .Presented
}

@(private)
android_presenter_destroy :: proc(data: rawptr) {
	p := cast(^Android_Presenter)data
	if p == nil {return}
	if p.pixels != nil {delete(p.pixels, p.allocator)}
	free(p, p.allocator)
}

// -----------------------------------------------------------------------------
// Backend Implementation
// -----------------------------------------------------------------------------

@(private)
Android_Backend_State :: struct {
	allocator:      mem.Allocator,
	drain_scratch:  [dynamic]Event,
	released_texts: [dynamic]string,
}

@(private)
android_free_released_texts :: proc(st: ^Android_Backend_State) {
	for s in st.released_texts {delete(s)}
	clear(&st.released_texts)
}

@(private)
android_capabilities :: proc(_data: rawptr) -> Capabilities {
	return {
		.Native_Alert,
		.Native_Context_Menu,
		.Native_Edit_Menu,
		.Native_Selection_Handles,
		.Touch_Screen,
		.Haptics,
		.Accessibility,
	}
}

@(private)
android_metrics :: proc(_data: rawptr) -> Metrics {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	return {
		system_theme = g_android_host.dark_mode ? .Dark : .Light,
		ui_scale     = g_android_host.density > 0 ? g_android_host.density : 1.0,
		font_scale   = 1.0,
		is_tablet    = g_android_host.is_tablet,
	}
}

@(private)
android_poll_events :: proc(data: rawptr, sink: Event_Sink) {
	st := cast(^Android_Backend_State)data
	if st == nil || sink.push == nil {return}

	// Safe to free strings committed on the previous drain now that the caller has processed them.
	android_free_released_texts(st)

	clear(&st.drain_scratch)
	sync.mutex_lock(&g_android_host.mutex)
	_ = queue_drain(&g_android_host.events, &st.drain_scratch)
	if len(g_android_host.owned_texts) > 0 {
		append(&st.released_texts, ..g_android_host.owned_texts[:])
		clear(&g_android_host.owned_texts)
	}
	sync.mutex_unlock(&g_android_host.mutex)

	android_drain_pipe()
	for ev in st.drain_scratch {
		sink.push(sink.data, ev)
	}
}

@(private)
android_wait_events :: proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool {
	if queue_len(&g_android_host.events) == 0 && timeout_ms != 0 {
		sync.mutex_lock(&g_android_host.mutex)
		read_fd := g_android_host.wake_read_fd
		pipe_ok := g_android_host.pipe_ready
		sync.mutex_unlock(&g_android_host.mutex)

		if pipe_ok {
			pfd := posix.pollfd{fd = read_fd, events = {.IN}}
			_ = posix.poll(&pfd, 1, c.int(timeout_ms))
		}
	}
	before := queue_len(&g_android_host.events)
	android_poll_events(data, sink)
	return before > 0
}

@(private)
android_wake_up :: proc(_data: rawptr) {
	sync.mutex_lock(&g_android_host.mutex)
	vm := g_android_host.java_vm
	act := g_android_host.activity
	mid := g_android_host.mid_request_frame
	android_wake_locked()
	sync.mutex_unlock(&g_android_host.mutex)
	if vm != nil && act != nil && mid != nil {
		if env := android_jni_env(vm); env != nil {
			p_jni_call_void_method_a(env, act, mid, nil)
			_ = android_clear_exception(env)
		}
	}
}

@(private)
android_create_window :: proc(_data: rawptr, _desc: Window_Desc) -> (Window_Handle, bool) {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)

	g_android_host.main_window = Window_Handle(1)
	if g_android_host.pixel_w > 0 && g_android_host.pixel_h > 0 {
		geom := android_geometry_locked()
		android_push_event_locked({
			window       = g_android_host.main_window,
			timestamp_ns = android_now_ns(),
			payload      = Event_Window_Resize{geometry = geom},
		})
	}
	return g_android_host.main_window, true
}

@(private)
android_destroy_window :: proc(_data: rawptr, handle: Window_Handle) {
	sync.mutex_lock(&g_android_host.mutex)
	if g_android_host.main_window == handle {
		g_android_host.main_window = INVALID_WINDOW
	}
	sync.mutex_unlock(&g_android_host.mutex)
}

@(private)
android_window_geometry :: proc(_data: rawptr, _handle: Window_Handle) -> Window_Geometry {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	return android_geometry_locked()
}

@(private)
android_is_window_focused :: proc(_data: rawptr, _handle: Window_Handle) -> bool {
	sync.mutex_lock(&g_android_host.mutex)
	defer sync.mutex_unlock(&g_android_host.mutex)
	return g_android_host.focused
}

@(private)
android_clipboard_get_text :: proc(_data: rawptr, _kind: Clipboard_Kind, alloc: mem.Allocator) -> (string, bool) {
	sync.mutex_lock(&g_android_host.mutex)
	vm := g_android_host.java_vm
	act := g_android_host.activity
	mid := g_android_host.mid_get_clipboard
	sync.mutex_unlock(&g_android_host.mutex)
	if vm == nil || act == nil || mid == nil {return "", false}

	env := android_jni_env(vm)
	if env == nil {return "", false}

	jstr := p_jni_call_object_method_a(env, act, mid, nil)
	if android_clear_exception(env) || jstr == nil {return "", false}
	defer p_jni_delete_local_ref(env, jstr)

	chars := p_jni_get_string_utf_chars(env, jstr, nil)
	if chars == nil {return "", false}
	defer p_jni_release_string_utf_chars(env, jstr, chars)

	cloned, err := strings.clone(string(chars), alloc)
	if err != nil {return "", false}
	return cloned, true
}

@(private)
android_clipboard_set_text :: proc(_data: rawptr, _kind: Clipboard_Kind, text: string) -> bool {
	sync.mutex_lock(&g_android_host.mutex)
	vm := g_android_host.java_vm
	act := g_android_host.activity
	mid := g_android_host.mid_set_clipboard
	sync.mutex_unlock(&g_android_host.mutex)
	if vm == nil || act == nil || mid == nil {return false}

	env := android_jni_env(vm)
	if env == nil {return false}

	cstr := strings.clone_to_cstring(text, context.temp_allocator)
	jstr := p_jni_new_string_utf(env, cstr)
	if android_clear_exception(env) || jstr == nil {return false}
	defer p_jni_delete_local_ref(env, jstr)

	args := [1]jvalue{{l = jstr}}
	ok := p_jni_call_boolean_method_a(env, act, mid, raw_data(&args))
	if android_clear_exception(env) {return false}
	return ok == JNI_TRUE
}

@(private)
android_clipboard_has_text :: proc(_data: rawptr, _kind: Clipboard_Kind) -> bool {
	sync.mutex_lock(&g_android_host.mutex)
	vm := g_android_host.java_vm
	act := g_android_host.activity
	mid := g_android_host.mid_has_clipboard
	sync.mutex_unlock(&g_android_host.mutex)
	if vm == nil || act == nil || mid == nil {return false}

	env := android_jni_env(vm)
	if env == nil {return false}

	ok := p_jni_call_boolean_method_a(env, act, mid, nil)
	if android_clear_exception(env) {return false}
	return ok == JNI_TRUE
}

@(private)
android_create_presenter :: proc(data: rawptr, _handle: Window_Handle) -> (Surface_Presenter, bool) {
	st := cast(^Android_Backend_State)data
	alloc := st != nil ? st.allocator : context.allocator
	p, err := new(Android_Presenter, alloc)
	if err != nil {return {}, false}
	p.allocator = alloc
	return Surface_Presenter{
		data           = p,
		ready          = android_presenter_ready,
		acquire_target = android_presenter_acquire,
		present_target = android_presenter_present,
		destroy        = android_presenter_destroy,
	}, true
}

@(private)
android_shutdown :: proc(data: rawptr) {
	st := cast(^Android_Backend_State)data
	if st != nil {
		android_free_released_texts(st)
		delete(st.released_texts)
		delete(st.drain_scratch)
		free(st, st.allocator)
	}
	sync.mutex_lock(&g_android_host.mutex)
	for s in g_android_host.owned_texts {delete(s)}
	delete(g_android_host.owned_texts)
	g_android_host.owned_texts = nil
	queue_destroy(&g_android_host.events)
	sync.mutex_unlock(&g_android_host.mutex)
}

android_backend :: proc(allocator := context.allocator) -> (Backend, bool) {
	st, err := new(Android_Backend_State, allocator)
	if err != nil {return {}, false}
	st.allocator = allocator
	st.drain_scratch = make([dynamic]Event, 0, 64, allocator)
	st.released_texts = make([dynamic]string, 0, 16, allocator)

	sync.mutex_lock(&g_android_host.mutex)
	android_ensure_pipe_locked()
	if g_android_host.events.events == nil {
		queue_init(&g_android_host.events, 64, allocator)
	}
	sync.mutex_unlock(&g_android_host.mutex)

	return Backend{
		data               = st,
		capabilities       = android_capabilities,
		metrics            = android_metrics,
		poll_events        = android_poll_events,
		wait_events        = android_wait_events,
		wake_up            = android_wake_up,
		create_window      = android_create_window,
		destroy_window     = android_destroy_window,
		window_geometry    = android_window_geometry,
		is_window_focused  = android_is_window_focused,
		clipboard_get_text = android_clipboard_get_text,
		clipboard_set_text = android_clipboard_set_text,
		clipboard_has_text = android_clipboard_has_text,
		create_presenter   = android_create_presenter,
		shutdown           = android_shutdown,
	}, true
}

} // when ODIN_PLATFORM_SUBTARGET == .Android
