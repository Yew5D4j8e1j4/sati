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

	base := sati.button_config_default
	base.width = sati.fixed(144)
	base.height = sati.fixed(48)
	text_style := sati.Text_Config{font_size = 16}
	{
		sati.box({layout_direction = .LeftToRight, child_gap = 10})

		if sati.button(fmt.tprintf("Count: %d", button_demo.count), base,
			"buttons.count", label_style = text_style) {
			button_demo.count += 1
			button_demo.status = "Count increased."
		}

		pill := base
		pill.corner_radius = sati.all(24)
		pill.border = sati.Border{width = 1, color = theme.color_accent}
		if button_demo.pinned {
			pill.color = mix(theme.color_surface, theme.color_accent, 0.30)
			pill.color_hovered = mix(theme.color_hovered, theme.color_accent, 0.36)
		}
		if sati.button(button_demo.pinned ? "Unpin" : "Pin", pill,
			"buttons.pin", label_style = text_style) {
			button_demo.pinned = !button_demo.pinned
			button_demo.status = button_demo.pinned ? "Pinned. Apply is now enabled." : "Unpinned. Apply is disabled."
		}

		colors := BUTTON_GRADIENTS[button_demo.color]
		a, b := colors[0], colors[1]
		cycle := base
		cycle.color = sati.gradient_linear(a, b, 22)
		cycle.color_hovered = sati.gradient_linear(mix(a, {255, 255, 255, 255}, 0.12),
			mix(b, {255, 255, 255, 255}, 0.12), 22)
		cycle.color_pressed = sati.gradient_linear(b, a, 22)
		cycle.shadow = sati.Shadow{color = with_alpha(b, 0.5), offset = {0, 3}, blur = 12}
		if sati.button("Cycle color", cycle, "buttons.color",
			label_style = {color = FONT_COLOR, font_size = 16}) {
			button_demo.color = (button_demo.color + 1) % len(BUTTON_GRADIENTS)
			button_demo.status = "Gradient changed."
		}

		apply := base
		apply.disabled = !button_demo.pinned
		apply.activate_on = .Release
		apply.color = mix(theme.color_surface, theme.color_primary, 0.25)
		apply.color_hovered = mix(theme.color_hovered, theme.color_primary, 0.30)
		if sati.button("Apply", apply, "buttons.apply", label_style = text_style) {
			button_demo.applied_count = button_demo.count
			button_demo.status = "Applied on release."
		}
	}

	{
		sati.box({layout_direction = .LeftToRight, child_gap = 10})

		photo := base
		photo.image = sati.load_image(wallpapers[button_demo.photo])
		photo.image_fit = .Cover
		photo.border = sati.Border{width = 1, color = theme.color_accent}
		{
			sati.button(photo, "buttons.photo")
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

		avatar := base
		avatar.icon = sati.load_image(BUTTON_AVATARS[button_demo.avatar])
		avatar.icon_size = 26
		avatar.corner_radius = sati.all(14)
		if sati.button("Swap avatar", avatar, "buttons.avatar", label_style = text_style) {
			button_demo.avatar = (button_demo.avatar + 1) % len(BUTTON_AVATARS)
			button_demo.status = "Foreground icon changed."
		}

		double := base
		double.color = sati.Solid_Color{}
		double.click_count = 2
		double.border = sati.borders(
			{width = 1, color = theme.color_border},
			{inset = 3, width = 1, color = theme.color_border},
		)
		if sati.button("Double-click", double, "buttons.double", label_style = text_style) {
			button_demo.status = "Shortcut activated. Enter works too."
		}

		reset := base
		reset.layout_direction = .TopToBottom
		reset.color = mix(theme.color_surface, {204, 36, 29, 255}, 0.18)
		reset.color_hovered = mix(theme.color_hovered, {204, 36, 29, 255}, 0.25)
		{
			sati.button(reset, "buttons.reset")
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
