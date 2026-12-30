package adwaita

import "core:strings"
import sati "../.."

// ============================================================================
// Libadwaita 1.6 / 1.7 Dialogs & Popovers
// - AdwDialog            (general-purpose adaptive modal dialog)
// - AdwAboutDialog       (standard GNOME About dialog)
// - AdwPreferencesDialog (tabbed GNOME Settings-style modal dialog)
// - AdwShortcutsDialog   (searchable keyboard shortcuts overlay with keycaps)
// - GtkPopover / PopoverMenu / MenuButton (arrow-anchored GNOME popover menus)
// ============================================================================

// --- AdwDialog (Generic Adaptive Modal Dialog) ---

Dialog_Config :: struct {
	title:           string,
	width:           f32, // default 440
	max_height:      f32, // default 560
	show_close:      bool,
	dismiss_scrim:   bool,
}

DEFAULT_DIALOG :: Dialog_Config{
	width         = 440,
	max_height    = 560,
	show_close    = true,
	dismiss_scrim = true,
}

@(private)
close_dialog_if :: proc(_: ^bool, _: Dialog_Config, _: sati.ID, ctx: ^sati.Context, opened: bool) {
	if opened {
		sati.close_box(ctx) // body
		sati.close_box(ctx) // dialog card
	}
}

