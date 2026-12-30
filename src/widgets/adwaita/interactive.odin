package adwaita

import "core:fmt"
import "core:math"
import sati "../.."

// ============================================================================
// Libadwaita 1.6 / 1.7 Interactive & Media Widgets
// - AdwCarousel + CarouselIndicatorDots + CarouselIndicatorLines
// - GtkDropDown (standalone dropdown outside combo_row)
// - GtkLinked   (connected button group with merged inner corners)
// - GtkRevealer (animated slide/fade reveal)
// - GtkTooltip  (dark Adwaita pill tooltip on hover)
// - GtkCalendar (Adwaita-styled month/year date picker)
// ============================================================================

// --- AdwCarousel + Indicators ---

@(private = "file")
Carousel_State :: struct {
	drag_offset: f32,
	dragging:    bool,
}

// Interactive swipeable AdwCarousel. Drag with mouse or touch, or switch via indicator dots/lines.
// `draw_page` receives the active page index (0 ..< page_count).
carousel :: proc(
	page_count: int,
	current_page: ^int,
	height: f32 = 160,
	id: sati.ID = "adw_carousel",
	ctx: ^sati.Context = nil,
	draw_page: proc(page_idx: int, ctx: ^sati.Context) = nil,
) -> bool {
	if current_page == nil || page_count <= 0 {return false}
	current_page^ = clamp(current_page^, 0, page_count - 1)
	p := palette(ctx)
	changed := false

	if sati.open_box({}, id, ctx) {
		defer sati.close_box(ctx)
		resp := sati.interact({}, {pointer_only = true, captures_touch_drag = true, touch_drag_axis = .Horizontal}, ctx)
		el := sati.get_element_id({}, ctx)
		st, _ := sati.element_state(Carousel_State, el, ctx)
		bounds, _ := sati.previous_bounds({}, ctx)
		w := max(bounds.width, 160)

		if st != nil {
			if resp.dragging {
				st.dragging = true
				st.drag_offset = resp.pointer_position.x - resp.press_origin.x
			} else if st.dragging {
				st.dragging = false
				threshold := w * 0.22
				if st.drag_offset < -threshold && current_page^ < page_count - 1 {
					current_page^ += 1
					changed = true
				} else if st.drag_offset > threshold && current_page^ > 0 {
					current_page^ -= 1
					changed = true
				}
				st.drag_offset = 0
			}
		}

		target_x := -f32(current_page^) * w + (st != nil && st.dragging ? st.drag_offset : 0)
		anim_x := (st != nil && st.dragging) ? target_x : sati.animate_spring_f32("adw_car_x", target_x, ctx = ctx)

		_ = sati.configure_box({
			width            = sati.grow(),
			height           = sati.fixed(height),
			layout_direction = .LeftToRight,
			color            = p.card_bg,
			corner_radius    = sati.corners(RADIUS_CARD),
			border           = {width = sati.insets(1), color = p.border},
			clip             = {horizontal = true, vertical = true},
		}, ctx)

		if sati.rich_box({
			width            = sati.fixed(w * f32(page_count)),
			height           = sati.fixed(height),
			layout_direction = .LeftToRight,
			transform        = {translate = {anim_x, 0}},
		}, "adw_car_track", ctx) {
			for i in 0 ..< page_count {
				if sati.box({
					width            = sati.fixed(w),
					height           = sati.fixed(height),
					layout_direction = .TopToBottom,
					alignment        = {.Center, .Center},
					padding          = sati.insets(16),
				}, sati.id("adw_car_pg", u64(i)), ctx) {
					if draw_page != nil {draw_page(i, ctx)}
				}
			}
		}
	}
	return changed
}

