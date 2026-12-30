#+build linux:android
package sati

import "core:encoding/endian"
import "core:mem"
import "core:strings"
import "core:sync"

when ODIN_PLATFORM_SUBTARGET == .Android {

	@(private)
	Platform_A11y_Bridge :: struct {}

	@(private)
	Android_Accessibility_Field :: struct {
		target: Element_ID,
		value, hint: string,
		editable, read_only, password, multiline, disabled, focused: bool,
		input_kind: Text_Input_Kind,
		bounds: Bounds,
		label: string,
		virtual_id: int,
		selection_start, selection_end: i32,
	}

	@(private)
	Android_Accessibility_Action :: struct {
		target: Element_ID,
		kind: u8,
		a, b: i32,
		text: string,
	}

	@(private)
	Android_Accessibility_State :: struct {
		mutex: sync.Mutex,
		allocator: mem.Allocator,
		fields: [dynamic]Android_Accessibility_Field,
		actions: [dynamic]Android_Accessibility_Action,
		field_virtual_ids: map[u64]int,
		published_targets: map[u64]u8,
		next_field_virtual_id: int,
		method_publish: jmethodID,
	}

	@(private)
	g_android_accessibility: Android_Accessibility_State

	@(private)
	ANDROID_ACCESSIBILITY_MAX_NODES :: 20_000

	@(private)
	android_accessibility_begin_frame :: proc(state: ^State) {
		if state == nil {return}
		if g_android_accessibility.allocator.procedure == nil {
			g_android_accessibility.allocator = state.allocator
			g_android_accessibility.fields.allocator = state.allocator
			g_android_accessibility.actions.allocator = state.allocator
			g_android_accessibility.field_virtual_ids = make(map[u64]int, state.allocator)
			g_android_accessibility.published_targets = make(map[u64]u8, state.allocator)
			g_android_accessibility.next_field_virtual_id = 0x40000000
		}
		if true {
			sync.mutex_guard(&g_android_accessibility.mutex)
			for &field in g_android_accessibility.fields {field = {}}
			clear(&g_android_accessibility.fields)
		}
	}

	@(private)
	android_accessibility_register_field :: proc(
		state: ^State,
		target: Element_ID,
		config: Text_Input_Config,
		value: string,
	) {
		if state == nil || target.id == 0 {return}
		sync.mutex_guard(&g_android_accessibility.mutex)
		editable := !config.disabled && !config.read_only
		// Consume every action for this target in order. These commands live only
		// in this frame's command list, so they cannot attach to a later ID reuse.
		action_index := 0
		for action_index < len(g_android_accessibility.actions) {
			action := g_android_accessibility.actions[action_index]
			if action.target != target {
				action_index += 1
				continue
			}
			if !editable || action.kind == 3 && (config.password || config.input_kind == .Password) {
				if action.text != "" {delete(action.text, g_android_accessibility.allocator)}
				ordered_remove(&g_android_accessibility.actions, action_index)
				continue
			}
			state.interaction.focus = {id = target, visible = true}
			cmd := Text_Command{target_owner = target, expected_revision = 0}
			switch action.kind {
			case 1:
			case 2:
				cmd.kind = .Replace_Range_UTF16
				cmd.start_u16 = 0
				cmd.end_u16 = i32(utf16_len(value))
				if action.text != "" {
					cloned, err := strings.clone(action.text, state.text_bridge.allocator)
					if err == nil {cmd.text = cloned}
				}
				if cmd.text != "" || action.text == "" {
					if _, append_err := append(&state.text_bridge.frame_commands, cmd); append_err != nil && cmd.text != "" {
						delete(cmd.text, state.text_bridge.allocator)
					}
				}
			case 3:
				cmd.kind = .Set_Selection_UTF16
				cmd.start_u16 = action.a
				cmd.end_u16 = action.b
				_, _ = append(&state.text_bridge.frame_commands, cmd)
			}
			if action.text != "" {delete(action.text, g_android_accessibility.allocator)}
			ordered_remove(&g_android_accessibility.actions, action_index)
		}
		virtual_id := g_android_accessibility.field_virtual_ids[target.id]
		if virtual_id == 0 {
			virtual_id = g_android_accessibility.next_field_virtual_id
			g_android_accessibility.next_field_virtual_id += 1
			g_android_accessibility.field_virtual_ids[target.id] = virtual_id
		}
		field := Android_Accessibility_Field{
			target = target,
			value = "",
			hint = "",
			editable = !config.disabled && !config.read_only,
			read_only = config.read_only,
			password = config.password || config.input_kind == .Password,
			multiline = config.multiline,
			disabled = config.disabled,
			focused = state.interaction.focus.id == target,
			input_kind = config.input_kind,
			virtual_id = virtual_id,
			selection_start = -1,
			selection_end = -1,
		}
		hint_copy, err := strings.clone(config.placeholder, scratch_allocator(state.layout.building.scratch))
		if err == nil {field.hint = hint_copy}
		append(&g_android_accessibility.fields, field)
	}

	@(private)
	android_accessibility_finish_field :: proc(state: ^State, target: Element_ID, value: string) {
		if state == nil || target.id == 0 {return}
		copy, err := strings.clone(value, scratch_allocator(state.layout.building.scratch))
		if err != nil {return}
		sync.mutex_guard(&g_android_accessibility.mutex)
		for &field in g_android_accessibility.fields {
			if field.target != target {continue}
			field.value = copy
			field.focused = state.interaction.focus.id == target
			field.selection_start = -1
			field.selection_end = -1
			if state.text_edit.owner == target {
				field.selection_start = i32(utf8_byte_to_utf16_unit(copy, state.text_edit.selection.anchor))
				field.selection_end = i32(utf8_byte_to_utf16_unit(copy, state.text_edit.selection.cursor))
			}
			return
		}
	}

	@(private)
	android_accessibility_queue_action :: proc(target: Element_ID, kind: u8, a, b: i32, text: string) -> bool {
		if target.id == 0 || kind < 1 || kind > 3 {return false}
		sync.mutex_guard(&g_android_accessibility.mutex)
		registered_flags := g_android_accessibility.published_targets[target.id]
		if registered_flags == 0 || registered_flags & 1 == 0 || kind == 3 && registered_flags & 2 != 0 {return false}
		action := Android_Accessibility_Action{target = target, kind = kind, a = a, b = b}
		if text != "" {
			cloned, err := strings.clone(text, g_android_accessibility.allocator)
			if err != nil {return false}
			action.text = cloned
		}
		if _, err := append(&g_android_accessibility.actions, action); err != nil {
			if action.text != "" {delete(action.text, g_android_accessibility.allocator)}
			return false
		}
		if g_android_state != nil {request_frame(g_android_state.ctx)}
		return true
	}

	@(private)
	android_accessibility_publish :: proc(state: ^State, frame: ^Element_Frame) {
		if state == nil || frame == nil || g_android_activity == nil || g_android_accessibility.method_publish == nil {return}
		allocator := state.allocator
		payload: [dynamic]u8
		payload.allocator = allocator
		defer delete(payload)
		virtual_ids: map[int]bool
		virtual_ids.allocator = allocator
		defer delete(virtual_ids)
		next_published_targets := make(map[u64]u8, allocator)

		text_count := 0
		for &element, index in frame.elements {
			if index == 0 || element.text == nil || element.text.value == "" || android_accessibility_is_field_content(frame, &element) {continue}
			_, visible := android_accessibility_visible_bounds(frame, &element)
			if visible {text_count += 1}
		}
		field_count := 0
		for field in g_android_accessibility.fields {
			index := frame.indices[field.target.id]
			if index == 0 {continue}
			_, visible := android_accessibility_visible_bounds(frame, &frame.elements[index])
			if visible {field_count += 1}
		}
		field_count = min(field_count, ANDROID_ACCESSIBILITY_MAX_NODES)
		text_budget := min(text_count, ANDROID_ACCESSIBILITY_MAX_NODES - field_count)
		count := field_count + text_budget
		append(&payload, 0, 0, 0, 0)
		endian.put_u32(payload[0:4], .Little, u32(count))

		text_emitted := 0
		for &element, index in frame.elements {
			if text_emitted >= text_budget {break}
			if index == 0 || element.text == nil || element.text.value == "" || android_accessibility_is_field_content(frame, &element) {continue}
			text := element.text.value
			bounds, visible := android_accessibility_visible_bounds(frame, &element)
			if !visible {continue}
			android_accessibility_append_node(&payload, &virtual_ids, element.id, 1, 0, 0, -1, -1, bounds, text, "", "", "", frame.pixel_density, allocator)
			text_emitted += 1
		}

		field_emitted := 0
		for &field in g_android_accessibility.fields {
			if field_emitted >= field_count {break}
			index := frame.indices[field.target.id]
			if index == 0 {continue}
			element := &frame.elements[index]
			bounds, visible := android_accessibility_visible_bounds(frame, element)
				if !visible {continue}
				field.bounds = bounds
				field.focused = state.interaction.focus.id == field.target
			parent := element.parent
			for sibling in 1 ..< index {
				candidate := &frame.elements[sibling]
				if candidate.parent == parent && candidate.text != nil && candidate.text.value != "" {
					field.label = candidate.text.value
				}
			}
			flags: u32
			if field.editable {flags |= 2}
			if field.read_only {flags |= 4}
			if field.password {flags |= 8}
			if field.multiline {flags |= 16}
			if field.focused {flags |= 32}
			if field.disabled {flags |= 64}
			if field.input_kind == .Username {flags |= 128}
			if field.input_kind == .Email {flags |= 256}
			if field.editable {
				published_flags: u8 = 1
				if field.password {published_flags |= 2}
				next_published_targets[field.target.id] = published_flags
			}
			android_accessibility_append_node(
				&payload, &virtual_ids, field.target.id, flags, field.target.id,
				field.virtual_id, field.selection_start, field.selection_end,
				field.bounds, "", field.label, field.hint, field.value, frame.pixel_density, allocator,
			)
			field_emitted += 1
		}

		// Unified Semantics_Tree nodes (buttons, checkboxes, switches, sliders, headings, etc.)
		for &snode in state.semantics.completed {
			if snode.id.id == 0 || snode.role == .Window || snode.role == .Text_Field {continue}
			if snode.bounds.width <= 0 || snode.bounds.height <= 0 {continue}
			sflags: u32 = 1 // visible
			if .Disabled in snode.state {sflags |= 64}
			if .Focused in snode.state {sflags |= 128}
			android_accessibility_append_node(
				&payload, &virtual_ids, snode.id.id, sflags, snode.id.id,
				0, -1, -1, snode.bounds, snode.label, snode.label, snode.hint, snode.value,
				frame.pixel_density, allocator,
			)
		}

		{
			sync.mutex_guard(&g_android_accessibility.mutex)
			delete(g_android_accessibility.published_targets)
			g_android_accessibility.published_targets = next_published_targets
			action_index := 0
			for action_index < len(g_android_accessibility.actions) {
				action := g_android_accessibility.actions[action_index]
				registered := false
				for field in g_android_accessibility.fields {
					if field.target == action.target {registered = true; break}
				}
				if registered {
					action_index += 1
					continue
				}
				if action.text != "" {delete(action.text, g_android_accessibility.allocator)}
				ordered_remove(&g_android_accessibility.actions, action_index)
			}
		}

		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		array := jni_new_byte_array(env, jsize(len(payload)))
		if array == nil {if jni_exception_check(env) {jni_exception_clear(env)}; return}
		defer jni_delete_local_ref(env, jobject(array))
		if len(payload) > 0 {jni_set_byte_array_region(env, array, 0, jsize(len(payload)), cast([^]jbyte)raw_data(payload[:]))}
		args := [1]jvalue{{l = jobject(array)}}
		jni_call_void_method_a(env, g_android_activity, g_android_accessibility.method_publish, &args[0])
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_accessibility_is_field_content :: proc(frame: ^Element_Frame, element: ^Element) -> bool {
		parent := element.parent
		for parent != 0 {
			id := frame.elements[parent].id
			for field in g_android_accessibility.fields {
				if field.target.id == id {return true}
			}
			parent = frame.elements[parent].parent
		}
		return false
	}

	@(private)
	android_accessibility_visible_bounds :: proc(frame: ^Element_Frame, element: ^Element) -> (Bounds, bool) {
		bounds := frame_element_bounds(frame, element)
		right := bounds.x + bounds.width
		bottom := bounds.y + bounds.height
		bounds.x = max(bounds.x, 0)
		bounds.y = max(bounds.y, 0)
		right = min(right, frame.viewport.x)
		bottom = min(bottom, frame.viewport.y)
		bounds.width = right - bounds.x
		bounds.height = bottom - bounds.y
		if bounds.width <= 0 || bounds.height <= 0 {return {}, false}
		clip := element.parent_clip
		for clip != 0 {
			if u64(clip) >= u64(len(frame.clips)) {return {}, false}
			geometry := frame.clips[clip]
			if geometry.axes.horizontal {
				right = min(right, geometry.bounds.x + geometry.bounds.width)
				bounds.x = max(bounds.x, geometry.bounds.x)
				bounds.width = right - bounds.x
			}
			if geometry.axes.vertical {
				bottom = min(bottom, geometry.bounds.y + geometry.bounds.height)
				bounds.y = max(bounds.y, geometry.bounds.y)
				bounds.height = bottom - bounds.y
			}
			if bounds.width <= 0 || bounds.height <= 0 {return {}, false}
			clip = geometry.parent_index
		}
		return bounds, bounds.width > 0 && bounds.height > 0
	}

	@(private)
	android_accessibility_append_node :: proc(
		payload: ^[dynamic]u8,
		used: ^map[int]bool,
		element_id: u64,
		flags: u32,
		target_id: u64,
		stable_virtual_id: int,
		selection_start, selection_end: i32,
		bounds: Bounds,
		text, label, hint, node_value: string,
		density: f32,
		allocator: mem.Allocator,
	) {
		virtual_id := stable_virtual_id
		if virtual_id == 0 {
			virtual_id = int(u32((element_id ~ (element_id >> 32)) & 0x3fffffff))
			if virtual_id == 0 {virtual_id = 1}
			for used[virtual_id] {virtual_id = virtual_id == 0x3fffffff ? 1 : virtual_id + 1}
		}
		used[virtual_id] = true
		start := len(payload)
		for _ in 0 ..< 40 {append(payload, 0)}
		endian.put_u32(payload[start:start+4], .Little, u32(virtual_id))
		endian.put_u64(payload[start+4:start+12], .Little, target_id)
		endian.put_u32(payload[start+12:start+16], .Little, flags)
		endian.put_i32(payload[start+16:start+20], .Little, selection_start)
		endian.put_i32(payload[start+20:start+24], .Little, selection_end)
		px := [4]f32{bounds.x, bounds.y, bounds.x + bounds.width, bounds.y + bounds.height} * density
		for value, index in px {endian.put_f32(payload[start+24+index*4:start+28+index*4], .Little, value)}
		values := [4]string{text, label, hint, node_value}
		for item in values {
			byte_len := len(item)
			field_start := len(payload)
			for _ in 0 ..< 4 + byte_len {append(payload, 0)}
			endian.put_u32(payload[field_start:field_start+4], .Little, u32(byte_len))
			if byte_len > 0 {copy(payload[field_start+4:], transmute([]u8)item)}
		}
	}

	@(private)
	android_accessibility_init_java :: proc(env: ^JNIEnv, cls: jclass) {
		g_android_accessibility.method_publish = jni_get_method_id(env, cls, "publishAccessibility", "([B)V")
		if jni_exception_check(env) {jni_exception_clear(env); g_android_accessibility.method_publish = nil}
	}

	@(private)
	android_accessibility_shutdown :: proc() {
		sync.mutex_guard(&g_android_accessibility.mutex)
		for action in g_android_accessibility.actions {
			if action.text != "" {delete(action.text, g_android_accessibility.allocator)}
		}
		for &field in g_android_accessibility.fields {field = {}}
		for &action in g_android_accessibility.actions {action = {}}
		clear(&g_android_accessibility.actions)
		clear(&g_android_accessibility.fields)
		delete(g_android_accessibility.actions)
		delete(g_android_accessibility.fields)
		g_android_accessibility.actions = nil
		g_android_accessibility.fields = nil
		delete(g_android_accessibility.field_virtual_ids)
		g_android_accessibility.field_virtual_ids = {}
		delete(g_android_accessibility.published_targets)
		g_android_accessibility.published_targets = {}
		g_android_accessibility.allocator = {}
		g_android_accessibility.method_publish = nil
	}
}
