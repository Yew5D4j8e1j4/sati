package sati

import "core:math"

// ============================================================================
// Virtualized 2D Grid (Jetpack Compose LazyVerticalGrid parity)
// ============================================================================

Virtual_Grid_Config :: struct {
	using pane:     Scroll_Pane_Config,
	columns:        int, // Fixed column count when > 0; adaptive via min_item_width when <= 0
	min_item_width: f32, // Adaptive minimum item width in logical px (used when columns <= 0)
	row_height:     f32, // Uniform row height in logical px
	gap:            f32, // Horizontal gap between columns
	cross_gap:      f32, // Vertical gap between rows (defaults to gap when <= 0)
	overscan_rows:  int, // Extra rows rendered above/below viewport
}

DEFAULT_VIRTUAL_GRID :: Virtual_Grid_Config{
	pane = {
		box = {
			width            = {mode = .Grow},
			height           = {mode = .Fixed, value = 320},
			layout_direction = .TopToBottom,
			corner_radius    = RADIUS_LG,
		},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = DEFAULT_SCROLLBAR,
	},
	columns        = 0,
	min_item_width = 160,
	row_height     = 140,
	gap            = 12,
	cross_gap      = 12,
	overscan_rows  = 1,
}

Virtual_Grid_Scope :: struct {
	opened:         bool,
	pane_config:    Scroll_Pane_Config,
	ctx:            ^Context,
	columns:        int,
	row_height:     f32,
	gap:            f32,
	cross_gap:      f32,
	total_rows:     int,
	first_row:      int,
	last_row:       int,
	inner_opened:   bool,
}

Virtual_Grid_Result :: struct {
	first_item:     int,
	last_item:      int,
	columns:        int,
	first_row:      int,
	last_row:       int,
	item_width:     f32,
	viewport_width: f32,
}

