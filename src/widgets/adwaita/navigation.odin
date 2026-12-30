package adwaita

import sati "../.."

// ============================================================================
// Libadwaita 1.6 / 1.7 Adaptive Navigation, Split Views, Tabs & Layout
// - AdwNavigationSplitView (auto-collapsing sidebar + content)
// - AdwOverlaySplitView    (animated sliding sidebar with narrow scrim)
// - AdwNavigationView      (push/pop page stack with back-button header)
// - AdwToolbarView         (top/bottom bars with hairline separation)
// - AdwTabBar              (closable, pinnable, new-tab GNOME tabs)
// - AdwViewSwitcherBar     (narrow-width bottom switcher bar)
// - AdwInlineViewSwitcher  (1.7 inline view switcher)
// - AdwWrapBox             (1.7 wrapping flow container)
// ============================================================================

// --- AdwNavigationSplitView ---

Navigation_Split_State :: struct {
	collapsed:    bool,
	show_content: bool, // Used when collapsed: false = sidebar page, true = content page
}

@(private = "file")
NAV_HEADER_HEIGHT :: f32(47)

navigation_split_is_collapsed :: proc(collapse_width: f32 = 640, ctx: ^sati.Context = nil) -> bool {
	w, _, ok := sati.available_constraints(ctx = ctx)
	return ok && w > 0 && w < collapse_width
}

@(private)
close_nav_split_if :: proc(_: ^Navigation_Split_State, _: f32, _: sati.ID, ctx: ^sati.Context, opened: bool) {
	if opened {sati.close_box(ctx)}
}

// Opens an adaptive AdwNavigationSplitView container.
// Updates `state.collapsed` automatically based on available width vs `collapse_width`.
@(deferred_in_out = close_nav_split_if)
navigation_split_view :: proc(
	state: ^Navigation_Split_State,
	collapse_width: f32 = 640,
	id: sati.ID = "adw_nav_split",
	ctx: ^sati.Context = nil,
) -> bool {
	if state != nil {
		state.collapsed = navigation_split_is_collapsed(collapse_width, ctx)
	}
	return sati.open_box({
		width            = sati.grow(),
		height           = sati.grow(),
		layout_direction = .LeftToRight,
	}, id, ctx)
}

// --- AdwOverlaySplitView ---

Overlay_Split_Config :: struct {
	sidebar_width:  f32, // default 260
	collapse_width: f32, // default 720 (below this, sidebar overlays content with a scrim)
	sidebar_end:    bool,
}

// Renders an AdwOverlaySplitView sidebar panel alongside or overlaying content.
// Call inside a horizontal container; when collapsed, renders as a floating scrim + drawer.
overlay_split_sidebar :: proc(
	open: ^bool,
	config: Overlay_Split_Config = {},
	id: sati.ID = "adw_overlay_sidebar",
	ctx: ^sati.Context = nil,
	draw_body: proc(ctx: ^sati.Context) = nil,
) {
	if open == nil {return}
	p := palette(ctx)
	sw := config.sidebar_width > 0 ? config.sidebar_width : 260
	cw := config.collapse_width > 0 ? config.collapse_width : 720
	overlay_mode := navigation_split_is_collapsed(cw, ctx)

	progress := sati.animate_bool(id, open^, 180, ctx = ctx)
	if progress <= 0.005 {return}

	if !overlay_mode {
		cur_w := sw * progress
		border := config.sidebar_end ? sati.Insets{left = 1} : sati.Insets{right = 1}
		if sati.box({
			width            = sati.fixed(cur_w),
			height           = sati.grow(),
			layout_direction = .TopToBottom,
			color            = p.sidebar_bg,
			border           = {width = border, color = p.sidebar_border},
			clip             = {horizontal = true, vertical = true},
			scroll           = {vertical = true},
		}, "adw_osv_inline", ctx) {
			if draw_body != nil {draw_body(ctx)}
		}
		return
	}

	// Overlay drawer mode with dimming scrim.
	if sati.rich_box({
		width    = sati.grow(),
		height   = sati.grow(),
		color    = with_alpha(p.shade, 0.45 * progress),
		floating = {anchor = .Viewport, z_index = 220},
	}, "adw_osv_scrim", ctx) {
		resp := sati.interact({}, {pointer_only = true}, ctx)
		if resp.activated || sati.key_pressed(.Escape, ctx = ctx) {
			open^ = false
		}
	}

	slide_x := config.sidebar_end ? (1 - progress) * sw : -(1 - progress) * sw
	align_x: sati.Axis_Alignment = config.sidebar_end ? .End : .Start
	if sati.rich_box({
		width            = sati.fixed(sw),
		height           = sati.grow(),
		layout_direction = .TopToBottom,
		color            = p.sidebar_bg,
		shadow           = {sati.Shadow{offset = {0, 4}, blur = 24, color = with_alpha(p.shade, 0.35)}},
		floating         = {anchor = .Viewport, target_alignment = {x = align_x}, self_alignment = {x = align_x}, offset = {slide_x, 0}, z_index = 221},
		clip             = {horizontal = true, vertical = true},
		scroll           = {vertical = true},
	}, "adw_osv_drawer", ctx) {
		if draw_body != nil {draw_body(ctx)}
	}
}

