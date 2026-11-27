package sati

import CLAY "../clay"
import "core:math"

// Context-wide widget metrics. Raw box/text primitives never consult these.
Widget_Settings :: struct {
	spacing, padding: u16,
	control_height, button_width, row_height, tab_width: f32,
	corner_radius, border_width, focus_width, icon_size: f32,
	scrollbar_width, thumb_size, slider_length, viewport_height: f32,
	font_size: u16,
	motion: Motion,
}

WIDGETS_DEFAULT :: Widget_Settings{
	spacing = 8, padding = 8, control_height = 44, button_width = 160,
	row_height = 32, tab_width = 104, corner_radius = 8,
	border_width = 1, focus_width = 2, icon_size = 18,
	scrollbar_width = 14, thumb_size = 16, slider_length = 200,
	viewport_height = 240, font_size = 18, motion = SNAPPY,
}

Widgets_Config :: struct {
	spacing, padding: Maybe(u16),
	control_height, button_width, row_height, tab_width: Maybe(f32),
	corner_radius, border_width, focus_width, icon_size: Maybe(f32),
	scrollbar_width, thumb_size, slider_length, viewport_height: Maybe(f32),
	font_size: Maybe(u16),
	motion: Maybe(Motion),
}

// Patch only supplied settings; explicit zero and INSTANT are preserved.
widgets_set :: proc(config: Widgets_Config, ui: ^Context = nil) {
	settings := &get_state(ui).widgets
	settings.spacing = config.spacing.? or_else settings.spacing
	settings.padding = config.padding.? or_else settings.padding
	settings.control_height = config.control_height.? or_else settings.control_height
	settings.button_width = config.button_width.? or_else settings.button_width
	settings.row_height = config.row_height.? or_else settings.row_height
	settings.tab_width = config.tab_width.? or_else settings.tab_width
	settings.corner_radius = config.corner_radius.? or_else settings.corner_radius
	settings.border_width = config.border_width.? or_else settings.border_width
	settings.focus_width = config.focus_width.? or_else settings.focus_width
	settings.icon_size = config.icon_size.? or_else settings.icon_size
	settings.scrollbar_width = config.scrollbar_width.? or_else settings.scrollbar_width
	settings.thumb_size = config.thumb_size.? or_else settings.thumb_size
	settings.slider_length = config.slider_length.? or_else settings.slider_length
	settings.viewport_height = config.viewport_height.? or_else settings.viewport_height
	settings.font_size = config.font_size.? or_else settings.font_size
	settings.motion = config.motion.? or_else settings.motion
	assert(settings.control_height > 0 && settings.button_width >= 0 && settings.row_height > 0 &&
		settings.tab_width > 0 && settings.corner_radius >= 0 && settings.border_width >= 0 &&
		settings.focus_width >= 0 && settings.icon_size >= 0 && settings.scrollbar_width > 0 &&
		settings.thumb_size > 0 && settings.slider_length > 0 && settings.viewport_height > 0 &&
		settings.font_size > 0)
}

widgets_get :: proc(ui: ^Context = nil) -> Widget_Settings {
	return get_state(ui).widgets
}

@(private)
widget_text :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	style := config
	if style.font_size == 0 {style.font_size = widgets_get(ui).font_size}
	text(value, style, ui)
}

// Unset size, alignment, radius, motion, and colors use the button defaults.
Button_Config :: struct {
	using box:          Box_Config,
	color_hovered:     Color,
	color_pressed:     Color,
	color_focused:     Color, // Optional focus fill override; nil leaves the fill alone.
	color_focus_border: Color, // Nil uses the theme. Transparent disables the ring.
	motion:            Maybe(Motion),
	activate_on:       Activation_Trigger,
	click_count:       u8, // Mouse clicks per activation; 0 defaults to 1. Keyboard is unchanged.
	disabled:          bool,
	icon:              Image_Handle, // Foreground icon, separate from the box's background image.
	icon_size:         f32, // Square size in layout units; 0 defaults to 18.
	pointer_only:      bool, // Composite widgets use one keyboard stop for their children.
}

// Compatibility template: actual defaults resolve from the current context.
button_config_default: Button_Config

button :: proc {
	button_with_content,
	button_with_label,
}

