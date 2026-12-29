package main

import "core:fmt"
import sati "../../src"
import m3x "../../src/widgets/material"

SEED_PRESETS :: [?]struct {
	name: string,
	hex:  u32,
}{
	{"M3 Purple", 0x6750A4},
	{"Google Blue", 0x1A73E8},
	{"Teal", 0x006A6A},
	{"Forest", 0x386A20},
	{"Coral", 0xB3261E},
	{"Amber", 0x8B5000},
}

App_State :: struct {
	dark_mode:      bool,
	seed_idx:       int,
	variant_idx:    int,
	density_idx:    int,
	tab_idx:        int,
	sec_tab_idx:    int,
	nav_idx:        int,
	rail_expanded:  bool,
	drawer_open:    bool,
	drawer_sel:     int,
	seg_idx:        int,
	cb_a, cb_b:     bool,
	sw_a, sw_b:     bool,
	radio_idx:      int,
	slider_val:     f32,
	step_val:       f32,
	center_val:     f32,
	vert_val:       f32,
	chip_sel:       [3]bool,
	chip_dismissed: bool,
	dialog_open:    bool,
	fs_dialog_open: bool,
	sheet_open:     bool,
	side_open:      bool,
	search_open:    bool,
	menu_open:      bool,
	rich_tip_open:  bool,
	dropdown_idx:   int,
	show_snackbar:  bool,
	show_docked_tb: bool,
	refreshing:     bool,
	filled_buf:     [dynamic]u8,
	outlined_buf:   [dynamic]u8,
	search_buf:     [dynamic]u8,
	date_in_buf:    [dynamic]u8,
	sel_date:       m3x.Date,
	range_end:      m3x.Date,
	date_range_on:  bool,
	sel_time:       m3x.Time_Of_Day,
	range_lo:       f32,
	range_hi:       f32,
	exp_toggle:     bool,
	exp_group_idx:  int,
	exp_conn_idx:   int,
	fab_menu_open:  bool,
	toolbar_float:  bool,
	status_buf:     [128]u8,
	status_msg:     string,
	font_reg:       sati.Font,
	font_med:       sati.Font,
	initialized:    bool,
}

app: App_State

apply_m3 :: proc(ctx: ^sati.Context) {
	variants := [?]m3x.Scheme_Variant{.Tonal_Spot, .Vibrant, .Neutral, .Fidelity, .Monochrome}
	densities := [?]m3x.Density{.Compact, .Comfortable, .Standard}
	presets := SEED_PRESETS
	m3x.set_theme(m3x.theme_from_seed(
		m3x.hex_rgb(presets[app.seed_idx].hex),
		app.dark_mode ? .Dark : .Light,
		variants[app.variant_idx],
		app.font_reg,
		app.font_med,
		densities[app.density_idx],
	), ctx)
}

main :: proc() {
	app = {
		cb_a       = true,
		sw_a       = true,
		slider_val = 0.65,
		step_val   = 0.40,
		center_val = 0.25,
		vert_val   = 0.70,
		range_lo   = 0.20,
		range_hi   = 0.80,
		chip_sel   = {true, false, true},
		sel_date   = {2026, 12, 28},
		sel_time   = {14, 30},
	}
	append(&app.filled_buf, "Material 3")
	append(&app.outlined_buf, "hello@sati.dev")
	defer {
		delete(app.filled_buf)
		delete(app.outlined_buf)
		delete(app.search_buf)
		delete(app.date_in_buf)
	}
	if sati.open_window(build_ui, "Sati Material Design 3 Showcase", 1160, 820) != .None {
		return
	}
	defer sati.deinit()
	sati.run()
}

