package sati

import CLAY "../clay"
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

Motion_Kind :: enum u8 {
	Spring,
	Tween,
}

Ease :: enum u8 {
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
	kind:     Motion_Kind,
	duration: f32, // seconds. Spring: roughly when it visually settles. Tween: exact. 0 = instant.
	bounce:   f32, // spring only. 0 = no overshoot, > 0 oscillates (max ~0.95), < 0 sluggish
	ease:     Ease, // tween only
	delay:    f32, // seconds to wait after each retarget before moving
}

spring :: proc(duration: f32 = 0.3, bounce: f32 = 0, delay: f32 = 0) -> Motion {
	return {kind = .Spring, duration = duration, bounce = bounce, delay = delay}
}

tween :: proc(duration: f32 = 0.3, ease: Ease = .Out_Cubic, delay: f32 = 0) -> Motion {
	return {kind = .Tween, duration = duration, ease = ease, delay = delay}
}

INSTANT :: Motion{}
SNAPPY  :: Motion{kind = .Spring, duration = 0.18}
SMOOTH  :: Motion{kind = .Spring, duration = 0.3}
SLOW    :: Motion{kind = .Spring, duration = 0.6}
BOUNCY  :: Motion{kind = .Spring, duration = 0.5, bounce = 0.3}

@(private)
Anim_Slot :: struct {
	key:        u32,
	touched:    u32, // frame index of last use; 0 = never used
	value:      [4]f32,
	velocity:   [4]f32,
	from:       [4]f32, // tween start
	goal:       [4]f32,
	elapsed:    f32, // tween progress in seconds
	delay_left: f32,
}

@(private)
Anim_Table :: struct {
	slots:      [ANIM_CAPACITY]Anim_Slot,
	frame:      u32,
	dt:         f32,
	active:     bool, // something is still moving this frame
	overflowed: bool,
}