@(private)
button_with_label :: proc(
	label: string,
	config: Button_Config = button_config_default,
	id: ID = {},
	ui: ^Context = nil,
	label_style: Text_Config = {},
) -> bool {
	element := open_button(config, id, ui)
	defer box_close(ui)
	button_icon(config, ui)
	if len(label) > 0 {widget_text(label, label_style, ui)}
	return activated(element, ui)
}

@(private, deferred_out = box_close)
button_with_content :: proc(
	config: Button_Config = button_config_default,
	id: ID = {},
	ui: ^Context = nil,
) -> ^Context {
	open_button(config, id, ui)
	button_icon(config, ui)
	return get_state(ui).owner
}

@(private)
button_icon :: proc(config: Button_Config, ui: ^Context) {
	if config.icon == INVALID_IMAGE_HANDLE {return}
	size := config.icon_size > 0 ? config.icon_size : widgets_get(ui).icon_size
	{box({width = size, height = size, image = config.icon}, ui = ui)}
}

// Draw themed text without registering a focus or pointer target.
label :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	widget_text(value, config, ui)
}

@(private)
open_button :: proc(config: Button_Config, id: ID, ui: ^Context) -> CLAY.ElementId {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(id)

	theme := theme_get(ui)
	focused := !config.disabled && keyboard_focused(element, ui)
	target := config.color != nil ? config.color : Color(theme.color_surface)
	if focused && config.color_focused != nil {target = config.color_focused}
	pressed := !config.disabled &&
		(pointer_held(element, ui) || keyboard_activation_held(&state.interaction.focus, {element.id}))
	if pressed {
		target = config.color_pressed != nil ? config.color_pressed : Color(theme.color_pressed)
	}

	settings := widgets_get(ui)
	style := button_box_config(config.box, settings)
	if config.icon != INVALID_IMAGE_HANDLE && style.child_gap == nil {
		style.child_gap = settings.spacing
	}
	if config.disabled {
		// The tint covers the background image, icon, and label alike.
		tint := theme.color_background
		tint.a = 160
		style.overlay_color = tint
	}
	if focused {
		color := config.color_focus_border != nil ? config.color_focus_border : Color(theme.color_focus_border)
		if solid, ok := color.(Solid_Color); !ok || solid.a > 0 {
			style.border = button_focus_border(style.border, color, settings.focus_width)
		}
	}
	motion := config.motion.? or_else settings.motion
	if motion == INSTANT {
		style.color = target
	} else {
		style.color = animate(target, motion, id = element, ui = ui)
	}
	// Hover is an immediate override, never an animation target. Leaving it
	// reveals the underlying fill without animating away from the hover color.
	if !config.disabled && !pressed && !(focused && config.color_focused != nil) &&
	   pointer_hovered(element, ui) {
		style.color = config.color_hovered != nil ? config.color_hovered : Color(theme.color_hovered)
	}

	configure_box(state, style)
	activation := Activation_Policy{trigger = config.activate_on, click_count = config.click_count}
	focus_register(&state.interaction, {element.id}, state.layout.ui_clip_current_index,
		activation, pointer_only = config.pointer_only, disabled = config.disabled)
	return element
}

@(private)
button_box_config :: proc(box: Box_Config, settings := WIDGETS_DEFAULT) -> Box_Config {
	style := box
	if style.width == nil {style.width = settings.button_width}
	if style.height == nil {style.height = settings.control_height}
	if style.child_alignment.x == nil {style.child_alignment.x = .Center}
	if style.child_alignment.y == nil {style.child_alignment.y = .Center}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.padding == nil {style.padding = int(settings.padding)}
	if style.child_gap == nil {style.child_gap = settings.spacing}
	return style
}

Toggle_Config :: struct {
	disabled: bool,
	motion: Maybe(Motion),
	color: Color, // Checked color; nil uses the theme accent.
	label_style: Text_Config,
}

// Returns true when changed. The whole row is one keyboard/pointer target.
checkbox :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	return choice_widget(label, checked, config, false, id, ui)
}

toggle :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	return choice_widget(label, checked, config, true, id, ui)
}

