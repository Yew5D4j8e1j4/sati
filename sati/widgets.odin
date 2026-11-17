#+feature using-stmt
package sati

// Widgets ---------------------------------------------------------------------
//
// Every interactive control lives in this file: buttons and the scrollbars that
// belong to clip containers. A button is a scoped box with input and focus
// attached, so the caller declares its children. Both controls read the same
// per-context tables and allocate nothing after initialization.

import CLAY "../clay"
import SDL "vendor:sdl3"

// Button ----------------------------------------------------------------------

Activation_Phase :: enum u8 {
	Release, // activate when the pointer or key goes up
	Press,   // activate as soon as it goes down
}

// The box supplies layout and paint; these four fields supply behavior only.
// Zero-alpha feedback colours are a positive "no change" value, not a state to
// branch around at the call site.
Button_Config :: struct {
	using box:   Box_Config,
	hover_color: CLAY.Color,
	held_color:  CLAY.Color,
	focus_color: CLAY.Color,
	activate_on: Activation_Phase,
}

// The state the frame was routed with. Read it inside the button's block; the
// box closes at the end of that block.
Button :: struct {
	hovered:   bool,
	held:      bool,
	focused:   bool,
	activated: bool,
	owner:     ^Context, // used only by the deferred close
}

@(private)
Button_Entry :: struct {
	id:    CLAY.ElementId,
	phase: Activation_Phase,
}

// All button-owned state in one table. Input routing reads the previous frame's
// entries; layout writes the next frame's entries. The two phases touch disjoint
// fields so neither has to clear the other's work.
@(private)
Buttons :: struct {
	entries:          [MAX_FOCUSABLES]Button_Entry,
	count:            u32,
	key_owner:        CLAY.ElementId,
	key_code:         SDL.Scancode,
	key_actions:      [MAX_INPUT_EVENTS]CLAY.ElementId,
	key_action_count: u32,
}

@(private)
button_begin_frame :: proc(using ui: ^State) {
	assert(buttons.count <= MAX_FOCUSABLES)
	buttons.count = 0
	assert(buttons.count == 0)
}

// The result is known before the box opens, because input runs before layout.
// Odin has no block callbacks, so deferred_out provides the same scope as box:
//
//   {
//       pressed := sati.button(CLAY.ID("save"), config)
//       sati.text("Save", text_config)
//       if pressed.activated { save() }
//   }
@(deferred_out = button_end)
button :: proc(id: CLAY.ElementId, config: Button_Config,
	ui: ^Context = nil) -> Button {
	state := get_state(ui)
	assert(state != nil)
	assert(state.in_frame)
	assert(id.id != 0, "button: a stable, non-empty id is required")
	assert(state.buttons.count < MAX_FOCUSABLES, "button: too many buttons in one frame")

	state.buttons.entries[state.buttons.count] = {id, config.activate_on}
	state.buttons.count += 1
	assert(state.buttons.count <= MAX_FOCUSABLES)
	focus_register(state, id)

	hovered := state.focus.hovered.id == id.id
	focused := state.focus.id.id == id.id
	held := false
	if pointer_held(state, id) {
		held = true
	} else {
		if state.buttons.key_owner.id == id.id {
			held = focused
		}
	}

	activated := false
	assert(state.buttons.key_action_count <= MAX_INPUT_EVENTS)
	for index in 0 ..< state.buttons.key_action_count {
		if state.buttons.key_actions[index].id == id.id {
			activated = true
			break
		}
	}
	if !activated {
		if config.activate_on == .Press {
			activated = pointer_pressed(state, id)
		} else {
			activated = pointer_clicked(state, id)
		}
	}

	style := config.box
	if style.borders.count == 0 {
		style.borders = borders({width = border_width_all(1), color = {}})
	}
	if hovered {
		if config.hover_color[3] > 0 {
			style.backgroundColor = config.hover_color
		}
	}
	if held {
		if config.held_color[3] > 0 {
			style.backgroundColor = config.held_color
		}
	}
	if focused {
		if config.focus_color[3] > 0 {
			style.borders.items[0].color = config.focus_color
		}
	}

	_ = box_begin(state.owner, style, id)
	assert(state.ui_box_depth > 0)
	return {
		hovered = hovered,
		held = held,
		focused = focused,
		activated = activated,
		owner = state.owner,
	}
}

@(private)
button_end :: proc(button: Button) {
	assert(button.owner != nil)
	box_end(button.owner)
}


// Keyboard edges --------------------------------------------------------------

