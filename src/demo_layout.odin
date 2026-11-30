package main

import sati "../sati"

demo_show_examples: bool
demo_gallery_page: int

render_frame :: proc(/*I swear if u add a parameter to this again imma crash out*/) {
	if demo_show_examples {
		draw_demo_examples()
		return
	}
	sati.scrollpane({
		width = sati.grow(), height = sati.grow(), padding = 24, child_gap = 20,
		layout_direction = .TopToBottom, color = sati.theme_get().color_background,
	}, "showcase")
	{
		sati.box({child_gap = 8}, "showcase.navigation")
		for name, page in ([6]string{"Buttons", "Controls", "Navigation", "Overlays", "Rows", "Inputs"}) {
			if sati.button(name, {variant = .Ghost, selected = demo_gallery_page == page},
				sati.id_child("showcase.navigation", "page", u32(page))) {demo_gallery_page = page}
		}
		if sati.button("Other demos", {variant = .Ghost}, "showcase.examples") {demo_show_examples = true}
	}
	switch demo_gallery_page {
	case 0: draw_button_demo()
	case 1:
		sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "controls-gallery")
		draw_choice_gallery()
		draw_range_gallery()
	case 2: draw_navigation_gallery()
	case 3: draw_overlay_gallery()
	case 4: draw_rows_gallery()
	case 5: draw_input_gallery()
	}
}

draw_demo_examples :: proc() {
	{
		sati.scrollpane(
			{
				width     = sati.grow(),
				height 	  = sati.grow(),
				padding   = 24,
				child_gap = 20,
				layout_direction = .TopToBottom,
				color = sati.theme_get().color_background,
				horizontal = true,
				bars = false,
			},
			"root",
		)

		if sati.button("Button gallery", {variant = .Ghost}, "root.gallery") {demo_show_examples = false}

		sati.text(
			"Clay, Odin, SDL3, StrawBerryyBreastMilk",
			{color = FONT_COLOR, font = mono_font, font_size = 28},
		)

		draw_button_examples()

		draw_widget_demo()

		{ 	// HBox
			sati.box(
				{child_gap = 12, child_alignment = {y = .Center}, layout_direction = .LeftToRight},
			)

			{
				sati.box(
					{
						width = sati.fixed(88),
						height = sati.fixed(88),
						color = {255, 230, 255, 255},
						border = sati.borders(
							{
								inset = -3,
								width = 2,
								color = {255, 230, 255, 255},
							},
						),
						shadow = sati.shadows(
							{color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16},
						),
					},
				)
			}

			{
				sati.box(
					id = "circle",
					config = {
						sizing = {width = sati.fixed(88), height = sati.fixed(88)},
						corner_radius = sati.all(44),
						color = sati.gradient_linear(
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
						color = {48, 46, 84, 255},
						corner_radius = sati.Corner_Radius{topLeft = 44, bottomRight = 44},
						border = sati.borders(
							{
								inset = 0,
								width = 1,
								color = {255, 230, 255, 255},
							},
							{
								inset = 8,
								width = 2,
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
						corner_radius = sati.all(12),
						sizing = sati.image_sizing(graves, 120, 160),
					},
				)
			}
			{graves := sati.load_image("assets/graves.jpg")
				sati.box(
					{
						image = graves,
						corner_radius = sati.all(6),
						sizing = sati.image_sizing(graves, 260.0, 260.0),
					},
				)
			}
			{magik  := sati.load_image("assets/magik.jpg")
				sati.box(
					{
						image = magik,
						corner_radius = sati.all(12),
						sizing = sati.image_sizing(magik, 120, 160),
					},
				)
			}
		} // HBox close

		{
			sati.box(
				{
					width = sati.fixed(340),
					padding = sati.all(14),
					color = {48, 46, 84, 255},
					corner_radius = sati.all(12),
					border = sati.borders(
						{
							inset = 0,
							width = 1,
							color = {255, 230, 255, 255},
						},
					),
					shadow = sati.shadows(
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

	} // Root close
}
