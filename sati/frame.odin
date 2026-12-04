package sati

import "core:strings"
import "core:slice"
import "base:runtime"
import "core:sync"
import layout_engine "layout"

Frame_Element :: struct {
	id:            u64,
	using node:    layout_engine.Node,
	last_child:    int,
	scroll:        Scroll_Info,
	identity:      Frame_Identity,
	target_index:  int,
	color, overlay_color: Color,
	borders:       []Border,
	shadows:       []Shadow,
	image:         Image_Handle,
	image_fit:     Image_Fit,
	image_focus:   [2]f32,
	image_zoom:    f32,
	text:          ^Frame_Text,
	clip_axes:     Clip_Axes,
	radii:         Corner_Radius,
	clip_index:    u32,
	parent_clip:   u32,
	pass_scroll_to_parent: bool,
	floating:      Floating_Layer,
	paint_root:    int,
	subtree_end:   int,
}

Floating_Layer :: struct {
	expand: [2]f32,
	z_index: i16,
	capture, inherit_clip: bool,
}

Frame_Text :: struct {
	state:  ^State,
	value:  string,
	config: Text_Config,
	lines:  [dynamic]Text_Run,
}

next_text_line :: proc(value: string, wrap: Text_Wrap_Mode) -> (line, rest: string, more: bool) {
	if wrap != .None {
		for at in 0 ..< len(value) {
			character := value[at]
			if character != '\n' && character != '\r' {continue}
			next := at + 1
			if character == '\r' && next < len(value) && value[next] == '\n' {next += 1}
			return value[:at], value[next:], true
		}
	}
	return value, "", false
}

frame_text_intrinsic :: proc(text: ^Frame_Text) -> (intrinsic: layout_engine.Intrinsic, ok: bool) {
	intrinsic.reflow_height = true
	remaining := text.value
	for {
		line, rest, more := next_text_line(remaining, text.config.wrap_mode)
		run, shaped := frame_shape(text, line, false)
		if !shaped {return {}, false}
		intrinsic.size[.X] = max(intrinsic.size[.X], run.width)
		intrinsic.size[.Y] = max(intrinsic.size[.Y], text_line_height(text, run))
		if text.config.wrap_mode == .Words {
			for words := line; len(words) != 0; {
				word, _, tail := strings.partition(words, " ")
				if word != "" {
					part, measured := frame_shape(text, word, false)
					if !measured {return {}, false}
					intrinsic.minimum[.X] = max(intrinsic.minimum[.X], part.width)
				}
				words = tail
			}
		}
		if !more {break}
		remaining = rest
	}
	if text.config.wrap_mode != .Words {intrinsic.minimum[.X] = intrinsic.size[.X]}
	intrinsic.minimum[.Y] = intrinsic.size[.Y]
	return intrinsic, true
}

Element_Frame :: struct {
	elements: [dynamic]Frame_Element,
	indices:  map[u64]int,
	keys:     [dynamic]u8,
}

frame_begin_layout :: proc(state: ^State) -> bool {
	layout := &state.layout
	clear(&layout.building.elements)
	clear(&layout.building.indices)
	clear(&layout.building.keys)
	layout.open = 0
	root := Frame_Element{identity = {previous_index = -1}}
	if len(layout.completed.elements) != 0 {
		root.identity.previous_index = 0
		root.identity.previous_cursor = layout.completed.elements[0].first_child
	}
	if _, error := append(&layout.building.elements, root); error != nil {
		layout_submit_failed(state, "could not allocate the viewport element")
		return false
	}
	return true
}

frame_add_element :: proc(state: ^State, identifier: ID, site: runtime.Source_Code_Location) -> int {
	layout := &state.layout
	frame := &layout.building
	if layout.layout_failed {return 0}
	element := Frame_Element{parent = layout.open}
	if !identify_element(state, &element, identifier, site) {return 0}
	index := len(frame.elements)
	if _, err := append(&frame.elements, element); err != nil {
		layout_submit_failed(state, "could not allocate frame element")
		return 0
	}
	_, slot, _, error := map_entry(&frame.indices, element.id)
	if error != nil {
		layout_submit_failed(state, "could not index the element handle")
		return 0
	}
	slot^ = index
	parent := &frame.elements[layout.open]
	if parent.last_child != 0 {
		frame.elements[parent.last_child].next_sibling = index
	} else {
		parent.first_child = index
	}
	parent.last_child = index
	return index
}

