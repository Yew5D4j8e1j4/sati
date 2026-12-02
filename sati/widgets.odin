package sati

import CLAY "../clay"
import "core:fmt"
import "core:hash"
import "core:math"
import "core:mem"
import "core:strconv"
import "core:slice"
import "core:strings"
import SDL "vendor:sdl3"
import "core:unicode"
import "core:unicode/utf8"

// Context-wide widget metrics. Raw box/text primitives never consult these.
Widget_Settings :: struct {
	spacing, padding, button_padding, choice_gap: u16,
	choice_height, checkbox_size, radio_size, radio_dot: f32,
	switch_width, switch_height, switch_thumb: f32,
	switch_inset: u16,
	control_height, button_width, row_height, tab_width, content_width, popup_min_width: f32,
	tree_row_height, tree_indent, tree_disclosure_width, table_header_height: f32,
	corner_radius, border_width, focus_width, icon_size: f32,
	scrollbar_width, scrollbar_thumb_width, scrollbar_min_thumb, slider_length, viewport_height: f32,
	slider_hit_size, slider_thumb_length, slider_thumb_width: f32,
	scrollbar_gap: u16,
	slider_padding: u16,
	slider_track_width, slider_step_fraction: f32,
	slider_page_steps: u16,
	scrollbar_step: f32,
	splitter_width, splitter_step, splitter_page_step: f32,
	tab_indicator_height, tab_page_button_size, document_tab_height, segment_height: f32,
	segment_padding, segment_gap: u16,
	font_size, button_font_size: u16,
	button_font: Font,
	motion: Motion,
}

WIDGETS_DEFAULT :: Widget_Settings{
	spacing = 8, padding = 8, button_padding = 13, control_height = 32, popup_min_width = 175,
	choice_gap = 10, choice_height = 28, checkbox_size = 16, radio_size = 16, radio_dot = 6,
	switch_width = 30, switch_height = 16, switch_thumb = 8, switch_inset = 3,
	row_height = 28, tree_row_height = 27, tree_indent = 14, tree_disclosure_width = 18, table_header_height = 30,
	tab_width = 104, content_width = 260, corner_radius = 0,
	border_width = 1, focus_width = 1, icon_size = 14,
	scrollbar_width = 8, scrollbar_thumb_width = 6, scrollbar_min_thumb = 24, slider_length = 200,
	slider_hit_size = 26, slider_thumb_length = 12, slider_thumb_width = 16,
	viewport_height = 240, font_size = 13, button_font_size = 12, motion = SNAPPY,
	slider_padding = 4, slider_track_width = 4, slider_step_fraction = 0.01, slider_page_steps = 10,
	scrollbar_step = 32, splitter_width = 8, splitter_step = 0.01, splitter_page_step = 0.1,
	tab_indicator_height = 2, tab_page_button_size = 28, document_tab_height = 34, segment_height = 26,
	segment_padding = 3, segment_gap = 2,
}

// Mutable defaults for this context. The pointer is valid until deinit.
get_widget_settings :: proc(ui: ^Context = nil) -> ^Widget_Settings {
	state := get_context_state(ui)
	return state != nil ? &state.widgets : nil
}

@(private)
widget_box_close :: proc(ui: ^Context) {
	if ui != nil {box_close(ui)}
}

@(private)
widget_text :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	style := config
	if style.font_size == 0 {style.font_size = get_widget_settings(ui).font_size}
	text(value, style, ui)
}

// Unset size, alignment, radius, motion, and colors use the button defaults.
Control_Colors :: struct {
	color_hovered:     Color,
	color_pressed:     Color,
	color_focused:     Color, // Optional focus fill override; nil leaves the fill alone.
	color_focus_border: Color, // Nil uses the theme. Transparent disables the ring.
}

Button_Variant :: enum { Default, Primary, Ghost, Destructive }

Button_Config :: struct {
	variant:           Button_Variant,
	selected:          Maybe(bool),
	using box:          Box_Config,
	icon:              Image_Handle, // Foreground icon, separate from the box's background image.
	icon_size:         Maybe(f32), // Omitted uses the context icon size.
	loading:           bool,
	using interaction: Interaction_Config,
	using colors: Control_Colors,
	motion:            Maybe(Motion),
}

button :: proc(
	label: string,
	config: Button_Config = {},
	id: ID = {},
	ui: ^Context = nil,
	label_style: Text_Config = {},
) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	_, color, response := open_button(state, config, id, ui, animate_label = label_style.color == nil && (len(label) > 0 || config.icon != INVALID_IMAGE_HANDLE))
	defer box_close(ui)
	if state.layout.layout_failed {return false}
	button_icon(config, label_style.color != nil ? label_style.color : Color(color), ui)
	if len(label) > 0 {button_text(label, color, label_style, ui)}
	return !state.layout.layout_failed && response.activated
}

@(private)
button_content_end :: proc(ui: ^Context, _: Response) {
	if ui != nil {box_close(ui)}
}

@(deferred_out = button_content_end)
button_content :: proc(
	config: Button_Config = {},
	id: ID = {},
	ui: ^Context = nil,
) -> (^Context, Response) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return nil, {}}
	_, color, response := open_button(state, config, id, ui, animate_label = config.icon != INVALID_IMAGE_HANDLE)
	button_icon(config, color, ui)
	return state.ui_context, response
}

@(private)
button_text :: proc(value: string, color: RGBA, config: Text_Config, ui: ^Context) {
	settings := get_widget_settings(ui)
	style := config
	if style.color == nil {style.color = color}
	if style.font == FONT_DEFAULT {style.font = settings.button_font}
	if style.font_size == 0 {style.font_size = settings.button_font_size}
	text(value, style, ui)
}

@(private)
button_icon :: proc(config: Button_Config, color: Color, ui: ^Context) {
	if !config.loading && config.icon == INVALID_IMAGE_HANDLE {return}
	size := config.icon_size.? or_else get_widget_settings(ui).icon_size
	if size == 0 {return}
	if config.loading {
		progress_circle(0, {size = size, stroke_width = max(size / 8, 1), color_fill = color, indeterminate = true}, ui = ui)
	} else {
		box({width = size, height = size, image = config.icon, overlay_color = color}, ui = ui)
	}
}

// Draw themed text without registering a focus or pointer target.
label :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return}
	widget_text(value, config, ui)
}

link :: proc(label: string, url: cstring = nil, id: ID = {}, ui: ^Context = nil,
	disabled := false) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	element := box_open({width = fit(), height = fit(), layout_direction = .TopToBottom}, id, ui)
	defer box_close(ui)
	if element == nil || state.layout.layout_failed {return false}
	response := interact(config = {cursor = .Pointer, disabled = disabled}, ui = ui)
	theme := get_palette(ui)
	color := theme.color_accent
	if disabled {color = theme.color_text_disabled}
	widget_text(label, {color = color}, ui)
	{box({width = grow(), height = f32(1), color = response.hovered || response.focused ? Color(color) : nil}, ui = ui)}
	if !response.activated || state.layout.layout_failed {return false}
	if url != nil && !state.headless && !SDL.OpenURL(url) {
		log_error("SDL: could not open the link", sdl_error(), "")
		return false
	}
	return true
}

@(private)
button_colors :: proc(theme: Theme_Palette, variant: Button_Variant, selected, disabled, hovered, pressed: bool) ->
	(fill, border, label: RGBA) {
	if disabled {return theme.color_sidebar, theme.color_line, theme.color_text_disabled}
	if selected {
		fill = theme.color_selected
		if hovered {fill = theme.color_primary}
		return fill, theme.color_accent_border, theme.color_accent_text
	}
	switch variant {
	case .Default:
		fill, border, label = theme.color_surface, theme.color_border, theme.color_text
		if hovered {fill, border, label = theme.color_hovered, theme.color_border_hovered, theme.color_text_bright}
		if pressed {fill, border = theme.color_pressed, theme.color_menu_border}
	case .Primary:
		fill, border, label = theme.color_primary, theme.color_accent_border, theme.color_accent_text
		if hovered {fill, border = theme.color_primary_hovered, theme.color_accent}
		if pressed {fill = theme.color_primary_pressed}
	case .Ghost:
		label = theme.color_text_secondary
		if hovered {fill, border, label = theme.color_surface, theme.color_line, theme.color_text}
		if pressed {fill = theme.color_pressed}
	case .Destructive:
		fill, border, label = theme.color_danger_fill, theme.color_danger_border, theme.color_danger
		if hovered {fill = theme.color_danger_hovered}
		if pressed {fill = theme.color_danger_pressed}
	}
	return
}

@(private)
open_button :: proc(state: ^State, config: Button_Config, id: ID, ui: ^Context, animate_label := false, toggle_value: ^bool = nil) -> (CLAY.ElementId, RGBA, Response) {
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(state, id)
	if element.id == 0 {return {}, {}, {}}

	settings, theme := state.widgets, get_palette(ui)
	style := button_box_config(config.box, settings)
	interaction_config := config.interaction
	interaction_config.disabled = interaction_config.disabled || config.loading
	response := interact(element, interaction_config, ui)
	focused, hovered := response.focused, response.hovered
	selected, selection := config.selected.?
	if toggle_value != nil {
		selection = true
		selected = toggle_value^ != response.activated
	}
	pressed := !selection && response.held
	fill, stroke, label := button_colors(theme, config.variant, selected, config.disabled, hovered, pressed)
	target: Color = fill
	if !config.disabled && !selected {
		switch {
		case pressed:
			if config.color_pressed != nil {target = config.color_pressed}
		case focused && config.color_focused != nil:
			target = config.color_focused
		case hovered:
			if config.color_hovered != nil {target = config.color_hovered}
		case:
			if config.color != nil {target = config.color}
		}
	}
	style.color = target
	if !selection {
		motion := config.motion.? or_else (settings.motion == INSTANT ? INSTANT : tween(pressed ? 0.035 : 0.110))
		style.color = animate(target, motion, id = element, ui = ui)
		if style.border == nil {stroke = animate(stroke, motion, id = element, ui = ui)}
		if animate_label {label = animate(label, motion, id = element, ui = ui)}
	}
	if style.border == nil {style.border = Border{width = settings.border_width, color = stroke}}

	if pressed && padding_valid(style.padding) {
		padding := resolve_edges(style.padding)
		if padding.bottom > 0 && padding.top < max(u16) {
			padding.top += 1
			padding.bottom -= 1
			style.padding = padding
		}
	}
	configure_box(state, style)
	if state.layout.layout_failed {return {}, {}, {}}
	if focused {
		color := config.color_focus_border != nil ? config.color_focus_border : Color(theme.color_focus_border)
		widget_focus_outline(settings.focus_width, color, 2, ui)
	}
	if toggle_value != nil && !state.interaction.registration_failed {toggle_value^ = selected}
	return element, label, response
}

@(private)
control_box_open :: proc(box: Box_Config, control: Interaction_Config, id: ID, ui: ^Context,
	focus_ring := true,
) -> (CLAY.ElementId, Response) {
	state := require_frame_state(ui)
	if state == nil {return {}, {}}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	element := open_element(state, id)
	if element.id == 0 {return {}, {}}
	style := box
	theme := get_palette(ui)
	if control.disabled {
		tint := theme.color_background
		tint.a = 160
		style.overlay_color = tint
	}
	response := interact(element, control, ui)
	if response.focused && focus_ring {
		style.border = widget_border_add(state, style.border, {width = state.widgets.focus_width, color = theme.color_focus_border})
	}
	configure_box(state, style)
	if state.layout.layout_failed {return {}, {}}
	return element, response
}

@(private)
Chevron_Direction :: enum {Down, Up, Right, Left}

@(private)
widget_chevron :: proc(direction: Chevron_Direction, size: f32, color: Color, ui: ^Context) {
	if size <= 0 {return}
	vertical := direction == .Right || direction == .Left
	unit := size / 14
	box({width = size, height = size, layout_direction = vertical ? .TopToBottom : .LeftToRight}, ui = ui)
	{box({width = vertical ? f32(1) : 3.0 * unit, height = vertical ? 3.0 * unit : f32(1)}, ui = ui)}
	for step in 0 ..< 7 {
		offset := f32(5 + min(step, 6 - step))
		if direction == .Up || direction == .Left {offset = 12 - offset}
		box({width = vertical ? size : unit, height = vertical ? unit : size,
			layout_direction = vertical ? .LeftToRight : .TopToBottom}, ui = ui)
		{box({width = vertical ? offset * unit : unit, height = vertical ? unit : offset * unit}, ui = ui)}
		{box({width = vertical ? 2.0 * unit : unit, height = vertical ? unit : 2.0 * unit, color = color}, ui = ui)}
	}
}

@(private)
widget_check_mark :: proc(size: f32, color: RGBA, ui: ^Context) {
	unit := size / 16
	box({width = size * 0.75, height = size * 0.75, layout_direction = .TopToBottom}, ui = ui)
	{box({width = unit, height = 3.0 * unit}, ui = ui)}
	runs := [8][4]u8{{9, 2, 0, 0}, {8, 3, 0, 0}, {7, 3, 0, 0}, {1, 2, 3, 3},
		{1, 2, 2, 3}, {2, 5, 0, 0}, {3, 3, 0, 0}, {4, 1, 0, 0}}
	for run in runs {
		box({width = grow(), height = unit}, ui = ui)
		{box({width = f32(run[0]) * unit, height = unit}, ui = ui)}
		{box({width = f32(run[1]) * unit, height = unit, color = color}, ui = ui)}
		if run[3] > 0 {
			{box({width = f32(run[2]) * unit, height = unit}, ui = ui)}
			{box({width = f32(run[3]) * unit, height = unit, color = color}, ui = ui)}
		}
	}
}

@(private)
button_box_config :: proc(box: Box_Config, settings := WIDGETS_DEFAULT) -> Box_Config {
	style := box
	if style.width == nil {
		style.width = settings.button_width > 0 ? Sizing_Axis(settings.button_width) : fit()
	}
	if style.height == nil {style.height = settings.control_height}
	if style.child_alignment.x == nil {style.child_alignment.x = .Center}
	if style.child_alignment.y == nil {style.child_alignment.y = .Center}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.padding == nil {
		style.padding = Padding{left = settings.button_padding, right = settings.button_padding, top = 1, bottom = 1}
	}
	if style.child_gap == nil {style.child_gap = settings.spacing}
	return style
}

Toggle_Config :: struct {
	disabled: bool,
	color: Color, // Checked color; nil uses the theme accent.
	label_style: Text_Config,
}

// Returns true when changed. The whole row is one keyboard/pointer target.
Check_State :: enum { Unchecked, Checked, Mixed }

checkbox :: proc{checkbox_configured, checkbox_state}

@(private)
checkbox_configured :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	return choice_bool(label, checked, config, false, id, ui)
}

@(private)
checkbox_state :: proc(label: string, checked: ^Check_State, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	if checked == nil {return false}
	next, changed := choice_widget(label, checked^, config, false, id, ui)
	if changed {checked^ = next}
	return changed
}

toggle :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	return choice_bool(label, checked, config, true, id, ui)
}

@(private)
choice_bool :: proc(label: string, checked: ^bool, config: Toggle_Config, switch_style: bool, id: ID, ui: ^Context) -> bool {
	if checked == nil {return false}
	next, changed := choice_widget(label, checked^ ? .Checked : .Unchecked, config, switch_style, id, ui)
	if changed {checked^ = next == .Checked}
	return changed
}

@(private)
choice_widget :: proc(label: string, checked: Check_State, config: Toggle_Config, switch_style: bool, id: ID, ui: ^Context) -> (Check_State, bool) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return checked, false}
	settings := get_widget_settings(ui)
	size := settings.checkbox_size
	if switch_style {size = settings.switch_height}
	_, response := control_box_open({
		width = fit(), height = max(settings.choice_height, size), child_gap = settings.choice_gap,
		child_alignment = {y = .Center},
	}, {disabled = config.disabled}, id, ui, focus_ring = false)
	defer box_close(ui)
	if state.layout.layout_failed {return checked, false}
	changed := response.activated
	next := checked
	if changed {next = checked == .Checked ? .Unchecked : .Checked}
	marked := next != .Unchecked

	theme := get_palette(ui)
	hovered := response.hovered
	fill: Color = theme.color_input
	stroke := theme.color_border
	if hovered {fill, stroke = theme.color_surface, theme.color_border_hovered}
	if marked {
		fill, stroke = theme.color_primary, theme.color_accent_border
		if config.color != nil {fill = config.color}
	}
	mark := marked ? theme.color_accent_text : theme.color_text_muted
	if config.disabled {
		fill, stroke = theme.color_sidebar, theme.color_line
		mark = theme.color_text_disabled
	}
	track := Box_Config{
		width = switch_style ? settings.switch_width : size, height = size,
		child_alignment = {x = .Center, y = .Center},
		color = fill,
		border = Border{width = settings.border_width, color = stroke},
	}
	if switch_style {
		inset := f32(settings.switch_inset) + settings.border_width
		track.padding = Padding{left = u16(clamp(inset, 0, f32(max(u16))))}
		track.child_alignment.x = .Left
	}
	{
		box(track, ui = ui)
		if response.focused {
			widget_focus_outline(settings.focus_width, theme.color_focus_border, 2, ui)
		}
		if switch_style {
			thumb := settings.switch_thumb
			travel := max(settings.switch_width - 2 * (f32(settings.switch_inset) + settings.border_width) - thumb, 0)
			if marked {box({width = travel, height = thumb}, ui = ui)}
			{box({width = thumb, height = thumb, color = mark}, ui = ui)}
		} else if next == .Mixed {
			box({width = size * 0.55, height = max(size / 8, 1), color = mark}, ui = ui)
		} else if marked {widget_check_mark(size, mark, ui)}
	}
	if len(label) > 0 {
		style := config.label_style
		if config.disabled && style.color == nil {style.color = theme.color_text_disabled}
		widget_text(label, style, ui)
	}
	if state.layout.layout_failed {return checked, false}
	return next, changed
}

toggle_group :: proc(labels: []string, selected: []bool, single := false, config: Button_Config = {},
	id: ID = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || len(labels) != len(selected) ||
	   u64(len(labels)) > u64(max(u32)) {return false}
	box({child_gap = state.widgets.spacing, layout_direction = .LeftToRight}, id, ui)
	root := resolve_element_id(state, {})
	if root.id == 0 {return false}
	changed := false
	for label, index in labels {
		style := config
		style.selected = selected[index]
		if button(label, style, child_id(root, "toggle", u32(index), ui), ui) {
			next := !selected[index]
			if single {
				for &checked in selected {checked = false}
			}
			selected[index] = next
			changed = true
		}
	}
	return changed
}

Tabs_Kind :: enum { Section, Document, Segmented }

Tabs_Config :: struct {
	kind: Tabs_Kind,
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_gap: Maybe(u16),
	child_alignment: Child_Alignment,
	item_width, item_height: Maybe(f32),
	page_button_size: f32,
	page_button_labels: [2]string,
	arrows, right_to_left: bool,
	elide: string,
	disabled: bool,
	disabled_items: []bool, // Optional per-tab disabled flags.
	color_selected: Color,
}

tabs :: proc{tabs_labels, tabs_inline}

Tabs_Scope :: struct {
	kind: Tabs_Kind,
	ui: ^Context,
	root: CLAY.ElementId,
	disabled: bool,
	disabled_items: []bool,
	color_selected: Color,
	count, selected, focused: int,
	width, height, offset, limit: f32,
	widths: []f32,
	content_width, indicator_x, indicator_width, indicator_height, page_size: f32,
	item_padding: Padding,
	page_button_labels: [2]string,
}

@(private, deferred_in_out = tabs_inline_end)
tabs_inline :: proc(scope: ^Tabs_Scope, count: int, selected: ^int, config: Tabs_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> (changed, opened: bool) #optional_ok {
	return tabs_open(scope, count, selected, config, id, ui)
}

@(private)
tabs_inline_end :: proc(scope: ^Tabs_Scope, _: int, _: ^int, _: Tabs_Config, _: ID, _: ^Context, _: bool, opened: bool) {
	if !opened {return}
	tabs_close(scope)
}

@(deferred_in_out = tab_item_end)
tab_item :: proc(scope: ^Tabs_Scope, index: int) -> bool {
	if scope == nil || scope.ui == nil {return false}
	ui := scope.ui
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if index < 0 || index >= scope.count {
		log_error("Sati: invalid widget submission", "invalid tab index", "widget skipped")
		return false
	}
	settings, theme := get_widget_settings(ui), get_palette(ui)
	disabled := scope.disabled || item_disabled(scope.disabled_items, index)
	selected := index == scope.selected
	width := scope.width
	if scope.widths != nil {width = scope.widths[index]}
	style := Box_Config{width = width, height = scope.height, padding = scope.item_padding}
	base: RGBA
	switch scope.kind {
	case .Section:
	case .Document:
		if selected {
			base = theme.color_background
			marker := scope.color_selected != nil ? scope.color_selected : Color(theme.color_accent)
			if disabled {marker = theme.color_border}
			style.border = Border{width = Border_Width{top = settings.tab_indicator_height}, color = marker}
		} else {
			style.border = Border{width = Border_Width{right = settings.border_width}, color = theme.color_line}
		}
	case .Segmented:
		if selected {base = theme.color_hovered}
	}
	if index == scope.focused && !disabled && state.interaction.focus.visible && state.interaction.focus.id.id == scope.root.id {
		style.border = widget_border_add(state, style.border,
			{inset = settings.border_width, width = settings.focus_width, color = theme.color_focus_border})
	}
	element := child_id(scope.root, "tab", u32(index), ui)
	feedback: RGBA
	if !disabled && state.interaction.hovered_target_id.id == element.id {
		feedback = theme.color_border_hovered
		feedback.a *= 0.1
	}
	style.color = color_over(feedback, base)
	control_box_open(button_box_config(style, settings^), {pointer_only = true, disabled = disabled},
		element, ui, focus_ring = false)
	return true
}

@(private)
tab_item_end :: proc(scope: ^Tabs_Scope, _: int, opened: bool) {
	if opened && scope != nil && scope.ui != nil {box_close(scope.ui)}
}

@(private)
tabs_labels :: proc(labels: []string, selected: ^int, config: Tabs_Config = {},
	id: ID = {}, ui: ^Context = nil, label_style: Text_Config = {},
) -> bool {
	scope: Tabs_Scope
	label_style := label_style
	if label_style.font_size == 0 {label_style.font_size = 12}
	label_style.wrap_mode = .None
	changed, opened := tabs_open(&scope, len(labels), selected, config, id, ui, labels, label_style)
	if !opened {return false}
	defer tabs_close(&scope)
	state := get_context_state(ui)
	theme := get_palette(ui)
	for title, index in labels {
		if tab_item(&scope, index) {
			if len(title) == 0 {continue}
			label := title
			style := label_style
			if style.color == nil {
				disabled := scope.disabled || item_disabled(scope.disabled_items, index)
				hovered := !disabled && state.interaction.hovered_target_id.id == resolve_element_id(state, {}).id
				foreground := hovered ? theme.color_text : theme.color_text_muted
				if index == scope.selected {foreground = theme.color_text}
				if disabled {foreground = theme.color_text_disabled}
				style.color = foreground
			}
			if config.elide != "" {
				width := max(scope.width - f32(scope.item_padding.left) - f32(scope.item_padding.right), 0)
				label = tab_label_elide(state, title, config.elide, style, width)
			}
			if len(label) > 0 {widget_text(label, style, ui)}
		}
	}
	return changed
}

@(private)
single_choice_input :: proc(state: ^State, selected: ^int, root: CLAY.ElementId,
	item_name: string, disabled: []bool, count: int, vertical := false) -> bool {
	touched := false
	for &event in state.interaction.input.events {
		if event.kind != .Key_Down || event.target.id != root.id ||
		   event.consumed || event.editing || event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
		#partial switch event.scancode {
		case .LEFT, .UP:
			if event.scancode == .UP && !vertical {continue}
			selected^ = item_find(disabled, (selected^ < 0 ? count : selected^) - 1, count, -1, wrap = true)
		case .RIGHT, .DOWN:
			if event.scancode == .DOWN && !vertical {continue}
			selected^ = item_find(disabled, selected^ + 1, count, 1, wrap = true)
		case .HOME: selected^ = item_find(disabled, 0, count, 1)
		case .END: selected^ = item_find(disabled, count - 1, count, -1)
		case: continue
		}
		touched, event.consumed = true, true
	}
	return single_choice_activation(state, selected, root, item_name, disabled, count) || touched
}

@(private)
single_choice_activation :: proc(state: ^State, selected: ^int, root: CLAY.ElementId,
	item_name: string, disabled: []bool, count: int) -> bool {
	activations := state.interaction.activations[:]
	if len(activations) == 0 {return false}
	latest := -1
	for index in 0 ..< count {
		if item_disabled(disabled, index) {continue}
		element := child_id(root, item_name, u32(index), state.ui_context)
		activation := state.interaction.results[Element_ID{element.id}].activation_index_1based - 1
		if activation > latest {selected^, latest = index, activation}
		if latest == len(activations) - 1 {break}
	}
	if latest < 0 {return false}
	set_focus(root, visible = false, ui = state.ui_context)
	return true
}

@(private)
tabs_input :: proc(state: ^State, selected: ^int, root: CLAY.ElementId, config: Tabs_Config,
	count: int) -> (focused: int, touched: bool) {
	key := Element_ID{root.id}
	baseline := selected^ >= 0 ? selected^ : item_find(config.disabled_items, 0, count, 1)
	focused = baseline
	if state.tab_focus_root == key {
		focused = item_find(config.disabled_items, state.tab_focus_index, count, 1)
	}
	for &event in state.interaction.input.events {
		if event.focus_before != key && event.focus_after == key {focused = baseline}
		if event.target != key || event.consumed || event.editing ||
		   event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
		if event.activated && (event.kind == .Key_Down || event.kind == .Key_Up) {
			if focused >= 0 {selected^ = focused}
		} else if event.kind == .Key_Down {
			#partial switch event.scancode {
			case .LEFT, .RIGHT:
				direction := event.scancode == .LEFT ? -1 : 1
				if config.right_to_left {direction = -direction}
				focused = item_find(config.disabled_items, focused + direction, count, direction, wrap = true)
			case .HOME: focused = item_find(config.disabled_items, 0, count, 1)
			case .END: focused = item_find(config.disabled_items, count - 1, count, -1)
			case: continue
			}
		} else {continue}
		touched, event.consumed = true, true
	}
	if single_choice_activation(state, selected, root, "tab", config.disabled_items, count) {
		focused, touched = selected^, true
	}
	if state.interaction.focus.id == key {state.tab_focus_root, state.tab_focus_index = key, focused}
	return
}

@(private)
tab_label_elide :: proc(state: ^State, value, ellipsis: string, style: Text_Config, width: f32) -> string {
	if width <= 0 {return ""}
	if len(value) > TEXT_SHAPE_BYTE_LIMIT - len(ellipsis) {
		layout_submit_failed(state, "tab label exceeds the text length representation")
		return ""
	}
	measurement := clay_text_config(style)
	if measure_text({length = i32(len(value)), chars = raw_data(value)}, &measurement, state).width <= width {return value}
	if measure_text({length = i32(len(ellipsis)), chars = raw_data(ellipsis)}, &measurement, state).width > width {return ""}
	allocator := scratch_allocator(&state.scratch)
	bytes, error := make([]u8, len(value) + len(ellipsis), allocator)
	if error != nil {
		layout_submit_failed(state, "could not allocate a tab label")
		return ""
	}
	stops: [dynamic]int
	stops.allocator = allocator
	if !text_reserve(&stops, len(value) + 1, TEXT_SHAPE_BYTE_LIMIT + 1) {
		layout_submit_failed(state, "could not allocate tab label boundaries")
		return ""
	}
	text_boundaries_update(&stops, value)
	copy(bytes, value)
	lo, hi := 0, len(stops) - 1
	for lo + 1 < hi {
		middle := lo + (hi - lo) / 2
		end := stops[middle]
		copy(bytes[end:], ellipsis)
		length := end + len(ellipsis)
		fits := measure_text({length = i32(length), chars = raw_data(bytes)}, &measurement, state).width <= width
		copy(bytes[end:length], value[end:min(length, len(value))])
		if fits {lo = middle} else {hi = middle}
	}
	end := stops[lo]
	copy(bytes[end:], ellipsis)
	return string(bytes[:end + len(ellipsis)])
}

