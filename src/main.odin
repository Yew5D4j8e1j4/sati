package main

import sati "../sati"

counter: int

main :: proc() {
	if sati.init("Sati Phoenix", 720, 480, sati.WINDOW_DEFAULT, render_frame) != .None {return}
	if _, err := sati.load_font("assets/DwellerNerd-Regular.ttf"); err != .None {
		sati.close_window()
		return
	}
	if !sati.show_window() {sati.close_window(); return}
	sati.run()
}
