package main

import sati "../sati"
import SDL "vendor:sdl3"

WINDOW_WIDTH :: 900
WINDOW_HEIGHT :: 600
FONT_COLOR :: sati.Solid_Color{255, 255, 255, 255}
FONT_PATH :: "assets/NotoSans-Regular.ttf"

main :: proc() {
	if sati.init(
		   {
			   title = "Sati",
			   width = WINDOW_WIDTH,
			   height = WINDOW_HEIGHT,
			   vulkan_driver = "/usr/share/vulkan/icd.d/radeon_icd.json",
			   show_before_first_frame = true,
		   },
	   ) !=
	   .None {return}
	defer sati.deinit()

	_, font_error := sati.load_font({path = FONT_PATH})
	if font_error != .None {return}

	running := true
	for running {
		event: SDL.Event
		for SDL.PollEvent(&event) {
			if event.type == .KEY_UP && event.key.scancode == .ESCAPE {running = false}
			sati.feed_event(&event)
		}
		if !running {break}

		if !sati.frame_begin() {break}
		render_frame()
		if !sati.frame_end() {break}

		free_all(context.temp_allocator)
	}
}