frame_solve :: proc(state: ^State) -> bool {
	frame := &state.layout
	if frame.open != 0 {
		layout_submit_failed(state, "a box is still open at the end of the frame")
		return false
	}
	elements := frame.building.elements[:]
	if !layout_engine.solve(elements, {.X = frame.viewport.x, .Y = frame.viewport.y}, frame_text_reflow) {return false}
	scroll_changed := false
	for &element in elements {
		if element.clip_axes == {} {continue}
		node := &element.rules
		geometry := &element.geometry
		content := geometry.content_size + node.start + node.end
		viewport := geometry.bounds
		if element.clip_axes.horizontal {
			offset := clamp(node.child_offset[.X], min(viewport.width - content[.X], 0), 0)
			scroll_changed |= offset != node.child_offset[.X]
			node.child_offset[.X] = offset
		}
		if element.clip_axes.vertical {
			offset := clamp(node.child_offset[.Y], min(viewport.height - content[.Y], 0), 0)
			scroll_changed |= offset != node.child_offset[.Y]
			node.child_offset[.Y] = offset
		}
	}
	if scroll_changed {layout_engine.position_nodes(elements)}
	return frame_publish(frame)
}

frame_publish :: proc(layout: ^Layout) -> bool {
	count := len(layout.building.elements)
	if reserve(&layout.clips, count) != nil ||
	   reserve(&layout.order, count - 1) != nil ||
	   reserve(&layout.roots, count) != nil {return false}
	layout.completed, layout.building = layout.building, layout.completed
	clear(&layout.clips)
	clear(&layout.order)
	clear(&layout.roots)
	append(&layout.clips, Clip_Geometry{})
	append(&layout.roots, Frame_Root{})
	elements := layout.completed.elements[:]
	for &element, index in elements {
		if index == 0 {continue}
		node := &element.rules
		geometry := &element.geometry
		bounds := frame_element_bounds(&element)
		parent_clip := elements[element.parent].clip_index
		element.paint_root = elements[element.parent].paint_root
		if attachment := node.attachment; attachment.active {
			element.paint_root = index
			parent_clip = 0
			if element.floating.inherit_clip {
				parent_clip = elements[attachment.target].clip_index
			}
			append(&layout.roots, Frame_Root{index, element.floating.z_index})
		}
		element.parent_clip = parent_clip
		element.clip_index = parent_clip
		if element.clip_axes != {} {
			element.clip_index = u32(len(layout.clips))
			append(&layout.clips, Clip_Geometry{
				bounds = bounds, axes = element.clip_axes,
				parent_index = parent_clip, element_id = element.id,
			})
			content := geometry.content_size + node.start + node.end
			element.scroll = {
				found = true, offset = {-node.child_offset[.X], -node.child_offset[.Y]},
				content = {content[.X], content[.Y]}, viewport = {bounds.width, bounds.height},
			}
		}
	}
	frame_order(layout)
	return true
}

Frame_Root :: struct {
	index: int,
	z:     i16,
}

frame_order :: proc(layout: ^Layout) {
	elements := layout.completed.elements[:]
	slice.sort_by(layout.roots[:], proc(a, b: Frame_Root) -> bool {
		if a.z == b.z {return a.index < b.index}
		return a.z < b.z
	})
	for tree in layout.roots {
		root := tree.index
		index := root
		for {
			if index != 0 {append(&layout.order, index)}
			if child := layout_engine.flow_element(elements, elements[index].first_child); child != 0 {
				index = child
				continue
			}
			for index != root {
				elements[index].subtree_end = len(layout.order)
				if sibling := layout_engine.flow_element(elements, elements[index].next_sibling); sibling != 0 {
					index = sibling
					break
				}
				index = elements[index].parent
			}
			if index == root {
				elements[root].subtree_end = len(layout.order)
				break
			}
		}
	}
}

