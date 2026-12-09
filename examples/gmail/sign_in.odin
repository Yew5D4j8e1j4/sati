package main

import sati "../../src"
import "core:math"

GOOGLE_SIGN_IN_FONT :: #load("assets/GoogleSans-SignIn.ttf")
sign_in_font: sati.Font = sati.DEFAULT_FONT
sign_in_logo: sati.Image_Handle
sign_in_account := -1
sign_in_picker: bool
sign_in_query: [dynamic]u8
sign_in_notice: string

gmail_init_sign_in :: proc(ctx: ^sati.Context = nil) {
	if font, err := sati.load_font_data(GOOGLE_SIGN_IN_FONT, 16, ctx); err == .None {
		sign_in_font = font
	}
	sign_in_logo = sati.load_image("examples/gmail/assets/Google-G-Sign-In.png", ctx = ctx)
}

gmail_reset_sign_in :: proc() {
	sign_in_account = -1
	sign_in_picker = false
	sign_in_notice = ""
}

gmail_sign_in :: proc(ctx: ^sati.Context) {
	bg, surface, ink := gmail_color(0xf0f4f9), gmail_color(0xffffff), gmail_color(0x1f1f1f)
	muted, blue := gmail_color(0x444746), gmail_color(0x0b57d0)
	viewport := sati.get_viewport_size(ctx)
	safe := sati.get_safe_area_insets(ctx)
	available := viewport.x - safe.left - safe.right
	wide := available >= 960 && available > viewport.y
	width: f32 = wide ? (available >= 1600 ? 1040 : 840) : min(480, available)
	padding: f32 = wide ? 36 : 24
	column := wide ? sati.fixed((width - 2 * padding - 48) * 0.5) : sati.grow()
	card_h: f32 = wide ? 384 : 528
	{
		sati.box({
			width = sati.grow(), height = sati.grow(),
			padding = {left = safe.left, top = safe.top, right = safe.right, bottom = safe.bottom},
			color = bg, alignment = {x = .Center, y = .Center},
		}, "sign_in", ctx)
		sati.scroll_pane({
			width = sati.grow(), height = sati.grow(), padding = {top = 16, bottom = 16},
			layout_direction = .TopToBottom, alignment = {x = .Center, y = .Center}, scroll = {vertical = true},
		}, "sign_in_page", ctx)
		{
			sati.box({
				width = sati.fixed(width), height = sati.fit(min = card_h),
				padding = sati.insets(padding), child_gap = 24, layout_direction = .TopToBottom,
				color = surface, corner_radius = sati.corners(28),
			}, "sign_in_card", ctx)
			{
				ready := sati.get_image_status(sign_in_logo, ctx) == .Ready
				sati.box({
					width = sati.fixed(48), height = sati.fixed(48),
					image = ready ? sign_in_logo : sati.INVALID_IMAGE_HANDLE,
				}, "google_g", ctx)
				if !ready {gmail_sign_in_mark(ctx)}
			}
			{
				sati.box({
					width = sati.grow(), child_gap = wide ? 48 : 32,
					layout_direction = wide ? .LeftToRight : .TopToBottom,
				}, "sign_in_content", ctx)
				{
					sati.box({width = column, layout_direction = .TopToBottom, child_gap = 16}, nil, ctx)
					title_size: u16 = available >= 1600 && wide ? 44 : (wide ? 36 : 32)
					sati.text("Sign in", {font = sign_in_font, font_size = title_size, color = ink}, ctx)
					sati.text("to continue to Gmail", {font = sign_in_font, font_size = 16, color = ink}, ctx)
				}
				{
					sati.box({
						width = column, child_gap = 4,
						layout_direction = .TopToBottom,
					}, "sign_in_fields", ctx)
					{
						border := [1]sati.Border{{width = sati.insets(sign_in_picker ? 2 : 1), color = sign_in_picker ? blue : gmail_color(0x747775)}}
						sati.box({
							width = sati.grow(), height = sati.fixed(56), padding = {left = 15, right = 15},
							alignment = {y = .Center}, corner_radius = sati.corners(4), border = border[:],
						}, "demo_email", ctx)
						response := sati.interact({}, {}, ctx)
						if response.hovered {sati.set_cursor(.Pointer, ctx)}
						if response.activated {sign_in_picker = !sign_in_picker; sign_in_notice = ""}
						if response.focused {
							sati.draw_rect({0, 0, 1, 1}, gmail_color(0xf0f4f9), sati.corners(4), .Normalized, .Background, ctx)
						}
						value := sign_in_account < 0 ? "Email or phone" : demo_accounts[sign_in_account].email
						sati.text(value, {font = sign_in_font, font_size = 16, color = sign_in_account < 0 ? muted : ink}, ctx)
					}
					if gmail_sign_in_button("Forgot email?", "forgot_email", blue, ctx, horizontal = 0) {sign_in_picker = true}
					{sati.box({height = sati.fixed(22)}, nil, ctx)}
					sati.text("Offline Gmail demo. Select a demo account; no password is needed.",
						{font = sign_in_font, font_size = 14, color = muted, wrap_mode = .Words}, ctx)
					if sign_in_notice != "" {
						sati.text(sign_in_notice, {font = sign_in_font, font_size = 13, color = blue, wrap_mode = .Words}, ctx)
					}
					{sati.box({height = sati.fixed(20)}, nil, ctx)}
					{
						sati.box({width = sati.grow(), child_gap = 16, layout_direction = .LeftToRight, alignment = {x = .End}}, nil, ctx)
						if gmail_sign_in_button("Create account", "create_account", blue, ctx) {
							sign_in_notice = "This demo has two preconfigured accounts."
							sign_in_picker = true
						}
						if gmail_sign_in_button("Next", "sign_in_next", blue, ctx, primary = true) {
							if sign_in_account >= 0 {
								gmail_switch_account(sign_in_account)
							} else {
								sign_in_picker = true
							}
						}
					}
					if sign_in_picker {
						gmail_sign_in_accounts(width, wide, surface, ink, blue, ctx)
					}
				}
			}
		}
		{
			sati.box({
				width = sati.fixed(width), padding = {left = 16, right = 12, top = 8, bottom = 8},
				layout_direction = .LeftToRight, alignment = {x = .Space_Between, y = .Center},
			}, "sign_in_footer", ctx)
			sati.text("English (United States)", {font = sign_in_font, font_size = 12, color = ink}, ctx)
			{
				sati.box({layout_direction = .LeftToRight}, "sign_in_footer_links", ctx)
				if gmail_sign_in_button("Help", "sign_in_help", ink, ctx, font_size = 12) {
					sign_in_notice = "Choose one of the two demo emails, then select Next."
				}
				if gmail_sign_in_button("Privacy", "sign_in_privacy", ink, ctx, font_size = 12) {
					sign_in_notice = "This screen uses local fixtures and does not send account information."
				}
				if gmail_sign_in_button("Terms", "sign_in_terms", ink, ctx, font_size = 12) {
					sign_in_notice = "This is an offline demo with fictional mailboxes."
				}
			}
		}
	}
}

