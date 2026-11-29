package sati

import CLAY "../clay"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import SDL "vendor:sdl3"

// Context-wide widget metrics. Raw box/text primitives never consult these.
Widget_Settings :: struct {
	spacing, padding: u16,
	control_height, button_width, row_height, tab_width, content_width: f32,
	corner_radius, border_width, focus_width, icon_size: f32,
	scrollbar_width, thumb_size, slider_length, viewport_height: f32,
	splitter_width: f32,
	font_size: u16,
	motion: Motion,
}

WIDGETS_DEFAULT :: Widget_Settings{
	spacing = 8, padding = 8, control_height = 44, button_width = 160,
	row_height = 32, tab_width = 104, content_width = 260, corner_radius = 8,
	border_width = 1, focus_width = 2, icon_size = 18,
	scrollbar_width = 14, thumb_size = 16, slider_length = 200,
	viewport_height = 240, font_size = 18, motion = SNAPPY,
	splitter_width = 8,
}

// Mutable defaults for this context. The pointer is valid until deinit.
widgets_get :: proc(ui: ^Context = nil) -> ^Widget_Settings {
	return &get_state(ui).widgets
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
	icon_size:         Maybe(f32), // Omitted uses the context icon size.
	pointer_only:      bool, // Composite widgets use one keyboard stop for their children.
	cursor:            Maybe(Cursor_Style), // Omitted uses the pointer cursor.
	touch_drag:        bool, // Capture touch drags instead of panning a surrounding scrollpane.
	gamepad_arrows:    bool, // Send D-pad arrows to this control instead of moving focus.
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
	size := config.icon_size.? or_else widgets_get(ui).icon_size
	if size == 0 {return}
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
	style := button_box_config(config.box, settings^)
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
		activation, pointer_only = config.pointer_only, disabled = config.disabled,
		cursor = config.cursor.? or_else .Pointer, touch_drag = config.touch_drag, gamepad_arrows = config.gamepad_arrows)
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
checkbox :: proc{checkbox_configured, checkbox_at}

@(private)
checkbox_at :: proc(label: string, checked: ^bool, element: ID, ui: ^Context = nil) -> bool {
	return choice_widget(label, checked, {}, false, element, ui)
}

@(private)
checkbox_configured :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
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
	changed := !config.disabled && activated(element, ui)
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
			box({width = size / 2, height = size / 2, corner_radius = 2, color = theme.color_background}, ui = ui)
		}
	}
	if len(label) > 0 {widget_text(label, config.label_style, ui)}
	return changed
}

Tabs_View_Config :: struct {
	using box: Box_Config,
	item_width, item_height: Maybe(f32),
	disabled: bool,
	disabled_items: []bool, // Optional per-tab disabled flags.
	motion: Maybe(Motion),
	color_selected: Color,
}

Tabs_Config :: struct {
	using view: Tabs_View_Config,
	label_style: Text_Config,
	draw_item: Widget_Draw_Proc,
	item_data: rawptr,
}

// One Tab stop. Left/Right wrap; Home/End select the first/last enabled tab.
// A narrow strip scrolls horizontally, reveals the keyboard selection, and
// shows pointer-only previous/next page buttons.
tabs :: proc{tabs_labels, tabs_inline}

Tabs_Scope :: struct {
	ui: ^Context,
	root, back, forward: CLAY.ElementId,
	config: Tabs_View_Config,
	count, selected: int,
	width, height, offset, limit: f32,
	gap: u16,
	overflow: bool,
}

@(private, deferred_in = tabs_inline_end)
tabs_inline :: proc(scope: ^Tabs_Scope, count: int, selected: ^int, config: Tabs_View_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	return tabs_open(scope, count, selected, config, id, ui)
}

@(private)
tabs_inline_end :: proc(scope: ^Tabs_Scope, _: int, _: ^int, _: Tabs_View_Config, _: ID, _: ^Context) {
	tabs_close(scope)
}

@(deferred_in_out = tab_item_end)
tab_item :: proc(scope: ^Tabs_Scope, index: int) -> bool {
	ui := scope.ui
	if ui == nil {return false}
	assert(index >= 0 && index < scope.count)
	config := scope.config
	settings, theme := widgets_get(ui), theme_get(ui)
	disabled := config.disabled || item_disabled(config.disabled_items, index)
	style := Button_Config{
		width = scope.width, height = scope.height, pointer_only = true, disabled = disabled,
		color = index == scope.selected ? Color(theme.color_surface) : Color(Solid_Color{}),
		motion = config.motion,
	}
	if index == scope.selected && !disabled && keyboard_focused(scope.root, ui) {
		style.border = Border{width = settings.focus_width, color = theme.color_focus_border}
	}
	open_button(style, id_child(scope.root, "tab", u32(index), ui), ui)
	return true
}

@(private)
tab_item_end :: proc(scope: ^Tabs_Scope, _: int, opened: bool) {
	if opened {box_close(scope.ui)}
}

@(private)
tabs_labels :: proc(labels: []string, selected: ^int, config: Tabs_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	scope: Tabs_Scope
	changed := tabs_open(&scope, len(labels), selected, config.view, id, ui)
	defer tabs_close(&scope)
	for title, index in labels {
		if tab_item(&scope, index) {
			if config.draw_item != nil {config.draw_item(index, config.item_data, ui)}
			else if len(title) > 0 {widget_text(title, config.label_style, ui)}
		}
	}
	return changed
}

@(private)
tabs_open :: proc(scope: ^Tabs_Scope, count: int, selected: ^int,
	config: Tabs_View_Config, id: ID, ui: ^Context,
) -> bool {
	assert(scope != nil && scope.ui == nil)
	assert(count >= 0 && u64(count) <= u64(max(u32)))
	assert(selected != nil)
	settings := widgets_get(ui)
	before := resolve_item_selection(config.disabled_items, selected^, count, 1)
	if selected^ != before {selected^ = before}
	width := config.item_width.? or_else settings.tab_width
	height := config.item_height.? or_else settings.control_height
	if width == 0 || height == 0 {return false}
	style := config.box
	style.layout_direction = .TopToBottom
	gap := style.child_gap.? or_else settings.spacing
	ui := box_open(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	disabled := config.disabled || selected^ < 0
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index, disabled = disabled, gamepad_arrows = true)
	if count == 0 {
		box_close(ui)
		return false
	}
	navigated := false
	if !disabled {
		if key_pressed(.Left, root, ui) {
			selected^ = wrap_item_selection(config.disabled_items, selected^, count, -1)
			navigated = true
		}
		if key_pressed(.Right, root, ui) {
			selected^ = wrap_item_selection(config.disabled_items, selected^, count, 1)
			navigated = true
		}
		if key_pressed(.Home, root, ui) {selected^ = first_enabled_item(config.disabled_items, count); navigated = true}
		if key_pressed(.End, root, ui) {selected^ = last_enabled_item(config.disabled_items, count); navigated = true}
		for index in 0 ..< count {
			if !item_disabled(config.disabled_items, index) &&
				activated(id_child(root, "tab", u32(index), ui), ui) {
				selected^ = index
				focus_set(root, visible = false, ui = ui)
			}
		}
	}
	strip := id_child(root, "strip", ui = ui)
	info := scroll_get(strip, ui)
	content_width := f32(count) * width
	limit := max(content_width - info.viewport.x, 0)
	overflow := info.found && info.viewport.x > 0 && limit > 0
	back := id_child(root, "page-back", ui = ui)
	forward := id_child(root, "page-forward", ui = ui)
	if info.found && selected^ >= 0 && (navigated || selected^ != before) {
		left := f32(selected^) * width
		right := left + width
		if left < info.offset.x || width >= info.viewport.x {info.offset.x = left}
		else if right > info.offset.x + info.viewport.x {info.offset.x = right - info.viewport.x}
	} else if overflow && !config.disabled {
		page := max(math.floor(info.viewport.x / width) * width, min(width, info.viewport.x))
		if info.offset.x > 0 && activated(back, ui) {
			info.offset.x -= page
			focus_set(root, visible = false, ui = ui)
		}
		if info.offset.x < limit && activated(forward, ui) {
			info.offset.x += page
			focus_set(root, visible = false, ui = ui)
		}
	}
	info.offset.x = clamp(info.offset.x, 0, limit)
	if info.found {scroll_set(info.offset, strip, ui)}
	strip_height := height
	if selected^ >= 0 {strip_height += f32(gap) + 3}
	box_open({width = grow(), height = strip_height, layout_direction = .TopToBottom, child_gap = gap,
		clip = {horizontal = true, childOffset = scroll_offset(strip, ui)}}, strip, ui)
	box_open({width = content_width, height = height, layout_direction = .LeftToRight}, ui = ui)
	scope^ = {ui, root, back, forward, config, count, selected^, width, height, info.offset.x, limit, gap, overflow}
	return selected^ != before
}

