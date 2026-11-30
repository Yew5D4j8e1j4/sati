package sati

import CLAY "../clay"
import "core:math"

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
widget_rows_range :: proc(info: Scroll_Info, viewport: ID, view_height, height: f32,
	count, reveal: int, ui: ^Context,
) -> (first, last: int) {
	offset := info.offset.y
	if info.found && reveal >= 0 {
		top := f32(reveal) * height
		offset = clamp(offset, top + min(height, view_height) - view_height, top)
	}
	offset = clamp(offset, 0, max(f32(count) * height - view_height, 0))
	if info.found && offset != info.offset.y {scroll_set({info.offset.x, offset}, viewport, ui)}
	first = int(clamp(math.floor(f64(offset) / f64(height)) - 1, 0, f64(count)))
	last = int(clamp(math.ceil((f64(offset) + f64(view_height)) / f64(height)) + 1, f64(first), f64(count)))
	return
}

@(private)
widget_row_select :: proc(selected, position: ^int, multi: ^Multi_Selection, order: []int,
	disabled: []bool, count, row: int, row_id, root: CLAY.ElementId, multi_changed, activated_row: ^bool, ui: ^Context,
) {
	if selection_apply(multi, order, disabled, count, position^, row, activation_modifiers(row_id, ui)) {
		multi_changed^ = true
	}
	if position^ != row {position^ = row}
	source := selection_source(order, row)
	if selected^ != source {selected^ = source}
	focus_set(root, visible = false, ui = ui)
	if pointer_clicked(row_id, 2, ui) {activated_row^ = true}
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
widget_rows_advance :: proc(rows: ^Widget_Rows, position: int) -> bool {
	if !widget_scope_at_depth(rows.ui, rows.depth) {return false}
	if position < max(rows.first, rows.next) || position >= rows.last {
		get_state(rows.ui).layout.layout_failed = true
		log_error("Rows: invalid position", "frame rejected", "submit visible rows in ascending order")
		return false
	}
	widget_rows_gap(rows, position)
	rows.next = position + 1
	return true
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
	if !widget_scope_at_depth(rows.ui, rows.depth) {return}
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

@(private)
MODEL_RETENTION_FRAMES :: 120

@(private)
widget_models_prune :: proc(state: ^State, release_all := false) {
	for i := len(state.tree_models) - 1; i >= 0; i -= 1 {
		model := &state.tree_models[i]
		if !release_all && state.anims.frame - model.touched <= MODEL_RETENTION_FRAMES {continue}
		delete(model.entries)
		delete(model.rows)
		delete(model.disabled)
		unordered_remove(&state.tree_models, i)
	}
	for i := len(state.table_models) - 1; i >= 0; i -= 1 {
		model := &state.table_models[i]
		if !release_all && state.anims.frame - model.touched <= MODEL_RETENTION_FRAMES {continue}
		table_model_release(model)
		unordered_remove(&state.table_models, i)
	}
}