@(private)
choice_widget :: proc(label: string, checked: ^bool, config: Toggle_Config, switch_style: bool, id: ID, ui: ^Context) -> bool {
	assert(checked != nil)
	settings := widgets_get(ui)
	size := settings.icon_size + 6
	row := Button_Config{
		width = fit(), height = max(settings.control_height, size), child_gap = settings.spacing, padding = 0,
		child_alignment = {y = .Center}, disabled = config.disabled,
		color = Solid_Color{}, color_hovered = Solid_Color{}, color_pressed = Solid_Color{},
		color_focus_border = Solid_Color{}, motion = INSTANT,
	}
	element := open_button(row, id, ui)
	defer box_close(ui)
	changed := activated(element, ui)
	if changed {checked^ = !checked^}

	state := get_state(ui)
	theme := theme_get(ui)
	motion := config.motion.? or_else settings.motion
	on := animate(checked^, motion, id = element, ui = ui)
	held := !config.disabled && (pointer_held(element, ui) ||
		keyboard_activation_held(&state.interaction.focus, {element.id}))
	knob := animate(held ? size + 8 : size, motion, id = element, ui = ui)
	off := !config.disabled && pointer_hovered(element, ui) ? theme.color_hovered : theme.color_surface
	color := config.color != nil ? config.color : Color(theme.color_accent)
	track := Box_Config{
		width = switch_style ? size * 2 + 8 : size, height = switch_style ? size + 6 : size, padding = 3,
		child_alignment = {x = switch_style ? CLAY.LayoutAlignmentX.Left : CLAY.LayoutAlignmentX.Center, y = .Center},
		corner_radius = switch_style ? (size + 6) / 2 : settings.corner_radius,
		color = checked^ ? color : Color(off),
		border = Border{width = settings.border_width, color = theme.color_border},
	}
	if !config.disabled && keyboard_focused(element, ui) {
		track.border = button_focus_border(track.border, theme.color_focus_border, settings.focus_width)
	}
	{
		box(track, ui = ui)
		if switch_style {
			// An animated spacer moves the knob without moving the hit target.
			{box({width = clamp(on, 0, 1) * max(size * 2 + 2 - knob, 0), height = size}, ui = ui)}
			{
				box({
					width = knob, height = size, corner_radius = size / 2,
					color = theme.color_text,
					shadow = Shadow{color = {0, 0, 0, 110}, offset = {0, 2}, blur = 6},
				}, ui = ui)
			}
		} else if checked^ {
			text("✓", {color = theme.color_background, font_size = 18}, ui)
		}
	}
	if len(label) > 0 {widget_text(label, config.label_style, ui)}
	return changed
}

Tabs_Config :: struct {
	using box: Box_Config,
	item_width, item_height: f32, // 0 uses 104 x 36.
	disabled: bool,
	motion: Maybe(Motion),
	label_style: Text_Config,
	color_selected: Color,
}

// One Tab stop. Left/Right wrap; Home/End select the first/last tab.
tabs :: proc(labels: []string, selected: ^int, config: Tabs_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	assert(selected != nil)
	settings := widgets_get(ui)
	before := selected^
	selected^ = len(labels) == 0 ? -1 : clamp(selected^, 0, len(labels) - 1)
	style := config.box
	style.layout_direction = .TopToBottom
	if style.child_gap == nil {style.child_gap = settings.spacing}
	box(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index, disabled = config.disabled || len(labels) == 0)
	if !config.disabled && len(labels) > 0 {
		if key_pressed(.Left, root, ui) {selected^ = (selected^ + len(labels) - 1) % len(labels)}
		if key_pressed(.Right, root, ui) {selected^ = (selected^ + 1) % len(labels)}
		if key_pressed(.Home, root, ui) {selected^ = 0}
		if key_pressed(.End, root, ui) {selected^ = len(labels) - 1}
		for _, index in labels {
			if activated(id_child(root, "tab", u32(index), ui), ui) {
				selected^ = index
				focus_set(root, visible = false, ui = ui)
			}
		}
	}
	theme := theme_get(ui)
	width := config.item_width > 0 ? config.item_width : settings.tab_width
	height := config.item_height > 0 ? config.item_height : settings.control_height
	{
		box({layout_direction = .LeftToRight}, ui = ui)
		for label, index in labels {
			button_config := Button_Config{
				width = width, height = height, pointer_only = true, disabled = config.disabled,
				color = index == selected^ ? Color(theme.color_surface) : Color(Solid_Color{}),
				motion = config.motion,
			}
			if index == selected^ && keyboard_focused(root, ui) && !config.disabled {
				button_config.border = Border{width = settings.focus_width, color = theme.color_focus_border}
			}
			button(label, button_config, id_child(root, "tab", u32(index), ui), ui, config.label_style)
		}
	}
	if selected^ >= 0 {
		box({layout_direction = .LeftToRight}, ui = ui)
		x := animate(f32(selected^) * width, config.motion.? or_else settings.motion, id = root, ui = ui)
		{box({width = max(x, 0), height = 3}, ui = ui)}
		color := config.color_selected != nil ? config.color_selected : Color(theme.color_accent)
		if config.disabled {color = theme.color_border}
		{box({width = width, height = 3, color = color, corner_radius = 2}, ui = ui)}
	}
	return selected^ != before
}