@(private)
tabs_close :: proc(scope: ^Tabs_Scope) {
	ui := scope.ui
	if ui == nil {return}
	box_close(ui) // items
	config := scope.config
	if scope.selected >= 0 {
		settings, theme := widgets_get(ui), theme_get(ui)
		box({width = f32(scope.count) * scope.width, height = 3, layout_direction = .LeftToRight}, ui = ui)
		x := animate(f32(scope.selected) * scope.width, config.motion.? or_else settings.motion, id = scope.root, ui = ui)
		{box({width = max(x, 0), height = 3}, ui = ui)}
		color := config.color_selected != nil ? config.color_selected : Color(theme.color_accent)
		if config.disabled {color = theme.color_border}
		{box({width = scope.width, height = 3, color = color, corner_radius = 2}, ui = ui)}
	}
	box_close(ui) // strip
	if scope.overflow {
		size := min(scope.height, 28)
		box({width = grow(), height = size, child_gap = scope.gap, child_alignment = {x = .Right}}, ui = ui)
		button("<", {width = size, height = size, padding = 0, pointer_only = true,
			disabled = config.disabled || scope.offset <= 0}, scope.back, ui)
		button(">", {width = size, height = size, padding = 0, pointer_only = true,
			disabled = config.disabled || scope.offset >= scope.limit}, scope.forward, ui)
	}
	box_close(ui) // root
	scope^ = {}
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
	before := slider_value(value^, low, high, step)
	next := before
	style := config.box
	vertical := config.axis == .Vertical
	if style.width == nil {style.width = vertical ? settings.control_height : settings.slider_length}
	if style.height == nil {style.height = vertical ? settings.slider_length : settings.control_height}
	style.padding = 4
	style.child_gap = 0
	style.child_alignment = {x = .Center, y = .Center}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	button_config := Button_Config{box = style, disabled = config.disabled, activate_on = .Press, touch_drag = true, gamepad_arrows = true,
		color = Solid_Color{}, color_hovered = Solid_Color{}, color_pressed = Solid_Color{}, motion = INSTANT}
	root := open_button(button_config, id, ui)
	defer box_close(ui)
	geometry, found := bounds_get(root, ui)
	length := vertical ? geometry.height : geometry.width
	if !config.disabled {
		if found && (pointer_pressed(root, ui = ui) ||
			pointer_drag_delta(root, ui) != [2]f32{}) && length > inset * 2 {
			position := pointer_position(ui)
			t := ((vertical ? position.y - geometry.y : position.x - geometry.x) - inset) / (length - inset * 2)
			if vertical {t = 1 - t}
			next = slider_value(low + clamp(t, 0, 1) * (high - low), low, high, step)
		}
		direction := f32(0)
		if key_pressed(.Left, root, ui) || key_pressed(.Down, root, ui) {direction -= 1}
		if key_pressed(.Right, root, ui) || key_pressed(.Up, root, ui) {direction += 1}
		if key_pressed(.Page_Down, root, ui) {direction -= 10}
		if key_pressed(.Page_Up, root, ui) {direction += 10}
		if direction != 0 {
			next = slider_value(next + direction * (step > 0 ? step : (high - low) / 100), low, high, step)
		}
		if key_pressed(.Home, root, ui) {next = low}
		if key_pressed(.End, root, ui) {next = high}
	}
	theme := theme_get(ui)
	t := high > low ? (next - low) / (high - low) : 0
	// The filled segment is layout-driven; the thumb remains a real child.
	track := config.color_track != nil ? config.color_track : Color(theme.color_surface)
	fill := config.color_fill != nil ? config.color_fill : Color(theme.color_accent)
	thumb := config.color_thumb != nil ? config.color_thumb : Color(theme.color_text)
	// Reserve half a thumb at each end. Clay resolves the percentage against
	// the current track, including on the first layout and during a resize.
	cap_size := Box_Config{width = vertical ? Sizing_Axis(1) : Sizing_Axis(thumb_size / 2),
		height = vertical ? Sizing_Axis(thumb_size / 2) : Sizing_Axis(1)}
	{box(cap_size, ui = ui)}
	{
		box({width = vertical ? Sizing_Axis(6) : grow(), height = vertical ? grow() : Sizing_Axis(6),
			corner_radius = 3, color = vertical ? fill : track}, ui = ui)
		box({width = vertical ? grow() : percent(t), height = vertical ? percent(1 - t) : grow(),
			corner_radius = 3, color = vertical ? track : fill}, ui = ui)
		box({width = thumb_size, height = thumb_size, corner_radius = thumb_size / 2, color = thumb,
			floating = {attachTo = .Parent, clipTo = .AttachedParent, pointerCaptureMode = .Passthrough,
				attachment = {element = .CenterCenter, parent = vertical ? .CenterBottom : .RightCenter}}},
			id_child(root, "thumb", ui = ui), ui)
	}
	{box(cap_size, ui = ui)}
	if value^ != next {value^ = next}
	return next != before
}

Scrollbar_Config :: struct {
	using box: Box_Config,
	axis: Axis, // Horizontal by default.
	disabled: bool,
	pointer_only: bool,
	min_thumb: Maybe(f32), // Omitted uses 1.5 times the context thumb size.
}

// Positive offset, clamped to content - viewport. Track clicks page;
// thumb drags preserve the pointer's grab position. No overflow disables the bar.
scrollbar :: proc(offset: ^f32, viewport, content: f32, config: Scrollbar_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	assert(offset != nil && viewport >= 0 && content >= 0)
	settings := widgets_get(ui)
	limit := max(content - viewport, 0)
	before := clamp(offset^, 0, limit)
	next := before
	vertical := config.axis == .Vertical
	style := config.box
	if style.width == nil {style.width = vertical ? settings.scrollbar_width : settings.slider_length}
	if style.height == nil {style.height = vertical ? settings.slider_length : settings.scrollbar_width}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	style.child_alignment = {x = .Left, y = .Top}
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
		touch_drag = true,
		gamepad_arrows = true,
		cursor = vertical ? Cursor_Style.Resize_Vertical : Cursor_Style.Resize_Horizontal,
	}, id, ui)
	defer box_close(ui)
	bounds, found := bounds_get(root, ui)
	length := vertical ? bounds.height : bounds.width
	length = widget_axis_length(vertical ? style.height : style.width, found && length > 0 ? length : settings.slider_length)
	thumb := content > 0 ? length * min(viewport / content, 1) : length
	thumb = clamp(thumb, min(config.min_thumb.? or_else (settings.thumb_size * 1.5), length), length)
	travel := max(length - thumb, 0)
	if !disabled {
		if pointer_pressed(root, ui = ui) && travel > 0 {
			position := pointer_position(ui)
			cursor := vertical ? position.y - bounds.y : position.x - bounds.x
			start := next / limit * travel
			if cursor < start {next -= viewport}
			if cursor > start + thumb {next += viewport}
		}
		delta := pointer_drag_delta(root, ui)
		if travel > 0 {next += (vertical ? delta.y : delta.x) * limit / travel}
		if key_pressed(.Left, root, ui) || key_pressed(.Up, root, ui) {next -= 32}
		if key_pressed(.Right, root, ui) || key_pressed(.Down, root, ui) {next += 32}
		if key_pressed(.Page_Up, root, ui) {next -= viewport}
		if key_pressed(.Page_Down, root, ui) {next += viewport}
		if key_pressed(.Home, root, ui) {next = 0}
		if key_pressed(.End, root, ui) {next = limit}
		next = clamp(next, 0, limit)
	}
	// Percentages follow the current track size, so resizing the bar does not
	// leave the thumb at a pixel offset from the previous layout.
	ratio := length > 0 ? min(thumb / length, 1) : 1
	start := limit > 0 ? next / limit * (1 - ratio) : 0
	{
		spacer := Box_Config{}
		spacer.width = vertical ? Sizing_Axis(1) : Sizing_Axis(percent(start))
		spacer.height = vertical ? Sizing_Axis(percent(start)) : Sizing_Axis(1)
		box(spacer, ui = ui)
	}
	{
		color := !disabled && pointer_captured(root, ui) ? theme.color_accent : theme.color_border
		handle := Box_Config{color = color, corner_radius = settings.corner_radius}
		handle.width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(percent(ratio))
		handle.height = vertical ? Sizing_Axis(percent(ratio)) : Sizing_Axis(grow())
		box(handle, id_child(root, "thumb", ui = ui), ui)
	}
	{
		spacer := Box_Config{}
		spacer.width = vertical ? Sizing_Axis(1) : Sizing_Axis(grow())
		spacer.height = vertical ? Sizing_Axis(grow()) : Sizing_Axis(1)
		box(spacer, ui = ui)
	}
	if offset^ != next {offset^ = next}
	return next != before
}

Scrollpane_Config :: struct {
	using box: Box_Config,
	horizontal: bool,
	vertical: Maybe(bool), // Defaults to true.
	bars: Maybe(bool), // Defaults to true for both axes.
	horizontal_bar: Maybe(bool), // Overrides bars for the horizontal bar.
	vertical_bar: Maybe(bool), // Overrides bars for the vertical bar.
	scrollbar_tab_stop: Maybe(bool), // Defaults to true.
}

// Scope-based container: children are clipped and wheel-scrollable.
// Matching scrollbars and their interaction are owned by the widget.
@(deferred_in = scrollpane_end)
scrollpane :: proc(config: Scrollpane_Config = {}, id: ID = {}, ui: ^Context = nil) -> ^Context {
	return scrollpane_open(config, id, ui)
}

