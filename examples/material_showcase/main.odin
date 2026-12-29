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
	dark_mode:     bool,
	seed_idx:      int,
	variant_idx:   int,
	density_idx:   int,
	tab_idx:       int,
	nav_idx:       int,
	seg_idx:       int,
	cb_a, cb_b:    bool,
	sw_a, sw_b:    bool,
	radio_idx:     int,
	slider_val:    f32,
	step_val:      f32,
	chip_sel:      [3]bool,
	dialog_open:   bool,
	sheet_open:    bool,
	side_open:     bool,
	show_snackbar: bool,
	filled_buf:    [dynamic]u8,
	outlined_buf:  [dynamic]u8,
	search_buf:    [dynamic]u8,
	range_lo:      f32,
	range_hi:      f32,
	exp_toggle:    bool,
	exp_group_idx: int,
	exp_conn_idx:  int,
	fab_menu_open: bool,
	toolbar_float: bool,
	status_msg:    string,
	font_reg:      sati.Font,
	font_med:      sati.Font,
	initialized:   bool,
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
		range_lo   = 0.20,
		range_hi   = 0.80,
		chip_sel   = {true, false, true},
	}
	append(&app.filled_buf, "Material 3")
	append(&app.outlined_buf, "hello@sati.dev")
	defer {
		delete(app.filled_buf)
		delete(app.outlined_buf)
		delete(app.search_buf)
	}
	if sati.open_window(build_ui, "Sati Material Design 3 Showcase", 1080, 760) != .None {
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
		if m3x.top_app_bar("Material 3 Expressive (M3X)", {nav_icon = "≡", scrolled = true}, "app_bar", ctx) {
			app.show_snackbar = !app.show_snackbar
		}

		if sati.box({width = sati.grow(), height = sati.grow()}, "body_row", ctx) {
			_ = m3x.navigation_rail({
				{label = "Expressive", icon = "✦", badge = "New"},
				{label = "Widgets", icon = "◈"},
				{label = "Inputs", icon = "✎", badge = "•"},
				{label = "Colors", icon = "◐"},
			}, &app.nav_idx, "rail", ctx)

			m3x.divider(vertical = true, id = "rail_div", ctx = ctx)

			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(24),
				child_gap        = 20,
				scroll           = {vertical = true},
			}, "content", ctx) {
				if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 12}, "theme_card", ctx) {
					if sati.box({width = sati.grow(), child_gap = 16, alignment = {.Start, .Center}}, "theme_top", ctx) {
						m3x.text("Dynamic Color (HCT)", .Title_Medium, ctx = ctx)
						if m3x.switch_toggle(&app.dark_mode, {label = "Dark Mode", show_icons = true}, "dark_sw", ctx) {
							apply_m3(ctx)
						}
						if m3x.button("Dialog", {variant = .Tonal}, "open_dlg", ctx) {
							app.dialog_open = true
						}
						if m3x.button("Bottom Sheet", {variant = .Outlined}, "open_bs", ctx) {
							app.sheet_open = true
						}
						if m3x.button("Side Sheet", {variant = .Outlined}, "open_ss", ctx) {
							app.side_open = true
						}
						if m3x.button("Snackbar", {variant = .Text}, "open_snk", ctx) {
							app.show_snackbar = !app.show_snackbar
						}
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
								if m3x.button(app.toolbar_float ? "Dock" : "Float", {variant = .Filled}, "tb_fl", ctx) {
									app.toolbar_float = !app.toolbar_float
								}
							}
						}
					}
				} else if app.nav_idx == 1 {
					_ = m3x.tabs({"Buttons & Chips", "Cards & Lists", "Progress"}, &app.tab_idx, "tabs", ctx)

					if app.tab_idx == 0 {
						if m3x.card({variant = .Elevated, width = sati.grow(), child_gap = 16}, "btn_card", ctx) {
							m3x.text("Buttons", .Title_Medium, ctx = ctx)
							if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "btn_row", ctx) {
								_ = m3x.button("Filled", {variant = .Filled}, "b_fill", ctx)
								_ = m3x.button("Tonal", {variant = .Tonal}, "b_tonal", ctx)
								_ = m3x.button("Elevated", {variant = .Elevated}, "b_elev", ctx)
								_ = m3x.button("Outlined", {variant = .Outlined}, "b_out", ctx)
								_ = m3x.button("Text", {variant = .Text}, "b_txt", ctx)
								_ = m3x.button("Disabled", {variant = .Filled, disabled = true}, "b_dis", ctx)
							}
							if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "fab_row", ctx) {
								_ = m3x.fab("+", {size = .Small, color_role = .Surface}, "fab_s", ctx)
								_ = m3x.fab("+", {size = .Regular, color_role = .Primary}, "fab_r", ctx)
								_ = m3x.fab("✎", {label = "Compose", color_role = .Tertiary}, "fab_ext", ctx)
								_ = m3x.icon_button("★", {variant = .Filled, toggle = true, selected = true}, "ib_f", ctx)
								_ = m3x.icon_button("♥", {variant = .Tonal, toggle = true, selected = true}, "ib_t", ctx)
								_ = m3x.icon_button("⚙", {variant = .Outlined}, "ib_o", ctx)
							}
							_ = m3x.segmented_button({"Day", "Week", "Month", "Year"}, &app.seg_idx, "seg_demo", ctx = ctx)
							if sati.box({child_gap = 8}, "chips_row", ctx) {
								chip_labels := [3]string{"Filter A", "Filter B", "Filter C"}
								for lbl, i in chip_labels {
									if m3x.chip(lbl, {variant = .Filter, selected = app.chip_sel[i]}, sati.id("fc", u64(i)), ctx) {
										app.chip_sel[i] = !app.chip_sel[i]
									}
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
							m3x.text("Progress Indicators & Badges", .Title_Medium, ctx = ctx)
							m3x.linear_progress(app.slider_val, id = "lp_det", ctx = ctx)
							m3x.linear_progress(indeterminate = true, id = "lp_ind", ctx = ctx)
							if sati.box({child_gap = 20, alignment = {.Start, .Center}}, "cp_row", ctx) {
								m3x.circular_progress(app.slider_val, id = "cp_det", ctx = ctx)
								m3x.circular_progress(indeterminate = true, id = "cp_ind", ctx = ctx)
								m3x.badge("", "bdg_dot", ctx)
								m3x.badge("9", "bdg_9", ctx)
								m3x.badge("99+", "bdg_99", ctx)
							}
						}
					}
				} else if app.nav_idx == 2 {
					if m3x.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "inputs_card", ctx) {
						m3x.text("Search Bar, Text Fields & Selection Controls", .Title_Medium, ctx = ctx)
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
						if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 4}, "sl_col", ctx) {
							m3x.text(fmt.tprintf("Continuous Slider: %.0f%%", app.slider_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
							_ = m3x.slider(&app.slider_val, {min_value = 0, max_value = 1, width = sati.fixed(320)}, "sl_cont", ctx)
							m3x.text(fmt.tprintf("Discrete Slider (5 steps): %.0f%%", app.step_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
							_ = m3x.slider(&app.step_val, {min_value = 0, max_value = 1, steps = 5, width = sati.fixed(320)}, "sl_disc", ctx)
							m3x.text(fmt.tprintf("Range Slider: %.0f%% – %.0f%%", app.range_lo * 100, app.range_hi * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
							_ = m3x.range_slider(&app.range_lo, &app.range_hi, 0, 1, sati.fixed(320), id = "sl_rng", ctx = ctx)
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

		if m3x.bottom_sheet(&app.sheet_open, "Material 3 Bottom Sheet", "demo_bs", ctx) {
			m3x.text("Press Escape or click outside to dismiss. Drag handle and Extra_Large top corners follow M3 spec.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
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
