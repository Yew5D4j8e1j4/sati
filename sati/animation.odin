package sati

import "base:runtime"
import "core:math"

ANIMATION_SETTLE_ABSOLUTE :: 1e-5
ANIMATION_SETTLE_RELATIVE :: 1e-3

Ease :: enum u8 {
	None,
	Linear,
	In_Quad,
	Out_Quad,
	In_Out_Quad,
	In_Cubic,
	Out_Cubic,
	In_Out_Cubic,
	Out_Expo,
	Out_Back,
}

Motion :: struct {
	duration: f32,
	bounce:   f32,
	ease:     Ease,
	delay:    f32,
}

spring :: proc(duration: f32 = 0.3, bounce: f32 = 0, delay: f32 = 0) -> Motion {
	return {duration = duration, bounce = bounce, delay = delay}
}

tween :: proc(duration: f32 = 0.3, ease: Ease = .Out_Cubic, delay: f32 = 0) -> Motion {
	return {duration = duration, ease = ease, delay = delay}
}

INSTANT :: Motion {}
SNAPPY 	:: Motion {
	duration = 0.18,
}
SMOOTH 	:: Motion {
	duration = 0.3,
}
SLOW 	:: Motion {
	duration = 0.6,
}
BOUNCY 	:: Motion {
	duration = 0.5,
	bounce   = 0.3,
}

@(private)
Animation_Domain :: enum u8 {Boolean, Scalar, Vector, RGBA, Color}

@(private)
Animation_Key :: struct {
	id:       u64,
	salt:     u32,
	site:     runtime.Source_Code_Location,
	domain:   Animation_Domain,
	count:    int,
}

@(private)
Animation_Slot_Of :: struct($N: int) {
	touched:  u64,
	value:    [N]f64,
	velocity: [N]f64,
	tolerance: [N]f64,
	from:     [N]f64,
	goal:     [N]f32,
	motion:   Motion,
	elapsed:  f64,
	running:  bool,
}

@(private)
Animation_Slot :: struct {
	using track: Animation_Slot_Of(4),
	rgba_target: RGBA,
}

@(private)
ANIMATION_COLOR_COMPONENTS :: GRADIENT_STOP_MAX * 5 + 1

@(private)
Animation_Color_Slot :: struct {
	using track: Animation_Slot_Of(ANIMATION_COLOR_COMPONENTS),
	target: Color,
	gradient: bool,
}

@(private)
Animation_Table :: struct {
	compact: map[Animation_Key]Animation_Slot,
	colors:  map[Animation_Key]Animation_Color_Slot,
	elapsed_s: f64,
	active:  bool,
	overflowed: bool,
	delay_remaining_s: f64,
}

@(private)
animation_begin_frame :: proc(table: ^Animation_Table, frame_number: u64, elapsed_s: f64) {
	if elapsed_s >= 0 && elapsed_s <= math.F64_MAX {
		table.elapsed_s = elapsed_s
	} else {
		table.elapsed_s = 0
		log_error("Sati: invalid animation frame time", "expected finite nonnegative elapsed seconds", "")
	}
	table.active = false
	table.delay_remaining_s = math.F64_MAX
	table.overflowed = false
	animation_prune(&table.compact, frame_number)
	animation_prune(&table.colors, frame_number)
}

@(private)
animation_prune :: proc(slots: ^map[Animation_Key]$T, frame: u64) {
	for key, &slot in slots^ {
		if frame - slot.touched > 1 {delete_key(slots, key)}
	}
}

@(private)
animation_slot_begin :: proc(table: ^Animation_Table, slots: ^map[Animation_Key]$T, frame: u64,
	key: Animation_Key, count: int, valid: bool) -> (slot: ^T, sample: bool, fresh: bool) {
	if !valid && key not_in slots^ {return nil, false, false}
	_, entry, inserted, err := map_entry(slots, key)
	if err != nil {
		if !table.overflowed {
			table.overflowed = true
			log_error("Sati: failed to allocate animation track", "animation storage could not grow", "check the configured allocator and available memory")
		}
		return nil, false, false
	}
	if entry.touched == frame {return entry, false, false}
	entry.touched = frame
	if !valid {return entry, false, false}
	if !inserted {
		components := count
		when T == Animation_Color_Slot {
			if entry.gradient {components = ANIMATION_COLOR_COMPONENTS}
		}
		animation_step(&entry.track, table.elapsed_s, components)
	}
	return entry, true, inserted
}

