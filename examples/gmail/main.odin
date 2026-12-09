package main

import sati "../../src"

when ODIN_PLATFORM_SUBTARGET != .Android {
	main :: proc() {
		_ = run_demo()
	}
}

run_demo :: proc() -> bool {
	defer demo_deinit()
	if sati.init("Gmail", 1280, 820, sati.DEFAULT_WINDOW, render_frame) != .None {return false}
	gmail_init_sign_in()
	demo_init_fonts()
	sati.set_theme(gmail_dark ? .Dark : .Light)
	return sati.run()
}