@(private)
tabs_open :: proc(scope: ^Tabs_Scope, count: int, selected: ^int,
	config: Tabs_Config, id: ID, ui: ^Context, labels: []string = nil, label_style: Text_Config = {},
) -> (changed, opened: bool) #optional_ok {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false, false}
	if scope == nil || scope.ui != nil || selected == nil || count < 0 || u64(count) > u64(max(u32)) {
		log_error("Sati: invalid widget submission", "invalid tabs scope or value", "widget skipped")
		return false, false
	}
	settings := get_widget_settings(ui)
	width := config.item_width.? or_else settings.tab_width
	height := settings.control_height
	item_padding := Padding{left = settings.button_padding, right = settings.button_padding, top = 1, bottom = 1}
	inset, item_gap: u16
	indicator_height := f32(0)
	switch config.kind {
	case .Section:
		indicator_height = settings.tab_indicator_height
		height = max(height - indicator_height, 0)
	case .Document:
		height = settings.document_tab_height
		item_padding = {left = 11, right = 11}
	case .Segmented:
		height = settings.segment_height
		inset, item_gap = settings.segment_padding, settings.segment_gap
	}
	height = config.item_height.? or_else height
	page_size := config.page_button_size == 0 ? settings.tab_page_button_size : config.page_button_size
	stride := width + f32(item_gap)
	content_width := f32(max(count - 1, 0)) * f32(item_gap) + f32(inset) * 2
	widths: []f32
	if config.elide == "" && len(labels) > 0 {
		error: mem.Allocator_Error
		widths, error = make([]f32, count, scratch_allocator(&state.scratch))
		if error != nil {
			log_error("Tabs: could not allocate tab widths", "allocation failed", "widget skipped")
			return false, false
		}
		measurement := clay_text_config(label_style)
		padding := f32(item_padding.left) + f32(item_padding.right)
		min_width := config.item_width.? or_else 0
		for label, index in labels {
			if len(label) > TEXT_SHAPE_BYTE_LIMIT {
				log_error("Tabs: label exceeds the text length limit", "widget skipped", "")
				return false, false
			}
			measured := measure_text({length = i32(len(label)), chars = raw_data(label)}, &measurement, state).width
			widths[index] = max(min_width, padding + measured)
			content_width += widths[index]
		}
		if state.layout.layout_failed {return false, false}
	} else {
		content_width += f32(count) * width
	}
	if !(width >= 0 && height >= 0 && indicator_height >= 0 && page_size >= 0) ||
	   math.is_inf(width) || math.is_inf(height) || math.is_inf(content_width) ||
	   math.is_inf(indicator_height) || math.is_inf(page_size) {
		log_error("Tabs: invalid geometry", "the item, strip, or page button dimensions are invalid",
			"use finite nonnegative dimensions and a finite total strip width")
		return false, false
	}
	before := selected^ == -1 ? -1 : item_find(config.disabled_items, selected^, count, 1)
	if (width == 0 && widths == nil) || height == 0 || count == 0 {
		if selected^ != before {selected^ = before}
		return false, false
	}
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_gap = config.child_gap, child_alignment = config.child_alignment}
	style.layout_direction = .LeftToRight
	if style.child_alignment.y == nil {style.child_alignment.y = .Center}
	gap := style.child_gap.? or_else settings.spacing
	style.child_gap = gap
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false, false}
	if selected^ != before {selected^ = before}
	root := resolve_element_id(state, {})
	disabled := config.disabled || item_find(config.disabled_items, 0, count, 1) < 0
	interact(root, {disabled = disabled, direction_keys = {.Gamepad}}, ui)
	focused, touched := -1, false
	if !disabled {focused, touched = tabs_input(state, selected, root, config, count)}
	strip := child_id(root, "strip", ui = ui)
	info := get_scroll_info(strip, ui)
	available := info.viewport.x
	if bounds, found := get_bounds(root, ui); found && bounds.width > 0 {
		padding := resolve_edges(style.padding)
		available = max(bounds.width - f32(padding.left) - f32(padding.right), 0)
	}
	viewport_width := available
	overflow := info.found && available > 0 && content_width > available
	page_size = overflow && config.arrows ? min(page_size, height, max((available - 2 * f32(gap) - 1) * 0.5, 0)) : 0
	if page_size >= 1 {
		viewport_width -= 2 * (page_size + f32(gap))
	} else {page_size = 0}
	limit := max(content_width - viewport_width, 0)
	indicator_x := selected^ >= 0 ? f32(selected^) * stride + f32(inset) : 0
	indicator_width := width
	if widths != nil && selected^ >= 0 {
		indicator_x = f32(inset)
		for item_width in widths[:selected^] {indicator_x += item_width + f32(item_gap)}
		indicator_width = widths[selected^]
	}
	reveal := touched ? focused : selected^
	if overflow && reveal >= 0 && (touched || abs(viewport_width - info.viewport.x) > 0.01) {
		item_x := f32(reveal) * stride + f32(inset)
		item_width := width
		if widths != nil {
			item_x = f32(inset)
			for preceding_width in widths[:reveal] {item_x += preceding_width + f32(item_gap)}
			item_width = widths[reveal]
		}
		item_end := min(item_x + item_width, content_width)
		if item_x < info.offset.x || item_width >= viewport_width {info.offset.x = item_x}
		else if item_end > info.offset.x + viewport_width {info.offset.x = item_end - viewport_width}
	} else if page_size > 0 && !config.disabled {
		page := widths != nil ? viewport_width : max(math.floor(viewport_width / stride) * stride, min(stride, viewport_width))
		if info.offset.x > 0 && get_response(child_id(root, "page-back", ui = ui), ui).activated {
			info.offset.x -= page
			set_focus(root, visible = false, ui = ui)
		}
		if info.offset.x < limit && get_response(child_id(root, "page-forward", ui = ui), ui).activated {
			info.offset.x += page
			set_focus(root, visible = false, ui = ui)
		}
	}
	info.offset.x = clamp(info.offset.x, 0, limit)
	items_height := height + f32(inset) * 2
	strip_style := Box_Config{width = grow(), height = items_height + indicator_height, layout_direction = .TopToBottom,
		clip = {horizontal = true, childOffset = -info.offset}, scrollable = !config.disabled}
	theme := get_palette(ui)
	if config.kind == .Document {strip_style.color = theme.color_recessed}
	if config.kind == .Segmented {
		strip_style.color = theme.color_input
		strip_style.border = Border{width = settings.border_width, color = theme.color_line}
	}
	box_open(strip_style, strip, ui)
	scroll_position_write(&state.layout, strip, info.offset)
	box_open({width = content_width, height = items_height, layout_direction = .LeftToRight, child_gap = item_gap,
		padding = int(inset)}, ui = ui)
	scope^ = {kind = config.kind, ui = state.ui_context, root = root, disabled = config.disabled,
		disabled_items = config.disabled_items, color_selected = config.color_selected,
		item_padding = item_padding,
		count = count, selected = selected^, focused = focused, width = width, height = height, offset = info.offset.x,
		limit = limit, widths = widths, content_width = content_width, indicator_x = indicator_x,
		indicator_width = indicator_width, indicator_height = indicator_height,
		page_size = page_size, page_button_labels = config.page_button_labels}
	return selected^ != before, true
}

@(private)
tabs_close :: proc(scope: ^Tabs_Scope) {
	if scope == nil {return}
	ui := scope.ui
	if ui == nil {return}
	defer scope^ = {}
	state := get_context_state(ui)
	if state == nil || !state.in_frame {return}
	box_close(ui) // items
	if scope.selected >= 0 && scope.indicator_height > 0 {
		theme := get_palette(ui)
		box({width = scope.content_width, height = scope.indicator_height, layout_direction = .LeftToRight}, ui = ui)
		{box({width = scope.indicator_x, height = scope.indicator_height}, ui = ui)}
		color := scope.color_selected != nil ? scope.color_selected : Color(theme.color_accent)
		if scope.disabled {color = theme.color_border}
		{box({width = scope.indicator_width, height = scope.indicator_height, color = color}, ui = ui)}
	}
	box_close(ui) // strip
	if scope.page_size > 0 {
		size := scope.page_size
		for direction in 0 ..< 2 {
			previous := direction == 0
			disabled := scope.disabled || (previous ? scope.offset <= 0 : scope.offset >= scope.limit)
			element := child_id(scope.root, previous ? "page-back" : "page-forward", ui = ui)
			title := scope.page_button_labels[direction]
			config := Button_Config{width = size, height = size, padding = 0, pointer_only = true, disabled = disabled}
			if len(title) > 0 {
				button(title, config, element, ui)
			} else {
				button_content(config, element, ui)
				theme := get_palette(ui)
				widget_chevron(previous ? .Left : .Right, min(size, get_widget_settings(ui).icon_size),
					disabled ? theme.color_text_disabled : theme.color_text, ui)
			}
		}
	}
	box_close(ui) // root
}

Axis :: enum { Horizontal, Vertical }

@(private)
bounds_axis :: proc(bounds: Bounds, vertical: bool) -> (origin, length: f32) {
	if vertical {return bounds.y, bounds.height}
	return bounds.x, bounds.width
}

Slider_Mapping :: enum { Linear, Logarithmic }

Slider_Result :: struct {
	changed, captured, released: bool,
}

@(private)
Slider_Drag :: struct {
	id: Element_ID,
	thumb: int,
}

Slider_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	min, max, step: Maybe(f32), // Defaults: 0..1, step = 1% of range.
	axis: Axis,
	mapping: Slider_Mapping,
	right_to_left, disabled: bool,
	color_track, color_fill, color_thumb: Color,
}

@(private)
slider_value :: proc(value, low, high, step: f64) -> f32 {
	// Endpoints remain reachable when the step does not divide the range.
	if math.is_nan(value) || value <= low {return f32(low)}
	if value >= high {return f32(high)}
	if step > 0 {return f32(clamp(low + math.round((value - low) / step) * step, low, high))}
	return f32(value)
}

slider :: proc(value: ^f32, config: Slider_Config = {}, id: ID = {}, ui: ^Context = nil) -> Slider_Result {
	if value == nil {return {}}
	values := [2]f32{value^, value^}
	result := slider_draw(&values, false, config, id, ui)
	if values[0] != value^ {value^ = values[0]}
	return result
}

range_slider :: proc(values: ^[2]f32, config: Slider_Config = {}, id: ID = {}, ui: ^Context = nil) -> Slider_Result {
	if values == nil {return {}}
	return slider_draw(values, true, config, id, ui)
}

@(private)
slider_fraction :: proc(value, low, high: f64, mapping: Slider_Mapping) -> f64 {
	if high <= low {return 0}
	if mapping == .Logarithmic {return (math.ln(value) - math.ln(low)) / (math.ln(high) - math.ln(low))}
	return (value - low) / (high - low)
}

@(private)
slider_at_fraction :: proc(fraction, low, high: f64, mapping: Slider_Mapping) -> f64 {
	if fraction <= 0 {return low}
	if fraction >= 1 {return high}
	if mapping == .Logarithmic {return math.exp(math.ln(low) * (1 - fraction) + math.ln(high) * fraction)}
	return low + fraction * (high - low)
}

@(private)
slider_draw :: proc(values: ^[2]f32, is_range: bool, config: Slider_Config, id: ID, ui: ^Context) -> Slider_Result {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return {}}
	settings := get_widget_settings(ui)
	thumb_size, thumb_width := settings.slider_thumb_length, settings.slider_thumb_width
	track_width := settings.slider_track_width
	low, high := f64(config.min.? or_else 0), f64(config.max.? or_else 1)
	if !(high >= low && thumb_size >= 0 && thumb_width >= 0 && track_width >= 0) ||
	   math.is_inf(low) || math.is_inf(high) || math.is_inf(thumb_size) || math.is_inf(thumb_width) || math.is_inf(track_width) {
		log_error("Slider: invalid geometry or value", "the value range, dimensions, or pointer are invalid",
			"pass a value pointer and use finite bounds and nonnegative dimensions")
		return {}
	}
	if config.mapping == .Logarithmic && low <= 0 {
		log_error("Slider: invalid logarithmic range", "the minimum must be positive", "")
		return {}
	}
	range := high - low
	default_step := range * f64(settings.slider_step_fraction)
	step := config.step.? or_else f32(default_step)
	if !(step >= 0 && default_step >= 0) || math.is_inf(step) || math.is_inf(default_step) {
		log_error("Slider: invalid step", "the step is negative or not finite", "use a finite nonnegative step")
		return {}
	}
	values_before := [2]f32{slider_value(f64(values[0]), low, high, f64(step)), slider_value(f64(values[1]), low, high, f64(step))}
	if is_range && values_before[0] > values_before[1] {values_before[0], values_before[1] = values_before[1], values_before[0]}
	values_next := values_before
	style := Box_Config{sizing = config.sizing, paint = config.paint}
	vertical := config.axis == .Vertical
	if style.width == nil {style.width = vertical ? settings.slider_hit_size : settings.slider_length}
	if style.height == nil {style.height = vertical ? settings.slider_length : settings.slider_hit_size}
	style.padding = int(settings.slider_padding)
	style.child_gap = 0
	style.child_alignment = {x = .Center, y = .Center}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	root, response := control_box_open(style, {disabled = config.disabled, activate_on = .Press, touch_drag = true,
		direction_keys = {.Gamepad}}, id, ui, focus_ring = false)
	defer box_close(ui)
	if state.layout.layout_failed {return {}}
	track_id := child_id(root, "track", ui = ui)
	key := Element_ID{root.id}
	reversed := vertical || config.right_to_left
	thumb_index := 0
	if is_range {
		thumb_index = 1
		if state.slider_drag.id == key {thumb_index = state.slider_drag.thumb}
	}
	released := false
	if !config.disabled && state.interaction.results[key].motion.last_position != nil {
		geometry, found := get_bounds(track_id, ui)
		origin, length := bounds_axis(geometry, vertical)
		if found && length > 0 {
			axis := vertical ? 1 : 0
			for event in state.interaction.input.events {
				press := event.kind == .Pointer_Down && event.target == key
				if !press && event.drag_owner != key {continue}
				released = released || event.kind == .Pointer_Up
				if !press && event.drag_delta[axis] == 0 {continue}
				fraction := clamp((f64(event.position[axis]) - f64(origin)) / f64(length), 0, 1)
				if reversed {fraction = 1 - fraction}
				if is_range && press {
					first := slider_fraction(f64(values_next[0]), low, high, config.mapping)
					last := slider_fraction(f64(values_next[1]), low, high, config.mapping)
					thumb_index = fraction < (first + last) * 0.5 ? 0 : 1
				}
				at := slider_value(slider_at_fraction(fraction, low, high, config.mapping), low, high, f64(step))
				if is_range {
					at = thumb_index == 0 ? min(at, values_next[1]) : max(at, values_next[0])
				}
				values_next[thumb_index] = at
			}
			if is_range && response.captured {state.slider_drag_next = {key, thumb_index}}
		}
	}
	if !config.disabled {
		key_step := step > 0 ? f64(step) : default_step
		for &event in state.interaction.input.events {
			if event.kind != .Key_Down || event.target != key || event.consumed || event.editing ||
			   event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
			index := is_range ? 1 : 0
			value := f64(values_next[index])
			#partial switch event.scancode {
			case .LEFT: value += config.right_to_left && !vertical ? key_step : -key_step
			case .RIGHT: value += config.right_to_left && !vertical ? -key_step : key_step
			case .DOWN: value -= key_step
			case .UP: value += key_step
			case .PAGEDOWN: value -= key_step * f64(settings.slider_page_steps)
			case .PAGEUP: value += key_step * f64(settings.slider_page_steps)
			case .HOME: value = low
			case .END: value = high
			case: continue
			}
			values_next[index] = slider_value(value, low, high, f64(step))
			if is_range {values_next[1] = max(values_next[1], values_next[0])}
			event.consumed, released = true, true
		}
	}
	theme := get_palette(ui)
	track := config.color_track != nil ? config.color_track : Color(theme.color_recessed)
	fill := config.color_fill != nil ? config.color_fill : Color(theme.color_accent_border)
	thumb := config.color_thumb != nil ? config.color_thumb : Color(theme.color_text_secondary)
	motion := settings.motion == INSTANT ? INSTANT : tween(0.110)
	if response.hovered && config.color_fill == nil {fill = theme.color_accent}
	if response.hovered && config.color_thumb == nil {thumb = theme.color_text_bright}
	fill = animate(fill, motion, id = root, ui = ui)
	thumb = animate(thumb, motion, id = root, ui = ui)
	lower := f32(slider_fraction(f64(values_next[0]), low, high, config.mapping))
	upper := lower
	if is_range {upper = f32(slider_fraction(f64(values_next[1]), low, high, config.mapping))}
	if reversed {lower, upper = 1 - upper, 1 - lower}
	boundaries := [4]f32{0, lower, upper, 1}
	colors := [3]Color{track, fill, track}
	segments := 3
	if !is_range {
		boundaries[2] = 1
		colors = reversed ? [3]Color{track, fill, nil} : [3]Color{fill, track, nil}
		segments = 2
	}
	cap_size := Box_Config{width = vertical ? Sizing_Axis(1) : Sizing_Axis(thumb_size / 2),
		height = vertical ? Sizing_Axis(thumb_size / 2) : Sizing_Axis(1)}
	{box(cap_size, ui = ui)}
	{
		box({width = vertical ? Sizing_Axis(track_width) : grow(), height = vertical ? grow() : Sizing_Axis(track_width),
			layout_direction = vertical ? .TopToBottom : .LeftToRight}, track_id, ui)
		for segment in 0 ..< segments {
			length := percent(max(boundaries[segment + 1] - boundaries[segment], 0))
			box({width = vertical ? grow() : length, height = vertical ? length : grow(), color = colors[segment]}, ui = ui)
			if segment == segments - 1 {continue}
			index := is_range && reversed ? 1 - segment : segment
			active := response.captured && index == thumb_index
			thumb_color := active && config.color_thumb == nil ? Color(theme.color_accent_text) : thumb
			box({width = vertical ? thumb_width : thumb_size, height = vertical ? thumb_size : thumb_width, color = thumb_color,
				border = Border{width = settings.border_width, color = active ? theme.color_accent : theme.color_text},
				floating = {attachTo = .Parent, clipTo = .AttachedParent, pointerCaptureMode = .Passthrough,
					attachment = {element = .CenterCenter, parent = vertical ? .CenterBottom : .RightCenter}}}, ui = ui)
			if response.focused && index == (is_range ? 1 : 0) {
				widget_focus_outline(settings.focus_width, theme.color_focus_border, 3, ui)
			}
		}
	}
	{box(cap_size, ui = ui)}
	if state.layout.layout_failed {return {}}
	if values^ != values_next {values^ = values_next}
	return {changed = values_next != values_before, captured = response.captured, released = released}
}

Scrollbar_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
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
	return scrollbar_draw(offset, viewport, content, config, id, ui)
}

@(private)
scrollbar_draw :: proc(offset: ^f32, viewport, content: f32, config: Scrollbar_Config,
	id: ID, ui: ^Context, route_input := true,
) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	settings := get_widget_settings(ui)
	min_thumb := config.min_thumb.? or_else settings.scrollbar_min_thumb
	if offset == nil || !(viewport >= 0 && content >= 0 && min_thumb >= 0 && settings.scrollbar_step >= 0) ||
	   math.is_inf(viewport) || math.is_inf(content) || math.is_inf(min_thumb) || math.is_inf(settings.scrollbar_step) {
		log_error("Scrollbar: invalid geometry or offset", "the dimensions, step, or offset pointer are invalid",
			"pass an offset pointer and use finite nonnegative dimensions and steps")
		return false
	}
	limit := max(content - viewport, 0)
	before := math.is_nan(offset^) ? 0 : clamp(offset^, 0, limit)
	next := before
	vertical := config.axis == .Vertical
	style := Box_Config{sizing = config.sizing, paint = config.paint}
	if style.width == nil {style.width = vertical ? settings.scrollbar_width : settings.slider_length}
	if style.height == nil {style.height = vertical ? settings.slider_length : settings.scrollbar_width}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	style.child_alignment = vertical ? Child_Alignment{x = .Center, y = .Top} : Child_Alignment{x = .Left, y = .Center}
	style.padding = 0
	style.child_gap = 0
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	theme := get_palette(ui)
	if style.color == nil {style.color = theme.color_recessed}
	disabled := config.disabled || limit <= 0 || viewport <= 0
	root, response := control_box_open(style, {disabled = disabled, pointer_only = config.pointer_only, activate_on = .Press,
		touch_drag = true, direction_keys = {.Gamepad},
	}, id, ui)
	defer box_close(ui)
	if state.layout.layout_failed {return false}
	if route_input && !disabled {next = scrollbar_offset(state, root, before, viewport, limit, vertical, ui)}
	bounds, found := get_bounds(root, ui)
	_, previous_length := bounds_axis(bounds, vertical)
	thumb_id := child_id(root, "thumb", ui = ui)
	// Percentages follow the current track size, so resizing the bar does not
	// leave the thumb at a pixel offset from the previous layout.
	length := widget_axis_length(vertical ? style.height : style.width, found ? previous_length : settings.slider_length)
	ratio := content > 0 ? min(viewport / content, 1) : 1
	if length > 0 {ratio = min(max(ratio, min_thumb / length), 1)}
	start := limit > 0 ? next / limit * (1 - ratio) : 0
	{
		spacer := Box_Config{}
		spacer.width = vertical ? Sizing_Axis(1) : Sizing_Axis(percent(start))
		spacer.height = vertical ? Sizing_Axis(percent(start)) : Sizing_Axis(1)
		box(spacer, ui = ui)
	}
	{
		color := theme.color_scroll_thumb
		if response.hovered {color = theme.color_text_subtle}
		if response.captured {color = theme.color_text_secondary}
		color = animate(color, settings.motion == INSTANT ? INSTANT : tween(0.110), id = root, ui = ui)
		cross := settings.scrollbar_thumb_width
		if found {cross = min(cross, vertical ? bounds.width : bounds.height)}
		handle := Box_Config{color = color, corner_radius = settings.corner_radius}
		handle.width = vertical ? Sizing_Axis(cross) : Sizing_Axis(percent(ratio))
		handle.height = vertical ? Sizing_Axis(percent(ratio)) : Sizing_Axis(cross)
		box(handle, thumb_id, ui)
	}
	{
		spacer := Box_Config{}
		spacer.width = vertical ? Sizing_Axis(1) : Sizing_Axis(grow())
		spacer.height = vertical ? Sizing_Axis(grow()) : Sizing_Axis(1)
		box(spacer, ui = ui)
	}
	if state.layout.layout_failed {return false}
	if offset^ != next {offset^ = next}
	return next != before
}

@(private)
bounded_drag_step :: proc(value: f64, pointer, delta: f32, track: [2]f32, limits: [2]f64) -> f64 {
	pointer_before := clamp(pointer - delta, track.x, track.y)
	pointer_after := clamp(pointer, track.x, track.y)
	return clamp(value + (f64(pointer_after) - f64(pointer_before)), limits.x, limits.y)
}

@(private)
apply_axis_keys :: proc(state: ^State, id: Element_ID, value, step, page, low, high: f32) -> f32 {
	value_next := clamp(value, low, high)
	interaction := &state.interaction
	index := get_target_index(interaction, id)
	if index >= 0 && interaction.targets[index].disabled {return value_next}
	for &event in interaction.input.events {
		if event.kind != .Key_Down || event.target != id || event.consumed ||
		   event.editing || event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
		#partial switch event.scancode {
		case .LEFT, .UP: value_next -= step
		case .RIGHT, .DOWN: value_next += step
		case .PAGEUP: value_next -= page
		case .PAGEDOWN: value_next += page
		case .HOME: value_next = low
		case .END: value_next = high
		case: continue
		}
		value_next = clamp(value_next, low, high)
		event.consumed = true
	}
	return value_next
}

@(private)
scrollbar_offset :: proc(state: ^State, root: CLAY.ElementId, offset, viewport, limit: f32,
	vertical: bool, ui: ^Context,
) -> f32 {
	offset_next := offset
	settings := &state.widgets
	bounds, found := get_bounds(root, ui)
	track_origin, previous_length := bounds_axis(bounds, vertical)
	thumb_id := child_id(root, "thumb", ui = ui)
	if found {
		thumb_bounds, thumb_found := get_bounds(thumb_id, ui)
		origin, thumb_length := bounds_axis(thumb_bounds, vertical)
		travel := previous_length - thumb_length
		key := Element_ID{root.id}
		if thumb_found && travel > 0 && state.interaction.results[key].motion.last_position != nil {
			axis := vertical ? 1 : 0
			track := [2]f32{track_origin, track_origin + previous_length}
			limits := [2]f64{0, f64(travel)}
			scale := f64(travel) / f64(limit)
			thumb_offset_before := f64(offset) * scale
			thumb_offset := thumb_offset_before
			for event in state.interaction.input.events {
				pointer_position := event.position[axis]
				if event.kind == .Pointer_Down && event.target == key {
					thumb_origin := f64(origin) + thumb_offset - thumb_offset_before
					if f64(pointer_position) < thumb_origin {thumb_offset -= f64(viewport) * scale}
					if f64(pointer_position) > thumb_origin + f64(thumb_length) {thumb_offset += f64(viewport) * scale}
					thumb_offset = clamp(thumb_offset, limits.x, limits.y)
				} else if event.drag_owner == key {
					thumb_offset = bounded_drag_step(thumb_offset, pointer_position, event.drag_delta[axis], track, limits)
				}
			}
			if thumb_offset != thumb_offset_before {offset_next = f32(thumb_offset / scale)}
		}
	}
	return apply_axis_keys(state, {root.id}, offset_next, settings.scrollbar_step, viewport, 0, limit)
}

Scroll_Pane_Config :: struct {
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
@(deferred_in_out = scroll_pane_scope_end)
scroll_pane :: proc(config: Scroll_Pane_Config = {}, id: ID = {}, ui: ^Context = nil) -> ^Context {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return nil}
	return scroll_pane_open(state, config, id)
}

@(private)
scroll_pane_open :: proc(state: ^State, config: Scroll_Pane_Config, id: ID, offset_prepared := false) -> ^Context {
	ui := state.ui_context
	settings := &state.widgets
	style := config.box
	if style.width == nil {style.width = grow()}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	style.child_gap = settings.scrollbar_gap
	box_open(style, id, ui)
	root := resolve_element_id(state, {})
	viewport_id := CLAY.ElementId{}
	if root.id != 0 {viewport_id = child_id(root, "viewport", ui = ui)}
	if viewport_id.id != 0 && !offset_prepared {scroll_pane_input(viewport_id, config, ui)}
	box_open({width = grow(), height = grow(), child_gap = settings.scrollbar_gap}, ui = ui)
	box_open({
		width = grow(), height = grow(), child_gap = config.child_gap, scrollable = true,
		layout_direction = config.layout_direction.? or_else CLAY.LayoutDirection.TopToBottom,
		clip = {
			horizontal = config.horizontal,
			vertical = config.vertical.? or_else true,
			childOffset = -get_scroll_info(viewport_id, ui).offset,
		},
	}, viewport_id, ui)
	return state.ui_context
}

@(private)
scroll_pane_scope_end :: proc(config: Scroll_Pane_Config, id: ID, _: ^Context, opened: ^Context) {
	if opened != nil {scroll_pane_end(config, id, opened)}
}

@(private)
scroll_pane_end :: proc(config: Scroll_Pane_Config, _: ID, ui: ^Context) {
	state := get_context_state(ui)
	if state == nil || !state.in_frame {return}
	settings := &state.widgets
	if state.layout.layout_failed {
		for _ in 0 ..< 3 {box_close(ui)}
		return
	}
	viewport_id := resolve_element_id(state, {})
	info := get_scroll_info(viewport_id, ui)
	box_close(ui) // viewport
	available, vertical_bar, horizontal_bar := scroll_pane_bars(info, viewport_id, config, ui)
	gap := f32(settings.scrollbar_gap)
	reserve := settings.scrollbar_width + gap
	vertical_id := child_id(viewport_id, "vertical-bar", ui = ui)
	horizontal_id := child_id(viewport_id, "horizontal-bar", ui = ui)
	pointer_only := !(config.scrollbar_tab_stop.? or_else true)
	offset := info.offset
	if vertical_bar {
		height := max(available.y - (horizontal_bar ? reserve : 0), 0)
		scrollbar_draw(&offset.y, height, info.content.y, {
			width = settings.scrollbar_width, height = grow(), axis = .Vertical, pointer_only = pointer_only,
		}, vertical_id, ui, route_input = false)
	}
	box_close(ui) // body
	if horizontal_bar {
		width := max(available.x - (vertical_bar ? reserve : 0), 0)
		scrollbar_draw(&offset.x, width, info.content.x, {
			width = grow(), height = settings.scrollbar_width, pointer_only = pointer_only,
		}, horizontal_id, ui, route_input = false)
	}
	box_close(ui) // outer
}

