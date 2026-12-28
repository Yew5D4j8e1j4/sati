package main

import "core:fmt"
import sati "../../src"
import adw "../../adwaita"

ACCENT_NAMES :: [?]string{
	"Blue",
	"Teal",
	"Green",
	"Yellow",
	"Orange",
	"Red",
	"Pink",
	"Purple",
	"Slate",
}

App_State :: struct {
	dark:         bool,
	accent_idx:   int,
	page_idx:     int,
	view_tab:     int,
	show_banner:  bool,
	show_toast:   bool,
	toast_msg:    string,
	alert_open:   bool,
	sw_wifi:      bool,
	sw_bt:        bool,
	sw_night:     bool,
	spin_zoom:    int,
	combo_font:   int,
	exp_advanced: bool,
	toggle_idx:   int,
	cb_auto:      bool,
	cb_beta:      bool,
	radio_idx:    int,
	scale_vol:    f32,
	level_val:    int,
	name_buf:     [dynamic]u8,
	host_buf:     [dynamic]u8,
	font_reg:     sati.Font,
	font_bold:    sati.Font,
	initialized:  bool,
}

app: App_State

apply_adw :: proc(ctx: ^sati.Context) {
	acc := adw.Accent_Color(clamp(app.accent_idx, 0, len(adw.Accent_Color) - 1))
	adw.set_theme(adw.make_theme(app.dark ? .Dark : .Light, acc, app.font_reg, app.font_bold), ctx)
}

main :: proc() {
	app = {
		show_banner = true,
		sw_wifi     = true,
		sw_night    = true,
		spin_zoom   = 100,
		combo_font  = 0,
		cb_auto     = true,
		scale_vol   = 0.72,
		level_val   = 4,
	}
	append(&app.name_buf, "Alex Rivera")
	append(&app.host_buf, "workstation.local")
	defer {
		delete(app.name_buf)
		delete(app.host_buf)
	}

	if sati.open_window(build_ui, "Sati Libadwaita Showcase", 1040, 740) != .None {
		return
	}
	defer sati.deinit()
	sati.run()
}