@(private)
animation_slot_sample :: proc(table: ^Animation_Table, slot: ^Animation_Slot_Of($N)) -> [N]f32 {
	if slot.running {
		table.active = true
		table.delay_remaining_s = min(table.delay_remaining_s, max(f64(slot.motion.delay) - slot.elapsed, 0))
	}
	return animation_to_f32(slot.value)
}

@(private)
animation_to_f32 :: proc(values: [$N]f64) -> [N]f32 {
	result: [N]f32
	for value, i in values {result[i] = f32(value)}
	return result
}

@(private)
animation_to_f64 :: proc(values: [$N]f32) -> [N]f64 {
	result: [N]f64
	for value, i in values {result[i] = f64(value)}
	return result
}

@(private)
animation_values_valid :: proc(values: []f32) -> bool {
	for value in values {
		if !(abs(value) <= math.F32_MAX) {return false}
	}
	return true
}

@(private)
animation_motion_valid :: proc(motion: Motion) -> bool {
	return motion.duration >= 0 && motion.duration <= math.F32_MAX &&
		motion.delay >= 0 && motion.delay <= math.F32_MAX &&
		abs(motion.bounce) <= math.F32_MAX && motion.ease <= .Out_Back &&
		(motion.ease != .None || motion.duration == 0 || abs(motion.bounce) < 1)
}

@(private)
ease_apply :: proc(ease: Ease, t: f32) -> f32 {
	switch ease {
	case .None, .Linear:
		return t
	case .In_Quad:
		return t * t
	case .Out_Quad:
		return t * (2 - t)
	case .In_Out_Quad:
		if t < 0.5 {return 2 * t * t}
		u := -2 * t + 2
		return 1 - u * u / 2
	case .In_Cubic:
		return t * t * t
	case .Out_Cubic:
		u := 1 - t
		return 1 - u * u * u
	case .In_Out_Cubic:
		if t < 0.5 {return 4 * t * t * t}
		u := -2 * t + 2
		return 1 - u * u * u / 2
	case .Out_Expo:
		if t <= 0 || t >= 1 {return t}
		return 1 - math.pow(f32(2), -10 * t)
	case .Out_Back:
		c1: f32 = 1.70158
		u := t - 1
		return 1 + (c1 + 1) * u * u * u + c1 * u * u
	}
	return t
}

@(private)
spring_coefficients :: proc(omega, zeta, dt: f64) -> (dd, dv, vd, vv: f64) {
	alpha := zeta * omega
	if zeta == 1 {
		decay := math.exp(-omega * dt)
		if decay == 0 {return}
		s := decay * dt
		return decay + omega * s, s, -omega * omega * s, decay - omega * s
	}
	if zeta < 1 {
		decay := math.exp(-alpha * dt)
		if decay == 0 {return}
		damped := omega * math.sqrt((1 - zeta) * (1 + zeta))
		phase := damped * dt
		c := decay * math.cos(phase)
		s := decay * math.sin(phase) / damped
		return c + alpha * s, s, -omega * omega * s, c - alpha * s
	}

	rate := omega * math.sqrt((zeta - 1) * (zeta + 1))
	fast := -alpha - rate
	slow := omega * omega / fast
	slow_decay := math.exp(slow * dt)
	fast_decay := math.exp(fast * dt)
	gap := 2 * rate
	x := gap * dt
	s := (slow_decay - fast_decay) / gap
	if x < 1e-4 {
		s = slow_decay * dt * (1 - x * (0.5 - x / 6))
	}
	return fast_decay - fast * s, s, -omega * omega * s, fast_decay + slow * s
}

@(private)
animation_finish :: proc(slot: ^Animation_Slot_Of($N)) {
	slot.value = animation_to_f64(slot.goal)
	slot.velocity = {}
	slot.running = false
}

@(private)
animation_retarget :: proc(slot: ^Animation_Slot_Of($N), goal: [N]f32, motion: Motion) {
	slot.from = slot.value
	slot.goal = goal
	slot.motion = motion
	slot.elapsed = 0
	slot.running = true
	if motion.ease != .None {slot.velocity = {}}
	if (slot.value == animation_to_f64(goal) && slot.velocity == [N]f64{}) ||
	   (motion.duration == 0 && motion.delay == 0) {
		animation_finish(slot)
		return
	}
	if motion.ease == .None && motion.duration > 0 {
		omega := 6 / f64(motion.duration)
		for value, i in slot.value {
			scale := max(abs(value - f64(goal[i])), abs(slot.velocity[i]) / omega)
			slot.tolerance[i] = max(ANIMATION_SETTLE_ABSOLUTE, ANIMATION_SETTLE_RELATIVE * scale)
		}
	}
}

