package main

import sati "../sati"
import SDL "vendor:sdl3"

WINDOW_WIDTH  :: 900
WINDOW_HEIGHT :: 600
FONT_ID       :: 0
FONT_COLOR    :: [4]f32{255, 255, 255, 255}
FONT_PATH     :: "assets/NotoSans-Regular.ttf"

main :: proc() {
	if sati.init({ title = "Sati", width = WINDOW_WIDTH, height = WINDOW_HEIGHT,}) != .None {
		return
	}
	defer sati.deinit()

	_, font_error := sati.load_font({path = FONT_PATH})
	if font_error != .None {
		return
	}

	previous := SDL.GetTicksNS()
	running := true
	for running {
		event: SDL.Event
		for SDL.PollEvent(&event) {
			if event.type == .KEY_UP && event.key.scancode == .ESCAPE {
				running = false
			}
			sati.feed_event(&event)
		}
		if !running { break }

		
		now := SDL.GetTicksNS()
		delta_time_seconds := f32(now - previous) / 1_000_000_000
		previous = now

		if !sati.begin_frame(delta_time_seconds) { break }
		render_frame()
		if !sati.end_frame() { break }

		free_all(context.temp_allocator)
	}
}