build_ui :: proc(ctx: ^sati.Context) {
	if !app.initialized {
		app.initialized = true
		app.font_reg, app.font_bold = adw.load_default_fonts(ctx)
		apply_adw(ctx)
	}
	p := adw.palette(ctx)

	// NavigationSplitView layout: Sidebar (240px) + Content Pane
	if sati.box({width = sati.grow(), height = sati.grow(), color = p.window_bg}, "root", ctx) {
		// Left Sidebar
		sb_border := [1]sati.Border{{width = {right = 1}, color = p.sidebar_border}}
		if sati.rich_box({
			layout_direction = .TopToBottom,
			width            = sati.fixed(240),
			height           = sati.grow(),
			color            = p.sidebar_bg,
			border           = sb_border[:],
		}, "sidebar", ctx) {
			_, _ = adw.header_bar("Adwaita", {flat = true}, "sb_hb", ctx)
			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = {left = 8, right = 8, top = 4, bottom = 8},
				child_gap        = 2,
			}, "sb_list", ctx) {
				if adw.sidebar_row("Preferences", "⚙", app.page_idx == 0, id = "pg_prefs", ctx = ctx) {app.page_idx = 0}
				if adw.sidebar_row("Buttons & Controls", "◈", app.page_idx == 1, "New", id = "pg_ctrl", ctx = ctx) {app.page_idx = 1}
				if adw.sidebar_row("Status Page", "✦", app.page_idx == 2, id = "pg_stat", ctx = ctx) {app.page_idx = 2}
			}
		}

		// Right Content Pane
		if sati.box({
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			height           = sati.grow(),
			color            = p.window_bg,
		}, "main_pane", ctx) {
			titles := [3]string{"Preferences", "Buttons & Controls", "Status Page"}
			_, menu_clicked := adw.header_bar(titles[app.page_idx], {subtitle = "GNOME HIG 1.6+", menu_btn = true}, "main_hb", ctx)
			if menu_clicked {
				app.toast_msg = "Primary menu clicked"
				app.show_toast = true
			}

			if app.show_banner {
				if adw.banner("Libadwaita accent colors & boxed lists are live in Sati.", "Dismiss", "top_banner", ctx) {
					app.show_banner = false
				}
			}

			if sati.box({
				layout_direction = .TopToBottom,
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = {left = 24, right = 24, top = 24, bottom = 36},
				scroll           = {vertical = true},
			}, "scroll_body", ctx) {
				if adw.clamp_box(620, "clamp", ctx) {
					if app.page_idx == 0 {
						// Appearance Group
						if adw.preferences_group("Appearance", "Choose light or dark style and system accent color.", "grp_app", ctx) {
							if adw.switch_row("Dark Style", &app.dark, "Use dark window and card surfaces", "☾", id = "sw_dark", ctx = ctx) {
								apply_adw(ctx)
							}
							adw.row_separator("sep_a1", ctx)
							names := ACCENT_NAMES
							if adw.combo_row("Accent Color", names[:], &app.accent_idx, "GNOME 47+ system accent palette", id = "cb_acc", ctx = ctx) {
								apply_adw(ctx)
							}
							adw.row_separator("sep_a2", ctx)
							if adw.spin_row("Interface Scale (%)", &app.spin_zoom, 50, 200, 25, "Adjust UI scaling step", id = "sp_zoom", ctx = ctx) {
								app.toast_msg = fmt.tprintf("Scale set to %d%%", app.spin_zoom)
								app.show_toast = true
							}
						}

						// Connectivity & Profile Group
						if adw.preferences_group("System & Profile", "Inline EntryRows, SwitchRows, and ExpanderRow.", "grp_sys", ctx) {
							_ = adw.entry_row("Display Name", &app.name_buf, "Your name", id = "er_name", ctx = ctx)
							adw.row_separator("sep_s1", ctx)
							_ = adw.entry_row("Hostname", &app.host_buf, "machine.local", id = "er_host", ctx = ctx)
							adw.row_separator("sep_s2", ctx)
							_ = adw.switch_row("Wi-Fi", &app.sw_wifi, "Connected to Studio-5G", "◉", id = "sw_wifi", ctx = ctx)
							adw.row_separator("sep_s3", ctx)
							_ = adw.switch_row("Night Light", &app.sw_night, "Warmer display colors after sunset", "☀", id = "sw_night", ctx = ctx)
							adw.row_separator("sep_s4", ctx)
							if adw.expander_row("Advanced Options", &app.exp_advanced, "Developer & reset actions", "exp_adv", ctx) {
								if adw.action_row("Clear Thumbnail Cache", {subtitle = "Frees 142 MB of temporary previews", activatable = true}, "act_clr", ctx) {
									app.toast_msg = "Cache cleared"
									app.show_toast = true
								}
								adw.row_separator("sep_e1", ctx)
								if adw.action_row("Reset All Preferences…", {subtitle = "Opens an AdwAlertDialog", activatable = true}, "act_rst", ctx) {
									app.alert_open = true
								}
							}
						}
					} else if app.page_idx == 1 {
						if sati.box({width = sati.grow(), alignment = {.Center, .Center}}, "vs_wrap", ctx) {
							_ = adw.view_switcher({
								{label = "Buttons", icon = "▣"},
								{label = "Indicators", icon = "◐"},
							}, &app.view_tab, "vs", ctx)
						}

						if app.view_tab == 0 {
							if adw.preferences_group("Buttons & Toggle Groups", "Standard Libadwaita button roles.", "grp_btn", ctx) {
								if sati.box({width = sati.grow(), padding = sati.insets(16), child_gap = 10, alignment = {.Start, .Center}}, "b_row1", ctx) {
									if adw.button("Default", {style = .Default}, "b_def", ctx) {app.toast_msg = "Default clicked"; app.show_toast = true}
									if adw.button("Suggested", {style = .Suggested}, "b_sug", ctx) {app.toast_msg = "Suggested action"; app.show_toast = true}
									if adw.button("Destructive", {style = .Destructive}, "b_des", ctx) {app.alert_open = true}
									_ = adw.button("Flat", {style = .Flat}, "b_flt", ctx)
									_ = adw.button("OSD", {style = .OSD}, "b_osd", ctx)
								}
								adw.row_separator("sep_b1", ctx)
								if sati.box({width = sati.grow(), padding = sati.insets(16), child_gap = 12, alignment = {.Start, .Center}}, "b_row2", ctx) {
									_ = adw.toggle_group({"List", "Grid", "Columns"}, &app.toggle_idx, "tg_view", ctx = ctx)
									pc, mi := adw.split_button("Open", {"Open in New Window", "Open Read-Only", "Show in Files"}, .Suggested, "sb_open", ctx = ctx)
									if pc {
										app.toast_msg = "Opened document"
										app.show_toast = true
									} else if mi >= 0 {
										app.toast_msg = "Selected split menu item"
										app.show_toast = true
									}
									_ = adw.icon_button("★", {style = .Default, circular = true}, "ib_star", ctx)
								}
							}
							if adw.preferences_group("Selection Controls", "", "grp_sel", ctx) {
								if sati.box({width = sati.grow(), padding = sati.insets(16), child_gap = 20, alignment = {.Start, .Center}}, "cb_row", ctx) {
									_ = adw.check_button(&app.cb_auto, "Auto-save", id = "cb_1", ctx = ctx)
									_ = adw.check_button(&app.cb_beta, "Beta features", id = "cb_2", ctx = ctx)
									if adw.radio_button(app.radio_idx == 0, "Balanced", id = "r_0", ctx = ctx) {app.radio_idx = 0}
									if adw.radio_button(app.radio_idx == 1, "Performance", id = "r_1", ctx = ctx) {app.radio_idx = 1}
								}
							}
						} else {
							if adw.preferences_group("Scale, Progress & Level Bar", "", "grp_ind", ctx) {
								if sati.box({layout_direction = .TopToBottom, width = sati.grow(), padding = sati.insets(16), child_gap = 14}, "ind_col", ctx) {
									adw.text(fmt.tprintf("Volume: %.0f%%", app.scale_vol * 100), .Caption_Heading, ctx = ctx)
									_ = adw.scale(&app.scale_vol, 0, 1, sati.grow(), id = "sc_vol", ctx = ctx)
									adw.progress_bar(app.scale_vol, sati.grow(), "pb_vol", ctx)
									adw.level_bar(int(app.scale_vol * 5.0 + 0.5), 5, sati.grow(), "lb_vol", ctx)
									if sati.box({child_gap = 12, alignment = {.Start, .Center}}, "spn_row", ctx) {
										adw.spinner(24, "spn_demo", ctx)
										adw.text("Synchronizing workspace…", .Subtitle, ctx = ctx)
									}
								}
							}
						}
					} else {
						if adw.status_page(
							"✓",
							"All Caught Up",
							"AdwStatusPage is Libadwaita's signature centered empty state, complete with a prominent Pill CTA button.",
							"Show Toast",
							"stp_main",
							ctx,
						) {
							app.toast_msg = "Refreshed workspace"
							app.show_toast = true
						}
					}
				}
			}
		}

		if adw.alert_dialog(&app.alert_open, "Reset Preferences?", "This will restore all Libadwaita showcase settings to their defaults.", "rst_dlg", ctx) {
			if sati.box({width = sati.grow(), child_gap = 8, padding = {top = 8}}, "dlg_btns", ctx) {
				if adw.button("Cancel", {style = .Default, width = sati.grow()}, "d_cancel", ctx) {
					app.alert_open = false
				}
				if adw.button("Reset", {style = .Destructive, width = sati.grow()}, "d_reset", ctx) {
					app.alert_open = false
					app.dark = false
					app.accent_idx = 0
					app.spin_zoom = 100
					apply_adw(ctx)
					app.toast_msg = "Preferences reset"
					app.show_toast = true
				}
			}
		}

		if app.show_toast {
			msg := len(app.toast_msg) > 0 ? app.toast_msg : "Done"
			act, dis := adw.toast(msg, "Undo", "main_toast", ctx)
			if act || dis {
				app.show_toast = false
			}
		}
	}
}