Axis :: enum { Horizontal, Vertical }

Slider_Config :: struct {
	using box: Box_Config,
	min, max, step: Maybe(f32), // Defaults: 0..1, step = 1% of range.
	axis: Axis,
	disabled: bool,
	color_track, color_fill, color_thumb: Color,
}

@(private)
slider_value :: proc(value, low, high, step: f32) -> f32 {
	// Endpoints remain reachable when the step does not divide the range.
	if value <= low {return low}
	if value >= high {return high}
	result := clamp(value, low, high)
	if step > 0 {result = clamp(low + math.round((result - low) / step) * step, low, high)}
	return result
}

// Click or drag the track. Arrows step; Page keys move ten steps; Home/End jump.
slider :: proc(value: ^f32, config: Slider_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	assert(value != nil)
	settings := widgets_get(ui)
	thumb_size := settings.thumb_size
	inset := thumb_size / 2 + 4
	low, high := config.min.? or_else 0, config.max.? or_else 1
	assert(high >= low && !math.is_inf(low) && !math.is_inf(high))
	step := config.step.? or_else ((high - low) / 100)
	assert(step >= 0)
	before := value^
	value^ = slider_value(value^, low, high, step)
	style := config.box
	vertical := config.axis == .Vertical
	if style.width == nil {style.width = vertical ? settings.control_height : settings.slider_length}
	if style.height == nil {style.height = vertical ? settings.slider_length : settings.control_height}
	style.padding = 4
	style.child_gap = 0
	style.child_alignment = {x = .Center, y = .Center}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	button_config := Button_Config{box = style, disabled = config.disabled, activate_on = .Press,
		color = Solid_Color{}, color_hovered = Solid_Color{}, color_pressed = Solid_Color{}, motion = INSTANT}
	root := open_button(button_config, id, ui)
	defer box_close(ui)
	geometry, found := bounds_get(root, ui)
	length := vertical ? geometry.height : geometry.width
	if !config.disabled {
		if found && (pointer_pressed(root, ui = ui) || pointer_held(root, ui) ||
			pointer_drag_delta(root, ui) != [2]f32{}) && length > inset * 2 {
			position := pointer_position(ui)
			t := ((vertical ? position.y - geometry.y : position.x - geometry.x) - inset) / (length - inset * 2)
			if vertical {t = 1 - t}
			value^ = slider_value(low + clamp(t, 0, 1) * (high - low), low, high, step)
		}
		direction := f32(0)
		if key_pressed(.Left, root, ui) || key_pressed(.Down, root, ui) {direction -= 1}
		if key_pressed(.Right, root, ui) || key_pressed(.Up, root, ui) {direction += 1}
		if key_pressed(.Page_Down, root, ui) {direction -= 10}
		if key_pressed(.Page_Up, root, ui) {direction += 10}
		value^ = slider_value(value^ + direction * (step > 0 ? step : (high - low) / 100), low, high, step)
		if key_pressed(.Home, root, ui) {value^ = low}
		if key_pressed(.End, root, ui) {value^ = high}
	}
	theme := theme_get(ui)
	t := high > low ? (value^ - low) / (high - low) : 0
	// The filled segment is layout-driven; the thumb remains a real child.
	track := config.color_track != nil ? config.color_track : Color(theme.color_surface)
	fill := config.color_fill != nil ? config.color_fill : Color(theme.color_accent)
	thumb := config.color_thumb != nil ? config.color_thumb : Color(theme.color_text)
	available := max((found ? length : settings.slider_length) - inset * 2, 0)
	{
		segment := Box_Config{color = vertical ? track : fill, corner_radius = 3}
		portion := vertical ? 1 - t : t
		segment.width = vertical ? Sizing_Axis(6) : Sizing_Axis(available * portion)
		segment.height = vertical ? Sizing_Axis(available * portion) : Sizing_Axis(6)
		box(segment, ui = ui)
	}
	{box({width = thumb_size, height = thumb_size, corner_radius = thumb_size / 2, color = thumb}, ui = ui)}
	{
		segment := Box_Config{color = vertical ? fill : track, corner_radius = 3}
		segment.width = vertical ? Sizing_Axis(6) : Sizing_Axis(grow())
		segment.height = vertical ? Sizing_Axis(grow()) : Sizing_Axis(6)
		box(segment, ui = ui)
	}
	return value^ != before
}

