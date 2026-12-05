package main

import sati "../../src"

when ODIN_PLATFORM_SUBTARGET != .Android {
	main :: proc() {
		_ = run_demo()
	}
}

run_demo :: proc() -> bool {
	defer demo_deinit()
	if sati.init("Sati Phoenix", 720, 660, sati.DEFAULT_WINDOW, render_frame) != .None {return false}
	return sati.run()
}