@(private)
button_key_activate :: proc(using ui: ^State, id: CLAY.ElementId) {
	assert(id.id != 0)
	assert(buttons.key_action_count < MAX_INPUT_EVENTS)
	buttons.key_actions[buttons.key_action_count] = id
	buttons.key_action_count += 1
	assert(buttons.key_action_count <= MAX_INPUT_EVENTS)
}

// Runs during input routing against the table the previous layout registered.
// Space and Return belong to the focused button; Tab only moves focus. All
// control flow stays in this proc; the only helper below is a pure array scan.
@(private)
button_route_key :: proc(using ui: ^State, event: ^Input_Event) -> bool {
	assert(event != nil)
	assert(buttons.count <= MAX_FOCUSABLES)
	if (event.mods & TAB_SHORTCUT_MODS) != SDL.KMOD_NONE {
		if event.kind == .Key_Up {
			if buttons.key_code == event.scancode {
				buttons.key_owner = {}
			}
		}
		return false
	}
	if event.scancode != .SPACE {
		if event.scancode != .RETURN {
			return false
		}
	}
	for index in 0 ..< buttons.count {
		entry := buttons.entries[index]
		if entry.id.id != focus.id.id {
			continue
		}
		if event.kind == .Key_Down {
			if event.repeat {
				return true
			}
			if buttons.key_owner.id == 0 {
				buttons.key_owner = entry.id
				buttons.key_code = event.scancode
				if entry.phase == .Press {
					button_key_activate(ui, entry.id)
				}
			}
		} else {
			if buttons.key_code == event.scancode {
				if buttons.key_owner.id == entry.id.id {
					if entry.phase == .Release {
						button_key_activate(ui, entry.id)
					}
				}
				buttons.key_owner = {}
			}
		}
		return true
	}
	if event.kind == .Key_Up {
		if buttons.key_code == event.scancode {
			buttons.key_owner = {}
		}
	}
	return false
}

// Scrollbar -------------------------------------------------------------------

Scrollbar_Style :: struct {
	width:     f32,
	inset:     f32,
	thumb_min: f32,
	track:     CLAY.Color,
	thumb:     CLAY.Color,
}

// Six-unit bars leave most of a narrow sidebar for text; a 24-unit minimum
// prevents a long list's thumb from collapsing to a barely visible speck.
scrollbar :: proc(track, thumb: CLAY.Color) -> Scrollbar_Style {
	return {width = 6, inset = 4, thumb_min = 24, track = track, thumb = thumb}
}

// The visible fraction gives thumb length; the scrolled fraction gives travel.
// Negative Clay offsets become positive progress. No overflow means no bar.
scrollbar_geometry :: proc(
	viewport, content, offset, track_length, thumb_min: f32,
) -> (start, length: f32, visible: bool) {
	assert(viewport >= 0)
	assert(content >= 0)
	assert(track_length >= 0)
	assert(thumb_min >= 0)
	if viewport <= 0 {
		return 0, 0, false
	}
	if content <= viewport {
		return 0, 0, false
	}
	if track_length <= 0 {
		return 0, 0, false
	}
	length = min(track_length, max(thumb_min, track_length * viewport / content))
	assert(length > 0)
	progress := clamp(-offset / (content - viewport), 0, 1)
	assert(progress >= 0)
	assert(progress <= 1)
	start = progress * (track_length - length)
	return start, length, true
}

Scrollbar_Layout :: struct {
	track:   CLAY.BoundingBox,
	thumb:   CLAY.BoundingBox,
	extent:  f32,
	travel:  f32,
	visible: bool,
}

@(private)
Scrollbar_Drag :: struct {
	id:            CLAY.ElementId,
	axis:          u32,
	grab_fraction: f32,
}

