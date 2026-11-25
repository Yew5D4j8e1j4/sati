package main

import sati "../sati"
import "core:math/rand"

button_colors := [?]sati.Color {
	{48, 46, 84, 255},
	{32, 109, 92, 255},
	{153, 59, 81, 255},
	{42, 93, 160, 255},
	{133, 75, 32, 255},
}
button_color_index: int

render_frame :: proc(/*I swear if u add a parameter to this again imma crash out*/) {
	{
		sati.box(
			{
				width = sati.grow(),
				height = sati.grow(),
				padding = sati.padding_all(24),
				child_gap = 20,
				layout_direction = .TopToBottom,
				gradient = sati.gradient_linear({0, 30, 55, 255}, {24, 66, 100, 255}, 90),
				clip = {
					vertical = true,
					horizontal = true,
					childOffset = sati.scroll_offset(sati.id("root")),
				},
			},
			sati.id("root"),
		)

		sati.text(
			"Clay, Odin, SDL3, StrawBerryyBreastMilk",
			{color = FONT_COLOR, font = sati.FONT_DEFAULT, font_size = 28},
		)

		draw_animation_demo()

		draw_wallpaper_viewer()

		{ 	// HBox
			sati.box(
				{child_gap = 12, child_alignment = {y = .Center}, layout_direction = .LeftToRight},
			)

			{
				sati.box(
					{
						width = sati.fixed(88),
						height = sati.fixed(88),
						background_color = {255, 230, 255, 255},
						borders = sati.borders(
							{
								inset = -3,
								width = sati.border_width_all(2),
								color = {255, 230, 255, 255},
							},
						),
						shadows = sati.shadows(
							{color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16},
						),
					},
				)
			}

			{
				sati.box(
					id = sati.id("circle"),
					config = {
						sizing = {width = sati.fixed(88), height = sati.fixed(88)},
						corner_radius = sati.corner_radius_all(44),
						gradient = sati.gradient_linear(
							{255, 230, 255, 255},
							{104, 40, 148, 255},
							45,
						),
					},
				)
			}

			{sati.box(
					{
						sizing = {width = sati.fixed(88), height = sati.fixed(88)},
						background_color = {48, 46, 84, 255},
						corner_radius = {topLeft = 44, bottomRight = 44},
						borders = sati.borders(
							{
								inset = 0,
								width = sati.border_width_all(1),
								color = {255, 230, 255, 255},
							},
							{
								inset = 8,
								width = sati.border_width_all(2),
								color = {168, 166, 200, 255},
							},
						),
					},
				)
			}

			{graves := sati.load_image("assets/Graves.png")
				sati.box(
					{
						image = graves,
						corner_radius = sati.corner_radius_all(12),
						sizing = sati.image_sizing(graves, 120, 160),
					},
				)
			}
			{graves := sati.load_image("assets/graves.jpg")
				sati.box(
					{
						image = graves,
						corner_radius = sati.corner_radius_all(6),
						sizing = sati.image_sizing(graves, 260.0, 260.0),
					},
				)
			}
			{magik  := sati.load_image("assets/magik.jpg")
				sati.box(
					{
						image = magik,
						corner_radius = sati.corner_radius_all(12),
						sizing = sati.image_sizing(magik, 120, 160),
					},
				)
			}
		} // HBox close

		{
			sati.box(
				{
					width = sati.fixed(340),
					padding = sati.padding_all(14),
					background_color = {48, 46, 84, 255},
					corner_radius = sati.corner_radius_all(12),
					borders = sati.borders(
						{
							inset = 0,
							width = sati.border_width_all(1),
							color = {255, 230, 255, 255},
						},
					),
					shadows = sati.shadows(
						{color = {0, 0, 0, 160}, blur = 20, spread = 2, inset = false},
					),
				},
			)

			sati.text(
				"Clay measures this paragraph once, then breaks it at word boundaries " +
				"to fit the card, so the renderer only draws whole lines.",
				{
					color = {255, 255, 255, 200},
					font = sati.FONT_DEFAULT,
					font_size = 15,
					line_height = 24,
					wrap_mode = .Words,
				},
			)
		}

		{
			sati.button(sati.id("demo_button"))
			sati.text("Button", {color = FONT_COLOR, font = sati.FONT_DEFAULT, font_size = 18})
		}

		{
			config := sati.button_config_default
			config.color = button_colors[button_color_index]
			config.color_hovered = config.color
			config.color_pressed = config.color

			if sati.button(sati.id("color"), "color", config) {
				offset := 1 + rand.int_max(len(button_colors) - 1)
				button_color_index = (button_color_index + offset) % len(button_colors)
			}
		}

	} // Root close
}
