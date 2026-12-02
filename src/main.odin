package main

import sati "../sati"

mono_font, medium_font: sati.Font

main :: proc() {
	if sati.init({title = "Sati Studio", width = 1080, height = 760, fps = -1, gamepad_navigation = true, show_before_first_frame = true, gpu = .Integrated}) != .None {return}
	defer sati.deinit()
	defer demo_deinit()

	primary, error := sati.load_font({path = "assets/DwellerNerd-Regular.ttf"})
	if error != .None {return}
	emoji, emoji_error := sati.load_font({path = "assets/OpenMoji-Color.ttf"})
	if emoji_error == .None {_ = sati.add_font_fallback(primary, emoji)}
	mono_font, _   = sati.load_font({path = "assets/JetBrainsMonoNerdFont-Regular.ttf"})
	medium_font, _ = sati.load_font({path = "assets/Inter-Medium.ttf"})
	if !demo_init() {return}

	for sati.next_frame() {
		sati.begin_frame()
		render_frame()
		sati.end_frame()
		free_all(context.temp_allocator)
	}
}
