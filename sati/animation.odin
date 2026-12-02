package sati

import "base:runtime"
import "core:math"

ANIM_SETTLE_ABSOLUTE :: 1e-5
ANIM_SETTLE_RELATIVE :: 1e-3

Ease :: enum u8 {
	None, // No easing curve: use a spring.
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
	duration: f32, // seconds. Spring: approximate settling time. Tween: exact. 0 = snap after delay.
	bounce:   f32, // spring only. 0 = critically damped, > 0 oscillates, < 0 overdamped
	ease:     Ease, // .None selects a spring; any curve selects a tween.
	delay:    f32, // seconds to wait after each retarget before moving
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
Anim_Domain :: enum u8 {Boolean, Scalar, Vector, RGBA, Color}

@(private)
Anim_Key :: struct {
	id, salt: u32,
	site:     runtime.Source_Code_Location,
	domain:   Anim_Domain,
	count:    int,
}

@(private)
Anim_Slot_Of :: struct($N: int) {
	touched:  u64, // frame index of last use; 0 = never used
	value:    [N]f64,
	velocity: [N]f64,
	tolerance: [N]f64,
	from:     [N]f64, // tween start
	goal:     [N]f32,
	motion:   Motion,
	elapsed:  f64, // seconds since retarget, including delay
	running:  bool,
}

@(private)
Anim_Slot :: struct {
	using track: Anim_Slot_Of(4),
	rgba_target: RGBA,
}

@(private)
ANIM_COLOR_COMPONENTS :: GRADIENT_STOP_MAX * 5 + 1

@(private)
Anim_Color_Slot :: struct {
	using track: Anim_Slot_Of(ANIM_COLOR_COMPONENTS),
	target: Color,
	gradient: bool, // packed as a gradient until a solid target settles
}

@(private)
Anim_Table :: struct {
	compact: map[Anim_Key]Anim_Slot,
	colors:  map[Anim_Key]Anim_Color_Slot,
	elapsed_s: f64,
	active:  bool, // something is still moving this frame
	overflowed: bool,
	delay_remaining_s: f64,
}

@(private)
anim_begin_frame :: proc(table: ^Anim_Table, frame_number: u64, elapsed_s: f64) {
	if elapsed_s >= 0 && elapsed_s <= math.F64_MAX {
		table.elapsed_s = elapsed_s
	} else {
		table.elapsed_s = 0
		log_error("Sati: invalid animation frame time", "expected finite nonnegative elapsed seconds", "")
	}
	table.active = false
	table.delay_remaining_s = math.F64_MAX
	table.overflowed = false
	anim_prune(&table.compact, frame_number)
	anim_prune(&table.colors, frame_number)
}

// A slot untouched for more than one frame is dead: its element left the tree.
// When it comes back it is fresh again, so enter animations replay.
@(private)
anim_prune :: proc(slots: ^map[Anim_Key]$T, frame: u64) {
	for key, &slot in slots^ {
		if frame - slot.touched > 1 {delete_key(slots, key)}
	}
}

@(private)
anim_slot_begin :: proc(table: ^Anim_Table, slots: ^map[Anim_Key]$T, frame: u64,
	key: Anim_Key, count: int, valid: bool) -> (slot: ^T, sample: bool, fresh: bool) {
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
		when T == Anim_Color_Slot {
			if entry.gradient {components = ANIM_COLOR_COMPONENTS}
		}
		anim_step(&entry.track, table.elapsed_s, components)
	}
	return entry, true, inserted
}

@(private)
anim_slot_sample :: proc(table: ^Anim_Table, slot: ^Anim_Slot_Of($N)) -> [N]f32 {
	if slot.running {
		table.active = true
		table.delay_remaining_s = min(table.delay_remaining_s, max(f64(slot.motion.delay) - slot.elapsed, 0))
	}
	return anim_f32(slot.value)
}

@(private)
anim_f32 :: proc(values: [$N]f64) -> [N]f32 {
	result: [N]f32
	for value, i in values {result[i] = f32(value)}
	return result
}

@(private)
anim_f64 :: proc(values: [$N]f32) -> [N]f64 {
	result: [N]f64
	for value, i in values {result[i] = f64(value)}
	return result
}