@(private)
scrollpane_open :: proc(config: Scrollpane_Config, id: ID, ui: ^Context) -> ^Context {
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
scrollpane_end :: proc(config: Scrollpane_Config, _: ID, ui: ^Context) {
	settings := widgets_get(ui)
	state := get_state(ui)
	viewport_id := resolve_element_id(state, {})
	info := scroll_get(viewport_id, ui)
	box_close(ui) // viewport
	bars := config.bars.? or_else true
	allow_vertical := settings.scrollbar_width > 0 && (config.vertical.? or_else true) && (config.vertical_bar.? or_else bars)
	allow_horizontal := settings.scrollbar_width > 0 && config.horizontal && (config.horizontal_bar.? or_else bars)
	vertical_id := id_child(viewport_id, "vertical-bar", ui = ui)
	horizontal_id := id_child(viewport_id, "horizontal-bar", ui = ui)
	// Recover the space reserved by last layout's bars before deciding which
	// ones are needed. Otherwise two bars can keep each other visible.
	available := info.viewport
	gap := f32(settings.spacing)
	if bar, found := bounds_get(vertical_id, ui); found {available.x += bar.width + gap}
	if bar, found := bounds_get(horizontal_id, ui); found {available.y += bar.height + gap}
	reserve := settings.scrollbar_width + gap
	vertical_bar := allow_vertical && info.found && info.content.y > available.y
	horizontal_bar := allow_horizontal && info.found && info.content.x > available.x
	if vertical_bar && allow_horizontal && info.content.x > available.x - reserve {horizontal_bar = true}
	if horizontal_bar && allow_vertical && info.content.y > available.y - reserve {vertical_bar = true}
	pointer_only := !(config.scrollbar_tab_stop.? or_else true)
	offset := info.offset
	if vertical_bar {
		height := max(available.y - (horizontal_bar ? reserve : 0), 0)
		scrollbar(&offset.y, height, info.content.y, {
			width = settings.scrollbar_width, height = grow(), axis = .Vertical, pointer_only = pointer_only,
		}, vertical_id, ui)
	}
	box_close(ui) // body
	if horizontal_bar {
		width := max(available.x - (vertical_bar ? reserve : 0), 0)
		scrollbar(&offset.x, width, info.content.x, {
			width = grow(), height = settings.scrollbar_width, pointer_only = pointer_only,
		}, horizontal_id, ui)
	}
	scroll_set(offset, viewport_id, ui)
	box_close(ui) // outer
}

@(private)
item_disabled :: proc(items: []bool, index: int) -> bool {
	return index >= 0 && index < len(items) && items[index]
}

@(private)
has_enabled_item :: proc(items: []bool, count: int) -> bool {
	for index in 0 ..< count {if !item_disabled(items, index) {return true}}
	return false
}

@(private)
first_enabled_item :: proc(items: []bool, count: int) -> int {
	for index in 0 ..< count {if !item_disabled(items, index) {return index}}
	return -1
}

@(private)
last_enabled_item :: proc(items: []bool, count: int) -> int {
	for index := count - 1; index >= 0; index -= 1 {
		if !item_disabled(items, index) {return index}
	}
	return -1
}

@(private)
resolve_item_selection :: proc(items: []bool, index, count, direction: int) -> int {
	if count <= 0 {return -1}
	current := clamp(index, 0, count - 1)
	if !item_disabled(items, current) {return current}
	step := direction >= 0 ? 1 : -1
	for offset in 1 ..< count {
		candidate := current + step * offset
		if candidate >= 0 && candidate < count && !item_disabled(items, candidate) {return candidate}
	}
	for offset in 1 ..< count {
		candidate := current - step * offset
		if candidate >= 0 && candidate < count && !item_disabled(items, candidate) {return candidate}
	}
	return -1
}

@(private)
move_item_selection :: proc(items: []bool, index, delta, count: int) -> int {
	return resolve_item_selection(items, index + delta, count, delta)
}

@(private)
wrap_item_selection :: proc(items: []bool, index, count, step: int) -> int {
	index := index
	for _ in 0 ..< count {
		index = (index + step + count) % count
		if !item_disabled(items, index) {return index}
	}
	return -1
}

List_View_Config :: struct {
	using box: Box_Config,
	row_height: f32, // Fixed rows; 0 defaults to 32.
	disabled: bool,
	disabled_items: []bool, // Optional per-row disabled flags.
	multi: ^Multi_Selection,
	color_selected: Color,
}

List_Config :: struct {
	using view: List_View_Config,
	label_style: Text_Config,
	draw_row: Widget_Draw_Proc,
	row_data: rawptr,
}

// Optional caller-owned selection. Items are indexed in source order, even
// when a widget sorts or hides rows. The widget maintains the range anchor.
Multi_Selection :: struct {
	items: []bool,
	anchor: Maybe(int),
}

@(private)
selection_source :: proc(order: []int, row: int) -> int {
	return order != nil && row >= 0 ? order[row] : row
}

@(private)
selection_apply :: proc(multi: ^Multi_Selection, order: []int, disabled: []bool, count, previous, row: int,
	modifiers: SDL.Keymod) -> bool {
	if multi == nil || row < 0 {return false}
	source := selection_source(order, row)
	toggle := modifiers & SELECTION_MODIFIERS != {}
	range := modifiers & SDL.KMOD_SHIFT != {}
	if !range {
		multi.anchor = source
		if toggle {
			multi.items[source] = !multi.items[source]
			return true
		}
		changed := false
		for &item, index in multi.items {
			value := index == source
			changed = changed || item != value
			item = value
		}
		return changed
	}
	anchor_source := multi.anchor.? or_else selection_source(order, previous >= 0 ? previous : row)
	anchor := -1
	if order == nil {
		if anchor_source >= 0 && anchor_source < count {anchor = anchor_source}
	} else {
		for index, i in order {if index == anchor_source {anchor = i; break}}
	}
	if anchor < 0 {anchor = previous >= 0 ? previous : row}
	multi.anchor = selection_source(order, anchor)
	first, last := min(anchor, row), max(anchor, row)
	changed := false
	if !toggle {
		// A selected item outside the new range is also a change. Compare
		// counts before clearing, so reapplying the same range is a no-op.
		current, retained, desired := 0, 0, 0
		for item in multi.items {if item {current += 1}}
		for index in first ..= last {
			if item_disabled(disabled, index) {continue}
			desired += 1
			if multi.items[selection_source(order, index)] {retained += 1}
		}
		changed = current != retained || retained != desired
		for &item in multi.items {item = false}
	}
	for index in first ..= last {
		if item_disabled(disabled, index) {continue}
		item := &multi.items[selection_source(order, index)]
		if toggle && !item^ {changed = true}
		item^ = true
	}
	return changed
}

@(private)
row_selection_input :: proc(row: ^int, multi: ^Multi_Selection, order: []int, disabled: []bool, count, page: int,
	root: CLAY.ElementId, state: ^State) -> (navigated, changed: bool) {
	input := &state.interaction.input
	for &event in input.events[:input.event_count] {
		if event.kind != .Key_Down || event.consumed || event.target.id != root.id {continue}
		chord := multi != nil && selection_chord(event.scancode, event.modifiers)
		if event.modifiers & KEY_SHORTCUT_MODIFIERS != {} && !chord {continue}
		previous := row^
		#partial switch event.scancode {
		case .UP: row^ = move_item_selection(disabled, row^, -1, count)
		case .DOWN: row^ = move_item_selection(disabled, row^, 1, count)
		case .PAGEUP: row^ = move_item_selection(disabled, row^, -page, count)
		case .PAGEDOWN: row^ = move_item_selection(disabled, row^, page, count)
		case .HOME: row^ = first_enabled_item(disabled, count)
		case .END: row^ = last_enabled_item(disabled, count)
		case .A, .SPACE:
			if !chord {continue}
			event.consumed = true
			if event.repeat {continue}
			if event.scancode == .SPACE {
				if row^ >= 0 && !item_disabled(disabled, row^) &&
					selection_apply(multi, order, disabled, count, row^, row^, event.modifiers) {changed = true}
			} else {
				for index in 0 ..< count {
					if item_disabled(disabled, index) {continue}
					item := &multi.items[selection_source(order, index)]
					if !item^ {changed = true; item^ = true}
				}
			}
			continue
		case: continue
		}
		navigated = true
		event.consumed = true
		// Ctrl/Cmd alone moves the caret without changing selection.
		if !chord || event.modifiers & SDL.KMOD_SHIFT != {} {
			if selection_apply(multi, order, disabled, count, previous, row^, event.modifiers) {changed = true}
		}
	}
	return
}

List_Result :: struct {
	changed: bool,
	activated: bool, // Enter/Space on the list or a double-click on a row.
	first, last: int, // Built row range, [first, last).
}

// Label callbacks are synchronous; returned strings need only live this frame.
List_Label_Proc :: #type proc(index: int, data: rawptr) -> string

// Ordinary list builds every row. Prefer vlist for large data sets.
list :: proc{list_strings, list_inline}
vlist :: proc{vlist_strings, vlist_generated, vlist_inline}

List_Scope :: struct {
	body: Widget_Rows,
	root: CLAY.ElementId,
	selected: int,
	disabled: bool,
	config: List_View_Config,
}

@(private, deferred_in = list_inline_end)
list_inline :: proc(scope: ^List_Scope, count: int, selected: ^int, config: List_View_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	return list_open(scope, count, selected, config, false, id, ui)
}

// Submit list_row scopes for the returned [first, last) range.
@(private, deferred_in = list_inline_end)
vlist_inline :: proc(scope: ^List_Scope, count: int, selected: ^int, config: List_View_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	return list_open(scope, count, selected, config, true, id, ui)
}

@(private)
list_inline_end :: proc(scope: ^List_Scope, _: int, _: ^int, _: List_View_Config, _: ID, _: ^Context) {
	widget_rows_close(&scope.body)
	scope^ = {}
}

@(deferred_out = box_close)
list_row :: proc(scope: ^List_Scope, index: int) -> ^Context {
	widget_rows_advance(&scope.body, index)
	ui := scope.body.ui
	widget_selection_row(ui, scope.root, id_child(scope.root, "row", u32(index), ui),
		index, scope.selected, scope.body.height,
		scope.disabled || item_disabled(scope.config.disabled_items, index),
		scope.config.multi, scope.config.color_selected)
	return ui
}

@(private)
list_strings :: proc(labels: []string, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	labels := labels
	return list_widget(len(labels), selected, list_string_label, &labels, config, false, id, ui)
}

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
	scope: List_Scope
	result := list_open(&scope, count, selected, config.view, virtual, id, ui)
	defer widget_rows_close(&scope.body)
	for index in result.first ..< result.last {
		list_row(&scope, index)
		if config.draw_row != nil {
			config.draw_row(index, config.row_data, ui)
		} else if caption := label(index, data); len(caption) > 0 {
			widget_text(caption, config.label_style, ui)
		}
	}
	return result
}

@(private)
list_open :: proc(scope: ^List_Scope, count: int, selected: ^int,
	config: List_View_Config, virtual: bool, id: ID, ui: ^Context,
) -> List_Result {
	assert(scope != nil && scope.body.ui == nil)
	assert(count >= 0 && count <= int(max(u32)) && selected != nil)
	if config.multi != nil {assert(len(config.multi.items) == count)}
	settings := widgets_get(ui)
	before := resolve_item_selection(config.disabled_items, selected^, count, 1)
	if selected^ != before {selected^ = before}
	row_height := config.row_height > 0 ? config.row_height : settings.row_height
	if row_height <= 0 {return {}}
	theme := theme_get(ui)
	style := config.box
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	ui := box_open(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	disabled := config.disabled || selected^ < 0
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index,
		disabled = disabled, selection_keys = config.multi != nil, gamepad_arrows = true)
	scroll_id := id_child(root, "scroll", ui = ui)
	viewport_id := id_child(scroll_id, "viewport", ui = ui)
	info := scroll_get(viewport_id, ui)
	padding := resolve_edges(style.padding)
	view_height := info.found ? info.viewport.y :
		max(widget_axis_length(style.height, settings.viewport_height) - f32(padding.top) - f32(padding.bottom), 0)
	info.offset.y = clamp(info.offset.y, 0, max(f32(count) * row_height - view_height, 0))
	page := max(int(view_height / row_height), 1)
	navigated := false
	multi_changed := false
	if !disabled {
		navigated, multi_changed = row_selection_input(selected, config.multi, nil, config.disabled_items, count, page, root, state)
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
		result.first, result.last = widget_row_range(offset, view_height, row_height, count)
	}
	if !disabled {
		for index in result.first ..< result.last {
			row_id := id_child(root, "row", u32(index), ui)
			if !item_disabled(config.disabled_items, index) && activated(row_id, ui) {
				if selection_apply(config.multi, nil, config.disabled_items, count, selected^, index, activation_modifiers(row_id, ui)) {
					multi_changed = true
				}
				selected^ = index
				focus_set(root, visible = false, ui = ui)
				if pointer_clicked(row_id, 2, ui) {result.activated = true}
			}
		}
	}
	scope^ = {widget_rows_open(ui, scroll_id, result.first, result.last, count, row_height),
		root, selected^, disabled, config}
	result.changed = selected^ != before || multi_changed
	return result
}

// Compatibility type for the older content overloads.
Widget_Draw_Proc :: #type proc(index: int, data: rawptr, ui: ^Context)

Radio_View_Config :: struct {
	using box: Box_Config,
	disabled: bool,
	disabled_items: []bool, // Optional per-item disabled flags.
}

Radio_Config :: struct {
	using view: Radio_View_Config,
	label_style: Text_Config,
	draw_item: Widget_Draw_Proc,
	item_data: rawptr,
}

radio_group :: proc{radio_labels, radio_inline}

Radio_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	count, selected: int,
	config: Radio_View_Config,
}

@(private, deferred_in = radio_end)
radio_inline :: proc(scope: ^Radio_Scope, count: int, selected: ^int, config: Radio_View_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	return radio_open(scope, count, selected, config, id, ui)
}

@(private)
radio_end :: proc(scope: ^Radio_Scope, _: int, _: ^int, _: Radio_View_Config, _: ID, _: ^Context) {
	radio_close(scope)
}

@(private)
radio_close :: proc(scope: ^Radio_Scope) {
	box_close(scope.ui)
	scope^ = {}
}

@(private)
radio_labels :: proc(labels: []string, selected: ^int, config: Radio_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	scope: Radio_Scope
	changed := radio_open(&scope, len(labels), selected, config.view, id, ui)
	defer radio_close(&scope)
	for title, index in labels {
		radio_item(&scope, index)
		if config.draw_item != nil {config.draw_item(index, config.item_data, ui)}
		else {widget_text(title, config.label_style, ui)}
	}
	return changed
}

