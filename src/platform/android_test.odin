#+build !js
package platform

import "core:testing"

@(test)
android_keycode_and_modifier_mapping :: proc(t: ^testing.T) {
	testing.expect_value(t, android_keycode_to_key(29), Key.A)
	testing.expect_value(t, android_keycode_to_key(54), Key.Z)
	testing.expect_value(t, android_keycode_to_key(66), Key.Enter)
	testing.expect_value(t, android_keycode_to_key(160), Key.Keypad_Enter)
	testing.expect_value(t, android_keycode_to_key(67), Key.Backspace)
	testing.expect_value(t, android_keycode_to_key(111), Key.Escape)
	testing.expect_value(t, android_keycode_to_key(112), Key.Delete)
	testing.expect_value(t, android_keycode_to_key(131), Key.F1)
	testing.expect_value(t, android_keycode_to_key(142), Key.F12)
	testing.expect_value(t, android_keycode_to_key(9999), Key.None)

	mods := android_meta_to_mods(ANDROID_META_SHIFT_ON | ANDROID_META_CTRL_ON | ANDROID_META_ALT_ON)
	testing.expect(t, .Shift in mods)
	testing.expect(t, .Ctrl in mods)
	testing.expect(t, .Alt in mods)
	testing.expect(t, .Super not_in mods)

	testing.expect_value(t, android_button_to_mouse(ANDROID_BUTTON_PRIMARY), Mouse_Button.Left)
	testing.expect_value(t, android_button_to_mouse(ANDROID_BUTTON_SECONDARY), Mouse_Button.Right)
	testing.expect_value(t, android_button_to_mouse(ANDROID_BUTTON_TERTIARY), Mouse_Button.Middle)
	testing.expect_value(t, android_button_to_mouse(ANDROID_BUTTON_BACK), Mouse_Button.X1)
	testing.expect_value(t, android_button_to_mouse(ANDROID_BUTTON_FORWARD), Mouse_Button.X2)
}

@(test)
android_swizzle_and_damage_bounds :: proc(t: ^testing.T) {
	l, top, r, b, ok := android_damage_bounds({{10, 20, 30, 40}, {25, 15, 50, 35}}, 100, 100)
	testing.expect(t, ok)
	testing.expect_value(t, l, 10)
	testing.expect_value(t, top, 15)
	testing.expect_value(t, r, 50)
	testing.expect_value(t, b, 40)

	// Empty damage falls back to full frame.
	fl, ft, fr, fb, fok := android_damage_bounds(nil, 64, 32)
	testing.expect(t, fok)
	testing.expect_value(t, fl, 0)
	testing.expect_value(t, ft, 0)
	testing.expect_value(t, fr, 64)
	testing.expect_value(t, fb, 32)

	// ARGB 0xAA112233 -> RGBA 0xAA332211 (only inside the dirty subrect).
	src: [4 * 4]u32
	dst: [4 * 4]u32
	for &p in src {p = 0xAA112233}
	for &p in dst {p = 0xDEADBEEF}
	android_swizzle_argb_to_rgba(raw_data(dst[:]), 4, src[:], 4, 1, 1, 3, 3)
	testing.expect_value(t, dst[0], u32(0xDEADBEEF))
	testing.expect_value(t, dst[1*4+1], u32(0xAA332211))
	testing.expect_value(t, dst[2*4+2], u32(0xAA332211))
	testing.expect_value(t, dst[3*4+3], u32(0xDEADBEEF))
}