frame_shape :: proc(text: ^Frame_Text, value: string, glyphs: bool) -> (Text_Run, bool) {
	state := text.state
	if state.headless && text.config.font == FONT_DEFAULT && state.fonts.font_default == FONT_DEFAULT {return {}, true}
	allocator := scratch_allocator(&state.scratch)
	if !glyphs {
		scratch_reset(&state.text_scratch)
		allocator = scratch_allocator(&state.text_scratch)
	}
	return shape_text(&state.fonts, text.config.font, text.config.font_size, state.layout.pixel_density,
		f32(text.config.letter_spacing), value, allocator, glyphs)
}

frame_text_reflow :: proc(element: ^Frame_Element, width: f32) -> (height: f32, ok: bool) {
	text := element.text
	clear(&text.lines)
	remaining := text.value
	for {
		line, rest, more := next_text_line(remaining, text.config.wrap_mode)
		measure, measured := frame_shape(text, line, false)
		if !measured {return 0, false}
		wrap := text.config.wrap_mode == .Words && measure.width > width
		for {
			visible := line
			take := len(line)
			if wrap {
				last_fit := 0
				for character, at in line {
					if character != ' ' || at == 0 || line[at - 1] == ' ' {continue}
					run, shaped := frame_shape(text, line[:at], false)
					if !shaped {return 0, false}
					if run.width > width {
						take = last_fit == 0 ? at : last_fit
						break
					}
					last_fit = at
				}
				if take == len(line) && last_fit != 0 {
					run, shaped := frame_shape(text, line, false)
					if !shaped {return 0, false}
					if run.width > width {take = last_fit}
				}
				if take != len(line) {visible = strings.trim_right(line[:take], " ")}
			}
			run, shaped := frame_shape(text, visible, !text.state.headless)
			if !shaped {return 0, false}
			if _, err := append(&text.lines, run); err != nil {return 0, false}
			height += text_line_height(text, run)
			line = strings.trim_left(line[take:], " ")
			if len(line) == 0 {break}
		}
		if !more {break}
		remaining = rest
	}
	return height, true
}

text_line_height :: proc(text: ^Frame_Text, run: Text_Run) -> f32 {
	return text.config.line_height != 0 ? f32(text.config.line_height) : run.height
}

frame_contains :: proc(layout: ^Layout, index: int, position: [2]f32) -> bool {
	element := &layout.completed.elements[index]
	bounds := frame_element_bounds(element)
	return position.x >= bounds.x && position.x < bounds.x + bounds.width &&
		position.y >= bounds.y && position.y < bounds.y + bounds.height &&
		clip_chain_contains(layout.clips[:], element.parent_clip, position)
}

frame_element_bounds :: proc(element: ^Frame_Element) -> Bounds {
	bounds := element.geometry.bounds
	expand := element.floating.expand
	if expand == {} {return bounds}
	return {bounds.x - expand.x, bounds.y - expand.y,
		bounds.width + 2 * expand.x, bounds.height + 2 * expand.y}
}

Element_Key :: struct {
	name:  string,
	index: u64,
}

Scoped_Element_Key :: struct {
	parent: Element_ID,
	key:    Element_Key,
}

ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}

id :: proc(label: string, index: u64 = 0) -> Element_Key {
	return {name = label, index = index}
}

Frame_Identity :: struct {
	keyed: bool,
	key_start, key_length: int,
	key_index: u64,
	site: runtime.Source_Code_Location,
	previous_index, previous_cursor: int,
	matched_frame: u64,
}

@(private)
next_element_id: u64

@(private)
frame_key_matches :: proc(frame: ^Element_Frame, identity: ^Frame_Identity, key: Element_Key) -> bool {
	if !identity.keyed || identity.key_index != key.index || identity.key_length != len(key.name) {return false}
	start := identity.key_start
	return string(frame.keys[start:start + identity.key_length]) == key.name
}

@(private)
frame_key_child :: proc(frame: ^Element_Frame, parent: int, key: Element_Key) -> int {
	if len(frame.elements) == 0 {return 0}
	for child := frame.elements[parent].first_child; child != 0; child = frame.elements[child].next_sibling {
		if frame_key_matches(frame, &frame.elements[child].identity, key) {return child}
	}
	return 0
}

