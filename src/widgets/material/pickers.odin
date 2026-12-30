package material

import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import sati "../.."

Date :: struct {
	year:  int,
	month: int, // 1..12
	day:   int, // 1..31
}

Time_Of_Day :: struct {
	hour:   int, // 0..23
	minute: int, // 0..59
}

@(private)
is_leap_year :: proc(y: int) -> bool {
	return (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0)
}

@(private)
days_in_month :: proc(y, m: int) -> int {
	switch m {
	case 1, 3, 5, 7, 8, 10, 12: return 31
	case 4, 6, 9, 11:           return 30
	case 2:                     return is_leap_year(y) ? 29 : 28
	}
	return 30
}

// Sakamoto's algorithm: 0 = Sunday .. 6 = Saturday.
@(private)
day_of_week :: proc(y, m, d: int) -> int {
	t := [12]int{0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4}
	yy := m < 3 ? y - 1 : y
	return (yy + yy / 4 - yy / 100 + yy / 400 + t[clamp(m - 1, 0, 11)] + d) % 7
}

@(private)
date_cmp :: proc(a, b: Date) -> int {
	if a.year != b.year {return a.year < b.year ? -1 : 1}
	if a.month != b.month {return a.month < b.month ? -1 : 1}
	if a.day != b.day {return a.day < b.day ? -1 : 1}
	return 0
}

@(private)
MONTH_NAMES := [12]string{
	"January", "February", "March", "April", "May", "June",
	"July", "August", "September", "October", "November", "December",
}

@(private)
WEEKDAY_INITIALS := [7]string{"S", "M", "T", "W", "T", "F", "S"}

@(private)
Date_Picker_State :: struct {
	view_year:  int,
	view_month: int,
	input_mode: bool,
	inited:     bool,
}

