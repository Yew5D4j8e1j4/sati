package sati

import "core:math"

TOUCH_SLOP_DP      :: f32(8.0)
LONG_PRESS_NS      :: u64(450_000_000)
DOUBLE_TAP_NS      :: u64(300_000_000)
DOUBLE_TAP_MIN_NS  :: u64(40_000_000)
DOUBLE_TAP_SLOP_DP :: f32(24.0)
FLING_MIN_VELOCITY :: f32(60.0)
FLING_MAX_VELOCITY :: f32(6000.0)
FLING_FRICTION     :: f32(4.2)
FLING_STOP_SPEED   :: f32(10.0)
TOUCH_VEL_WINDOW_NS :: u64(100_000_000)
TOUCH_VEL_SAMPLES  :: 8

Touch_Gesture_Phase :: enum u8 {
	Idle,
	Pending_Tap,
	Touch_Track,
	Control_Drag,
	Scroll_Drag,
	Long_Pressed,
}

@(private)
Touch_Velocity_Sample :: struct {
	pos:     [2]f32,
	time_ns: u64,
}

@(private)
Touch_Momentum :: struct {
	active:   bool,
	owner:    Element_ID,
	position: [2]f32,
	velocity: [2]f32,
}

@(private)
Touch_Elastic :: struct {
	owner: Element_ID,
	raw: [2]f32,
	motion: [2]Spring_F32,
	held: bool,
}

@(private)
Touch_State :: struct {
	phase:                Touch_Gesture_Phase,
	active_finger:        u64,
	origin:               [2]f32,
	last_pos:             [2]f32,
	down_ns:              u64,
	target_id:            Element_ID,
	target_captures_drag: bool,
	target_drag_axis:     Touch_Drag_Axis,
	scroll_owner:         Element_ID,
	stopped_fling:        bool,
	last_tap_target:      Element_ID,
	last_tap_pos:         [2]f32,
	last_tap_ns:          u64,
	last_tap_count:       u8,
	samples:              [TOUCH_VEL_SAMPLES]Touch_Velocity_Sample,
	sample_count:         int,
	sample_head:          int,
	momentum:             Touch_Momentum,
	elastic:              Touch_Elastic,
}

@(private)
touch_reset :: proc(touch: ^Touch_State) {
	touch.phase = .Idle
	touch.active_finger = 0
	touch.target_id = {}
	touch.target_captures_drag = false
	touch.target_drag_axis = .Any
	touch.scroll_owner = {}
	touch.stopped_fling = false
	touch.sample_count = 0
	touch.sample_head = 0
}

@(private)
touch_record_sample :: proc(touch: ^Touch_State, pos: [2]f32, time_ns: u64) {
	touch.samples[touch.sample_head] = {pos = pos, time_ns = time_ns}
	touch.sample_head = (touch.sample_head + 1) % TOUCH_VEL_SAMPLES
	if touch.sample_count < TOUCH_VEL_SAMPLES {
		touch.sample_count += 1
	}
}

@(private)
touch_compute_velocity :: proc(touch: ^Touch_State, now_ns: u64) -> [2]f32 {
	if touch.sample_count < 2 {return {}}
	newest_idx := (touch.sample_head - 1 + TOUCH_VEL_SAMPLES) % TOUCH_VEL_SAMPLES
	newest := touch.samples[newest_idx]
	oldest := newest
	for i in 1 ..< touch.sample_count {
		idx := (newest_idx - i + TOUCH_VEL_SAMPLES) % TOUCH_VEL_SAMPLES
		cand := touch.samples[idx]
		if now_ns >= cand.time_ns && now_ns - cand.time_ns <= TOUCH_VEL_WINDOW_NS {
			oldest = cand
		} else {
			break
		}
	}
	dt_ns := newest.time_ns >= oldest.time_ns ? newest.time_ns - oldest.time_ns : 0
	if dt_ns == 0 {return {}}
	dt := f32(f64(dt_ns) / 1e9)
	if !(dt > 0.001) {return {}}
	vel := (newest.pos - oldest.pos) / dt
	speed := math.hypot(vel.x, vel.y)
	if speed > FLING_MAX_VELOCITY {
		vel *= FLING_MAX_VELOCITY / speed
	}
	return vel
}

