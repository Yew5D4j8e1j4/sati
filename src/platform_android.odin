#+build linux
package sati

import "base:runtime"
import "core:c"
import "core:mem"
import "core:strings"
import "core:sync"
import SDL "../vendor/sdl3"

when ODIN_PLATFORM_SUBTARGET == .Android {
	@(private)
	jint :: i32
	@(private)
	jlong :: i64
	@(private)
	jfloat :: f32
	@(private)
	jboolean :: u8
	@(private)
	jbyte :: i8
	@(private)
	jsize :: jint
	@(private)
	jobject :: distinct rawptr
	@(private)
	jclass :: distinct jobject
	@(private)
	jstring :: distinct jobject
	@(private)
	jbyteArray :: distinct jobject
	@(private)
	jobjectArray :: distinct jobject
	@(private)
	jmethodID :: distinct rawptr
	@(private)
	jvalue :: struct #raw_union {
		z: jboolean,
		b: jbyte,
		c: u16,
		s: i16,
		i: jint,
		j: jlong,
		f: jfloat,
		d: f64,
		l: jobject,
	}
	#assert(size_of(jvalue) == 8)

	@(private)
	JNIEnv :: ^JNINativeInterface
	@(private)
	JavaVM :: ^JNIInvokeInterface

	@(private)
	JNIInvokeInterface :: struct {
		reserved0:                  rawptr,
		reserved1:                  rawptr,
		reserved2:                  rawptr,
		DestroyJavaVM:              proc "c" (vm: ^JavaVM) -> jint,
		AttachCurrentThread:        proc "c" (vm: ^JavaVM, penv: ^^JNIEnv, args: rawptr) -> jint,
		DetachCurrentThread:        proc "c" (vm: ^JavaVM) -> jint,
		GetEnv:                     proc "c" (vm: ^JavaVM, penv: ^rawptr, version: jint) -> jint,
		AttachCurrentThreadAsDaemon: proc "c" (vm: ^JavaVM, penv: ^^JNIEnv, args: rawptr) -> jint,
	}

	@(private)
	JNINativeInterface :: struct {
		table: [232]rawptr,
	}

	@(private) JNI_VERSION_1_6 :: jint(0x00010006)
	@(private) JNI_OK :: jint(0)
	@(private) JNI_EDETACHED :: jint(-2)

	@(private)
	jni_find_class :: proc "c" (env: ^JNIEnv, name: cstring) -> jclass {
		fn := cast(proc "c" (^JNIEnv, cstring) -> jclass)env^.table[6]
		return fn(env, name)
	}
	@(private)
	jni_exception_check :: proc "c" (env: ^JNIEnv) -> bool {
		fn := cast(proc "c" (^JNIEnv) -> jboolean)env^.table[15]
		return fn(env) != 0
	}
	@(private)
	jni_exception_clear :: proc "c" (env: ^JNIEnv) {
		fn := cast(proc "c" (^JNIEnv))env^.table[17]
		fn(env)
	}
	@(private)
	jni_new_global_ref :: proc "c" (env: ^JNIEnv, obj: jobject) -> jobject {
		fn := cast(proc "c" (^JNIEnv, jobject) -> jobject)env^.table[21]
		return fn(env, obj)
	}
	@(private)
	jni_delete_global_ref :: proc "c" (env: ^JNIEnv, obj: jobject) {
		fn := cast(proc "c" (^JNIEnv, jobject))env^.table[22]
		fn(env, obj)
	}
	@(private)
	jni_delete_local_ref :: proc "c" (env: ^JNIEnv, obj: jobject) {
		fn := cast(proc "c" (^JNIEnv, jobject))env^.table[23]
		fn(env, obj)
	}
	@(private)
	jni_get_object_class :: proc "c" (env: ^JNIEnv, obj: jobject) -> jclass {
		fn := cast(proc "c" (^JNIEnv, jobject) -> jclass)env^.table[31]
		return fn(env, obj)
	}
	@(private)
	jni_get_method_id :: proc "c" (env: ^JNIEnv, cls: jclass, name, sig: cstring) -> jmethodID {
		fn := cast(proc "c" (^JNIEnv, jclass, cstring, cstring) -> jmethodID)env^.table[33]
		return fn(env, cls, name, sig)
	}
	@(private)
	jni_call_object_method_a :: proc "c" (env: ^JNIEnv, obj: jobject, mid: jmethodID, args: [^]jvalue) -> jobject {
		fn := cast(proc "c" (^JNIEnv, jobject, jmethodID, [^]jvalue) -> jobject)env^.table[36]
		return fn(env, obj, mid, args)
	}
	@(private)
	jni_call_boolean_method_a :: proc "c" (env: ^JNIEnv, obj: jobject, mid: jmethodID, args: [^]jvalue) -> jboolean {
		fn := cast(proc "c" (^JNIEnv, jobject, jmethodID, [^]jvalue) -> jboolean)env^.table[39]
		return fn(env, obj, mid, args)
	}
	@(private)
	jni_call_void_method_a :: proc "c" (env: ^JNIEnv, obj: jobject, mid: jmethodID, args: [^]jvalue) {
		fn := cast(proc "c" (^JNIEnv, jobject, jmethodID, [^]jvalue))env^.table[63]
		fn(env, obj, mid, args)
	}
	@(private)
	jni_new_string_utf :: proc "c" (env: ^JNIEnv, utf: cstring) -> jstring {
		fn := cast(proc "c" (^JNIEnv, cstring) -> jstring)env^.table[167]
		return fn(env, utf)
	}
	@(private)
	jni_get_string_utf_chars :: proc "c" (env: ^JNIEnv, str: jstring, is_copy: ^jboolean = nil) -> cstring {
		fn := cast(proc "c" (^JNIEnv, jstring, ^jboolean) -> cstring)env^.table[169]
		return fn(env, str, is_copy)
	}
	@(private)
	jni_release_string_utf_chars :: proc "c" (env: ^JNIEnv, str: jstring, chars: cstring) {
		fn := cast(proc "c" (^JNIEnv, jstring, cstring))env^.table[170]
		fn(env, str, chars)
	}
	@(private)
	jni_get_array_length :: proc "c" (env: ^JNIEnv, arr: jobject) -> jsize {
		fn := cast(proc "c" (^JNIEnv, jobject) -> jsize)env^.table[171]
		return fn(env, arr)
	}
	@(private)
	jni_new_object_array :: proc "c" (env: ^JNIEnv, len: jsize, cls: jclass, init: jobject) -> jobjectArray {
		fn := cast(proc "c" (^JNIEnv, jsize, jclass, jobject) -> jobjectArray)env^.table[172]
		return fn(env, len, cls, init)
	}
	@(private)
	jni_set_object_array_element :: proc "c" (env: ^JNIEnv, arr: jobjectArray, idx: jsize, val: jobject) {
		fn := cast(proc "c" (^JNIEnv, jobjectArray, jsize, jobject))env^.table[174]
		fn(env, arr, idx, val)
	}
	@(private)
	jni_new_byte_array :: proc "c" (env: ^JNIEnv, len: jsize) -> jbyteArray {
		fn := cast(proc "c" (^JNIEnv, jsize) -> jbyteArray)env^.table[176]
		return fn(env, len)
	}
	@(private)
	jni_get_byte_array_region :: proc "c" (env: ^JNIEnv, arr: jbyteArray, start, len: jsize, buf: [^]jbyte) {
		fn := cast(proc "c" (^JNIEnv, jbyteArray, jsize, jsize, [^]jbyte))env^.table[200]
		fn(env, arr, start, len, buf)
	}
	@(private)
	jni_set_byte_array_region :: proc "c" (env: ^JNIEnv, arr: jbyteArray, start, len: jsize, buf: [^]jbyte) {
		fn := cast(proc "c" (^JNIEnv, jbyteArray, jsize, jsize, [^]jbyte))env^.table[208]
		fn(env, arr, start, len, buf)
	}
	@(private)
	jni_get_java_vm :: proc "c" (env: ^JNIEnv, vm: ^^JavaVM) -> jint {
		fn := cast(proc "c" (^JNIEnv, ^^JavaVM) -> jint)env^.table[219]
		return fn(env, vm)
	}

	@(private)
	g_android_mutex: sync.Mutex
	@(private)
	g_android_vm: ^JavaVM
	@(private)
	g_android_activity: jobject
	@(private)
	g_android_string_class: jclass
	@(private)
	g_android_state: ^State
	@(private)
	g_mid_sync_text_bridge: jmethodID
	@(private)
	g_mid_set_back_intercept: jmethodID
	@(private)
	g_mid_perform_haptic: jmethodID
	@(private)
	g_mid_show_alert_async: jmethodID
	@(private)
	g_mid_show_popup_menu_async: jmethodID
	@(private)
	g_mid_rasterize_emoji: jmethodID
	@(private)
	g_mid_set_rich_clipboard: jmethodID
	@(private)
	g_mid_get_styled_clipboard_payload: jmethodID
	@(private)
	g_mid_text_preferences: jmethodID
	@(private)
	g_text_preferences_pending: bool

	@(private)
	android_with_env :: proc() -> (env: ^JNIEnv, attached: bool, ok: bool) {
		if g_android_vm == nil {return nil, false, false}
		raw_env: rawptr
		res := g_android_vm^.GetEnv(g_android_vm, &raw_env, JNI_VERSION_1_6)
		if res == JNI_OK {
			return cast(^JNIEnv)raw_env, false, true
		}
		if res == JNI_EDETACHED {
			if g_android_vm^.AttachCurrentThread(g_android_vm, &env, nil) == JNI_OK {
				return env, true, true
			}
		}
		return nil, false, false
	}

	@(private)
	android_platform_capabilities :: proc() -> Platform_Capabilities {
		return {
			.Native_File_Dialog,
			.Native_Folder_Dialog,
			.Native_Alert,
			.Native_Edit_Menu,
			.Native_Selection_Handles,
			.Touch_Screen,
			.Haptics,
			.Accessibility,
		}
	}

	@(private)
	android_platform_init :: proc(state: ^State) {
		sync.mutex_guard(&g_android_mutex)
		g_android_state = state
		env := cast(^JNIEnv)SDL.GetAndroidJNIEnv()
		act := cast(jobject)SDL.GetAndroidActivity()
		if env == nil || act == nil {return}
		defer jni_delete_local_ref(env, act)

		_ = jni_get_java_vm(env, &g_android_vm)
		g_android_activity = jni_new_global_ref(env, act)
		cls := jni_get_object_class(env, act)
		if cls != nil {
			defer jni_delete_local_ref(env, jobject(cls))
			g_mid_sync_text_bridge = jni_get_method_id(env, cls, "syncTextBridge", "(JZI)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_sync_text_bridge = nil}
			android_accessibility_init_java(env, cls)
			g_mid_set_back_intercept = jni_get_method_id(env, cls, "setBackIntercept", "(Z)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_set_back_intercept = nil}
			g_mid_perform_haptic = jni_get_method_id(env, cls, "performHaptic", "(I)Z")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_perform_haptic = nil}
			g_mid_show_alert_async = jni_get_method_id(env, cls, "showAlertAsync", "(JLjava/lang/String;Ljava/lang/String;I[Ljava/lang/String;II)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_show_alert_async = nil}
			g_mid_show_popup_menu_async = jni_get_method_id(env, cls, "showPopupMenuAsync", "(JII[Ljava/lang/String;[Z)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_show_popup_menu_async = nil}
			g_mid_rasterize_emoji = jni_get_method_id(env, cls, "rasterizeSystemEmoji", "([BI)[B")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_rasterize_emoji = nil}
			g_mid_set_rich_clipboard = jni_get_method_id(env, cls, "setRichClipboardPayload", "([B)Z")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_set_rich_clipboard = nil}
			g_mid_get_styled_clipboard_payload = jni_get_method_id(env, cls, "getStyledClipboardPayload", "()[B")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_get_styled_clipboard_payload = nil}
			g_mid_text_preferences = jni_get_method_id(env, cls, "getTextPreferences", "()[F")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_text_preferences = nil}
			g_text_preferences_pending = true
		}
		str_cls := jni_find_class(env, "java/lang/String")
		if str_cls != nil {
			g_android_string_class = cast(jclass)jni_new_global_ref(env, jobject(str_cls))
			jni_delete_local_ref(env, jobject(str_cls))
		}
	}

	@(private)
	android_platform_shutdown :: proc(state: ^State) {
		sync.mutex_guard(&g_android_mutex)
		if g_android_state == state {g_android_state = nil}
		env, attached, ok := android_with_env()
		if ok {
			if g_android_activity != nil {
				jni_delete_global_ref(env, g_android_activity)
				g_android_activity = nil
			}
			if g_android_string_class != nil {
				jni_delete_global_ref(env, jobject(g_android_string_class))
				g_android_string_class = nil
			}
			if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		}
		g_mid_sync_text_bridge = nil
		android_accessibility_shutdown()
		g_mid_set_back_intercept = nil
		g_mid_perform_haptic = nil
		g_mid_show_alert_async = nil
		g_mid_show_popup_menu_async = nil
		g_mid_rasterize_emoji = nil
		g_mid_set_rich_clipboard = nil
		g_mid_get_styled_clipboard_payload = nil
		g_mid_text_preferences = nil
		g_text_preferences_pending = false
	}

	@(private)
	android_sync_text_preferences :: proc(state: ^State) -> bool {
		sync.mutex_guard(&g_android_mutex)
		if state != g_android_state || !g_text_preferences_pending {return false}
		g_text_preferences_pending = false
		if g_android_activity == nil || g_mid_text_preferences == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		result := jni_call_object_method_a(env, g_android_activity, g_mid_text_preferences, nil)
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		if result == nil {return false}
		defer jni_delete_local_ref(env, result)
		values: [102]jfloat
		if jni_get_array_length(env, result) != len(values) {return false}
		get_float_region := cast(proc "c" (^JNIEnv, jobject, jsize, jsize, [^]jfloat))env^.table[205]
		get_float_region(env, result, 0, len(values), raw_data(values[:]))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		if !(values[0] > 0) || !is_finite_f32(values[0]) {return false}
		for size in values[2:] {
			if !(size > 0) || !is_finite_f32(size) {return false}
		}
		state.metrics.font_scale = values[0]
		state.metrics.reduced_motion = values[1] != 0
		copy(state.text_size_curve[1:], values[2:])
		return true
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnTextPreferencesChanged :: proc "c" (_: ^JNIEnv, _: jclass) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		g_text_preferences_pending = true
		if g_android_state != nil {request_frame(g_android_state.ctx)}
	}

	android_set_rich_clipboard :: proc(payload: string) -> bool {
		if g_android_activity == nil || g_mid_set_rich_clipboard == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		payload_arr := jni_new_byte_array(env, jsize(len(payload)))
		if payload_arr == nil {
			if jni_exception_check(env) {jni_exception_clear(env)}
			return false
		}
		defer jni_delete_local_ref(env, jobject(payload_arr))
		if len(payload) > 0 {jni_set_byte_array_region(env, payload_arr, 0, jsize(len(payload)), cast([^]jbyte)raw_data(payload))}
		args := [1]jvalue{{l = jobject(payload_arr)}}
		result := jni_call_boolean_method_a(env, g_android_activity, g_mid_set_rich_clipboard, &args[0])
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return result != 0
	}

	android_get_styled_clipboard_payload :: proc(allocator: mem.Allocator) -> ([]u8, bool) {
		if g_android_activity == nil || g_mid_get_styled_clipboard_payload == nil {return nil, false}
		env, attached, ok := android_with_env()
		if !ok {return nil, false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		obj := jni_call_object_method_a(env, g_android_activity, g_mid_get_styled_clipboard_payload, nil)
		if jni_exception_check(env) {jni_exception_clear(env); return nil, false}
		if obj == nil {return nil, false}
		defer jni_delete_local_ref(env, obj)
		n := int(jni_get_array_length(env, obj))
		if n <= 0 || n > 1024 * 1024 {return nil, false}
		out, err := make([]u8, n, allocator)
		if err != nil {return nil, false}
		jni_get_byte_array_region(env, cast(jbyteArray)obj, 0, jsize(n), cast([^]jbyte)raw_data(out))
		if jni_exception_check(env) {jni_exception_clear(env); delete(out, allocator); return nil, false}
		return out, true
	}

	@(private)
	android_text_bridge_sync :: proc(state: ^State, snap: ^Text_Bridge_Snapshot) {
		if state == nil || snap == nil || g_android_activity == nil || g_mid_sync_text_bridge == nil {return}
		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [3]jvalue{
			{j = jlong(snap.revision)},
			{z = snap.active ? 1 : 0},
			{i = jint(state.text_bridge.ime_show_seq)},
		}
		jni_call_void_method_a(env, g_android_activity, g_mid_sync_text_bridge, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_text_bridge_edit_menu :: proc(_: ^State, _: bool, _: Bounds) {}

	@(private)
	android_set_back_intercept :: proc(_: ^State, intercept: bool) {
		if g_android_activity == nil || g_mid_set_back_intercept == nil {return}
		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [1]jvalue{{z = intercept ? 1 : 0}}
		jni_call_void_method_a(env, g_android_activity, g_mid_set_back_intercept, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_trigger_haptic :: proc(_: rawptr, kind: Haptic_Kind) -> bool {
		if g_android_activity == nil || g_mid_perform_haptic == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [1]jvalue{{i = jint(kind)}}
		res := jni_call_boolean_method_a(env, g_android_activity, g_mid_perform_haptic, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return res != 0
	}

	@(private)
	android_show_alert :: proc(_: ^State, req: Alert_Request) -> bool {
		if g_android_activity == nil || g_mid_show_alert_async == nil || g_android_string_class == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		c_title, _ := strings.clone_to_cstring(req.config.title, context.temp_allocator)
		c_msg, _ := strings.clone_to_cstring(req.config.message, context.temp_allocator)
		j_title := jni_new_string_utf(env, c_title != nil ? c_title : "")
		j_msg := jni_new_string_utf(env, c_msg != nil ? c_msg : "")
		defer {
			if j_title != nil {jni_delete_local_ref(env, jobject(j_title))}
			if j_msg != nil {jni_delete_local_ref(env, jobject(j_msg))}
		}

		btn_count := len(req.config.buttons)
		j_btns := jni_new_object_array(env, jsize(btn_count), g_android_string_class, nil)
		if j_btns == nil {return false}
		defer jni_delete_local_ref(env, jobject(j_btns))
		for b, i in req.config.buttons {
			cb, _ := strings.clone_to_cstring(b, context.temp_allocator)
			jb := jni_new_string_utf(env, cb != nil ? cb : "")
			jni_set_object_array_element(env, j_btns, jsize(i), jobject(jb))
			if jb != nil {jni_delete_local_ref(env, jobject(jb))}
		}

		args := [7]jvalue{
			{j = jlong(req.handle)},
			{l = jobject(j_title)},
			{l = jobject(j_msg)},
			{i = jint(req.config.severity)},
			{l = jobject(j_btns)},
			{i = jint(req.config.default_button)},
			{i = jint(req.config.cancel_button)},
		}
		jni_call_void_method_a(env, g_android_activity, g_mid_show_alert_async, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return true
	}

	@(private)
	android_show_popup_menu :: proc(_: ^State, _: ^Popup_Menu_Request) -> bool {
		return false
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnInsetsChanged :: proc "c" (
		_: ^JNIEnv, _: jclass, l, t, r, b, ime_bottom_px: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		scale := state.metrics.ui_scale > 0 ? state.metrics.ui_scale : 1
		state.metrics.safe_area = {
			left   = f32(max(l, 0)) / scale,
			top    = f32(max(t, 0)) / scale,
			right  = f32(max(r, 0)) / scale,
			bottom = f32(max(b, 0)) / scale,
		}
		ime_dp := f32(max(ime_bottom_px, 0)) / scale
		state.metrics.keyboard_inset = ime_dp
		state.metrics.keyboard_visible = ime_bottom_px > 0
		request_frame(state.ctx)
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnAlertResult :: proc "c" (
		_: ^JNIEnv, _: jclass, handle: jlong, btn_index: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		status: Dialog_Status = btn_index >= 0 ? .Accepted : .Cancelled
		dialog_complete_alert(state, Dialog_Handle(handle), status, int(btn_index))
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnPopupMenuResult :: proc "c" (
		_: ^JNIEnv, _: jclass, handle: jlong, index: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		_ = handle; _ = index
		request_frame(state.ctx)
	}

	@(export)
	Java_org_sati_SatiActivity_nativeWakeFrame :: proc "c" (_: ^JNIEnv, _: jclass) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		if g_android_state != nil {request_frame(g_android_state.ctx)}
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnAccessibilityAction :: proc "c" (
		env: ^JNIEnv, _: jclass, target_id: jlong, action: jint, a, b: jint, text_array: jbyteArray,
	) -> jboolean {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		if target_id == 0 {return 0}
		if g_android_state == nil {return 0}
		text: string
		if text_array != nil {
			length := int(jni_get_array_length(env, jobject(text_array)))
			if length < 0 || length > 1024 * 1024 {return 0}
			if length > 0 {
				bytes, err := make([]u8, length, context.temp_allocator)
				if err != nil {return 0}
				jni_get_byte_array_region(env, text_array, 0, jsize(length), cast([^]jbyte)raw_data(bytes))
				if jni_exception_check(env) {jni_exception_clear(env); return 0}
				text = string(bytes)
			}
		}
		ok := android_accessibility_queue_action(Element_ID{u64(target_id)}, u8(action), a, b, text)
		return ok ? 1 : 0
	}

	@(export)
	Java_org_sati_SatiTextBridge_nativeGetTextSnapshot :: proc "c" (env: ^JNIEnv, _: jclass) -> jbyteArray {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil || env == nil {return nil}
		snap := text_bridge_read_snapshot(state, state.allocator)
		defer text_bridge_free_snapshot(&snap, state.allocator)
		packed, ok := text_bridge_pack_snapshot(&snap, state.allocator)
		if !ok {return nil}
		defer delete(packed, state.allocator)
		arr := jni_new_byte_array(env, jsize(len(packed)))
		if arr == nil {return nil}
		if len(packed) > 0 {
			jni_set_byte_array_region(env, arr, 0, jsize(len(packed)), cast([^]jbyte)raw_data(packed))
		}
		return arr
	}

	@(export)
	Java_org_sati_SatiTextBridge_nativePushTextCommand :: proc "c" (
		env: ^JNIEnv, _: jclass,
		kind: jint, owner, expected_rev, seq: jlong,
		text_utf8: jbyteArray, start_u16, end_u16, flags: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		in_cp := (flags & 1) != 0
		has_cursor := (flags & 2) != 0
		cmd := Text_Command{
			kind              = Text_Command_Kind(kind),
			target_owner      = {u64(owner)},
			expected_revision = u64(expected_rev),
			seq               = u64(seq),
			start_u16         = i32(start_u16),
			end_u16           = i32(end_u16),
			cursor_pos_u16    = i32(end_u16),
			has_cursor_pos    = has_cursor,
			in_codepoints     = in_cp,
		}
		if env != nil && text_utf8 != nil {
			n := int(jni_get_array_length(env, jobject(text_utf8)))
			if n > 0 {
				buf, err := make([]u8, n, state.allocator)
				if err == nil {
					defer delete(buf, state.allocator)
					jni_get_byte_array_region(env, text_utf8, 0, jsize(n), cast([^]jbyte)raw_data(buf))
					if jni_exception_check(env) {
						jni_exception_clear(env)
					} else {
						cmd.text = string(buf)
						text_bridge_push_command(state, cmd)
						return
					}
				}
			}
		}
		text_bridge_push_command(state, cmd)
	}

	@(export)
	Java_org_sati_SatiSelectionOverlay_nativeTextHandleDrag :: proc "c" (
		_: ^JNIEnv, _: jclass, owner: jlong, which: jint, x_px, y_px: jfloat, done: jboolean,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		scale := state.layout.pixel_density > 0 ? state.layout.pixel_density : 1
		text_bridge_push_command(state, {
			kind         = .Drag_Handle,
			target_owner = {u64(owner)},
			handle_kind  = Text_Handle_Kind(which),
			pos_dp       = {f32(x_px) / scale, f32(y_px) / scale},
			drag_done    = done != 0,
		})
	}

	@(private)
	android_rasterize_system_emoji :: proc(utf8_text: string, pixel_size: i32, allocator := context.temp_allocator) -> (pixels: []u8, width, height: i32, ok: bool) {
		if len(utf8_text) == 0 || pixel_size <= 0 || g_android_activity == nil || g_mid_rasterize_emoji == nil {
			return nil, 0, 0, false
		}
		env, attached, env_ok := android_with_env()
		if !env_ok {return nil, 0, 0, false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		size := min(pixel_size, 512)
		in_arr := jni_new_byte_array(env, jsize(len(utf8_text)))
		if in_arr == nil {
			if jni_exception_check(env) {jni_exception_clear(env)}
			return nil, 0, 0, false
		}
		defer jni_delete_local_ref(env, jobject(in_arr))
		jni_set_byte_array_region(env, in_arr, 0, jsize(len(utf8_text)), cast([^]jbyte)raw_data(utf8_text))

		args := [2]jvalue{{l = jobject(in_arr)}, {i = jint(size)}}
		out_obj := jni_call_object_method_a(env, g_android_activity, g_mid_rasterize_emoji, &args[0])
		if jni_exception_check(env) {
			jni_exception_clear(env)
			if out_obj != nil {jni_delete_local_ref(env, out_obj)}
			return nil, 0, 0, false
		}
		if out_obj == nil {return nil, 0, 0, false}
		defer jni_delete_local_ref(env, out_obj)

		out_arr := cast(jbyteArray)out_obj
		out_len := int(jni_get_array_length(env, out_obj))
		expected := int(size) * int(size) * 4
		if out_len != expected {return nil, 0, 0, false}

		buf, alloc_err := make([]u8, out_len, allocator)
		if alloc_err != nil {return nil, 0, 0, false}
		jni_get_byte_array_region(env, out_arr, 0, jsize(out_len), cast([^]jbyte)raw_data(buf))
		return buf, size, size, true
	}
}
