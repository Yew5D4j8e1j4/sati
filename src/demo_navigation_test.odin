package main

import "core:testing"
import sati "../sati"
import SDL "vendor:sdl3"

@(test)
animation_tabs_are_individually_reachable :: proc(t: ^testing.T) {
	if !testing.expect(t, sati.init({headless = true}) == .None) {return}
	defer sati.deinit()
	defer {anim_demo = {}}
	keys := [?]SDL.Scancode{.UNKNOWN, .TAB, .TAB, .RETURN, .TAB, .RETURN, .TAB}
	expected_focus := [?]string{"", "Spring", "Retarget", "Retarget", "Settle", "Settle", "demo.switch"}
	for key, i in keys {
		if i > 0 {
			event: SDL.Event
			event.key = {type = .KEY_DOWN, scancode = key}
			sati.feed_event(&event)
		}
		if !testing.expect(t, sati.frame_begin()) {return}
		draw_animation_demo()
		if i > 0 {testing.expect(t, sati.keyboard_focused(expected_focus[i]))}
		testing.expect(t, anim_demo.tab == (i < 3 ? 0 : i < 5 ? 1 : 2))
		if !testing.expect(t, sati.frame_end()) {return}
	}
}
