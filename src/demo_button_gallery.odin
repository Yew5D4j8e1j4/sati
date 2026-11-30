package main

import "core:fmt"
import sati "../sati"

Button_Demo :: struct {
	count:         int,
	applied_count: Maybe(int),
	pinned:        bool,
	color:         int,
	photo:         int,
	avatar:        int,
	status:        string,
}

button_demo: Button_Demo

BUTTON_AVATARS := [?]cstring{"assets/Graves.png", "assets/magik.jpg"}
BUTTON_GRADIENTS := [?][2]sati.Solid_Color{
	{{78, 42, 139, 255}, {135, 48, 100, 255}},
	{{26, 88, 97, 255}, {38, 105, 60, 255}},
	{{135, 58, 53, 255}, {138, 80, 34, 255}},
}

draw_button_demo :: proc() {
	theme := sati.theme_get()
	sati.box({
		padding = 16, child_gap = 12, layout_direction = .TopToBottom,
		corner_radius = 16, color = theme.color_background,
		border = sati.Border{width = 1, color = theme.color_border},
	}, "buttons.gallery")
	sati.label("Button gallery", {font_size = 22})

	text_style := sati.Text_Config{font_size = 16}
	{
		sati.box({layout_direction = .LeftToRight, child_gap = 10})

		if sati.button(fmt.tprintf("Count: %d", button_demo.count),
			id = "buttons.count", label_style = text_style) {
			button_demo.count += 1
			button_demo.status = "Count increased."
		}

		if sati.button(button_demo.pinned ? "Unpin" : "Pin", {
			corner_radius = 22,
			border = sati.Border{width = 1, color = theme.color_accent},
			color = button_demo.pinned ? sati.Color(mix(theme.color_surface, theme.color_accent, 0.30)) : nil,
			color_hovered = button_demo.pinned ? sati.Color(mix(theme.color_hovered, theme.color_accent, 0.36)) : nil,
		}, "buttons.pin", label_style = text_style) {
			button_demo.pinned = !button_demo.pinned
			button_demo.status = button_demo.pinned ? "Pinned. Apply is now enabled." : "Unpinned. Apply is disabled."
		}

		colors := BUTTON_GRADIENTS[button_demo.color]
		a, b := colors[0], colors[1]
		if sati.button("Cycle color", {
			color = sati.gradient_linear(a, b, 22),
			color_hovered = sati.gradient_linear(
				mix(a, {255, 255, 255, 255}, 0.12), mix(b, {255, 255, 255, 255}, 0.12), 22,
			),
			color_pressed = sati.gradient_linear(b, a, 22),
			shadow = sati.Shadow{color = with_alpha(b, 0.5), offset = {0, 3}, blur = 12},
		}, "buttons.color", label_style = {color = FONT_COLOR, font_size = 16}) {
			button_demo.color = (button_demo.color + 1) % len(BUTTON_GRADIENTS)
			button_demo.status = "Gradient changed."
		}

		if sati.button("Apply", {
			disabled = !button_demo.pinned,
			activate_on = .Release,
			color = mix(theme.color_surface, theme.color_primary, 0.25),
			color_hovered = mix(theme.color_hovered, theme.color_primary, 0.30),
		}, "buttons.apply", label_style = text_style) {
			button_demo.applied_count = button_demo.count
			button_demo.status = "Applied on release."
		}
	}

	{
		sati.box({layout_direction = .LeftToRight, child_gap = 10})

		{
			sati.button({
				image = sati.load_image(wallpapers[button_demo.photo]),
				image_fit = .Cover,
				border = sati.Border{width = 1, color = theme.color_accent},
			}, "buttons.photo")
			{
				sati.box({
					padding = sati.Padding{left = 8, right = 8, top = 2, bottom = 2},
					color = {24, 24, 24, 220}, corner_radius = 6,
				})
				sati.label("Next photo", {color = FONT_COLOR, font_size = 15})
			}
			if sati.activated() {
				button_demo.photo = (button_demo.photo + 1) % len(wallpapers)
				button_demo.status = "Background photo changed."
			}
		}

		if sati.button("Swap avatar", {
			icon = sati.load_image(BUTTON_AVATARS[button_demo.avatar]),
			icon_size = 26,
			corner_radius = 14,
		}, "buttons.avatar", label_style = text_style) {
			button_demo.avatar = (button_demo.avatar + 1) % len(BUTTON_AVATARS)
			button_demo.status = "Foreground icon changed."
		}

		if sati.button("Double-click", {
			color = sati.Solid_Color{},
			click_count = 2,
			border = sati.borders(
				{width = 1, color = theme.color_border},
				{inset = 3, width = 1, color = theme.color_border},
			),
		}, "buttons.double", label_style = text_style) {
			button_demo.status = "Shortcut activated. Enter works too."
		}

		{
			sati.button({
				layout_direction = .TopToBottom, height = 52,
				color = mix(theme.color_surface, {204, 36, 29, 255}, 0.18),
				color_hovered = mix(theme.color_hovered, {204, 36, 29, 255}, 0.25),
			}, "buttons.reset")
			sati.label("Reset", text_style)
			sati.label("All examples", {font_size = 12})
			if sati.activated() {button_demo = {status = "Gallery reset."}}
		}
	}

	hint := button_demo.status
	if len(hint) == 0 {hint = "Pin to enable Apply, or Tab through the controls."}
	if applied, ok := button_demo.applied_count.?; ok {
		hint = fmt.tprintf("%s   Applied count: %d", hint, applied)
	}
	sati.label(hint, {font_size = 14})
}
