package main

import sati "../sati"

render_frame :: proc() {
	sati.box({width = sati.grow(), height = sati.grow(), padding = 24, child_gap = 20,
		layout_direction = .TopToBottom, color = sati.linear_gradient({0, 30, 55, 255}, {24, 66, 100, 255}, 90)})
	sati.text("Clay, Odin, SDL3, StrawBerryyBreastMilk", {font_size = 28, color = sati.RGBA{255, 255, 255, 255}})
	{
		sati.box({child_gap = 12, child_alignment = {y = .Center}})
		{sati.box({width = 88, height = 88, color = sati.RGBA{255, 230, 255, 255},
			border = sati.Border{inset = -3, width = 2, color = sati.RGBA{255, 230, 255, 255}},
			shadow = sati.Shadow{color = sati.RGBA{0, 0, 0, 160}, offset = {0, 6}, blur = 16}})}
		{sati.box({width = 88, height = 88, corner_radius = 44,
			color = sati.linear_gradient({255, 230, 255, 255}, {104, 40, 148, 255}, 45)})}
		rings := [?]sati.Border{
			{width = 1, color = sati.RGBA{255, 230, 255, 255}},
			{inset = 8, width = 2, color = sati.RGBA{168, 166, 200, 255}},
		}
		{sati.box({width = 88, height = 88, color = sati.RGBA{48, 46, 84, 255},
			corner_radius = sati.Corner_Radius{topLeft = 44, bottomRight = 44},
			border = rings[:]})}
		for image in gallery_images {
			{sati.box({image = image, sizing = sati.fit_image_size(image, 160, 160), corner_radius = 12})}
		}
	}
	_ = sati.button("Button", id = "gallery.button")
}