build_ui :: proc(ctx: ^sati.Context) {
	if !app.initialized {
		app.initialized = true
		app.font_reg, app.font_med = m3x.load_default_fonts(ctx)
		apply_m3(ctx)
	}
	s := m3x.scheme(ctx)

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = s.surface,
	}, "root", ctx) {
		if m3x.top_app_bar("Material 3 Expressive", {nav_icon = "≡", scrolled = true}, "app_bar", ctx) {
			app.drawer_open = !app.drawer_open
		}

		if sati.box({width = sati.grow(), height = sati.grow()}, "body_row", ctx) {
			_ = m3x.navigation_rail({
				{label = "Expressive", icon = "✦", badge = "4"},
				{label = "Widgets", icon = "◈"},
				{label = "Inputs", icon = "✎", badge = "•"},
				{label = "Pickers", icon = "▦"},
				{label = "Colors", icon = "◐"},
			}, &app.nav_idx, "rail", ctx, app.rail_expanded)

			m3x.divider(vertical = true, id = "rail_div", ctx = ctx)

			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(24),
				child_gap        = 20,
				scroll           = {vertical = true},
				clip             = {vertical = true},
			}, "content", ctx) {
				if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 12}, "theme_card", ctx) {
					if sati.rich_box({width = sati.grow(), child_gap = 10, cross_gap = 8, flex_wrap = true, alignment = {.Start, .Center}}, "theme_top", ctx) {
						m3x.text("Theme & Overlays", .Title_Medium, ctx = ctx)
						if m3x.switch_toggle(&app.dark_mode, {label = "Dark", show_icons = true}, "dark_sw", ctx) {
							apply_m3(ctx)
						}
						if m3x.button(app.rail_expanded ? "Collapse Rail" : "Expand Rail", {variant = .Outlined}, "exp_rail", ctx) {
							app.rail_expanded = !app.rail_expanded
						}
						if m3x.button("Dialog", {variant = .Tonal}, "open_dlg", ctx) {app.dialog_open = true}
						if m3x.button("Full-Screen", {variant = .Tonal}, "open_fs", ctx) {app.fs_dialog_open = true}
						if m3x.button("Bottom Sheet", {variant = .Outlined}, "open_bs", ctx) {app.sheet_open = true}
						if m3x.button("Side Sheet", {variant = .Outlined}, "open_ss", ctx) {app.side_open = true}
						if m3x.button("Search View", {variant = .Outlined}, "open_sv", ctx) {app.search_open = true}
						if sati.box({width = sati.fit(), height = sati.fit()}, "menu_wrap", ctx) {
							if m3x.button("Menu ▾", {variant = .Outlined}, "open_mn", ctx) {app.menu_open = !app.menu_open}
							picked := m3x.menu(&app.menu_open, {
								{label = "Cut", leading_icon = "✂", trailing_text = "Ctrl+X"},
								{label = "Copy", leading_icon = "❐", trailing_text = "Ctrl+C"},
								{label = "Paste", leading_icon = "❏", trailing_text = "Ctrl+V", divider_after = true},
								{label = "Settings", leading_icon = "⚙"},
								{label = "Archived", leading_icon = "▤", disabled = true},
							}, 210, "demo_menu", ctx)
							if picked >= 0 {
								app.status_msg = "Selected menu item"
								app.show_snackbar = true
							}
						}
						if sati.box({width = sati.fit(), height = sati.fit()}, "rtip_wrap", ctx) {
							if m3x.button("Rich Tooltip", {variant = .Text}, "open_rt", ctx) {app.rich_tip_open = !app.rich_tip_open}
							if m3x.rich_tooltip(&app.rich_tip_open, "Keyboard & Touch", "Drag handles on bottom sheets, sliders, carousels, and the analog clock dial work with mouse and touch.", "Got it", "demo_rt", ctx) {
								app.status_msg = "Tooltip action triggered"
								app.show_snackbar = true
							}
						}
						if m3x.button("Snackbar", {variant = .Text}, "open_snk", ctx) {app.show_snackbar = !app.show_snackbar}
					}
					if sati.box({width = sati.grow(), child_gap = 8, alignment = {.Start, .Center}}, "seeds", ctx) {
						presets := SEED_PRESETS
						for p, i in presets {
							if m3x.chip(p.name, {variant = .Filter, selected = app.seed_idx == i}, sati.id("seed", u64(i)), ctx) {
								app.seed_idx = i
								apply_m3(ctx)
							}
						}
					}
					if sati.box({width = sati.grow(), child_gap = 12, alignment = {.Start, .Center}}, "var_row", ctx) {
						if m3x.segmented_button({"Tonal Spot", "Vibrant", "Neutral", "Fidelity", "Mono"}, &app.variant_idx, "var_seg", ctx = ctx) {
							apply_m3(ctx)
						}
						if m3x.segmented_button({"Compact", "Comfy", "Touch"}, &app.density_idx, "den_seg", ctx = ctx) {
							apply_m3(ctx)
						}
					}
				}

				if app.nav_idx == 0 {
					if m3x.card({variant = .Elevated, width = sati.grow(), child_gap = 16}, "exp_btn_card", ctx) {
						m3x.text("Expressive Morphing Buttons (Press & Hold to See Spring Morph)", .Title_Medium, ctx = ctx)
						if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "eb_row", ctx) {
							_ = m3x.expressive_button("XS", {variant = .Tonal, size = .XS}, "eb_xs", ctx)
							_ = m3x.expressive_button("Small", {variant = .Filled, size = .S}, "eb_s", ctx)
							_ = m3x.expressive_button("Medium", {variant = .Filled, size = .M, icon = "✦"}, "eb_m", ctx)
							if m3x.expressive_button(app.exp_toggle ? "Square" : "Round", {
								variant  = .Tonal,
								size     = .M,
								toggle   = true,
								selected = app.exp_toggle,
							}, "eb_tog", ctx) {
								app.exp_toggle = !app.exp_toggle
							}
							_ = m3x.expressive_button("Outlined", {variant = .Outlined, size = .S, shape = .Square}, "eb_sq", ctx)
						}
						m3x.text("Button Groups (Standard Spring-Expand & Connected Morph)", .Title_Small, s.on_surface_variant, ctx = ctx)
						_ = m3x.button_group({"Reply", "Forward", "Archive", "Delete"}, &app.exp_group_idx, "exp_bg", ctx = ctx)
						_ = m3x.connected_button_group({"Day", "Week", "Month", "Year"}, &app.exp_conn_idx, "exp_cg", ctx = ctx)

						m3x.text("Split Button & FAB Menu", .Title_Small, s.on_surface_variant, ctx = ctx)
						if sati.box({child_gap = 20, alignment = {.Start, .Center}}, "split_row", ctx) {
							clicked, mi := m3x.split_button("Publish", {"Schedule Post", "Save as Draft", "Preview"}, .Filled, "➤", "exp_split", ctx = ctx)
							if clicked {
								app.status_msg = "Published immediately"
								app.show_snackbar = true
							} else if mi >= 0 {
								opts := [3]string{"Scheduled post", "Saved as draft", "Opened preview"}
								app.status_msg = opts[mi]
								app.show_snackbar = true
							}
							fm_idx := m3x.fab_menu(&app.fab_menu_open, "+", {
								{icon = "✎", label = "New Note"},
								{icon = "▤", label = "New Task"},
								{icon = "✉", label = "New Message"},
							}, .Tertiary, "exp_fm", ctx)
							if fm_idx >= 0 {
								app.status_msg = "Triggered FAB Menu action"
								app.show_snackbar = true
							}
						}
					}

					if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "exp_prog_card", ctx) {
						m3x.text("Wavy Progress & Shape-Morphing Loading Indicator", .Title_Medium, ctx = ctx)
						m3x.wavy_linear_progress(app.slider_val, id = "exp_wlp", ctx = ctx)
						if sati.box({child_gap = 24, alignment = {.Start, .Center}}, "exp_ind_row", ctx) {
							m3x.wavy_circular_progress(app.slider_val, 52, "exp_wcp", ctx)
							m3x.loading_indicator(48, true, "exp_load_c", ctx)
							m3x.loading_indicator(48, false, "exp_load_u", ctx)
							if m3x.floating_toolbar({style = .Vibrant}, "exp_tb_inline", ctx) {
								_ = m3x.icon_button("✎", {variant = .Standard}, "tb_1", ctx)
								_ = m3x.icon_button("★", {variant = .Standard}, "tb_2", ctx)
								_ = m3x.icon_button("⚙", {variant = .Standard}, "tb_3", ctx)
								if m3x.button(app.toolbar_float ? "Unfloat" : "Float", {variant = .Filled}, "tb_fl", ctx) {
									app.toolbar_float = !app.toolbar_float
								}
								if m3x.button(app.show_docked_tb ? "Hide Dock" : "Docked Bar", {variant = .Tonal}, "tb_dk", ctx) {
									app.show_docked_tb = !app.show_docked_tb
								}
							}
						}
					}

					if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 12}, "exp_car_card", ctx) {
						m3x.text("Multi-Browse Carousel (Drag Horizontally) & Pull-to-Refresh", .Title_Medium, ctx = ctx)
						if m3x.pull_to_refresh(&app.refreshing, "Drag down to refresh", "exp_ptr", ctx) {
							app.status_msg = "Refresh triggered"
							app.show_snackbar = true
						}
						car_idx := m3x.carousel({
							{title = "Hero Card", subtitle = "Drag or click to focus", color = s.primary_container, fg = s.on_primary_container},
							{title = "Secondary", subtitle = "Dynamic width morph", color = s.secondary_container, fg = s.on_secondary_container},
							{title = "Tertiary", subtitle = "Touch + mouse drag", color = s.tertiary_container, fg = s.on_tertiary_container},
							{title = "Surface", subtitle = "Container highest", color = s.surface_container_highest, fg = s.on_surface},
							{title = "Accent", subtitle = "Primary surface", color = s.primary, fg = s.on_primary},
						}, 148, "exp_car", ctx)
						if car_idx >= 0 {
							app.status_msg = fmt.bprintf(app.status_buf[:], "Focused carousel item %d", car_idx + 1)
							app.show_snackbar = true
						}
					}
				} else if app.nav_idx == 1 {
					_ = m3x.tabs({"Buttons & Chips", "Cards & Lists", "Bars & Progress"}, &app.tab_idx, "tabs", ctx)
					_ = m3x.tabs({"Overview", "Specs", "Tokens", "States", "Motion", "Layout"}, &app.sec_tab_idx, "sec_tabs", ctx, secondary = true, scrollable = true)

					if app.tab_idx == 0 {
						if m3x.card({variant = .Elevated, width = sati.grow(), child_gap = 16}, "btn_card", ctx) {
							m3x.text("Buttons, FAB Sizes & Plain Tooltip", .Title_Medium, ctx = ctx)
							if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "btn_row", ctx) {
								_ = m3x.button("Filled", {variant = .Filled}, "b_fill", ctx)
								_ = m3x.button("Tonal", {variant = .Tonal}, "b_tonal", ctx)
								_ = m3x.button("Elevated", {variant = .Elevated}, "b_elev", ctx)
								_ = m3x.button("Outlined", {variant = .Outlined}, "b_out", ctx)
								if sati.box({width = sati.fit(), height = sati.fit()}, "tip_host", ctx) {
									el := sati.get_element_id(ctx = ctx)
									r := sati.interact(el, {pointer_only = true}, ctx)
									_ = m3x.button("Hover for Tooltip", {variant = .Text}, "b_txt", ctx)
									m3x.plain_tooltip(r, "Plain M3 Tooltip", "ptip", ctx)
								}
								_ = m3x.button("Disabled", {variant = .Filled, disabled = true}, "b_dis", ctx)
							}
							if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "fab_row", ctx) {
								_ = m3x.fab("+", {size = .Small, color_role = .Surface}, "fab_s", ctx)
								_ = m3x.fab("+", {size = .Regular, color_role = .Primary}, "fab_r", ctx)
								_ = m3x.fab("✦", {size = .Medium, color_role = .Secondary}, "fab_m", ctx)
								_ = m3x.fab("+", {size = .Large, color_role = .Tertiary}, "fab_l", ctx)
								_ = m3x.fab("✎", {label = "Compose", color_role = .Primary}, "fab_ext", ctx)
								_ = m3x.icon_button("★", {variant = .Filled, toggle = true, selected = true}, "ib_f", ctx)
								_ = m3x.icon_button("♥", {variant = .Tonal, toggle = true, selected = true}, "ib_t", ctx)
								_ = m3x.icon_button("⚙", {variant = .Outlined}, "ib_o", ctx)
							}
							_ = m3x.segmented_button({"Day", "Week", "Month", "Year"}, &app.seg_idx, "seg_demo", ctx = ctx)
							if sati.box({child_gap = 8, alignment = {.Start, .Center}}, "chips_row", ctx) {
								chip_labels := [3]string{"Filter A", "Filter B", "Filter C"}
								for lbl, i in chip_labels {
									if m3x.chip(lbl, {variant = .Filter, selected = app.chip_sel[i]}, sati.id("fc", u64(i)), ctx) {
										app.chip_sel[i] = !app.chip_sel[i]
									}
								}
								if !app.chip_dismissed {
									_ = m3x.chip("Alex Rivera", {variant = .Input, avatar = "AR", closable = true, dismissed = &app.chip_dismissed}, "ic_av", ctx)
								} else if m3x.chip("Restore Chip", {variant = .Suggestion, icon = "↺"}, "ic_rst", ctx) {
									app.chip_dismissed = false
								}
							}
						}
					} else if app.tab_idx == 1 {
						if sati.box({width = sati.grow(), child_gap = 16}, "cards_row", ctx) {
							if m3x.card({variant = .Elevated, width = sati.grow(), clickable = true}, "c_elev", ctx) {
								m3x.text("Elevated Card", .Title_Medium, ctx = ctx)
								m3x.text("Surface Container Low + Level 1 shadow.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
							}
							if m3x.card({variant = .Filled, width = sati.grow(), clickable = true}, "c_fill", ctx) {
								m3x.text("Filled Card", .Title_Medium, ctx = ctx)
								m3x.text("Surface Container Highest with zero border.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
							}
							if m3x.card({variant = .Outlined, width = sati.grow(), clickable = true}, "c_out", ctx) {
								m3x.text("Outlined Card", .Title_Medium, ctx = ctx)
								m3x.text("Surface fill with 1dp Outline Variant border.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
							}
						}
						if m3x.card({variant = .Outlined, width = sati.grow(), padding = {}, child_gap = 0}, "list_card", ctx) {
							_ = m3x.list_item("Inbox", {leading_icon = "✉", supporting_text = "3 unread messages", trailing_text = "12:40"}, "li_1", ctx)
							m3x.divider(inset_left = 56, id = "ld1", ctx = ctx)
							_ = m3x.list_item("Starred", {leading_icon = "★", supporting_text = "Important notes & specs", selected = true, trailing_text = "14"}, "li_2", ctx)
							m3x.divider(inset_left = 56, id = "ld2", ctx = ctx)
							_ = m3x.list_item("Archived", {leading_icon = "▤", trailing_text = "204"}, "li_3", ctx)
						}
					} else {
						if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "prog_card", ctx) {
							m3x.text("Progress Indicators, Badges & App Bars", .Title_Medium, ctx = ctx)
							m3x.linear_progress(app.slider_val, id = "lp_det", ctx = ctx)
							m3x.linear_progress(indeterminate = true, id = "lp_ind", ctx = ctx)
							if sati.box({child_gap = 20, alignment = {.Start, .Center}}, "cp_row", ctx) {
								m3x.circular_progress(app.slider_val, id = "cp_det", ctx = ctx)
								m3x.circular_progress(indeterminate = true, id = "cp_ind", ctx = ctx)
								m3x.badge("", "bdg_dot", ctx)
								m3x.badge("9", "bdg_9", ctx)
								m3x.badge("99+", "bdg_99", ctx)
							}
							_ = m3x.top_app_bar("Medium Top App Bar", {nav_icon = "←", scrolled = true, style = .Medium}, "med_bar", ctx)
							_, _ = m3x.bottom_app_bar({"✓", "✎", "⌕", "⚙"}, "+", "demo_bab", ctx)
						}
					}
				} else if app.nav_idx == 2 {
					if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "inputs_card", ctx) {
						m3x.text("Search Bar, Text Fields, Exposed Dropdown & Sliders", .Title_Medium, ctx = ctx)
						_ = m3x.search_bar(&app.search_buf, "Search Material 3 components…", id = "m3_sb", ctx = ctx)
						if sati.box({width = sati.grow(), child_gap = 16}, "tf_row", ctx) {
							_ = m3x.text_field(&app.filled_buf, {
								variant         = .Filled,
								label           = "Project Name",
								supporting_text = "Filled M3 text field",
							}, "tf_filled", ctx)
							_ = m3x.text_field(&app.outlined_buf, {
								variant         = .Outlined,
								label           = "Email Address",
								supporting_text = "Outlined M3 text field",
								surface_color   = s.surface,
								max_bytes       = 64,
							}, "tf_outlined", ctx)
						}
						if sati.box({width = sati.grow(), child_gap = 16, alignment = {.Start, .Center}}, "dd_row", ctx) {
							_ = m3x.exposed_dropdown_menu("Country (Outlined)", {"United States", "Canada", "Japan", "Germany", "Brazil"}, &app.dropdown_idx, true, sati.fixed(240), s.surface, false, "dd_out", ctx)
							_ = m3x.exposed_dropdown_menu("Country (Filled)", {"United States", "Canada", "Japan", "Germany", "Brazil"}, &app.dropdown_idx, false, sati.fixed(240), s.surface, false, "dd_fil", ctx)
						}
						if sati.box({child_gap = 24, alignment = {.Start, .Center}}, "sel_row", ctx) {
							_ = m3x.checkbox(&app.cb_a, {label = "Checked"}, "cb_a", ctx)
							_ = m3x.checkbox(&app.cb_b, {label = "Unchecked"}, "cb_b", ctx)
							_ = m3x.switch_toggle(&app.sw_a, {label = "Enabled", show_icons = true}, "sw_a", ctx)
							_ = m3x.switch_toggle(&app.sw_b, {label = "Disabled", disabled = true}, "sw_b", ctx)
						}
						if sati.box({child_gap = 16, alignment = {.Start, .Center}}, "rad_row", ctx) {
							if m3x.radio_button(app.radio_idx == 0, "Compact", id = "r0", ctx = ctx) {app.radio_idx = 0}
							if m3x.radio_button(app.radio_idx == 1, "Comfortable", id = "r1", ctx = ctx) {app.radio_idx = 1}
							if m3x.radio_button(app.radio_idx == 2, "Spacious", id = "r2", ctx = ctx) {app.radio_idx = 2}
						}
						if sati.box({width = sati.grow(), child_gap = 28, alignment = {.Start, .Start}}, "sl_wrap", ctx) {
							if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 4}, "sl_col", ctx) {
								m3x.text(fmt.tprintf("Continuous Slider: %.0f%%", app.slider_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
								_ = m3x.slider(&app.slider_val, {min_value = 0, max_value = 1, width = sati.fixed(320)}, "sl_cont", ctx)
								m3x.text(fmt.tprintf("Discrete Slider (5 steps): %.0f%%", app.step_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
								_ = m3x.slider(&app.step_val, {min_value = 0, max_value = 1, steps = 5, width = sati.fixed(320)}, "sl_disc", ctx)
								m3x.text(fmt.tprintf("Centered Slider: %+.0f", app.center_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
								_ = m3x.slider(&app.center_val, {min_value = -1, max_value = 1, centered = true, width = sati.fixed(320)}, "sl_cen", ctx)
								m3x.text(fmt.tprintf("Range Slider: %.0f%% – %.0f%%", app.range_lo * 100, app.range_hi * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
								_ = m3x.range_slider(&app.range_lo, &app.range_hi, 0, 1, sati.fixed(320), id = "sl_rng", ctx = ctx)
							}
							if sati.box({layout_direction = .TopToBottom, child_gap = 6, alignment = {.Center, .Start}}, "vsl_col", ctx) {
								m3x.text(fmt.tprintf("Vertical %.0f%%", app.vert_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
								_ = m3x.slider(&app.vert_val, {min_value = 0, max_value = 1, vertical = true, height = sati.fixed(180)}, "sl_vert", ctx)
							}
						}
					}
				} else if app.nav_idx == 3 {
					if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "pick_card", ctx) {
						if sati.box({width = sati.grow(), child_gap = 16, alignment = {.Start, .Center}}, "pick_hdr", ctx) {
							m3x.text("Date Picker & Analog Time Picker", .Title_Medium, ctx = ctx)
							_ = m3x.switch_toggle(&app.date_range_on, {label = "Date Range Mode"}, "dr_sw", ctx)
						}
						if sati.rich_box({width = sati.grow(), child_gap = 24, cross_gap = 20, flex_wrap = true, alignment = {.Start, .Start}}, "pick_row", ctx) {
							_ = m3x.date_picker(&app.sel_date, app.date_range_on ? &app.range_end : nil, {2026, 12, 28}, &app.date_in_buf, "demo_dp", ctx)
							_ = m3x.time_picker(&app.sel_time, "demo_tp", ctx)
						}
					}
				} else {
					if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 12}, "colors_card", ctx) {
						m3x.text("Generated M3 Color Roles", .Title_Medium, ctx = ctx)
						swatches := [?]struct {
							name: string,
							bg:   sati.RGBA,
							fg:   sati.RGBA,
						}{
							{"Primary", s.primary, s.on_primary},
							{"Primary Container", s.primary_container, s.on_primary_container},
							{"Secondary", s.secondary, s.on_secondary},
							{"Secondary Container", s.secondary_container, s.on_secondary_container},
							{"Tertiary", s.tertiary, s.on_tertiary},
							{"Tertiary Container", s.tertiary_container, s.on_tertiary_container},
							{"Error", s.error, s.on_error},
							{"Surface Container High", s.surface_container_high, s.on_surface},
						}
						if sati.rich_box({
							width     = sati.grow(),
							child_gap = 12,
							cross_gap = 12,
							flex_wrap = true,
						}, "swatch_grid", ctx) {
							for sw, i in swatches {
								if sati.box({
									width         = sati.fixed(200),
									height        = sati.fixed(64),
									padding       = sati.insets(12),
									alignment     = {.Start, .End},
									color         = sw.bg,
									corner_radius = m3x.shape_corners(.Medium),
								}, sati.id("sw", u64(i)), ctx) {
									m3x.text(sw.name, .Label_Large, sw.fg, ctx = ctx)
								}
							}
						}
					}
				}
			}
		}

		if app.show_docked_tb {
			if m3x.docked_toolbar(true, "demo_docked", ctx) {
				_ = m3x.icon_button("◀", {variant = .Standard}, "dt_1", ctx)
				_ = m3x.icon_button("▶", {variant = .Standard}, "dt_2", ctx)
				_ = m3x.icon_button("★", {variant = .Standard}, "dt_3", ctx)
				_ = m3x.icon_button("⚙", {variant = .Standard}, "dt_4", ctx)
				if m3x.button("Done", {variant = .Filled}, "dt_done", ctx) {app.show_docked_tb = false}
			}
		}

		if m3x.navigation_drawer(&app.drawer_open, {
			{section_title = "Mail"},
			{label = "Inbox", icon = "✉", badge = "24"},
			{label = "Outbox", icon = "➤"},
			{label = "Favorites", icon = "★", badge = "3"},
			{section_title = "Labels", divider_above = true},
			{label = "Work", icon = "◈"},
			{label = "Personal", icon = "◐"},
		}, &app.drawer_sel, "Material 3 Drawer", true, "demo_drawer", ctx) {
			app.status_msg = "Switched drawer destination"
			app.show_snackbar = true
		}

		if m3x.search_view(&app.search_open, &app.search_buf, {
			"Bottom Sheet drag handle",
			"Analog Time Picker",
			"Exposed Dropdown Menu",
			"Multi-Browse Carousel",
			"Navigation Drawer",
		}, "Search components…", "demo_sv", ctx) >= 0 {
			app.status_msg = "Selected search suggestion"
			app.show_snackbar = true
		}

		fs_saved := false
		if m3x.fullscreen_dialog(&app.fs_dialog_open, "Create Event", "Save", &fs_saved, "demo_fs", ctx) {
			_ = m3x.text_field(&app.filled_buf, {variant = .Outlined, label = "Event Title", surface_color = s.surface, width = sati.grow(max = 520)}, "fs_t", ctx)
			_ = m3x.date_picker(&app.sel_date, nil, {2026, 12, 28}, &app.date_in_buf, "fs_dp", ctx)
		}
		if fs_saved {
			app.status_msg = "Event saved"
			app.show_snackbar = true
		}

		if m3x.bottom_sheet(&app.sheet_open, "Material 3 Bottom Sheet", "demo_bs", ctx) {
			m3x.text("Drag the handle up to expand or down to dismiss. Press Escape or click outside to close.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
			if m3x.button("Done", {variant = .Filled}, "bs_done", ctx) {app.sheet_open = false}
		}

		if m3x.side_sheet(&app.side_open, "Inspector", "demo_ss", ctx) {
			m3x.text("Modal right-aligned M3 Side Sheet (360dp) with Escape & scrim dismissal.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
			_ = m3x.range_slider(&app.range_lo, &app.range_hi, 0, 1, sati.grow(), id = "ss_rng", ctx = ctx)
		}

		if m3x.dialog(&app.dialog_open, {title = "Material 3 Dialog", dismiss_on_scrim = true}, "demo_dlg", ctx) {
			m3x.text("This dialog uses Sati's viewport-anchored floating scrim, surface_container_high, Extra_Large (28dp) corners, and Level 3 dual shadows.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
			if sati.box({width = sati.grow(), child_gap = 8, alignment = {.End, .Center}}, "dlg_acts", ctx) {
				if m3x.button("Cancel", {variant = .Text}, "dlg_cancel", ctx) {app.dialog_open = false}
				if m3x.button("Confirm", {variant = .Filled}, "dlg_ok", ctx) {app.dialog_open = false}
			}
		}

		if app.toolbar_float {
			if m3x.floating_toolbar({style = .Standard, floating = true}, "exp_tb_float", ctx) {
				_ = m3x.icon_button("◀", {variant = .Standard}, "ftb_1", ctx)
				_ = m3x.icon_button("▶", {variant = .Standard}, "ftb_2", ctx)
				_ = m3x.icon_button("★", {variant = .Standard}, "ftb_3", ctx)
				if m3x.button("Close", {variant = .Tonal}, "ftb_close", ctx) {
					app.toolbar_float = false
				}
			}
		}

		if app.show_snackbar {
			msg := len(app.status_msg) > 0 ? app.status_msg : "Theme updated with Material 3 HCT palette"
			if m3x.snackbar(msg, "Dismiss", "demo_snk", ctx) {
				app.show_snackbar = false
			}
		}
	}
}
