package sati

import "base:runtime"
import "core:math"

ANIM_EPSILON :: 0.005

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
	value:    [N]f32,
	velocity: [N]f32,
	from:     [N]f32, // tween start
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
	frame:   u64,
	dt:      f64,
	active:  bool, // something is still moving this frame
	overflowed: bool,
}

@(private)
anim_begin_frame :: proc(table: ^Anim_Table, dt: f64) {
	table.frame += 1
	table.dt = dt
	table.active = false
	table.overflowed = false
	anim_prune(&table.compact, table.frame)
	anim_prune(&table.colors, table.frame)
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
anim_slot_begin :: proc(table: ^Anim_Table, slots: ^map[Anim_Key]$T,
	key: Anim_Key, count: int) -> (slot: ^T, sample: bool, fresh: bool) {
	_, entry, inserted, err := map_entry(slots, key)
	if err != nil {
		if !table.overflowed {
			table.overflowed = true
			log_error("Sati: failed to allocate animation track", "animation storage could not grow", "check the configured allocator and available memory")
		}
		return nil, false, false
	}
	if entry.touched == table.frame {return entry, false, false}
	if !inserted {
		components := count
		when T == Anim_Color_Slot {
			if entry.gradient {components = ANIM_COLOR_COMPONENTS}
		}
		anim_step(&entry.track, table.dt, components)
	}
	entry.touched = table.frame
	return entry, true, inserted
}

@(private)
anim_slot_sample :: proc(table: ^Anim_Table, slot: ^Anim_Slot_Of($N)) -> [N]f32 {
	table.active = table.active || slot.running
	return slot.value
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
spring_advance :: proc(d, v: ^f32, omega, zeta, dt: f64) {
	d0, v0 := f64(d^), f64(v^)
	alpha := zeta * omega
	if abs(zeta - 1) < 1e-3 {
		decay := math.exp(-omega * dt)
		k := v0 + omega * d0
		d^ = f32(decay * (d0 + k * dt))
		v^ = f32(decay * (v0 - omega * k * dt))
	} else if zeta < 1 {
		damped := omega * math.sqrt(1 - zeta * zeta)
		decay := math.exp(-alpha * dt)
		c, s := math.cos(damped * dt), math.sin(damped * dt)
		d^ = f32(decay * (d0 * c + (v0 + alpha * d0) / damped * s))
		v^ = f32(decay * (v0 * c - (alpha * v0 + omega * omega * d0) / damped * s))
	} else {
		rate := omega * math.sqrt(zeta * zeta - 1)
		fast := -alpha - rate
		slow := omega * omega / fast
		a := (v0 - fast * d0) / (slow - fast)
		b := d0 - a
		// Both exponents decay, avoiding exp(-alpha*dt) * cosh(rate*dt) = 0 * inf.
		p := a * math.exp(slow * dt)
		q := b * math.exp(fast * dt)
		d^ = f32(p + q)
		v^ = f32(slow * p + fast * q)
	}
}

@(private)
anim_finish :: proc(slot: ^Anim_Slot_Of($N)) {
	slot.value = slot.goal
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
	if (slot.value == goal && slot.velocity == [N]f32{}) ||
	   (motion.duration <= 0 && motion.delay <= 0) {
		anim_finish(slot)
	}
}

@(private)
anim_step :: proc(slot: ^Anim_Slot_Of($N), dt: f64, count: int) {
	if !slot.running || dt <= 0 {return}
	motion := slot.motion
	delay := f64(max(motion.delay, 0))
	before := max(slot.elapsed - delay, 0)
	slot.elapsed += dt
	if slot.elapsed < delay {return}
	if motion.duration <= 0 {
		anim_finish(slot)
		return
	}
	elapsed := slot.elapsed - delay
	moving_dt := elapsed - before
	if moving_dt <= 0 {return}
	if motion.ease != .None {
		if elapsed >= f64(motion.duration) {
			anim_finish(slot)
			return
		}
		eased := ease_apply(motion.ease, f32(elapsed / f64(motion.duration)))
		for i in 0 ..< count {
			previous := slot.value[i]
			slot.value[i] = slot.from[i] + (slot.goal[i] - slot.from[i]) * eased
			// Keep a velocity estimate so a later switch to a spring carries momentum.
			slot.velocity[i] = f32(f64(slot.value[i] - previous) / moving_dt)
		}
	} else {
		bounce := clamp(f64(motion.bounce), -0.9, 0.95)
		zeta := bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)
		omega := 6 / f64(motion.duration)
		moving := false
		for i in 0 ..< count {
			d := slot.value[i] - slot.goal[i]
			spring_advance(&d, &slot.velocity[i], omega, zeta, moving_dt)
			if abs(d) < ANIM_EPSILON && abs(slot.velocity[i]) < ANIM_EPSILON {
				slot.value[i] = slot.goal[i]
				slot.velocity[i] = 0
			} else {
				slot.value[i] = slot.goal[i] + d
				moving = true
			}
		}
		slot.running = moving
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
	state := frame_submit_state(ui)
	if state == nil {return target}
	element := resolve_element_id(state, id)
	N :: size_of(T) / size_of(f32)
	start := target
	if value, ok := from.?; ok {start = value}
	key := Anim_Key{id = element.id, salt = salt, site = loc, domain = domain, count = N}
	slot, sample, fresh := anim_slot_begin(&state.anims, &state.anims.compact, key, N)
	if slot == nil {return target}
	if sample {
		goal := anim_components(target)
		if fresh {slot.value = anim_components(start)}
		if fresh || slot.goal != goal || slot.motion != motion {anim_retarget(&slot.track, goal, motion)}
	}
	values := anim_slot_sample(&state.anims, &slot.track)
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
	state := frame_submit_state(ui)
	if state == nil {return target}
	start := target
	if value, ok := from.?; ok {start = value}
	element := resolve_element_id(state, id)
	key := Anim_Key{id = element.id, site = loc, salt = salt, domain = .RGBA, count = 4}
	if !color_valid(target) || !color_valid(start) {
		log_error("Sati: invalid animated color", "expected finite RGBA", "")
		if slot, found := state.anims.compact[key]; found {
			return slot.running ? color_unpremultiply(slot.value) : slot.rgba_target
		}
		return {}
	}
	slot, sample, fresh := anim_slot_begin(&state.anims, &state.anims.compact, key, 4)
	if slot == nil {return target}
	if sample && (fresh || slot.rgba_target != target || slot.motion != motion) {
		if fresh {slot.value = color_premultiply(start)}
		slot.rgba_target = target
		anim_retarget(&slot.track, color_premultiply(target), motion)
	}
	values := anim_slot_sample(&state.anims, &slot.track)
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
	state := frame_submit_state(ui)
	if state == nil {return target}
	element := resolve_element_id(state, id)
	start := target
	if value, ok := from.?; ok {start = value}
	return anim_color_update(&state.anims, {id = element.id, site = loc, salt = salt, domain = .Color},
		target, motion, start)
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
animating :: proc(ui: ^Context = nil) -> bool {
	state := state_find(ui)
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
	values[ANIM_COLOR_ANGLE] = f32(math.mod(f64(gradient.angle_degrees), 360))
	return values
}

@(private)
anim_unpack_color :: proc(values: ^Anim_Color_Values, gradient_mode: bool) -> Color {
	if !gradient_mode {return color_unpremultiply({values[0], values[1], values[2], values[3]})}
	gradient := Gradient{
		kind = .Linear, count = GRADIENT_STOP_MAX, angle_degrees = values[ANIM_COLOR_ANGLE],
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
anim_color_update :: proc(table: ^Anim_Table, key: Anim_Key, target: Color, motion: Motion, initial: Color) -> Color {
	if !color_valid(target) || !color_valid(initial) {
		log_error("Sati: invalid animated color", "expected finite RGBA or a valid gradient", "")
		if slot, found := table.colors[key]; found {
			return slot.running ? anim_unpack_color(&slot.value, slot.gradient) : slot.target
		}
		return nil
	}
	slot, sample, fresh := anim_slot_begin(table, &table.colors, key, 4)
	if slot == nil {return target}
	if sample && (fresh || slot.target != target || slot.motion != motion) {
		start := initial
		if !fresh {start = slot.running ? anim_unpack_color(&slot.value, slot.gradient) : slot.target}
		goal_gradient, _ := target.(Gradient)
		start_gradient, _ := start.(Gradient)
		gradient_mode := anim_has_gradient(target) || anim_has_gradient(start)
		// A family change uses equivalent paint at the start of the new track.
		if fresh || !slot.running || slot.gradient != gradient_mode {
			velocity := slot.velocity
			slot.value = anim_pack_color(start, gradient_mode, goal_gradient)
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
			delta := goal[ANIM_COLOR_ANGLE] - angle
			goal[ANIM_COLOR_ANGLE] = angle + delta - 360 * math.floor((delta + 180) / 360)
		}
		slot.target = target
		anim_retarget(&slot.track, goal, motion)
	}
	values := anim_slot_sample(table, &slot.track)
	return slot.running ? anim_unpack_color(&values, slot.gradient) : slot.target
}
