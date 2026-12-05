# 3. Controls, forms, and custom interaction

## Choose a control by the value you own

| Value or action | Widget | Return / State |
| --- | --- | --- |
| One-shot action | `button` | Returns `activated: bool` on click release, `Enter`, or `Space`. |
| Boolean toggle | `checkbox`, `toggle` | Mutates `^bool`; returns `changed: bool`. |
| One choice from a visible list | `radio_group`, `tabs` | Mutates `^int`; returns `changed: bool`. |
| Expandable section | `disclosure` | Mutates `expanded: ^bool`; returns current `expanded^: bool`. |
| Continuous or stepped float | `slider` | Mutates `^f32`; returns `changed: bool`. |
| Split pane divider | `splitter` | Mutates `^f32`; returns `changed: bool`. |
| Single choice from a popup list | `dropdown` | Mutates `^int`; returns `changed: bool`. |
| Text or multiline buffer | `text_input`, `search_input` | Mutates `^[dynamic]u8`; returns `Text_Input_Result` / `Search_Input_Result`. |
| Read-only copyable text | `selectable_text` | Takes `string`; returns `Text_Input_Result`. |
| Number draft + committed value | `number_input` | Mutates `^f64` and `^Number_Input_State`; returns `Number_Input_Result`. |
| Progress indicator | `progress`, `progress_circle` | Takes `fraction: f32` (clamped `0..1`); no return value. |

## Edit a form

Dynamic text buffers and `Number_Input_State.draft` belong to your application. Give each `[dynamic]u8` an allocator that outlives the form, and `delete` them when tearing down the form.

```odin
package main

import sati "../../src"

Form :: struct {
	title:         [dynamic]u8,
	quantity:      f64,
	quantity_edit: sati.Number_Input_State,
	saved:         bool,
}

draw_form :: proc(form: ^Form) {
	theme := sati.get_palette()
	sati.box({width = sati.grow(), child_gap = 8, layout_direction = .TopToBottom}, "form")

	title_cfg := sati.DEFAULT_TEXT_INPUT
	title_cfg.width = sati.grow()
	title_cfg.placeholder = "Record title"
	title_cfg.max_bytes = 100
	name := sati.text_input(&form.title, title_cfg, "form.title")

	num_cfg := sati.DEFAULT_NUMBER_INPUT
	num_cfg.min_value = 1
	num_cfg.max_value = 250
	num_cfg.integer = true
	quantity := sati.number_input(&form.quantity, &form.quantity_edit, num_cfg, "form.quantity")

	if name.changed || quantity.changed || quantity.draft_changed {
		form.saved = false
	}
	valid := len(form.title) > 0 && !quantity.invalid

	save_cfg := sati.DEFAULT_BUTTON
	save_cfg.disabled = !valid
	if sati.button("Save record", save_cfg, "form.save") {
		form.saved = true
	}
	if form.saved {
		sati.text("Record saved", {color = theme.color_accent_text})
	}
}
```

Notes for text and numeric controls:

- Always initialize `quantity = 1` (valid starting value) and set `form.title.allocator` and `form.quantity_edit.draft.allocator` before calling the widgets, or let Sati default `context.allocator` cleanly and `delete(...)` on cleanup.
- Distinguish `name.changed` (buffer text edited) from `name.submitted` (`Enter` in single-line, `Ctrl+Enter` / `Cmd+Enter` in multiline), and check `name.composing` while an IME preedit is active.
- If application code mutates a text buffer directly while the field may be focused, increment `Text_Input_Config.revision` (or `sati` also detects length/FNV-hash mismatches) so selection, undo, and IME state stay valid.
- Start from `sati.DEFAULT_TEXT_INPUT` or `sati.DEFAULT_NUMBER_INPUT` when customizing fields; an uninitialized `Text_Input_Config{}` has zero `font_size`, `padding`, and sizing.

## Assemble a custom control with `interact`

Query `get_response(id)` **before** opening the box if the box's background or border depends on `Response`, then register `sati.interact()` inside the open box:

```odin
package main

import sati "../../src"

draw_pin :: proc(pinned: ^bool) {
	theme := sati.get_palette()
	{
		pin_id := sati.id("preview.pin")
		prev := sati.get_response(pin_id)

		fill := theme.color_surface
		if prev.hovered {fill = theme.color_hovered}
		if pinned^ {fill = theme.color_selected}
		ring_col := prev.focused ? theme.color_focus_border : theme.color_border

		sati.box({
			padding       = sati.insets(10),
			color         = fill,
			corner_radius = sati.corners(4),
			border        = {{width = sati.insets(1), color = ring_col}},
		}, pin_id)

		resp := sati.interact()
		if resp.hovered {sati.set_cursor(.Pointer)}
		if resp.activated {pinned^ = !pinned^}
		sati.text(pinned^ ? "Pinned" : "Pin preview", {color = theme.color_text})
	}
}
```

Use `held` for pressed visuals, `captured` + `set_capture_anchor`/`get_capture_anchor` for anchored drags (sliders, splitters, scrollbars), and `activated` for committed press+release / keyboard activation.

Next chapter · [Navigation and collections](04-collections.md).