@(private)
radio_open :: proc(scope: ^Radio_Scope, count: int, selected: ^int,
	config: Radio_View_Config, id: ID, ui: ^Context,
) -> bool {
	assert(scope != nil && scope.ui == nil)
	assert(count >= 0 && u64(count) <= u64(max(u32)))
	assert(selected != nil)
	before := resolve_item_selection(config.disabled_items, selected^, count, 1)
	if selected^ != before {selected^ = before}
	settings := widgets_get(ui)
	style := config.box
	if style.layout_direction == nil {style.layout_direction = .TopToBottom}
	if style.child_gap == nil {style.child_gap = settings.spacing}
	ui := box_open(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	disabled := config.disabled || selected^ < 0
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index, disabled = disabled, gamepad_arrows = true)
	if !disabled {
		if key_pressed(.Left, root, ui) || key_pressed(.Up, root, ui) {
			selected^ = wrap_item_selection(config.disabled_items, selected^, count, -1)
		}
		if key_pressed(.Right, root, ui) || key_pressed(.Down, root, ui) {
			selected^ = wrap_item_selection(config.disabled_items, selected^, count, 1)
		}
		if key_pressed(.Home, root, ui) {selected^ = first_enabled_item(config.disabled_items, count)}
		if key_pressed(.End, root, ui) {selected^ = last_enabled_item(config.disabled_items, count)}
		for index in 0 ..< count {
			if !item_disabled(config.disabled_items, index) &&
				activated(id_child(root, "radio", u32(index), ui), ui) {
				selected^ = index
				focus_set(root, visible = false, ui = ui)
			}
		}
	}
	scope^ = {ui, root, count, selected^, config}
	return before != selected^
}

@(deferred_out = box_close)
radio_item :: proc(scope: ^Radio_Scope, index: int) -> ^Context {
	assert(scope.ui != nil && index >= 0 && index < scope.count)
	ui := scope.ui
	settings, theme := widgets_get(ui), theme_get(ui)
	disabled := scope.config.disabled || item_disabled(scope.config.disabled_items, index)
	open_button({
		width = fit(), height = settings.control_height, pointer_only = true, disabled = disabled,
		child_alignment = {x = .Left, y = .Center}, color = Solid_Color{},
	}, id_child(scope.root, "radio", u32(index), ui), ui)
	ring := Border{width = settings.border_width, color = theme.color_border}
	if index == scope.selected {ring.color = theme.color_accent}
	if index == scope.selected && !disabled && keyboard_focused(scope.root, ui) {
		ring.width = settings.focus_width
	}
	{
		box({width = settings.icon_size, height = settings.icon_size, corner_radius = settings.icon_size / 2,
			child_alignment = {x = .Center, y = .Center}, border = ring}, ui = ui)
		if index == scope.selected {
			{box({width = settings.icon_size / 2, height = settings.icon_size / 2,
				corner_radius = settings.icon_size / 4, color = theme.color_accent}, ui = ui)}
		}
	}
	return ui
}

Progress_Config :: struct {
	using box: Box_Config,
	color_fill: Color,
	motion: Maybe(Motion),
}

progress :: proc(value: f32, config: Progress_Config = {}, id: ID = {}, ui: ^Context = nil) {
	settings, theme := widgets_get(ui), theme_get(ui)
	style := config.box
	if style.width == nil {style.width = settings.slider_length}
	if style.height == nil {style.height = settings.scrollbar_width}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.color == nil {style.color = theme.color_surface}
	style.clip = {horizontal = true, vertical = true}
	box(style, id, ui)
	root := resolve_element_id(get_state(ui), {})
	level := clamp(animate(clamp(value, 0, 1), config.motion.? or_else settings.motion, id = root, ui = ui), 0, 1)
	if level > 0 {
		color := config.color_fill != nil ? config.color_fill : Color(theme.color_accent)
		{box({width = percent(level), height = grow(), color = color, corner_radius = style.corner_radius}, ui = ui)}
	}
}

// A disclosure header works with ordinary lexical composition:
// if disclosure("Advanced", &expanded) { ...content... }
disclosure :: proc(label: string, expanded: ^bool, config: Button_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	assert(expanded != nil)
	style := config
	if style.width == nil {style.width = grow()}
	if style.child_alignment.x == nil {style.child_alignment.x = .Left}
	{
		button(style, id, ui)
		widget_text(expanded^ ? "−" : "+", ui = ui)
		widget_text(label, ui = ui)
		if activated(ui = ui) {expanded^ = !expanded^}
	}
	return expanded^
}

// One open section; -1 means all closed.
accordion :: proc{accordion_callbacks, accordion_inline}

Accordion_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	count: int,
	selected: ^int,
	config: Radio_View_Config,
}

@(private, deferred_in = accordion_inline_end)
accordion_inline :: proc(scope: ^Accordion_Scope, count: int, selected: ^int,
	config: Radio_View_Config = {}, id: ID = {}, ui: ^Context = nil,
) {
	accordion_open(scope, count, selected, config, id, ui)
}

@(private)
accordion_inline_end :: proc(scope: ^Accordion_Scope, _: int, _: ^int, _: Radio_View_Config, _: ID, _: ^Context) {
	accordion_close(scope)
}

@(private)
accordion_close :: proc(scope: ^Accordion_Scope) {
	box_close(scope.ui)
	scope^ = {}
}