@(private)
touch_handle_down :: proc(state: ^State, finger_id: u64, pos: [2]f32, now_ns: u64) {
	if state == nil {return}
	touch := &state.touch
	interaction := &state.interaction
	interaction.input.pointer.last_kind = .Touch
	interaction.input.pointer.position = pos
	interaction.hovered_target_id = {}

	if touch.phase != .Idle && touch.active_finger != finger_id {
		return
	}

	stopped_fling := false
	if touch.momentum.active {
		if math.hypot(touch.momentum.velocity.x, touch.momentum.velocity.y) >= FLING_MIN_VELOCITY {
			stopped_fling = true
		}
		touch.momentum = {}
	}

	target_id, entry := get_target_at_pointer(state, pos)
	touch_reset(touch)
	touch.phase = .Pending_Tap
	touch.active_finger = finger_id
	touch.origin = pos
	touch.last_pos = pos
	touch.down_ns = now_ns
	touch.target_id = target_id
	touch.target_captures_drag = entry != nil && entry.captures_touch_drag
	if entry != nil {touch.target_drag_axis = entry.touch_drag_axis}
	if clip := scroll_target_clip(state, pos); clip != 0 {
		touch.scroll_owner = {state.layout.completed.clips[clip].element_id}
	}
	if touch.elastic.owner == touch.scroll_owner && touch.scroll_owner.id != 0 {
		if element := completed_element(&state.layout, touch.scroll_owner.id); element != nil && element.scroll_elastic {
			for &spring, axis in touch.elastic.motion {
				touch.elastic.raw[axis] = rubber_inverse(spring.value, element.scroll.viewport[axis])
				spring.velocity = 0
			}
			touch.elastic.held = true
			stopped_fling = true
		}
	}
	touch.stopped_fling = stopped_fling
	if !stopped_fling && target_id.id != 0 {
		interaction.touch_held_target_id = target_id
		interaction.hovered_target_id = target_id
	} else {
		interaction.touch_held_target_id = {}
		interaction.hovered_target_id = {}
	}
	touch_record_sample(touch, pos, now_ns)
	state.redraw_frames = max(state.redraw_frames, 1)
	request_frame_at(state, now_ns + LONG_PRESS_NS)
}

@(private)
touch_handle_move :: proc(state: ^State, finger_id: u64, pos: [2]f32, now_ns: u64) {
	if state == nil {return}
	touch := &state.touch
	if touch.phase == .Idle || touch.active_finger != finger_id {return}
	interaction := &state.interaction
	interaction.input.pointer.last_kind = .Touch
	interaction.input.pointer.position = pos
	interaction.hovered_target_id = {}
	touch_record_sample(touch, pos, now_ns)

	switch touch.phase {
	case .Idle:
		return

	case .Pending_Tap:
		delta := pos - touch.origin
		if math.hypot(delta.x, delta.y) < TOUCH_SLOP_DP {
			current_id, _ := get_target_at_pointer(state, pos)
			interaction.hovered_target_id = current_id
			if !touch.stopped_fling && current_id == touch.target_id && touch.target_id.id != 0 {
				interaction.touch_held_target_id = touch.target_id
			} else {
				interaction.touch_held_target_id = {}
			}
			touch.last_pos = pos
			state.redraw_frames = max(state.redraw_frames, 1)
			return
		}
		touch.last_tap_target = {}
		if touch_control_claims_drag(state, delta) {
			touch.phase = .Control_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			interaction.input.pointer.down = true
			index := get_target_index(interaction, touch.target_id)
			entry := index >= 0 ? &interaction.targets[index] : nil
			route_pointer_down(interaction, touch.target_id, entry, touch.origin, 1)
			if result := get_or_add_result(interaction, touch.target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = touch.origin
				result.capture_position = pos
				result.capture_anchor = interaction.pointer_gesture.anchor
			}
		} else if touch.scroll_owner.id != 0 {
			touch.phase = .Scroll_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			touch_scroll_drag(state, -delta)
			state.redraw_frames = max(state.redraw_frames, 1)
		} else {
			touch.phase = .Touch_Track
			current_id, _ := get_target_at_pointer(state, pos)
			interaction.hovered_target_id = current_id
			if !touch.stopped_fling && current_id == touch.target_id && touch.target_id.id != 0 {
				interaction.touch_held_target_id = touch.target_id
			} else {
				interaction.touch_held_target_id = {}
			}
			state.redraw_frames = max(state.redraw_frames, 1)
		}

	case .Touch_Track:
		current_id, _ := get_target_at_pointer(state, pos)
		interaction.hovered_target_id = current_id
		if !touch.stopped_fling && current_id == touch.target_id && touch.target_id.id != 0 {
			interaction.touch_held_target_id = touch.target_id
		} else {
			interaction.touch_held_target_id = {}
		}
		state.redraw_frames = max(state.redraw_frames, 1)

	case .Control_Drag:
		gesture := &interaction.pointer_gesture
		if gesture.captured_target_id.id != 0 && !gesture.cancelled {
			if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = gesture.origin
				result.capture_position = pos
				result.capture_anchor = gesture.anchor
			}
		}

	case .Scroll_Drag:
		touch_scroll_drag(state, touch.last_pos - pos)
		state.redraw_frames = max(state.redraw_frames, 1)

	case .Long_Pressed:
		if touch.target_captures_drag && touch.target_id.id != 0 {
			touch.phase = .Control_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			interaction.input.pointer.down = true
			index := get_target_index(interaction, touch.target_id)
			entry := index >= 0 ? &interaction.targets[index] : nil
			route_pointer_down(interaction, touch.target_id, entry, touch.origin, 1)
			if result := get_or_add_result(interaction, touch.target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = touch.origin
				result.capture_position = pos
				result.capture_anchor = interaction.pointer_gesture.anchor
			}
		} else if touch.target_id.id != 0 {
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			if result := get_or_add_result(interaction, touch.target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = touch.origin
				result.capture_position = pos
				result.capture_anchor = touch.origin
			}
		}
	}
	touch.last_pos = pos
}

