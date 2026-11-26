package sati

import "base:runtime"
import "core:hash"
import "core:math"

// ONE animation primitive for the whole UI:
//
//     value := animate(id, target, motion)
//
// You say where the value should be this frame; you get back where to draw it this frame.
// How it gets there is a `Motion` (a spring or a tween). Everything else is a field of it
// or an optional argument. There are no per-widget or per-type animation functions.
//
//     animate(id, hovered ? f32(1) : 0)                        // default: smooth spring
//     animate(id, color, spring(0.25))                         // spring, settles in ~0.25s
//     animate(id, x, spring(0.4, bounce = 0.3))                // bouncy
//     animate(id, w, tween(0.5, .In_Out_Cubic))                // exact duration + easing curve
//     animate(id, f32(1), spring(0.5, delay = i * 0.06), from = f32(0))   // staggered enter
//
// Design notes (what it borrows, and from where):
//  - Declarative target, state kept by the framework: Compose animate*AsState, Flutter implicit
//    animations, React Spring. No start/stop calls, no handles.
//  - Identity is the element id PLUS the call site (#caller_location), so one element can have
//    any number of animated properties with no channel numbers. `salt` covers loops that
//    animate several things from one call site with the same id.
//  - `Motion` is Framer Motion / SwiftUI style: spring = duration + bounce (feel, not
//    stiffness/damping/mass). Springs keep velocity when retargeted, tweens restart from the
//    current value.
//  - Springs use the exact closed-form solution (Daniel Holden, "Spring-It-On"): stable at any
//    dt, frame-rate independent, no integration error.
//  - Small fixed table, graceful degradation, nothing stored for dead elements (rxi's
//    "A Simple UI Animation System").

ANIM_CAPACITY  :: 512
ANIM_PROBE_MAX :: 16
ANIM_EPSILON   :: 0.005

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

INSTANT :: Motion{}
SNAPPY  :: Motion{duration = 0.18}
SMOOTH  :: Motion{duration = 0.3}
SLOW    :: Motion{duration = 0.6}
BOUNCY  :: Motion{duration = 0.5, bounce = 0.3}

@(private)
Anim_Key :: struct {
	id, salt: u32,
	site:     runtime.Source_Code_Location,
	count:    int,
}

@(private)
Anim_Slot :: struct {
	key:        Anim_Key,
	touched:    u64, // frame index of last use; 0 = never used
	value:      [4]f32,
	velocity:   [4]f32,
	from:       [4]f32, // tween start
	goal:       [4]f32,
	motion:     Motion,
	elapsed:    f64, // seconds since retarget, including delay
	running:    bool,
}

@(private)
Anim_Table :: struct {
	slots:      [ANIM_CAPACITY]Anim_Slot,
	frame:      u64,
	dt:         f64,
	active:     bool, // something is still moving this frame
	overflowed: bool,
}

@(private)
anim_begin_frame :: proc(table: ^Anim_Table, dt: f64) {
	table.frame += 1
	table.dt = dt
	table.active = false
}

// A slot untouched for more than one frame is dead: its element left the tree.
// When it comes back it is fresh again, so enter animations replay.
@(private)
anim_slot_live :: proc(table: ^Anim_Table, slot: ^Anim_Slot) -> bool {
	return slot.touched != 0 && table.frame - slot.touched <= 1
}

