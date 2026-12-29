package material

import sati "../.."

// Material Design 3 Overlays:
// - Dialog (scrim + surface_container_high + 28dp Extra_Large radius + Level 3 shadow)
// - Snackbar (floating inverse_surface + inverse_on_surface + inverse_primary action)

Dialog_Config :: struct {
	title:            string,
	dismiss_on_scrim: bool,
	min_width:        f32,
	max_width:        f32,
}

@(private)
close_dialog_if :: proc(
	open: ^bool,
	config: Dialog_Config = {dismiss_on_scrim = true, min_width = 280, max_width = 560},
	id: sati.ID = "dialog",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx) // surface
		sati.close_box(ctx) // scrim
	}
}

@(deferred_in_out = close_dialog_if)
dialog :: proc(
	open: ^bool,
	config: Dialog_Config = {dismiss_on_scrim = true, min_width = 280, max_width = 560},
	id: sati.ID = "dialog",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ {return false}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	s := scheme(ctx)

	if !sati.open_rich_box({
		width           = sati.grow(),
		height          = sati.grow(),
		alignment       = {.Center, .Center},
		color           = with_alpha(s.scrim, 0.32),
		consume_pointer = true,
		floating        = {
			anchor           = .Viewport,
			target_alignment = {.Start, .Start},
			self_alignment   = {.Start, .Start},
			z_index          = 100,
		},
	}, id, ctx) {
		return false
	}

	scrim_el := sati.get_element_id(ctx = ctx)
	scrim_resp := sati.interact(scrim_el, {pointer_only = true}, ctx)
	if (config.dismiss_on_scrim && scrim_resp.activated) || sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		sati.close_box(ctx)
		return false
	}

	min_w := config.min_width > 0 ? config.min_width : 280
	max_w := config.max_width > 0 ? config.max_width : 560
	shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)

	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.fit(min = min_w, max = max_w),
		height           = sati.fit(),
		padding          = sati.insets(24),
		child_gap        = 16,
		color            = s.surface_container_high,
		corner_radius    = shape_corners(.Extra_Large),
		shadow           = shadows[:shadow_count],
		consume_pointer  = true,
	}, "surface", ctx) {
		sati.close_box(ctx)
		return false
	}

	if len(config.title) > 0 {
		text(config.title, .Headline_Small, s.on_surface, ctx = ctx)
	}
	return true
}

// M3 Full-Screen Dialog: fills the entire viewport with a 56dp top header (close X, title, primary action)
// and a scrollable body area. Closes on X click or Escape.
@(private)
close_fullscreen_dialog_if :: proc(
	open: ^bool,
	title: string,
	action_label: string = "Save",
	action_clicked: ^bool = nil,
	id: sati.ID = "m3_fs_dialog",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {
		sati.close_box(ctx)
		sati.close_box(ctx)
	}
}

@(deferred_in_out = close_fullscreen_dialog_if)
fullscreen_dialog :: proc(
	open: ^bool,
	title: string,
	action_label: string = "Save",
	action_clicked: ^bool = nil,
	id: sati.ID = "m3_fs_dialog",
	ctx: ^sati.Context = nil,
) -> bool {
	if open == nil || !open^ {return false}
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		open^ = false
		sati.request_frame(ctx)
		return false
	}
	s := scheme(ctx)
	if !sati.open_rich_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		color            = s.surface,
		consume_pointer  = true,
		floating = {
			anchor           = .Viewport,
			target_alignment = {.Start, .Start},
			self_alignment   = {.Start, .Start},
			z_index          = 102,
		},
	}, id, ctx) {
		return false
	}
	if sati.box({
		width     = sati.grow(),
		height    = sati.fixed(56),
		padding   = {left = 8, right = 12},
		child_gap = 8,
		alignment = {.Start, .Center},
		color     = s.surface_container,
	}, "hdr", ctx) {
		if icon_button("✕", {variant = .Standard}, "close", ctx) {
			open^ = false
			sati.request_frame(ctx)
		}
		if sati.box({width = sati.grow()}, "t", ctx) {
			text(title, .Title_Large, s.on_surface, ellipsis = true, ctx = ctx)
		}
		if len(action_label) > 0 {
			if button(action_label, {variant = .Text}, "save", ctx) {
				if action_clicked != nil {action_clicked^ = true}
				open^ = false
				sati.request_frame(ctx)
			}
		}
	}
	divider(id = "d", ctx = ctx)
	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		padding          = sati.insets(24),
		child_gap        = 16,
		scroll           = {vertical = true},
		clip             = {vertical = true},
	}, "body", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

// M3 Snackbar: floating bottom-center inverse_surface bar with optional action button.
snackbar :: proc(
	message: string,
	action_label: string = "",
	id: sati.ID = "snackbar",
	ctx: ^sati.Context = nil,
) -> (action_clicked: bool) {
	s := scheme(ctx)
	shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)

	if sati.rich_box({
		width         = sati.fit(min = 288, max = 560),
		height        = sati.fit(min = 48),
		padding       = {left = 16, right = len(action_label) > 0 ? 8 : 16, top = 8, bottom = 8},
		child_gap     = 12,
		alignment     = {.Start, .Center},
		color         = s.inverse_surface,
		corner_radius = shape_corners(.Extra_Small),
		shadow        = shadows[:shadow_count],
		floating      = {
			anchor           = .Viewport,
			target_alignment = {.Center, .End},
			self_alignment   = {.Center, .End},
			offset           = {0, -24},
			z_index          = 90,
		},
	}, id, ctx) {
		if sati.box({width = sati.grow()}, "msg", ctx) {
			text(message, .Body_Medium, s.inverse_on_surface, wrap_mode = .Words, ctx = ctx)
		}
		if len(action_label) > 0 {
			if sati.rich_box({
				width         = sati.fit(),
				height        = sati.fixed(36),
				padding       = {left = 12, right = 12},
				alignment     = {.Center, .Center},
				corner_radius = shape_corners(.Extra_Small),
				clip          = {horizontal = true, vertical = true},
			}, "action", ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {}, ctx)
				if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
				draw_state_layer(el, resp, s.inverse_primary, false, ctx)
				text(action_label, .Label_Large, s.inverse_primary, ctx = ctx)
				action_clicked = resp.activated
			}
		}
	}
	return action_clicked
}