@(private)
frame_lookup :: proc(frame: ^Element_Frame, parent: int, identifier: ID) -> int {
	switch value in identifier {
	case string: return frame_key_child(frame, parent, {name = value})
	case Element_Key: return frame_key_child(frame, parent, value)
	case Scoped_Element_Key:
		parent_index, found := frame.indices[value.parent.id]
		if !found {return 0}
		return frame_key_child(frame, parent_index, value.key)
	case Element_ID: return frame.indices[value.id]
	}
	return parent
}

@(private)
resolve_element_id :: proc(state: ^State, identifier: ID) -> Element_ID {
	layout := &state.layout
	completed_parent := 0
	if state.in_frame {
		if layout.layout_failed {return {}}
		index := frame_lookup(&layout.building, layout.open, identifier)
		if index != 0 {return {layout.building.elements[index].id}}
		completed_parent = layout.building.elements[layout.open].identity.previous_index
		if completed_parent < 0 {
			switch _ in identifier {
			case Element_ID, Scoped_Element_Key: completed_parent = 0
			case string, Element_Key: return {}
			}
			if completed_parent < 0 {return {}}
		}
	}
	if index := frame_lookup(&layout.completed, completed_parent, identifier); index != 0 {
		return {layout.completed.elements[index].id}
	}
	return {}
}

get_element_id :: proc(id: ID = {}, ui_context: ^Context = nil) -> Element_ID {
	state := get_context_state(ui_context)
	return state != nil ? resolve_element_id(state, id) : {}
}

@(private)
identify_element :: proc(state: ^State, element: ^Frame_Element, identifier: ID, site: runtime.Source_Code_Location) -> bool {
	layout := &state.layout
	building := &layout.building
	completed := &layout.completed
	parent := &building.elements[element.parent]
	identity := &element.identity
	identity.previous_index = -1
	identity.site = site
	key: Element_Key
	handle: Element_ID
	switch value in identifier {
	case string:
		key, identity.keyed = {name = value}, true
	case Element_Key:
		key, identity.keyed = value, true
	case Scoped_Element_Key:
		if value.parent.id != parent.id {
			layout_submit_failed(state, "a scoped key must be declared under its parent")
			return false
		}
		key, identity.keyed = value.key, true
	case Element_ID:
		handle = value
	}

	match := 0
	if handle.id != 0 {
		match = completed.indices[handle.id]
		if match == 0 || completed.elements[match].parent != parent.identity.previous_index ||
		   completed.elements[match].identity.matched_frame == state.frame_number {
			layout_submit_failed(state, "an element handle must refer to an unmatched child of this parent")
			return false
		}
		previous := &completed.elements[match].identity
		if previous.keyed {
			identity.keyed = true
			start := previous.key_start
			key = {string(completed.keys[start:start + previous.key_length]), previous.key_index}
		}
	} else if parent.identity.previous_index >= 0 {
		match = match_previous_child(state, parent, identity, key)
	}
	if identity.keyed {
		if frame_key_child(building, element.parent, key) != 0 {
			layout_submit_failed(state, "duplicate element key under the same parent")
			return false
		}
		start := len(building.keys)
		if len(key.name) > max(int) - start || resize(&building.keys, start + len(key.name)) != nil {
			layout_submit_failed(state, "could not store the element key")
			return false
		}
		copy(building.keys[start:], key.name)
		identity.key_start, identity.key_length, identity.key_index = start, len(key.name), key.index
	}
	if match != 0 {
		previous := &completed.elements[match]
		previous.identity.matched_frame = state.frame_number
		if match == parent.identity.previous_cursor {
			parent.identity.previous_cursor = previous.next_sibling
		}
		element.id = previous.id
		identity.previous_index = match
		identity.previous_cursor = previous.first_child
	} else {
		element.id = sync.atomic_add(&next_element_id, 1) + 1
		if element.id == 0 {
			layout_submit_failed(state, "element handles exhausted")
			return false
		}
	}
	return true
}

