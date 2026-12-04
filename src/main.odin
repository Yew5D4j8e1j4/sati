package main

import sati "../sati"

gallery_images: []sati.Image_Handle
test_window_context: sati.Context

main :: proc() {
	options := sati.WINDOW_DEFAULT
	options.gpu = .Integrated
	options.gamepad_navigation = true
	if sati.init("Sati Demo", 1080, 720, options, build_ui = render_frame) != .None {return}

	font_primary, _ := sati.load_font("assets/DwellerNerd-Regular.ttf")
	font_emoji,   _ := sati.load_font("assets/OpenMoji-Color.ttf")
					   sati.add_font_fallback(font_primary, font_emoji)
	gallery_images   = sati.load_images({"assets/Graves.png", "assets/graves.jpg", "assets/magik.jpg"}, true)
	defer delete(gallery_images)

	sati.run()
}
