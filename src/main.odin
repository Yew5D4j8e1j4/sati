package main

import sati "../sati"

counter: int
clip_demo_enabled := true

main :: proc() {
	if sati.init("Sati Phoenix", 720, 480, sati.WINDOW_DEFAULT, render_frame) != .None {return}
	if !sati.show_window() {sati.close_window(); return}
	sati.run()
}