@(private)
match_previous_child :: proc(state: ^State, parent: ^Frame_Element, identity: ^Frame_Identity, key: Element_Key) -> int {
	completed := &state.layout.completed
	cursor := parent.identity.previous_cursor
	if cursor != 0 && previous_child_matches(completed, cursor, identity, key, state.frame_number) {return cursor}
	previous_parent := &completed.elements[parent.identity.previous_index]
	for child := previous_parent.first_child; child != 0; child = completed.elements[child].next_sibling {
		if previous_child_matches(completed, child, identity, key, state.frame_number) {return child}
	}
	return 0
}

@(private)
previous_child_matches :: proc(frame: ^Element_Frame, child: int, identity: ^Frame_Identity, key: Element_Key, frame_number: u64) -> bool {
	previous := &frame.elements[child].identity
	if previous.matched_frame == frame_number {return false}
	if identity.keyed {return frame_key_matches(frame, previous, key)}
	return !previous.keyed && previous.site == identity.site
}

Clip_Rect :: struct {
    left, top, right, bottom: f32,
}

Paint_Color :: struct {
    solid: RGBA,
    gradient: u32,
}

Paint_Gradient :: struct {
    value: Gradient,
    bounds: Bounds,
}

Paint_Shadow :: struct {
    color: Paint_Color,
    offset: [2]f32,
    blur, spread: f32,
    inset: bool,
}

Paint_Rect :: struct {
    fill: Paint_Color,
}

Paint_Text :: struct {
    run: Text_Run,
    color: Paint_Color,
}

Paint_Image :: struct {
    handle: Image_Handle,
    uv: [4]f32,
}

Paint_Border :: struct {
    inset: f32,
    width: Insets,
    color: Paint_Color,
}

Paint_Data :: union {
    Paint_Rect,
    Paint_Text,
    Paint_Image,
    Paint_Shadow,
    Paint_Border,
}

Render_Command :: struct {
    bounds: Bounds,
    radii: Corner_Radius,
    clip: Clip_Rect,
    overlay: [4]f32,
    overlay_index: u32,
    data: Paint_Data,
}

Paint_Overlay_Node :: struct {
    parent: u32,
    gradient: u32,
    tint: [4]f32,
}

Render_Commands :: struct {
    commands: [dynamic]Render_Command,
    gradients: [dynamic]Paint_Gradient,
    overlay_nodes: [dynamic]Paint_Overlay_Node,
    clip_rects: [dynamic]Clip_Rect,
    overlay_stack: [dynamic]Paint_Overlay_State,
}

PAINT_OVERLAY_NONE :: [4]f32{0, 0, 0, 1}

paint_clip_rect :: proc(box: Bounds, axes: Clip_Axes,
    viewport: Clip_Rect) -> Clip_Rect {
    rect := Clip_Rect{
        left = box.x, top = box.y,
        right = box.x + box.width, bottom = box.y + box.height,
    }
    if !axes.horizontal {
        rect.left, rect.right = viewport.left, viewport.right
    }
    if !axes.vertical {
        rect.top, rect.bottom = viewport.top, viewport.bottom
    }
    return rect
}

Paint_Overlay_State :: struct {
    value: [4]f32,
    index: u32,
    end:   int,
}

Render_Command_Build :: struct {
    frame: ^Render_Commands,
    clip: Clip_Rect,
    overlay: Paint_Overlay_State,
    failed: bool,
}

paint_color :: proc(build: ^Render_Command_Build, color: Color, bounds: Bounds) -> Paint_Color {
    if !color_valid(color) {
        if !build.failed {log_error("Paint: invalid color", "frame discarded", "check gradient stops and RGBA values")}
        build.failed = true
        return {}
    }
    switch value in color {
    case RGBA:
        return {solid = value}
    case Gradient:
        if value.kind == .None {return {}}
        frame := build.frame
        if u64(len(frame.gradients)) == u64(max(u32)) {
            log_error("Paint: gradient index exceeds its representation", "frame rejected", "")
            build.failed = true
            return {}
        }
        if _, error := append(&frame.gradients, Paint_Gradient{value, bounds}); error != nil {
            log_error("Paint: could not allocate gradient paint", "frame rejected", "")
            build.failed = true
            return {}
        }
        return {gradient = u32(len(frame.gradients))}
    }
    return {}
}