// --- AdwNavigationView (Push / Pop Page Stack) ---

NAVIGATION_MAX_DEPTH :: 16

Navigation_Page :: struct {
	tag:   string,
	title: string,
}

Navigation_Stack :: struct {
	pages: [NAVIGATION_MAX_DEPTH]Navigation_Page,
	count: int,
}

nav_push :: proc(s: ^Navigation_Stack, tag, title: string) -> bool {
	if s == nil || s.count >= NAVIGATION_MAX_DEPTH {return false}
	s.pages[s.count] = {tag = tag, title = title}
	s.count += 1
	return true
}

nav_pop :: proc(s: ^Navigation_Stack) -> bool {
	if s == nil || s.count <= 1 {return false}
	s.count -= 1
	return true
}

nav_current :: proc(s: ^Navigation_Stack) -> Navigation_Page {
	if s == nil || s.count <= 0 {return {}}
	return s.pages[s.count - 1]
}

// Renders an AdwNavigationView header with automatic back button + title when stack depth > 1.
// Returns true if the user clicked Back (or pressed Escape).
navigation_header :: proc(
	s: ^Navigation_Stack,
	id: sati.ID = "adw_nav_hdr",
	ctx: ^sati.Context = nil,
) -> bool {
	if s == nil || s.count <= 0 {return false}
	p := palette(ctx)
	cur := s.pages[s.count - 1]
	popped := false

	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(NAV_HEADER_HEIGHT),
		layout_direction = .LeftToRight,
		alignment        = {.Start, .Center},
		padding          = {left = 8, right = 12},
		child_gap        = 8,
		color            = p.headerbar_bg,
		border           = {width = {bottom = 1}, color = p.headerbar_border},
	}, id, ctx) {
		if s.count > 1 {
			if icon_button("go-previous-symbolic", {style = .Flat}, "adw_nav_back", ctx = ctx) {
				popped = nav_pop(s)
			}
		}
		if sati.box({width = sati.grow(), alignment = {.Center, .Center}}, "adw_nav_title", ctx) {
			text(cur.title, .Heading, p.headerbar_fg, ctx = ctx)
		}
		if s.count > 1 {
			if sati.box({width = sati.fixed(34), height = sati.fixed(1)}, "adw_nav_bal", ctx) {}
		}
	}
	return popped
}

// --- AdwToolbarView ---

@(private)
close_toolbar_view_if :: proc(_: sati.ID, ctx: ^sati.Context, opened: bool) {
	if opened {sati.close_box(ctx)}
}

@(deferred_in_out = close_toolbar_view_if)
toolbar_view :: proc(id: sati.ID = "adw_toolbar_view", ctx: ^sati.Context = nil) -> bool {
	p := palette(ctx)
	return sati.open_box({
		width            = sati.grow(),
		height           = sati.grow(),
		layout_direction = .TopToBottom,
		color            = p.window_bg,
	}, id, ctx)
}