@(private)
anim_slot_acquire :: proc(table: ^Anim_Table, key: Anim_Key) -> (slot: ^Anim_Slot, fresh: bool) {
	site := hash.fnv32a(transmute([]u8)key.site.file_path)
	site = (site ~ u32(key.site.line)) * 0x0100_0193
	site = (site ~ u32(key.site.column)) * 0x0100_0193
	bucket := (key.id ~ site) * 0x0100_0193
	start := ((bucket ~ key.salt) * 0x0100_0193) % ANIM_CAPACITY
	free: ^Anim_Slot
	for step in 0 ..< ANIM_PROBE_MAX {
		candidate := &table.slots[(start + u32(step)) % ANIM_CAPACITY]
		live := anim_slot_live(table, candidate)
		if live && candidate.key == key {return candidate, false}
		if !live && free == nil {free = candidate}
		if candidate.touched == 0 {break}
	}
	if free == nil {
		if !table.overflowed {
			table.overflowed = true
			log_warning(
				"Sati: animation table is crowded",
				"every slot in a probe window is live; a new animation was skipped",
				"raise ANIM_CAPACITY or ANIM_PROBE_MAX",
			)
		}
		return nil, false
	}
	free^ = {
		key = key,
	}
	return free, true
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

// Exact solution of a damped spring (unit mass) over dt, for all three regimes.
// `d` is displacement from the goal, `v` its velocity.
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
anim_finish :: proc(slot: ^Anim_Slot) {
	slot.value = slot.goal
	slot.velocity = {}
	slot.running = false
}

@(private)
anim_retarget :: proc(slot: ^Anim_Slot, goal: [4]f32, motion: Motion) {
	slot.from = slot.value
	slot.goal = goal
	slot.motion = motion
	slot.elapsed = 0
	slot.running = true
	if motion.ease != .None {slot.velocity = {}}
	if (slot.value == goal && slot.velocity == [4]f32{}) ||
	   (motion.duration <= 0 && motion.delay <= 0) {
		anim_finish(slot)
	}
}

@(private)
anim_step :: proc(slot: ^Anim_Slot, dt: f64) {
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
	n := slot.key.count
	if motion.ease != .None {
		if elapsed >= f64(motion.duration) {
			anim_finish(slot)
			return
		}
		eased := ease_apply(motion.ease, f32(elapsed / f64(motion.duration)))
		for i in 0 ..< n {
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
		for i in 0 ..< n {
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
anim_update :: proc(
	table: ^Anim_Table, key: Anim_Key, goal: [4]f32, motion: Motion, initial: [4]f32,
) -> [4]f32 {
	slot, fresh := anim_slot_acquire(table, key)
	if slot == nil {return goal}
	if fresh {
		slot.value = initial
		anim_retarget(slot, goal, motion)
	} else if slot.touched != table.frame {
		// The elapsed interval belongs to the previous target. A new request starts now.
		anim_step(slot, table.dt)
		if slot.goal != goal || slot.motion != motion {
			anim_retarget(slot, goal, motion)
		}
	}
	slot.touched = table.frame
	if slot.running {table.active = true}
	return slot.value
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
) -> T {
	state := get_state(ui)
	assert(state.in_frame)
	element := resolve_element_id(state, id)
	N :: size_of(T) / size_of(f32)
	start := target
	if value, ok := from.?; ok {start = value}
	key := Anim_Key{id = element.id, salt = salt, site = loc, count = N}
	values := anim_update(&state.anims, key, anim_components(target), motion, anim_components(start))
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
	animate_solid_color,
	animate_color,
}

animate_solid_color :: proc(
	target: Solid_Color,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(Solid_Color) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> Solid_Color {
	return anim_sample(id, target, motion, from, salt, ui, loc)
}

// Solid colors share the vector animation engine. Gradient interpolation is not supported yet.
animate_color :: proc(
	target: Color,
	motion: Motion = SMOOTH,
	id: ID = {},
	from: Maybe(Color) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> Color {
	goal := solid_color(target, "Sati: animate does not support gradient colors")
	start: Maybe(Solid_Color)
	if value, ok := from.?; ok {
		start = solid_color(value, "Sati: animate does not support gradient colors")
	}
	return anim_sample(id, goal, motion, start, salt, ui, loc)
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
	return animate_scalar(target ? 1 : 0, motion, id, from, salt, ui, loc)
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
	return anim_sample(id, target, motion, from, salt, ui, loc)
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
	return anim_sample(id, target, motion, from, salt, ui, loc)
}

// True if a track sampled this frame is moving or waiting for its delay.
animating :: proc(ui: ^Context = nil) -> bool {
	return get_state(ui).anims.active
}
