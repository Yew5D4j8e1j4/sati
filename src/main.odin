package main

import sati "../sati"
import SDL "vendor:sdl3"

WINDOW_WIDTH :: 900
WINDOW_HEIGHT :: 600
FONT_COLOR :: sati.Solid_Color{255, 255, 255, 255}
FONT_PATH :: "assets/JetBrainsMonoNerdFont-Regular.ttf"
NOTO_FONT_PATH :: "assets/NotoSans-Regular.ttf"

main :: proc() {
	if sati.init(
		   {
			   title  = "Sati",
			   width  = WINDOW_WIDTH,
			   height = WINDOW_HEIGHT,
			   gpu = .Integrated,
			   show_before_first_frame = true,
		   },
	   ) !=
	   .None {return}
	defer sati.deinit()

	primary, font_error := sati.load_font({path = FONT_PATH})
	noto, noto_error := sati.load_font({path = NOTO_FONT_PATH})
	if font_error != .None {
		if noto_error != .None {return}
		primary = noto
	} else if noto_error == .None {
		_ = sati.font_fallback_add(primary, noto)
	}
	if symbols, error := sati.load_font({path = "assets/NotoSansSymbols2-UI-Subset.ttf"}); error == .None {
		_ = sati.font_fallback_add(primary, symbols)
	}

	running := true
	for running {
		event: SDL.Event
		for SDL.PollEvent(&event) {
			sati.feed_event(&event)
		}
		if !running {break}

		if !sati.frame_begin() {break}
		render_frame()
		if !sati.frame_end() {break}

		free_all(context.temp_allocator)
	}
}
