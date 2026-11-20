package main

import CLAY "../clay"
import sati "../sati"

render_frame :: proc() {
	{
		sati.box({
			sizing = {width = sati.sizing_grow(), height = sati.sizing_grow()},
			padding = CLAY.PaddingAll(24),
			child_gap = 20,
			layout_direction = .TopToBottom,
			gradient = sati.gradient_linear({0, 30, 55, 255}, {24, 66, 100, 255}, 90),
		}, CLAY.ID("root"))

		sati.text("Clay, one draw call", {
			textColor = FONT_COLOR,
			fontId = FONT_ID,
			fontSize = 28,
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
						width = sati.border_width_all(2),
						color = {255, 230, 255, 255},
					}),
					shadows = sati.shadows({
						color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16,
					}),
				})
			}

			{
				sati.box({
					sizing = {width = sati.sizing_fixed(88), height = sati.sizing_fixed(88)},
					corner_radius = CLAY.CornerRadiusAll(44),
					gradient = sati.gradient_linear({255, 230, 255, 255}, {104, 40, 148, 255}, 45),
				})
			}

			{
				sati.box({
					sizing = {width = sati.sizing_fixed(88), height = sati.sizing_fixed(88)},
					background_color = {48, 46, 84, 255},
					corner_radius = {topLeft = 44, bottomRight = 44},
					borders = sati.borders(
						{inset = 0, width = sati.border_width_all(1), color = {255, 230, 255, 255}},
						{inset = 8, width = sati.border_width_all(2), color = {168, 166, 200, 255}},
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
					corner_radius = CLAY.CornerRadiusAll(12),
					image = {imageData = photo},
					borders = sati.borders({
						inset = 0,
						width = {},
						color = {255, 230, 255, 255},
					}),
				})
			}
		}

		{
			sati.box({
				sizing = {width = sati.sizing_fixed(340)},
				padding = CLAY.PaddingAll(14),
				background_color = {48, 46, 84, 255},
				corner_radius = CLAY.CornerRadiusAll(12),
				borders = sati.borders({
					inset = 0,
					width = sati.border_width_all(1),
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
					textColor = {168, 166, 200, 255},
					fontId = FONT_ID,
					fontSize = 15,
					lineHeight = 24,
					wrapMode = .Words,
				},
			)
		}

		{
			sati.button(CLAY.ID("demo_button"), {
				sizing          = {width = sati.sizing_fixed(160), height = sati.sizing_fixed(44)},
				child_alignment = {x = .Center, y = .Center},
				corner_radius   = CLAY.CornerRadiusAll(8),
				color           = { 48,  46,  84, 255},
				color_hovered   = { 80, 176, 128, 255},
				color_pressed   = {104,  40, 148, 255},
			})
			sati.text("Button", {
				textColor = FONT_COLOR,
				fontId = FONT_ID,
				fontSize = 18,
			})
		}


	}
}