@(private)
anim_begin_frame :: proc(table: ^Anim_Table, dt: f32) {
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
anim_slot_acquire :: proc(table: ^Anim_Table, key: u32) -> (slot: ^Anim_Slot, fresh: bool) {
	start := key % ANIM_CAPACITY
	free: ^Anim_Slot
	for step in 0 ..< ANIM_PROBE_MAX {
		candidate := &table.slots[(start + u32(step)) % ANIM_CAPACITY]
		live := anim_slot_live(table, candidate)
		if live && candidate.key == key {return candidate, false}
		if !live && free == nil {free = candidate}
	}
	if free == nil {
		if !table.overflowed {
			table.overflowed = true
			log_warning(
				"Sati: animation table is crowded",
				"every slot in a probe window is live; an animation was evicted",
				"raise ANIM_CAPACITY or ANIM_PROBE_MAX",
			)
		}
		free = &table.slots[start]
	}
	free^ = {
		key = key,
	}
	return free, true
}

@(private)
ease_apply :: proc(ease: Ease, t: f32) -> f32 {
	switch ease {
	case .Linear:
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
		return t >= 1 ? 1 : 1 - math.pow(f32(2), -10 * t)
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
spring_advance :: proc(d, v: ^f32, omega, zeta, dt: f32) {
	d0, v0 := d^, v^
	alpha := zeta * omega
	if abs(zeta - 1) < 1e-3 {
		decay := math.exp(-omega * dt)
		k := v0 + omega * d0
		d^ = decay * (d0 + k * dt)
		v^ = decay * (v0 - omega * k * dt)
	} else if zeta < 1 {
		damped := omega * math.sqrt(1 - zeta * zeta)
		decay := math.exp(-alpha * dt)
		c, s := math.cos(damped * dt), math.sin(damped * dt)
		d^ = decay * (d0 * c + (v0 + alpha * d0) / damped * s)
		v^ = decay * (v0 * c - (alpha * v0 + omega * omega * d0) / damped * s)
	} else {
		rate := omega * math.sqrt(zeta * zeta - 1)
		decay := math.exp(-alpha * dt)
		ch, sh := math.cosh(rate * dt), math.sinh(rate * dt)
		d^ = decay * (d0 * ch + (v0 + alpha * d0) / rate * sh)
		v^ = decay * (v0 * ch - (alpha * v0 + omega * omega * d0) / rate * sh)
	}
}

@(private)
anim_step :: proc(table: ^Anim_Table, slot: ^Anim_Slot, motion: Motion, n: int) {
	dt := table.dt
	if motion.duration <= 0 {
		for i in 0 ..< n {slot.value[i] = slot.goal[i]; slot.velocity[i] = 0}
		return
	}
	if slot.delay_left > 0 {
		slot.delay_left -= dt
		table.active = true
		return
	}
	switch motion.kind {
	case .Tween:
		slot.elapsed += dt
		t := min(slot.elapsed / motion.duration, 1)
		eased := ease_apply(motion.ease, t)
		for i in 0 ..< n {
			previous := slot.value[i]
			slot.value[i] = slot.from[i] + (slot.goal[i] - slot.from[i]) * eased
			// Keep a velocity estimate so a later switch to a spring carries momentum.
			slot.velocity[i] = dt > 0 ? (slot.value[i] - previous) / dt : 0
		}
		if t >= 1 {
			for i in 0 ..< n {slot.value[i] = slot.goal[i]; slot.velocity[i] = 0}
		} else {
			table.active = true
		}
	case .Spring:
		bounce := clamp(motion.bounce, -0.9, 0.95)
		zeta := bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)
		omega := 6 / motion.duration
		moving := false
		for i in 0 ..< n {
			d := slot.value[i] - slot.goal[i]
			spring_advance(&d, &slot.velocity[i], omega, zeta, dt)
			if abs(d) < ANIM_EPSILON && abs(slot.velocity[i]) < ANIM_EPSILON {
				slot.value[i] = slot.goal[i]
				slot.velocity[i] = 0
			} else {
				slot.value[i] = slot.goal[i] + d
				moving = true
			}
		}
		if moving {table.active = true}
	}
}

animate :: proc(
	id: CLAY.ElementId,
	target: $T,
	motion: Motion = SMOOTH,
	from: Maybe(T) = nil,
	salt: u32 = 0,
	ui: ^Context = nil,
	loc := #caller_location,
) -> T where T == f32 || T == [2]f32 || T == [3]f32 || T == [4]f32 {
	state := get_state(ui)
	assert(state.in_frame)
	assert(id.id != 0, "Sati: animate needs a real element id")
	table := &state.anims
	N :: size_of(T) / size_of(f32)

	site := hash.fnv32a(transmute([]u8)loc.file_path)
	site = (site ~ u32(loc.line)) * 0x0100_0193
	site = (site ~ u32(loc.column)) * 0x0100_0193
	key := (id.id ~ site) * 0x0100_0193
	key = (key ~ salt) * 0x0100_0193

	goal_source := target
	goal := ([^]f32)(&goal_source)
	slot, fresh := anim_slot_acquire(table, key)

	if fresh {
		start := goal_source
		if value, ok := from.?; ok {start = value}
		start_source := start
		start_values := ([^]f32)(&start_source)
		for i in 0 ..< N {
			slot.value[i] = start_values[i]
			slot.from[i] = start_values[i]
			slot.goal[i] = goal[i]
		}
		slot.delay_left = motion.delay
	} else {
		retargeted := false
		for i in 0 ..< N {
			if slot.goal[i] != goal[i] {retargeted = true}
		}
		if retargeted {
			for i in 0 ..< N {
				slot.from[i] = slot.value[i]
				slot.goal[i] = goal[i]
			}
			slot.elapsed = 0
			slot.delay_left = motion.delay
		}
		// First call this frame steps; repeat calls for the same key only read.
		if slot.touched != table.frame {
			anim_step(table, slot, motion, N)
		}
	}
	slot.touched = table.frame

	result: T
	out := ([^]f32)(&result)
	for i in 0 ..< N {out[i] = slot.value[i]}
	return result
}

// True while any animation is still moving. Lets you sleep on events when the UI is idle.
animating :: proc(ui: ^Context = nil) -> bool {
	return get_state(ui).anims.active
}