@(private)
touch_control_claims_drag :: proc(state: ^State, delta: [2]f32) -> bool {
	touch := &state.touch
	if !touch.target_captures_drag || touch.target_id.id == 0 {return false}
	axis := abs(delta.x) >= abs(delta.y) ? Touch_Drag_Axis.Horizontal : .Vertical
	if touch.target_drag_axis == .Any || touch.target_drag_axis == axis {return true}
	clip := scroll_clip_for_owner(&state.layout, touch.scroll_owner)
	clips := state.layout.completed.clips
	for clip != 0 && u64(clip) < u64(len(clips)) {
		_, limit := scroll_geometry(completed_element(&state.layout, clips[clip].element_id))
		if (axis == .Horizontal ? limit.x : limit.y) > 0 {return false}
		if clips[clip].parent_index >= clip {break}
		clip = clips[clip].parent_index
	}
	return true
}

@(private)
touch_handle_up :: proc(state: ^State, finger_id: u64, pos: [2]f32, now_ns: u64) {
	if state == nil {return}
	touch := &state.touch
	if touch.phase == .Idle || touch.active_finger != finger_id {return}
	interaction := &state.interaction
	interaction.input.pointer.last_kind = .Touch
	interaction.input.pointer.position = pos
	interaction.input.pointer.down = false
	interaction.hovered_target_id = {}
	touch_record_sample(touch, pos, now_ns)

	switch touch.phase {
	case .Idle:

	case .Pending_Tap, .Touch_Track:
		if !touch.stopped_fling {
			target_id, entry := get_target_at_pointer(state, pos)
			if target_id == touch.target_id && target_id.id != 0 {
				click_count: u8 = 1
				if touch.target_id.id != 0 &&
				   touch.target_id == touch.last_tap_target &&
				   touch.down_ns >= touch.last_tap_ns &&
				   touch.down_ns - touch.last_tap_ns >= DOUBLE_TAP_MIN_NS &&
				   touch.down_ns - touch.last_tap_ns <= DOUBLE_TAP_NS &&
				   math.hypot(pos.x - touch.last_tap_pos.x, pos.y - touch.last_tap_pos.y) <= DOUBLE_TAP_SLOP_DP {
					click_count = min(touch.last_tap_count + 1, 3)
				}
				route_pointer_down(interaction, target_id, entry, touch.origin, click_count)
				if target_id.id != 0 {
					if result := get_or_add_result(interaction, target_id); result != nil {
						result.press_pointer_kind = .Touch
					}
				}
				route_pointer_up(interaction, target_id)
				if target_id.id != 0 {
					touch.last_tap_target = target_id
					touch.last_tap_pos = pos
					touch.last_tap_ns = now_ns
					touch.last_tap_count = click_count
				} else {
					touch.last_tap_target = {}
					touch.last_tap_count = 0
				}
			}
		}

	case .Control_Drag:
		gesture := &interaction.pointer_gesture
		if gesture.captured_target_id.id != 0 && !gesture.cancelled {
			if result := get_or_add_result(interaction, gesture.captured_target_id); result != nil {
				result.press_pointer_kind = .Touch
				result.capture_active = true
				result.press_origin = gesture.origin
				result.capture_position = pos
				result.capture_anchor = gesture.anchor
			}
		}
		target_id, _ := get_target_at_pointer(state, pos)
		gesture.velocity = touch_compute_velocity(touch, now_ns)
		route_pointer_up(interaction, target_id)

	case .Scroll_Drag:
		touch_scroll_drag(state, touch.last_pos - pos)
		vel := -touch_compute_velocity(touch, now_ns)
		clip := scroll_clip_for_owner(&state.layout, touch.scroll_owner)
		if !touch.elastic.held && !state.metrics.reduced_motion && math.hypot(vel.x, vel.y) >= FLING_MIN_VELOCITY && clip != 0 {
			vel = scroll_dispatch(&state.layout, clip, touch.origin, vel, .Momentum, .Pre_Fling)
			touch.momentum = {
				active   = vel != {},
				owner    = touch.scroll_owner,
				position = touch.origin,
				velocity = vel,
			}
			request_frame(state.ctx)
		}

	case .Long_Pressed:
	}
	interaction.touch_held_target_id = {}
	interaction.hovered_target_id = {}
	touch.elastic.held = false
	touch_reset(touch)
	state.redraw_frames = max(state.redraw_frames, 1)
}