// Inline M3 Date Picker (calendar grid + month navigation + optional date range + text entry toggle).
// Pass range_end != nil to enable M3 Date Range Picker selection.
// Pass input_buf != nil to enable inline YYYY-MM-DD text field entry when toggled to keyboard mode.
date_picker :: proc(
	selected: ^Date,
	range_end: ^Date = nil,
	today: Date = {2026, 12, 28},
	input_buf: ^[dynamic]u8 = nil,
	id: sati.ID = "m3_date_picker",
	ctx: ^sati.Context = nil,
) -> bool {
	if selected == nil {return false}
	s := scheme(ctx)
	changed := false

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(328),
		height           = sati.fit(),
		padding          = {left = 16, right = 16, top = 14, bottom = 14},
		child_gap        = 10,
		color            = s.surface_container_high,
		corner_radius    = shape_corners(.Extra_Large),
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Date_Picker_State, el, ctx)
		if st != nil && !st.inited {
			st.view_year = selected.year > 0 ? selected.year : today.year
			st.view_month = selected.month >= 1 && selected.month <= 12 ? selected.month : today.month
			st.inited = true
		}
		vy := st != nil ? st.view_year : today.year
		vm := st != nil ? st.view_month : today.month

		// Header: selected date summary + keyboard/calendar mode toggle.
		if sati.box({width = sati.grow(), alignment = {.Start, .Center}, child_gap = 8}, "hdr", ctx) {
			if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "h_txt", ctx) {
				text(range_end != nil ? "Select date range" : "Select date", .Label_Medium, s.on_surface_variant, ctx = ctx)
				if range_end != nil && range_end.year > 0 {
					text(fmt.tprintf("%s %d – %s %d", MONTH_NAMES[clamp(selected.month - 1, 0, 11)][:3], selected.day, MONTH_NAMES[clamp(range_end.month - 1, 0, 11)][:3], range_end.day), .Title_Large, s.on_surface, ctx = ctx)
				} else {
					text(fmt.tprintf("%s %d, %d", MONTH_NAMES[clamp(selected.month - 1, 0, 11)][:3], selected.day, selected.year), .Title_Large, s.on_surface, ctx = ctx)
				}
			}
			if icon_button(st != nil && st.input_mode ? "▦" : "✎", {variant = .Standard}, "mode_btn", ctx) {
				if st != nil {
					st.input_mode = !st.input_mode
					if st.input_mode && input_buf != nil {
						clear(input_buf)
						append(input_buf, fmt.tprintf("%04d-%02d-%02d", selected.year, selected.month, selected.day))
					}
					sati.request_frame(ctx)
				}
			}
		}

		divider(id = "h_div", ctx = ctx)

		if st != nil && st.input_mode {
			// Keyboard text entry mode (YYYY-MM-DD) when caller provides input_buf, plus quick steppers.
			if input_buf != nil {
				res := text_field(input_buf, {
					variant         = .Outlined,
					label           = "Date (YYYY-MM-DD)",
					supporting_text = "Type date in ISO format",
					surface_color   = s.surface_container_high,
					width           = sati.grow(),
					max_bytes       = 10,
				}, "date_in", ctx)
				if res.submitted || res.changed {
					parts := strings.split(string(input_buf^[:]), "-", context.temp_allocator)
					if len(parts) == 3 {
						py, ok_y := strconv.parse_int(parts[0])
						pm, ok_m := strconv.parse_int(parts[1])
						pd, ok_d := strconv.parse_int(parts[2])
						if ok_y && ok_m && ok_d && py >= 1900 && py <= 2200 && pm >= 1 && pm <= 12 && pd >= 1 && pd <= days_in_month(py, pm) {
							selected^ = {py, pm, pd}
							st.view_year = py
							st.view_month = pm
							changed = true
						}
					}
				}
			}
			if sati.box({child_gap = 8, alignment = {.Center, .Center}}, "d_step", ctx) {
				if button("-1d", {variant = .Tonal}, "dm", ctx) {
					selected.day -= 1
					if selected.day < 1 {
						selected.month -= 1
						if selected.month < 1 {selected.month = 12; selected.year -= 1}
						selected.day = days_in_month(selected.year, selected.month)
					}
					st.view_year, st.view_month = selected.year, selected.month
					changed = true
				}
				if button("Today", {variant = .Outlined}, "dt", ctx) {
					selected^ = today
					st.view_year, st.view_month = today.year, today.month
					changed = true
				}
				if button("+1d", {variant = .Tonal}, "dp", ctx) {
					selected.day += 1
					if selected.day > days_in_month(selected.year, selected.month) {
						selected.day = 1
						selected.month += 1
						if selected.month > 12 {selected.month = 1; selected.year += 1}
					}
					st.view_year, st.view_month = selected.year, selected.month
					changed = true
				}
			}
		} else {
			// Month navigation row.
			if sati.box({width = sati.grow(), alignment = {.Start, .Center}}, "nav", ctx) {
				if sati.box({width = sati.grow()}, "m_lbl", ctx) {
					text(fmt.tprintf("%s %d", MONTH_NAMES[clamp(vm - 1, 0, 11)], vy), .Title_Small, s.on_surface, ctx = ctx)
				}
				if icon_button("‹", {variant = .Standard}, "prev_m", ctx) && st != nil {
					st.view_month -= 1
					if st.view_month < 1 {
						st.view_month = 12
						st.view_year -= 1
					}
					sati.request_frame(ctx)
				}
				if icon_button("›", {variant = .Standard}, "next_m", ctx) && st != nil {
					st.view_month += 1
					if st.view_month > 12 {
						st.view_month = 1
						st.view_year += 1
					}
					sati.request_frame(ctx)
				}
			}

			// Weekday header row.
			if sati.box({width = sati.grow()}, "wk", ctx) {
				for wd, wi in WEEKDAY_INITIALS {
					if sati.box({width = sati.grow(), height = sati.fixed(32), alignment = {.Center, .Center}}, sati.id("w", u64(wi)), ctx) {
						text(wd, .Body_Small, s.on_surface_variant, ctx = ctx)
					}
				}
			}

			// Calendar 6x7 day grid.
			first_dow := day_of_week(vy, vm, 1)
			dim := days_in_month(vy, vm)
			for week in 0 ..< 6 {
				if week * 7 - first_dow >= dim {break}
				if sati.box({width = sati.grow()}, sati.id("wk_r", u64(week)), ctx) {
					for col in 0 ..< 7 {
						day_num := week * 7 + col - first_dow + 1
						cell_id := sati.id("d", u64(week * 7 + col))
						if day_num < 1 || day_num > dim {
							if sati.box({width = sati.grow(), height = sati.fixed(38)}, cell_id, ctx) {}
							continue
						}
						cur := Date{vy, vm, day_num}
						is_start := date_cmp(cur, selected^) == 0
						is_end := range_end != nil && range_end.year > 0 && date_cmp(cur, range_end^) == 0
						in_range := range_end != nil && range_end.year > 0 && date_cmp(cur, selected^) > 0 && date_cmp(cur, range_end^) < 0
						is_today := date_cmp(cur, today) == 0

						cell_bg: sati.Color = in_range ? sati.Color(s.secondary_container) : nil
						if sati.box({
							width     = sati.grow(),
							height    = sati.fixed(38),
							alignment = {.Center, .Center},
							color     = cell_bg,
						}, cell_id, ctx) {
							btn_id := sati.ID("b")
							prev := sati.get_element_id(btn_id, ctx)
							r := prev.id != 0 ? sati.interact(prev, {}, ctx) : sati.Response{}
							is_sel := is_start || is_end
							bg: sati.Color
							fg := s.on_surface
							bd: sati.Border
							if is_sel {
								bg = s.primary
								fg = s.on_primary
							} else if in_range {
								fg = s.on_secondary_container
							} else if r.held || r.captured {
								bg = with_alpha(s.on_surface, STATE_PRESS_ALPHA)
							} else if r.hovered {
								bg = with_alpha(s.on_surface, STATE_HOVER_ALPHA)
							}
							if is_today && !is_sel {
								bd = {width = sati.insets(1), color = s.primary}
								fg = s.primary
							}
							if sati.box({
								width         = sati.fixed(36),
								height        = sati.fixed(36),
								alignment     = {.Center, .Center},
								color         = bg,
								corner_radius = shape_corners(.Full),
								border        = bd,
							}, btn_id, ctx) {
								b_el := sati.get_element_id(ctx = ctx)
								b_r := sati.interact(b_el, {}, ctx)
								if b_r.hovered || b_r.held {sati.set_cursor(.Pointer, ctx)}
								if b_r.activated {
									if range_end != nil {
										if range_end.year == 0 && date_cmp(cur, selected^) >= 0 {
											range_end^ = cur
										} else {
											selected^ = cur
											range_end^ = {}
										}
									} else {
										selected^ = cur
									}
									changed = true
									sati.request_frame(ctx)
								}
								text(fmt.tprintf("%d", day_num), .Body_Medium, fg, ctx = ctx)
							}
						}
					}
				}
			}
		}
	}
	return changed
}