carousel_indicator_dots :: proc(
	page_count: int,
	current_page: ^int,
	id: sati.ID = "adw_car_dots",
	ctx: ^sati.Context = nil,
) -> bool {
	if current_page == nil || page_count <= 1 {return false}
	p := palette(ctx)
	changed := false
	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(20),
		layout_direction = .LeftToRight,
		alignment        = {.Center, .Center},
		child_gap        = 8,
	}, id, ctx) {
		for i in 0 ..< page_count {
			is_cur := current_page^ == i
			did := sati.id("adw_dot", u64(i))
			if sati.box({
				width         = sati.fixed(is_cur ? 10 : 7),
				height        = sati.fixed(is_cur ? 10 : 7),
				color         = is_cur ? p.accent_bg : with_alpha(p.window_fg, 0.25),
				corner_radius = sati.corners(5),
			}, did, ctx) {
				if sati.interact({}, {pointer_only = true}, ctx).activated {
					current_page^ = i
					changed = true
				}
			}
		}
	}
	return changed
}

carousel_indicator_lines :: proc(
	page_count: int,
	current_page: ^int,
	id: sati.ID = "adw_car_lines",
	ctx: ^sati.Context = nil,
) -> bool {
	if current_page == nil || page_count <= 1 {return false}
	p := palette(ctx)
	changed := false
	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(16),
		layout_direction = .LeftToRight,
		alignment        = {.Center, .Center},
		child_gap        = 6,
	}, id, ctx) {
		for i in 0 ..< page_count {
			is_cur := current_page^ == i
			lid := sati.id("adw_line", u64(i))
			if sati.box({
				width         = sati.fixed(is_cur ? 28 : 16),
				height        = sati.fixed(4),
				color         = is_cur ? p.accent_bg : with_alpha(p.window_fg, 0.22),
				corner_radius = sati.corners(2),
			}, lid, ctx) {
				if sati.interact({}, {pointer_only = true}, ctx).activated {
					current_page^ = i
					changed = true
				}
			}
		}
	}
	return changed
}

// --- GtkDropDown (Standalone Adwaita Dropdown) ---

@(private = "file")
Drop_Down_State :: struct {
	open: bool,
}

drop_down :: proc(
	options: []string,
	selected: ^int,
	width: f32 = 180,
	id: sati.ID = "adw_dropdown",
	ctx: ^sati.Context = nil,
) -> bool {
	if selected == nil || len(options) == 0 {return false}
	selected^ = clamp(selected^, 0, len(options) - 1)
	p := palette(ctx)
	changed := false

	st_open := false
	if sati.open_box({}, id, ctx) {
		defer sati.close_box(ctx)
		resp := sati.interact({}, {}, ctx)
		el := sati.get_element_id({}, ctx)
		st, _ := sati.element_state(Drop_Down_State, el, ctx)
		if st != nil {
			if resp.activated {st.open = !st.open}
			st_open = st.open
		}
		bg := resp.held ? p.button_active_bg : (resp.hovered || st_open ? p.button_hover_bg : p.button_bg)
		_ = sati.configure_box({
			width            = sati.fixed(max(width, 110)),
			height           = sati.fixed(34),
			layout_direction = .LeftToRight,
			alignment        = {.Start, .Center},
			padding          = {left = 12, right = 10},
			child_gap        = 8,
			color            = bg,
			corner_radius    = sati.corners(RADIUS_BUTTON),
			border           = {width = sati.insets(1), color = p.border},
		}, ctx)
		if sati.box({width = sati.grow(), clip = {horizontal = true}}, "adw_dd_l", ctx) {
			text(options[selected^], .Body, p.window_fg, ctx = ctx)
		}
		draw_icon("pan-down-symbolic", 14, p.dim_fg, "adw_dd_ic", ctx)
	}

	if st_open {
		items := make([]Popover_Menu_Item, len(options), context.temp_allocator)
		for opt, i in options {
			items[i] = {label = opt, checked = selected^ == i}
		}
		tmp_open := true
		picked := popover_menu(&tmp_open, id, items, max(width, 160), "adw_dd_pm", ctx)
		if el := sati.get_element_id(id, ctx); el.id != 0 {
			if st, _ := sati.element_state(Drop_Down_State, el, ctx); st != nil {
				if picked >= 0 {
					if selected^ != picked {
						selected^ = picked
						changed = true
					}
					st.open = false
				} else if !tmp_open {
					st.open = false
				}
			}
		}
	}
	return changed
}

// --- GtkLinked (Connected Button Group) ---

