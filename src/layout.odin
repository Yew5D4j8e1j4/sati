package main

import sati "../sati"
import SDL "../sati/vendor/sdl3"

test_window_transparent: bool

render_frame :: proc(ui_context: ^sati.Context) {
	sati.box({width = sati.grow(), height = sati.grow(), padding = sati.insets(24), child_gap = 20,
		layout_direction = .TopToBottom, color = sati.linear_gradient({0, 0.01298303, 0.03820437, 1}, {0.00913406, 0.05448028, 0.12743768, 1}, 90)}, ui_context = ui_context)
	sati.text("Clay, Odin, SDL3, StrawBerryyBreastMilk", {font_size = 28, color  = {1, 1, 1, 1}}, ui_context = ui_context)
	{
		sati.box({child_gap = 12, alignment = {y = .Center}}, ui_context = ui_context)
		{sati.box({width = sati.fixed(88), height = sati.fixed(88), color = {1, 0.79129794, 1, 1},
			border = {{inset = -3, width = sati.insets(2), color = sati.RGBA{1, 0.79129794, 1, 1}}},
			shadow = {{color = sati.RGBA{0, 0, 0, 0.62745098}, offset = {0, 6}, blur = 16}}}, ui_context = ui_context)}
		{sati.box({width = sati.fixed(88), height = sati.fixed(88), corner_radius = sati.corners(44),
			color = sati.linear_gradient({1, 0.79129794, 1, 1}, {0.13843162, 0.02121901, 0.29613827, 1}, 45)}, ui_context = ui_context)}
		rings := [?]sati.Border{
			{width = sati.insets(1), color = sati.RGBA{1, 0.79129794, 1, 1}},
			{inset = 8, width = sati.insets(2), color = sati.RGBA{0.39157248, 0.38132601, 0.57758044, 1}},
		}
		{sati.box({width = sati.fixed(88), height = sati.fixed(88), color = {0.02955683, 0.02732089, 0.08865559, 1},
			corner_radius = {top_left = 44, bottom_right = 44},
			border = rings[:]}, ui_context = ui_context)}
		for image in gallery_images {
			{sati.box({image = image, sizing = sati.image_fit(image, 160, 160, ui_context = ui_context), corner_radius = sati.corners(12)}, ui_context = ui_context)}
		}
	}
	sati.button("Button")
	if sati.button("Open Test Window", id = "gallery.test_window", ui_context = ui_context) {open_test_window()}
}

open_test_window :: proc() {
	if sati.get_window_id(&test_window_context) != 0 {
		sati.raise_window(&test_window_context)
		return
	}
	options := sati.WINDOW_DEFAULT
	options.gpu = .Integrated
	options.gamepad_navigation = true
	when ODIN_OS == .Linux && SDL.SDL3_BUNDLED {
		options.window_flags = SDL.WindowFlags{.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT}
	}
	err := sati.open_window(build_test_window, "Test Window", 360, 220, options, ui_context = &test_window_context)
	if .TRANSPARENT in options.window_flags && (err == .Window_Create || err == .Renderer_Init) {
		options.window_flags -= {.TRANSPARENT}
		err = sati.open_window(build_test_window, "Test Window", 360, 220, options, ui_context = &test_window_context)
	}
	if err != .None {return}
	test_window_transparent = false
	if _, font_err := sati.load_font("assets/DwellerNerd-Regular.ttf", ui_context = &test_window_context); font_err != .None {
		sati.close_window(&test_window_context)
	}
}

build_test_window :: proc(ui_context: ^sati.Context) {
	transparent := test_window_transparent
	background: sati.RGBA = {0.00913406, 0.02121901, 0.04817182, 1}
	if transparent {background.a = 0}
	sati.box({width = sati.grow(), height = sati.grow(), padding = sati.insets(24), child_gap = 12,
		layout_direction = .TopToBottom, color = background}, ui_context = ui_context)
	sati.text("Test Window", {font_size = 24, color = {1, 1, 1, 1}}, ui_context = ui_context)
	toggle := sati.BUTTON_DEFAULT
	toggle.activate_on = .Press
	if sati.button("Toggle transparency", toggle, id = "test_window.transparency", ui_context = ui_context) {
		test_window_transparent = !transparent
		sati.request_frame(ui_context)
	}
	if sati.button("Close", ui_context = ui_context) {sati.close_window(ui_context)}
}
