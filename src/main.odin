package main

import sati "../sati"
import "core:os"

mono_font, medium_font: sati.Font

main :: proc() {
	if sati.init({title = "Sati Studio", width = 1080, height = 760, fps = -1, gamepad_navigation = true}) != .None {return}
	defer sati.deinit()
	defer demo_deinit()

	primary, error := sati.load_font({path = "assets/Inter-Regular.ttf"})
	if error != .None {return}
	for path in ([3]cstring{
		"assets/NotoSans-Regular.ttf",
		"assets/OpenMoji-Color.ttf",
		"assets/NotoSansSymbols2-UI-Subset.ttf",
	}) {
		fallback, font_error := sati.load_font({path = path})
		if font_error == .None {_ = sati.font_fallback_add(primary, fallback)}
	}
	arabic_paths := [?]cstring{"assets/NotoSansArabic-Regular.ttf",
		"/usr/share/fonts/noto/NotoSansArabic-Regular.ttf",
		"/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf"}
	cjk_paths := [?]cstring{"assets/NotoSansCJKjp-Regular.otf",
		"/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
		"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"}
	arabic, cjk: bool
	when ODIN_OS == .Linux {
		arabic = load_first_fallback(primary, arabic_paths[:])
		cjk = load_first_fallback(primary, cjk_paths[:])
	} else {
		arabic = load_first_fallback(primary, arabic_paths[:1])
		cjk = load_first_fallback(primary, cjk_paths[:1])
	}
	mono_font, _ = sati.load_font({path = "assets/JetBrainsMonoNerdFont-Regular.ttf"})
	medium_font, _ = sati.load_font({path = "assets/Inter-Medium.ttf"})
	if !demo_init(arabic, cjk) {return}

	for !sati.window_should_close() {
		sati.frame_begin()
		render_frame()
		sati.frame_end()
		free_all(context.temp_allocator)
	}
}

load_first_fallback :: proc(primary: sati.Font, paths: []cstring) -> bool {
	for path in paths {
		if !os.is_file(string(path)) {continue}
		fallback, error := sati.load_font({path = path})
		if error == .None && sati.font_fallback_add(primary, fallback) {return true}
	}
	return false
}
