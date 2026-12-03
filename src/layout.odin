package main

import sati "../sati"
import SDL "../sati/vendor/sdl3"

test_window_transparent: Maybe(bool) // Unset when the window doesn't support transparency.

render_frame :: proc(ui: ^sati.Context) {
	sati.box({width = sati.grow(), height = sati.grow(), padding = 24, child_gap = 20,
		layout_direction = .TopToBottom, color = sati.linear_gradient({0, 30, 55, 255}, {24, 66, 100, 255}, 90)}, ui = ui)
	sati.text("Clay, Odin, SDL3, StrawBerryyBreastMilk", {font_size = 28, color = {255, 255, 255, 255}}, ui = ui)
	{
		sati.box({child_gap = 12, child_alignment = {y = .Center}}, ui = ui)
		{sati.box({width = 88, height = 88, color = {255, 230, 255, 255},
			border = sati.Border{inset = -3, width = 2, color = sati.RGBA{255, 230, 255, 255}},
			shadow = sati.Shadow{color = sati.RGBA{0, 0, 0, 160}, offset = {0, 6}, blur = 16}}, ui = ui)}
		{sati.box({width = 88, height = 88, corner_radius = 44,
			color = sati.linear_gradient({255, 230, 255, 255}, {104, 40, 148, 255}, 45)}, ui = ui)}
		rings := [?]sati.Border{
			{width = 1, color = sati.RGBA{255, 230, 255, 255}},
			{inset = 8, width = 2, color = sati.RGBA{168, 166, 200, 255}},
		}
		{sati.box({width = 88, height = 88, color = {48, 46, 84, 255},
			corner_radius = {topLeft = 44, bottomRight = 44},
			border = rings[:]}, ui = ui)}
		for image in gallery_images {
			{sati.box({image = image, sizing = sati.image_fit(image, 160, 160, ui = ui), corner_radius = 12}, ui = ui)}
		}
	}
	sati.button("Button", ui = ui)
	if sati.button("Open Test Window", id = "gallery.test_window", ui = ui) {open_test_window()}
}

open_test_window :: proc() {
	if sati.get_window_id(&test_window_ui) != 0 {
		sati.raise_window(&test_window_ui)
		return
	}
	options := sati.Window_Options{fps = -1, gpu = .Integrated}
	when ODIN_OS == .Linux && SDL.SDL3_BUNDLED {
		options.window_flags = SDL.WindowFlags{.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT}
	}
	err := sati.open_window(build_test_window, "Test Window", 360, 220, options, ui = &test_window_ui)
	if options.window_flags != nil && (err == .Window_Create || err == .Renderer_Init) {
		options.window_flags = nil
		err = sati.open_window(build_test_window, "Test Window", 360, 220, options, ui = &test_window_ui)
	}
	if err != .None {return}
	test_window_transparent = nil
	if options.window_flags != nil {test_window_transparent = false}
	if _, err := sati.load_font("assets/DwellerNerd-Regular.ttf", ui = &test_window_ui); err != .None {
		sati.close_window(&test_window_ui)
	}
}

build_test_window :: proc(ui: ^sati.Context) {
	transparent := test_window_transparent.? or_else false
	background: sati.RGBA = {24, 40, 62, 255}
	if transparent {background.a = 0}
	sati.box({width = sati.grow(), height = sati.grow(), padding = 24, child_gap = 12,
		layout_direction = .TopToBottom, color = background}, ui = ui)
	sati.text("Test Window", {font_size = 24, color = {255, 255, 255, 255}}, ui = ui)
	if sati.button("Toggle transparency", {activate_on = .Press}, id = "test_window.transparency", ui = ui) {
		test_window_transparent = !transparent
		sati.request_frame(ui)
	}
	if sati.button("Close", ui = ui) {sati.close_window(ui)}
}
