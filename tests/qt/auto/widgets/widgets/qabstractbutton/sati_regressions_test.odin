package qabstractbutton

import "core:testing"
import sati "sati:."
import "sati:platform"
import fixture "../../../../support/button"

// Sati's standard button keeps its Enter shortcut; the Qt fixture opts out.
@(test)
sati_default_keypad_enter_activates :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Keypad_Enter, pressed = true}, t) {return}
	testing.expect_value(t, button.clicks, 1)
	if !fixture.button_event(&button, platform.Event_Key{key = .Keypad_Enter}, t) {return}
	testing.expect_value(t, button.clicks, 1)
}

@(test)
sati_drag_outside_rearms_only_when_pointer_returns :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 20, t) {return}
	defer sati.deinit(&button.ui)

	bounds, ok := sati.previous_bounds("button", &button.ui)
	if !testing.expect(t, ok, "button hit geometry must be published") {return}
	x := bounds.x + 10
	y := bounds.y + 10
	left_down := platform.Event_Pointer_Button{x = x, y = y, button = .Left, pressed = true}
	far_x := bounds.x + 30
	far_y := bounds.y + 30
	outside := platform.Event_Pointer_Move{x = far_x, y = far_y, left_down = true}

	if !fixture.button_event(&button, left_down, t) {return}
	if !fixture.button_event(&button, outside, t) {return}
	testing.expect_value(t, button.releases, 1)
	if !fixture.button_event(&button, outside, t) {return}
	if !fixture.button_event(&button, platform.Event_Pointer_Button{x = far_x, y = far_y, button = .Left}, t) {return}
	testing.expect_value(t, button.releases, 1)
	testing.expect_value(t, button.clicks, 0)

	if !fixture.button_event(&button, left_down, t) {return}
	if !fixture.button_event(&button, outside, t) {return}
	if !fixture.button_event(&button, platform.Event_Pointer_Move{x = x, y = y, left_down = true}, t) {return}
	testing.expect(t, button.held)
	testing.expect_value(t, button.presses, 3)
	if !fixture.button_event(&button, platform.Event_Pointer_Button{x = x, y = y, button = .Left}, t) {return}
	testing.expect_value(t, button.releases, 3)
	testing.expect_value(t, button.clicks, 1)
}

@(test)
sati_escape_releases_held_space_without_activation :: proc(t: ^testing.T) {
	button: fixture.Button
	if !fixture.open_button_test(&button, 200, t) {return}
	defer sati.deinit(&button.ui)

	if !fixture.button_event(&button, platform.Event_Key{key = .Space, pressed = true}, t) {return}
	if !fixture.button_event(&button, platform.Event_Key{key = .Escape, pressed = true}, t) {return}
	testing.expect(t, !button.held)
	testing.expect_value(t, button.releases, 1)
	if !fixture.button_event(&button, platform.Event_Key{key = .Space}, t) {return}
	testing.expect_value(t, button.releases, 1)
	testing.expect_value(t, button.clicks, 0)
}