// --- AdwTabBar ---

Tab_Item :: struct {
	title:    string,
	icon:     string,
	pinned:   bool,
	closable: bool,
}

Tab_Bar_Result :: struct {
	changed:      bool,
	closed_index: int, // -1 if none
	new_clicked:  bool,
}

// GNOME Libadwaita AdwTabBar: pinned tabs, active elevated surface, hover close button, and '+' new-tab button.
tab_bar :: proc(
	tabs: []Tab_Item,
	selected: ^int,
	show_new_button := true,
	id: sati.ID = "adw_tab_bar",
	ctx: ^sati.Context = nil,
) -> Tab_Bar_Result {
	res := Tab_Bar_Result{closed_index = -1}
	if selected == nil {return res}
	p := palette(ctx)

	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(38),
		layout_direction = .LeftToRight,
		alignment        = {.Start, .Center},
		padding          = {left = 6, right = 6, top = 4, bottom = 4},
		child_gap        = 4,
		color            = p.headerbar_bg,
		border           = {width = {bottom = 1}, color = p.headerbar_border},
	}, id, ctx) {
		for tab, i in tabs {
			is_sel := selected^ == i
			tid := sati.id("adw_tab", u64(i))
			resp := sati.get_response(tid, ctx)
			if resp.activated {
				if selected^ != i {
					selected^ = i
					res.changed = true
				}
			}
			bg := is_sel ? p.view_bg : (resp.hovered ? p.button_hover_bg : sati.RGBA{})
			tab_w := tab.pinned ? sati.fixed(40) : sati.grow(min = 96, max = 220)
			if sati.box({
				width            = tab_w,
				height           = sati.fixed(30),
				layout_direction = .LeftToRight,
				alignment        = {.Center, .Center},
				padding          = {left = 10, right = tab.pinned ? 10 : 6},
				child_gap        = 6,
				color            = bg,
				corner_radius    = sati.corners(RADIUS_BUTTON),
				border           = is_sel ? sati.Border{width = sati.insets(1), color = p.border} : {},
			}, tid, ctx) {
				_ = sati.interact({}, {pointer_only = true}, ctx)
				if len(tab.icon) > 0 {
					draw_icon(tab.icon, 14, is_sel ? p.window_fg : p.dim_fg, sati.id("tico", u64(i)), ctx)
				}
				if !tab.pinned {
					if sati.box({width = sati.grow(), alignment = {.Center, .Center}, clip = {horizontal = true}}, sati.id("tlbl", u64(i)), ctx) {
						text(tab.title, .Caption_Heading, is_sel ? p.window_fg : p.dim_fg, ctx = ctx)
					}
					if tab.closable {
						cid := sati.id("tcls", u64(i))
						if sati.open_box({}, cid, ctx) {
							defer sati.close_box(ctx)
							cresp := sati.interact({}, {pointer_only = true, keep_focus = true}, ctx)
							if cresp.activated {res.closed_index = i}
							cbg := cresp.hovered ? p.button_hover_bg : sati.RGBA{}
							_ = sati.configure_box({
								width         = sati.fixed(20),
								height        = sati.fixed(20),
								alignment     = {.Center, .Center},
								color         = cbg,
								corner_radius = sati.corners(10),
							}, ctx)
							draw_icon("window-close-symbolic", 11, cresp.hovered ? p.window_fg : p.dim_fg, sati.id("tx", u64(i)), ctx)
						}
					}
				}
			}
		}

		if show_new_button {
			if icon_button("tab-new-symbolic", {style = .Flat}, "adw_tab_new", ctx = ctx) {
				res.new_clicked = true
			}
		}
	}
	return res
}

// --- AdwViewSwitcherBar (Narrow Bottom Bar) ---

