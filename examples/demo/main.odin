package main

import sati "../../src"

main :: proc() {
	defer demo_deinit()
	if sati.init("Sati Phoenix", 720, 660, sati.DEFAULT_WINDOW, render_frame) != .None {return}
	sati.run()
}