// Paint and hit testing share this geometry, so the thumb that is drawn is the
// thumb that can be grabbed, including its minimum length and the space kept
// free for the other axis.
@(private)
scrollbar_layout :: proc(using ui: ^State, index: u32, axis: u32) -> Scrollbar_Layout {
	assert(index > 0)
	assert(index < ui_clip_count)
	assert(axis < 2)
	assert(ui_clip_count <= UI_CLIP_CAPACITY)
	clip := &ui_clips[index]
	bar := clip.bar
	assert(bar.width >= 0)
	if bar.width == 0 {
		return {}
	}
	assert(bar.inset >= 0)
	assert(bar.thumb_min > 0)
	scroll_data := CLAY.GetScrollContainerData(clip.id)
	element := CLAY.GetElementData(clip.id)
	if !scroll_data.found {
		return {}
	}
	if !element.found {
		return {}
	}
	overflow := [2]bool{
		clip.config.horizontal &&
			scroll_data.contentDimensions.width > scroll_data.scrollContainerDimensions.width,
		clip.config.vertical &&
			scroll_data.contentDimensions.height > scroll_data.scrollContainerDimensions.height,
	}
	if !overflow[axis] {
		return {}
	}
	bounds := element.boundingBox
	viewport := axis == 1 ? scroll_data.scrollContainerDimensions.height :
	                       scroll_data.scrollContainerDimensions.width
	content := axis == 1 ? scroll_data.contentDimensions.height :
	                      scroll_data.contentDimensions.width
	cross_bar := overflow[1 - axis] ? bar.width + bar.inset : 0
	track_length := max(viewport - 2 * bar.inset - cross_bar, 0)
	start, length, visible := scrollbar_geometry(
		viewport, content, scroll_data.scrollPosition[axis], track_length, bar.thumb_min,
	)
	if !visible {
		return {}
	}
	assert(length > 0)
	track := CLAY.BoundingBox{
		bounds.x + bar.inset, bounds.y + bounds.height - bar.inset - bar.width,
		track_length, bar.width,
	}
	if axis == 1 {
		track = {
			bounds.x + bounds.width - bar.inset - bar.width, bounds.y + bar.inset,
			bar.width, track_length,
		}
	}
	thumb := track
	if axis == 1 {
		thumb.y += start
		thumb.height = length
	} else {
		thumb.x += start
		thumb.width = length
	}
	return {track, thumb, content - viewport, track_length - length, true}
}

@(private)
scrollbar_clip_index :: proc(using ui: ^State, container_id: CLAY.ElementId) -> u32 {
	assert(ui_clip_count <= UI_CLIP_CAPACITY)
	for index: u32 = 1; index < ui_clip_count; index += 1 {
		if ui_clips[index].id.id == container_id.id {
			return index
		}
	}
	return 0
}

@(private)
scrollbar_pointer_down :: proc(using ui: ^State, position: CLAY.Vector2) -> bool {
	pointer_over := CLAY.GetPointerOverIds()
	assert(pointer_over.length >= 0)
	for hit_index := int(pointer_over.length) - 1; hit_index >= 0; hit_index -= 1 {
		index := scrollbar_clip_index(ui, pointer_over.internalArray[hit_index])
		if index == 0 {
			continue
		}
		if !ui_clip_contains(ui, index, position) {
			continue
		}
		for axis: u32 = 0; axis < 2; axis += 1 {
			layout := scrollbar_layout(ui, index, axis)
			if !layout.visible {
				continue
			}
			if !ui_clip_point_inside(
				layout.thumb, {horizontal = true, vertical = true}, {}, position,
			) {
				continue
			}
			start := axis == 1 ? layout.thumb.y : layout.thumb.x
			length := axis == 1 ? layout.thumb.height : layout.thumb.width
			assert(length > 0)
			scrollbar_drag = {
				ui_clips[index].id, axis, (position[axis] - start) / length,
			}
			pointer_gesture.owner = {}
			pointer_gesture.last_clicked = {}
			return true
		}
	}
	return false
}

// Capture is by stable container id, never by a frame-local clip index or a
// retained Clay pointer. Re-querying handles a resize while the thumb is held.
@(private)
scrollbar_pointer_move :: proc(using ui: ^State, position: CLAY.Vector2) {
	if scrollbar_drag.id.id == 0 {
		return
	}
	assert(scrollbar_drag.axis < 2)
	index := scrollbar_clip_index(ui, scrollbar_drag.id)
	if index == 0 {
		scrollbar_drag = {}
		return
	}
	axis := scrollbar_drag.axis
	layout := scrollbar_layout(ui, index, axis)
	if !layout.visible {
		scrollbar_drag = {}
		return
	}
	scroll_data := CLAY.GetScrollContainerData(scrollbar_drag.id)
	assert(scroll_data.found)
	start := axis == 1 ? layout.track.y : layout.track.x
	length := axis == 1 ? layout.thumb.height : layout.thumb.width
	if layout.travel > 0 {
		assert(length > 0)
		progress := clamp(
			(position[axis] - start - scrollbar_drag.grab_fraction * length) / layout.travel,
			0, 1,
		)
		assert(progress >= 0)
		assert(progress <= 1)
		scroll_data.scrollPosition[axis] = -progress * layout.extent
	}
}
