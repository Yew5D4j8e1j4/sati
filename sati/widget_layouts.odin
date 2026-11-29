package sati

import CLAY "../clay"
import "core:math"
import "core:mem"

Grid_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	aspect_ratio: CLAY.AspectRatioElementConfig,
	floating: CLAY.FloatingElementConfig,
	custom: CLAY.CustomElementConfig,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
	columns, rows: []f32, // Track sizes in layout units.
	column_gap, row_gap: u16,
}

// One frame-local scope. Use one value per open grid.
Grid_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	depth: u32,
	x, y: []f32, // Track starts, including the trailing gap.
	column_gap, row_gap: f32,
}

// Track sizes are explicit. Cells may be submitted in any order.
@(deferred_in_out = grid_end)
grid :: proc(scope: ^Grid_Scope, config: Grid_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	if scope == nil || scope.ui != nil {
		log_error("Grid: cannot open scope", "the scope is missing or already open", "pass a fresh Grid_Scope")
		return false
	}
	state := get_state(ui)
	if !state.in_frame {
		log_error("Grid: cannot open scope", "no frame is open", "open the grid inside a frame")
		return false
	}
	track_limit := max(int) / size_of(f32) - 2
	if len(config.columns) > track_limit || len(config.rows) > track_limit - len(config.columns) {
		state.layout.layout_failed = true
		log_error("Grid: cannot store tracks", "the track count is too large", "reduce the grid track count")
		return false
	}
	row_start := len(config.columns) + 1
	offsets, err := make([]f32, row_start + len(config.rows) + 1, mem.arena_allocator(&state.scratch))
	if err != nil {
		state.layout.layout_failed = true
		log_error("Grid: scratch exhausted", "frame rejected", "increase Options.scratch_bytes")
		return false
	}
	x, y := offsets[:row_start], offsets[row_start:]
	gap_x, gap_y := f32(config.column_gap), f32(config.row_gap)
	if !grid_track_offsets(x, config.columns, gap_x) || !grid_track_offsets(y, config.rows, gap_y) {
		state.layout.layout_failed = true
		log_error("Grid: invalid track sizes", "a track or its accumulated extent is invalid",
			"use finite nonnegative track sizes with a finite total extent")
		return false
	}
	width, height := max(x[len(x) - 1] - gap_x, 0), max(y[len(y) - 1] - gap_y, 0)
	style := Box_Config{
		sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment, layout_direction = .TopToBottom,
		aspect_ratio = config.aspect_ratio, floating = config.floating, custom = config.custom,
		clip = config.clip, user_data = config.user_data,
	}
	if style.width == nil {style.width = grow(min = width)}
	if style.height == nil {style.height = fit(min = height)}
	box_open(style, id, ui)
	box_open({width = width, height = height}, ui = ui)
	scope^ = {
		ui = state.owner, root = resolve_element_id(state, {}), depth = state.layout.ui_box_depth,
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
	if !opened || !widget_scope_at_depth(scope.ui, scope.depth) {return}
	box_close(scope.ui)
	box_close(scope.ui)
	scope^ = {}
}

Grid_Cell_Config :: struct {
	using layout: Box_Layout,
	using paint: Box_Paint,
	custom: CLAY.CustomElementConfig,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
	row_span, column_span: Maybe(int), // Default: one track each.
}

@(deferred_in_out = grid_cell_end)
grid_cell :: proc(scope: ^Grid_Scope, row, column: int,
	config: Grid_Cell_Config = {}, id: ID = {},
) -> bool {
	if scope == nil || !widget_scope_at_depth(scope.ui, scope.depth) {return false}
	rows, columns := len(scope.y) - 1, len(scope.x) - 1
	row_span, column_span := config.row_span.? or_else 1, config.column_span.? or_else 1
	if row < 0 || row >= rows || row_span <= 0 || row_span > rows - row ||
	   column < 0 || column >= columns || column_span <= 0 || column_span > columns - column {
		get_state(scope.ui).layout.layout_failed = true
		log_error("Grid: invalid cell", "the position or span is outside the tracks", "check the cell coordinates and spans")
		return false
	}
	style := Box_Config{
		layout = config.layout, paint = config.paint, custom = config.custom,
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
		row_id := id_child(scope.root, "row", u32(row), scope.ui)
		element = id_child(row_id, "cell", u32(column), scope.ui)
	}
	box_open(style, element, scope.ui)
	return true
}

@(private)
grid_cell_end :: proc(scope: ^Grid_Scope, _, _: int, _: Grid_Cell_Config, _: ID, opened: bool) {
	if opened && widget_scope_at_depth(scope.ui, scope.depth + 1) {box_close(scope.ui)}
}

Tilepane_Config :: struct {
	using sizing: Sizing,
	using paint: Box_Paint,
	padding: Edge_Value(Padding),
	child_alignment: Child_Alignment,
	aspect_ratio: CLAY.AspectRatioElementConfig,
	floating: CLAY.FloatingElementConfig,
	custom: CLAY.CustomElementConfig,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
	tile_width, tile_height: f32,
	gap: u16,
}

Tilepane_Scope :: struct {
	ui: ^Context,
	root: CLAY.ElementId,
	depth: u32,
	tile_width, tile_height: f32,
	gap: u16,
	columns, count: int,
}

// Equal-size children wrap in submission order. A grow/fit width uses the
// previous layout's bounds when available.
@(deferred_in_out = tilepane_end)
tilepane :: proc(scope: ^Tilepane_Scope, config: Tilepane_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	if scope == nil || scope.ui != nil {
		log_error("Tilepane: cannot open scope", "the scope is missing or already open", "pass a fresh Tilepane_Scope")
		return false
	}
	state := get_state(ui)
	if !state.in_frame {
		log_error("Tilepane: cannot open scope", "no frame is open", "open the tilepane inside a frame")
		return false
	}
	if !(config.tile_width > 0 && config.tile_height > 0) ||
	   math.is_inf(config.tile_width) || math.is_inf(config.tile_height) {
		state.layout.layout_failed = true
		log_error("Tilepane: invalid tile size", "a tile dimension is invalid", "use finite positive tile dimensions")
		return false
	}
	style := Box_Config{
		sizing = config.sizing, paint = config.paint,
		padding = config.padding, child_alignment = config.child_alignment,
		child_gap = config.gap, layout_direction = .TopToBottom,
		aspect_ratio = config.aspect_ratio, floating = config.floating, custom = config.custom,
		clip = config.clip, user_data = config.user_data,
	}
	if style.width == nil {style.width = grow()}
	parent := resolve_element_id(state, {})
	width := state.layout.viewport.x
	if parent.id != 0 {
		if bounds, found := bounds_get(parent, ui); found {width = bounds.width}
	}
	box_open(style, id, ui)
	root := resolve_element_id(state, {})
	// Fit width depends on how many tiles we put in each row. Using its old
	// width as the limit would prevent a fit pane from growing again.
	if clay_sizing_axis(style.width).type != .Fit {
		if bounds, found := bounds_get(root, ui); found {width = bounds.width}
	}
	padding := resolve_edges(style.padding)
	width = max(widget_axis_length(style.width, width) - f32(padding.left) - f32(padding.right), 0)
	gap := f64(config.gap)
	columns := int(clamp((f64(width) + gap) / (f64(config.tile_width) + gap), 1, f64(max(i32))))
	scope^ = {
		ui = state.owner, root = root, depth = state.layout.ui_box_depth,
		tile_width = config.tile_width, tile_height = config.tile_height, gap = config.gap, columns = columns,
	}
	return true
}

Tile_Config :: struct {
	using layout: Box_Layout,
	using paint: Box_Paint,
	custom: CLAY.CustomElementConfig,
	clip: CLAY.ClipElementConfig,
	user_data: rawptr,
}

@(deferred_in_out = tile_end)
tile :: proc(scope: ^Tilepane_Scope, config: Tile_Config = {}, id: ID = {}) -> bool {
	if scope == nil || !widget_scope_at_depth(scope.ui, scope.depth + u32(scope.count > 0)) {return false}
	if scope.count == max(int) || u64(scope.count) >= u64(max(u32)) {
		get_state(scope.ui).layout.layout_failed = true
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
		layout = config.layout, paint = config.paint, custom = config.custom,
		clip = config.clip, user_data = config.user_data,
	}
	element := id
	if element == nil {element = id_child(scope.root, "tile", u32(scope.count), scope.ui)}
	box_open(style, element, scope.ui)
	scope.count += 1
	return true
}

@(private)
tile_end :: proc(scope: ^Tilepane_Scope, _: Tile_Config, _: ID, opened: bool) {
	if opened && widget_scope_at_depth(scope.ui, scope.depth + 2) {box_close(scope.ui)}
}

@(private)
tilepane_end :: proc(scope: ^Tilepane_Scope, _: Tilepane_Config, _: ID, _: ^Context, opened: bool) {
	if !opened || !widget_scope_at_depth(scope.ui, scope.depth + u32(scope.count > 0)) {return}
	if scope.count > 0 {box_close(scope.ui)}
	box_close(scope.ui)
	scope^ = {}
}

@(private)
widget_scope_at_depth :: proc(ui: ^Context, depth: u32) -> bool {
	if ui != nil && ui.internal != nil {
		state := get_state(ui)
		if state.in_frame && state.layout.ui_box_depth == depth {return true}
		if state.in_frame {state.layout.layout_failed = true}
	}
	log_error("Layout widget: invalid scope", "the scope is closed or at an unexpected box depth",
		"keep widget and child scopes nested in the same frame")
	return false
}