@(private)
scroll_pane_bars :: proc(info: Scroll_Info, viewport_id: CLAY.ElementId, config: Scroll_Pane_Config, ui: ^Context) -> (available: [2]f32, vertical_bar, horizontal_bar: bool) {
	settings := get_widget_settings(ui)
	bars := config.bars.? or_else true
	allow_vertical := settings.scrollbar_width > 0 && (config.vertical.? or_else true) && (config.vertical_bar.? or_else bars)
	allow_horizontal := settings.scrollbar_width > 0 && config.horizontal && (config.horizontal_bar.? or_else bars)
	vertical_id := child_id(viewport_id, "vertical-bar", ui = ui)
	horizontal_id := child_id(viewport_id, "horizontal-bar", ui = ui)
	// Recover the space reserved by last layout's bars before deciding which
	// ones are needed. Otherwise two bars can keep each other visible.
	available = info.viewport
	gap := f32(settings.scrollbar_gap)
	if bar, found := get_bounds(vertical_id, ui); found {available.x += bar.width + gap}
	if bar, found := get_bounds(horizontal_id, ui); found {available.y += bar.height + gap}
	reserve := settings.scrollbar_width + gap
	vertical_bar = allow_vertical && info.found && info.content.y > available.y
	horizontal_bar = allow_horizontal && info.found && info.content.x > available.x
	if vertical_bar && allow_horizontal && info.content.x > available.x - reserve {horizontal_bar = true}
	if horizontal_bar && allow_vertical && info.content.y > available.y - reserve {vertical_bar = true}
	return
}

@(private)
scroll_pane_input :: proc(viewport: CLAY.ElementId, config: Scroll_Pane_Config, ui: ^Context) -> Scroll_Info {
	state := require_frame_state(ui)
	if state == nil {return {}}
	info := get_scroll_info(viewport, ui)
	if !info.found {return info}
	if state.layout.restore_scroll {return info}
	bars := config.bars.? or_else true
	if state.widgets.scrollbar_width <= 0 {return info}
	for axis in 0 ..< 2 {
		vertical := axis == 1
		if vertical {
			if !(config.vertical.? or_else true) || !(config.vertical_bar.? or_else bars) {continue}
		} else if !config.horizontal || !(config.horizontal_bar.? or_else bars) {continue}
		limit := max(info.content[axis] - info.viewport[axis], 0)
		if limit <= 0 || info.viewport[axis] <= 0 {continue}
		bar := child_id(viewport, vertical ? "vertical-bar" : "horizontal-bar", ui = ui)
		info.offset[axis] = scrollbar_offset(state, bar, info.offset[axis], info.viewport[axis], limit, vertical, ui)
	}
	set_scroll_offset(info.offset, viewport, ui)
	return info
}

@(private)
item_disabled :: proc(items: []bool, index: int) -> bool {
	return index >= 0 && index < len(items) && items[index]
}

@(private)
item_find :: proc(disabled: []bool, index, count, direction: int, display_to_source: []int = nil, wrap := false) -> int {
	if count <= 0 {return -1}
	step := direction >= 0 ? 1 : -1
	start := index
	if wrap {
		start = index % count
		if start < 0 {start += count}
	} else {
		start = clamp(index, 0, count - 1)
	}
	for candidate := start; candidate >= 0 && candidate < count; candidate += step {
		if !item_disabled(disabled, selection_source(display_to_source, candidate)) {return candidate}
	}
	if wrap {
		candidate := step > 0 ? 0 : count - 1
		for candidate != start {
			if !item_disabled(disabled, selection_source(display_to_source, candidate)) {return candidate}
			candidate += step
		}
	} else {
		for candidate := start - step; candidate >= 0 && candidate < count; candidate -= step {
			if !item_disabled(disabled, selection_source(display_to_source, candidate)) {return candidate}
		}
	}
	return -1
}

List_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	row_height: f32, // Fixed rows; 0 defaults to 32.
	item_offsets: []f32,
	offsets_revision: u64,
	load_more_threshold: int,
	horizontal, disabled: bool,
	disabled_items: []bool, // Optional per-row disabled flags.
	multi: ^Multi_Selection,
	color_selected: Color,
}

// Optional caller-owned selection. Items are indexed in source order, even
// when a widget sorts or hides rows. The widget maintains the range anchor.
Multi_Selection :: struct {
	items: []bool,
	anchor: Maybe(int),
}

@(private)
selection_source :: proc(display_to_source: []int, row: int) -> int {
	return display_to_source != nil && row >= 0 ? display_to_source[row] : row
}

@(private)
selection_apply :: proc(multi: ^Multi_Selection, display_to_source: []int, disabled: []bool, count, previous, row: int,
	modifiers: SDL.Keymod) -> bool {
	if multi == nil || row < 0 {return false}
	source := selection_source(display_to_source, row)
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
			if item != value {item = value; changed = true}
		}
		return changed
	}
	anchor_source := multi.anchor.? or_else selection_source(display_to_source, previous >= 0 ? previous : row)
	anchor := -1
	if display_to_source == nil {
		if anchor_source >= 0 && anchor_source < count {anchor = anchor_source}
	} else {
		for index, i in display_to_source {if index == anchor_source {anchor = i; break}}
	}
	if anchor < 0 {anchor = previous >= 0 ? previous : row}
	multi.anchor = selection_source(display_to_source, anchor)
	first, last := min(anchor, row), max(anchor, row)
	changed := false
	if !toggle {
		// A selected item outside the new range is also a change. Compare
		// counts before clearing, so reapplying the same range is a no-op.
		current, retained, desired := 0, 0, 0
		for item in multi.items {if item {current += 1}}
		for index in first ..= last {
			if item_disabled(disabled, selection_source(display_to_source, index)) {continue}
			desired += 1
			if multi.items[selection_source(display_to_source, index)] {retained += 1}
		}
		changed = current != retained || retained != desired
		if !changed {return false}
		for &item in multi.items {item = false}
	}
	for index in first ..= last {
		if item_disabled(disabled, selection_source(display_to_source, index)) {continue}
		item := &multi.items[selection_source(display_to_source, index)]
		if toggle && !item^ {changed = true}
		item^ = true
	}
	return changed
}

@(private)
row_selection_input :: proc(row: ^int, multi: ^Multi_Selection, display_to_source: []int, disabled: []bool, count, page: int,
	root: CLAY.ElementId, state: ^State, horizontal := false) -> (navigated, changed: bool) {
	input := &state.interaction.input
	for &event in input.events {
		if event.kind != .Key_Down || event.consumed || event.editing || event.target.id != root.id {continue}
		chord := multi != nil && selection_chord(event.scancode, event.modifiers)
		if event.modifiers & KEY_SHORTCUT_MODIFIERS != {} && !chord {continue}
		previous := row^
		#partial switch event.scancode {
		case .UP, .LEFT:
			if event.scancode == .LEFT && !horizontal {continue}
			row^ = item_find(disabled, row^ - 1, count, -1, display_to_source)
		case .DOWN, .RIGHT:
			if event.scancode == .RIGHT && !horizontal {continue}
			row^ = item_find(disabled, row^ + 1, count, 1, display_to_source)
		case .PAGEUP: row^ = item_find(disabled, row^ - page, count, -1, display_to_source)
		case .PAGEDOWN: row^ = item_find(disabled, min(row^, max(count - page, 0)) + page, count, 1, display_to_source)
		case .HOME: row^ = item_find(disabled, 0, count, 1, display_to_source)
		case .END: row^ = item_find(disabled, count - 1, count, -1, display_to_source)
		case .A, .SPACE:
			if !chord {continue}
			event.consumed = true
			if event.repeat {continue}
			if event.scancode == .SPACE {
				if row^ >= 0 && !item_disabled(disabled, selection_source(display_to_source, row^)) &&
					selection_apply(multi, display_to_source, disabled, count, row^, row^, event.modifiers) {changed = true}
			} else {
				for index in 0 ..< count {
					if item_disabled(disabled, selection_source(display_to_source, index)) {continue}
					item := &multi.items[selection_source(display_to_source, index)]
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
			if selection_apply(multi, display_to_source, disabled, count, previous, row^, event.modifiers) {changed = true}
		}
	}
	return
}

// Shared scroll geometry for list, tree and table submissions. The root box
// is opened by the caller and closed here with the scroll_pane.
@(private)
Widget_Rows :: struct {
	ui: ^Context,
	config: Scroll_Pane_Config,
	depth: int,
	row_begin, row_end, row_next, row_count: int,
	height: f32,
	width: Sizing_Axis,
	offsets: []f32,
	horizontal: bool,
}

@(private)
widget_rows_height :: proc(info: Scroll_Info, style: Box_Config, fallback: f32, reserved: f32 = 0) -> f32 {
	if info.found {return info.viewport.y}
	padding := resolve_edges(style.padding)
	return max(widget_axis_length(style.height, fallback) - f32(padding.top) - f32(padding.bottom) - reserved, 0)
}

@(private)
widget_rows_page :: proc(view_height, height: f32, count: int) -> int {
	return int(clamp(f64(view_height) / f64(height), 1, f64(max(count, 1))))
}

@(private)
widget_rows_range :: proc(info: Scroll_Info, viewport: CLAY.ElementId, extent, size: f32,
	count, reveal: int, layout: ^Layout, offsets: []f32 = nil, horizontal := false,
) -> (first, last: int) {
	axis := horizontal ? 0 : 1
	scroll := info.offset
	if info.found && reveal >= 0 {
		start, end := f32(reveal) * size, f32(reveal + 1) * size
		if offsets != nil {start, end = offsets[reveal], offsets[reveal + 1]}
		scroll[axis] = clamp(scroll[axis], min(end - extent, start), start)
	}
	total := offsets != nil ? offsets[count] : f32(count) * size
	scroll[axis] = clamp(scroll[axis], 0, max(total - extent, 0))
	if info.found && scroll != info.offset {scroll_position_write(layout, viewport, scroll)}
	if offsets != nil {
		low, at_start := slice.binary_search(offsets, scroll[axis])
		high, _ := slice.binary_search(offsets, scroll[axis] + extent)
		first = max(low - (at_start ? 1 : 2), 0)
		last = min(high + 1, count)
	} else {
		first = int(clamp(math.floor(f64(scroll[axis]) / f64(size)) - 1, 0, f64(count)))
		last = int(clamp(math.ceil((f64(scroll[axis]) + f64(extent)) / f64(size)) + 1, f64(first), f64(count)))
	}
	return
}

@(private)
widget_row_select :: proc(selected, position: ^int, multi: ^Multi_Selection, display_to_source: []int,
	disabled: []bool, count, row: int, result: Interaction_Result, root: CLAY.ElementId,
	multi_changed, activated_row: ^bool, state: ^State,
) {
	modifiers := state.interaction.activations[result.activation_index_1based - 1].modifiers
	if selection_apply(multi, display_to_source, disabled, count, position^, row, modifiers) {
		multi_changed^ = true
	}
	if position^ != row {position^ = row}
	source := selection_source(display_to_source, row)
	if selected^ != source {selected^ = source}
	set_focus(root, visible = false, ui = state.ui_context)
	if result.click_count >= 2 {activated_row^ = true}
}

@(private)
open_row_view :: proc(
	state: ^State, scroll_id: ID, first, last, count: int, height: f32, table_width: Maybe(f32) = nil,
	offsets: []f32 = nil, horizontal := false,
) -> Widget_Rows {
	config := Scroll_Pane_Config{
		width = grow(), height = grow(), layout_direction = horizontal ? CLAY.LayoutDirection.LeftToRight : .TopToBottom,
		child_gap = 0, horizontal = horizontal || table_width != nil, vertical = !horizontal, scrollbar_tab_stop = false,
	}
	scroll_pane_open(state, config, scroll_id, offset_prepared = true)
	depth := layout_box_depth(&state.layout)
	return {ui = state.ui_context, config = config, depth = depth, row_begin = first, row_end = last, row_count = count, height = height,
		width = table_width != nil ? Sizing_Axis(table_width.?) : grow(), offsets = offsets, horizontal = horizontal}
}

@(private)
advance_to_row :: proc(rows: ^Widget_Rows, position: int) -> ^State {
	state := widget_scope_at_depth(rows.ui, rows.depth)
	if state == nil || state.layout.layout_failed {return nil}
	if position < max(rows.row_begin, rows.row_next) || position >= rows.row_end {
		log_error("Rows: invalid position", "row skipped", "submit visible rows in ascending order")
		return nil
	}
	submit_row_gap(rows, position)
	rows.row_next = position + 1
	return state
}

@(private)
submit_row_gap :: proc(rows: ^Widget_Rows, end: int) {
	if end > rows.row_next {
		extent := rows.offsets != nil ? rows.offsets[end] - rows.offsets[rows.row_next] : f32(end - rows.row_next) * rows.height
		if rows.horizontal {box({width = extent, height = grow()}, ui = rows.ui)}
		else {box({width = rows.width, height = extent}, ui = rows.ui)}
	}
}

@(private)
close_row_view :: proc(rows: ^Widget_Rows) {
	if rows.ui == nil {return}
	defer rows^ = {}
	if widget_scope_at_depth(rows.ui, rows.depth) == nil {return}
	submit_row_gap(rows, rows.row_count)
	scroll_pane_end(rows.config, {}, rows.ui)
	box_close(rows.ui)
}

@(private)
widget_selection_row :: proc(state: ^State, root, row: CLAY.ElementId, box: Box_Config,
	selected, cursor, disabled: bool, color_selected: Color, header_focused := false) -> RGBA {
	ui := state.ui_context
	settings, theme := &state.widgets, get_palette(ui)
	focused := !disabled && (state.interaction.focus.id.id == root.id || header_focused)
	response := interact(row, {pointer_only = true, disabled = disabled}, ui)
	hovered := response.hovered
	style := box
	style.corner_radius = 0
	style.child_alignment.y = .Center
	foreground := theme.color_text_secondary
	if selected {
		style.color = theme.color_selection_inactive
		style.border = Border{width = settings.border_width, color = theme.color_line}
		if focused {
			style.color = theme.color_selected
			if color_selected != nil {style.color = color_selected}
			stroke := hovered ? theme.color_accent_border : theme.color_selected_border
			style.border = Border{width = settings.border_width, color = stroke}
			foreground = theme.color_accent_text
		}
	} else if hovered {
		style.color, foreground = theme.color_surface, theme.color_text
	}
	if focused && cursor && (state.interaction.focus.visible && state.interaction.focus.id.id == root.id) {
		style.border = widget_border_add(state, style.border, {inset = settings.border_width,
			width = settings.focus_width, color = theme.color_focus_border})
	}
	if disabled {foreground = theme.color_text_disabled}
	box_open(style, row, ui)
	return foreground
}

@(private)
MODEL_RETENTION_FRAMES :: 120

@(private)
TEXT_FIELD_RETENTION_NS :: 2_000_000_000

@(private)
widget_models_prune :: proc(state: ^State, release_all := false) {
	for i := len(state.list_metrics) - 1; i >= 0; i -= 1 {
		if release_all || state.frame_number - state.list_metrics[i].touched > MODEL_RETENTION_FRAMES {
			unordered_remove(&state.list_metrics, i)
		}
	}
	for i := len(state.tree_models) - 1; i >= 0; i -= 1 {
		model := &state.tree_models[i]
		if !release_all && state.frame_number - model.touched <= MODEL_RETENTION_FRAMES {continue}
		delete(model.entries)
		delete(model.rows)
		delete(model.pending_children)
		delete(model.disabled)
		unordered_remove(&state.tree_models, i)
	}
	for i := len(state.table_models) - 1; i >= 0; i -= 1 {
		model := &state.table_models[i]
		if !release_all && state.frame_number - model.touched <= MODEL_RETENTION_FRAMES {continue}
		delete(model.mappings)
		unordered_remove(&state.table_models, i)
	}
}

List_Result :: struct {
	opened: bool,
	changed: bool,
	activated: bool, // Enter/Space on the list or a double-click on a row.
	load_more: bool,
	first, last: int, // Built row range, [first, last).
}

// Ordinary list builds every row. Prefer virtual_list for large data sets.
list :: proc{list_strings, list_inline}
virtual_list :: proc{virtual_list_strings, virtual_list_inline}

List_Scope :: struct {
	body: Widget_Rows,
	root: CLAY.ElementId,
	selected: int,
	disabled: bool,
	disabled_items: []bool,
	multi: ^Multi_Selection,
	color_selected: Color,
}

@(private, deferred_in_out = list_inline_end)
list_inline :: proc(scope: ^List_Scope, count: int, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	return list_open(scope, count, selected, config, false, id, ui)
}

// Submit list_row scopes for the returned [first, last) range.
@(private, deferred_in_out = list_inline_end)
virtual_list_inline :: proc(scope: ^List_Scope, count: int, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> List_Result {
	return list_open(scope, count, selected, config, true, id, ui)
}

@(private)
list_inline_end :: proc(scope: ^List_Scope, _: int, _: ^int, _: List_Config, _: ID, _: ^Context, result: List_Result) {
	if !result.opened {return}
	close_row_view(&scope.body)
	scope^ = {}
}

@(deferred_out = widget_box_close)
list_row :: proc(scope: ^List_Scope, index: int, foreground: ^RGBA = nil) -> ^Context {
	if scope == nil {return nil}
	state := advance_to_row(&scope.body, index)
	if state == nil {return nil}
	ui := scope.body.ui
	selected := scope.multi != nil ? scope.multi.items[index] : index == scope.selected
	offsets := scope.body.offsets
	extent := offsets != nil ? offsets[index + 1] - offsets[index] : scope.body.height
	shape := Sizing{width = grow(), height = extent}
	if scope.body.horizontal {shape = {width = extent, height = grow()}}
	color := widget_selection_row(state, scope.root, child_id(scope.root, "row", u32(index), ui),
		{sizing = shape, padding = Padding{left = 9, right = 9}, child_gap = 9},
		selected, index == scope.selected, scope.disabled || item_disabled(scope.disabled_items, index), scope.color_selected)
	if foreground != nil {foreground^ = color}
	return ui
}

@(private)
list_strings :: proc(labels: []string, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil, label_style: Text_Config = {},
) -> List_Result {
	return list_widget(labels, selected, label_style, config, false, id, ui)
}

@(private)
virtual_list_strings :: proc(labels: []string, selected: ^int, config: List_Config = {},
	id: ID = {}, ui: ^Context = nil, label_style: Text_Config = {},
) -> List_Result {
	return list_widget(labels, selected, label_style, config, true, id, ui)
}

@(private)
list_widget :: proc(labels: []string, selected: ^int, label_style: Text_Config,
	config: List_Config, virtual: bool, id: ID, ui: ^Context,
) -> List_Result {
	scope: List_Scope
	result := list_open(&scope, len(labels), selected, config, virtual, id, ui)
	defer close_row_view(&scope.body)
	for index in result.first ..< result.last {
		foreground: RGBA
		if list_row(&scope, index, &foreground) != nil {
			if caption := labels[index]; len(caption) > 0 {
				style := label_style
				if style.color == nil {style.color = foreground}
				if style.font_size == 0 {style.font_size = 12}
				text(caption, style, ui)
			}
		}
	}
	return result
}

@(private)
List_Metrics :: struct {
	id: u32,
	source: ^f32,
	count: int,
	revision, touched: u64,
	valid: bool,
}

@(private)
list_offsets_valid :: proc(state: ^State, id: u32, offsets: []f32, count: int, revision: u64) -> bool {
	if offsets == nil {return true}
	if len(offsets) != count + 1 || offsets[0] != 0 {return false}
	metrics: ^List_Metrics
	for &entry in state.list_metrics {
		if entry.id == id {metrics = &entry; break}
	}
	if metrics != nil && metrics.source == raw_data(offsets) && metrics.count == count && metrics.revision == revision {
		metrics.touched = state.frame_number
		return metrics.valid
	}
	valid := true
	for offset, index in offsets[1:] {
		if !(offset > offsets[index]) || math.is_inf(offset) {valid = false; break}
	}
	entry := List_Metrics{id = id, source = raw_data(offsets), count = count, revision = revision, touched = state.frame_number, valid = valid}
	if metrics != nil {metrics^ = entry}
	else if _, err := append(&state.list_metrics, entry); err != nil {
		layout_submit_failed(state, "could not index list offsets")
		return false
	}
	return valid
}

@(private)
list_open :: proc(scope: ^List_Scope, count: int, selected: ^int,
	config: List_Config, virtual: bool, id: ID, ui: ^Context,
) -> List_Result {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return {}}
	if scope == nil || scope.body.ui != nil || count < 0 || u64(count) > u64(max(u32)) ||
	   selected == nil || (config.multi != nil && len(config.multi.items) != count) {
		log_error("Sati: invalid widget submission", "invalid list scope, count or selection", "widget skipped")
		return {}
	}
	settings := get_widget_settings(ui)
	before := item_find(config.disabled_items, selected^, count, 1)
	row_height := config.row_height == 0 ? settings.row_height : config.row_height
	if row_height == 0 {return {}}
	if !(row_height > 0) || math.is_inf(row_height) || config.item_offsets == nil && math.is_inf(f32(count) * row_height) {
		log_error("Sati: invalid widget submission", "invalid row height or content extent", "widget skipped")
		return {}
	}
	theme := get_palette(ui)
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment}
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return {}}
	root := resolve_element_id(state, {})
	if !list_offsets_valid(state, root.id, config.item_offsets, count, config.offsets_revision) {
		log_error("List: invalid item offsets", "provide count + 1 strictly increasing finite offsets starting at zero", "")
		box_close(ui)
		return {}
	}
	if selected^ != before {selected^ = before}
	disabled := config.disabled || selected^ < 0
	root_response := interact(root, {disabled = disabled, selection_keys = config.multi != nil, direction_keys = {.Gamepad}}, ui)
	scroll_id := child_id(root, "scroll", ui = ui)
	viewport_id := child_id(scroll_id, "viewport", ui = ui)
	info := scroll_pane_input(viewport_id, {horizontal = config.horizontal, vertical = !config.horizontal}, ui)
	extent := widget_rows_height(info, style, settings.viewport_height)
	axis := config.horizontal ? 0 : 1
	if config.horizontal {
		padding := resolve_edges(style.padding)
		extent = info.found ? info.viewport.x : max(widget_axis_length(style.width, settings.content_width) - f32(padding.left) - f32(padding.right), 0)
	}
	page := widget_rows_page(extent, row_height, count)
	if config.item_offsets != nil {
		start, _ := slice.binary_search(config.item_offsets, info.offset[axis])
		finish, _ := slice.binary_search(config.item_offsets, info.offset[axis] + extent)
		page = max(finish - start, 1)
	}
	navigated := false
	multi_changed := false
	if !disabled {
		navigated, multi_changed = row_selection_input(selected, config.multi, nil, config.disabled_items, count, page, root, state, horizontal = config.horizontal)
	}
	first, last := widget_rows_range(info, viewport_id, extent, row_height, count, navigated ? selected^ : -1,
		&state.layout, offsets = config.item_offsets, horizontal = config.horizontal)
	load_more := config.load_more_threshold > 0 && count - last < config.load_more_threshold
	if !virtual {first, last = 0, count}
	result := List_Result{opened = true, activated = root_response.activated, load_more = load_more, first = first, last = last}
	if !disabled && len(state.interaction.activations) > 0 {
		for index in result.first ..< result.last {
			row_id := child_id(root, "row", u32(index), ui)
			hit := state.interaction.results[Element_ID{row_id.id}]
			if item_disabled(config.disabled_items, index) || hit.activation_index_1based == 0 {continue}
			widget_row_select(selected, selected, config.multi, nil, config.disabled_items, count,
				index, hit, root, &multi_changed, &result.activated, state)
		}
	}
	scope^ = {body = open_row_view(state, scroll_id, result.first, result.last, count, row_height,
			offsets = config.item_offsets, horizontal = config.horizontal),
		root = root, selected = selected^, disabled = disabled, disabled_items = config.disabled_items,
		multi = config.multi, color_selected = config.color_selected}
	result.changed = selected^ != before || multi_changed
	return result
}

Radio_Config :: struct {
	using box: Box_Config,
	disabled: bool,
	disabled_items: []bool, // Optional per-item disabled flags.
}

radio_group :: proc{radio_labels, radio_inline}

Radio_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	count, selected: int,
	disabled: bool,
	disabled_items: []bool,
}

@(private, deferred_in_out = radio_end)
radio_inline :: proc(scope: ^Radio_Scope, count: int, selected: ^int, config: Radio_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> (changed, opened: bool) #optional_ok {
	return radio_open(scope, count, selected, config, id, ui)
}

@(private)
radio_end :: proc(scope: ^Radio_Scope, _: int, _: ^int, _: Radio_Config, _: ID, _: ^Context, _: bool, opened: bool) {
	if !opened {return}
	radio_close(scope)
}

@(private)
radio_close :: proc(scope: ^Radio_Scope) {
	if scope == nil || scope.ui == nil {return}
	defer scope^ = {}
	if state := get_context_state(scope.ui); state != nil && state.in_frame {box_close(scope.ui)}
}

@(private)
radio_labels :: proc(labels: []string, selected: ^int, config: Radio_Config = {},
	id: ID = {}, ui: ^Context = nil, label_style: Text_Config = {},
) -> bool {
	scope: Radio_Scope
	changed, opened := radio_open(&scope, len(labels), selected, config, id, ui)
	if !opened {return false}
	defer radio_close(&scope)
	for title, index in labels {
		radio_item(&scope, index)
		style := label_style
		if style.color == nil && (scope.disabled || item_disabled(scope.disabled_items, index)) {
			style.color = get_palette(ui).color_text_disabled
		}
		widget_text(title, style, ui)
	}
	return changed
}

@(private)
radio_open :: proc(scope: ^Radio_Scope, count: int, selected: ^int,
	config: Radio_Config, id: ID, ui: ^Context,
) -> (changed, opened: bool) #optional_ok {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false, false}
	if scope == nil || scope.ui != nil || selected == nil || count < 0 || u64(count) > u64(max(u32)) {
		log_error("Sati: invalid widget submission", "invalid radio group scope or selection", "widget skipped")
		return false, false
	}
	before := selected^ == -1 ? -1 : item_find(config.disabled_items, selected^, count, 1)
	settings := get_widget_settings(ui)
	style := config.box
	if style.layout_direction == nil {style.layout_direction = .TopToBottom}
	if style.child_gap == nil {style.child_gap = settings.spacing}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false, false}
	if selected^ != before {selected^ = before}
	root := resolve_element_id(state, {})
	disabled := config.disabled || item_find(config.disabled_items, 0, count, 1) < 0
	interact(root, {disabled = disabled, direction_keys = {.Gamepad}}, ui)
	if !disabled {single_choice_input(state, selected, root, "radio", config.disabled_items, count, vertical = true)}
	scope^ = {ui = state.ui_context, root = root, count = count, selected = selected^,
		disabled = config.disabled, disabled_items = config.disabled_items}
	return before != selected^, true
}

@(deferred_out = widget_box_close)
radio_item :: proc(scope: ^Radio_Scope, index: int) -> ^Context {
	if scope == nil || scope.ui == nil {return nil}
	state := require_frame_state(scope.ui)
	if state == nil || state.layout.layout_failed {return nil}
	if index < 0 || index >= scope.count {
		log_error("Sati: invalid widget submission", "invalid radio item index", "widget skipped")
		return nil
	}
	ui := scope.ui
	settings, theme := &state.widgets, get_palette(ui)
	disabled := scope.disabled || item_disabled(scope.disabled_items, index)
	_, response := control_box_open({
		width = fit(), height = max(settings.choice_height, settings.radio_size),
		child_gap = settings.choice_gap, child_alignment = {y = .Center},
	}, {pointer_only = true, disabled = disabled}, child_id(scope.root, "radio", u32(index), ui), ui, focus_ring = false)
	selected := index == scope.selected
	fill, stroke := theme.color_input, theme.color_border
	if response.hovered {fill, stroke = theme.color_surface, theme.color_border_hovered}
	if selected {fill, stroke = theme.color_selected, theme.color_accent_border}
	dot_color := theme.color_accent_text
	if disabled {
		fill, stroke = theme.color_sidebar, theme.color_line
		dot_color = theme.color_text_disabled
	}
	{
		size := settings.radio_size
		box({width = size, height = size, corner_radius = size / 2, color = fill,
			child_alignment = {x = .Center, y = .Center},
			border = Border{width = settings.border_width, color = stroke}}, ui = ui)
		if selected {
			if !disabled && (state.interaction.focus.visible && state.interaction.focus.id.id == scope.root.id) {
				widget_focus_outline(settings.focus_width, theme.color_focus_border, 2, ui, size / 2 + 2 + settings.focus_width)
			}
			dot := settings.radio_dot
			{box({width = dot, height = dot, corner_radius = dot / 2, color = dot_color}, ui = ui)}
		}
	}
	return ui
}

Progress_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	color_fill: Color,
	motion: Motion,
	indeterminate: bool,
}