linked_buttons :: proc(
	labels: []string,
	id: sati.ID = "adw_linked",
	ctx: ^sati.Context = nil,
) -> int {
	if len(labels) == 0 {return -1}
	p := palette(ctx)
	clicked := -1

	if sati.box({
		width            = sati.fit(),
		height           = sati.fixed(34),
		layout_direction = .LeftToRight,
		corner_radius    = sati.corners(RADIUS_BUTTON),
		border           = {width = sati.insets(1), color = p.border},
		clip             = {horizontal = true, vertical = true},
	}, id, ctx) {
		for lbl, i in labels {
			bid := sati.id("adw_lnk", u64(i))
			resp := sati.get_response(bid, ctx)
			if resp.activated {clicked = i}
			bg := resp.held ? p.button_active_bg : (resp.hovered ? p.button_hover_bg : p.button_bg)
			bw := i > 0 ? sati.Insets{left = 1} : sati.Insets{}
			if sati.box({
				width     = sati.fit(min = 56),
				height    = sati.grow(),
				alignment = {.Center, .Center},
				padding   = {left = 14, right = 14},
				color     = bg,
				border    = {width = bw, color = p.border},
			}, bid, ctx) {
				_ = sati.interact({}, {}, ctx)
				text(lbl, .Caption_Heading, p.window_fg, ctx = ctx)
			}
		}
	}
	return clicked
}

// --- GtkRevealer (Animated Slide/Fade Reveal) ---

@(private)
close_revealer_if :: proc(_: bool, _: sati.ID, ctx: ^sati.Context, opened: bool) {
	if opened {sati.close_box(ctx)}
}

@(deferred_in_out = close_revealer_if)
revealer :: proc(
	revealed: bool,
	id: sati.ID = "adw_revealer",
	ctx: ^sati.Context = nil,
) -> bool {
	t := sati.animate_bool(id, revealed, 180, ctx = ctx)
	if t <= 0.01 {return false}
	if !sati.open_box({}, id, ctx) {return false}
	return sati.configure_rich_box({
		width            = sati.grow(),
		height           = sati.fit(),
		layout_direction = .TopToBottom,
		opacity          = t,
		transform        = {translate = {0, (1 - t) * -8}},
	}, ctx)
}

// --- GtkTooltip (Dark Adwaita Pill Tooltip) ---

tooltip :: proc(
	target_id: sati.ID,
	message: string,
	id: sati.ID = "adw_tooltip",
	ctx: ^sati.Context = nil,
) {
	if len(message) == 0 {return}
	resp := sati.get_response(target_id, ctx)
	if !resp.hovered {return}
	p := palette(ctx)
	if sati.rich_box({
		padding       = {left = 10, right = 10, top = 5, bottom = 5},
		color         = p.toast_bg,
		corner_radius = sati.corners(8),
		shadow        = {sati.Shadow{offset = {0, 2}, blur = 10, color = with_alpha(p.shade, 0.35)}},
		floating      = {
			anchor            = .Element,
			target            = target_id,
			target_alignment  = {.Center, .End},
			self_alignment    = {.Center, .Start},
			offset            = {0, 6},
			z_index           = 500,
			clamp_to_viewport = true,
			flip_on_overflow  = true,
		},
	}, id, ctx) {
		text(message, .Caption, p.toast_fg, ctx = ctx)
	}
}

// --- GtkCalendar (Adwaita Month/Year Date Picker) ---

Calendar_Date :: struct {
	year:  int, // e.g. 2026
	month: int, // 1..12
	day:   int, // 1..31
}

