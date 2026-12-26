package qlineedit

import "core:testing"
import sati "sati:."

// Qt Base 6.12.1: tst_QLineEdit::returnPressed.
@(test)
return_pressed :: proc(t: ^testing.T) {
	edit: Line_Edit
	if !open_line_edit(&edit, "", t) {return}
	defer close_line_edit(&edit)

	if !press_key(&edit, .Enter, t) {return}
	testing.expect(t, edit.result.submitted, "first Return must submit")

	Step :: struct {
		key: sati.Key,
		mods: sati.Modifiers,
		text: string,
	}
	steps := [?]Step{
		{.A, {.Shift}, "A"},
		{.B, {}, "b"},
		{.C, {}, "c"},
		{.Space, {}, " "},
		{.D, {}, "d"},
		{.Home, {}, ""},
		{.End, {}, ""},
		{.Escape, {}, ""},
	}
	for step in steps {
		if !press_key(&edit, step.key, t, step.mods, step.text) {return}
		testing.expectf(t, !edit.result.submitted, "%v must not submit", step.key)
	}

	testing.expect_value(t, string(edit.value[:]), "Abc d")
	if !press_key(&edit, .Enter, t) {return}
	testing.expect(t, edit.result.submitted, "final Return must submit")
}
