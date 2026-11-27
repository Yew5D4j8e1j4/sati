#+private
package sati

import "core:math"

Anim_Color_Values :: [ANIM_COLOR_COMPONENTS]f32
ANIM_COLOR_ANGLE :: 0

anim_gradient_count :: proc(color: Color) -> int {
	if gradient, ok := color.(Gradient); ok && gradient.kind == .Linear {return int(gradient.count)}
	return 0
}

anim_pack_color :: proc(color: Color, stop_count: int, template: Gradient) -> Anim_Color_Values {
	values: Anim_Color_Values
	solid := box_solid_color(color)
	if stop_count == 0 {
		for v, i in solid {values[i] = v}
		return values
	}

	gradient, ok := color.(Gradient)
	if !ok || gradient.kind == .None {
		// A constant ramp can use the other endpoint's geometry without moving it.
		gradient = template
		for i in 0 ..< int(gradient.count) {gradient.stops[i].color = solid}
	}
	assert(gradient.count >= 2 && gradient.count <= GRADIENT_STOP_MAX)
	for i in 0 ..< stop_count {
		stop := gradient.stops[min(i, int(gradient.count) - 1)]
		linear := paint_color_linear(stop.color)
		linear.rgb *= linear.a
		first := 1 + 5 * i
		for v, channel in linear {values[first + channel] = v}
		values[first + 4] = stop.offset
	}
	values[ANIM_COLOR_ANGLE] = gradient.angle_degrees
	return values
}

anim_unpack_color :: proc(values: ^Anim_Color_Values, stop_count: int) -> Color {
	if stop_count == 0 {return Solid_Color{values[0], values[1], values[2], values[3]}}
	gradient := Gradient{
		kind = .Linear, count = u8(stop_count), angle_degrees = values[ANIM_COLOR_ANGLE],
	}
	offset: f32
	for i in 0 ..< stop_count {
		stop := &gradient.stops[i]
		first := 1 + 5 * i
		alpha := clamp(values[first + 3], 0, 1)
		stop.color.a = alpha * 255
		if alpha > 0 {
			for channel in 0 ..< 3 {
				v := clamp(values[first + channel] / alpha, 0, 1)
				encoded := v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1.0 / 2.4) - 0.055
				stop.color[channel] = encoded * 255
			}
		}
		// A spring can overshoot or cross neighbouring stops while retargeting.
		offset = clamp(values[first + 4], offset, 1)
		stop.offset = offset
	}
	return gradient
}

anim_color_update :: proc(table: ^Anim_Table, colors: ^Anim_Color_Table,
	key: Anim_Key, target: Color, motion: Motion, initial: Color) -> Color {
	slot, fresh := anim_slot_acquire(table, colors.slots[:], &colors.overflowed, key)
	if slot == nil {return target}
	if !fresh && slot.touched == table.frame {
		return slot.running ? anim_unpack_color(&slot.value, slot.stop_count) : slot.target
	}
	if !fresh {anim_step(&slot.track, table.dt, slot.stop_count > 0 ? 1 + 5 * slot.stop_count : 4)}
	if fresh || slot.target != target || slot.motion != motion {
		start := initial
		if !fresh {start = slot.running ? anim_unpack_color(&slot.value, slot.stop_count) : slot.target}
		goal_gradient, _ := target.(Gradient)
		start_gradient, _ := start.(Gradient)
		stop_count := max(anim_gradient_count(target), anim_gradient_count(start))
		// A family change uses equivalent paint at the start of the new track.
		if fresh || !slot.running || (slot.stop_count == 0) != (stop_count == 0) {
			slot.value = anim_pack_color(start, stop_count, goal_gradient)
			slot.velocity = {}
		} else if stop_count > slot.stop_count {
			// A new endpoint can introduce more stops mid-flight. Duplicate the
			// last stop and its velocity, preserving the current paint and motion.
			last := 1 + 5 * (slot.stop_count - 1)
			for i in slot.stop_count ..< stop_count {
				dst := 1 + 5 * i
				for j in 0 ..< 5 {
					slot.value[dst + j] = slot.value[last + j]
					slot.velocity[dst + j] = slot.velocity[last + j]
				}
			}
		}
		slot.stop_count = stop_count
		goal := anim_pack_color(target, stop_count, start_gradient)
		if stop_count > 0 {
			angle := slot.value[ANIM_COLOR_ANGLE]
			delta := goal[ANIM_COLOR_ANGLE] - angle
			goal[ANIM_COLOR_ANGLE] = angle + delta - 360 * math.floor((delta + 180) / 360)
		}
		slot.target = target
		anim_retarget(&slot.track, goal, motion)
	}
	slot.touched = table.frame
	if !slot.running {return slot.target}
	table.active = true
	return anim_unpack_color(&slot.value, slot.stop_count)
}
