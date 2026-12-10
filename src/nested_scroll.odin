package sati

Scroll_Source :: enum {Wheel, Touch, Momentum}

Nested_Scroll_Phase :: enum {Pre_Scroll, Post_Scroll, Pre_Fling, Post_Fling}

Nested_Scroll_Event :: struct {
	phase: Nested_Scroll_Phase,
	source: Scroll_Source,
	// Positive components increase the scroll offset. Scroll events use
	// logical units and fling events use logical units per second.
	available, consumed: [2]f32,
}

Nested_Scroll_Connection :: struct {
	// Return the amount consumed. The callback and user_data must remain valid
	// while the completed frame is used for input. Do not declare UI here.
	consume: proc(event: Nested_Scroll_Event, user_data: rawptr) -> [2]f32,
	user_data: rawptr,
}

@(private)
Scroll_Route_Entry :: struct {
	element: ^Element,
	axes:    [2]bool,
}

@(private)
scroll_offer :: proc(entry: Scroll_Route_Entry, phase: Nested_Scroll_Phase, source: Scroll_Source, input, remaining: [2]f32) -> [2]f32 {
	connection := entry.element.nested_scroll
	if connection.consume == nil {return remaining}
	available := remaining
	for axis in 0 ..< 2 {
		if !entry.axes[axis] {available[axis] = 0}
	}
	if available == {} {return remaining}
	used := connection.consume({phase, source, available, input - remaining}, connection.user_data)
	result := remaining
	for amount, axis in used {
		if entry.axes[axis] && is_finite_f32(amount) {
			result[axis] -= clamp(amount, min(available[axis], 0), max(available[axis], 0))
		}
	}
	return result
}

// Resolve the current clip after layout changes rather than retaining a clip
// index from the frame in which the gesture began.
@(private)
scroll_clip_for_owner :: proc(layout: ^Layout, owner: Element_ID) -> u32 {
	if element := completed_element(layout, owner.id); element != nil && element.scroll.found {
		return element.clip_index
	}
	return 0
}

@(private)
scroll_dispatch :: proc(
	layout: ^Layout, clip: u32, position: [2]f32, delta: [2]f32, source: Scroll_Source,
	phase: Nested_Scroll_Phase = .Pre_Scroll,
) -> [2]f32 {
	clips := layout.completed.clips[:]
	if clip == 0 || u64(clip) >= u64(len(clips)) || delta == {} || !is_finite_vec2(delta) {return delta}

	// Most scrolls only visit one viewport. Spill only for deep nesting.
	local: [8]Scroll_Route_Entry
	route := local[:0]
	spill: [dynamic]Scroll_Route_Entry
	spill.allocator = context.allocator
	defer delete(spill)
	axes := [2]bool{delta.x != 0, delta.y != 0}
	for current := clip; current > 0 && (axes.x || axes.y); {
		entry := clips[current]
		element := completed_element(layout, entry.element_id)
		if element != nil && element.scroll.found &&
		   (source != .Wheel || scroll_viewport_contains(clips, current, position)) {
			_, limit := scroll_geometry(element)
			active := [2]bool{axes.x && .X in element.rules.overflow, axes.y && .Y in element.rules.overflow}
			if active.x || active.y {
				candidate := Scroll_Route_Entry{element, active}
				if len(route) < len(local) {
					route = local[:len(route)+1]
					route[len(route)-1] = candidate
				} else {
					if len(spill) == 0 {
						if _, err := append(&spill, ..route); err != nil {return delta}
					}
					if _, err := append(&spill, candidate); err != nil {return delta}
					route = spill[:]
				}
			}
			if !element.scroll_handoff {
				for axis in 0 ..< 2 {
					if limit[axis] > 0 {axes[axis] = false}
				}
			}
		}
		if entry.parent_index >= current {break}
		current = entry.parent_index
	}
	if len(route) == 0 {return delta}

	left := delta
	if phase != .Post_Fling {
		for index := len(route)-1; index > 0; index -= 1 {
			left = scroll_offer(route[index], phase, source, delta, left)
		}
	}
	if phase == .Pre_Fling {return left}

	for entry, index in route {
		if index > 0 {
			post: Nested_Scroll_Phase = phase == .Post_Fling ? .Post_Fling : .Post_Scroll
			left = scroll_offer(entry, post, source, delta, left)
		}
		if left == {} {break}
		if phase == .Post_Fling {continue}
		offset, limit := scroll_geometry(entry.element)
		for axis in 0 ..< 2 {
			if !entry.axes[axis] || limit[axis] <= 0 {continue}
			requested := offset[axis] + left[axis]
			next := clamp(requested, 0, limit[axis])
			offset[axis] = next
			left[axis] = requested - next
		}
	}
	return left
}