@(private = "file")
cal_days_in_month :: proc(year, month: int) -> int {
	switch month {
	case 2:
		leap := (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
		return leap ? 29 : 28
	case 4, 6, 9, 11: return 30
	case:             return 31
	}
}

// Zeller / Sakamoto weekday (0 = Sunday .. 6 = Saturday).
@(private = "file")
cal_first_weekday :: proc(year, month: int) -> int {
	t := [12]int{0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4}
	y := month < 3 ? year - 1 : year
	return (y + y / 4 - y / 100 + y / 400 + t[clamp(month - 1, 0, 11)] + 1) % 7
}

@(private = "file")
CAL_MONTH_NAMES := [12]string{
	"January", "February", "March", "April", "May", "June",
	"July", "August", "September", "October", "November", "December",
}

calendar :: proc(
	date: ^Calendar_Date,
	id: sati.ID = "adw_calendar",
	ctx: ^sati.Context = nil,
) -> bool {
	if date == nil {return false}
	if date.year < 1900 {date.year = 2026}
	date.month = clamp(date.month, 1, 12)
	max_d := cal_days_in_month(date.year, date.month)
	date.day = clamp(date.day, 1, max_d)
	p := palette(ctx)
	changed := false

	if sati.box({
		width            = sati.fixed(268),
		height           = sati.fit(),
		layout_direction = .TopToBottom,
		padding          = sati.insets(12),
		child_gap        = 8,
		color            = p.card_bg,
		corner_radius    = sati.corners(RADIUS_CARD),
		border           = {width = sati.insets(1), color = p.border},
	}, id, ctx) {
		// Month navigation header.
		if sati.box({
			width            = sati.grow(),
			layout_direction = .LeftToRight,
			alignment        = {.Center, .Center},
		}, "adw_cal_hdr", ctx) {
			if icon_button("go-previous-symbolic", {style = .Flat}, "adw_cal_prev", ctx = ctx) {
				date.month -= 1
				if date.month < 1 {date.month = 12; date.year -= 1}
				date.day = min(date.day, cal_days_in_month(date.year, date.month))
				changed = true
			}
			if sati.box({width = sati.grow(), alignment = {.Center, .Center}}, "adw_cal_m", ctx) {
				text(fmt.tprintf("%s %d", CAL_MONTH_NAMES[date.month - 1], date.year), .Heading, p.card_fg, ctx = ctx)
			}
			if icon_button("go-next-symbolic", {style = .Flat}, "adw_cal_next", ctx = ctx) {
				date.month += 1
				if date.month > 12 {date.month = 1; date.year += 1}
				date.day = min(date.day, cal_days_in_month(date.year, date.month))
				changed = true
			}
		}

		// Weekday headers.
		weekdays := [7]string{"S", "M", "T", "W", "T", "F", "S"}
		if sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 2}, "adw_cal_wd", ctx) {
			for wd, wi in weekdays {
				if sati.box({width = sati.fixed(32), height = sati.fixed(22), alignment = {.Center, .Center}}, sati.id("adw_wd", u64(wi)), ctx) {
					text(wd, .Caption_Heading, p.dim_fg, ctx = ctx)
				}
			}
		}

		// 6-row day grid.
		first_wd := cal_first_weekday(date.year, date.month)
		days := cal_days_in_month(date.year, date.month)
		rows := int(math.ceil(f32(first_wd + days) / 7.0))
		for row in 0 ..< rows {
			if sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 2}, sati.id("adw_cal_r", u64(row)), ctx) {
				for col in 0 ..< 7 {
					d := row * 7 + col - first_wd + 1
					if d < 1 || d > days {
						if sati.box({width = sati.fixed(32), height = sati.fixed(30)}, sati.id("adw_ce", u64(row * 7 + col)), ctx) {}
						continue
					}
					is_sel := date.day == d
					cid := sati.id("adw_cd", u64(d))
					resp := sati.get_response(cid, ctx)
					if resp.activated {
						date.day = d
						changed = true
					}
					bg := is_sel ? p.accent_bg : (resp.hovered ? p.button_hover_bg : sati.RGBA{})
					fg := is_sel ? p.accent_fg : p.card_fg
					if sati.box({
						width         = sati.fixed(32),
						height        = sati.fixed(30),
						alignment     = {.Center, .Center},
						color         = bg,
						corner_radius = sati.corners(15),
					}, cid, ctx) {
						_ = sati.interact({}, {pointer_only = true}, ctx)
						text(fmt.tprintf("%d", d), .Caption_Heading, fg, ctx = ctx)
					}
				}
			}
		}
	}
	return changed
}
