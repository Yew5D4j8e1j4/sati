package main

import sati "../sati"

main :: proc() {
	if sati.init("Sati Phoenix", 720, 560, sati.DEFAULT_WINDOW, render_frame) != .None {return}
	sati.run()
}