// Virtualized 2D grid container that only constructs visible rows inside the scroll
// viewport (handles 100k+ items in < 0.2ms). Supports both fixed column count and
// adaptive `min_item_width`.
//
// Usage:
//   vg_scope: sati.Virtual_Grid_Scope
//   vg := sati.virtual_grid(&vg_scope, len(items), cfg, "my_grid")
//   for i in vg.first_item ..< vg.last_item {
//       if sati.box({width = sati.fixed(vg.item_width), height = sati.fixed(cfg.row_height)}, i) { ... }
//   }
@(deferred_in_out = virtual_grid_end)
virtual_grid :: proc(
	scope: ^Virtual_Grid_Scope,
	item_count: int,
	config: Virtual_Grid_Config = DEFAULT_VIRTUAL_GRID,
	id: ID = {},
	ctx: ^Context = nil,
) -> Virtual_Grid_Result {
	if scope == nil {return {}}
	scope^ = {}
	scope.ctx = ctx

	cfg := config
	if cfg.row_height <= 0 {cfg.row_height = 120}
	if cfg.cross_gap <= 0 {cfg.cross_gap = cfg.gap}
	if cfg.overscan_rows < 0 {cfg.overscan_rows = 0}

	pane_cfg := cfg.pane
	pane_cfg.box.layout_direction = .TopToBottom
	pane_cfg.box.child_gap = 0
	pane_cfg.scroll.vertical = true
	scope.pane_config = pane_cfg

	state := get_context_state(ctx)
	if state == nil {return {}}

	// Resolve viewport dimensions from previous frame (or constraints on frame 0).
	pane_id := resolve_element_id(state, id)
	vp_w := f32(0)
	vp_h := f32(0)
	if pb, ok := previous_bounds(pane_id, ctx); ok && pb.width > 0 && pb.height > 0 {
		vp_w = max(pb.width - pane_cfg.box.padding.left - pane_cfg.box.padding.right, 1)
		vp_h = max(pb.height - pane_cfg.box.padding.top - pane_cfg.box.padding.bottom, 1)
	} else {
		cw, ch, _ := available_constraints({}, ctx)
		vp_w = pane_cfg.box.width.mode == .Fixed ? pane_cfg.box.width.value : max(cw, 320)
		vp_h = pane_cfg.box.height.mode == .Fixed ? pane_cfg.box.height.value : max(ch, 240)
	}

	cols := cfg.columns
	if cols <= 0 {
		min_w := max(cfg.min_item_width, 32)
		cols = max(int(math.floor((vp_w + cfg.gap) / (min_w + cfg.gap))), 1)
	}
	item_w := max((vp_w - f32(cols - 1) * cfg.gap) / f32(cols), 1)
	total_rows := item_count > 0 ? (item_count + cols - 1) / cols : 0
	row_stride := cfg.row_height + cfg.cross_gap

	if !open_scroll_pane(pane_cfg, id, ctx) {
		return {}
	}
	pane_id = resolve_element_id(state, {})
	scope.opened = true
	scope.columns = cols
	scope.row_height = cfg.row_height
	scope.gap = cfg.gap
	scope.cross_gap = cfg.cross_gap
	scope.total_rows = total_rows

	scroll_y := max(get_scroll_info(pane_id, ctx).offset.y, 0)
	first_row := 0
	last_row := 0
	if total_rows > 0 {
		vis_first := int(math.floor(scroll_y / max(row_stride, 1)))
		vis_last := int(math.ceil((scroll_y + vp_h) / max(row_stride, 1)))
		first_row = clamp(vis_first - cfg.overscan_rows, 0, total_rows)
		last_row = clamp(vis_last + cfg.overscan_rows, first_row, total_rows)
	}
	scope.first_row = first_row
	scope.last_row = last_row

	// Top spacer for scrolled-above rows.
	if first_row > 0 {
		top_h := f32(first_row) * row_stride
		if box({width = grow(), height = fixed(top_h)}, "__vg_top", ctx) {}
	}

	// Open the visible grid body container (2D grid when cols <= 8, flex-wrap otherwise).
	body_cfg := Rich_Box_Config{
		width            = grow(),
		height           = fit(),
		layout_direction = .LeftToRight,
		child_gap        = cfg.gap,
		cross_gap        = cfg.cross_gap,
	}
	if cols <= 8 {
		body_cfg.grid_columns = u8(cols)
	} else {
		body_cfg.flex_wrap = true
	}
	if open_rich_box(body_cfg, "__vg_body", ctx) {
		scope.inner_opened = true
	}

	first_item := min(first_row * cols, item_count)
	last_item := min(last_row * cols, item_count)
	return Virtual_Grid_Result{
		first_item     = first_item,
		last_item      = last_item,
		columns        = cols,
		first_row      = first_row,
		last_row       = last_row,
		item_width     = item_w,
		viewport_width = vp_w,
	}
}

@(private)
virtual_grid_end :: proc(
	scope: ^Virtual_Grid_Scope,
	_: int,
	_: Virtual_Grid_Config,
	_: ID,
	_: ^Context,
	_: Virtual_Grid_Result,
) {
	if scope == nil || !scope.opened {return}
	if scope.inner_opened {
		close_box(scope.ctx)
		scope.inner_opened = false
	}
	rem_rows := scope.total_rows - scope.last_row
	if rem_rows > 0 {
		row_stride := scope.row_height + scope.cross_gap
		bot_h := f32(rem_rows) * row_stride
		if box({width = grow(), height = fixed(bot_h)}, "__vg_bot", scope.ctx) {}
	}
	close_scroll_pane(scope.pane_config, scope.ctx)
	scope.opened = false
}

// ============================================================================
// Snap-Fling Pager (Jetpack Compose HorizontalPager / VerticalPager parity)
// ============================================================================

Pager_Config :: struct {
	box:                      Box_Config,
	vertical:                 bool,
	beyond_bounds_pages:      int,
	snap_spring:              Spring_Config,
	swipe_threshold_fraction: f32,
	fling_velocity_threshold: f32,
}