paint_color_visible :: proc(color: Paint_Color) -> bool {
    return color.gradient != 0 || color.solid.a > 0
}

paint_append :: proc(build: ^Render_Command_Build, command: Render_Command) -> bool {
    frame := build.frame
    if build.failed {return false}
    resolved := command
    resolved.clip = build.clip
    resolved.overlay = build.overlay.value
    resolved.overlay_index = build.overlay.index
    if _, error := append(&frame.commands, resolved); error != nil {
        log_error("Paint: could not allocate a paint command", "frame rejected", "")
        return false
    }
    return true
}

@(private)
paint_overlay_node :: proc(build: ^Render_Command_Build, node: Paint_Overlay_Node) -> (u32, bool) {
    frame := build.frame
    if u64(len(frame.overlay_nodes)) == u64(max(u32)) {
        log_error("Paint: overlay index exceeds its representation", "frame rejected", "")
        return 0, false
    }
    if _, error := append(&frame.overlay_nodes, node); error != nil {
        log_error("Paint: could not allocate overlay paint", "frame rejected", "")
        return 0, false
    }
    return u32(len(frame.overlay_nodes)), true
}

paint_overlay_start :: proc(build: ^Render_Command_Build, color: Color, bounds: Bounds, subtree_end: int) -> bool {
    if solid, is_solid := color.(RGBA); is_solid && !color_rgba_valid(solid) {
        log_error("Paint: invalid overlay color", "frame discarded", "use linear RGBA channels from 0 to 1")
        return false
    }
    stack := &build.overlay
    if _, error := append(&build.frame.overlay_stack, stack^); error != nil {
        log_error("Paint: could not allocate an overlay scope", "frame rejected", "")
        return false
    }
    stack.end = subtree_end
    switch value in color {
    case RGBA:
        tint := color_premultiply(value)
        if stack.index == 0 {
            keep := 1 - tint.a
            stack.value.rgb = stack.value.rgb * keep + tint.rgb
            stack.value.a *= keep
            return true
        }
        node, ok := paint_overlay_node(build, {
            parent = stack.index,
            tint = tint,
        })
        if !ok { return false }
        stack.index = node
    case Gradient:
        gradient := paint_color(build, value, bounds).gradient
        if gradient == 0 { return !build.failed }
        node, ok := paint_overlay_node(build, {
            parent = stack.index,
            gradient = gradient,
        })
        if !ok { return false }
        stack.index = node
    }
    return true
}

@(private)
cover_image_uv :: proc(element: ^Frame_Element, width, height: f32,
    box: Bounds) -> [4]f32 {
    if width <= 0 || height <= 0 || box.width <= 0 || box.height <= 0 {
        return {0, 0, 1, 1}
    }
    scale := max(box.width / width, box.height / height)
    zoom := max(element.image_zoom, 1)
    crop_width := min(box.width / (scale * zoom), width)
    crop_height := min(box.height / (scale * zoom), height)
    left := clamp(element.image_focus.x, 0, 1) * (width - crop_width)
    top := clamp(element.image_focus.y, 0, 1) * (height - crop_height)
    return {left / width, top / height, (left + crop_width) / width, (top + crop_height) / height}
}

render_command :: proc(box: Bounds, radii: Corner_Radius,
    data: Paint_Data) -> Render_Command {
    return {
        bounds = box, radii = radii,
        data = data,
    }
}

emit_box_shadows :: proc(build: ^Render_Command_Build, element: ^Frame_Element, box: Bounds, inset: bool) -> bool {
    for shadow_index := len(element.shadows) - 1; shadow_index >= 0; shadow_index -= 1 {
        shadow := element.shadows[shadow_index]
        if shadow.inset != inset { continue }
        if !paint_append(build, render_command(box, element.radii,
            Paint_Shadow{
                color = paint_color(build, shadow.color, {
                    box.x + shadow.offset.x + (shadow.inset ? shadow.spread : -shadow.spread),
                    box.y + shadow.offset.y + (shadow.inset ? shadow.spread : -shadow.spread),
                    max(box.width + (shadow.inset ? -2 : 2) * shadow.spread, 0),
                    max(box.height + (shadow.inset ? -2 : 2) * shadow.spread, 0),
                }), offset = shadow.offset,
                blur = shadow.blur, spread = shadow.spread, inset = shadow.inset,
            })) {
            return false
        }
    }
    return true
}