progress :: proc(value: f32, config: Progress_Config = {}, id: ID = {}, ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return}
	settings, theme := get_widget_settings(ui), get_palette(ui)
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment}
	if style.width == nil {style.width = settings.slider_length}
	if style.height == nil {style.height = settings.scrollbar_width}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.color == nil {style.color = theme.color_recessed}
	style.clip = {horizontal = true, vertical = true}
	style.layout_direction = .LeftToRight
	box(style, id, ui)
	root := resolve_element_id(state, {})
	color := config.color_fill != nil ? config.color_fill : Color(theme.color_accent_border)
	if config.indeterminate {
		phase := progress_phase(state)
		leading := phase * 1.25 - 0.25
		start, end := clamp(leading, 0, 1), clamp(leading + 0.25, 0, 1)
		{box({width = percent(start), height = grow()}, ui = ui)}
		{box({width = percent(end - start), height = grow(), color = color, corner_radius = style.corner_radius}, ui = ui)}
	} else {
		level := clamp(animate(clamp(value, 0, 1), config.motion, id = root, ui = ui), 0, 1)
		if level > 0 {box({width = percent(level), height = grow(), color = color, corner_radius = style.corner_radius}, ui = ui)}
	}
}

@(private)
progress_phase :: proc(state: ^State) -> f32 {
	if state.widgets.motion == INSTANT {return 0.5}
	now := state.last_frame_at_ns
	request_frame_at(state, now + 16_666_667)
	return f32(now % 1_000_000_000) / 1_000_000_000
}

Progress_Circle_Config :: struct {
	size, stroke_width: f32,
	color_fill, color_track: Color,
	indeterminate: bool,
}

progress_circle :: proc(value: f32, config: Progress_Circle_Config = {}, id: ID = {}, ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return}
	size := config.size == 0 ? state.widgets.icon_size : config.size
	stroke := config.stroke_width == 0 ? size / 8 : config.stroke_width
	if !(size > 0 && stroke > 0 && stroke < size) || math.is_inf(size) || math.is_nan(value) {return}
	theme := get_palette(ui)
	fill := config.color_fill != nil ? config.color_fill : Color(theme.color_accent_border)
	track := config.color_track != nil ? config.color_track : Color(theme.color_recessed)
	phase, fraction := f32(0), clamp(value, 0, 1)
	if config.indeterminate {phase, fraction = progress_phase(state), 0.25}
	segments :: 32
	paths: [2][segments + 1]Path_Command
	draw: [2]Draw_Primitive
	center := [2]f32{size * 0.5, size * 0.5}
	radius := (size - stroke) * 0.5
	count := 1
	if fraction > 0 {count = 2}
	for ring in 0 ..< count {
		span := ring == 0 ? f32(1) : fraction
		offset := ring == 0 ? f32(0) : phase
		steps := max(int(math.ceil(span * segments)), 1)
		for point in 0 ..= steps {
			angle := (offset + span * f32(point) / f32(steps) - 0.25) * f32(2 * math.PI)
			paths[ring][point] = {operation = point == 0 ? .Move : .Line,
				end = center + [2]f32{math.cos(angle), math.sin(angle)} * radius}
		}
		draw[ring] = Draw_Path{commands = paths[ring][:steps + 1],
			stroke = {color = ring == 0 ? track : fill, width = stroke, join = .Round, cap = .Round}}
	}
	canvas(draw[:count], {width = size, height = size}, id, ui)
}

// A disclosure header works with ordinary lexical composition:
// if disclosure("Advanced", &expanded) { ...content... }
disclosure :: proc(label: string, expanded: ^bool, config: Button_Config = {},
	id: ID = {}, ui: ^Context = nil,
) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if expanded == nil {return false}
	disclosure_draw(state, label, expanded^, config, id, ui, expanded)
	return expanded^
}

@(private)
disclosure_draw :: proc(state: ^State, label: string, expanded: bool, config: Button_Config, id: ID, ui: ^Context,
	toggle_value: ^bool = nil,
) {
	style := config
	if style.width == nil {style.width = grow()}
	if style.child_alignment.x == nil {style.child_alignment.x = .Left}
	style.selected = expanded
	_, color, _ := open_button(state, style, id, ui, toggle_value = toggle_value)
	defer box_close(ui)
	if state.layout.layout_failed {return}
	button_icon(style, color, ui)
	is_expanded := toggle_value != nil ? toggle_value^ : expanded
	widget_chevron(is_expanded ? .Down : .Right, state.widgets.icon_size, color, ui)
	widget_text(label, {color = color}, ui)
}

// One open section; -1 means all closed.

Accordion_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_gap: Maybe(u16),
	child_alignment: Child_Alignment,
	disabled: bool,
	disabled_items: []bool,
}

Accordion_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	count, selected: int,
	expanded: []bool,
	disabled: bool,
	disabled_items: []bool,
}

accordion :: proc{accordion_single, accordion_multiple}

@(private, deferred_in_out = accordion_inline_end)
accordion_single :: proc(scope: ^Accordion_Scope, count: int, selected: ^int,
	config: Accordion_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if scope == nil || scope.ui != nil || count < 0 || u64(count) > u64(max(u32)) || selected == nil {
		log_error("Sati: invalid widget submission", "invalid accordion scope or selection", "widget skipped")
		return false
	}
	next := clamp(selected^, -1, count - 1)
	if item_disabled(config.disabled_items, next) {next = -1}
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_gap = config.child_gap, child_alignment = config.child_alignment}
	style.layout_direction = .TopToBottom
	if style.child_gap == nil {style.child_gap = get_widget_settings(ui).spacing}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false}
	root := resolve_element_id(state, {})
	if !config.disabled {
		for activation in state.interaction.activations {
			for index in 0 ..< count {
				if item_disabled(config.disabled_items, index) {continue}
				if child_id(root, "section", u32(index), ui).id == activation.target.id {
					next = next == index ? -1 : index
					break
				}
			}
		}
	}
	if next != selected^ {selected^ = next}
	scope^ = {ui = state.ui_context, root = root, count = count, selected = next,
		disabled = config.disabled, disabled_items = config.disabled_items}
	return true
}

@(private, deferred_in_out = accordion_multiple_end)
accordion_multiple :: proc(scope: ^Accordion_Scope, expanded: []bool,
	config: Accordion_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || scope == nil || scope.ui != nil ||
	   u64(len(expanded)) > u64(max(u32)) {return false}
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_gap = config.child_gap, child_alignment = config.child_alignment}
	style.layout_direction = .TopToBottom
	if style.child_gap == nil {style.child_gap = state.widgets.spacing}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false}
	root := resolve_element_id(state, {})
	if !config.disabled && len(state.interaction.activations) > 0 {
		for &open, index in expanded {
			if item_disabled(config.disabled_items, index) {continue}
			child := child_id(root, "section", u32(index), ui)
			if get_response(child, ui).activated {open = !open}
		}
	}
	scope^ = {ui = state.ui_context, root = root, count = len(expanded), expanded = expanded,
		disabled = config.disabled, disabled_items = config.disabled_items}
	return true
}

@(private)
accordion_multiple_end :: proc(scope: ^Accordion_Scope, _: []bool, _: Accordion_Config, _: ID, _: ^Context, opened: bool) {
	if opened {accordion_close(scope)}
}

@(private)
accordion_inline_end :: proc(scope: ^Accordion_Scope, _: int, _: ^int, _: Accordion_Config, _: ID, _: ^Context, opened: bool) {
	if !opened {return}
	accordion_close(scope)
}

@(private)
accordion_close :: proc(scope: ^Accordion_Scope) {
	if scope == nil || scope.ui == nil {return}
	defer scope^ = {}
	if state := get_context_state(scope.ui); state != nil && state.in_frame {box_close(scope.ui)}
}


// Submit the section header and return whether to submit its contents.
accordion_section :: proc(scope: ^Accordion_Scope, index: int, title: string) -> bool {
	if scope == nil || scope.ui == nil {return false}
	state := require_frame_state(scope.ui)
	if state == nil || state.layout.layout_failed {return false}
	if index < 0 || index >= scope.count {
		log_error("Sati: invalid widget submission", "invalid accordion section", "widget skipped")
		return false
	}
	ui := scope.ui
	expanded := scope.expanded != nil ? scope.expanded[index] : scope.selected == index
	disclosure_draw(state, title, expanded, {
		disabled = scope.disabled || item_disabled(scope.disabled_items, index),
	}, child_id(scope.root, "section", u32(index), ui), ui)
	return !state.layout.layout_failed && expanded
}

Overlay_State :: struct {
	open: bool,
	label_width: f32,
	label_measurement: struct {
		content_hash, font_revision: u64,
		pixel_density: f32,
	},
	reveal_pending: bool,
	highlighted: int,
	anchor, root: CLAY.ElementId,
	restore: Element_ID,
	scope: Focus_Scope,
	built: bool,
	item_first, item_last: int,
	position: Maybe([2]f32),
	dismissed: bool,
	search_focus: bool,
}

Popup_Side :: enum { Auto, Below, Above, Right, Left }
Popup_Alignment :: enum { Start, Center, End }

Popup_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_gap: Maybe(u16),
	child_alignment: Child_Alignment,
	anchor: ID,
	gap: Maybe(f32),
	side: Popup_Side,
	alignment: Popup_Alignment,
}

open_popup :: proc(popup: ^Overlay_State, anchor: ID, ui: ^Context = nil) {
	if popup == nil || popup.open || popup.built {return}
	state := get_context_state(ui)
	if state == nil {
		log_error("Sati: cannot open popup", "the context is unavailable", "")
		return
	}
	element := resolve_element_id(state, anchor)
	if element.id == 0 {return}
	if popup.open || popup.built {return}
	restore := state.interaction.focus.id
	if restore.id == 0 {restore = {element.id}}
	popup^ = {open = true, anchor = element, root = child_id(element, "popup", ui = ui),
		restore = restore, reveal_pending = true, highlighted = -1}
}

close_overlay :: proc(popup: ^Overlay_State, ui: ^Context = nil) {
	if popup == nil || !popup.open {return}
	state := get_context_state(ui)
	if state == nil {
		log_error("Sati: cannot close popup", "the context is unavailable", "")
		return
	}
	popup.open = false
	if popup.scope.id.id != 0 && state.interaction.active_scope_id == popup.scope.id {
		state.interaction.active_scope_id = popup.scope.previous
	}
	if popup.restore.id != 0 {
		interaction := &state.interaction
		if state.in_frame && get_target_index(interaction, popup.restore) < 0 {
			interaction.focus_restore = popup.restore
		} else {
			set_focus(CLAY.ElementId{id = popup.restore.id}, ui = ui)
		}
	}
}

// Place, capture, dismiss, and restore focus for a custom popup.
// Call inside a lexical scope; only draw children when the result is true.
@(deferred_in_out = popup_end)
popup :: proc(state: ^Overlay_State, config: Popup_Config = {}, ui: ^Context = nil) -> bool {
	return popup_begin(state, config, ui)
}

@(private)
popup_begin :: proc(popup: ^Overlay_State, config: Popup_Config, ui: ^Context, preferred_size: [2]f32 = {},
	centered := false, dismiss_outside := true, dismiss_escape := true) -> bool {
	if popup == nil || popup.built || !popup.open {return false}
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	anchor: Bounds
	if !centered {
		if config.anchor != nil {popup.anchor = resolve_element_id(state, config.anchor)}
		if popup.anchor.id == 0 {close_overlay(popup, ui); return false}
		if popup.root.id == 0 {popup.root = child_id(popup.anchor, "popup", ui = ui)}
		if position, at_pointer := popup.position.?; at_pointer {
			anchor = {x = position.x, y = position.y}
		} else {
			found: bool
			anchor, found = get_bounds(popup.anchor, ui)
			if !found {close_overlay(popup, ui); return false}
		}
	}
	backdrop := child_id(popup.root, "backdrop", ui = ui)
	focused := state.interaction.focus.id
	escape := consume_key_press(.Escape, popup.root, ui) ||
		(focused.id != 0 && consume_key_press(.Escape, CLAY.ElementId{id = focused.id}, ui))
	outside := state.interaction.results[Element_ID{backdrop.id}].press_count != 0
	if dismiss_escape && escape || dismiss_outside && outside {
		popup.dismissed = true
		close_overlay(popup, ui)
		return false
	}
	settings, theme := get_widget_settings(ui), get_palette(ui)
	screen := get_viewport_size(ui)
	old, old_found := get_bounds(popup.root, ui)
	width := max(anchor.width, settings.popup_min_width, preferred_size.x)
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_gap = config.child_gap, child_alignment = config.child_alignment}
	if style.width == nil {style.width = min(width, screen.x)}
	if style.height == nil {
		style.height = preferred_size.y > 0 ? Sizing_Axis(preferred_size.y) : fit(max = screen.y)
	}
	style.width = overlay_fixed_axis(style.width, screen.x)
	style.height = overlay_fixed_axis(style.height, screen.y)
	size := overlay_size(style.sizing, screen, old, old_found, {width, preferred_size.y})
	offset := overlay_position(anchor, screen, size, config.gap.? or_else 4, config.side, config.alignment)
	backdrop_color: Color
	if centered {
		offset = {max(screen.x - size.x, 0) * 0.5, max(screen.y - size.y, 0) * 0.5}
		backdrop_color = RGBA{0, 0, 0, 105}
	}
	popup.scope = begin_focus_scope(popup.root, ui)
	{
		box({
			width = screen.x, height = screen.y, color = backdrop_color,
			floating = {attachTo = .Root, zIndex = 100, clipTo = .None},
		}, backdrop, ui)
		interact(backdrop, {pointer_only = true}, ui)
	}
	style.clip = {horizontal = true, vertical = true}
	if style.padding == nil {style.padding = 4}
	if style.child_gap == nil {style.child_gap = 0}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.color == nil {style.color = theme.color_menu}
	if style.border == nil {style.border = Border{width = settings.border_width, color = theme.color_menu_border}}
	if style.shadow == nil {style.shadow = Shadow{color = RGBA{0, 0, 0, 85}, offset = {0, 5}, blur = 15}}
	style.layout_direction = .TopToBottom
	style.floating = {attachTo = .Root, offset = offset, zIndex = 101, clipTo = .None}
	box_open(style, popup.root, ui)
	if state.layout.layout_failed {
		box_close(ui)
		close_overlay(popup, ui)
		end_focus_scope(popup.scope, ui)
		return false
	}
	interact(popup.root, {pointer_only = true}, ui)
	popup.built = true
	return true
}

@(private)
popup_end :: proc(popup: ^Overlay_State, _: Popup_Config, ui: ^Context, built: bool) {
	if !built || popup == nil {return}
	popup.built = false
	state := get_context_state(ui)
	if state == nil || !state.in_frame {return}
	box_close(ui)
	end_focus_scope(popup.scope, ui)
}

Dialog_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_gap: Maybe(u16),
	child_alignment: Child_Alignment,
	dismiss_outside: bool,
	lock_escape: bool,
}

open_dialog :: proc(popup: ^Overlay_State, id: ID, ui: ^Context = nil) {
	state := get_context_state(ui)
	if state == nil || popup == nil || popup.open || popup.built {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {return}
	popup^ = {open = true, root = element, restore = state.interaction.focus.id}
}

@(deferred_in_out = dialog_end)
dialog :: proc(popup: ^Overlay_State, config: Dialog_Config = {}, ui: ^Context = nil) -> bool {
	style := Popup_Config{sizing = config.sizing, paint = config.paint, padding = config.padding,
		child_gap = config.child_gap, child_alignment = config.child_alignment}
	if style.width == nil {style.width = f32(360)}
	if style.padding == nil {style.padding = 16}
	if style.child_gap == nil {style.child_gap = 12}
	return popup_begin(popup, style, ui, centered = true,
		dismiss_outside = config.dismiss_outside, dismiss_escape = !config.lock_escape)
}

@(private)
dialog_end :: proc(popup: ^Overlay_State, _: Dialog_Config, ui: ^Context, opened: bool) {
	popup_end(popup, {}, ui, opened)
}

@(private)
overlay_fixed_axis :: proc(axis: Sizing_Axis, limit: f32) -> Sizing_Axis {
	if length := widget_axis_length(axis, -1); length >= 0 && !math.is_inf(length) {
		return min(length, limit)
	}
	return axis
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
			case .Grow, .Fit:
				limits := value.constraints.sizeMinMax
				if value.type == .Grow {size[index] = screen[index]}
				size[index] = max(size[index], limits.min)
				if limits.max > 0 {size[index] = min(size[index], limits.max)}
			}
		}
	}
	return {clamp(size.x, 0, screen.x), clamp(size.y, 0, screen.y)}
}

@(private)
overlay_position :: proc(anchor: Bounds, screen, size: [2]f32, gap: f32 = 0,
	side := Popup_Side.Auto, alignment := Popup_Alignment.Start) -> [2]f32 {
	side := side
	factor := f32(0)
	switch alignment {
	case .Start: factor = 0
	case .Center: factor = 0.5
	case .End: factor = 1
	}
	below := anchor.y + anchor.height + gap
	above := anchor.y - gap
	if side == .Auto {side = below + size.y > screen.y && above > screen.y - below ? .Above : .Below}
	offset: [2]f32
	if side == .Left || side == .Right {
		offset = {side == .Left ? anchor.x - gap - size.x : anchor.x + anchor.width + gap,
			anchor.y + (anchor.height - size.y) * factor}
	} else {
		offset = {anchor.x + (anchor.width - size.x) * factor, side == .Above ? above - size.y : below}
	}
	return {clamp(offset.x, 0, max(screen.x - size.x, 0)), clamp(offset.y, 0, max(screen.y - size.y, 0))}
}

@(private)
overlay_text_size :: proc(state: ^State, value: string, size: u16) -> CLAY.Dimensions {
	if len(value) > int(max(i32)) {
		layout_submit_failed(state, "overlay label exceeds the text length limit")
		return {}
	}
	config := clay_text_config({font_size = size})
	return measure_text({length = i32(len(value)), chars = raw_data(value)}, &config, state)
}

Tooltip_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	delay: Maybe(f32), // Hover delay; keyboard focus is immediate.
	side: Popup_Side,
	alignment: Popup_Alignment,
}

@(private)
TOOLTIP_GRACE_NS :: 300_000_000

tooltip :: proc(anchor: ID, message: string, config: Tooltip_Config = {}, ui: ^Context = nil) {
	if !tooltip_begin(anchor, config, ui, message) {return}
	defer box_close(ui)
	text(message, {font_size = 11, color = get_palette(ui).color_text_secondary, wrap_mode = .Words}, ui)
}

@(deferred_in_out = tooltip_content_end)
tooltip_content :: proc(anchor: ID, config: Tooltip_Config = {}, ui: ^Context = nil) -> bool {
	return tooltip_begin(anchor, config, ui)
}

@(private)
tooltip_content_end :: proc(_: ID, _: Tooltip_Config, ui: ^Context, opened: bool) {
	if opened {box_close(ui)}
}

@(private)
tooltip_begin :: proc(anchor: ID, config: Tooltip_Config, ui: ^Context, message := "") -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	target := resolve_element_id(state, anchor)
	if target.id == 0 {return false}
	interaction := &state.interaction
	key := Element_ID{target.id}
	entry, inserted := get_or_add_target(interaction, key)
	if entry == nil {return false}
	entry.tooltip = true
	if inserted {entry.hover_only = true}
	if !is_target_in_scope(interaction, entry) {return false}
	focused := !entry.disabled && interaction.focus.visible && interaction.focus.id == key
	hovered := interaction.tooltip_target_id == key
	now := state.last_frame_at_ns
	grace := now < state.tooltip_grace_until_ns
	if !focused {
		if hovered {
			delay := config.delay.? or_else 0.45
			if !(delay >= 0) || math.is_inf(delay) {return false}
			wait_ns := u64(min(f64(delay) * 1e9, f64(max(u64) / 2)))
			elapsed := now - min(now, state.tooltip_hover_since_ns)
			if !grace && elapsed < wait_ns {
				request_frame_at(state, now + min(wait_ns - elapsed, max(u64) - now))
				return false
			}
		} else if interaction.tooltip_target_id.id == 0 && grace && state.tooltip_shown == key {
			request_frame_at(state, state.tooltip_grace_until_ns)
		} else {return false}
	}
	bounds, found := get_bounds(target, ui)
	if !found {return false}
	settings, theme := get_widget_settings(ui), get_palette(ui)
	screen := get_viewport_size(ui)
	root := child_id(target, "tooltip", ui = ui)
	old, old_found := get_bounds(root, ui)
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment}
	if style.width == nil {style.width = fit(max = screen.x)}
	if style.padding == nil {style.padding = Padding{left = 9, right = 9, top = 7, bottom = 7}}
	padding := resolve_edges(style.padding)
	fallback := [2]f32{120, 32}
	if !old_found && message != "" {
		text_size := overlay_text_size(state, message, 11)
		if state.layout.layout_failed {return false}
		horizontal := f32(padding.left) + f32(padding.right)
		vertical := f32(padding.top) + f32(padding.bottom)
		width := min(widget_axis_length(style.width, screen.x), screen.x)
		lines := max(math.ceil(text_size.width / max(width - horizontal, 1)), 1)
		fallback = {text_size.width + horizontal, text_size.height * lines + vertical}
	}
	size := overlay_size(style.sizing, screen, old, old_found, fallback)
	offset := overlay_position(bounds, screen, size, 6, config.side, config.alignment)
	if style.color == nil {style.color = theme.color_recessed}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	if style.border == nil {style.border = Border{width = settings.border_width, color = theme.color_scroll_thumb}}
	if style.shadow == nil {style.shadow = Shadow{color = RGBA{0, 0, 0, 51}, offset = {0, 3}, blur = 8}}
	style.floating = {attachTo = .Root, offset = offset, zIndex = 200, clipTo = .None, pointerCaptureMode = .Passthrough}
	box_open(style, root, ui)
	if state.layout.layout_failed {box_close(ui); return false}
	if !old_found {state.redraw_frames_remaining = max(state.redraw_frames_remaining, 1)}
	if hovered {state.tooltip_shown = key}
	return true
}

Dropdown_Config :: struct {
	using button: Button_Config,
	popup: Popup_Config,
	disabled_items: []bool, // Optional per-option disabled flags.
	allow_empty, clearable, highlight_matches: bool,
	placeholder: string,
}

