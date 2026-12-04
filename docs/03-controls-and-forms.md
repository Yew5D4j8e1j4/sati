# 3. Controls, forms, and custom interaction

## Choose a control by the value you own

| Value or action | Widget |
| --- | --- |
| An action that fires once | `button`, `link` |
| A boolean or mixed checkbox | `checkbox`, `toggle`, `toggle_group` |
| One choice from a visible set | `radio_group`, segmented `tabs` |
| A scalar or a bounded pair | `slider`, `range_slider` |
| A committed number with an editable draft | `number_input` |
| A progress indicator | `progress`, `progress_circle` |

A button's boolean reports activation. A checkbox's boolean return reports a change to its caller-owned value. `slider` and `range_slider` return `Slider_Result`, which reports `changed`, `captured`, and `released`.

## Edit a form

Allocate text buffers and number drafts with an allocator that lives as long as the form. Free them when you dispose of the form. The text widgets accept a pointer to a dynamic UTF-8 byte array. An empty array still needs an allocator.

```odin
package main

import sati "../sati"

Form :: struct {
    title: [dynamic]u8,
    quantity: f64,
    quantity_edit: sati.Number_Input_State,
    saved: bool,
}

draw_form :: proc(form: ^Form) {
    sati.box({width = sati.grow(), child_gap = 8, layout_direction = .TopToBottom}, "form")
    name := sati.text_input(&form.title, {
        width = sati.grow(), placeholder = "Record title", max_bytes = 100,
    }, "form.title")
    quantity := sati.number_input(&form.quantity, &form.quantity_edit, {
        minimum = 1, maximum = 250, integer = true,
    }, "form.quantity")

    if name.changed || quantity.changed || quantity.draft_changed {form.saved = false}
    valid := len(form.title) > 0 && !quantity.invalid &&
        name.status == .OK && quantity.status == .OK
    if sati.button("Save record", {disabled = !valid}, "form.save") {
        form.saved = true
    }
    if form.saved {sati.label("Record saved")}
}
```

Before the first call, set `form.title.allocator` and `form.quantity_edit.draft.allocator`, and initialize `form.quantity` to a valid starting value such as `1`. Delete both dynamic arrays during cleanup.

Use `changed` to update a preview and `submitted` to act on explicit submission. For number inputs, the draft can change independently of the committed value. Use the result's `invalid` flag for invalid numeric drafts and inspect `status` for editing errors.

If the application replaces a text buffer outside the widget, increment the field config's `revision` to refresh Sati's editing state. Use `read_only` for text that can still be selected and copied, and `disabled` to turn off interaction. Enable `multiline` before using wrapping or auto-growing rows. See the [text input reference](api/widgets.md#text-and-number-inputs) for constraints.

## Assemble a custom control

Put paint and layout on a box, register that box with `interact`, and interpret the resulting value in application code.

```odin
package main

import sati "../sati"

draw_pin :: proc(pinned: ^bool) {
    theme := sati.get_palette()
    pin := sati.id("preview.pin")
    response := sati.interact(pin, {})
    if response.activated {pinned^ = !pinned^}

    fill := theme.color_surface
    if response.hovered {fill = theme.color_hovered}
    if pinned^ {fill = theme.color_selected}
    ring := theme.color_border
    if response.focused {ring = theme.color_focus_border}

    sati.box({
        padding = sati.insets(10), color = fill, corner_radius = sati.corners(4),
        border = sati.Border{width = sati.insets(1), color = ring},
    }, pin)
    sati.label(pinned^ ? "Pinned" : "Pin preview")
}
```

This pairs one registration with one element ID. Use `held` for a pressed visual, `captured` and `get_drag_delta` for a drag, and `activated` for an action. Use the widget's own layout and constraints to interpret deltas. When disabled or restricted by a focus scope, registration produces no actionable response.

Next chapter · [Navigation and collections](04-collections.md).