@(private)
animation_step :: proc(slot: ^Animation_Slot_Of($N), dt: f64, count: int) {
	if !slot.running || dt <= 0 {return}
	motion := slot.motion
	delay := f64(motion.delay)
	moving_dt := dt - max(delay - slot.elapsed, 0)
	slot.elapsed = min(slot.elapsed + dt, math.F64_MAX)
	if slot.elapsed < delay {return}
	if motion.duration == 0 {
		animation_finish(slot)
		return
	}
	if moving_dt <= 0 {return}
	elapsed := slot.elapsed - delay
	if motion.ease != .None {
		if elapsed >= f64(motion.duration) {
			animation_finish(slot)
			return
		}
		eased := f64(ease_apply(motion.ease, f32(elapsed / f64(motion.duration))))
		for i in 0 ..< count {
			previous := slot.value[i]
			next := slot.from[i] + (f64(slot.goal[i]) - slot.from[i]) * eased
			velocity := (next - previous) / moving_dt
			if !(abs(next) <= math.F32_MAX && abs(velocity) <= math.F64_MAX) {
				log_error("Sati: unrepresentable tween step", "settling the track at its finite target", "")
				animation_finish(slot)
				return
			}
			slot.value[i] = next
			slot.velocity[i] = velocity
		}
	} else {
		bounce := f64(motion.bounce)
		zeta := bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)
		omega := 6 / f64(motion.duration)
		dd, dv, vd, vv := spring_coefficients(omega, zeta, moving_dt)
		moving := false
		for i in 0 ..< count {
			goal := f64(slot.goal[i])
			d, v := slot.value[i] - goal, slot.velocity[i]
			if d == 0 && v == 0 {continue}
			displacement := dd * d + dv * v
			velocity := vd * d + vv * v
			next := goal + displacement
			if !(abs(next) <= math.F32_MAX && abs(velocity) <= math.F64_MAX) {
				log_error("Sati: unrepresentable spring step", "settling the track at its finite target", "")
				animation_finish(slot)
				return
			}
			if abs(displacement) <= slot.tolerance[i] && abs(velocity) / omega <= slot.tolerance[i] {
				slot.value[i] = goal
				slot.velocity[i] = 0
			} else {
				slot.value[i] = next
				slot.velocity[i] = velocity
				moving = true
			}
		}
		if !moving {animation_finish(slot)}
	}
}

@(private)
animation_components :: proc(value: $T) -> [4]f32 {
	result: [4]f32
	when T == f32 {
		result[0] = value
	} else {
		for v, i in value {result[i] = v}
	}
	return result
}

@(private)
animation_sample :: proc(
	id: ID,
	target: $T,
	motion: Motion,
	from: Maybe(T),
	salt: u32,
	ui_context: ^Context,
	loc: runtime.Source_Code_Location,
	domain: Animation_Domain,
) -> T {
	N :: size_of(T) / size_of(f32)
	start := target
	if value, ok := from.?; ok {start = value}
	goal := animation_components(target)
	initial := animation_components(start)
	target_valid := animation_values_valid(goal[:N])
	valid := target_valid && animation_values_valid(initial[:N]) && animation_motion_valid(motion)
	if !valid {log_error("Sati: invalid animation request", "expected finite values and valid motion", "")}
	values := goal
	if !target_valid {values = {}}
	if state := require_frame_state(ui_context); state != nil {
		element := resolve_element_id(state, id)
		if id == nil || element.id != 0 {
			key := Animation_Key{id = element.id, salt = salt, site = loc, domain = domain, count = N}
			slot, sample, fresh := animation_slot_begin(&state.animation, &state.animation.compact, state.frame_number, key, N, valid)
			if slot != nil {
				if sample {
					if fresh {slot.value = animation_to_f64(initial)}
					if fresh || slot.goal != goal || slot.motion != motion {animation_retarget(&slot.track, goal, motion)}
				}
				values = animation_slot_sample(&state.animation, &slot.track)
			}
		}
	}
	when T == f32 {
		return values[0]
	} else {
		result: T
		for i in 0 ..< N {result[i] = values[i]}
		return result
	}
}

animate :: proc {
	animate_bool,
	animate_scalar,
	animate_vector,
	animate_rgba,
	animate_color,
}