dropdown :: proc(labels: []string, selected: ^int, popup: ^Overlay_State,
	config: Dropdown_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> bool {
	return dropdown_draw(labels, selected, popup, config, id, ui)
}

combobox :: proc(labels: []string, selected: ^int, query: ^[dynamic]u8, popup: ^Overlay_State,
	config: Dropdown_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool {
	if query == nil {return false}
	return dropdown_draw(labels, selected, popup, config, id, ui, query)
}

@(private)
dropdown_draw :: proc(labels: []string, selected: ^int, popup: ^Overlay_State,
	config: Dropdown_Config, id: ID, ui: ^Context, query: ^[dynamic]u8 = nil,
) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if selected == nil || popup == nil {return false}
	before := item_find(config.disabled_items, selected^, len(labels), 1)
	next := before
	style := config.button
	if (config.allow_empty || config.clearable) && selected^ < 0 {before, next = -1, -1}
	style.disabled = style.disabled || item_find(config.disabled_items, 0, len(labels), 1) < 0
	if style.padding == nil {style.padding = Padding{left = 10, right = 10, top = 1, bottom = 1}}
	if style.child_alignment.x == nil {style.child_alignment.x = .Left}
	if popup.open && !style.disabled && style.border == nil {
		style.border = Border{width = state.widgets.border_width, color = get_palette(ui).color_menu_border}
	}
	if style.selected == nil {style.selected = false}
	trigger, color, response := open_button(state, style, id, ui)
	defer box_close(ui)
	activated := response.activated
	if state.layout.layout_failed {return false}
	if style.disabled {
		if popup.open {close_overlay(popup, ui)}
	} else if activated {
		if popup.open {close_overlay(popup, ui)} else {
			open_popup(popup, trigger, ui)
			popup.highlighted = before
			popup.search_focus = query != nil
		}
	}
	if picked := popup_menu_items(state, popup, labels, config, before, query); picked >= 0 {next = picked}
	if state.layout.layout_failed {return false}
	button_icon(style, color, ui)
	{
		box({width = grow(), child_alignment = {y = .Center}}, ui = ui)
		placeholder := config.placeholder
		if placeholder == "" {placeholder = len(labels) == 0 ? "No options" : "Select…"}
		button_text(next >= 0 ? labels[next] : placeholder, color, {}, ui)
	}
	if config.clearable && next >= 0 {
		clear_id := child_id(trigger, "clear-selection", ui = ui)
		if button("×", {width = 18, height = 18, padding = 0, variant = .Ghost,
			disabled = style.disabled, keep_focus = true}, clear_id, ui) {
			next = -1
			close_overlay(popup, ui)
		}
	}
	widget_chevron(popup.open ? .Up : .Down, state.widgets.icon_size, color, ui)
	if state.layout.layout_failed {return false}
	if selected^ != next {selected^ = next}
	return next != before
}

Menu_Item :: struct {
	label, hint: string,
	icon: Image_Handle,
	disabled, checked, separator, hidden: bool,
}

menu :: proc{menu_labels, menu_items}

@(private)
menu_labels :: proc(title: string, labels: []string, popup: ^Overlay_State,
	config: Dropdown_Config = {}, id: ID = {}, ui: ^Context = nil) -> int {
	return menu_draw(title, labels, nil, popup, config, id, ui)
}

@(private)
menu_items :: proc(title: string, entries: []Menu_Item, popup: ^Overlay_State,
	config: Dropdown_Config = {}, id: ID = {}, ui: ^Context = nil) -> int {
	return menu_draw(title, nil, entries, popup, config, id, ui)
}

@(private)
menu_draw :: proc(title: string, labels: []string, entries: []Menu_Item, popup: ^Overlay_State,
	config: Dropdown_Config, id: ID, ui: ^Context) -> int {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || popup == nil {return -1}
	trigger, color, response := open_button(state, config.button, id, ui, animate_label = true)
	button_icon(config.button, color, ui)
	button_text(title, color, {}, ui)
	box_close(ui)
	if state.layout.layout_failed {return -1}
	if config.disabled {close_overlay(popup, ui); return -1}
	if response.activated {
		if popup.open {close_overlay(popup, ui)} else {open_popup(popup, trigger, ui)}
	}
	return popup_menu_items(state, popup, labels, config, entries = entries)
}

context_menu :: proc(anchor: ID, entries: []Menu_Item, popup: ^Overlay_State,
	config: Popup_Config = {}, ui: ^Context = nil) -> int {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || popup == nil {return -1}
	element := resolve_element_id(state, anchor)
	if element.id == 0 {return -1}
	key := Element_ID{element.id}
	entry, inserted := get_or_add_target(&state.interaction, key)
	if entry == nil || entry.disabled {return -1}
	entry.context_menu = true
	if inserted || entry.hover_only {entry.pointer_only = false}
	entry.hover_only = false
	for &event in state.interaction.input.events {
		if event.kind != .Context_Menu || event.target != key || event.consumed {continue}
		event.consumed = true
		if popup.open {close_overlay(popup, ui)}
		open_popup(popup, element, ui)
		if event.scancode != .F10 {popup.position = event.position}
	}
	style := config
	if popup.position != nil && style.gap == nil {style.gap = 0}
	return popup_menu_items(state, popup, nil, {popup = style}, entries = entries)
}

@(private)
menu_label_match :: proc(label, query: string) -> (int, int) {
	if query == "" {return 0, 0}
	if offset := strings.index(label, query); offset >= 0 {return offset, offset + len(query)}
	for _, offset in label {
		remaining := label[offset:]
		matched := true
		for rune in query {
			if remaining == "" {matched = false; break}
			actual, bytes := utf8.decode_rune_in_string(remaining)
			if unicode.to_lower(actual) != unicode.to_lower(rune) {matched = false; break}
			remaining = remaining[bytes:]
		}
		if matched {return offset, len(label) - len(remaining)}
	}
	return -1, -1
}

@(private)
popup_label_hash :: proc(value: string, seed: u64) -> u64 {
	length := len(value)
	return hash.fnv64a(transmute([]u8)value, hash.fnv64a(mem.ptr_to_bytes(&length), seed))
}

@(private)
popup_menu_items :: proc(state: ^State, popup: ^Overlay_State, labels: []string, config: Dropdown_Config,
	selected := -1, query: ^[dynamic]u8 = nil, entries: []Menu_Item = nil,
) -> int {
	if popup == nil || !popup.open {return -1}
	ui := state.ui_context
	settings, theme := &state.widgets, get_palette(ui)
	panel := config.popup
	padding := resolve_edges(panel.padding)
	if panel.padding == nil {padding = {4, 4, 4, 4}}
	row_padding := f32(padding.left) + f32(padding.right)
	icon_width := selected >= 0 || entries != nil ? settings.icon_size + 9 : 0
	count := entries != nil ? len(entries) : len(labels)
	label_hash := u64(count) * 2 + u64(entries != nil)
	if entries == nil {
		for label in labels {label_hash = popup_label_hash(label, label_hash)}
	} else {
		for item in entries {
			label_hash = popup_label_hash(item.label, label_hash)
			label_hash = popup_label_hash(item.hint, label_hash)
		}
	}
	measurement := &popup.label_measurement
	if measurement.content_hash != label_hash || measurement.font_revision != state.fonts.revision ||
	   measurement.pixel_density != state.layout.pixel_density {
		width: f32
		for index in 0 ..< count {
			if entries == nil {
				width = max(width, overlay_text_size(state, labels[index], 12).width)
			} else {
				item := entries[index]
				width = max(width, overlay_text_size(state, item.label, 12).width +
					overlay_text_size(state, item.hint, 12).width + 9)
			}
			if state.layout.layout_failed {return -1}
		}
		measurement.content_hash, measurement.font_revision = label_hash, state.fonts.revision
		measurement.pixel_density, popup.label_width = state.layout.pixel_density, width
	}
	search_height := query != nil ? settings.control_height : 0
	height := min(f32(max(count, 1)) * settings.row_height + f32(padding.top) + f32(padding.bottom) + search_height, settings.viewport_height)
	width := popup.label_width + row_padding + 16 + icon_width
	if height - search_height < f32(count) * settings.row_height {width += settings.scrollbar_width + f32(settings.scrollbar_gap)}
	if !popup_begin(popup, panel, ui, {width, height}) {return -1}
	defer popup_end(popup, panel, ui, true)
	root := child_id(popup.root, "items", ui = ui)
	box_open({width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 0}, root, ui)
	root_response := interact(root, {direction_keys = {.Gamepad}}, ui)
	key_target := root
	search_submitted := false
	matches: []int
	disabled_items := config.disabled_items
	if query != nil || entries != nil {
		allocator := scratch_allocator(&state.scratch)
		indices, index_error := make([]int, count, allocator)
		disabled, disabled_error := make([]bool, count, allocator)
		if index_error != nil || disabled_error != nil {
			layout_submit_failed(state, "could not allocate popup item mappings")
			box_close(ui)
			return -1
		}
		if query != nil {
			key_target = child_id(root, "search", ui = ui)
			result := search_input(query, {placeholder = "Search…", width = grow(), height = search_height}, key_target, ui)
			search_submitted = result.submitted
			if popup.search_focus {
				set_focus(key_target, ui = ui)
				popup.search_focus = false
			}
			if result.changed {popup.highlighted, popup.reveal_pending = -1, true}
		}
		for index in 0 ..< count {
			if query != nil {
				first, _ := menu_label_match(labels[index], string(query^[:]))
				if first < 0 {continue}
			}
			if entries != nil && entries[index].hidden {continue}
			disabled[len(matches)] = item_disabled(config.disabled_items, index) ||
				entries != nil && (entries[index].disabled || entries[index].separator)
			indices[len(matches)] = index
			matches = indices[:len(matches) + 1]
		}
		if matches == nil {matches = indices[:0]}
		count = len(matches)
		disabled_items = disabled[:count]
	}
	row_height := settings.row_height
	if !(row_height > 0) || math.is_inf(row_height) || math.is_inf(f32(count) * row_height) {
		box_close(ui)
		log_error("Sati: invalid widget submission", "invalid menu row height or extent", "widget skipped")
		return -1
	}
	highlighted := item_find(disabled_items, popup.highlighted, count, 1)
	for &event in state.interaction.input.events {
		if event.kind != .Key_Down || event.target.id != key_target.id || event.consumed ||
		   event.editing || event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
		#partial switch event.scancode {
		case .DOWN: highlighted = item_find(disabled_items, highlighted + 1, count, 1, wrap = true)
		case .UP: highlighted = item_find(disabled_items, highlighted - 1, count, -1, wrap = true)
		case .HOME: highlighted = item_find(disabled_items, 0, count, 1)
		case .END: highlighted = item_find(disabled_items, count - 1, count, -1)
		case: continue
		}
		event.consumed = true
	}
	popup.reveal_pending = popup.reveal_pending || highlighted != popup.highlighted
	popup.highlighted = highlighted
	scroll_id := child_id(root, "scroll", ui = ui)
	viewport := child_id(scroll_id, "viewport", ui = ui)
	info := scroll_pane_input(viewport, {}, ui)
	view_height := widget_rows_height(info, {height = panel.height, padding = padding}, height, search_height)
	first, last := widget_rows_range(info, viewport, view_height, row_height, count, popup.reveal_pending ? highlighted : -1, &state.layout)
	if info.found {popup.reveal_pending = false}
	rows := open_row_view(state, scroll_id, first, last, count, row_height)
	defer close_row_view(&rows)
	result := -1
	if highlighted >= 0 && (root_response.activated || search_submitted) {result = selection_source(matches, highlighted)}
	if len(state.interaction.activations) > 0 {
		for position in min(popup.item_first, count) ..< min(popup.item_last, count) {
			if item_disabled(disabled_items, position) {continue}
			index := selection_source(matches, position)
			row_id := child_id(root, "item", u32(index), ui)
			if state.interaction.results[Element_ID{row_id.id}].activation_index_1based != 0 {result = index}
		}
	}
	popup.item_first, popup.item_last = first, last
	display_selection := selected >= 0 && result >= 0 ? result : selected
	if count == 0 && query != nil {widget_text("No matches", {color = theme.color_text_muted}, ui)}
	for position in first ..< last {
		if advance_to_row(&rows, position) == nil {return -1}
		index := selection_source(matches, position)
		disabled := item_disabled(disabled_items, position)
		row_id := child_id(root, "item", u32(index), ui)
		item: Menu_Item
		if entries != nil {item = entries[index]} else {item.label = labels[index]}
		if item.separator {
			box({width = grow(), height = row_height, child_alignment = {y = .Center}}, row_id, ui)
			separator(ui = ui)
			continue
		}
		row := Box_Config{width = grow(), height = row_height, child_gap = 9,
			padding = Padding{left = 8, right = 8}, child_alignment = {y = .Center}}
		response := interact(row_id, {pointer_only = true, disabled = disabled}, ui)
		foreground := theme.color_text
		if disabled {
			foreground = theme.color_text_disabled
		} else if index == display_selection {
			row.color, foreground = theme.color_selected, theme.color_accent_text
		} else if selected < 0 && response.held {
			row.color = theme.color_pressed
		} else if response.hovered {
			row.color, foreground = theme.color_hovered, theme.color_text_bright
		}
		if position == highlighted && (root_response.focused || query != nil) {
			row.border = Border{width = settings.focus_width, color = theme.color_focus_border}
		}
		box_open(row, row_id, ui)
		defer box_close(ui)
		if selected >= 0 || entries != nil {
			box({width = settings.icon_size, height = settings.icon_size,
				child_alignment = {x = .Center, y = .Center}}, ui = ui)
			if index == display_selection || item.checked {widget_check_mark(settings.icon_size, foreground, ui)}
			else if item.icon != INVALID_IMAGE_HANDLE {icon(item.icon, {size = settings.icon_size}, ui = ui)}
		}
		label_drawn := false
		if query != nil && config.highlight_matches && len(query) != 0 && !disabled {
			match_start, match_end := menu_label_match(item.label, string(query^[:]))
			if match_end > match_start && match_start >= 0 {
				spans := [?]Text_Span{{first = match_start, last = match_end, color = theme.color_accent}}
				label_drawn = rich_text(item.label, spans[:], {font_size = 12, color = foreground}, ui = ui)
			}
		}
		if !label_drawn {text(item.label, {color = foreground, font_size = 12, wrap_mode = .None}, ui)}
		if item.hint != "" {
			spacer(width = grow(), height = 1, ui = ui)
			text(item.hint, {color = disabled ? foreground : theme.color_text_muted, font_size = 12, wrap_mode = .None}, ui)
		}
	}
	if state.layout.layout_failed {return -1}
	if result >= 0 {close_overlay(popup, ui)}
	return result
}

// Fixed-size or flexible empty layout space. Omitted axes use widget spacing.
spacer :: proc(width: Sizing_Axis = nil, height: Sizing_Axis = nil, ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return}
	settings := get_widget_settings(ui)
	{box({
		width = width != nil ? width : Sizing_Axis(int(settings.spacing)),
		height = height != nil ? height : Sizing_Axis(int(settings.spacing)),
	}, ui = ui)}
}

Separator_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	axis: Axis, // Horizontal line by default.
}

separator :: proc(config: Separator_Config = {}, id: ID = {}, ui: ^Context = nil) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return}
	style := Box_Config{sizing = config.sizing, paint = config.paint}
	settings := get_widget_settings(ui)
	if style.width == nil {style.width = config.axis == .Horizontal ? Sizing_Axis(grow()) : Sizing_Axis(settings.border_width)}
	if style.height == nil {style.height = config.axis == .Vertical ? Sizing_Axis(grow()) : Sizing_Axis(settings.border_width)}
	if style.color == nil {style.color = get_palette(ui).color_border}
	{box(style, id, ui)}
}

Image_Mode :: enum { Contain, Cover, Stretch }

Image_Config :: struct {
	using sizing: Sizing,
	color: Color,
	overlay_color: Color,
	border: Borders,
	shadow: Shadows,
	corner_radius: Edge_Value(Corner_Radius),
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	image_zoom: f32,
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
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return .Failed}
	settings := get_widget_settings(ui)
	entry := image_entry(&state.images, handle)
	iw, ih := image_dimensions(entry)
	style := Box_Config{
		sizing = config.sizing, color = config.color, overlay_color = config.overlay_color, border = config.border,
		shadow = config.shadow, corner_radius = config.corner_radius, padding = config.padding,
		child_alignment = config.child_alignment,
	}
	status := get_image_status(handle, ui)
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
	style.clip = {horizontal = true, vertical = true}
	if status != .Failed && style.color == nil {style.color = get_palette(ui).color_surface}
	box(style, id, ui)
	if state.layout.layout_failed {return .Failed}
	root := resolve_element_id(state, {})
	if handle != INVALID_IMAGE_HANDLE && entry != nil {
		bounds, found := get_bounds(root, ui)
		edges := resolve_edges(style.padding)
		width := max((found ? bounds.width : widget_axis_length(style.width, settings.content_width)) - f32(edges.left) - f32(edges.right), 0)
		height := max((found ? bounds.height : widget_axis_length(style.height, settings.viewport_height)) - f32(edges.top) - f32(edges.bottom), 0)
		if config.fit == .Contain && iw > 0 && ih > 0 {
			scale := min(width / iw, height / ih)
			width, height = iw * scale, ih * scale
		}
		{box({
			width = width, height = height, image = handle, corner_radius = style.corner_radius,
			image_fit = config.fit == .Cover ? Image_Fit.Cover : Image_Fit.Stretch,
			image_focus = config.focus.? or_else [2]f32{0.5, 0.5}, image_zoom = config.image_zoom,
		}, child_id(root, "pixels", ui = ui), ui)}
	}
	return status
}

Icon_Config :: struct {
	using image: Image_Config,
	size: Maybe(f32),
}

icon :: proc(handle: Image_Handle, config: Icon_Config = {}, id: ID = {}, ui: ^Context = nil) -> Image_Status {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return .Failed}
	style := config.image
	size := config.size.? or_else state.widgets.icon_size
	if size < 0 {return .Failed}
	if style.width == nil {style.width = size}
	if style.height == nil {style.height = size}
	if style.corner_radius == nil {style.corner_radius = 0}
	return image(handle, style, id, ui)
}

Split_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	axis: Axis, // Horizontal means side-by-side panes.
	min_first, min_second, divider_width: Maybe(f32),
	disabled: bool,
}

// Ratio is application-owned. Drag the divider or use arrows/Page keys/Home/End.

Split_Scope :: struct {
	ui: ^Context,
	root, handle: CLAY.ElementId,
	pane_sizes: [2]f32,
	divider: f32,
	vertical, disabled: bool,
	next: int,
}

@(deferred_in_out = split_inline_end)
split_pane :: proc(scope: ^Split_Scope, ratio: ^f32,
	config: Split_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> (changed, opened: bool) #optional_ok {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false, false}
	if scope == nil || scope.ui != nil || ratio == nil {
		log_error("Sati: invalid widget submission", "invalid split scope or value", "widget skipped")
		return false, false
	}
	settings := get_widget_settings(ui)
	divider := config.divider_width.? or_else settings.splitter_width
	first_min, second_min := config.min_first.? or_else settings.row_height, config.min_second.? or_else settings.row_height
	if !(divider > 0 && first_min >= 0 && second_min >= 0 && settings.splitter_step >= 0 && settings.splitter_page_step >= 0) ||
	   math.is_inf(divider) || math.is_inf(first_min) || math.is_inf(second_min) ||
	   math.is_inf(settings.splitter_step) || math.is_inf(settings.splitter_page_step) {
		log_error("Split pane: invalid geometry or step", "the divider width, pane minima, or steps are invalid",
			"use a finite positive divider width and finite nonnegative pane minima and steps")
		return false, false
	}
	vertical := config.axis == .Vertical
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment}
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = vertical ? .TopToBottom : .LeftToRight
	style.child_gap = 0
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false, false}
	root := resolve_element_id(state, {})
	bounds, found := get_bounds(root, ui)
	padding := resolve_edges(style.padding)
	_, previous_length := bounds_axis(bounds, vertical)
	fallback_length := vertical ? settings.viewport_height : settings.content_width
	length := widget_axis_length(vertical ? style.height : style.width, found && previous_length > 0 ? previous_length : fallback_length)
	padding_length := vertical ? f32(padding.top) + f32(padding.bottom) : f32(padding.left) + f32(padding.right)
	inner_length := max(length - padding_length, 0)
	divider = min(divider, inner_length)
	available := inner_length - divider
	low, high := f32(0.5), f32(0.5)
	minimum_total := f64(first_min) + f64(second_min)
	if available > 0 {
		if minimum_total > f64(available) {
			low = f32(f64(first_min) / minimum_total)
			high = low
		} else {
			low = first_min / available
			high = max(low, 1 - second_min / available)
		}
	}
	before := clamp(math.is_nan(ratio^) ? 0.5 : ratio^, low, high)
	next := before
	handle := child_id(root, "divider", ui = ui)
	if !config.disabled && available > 0 {
		key := Element_ID{handle.id}
		if found && state.interaction.results[key].motion.last_position != nil {
			axis := vertical ? 1 : 0
			root_origin, _ := bounds_axis(bounds, vertical)
			start := root_origin + f32(vertical ? padding.top : padding.left)
			track := [2]f32{start, start + inner_length}
			travel := f64(available)
			limits := [2]f64{f64(low) * travel, f64(high) * travel}
			initial := f64(before) * travel
			divider_start := initial
			for event in state.interaction.input.events {
				if event.drag_owner == key {
					divider_start = bounded_drag_step(divider_start, event.position[axis], event.drag_delta[axis], track, limits)
				}
			}
			if divider_start != initial {next = f32(divider_start / travel)}
		}
		next = apply_axis_keys(state, key, next, settings.splitter_step, settings.splitter_page_step, low, high)
	}
	scope^ = {ui = state.ui_context, root = root, handle = handle, pane_sizes = {available * next, available * (1 - next)},
		divider = divider, vertical = vertical, disabled = config.disabled || available <= 0}
	if available > 0 && ratio^ != next {ratio^ = next}
	return next != before, true
}

@(private)
split_inline_end :: proc(scope: ^Split_Scope, _: ^f32, _: Split_Config, _: ID, _: ^Context, _: bool, opened: bool) {
	if !opened {return}
	split_close(scope)
}

@(private)
split_close :: proc(scope: ^Split_Scope) {
	if scope == nil || scope.ui == nil {return}
	defer scope^ = {}
	state := get_context_state(scope.ui)
	if state == nil || !state.in_frame {return}
	if scope.next != len(scope.pane_sizes) && !state.layout.layout_failed {
		log_error("Split pane: missing sections", "the split pane needs two sections", "submit both sections before closing the pane")
	}
	box_close(scope.ui)
}


// Submit two scopes in order. The divider is inserted before the second.
@(deferred_out = widget_box_close)
split_pane_section :: proc(scope: ^Split_Scope) -> ^Context {
	if scope == nil || scope.ui == nil {return nil}
	state := require_frame_state(scope.ui)
	if state == nil || state.layout.layout_failed {return nil}
	if scope.next >= len(scope.pane_sizes) {
		log_error("Sati: invalid widget submission", "split pane already has two sections", "widget skipped")
		return nil
	}
	ui, vertical, pane := scope.ui, scope.vertical, scope.next
	if pane == 1 {
		theme := get_palette(ui)
		_, response := control_box_open({
			width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(scope.divider),
			height = vertical ? Sizing_Axis(scope.divider) : Sizing_Axis(grow()),
			child_alignment = {x = .Center, y = .Center},
		}, {disabled = scope.disabled, touch_drag = true, direction_keys = {.Gamepad},
			cursor = vertical ? Cursor_Style.Resize_Vertical : Cursor_Style.Resize_Horizontal,
		}, scope.handle, ui, focus_ring = false)
		active := response.hovered || response.captured || response.focused
		line := min(scope.divider, active ? 3 : 1)
		{box({width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(line),
			height = vertical ? Sizing_Axis(line) : Sizing_Axis(grow()),
			color = active ? theme.color_focus_border : theme.color_line}, ui = ui)}
		box_close(ui)
	}
	pane_size := scope.pane_sizes[pane]
	scope.next += 1
	return box_open({
		width = vertical ? Sizing_Axis(grow()) : Sizing_Axis(pane_size),
		height = vertical ? Sizing_Axis(pane_size) : Sizing_Axis(grow()),
		clip = {horizontal = true, vertical = true}, layout_direction = .TopToBottom,
	}, child_id(scope.root, "pane", u32(pane), ui), ui)
}

// Flat tree node: parent = -1 is a root. Children may appear anywhere after
// their parent. Selection and expansion live in application state.
Tree_Node :: struct {
	label: string,
	parent: int,
	disabled: bool,
}

Tree_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	indent: Maybe(f32),
	row_height: Maybe(f32),
	disabled: bool,
	multi: ^Multi_Selection,
	children_pending: []bool,
	revision: u64,
	color_selected: Color,
}

Tree_Result :: struct {
	opened: bool,
	changed: bool,
	activated: bool,
	visible: int,
	pending_children: []int,
	first, last: int, // Built row range, in visible order.
}

@(private)
Tree_Entry :: struct {
	parent, row, depth, first_child: int,
	has_children, children_pending: bool,
}

@(private)
Tree_Model :: struct {
	id: u32,
	revision, touched: u64,
	node_source, expansion_source, pending_source: rawptr,
	has_enabled: bool,
	rows, pending_children: [dynamic]int,
	entries: [dynamic]Tree_Entry,
	disabled: [dynamic]bool,
}

@(private)
tree_model_build :: proc(model: ^Tree_Model, expanded: []bool) {
	clear(&model.rows)
	clear(&model.pending_children)
	model.has_enabled = false
	for &entry, index in model.entries {
		entry.row, entry.depth, entry.first_child = -1, 0, -1
		entry.has_children = entry.children_pending
		if entry.parent >= 0 {
			parent := &model.entries[entry.parent]
			parent.has_children = true
			if parent.row < 0 || !expanded[entry.parent] {continue}
			entry.depth = parent.depth + 1
			if !model.disabled[index] && parent.first_child < 0 {parent.first_child = len(model.rows)}
		}
		entry.row = len(model.rows)
		append(&model.rows, index)
		if entry.children_pending && expanded[index] && !model.disabled[index] {append(&model.pending_children, index)}
		if !model.disabled[index] {model.has_enabled = true}
	}
}

@(private)
get_or_build_tree_model :: proc(state: ^State, id: u32, revision: u64, nodes: []Tree_Node, expanded, pending: []bool) -> ^Tree_Model {
	count := len(nodes)
	model: ^Tree_Model
	for &entry in state.tree_models {
		if entry.id != id {continue}
		if entry.touched == state.frame_number {
			log_error("Tree: duplicate ID", "widget skipped", "use a distinct ID for each tree")
			return nil
		}
		model = &entry
		break
	}
	if model != nil && model.touched != 0 && model.revision == revision && len(model.entries) == count &&
	   model.node_source == rawptr(raw_data(nodes)) && model.expansion_source == rawptr(raw_data(expanded)) &&
	   model.pending_source == rawptr(raw_data(pending)) {
		model.touched = state.frame_number
		return model
	}
	pending_count := 0
	for value in pending {if value {pending_count += 1}}
	for node, index in nodes {
		if node.parent < -1 || node.parent >= index {
			log_error("Tree: invalid parent", "widget skipped", "use -1 for a root or the index of an earlier node")
			return nil
		}
	}
	if model == nil {
		if n, err := append(&state.tree_models, Tree_Model{id = id}); n != 1 || err != nil {return nil}
		model = &state.tree_models[len(state.tree_models) - 1]
		model.entries.allocator = state.allocator
		model.rows.allocator, model.pending_children.allocator = state.allocator, state.allocator
		model.disabled.allocator = state.allocator
	}
	if non_zero_reserve(&model.entries, count) != nil ||
	   non_zero_reserve(&model.rows, count) != nil ||
	   non_zero_reserve(&model.pending_children, pending_count) != nil ||
	   non_zero_reserve(&model.disabled, count) != nil {return nil}
	non_zero_resize(&model.entries, count)
	non_zero_resize(&model.disabled, count)
	for node, index in nodes {
		model.entries[index].parent, model.entries[index].children_pending = node.parent, index < len(pending) && pending[index]
		model.disabled[index] = node.disabled
	}
	tree_model_build(model, expanded)
	model.revision, model.touched = revision, state.frame_number
	model.node_source, model.expansion_source, model.pending_source = rawptr(raw_data(nodes)), rawptr(raw_data(expanded)), rawptr(raw_data(pending))
	return model
}

@(private)
tree_model_position :: proc(model: ^Tree_Model, node: int) -> int {
	return node >= 0 && node < len(model.entries) ? model.entries[node].row : -1
}

// Up/Down navigate visible nodes, Right expands or steps into children,
// Left collapses or goes to the parent, Home/End jump. One keyboard stop.
tree :: proc{tree_labels, tree_inline}

Tree_Scope :: struct {
	body: Widget_Rows,
	root: CLAY.ElementId,
	rows: []int,
	entries: []Tree_Entry,
	disabled_nodes: []bool,
	expanded: []bool,
	selected: int,
	disabled: bool,
	indent: f32,
	multi: ^Multi_Selection,
	color_selected: Color,
}

@(private, deferred_in_out = tree_inline_end)
tree_inline :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, selected: ^int, expanded: []bool,
	config: Tree_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> Tree_Result {
	return tree_open(scope, nodes, selected, expanded, config, id, ui)
}

@(private)
tree_inline_end :: proc(scope: ^Tree_Scope, _: []Tree_Node, _: ^int, _: []bool, _: Tree_Config, _: ID, _: ^Context, result: Tree_Result) {
	if !result.opened {return}
	close_row_view(&scope.body)
	scope^ = {}
}

// Convert a row from the returned visible range to its index in nodes.
get_tree_source_node :: proc(scope: ^Tree_Scope, row: int) -> int {
	if scope == nil || scope.body.ui == nil || row < scope.body.row_begin || row >= scope.body.row_end {return -1}
	state := get_context_state(scope.body.ui)
	if state == nil || !state.in_frame {return -1}
	return scope.rows[row]
}

@(deferred_out = widget_box_close)
tree_row :: proc(scope: ^Tree_Scope, row: int, show_marker := true, foreground: ^RGBA = nil) -> ^Context {
	if scope == nil {return nil}
	state := advance_to_row(&scope.body, row)
	if state == nil {return nil}
	ui := scope.body.ui
	node := scope.rows[row]
	settings, theme := &state.widgets, get_palette(ui)
	disabled := scope.disabled || scope.disabled_nodes[node]
	selected := scope.multi != nil ? scope.multi.items[node] : node == scope.selected
	row_id := child_id(scope.root, "node", u32(node), ui)
	color := widget_selection_row(state, scope.root, row_id,
		{width = grow(), height = scope.body.height, padding = Padding{left = 3, right = 4}},
		selected, node == scope.selected, disabled, scope.color_selected)
	if foreground != nil {foreground^ = color}
	entry := scope.entries[node]
	if entry.depth > 0 && scope.indent > 0 {
		box({width = f32(entry.depth) * scope.indent, height = grow(), child_alignment = {x = .Right}}, ui = ui)
		{box({width = 1, height = grow(), color = theme.color_line}, ui = ui)}
		{box({width = scope.indent / 2, height = 1}, ui = ui)}
	}
	if show_marker && settings.tree_disclosure_width > 0 {
		disclosure := child_id(row_id, "disclosure", ui = ui)
		box({width = settings.tree_disclosure_width, height = grow(), child_alignment = {x = .Center, y = .Center}},
			disclosure, ui)
		if entry.has_children {
			response := interact(disclosure, {pointer_only = true, disabled = disabled}, ui)
			mark := color
			if response.hovered {mark = theme.color_text_bright}
			widget_chevron(scope.expanded[node] ? .Down : .Right, settings.icon_size, mark, ui)
		}
	}
	return ui
}

@(private)
tree_labels :: proc(nodes: []Tree_Node, selected: ^int, expanded: []bool,
	config: Tree_Config = {}, id: ID = {}, ui: ^Context = nil, label_style: Text_Config = {},
) -> Tree_Result {
	scope: Tree_Scope
	result := tree_open(&scope, nodes, selected, expanded, config, id, ui)
	defer close_row_view(&scope.body)
	for row in result.first ..< result.last {
		foreground: RGBA
		if tree_row(&scope, row, foreground = &foreground) != nil {
			node := get_tree_source_node(&scope, row)
			style := label_style
			if style.color == nil {style.color = foreground}
			if style.font_size == 0 {style.font_size = 12}
			text(nodes[node].label, style, ui)
		}
	}
	return result
}

@(private)
tree_open :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, selected: ^int, expanded: []bool,
	config: Tree_Config, id: ID, ui: ^Context,
) -> Tree_Result {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return {}}
	if scope == nil || scope.body.ui != nil || selected == nil || len(expanded) < len(nodes) ||
	   len(nodes) > max(int) / size_of(Tree_Entry) || u64(len(nodes)) > u64(max(u32)) ||
	   (config.multi != nil && len(config.multi.items) != len(nodes)) {
		log_error("Tree: invalid submission", "widget skipped", "check the scope, selection and node array lengths")
		return {}
	}
	if config.children_pending != nil && len(config.children_pending) != len(nodes) {
		log_error("Tree: invalid pending child flags", "provide one flag per source node", "")
		return {}
	}
	settings := get_widget_settings(ui)
	repaired := len(nodes) == 0 ? -1 : clamp(selected^, 0, len(nodes) - 1)
	row_height := config.row_height.? or_else settings.tree_row_height
	indent := config.indent.? or_else settings.tree_indent
	if row_height == 0 {return {}}
	if !(row_height > 0) || math.is_inf(row_height) || math.is_inf(f32(len(nodes)) * row_height) {
		log_error("Sati: invalid widget submission", "invalid row height or content extent", "widget skipped")
		return {}
	}
	if !(indent >= 0 && settings.tree_disclosure_width >= 0) ||
	   math.is_inf(f32(len(nodes)) * indent) || math.is_inf(settings.tree_disclosure_width) {
		log_error("Sati: invalid widget submission", "invalid tree indentation or disclosure width", "widget skipped")
		return {}
	}
	theme := get_palette(ui)
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment}
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return {}}
	root := resolve_element_id(state, {})
	model := get_or_build_tree_model(state, root.id, config.revision, nodes, expanded, config.children_pending)
	if model == nil {
		log_error("Tree: visible rows unavailable", "widget skipped", "check the tree input and available memory")
		box_close(ui)
		return {}
	}
	visible, source_disabled := model.rows[:], model.disabled[:]
	disabled := config.disabled || !model.has_enabled
	root_response := interact(root, {disabled = disabled, selection_keys = config.multi != nil, direction_keys = {.Gamepad}}, ui)
	scroll_id := child_id(root, "scroll", ui = ui)
	viewport_id := child_id(scroll_id, "viewport", ui = ui)
	info := scroll_pane_input(viewport_id, {}, ui)
	view_height := widget_rows_height(info, style, settings.viewport_height)
	position := tree_model_position(model, repaired)
	if position >= 0 && source_disabled[visible[position]] {
		position = model.has_enabled ? item_find(source_disabled, position, len(visible), 1, visible) : -1
		repaired = selection_source(visible, position)
	}
	if selected^ != repaired {selected^ = repaired}
	before := repaired
	expansion_changed := false
	multi_changed := false
	if !disabled {
		_, multi_changed = row_selection_input(&position, config.multi, visible, source_disabled, len(visible),
			widget_rows_page(view_height, row_height, len(visible)), root, state)
		previous := position
		if consume_key_press(.Right, root, ui) && position >= 0 && position < len(visible) && !source_disabled[visible[position]] {
			index := visible[position]
			entry := model.entries[index]
			if !expanded[index] {
				if entry.has_children {expanded[index] = true; expansion_changed = true}
			} else if entry.first_child >= 0 {
				position = entry.first_child
			}
		}
		if consume_key_press(.Left, root, ui) && position >= 0 && position < len(visible) && !source_disabled[visible[position]] {
			index := visible[position]
			if model.entries[index].has_children && expanded[index] {
				expanded[index] = false
				expansion_changed = true
			} else {
				child := index
				for parent := model.entries[child].parent; parent >= 0; parent = model.entries[child].parent {
					if !source_disabled[parent] && model.entries[parent].row >= 0 {
						position = model.entries[parent].row
						break
					}
					child = parent
				}
			}
		}
		// Apply the new position using the pre-navigation visible order.
		if position >= 0 && position < len(visible) && selected^ != visible[position] {selected^ = visible[position]}
		if position != previous &&
			selection_apply(config.multi, visible, source_disabled, len(visible), previous, position, {}) {multi_changed = true}
	}
	activation := root_response.activated
	if activation && position >= 0 && position < len(visible) {
		index := visible[position]
		if model.entries[index].has_children {
			for event in state.interaction.input.events {
				if event.activated && event.target.id == root.id &&
				   (event.scancode == .RETURN || event.scancode == .KP_ENTER) {
					expanded[index] = !expanded[index]
					expansion_changed = true
					activation = false
				}
			}
		}
	}
	first, last := widget_rows_range(info, viewport_id, view_height, row_height, len(visible),
		selected^ != before ? position : -1, &state.layout)
	result := Tree_Result{
		opened = true,
		activated = activation,
		visible = len(visible),
		first = first, last = last,
	}
	if !disabled && len(state.interaction.activations) > 0 {
		for row in first ..< last {
			node := visible[row]
			row_id := child_id(root, "node", u32(node), ui)
			if source_disabled[node] {continue}
			if model.entries[node].has_children && get_response(child_id(row_id, "disclosure", ui = ui), ui).activated {
				set_focus(root, visible = false, ui = ui)
				expanded[node] = !expanded[node]
				expansion_changed = true
				break
			}
			hit := state.interaction.results[Element_ID{row_id.id}]
			if hit.activation_index_1based == 0 {continue}
			widget_row_select(selected, &position, config.multi, visible, source_disabled, len(visible),
				row, hit, root, &multi_changed, &result.activated, state)
			break
		}
	}
	if expansion_changed {
		tree_model_build(model, expanded)
		visible = model.rows[:]
		position = tree_model_position(model, selected^)
		result.visible = len(visible)
		result.first, result.last = widget_rows_range(info, viewport_id, view_height, row_height, len(visible),
			selected^ != before ? position : -1, &state.layout)
	}
	scope^ = {body = open_row_view(state, scroll_id, result.first, result.last, len(visible), row_height),
		root = root, rows = visible, entries = model.entries[:], disabled_nodes = source_disabled, expanded = expanded, selected = selected^, disabled = disabled, indent = indent,
		multi = config.multi, color_selected = config.color_selected}
	if !config.disabled {result.pending_children = model.pending_children[:]}
	result.changed = selected^ != before || multi_changed
	return result
}

