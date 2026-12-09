package sati

import "core:math"

TOUCH_SLOP_DP      :: f32(8.0)
LONG_PRESS_NS      :: u64(450_000_000)
DOUBLE_TAP_NS      :: u64(300_000_000)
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
	clip:     u32,
	position: [2]f32,
	velocity: [2]f32,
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
	scroll_clip:          u32,
	stopped_fling:        bool,
	last_tap_target:      Element_ID,
	last_tap_pos:         [2]f32,
	last_tap_ns:          u64,
	last_tap_count:       u8,
	samples:              [TOUCH_VEL_SAMPLES]Touch_Velocity_Sample,
	sample_count:         int,
	sample_head:          int,
	momentum:             Touch_Momentum,
}

@(private)
touch_reset :: proc(touch: ^Touch_State) {
	touch.phase = .Idle
	touch.active_finger = 0
	touch.target_id = {}
	touch.target_captures_drag = false
	touch.scroll_clip = 0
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
	touch.scroll_clip = scroll_target_clip(state, pos)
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
		} else if touch.scroll_clip != 0 {
			touch.phase = .Scroll_Drag
			interaction.touch_held_target_id = {}
			interaction.hovered_target_id = {}
			for axis in 0 ..< 2 {
				if delta[axis] != 0 {
					scroll_axis(&state.layout, touch.scroll_clip, touch.origin, axis, delta[axis])
				}
			}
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
		delta := pos - touch.last_pos
		for axis in 0 ..< 2 {
			if delta[axis] != 0 {
				scroll_axis(&state.layout, touch.scroll_clip, touch.origin, axis, delta[axis])
			}
		}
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
			if touch.phase == .Pending_Tap || (target_id == touch.target_id && target_id.id != 0) {
				click_count: u8 = 1
				if touch.target_id.id != 0 &&
				   touch.target_id == touch.last_tap_target &&
				   now_ns >= touch.last_tap_ns &&
				   now_ns - touch.last_tap_ns <= DOUBLE_TAP_NS &&
				   math.hypot(pos.x - touch.last_tap_pos.x, pos.y - touch.last_tap_pos.y) <= DOUBLE_TAP_SLOP_DP {
					click_count = touch.last_tap_count + 1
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
		route_pointer_up(interaction, target_id)

	case .Scroll_Drag:
		vel := touch_compute_velocity(touch, now_ns)
		if math.hypot(vel.x, vel.y) >= FLING_MIN_VELOCITY && touch.scroll_clip != 0 {
			touch.momentum = {
				active   = true,
				clip     = touch.scroll_clip,
				position = touch.origin,
				velocity = vel,
			}
			request_frame(state.ctx)
		}

	case .Long_Pressed:
	}
	interaction.touch_held_target_id = {}
	interaction.hovered_target_id = {}
	touch_reset(touch)
	state.redraw_frames = max(state.redraw_frames, 1)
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
	touch_reset(touch)
	state.redraw_frames = max(state.redraw_frames, 1)
}

@(private)
touch_handle_pinch :: proc(state: ^State, pos: [2]f32, scale: f32) {
	if state == nil || !(scale > 0) {return}
	target_id, _ := get_target_at_pointer(state, pos)
	if target_id.id == 0 {
		target_id = state.interaction.focus.id
	}
	if target_id.id == 0 {return}
	if result := get_or_add_result(&state.interaction, target_id); result != nil {
		result.pinch_scale = scale
		result.press_pointer_kind = .Touch
	}
}

@(private)
touch_tick :: proc(state: ^State, now_ns: u64, dt: f32) {
	if state == nil {return}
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
		if dt > 0 {
			decay := math.exp(-FLING_FRICTION * dt)
			disp := touch.momentum.velocity * ((1.0 - decay) / FLING_FRICTION)
			touch.momentum.velocity *= decay
			for axis in 0 ..< 2 {
				if disp[axis] != 0 {
					scroll_axis(&state.layout, touch.momentum.clip, touch.momentum.position, axis, disp[axis])
				}
			}
		}
		if math.hypot(touch.momentum.velocity.x, touch.momentum.velocity.y) < FLING_STOP_SPEED {
			touch.momentum = {}
		} else {
			state.redraw_frames = max(state.redraw_frames, 1)
		}
	}
}