@(private)
touch_scroll_drag :: proc(state: ^State, delta: [2]f32) {
	touch := &state.touch
	clip := scroll_clip_for_owner(&state.layout, touch.scroll_owner)
	if clip == 0 {return}
	element := completed_element(&state.layout, touch.scroll_owner.id)
	elastic := &touch.elastic
	enabled := element.scroll_elastic && !state.metrics.reduced_motion
	input := delta
	if enabled && elastic.owner == touch.scroll_owner {
		for raw, axis in elastic.raw {
			if raw*input[axis] < 0 {
				used := clamp(input[axis], min(0, -raw), max(0, -raw))
				elastic.raw[axis] += used
				input[axis] -= used
			}
		}
	}
	left := scroll_dispatch(&state.layout, clip, touch.origin, input, .Touch)
	if !enabled {return}
	if elastic.owner != touch.scroll_owner {
		if left == {} {return}
		elastic^ = {owner = touch.scroll_owner}
	}
	elastic.held = true
	_, limit := scroll_geometry(element)
	for &spring, axis in elastic.motion {
		if limit[axis] <= 0 {
			elastic.raw[axis] = 0
		} else {
			elastic.raw[axis] += left[axis]
		}
		spring = {value = rubber_distance(elastic.raw[axis], element.scroll.viewport[axis])}
	}
	if elastic.raw == {} {elastic^ = {}}
}

@(private)
rubber_distance :: proc(raw, size: f32) -> f32 {
	if size <= 0 {return 0}
	x := abs(raw) * 0.55
	return math.sign(raw) * size * (x / (size + x))
}

@(private)
rubber_inverse :: proc(distance, size: f32) -> f32 {
	if size <= 0 {return 0}
	x := min(abs(distance), size * 0.999)
	return math.sign(distance) * size * x / (0.55 * (size - x))
}

@(private)
touch_elastic_tick :: proc(state: ^State, dt: f32) {
	elastic := &state.touch.elastic
	if elastic.owner.id == 0 {return}
	element := completed_element(&state.layout, elastic.owner.id)
	if element == nil || !element.scroll_elastic || state.metrics.reduced_motion {
		elastic^ = {}
		return
	}
	if elastic.held {return}
	settled := true
	for &motion in elastic.motion {
		settled &= step_spring(&motion, 0, dt, {duration = 0.45, effect = true})
	}
	if settled {
		elastic^ = {}
	} else {
		request_frame(state.ctx)
	}
}

