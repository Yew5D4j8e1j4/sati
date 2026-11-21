package main

import sati "../sati"
import "core:math/rand"

button_colors := [?]sati.Color{
	{48, 46, 84, 255}, {32, 109, 92, 255}, {153, 59, 81, 255},
	{42, 93, 160, 255}, {133, 75, 32, 255},
}
button_color_index: int

render_frame :: proc() {
	{
		sati.box({
			sizing  = {width = sati.sizing_grow(), height = sati.sizing_grow()},
			padding = sati.all(24),
			child_gap = 20,
			layout_direction = .TopToBottom,
			gradient = sati.gradient_linear({0, 30, 55, 255}, {24, 66, 100, 255}, 90),
			clip = {vertical = true, horizontal = true, childOffset = sati.scroll_offset(sati.id("root"))}
		},  sati.id("root"))

		sati.text("Clay, one draw call", {
			color = FONT_COLOR,
			font = sati.FONT_DEFAULT,
			font_size = 28,
		})

		{
			sati.box({
				sizing = {width = sati.sizing_fit(), height = sati.sizing_fit()},
				child_gap = 12,
				child_alignment = {y = .Center},
				layout_direction = .LeftToRight,
			})

			{
				sati.box({
					sizing = {width = sati.sizing_fixed(88), height = sati.sizing_fixed(88)},
					background_color = {255, 230, 255, 255},
					borders = sati.borders({
						inset = -3,
						width = sati.all(2),
						color = {255, 230, 255, 255},
					}),
					shadows = sati.shadows({
						color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16,
					}),
				})
			}

			{   
				sati.box(id = sati.id("circle"), config = {
					sizing = {width = sati.sizing_fixed(88), height = sati.sizing_fixed(88)},
					corner_radius = sati.all(44),
					gradient = sati.gradient_linear({255, 230, 255, 255}, {104, 40, 148, 255}, 45),
				})
			}

			{
				sati.box({
					sizing = {width = sati.sizing_fixed(88), height = sati.sizing_fixed(88)},
					background_color = {48, 46, 84, 255},
					corner_radius = sati.Corner_Radius{topLeft = 44, bottomRight = 44},
					borders = sati.borders(
						{inset = 0, width = sati.all(1), color = {255, 230, 255, 255}},
						{inset = 8, width = sati.all(2), color = {168, 166, 200, 255}},
					),
				})
			}

			{
				photo := sati.load_image("assets/Graves.png")
				photo_width, photo_height := sati.image_size(photo)
				if photo_width > 0 && photo_height > 0 {
					scale := min(120 / photo_width, 160 / photo_height)
					photo_width *= scale
					photo_height *= scale
				} else {
					photo_width, photo_height = 120, 160
				}

				sati.box({
					sizing = {
						width = sati.sizing_fixed(photo_width),
						height = sati.sizing_fixed(photo_height),
					},
					corner_radius = sati.all(12),
					image = photo,
					borders = sati.borders({
						inset = 0,
						color = {255, 230, 255, 255},
					}),
				})
			}
		}

		{
			sati.box({
				sizing = {width = sati.sizing_fixed(340)},
				padding = sati.all(14),
				background_color = {48, 46, 84, 255},
				corner_radius = sati.all(12),
				borders = sati.borders({
					inset = 0,
					width = sati.all(1),
					color = {255, 230, 255, 255},
				}),
				shadows = sati.shadows({
					color = {0, 0, 0, 160}, blur = 20, spread = 2, inset = false,
				}),
			})

			sati.text(
				"Clay measures this paragraph once, then breaks it at word boundaries " +
				"to fit the card, so the renderer only draws whole lines.",
				{
					color = {255, 255, 255, 155},
					font = sati.FONT_DEFAULT,
					font_size = 15,
					line_height = 24,
					wrap_mode = .Words,
				},
			)
		}

		{
			sati.button(sati.id("demo_button"))
			sati.text("Button", {
				color = FONT_COLOR,
				font = sati.FONT_DEFAULT,
				font_size = 18,
			})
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