// Sort comparison returns negative when a comes before b.
Table_Compare :: #type proc(a, b: int, column: int, data: rawptr) -> int

Table_Column_Resize :: struct {
	minimum, maximum, fit_width: Maybe(f32),
}

Table_Column :: struct {
	title: string,
	width: Maybe(f32), // Omitted columns share the remaining width.
	sortable, movable: bool,
	numeric: bool,
	resize: Maybe(Table_Column_Resize),
}

Table_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_gap: Maybe(u16),
	child_alignment: Child_Alignment,
	columns: []Table_Column,
	column_order: []int,
	visible_rows: Maybe([]int),
	load_more_threshold: int,
	order: []int, // Optional display-to-source permutation. Update between submissions.
	row_height: Maybe(f32),
	header_height: Maybe(f32),
	disabled: bool,
	disabled_items: []bool, // Optional per-row disabled flags.
	multi: ^Multi_Selection,
	header_style: Text_Config,
	color_selected: Color,

	compare: Table_Compare,
	revision: u64,
	data: rawptr,
}

Table_Result :: struct {
	opened: bool,
	changed: bool,
	activated: bool,
	sorted, resized, reordered, load_more: bool,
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

@(private)
Table_Model_Key :: struct {
	revision: u64,
	row_count_source, row_count_visible, column, disabled_count: int,
	descending, supplied: bool,
	compare: Table_Compare,
	data, order_source, disabled_source: rawptr,
}

@(private)
Table_Model :: struct {
	id: u32,
	touched: u64,
	key: Table_Model_Key,
	mappings: [dynamic]int,
	has_enabled: bool,
}

@(private)
get_or_build_table_model :: proc(state: ^State, id: u32, key: Table_Model_Key, config: Table_Config, supplied_order: []int,
) -> (display_to_source, source_to_display: []int, has_enabled: bool, failure: string) {
	slot := len(state.table_models)
	for model, index in state.table_models {
		if model.id == id {slot = index; break}
	}
	if slot == len(state.table_models) {
		model := Table_Model{id = id, key = {row_count_source = -1}}
		model.mappings.allocator = state.allocator
		if _, err := append(&state.table_models, model); err != nil {
			return nil, nil, false, "could not allocate a table entry"
		}
	}
	model := &state.table_models[slot]
	if model.touched == state.frame_number {
		return nil, nil, false, "two table submissions used the same element ID"
	}
	model.touched = state.frame_number
	mapped := key.supplied || key.compare != nil
	if key == model.key {
		if mapped {
			display_to_source, source_to_display = model.mappings[:key.row_count_visible], model.mappings[key.row_count_visible:key.row_count_visible + key.row_count_source]
		}
		return display_to_source, source_to_display, model.has_enabled, ""
	}
	model.key = {row_count_source = -1}
	if mapped {
		if key.row_count_source > max(int) / size_of(int) - key.row_count_visible ||
		   key.row_count_source + key.row_count_visible > len(model.mappings) && non_zero_resize(&model.mappings, key.row_count_source + key.row_count_visible) != nil {
			return nil, nil, false, "could not allocate table row mappings"
		}
		display_to_source, source_to_display = model.mappings[:key.row_count_visible], model.mappings[key.row_count_visible:key.row_count_visible + key.row_count_source]
		if key.supplied {
			for &position in source_to_display {position = -1}
			for source, row in supplied_order {
				if source < 0 || source >= key.row_count_source || source_to_display[source] >= 0 {
					return nil, nil, false, "the supplied source row indices must be in range and unique"
				}
				source_to_display[source] = row
			}
			copy(display_to_source, supplied_order)
		} else {
			for &source, row in display_to_source {source = row}
		}
		if key.compare != nil {
			ctx := Table_Sort_Context{column = key.column, descending = key.descending, data = config.data, compare = key.compare}
			slice.sort_by_with_data(display_to_source, table_less, &ctx)
			for source, row in display_to_source {source_to_display[source] = row}
		}
	}
	if display_to_source == nil {
		has_enabled = key.disabled_count < key.row_count_source
		if !has_enabled {
			for disabled in config.disabled_items[:key.row_count_source] {
				if !disabled {has_enabled = true; break}
			}
		}
	} else {
		for source in display_to_source {
			if !item_disabled(config.disabled_items, source) {has_enabled = true; break}
		}
	}
	state.table_models[slot].key = key
	state.table_models[slot].has_enabled = has_enabled
	return display_to_source, source_to_display, has_enabled, ""
}

// Application owns selection and sort state; the widget owns hit/scroll behavior.
// Clicking a sortable header toggles direction. Rows are virtualized.
// If sort workspace runs out, selection and sort state are preserved and end_frame returns false.

Table_Scope :: struct {
	body: Widget_Rows,
	root, row_id: CLAY.ElementId,
	columns: []Table_Column,
	column_order: []int,
	multi: ^Multi_Selection,
	color_selected: Color,
	display_to_source: []int,
	source_disabled: []bool,
	selected: int,
	disabled: bool,
	header_focused: bool,
	auto_width: f32,
	next_column: int,
}

// Submit table_row scopes for the returned [first, last) display range.
// A header click updates sort state; use that state to prepare the next order.
@(deferred_in_out = table_inline_end)
table :: proc(scope: ^Table_Scope, row_count: int, selected: ^int,
	sort_column: ^int, sort_descending: ^bool,
	config: Table_Config = {}, id: ID = {}, ui: ^Context = nil,
) -> Table_Result {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return {}}
	visible_rows, filtered := config.visible_rows.?
	if scope == nil || scope.body.ui != nil || row_count < 0 || u64(row_count) > u64(max(u32)) ||
	   row_count > max(int) / size_of(int) || selected == nil || sort_column == nil || sort_descending == nil ||
	   len(config.columns) == 0 || u64(len(config.columns)) > u64(max(u32)) ||
	   config.multi != nil && len(config.multi.items) != row_count ||
	   config.order != nil && (len(config.order) != row_count || filtered) ||
	   len(visible_rows) > row_count ||
	   config.column_order != nil && len(config.column_order) != len(config.columns) {
		log_error("Table: invalid submission", "invalid scope, row count, configuration or value pointers", "check the table arguments")
		return {}
	}
	if config.column_order != nil {
		seen, err := make([]bool, len(config.columns), scratch_allocator(&state.scratch))
		if err != nil {layout_submit_failed(state, "could not validate table column order"); return {}}
		for column in config.column_order {
			if column < 0 || column >= len(config.columns) || seen[column] {
				log_error("Table: invalid column order", "column indices must form a permutation", "")
				return {}
			}
			seen[column] = true
		}
	}
	supplied := filtered || config.order != nil
	source_order := filtered ? visible_rows : config.order
	visible := filtered ? len(visible_rows) : row_count
	settings, theme := get_widget_settings(ui), get_palette(ui)
	repaired := row_count == 0 ? -1 : clamp(selected^, 0, row_count - 1)
	sort_before, descending_before := sort_column^, sort_descending^
	sort_baseline := clamp(sort_before, -1, len(config.columns) - 1)
	row_height := config.row_height.? or_else settings.row_height
	if row_height == 0 {return {}}
	if !(row_height > 0) || math.is_inf(row_height) || math.is_inf(f32(visible) * row_height) {
		log_error("Sati: invalid widget submission", "invalid row height or content extent", "widget skipped")
		return {}
	}
	header_height := config.header_height.? or_else settings.table_header_height
	if !(header_height >= 0) || math.is_inf(header_height) {
		log_error("Sati: invalid widget submission", "invalid table header height", "widget skipped")
		return {}
	}
	for column in config.columns {
		if width, specified := column.width.?; specified && (!(width >= 0) || math.is_inf(width)) {
			log_error("Sati: invalid widget submission", "invalid table column width", "widget skipped")
			return {}
		}
	}
	for column in config.columns {
		if resize, resizable := column.resize.?; resizable {
			low, high := resize.minimum.? or_else 24, resize.maximum.? or_else max(f32)
			fit_width := resize.fit_width.? or_else low
			if !(low > 0 && high >= low && fit_width > 0) ||
			   math.is_inf(low) || math.is_inf(high) || math.is_inf(fit_width) {
				log_error("Table: invalid resize limits", "use finite positive widths", "")
				return {}
			}
		}
	}
	style := Box_Config{sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_gap = config.child_gap, child_alignment = config.child_alignment}
	if style.width == nil {style.width = settings.content_width}
	if style.height == nil {style.height = settings.viewport_height}
	style.layout_direction = .TopToBottom
	if style.color == nil {style.color = theme.color_background}
	if style.corner_radius == nil {style.corner_radius = settings.corner_radius}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return {}}
	root := resolve_element_id(state, {})
	scroll_id := child_id(root, "scroll", ui = ui)
	viewport_id := child_id(scroll_id, "viewport", ui = ui)
	info := scroll_pane_input(viewport_id, {horizontal = true}, ui)
	bounds, _ := get_bounds(root, ui)
	view_height := widget_rows_height(info, style, settings.viewport_height, header_height + f32(style.child_gap.? or_else 0))
	auto_width := widget_axis_length(style.width, bounds.width > 0 ? bounds.width : settings.content_width)
	padding := resolve_edges(style.padding)
	auto_width -= f32(padding.left) + f32(padding.right)
	if settings.scrollbar_width > 0 && f32(visible) * row_height > view_height {
		auto_width -= settings.scrollbar_width + f32(settings.scrollbar_gap)
	}
	available_width := max(auto_width, 0)
	fixed_width: f32
	flex := 0
	for column in config.columns {
		if width, ok := column.width.?; ok {fixed_width += width} else {flex += 1}
	}
	auto_width = max(available_width - fixed_width, 0) / f32(max(flex, 1))
	resized := false
	if !config.disabled && header_height > 0 && len(state.interaction.input.events) > 0 {
		for &column, index in config.columns {
			limits, resizable := column.resize.?
			if !resizable {continue}
			handle := child_id(root, "column-resize", u32(index), ui)
			key := Element_ID{handle.id}
			if &state.interaction.results[key] == nil && state.interaction.focus.id != key {continue}
			low := limits.minimum.? or_else 24
			high := limits.maximum.? or_else max(f32)
			before := column.width.? or_else auto_width
			width := before
			edited := false
			for &event in state.interaction.input.events {
				if event.drag_owner == key && event.drag_delta.x != 0 {
					width = clamp(f32(clamp(f64(width) + f64(event.drag_delta.x), f64(low), f64(high))), low, high)
					edited = true
				}
				if event.kind == .Pointer_Up && event.target == key && event.click_count == 2 && limits.fit_width != nil {
					width = clamp(limits.fit_width.?, low, high)
					edited = true
				}
				if event.kind != .Key_Down || event.target != key || event.consumed || event.editing ||
				   event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
				#partial switch event.scancode {
				case .LEFT: width = clamp(width - 8, low, high)
				case .RIGHT: width = clamp(width + 8, low, high)
				case .HOME: width = low
				case .RETURN, .KP_ENTER:
					if limits.fit_width == nil {continue}
					width = clamp(limits.fit_width.?, low, high)
				case: continue
				}
				event.consumed, edited = true, true
			}
			if edited && width != before {
				if old, explicit := column.width.?; explicit {fixed_width -= old}
				else {flex -= 1}
				fixed_width += width
				column.width, resized = width, true
			}
		}
		auto_width = max(available_width - fixed_width, 0) / f32(max(flex, 1))
	}
	reordered := false
	if !config.disabled && config.column_order != nil && header_height > 0 {
		header_bounds, found := get_bounds(child_id(root, "header", ui = ui), ui)
		for event in state.interaction.input.events {
			if event.kind != .Pointer_Up || !event.dragged || !found ||
			   event.position.x < header_bounds.x || event.position.x >= header_bounds.x + header_bounds.width ||
			   event.position.y < header_bounds.y || event.position.y >= header_bounds.y + header_bounds.height {continue}
			from := -1
			to := -1
			for index, display in config.column_order {
				column := config.columns[index]
				if (column.width.? or_else auto_width) <= 0 {continue}
				header := child_id(root, "column", u32(index), ui)
				if column.movable && header.id == event.drag_owner.id {from = display}
				if geometry, valid := get_bounds(header, ui); valid && event.position.x >= geometry.x && event.position.x < geometry.x + geometry.width {
					to = display
				}
			}
			if from < 0 || to < 0 || from == to {continue}
			source := config.column_order[from]
			if from < to {copy(config.column_order[from:to], config.column_order[from + 1:to + 1])}
			else {copy(config.column_order[to + 1:from + 1], config.column_order[to:from])}
			config.column_order[to] = source
			reordered = true
		}
	}
	content_width: f32
	headers_disabled := config.disabled || visible == 0 || header_height == 0
	focus_reveal := false
	if state.interaction.focus.visible && !headers_disabled {
		for event in state.interaction.input.events {
			if event.focus_before != event.focus_after && event.focus_after == state.interaction.focus.id {
				focus_reveal = true
				break
			}
		}
	}
	for display in 0 ..< len(config.columns) {
		index := selection_source(config.column_order, display)
		column := config.columns[index]
		width := column.width.? or_else auto_width
		if focus_reveal && column.sortable && width > 0 && info.viewport.x > 0 &&
		   state.interaction.focus.id.id == child_id(root, "column", u32(index), ui).id {
			info.offset.x = clamp(info.offset.x, content_width + min(width, info.viewport.x) - info.viewport.x, content_width)
		}
		content_width += width
	}
	if math.is_inf(content_width) {
		log_error("Sati: invalid widget submission", "invalid table content width", "widget skipped")
		box_close(ui)
		return {}
	}
	info.offset.x = clamp(info.offset.x, 0, max(content_width - info.viewport.x, 0))
	scroll_position_write(&state.layout, viewport_id, info.offset)
	next_column, next_descending := sort_baseline, descending_before
	if !headers_disabled {
		for activation in state.interaction.activations {
			for column, index in config.columns {
				if !column.sortable || (column.width.? or_else auto_width) <= 0 {continue}
				if child_id(root, "column", u32(index), ui).id == activation.target.id {
					next_descending = next_column == index && !next_descending
					next_column = index
					break
				}
			}
		}
	}
	key := Table_Model_Key{
		revision = config.revision, row_count_source = row_count, row_count_visible = visible, column = next_column, descending = next_descending,
		disabled_count = min(len(config.disabled_items), row_count), supplied = supplied,
		data = config.data, order_source = rawptr(raw_data(source_order)), disabled_source = rawptr(raw_data(config.disabled_items)),
	}
	if next_column >= 0 && config.columns[next_column].sortable {key.compare = config.compare}
	display_to_source, source_to_display, has_enabled, failure := get_or_build_table_model(state, root.id, key, config, source_order)
	if failure != "" {
		log_error("Table: could not build row mappings", failure, "widget skipped")
		box_close(ui)
		return {}
	}
	if state.layout.layout_failed {box_close(ui); return {}}
	source_disabled := config.disabled_items
	position := -1
	if has_enabled {
		position = source_to_display != nil ? source_to_display[repaired] : repaired
		position = item_find(source_disabled, position, visible, 1, display_to_source)
	}
	sorted := next_column != sort_baseline || next_descending != descending_before
	if sort_column^ != next_column {sort_column^ = next_column}
	if sort_descending^ != next_descending {sort_descending^ = next_descending}
	before := selection_source(display_to_source, position)
	if selected^ != before {selected^ = before}
	disabled := config.disabled || position < 0
	root_response := interact(root, {disabled = disabled, selection_keys = config.multi != nil, direction_keys = {.Gamepad}}, ui)
	multi_changed := false
	if !disabled {
		page := widget_rows_page(view_height, row_height, visible)
		_, multi_changed = row_selection_input(&position, config.multi, display_to_source, source_disabled, visible, page, root, state)
		if source := selection_source(display_to_source, position); selected^ != source {selected^ = source}
	}
	first, last := widget_rows_range(info, viewport_id, view_height, row_height, visible,
		selected^ != before ? position : -1, &state.layout)
	header_focused := false
	_, vertical_bar, _ := scroll_pane_bars(info, viewport_id, {horizontal = true}, ui)
	{
		box({width = grow(), height = header_height, layout_direction = .LeftToRight,
			child_gap = settings.scrollbar_gap, color = theme.color_header}, ui = ui)
		{
			box({width = grow(), height = header_height, layout_direction = .LeftToRight,
				clip = {horizontal = true, childOffset = {-info.offset.x, 0}}},
				child_id(root, "header", ui = ui), ui)
			for display in 0 ..< len(config.columns) {
				index := selection_source(config.column_order, display)
				column := config.columns[index]
				column_id := child_id(root, "column", u32(index), ui)
				width := column.width.? or_else auto_width
				if width <= 0 {continue}
				enabled := column.sortable && !headers_disabled
				sorted_column := index == next_column
				header_focused = header_focused || enabled && state.interaction.focus.id.id == column_id.id
				header := Box_Config{width = width, height = header_height, child_gap = 4,
					padding = Padding{left = 9, right = 9},
					child_alignment = {x = column.numeric ? .Right : .Left, y = .Center}}
				if display + 1 < len(config.columns) {
					header.border = Border{width = Border_Width{right = settings.border_width}, color = theme.color_line}
				}
				if sorted_column {header.color = theme.color_surface}
				response: Response
				movable := column.movable && config.column_order != nil
				if column.sortable || movable {
					response = interact(column_id, {disabled = config.disabled || !enabled && !movable, touch_drag = movable,
						pointer_only = movable && !enabled, cursor = movable ? Cursor_Style.Move : .Default}, ui)
				}
				if response.hovered || movable && response.captured {header.color = theme.color_hovered}
				if response.focused {
					header.border = widget_border_add(state, header.border, {width = settings.focus_width, color = theme.color_focus_border})
				}
				box_open(header, column_id, ui)
				defer box_close(ui)
				label := config.header_style
				if label.font_size == 0 {label.font_size = 12}
				if label.color == nil {
					label.color = headers_disabled ? theme.color_text_disabled : theme.color_text_secondary
					if enabled && sorted_column {label.color = theme.color_text}
				}
				direction: Chevron_Direction = next_descending ? .Down : .Up
				mark := enabled ? theme.color_accent : theme.color_text_disabled
				if !column.numeric {text(column.title, label, ui)}
				if column.sortable {
					if sorted_column {widget_chevron(direction, settings.icon_size, mark, ui)}
					else {{box({width = settings.icon_size, height = settings.icon_size}, ui = ui)}}
				}
				if column.numeric {text(column.title, label, ui)}
				if column.resize != nil {
					handle := child_id(root, "column-resize", u32(index), ui)
					{
						box({width = min(8, width), height = header_height, child_alignment = {x = .Right, y = .Center},
							floating = {attachTo = .Parent, clipTo = .AttachedParent,
								attachment = {element = .RightCenter, parent = .RightCenter},
								zIndex = state.layout.box_stack[len(state.layout.box_stack) - 1].z_index}}, handle, ui)
						resize := interact(handle, {disabled = config.disabled, cursor = .Resize_Horizontal, touch_drag = true}, ui)
						if resize.hovered || resize.focused || resize.captured {
							{box({width = f32(2), height = grow(), color = theme.color_focus_border}, ui = ui)}
						}
					}
				}
			}
		}
		if vertical_bar {
			box({width = settings.scrollbar_width, height = header_height}, ui = ui)
		}
	}
	result := Table_Result{opened = true, activated = root_response.activated, sorted = sorted, resized = resized, reordered = reordered, first = first, last = last,
		load_more = config.load_more_threshold > 0 && visible - last < config.load_more_threshold}
	if !disabled && len(state.interaction.activations) > 0 {
		for row in result.first ..< result.last {
			index := selection_source(display_to_source, row)
			row_id := child_id(root, "row", u32(index), ui)
			hit := state.interaction.results[Element_ID{row_id.id}]
			if item_disabled(source_disabled, index) || hit.activation_index_1based == 0 {continue}
			widget_row_select(selected, &position, config.multi, display_to_source, source_disabled, visible,
				row, hit, root, &multi_changed, &result.activated, state)
		}
	}
	scope^ = {
		body = open_row_view(state, scroll_id, result.first, result.last, visible, row_height, table_width = content_width),
		root = root, columns = config.columns, column_order = config.column_order, multi = config.multi, color_selected = config.color_selected,
		display_to_source = display_to_source, source_disabled = source_disabled,
		selected = selected^, disabled = disabled, auto_width = auto_width, header_focused = header_focused,
	}
	result.changed = selected^ != before || multi_changed || sorted || resized || reordered
	return result
}

@(private)
table_inline_end :: proc(scope: ^Table_Scope, _: int, _: ^int, _: ^int, _: ^bool,
	_: Table_Config, _: ID, _: ^Context, result: Table_Result,
) {
	if !result.opened {return}
	close_row_view(&scope.body)
	scope^ = {}
}

get_table_source_row :: proc(scope: ^Table_Scope, row: int) -> int {
	if scope == nil || scope.body.ui == nil || row < scope.body.row_begin || row >= scope.body.row_end {return -1}
	state := get_context_state(scope.body.ui)
	if state == nil || !state.in_frame {return -1}
	return selection_source(scope.display_to_source, row)
}

@(deferred_out = widget_box_close)
table_row :: proc(scope: ^Table_Scope, row: int, foreground: ^RGBA = nil) -> ^Context {
	if scope == nil {return nil}
	state := advance_to_row(&scope.body, row)
	if state == nil {return nil}
	ui := scope.body.ui
	index := selection_source(scope.display_to_source, row)
	scope.row_id = child_id(scope.root, "row", u32(index), ui)
	selected := scope.multi != nil ? scope.multi.items[index] : index == scope.selected
	color := widget_selection_row(state, scope.root, scope.row_id, {width = scope.body.width, height = scope.body.height},
		selected, index == scope.selected, scope.disabled || item_disabled(scope.source_disabled, index),
		scope.color_selected, header_focused = scope.header_focused)
	if foreground != nil {foreground^ = color}
	scope.next_column = 0
	return ui
}

get_table_source_column :: proc(scope: ^Table_Scope, display_column: int) -> int {
	if scope == nil || scope.body.ui == nil || display_column < 0 || display_column >= len(scope.columns) {return -1}
	return selection_source(scope.column_order, display_column)
}

Table_Cell_Config :: struct {
	using layout: Box_Layout,
	using paint: Box_Paint,
	clip: CLAY.ClipElementConfig,
}

// Advance one column in the current row. A zero-width column is skipped.
@(deferred_in_out = table_cell_end)
table_cell :: proc(scope: ^Table_Scope, config: Table_Cell_Config = {}, id: ID = {}) -> bool {
	if scope == nil {return false}
	state := widget_scope_at_depth(scope.body.ui, scope.body.depth + 1)
	if state == nil || state.layout.layout_failed {return false}
	ui := scope.body.ui
	if scope.next_column >= len(scope.columns) {
		log_error("Sati: invalid widget submission", "table row has no remaining columns", "widget skipped")
		return false
	}
	index := get_table_source_column(scope, scope.next_column)
	column := scope.columns[index]
	scope.next_column += 1
	width := column.width.? or_else scope.auto_width
	if width <= 0 {return false}
	style := Box_Config{width = width, height = scope.body.height, layout = config.layout, paint = config.paint, clip = config.clip}
	if style.padding == nil {style.padding = Padding{left = 9, right = 9}}
	if style.child_alignment.x == nil {style.child_alignment.x = column.numeric ? .Right : .Left}
	if style.child_alignment.y == nil {style.child_alignment.y = .Center}
	element := id
	if element == nil {element = child_id(scope.row_id, "cell", u32(index), ui)}
	box_open(style, element, ui)
	return true
}

@(private)
table_cell_end :: proc(scope: ^Table_Scope, _: Table_Cell_Config, _: ID, opened: bool) {
	if opened && scope != nil && scope.body.ui != nil {box_close(scope.body.ui)}
}


@(private)
widget_focus_outline :: proc(width: f32, color: Color, gap: f32, ui: ^Context, radius: f32 = 0) {
	if width <= 0 {return}
	if solid, ok := color.(RGBA); ok && solid.a <= 0 {return}
	expansion := width + gap
	box({width = grow(), height = grow(), corner_radius = radius,
		border = Border{width = width, color = color},
		floating = {attachTo = .Parent, expand = {expansion, expansion},
			clipTo = .AttachedParent, pointerCaptureMode = .Passthrough}}, ui = ui)
}

@(private)
widget_border_add :: proc(state: ^State, border: Borders, layer: Border) -> Borders {
	border := border
	existing := paint_layers(&border)
	if len(existing) == 0 {return layer}
	if len(existing) >= max(int) / size_of(Border) {
		layout_submit_failed(state, "border layers exceed the addressable storage range")
		return {}
	}
	layers, error := make([]Border, len(existing) + 1, scratch_allocator(&state.scratch))
	if error != nil {
		layout_submit_failed(state, "could not allocate a widget border")
		return {}
	}
	copy(layers, existing)
	layers[len(existing)] = layer
	return layers
}

Grid_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	aspect_ratio: CLAY.AspectRatioElementConfig,
	floating: CLAY.FloatingElementConfig,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
	columns, rows: []f32, // Track sizes in layout units.
	column_gap, row_gap: u16,
}

// One frame-local scope. Use one value per open grid.
Grid_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	depth: int,
	x, y: []f32, // Track starts, including the trailing gap.
	column_gap, row_gap: f32,
}

