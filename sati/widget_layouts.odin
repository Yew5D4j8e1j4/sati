package sati

import CLAY "../clay"
import "core:math"
import "core:mem"

Grid_Config :: struct {
	using box: Box_Config,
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
@(deferred_in = grid_end)
grid :: proc(scope: ^Grid_Scope, config: Grid_Config, id: ID = {}, ui: ^Context = nil) -> bool {
	assert(scope != nil && scope.ui == nil)
	state := get_state(ui)
	assert(state.in_frame)
	old_offset := state.scratch.offset
	allocator := mem.arena_allocator(&state.scratch)
	x, x_err := make([]f32, len(config.columns) + 1, allocator)
	y, y_err := make([]f32, len(config.rows) + 1, allocator)
	if x_err != nil || y_err != nil {
		state.scratch.offset = old_offset
		state.layout.layout_failed = true
		log_error("Grid: scratch exhausted", "frame rejected", "increase Options.scratch_bytes")
		return false
	}
	gap_x, gap_y := f32(config.column_gap), f32(config.row_gap)
	grid_track_offsets(x, config.columns, gap_x)
	grid_track_offsets(y, config.rows, gap_y)
	width, height := max(x[len(x) - 1] - gap_x, 0), max(y[len(y) - 1] - gap_y, 0)
	style := config.box
	if style.width == nil {style.width = grow(min = width)}
	if style.height == nil {style.height = fit(min = height)}
	style.layout_direction = .TopToBottom
	box_open(style, id, ui)
	box_open({width = width, height = height}, ui = ui)
	scope^ = {state.owner, resolve_element_id(state, {}), state.layout.ui_box_depth, x, y, gap_x, gap_y}
	return true
}

@(private)
grid_track_offsets :: proc(offsets, tracks: []f32, gap: f32) {
	for size, i in tracks {
		assert(size >= 0 && !math.is_inf(size), "Grid: tracks must be finite and nonnegative")
		offsets[i + 1] = offsets[i] + size + gap
		assert(!math.is_inf(offsets[i + 1]), "Grid: track extent is too large")
	}
}

@(private)
grid_end :: proc(scope: ^Grid_Scope, _: Grid_Config, _: ID, _: ^Context) {
	if scope.ui == nil {return}
	assert(get_state(scope.ui).layout.ui_box_depth == scope.depth)
	box_close(scope.ui)
	box_close(scope.ui)
	scope^ = {}
}

Grid_Cell_Config :: struct {
	using box: Box_Config,
	row_span, column_span: Maybe(int), // Default: one track each.
}

@(deferred_in = grid_cell_end)
grid_cell :: proc(scope: ^Grid_Scope, row, column: int,
	config: Grid_Cell_Config = {}, id: ID = {},
) {
	assert(scope.ui != nil && get_state(scope.ui).layout.ui_box_depth == scope.depth)
	rows, columns := len(scope.y) - 1, len(scope.x) - 1
	row_span, column_span := config.row_span.? or_else 1, config.column_span.? or_else 1
	assert(row >= 0 && row < rows && row_span > 0 && row_span <= rows - row)
	assert(column >= 0 && column < columns && column_span > 0 && column_span <= columns - column)
	style := config.box
	style.width = max(scope.x[column + column_span] - scope.x[column] - scope.column_gap, 0)
	style.height = max(scope.y[row + row_span] - scope.y[row] - scope.row_gap, 0)
	style.floating = {
		offset = {scope.x[column], scope.y[row]}, parentId = scope.root.id,
		attachTo = .ElementWithId, clipTo = .AttachedParent, pointerCaptureMode = .Passthrough,
	}
	element := id
	if element == nil {
		row_id := id_child(scope.root, "row", u32(row), scope.ui)
		element = id_child(row_id, "cell", u32(column), scope.ui)
	}
	box_open(style, element, scope.ui)
}

@(private)
grid_cell_end :: proc(scope: ^Grid_Scope, _, _: int, _: Grid_Cell_Config, _: ID) {
	box_close(scope.ui)
}

Tilepane_Config :: struct {
	using box: Box_Config,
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
@(deferred_in = tilepane_end)
tilepane :: proc(scope: ^Tilepane_Scope, config: Tilepane_Config, id: ID = {}, ui: ^Context = nil) {
	assert(scope != nil && scope.ui == nil)
	assert(config.tile_width > 0 && !math.is_inf(config.tile_width))
	assert(config.tile_height > 0 && !math.is_inf(config.tile_height))
	state := get_state(ui)
	style := config.box
	if style.width == nil {style.width = grow()}
	style.child_gap = config.gap
	style.layout_direction = .TopToBottom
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
	scope^ = {state.owner, root, state.layout.ui_box_depth, config.tile_width, config.tile_height,
		config.gap, columns, 0}
}

@(deferred_in = tile_end)
tile :: proc(scope: ^Tilepane_Scope, config: Box_Config = {}, id: ID = {}) {
	assert(scope.ui != nil && u64(scope.count) < u64(max(u32)))
	assert(get_state(scope.ui).layout.ui_box_depth == scope.depth + u32(scope.count > 0))
	if scope.count % scope.columns == 0 {
		if scope.count > 0 {box_close(scope.ui)}
		box_open({width = grow(), height = scope.tile_height, child_gap = scope.gap,
			layout_direction = .LeftToRight}, ui = scope.ui)
	}
	style := config
	style.width, style.height = scope.tile_width, scope.tile_height
	element := id
	if element == nil {element = id_child(scope.root, "tile", u32(scope.count), scope.ui)}
	box_open(style, element, scope.ui)
	scope.count += 1
}

@(private)
tile_end :: proc(scope: ^Tilepane_Scope, _: Box_Config, _: ID) {
	box_close(scope.ui)
}

@(private)
tilepane_end :: proc(scope: ^Tilepane_Scope, _: Tilepane_Config, _: ID, _: ^Context) {
	assert(get_state(scope.ui).layout.ui_box_depth == scope.depth + u32(scope.count > 0))
	if scope.count > 0 {box_close(scope.ui)}
	box_close(scope.ui)
	scope^ = {}
}