@(private)
accordion_callbacks :: proc(labels: []string, selected: ^int, draw: Widget_Draw_Proc, data: rawptr = nil,
	config: Radio_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> bool {
	assert(selected != nil && draw != nil)
	scope: Accordion_Scope
	accordion_open(&scope, len(labels), selected, config.view, id, ui)
	before := selected^
	defer accordion_close(&scope)
	for title, index in labels {
		if accordion_section(&scope, index, title) {draw(index, data, ui)}
	}
	return before != selected^
}

@(private)
accordion_open :: proc(scope: ^Accordion_Scope, count: int, selected: ^int,
	config: Radio_View_Config, id: ID, ui: ^Context,
) {
	assert(scope != nil && scope.ui == nil)
	assert(count >= 0 && u64(count) <= u64(max(u32)) && selected != nil)
	selected^ = clamp(selected^, -1, count - 1)
	if item_disabled(config.disabled_items, selected^) {selected^ = -1}
	style := config.box
	style.layout_direction = .TopToBottom
	if style.child_gap == nil {style.child_gap = widgets_get(ui).spacing}
	ui := box_open(style, id, ui)
	root := resolve_element_id(get_state(ui), {})
	scope^ = {ui, root, count, selected, config}
}

// Submit the section header and return whether to submit its contents.
accordion_section :: proc(scope: ^Accordion_Scope, index: int, title: string) -> bool {
	assert(scope.ui != nil && index >= 0 && index < scope.count)
	selected, config, ui := scope.selected, scope.config, scope.ui
	expanded := selected^ == index
	open := disclosure(title, &expanded, {
		disabled = config.disabled || item_disabled(config.disabled_items, index),
	}, id_child(scope.root, "section", u32(index), ui), ui)
	if expanded != (selected^ == index) {selected^ = expanded ? index : -1}
	return open
}

Popup_State :: struct {
	open: bool,
	highlighted: int,
	anchor, root: CLAY.ElementId,
	restore: Element_ID,
	scope: Focus_Scope,
	built: bool,
}

Popup_Config :: struct {
	using box: Box_Config,
	anchor: ID,
}

popup_open :: proc(popup: ^Popup_State, anchor: ID, ui: ^Context = nil) {
	if popup == nil || popup.open || popup.built {return}
	element := resolve_element_id(get_state(ui), anchor)
	if element.id == 0 {return}
	popup.anchor = element
	popup.root = id_child(element, "popup", ui = ui)
	popup.restore = {element.id}
	popup.open = true
}

popup_close :: proc(popup: ^Popup_State, ui: ^Context = nil) {
	if popup == nil || !popup.open {return}
	popup.open = false
	state := get_state(ui)
	if popup.scope.id.id != 0 && state.interaction.scope_active == popup.scope.id {
		state.interaction.scope_active = popup.scope.previous
	}
	if popup.restore.id != 0 {focus_set(CLAY.ElementId{id = popup.restore.id}, ui = ui)}
}

// Place, capture, dismiss, and restore focus for a custom popup.
// Call inside a lexical scope; only draw children when the result is true.
@(deferred_in_out = popup_end)
popup :: proc(state: ^Popup_State, config: Popup_Config = {}, ui: ^Context = nil) -> bool {
	return popup_begin(state, config, ui)
}

@(private)
popup_begin :: proc(popup: ^Popup_State, config: Popup_Config, ui: ^Context) -> bool {
	if popup == nil || popup.built || !popup.open {return false}
	if config.anchor != nil {popup.anchor = resolve_element_id(get_state(ui), config.anchor)}
	if popup.anchor.id == 0 {popup_close(popup, ui); return false}
	if popup.root.id == 0 {popup.root = id_child(popup.anchor, "popup", ui = ui)}
	anchor, found := bounds_get(popup.anchor, ui)
	if !found {popup_close(popup, ui); return false}
	backdrop := id_child(popup.root, "backdrop", ui = ui)
	focused := get_state(ui).interaction.focus.id
	if key_pressed(.Escape, CLAY.ElementId{id = focused.id}, ui) || pointer_pressed(backdrop, ui = ui) {
		popup_close(popup, ui)
		return false
	}
	settings, theme := widgets_get(ui), theme_get(ui)
	screen := viewport_get(ui)
	old, old_found := bounds_get(popup.root, ui)
	width := max(anchor.width, settings.button_width)
	style := config.box
	if style.width == nil {style.width = min(width, screen.x)}
	if style.height == nil {style.height = fit(max = screen.y)}
	size := overlay_size(Sizing{width = style.width, height = style.height}, screen, old, old_found, {width, settings.viewport_height})
	offset := overlay_position(anchor, screen, size)
	popup.scope = focus_scope_begin(popup.root, ui)
	{
		box({
			width = screen.x, height = screen.y,
			floating = {attachTo = .Root, zIndex = 100, clipTo = .None},
		}, backdrop, ui)
		pointer_target(ui = ui)
	}
	style.clip = {horizontal = true, vertical = true}
	if style.padding == nil {style.padding = int(settings.padding)}
	if style.child_gap == nil {style.child_gap = settings.spacing}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.color == nil {style.color = theme.color_background}
	if style.border == nil {style.border = Border{width = settings.border_width, color = theme.color_border}}
	style.layout_direction = .TopToBottom
	style.floating = {attachTo = .Root, offset = offset, zIndex = 101, clipTo = .None}
	box_open(style, popup.root, ui)
	pointer_target(ui = ui)
	popup.built = true
	return true
}

@(private)
popup_end :: proc(popup: ^Popup_State, _: Popup_Config, ui: ^Context, built: bool) {
	if !built {return}
	box_close(ui)
	focus_scope_end(popup.scope, ui)
	popup.built = false
}

@(private)
overlay_size :: proc(sizing: Sizing, screen: [2]f32, old: Bounds, found: bool, fallback: [2]f32) -> [2]f32 {
	size := found ? [2]f32{old.width, old.height} : fallback
	axes := [2]Sizing_Axis{sizing.width, sizing.height}
	for axis, index in axes {
		switch value in axis {
		case int: size[index] = value >= 0 ? f32(value) : screen[index]
		case f32: size[index] = value >= 0 ? value : screen[index]
		case CLAY.SizingAxis:
			switch value.type {
			case .Fixed: size[index] = value.constraints.sizeMinMax.min
			case .Percent: size[index] = value.constraints.sizePercent * screen[index]
			case .Grow: size[index] = clamp(screen[index], value.constraints.sizeMinMax.min, value.constraints.sizeMinMax.max)
			case .Fit: size[index] = clamp(size[index], value.constraints.sizeMinMax.min, value.constraints.sizeMinMax.max)
			}
		}
	}
	return size
}

@(private)
overlay_position :: proc(anchor: Bounds, screen, size: [2]f32, gap: f32 = 0) -> [2]f32 {
	x := clamp(anchor.x, 0, max(screen.x - size.x, 0))
	y := anchor.y + anchor.height + gap
	if y + size.y > screen.y {y = anchor.y - size.y - gap}
	return {x, clamp(y, 0, max(screen.y - size.y, 0))}
}

Tooltip_Config :: struct {
	using box: Box_Config,
	delay: Maybe(f32), // Hover delay; keyboard focus is immediate.
}

tooltip :: proc(message: string, anchor: ID, config: Tooltip_Config = {}, ui: ^Context = nil) {
	target := resolve_element_id(get_state(ui), anchor)
	focused := keyboard_focused(target, ui)
	if !focused && !pointer_hovered(target, ui) {return}
	root := id_child(target, "tooltip", ui = ui)
	if !focused && animate(f32(1), Motion{delay = config.delay.? or_else 0.4},
		from = 0, id = root, ui = ui) < 1 {return}
	bounds, found := bounds_get(target, ui)
	if !found {return}
	settings, theme := widgets_get(ui), theme_get(ui)
	screen := viewport_get(ui)
	old, old_found := bounds_get(root, ui)
	style := config.box
	if style.width == nil {style.width = fit(max = screen.x)}
	size := overlay_size(Sizing{width = style.width, height = style.height}, screen, old, old_found,
		{0, f32(settings.font_size) + f32(settings.padding) * 2})
	offset := overlay_position(bounds, screen, size, f32(settings.spacing))
	if style.padding == nil {style.padding = int(settings.padding)}
	if style.color == nil {style.color = theme.color_surface}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	style.floating = {attachTo = .Root, offset = offset, zIndex = 200, pointerCaptureMode = .Passthrough}
	box(style, root, ui)
	widget_text(message, {wrap_mode = .Words}, ui)
}

Dropdown_Config :: struct {
	using button: Button_Config,
	popup: Popup_Config,
	disabled_items: []bool, // Optional per-option disabled flags.
}

dropdown :: proc(labels: []string, selected: ^int, popup: ^Popup_State,
	config: Dropdown_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> bool {
	assert(selected != nil && popup != nil)
	before := resolve_item_selection(config.disabled_items, selected^, len(labels), 1)
	if selected^ != before {selected^ = before}
	style := config.button
	style.disabled = style.disabled || selected^ < 0
	trigger := open_button(style, id, ui)
	widget_text(selected^ >= 0 ? labels[selected^] : "No options", ui = ui)
	widget_text("˅", ui = ui)
	clicked := !style.disabled && activated(trigger, ui)
	box_close(ui)
	if style.disabled {
		if popup.open {popup_close(popup, ui)}
		return false
	}
	if clicked {
		if popup.open {popup_close(popup, ui)} else {
			popup_open(popup, trigger, ui)
			popup.highlighted = selected^
		}
	}
	panel := config.popup
	if panel.height == nil {
		panel.height = min(f32(len(labels)) * widgets_get(ui).row_height + f32(widgets_get(ui).padding) * 2,
			widgets_get(ui).viewport_height)
	}
	if popup_begin(popup, panel, ui) {
		defer popup_end(popup, panel, ui, true)
		list_id := id_child(popup.root, "choices", ui = ui)
		result := vlist(labels, &popup.highlighted, {
			width = grow(), height = grow(), disabled_items = config.disabled_items,
		}, list_id, ui)
		committed := result.activated
		if !committed && popup.highlighted >= 0 && !item_disabled(config.disabled_items, popup.highlighted) {
			committed = pointer_clicked(id_child(list_id, "row", u32(popup.highlighted), ui = ui), ui = ui)
		}
		if committed && popup.highlighted >= 0 && popup.highlighted < len(labels) &&
			!item_disabled(config.disabled_items, popup.highlighted) {
			if selected^ != popup.highlighted {selected^ = popup.highlighted}
			popup_close(popup, ui)
		}
	}
	return selected^ != before
}

Menu_Item :: struct {
	label: string,
	disabled: bool,
}

// Returns the activated item index, or -1. Disabled commands are skipped.
menu :: proc(title: string, items: []Menu_Item, popup: ^Popup_State,
	config: Dropdown_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> int {
	trigger := open_button(config.button, id, ui)
	widget_text(title, ui = ui)
	clicked := !config.disabled && activated(trigger, ui)
	box_close(ui)
	if config.disabled {
		if popup.open {popup_close(popup, ui)}
		return -1
	}
	if clicked {
		if popup.open {popup_close(popup, ui)} else {popup_open(popup, trigger, ui)}
	}
	panel := config.popup
	settings := widgets_get(ui)
	if panel.height == nil {
		panel.height = min(max(f32(len(items)), 1) * settings.row_height + f32(settings.padding) * 2, settings.viewport_height)
	}
	if !popup_begin(popup, panel, ui) {return -1}
	defer popup_end(popup, panel, ui, true)
	root := id_child(popup.root, "commands", ui = ui)
	box({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 0}, root, ui)
	focusable(ui = ui, gamepad_arrows = true)
	popup.highlighted = clamp(popup.highlighted, 0, max(len(items) - 1, 0))
	direction := 0
	if key_pressed(.Down, root, ui) {direction = 1}
	if key_pressed(.Up, root, ui) {direction = -1}
	home, end := key_pressed(.Home, root, ui), key_pressed(.End, root, ui)
	if len(items) > 0 {
		if direction != 0 {
			popup.highlighted = (popup.highlighted + len(items) + direction) % len(items)
		}
		if home {popup.highlighted = 0; direction = 1}
		if end {popup.highlighted = len(items) - 1; direction = -1}
		for _ in 0 ..< len(items) {
			if !items[popup.highlighted].disabled {break}
			popup.highlighted = (popup.highlighted + (direction < 0 ? len(items) - 1 : 1)) % len(items)
		}
	}
	result := -1
	scroll_id := id_child(root, "scroll", ui = ui)
	viewport := id_child(scroll_id, "viewport", ui = ui)
	info := scroll_get(viewport, ui)
	if info.found && (direction != 0 || home || end) {
		top := f32(popup.highlighted) * settings.row_height
		if top < info.offset.y {info.offset.y = top}
		if top + settings.row_height > info.offset.y + info.viewport.y {
			info.offset.y = top + settings.row_height - info.viewport.y
		}
		scroll_set(info.offset, viewport, ui)
	}
	scrollpane({width = grow(), height = grow(), child_gap = 0, scrollbar_tab_stop = false}, scroll_id, ui)
	for item, index in items {
		row_id := id_child(root, "command", u32(index), ui)
		if !item.disabled && (activated(row_id, ui) ||
			(index == popup.highlighted && activated(root, ui))) {result = index}
		row := Button_Config{width = grow(), height = settings.row_height, pointer_only = true, disabled = item.disabled,
			child_alignment = {x = .Left}}
		if index == popup.highlighted {row.border = Border{width = settings.focus_width, color = theme_get(ui).color_focus_border}}
		button(item.label, row, row_id, ui)
	}
	if result >= 0 {popup_close(popup, ui)}
	return result
}

// Fixed-size or flexible empty layout space. Omitted axes use widget spacing.
spacer :: proc(width: Sizing_Axis = nil, height: Sizing_Axis = nil, ui: ^Context = nil) {
	settings := widgets_get(ui)
	{box({
		width = width != nil ? width : Sizing_Axis(int(settings.spacing)),
		height = height != nil ? height : Sizing_Axis(int(settings.spacing)),
	}, ui = ui)}
}

Separator_Config :: struct {
	using box: Box_Config,
	axis: Axis, // Horizontal line by default.
}

separator :: proc(config: Separator_Config = {}, id: ID = {}, ui: ^Context = nil) {
	style := config.box
	settings := widgets_get(ui)
	if style.width == nil {style.width = config.axis == .Horizontal ? Sizing_Axis(grow()) : Sizing_Axis(settings.border_width)}
	if style.height == nil {style.height = config.axis == .Vertical ? Sizing_Axis(grow()) : Sizing_Axis(settings.border_width)}
	if style.color == nil {style.color = theme_get(ui).color_border}
	{box(style, id, ui)}
}

Image_Mode :: enum { Contain, Cover, Stretch }

Image_Config :: struct {
	using box: Box_Config,
	fit: Image_Mode, // Contain preserves the aspect ratio without cropping.
	focus: Maybe([2]f32), // Defaults to the center.
}

@(private)
widget_axis_length :: proc(axis: Sizing_Axis, fallback: f32) -> f32 {
	switch value in axis {
	case int: return value >= 0 ? f32(value) : fallback
	case f32: return value >= 0 ? value : fallback
	case CLAY.SizingAxis:
		if value.type == .Fixed {return value.constraints.sizeMinMax.min}
	}
	return fallback
}

// A non-interactive image. Returns loading status; missing images reserve space.
// Uses ordinary image boxes, with no widget-specific rendering path.
image :: proc(handle: Image_Handle, config: Image_Config = {}, id: ID = {}, ui: ^Context = nil) -> Image_Status {
	settings := widgets_get(ui)
	entry := image_entry(&get_state(ui).images, handle)
	iw, ih := image_size(handle, ui)
	style := config.box
	status := image_status(handle, ui)
	if style.width == nil && style.height == nil {
		width := settings.content_width
		height := iw > 0 && ih > 0 ? width * ih / iw : settings.viewport_height
		if height > settings.viewport_height {
			width *= settings.viewport_height / height
			height = settings.viewport_height
		}
		style.width, style.height = width, height
	} else if style.width == nil {
		style.width = iw > 0 && ih > 0 ? widget_axis_length(style.height, settings.viewport_height) * iw / ih : settings.content_width
	} else if style.height == nil {
		style.height = iw > 0 && ih > 0 ? widget_axis_length(style.width, settings.content_width) * ih / iw : settings.viewport_height
	}
	if style.child_alignment.x == nil {style.child_alignment.x = .Center}
	if style.child_alignment.y == nil {style.child_alignment.y = .Center}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	style.image = INVALID_IMAGE_HANDLE
	style.clip = {horizontal = true, vertical = true}
	if status != .Failed && style.color == nil {style.color = theme_get(ui).color_surface}
	box(style, id, ui)
	root := resolve_element_id(get_state(ui), {})
	if handle != INVALID_IMAGE_HANDLE && entry != nil {
		bounds, found := bounds_get(root, ui)
		edges := resolve_edges(style.padding)
		width := max((found ? bounds.width : widget_axis_length(style.width, settings.content_width)) - f32(edges.left + edges.right), 0)
		height := max((found ? bounds.height : widget_axis_length(style.height, settings.viewport_height)) - f32(edges.top + edges.bottom), 0)
		if config.fit == .Contain && iw > 0 && ih > 0 {
			scale := min(width / iw, height / ih)
			width, height = iw * scale, ih * scale
		}
		{box({
			width = width, height = height, image = handle, corner_radius = style.corner_radius,
			image_fit = config.fit == .Cover ? Image_Fit.Cover : Image_Fit.Stretch,
			image_focus = config.focus.? or_else [2]f32{0.5, 0.5}, image_zoom = config.image_zoom,
		}, id_child(root, "pixels", ui = ui), ui)}
	}
	return status
}

Icon_Config :: struct {
	using box: Box_Config,
	size: Maybe(f32),
	fit: Image_Mode,
}

icon :: proc(handle: Image_Handle, config: Icon_Config = {}, id: ID = {}, ui: ^Context = nil) -> Image_Status {
	style := config.box
	size := config.size.? or_else widgets_get(ui).icon_size
	assert(size >= 0)
	if style.width == nil {style.width = size}
	if style.height == nil {style.height = size}
	if style.corner_radius == nil {style.corner_radius = 0}
	return image(handle, {box = style, fit = config.fit}, id, ui)
}

Split_Config :: struct {
	using box: Box_Config,
	axis: Axis, // Horizontal means side-by-side panes.
	min_first, min_second, divider_width: Maybe(f32),
	disabled: bool,
}

// Ratio is application-owned. Drag the divider or use arrows/Page keys/Home/End.
split_pane :: proc{split_callbacks, split_inline}

Split_Scope :: struct {
	ui: ^Context,
	root, handle: CLAY.ElementId,
	pane_sizes: [2]f32,
	divider: f32,
	vertical, disabled: bool,
	next: int,
}

@(private, deferred_in = split_inline_end)
split_inline :: proc(scope: ^Split_Scope, ratio: ^f32,
	config: Split_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> bool {
	return split_open(scope, ratio, config, id, ui)
}

@(private)
split_inline_end :: proc(scope: ^Split_Scope, _: ^f32, _: Split_Config, _: ID, _: ^Context) {
	split_close(scope)
}

@(private)
split_close :: proc(scope: ^Split_Scope) {
	assert(scope.next == 2, "submit both split sections")
	box_close(scope.ui)
	scope^ = {}
}

@(private)
split_callbacks :: proc(ratio: ^f32, draw: Widget_Draw_Proc, data: rawptr = nil,
	config: Split_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> bool {
	assert(ratio != nil && draw != nil)
	scope: Split_Scope
	changed := split_open(&scope, ratio, config, id, ui)
	defer split_close(&scope)
	for pane in 0 ..< 2 {
		split_section(&scope)
		draw(pane, data, ui)
	}
	return changed
}

@(private)
split_open :: proc(scope: ^Split_Scope, ratio: ^f32,
	config: Split_Config, id: ID, ui: ^Context,
) -> bool {
	assert(scope != nil && scope.ui == nil)
	assert(ratio != nil)
	settings := widgets_get(ui)
	vertical := config.axis == .Vertical
	style := config.box
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	style.child_gap = 0
	ui := box_open(style, id, ui)
	root := resolve_element_id(get_state(ui), {})
	bounds, found := bounds_get(root, ui)
	padding := resolve_edges(style.padding)
	length := vertical ? widget_axis_length(style.height, found ? bounds.height : settings.viewport_height) :
		widget_axis_length(style.width, found ? bounds.width : settings.content_width)
	length -= vertical ? f32(padding.top + padding.bottom) : f32(padding.left + padding.right)
	divider := config.divider_width.? or_else settings.splitter_width
	assert(divider > 0)
	divider = min(divider, max(length, 0))
	available := max(length - divider, 0)
	first_min, second_min := config.min_first.? or_else settings.row_height, config.min_second.? or_else settings.row_height
	assert(first_min >= 0 && second_min >= 0)
	if first_min + second_min > available {
		scale := available / (first_min + second_min)
		first_min *= scale
		second_min *= scale
	}
	before := available > 0 ? clamp(ratio^, first_min / available, 1 - second_min / available) : 0.5
	next := before
	handle := id_child(root, "divider", ui = ui)
	if !config.disabled && available > 0 {
		delta := pointer_drag_delta(handle, ui)
		next += (vertical ? delta.y : delta.x) / available
		if key_pressed(.Left, handle, ui) || key_pressed(.Up, handle, ui) {next -= 0.01}
		if key_pressed(.Right, handle, ui) || key_pressed(.Down, handle, ui) {next += 0.01}
		if key_pressed(.Page_Up, handle, ui) {next -= 0.1}
		if key_pressed(.Page_Down, handle, ui) {next += 0.1}
		if key_pressed(.Home, handle, ui) {next = 0}
		if key_pressed(.End, handle, ui) {next = 1}
		next = clamp(next, first_min / available, 1 - second_min / available)
	}
	scope^ = {ui, root, handle, {available * next, available * (1 - next)},
		divider, vertical, config.disabled, 0}
	if ratio^ != next {ratio^ = next}
	return next != before
}

// Submit two scopes in order. The divider is inserted before the second.
@(deferred_out = box_close)
split_section :: proc(scope: ^Split_Scope) -> ^Context {
	assert(scope.ui != nil && scope.next < len(scope.pane_sizes))
	ui, vertical, pane := scope.ui, scope.vertical, scope.next
	if pane == 1 {
		theme := theme_get(ui)
		button({
			width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(scope.divider),
			height = vertical ? Sizing_Axis(scope.divider) : Sizing_Axis(grow()),
			disabled = scope.disabled, padding = 0, corner_radius = 0,
			touch_drag = true, gamepad_arrows = true,
			cursor = vertical ? Cursor_Style.Resize_Vertical : Cursor_Style.Resize_Horizontal,
			color = theme.color_border, color_hovered = theme.color_accent,
			color_pressed = theme.color_accent, motion = INSTANT,
		}, scope.handle, ui)
	}
	pane_size := scope.pane_sizes[pane]
	scope.next += 1
	return box_open({
		width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(pane_size),
		height = vertical ? Sizing_Axis(pane_size) : Sizing_Axis(grow()),
		clip = {horizontal = true, vertical = true}, layout_direction = .TopToBottom,
	}, id_child(scope.root, "pane", u32(pane), ui), ui)
}

// Flat tree node: parent = -1 is a root. Children may appear anywhere after
// their parent. Selection and expansion live in application state.
Tree_Node :: struct {
	label: string,
	parent: int,
	disabled: bool,
}

Tree_View_Config :: struct {
	using box: Box_Config,
	indent: Maybe(f32),
	row_height: Maybe(f32),
	disabled: bool,
	multi: ^Multi_Selection,
	cache: ^Tree_Cache,
	color_selected: Color,
}

Tree_Config :: struct {
	using view: Tree_View_Config,
	label_style: Text_Config,
	draw_row: Widget_Draw_Proc,
	row_data: rawptr,
}

Tree_Result :: struct {
	changed: bool,
	activated: bool,
	visible: int,
	first, last: int, // Built row range, in visible order.
}

// Optional caller-owned workspace, one per tree. Each slice needs at least
// len(nodes) entries. Set valid = false after changing parents, disabled
// flags, expansion flags, or storage in place. The widget invalidates on its
// own expand/collapse actions; editing labels does not require invalidation.
Tree_Cache :: struct {
	rows: []int,
	disabled_rows: []bool,
	entries: []Tree_Cache_Node,
	valid: bool,
	source: [^]Tree_Node,
	expansion: [^]bool,
	model: Tree_Model,
}

Tree_Cache_Node :: struct {
	row, depth, first_child: int,
	has_children: bool,
}

@(private)
Tree_Model :: struct {
	rows: []int,
	disabled: []bool,
	entries: []Tree_Cache_Node,
	count: int,
	has_enabled: bool,
}

@(private)
tree_model_build :: proc(model: ^Tree_Model, nodes: []Tree_Node, expanded: []bool, cache: ^Tree_Cache) {
	model.count, model.has_enabled = 0, false
	for node, index in nodes {
		entry := &model.entries[index]
		entry^ = {row = -1, first_child = -1}
		if node.parent >= 0 && node.parent < index {
			parent := &model.entries[node.parent]
			parent.has_children = true
			if parent.row < 0 || !expanded[node.parent] {continue}
			entry.depth = parent.depth + 1
			if !node.disabled && parent.first_child < 0 {parent.first_child = model.count}
		}
		entry.row = model.count
		model.rows[model.count] = index
		model.disabled[model.count] = node.disabled
		model.has_enabled = model.has_enabled || !node.disabled
		model.count += 1
	}
	if cache != nil {
		cache.source = raw_data(nodes)
		cache.expansion = raw_data(expanded)
		cache.model = model^
		cache.valid = true
	}
}

@(private)
tree_model_get :: proc(nodes: []Tree_Node, expanded: []bool, cache: ^Tree_Cache,
	scratch: ^mem.Arena) -> (Tree_Model, bool) {
	count := len(nodes)
	model: Tree_Model
	if cache != nil {
		assert(len(cache.rows) >= count && len(cache.disabled_rows) >= count && len(cache.entries) >= count)
		if cache.valid && raw_data(nodes) == cache.source && raw_data(expanded) == cache.expansion &&
		   len(cache.model.entries) == count {return cache.model, true}
		model = {rows = cache.rows[:count], disabled = cache.disabled_rows[:count], entries = cache.entries[:count]}
	} else {
		offset := scratch.offset
		allocator := mem.arena_allocator(scratch)
		model = {rows = make([]int, count, allocator), disabled = make([]bool, count, allocator),
			entries = make([]Tree_Cache_Node, count, allocator)}
		if len(model.rows) != count || len(model.disabled) != count || len(model.entries) != count {
			scratch.offset = offset
			return {}, false
		}
	}
	tree_model_build(&model, nodes, expanded, cache)
	return model, true
}

@(private)
tree_model_position :: proc(model: Tree_Model, node: int) -> int {
	return node >= 0 && node < len(model.entries) ? model.entries[node].row : -1
}

// Up/Down navigate visible nodes, Right expands or steps into children,
// Left collapses or goes to the parent, Home/End jump. One keyboard stop.
// If uncached workspace runs out, selection is preserved and frame_end returns false.
tree :: proc{tree_labels, tree_inline}

Tree_Scope :: struct {
	body: Widget_Rows,
	root: CLAY.ElementId,
	model: Tree_Model,
	expanded: []bool,
	selected: int,
	disabled: bool,
	indent: f32,
	config: Tree_View_Config,
}

@(private, deferred_in = tree_inline_end)
tree_inline :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, selected: ^int, expanded: []bool,
	config: Tree_View_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> Tree_Result {
	return tree_open(scope, nodes, selected, expanded, config, id, ui)
}

@(private)
tree_inline_end :: proc(scope: ^Tree_Scope, _: []Tree_Node, _: ^int, _: []bool, _: Tree_View_Config, _: ID, _: ^Context) {
	widget_rows_close(&scope.body)
	scope^ = {}
}

// Convert a row from the returned visible range to its index in nodes.
tree_node_index :: proc(scope: ^Tree_Scope, row: int) -> int {
	assert(row >= scope.body.first && row < scope.body.last)
	return scope.model.rows[row]
}

@(deferred_out = box_close)
tree_row :: proc(scope: ^Tree_Scope, row: int, show_marker := true) -> ^Context {
	widget_rows_advance(&scope.body, row)
	ui := scope.body.ui
	node := tree_node_index(scope, row)
	settings, theme := widgets_get(ui), theme_get(ui)
	disabled := scope.disabled || scope.model.disabled[row]
	color: Color = Solid_Color{}
	multi := scope.config.multi
	if multi != nil ? multi.items[node] : node == scope.selected {
		color = scope.config.color_selected != nil ? scope.config.color_selected : Color(theme.color_surface)
	}
	style := Button_Config{
		width = grow(), height = scope.body.height, pointer_only = true, disabled = disabled,
		child_alignment = {x = .Left, y = .Center}, color = color, motion = INSTANT,
		corner_radius = 0, padding = {left = u16(clamp(f32(scope.model.entries[node].depth) * scope.indent,
			0, f32(max(u16)))), right = 1},
	}
	if node == scope.selected && !disabled && keyboard_focused(scope.root, ui) {
		style.border = Border{width = settings.focus_width, color = theme.color_focus_border}
	}
	row_id := id_child(scope.root, "node", u32(node), ui)
	open_button(style, row_id, ui)
	if show_marker {
		marker := "•"
		if scope.model.entries[node].has_children {
			marker = scope.expanded[node] ? "˅" : "›"
			box({width = settings.icon_size, height = grow(), child_alignment = {x = .Center, y = .Center}},
				id_child(row_id, "disclosure", ui = ui), ui)
			if !disabled {pointer_target(ui = ui)}
			widget_text(marker, {font_size = u16(settings.font_size)}, ui)
		} else {
			widget_text(marker, {font_size = u16(settings.font_size)}, ui)
		}
	}
	return ui
}

@(private)
tree_labels :: proc(nodes: []Tree_Node, selected: ^int, expanded: []bool,
	config: Tree_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> Tree_Result {
	scope: Tree_Scope
	result := tree_open(&scope, nodes, selected, expanded, config.view, id, ui)
	defer widget_rows_close(&scope.body)
	for row in result.first ..< result.last {
		tree_row(&scope, row, show_marker = config.draw_row == nil)
		node := tree_node_index(&scope, row)
		if config.draw_row != nil {
			config.draw_row(node, config.row_data, ui)
		} else {
			widget_text(nodes[node].label, config.label_style, ui)
		}
	}
	return result
}

@(private)
tree_open :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, selected: ^int, expanded: []bool,
	config: Tree_View_Config, id: ID, ui: ^Context,
) -> Tree_Result {
	assert(scope != nil && scope.body.ui == nil)
	assert(selected != nil)
	assert(len(expanded) >= len(nodes))
	if config.multi != nil {assert(len(config.multi.items) == len(nodes))}
	settings := widgets_get(ui)
	repaired := len(nodes) == 0 ? -1 : clamp(selected^, 0, len(nodes) - 1)
	row_height := config.row_height.? or_else settings.row_height
	if row_height <= 0 {return {}}
	theme := theme_get(ui)
	style := config.box
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	ui := box_open(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	model, model_ready := tree_model_get(nodes, expanded, config.cache, &state.scratch)
	if !model_ready {
		log_error(
			"Tree: scratch exhausted", "frame rejected",
			"supply Tree_Cache or increase Options.scratch_bytes",
		)
		state.layout.layout_failed = true
		box_close(ui)
		return {}
	}
	visible, visible_disabled := model.rows[:model.count], model.disabled[:model.count]
	disabled := config.disabled || !model.has_enabled
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index,
		disabled = disabled, selection_keys = config.multi != nil, gamepad_arrows = true)
	indent := config.indent.? or_else settings.icon_size
	scroll_id := id_child(root, "scroll", ui = ui)
	viewport_id := id_child(scroll_id, "viewport", ui = ui)
	info := scroll_get(viewport_id, ui)
	view_height := info.found ? info.viewport.y : widget_axis_length(style.height, settings.viewport_height)
	if info.found {
		info.offset.y = clamp(info.offset.y, 0, max(f32(len(visible)) * row_height - view_height, 0))
		scroll_set(info.offset, viewport_id, ui)
	}
	position := tree_model_position(model, repaired)
	if model.has_enabled && position >= 0 && visible_disabled[position] {
		position = resolve_item_selection(visible_disabled, position, len(visible), 1)
		if position >= 0 {repaired = visible[position]}
	}
	if selected^ != repaired {selected^ = repaired}
	before := repaired
	expansion_changed := false
	multi_changed := false
	if !disabled {
		_, multi_changed = row_selection_input(&position, config.multi, visible, visible_disabled, len(visible),
			max(int(view_height / row_height), 1), root, state)
		previous := position
		if key_pressed(.Right, root, ui) && position >= 0 && position < len(visible) && !visible_disabled[position] {
			index := visible[position]
			entry := model.entries[index]
			if !expanded[index] {
				if entry.has_children {expanded[index] = true; expansion_changed = true}
			} else if entry.first_child >= 0 {
				position = entry.first_child
			}
		}
		if key_pressed(.Left, root, ui) && position >= 0 && position < len(visible) && !visible_disabled[position] {
			index := visible[position]
			if model.entries[index].has_children && expanded[index] {
				expanded[index] = false
				expansion_changed = true
			} else {
				child := index
				for parent := nodes[child].parent; parent >= 0 && parent < child; parent = nodes[child].parent {
					if !nodes[parent].disabled && model.entries[parent].row >= 0 {
						position = model.entries[parent].row
						break
					}
					child = parent
				}
			}
		}
		// Apply the new position using the pre-navigation visible order.
		if position >= 0 && position < len(visible) {selected^ = visible[position]}
		if position != previous &&
			selection_apply(config.multi, visible, visible_disabled, len(visible), previous, position, {}) {multi_changed = true}
		if expansion_changed {
			tree_model_build(&model, nodes, expanded, config.cache)
			visible, visible_disabled = model.rows[:model.count], model.disabled[:model.count]
			position = tree_model_position(model, selected^)
		}
		if info.found && position >= 0 && selected^ != before {
			top, bottom := f32(position) * row_height, f32(position + 1) * row_height
			if top < info.offset.y {info.offset.y = top}
			if bottom > info.offset.y + view_height {info.offset.y = bottom - view_height}
			scroll_set(info.offset, viewport_id, ui)
		}
	}
	info.offset.y = clamp(info.offset.y, 0, max(f32(len(visible)) * row_height - view_height, 0))
	if info.found {scroll_set(info.offset, viewport_id, ui)}
	first, last := widget_row_range(info.offset.y, view_height, row_height, len(visible))
	result := Tree_Result{
		activated = !disabled && activated(root, ui),
		visible = len(visible),
		first = first, last = last,
	}
	if !disabled {
		for row in first ..< last {
			node := visible[row]
			row_id := id_child(root, "node", u32(node), ui)
			if visible_disabled[row] {continue}
			if model.entries[node].has_children && activated(id_child(row_id, "disclosure", ui = ui), ui) {
				focus_set(root, visible = false, ui = ui)
				expanded[node] = !expanded[node]
				tree_model_build(&model, nodes, expanded, config.cache)
				visible, visible_disabled = model.rows[:model.count], model.disabled[:model.count]
				info.offset.y = clamp(info.offset.y, 0, max(f32(len(visible)) * row_height - view_height, 0))
				if info.found {scroll_set(info.offset, viewport_id, ui)}
				first, last = widget_row_range(info.offset.y, view_height, row_height, len(visible))
				result.visible, result.first, result.last = len(visible), first, last
				break
			}
			if !activated(row_id, ui) {continue}
			mods := activation_modifiers(row_id, ui)
			if selection_apply(config.multi, visible, visible_disabled, len(visible), position, row, mods) {
				multi_changed = true
			}
			selected^ = node
			position = row
			focus_set(root, visible = false, ui = ui)
			if pointer_clicked(row_id, 2, ui) {result.activated = true}
			break
		}
	}
	scope^ = {widget_rows_open(ui, scroll_id, result.first, result.last, len(visible), row_height),
		root, model, expanded, selected^, disabled, indent, config}
	result.changed = selected^ != before || multi_changed
	return result
}

@(private)
widget_row_range :: proc(offset, viewport, row_height: f32, count: int) -> (first, last: int) {
	first = clamp(int(math.floor(offset / row_height)) - 1, 0, count)
	last = clamp(int(math.ceil((offset + viewport) / row_height)) + 1, first, count)
	return
}

// Sort comparison returns negative when a comes before b.
Table_Compare :: #type proc(a, b: int, column: int, data: rawptr) -> int
Table_Cell_Proc :: #type proc(row, col: int, data: rawptr, ui: ^Context)

Table_Column :: struct {
	title: string,
	width: Maybe(f32), // Omitted columns share the remaining width.
	sortable: bool,
}

// Caller-owned, one per table. Supply storage for row_count indices. Clear
// valid after editing sort keys in place or replacing the storage.
Table_Sort_Cache :: struct {
	order: []int,
	valid: bool,
	count, column: int,
	descending: bool,
	compare: Table_Compare,
	data: rawptr,
}

Table_View_Config :: struct {
	using box: Box_Config,
	columns: []Table_Column,
	order: []int, // Optional display-to-source permutation. Update between submissions.
	row_height: Maybe(f32),
	header_height: Maybe(f32),
	disabled: bool,
	disabled_items: []bool, // Optional per-row disabled flags.
	multi: ^Multi_Selection,
	header_style: Text_Config,
	color_selected: Color,
}

// Compatibility configuration for callback-based tables.
Table_Config :: struct {
	using view: Table_View_Config,
	cell_style: Text_Config,
	compare: Table_Compare,
	sort_cache: ^Table_Sort_Cache,
	data: rawptr,
	draw_cell: Table_Cell_Proc,
}

Table_Result :: struct {
	changed: bool,
	activated: bool,
	sorted: bool,
	first, last: int,
}

@(private)
Table_Sort_Context :: struct {
	column: int,
	descending: bool,
	data: rawptr,
	compare: Table_Compare,
}

@(private)
table_less :: proc(a, b: int, user_data: rawptr) -> bool {
	ctx := cast(^Table_Sort_Context)user_data
	result := ctx.compare(a, b, ctx.column, ctx.data)
	if result == 0 {return a < b}
	return ctx.descending ? result > 0 : result < 0
}

// Application owns selection and sort state; the widget owns hit/scroll behavior.
// Clicking a sortable header toggles direction. Rows are virtualized.
// If sort workspace runs out, selection and sort state are preserved and frame_end returns false.
table :: proc{table_callbacks, table_inline}

Table_Scope :: struct {
	body: Widget_Rows,
	root, row_id: CLAY.ElementId,
	view: Table_View_Config,
	order: []int,
	row_disabled: []bool,
	selected: int,
	disabled: bool,
	auto_width: f32,
	next_column: int,
}

// Submit table_row scopes for the returned [first, last) display range.
// A header click updates sort state; use that state to prepare the next order.
@(private, deferred_in = table_inline_end)
table_inline :: proc(scope: ^Table_Scope, row_count: int, selected: ^int,
	sort_column: ^int, sort_descending: ^bool,
	config: Table_View_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> Table_Result {
	return table_open(scope, row_count, selected, sort_column, sort_descending,
		Table_Config{view = config}, id, ui)
}

@(private)
table_inline_end :: proc(scope: ^Table_Scope, _: int, _: ^int, _: ^int, _: ^bool,
	_: Table_View_Config, _: ID, _: ^Context,
) {
	widget_rows_close(&scope.body)
	scope^ = {}
}

table_row_index :: proc(scope: ^Table_Scope, row: int) -> int {
	assert(row >= scope.body.first && row < scope.body.last)
	return selection_source(scope.order, row)
}

@(deferred_out = box_close)
table_row :: proc(scope: ^Table_Scope, row: int) -> ^Context {
	widget_rows_advance(&scope.body, row)
	ui := scope.body.ui
	index := table_row_index(scope, row)
	scope.row_id = id_child(scope.root, "row", u32(index), ui)
	widget_selection_row(ui, scope.root, scope.row_id,
		index, scope.selected, scope.body.height,
		scope.disabled || item_disabled(scope.row_disabled, row),
		scope.view.multi, scope.view.color_selected, table_style = true)
	scope.next_column = 0
	return ui
}

// Advance one column in the current row. A zero-width column is skipped.
@(deferred_in_out = table_column_end)
table_column :: proc(scope: ^Table_Scope, config: Box_Config = {}, id: ID = {}) -> bool {
	ui := scope.body.ui
	assert(ui != nil && get_state(ui).layout.ui_box_depth == scope.body.depth + 1)
	assert(scope.next_column < len(scope.view.columns))
	index := scope.next_column
	column := scope.view.columns[index]
	scope.next_column += 1
	width := column.width.? or_else scope.auto_width
	if width <= 0 {return false}
	style := config
	style.width, style.height = width, scope.body.height
	element := id
	if element == nil {element = id_child(scope.row_id, "cell", u32(index), ui)}
	box_open(style, element, ui)
	return true
}

@(private)
table_column_end :: proc(scope: ^Table_Scope, _: Box_Config, _: ID, opened: bool) {
	if opened {box_close(scope.body.ui)}
}

@(private)
table_callbacks :: proc(row_count: int, selected: ^int, sort_column: ^int, sort_descending: ^bool,
	config: Table_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> Table_Result {
	sortable := false
	for column in config.columns {sortable = sortable || column.sortable}
	assert(!sortable || config.compare != nil)
	scope: Table_Scope
	result := table_open(&scope, row_count, selected, sort_column, sort_descending, config, id, ui)
	defer widget_rows_close(&scope.body)
	for row in result.first ..< result.last {
		table_row(&scope, row)
		index := table_row_index(&scope, row)
		for _, column in config.columns {
			if table_column(&scope) {
				if config.draw_cell != nil {config.draw_cell(index, column, config.data, ui)}
			}
		}
	}
	return result
}

@(private)
table_open :: proc(scope: ^Table_Scope, row_count: int, selected: ^int,
	sort_column: ^int, sort_descending: ^bool, config: Table_Config, id: ID, ui: ^Context,
) -> Table_Result {
	assert(scope != nil && scope.body.ui == nil)
	assert(row_count >= 0 && row_count <= int(max(u32)) && selected != nil)
	if config.multi != nil {assert(len(config.multi.items) == row_count)}
	assert(sort_column != nil && sort_descending != nil)
	assert(len(config.columns) > 0)
	assert(config.order == nil || len(config.order) == row_count)
	settings, theme := widgets_get(ui), theme_get(ui)
	repaired := row_count == 0 ? -1 : clamp(selected^, 0, row_count - 1)
	sort_before, descending_before := sort_column^, sort_descending^
	sort_baseline := clamp(sort_before, -1, len(config.columns) - 1)
	row_height := config.row_height.? or_else settings.row_height
	if row_height <= 0 {return {}}
	style := config.box
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	ui := box_open(style, id, ui)
	state := get_state(ui)
	root := resolve_element_id(state, {})
	scroll_id := id_child(root, "scroll", ui = ui)
	viewport_id := id_child(scroll_id, "viewport", ui = ui)
	header_height := config.header_height.? or_else settings.row_height
	info := scroll_get(viewport_id, ui)
	bounds, _ := bounds_get(root, ui)
	view_height := info.found ? info.viewport.y :
		max(widget_axis_length(style.height, settings.viewport_height) - header_height, 0)
	auto_width := widget_axis_length(style.width, bounds.width > 0 ? bounds.width : settings.content_width)
	if settings.scrollbar_width > 0 && f32(row_count) * row_height > view_height {
		auto_width -= f32(settings.scrollbar_width) + f32(settings.spacing)
	}
	flex := 0
	for column in config.columns {
		if width, ok := column.width.?; ok {auto_width -= width} else {flex += 1}
	}
	auto_width = max(auto_width, 0) / f32(max(flex, 1))
	headers_disabled := config.disabled || row_count == 0
	next_column, next_descending := sort_baseline, descending_before
	for column, index in config.columns {
		column_id := id_child(root, "column", u32(index), ui)
		if (column.width.? or_else auto_width) > 0 && column.sortable && !headers_disabled && activated(column_id, ui) {
			next_descending = next_column == index && !next_descending
			next_column = index
		}
	}
	order := config.order // nil means source order; no identity array needed.
	row_disabled := config.disabled_items
	position := repaired
	sort_rows := config.compare != nil && next_column >= 0 && config.columns[next_column].sortable
	if sort_rows || order != nil {
		offset := state.scratch.offset
		allocator := mem.arena_allocator(&state.scratch)
		cache := config.sort_cache
		if sort_rows {
			if cache != nil {
				assert(len(cache.order) >= row_count)
				order = cache.order[:row_count]
			} else {order = make([]int, row_count, allocator)}
		}
		remap_disabled := len(config.disabled_items) > 0
		if remap_disabled {row_disabled = make([]bool, row_count, allocator)}
		if len(order) != row_count || (remap_disabled && len(row_disabled) != row_count) {
			state.scratch.offset = offset
			log_error("Table: scratch exhausted", "frame rejected", "increase Options.scratch_bytes")
			state.layout.layout_failed = true
			box_close(ui)
			return {}
		}
		if sort_rows && (cache == nil || !cache.valid || cache.count != row_count ||
		   cache.column != next_column || cache.descending != next_descending ||
		   cache.compare != config.compare || cache.data != config.data) {
			for i in 0 ..< row_count {order[i] = i}
			ctx := Table_Sort_Context{column = next_column, descending = next_descending, data = config.data, compare = config.compare}
			slice.sort_by_with_data(order, table_less, &ctx)
			if cache != nil {
				cache.valid, cache.count, cache.column = true, row_count, next_column
				cache.descending, cache.compare, cache.data = next_descending, config.compare, config.data
			}
		}
		for source, row in order {
			assert(source >= 0 && source < row_count, "Table: order must contain source row indices")
			if source == repaired {position = row}
			if len(row_disabled) > 0 {row_disabled[row] = item_disabled(config.disabled_items, source)}
		}
	}
	position = resolve_item_selection(row_disabled, position, row_count, 1)
	sorted := next_column != sort_baseline || next_descending != descending_before
	if sort_column^ != next_column {sort_column^ = next_column}
	if sort_descending^ != next_descending {sort_descending^ = next_descending}
	before := selection_source(order, position)
	if selected^ != before {selected^ = before}
	disabled := config.disabled || position < 0
	focus_register(&state.interaction, {root.id}, state.layout.ui_clip_current_index,
		disabled = disabled, selection_keys = config.multi != nil, gamepad_arrows = true)
	info.offset.y = clamp(info.offset.y, 0, max(f32(row_count) * row_height - view_height, 0))
	if info.found {scroll_set(info.offset, viewport_id, ui)}
	multi_changed := false
	if !disabled {
		page := max(int(view_height / row_height), 1)
		_, multi_changed = row_selection_input(&position, config.multi, order, row_disabled, row_count, page, root, state)
		if source := selection_source(order, position); selected^ != source {selected^ = source}
		if info.found && position >= 0 && selected^ != before {
			top, bottom := f32(position) * row_height, f32(position + 1) * row_height
			if top < info.offset.y {info.offset.y = top}
			if bottom > info.offset.y + view_height {info.offset.y = bottom - view_height}
			scroll_set(info.offset, viewport_id, ui)
		}
	}
	{
		box({
			width = grow(), height = header_height, layout_direction = .LeftToRight,
			clip = {horizontal = true, childOffset = {-info.offset.x, 0}},
			color = theme.color_surface, corner_radius = 0,
		}, id_child(root, "header", ui = ui), ui)
		for column, index in config.columns {
			column_id := id_child(root, "column", u32(index), ui)
			width := column.width.? or_else auto_width
			if width == 0 {continue}
			header_button := Button_Config{
				width = width, height = header_height, disabled = !column.sortable || headers_disabled,
				color = Solid_Color{}, padding = {left = settings.padding, right = settings.padding},
				child_alignment = {x = .Left}, corner_radius = 0, motion = INSTANT,
			}
			if next_column == index {header_button.color = theme.color_hovered}
			if next_column == index && keyboard_focused(root, ui) {
				header_button.border = Border{width = settings.focus_width, color = theme.color_focus_border}
			}
			title := column.title
			arrow := ""
			if next_column == index {arrow = next_descending ? " ˅" : " ˄"}
			if next_column == index {title = fmt.tprintf("%s%s", title, arrow)}
			button(title, header_button, column_id, ui, config.header_style)
		}
	}
	result := Table_Result{activated = !disabled && activated(root, ui), sorted = sorted, last = row_count}
	if !info.found {
		info.offset = {}
		info.viewport = {settings.content_width, settings.viewport_height}
	}
	result.first, result.last = widget_row_range(info.offset.y, view_height, row_height, row_count)
	if !disabled {
		for row in result.first ..< result.last {
			index := selection_source(order, row)
			row_id := id_child(root, "row", u32(index), ui)
			if item_disabled(row_disabled, row) || !activated(row_id, ui) {continue}
			if selection_apply(config.multi, order, row_disabled, row_count, position, row, activation_modifiers(row_id, ui)) {
				multi_changed = true
			}
			position = row
			selected^ = index
			focus_set(root, visible = false, ui = ui)
			if pointer_clicked(row_id, 2, ui) {result.activated = true}
		}
	}
	scope^ = {
		body = widget_rows_open(ui, scroll_id, result.first, result.last, row_count, row_height, horizontal = true),
		root = root, view = config.view, order = order, row_disabled = row_disabled,
		selected = selected^, disabled = disabled, auto_width = auto_width,
	}
	result.changed = selected^ != before || multi_changed || sorted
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