// Track sizes are explicit. Cells may be submitted in any order.
@(deferred_in_out = grid_end)
grid :: proc(scope: ^Grid_Scope, config: Grid_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if scope == nil || scope.ui != nil {
		log_error("Sati: invalid widget submission", "invalid grid scope", "widget skipped")
		return false
	}
	track_limit := max(int) / size_of(f32) - 2
	if len(config.columns) > track_limit || len(config.rows) > track_limit - len(config.columns) {
		log_error("Grid: cannot store tracks", "the track count is too large", "reduce the grid track count")
		return false
	}
	row_start := len(config.columns) + 1
	offsets, err := make([]f32, row_start + len(config.rows) + 1, scratch_allocator(&state.scratch))
	if err != nil {
		log_error("Grid: could not allocate row layout", "frame scratch allocation failed", "widget skipped")
		return false
	}
	x, y := offsets[:row_start], offsets[row_start:]
	gap_x, gap_y := f32(config.column_gap), f32(config.row_gap)
	if !grid_track_offsets(x, config.columns, gap_x) || !grid_track_offsets(y, config.rows, gap_y) {
		log_error("Grid: invalid track sizes", "a track or its accumulated extent is invalid",
			"use finite nonnegative track sizes with a finite total extent")
		return false
	}
	width, height := max(x[len(x) - 1] - gap_x, 0), max(y[len(y) - 1] - gap_y, 0)
	style := Box_Config{
		sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment, layout_direction = .TopToBottom,
		aspect_ratio = config.aspect_ratio, floating = config.floating,
		clip = config.clip, user_data = config.user_data,
	}
	if style.width == nil {style.width = grow(min = width)}
	if style.height == nil {style.height = fit(min = height)}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false}
	box_open({width = width, height = height}, ui = ui)
	scope^ = {
		ui = state.ui_context, root = resolve_element_id(state, {}), depth = layout_box_depth(&state.layout),
		x = x, y = y, column_gap = gap_x, row_gap = gap_y,
	}
	return true
}

@(private)
grid_track_offsets :: proc(offsets, tracks: []f32, gap: f32) -> bool {
	for size, i in tracks {
		if !(size >= 0) || math.is_inf(size) {return false}
		offsets[i + 1] = offsets[i] + size + gap
		if math.is_inf(offsets[i + 1]) {return false}
	}
	return true
}

@(private)
grid_end :: proc(scope: ^Grid_Scope, _: Grid_Config, _: ID, _: ^Context, opened: bool) {
	if !opened || scope == nil {return}
	defer scope^ = {}
	if widget_scope_at_depth(scope.ui, scope.depth) == nil {return}
	box_close(scope.ui)
	box_close(scope.ui)
}

Grid_Cell_Config :: struct {
	using layout: Box_Layout,
	using paint: Box_Paint,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
	row_span, column_span: Maybe(int), // Default: one track each.
}

@(deferred_in_out = grid_cell_end)
grid_cell :: proc(scope: ^Grid_Scope, row, column: int,
	config: Grid_Cell_Config = {}, id: ID = {},
) -> bool {
	if scope == nil {return false}
	state := widget_scope_at_depth(scope.ui, scope.depth)
	if state == nil || state.layout.layout_failed {return false}
	rows, columns := len(scope.y) - 1, len(scope.x) - 1
	row_span, column_span := config.row_span.? or_else 1, config.column_span.? or_else 1
	if row < 0 || row >= rows || row_span <= 0 || row_span > rows - row ||
	   column < 0 || column >= columns || column_span <= 0 || column_span > columns - column {
		log_error("Grid: invalid cell", "the position or span is outside the tracks", "check the cell coordinates and spans")
		return false
	}
	style := Box_Config{
		layout = config.layout, paint = config.paint,
		clip = config.clip, user_data = config.user_data,
		width = max(scope.x[column + column_span] - scope.x[column] - scope.column_gap, 0),
		height = max(scope.y[row + row_span] - scope.y[row] - scope.row_gap, 0),
		floating = {
			offset = {scope.x[column], scope.y[row]}, parentId = scope.root.id,
			attachTo = .ElementWithId, clipTo = .AttachedParent, pointerCaptureMode = .Passthrough,
		},
	}
	element := id
	if element == nil {
		row_id := child_id(scope.root, "row", u32(row), scope.ui)
		element = child_id(row_id, "cell", u32(column), scope.ui)
	}
	box_open(style, element, scope.ui)
	return true
}

@(private)
grid_cell_end :: proc(scope: ^Grid_Scope, _, _: int, _: Grid_Cell_Config, _: ID, opened: bool) {
	if opened && scope != nil && widget_scope_at_depth(scope.ui, scope.depth + 1) != nil {box_close(scope.ui)}
}

Tile_Pane_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	aspect_ratio: CLAY.AspectRatioElementConfig,
	floating: CLAY.FloatingElementConfig,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
	tile_width, tile_height: f32,
	gap: u16,
}

Tile_Pane_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	depth: int,
	tile_width, tile_height: f32,
	gap: u16,
	columns, count: int,
}

// Equal-size children wrap in submission order. A grow/fit width uses the
// previous layout's bounds when available.
@(deferred_in_out = tile_pane_end)
tile_pane :: proc(scope: ^Tile_Pane_Scope, config: Tile_Pane_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return false}
	if scope == nil || scope.ui != nil {
		log_error("Sati: invalid widget submission", "invalid tile_pane scope", "widget skipped")
		return false
	}
	if !(config.tile_width > 0 && config.tile_height > 0) ||
	   math.is_inf(config.tile_width) || math.is_inf(config.tile_height) {
		log_error("Tilepane: invalid tile size", "a tile dimension is invalid", "use finite positive tile dimensions")
		return false
	}
	style := Box_Config{
		sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment,
		child_gap = config.gap, layout_direction = .TopToBottom,
		aspect_ratio = config.aspect_ratio, floating = config.floating,
		clip = config.clip, user_data = config.user_data,
	}
	if style.width == nil {style.width = grow()}
	parent := resolve_element_id(state, {})
	width := state.layout.viewport.x
	if parent.id != 0 {
		if bounds, found := get_bounds(parent, ui); found {width = bounds.width}
	}
	box_open(style, id, ui)
	if state.layout.layout_failed {box_close(ui); return false}
	root := resolve_element_id(state, {})
	// Fit width depends on how many tiles we put in each row. Using its old
	// width as the limit would prevent a fit pane from growing again.
	if clay_sizing_axis(style.width).type != .Fit {
		if bounds, found := get_bounds(root, ui); found {width = bounds.width}
	}
	padding := resolve_edges(style.padding)
	width = max(widget_axis_length(style.width, width) - f32(padding.left) - f32(padding.right), 0)
	gap := f64(config.gap)
	columns := int(clamp((f64(width) + gap) / (f64(config.tile_width) + gap), 1, f64(max(i32))))
	scope^ = {
		ui = state.ui_context, root = root, depth = layout_box_depth(&state.layout),
		tile_width = config.tile_width, tile_height = config.tile_height, gap = config.gap, columns = columns,
	}
	return true
}

Tile_Config :: struct {
	using layout: Box_Layout,
	using paint: Box_Paint,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
}

@(deferred_in_out = tile_end)
tile :: proc(scope: ^Tile_Pane_Scope, config: Tile_Config = {}, id: ID = {}) -> bool {
	if scope == nil {return false}
	state := widget_scope_at_depth(scope.ui, scope.depth + int(scope.count > 0))
	if state == nil || state.layout.layout_failed {return false}
	if scope.count == max(int) || u64(scope.count) >= u64(max(u32)) {
		log_error("Tilepane: cannot add tile", "the tile count limit was reached", "reduce the number of tiles")
		return false
	}
	if scope.count % scope.columns == 0 {
		if scope.count > 0 {box_close(scope.ui)}
		box_open({width = grow(), height = scope.tile_height, child_gap = scope.gap,
			layout_direction = .LeftToRight}, ui = scope.ui)
	}
	style := Box_Config{
		width = scope.tile_width, height = scope.tile_height,
		layout = config.layout, paint = config.paint,
		clip = config.clip, user_data = config.user_data,
	}
	element := id
	if element == nil {element = child_id(scope.root, "tile", u32(scope.count), scope.ui)}
	box_open(style, element, scope.ui)
	scope.count += 1
	return true
}

@(private)
tile_end :: proc(scope: ^Tile_Pane_Scope, _: Tile_Config, _: ID, opened: bool) {
	if opened && scope != nil && widget_scope_at_depth(scope.ui, scope.depth + 2) != nil {box_close(scope.ui)}
}

@(private)
tile_pane_end :: proc(scope: ^Tile_Pane_Scope, _: Tile_Pane_Config, _: ID, _: ^Context, opened: bool) {
	if !opened || scope == nil {return}
	defer scope^ = {}
	if widget_scope_at_depth(scope.ui, scope.depth + int(scope.count > 0)) == nil {return}
	if scope.count > 0 {box_close(scope.ui)}
	box_close(scope.ui)
}

@(private)
widget_scope_at_depth :: proc(ui: ^Context, depth: int) -> ^State {
	if ui != nil {
		state := get_context_state(ui)
		if state != nil && state.in_frame {
			if layout_box_depth(&state.layout) == depth {return state}
			state.layout.layout_failed = true
		}
	}
	log_error("Layout widget: invalid scope", "the scope is closed or at an unexpected box depth",
		"keep widget and child scopes nested in the same frame")
	return nil
}

@(private)
TEXT_SHAPE_BYTE_LIMIT :: min(int(max(i32)), max(int) - 1)

@(private)
TEXT_UNDO_BYTES :: 256 * 1024

@(private)
TEXT_UNDO_EDITS :: 128

Text_Input_Config :: struct {
	using sizing: Sizing,
	placeholder: string,
	font: Font,
	font_size: u16,
	letter_spacing: u16,
	disabled, read_only, invalid, right_to_left: bool,
	multiline, wrap, masked: bool,
	auto_grow_rows: Maybe([2]int),
	max_bytes: int,
	revision: u64,
}

Text_Input_Status :: enum {
	OK,
	Invalid_Arguments,
	Invalid_Text,
	Limit,
	Out_Of_Memory,
	Clipboard,
	Undo_Unavailable,
	Shape,
}

Text_Input_Result :: struct {
	changed, submitted, canceled, focused: bool,
	status: Text_Input_Status,
}

@(private)
Text_Edit_Kind :: enum {Separate, Typing, Backspace, Delete}

@(private)
Text_Edit :: struct {
	at, offset, removed, inserted: int,
	before, after: [2]int,
	group: u64,
}

@(private)
Text_Field :: struct {
	submitted_frame_number, revision, blink_ns, last_edit_ns, last_seen_at_ns: u64,
	selection: [2]int,
	boundaries: [dynamic]int,
	run: Text_Run,
	run_buffer: Text_Run_Buffer,
	shape_valid, observed, valid, focused: bool,
	scroll_x: f32,
	multiline, masked: bool,
	document: Text_Document,
	preedit: [dynamic]u8,
	preedit_stops: [dynamic]int,
	preedit_range: [2]int,
	preedit_cursor, preedit_end: int,
	preedit_pending: bool,
	edits: [dynamic]Text_Edit,
	undo_bytes: [dynamic]u8,
	edit_count_applied: int,
	edit_group: u64,
	edit_kind: Text_Edit_Kind,
}

@(private)
text_fields_prune :: proc(state: ^State, release_all := false) {
	for key, &field in state.text_fields {
		if !release_all && (state.frame_number - field.submitted_frame_number <= 1 ||
		   state.last_frame_at_ns - min(field.last_seen_at_ns, state.last_frame_at_ns) <= TEXT_FIELD_RETENTION_NS) {continue}
		delete(field.run_buffer.glyphs)
		delete(field.run_buffer.clusters)
		delete(field.run_buffer.visual_order)
		delete(field.boundaries)
		delete(field.preedit)
		delete(field.preedit_stops)
		delete(field.edits)
		delete(field.undo_bytes)
		for line in field.document.visible {
			delete(line.buffer.glyphs)
			delete(line.buffer.clusters)
			delete(line.buffer.visual_order)
		}
		delete(field.document.visible)
		delete(field.document.rows)
		delete_key(&state.text_fields, key)
	}
}

@(private)
text_line_valid :: proc(value: string, multiline := false) -> bool {
	if !utf8.valid_string(value) {return false}
	for ch in value {
		if multiline && ch == '\n' {continue}
		if unicode.is_control(ch) || ch == '\u2028' || ch == '\u2029' {return false}
	}
	return true
}

@(private)
text_line_insert :: proc(state: ^State, value: string, multiline := false) -> (string, Text_Input_Status) {
	if text_line_valid(value, multiline) {return value, .OK}
	if !utf8.valid_string(value) {return "", .Invalid_Text}
	bytes, err := make([]u8, len(value), scratch_allocator(&state.scratch))
	if err != nil {return "", .Out_Of_Memory}
	n, pos := 0, 0
	for pos < len(value) {
		ch, length := utf8.decode_rune(value[pos:])
		if ch == '\r' || ch == '\n' || ch == '\t' {
			bytes[n] = multiline && ch != '\t' ? '\n' : ' '
			n += 1
			if ch == '\r' && pos + 1 < len(value) && value[pos + 1] == '\n' {length += 1}
		} else {
			if unicode.is_control(ch) || ch == '\u2028' || ch == '\u2029' {return "", .Invalid_Text}
			copy(bytes[n:], value[pos:pos + length])
			n += length
		}
		pos += length
	}
	return string(bytes[:n]), .OK
}

@(private)
text_boundaries_update :: proc(boundaries: ^[dynamic]int, value: string) {
	clear(boundaries)
	it := utf8.decode_grapheme_iterator_make(value)
	for _, grapheme in utf8.decode_grapheme_iterate(&it) {append(boundaries, grapheme.byte_index)}
	append(boundaries, len(value))
}

@(private)
text_boundary_index :: proc(boundaries: []int, offset: int) -> int {
	lo, hi := 0, len(boundaries) - 1
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if boundaries[mid] < offset {lo = mid + 1} else {hi = mid}
	}
	return lo
}

@(private)
text_splice :: proc(buffer: ^[dynamic]u8, lo, hi: int, value: string) {
	old_len := len(buffer)
	new_len := old_len - (hi - lo) + len(value)
	if new_len > old_len {non_zero_resize(buffer, new_len)}
	copy(buffer^[lo + len(value):new_len], buffer^[hi:old_len])
	copy(buffer^[lo:lo + len(value)], value)
	if new_len < old_len {non_zero_resize(buffer, new_len)}
}

@(private)
text_reserve :: proc(buffer: ^[dynamic]$T, length, limit: int) -> bool {
	if length <= cap(buffer) {return true}
	capacity_limit := min(limit, max(int) / size_of(T))
	if length > capacity_limit {return false}
	capacity := max(length, min(capacity_limit, max(16, min(cap(buffer), capacity_limit / 2) * 2)))
	return non_zero_reserve(buffer, capacity) == nil
}

@(private)
text_replace :: proc(field: ^Text_Field, buffer: ^[dynamic]u8, lo, hi: int, value: string,
	limit: int, kind: Text_Edit_Kind, now: u64) -> (bool, Text_Input_Status) {
	if lo < 0 || hi < lo || hi > len(buffer) {return false, .Invalid_Arguments}
	stops := field.boundaries[:]
	if stops[text_boundary_index(stops, lo)] != lo || stops[text_boundary_index(stops, hi)] != hi {
		return false, .Invalid_Arguments
	}
	if string(buffer^[lo:hi]) == value {return false, .OK}
	removed := hi - lo
	retained := len(buffer) - removed
	if len(value) > TEXT_SHAPE_BYTE_LIMIT - retained {return false, .Limit}
	length := retained + len(value)
	if limit > 0 && length > limit && length > len(buffer) {return false, .Limit}
	if !text_reserve(buffer, length, TEXT_SHAPE_BYTE_LIMIT) ||
	   !text_reserve(&field.boundaries, length + 1, TEXT_SHAPE_BYTE_LIMIT + 1) {return false, .Out_Of_Memory}
	if removed > TEXT_UNDO_BYTES || len(value) > TEXT_UNDO_BYTES - removed {
		if field.multiline {text_document_changed(field, lo, hi, len(value))}
		text_splice(buffer, lo, hi, value)
		text_boundaries_update(&field.boundaries, string(buffer^[:]))
		caret := field.boundaries[text_boundary_index(field.boundaries[:], lo + len(value))]
		field.selection = {caret, caret}
		clear(&field.edits)
		clear(&field.undo_bytes)
		field.edit_count_applied, field.edit_kind, field.shape_valid = 0, .Separate, false
		return true, .Undo_Unavailable
	}

	payload := removed + len(value)
	end := 0
	if field.edit_count_applied > 0 {
		last := field.edits[field.edit_count_applied - 1]
		end = last.offset + last.removed + last.inserted
	}
	keep := 0
	discard := 0
	for payload + end - discard > TEXT_UNDO_BYTES || field.edit_count_applied - keep >= TEXT_UNDO_EDITS {
		group := field.edits[keep].group
		for keep < field.edit_count_applied && field.edits[keep].group == group {
			edit := field.edits[keep]
			discard = edit.offset + edit.removed + edit.inserted
			keep += 1
		}
	}
	if !text_reserve(&field.undo_bytes, end - discard + payload, TEXT_UNDO_BYTES) ||
	   !text_reserve(&field.edits, field.edit_count_applied - keep + 1, TEXT_UNDO_EDITS) {return false, .Out_Of_Memory}

	join := kind != .Separate && keep < field.edit_count_applied && kind == field.edit_kind &&
		now - field.last_edit_ns < 400_000_000
	if join {
		last := field.edits[field.edit_count_applied - 1]
		join = last.after == field.selection && field.selection[0] == field.selection[1]
	}
	if !join {field.edit_group += 1}
	field.edit_kind, field.last_edit_ns = kind, now
	before := field.selection
	copy(field.undo_bytes[:], field.undo_bytes[discard:end])
	copy(field.edits[:], field.edits[keep:field.edit_count_applied])
	non_zero_resize(&field.edits, field.edit_count_applied - keep)
	for &edit in field.edits {edit.offset -= discard}
	offset := end - discard
	non_zero_resize(&field.undo_bytes, offset + payload)
	copy(field.undo_bytes[offset:offset + removed], buffer^[lo:hi])
	copy(field.undo_bytes[offset + removed:], value)
	if field.multiline {text_document_changed(field, lo, hi, len(value))}
	text_splice(buffer, lo, hi, value)
	text_boundaries_update(&field.boundaries, string(buffer^[:]))
	caret := field.boundaries[text_boundary_index(field.boundaries[:], lo + len(value))]
	field.selection = {caret, caret}
	append(&field.edits, Text_Edit{at = lo, offset = offset, removed = removed, inserted = len(value),
		before = before, after = field.selection, group = field.edit_group})
	field.edit_count_applied = len(field.edits)
	field.shape_valid = false
	return true, .OK
}

@(private)
apply_text_history :: proc(field: ^Text_Field, buffer: ^[dynamic]u8, redo: bool, limit: int) -> (bool, Text_Input_Status) {
	first, last := field.edit_count_applied, field.edit_count_applied
	if redo {
		if last >= len(field.edits) {return false, .OK}
		group := field.edits[last].group
		for last < len(field.edits) && field.edits[last].group == group {last += 1}
	} else {
		if first == 0 {return false, .OK}
		group := field.edits[first - 1].group
		for first > 0 && field.edits[first - 1].group == group {first -= 1}
	}
	length, capacity := len(buffer), len(buffer)
	for i in first ..< last {
		edit := field.edits[redo ? i : last - 1 - (i - first)]
		removed, inserted := redo ? edit.removed : edit.inserted, redo ? edit.inserted : edit.removed
		if edit.at < 0 || removed > length - edit.at {return false, .Invalid_Arguments}
		retained := length - removed
		if inserted > TEXT_SHAPE_BYTE_LIMIT - retained {return false, .Limit}
		length = retained + inserted
		capacity = max(length, capacity)
	}
	if limit > 0 && length > limit && length > len(buffer) {return false, .Limit}
	if !text_reserve(buffer, capacity, TEXT_SHAPE_BYTE_LIMIT) ||
	   !text_reserve(&field.boundaries, length + 1, TEXT_SHAPE_BYTE_LIMIT + 1) {return false, .Out_Of_Memory}
	for i in first ..< last {
		edit := field.edits[redo ? i : last - 1 - (i - first)]
		at := edit.offset
		if field.multiline {
			removed, inserted := redo ? edit.removed : edit.inserted, redo ? edit.inserted : edit.removed
			text_document_changed(field, edit.at, edit.at + removed, inserted)
		}
		if redo {
			text_splice(buffer, edit.at, edit.at + edit.removed, string(field.undo_bytes[at + edit.removed:at + edit.removed + edit.inserted]))
		} else {
			text_splice(buffer, edit.at, edit.at + edit.inserted, string(field.undo_bytes[at:at + edit.removed]))
		}
	}
	field.selection = redo ? field.edits[last - 1].after : field.edits[first].before
	field.edit_count_applied = redo ? last : first
	field.shape_valid = false
	field.edit_kind = .Separate
	text_boundaries_update(&field.boundaries, string(buffer^[:]))
	return true, .OK
}

@(private)
Text_Word_Class :: enum {Space, Word, Other}

@(private)
text_word_class :: proc(s: string) -> Text_Word_Class {
	ch, _ := utf8.decode_rune(s)
	if unicode.is_space(ch) {return .Space}
	if unicode.is_letter(ch) || unicode.is_number(ch) || ch == '_' {return .Word}
	return .Other
}

@(private)
text_word_move :: proc(value: string, stops: []int, index, direction: int, skip_space := true) -> int {
	at := index
	last := len(stops) - 1
	first := direction < 0 ? at - 1 : at
	if first < 0 || first >= last {return at}
	class := text_word_class(value[stops[first]:])
	skipped := false
	for {
		i := direction < 0 ? at - 1 : at
		if i < 0 || i >= last {break}
		current := text_word_class(value[stops[i]:])
		if current != class {
			if class != .Space || !skip_space || skipped {break}
			class = current
			skipped = true
		}
		at += direction
	}
	return at
}

@(private)
text_cluster_x :: proc(cluster: Text_Cluster, stops: []int, offset: int) -> f32 {
	start := text_boundary_index(stops, cluster.first)
	end := text_boundary_index(stops, cluster.last)
	index := text_boundary_index(stops, offset)
	if index <= start {return cluster.rtl ? cluster.right : cluster.left}
	if index >= end {return cluster.rtl ? cluster.left : cluster.right}
	t := f32(index - start) / f32(end - start)
	return cluster.left + (cluster.right - cluster.left) * (cluster.rtl ? 1 - t : t)
}

@(private)
text_caret_x :: proc(run: Text_Run, stops: []int, offset: int) -> f32 {
	lo, hi := 0, len(run.clusters)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if run.clusters[mid].last <= offset {lo = mid + 1} else {hi = mid}
	}
	if len(run.clusters) == 0 {return 0}
	return text_cluster_x(run.clusters[min(lo, len(run.clusters) - 1)], stops, offset)
}

@(private)
text_caret_hit :: proc(run: Text_Run, stops: []int, x: f32, word_hit := false) -> int {
	nearest: int
	distance := f32(math.F32_MAX)
	for index in run.visual_order {
		cluster := run.clusters[index]
		start := text_boundary_index(stops, cluster.first)
		end := text_boundary_index(stops, cluster.last)
		t: f32
		if cluster.right > cluster.left {
			t = clamp((x - cluster.left) / (cluster.right - cluster.left), 0, 1)
		}
		advance := f32(end - start) * (cluster.rtl ? 1 - t : t)
		if word_hit && x >= cluster.left && x < cluster.right {
			return stops[start + min(int(advance), max(end - start - 1, 0))]
		}
		stop_index := start + int(math.round(advance))
		offset := stops[stop_index]
		d := abs(x - text_cluster_x(cluster, stops, offset))
		if d < distance {nearest, distance = offset, d}
		if distance == 0 {break}
	}
	return nearest
}

@(private)
text_preedit_clear :: proc(field: ^Text_Field) {
	if len(field.preedit) != 0 {field.shape_valid = false}
	clear(&field.preedit)
	field.preedit_pending = false
}

@(private)
text_preedit_update :: proc(field: ^Text_Field, value: string, buffer_length: int, first, length: i32) -> Text_Input_Status {
	if !text_line_valid(value) {return .Invalid_Text}
	range := field.preedit_range
	if !field.preedit_pending && len(value) != 0 {
		head, anchor := field.selection[0], field.selection[1]
		range = {min(head, anchor), max(head, anchor)}
	}
	retained := buffer_length - (range[1] - range[0])
	if len(value) > TEXT_SHAPE_BYTE_LIMIT - retained {return .Limit}
	if !text_reserve(&field.preedit, len(value), TEXT_SHAPE_BYTE_LIMIT) {return .Out_Of_Memory}
	if !field.preedit_pending && len(value) != 0 {
		field.preedit_range = range
		field.preedit_pending = true
	}
	if string(field.preedit[:]) != value {field.shape_valid = false}
	non_zero_resize(&field.preedit, len(value))
	copy(field.preedit[:], value)
	start := first < 0 ? len(value) : 0
	end := start
	count: i64
	for _, byte_index in value {
		if count == i64(first) {start = byte_index}
		if count == i64(first) + i64(max(length, 0)) && first >= 0 {end = byte_index}
		count += 1
	}
	if i64(first) >= count {start = len(value)}
	if first < 0 || i64(first) + i64(max(length, 0)) >= count {end = len(value)}
	field.preedit_cursor, field.preedit_end = start, max(start, end)
	return .OK
}

@(private)
text_preedit_display :: proc(field: ^Text_Field, value: string, allocator: mem.Allocator) -> (string, bool) {
	lo, hi := field.preedit_range[0], field.preedit_range[1]
	length := len(value) - (hi - lo) + len(field.preedit)
	bytes, err := make([]u8, length, allocator)
	if err != nil || !text_reserve(&field.preedit_stops, length + 1, TEXT_SHAPE_BYTE_LIMIT + 1) {return "", false}
	copy(bytes, value[:lo])
	copy(bytes[lo:], field.preedit[:])
	copy(bytes[lo + len(field.preedit):], value[hi:])
	display := string(bytes)
	text_boundaries_update(&field.preedit_stops, display)
	return display, true
}

@(private)
text_field_shape :: proc(state: ^State, field: ^Text_Field, value: string, config: Text_Input_Config) -> bool {
	key := text_shape_key(state, config)
	if field.shape_valid && field.document.shape_key == key {return true}
	if state.headless && state.fonts.font_default == FONT_DEFAULT && config.font == FONT_DEFAULT {return true}
	scratch_reset(&state.text_scratch)
	display := value
	stops := field.boundaries[:]
	if len(field.preedit) != 0 {
		ok: bool
		display, ok = text_preedit_display(field, value, scratch_allocator(&state.text_scratch))
		if !ok {return false}
		stops = field.preedit_stops[:]
	}
	mask_bytes := 0
	if config.masked && len(stops) > 1 {
		mask := "•"
		count := len(stops) - 1
		if count > TEXT_SHAPE_BYTE_LIMIT / len(mask) {mask = "*"}
		mask_bytes = len(mask)
		bytes, err := make([]u8, count * mask_bytes, scratch_allocator(&state.text_scratch))
		if err != nil {return false}
		for index in 0 ..< count {copy(bytes[index * mask_bytes:][:mask_bytes], mask)}
		display = string(bytes)
	}
	field.shape_valid = false
	run, ok := text_document_run(state, &field.run_buffer, display, {last = len(display)}, config, key.density)
	if !ok {field.run = {}; return false}
	if mask_bytes != 0 {
		for &cluster in run.clusters {
			cluster.first = stops[clamp(cluster.first / mask_bytes, 0, len(stops) - 1)]
			cluster.last = stops[clamp(cluster.last / mask_bytes, 0, len(stops) - 1)]
		}
	}
	field.run, field.shape_valid, field.document.shape_key = run, true, key
	return true
}

@(private)
handle_text_field_key :: proc(state: ^State, field: ^Text_Field, buffer: ^[dynamic]u8, event: Input_Event,
	config: Text_Input_Config, result: ^Text_Input_Result, now: u64) {
	if event.gamepad {return}
	shift := event.modifiers & SDL.KMOD_SHIFT != {}
	shortcut := editing_shortcut(event.modifiers)
	word := shortcut
	line := false
	when ODIN_OS == .Darwin {
		word = event.modifiers & SDL.KMOD_ALT != {}
		line = shortcut
	}
	head, anchor := field.selection[0], field.selection[1]
	lo, hi := min(head, anchor), max(head, anchor)
	stops := field.boundaries[:]
	index := text_boundary_index(stops, head)
	value := string(buffer^[:])
	changed := false
	status: Text_Input_Status
	defer {
		result.changed = result.changed || changed
		if status != .OK {result.status = status}
	}
	if shortcut {
		switch event.keycode {
		case SDL.K_A: field.selection = {len(value), 0}; field.edit_kind = .Separate; return
		case SDL.K_C, SDL.K_X:
			if lo == hi || config.masked || field.masked {return}
			if !input_clipboard_write(state, value[lo:hi]) {status = .Clipboard; return}
			if event.keycode == SDL.K_X && !config.read_only {
				changed, status = text_replace(field, buffer, lo, hi, "", config.max_bytes, .Separate, now)
			}
			return
		case SDL.K_V:
			if config.read_only || state.headless {return}
			data, ok := input_clipboard_read(state)
			if !ok {status = .Clipboard; return}
			defer SDL.free(data)
			text: string
			text, status = text_line_insert(state, string(cast(cstring)data), field.multiline)
			if status == .OK && len(text) != 0 {
				changed, status = text_replace(field, buffer, lo, hi, text, config.max_bytes, .Separate, now)
			}
			return
		case SDL.K_Z, SDL.K_Y:
			if !config.read_only {changed, status = apply_text_history(field, buffer, shift || event.keycode == SDL.K_Y, config.max_bytes)}
			return
		}
	}
	#partial switch event.scancode {
	case .RETURN, .KP_ENTER: result.submitted = result.submitted || !event.repeat; field.edit_kind = .Separate
	case .ESCAPE: result.canceled = result.canceled || !event.repeat; field.edit_kind = .Separate
	case .LEFT, .RIGHT, .HOME, .END:
		left := event.scancode == .LEFT || event.scancode == .HOME
		dir := left ? -1 : 1
		next := index
		if event.scancode == .HOME || event.scancode == .END || line {
			next = left ? 0 : len(stops) - 1
		} else if lo != hi && !shift {
			next = text_boundary_index(stops, left ? lo : hi)
		} else {
			if word && config.masked {next = left ? 0 : len(stops) - 1}
			else {next = word ? text_word_move(value, stops, index, dir) : clamp(index + dir, 0, len(stops) - 1)}
		}
		head = stops[next]
		field.selection = {head, shift ? anchor : head}
		field.edit_kind = .Separate
	case .BACKSPACE, .DELETE:
		if config.read_only {return}
		back := event.scancode == .BACKSPACE
		kind: Text_Edit_Kind = .Separate
		if lo == hi {
			dir := back ? -1 : 1
			next := clamp(index + dir, 0, len(stops) - 1)
			if word {
				next = config.masked ? (back ? 0 : len(stops) - 1) : text_word_move(value, stops, index, dir)
			}
			lo, hi = min(head, stops[next]), max(head, stops[next])
			if !word {kind = back ? .Backspace : .Delete}
		}
		changed, status = text_replace(field, buffer, lo, hi, "", config.max_bytes, kind, now)
	}
}

