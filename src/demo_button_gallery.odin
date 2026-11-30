package main

import "core:fmt"
import sati "../sati"

button_preview_selected: bool
button_gallery_status := "Tab to focus. Hold Space or the mouse button to press."

draw_button_demo :: proc() {
	theme := sati.theme_get()
	heading := sati.widgets_get().button_font
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "button-gallery")
	sati.label("Button states", {font = heading, font_size = 30})
	sati.label("Feedback, focus and persistent selection.", {color = theme.color_text_muted})
	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}

	{
		sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 12})
		sati.label("Interactive preview", {font = heading, font_size = 14})
		icon := sati.load_image("assets/button-preview.png")
		{
			sati.box({
				width = sati.grow(), height = 96, color = theme.color_input, child_gap = 8,
				child_alignment = {x = .Center, y = .Center}, border = sati.Border{width = 1, color = theme.color_line},
			})
			if sati.button("Preview", {icon = icon, selected = button_preview_selected}, "button-gallery.preview") {
				button_preview_selected = !button_preview_selected
				button_gallery_status = button_preview_selected ? "Preview selected" : "Preview cleared"
			}
			sati.button("Unavailable", {disabled = true}, "button-gallery.unavailable")
		}
		sati.label(button_gallery_status, {font_size = 12, color = theme.color_text_muted, wrap_mode = .Words})
	}

	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
	{
		sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 12})
		sati.label("Action hierarchy", {font = heading, font_size = 14})
		for variant in ([4]sati.Button_Variant{.Primary, .Default, .Ghost, .Destructive}) {
			desc := BUTTON_ACTIONS[variant]
			{
				sati.box({
					width = sati.grow(), height = 56, padding = {left = 12, right = 12},
					child_alignment = {y = .Center},
					border = sati.Border{width = sati.Border_Width{bottom = 1}, color = theme.color_line},
				})
				{
					sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 2})
					sati.label(desc.name, {font = heading})
					sati.label(desc.description, {font_size = 11, color = theme.color_text_muted})
				}
				if sati.button(desc.action, {variant = variant}, sati.id_child("button-gallery", "action", u32(variant))) {
					button_gallery_status = desc.result
				}
			}
		}
	}
}

gallery_checked: bool
gallery_switch := true
gallery_radio: int

draw_choice_gallery :: proc() {
	theme := sati.theme_get()
	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
	sati.label("Selection controls", {font = sati.widgets_get().button_font, font_size = 14})
	sati.box({width = sati.grow(), padding = 16, color = theme.color_input, child_gap = 24,
		border = sati.Border{width = 1, color = theme.color_line}})
	sati.checkbox("Show guides", &gallery_checked, id = "gallery.check")
	sati.toggle("Live preview", &gallery_switch, id = "gallery.switch")
	{
		radio: sati.Radio_Scope
		sati.radio_group(&radio, 2, &gallery_radio, id = "gallery.radio")
		{sati.radio_item(&radio, 0); sati.label("Compact")}
		{sati.radio_item(&radio, 1); sati.label("Comfortable")}
	}
}

gallery_slider := f32(0.56)
gallery_vertical_slider := f32(0.35)
gallery_scroll := f32(68)
gallery_split := f32(0.45)

draw_range_gallery :: proc() {
	theme := sati.theme_get()
	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
	sati.label("Continuous controls", {font = sati.widgets_get().button_font, font_size = 14})
	{
		sati.box({width = sati.grow(), padding = 16, child_gap = 24, color = theme.color_input,
			child_alignment = {y = .Center}, border = sati.Border{width = 1, color = theme.color_line}})
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8})
			sati.label(fmt.tprintf("Level  %.0f%%", gallery_slider * 100))
			sati.slider(&gallery_slider, {width = sati.grow()}, "gallery.slider")
			sati.progress(gallery_slider, {width = sati.grow(), height = 4}, "gallery.progress")
			sati.label("Scroll position")
			sati.scrollbar(&gallery_scroll, 100, 300, {width = sati.grow()}, "gallery.scrollbar")
		}
		sati.slider(&gallery_vertical_slider, {height = 126, axis = .Vertical}, "gallery.vertical-slider")
	}
	{
		split: sati.Split_Scope
		sati.split_pane(&split, &gallery_split, {width = sati.grow(), height = 88, color = theme.color_background}, "gallery.split")
		for caption in ([2]string{"Left pane", "Right pane"}) {
			sati.split_section(&split)
			sati.box({width = sati.grow(), height = sati.grow(), color = theme.color_sidebar,
				child_alignment = {x = .Center, y = .Center}})
			sati.label(caption, {color = theme.color_text_secondary})
		}
	}
}

gallery_document: int
gallery_section: int
gallery_segment: int
GALLERY_DOCUMENTS := [5]string{"app.odin", "layout.odin", "theme.odin", "widgets.odin", "image.odin"}
GALLERY_SECTIONS := [3]string{"General", "Appearance", "Advanced"}
GALLERY_SEGMENTS := [3]string{"List", "Grid", "Details"}