@(private)
touch_handle_cancel :: proc(state: ^State, finger_id: u64) {
	if state == nil {return}
	touch := &state.touch
	if touch.phase == .Idle || (finger_id != 0 && touch.active_finger != finger_id) {return}
	interaction := &state.interaction
	interaction.input.pointer.down = false
	interaction.touch_held_target_id = {}
	interaction.hovered_target_id = {}
	if touch.phase == .Control_Drag || touch.phase == .Long_Pressed {
		interaction.pointer_gesture.captured_target_id = {}
		interaction.pointer_gesture.cancelled = true
		interaction.pointer_gesture.anchor = {}
	}
	state.text_edit.long_press_dragging = false
	state.text_edit.handle_drag_active = false
	touch.elastic.held = false
	touch_reset(touch)
	state.redraw_frames = max(state.redraw_frames, 1)
}

@(private)
touch_handle_pinch :: proc(state: ^State, pos: [2]f32, scale: f32) {
	if state == nil || !(scale > 0) || !is_finite_f32(scale) {return}
	target_id, _ := get_target_at_pointer(state, pos)
	if target_id.id == 0 {
		target_id = state.interaction.focus.id
	}
	if target_id.id == 0 {return}
	if state.touch.phase == .Pending_Tap || state.touch.phase == .Touch_Track {
		touch_handle_cancel(state, 0)
		state.touch.last_tap_target = {}
	}
	if result := get_or_add_result(&state.interaction, target_id); result != nil {
		result.pinch_scale = result.pinch_scale > 0 ? result.pinch_scale * scale : scale
		result.press_pointer_kind = .Touch
	}
}

@(private)
touch_tick :: proc(state: ^State, now_ns: u64, dt: f32) {
	if state == nil {return}
	touch_elastic_tick(state, dt)
	touch := &state.touch
	if touch.phase == .Pending_Tap {
		deadline := touch.down_ns + LONG_PRESS_NS
		if now_ns >= deadline {
			touch.phase = .Long_Pressed
			if touch.target_id.id != 0 {
				if result := get_or_add_result(&state.interaction, touch.target_id); result != nil {
					result.long_pressed = true
					result.press_pointer_kind = .Touch
				}
			}
			_ = trigger_haptic(.Long_Press, state.ctx)
			state.redraw_frames = max(state.redraw_frames, 1)
		} else {
			request_frame_at(state, deadline)
		}
	} else if touch.phase == .Long_Pressed && !touch.target_captures_drag && touch.target_id.id != 0 {
		if result := get_or_add_result(&state.interaction, touch.target_id); result != nil {
			result.press_pointer_kind = .Touch
			result.capture_active = true
			result.press_origin = touch.origin
			result.capture_position = touch.last_pos
			result.capture_anchor = touch.origin
		}
	}

	if touch.momentum.active {
		clip := scroll_clip_for_owner(&state.layout, touch.momentum.owner)
		if clip == 0 || state.metrics.reduced_motion {
			touch.momentum = {}
			return
		}
		if dt > 0 {
			decay := math.exp(-FLING_FRICTION * dt)
			disp := touch.momentum.velocity * ((1.0 - decay) / FLING_FRICTION)
			touch.momentum.velocity *= decay
			left := scroll_dispatch(&state.layout, clip, touch.momentum.position, disp, .Momentum)
			left_velocity: [2]f32
			for axis in 0 ..< 2 {
				if abs(left[axis]) > 0.0005 {
					left_velocity[axis] = touch.momentum.velocity[axis]
					touch.momentum.velocity[axis] = 0
				}
			}
			_ = scroll_dispatch(&state.layout, clip, touch.momentum.position, left_velocity, .Momentum, .Post_Fling)
		}
		if math.hypot(touch.momentum.velocity.x, touch.momentum.velocity.y) < FLING_STOP_SPEED {
			touch.momentum = {}
		} else {
			state.redraw_frames = max(state.redraw_frames, 1)
		}
	}
}
