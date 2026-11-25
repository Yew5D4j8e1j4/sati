package sati

import CLAY "../clay"
import "core:math"

// Immediate-mode animation: you pass the value you WANT this frame, you get back the value
// to DRAW this frame. State lives in a small table keyed by (element id, channel), advanced
// once per frame by the real frame delta.
//
// Motion is a critically damped spring (no overshoot). Retargeting mid-flight keeps velocity,
// so hover in/out spam never snaps or restarts. The only knob is `halflife`: seconds to cover
// half the remaining distance. Fully settled after ~5 halflives.

ANIM_CAPACITY          :: 512
ANIM_PROBE_MAX         :: 16
ANIM_EPSILON           :: 0.005
ANIM_HALFLIFE_DEFAULT  :: 0.06

// Channels < ANIM_CHANNEL_WIDGET_BASE are free for user code.
ANIM_CHANNEL_WIDGET_BASE :: 0x100
ANIM_CHANNEL_BUTTON_FILL :: ANIM_CHANNEL_WIDGET_BASE + 1

@(private)
Anim_Slot :: struct {
	key:      u32,
	touched:  u32, // frame index of last use; 0 = never used
	value:    [4]f32,
	velocity: [4]f32,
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
// When it comes back it starts at its target instead of replaying an old animation.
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

// Critically damped spring, exact solution: stable at any dt, frame-rate independent.
@(private)
anim_spring_step :: proc(x, v: ^f32, goal, halflife, dt: f32) {
	y := (2 * math.LN2) / max(halflife, 1e-5)
	j0 := x^ - goal
	j1 := v^ + j0 * y
	decay := math.exp(-y * dt)
	x^ = decay * (j0 + j1 * dt) + goal
	v^ = decay * (v^ - j1 * y * dt)
}

animate :: proc {
	animate_vector,
	animate_scalar,
}

// Works for f32 arrays up to 4 wide: colors, positions, sizes.
animate_vector :: proc(
	id: CLAY.ElementId,
	target: [$N]f32,
	halflife: f32 = ANIM_HALFLIFE_DEFAULT,
	channel: u32 = 0,
	ui: ^Context = nil,
) -> [N]f32 where N <= 4 {
	state := get_state(ui)
	assert(state.in_frame)
	assert(id.id != 0, "Sati: animate needs a real element id")
	table := &state.anims
	slot, fresh := anim_slot_acquire(table, id.id ~ (channel * 0x9E37_79B1))

	if fresh {
		for index in 0 ..< N {slot.value[index] = target[index]}
	} else if slot.touched != table.frame {
		// First call this frame steps; repeat calls for the same key just read.
		moving := false
		for index in 0 ..< N {
			anim_spring_step(&slot.value[index], &slot.velocity[index], target[index], halflife, table.dt)
			if abs(slot.value[index] - target[index]) < ANIM_EPSILON && abs(slot.velocity[index]) < ANIM_EPSILON {
				slot.value[index] = target[index]
				slot.velocity[index] = 0
			} else {
				moving = true
			}
		}
		if moving {table.active = true}
	}
	slot.touched = table.frame

	result: [N]f32
	for index in 0 ..< N {result[index] = slot.value[index]}
	return result
}

animate_scalar :: proc(
	id: CLAY.ElementId,
	target: f32,
	halflife: f32 = ANIM_HALFLIFE_DEFAULT,
	channel: u32 = 0,
	ui: ^Context = nil,
) -> f32 {
	return animate_vector(id, [1]f32{target}, halflife, channel, ui)[0]
}

// True while any animation is still moving. Lets you sleep on events when the UI is idle.
animating :: proc(ui: ^Context = nil) -> bool {
	return get_state(ui).anims.active
}
