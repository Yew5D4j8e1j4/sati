package main

import CLAY "../clay"
import sati "../sati"

render_frame :: proc() {
	{
		sati.box({
			layout = {
				sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
				padding = CLAY.PaddingAll(24),
				childGap = 20,
				layoutDirection = .TopToBottom,
			},
			gradient = sati.linear_gradient({0, 30, 55, 255}, {24, 66, 100, 255}, 90),
		}, CLAY.ID("root"))

		sati.text("Clay, one draw call", {
			textColor = FONT_COLOR,
			fontId = FONT_ID,
			fontSize = 28,
		})

		{
			sati.box({
				layout = {
					sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFit()},
					childGap = 12,
					childAlignment = {y = .Center},
					layoutDirection = .LeftToRight,
				},
			})

			{
				sati.box({
					layout = {sizing = {
						width = CLAY.SizingFixed(88), height = CLAY.SizingFixed(88),
					}},
					backgroundColor = {255, 230, 255, 255},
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
					layout = {sizing = {
						width = CLAY.SizingFixed(88), height = CLAY.SizingFixed(88),
					}},
					cornerRadius = CLAY.CornerRadiusAll(44),
					gradient = sati.linear_gradient({255, 230, 255, 255}, {104, 40, 148, 255}, 45),
				})
			}

			{
				sati.box({
					layout = {sizing = {
						width = CLAY.SizingFixed(88), height = CLAY.SizingFixed(88),
					}},
					backgroundColor = {48, 46, 84, 255},
					cornerRadius = {topLeft = 44, bottomRight = 44},
					borders = sati.borders(
						{inset = 0, width = sati.border_width_all(1), color = {255, 230, 255, 255}},
						{inset = 8, width = sati.border_width_all(2), color = {168, 166, 200, 255}},
					),
				})
			}

			{
				photo := sati.img("assets/Graves.png")
				photo_width, photo_height := sati.image_size(photo)
				if photo_width > 0 && photo_height > 0 {
					scale := min(120 / photo_width, 160 / photo_height)
					photo_width *= scale
					photo_height *= scale
				} else {
					photo_width, photo_height = 120, 160
				}

				sati.box({
					layout = {sizing = {
						width = CLAY.SizingFixed(photo_width),
						height = CLAY.SizingFixed(photo_height),
					}},
					cornerRadius = CLAY.CornerRadiusAll(12),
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
				layout = {
					sizing = {width = CLAY.SizingFixed(340)},
					padding = CLAY.PaddingAll(14),
				},
				backgroundColor = {48, 46, 84, 255},
				cornerRadius = CLAY.CornerRadiusAll(12),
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
				layout = {
					sizing = {width = CLAY.SizingFixed(160), height = CLAY.SizingFixed(44)},
					childAlignment = {x = .Center, y = .Center},
				},
				cornerRadius = CLAY.CornerRadiusAll(8),
				backgroundColor = {48, 46, 84, 255},
				color_hovered = {80, 76, 128, 255},
				color_pressed = {104, 40, 148, 255},
			})
			sati.text("Button", {
				textColor = FONT_COLOR,
				fontId = FONT_ID,
				fontSize = 18,
			})
		}


	}
}