Scrollbar_Config :: struct {
	using box: Box_Config,
	axis: Axis, // Horizontal by default.
	disabled: bool,
	pointer_only: bool,
	min_thumb: f32, // 0 defaults to 24 logical units.
}

// Positive offset, clamped to content - viewport. Track clicks page;
// thumb drags preserve the pointer's grab position. No overflow disables the bar.
scrollbar :: proc(offset: ^f32, viewport, content: f32, config: Scrollbar_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	assert(offset != nil && viewport >= 0 && content >= 0)
	settings := widgets_get(ui)
	before := offset^
	limit := max(content - viewport, 0)
	offset^ = clamp(offset^, 0, limit)
	vertical := config.axis == .Vertical
	style := config.box
	if style.width == nil {style.width = vertical ? settings.scrollbar_width : settings.slider_length}
	if style.height == nil {style.height = vertical ? settings.slider_length : settings.scrollbar_width}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	style.child_alignment = {x = .Center, y = .Center}
	style.padding = 0
	style.child_gap = 0
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	theme := theme_get(ui)
	if style.color == nil {style.color = theme.color_surface}
	disabled := config.disabled || limit <= 0 || viewport <= 0
	root := open_button({
		box = style, disabled = disabled, pointer_only = config.pointer_only,
		color_hovered = style.color, color_pressed = style.color, motion = INSTANT,
		activate_on = .Press,
	}, id, ui)
	defer box_close(ui)
	bounds, found := bounds_get(root, ui)
	length := vertical ? bounds.height : bounds.width
	if !found {length = settings.slider_length}
	thumb := content > 0 ? length * min(viewport / content, 1) : length
	thumb = clamp(thumb, min(config.min_thumb > 0 ? config.min_thumb : settings.thumb_size * 1.5, length), length)
	travel := max(length - thumb, 0)
	if !disabled {
		if pointer_pressed(root, ui = ui) && travel > 0 {
			position := pointer_position(ui)
			cursor := vertical ? position.y - bounds.y : position.x - bounds.x
			start := offset^ / limit * travel
			if cursor < start {offset^ -= viewport}
			if cursor > start + thumb {offset^ += viewport}
		}
		delta := pointer_drag_delta(root, ui)
		if travel > 0 {offset^ += (vertical ? delta.y : delta.x) * limit / travel}
		if key_pressed(.Left, root, ui) || key_pressed(.Up, root, ui) {offset^ -= 32}
		if key_pressed(.Right, root, ui) || key_pressed(.Down, root, ui) {offset^ += 32}
		if key_pressed(.Page_Up, root, ui) {offset^ -= viewport}
		if key_pressed(.Page_Down, root, ui) {offset^ += viewport}
		if key_pressed(.Home, root, ui) {offset^ = 0}
		if key_pressed(.End, root, ui) {offset^ = limit}
		offset^ = clamp(offset^, 0, limit)
	}
	start := limit > 0 ? offset^ / limit * travel : 0
	{
		spacer := Box_Config{}
		spacer.width = vertical ? Sizing_Axis(1) : Sizing_Axis(start)
		spacer.height = vertical ? Sizing_Axis(start) : Sizing_Axis(1)
		box(spacer, ui = ui)
	}
	{
		color := !disabled && pointer_held(root, ui) ? theme.color_accent : theme.color_border
		handle := Box_Config{color = color, corner_radius = 7}
		handle.width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(thumb)
		handle.height = vertical ? Sizing_Axis(thumb) : Sizing_Axis(grow())
		box(handle, ui = ui)
	}
	return offset^ != before
}

