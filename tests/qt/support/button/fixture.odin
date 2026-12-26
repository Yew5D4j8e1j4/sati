package button_fixture

import "core:testing"
import sati "sati:."
import "sati:platform"

Button :: struct {
	ui: sati.Context,
	size: f32,
	disable_enter_activation: bool,
	held: bool,
	presses, releases, clicks: int,
}

open_button_test :: proc(button: ^Button, size: f32, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(240, 240, ctx = &button.ui), sati.Error.None) {
		return false
	}
	button.size = size
	if button_frame(button, t) {
		sati.set_focus("button", ctx = &button.ui)
		if testing.expect(t, sati.get_focus(&button.ui).id != 0, "test button must own keyboard focus") {
			return true
		}
	}
	sati.deinit(&button.ui)
	return false
}

button_frame :: proc(button: ^Button, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&button.ui), "begin button frame") {return false}
	config := sati.DEFAULT_BUTTON
	config.width = sati.fixed(button.size)
	config.height = sati.fixed(button.size)
	config.disable_enter_activation = button.disable_enter_activation
	scope := sati.open_button(config, "button", &button.ui)
	if scope.opened {
		button.held = scope.response.held
		button.presses += int(scope.response.pressed)
		button.releases += int(scope.response.released)
		button.clicks += int(scope.response.activated)
		sati.close_button(scope, &button.ui)
	}
	published := sati.end_frame(&button.ui)
	return testing.expect(t, scope.opened && published, "publish real button")
}

button_event :: proc(button: ^Button, payload: platform.Event_Payload, t: ^testing.T) -> bool {
	sati.push_event({payload = payload}, &button.ui)
	return button_frame(button, t)
}