@(private)
text_pointer_selection :: proc(field: ^Text_Field, value: string, event: Input_Event, head, word_last: int, dragging: bool) {
	head := head
	anchor := field.selection[1]
	if !dragging && event.modifiers & SDL.KMOD_SHIFT == {} {anchor = head}
	if !dragging && event.click_count == 2 && word_last > 0 {
		stops := field.boundaries[:]
		index := min(text_boundary_index(stops, min(head, word_last - 1)), len(stops) - 2)
		anchor = stops[text_word_move(value, stops, index + 1, -1, skip_space = false)]
		head = stops[text_word_move(value, stops, index, 1, skip_space = false)]
	}
	field.selection = {head, anchor}
	field.edit_kind = .Separate
}

@(private)
text_field_pointer :: proc(field: ^Text_Field, value: string, event: Input_Event, view: Bounds, dragging, masked: bool) {
	if !dragging && (event.click_count >= 3 || masked && event.click_count >= 2) {
		field.selection = {len(value), 0}
		field.edit_kind = .Separate
		return
	}
	head := text_caret_hit(field.run, field.boundaries[:], event.position.x - view.x + field.scroll_x,
		word_hit = !dragging && event.click_count == 2)
	text_pointer_selection(field, value, event, head, len(value), dragging)
}

@(private)
text_caret_visible :: proc(state: ^State, field: ^Text_Field, now: u64, composing, dragging: bool) -> bool {
	if !field.focused {return false}
	if composing || dragging {return true}
	period :: 500_000_000
	elapsed := now - field.blink_ns
	request_frame_at(state, now + period - elapsed % period)
	return elapsed / period % 2 == 0
}

@(private)
text_field_band :: proc(state: ^State, position, width, height: f32, floating: CLAY.FloatingElementConfig, color: Color) {
	if width <= 0 || height <= 0 {return}
	layer := floating
	layer.offset.x += position
	{box({width = width, height = height, color = color, floating = layer}, ui = state.ui_context)}
}

@(private)
text_selection_draw :: proc(state: ^State, run: Text_Run, stops: []int, lo, hi: int,
	floating: CLAY.FloatingElementConfig, color: Color, view_width: f32, band_height: f32 = 0) {
	height := band_height > 0 ? band_height : run.height
	view_left := -floating.offset.x
	view_right := view_left + view_width
	left, right: f32
	for index in run.visual_order {
		cluster := run.clusters[index]
		if cluster.right <= view_left {continue}
		if cluster.left >= view_right {break}
		if cluster.last <= lo || cluster.first >= hi || cluster.right <= cluster.left {continue}
		a := text_cluster_x(cluster, stops, max(lo, cluster.first))
		b := text_cluster_x(cluster, stops, min(hi, cluster.last))
		start, end := max(min(a, b), view_left), min(max(a, b), view_right)
		if end <= start {continue}
		if right <= left || start > right {
			text_field_band(state, left, right - left, height, floating, color)
			left, right = start, end
		} else {
			right = max(right, end)
		}
	}
	text_field_band(state, left, right - left, height, floating, color)
}

@(private)
text_run_draw :: proc(state: ^State, field: ^Text_Field, run: Text_Run, stops: []int, disabled: bool,
	floating: CLAY.FloatingElementConfig, text_color: RGBA, theme: ^Theme_Palette, width, underline_y: f32,
	composing: bool, hard_end: Maybe(int) = nil, line_height: f32 = 0) {
	head, anchor := field.selection[0], field.selection[1]
	if composing {
		lo := field.preedit_range[0]
		text_selection_draw(state, run, stops, lo + field.preedit_cursor, lo + field.preedit_end,
			floating, theme.color_text_selection, width)
	} else if head != anchor && !disabled {
		color := field.focused ? theme.color_text_selection : theme.color_selection_inactive
		lo, hi := min(head, anchor), max(head, anchor)
		text_selection_draw(state, run, stops, lo, hi, floating, color, width)
		if last, ok := hard_end.?; ok && last < hi && last >= lo {
			text_field_band(state, run.width, 5, line_height, floating, color)
		}
	}
	text_prepared(state, run, text_color, floating)
	if composing {
		underline := floating
		underline.offset.y += underline_y
		lo := field.preedit_range[0]
		text_selection_draw(state, run, stops, lo, lo + len(field.preedit), underline, theme.color_focus_border, width, 1)
	}
}

text_input :: proc(buffer: ^[dynamic]u8, config: Text_Input_Config = {}, id: ID = {}, ui: ^Context = nil) -> Text_Input_Result {
	return text_input_field(buffer, config, id, ui)
}

search_input :: proc(buffer: ^[dynamic]u8, config: Text_Input_Config = {}, id: ID = {},
	ui: ^Context = nil, shortcut_hint: string = "") -> Text_Input_Result {
	return text_input_field(buffer, config, id, ui, true, shortcut_hint)
}

password_input :: proc(buffer: ^[dynamic]u8, revealed: ^bool, config: Text_Input_Config = {}, id: ID,
	ui: ^Context = nil) -> Text_Input_Result {
	state := require_frame_state(ui)
	root := explicit_element_id(id)
	if state == nil || state.layout.layout_failed || root.id == 0 || buffer == nil || revealed == nil ||
	   config.multiline || config.wrap || config.auto_grow_rows != nil {
		return {status = .Invalid_Arguments}
	}
	toggle_id := child_id(root, "reveal", ui = ui)
	edit_id := child_id(root, "entry", ui = ui)
	next := revealed^
	if !config.disabled && get_response(toggle_id, ui).activated {next = !next}
	style := config
	style.masked = !next
	style.width, style.height = grow(), grow()
	sizing := config.sizing
	if sizing.width == nil {sizing.width = f32(260)}
	if sizing.height == nil {sizing.height = f32(32)}
	box({sizing = sizing, layout_direction = .LeftToRight, child_alignment = {y = .Center}}, root, ui)
	result := text_input_field(buffer, style, edit_id, ui, password = true)
	button(next ? "Hide" : "Show", {height = grow(), disabled = config.disabled, keep_focus = true}, toggle_id, ui)
	if result.status == .OK && !state.layout.layout_failed {revealed^ = next}
	return result
}

@(private)
text_input_box :: proc(state: ^State, element: CLAY.ElementId, style: Text_Input_Config, focused, hovered: bool) -> Box_Config {
	ui := state.ui_context
	theme := get_palette(ui)
	border := theme.color_border
	if hovered {border = theme.color_border_hovered}
	if style.invalid {border = theme.color_danger_border}
	if style.disabled {border = theme.color_line}
	fill := style.read_only || style.disabled ? theme.color_sidebar : theme.color_input
	decoration: Borders = Border{width = 1, color = animate(border, state.widgets.motion == INSTANT ? INSTANT : tween(0.110), id = element, ui = ui)}
	if focused {decoration = widget_border_add(state, decoration, {inset = 1, width = 1, color = theme.color_focus_border})}
	return {sizing = style.sizing, color = fill, border = decoration, padding = Padding{left = 9, right = 9}, child_alignment = {y = .Center}}
}

@(private)
text_input_field :: proc(buffer: ^[dynamic]u8, config: Text_Input_Config, id: ID, ui: ^Context,
	search := false, hint := "", password := false) -> (result: Text_Input_Result) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed {return {status = .Invalid_Arguments}}
	style := config
	if search && style.multiline || style.wrap && !style.multiline || style.masked && style.multiline {
		return {status = .Invalid_Arguments}
	}
	if rows, auto_grow := style.auto_grow_rows.?; auto_grow {
		if !style.multiline || rows.x <= 0 || rows.y < rows.x || style.height != nil {
			return {status = .Invalid_Arguments}
		}
	}
	if style.font_size == 0 {style.font_size = state.widgets.font_size}
	if buffer == nil || buffer.allocator.procedure == nil || style.max_bytes < 0 {return {status = .Invalid_Arguments}}
	if len(buffer) > TEXT_SHAPE_BYTE_LIMIT {return {status = .Limit}}
	previous_context := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous_context)
	opened := id == nil
	defer if opened {box_close(ui)}
	element := explicit_element_id(id)
	if opened {element = open_element(state, {})}
	if element.id == 0 {return {status = .Invalid_Arguments}}
	_, field, fresh, error := map_entry(&state.text_fields, element.id)
	if error != nil {return {status = .Out_Of_Memory}}
	if field.submitted_frame_number == state.frame_number {return {status = .Invalid_Arguments}}
	field.submitted_frame_number = state.frame_number
	field.last_seen_at_ns = state.last_frame_at_ns
	revised := field.observed && (field.revision != style.revision || field.multiline != style.multiline)
	mask_changed := field.observed && field.masked != style.masked
	if mask_changed {
		text_preedit_clear(field)
		if state.interaction.input.text_owner.id == element.id {state.interaction.input.text_handoff = true}
	}
	if revised && state.interaction.input.text_owner.id == element.id {state.interaction.input.text_handoff = true}
	if fresh || !field.observed || revised {
		text_preedit_clear(field)
		field.preedit.allocator, field.preedit_stops.allocator = state.allocator, state.allocator
		field.run_buffer.glyphs.allocator, field.run_buffer.clusters.allocator = state.allocator, state.allocator
		field.run_buffer.visual_order.allocator = state.allocator
		field.observed = false
		field.valid = false
		field.shape_valid = false
		field.multiline = style.multiline
		clear(&field.document.rows)
		field.document.rows.allocator, field.document.visible.allocator = state.allocator, state.allocator
		field.document.dirty = false
		field.document.reveal = true
		clear(&field.edits)
		clear(&field.undo_bytes)
		field.edit_count_applied, field.edit_kind = 0, .Separate
		field.boundaries.allocator, field.edits.allocator, field.undo_bytes.allocator = state.allocator, state.allocator, state.allocator
		value := string(buffer^[:])
		if !text_reserve(&field.boundaries, len(value) + 1, TEXT_SHAPE_BYTE_LIMIT + 1) {return {status = .Out_Of_Memory}}
		field.revision, field.observed = style.revision, true
		field.valid = text_line_valid(value, style.multiline)
		if field.valid {
			text_boundaries_update(&field.boundaries, value)
			for &offset in field.selection {offset = field.boundaries[text_boundary_index(field.boundaries[:], offset)]}
		}
	}
	if !field.valid {return {status = .Invalid_Text}}

	interaction_config := Interaction_Config{disabled = style.disabled, cursor = .Text,
		keyboard = style.read_only ? .Read_Only : .Editable}
	if style.multiline {interaction_config.direction_keys = {.Keyboard_Vertical}}
	if !style.read_only {
		if style.masked {interaction_config.keyboard = .Masked}
		else if password {interaction_config.keyboard = .Password}
	}
	response := interact(element, interaction_config, ui)
	element_key := Element_ID{element.id}
	view_id := child_id(element, "line", ui = ui)
	clear_id: CLAY.ElementId
	if search {clear_id = child_id(element, "clear", ui = ui)}
	clear_pressed := search && !style.disabled && !style.read_only && get_response(clear_id, ui).activated
	clear_focus := false
	view, measured := get_bounds(view_id, ui)
	document_view := [2]f32{max(widget_axis_length(style.width, 220) - 18, 1), widget_axis_length(style.height, 144)}
	if measured {document_view = {view.width, view.height}}
	if style.multiline && !style.disabled {
		if scroll := get_scroll_info(view_id, ui); scroll.found {
			field.scroll_x, field.document.scroll_y = scroll.offset.x, scroll.offset.y
		}
	}
	now := state.last_frame_at_ns
	input := &state.interaction.input
	result.focused = !style.disabled && state.interaction.focus.id == element_key
	window_focused := state.headless || input.window_focused
	if result.focused && !field.focused {
		field.blink_ns = now
		if style.multiline {field.document.reveal = true}
	}
	field.focused = result.focused && window_focused
	if style.disabled || style.read_only {text_preedit_clear(field)}
	if !style.disabled && !revised {
		for &event in input.events {
			before := field.selection
			#partial switch event.kind {
			case .Key_Down:
				if event.target != element_key || event.consumed || !event.editing {continue}
				if event.composing {
					if event.cancel_composition {text_preedit_clear(field)}
					event.consumed = true
					continue
				}
				if len(field.preedit) == 0 {text_preedit_clear(field)}
				if !style.multiline ||
				   !handle_text_document_key(state, field, buffer, event, style, document_view.x, document_view.y, &result, now) {
					handle_text_field_key(state, field, buffer, event, style, &result, now)
				}
				event.consumed = true
			case .Text_Composition:
				if event.target != element_key || style.read_only || mask_changed {continue}
				status := text_preedit_update(field, string(input.text_bytes[event.text_offset:event.text_offset + event.text_length]),
					len(buffer), event.composition_start, event.composition_length)
				if status != .OK {
					result.status = status
					text_preedit_clear(field)
					input.text_handoff = true
				}
			case .Text_Commit:
				if event.target != element_key || style.read_only {continue}
				value, status := text_line_insert(state, string(input.text_bytes[event.text_offset:event.text_offset + event.text_length]), style.multiline)
				if status == .OK && len(value) != 0 {
					kind := Text_Edit_Kind.Separate
					ch, _ := utf8.decode_rune(value)
					if field.selection[0] == field.selection[1] && !unicode.is_space(ch) {kind = .Typing}
					head, anchor := field.selection[0], field.selection[1]
					lo, hi := min(head, anchor), max(head, anchor)
					if field.preedit_pending {
						lo, hi = field.preedit_range[0], field.preedit_range[1]
						kind = .Separate
					}
					changed: bool
					changed, status = text_replace(field, buffer, lo, hi, value, style.max_bytes, kind, now)
					result.changed = result.changed || changed
				}
				text_preedit_clear(field)
				if status != .OK {result.status = status}
			case .Pointer_Down, .Pointer_Move, .Pointer_Up:
				if clear_pressed && event.kind == .Pointer_Up && event.target.id == clear_id.id &&
				   event.drag_owner.id == clear_id.id && event.click_count != 0 {
					text_preedit_clear(field)
					changed, status := text_replace(field, buffer, 0, len(buffer), "", style.max_bytes, .Separate, now)
					result.changed = result.changed || changed
					if status != .OK {result.status = status}
					clear_focus = true
				}
				start := event.kind == .Pointer_Down && event.target == element_key && !event.touch
				tap := event.kind == .Pointer_Up && event.target == element_key && event.drag_owner == element_key &&
					event.touch && event.click_count != 0
				drag := event.kind != .Pointer_Down && event.drag_owner == element_key && !event.touch &&
					(event.kind == .Pointer_Move || event.drag_delta != {})
				if measured && (start || tap || drag) {
					text_preedit_clear(field)
					if style.multiline {
						if !text_document_pointer(state, field, string(buffer^[:]), style, event, view, drag) {
							result.status = .Shape
							continue
						}
					} else {
						if !text_field_shape(state, field, string(buffer^[:]), style) {result.status = .Shape; continue}
						text_field_pointer(field, string(buffer^[:]), event, view, drag, style.masked)
					}
					field.blink_ns = now
				}
			}
			if before != field.selection {
				field.blink_ns = now
				if style.multiline {field.document.reveal = true}
			}
			if event.focus_before == element_key && event.focus_after != element_key ||
			   event.kind == .Window_Focus && !event.focused {
				field.edit_kind = .Separate
				text_preedit_clear(field)
			}
		}
	}
	field.masked = style.masked
	if clear_focus {field.focused, result.focused = window_focused, true}
	if !field.focused || input.text_handoff && input.text_owner == element_key {text_preedit_clear(field)}
	if result.changed {field.blink_ns = now}

	run: Text_Run
	dragging, composing: bool
	inset, width, caret: f32
	display_stops: []int
	if !style.multiline {
		if !text_field_shape(state, field, string(buffer^[:]), style) {result.status = .Shape; return}
		run = field.run
		dragging = field.focused && response.captured && !input.touch_active
		adornment_width := f32(0)
		if search {adornment_width = hint == "" ? 48 : 102}
		inset = 18 + adornment_width
		width = measured ? view.width : max(widget_axis_length(style.width, 220) - inset, 1)
		limit := max(run.width + 1 - width, 0)
		if dragging && measured {
			x := input.pointer.position.x - view.x
			outside := x < 0 ? x : max(x - width, 0)
			if outside != 0 {
				speed := clamp(outside * 10, -800, 800)
				field.scroll_x = clamp(field.scroll_x + speed * state.frame_delta_ms / 1000, 0, limit)
				if (outside < 0 && field.scroll_x > 0) || (outside > 0 && field.scroll_x < limit) {
					request_frame_at(state, now)
				}
				field.selection[0] = text_caret_hit(run, field.boundaries[:], clamp(x, 0, width) + field.scroll_x)
			}
		}
		display_stops = field.boundaries[:]
		display_caret := field.selection[0]
		composing = len(field.preedit) != 0 && !state.headless
		if composing {
			display_stops = field.preedit_stops[:]
			display_caret = field.preedit_range[0] + field.preedit_cursor
		}
		caret = text_caret_x(run, display_stops, display_caret)
		field.scroll_x = clamp(field.scroll_x, 0, limit)
		if field.focused && !dragging {
			margin := min(3, max((width - 1) / 2, 0))
			field.scroll_x = clamp(clamp(field.scroll_x, caret + 1 + margin - width, caret - margin), 0, limit)
		}
	}
	theme := get_palette(ui)
	label := style.disabled ? theme.color_text_disabled : theme.color_text
	outer := text_input_box(state, element, style, field.focused, response.hovered)
	if outer.width == nil {outer.width = f32(220)}
	if rows, auto_grow := style.auto_grow_rows.?; auto_grow {
		if !text_document_reflow(state, field, &field.document, string(buffer^[:]), style, document_view.x) {
			result.status = .Shape
			return
		}
		row_count := clamp(len(field.document.rows), rows.x, rows.y)
		document_view.y = f32(row_count) * field.document.line_height
		outer.height = document_view.y
	}
	if outer.height == nil {outer.height = style.multiline ? f32(144) : f32(32)}
	if axis, ok := outer.width.(CLAY.SizingAxis); !style.multiline && ok && axis.type == .Fit {
		minimum := max(axis.constraints.sizeMinMax.min, inset + 1)
		maximum := axis.constraints.sizeMinMax.max > 0 ? axis.constraints.sizeMinMax.max : max(f32(600), minimum)
		outer.width = clamp(run.width + inset + 1, min(minimum, maximum), maximum)
	}
	if !opened {
		element = open_element(state, element)
		opened = true
	}
	if element.id == 0 {return}
	configure_box(state, outer)
	if state.layout.layout_failed {return}
	if style.multiline {
		if !text_document_draw(state, field, string(buffer^[:]), style, element_key, view_id, document_view, label) {result.status = .Shape}
		return
	}
	if clear_focus {set_focus(element, ui = ui)}
	if search {
		{
			box({width = 22, height = 14, child_alignment = {y = .Center}}, ui = ui)
			{box({width = 9, height = 9, corner_radius = f32(5), border = Border{width = 1, color = theme.color_text_muted}}, ui = ui)}
			{box({width = 3, height = 3, color = theme.color_text_muted, floating = {
				attachTo = .Parent, zIndex = state.layout.box_stack[len(state.layout.box_stack) - 1].z_index,
				offset = {8, 9}, pointerCaptureMode = .Passthrough}}, ui = ui)}
		}
	}
	{
		box({width = grow(), height = grow(), clip = {horizontal = true, vertical = true},
			child_alignment = {y = .Center}}, view_id, ui)
		floating := CLAY.FloatingElementConfig{attachTo = .Parent, clipTo = .AttachedParent,
			zIndex = state.layout.box_stack[len(state.layout.box_stack) - 1].z_index,
			attachment = {element = .LeftCenter, parent = .LeftCenter},
			offset = {-field.scroll_x, 0}, pointerCaptureMode = .Passthrough}
		if len(buffer) == 0 && !composing {
			text(style.placeholder, {font = style.font, font_size = style.font_size, letter_spacing = style.letter_spacing,
				wrap_mode = .None, color = style.disabled ? theme.color_text_disabled : theme.color_text_muted}, ui)
		}
		text_run_draw(state, field, run, display_stops, style.disabled, floating, label, &theme, width, (run.height - 1) / 2, composing)
		if field.focused && !style.read_only {
			input.text_area_owner, input.text_area_view, input.text_area_caret_x = element_key, view_id, caret - field.scroll_x
		}
		if text_caret_visible(state, field, now, composing, dragging) {
			text_field_band(state, caret, 1, run.height, floating, theme.color_text)
		}
	}
	if search {
		if hint != "" {
			box({width = 54, height = 20, child_alignment = {x = .Center, y = .Center}}, ui = ui)
			text(hint, {font_size = 10, color = theme.color_text_muted}, ui)
		}
		button("×", {width = 26, height = 26, padding = 0, variant = .Ghost,
			disabled = style.disabled || style.read_only || len(buffer) == 0, pointer_only = true, keep_focus = true}, clear_id, ui)
	}
	return
}

Number_Input_State :: struct {
	draft: [dynamic]u8,
	revision, editor_revision: u64,
	committed: f64,
	initialized, focused, dirty, invalid: bool,
}

Number_Input_Config :: struct {
	using sizing: Sizing,
	minimum, maximum, step: Maybe(f64),
	unit: string,
	font: Font,
	integer, disabled, read_only: bool,
	revision: u64,
}

Number_Input_Result :: struct {
	changed, draft_changed, submitted, canceled, focused, invalid: bool,
	status: Text_Input_Status,
}

@(private)
number_draft_reset :: proc(state: ^Number_Input_State, value: f64, integer: bool) -> bool {
	label := integer ? fmt.tprintf("%d", i64(value)) : fmt.tprintf("%v", value)
	if reserve(&state.draft, len(label)) != nil {return false}
	non_zero_resize(&state.draft, len(label))
	copy(state.draft[:], label)
	state.committed = value
	state.dirty, state.invalid = false, false
	state.editor_revision += 1
	return true
}

@(private)
number_parse :: proc(value: string, integer: bool, low, high: f64) -> (f64, bool) {
	if len(value) == 0 {return 0, false}
	for ch in value {
		if ch >= '0' && ch <= '9' || ch == '+' || ch == '-' {continue}
		if !integer && (ch == '.' || ch == 'e' || ch == 'E') {continue}
		return 0, false
	}
	number: f64
	if integer {
		n, ok := strconv.parse_i64(value, 10)
		if !ok || n < -9007199254740991 || n > 9007199254740991 {return 0, false}
		number = f64(n)
	} else {
		parsed, ok := strconv.parse_f64(value)
		if !ok {return 0, false}
		number = parsed
	}
	return number, number >= low && number <= high
}

number_input :: proc(value: ^f64, edit: ^Number_Input_State, config: Number_Input_Config = {},
	id: ID = {}, ui: ^Context = nil) -> (result: Number_Input_Result) {
	state := require_frame_state(ui)
	if state == nil || state.layout.layout_failed || value == nil || edit == nil || edit.draft.allocator.procedure == nil {
		return {status = .Invalid_Arguments}
	}
	limit := config.integer ? f64(9007199254740991) : math.F64_MAX
	low := config.minimum.? or_else -limit
	high := config.maximum.? or_else limit
	step := config.step.? or_else 1
	if !(low >= -limit && high <= limit && high >= low && step > 0 && step <= limit) ||
	   !(abs(value^) <= limit) || config.integer &&
	   (math.trunc(value^) != value^ || math.trunc(low) != low || math.trunc(high) != high || math.trunc(step) != step) {
		return {status = .Invalid_Arguments}
	}
	previous_context := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous_context)
	opened := id == nil
	defer if opened {box_close(ui)}
	element := explicit_element_id(id)
	if opened {element = open_element(state, {})}
	if element.id == 0 {return {status = .Invalid_Arguments}}
	editor_id := child_id(element, "value", ui = ui)
	if previous, found := state.text_fields[editor_id.id]; found && previous.submitted_frame_number == state.frame_number {
		return {status = .Invalid_Arguments}
	}
	if !edit.initialized || edit.revision != config.revision || edit.committed != value^ {
		if !number_draft_reset(edit, value^, config.integer) {return {status = .Out_Of_Memory}}
		edit.revision, edit.initialized = config.revision, true
	}
	minus := child_id(element, "minus", ui = ui)
	plus := child_id(element, "plus", ui = ui)
	if !config.disabled && !config.read_only {
		next := value^
		for &event in state.interaction.input.events {
			if event.kind != .Key_Down || event.target.id != editor_id.id || event.consumed ||
			   event.editing || event.modifiers & KEY_SHORTCUT_MODIFIERS != {} {continue}
			#partial switch event.scancode {
			case .UP: next = next >= high - step ? high : clamp(next + step, low, high)
			case .DOWN: next = next <= low + step ? low : clamp(next - step, low, high)
			case: continue
			}
			event.consumed = true
		}
		if get_response(plus, ui).activated {next = next >= high - step ? high : clamp(next + step, low, high)}
		else if get_response(minus, ui).activated {next = next <= low + step ? low : clamp(next - step, low, high)}
		if next != value^ {
			if !number_draft_reset(edit, next, config.integer) {return {status = .Out_Of_Memory}}
			value^ = next
			result.changed = true
		}
	}
	sizing := config.sizing
	if sizing.width == nil {sizing.width = f32(220)}
	if sizing.height == nil {sizing.height = f32(32)}
	if !opened {
		element = open_element(state, element)
		opened = true
	}
	if element.id == 0 {return}
	configure_box(state, {sizing = sizing, child_alignment = {y = .Center}})
	edit_result := text_input(&edit.draft, {width = grow(min = 45), height = grow(), font = config.font, max_bytes = 64,
		revision = edit.editor_revision, disabled = config.disabled, read_only = config.read_only,
		invalid = edit.invalid || value^ < low || value^ > high}, editor_id, ui)
	result.draft_changed = edit_result.changed
	result.focused, result.submitted, result.canceled = edit_result.focused, edit_result.submitted, edit_result.canceled
	result.status = edit_result.status
	edit.dirty = edit.dirty || edit_result.changed
	if edit.dirty {
		_, parsed := number_parse(string(edit.draft[:]), config.integer, low, high)
		edit.invalid = !parsed
	}
	if !config.disabled && !config.read_only {
		if edit_result.canceled {
			if !number_draft_reset(edit, value^, config.integer) {result.status = .Out_Of_Memory}
		} else if edit_result.submitted || edit.focused && !edit_result.focused && edit.dirty {
			if next, ok := number_parse(string(edit.draft[:]), config.integer, low, high); ok {
				if next != value^ {value^ = next; result.changed = true}
				edit.committed, edit.dirty, edit.invalid = next, false, false
			} else {
				edit.invalid = true
			}
		}
	}
	edit.focused = edit_result.focused
	result.invalid = edit.invalid || value^ < low || value^ > high
	stepper := Button_Config{width = 26, height = 26, padding = 0, pointer_only = true, keep_focus = true,
		disabled = config.disabled || config.read_only}
	if config.unit != "" {
		box({width = 37, height = grow(), child_alignment = {x = .Center, y = .Center}}, ui = ui)
		text(config.unit, {font_size = 11, color = get_palette(ui).color_text_muted}, ui)
	}
	button("−", stepper, minus, ui)
	button("+", stepper, plus, ui)
	return
}
