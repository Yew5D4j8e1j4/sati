package main

import "core:fmt"
import sati "../../src"
import m3 "../../material"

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
	show_snackbar: bool,
	filled_buf:    [dynamic]u8,
	outlined_buf:  [dynamic]u8,
	initialized:   bool,
}

app: App_State

apply_m3 :: proc(ctx: ^sati.Context) {
	variants := [?]m3.Scheme_Variant{.Tonal_Spot, .Vibrant, .Neutral, .Fidelity, .Monochrome}
	presets := SEED_PRESETS
	m3.set_theme(m3.theme_from_seed(
		m3.hex_rgb(presets[app.seed_idx].hex),
		app.dark_mode ? .Dark : .Light,
		variants[app.variant_idx],
	), ctx)
}

main :: proc() {
	app = {
		cb_a       = true,
		sw_a       = true,
		slider_val = 0.65,
		step_val   = 0.40,
		chip_sel   = {true, false, true},
	}
	append(&app.filled_buf, "Material 3")
	append(&app.outlined_buf, "hello@sati.dev")
	defer {
		delete(app.filled_buf)
		delete(app.outlined_buf)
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
		apply_m3(ctx)
	}
	s := m3.scheme(ctx)

	if sati.box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = s.surface,
	}, "root", ctx) {
		if m3.top_app_bar("Material Design 3", {nav_icon = "≡", scrolled = true}, "app_bar", ctx) {
			app.show_snackbar = !app.show_snackbar
		}

		if sati.box({width = sati.grow(), height = sati.grow()}, "body_row", ctx) {
			_ = m3.navigation_rail({
				{label = "Widgets", icon = "◈"},
				{label = "Inputs", icon = "✎"},
				{label = "Colors", icon = "◐"},
			}, &app.nav_idx, "rail", ctx)

			m3.divider(vertical = true, id = "rail_div", ctx = ctx)

			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(24),
				child_gap        = 20,
				scroll           = {vertical = true},
			}, "content", ctx) {
				if m3.card({variant = .Outlined, width = sati.grow(), child_gap = 12}, "theme_card", ctx) {
					if sati.box({width = sati.grow(), child_gap = 16, alignment = {.Start, .Center}}, "theme_top", ctx) {
						m3.text("Dynamic Color (HCT)", .Title_Medium, ctx = ctx)
						if m3.switch_toggle(&app.dark_mode, {label = "Dark Mode", show_icons = true}, "dark_sw", ctx) {
							apply_m3(ctx)
						}
						if m3.button("Open Dialog", {variant = .Tonal}, "open_dlg", ctx) {
							app.dialog_open = true
						}
						if m3.button("Snackbar", {variant = .Outlined}, "open_snk", ctx) {
							app.show_snackbar = !app.show_snackbar
						}
					}
					if sati.box({width = sati.grow(), child_gap = 8, alignment = {.Start, .Center}}, "seeds", ctx) {
						presets := SEED_PRESETS
						for p, i in presets {
							if m3.chip(p.name, {variant = .Filter, selected = app.seed_idx == i}, sati.id("seed", u64(i)), ctx) {
								app.seed_idx = i
								apply_m3(ctx)
							}
						}
					}
					if m3.segmented_button({"Tonal Spot", "Vibrant", "Neutral", "Fidelity", "Mono"}, &app.variant_idx, "var_seg", ctx = ctx) {
						apply_m3(ctx)
					}
				}

				if app.nav_idx == 0 {
					_ = m3.tabs({"Buttons & Chips", "Cards & Lists", "Progress"}, &app.tab_idx, "tabs", ctx)

					if app.tab_idx == 0 {
						if m3.card({variant = .Elevated, width = sati.grow(), child_gap = 16}, "btn_card", ctx) {
							m3.text("Buttons", .Title_Medium, ctx = ctx)
							if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "btn_row", ctx) {
								_ = m3.button("Filled", {variant = .Filled}, "b_fill", ctx)
								_ = m3.button("Tonal", {variant = .Tonal}, "b_tonal", ctx)
								_ = m3.button("Elevated", {variant = .Elevated}, "b_elev", ctx)
								_ = m3.button("Outlined", {variant = .Outlined}, "b_out", ctx)
								_ = m3.button("Text", {variant = .Text}, "b_txt", ctx)
								_ = m3.button("Disabled", {variant = .Filled, disabled = true}, "b_dis", ctx)
							}
							if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "fab_row", ctx) {
								_ = m3.fab("+", {size = .Small, color_role = .Surface}, "fab_s", ctx)
								_ = m3.fab("+", {size = .Regular, color_role = .Primary}, "fab_r", ctx)
								_ = m3.fab("✎", {label = "Compose", color_role = .Tertiary}, "fab_ext", ctx)
								_ = m3.icon_button("★", {variant = .Filled, toggle = true, selected = true}, "ib_f", ctx)
								_ = m3.icon_button("♥", {variant = .Tonal, toggle = true, selected = true}, "ib_t", ctx)
								_ = m3.icon_button("⚙", {variant = .Outlined}, "ib_o", ctx)
							}
							_ = m3.segmented_button({"Day", "Week", "Month", "Year"}, &app.seg_idx, "seg_demo", ctx = ctx)
							if sati.box({child_gap = 8}, "chips_row", ctx) {
								chip_labels := [3]string{"Filter A", "Filter B", "Filter C"}
								for lbl, i in chip_labels {
									if m3.chip(lbl, {variant = .Filter, selected = app.chip_sel[i]}, sati.id("fc", u64(i)), ctx) {
										app.chip_sel[i] = !app.chip_sel[i]
									}
								}
							}
						}
					} else if app.tab_idx == 1 {
						if sati.box({width = sati.grow(), child_gap = 16}, "cards_row", ctx) {
							if m3.card({variant = .Elevated, width = sati.grow(), clickable = true}, "c_elev", ctx) {
								m3.text("Elevated Card", .Title_Medium, ctx = ctx)
								m3.text("Surface Container Low + Level 1 shadow.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
							}
							if m3.card({variant = .Filled, width = sati.grow(), clickable = true}, "c_fill", ctx) {
								m3.text("Filled Card", .Title_Medium, ctx = ctx)
								m3.text("Surface Container Highest with zero border.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
							}
							if m3.card({variant = .Outlined, width = sati.grow(), clickable = true}, "c_out", ctx) {
								m3.text("Outlined Card", .Title_Medium, ctx = ctx)
								m3.text("Surface fill with 1dp Outline Variant border.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
							}
						}
						if m3.card({variant = .Outlined, width = sati.grow(), padding = {}, child_gap = 0}, "list_card", ctx) {
							_ = m3.list_item("Inbox", {leading_icon = "✉", supporting_text = "3 unread messages", trailing_text = "12:40"}, "li_1", ctx)
							m3.divider(inset_left = 56, id = "ld1", ctx = ctx)
							_ = m3.list_item("Starred", {leading_icon = "★", supporting_text = "Important notes & specs", selected = true, trailing_text = "14"}, "li_2", ctx)
							m3.divider(inset_left = 56, id = "ld2", ctx = ctx)
							_ = m3.list_item("Archived", {leading_icon = "▤", trailing_text = "204"}, "li_3", ctx)
						}
					} else {
						if m3.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "prog_card", ctx) {
							m3.text("Progress Indicators & Badges", .Title_Medium, ctx = ctx)
							m3.linear_progress(app.slider_val, id = "lp_det", ctx = ctx)
							m3.linear_progress(indeterminate = true, id = "lp_ind", ctx = ctx)
							if sati.box({child_gap = 20, alignment = {.Start, .Center}}, "cp_row", ctx) {
								m3.circular_progress(app.slider_val, id = "cp_det", ctx = ctx)
								m3.circular_progress(indeterminate = true, id = "cp_ind", ctx = ctx)
								m3.badge("", "bdg_dot", ctx)
								m3.badge("9", "bdg_9", ctx)
								m3.badge("99+", "bdg_99", ctx)
							}
						}
					}
				} else if app.nav_idx == 1 {
					if m3.card({variant = .Outlined, width = sati.grow(), child_gap = 16}, "inputs_card", ctx) {
						m3.text("Text Fields & Selection Controls", .Title_Medium, ctx = ctx)
						if sati.box({width = sati.grow(), child_gap = 16}, "tf_row", ctx) {
							_ = m3.text_field(&app.filled_buf, {
								variant         = .Filled,
								label           = "Project Name",
								supporting_text = "Filled M3 text field",
							}, "tf_filled", ctx)
							_ = m3.text_field(&app.outlined_buf, {
								variant         = .Outlined,
								label           = "Email Address",
								supporting_text = "Outlined M3 text field",
							}, "tf_outlined", ctx)
						}
						if sati.box({child_gap = 24, alignment = {.Start, .Center}}, "sel_row", ctx) {
							_ = m3.checkbox(&app.cb_a, {label = "Checked"}, "cb_a", ctx)
							_ = m3.checkbox(&app.cb_b, {label = "Unchecked"}, "cb_b", ctx)
							_ = m3.switch_toggle(&app.sw_a, {label = "Enabled", show_icons = true}, "sw_a", ctx)
							_ = m3.switch_toggle(&app.sw_b, {label = "Disabled", disabled = true}, "sw_b", ctx)
						}
						if sati.box({child_gap = 16, alignment = {.Start, .Center}}, "rad_row", ctx) {
							if m3.radio_button(app.radio_idx == 0, "Compact", id = "r0", ctx = ctx) {app.radio_idx = 0}
							if m3.radio_button(app.radio_idx == 1, "Comfortable", id = "r1", ctx = ctx) {app.radio_idx = 1}
							if m3.radio_button(app.radio_idx == 2, "Spacious", id = "r2", ctx = ctx) {app.radio_idx = 2}
						}
						if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 4}, "sl_col", ctx) {
							m3.text(fmt.tprintf("Continuous Slider: %.0f%%", app.slider_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
							_ = m3.slider(&app.slider_val, {min_value = 0, max_value = 1, width = sati.fixed(320)}, "sl_cont", ctx)
							m3.text(fmt.tprintf("Discrete Slider (5 steps): %.0f%%", app.step_val * 100), .Label_Medium, s.on_surface_variant, ctx = ctx)
							_ = m3.slider(&app.step_val, {min_value = 0, max_value = 1, steps = 5, width = sati.fixed(320)}, "sl_disc", ctx)
						}
					}
				} else {
					if m3.card({variant = .Outlined, width = sati.grow(), child_gap = 12}, "colors_card", ctx) {
						m3.text("Generated M3 Color Roles", .Title_Medium, ctx = ctx)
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
									corner_radius = m3.shape_corners(.Medium),
								}, sati.id("sw", u64(i)), ctx) {
									m3.text(sw.name, .Label_Large, sw.fg, ctx = ctx)
								}
							}
						}
					}
				}
			}
		}

		if m3.dialog(&app.dialog_open, {title = "Material 3 Dialog", dismiss_on_scrim = true}, "demo_dlg", ctx) {
			m3.text("This dialog uses Sati's viewport-anchored floating scrim, surface_container_high, Extra_Large (28dp) corners, and Level 3 dual shadows.", .Body_Medium, s.on_surface_variant, wrap_mode = .Words, ctx = ctx)
			if sati.box({width = sati.grow(), child_gap = 8, alignment = {.End, .Center}}, "dlg_acts", ctx) {
				if m3.button("Cancel", {variant = .Text}, "dlg_cancel", ctx) {app.dialog_open = false}
				if m3.button("Confirm", {variant = .Filled}, "dlg_ok", ctx) {app.dialog_open = false}
			}
		}

		if app.show_snackbar {
			if m3.snackbar("Theme updated with Material 3 HCT palette", "Dismiss", "demo_snk", ctx) {
				app.show_snackbar = false
			}
		}
	}
}