emit_box_image :: proc(build: ^Render_Command_Build, images: ^Images, element: ^Frame_Element, box: Bounds) -> bool {
    if element.image == INVALID_IMAGE_HANDLE {
        return true
    }
    entry := image_entry(images, element.image)
    if entry == nil {
        log_error("Paint: invalid image handle", "frame rejected", "")
        return false
    }
    if entry.status != .Ready {
        return true
    }
    uv := [4]f32{0, 0, 1, 1}
    if element.image_fit == .Cover {
        uv = cover_image_uv(element, f32(entry.width), f32(entry.height), box)
    }
    return paint_append(build, render_command(box, element.radii, Paint_Image{handle = element.image, uv = uv}))
}

emit_box_commands :: proc(build: ^Render_Command_Build, images: ^Images, element: ^Frame_Element, box: Bounds) -> bool {
    if !emit_box_shadows(build, element, box, false) {
        return false
    }
    if element.color != nil && box.width > 0 && box.height > 0 {
        fill := paint_color(build, element.color, box)
        if build.failed || (paint_color_visible(fill) &&
           !paint_append(build, render_command(box, element.radii, Paint_Rect{fill = fill}))) {
            return false
        }
    }
    if !emit_box_image(build, images, element, box) {
        return false
    }
    if !emit_box_shadows(build, element, box, true) {
        return false
    }
    for ring in element.borders {
        if !paint_append(build, render_command(box, element.radii,
            Paint_Border{
                inset = ring.inset,
                width = ring.width,
                color = paint_color(build, ring.color, box),
            })) {
            return false
        }
    }
    return true
}

build_render_commands :: proc(state: ^State, frame: ^Render_Commands, viewport: Clip_Rect) -> (built: bool) {
	clear(&frame.commands)
	clear(&frame.gradients)
	clear(&frame.overlay_nodes)
	clear(&frame.overlay_stack)
	defer clear(&frame.overlay_stack)
	layout := &state.layout
	if resize(&frame.clip_rects, len(layout.clips)) != nil {return false}
	frame.clip_rects[0] = viewport
	for index in 1 ..< len(layout.clips) {
		clip := &layout.clips[index]
		next := paint_clip_rect(clip.bounds, clip.axes, viewport)
		outer := frame.clip_rects[clip.parent_index]
		frame.clip_rects[index] = {
			max(next.left, outer.left), max(next.top, outer.top),
			min(next.right, outer.right), min(next.bottom, outer.bottom),
		}
	}
	defer if !built {clear(&frame.commands)}
	build := Render_Command_Build{
		frame = frame, clip = viewport, overlay = {value = PAINT_OVERLAY_NONE},
	}
	for index, order_index in layout.order {
		for len(frame.overlay_stack) != 0 && order_index >= build.overlay.end {
			build.overlay = pop(&frame.overlay_stack)
		}
		element := &layout.completed.elements[index]
		build.clip = frame.clip_rects[element.parent_clip]
		bounds := frame_element_bounds(element)
		if element.overlay_color != nil &&
		   !paint_overlay_start(&build, element.overlay_color, bounds, element.subtree_end) {return false}
		if !emit_box_commands(&build, &state.images, element, bounds) {return false}
		if text := element.text; text != nil {
			color := paint_color(&build, text.config.color, bounds)
			y := bounds.y
			for run in text.lines {
				height := text_line_height(text, run)
				x := bounds.x
				switch text.config.alignment {
				case .Left:
				case .Center: x += (bounds.width - run.width) / 2
				case .Right: x += bounds.width - run.width
				}
				if len(run.glyphs) != 0 && paint_color_visible(color) &&
				   !paint_append(&build, render_command(
						{x, y + (height - run.height) / 2, run.width, run.height}, {},
						Paint_Text{run = run, color = color},
					)) {return false}
				y += height
			}
		}

	}
	return !build.failed
}
