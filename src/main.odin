package main

import sati "../sati"

gallery_images: []sati.Image_Handle

main :: proc() {
	if sati.init("Sati Demo", 1080, 760, {fps = -1, gamepad_navigation = false, gpu = .Integrated}) != .None {return}
	defer sati.deinit()

	font_primary, _ := sati.load_font("assets/DwellerNerd-Regular.ttf")
	font_emoji,   _ := sati.load_font("assets/OpenMoji-Color.ttf")
					   sati.add_font_fallback(font_primary, font_emoji)
	gallery_images   = sati.load_images([]cstring{"assets/Graves.png", "assets/graves.jpg", "assets/magik.jpg"})
	defer delete(gallery_images)

	for sati.next_frame() {
		sati.begin_frame()
		render_frame()
		sati.end_frame()
		free_all(context.temp_allocator)
	}
}
