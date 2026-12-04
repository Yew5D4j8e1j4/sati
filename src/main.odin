package main

import sati "../sati"

window_opacity: f32 = 0.85
stepped_value:  f32 = 50
dark_theme          := true
show_scroll_bar     := true
show_popover        := false
show_modal          := false
counter:        int

main :: proc() {
	if sati.init("Sati Phoenix", 720, 560, sati.DEFAULT_WINDOW, render_frame) != .None {return}
	if !sati.show_window() {sati.close_window(); return}
	sati.run()
}