gmail_sign_in_button :: proc(label: string, id: sati.ID, ink: sati.RGBA, ctx: ^sati.Context,
	primary := false, font_size: u16 = 14, horizontal: f32 = 10,
) -> bool {
	sati.box({
		height = sati.fixed(40), padding = {left = primary ? 24 : horizontal, right = primary ? 24 : horizontal},
		alignment = {x = .Center, y = .Center}, color = primary ? ink : sati.RGBA{},
		corner_radius = sati.corners(20),
	}, id, ctx)
	response := sati.interact({}, {}, ctx)
	if response.hovered {sati.set_cursor(.Pointer, ctx)}
	if response.hovered || response.focused {
		fill := primary ? sati.RGBA{1, 1, 1, 0.15} : gmail_color(0xe8f0fe)
		sati.draw_rect({0, 0, 1, 1}, fill, sati.corners(20), .Normalized, .Background, ctx)
	}
	sati.text(label, {font = sign_in_font, font_size = font_size, color = primary ? gmail_color(0xffffff) : ink}, ctx)
	return response.activated
}

gmail_sign_in_accounts :: proc(width: f32, wide: bool, surface, ink, blue: sati.RGBA, ctx: ^sati.Context) {
	config := sati.DEFAULT_PICKER
	config.popup.width = sati.fixed(wide ? (width - 120) / 2 : width - 48)
	config.popup.color = surface
	config.popup.corner_radius = sati.corners(8)
	config.popup.padding = sati.insets(4)
	border := [1]sati.Border{{width = sati.insets(1), color = gmail_color(0xdadce0)}}
	config.popup.border = border[:]
	config.input.color = surface
	config.input.text_color = ink
	config.input.colors.color_focus_border = blue
	config.input.font = sign_in_font
	config.input.placeholder = "Search demo accounts"
	config.row_height = 60
	config.row.padding = {left = 10, right = 10}
	config.row.child_gap = 12
	config.row.corner_radius = sati.corners(4)
	config.highlight = gmail_color(0xe8f0fe)
	config.empty_message = "No matching demo accounts"
	config.draw_option = gmail_draw_sign_in_account
	options: [len(DEMO_ACCOUNTS)]sati.Picker_Option
	for account, index in DEMO_ACCOUNTS {
		options[index] = {key = u64(index), label = account.name, detail = account.email}
	}
	chosen := sati.searchable_picker(
		&sign_in_picker, &sign_in_query, "demo_email", options[:],
		sign_in_account, config, "sign_in_accounts", ctx,
	)
	if chosen >= 0 {
		sign_in_account = chosen
		sign_in_notice = ""
	}
}

gmail_draw_sign_in_account :: proc(index: int, ctx: ^sati.Context) {
	account := demo_accounts[index]
	gmail_avatar(account.initial, gmail_color(0x0b57d0), 36, ctx)
	sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 2}, nil, ctx)
	sati.text(account.name, {font = sign_in_font, font_size = 15, color = gmail_color(0x1f1f1f)}, ctx)
	sati.text(account.email, {font = sign_in_font, font_size = 13, color = gmail_color(0x444746)}, ctx)
}

gmail_sign_in_mark :: proc(ctx: ^sati.Context) {
	to_radians :: f32(math.PI / 180)
	center := [2]f32{24, 24}
	blue := gmail_color(0x4285f4)
	sati.draw_arc(center, 19, 0, 46 * to_radians, blue, 9, ctx = ctx)
	sati.draw_arc(center, 19, 46 * to_radians, 101 * to_radians, gmail_color(0x34a853), 9, ctx = ctx)
	sati.draw_arc(center, 19, 147 * to_radians, 60 * to_radians, gmail_color(0xfbbc05), 9, ctx = ctx)
	sati.draw_arc(center, 19, 207 * to_radians, 105 * to_radians, gmail_color(0xea4335), 9, ctx = ctx)
	sati.draw_rect({24, 19.5, 23.5, 9}, blue, ctx = ctx)
}