Scroll_Config :: struct {
	using box: Box_Config,
	horizontal: bool,
	vertical: Maybe(bool), // Defaults to true.
	bars: Maybe(bool), // Defaults to true.
	scrollbar_tab_stop: Maybe(bool), // Defaults to true.
}

// Scope-based container: children are clipped and wheel-scrollable.
// Matching scrollbars and their interaction are owned by the widget.
@(deferred_in = scroll_area_end)
scroll_area :: proc(config: Scroll_Config = {}, id: ID = {}, ui: ^Context = nil) -> ^Context {
	settings := widgets_get(ui)
	style := config.box
	if style.width == nil {style.width = grow()}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	style.child_gap = settings.spacing
	box_open(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	box_open({width = grow(), height = grow(), child_gap = settings.spacing}, ui = ui)
	viewport_id := id_child(root, "viewport", ui = ui)
	box_open({
		width = grow(), height = grow(), child_gap = config.child_gap,
		layout_direction = config.layout_direction.? or_else CLAY.LayoutDirection.TopToBottom,
		clip = {
			horizontal = config.horizontal,
			vertical = config.vertical.? or_else true,
			childOffset = scroll_offset(viewport_id, ui),
		},
	}, viewport_id, ui)
	return state.owner
}

@(private)
scroll_area_end :: proc(config: Scroll_Config, _: ID, ui: ^Context) {
	settings := widgets_get(ui)
	state := get_state(ui)
	viewport_id := resolve_element_id(state, {})
	info := scroll_get(viewport_id, ui)
	box_close(ui) // viewport
	bars := config.bars.? or_else true
	pointer_only := !(config.scrollbar_tab_stop.? or_else true)
	offset := info.offset
	if bars && (config.vertical.? or_else true) {
		scrollbar(&offset.y, info.viewport.y, info.content.y, {
			width = settings.scrollbar_width, height = grow(), axis = .Vertical, pointer_only = pointer_only,
		}, id_child(viewport_id, "vertical-bar", ui = ui), ui)
	}
	box_close(ui) // body
	if bars && config.horizontal {
		scrollbar(&offset.x, info.viewport.x, info.content.x, {
			width = grow(), height = settings.scrollbar_width, pointer_only = pointer_only,
		}, id_child(viewport_id, "horizontal-bar", ui = ui), ui)
	}
	scroll_set(offset, viewport_id, ui)
	box_close(ui) // outer
}

List_Config :: struct {
	using box: Box_Config,
	row_height: f32, // Fixed rows; 0 defaults to 32.
	disabled: bool,
	label_style: Text_Config,
	color_selected: Color,
}

List_Result :: struct {
	changed: bool,
	activated: bool, // Enter/Space on the list or a double-click on a row.
	first, last: int, // Built row range, [first, last).
}

// Label callbacks are synchronous; returned strings need only live this frame.
List_Label_Proc :: #type proc(index: int, data: rawptr) -> string

// Ordinary list builds every row. Prefer vlist for large data sets.
list :: proc(labels: []string, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	labels := labels
	return list_widget(len(labels), selected, list_string_label, &labels, config, false, id, ui)
}

vlist :: proc{vlist_strings, vlist_generated}

@(private)
vlist_strings :: proc(labels: []string, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	labels := labels
	return list_widget(len(labels), selected, list_string_label, &labels, config, true, id, ui)
}

// Only visible rows plus one overscan row per edge invoke the callback.
@(private)
vlist_generated :: proc(count: int, selected: ^int, label: List_Label_Proc, data: rawptr = nil,
	config: List_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	assert(label != nil)
	return list_widget(count, selected, label, data, config, true, id, ui)
}

@(private)
list_string_label :: proc(index: int, data: rawptr) -> string {
	return (cast(^[]string)data)^[index]
}

@(private)
list_widget :: proc(count: int, selected: ^int, label: List_Label_Proc, data: rawptr,
	config: List_Config, virtual: bool, id: ID, ui: ^Context,
) -> List_Result {
	assert(count >= 0 && count <= int(max(u32)) && selected != nil)
	settings := widgets_get(ui)
	before := selected^
	selected^ = count == 0 ? -1 : clamp(selected^, 0, count - 1)
	theme := theme_get(ui)
	style := config.box
	if style.width == nil {style.width = 260}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	box(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	disabled := config.disabled || count == 0
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index, disabled = disabled)
	scroll_id := id_child(root, "scroll", ui = ui)
	viewport_id := id_child(scroll_id, "viewport", ui = ui)
	info := scroll_get(viewport_id, ui)
	row_height := config.row_height > 0 ? config.row_height : settings.row_height
	view_height := info.found ? info.viewport.y : settings.viewport_height
	info.offset.y = clamp(info.offset.y, 0, max(f32(count) * row_height - view_height, 0))
	page := max(int(view_height / row_height), 1)
	navigated := false
	if !disabled {
		if key_pressed(.Up, root, ui) {selected^ -= 1; navigated = true}
		if key_pressed(.Down, root, ui) {selected^ += 1; navigated = true}
		if key_pressed(.Page_Up, root, ui) {selected^ -= page; navigated = true}
		if key_pressed(.Page_Down, root, ui) {selected^ += page; navigated = true}
		if key_pressed(.Home, root, ui) {selected^ = 0; navigated = true}
		if key_pressed(.End, root, ui) {selected^ = count - 1; navigated = true}
		selected^ = clamp(selected^, 0, count - 1)
	}
	if navigated && info.found {
		top, bottom := f32(selected^) * row_height, f32(selected^ + 1) * row_height
		if top < info.offset.y {info.offset.y = top}
		if bottom > info.offset.y + view_height {info.offset.y = bottom - view_height}
	}
	if info.found {scroll_set(info.offset, viewport_id, ui)}
	result := List_Result{activated = !disabled && activated(root, ui), last = count}
	if virtual {
		offset := min(info.offset.y, max(f32(count) * row_height - view_height, 0))
		result.first = clamp(int(math.floor(offset / row_height)) - 1, 0, count)
		result.last = clamp(int(math.ceil((offset + view_height) / row_height)) + 1, result.first, count)
	}
	{
		scroll_area({
			width = grow(), height = grow(), layout_direction = .TopToBottom,
			child_gap = 0, scrollbar_tab_stop = false,
		}, scroll_id, ui)
		if result.first > 0 {
			{box({width = grow(), height = f32(result.first) * row_height}, ui = ui)}
		}
		for index in result.first ..< result.last {
			row_id := id_child(root, "row", u32(index), ui)
			if !disabled && activated(row_id, ui) {
				selected^ = index
				focus_set(root, visible = false, ui = ui)
				if pointer_clicked(row_id, 2, ui) {result.activated = true}
			}
			color: Color = Solid_Color{}
			if index == selected^ {
				color = config.color_selected != nil ? config.color_selected : Color(theme.color_surface)
			}
			row := Button_Config{
				width = grow(), height = row_height, padding = Padding{left = settings.padding, right = settings.padding},
				child_alignment = {x = .Left, y = .Center},
				color = color, disabled = disabled, pointer_only = true, motion = INSTANT,
				corner_radius = settings.corner_radius,
			}
			if index == selected^ && !disabled && keyboard_focused(root, ui) {
				row.border = Border{width = settings.focus_width, color = theme.color_focus_border}
			}
			button(label(index, data), row, row_id, ui, config.label_style)
		}
		if result.last < count {
			{box({width = grow(), height = f32(count - result.last) * row_height}, ui = ui)}
		}
	}
	result.changed = selected^ != before
	return result
}

@(private)
button_focus_border :: proc(border: Borders, color: Color, width: f32 = 2) -> Border_List {
	layers := resolve_borders(border)
	if width == 0 {return layers}
	if layers.count < len(layers.items) {
		layers.items[layers.count] = {width = width, color = color}
		layers.count += 1
	} else {
		// A full border list has no room for a ring: recolor the outermost layer.
		outer := 0
		for index in 1 ..< layers.count {
			if layers.items[index].inset < layers.items[outer].inset {outer = index}
		}
		layers.items[outer].color = color
	}
	return layers
}