DEFAULT_PAGER :: Pager_Config{
	box = {
		width  = {mode = .Grow},
		height = {mode = .Fixed, value = 240},
	},
	vertical                 = false,
	beyond_bounds_pages      = 1,
	snap_spring              = {duration = 0.35, bounce = 0},
	swipe_threshold_fraction = 0.25,
	fling_velocity_threshold = 280,
}

@(private)
Pager_State :: struct {
	position:     Spring_F32, // animated page index in [0 .. page_count - 1]
	dragging:     bool,
	drag_start:   [2]f32,
	drag_origin:  f32,
	last_pos:     f32,
	velocity_px:  f32,
	initialized:  bool,
}

Pager_Scope :: struct {
	opened:       bool,
	ctx:          ^Context,
	vertical:     bool,
	page_extent:  f32,
	animated_pos: f32,
}

Pager_Result :: struct {
	first_page:           int,
	last_page:            int,
	current_page:         int,
	page_offset_fraction: f32, // animated_pos - f32(current_page) in [-1..1]
	settling:             bool,
	changed:              bool,
}

// Horizontal or vertical snap-fling pager with spring physics, overscroll resistance,
// and virtualized beyond-bounds page windowing.
//
// Usage:
//   p_scope: sati.Pager_Scope
//   pr := sati.pager(&p_scope, 5, &cur_page, cfg, "onboarding_pager")
//   for p in pr.first_page ..< pr.last_page {
//       if sati.pager_page(&p_scope, p) { ... }
//   }
@(deferred_in_out = pager_end)
pager :: proc(
	scope: ^Pager_Scope,
	page_count: int,
	current_page: ^int,
	config: Pager_Config = DEFAULT_PAGER,
	id: ID = {},
	ctx: ^Context = nil,
) -> Pager_Result {
	if scope == nil || page_count <= 0 {return {}}
	scope^ = {}
	scope.ctx = ctx

	state := get_context_state(ctx)
	if state == nil {return {}}

	cur := current_page != nil ? clamp(current_page^, 0, page_count - 1) : 0
	if current_page != nil {current_page^ = cur}

	bcfg := config.box
	bcfg.clip = {horizontal = true, vertical = true}
	if !open_box(bcfg, id, ctx) {return {}}
	scope.opened = true
	scope.vertical = config.vertical

	pager_id := resolve_element_id(state, {})
	pst, _ := animation_state(Pager_State, pager_id, ctx)
	if pst == nil {return {}}
	if !pst.initialized {
		pst.position.value = f32(cur)
		pst.initialized = true
	}

	resp := interact(pager_id, {
		captures_touch_drag = true,
		touch_drag_axis     = config.vertical ? .Vertical : .Horizontal,
		intercept_drag      = true,
		drag_slop           = 10,
	}, ctx)

	pb, has_pb := previous_bounds(pager_id, ctx)
	extent := f32(300)
	if has_pb {
		extent = max(config.vertical ? pb.height : pb.width, 1)
	} else {
		cw, ch, _ := available_constraints({}, ctx)
		extent = max(config.vertical ? ch : cw, 1)
	}
	scope.page_extent = extent

	changed := false
	dt := clamp(state.frame_dt, f32(0.001), f32(0.05))
	ptr := resp.pointer_position
	axis_ptr := config.vertical ? ptr.y : ptr.x

	if resp.pressed && !pst.dragging {
		pst.dragging = true
		pst.drag_start = ptr
		pst.drag_origin = pst.position.value
		pst.last_pos = axis_ptr
		pst.velocity_px = 0
		pst.position.velocity = 0
	}

	if pst.dragging {
		if resp.held {
			start_axis := config.vertical ? pst.drag_start.y : pst.drag_start.x
			delta_px := start_axis - axis_ptr
			inst_vel := (pst.last_pos - axis_ptr) / dt
			pst.velocity_px = pst.velocity_px * 0.6 + inst_vel * 0.4
			pst.last_pos = axis_ptr

			raw_pos := pst.drag_origin + delta_px / extent
			max_p := f32(page_count - 1)
			// Rubber-band overscroll resistance at boundaries.
			if raw_pos < 0 {
				raw_pos *= 0.35
			} else if raw_pos > max_p {
				raw_pos = max_p + (raw_pos - max_p) * 0.35
			}
			pst.position.value = raw_pos
			request_frame(ctx)
		} else {
			// Release: decide target page from swipe fraction + fling velocity.
			pst.dragging = false
			target := cur
			frac := pst.position.value - f32(cur)
			thresh := config.swipe_threshold_fraction > 0 ? config.swipe_threshold_fraction : 0.25
			vel_thresh := config.fling_velocity_threshold > 0 ? config.fling_velocity_threshold : 280
			if pst.velocity_px > vel_thresh || frac > thresh {
				target = min(cur + 1, page_count - 1)
			} else if pst.velocity_px < -vel_thresh || frac < -thresh {
				target = max(cur - 1, 0)
			}
			if target != cur {
				cur = target
				if current_page != nil {current_page^ = cur}
				changed = true
			}
			pst.position.velocity = pst.velocity_px / extent
			request_frame(ctx)
		}
	} else {
		// Keyboard navigation when focused.
		if resp.focused {
			prev_key: Key = config.vertical ? .Up : .Left
			next_key: Key = config.vertical ? .Down : .Right
			if key_pressed(prev_key, pager_id, {}, ctx) && cur > 0 {
				cur -= 1
				if current_page != nil {current_page^ = cur}
				changed = true
			} else if key_pressed(next_key, pager_id, {}, ctx) && cur < page_count - 1 {
				cur += 1
				if current_page != nil {current_page^ = cur}
				changed = true
			}
		}

		// Spring settle toward `cur`.
		spring_cfg := config.snap_spring.duration > 0 ? config.snap_spring : DEFAULT_PAGER.snap_spring
		if !state.metrics.reduced_motion {
			settled := step_spring(&pst.position, f32(cur), dt, spring_cfg)
			if !settled {request_frame(ctx)}
		} else {
			pst.position.value = f32(cur)
			pst.position.velocity = 0
		}
	}

	scope.animated_pos = pst.position.value
	beyond := max(config.beyond_bounds_pages, 0)
	center_page := clamp(int(math.round(pst.position.value)), 0, page_count - 1)
	first_page := max(center_page - beyond, 0)
	last_page := min(center_page + beyond + 1, page_count)
	settling := pst.dragging || abs(pst.position.value - f32(cur)) > 0.002

	return Pager_Result{
		first_page           = first_page,
		last_page            = last_page,
		current_page         = cur,
		page_offset_fraction = pst.position.value - f32(cur),
		settling             = settling,
		changed              = changed,
	}
}

@(private)
pager_end :: proc(
	scope: ^Pager_Scope,
	_: int,
	_: ^int,
	_: Pager_Config,
	_: ID,
	_: ^Context,
	_: Pager_Result,
) {
	if scope != nil && scope.opened {
		close_box(scope.ctx)
		scope.opened = false
	}
}

// Opens a single positioned page slot inside a `pager` block.
@(deferred_in_out = pager_page_end)
pager_page :: proc(scope: ^Pager_Scope, page_index: int) -> bool {
	if scope == nil || !scope.opened {return false}
	offset := (f32(page_index) - scope.animated_pos) * scope.page_extent
	off_vec: [2]f32 = scope.vertical ? {0, offset} : {offset, 0}
	return open_rich_box({
		width  = grow(),
		height = grow(),
		floating = {
			anchor       = .Parent,
			offset       = off_vec,
			inherit_clip = true,
		},
	}, Element_Key{"__pager_page", u64(page_index)}, scope.ctx)
}

@(private)
pager_page_end :: proc(scope: ^Pager_Scope, _: int, opened: bool) {
	if opened && scope != nil {
		close_box(scope.ctx)
	}
}