animate_rgba :: proc(
	target: RGBA,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(RGBA) = nil,
	salt: u32 = 0,
	ui_context: ^Context = nil,
	loc := #caller_location,
) -> RGBA {
	start := target
	if value, ok := from.?; ok {start = value}
	target_valid := color_rgba_valid(target)
	valid := target_valid && color_rgba_valid(start) && animation_motion_valid(motion)
	if !valid {log_error("Sati: invalid RGBA animation", "expected finite RGBA and valid motion", "")}
	fallback := target_valid ? target : RGBA{}
	state := require_frame_state(ui_context)
	if state == nil {return fallback}
	element := resolve_element_id(state, id)
	if id != nil && element.id == 0 {return fallback}
	key := Animation_Key{id = element.id, site = loc, salt = salt, domain = .RGBA, count = 4}
	return animation_rgba_update(&state.animation, state.frame_number, key, target, motion, start, valid, fallback)
}

@(private)
animation_rgba_update :: proc(table: ^Animation_Table, frame: u64, key: Animation_Key, target: RGBA, motion: Motion, start: RGBA,
	valid: bool, fallback: RGBA) -> RGBA {
	slot, sample, fresh := animation_slot_begin(table, &table.compact, frame, key, 4, valid)
	if slot == nil {return fallback}
	if sample && (fresh || slot.rgba_target != target || slot.motion != motion) {
		if fresh {slot.value = animation_to_f64(color_premultiply(start))}
		slot.rgba_target = target
		animation_retarget(&slot.track, color_premultiply(target), motion)
	}
	values := animation_slot_sample(table, &slot.track)
	return slot.running ? color_unpremultiply(values) : slot.rgba_target
}

animate_color :: proc(
	target: Color,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(Color) = nil,
	salt: u32 = 0,
	ui_context: ^Context = nil,
	loc := #caller_location,
) -> Color {
	state := require_frame_state(ui_context)
	start := target
	if value, ok := from.?; ok {start = value}
	target_valid := color_valid(target)
	valid := target_valid && color_valid(start) && animation_motion_valid(motion)
	if !valid {log_error("Sati: invalid color animation", "expected finite RGBA or a valid gradient, and valid motion", "")}
	fallback: Color
	if target_valid {fallback = target}
	if state == nil {return fallback}
	element := resolve_element_id(state, id)
	if id != nil && element.id == 0 {return fallback}
	key := Animation_Key{id = element.id, site = loc, salt = salt, domain = .Color}
	table := &state.animation
	if key not_in table.colors {
		solid, solid_target := target.(RGBA)
		initial, solid_start := start.(RGBA)
		compact := &table.compact[key]
		if compact != nil && (compact.touched == state.frame_number || !valid) {
			return animation_rgba_update(table, state.frame_number, key, solid, motion, initial, false, {})
		}
		if solid_target && (solid_start || compact != nil) {
			return animation_rgba_update(table, state.frame_number, key, solid, motion, initial, valid, target_valid ? solid : RGBA{})
		}
		if compact != nil {
			_, slot, _, err := map_entry(&table.colors, key)
			if err != nil {
				if !table.overflowed {
					table.overflowed = true
					log_error("Sati: failed to allocate gradient animation track", "animation storage could not grow", "")
				}
				return animation_rgba_update(table, state.frame_number, key, compact.rgba_target, compact.motion, {}, true, compact.rgba_target)
			}
			slot.touched, slot.motion, slot.elapsed, slot.running = compact.touched, compact.motion, compact.elapsed, compact.running
			copy(slot.value[:4], compact.value[:])
			copy(slot.velocity[:4], compact.velocity[:])
			copy(slot.tolerance[:4], compact.tolerance[:])
			copy(slot.from[:4], compact.from[:])
			copy(slot.goal[:4], compact.goal[:])
			slot.target = compact.rgba_target
			delete_key(&table.compact, key)
		}
	}
	return animation_color_update(table, state.frame_number, key, target, motion, start, valid, fallback)
}

animate_bool :: proc(
	target: bool,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(f32) = nil,
	salt: u32 = 0,
	ui_context: ^Context = nil,
	loc := #caller_location,
) -> f32 {
	return animation_sample(id, target ? f32(1) : f32(0), motion, from, salt, ui_context, loc, .Boolean)
}

animate_scalar :: proc(
	target: f32,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(f32) = nil,
	salt: u32 = 0,
	ui_context: ^Context = nil,
	loc := #caller_location,
) -> f32 {
	return animation_sample(id, target, motion, from, salt, ui_context, loc, .Scalar)
}