view_switcher_bar :: proc(
	items: []View_Tab,
	selected: ^int,
	id: sati.ID = "adw_vs_bar",
	ctx: ^sati.Context = nil,
) -> bool {
	if selected == nil || len(items) == 0 {return false}
	p := palette(ctx)
	changed := false

	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(54),
		layout_direction = .LeftToRight,
		alignment        = {.Center, .Center},
		padding          = {left = 6, right = 6, top = 4, bottom = 4},
		child_gap        = 4,
		color            = p.headerbar_bg,
		border           = {width = {top = 1}, color = p.headerbar_border},
	}, id, ctx) {
		for item, i in items {
			is_sel := selected^ == i
			bid := sati.id("adw_vsb", u64(i))
			resp := sati.get_response(bid, ctx)
			if resp.activated && selected^ != i {
				selected^ = i
				changed = true
			}
			bg := is_sel ? p.button_bg : (resp.hovered ? p.button_hover_bg : sati.RGBA{})
			fg := is_sel ? p.window_fg : p.dim_fg
			if sati.box({
				width            = sati.grow(),
				height           = sati.fixed(44),
				layout_direction = .TopToBottom,
				alignment        = {.Center, .Center},
				child_gap        = 2,
				color            = bg,
				corner_radius    = sati.corners(RADIUS_BUTTON),
			}, bid, ctx) {
				_ = sati.interact({}, {pointer_only = true}, ctx)
				if len(item.icon) > 0 {
					draw_icon(item.icon, 16, fg, sati.id("vsbi", u64(i)), ctx)
				}
				text(item.label, .Caption, fg, ctx = ctx)
			}
		}
	}
	return changed
}

// --- AdwInlineViewSwitcher (Libadwaita 1.7) ---

inline_view_switcher :: proc(
	labels: []string,
	selected: ^int,
	round := false,
	id: sati.ID = "adw_inline_vs",
	ctx: ^sati.Context = nil,
) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	p := palette(ctx)
	changed := false
	rad := round ? RADIUS_PILL : RADIUS_BUTTON

	if sati.box({
		width            = sati.fit(),
		height           = sati.fixed(36),
		layout_direction = .LeftToRight,
		alignment        = {.Center, .Center},
		padding          = sati.insets(3),
		child_gap        = 2,
		color            = p.button_bg,
		corner_radius    = sati.corners(rad),
	}, id, ctx) {
		for lbl, i in labels {
			is_sel := selected^ == i
			iid := sati.id("adw_ivs", u64(i))
			resp := sati.get_response(iid, ctx)
			if resp.activated && selected^ != i {
				selected^ = i
				changed = true
			}
			bg := is_sel ? p.view_bg : (resp.hovered ? p.button_hover_bg : sati.RGBA{})
			if sati.box({
				width         = sati.fit(min = 68),
				height        = sati.fixed(30),
				alignment     = {.Center, .Center},
				padding       = {left = 14, right = 14},
				color         = bg,
				corner_radius = sati.corners(max(rad - 2, 4)),
			}, iid, ctx) {
				_ = sati.interact({}, {pointer_only = true}, ctx)
				text(lbl, .Caption_Heading, is_sel ? p.window_fg : p.dim_fg, ctx = ctx)
			}
		}
	}
	return changed
}

// --- AdwWrapBox (Libadwaita 1.7 Wrapping Flow Container) ---

@(private)
close_wrap_box_if :: proc(_: f32, _: f32, _: sati.ID, ctx: ^sati.Context, opened: bool) {
	if opened {sati.close_box(ctx)}
}

@(deferred_in_out = close_wrap_box_if)
wrap_box :: proc(
	child_gap: f32 = 8,
	line_gap: f32 = 8,
	id: sati.ID = "adw_wrap_box",
	ctx: ^sati.Context = nil,
) -> bool {
	if !sati.open_box({}, id, ctx) {return false}
	return sati.configure_rich_box({
		width            = sati.grow(),
		height           = sati.fit(),
		layout_direction = .LeftToRight,
		flex_wrap        = true,
		child_gap        = child_gap,
		cross_gap        = line_gap,
	}, ctx)
}
