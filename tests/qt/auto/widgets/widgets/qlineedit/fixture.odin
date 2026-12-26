package qlineedit

import "core:strings"
import "core:testing"
import sati "sati:."
import "sati:platform"

Line_Edit :: struct {
	ui: sati.Context,
	value: [dynamic]u8,
	result: sati.Text_Input_Result,
	config: sati.Text_Input_Config,
}

open_line_edit :: proc(edit: ^Line_Edit, initial_text: string, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(ctx = &edit.ui), sati.Error.None) {
		return false
	}
	edit.config = sati.DEFAULT_TEXT_INPUT
	append(&edit.value, ..transmute([]u8)initial_text)
	if line_edit_frame(edit, t) && press_key(edit, .Tab, t) &&
	   testing.expect(t, edit.result.focused, "Tab must focus the line editor") {
		return true
	}
	close_line_edit(edit)
	return false
}

close_line_edit :: proc(edit: ^Line_Edit) {
	sati.deinit(&edit.ui)
	delete(edit.value)
}

line_edit_frame :: proc(edit: ^Line_Edit, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&edit.ui), "begin editor frame") {
		return false
	}
	edit.result = sati.text_input(&edit.value, edit.config, id = "line edit", ctx = &edit.ui)
	return testing.expect(t, sati.end_frame(&edit.ui), "publish editor frame")
}

press_key :: proc(
	edit: ^Line_Edit,
	key: sati.Key,
	t: ^testing.T,
	mods: sati.Modifiers = {},
	text := "",
) -> bool {
	sati.advance_time(0.016, &edit.ui)
	timestamp := u64(sati.get_frame_time(&edit.ui) * 1e9)
	sati.push_event({timestamp_ns = timestamp, payload = platform.Event_Key{key = key, mods = mods, pressed = true}}, &edit.ui)
	if text != "" {
		sati.push_event({timestamp_ns = timestamp, payload = platform.Event_Text_Commit{text = text}}, &edit.ui)
	}
	sati.push_event({timestamp_ns = timestamp, payload = platform.Event_Key{key = key, mods = mods}}, &edit.ui)
	return line_edit_frame(edit, t)
}

// These Qt fixtures type ASCII through the keyboard. Send each character as
// its key press and its own text commit so the editor can group undo history.
type_ascii :: proc(edit: ^Line_Edit, text: string, t: ^testing.T) -> bool {
	Key_Pair :: struct {
		plain, shifted: byte,
		key: sati.Key,
	}
	punctuation := [?]Key_Pair{
		{'`', '~', .Grave},
		{'-', '_', .Minus},
		{'=', '+', .Equal},
		{'[', '{', .Left_Bracket},
		{']', '}', .Right_Bracket},
		{'\\', '|', .Backslash},
		{';', ':', .Semicolon},
		{'\'', '"', .Apostrophe},
		{',', '<', .Comma},
		{'.', '>', .Period},
		{'/', '?', .Slash},
	}
	for offset in 0..<len(text) {
		char := text[offset]
		key: sati.Key
		mods: sati.Modifiers
		switch {
		case 'a' <= char && char <= 'z':
			key = sati.Key(u16(sati.Key.A) + u16(char - 'a'))
		case 'A' <= char && char <= 'Z':
			key = sati.Key(u16(sati.Key.A) + u16(char - 'A'))
			mods = {.Shift}
		case '0' <= char && char <= '9':
			key = sati.Key(u16(sati.Key.Num_0) + u16(char - '0'))
		case char == ' ':
			key = .Space
		case:
			shifted_digit := strings.index_byte(")!@#$%^&*(", char)
			if shifted_digit >= 0 {
				key = sati.Key(u16(sati.Key.Num_0) + u16(shifted_digit))
				mods = {.Shift}
			} else {
				for pair in punctuation {
					if char == pair.plain || char == pair.shifted {
						key = pair.key
						if char == pair.shifted {mods = {.Shift}}
						break
					}
				}
			}
			if !testing.expectf(t, key != .None, "unsupported test character %q", text[offset:offset+1]) {
				return false
			}
		}
		if !press_key(edit, key, t, mods, text[offset:offset+1]) {return false}
	}
	return true
}