draw_navigation_gallery :: proc() {
	theme := sati.theme_get()
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "navigation-gallery")
	sati.label("Navigation & tabs", {font = sati.widgets_get().button_font, font_size = 30})
	sati.label("Document tabs", {font = sati.widgets_get().button_font})
	disabled := [5]bool{false, false, true, false, false}
	sati.tabs(GALLERY_DOCUMENTS[:], &gallery_document, {
		kind = .Document, width = 370, item_width = 100, disabled_items = disabled[:],
	}, "gallery.documents")
	{sati.box({width = sati.grow(), height = 58, padding = 12, color = theme.color_input,
		border = sati.Border{width = 1, color = theme.color_line}, child_alignment = {y = .Center}})
	sati.label(GALLERY_DOCUMENTS[gallery_document], {font = mono_font, color = theme.color_text_secondary})}

	sati.label("Section tabs", {font = sati.widgets_get().button_font})
	sati.tabs(GALLERY_SECTIONS[:], &gallery_section, {width = 312}, "gallery.sections")
	sati.label(GALLERY_SECTIONS[gallery_section], {color = theme.color_text_secondary})

	sati.label("Segmented control", {font = sati.widgets_get().button_font})
	sati.tabs(GALLERY_SEGMENTS[:], &gallery_segment, {kind = .Segmented, width = 226, item_width = 72}, "gallery.segments")
	sati.label(GALLERY_SEGMENTS[gallery_segment], {color = theme.color_text_secondary})
}

Button_Action :: struct {
	name, description, action, result: string,
}

BUTTON_ACTIONS := [sati.Button_Variant]Button_Action{
	.Primary = {name = "Primary", description = "The main action.", action = "Apply changes", result = "Preview changes applied"},
	.Default = {name = "Default", description = "Ordinary actions.", action = "Preferences", result = "Preferences selected"},
	.Ghost = {name = "Ghost", description = "Low visual priority.", action = "Cancel", result = "Preview cancelled"},
	.Destructive = {name = "Destructive", description = "Destructive actions only.", action = "Delete file", result = "Delete preview activated"},
}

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
BUTTON_GRADIENTS := [?][2]sati.RGBA{
	{{78, 42, 139, 255}, {135, 48, 100, 255}},
	{{26, 88, 97, 255}, {38, 105, 60, 255}},
	{{135, 58, 53, 255}, {138, 80, 34, 255}},
}

draw_button_examples :: proc() {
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
			color = sati.RGBA{},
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

OVERLAY_CHOICES := [?]string{"Inter", "Unavailable font", "JetBrains Mono", "Noto Sans"}
OVERLAY_COMMANDS := [?]string{"Refresh preview", "Unavailable command", "Reset preview"}
OVERLAY_DISABLED := [?]bool{false, true, false, false}

gallery_overlay_choice: int
gallery_overlay_result := "Ready"
gallery_guides: bool
gallery_dropdown, gallery_menu, gallery_rich_menu: sati.Popup_State

draw_overlay_gallery :: proc() {
	theme := sati.theme_get()
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "overlay-gallery")
	sati.label("Floating surfaces", {font = sati.widgets_get().button_font, font_size = 30})
	{
		sati.box({width = sati.grow(), padding = 14, child_gap = 10, layout_direction = .TopToBottom,
			color = theme.color_input, border = sati.Border{width = 1, color = theme.color_line}})
		sati.label("Dropdown and menu", {font = sati.widgets_get().button_font})
		{
			sati.box({child_gap = 10})
			if sati.dropdown(OVERLAY_CHOICES[:], &gallery_overlay_choice, &gallery_dropdown,
				{width = 158, disabled_items = OVERLAY_DISABLED[:]}, "gallery.dropdown") {
				gallery_overlay_result = OVERLAY_CHOICES[gallery_overlay_choice]
			}
			if command := sati.menu("Commands", OVERLAY_COMMANDS[:], &gallery_menu,
				{disabled_items = OVERLAY_DISABLED[:3]}, "gallery.commands"); command >= 0 {
				gallery_overlay_result = OVERLAY_COMMANDS[command]
			}
		}
		sati.label(gallery_overlay_result, {color = theme.color_text_secondary})
	}
	{
		sati.box({width = sati.grow(), padding = 14, child_gap = 10, child_alignment = {y = .Center},
			color = theme.color_input, border = sati.Border{width = 1, color = theme.color_line}})
		sati.button("Preview details", id = "gallery.tooltip")
		sati.tooltip("Preview uses the selected typeface.", "gallery.tooltip")
	}
	{
		sati.box({width = sati.grow(), child_alignment = {x = .Right}})
		if sati.button("View options", id = "gallery.rich-menu") {sati.popup_open(&gallery_rich_menu, "gallery.rich-menu")}
		if sati.popup(&gallery_rich_menu, {width = 224, height = 120}) {
			values := [3]string{gallery_guides ? "On" : "Off", "100%", "Fit"}
			for name, index in ([3]string{"Toggle guides", "Reset zoom", "Fit preview"}) {
				if index == 2 {{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}}
				item := sati.id_child("gallery.rich-menu", "option", u32(index))
				if sati.button(sati.Button_Config{variant = .Ghost, width = sati.grow(), height = 28,
					padding = {left = 8, right = 8}, child_alignment = {x = .Left}}, item) != nil {
					sati.label(name, {font_size = 12})
					{sati.box({width = sati.grow(), height = 1})}
					sati.label(values[index], {font = mono_font, font_size = 11, color = theme.color_text_muted})
					if sati.activated(item) {
						if index == 0 {gallery_guides = !gallery_guides}
						gallery_overlay_result = name
						sati.popup_close(&gallery_rich_menu)
					}
				}
			}
		}
	}
}
