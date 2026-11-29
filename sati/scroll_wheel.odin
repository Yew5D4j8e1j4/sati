#+private
package sati

import CLAY "../clay"
import SDL "vendor:sdl3"

// SDL sends deltas, including trackpad momentum, without gesture boundaries.
WHEEL_IDLE_NS :: 180_000_000
WHEEL_UNITS_PER_TICK :: 10 // Same scale as Clay's wheel handler.

Wheel_Axis :: struct {
	owner: CLAY.ElementId,
	mouse: SDL.MouseID,
	last_ns: u64,
}

wheel_route_scroll :: proc(state: ^State) {
	input := &state.interaction.input
	for event in input.events[:input.event_count] {
		#partial switch event.kind {
		case .Wheel:
			for ticks, axis in event.wheel_delta {
				if ticks != 0 {wheel_scroll_axis(state, event, axis, wheel_delta_units(ticks, axis))}
			}
		case .Window_Focus:
			if !event.focused {input.wheel_axes = {}}
		case:
		}
	}
}

// SDL reports the direction the content travels: positive y away from the
// user and positive x to the right. Clay's offset is negative and vertical
// already matches, so only horizontal needs inverting. A positive delta moves
// the offset toward zero.
wheel_delta_units :: proc(ticks: f32, axis: int) -> f32 {
	units := ticks * WHEEL_UNITS_PER_TICK
	return axis == 0 ? -units : units
}

wheel_scroll_axis :: proc(state: ^State, event: Input_Event, axis: int, delta: f32) {
	latch := &state.interaction.input.wheel_axes[axis]
	ongoing := latch.owner.id != 0 && latch.mouse == event.wheel_mouse &&
		event.wheel_ns >= latch.last_ns && event.wheel_ns - latch.last_ns < WHEEL_IDLE_NS
	if !ongoing {
		latch.owner = wheel_target(state, event.position, axis, delta)
		latch.mouse = event.wheel_mouse
	}
	latch.last_ns = event.wheel_ns
	// If an owner disappears or shrinks while scrolling, don't redirect the
	// rest of that gesture to whatever is now underneath the pointer.
	if ui_clip_index(&state.layout, latch.owner.id) == 0 {return}
	data := CLAY.GetScrollContainerData(latch.owner)
	limit := wheel_scroll_limit(data, axis)
	if limit > 0 {
		offset := data.scrollPosition^
		offset[axis] = clamp(offset[axis] + delta, -limit, 0)
		data.scrollPosition^ = offset
	}
}

wheel_target :: proc(state: ^State, position: [2]f32, axis: int, delta: f32) -> CLAY.ElementId {
	pointer := state.interaction.input.pointer
	CLAY.SetPointerState(position, pointer.down)
	defer CLAY.SetPointerState(pointer.position, pointer.down)
	over := CLAY.GetPointerOverIds()
	layout := &state.layout
	// Keep Clay's ordering and floating capture rules. Walk the clip chain so
	// a child that can't consume this axis doesn't hide its scrolled ancestor.
	for i := int(over.length) - 1; i >= 0; i -= 1 {
		element := over.internalArray[i]
		clip := ui_clip_index(layout, element.id)
		if clip == 0 {clip = ui_clip_index(layout, CLAY.GetElementClipId(element.id))}
		for clip != 0 {
			if !wheel_clip_contains(&layout.hit_scene, clip, position) {
				clip = layout.ui_clips[clip].parent_index
				continue
			}
			candidate := CLAY.ElementId{id = layout.ui_clips[clip].id}
			data := CLAY.GetScrollContainerData(candidate)
			limit := wheel_scroll_limit(data, axis)
			if limit > 0 {
				offset := data.scrollPosition^[axis]
				if clamp(offset + delta, -limit, 0) != offset {return candidate}
			}
			clip = layout.ui_clips[clip].parent_index
		}
	}
	return {}
}

wheel_clip_contains :: proc(scene: ^Hit_Scene, clip: u32, position: [2]f32) -> bool {
	if clip >= scene.clip_count {return false}
	// A scroller occupies a rectangle even if its clip only constrains one axis.
	bounds := scene.clips[clip].bounds
	if position.x < bounds.x || position.x >= bounds.x + bounds.width ||
		position.y < bounds.y || position.y >= bounds.y + bounds.height {return false}
	index := clip
	for index != 0 && clip_contains_point(scene.clips[index], position) {
		index = scene.clips[index].parent_index
	}
	return index == 0
}

wheel_scroll_limit :: proc(data: CLAY.ScrollContainerData, axis: int) -> f32 {
	if !data.found || data.scrollPosition == nil {return 0}
	if axis == 0 && data.config.horizontal {
		return max(data.contentDimensions.width - data.scrollContainerDimensions.width, 0)
	}
	if axis == 1 && data.config.vertical {
		return max(data.contentDimensions.height - data.scrollContainerDimensions.height, 0)
	}
	return 0
}