@(private)
Time_Picker_State :: struct {
	selecting_minutes: bool,
	input_mode:        bool,
	dragging:          bool,
}

// Inline M3 Time Picker with interactive circular analog clock dial (click & drag on mouse/touch),
// Hour/Minute selector tiles, AM/PM toggle, and keyboard input mode.
time_picker :: proc(
	value: ^Time_Of_Day,
	id: sati.ID = "m3_time_picker",
	ctx: ^sati.Context = nil,
) -> bool {
	if value == nil {return false}
	s := scheme(ctx)
	changed := false

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.fixed(328),
		height           = sati.fit(),
		padding          = sati.insets(20),
		child_gap        = 16,
		alignment        = {.Center, .Start},
		color            = s.surface_container_high,
		corner_radius    = shape_corners(.Extra_Large),
	}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Time_Picker_State, el, ctx)
		sel_min := st != nil && st.selecting_minutes
		is_pm := value.hour >= 12
		disp_h := value.hour % 12
		if disp_h == 0 {disp_h = 12}

		if sati.box({width = sati.grow(), alignment = {.Start, .Center}}, "hdr", ctx) {
			if sati.box({width = sati.grow()}, "t", ctx) {
				text("Select time", .Label_Medium, s.on_surface_variant, ctx = ctx)
			}
			if icon_button(st != nil && st.input_mode ? "◔" : "✎", {variant = .Standard}, "mode", ctx) && st != nil {
				st.input_mode = !st.input_mode
				sati.request_frame(ctx)
			}
		}

		// Digital readout tiles: [HH] : [MM]  [AM/PM]
		if sati.box({child_gap = 8, alignment = {.Center, .Center}}, "readout", ctx) {
			h_bg := !sel_min ? s.primary_container : s.surface_container_highest
			h_fg := !sel_min ? s.on_primary_container : s.on_surface
			if sati.box({
				width         = sati.fixed(82),
				height        = sati.fixed(64),
				alignment     = {.Center, .Center},
				color         = h_bg,
				corner_radius = shape_corners(.Small),
			}, "h_tile", ctx) {
				if sati.interact(sati.get_element_id(ctx = ctx), {}, ctx).activated && st != nil {
					st.selecting_minutes = false
					sati.request_frame(ctx)
				}
				text(fmt.tprintf("%02d", disp_h), .Display_Small, h_fg, ctx = ctx)
			}
			text(":", .Display_Small, s.on_surface, ctx = ctx)
			m_bg := sel_min ? s.primary_container : s.surface_container_highest
			m_fg := sel_min ? s.on_primary_container : s.on_surface
			if sati.box({
				width         = sati.fixed(82),
				height        = sati.fixed(64),
				alignment     = {.Center, .Center},
				color         = m_bg,
				corner_radius = shape_corners(.Small),
			}, "m_tile", ctx) {
				if sati.interact(sati.get_element_id(ctx = ctx), {}, ctx).activated && st != nil {
					st.selecting_minutes = true
					sati.request_frame(ctx)
				}
				text(fmt.tprintf("%02d", value.minute), .Display_Small, m_fg, ctx = ctx)
			}
			// Vertical AM / PM toggle.
			outer_r := shape_corners(.Small)
			inner_r := max(outer_r.top_left - 1, f32(0))
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.fixed(52),
				height           = sati.fixed(64),
				padding          = sati.insets(1),
				corner_radius    = outer_r,
				border           = {width = sati.insets(1), color = s.outline},
				clip             = {horizontal = true, vertical = true},
			}, "ampm", ctx) {
				if sati.box({
					width         = sati.grow(),
					height        = sati.grow(),
					alignment     = {.Center, .Center},
					color         = !is_pm ? sati.Color(s.tertiary_container) : nil,
					corner_radius = {top_left = inner_r, top_right = inner_r},
				}, "am", ctx) {
					if sati.interact(sati.get_element_id(ctx = ctx), {}, ctx).activated && is_pm {
						value.hour = (value.hour - 12 + 24) % 24
						changed = true
						sati.request_frame(ctx)
					}
					text("AM", .Label_Large, !is_pm ? s.on_tertiary_container : s.on_surface_variant, ctx = ctx)
				}
				divider(id = "ap_d", ctx = ctx)
				if sati.box({
					width         = sati.grow(),
					height        = sati.grow(),
					alignment     = {.Center, .Center},
					color         = is_pm ? sati.Color(s.tertiary_container) : nil,
					corner_radius = {bottom_left = inner_r, bottom_right = inner_r},
				}, "pm", ctx) {
					if sati.interact(sati.get_element_id(ctx = ctx), {}, ctx).activated && !is_pm {
						value.hour = (value.hour + 12) % 24
						changed = true
						sati.request_frame(ctx)
					}
					text("PM", .Label_Large, is_pm ? s.on_tertiary_container : s.on_surface_variant, ctx = ctx)
				}
			}
		}

		if st != nil && st.input_mode {
			// Keyboard step buttons for precise entry.
			if sati.box({child_gap = 12, alignment = {.Center, .Center}}, "kbd_row", ctx) {
				if button("-1h", {variant = .Tonal}, "hm", ctx) {
					value.hour = (value.hour + 23) % 24; changed = true
				}
				if button("+1h", {variant = .Tonal}, "hp", ctx) {
					value.hour = (value.hour + 1) % 24; changed = true
				}
				if button("-5m", {variant = .Outlined}, "mm", ctx) {
					value.minute = (value.minute + 55) % 60; changed = true
				}
				if button("+5m", {variant = .Outlined}, "mp", ctx) {
					value.minute = (value.minute + 5) % 60; changed = true
				}
			}
		} else {
			// Interactive 240x240 circular analog clock dial (click & drag on mouse and touch).
			DIAL :: f32(236)
			R :: DIAL * 0.5
			NUM_R :: R - 28
			if sati.box({
				width         = sati.fixed(DIAL),
				height        = sati.fixed(DIAL),
				color         = s.surface_container_highest,
				corner_radius = shape_corners(.Full),
			}, "dial", ctx) {
				dial_el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(dial_el, {pointer_only = true}, ctx)
				if resp.hovered || resp.captured || resp.dragging {
					sati.set_cursor(.Pointer, ctx)
				}
				if b, ok := sati.previous_bounds(dial_el, ctx); ok && (resp.pressed || resp.captured || resp.dragging) {
					dx := resp.pointer_position.x - (b.x + R)
					dy := resp.pointer_position.y - (b.y + R)
					if dx * dx + dy * dy > 16 {
						// Angle clockwise from 12 o'clock (0..2*PI).
						ang := math.atan2_f32(dx, -dy)
						if ang < 0 {ang += math.TAU}
						if sel_min {
							next_m := int(math.round(ang / math.TAU * 60)) % 60
							if next_m != value.minute {
								value.minute = next_m
								changed = true
								sati.request_frame(ctx)
							}
						} else {
							h12 := int(math.round(ang / math.TAU * 12)) % 12
							next_h := is_pm ? (h12 == 0 ? 12 : h12 + 12) : h12
							if next_h != value.hour {
								value.hour = next_h
								changed = true
								sati.request_frame(ctx)
							}
						}
					}
					if resp.released && !sel_min && st != nil {
						st.selecting_minutes = true
						sati.request_frame(ctx)
					}
				}

				// Clock hand + center dot + selected number circle.
				cur_angle := sel_min ? (f32(value.minute) / 60 * math.TAU) : (f32(disp_h % 12) / 12 * math.TAU)
				tip_x := R + math.sin_f32(cur_angle) * NUM_R
				tip_y := R - math.cos_f32(cur_angle) * NUM_R
				sati.draw_line({R, R}, {tip_x, tip_y}, s.primary, 2, ctx = ctx)
				sati.draw_circle({R, R}, 4, s.primary, layer = .Foreground, ctx = ctx)
				sati.draw_circle({tip_x, tip_y}, 20, s.primary, layer = .Foreground, ctx = ctx)

				// 12 dial labels positioned around the circle.
				for i in 0 ..< 12 {
					ang := f32(i) / 12 * math.TAU
					lx := R + math.sin_f32(ang) * NUM_R
					ly := R - math.cos_f32(ang) * NUM_R
					num_val := sel_min ? (i * 5) : (i == 0 ? 12 : i)
					is_active := sel_min ? (value.minute == num_val) : (disp_h == num_val)
					lbl := sel_min ? fmt.tprintf("%02d", num_val) : fmt.tprintf("%d", num_val)
					if sati.rich_box({
						width     = sati.fixed(36),
						height    = sati.fixed(36),
						alignment = {.Center, .Center},
						floating = {
							anchor           = .Parent,
							target_alignment = {.Start, .Start},
							self_alignment   = {.Center, .Center},
							offset           = {lx, ly},
						},
					}, sati.id("dn", u64(i)), ctx) {
						text(lbl, .Body_Medium, is_active ? s.on_primary : s.on_surface, ctx = ctx)
					}
				}
			}
		}
	}
	return changed
}
