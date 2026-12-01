package main

import sati "../sati"
import "core:os"
import SDL "vendor:sdl3"

WINDOW_WIDTH :: 900
WINDOW_HEIGHT :: 600
FONT_COLOR :: sati.RGBA{255, 255, 255, 255}
INTER_FONT_PATH :: "assets/Inter-Regular.ttf"
INTER_MEDIUM_PATH :: "assets/Inter-Medium.ttf"
MONO_FONT_PATH :: "assets/JetBrainsMonoNerdFont-Regular.ttf"
NOTO_FONT_PATH :: "assets/NotoSans-Regular.ttf"

mono_font: sati.Font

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
	input_gallery_init()
	defer input_gallery_deinit()

	primary, font_error := sati.load_font({path = INTER_FONT_PATH})
	if font_error != .None {
		primary, font_error = sati.load_font({path = NOTO_FONT_PATH})
		if font_error != .None {return}
	} else if noto, error := sati.load_font({path = NOTO_FONT_PATH}); error == .None {
		_ = sati.font_fallback_add(primary, noto)
	}
	when ODIN_OS == .Linux {
		for path in ([2]cstring{"/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc", "/usr/share/fonts/noto/NotoSansArabic-Regular.ttf"}) {
			if !os.is_file(string(path)) {continue}
			if fallback, error := sati.load_font({path = path}); error == .None {
				_ = sati.font_fallback_add(primary, fallback)
			}
		}
	}
	emoji, emoji_error := sati.load_font({path = "assets/OpenMoji-Color.ttf"})
	if emoji_error == .None {_ = sati.font_fallback_add(primary, emoji)}
	_ = sati.set_default_font(primary)
	if symbols, error := sati.load_font({path = "assets/NotoSansSymbols2-UI-Subset.ttf"}); error == .None {
		_ = sati.font_fallback_add(primary, symbols)
	}
	if medium, error := sati.load_font({path = INTER_MEDIUM_PATH}); error == .None {
		sati.widgets_get().button_font = medium
		if emoji_error == .None {_ = sati.font_fallback_add(medium, emoji)}
		_ = sati.font_fallback_add(medium, primary)
	}
	mono_font, _ = sati.load_font({path = MONO_FONT_PATH})

	quit := false
	for !quit && !sati.window_close_requested() {
		event: SDL.Event
		if !sati.frame_needed() {
			timeout: i32 = -1
			if deadline, scheduled := sati.frame_deadline_get(); scheduled {
				now := SDL.GetTicksNS()
				remaining := deadline - min(deadline, now)
				timeout = i32(min(remaining / 1_000_000 + u64(remaining % 1_000_000 != 0), u64(max(i32))))
			}
			if SDL.WaitEventTimeout(&event, timeout) {
				quit = event.type == .QUIT
				sati.feed_event(&event)
			}
		}
		for SDL.PollEvent(&event) {
			quit = quit || event.type == .QUIT
			sati.feed_event(&event)
		}
		if !quit && !sati.window_close_requested() && sati.frame_needed() && sati.frame_begin() {
			render_frame()
			sati.frame_end()
		}
		free_all(context.temp_allocator)
	}
}