@(deferred_in_out = close_dialog_if)
dialog :: proc(
	open: ^bool,
	config: Dialog_Config = DEFAULT_DIALOG,
	id: sati.ID = "adw_dialog",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ {return false}
	p := palette(ctx)
	w := config.width > 0 ? config.width : 440
	mh := config.max_height > 0 ? config.max_height : 560

	if sati.rich_box({
		width    = sati.grow(),
		height   = sati.grow(),
		color    = with_alpha(p.shade, 0.45),
		floating = {anchor = .Viewport, z_index = 400},
	}, "adw_dlg_scrim", ctx) {
		resp := sati.interact({}, {pointer_only = true}, ctx)
		if (config.dismiss_scrim && resp.activated) || sati.key_pressed(.Escape, ctx = ctx) {
			open^ = false
			return false
		}
	}

	if !sati.open_box({}, id, ctx) {return false}
	if !sati.configure_rich_box({
		width            = sati.fixed(w),
		height           = sati.fit(max = mh),
		layout_direction = .TopToBottom,
		color            = p.dialog_bg,
		corner_radius    = sati.corners(RADIUS_DIALOG),
		border           = {sati.Border{width = sati.insets(1), color = p.border}},
		shadow           = {sati.Shadow{offset = {0, 8}, blur = 32, color = with_alpha(p.shade, 0.4)}},
		floating         = {anchor = .Viewport, target_alignment = {.Center, .Center}, self_alignment = {.Center, .Center}, z_index = 401},
		clip             = {horizontal = true, vertical = true},
	}, ctx) {
		sati.close_box(ctx)
		return false
	}

	// Dialog header bar.
	if len(config.title) > 0 || config.show_close {
		if sati.box({
			width            = sati.grow(),
			height           = sati.fixed(44),
			layout_direction = .LeftToRight,
			alignment        = {.Center, .Center},
			padding          = {left = 14, right = 8},
			color            = p.dialog_bg,
			border           = {width = {bottom = 1}, color = p.headerbar_border},
		}, "adw_dlg_hdr", ctx) {
			if config.show_close {
				if sati.box({width = sati.fixed(28), height = sati.fixed(1)}, "adw_dlg_lbal", ctx) {}
			}
			if sati.box({width = sati.grow(), alignment = {.Center, .Center}}, "adw_dlg_t", ctx) {
				text(config.title, .Heading, p.dialog_fg, ctx = ctx)
			}
			if config.show_close {
				if icon_button("window-close-symbolic", {style = .Flat}, "adw_dlg_x", ctx = ctx) {
					open^ = false
				}
			}
		}
	}

	if !sati.open_box({
		width            = sati.grow(),
		height           = sati.fit(max = max(mh - 48, 120)),
		layout_direction = .TopToBottom,
		padding          = sati.insets(18),
		child_gap        = 12,
		scroll           = {vertical = true},
	}, "adw_dlg_body", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

// --- AdwAboutDialog ---

About_Dialog_Config :: struct {
	app_name:       string,
	developer_name: string,
	version:        string,
	icon:           string,
	website:        string,
	copyright:      string,
	license:        string,
	comments:       string,
}

about_dialog :: proc(
	open: ^bool,
	cfg: About_Dialog_Config,
	id: sati.ID = "adw_about_dlg",
	ctx: ^sati.Context = nil,
) {
	if open == nil || !open^ {return}
	p := palette(ctx)
	dcfg := DEFAULT_DIALOG
	dcfg.width = 360
	dcfg.max_height = 520
	if dialog(open, dcfg, id, ctx) {
		if sati.box({width = sati.grow(), layout_direction = .TopToBottom, alignment = {.Center, .Center}, child_gap = 8}, "adw_ab_top", ctx) {
			if len(cfg.icon) > 0 {
				if sati.box({
					width         = sati.fixed(64),
					height        = sati.fixed(64),
					alignment     = {.Center, .Center},
					color         = with_alpha(p.accent_bg, 0.16),
					corner_radius = sati.corners(16),
				}, "adw_ab_ico", ctx) {
					draw_icon(cfg.icon, 34, p.accent, "adw_ab_svg", ctx)
				}
			} else {
				avatar(cfg.app_name, 64, "adw_ab_av", ctx)
			}
			text(cfg.app_name, .Title_2, p.dialog_fg, ctx = ctx)
			if len(cfg.developer_name) > 0 {
				text(cfg.developer_name, .Body, p.dim_fg, ctx = ctx)
			}
			if len(cfg.version) > 0 {
				if button(cfg.version, {style = .Pill}, "adw_ab_ver", ctx = ctx) {
					_ = sati.set_clipboard_text(cfg.version, ctx)
				}
			}
		}
		if len(cfg.comments) > 0 {
			text(cfg.comments, .Body, p.dim_fg, ctx = ctx)
		}
		if len(cfg.website) > 0 || len(cfg.license) > 0 || len(cfg.copyright) > 0 {
			if preferences_group("", "", "adw_ab_grp", ctx) {
				if len(cfg.website) > 0 {
					if action_row("Website", {subtitle = cfg.website, activatable = true}, "adw_ab_web", ctx = ctx) {
						_ = sati.open_url(cfg.website, ctx)
					}
					if len(cfg.license) > 0 || len(cfg.copyright) > 0 {row_separator("adw_ab_s1", ctx)}
				}
				if len(cfg.license) > 0 {
					_ = action_row("License", {subtitle = cfg.license}, "adw_ab_lic", ctx = ctx)
					if len(cfg.copyright) > 0 {row_separator("adw_ab_s2", ctx)}
				}
				if len(cfg.copyright) > 0 {
					_ = action_row("Copyright", {subtitle = cfg.copyright}, "adw_ab_cpy", ctx = ctx)
				}
			}
		}
	}
}

// --- AdwPreferencesDialog ---

Preferences_Page_Tab :: struct {
	title: string,
	icon:  string,
}

@(private)
close_prefs_dialog_if :: proc(_: ^bool, _: []Preferences_Page_Tab, _: ^int, _: sati.ID, ctx: ^sati.Context, opened: bool) {
	if opened {
		sati.close_box(ctx) // body
		sati.close_box(ctx) // card
	}
}

@(deferred_in_out = close_prefs_dialog_if)
preferences_dialog :: proc(
	open: ^bool,
	pages: []Preferences_Page_Tab,
	selected_page: ^int,
	id: sati.ID = "adw_prefs_dlg",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ || selected_page == nil {return false}
	p := palette(ctx)

	if sati.rich_box({
		width    = sati.grow(),
		height   = sati.grow(),
		color    = with_alpha(p.shade, 0.45),
		floating = {anchor = .Viewport, z_index = 400},
	}, "adw_pd_scrim", ctx) {
		resp := sati.interact({}, {pointer_only = true}, ctx)
		if resp.activated || sati.key_pressed(.Escape, ctx = ctx) {
			open^ = false
			return false
		}
	}

	if !sati.open_box({}, id, ctx) {return false}
	if !sati.configure_rich_box({
		width            = sati.fixed(640),
		height           = sati.fixed(520),
		layout_direction = .TopToBottom,
		color            = p.window_bg,
		corner_radius    = sati.corners(RADIUS_DIALOG),
		border           = {sati.Border{width = sati.insets(1), color = p.border}},
		shadow           = {sati.Shadow{offset = {0, 8}, blur = 32, color = with_alpha(p.shade, 0.4)}},
		floating         = {anchor = .Viewport, target_alignment = {.Center, .Center}, self_alignment = {.Center, .Center}, z_index = 401},
		clip             = {horizontal = true, vertical = true},
	}, ctx) {
		sati.close_box(ctx)
		return false
	}

	// Header bar with view switcher tabs + close button.
	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(47),
		layout_direction = .LeftToRight,
		alignment        = {.Center, .Center},
		padding          = {left = 12, right = 8},
		color            = p.headerbar_bg,
		border           = {width = {bottom = 1}, color = p.headerbar_border},
	}, "adw_pd_hdr", ctx) {
		if sati.box({width = sati.fixed(34), height = sati.fixed(1)}, "adw_pd_lb", ctx) {}
		if sati.box({width = sati.grow(), alignment = {.Center, .Center}}, "adw_pd_sw", ctx) {
			vs_items := make([]View_Tab, len(pages), context.temp_allocator)
			for pg, i in pages {
				vs_items[i] = {label = pg.title, icon = pg.icon}
			}
			_ = view_switcher(vs_items, selected_page, "adw_pd_vs", ctx)
		}
		if icon_button("window-close-symbolic", {style = .Flat}, "adw_pd_x", ctx = ctx) {
			open^ = false
		}
	}

	if !sati.open_box({
		width            = sati.grow(),
		height           = sati.grow(),
		layout_direction = .TopToBottom,
		padding          = sati.insets(20),
		child_gap        = 16,
		scroll           = {vertical = true},
	}, "adw_pd_body", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

// --- AdwShortcutsDialog ---

Shortcut_Item :: struct {
	section:     string,
	keys:        string, // e.g. "Ctrl+K" or "Ctrl+Shift+P"
	description: string,
}

shortcuts_dialog :: proc(
	open: ^bool,
	items: []Shortcut_Item,
	search_buf: ^[dynamic]u8 = nil,
	id: sati.ID = "adw_shortcuts_dlg",
	ctx: ^sati.Context = nil,
) {
	if open == nil || !open^ {return}
	p := palette(ctx)
	dcfg := DEFAULT_DIALOG
	dcfg.title = "Keyboard Shortcuts"
	dcfg.width = 520
	dcfg.max_height = 540
	if dialog(open, dcfg, id, ctx) {
		query := ""
		if search_buf != nil {
			_ = search_entry(search_buf, "Search shortcuts...", id = "adw_sc_q", ctx = ctx)
			query = strings.to_lower(string(search_buf[:]), context.temp_allocator)
		}
		last_sec := ""
		for item, i in items {
			if len(query) > 0 {
				dl := strings.to_lower(item.description, context.temp_allocator)
				kl := strings.to_lower(item.keys, context.temp_allocator)
				if !strings.contains(dl, query) && !strings.contains(kl, query) {continue}
			}
			if item.section != last_sec && len(item.section) > 0 {
				last_sec = item.section
				text(item.section, .Heading, p.dialog_fg, ctx = ctx)
			}
			if sati.box({
				width            = sati.grow(),
				layout_direction = .LeftToRight,
				alignment        = {.Start, .Center},
				padding          = {top = 4, bottom = 4},
				child_gap        = 12,
			}, sati.id("adw_sc_row", u64(i)), ctx) {
				if sati.box({width = sati.grow()}, sati.id("adw_sc_d", u64(i)), ctx) {
					text(item.description, .Body, p.dialog_fg, ctx = ctx)
				}
				// Keycap pill.
				if sati.box({
					padding       = {left = 8, right = 8, top = 3, bottom = 3},
					color         = p.button_bg,
					corner_radius = sati.corners(6),
					border        = {width = sati.insets(1), color = p.border},
				}, sati.id("adw_sc_k", u64(i)), ctx) {
					text(item.keys, .Caption_Heading, p.dim_fg, ctx = ctx)
				}
			}
		}
	}
}

// --- GtkPopover / GtkPopoverMenu / GtkMenuButton ---

Popover_Menu_Item :: struct {
	label:       string,
	shortcut:    string,
	icon:        string,
	is_header:   bool,
	separator:   bool,
	checked:     bool,
	destructive: bool,
	disabled:    bool,
}

// Renders an anchored GNOME Popover Menu when `open^` is true. Returns clicked item index or -1.
popover_menu :: proc(
	open: ^bool,
	anchor_id: sati.ID,
	items: []Popover_Menu_Item,
	width: f32 = 220,
	id: sati.ID = "adw_popover_menu",
	ctx: ^sati.Context = nil,
) -> int {
	if open == nil || !open^ {return -1}
	p := palette(ctx)
	clicked := -1

	// Transparent click-outside dismiss backdrop.
	if sati.rich_box({
		width    = sati.grow(),
		height   = sati.grow(),
		floating = {anchor = .Viewport, z_index = 350},
	}, "adw_pm_bg", ctx) {
		resp := sati.interact({}, {pointer_only = true}, ctx)
		if resp.activated || sati.key_pressed(.Escape, ctx = ctx) {
			open^ = false
			return -1
		}
	}

	if sati.rich_box({
		width            = sati.fixed(max(width, 160)),
		height           = sati.fit(max = 360),
		layout_direction = .TopToBottom,
		padding          = sati.insets(6),
		child_gap        = 2,
		color            = p.popover_bg,
		corner_radius    = sati.corners(RADIUS_CARD),
		border           = {sati.Border{width = sati.insets(1), color = p.border}},
		shadow           = {sati.Shadow{offset = {0, 4}, blur = 18, color = with_alpha(p.shade, 0.32)}},
		floating         = {
			anchor            = .Element,
			target            = anchor_id,
			target_alignment  = {.Start, .End},
			self_alignment    = {.Start, .Start},
			offset            = {0, 6},
			z_index           = 351,
			clamp_to_viewport = true,
			flip_on_overflow  = true,
		},
		scroll           = {vertical = true},
	}, id, ctx) {
		for item, i in items {
			if item.separator {
				row_separator(sati.id("adw_pm_sep", u64(i)), ctx)
				continue
			}
			if item.is_header {
				if sati.box({padding = {left = 10, right = 10, top = 6, bottom = 2}}, sati.id("adw_pm_h", u64(i)), ctx) {
					text(item.label, .Caption_Heading, p.dim_fg, ctx = ctx)
				}
				continue
			}
			mid := sati.id("adw_pm_it", u64(i))
			resp := sati.get_response(mid, ctx)
			if resp.activated && !item.disabled {
				clicked = i
				open^ = false
			}
			bg := !item.disabled && resp.hovered ? p.button_hover_bg : sati.RGBA{}
			fg := item.disabled ? p.disabled_fg : (item.destructive ? p.destructive : p.popover_fg)
			if sati.box({
				width            = sati.grow(),
				height           = sati.fixed(32),
				layout_direction = .LeftToRight,
				alignment        = {.Start, .Center},
				padding          = {left = 10, right = 10},
				child_gap        = 8,
				color            = bg,
				corner_radius    = sati.corners(RADIUS_BUTTON),
			}, mid, ctx) {
				_ = sati.interact({}, {pointer_only = true, disabled = item.disabled}, ctx)
				if item.checked {
					draw_icon("emblem-ok-symbolic", 14, p.accent, sati.id("adw_pm_chk", u64(i)), ctx)
				} else if len(item.icon) > 0 {
					draw_icon(item.icon, 14, fg, sati.id("adw_pm_ic", u64(i)), ctx)
				}
				if sati.box({width = sati.grow()}, sati.id("adw_pm_l", u64(i)), ctx) {
					text(item.label, .Body, fg, ctx = ctx)
				}
				if len(item.shortcut) > 0 {
					text(item.shortcut, .Caption, p.dim_fg, ctx = ctx)
				}
			}
		}
	}
	return clicked
}

// Convenience GtkMenuButton: button + anchored GNOME PopoverMenu. Returns clicked item index or -1.
menu_button :: proc(
	label_or_icon: string,
	open: ^bool,
	items: []Popover_Menu_Item,
	is_icon := false,
	id: sati.ID = "adw_menu_btn",
	ctx: ^sati.Context = nil,
) -> int {
	if open == nil {return -1}
	if is_icon {
		if icon_button(label_or_icon, {style = .Flat}, id, ctx = ctx) {
			open^ = !open^
		}
	} else {
		if button(label_or_icon, {icon = "pan-down-symbolic"}, id, ctx = ctx) {
			open^ = !open^
		}
	}
	return popover_menu(open, id, items, 220, "adw_mb_pm", ctx)
}
