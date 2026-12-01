package main

import sati "../sati"
import "core:os"

mono_font: sati.Font

main :: proc() {
	if sati.init({title = "Sati", width = 900, height = 600, fps = -1}) != .None {return}
	defer sati.deinit()
	defer gallery_deinit()

	primary, error := sati.load_font({path = "assets/Inter-Regular.ttf"})
	if error != .None {return}
	for path in ([5]cstring{
		"assets/NotoSans-Regular.ttf",
		"assets/OpenMoji-Color.ttf",
		"assets/NotoSansSymbols2-UI-Subset.ttf",
		"assets/NotoSansArabic-Regular.ttf",
		"assets/NotoSansCJKjp-Regular.otf",
	}) {
		if !os.is_file(string(path)) {continue}
		fallback, font_error := sati.load_font({path = path})
		if font_error == .None {_ = sati.font_fallback_add(primary, fallback)}
	}
	when ODIN_OS == .Linux {
		for path in ([2]cstring{
			"/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
			"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
		}) {
			if !os.is_file(string(path)) {continue}
			fallback, font_error := sati.load_font({path = path})
			if font_error == .None {_ = sati.font_fallback_add(primary, fallback)}
		}
	}
	mono_font, _ = sati.load_font({path = "assets/JetBrainsMonoNerdFont-Regular.ttf"})

	for !sati.window_should_close() {
		sati.frame_begin()
		render_frame()
		sati.frame_end()
		free_all(context.temp_allocator)
	}
}