@(private)
anim_values_valid :: proc(values: []f32) -> bool {
	for value in values {
		if !(abs(value) <= math.F32_MAX) {return false}
	}
	return true
}

@(private)
anim_motion_valid :: proc(motion: Motion) -> bool {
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
anim_finish :: proc(slot: ^Anim_Slot_Of($N)) {
	slot.value = anim_f64(slot.goal)
	slot.velocity = {}
	slot.running = false
}

@(private)
anim_retarget :: proc(slot: ^Anim_Slot_Of($N), goal: [N]f32, motion: Motion) {
	slot.from = slot.value
	slot.goal = goal
	slot.motion = motion
	slot.elapsed = 0
	slot.running = true
	if motion.ease != .None {slot.velocity = {}}
	if (slot.value == anim_f64(goal) && slot.velocity == [N]f64{}) ||
	   (motion.duration == 0 && motion.delay == 0) {
		anim_finish(slot)
		return
	}
	if motion.ease == .None && motion.duration > 0 {
		omega := 6 / f64(motion.duration)
		for value, i in slot.value {
			scale := max(abs(value - f64(goal[i])), abs(slot.velocity[i]) / omega)
			slot.tolerance[i] = max(ANIM_SETTLE_ABSOLUTE, ANIM_SETTLE_RELATIVE * scale)
		}
	}
}

@(private)
anim_step :: proc(slot: ^Anim_Slot_Of($N), dt: f64, count: int) {
	if !slot.running || dt <= 0 {return}
	motion := slot.motion
	delay := f64(motion.delay)
	moving_dt := dt - max(delay - slot.elapsed, 0)
	slot.elapsed = min(slot.elapsed + dt, math.F64_MAX)
	if slot.elapsed < delay {return}
	if motion.duration == 0 {
		anim_finish(slot)
		return
	}
	if moving_dt <= 0 {return}
	elapsed := slot.elapsed - delay
	if motion.ease != .None {
		if elapsed >= f64(motion.duration) {
			anim_finish(slot)
			return
		}
		eased := f64(ease_apply(motion.ease, f32(elapsed / f64(motion.duration))))
		for i in 0 ..< count {
			previous := slot.value[i]
			next := slot.from[i] + (f64(slot.goal[i]) - slot.from[i]) * eased
			// Keep a velocity estimate so a later switch to a spring carries momentum.
			velocity := (next - previous) / moving_dt
			if !(abs(next) <= math.F32_MAX && abs(velocity) <= math.F64_MAX) {
				log_error("Sati: unrepresentable tween step", "settling the track at its finite target", "")
				anim_finish(slot)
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
				anim_finish(slot)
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
		if !moving {anim_finish(slot)}
	}
}

@(private)
anim_components :: proc(value: $T) -> [4]f32 {
	result: [4]f32
	when T == f32 {
		result[0] = value
	} else {
		for v, i in value {result[i] = v}
	}
	return result
}

@(private)
anim_sample :: proc(
	id: ID,
	target: $T,
	motion: Motion,
	from: Maybe(T),
	salt: u32,
	ui: ^Context,
	loc: runtime.Source_Code_Location,
	domain: Anim_Domain,
) -> T {
	N :: size_of(T) / size_of(f32)
	start := target
	if value, ok := from.?; ok {start = value}
	goal := anim_components(target)
	initial := anim_components(start)
	target_valid := anim_values_valid(goal[:N])
	valid := target_valid && anim_values_valid(initial[:N]) && anim_motion_valid(motion)
	if !valid {log_error("Sati: invalid animation request", "expected finite values and valid motion", "")}
	values := goal
	if !target_valid {values = {}}
	if state := require_frame_state(ui); state != nil {
		element := resolve_element_id(state, id)
		key := Anim_Key{id = element.id, salt = salt, site = loc, domain = domain, count = N}
		slot, sample, fresh := anim_slot_begin(&state.anims, &state.anims.compact, state.frame_number, key, N, valid)
		if slot != nil {
			if sample {
				if fresh {slot.value = anim_f64(initial)}
				if fresh || slot.goal != goal || slot.motion != motion {anim_retarget(&slot.track, goal, motion)}
			}
			values = anim_slot_sample(&state.anims, &slot.track)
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

// Tracks use the call site and salt, scoped to the current element unless an ID is supplied.
// The first call per track each frame supplies the target and motion. `from` applies on first use.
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
	ui: ^Context = nil,
	loc := #caller_location,
) -> RGBA {
	start := target
	if value, ok := from.?; ok {start = value}
	target_valid := color_rgba_valid(target)
	valid := target_valid && color_rgba_valid(start) && anim_motion_valid(motion)
	if !valid {log_error("Sati: invalid RGBA animation", "expected finite RGBA and valid motion", "")}
	fallback := target_valid ? target : RGBA{}
	state := require_frame_state(ui)
	if state == nil {return fallback}
	element := resolve_element_id(state, id)
	key := Anim_Key{id = element.id, site = loc, salt = salt, domain = .RGBA, count = 4}
	return anim_rgba_update(&state.anims, state.frame_number, key, target, motion, start, valid, fallback)
}

@(private)
anim_rgba_update :: proc(table: ^Anim_Table, frame: u64, key: Anim_Key, target: RGBA, motion: Motion, start: RGBA,
	valid: bool, fallback: RGBA) -> RGBA {
	slot, sample, fresh := anim_slot_begin(table, &table.compact, frame, key, 4, valid)
	if slot == nil {return fallback}
	if sample && (fresh || slot.rgba_target != target || slot.motion != motion) {
		if fresh {slot.value = anim_f64(color_premultiply(start))}
		slot.rgba_target = target
		anim_retarget(&slot.track, color_premultiply(target), motion)
	}
	values := anim_slot_sample(table, &slot.track)
	return slot.running ? color_unpremultiply(values) : slot.rgba_target
}

// Gradients morph in premultiplied linear light. Stops are paired by order,
// repeating the last stop as needed; a solid is a constant ramp.
animate_color :: proc(
	target: Color,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(Color) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> Color {
	state := require_frame_state(ui)
	start := target
	if value, ok := from.?; ok {start = value}
	target_valid := color_valid(target)
	valid := target_valid && color_valid(start) && anim_motion_valid(motion)
	if !valid {log_error("Sati: invalid color animation", "expected finite RGBA or a valid gradient, and valid motion", "")}
	fallback: Color
	if target_valid {fallback = target}
	if state == nil {return fallback}
	element := resolve_element_id(state, id)
	key := Anim_Key{id = element.id, site = loc, salt = salt, domain = .Color}
	table := &state.anims
	if key not_in table.colors {
		solid, solid_target := target.(RGBA)
		initial, solid_start := start.(RGBA)
		compact := &table.compact[key]
		if compact != nil && (compact.touched == state.frame_number || !valid) {
			return anim_rgba_update(table, state.frame_number, key, solid, motion, initial, false, {})
		}
		if solid_target && (solid_start || compact != nil) {
			return anim_rgba_update(table, state.frame_number, key, solid, motion, initial, valid, target_valid ? solid : RGBA{})
		}
		if compact != nil {
			_, slot, _, err := map_entry(&table.colors, key)
			if err != nil {
				if !table.overflowed {
					table.overflowed = true
					log_error("Sati: failed to allocate gradient animation track", "animation storage could not grow", "")
				}
				return anim_rgba_update(table, state.frame_number, key, compact.rgba_target, compact.motion, {}, true, compact.rgba_target)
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
	return anim_color_update(table, state.frame_number, key, target, motion, start, valid, fallback)
}

// False targets 0, true targets 1. Overshooting motion can go outside that range.
animate_bool :: proc(
	target: bool,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(f32) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> f32 {
	return anim_sample(id, target ? f32(1) : f32(0), motion, from, salt, ui, loc, .Boolean)
}

animate_scalar :: proc(
	target: f32,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(f32) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> f32 {
	return anim_sample(id, target, motion, from, salt, ui, loc, .Scalar)
}

animate_vector :: proc(
	target: [$N]f32,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe([N]f32) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> [N]f32 where N >= 1 && N <= 4 {
	return anim_sample(id, target, motion, from, salt, ui, loc, .Vector)
}

// True if a track sampled this frame is moving or waiting for its delay.
is_animating :: proc(ui: ^Context = nil) -> bool {
	state := get_context_state(ui)
	return state != nil && state.anims.active
}

// Color and gradient tracks.

@(private)
Anim_Color_Values :: [ANIM_COLOR_COMPONENTS]f32
@(private)
ANIM_COLOR_ANGLE :: ANIM_COLOR_COMPONENTS - 1

@(private)
anim_has_gradient :: proc(color: Color) -> bool {
	if gradient, ok := color.(Gradient); ok {return gradient.kind == .Linear}
	return false
}

@(private)
anim_pack_color :: proc(color: Color, gradient_mode: bool, template: Gradient) -> Anim_Color_Values {
	values: Anim_Color_Values
	solid, _ := color.(RGBA)
	if !gradient_mode {
		for v, i in color_premultiply(solid) {values[i] = v}
		return values
	}

	gradient, ok := color.(Gradient)
	if !ok || gradient.kind == .None {
		// A constant ramp can use the other endpoint's geometry without moving it.
		gradient = template
		for &stop in gradient.stops {stop.color = solid}
	}
	for i in 0 ..< GRADIENT_STOP_MAX {
		stop := gradient.stops[min(i, int(gradient.count) - 1)]
		linear := color_premultiply(stop.color)
		for v, channel in linear {values[5 * i + channel] = v}
		values[5 * i + 4] = stop.offset
	}
	values[ANIM_COLOR_ANGLE] = f32(math.mod(f64(gradient.angle_degrees), 360) / 360)
	return values
}

@(private)
anim_unpack_color :: proc(values: Anim_Color_Values, gradient_mode: bool) -> Color {
	if !gradient_mode {return color_unpremultiply({values[0], values[1], values[2], values[3]})}
	gradient := Gradient{
		kind = .Linear, count = GRADIENT_STOP_MAX, angle_degrees = f32(math.mod(f64(values[ANIM_COLOR_ANGLE]), 1) * 360),
	}
	offset: f32
	for &stop, i in gradient.stops {
		base := 5 * i
		stop.color = color_unpremultiply({values[base], values[base + 1], values[base + 2], values[base + 3]})
		// A spring can overshoot or cross neighbouring stops while retargeting.
		offset = clamp(values[5 * i + 4], offset, 1)
		stop.offset = offset
	}
	return gradient
}

@(private)
anim_color_update :: proc(table: ^Anim_Table, frame: u64, key: Anim_Key, target: Color, motion: Motion, initial: Color,
	valid: bool, fallback: Color) -> Color {
	slot, sample, fresh := anim_slot_begin(table, &table.colors, frame, key, 4, valid)
	if slot == nil {return fallback}
	if sample && (fresh || slot.target != target || slot.motion != motion) {
		start := initial
		if !fresh {start = slot.running ? anim_unpack_color(anim_f32(slot.value), slot.gradient) : slot.target}
		goal_gradient, _ := target.(Gradient)
		start_gradient, _ := start.(Gradient)
		gradient_mode := anim_has_gradient(target) || anim_has_gradient(start)
		// A family change uses equivalent paint at the start of the new track.
		if fresh || !slot.running || slot.gradient != gradient_mode {
			velocity := slot.velocity
			slot.value = anim_f64(anim_pack_color(start, gradient_mode, goal_gradient))
			slot.velocity = {}
			if slot.running && gradient_mode && !slot.gradient {
				for i in 0 ..< GRADIENT_STOP_MAX {
					copy(slot.velocity[5 * i:5 * i + 4], velocity[:4])
				}
			}
		}
		slot.gradient = gradient_mode
		goal := anim_pack_color(target, gradient_mode, start_gradient)
		if gradient_mode {
			angle := slot.value[ANIM_COLOR_ANGLE]
			delta := f64(goal[ANIM_COLOR_ANGLE]) - angle
			goal[ANIM_COLOR_ANGLE] = f32(angle + delta - math.floor(delta + 0.5))
		}
		slot.target = target
		anim_retarget(&slot.track, goal, motion)
	}
	values := anim_slot_sample(table, &slot.track)
	return slot.running ? anim_unpack_color(values, slot.gradient) : slot.target
}