animate_vector :: proc(
	target: [$N]f32,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe([N]f32) = nil,
	salt: u32 = 0,
	ui_context: ^Context = nil,
	loc := #caller_location,
) -> [N]f32 where N >= 1 && N <= 4 {
	return animation_sample(id, target, motion, from, salt, ui_context, loc, .Vector)
}

is_animating :: proc(ui_context: ^Context = nil) -> bool {
	state := get_context_state(ui_context)
	return state != nil && state.animation.active
}


@(private)
Animation_Color_Values :: [ANIMATION_COLOR_COMPONENTS]f32
@(private)
ANIMATION_COLOR_ANGLE :: ANIMATION_COLOR_COMPONENTS - 1

@(private)
animation_has_gradient :: proc(color: Color) -> bool {
	if gradient, ok := color.(Gradient); ok {return gradient.kind == .Linear}
	return false
}

@(private)
animation_pack_color :: proc(color: Color, gradient_mode: bool, template: Gradient) -> Animation_Color_Values {
	values: Animation_Color_Values
	solid, _ := color.(RGBA)
	if !gradient_mode {
		for v, i in color_premultiply(solid) {values[i] = v}
		return values
	}

	gradient, ok := color.(Gradient)
	if !ok || gradient.kind == .None {
		gradient = template
		for &stop in gradient.stops {stop.color = solid}
	}
	for i in 0 ..< GRADIENT_STOP_MAX {
		stop := gradient.stops[min(i, int(gradient.count) - 1)]
		linear := color_premultiply(stop.color)
		for v, channel in linear {values[5 * i + channel] = v}
		values[5 * i + 4] = stop.offset
	}
	values[ANIMATION_COLOR_ANGLE] = f32(math.mod(f64(gradient.angle_degrees), 360) / 360)
	return values
}

@(private)
animation_unpack_color :: proc(values: Animation_Color_Values, gradient_mode: bool) -> Color {
	if !gradient_mode {return color_unpremultiply({values[0], values[1], values[2], values[3]})}
	gradient := Gradient{
		kind = .Linear, count = GRADIENT_STOP_MAX, angle_degrees = f32(math.mod(f64(values[ANIMATION_COLOR_ANGLE]), 1) * 360),
	}
	offset: f32
	for &stop, i in gradient.stops {
		base := 5 * i
		stop.color = color_unpremultiply({values[base], values[base + 1], values[base + 2], values[base + 3]})
		offset = clamp(values[5 * i + 4], offset, 1)
		stop.offset = offset
	}
	return gradient
}

@(private)
animation_color_update :: proc(table: ^Animation_Table, frame: u64, key: Animation_Key, target: Color, motion: Motion, initial: Color,
	valid: bool, fallback: Color) -> Color {
	slot, sample, fresh := animation_slot_begin(table, &table.colors, frame, key, 4, valid)
	if slot == nil {return fallback}
	if sample && (fresh || slot.target != target || slot.motion != motion) {
		start := initial
		if !fresh {start = slot.running ? animation_unpack_color(animation_to_f32(slot.value), slot.gradient) : slot.target}
		goal_gradient, _ := target.(Gradient)
		start_gradient, _ := start.(Gradient)
		gradient_mode := animation_has_gradient(target) || animation_has_gradient(start)
		if fresh || !slot.running || slot.gradient != gradient_mode {
			velocity := slot.velocity
			slot.value = animation_to_f64(animation_pack_color(start, gradient_mode, goal_gradient))
			slot.velocity = {}
			if slot.running && gradient_mode && !slot.gradient {
				for i in 0 ..< GRADIENT_STOP_MAX {
					copy(slot.velocity[5 * i:5 * i + 4], velocity[:4])
				}
			}
		}
		slot.gradient = gradient_mode
		goal := animation_pack_color(target, gradient_mode, start_gradient)
		if gradient_mode {
			angle := slot.value[ANIMATION_COLOR_ANGLE]
			delta := f64(goal[ANIMATION_COLOR_ANGLE]) - angle
			goal[ANIMATION_COLOR_ANGLE] = f32(angle + delta - math.floor(delta + 0.5))
		}
		slot.target = target
		animation_retarget(&slot.track, goal, motion)
	}
	values := animation_slot_sample(table, &slot.track)
	return slot.running ? animation_unpack_color(values, slot.gradient) : slot.target
}
