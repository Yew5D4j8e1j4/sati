package sati

import CLAY "../clay"

// Shared scroll geometry for list, tree and table submissions. The root box
// is opened by the caller and closed here with the scrollpane.
@(private)
Widget_Rows :: struct {
	ui: ^Context,
	config: Scrollpane_Config,
	depth: u32,
	first, last, next, count: int,
	height: f32,
}

@(private)
widget_rows_open :: proc(
	ui: ^Context, scroll_id: ID, first, last, count: int, height: f32, horizontal := false,
) -> Widget_Rows {
	config := Scrollpane_Config{
		width = grow(), height = grow(), layout_direction = .TopToBottom, child_gap = 0,
		horizontal = horizontal, scrollbar_tab_stop = false,
	}
	scrollpane_open(config, scroll_id, ui)
	depth := get_state(ui).layout.ui_box_depth
	return {ui = ui, config = config, depth = depth, first = first, last = last, count = count, height = height}
}

@(private)
widget_rows_advance :: proc(rows: ^Widget_Rows, position: int) {
	assert(rows.ui != nil && get_state(rows.ui).layout.ui_box_depth == rows.depth)
	assert(position >= max(rows.first, rows.next) && position < rows.last,
		"submit visible rows in ascending order")
	widget_rows_gap(rows, position)
	rows.next = position + 1
}

@(private)
widget_rows_gap :: proc(rows: ^Widget_Rows, end: int) {
	if end > rows.next {
		box({width = grow(), height = f32(end - rows.next) * rows.height}, ui = rows.ui)
	}
}

@(private)
widget_rows_close :: proc(rows: ^Widget_Rows) {
	if rows.ui == nil {return}
	assert(get_state(rows.ui).layout.ui_box_depth == rows.depth, "a row outlived its container")
	widget_rows_gap(rows, rows.count)
	scrollpane_end(rows.config, {}, rows.ui)
	box_close(rows.ui)
	rows^ = {}
}

@(private)
widget_selection_row :: proc(
	ui: ^Context, root: CLAY.ElementId, row: ID, index, selected: int, height: f32,
	disabled: bool, multi: ^Multi_Selection, color_selected: Color, table_style := false,
) {
	settings, theme := widgets_get(ui), theme_get(ui)
	color: Color = Solid_Color{}
	if multi != nil ? multi.items[index] : index == selected {
		color = color_selected != nil ? color_selected : Color(theme.color_surface)
	}
	style := Box_Config{
		width = grow(), height = height,
		child_alignment = {x = .Left, y = .Center}, color = color, child_gap = settings.spacing,
		layout_direction = .LeftToRight, padding = 0, corner_radius = 0,
	}
	if table_style {
		style.child_gap = 0
	} else {
		style.padding = Padding{left = settings.padding, right = settings.padding}
		style.corner_radius = settings.corner_radius
	}
	if index == selected && !disabled && keyboard_focused(root, ui) {
		style.border = Border{width = settings.focus_width, color = theme.color_focus_border}
	}
	control_box_open(style, {pointer_only = true, disabled = disabled}, row, ui,
		{color_hovered = theme.color_hovered, color_pressed = theme.color_pressed})
}
