# 5. Popups, focus, and drag-and-drop

## Overlays: `popover`, `modal`, `tooltip`, `dropdown`, and `context_menu`

Overlays are declared in normal UI code inside the frames where they are visible, and take themselves out of normal flow with `Floating_Config` and `Focus_Scope`.

### Anchored popovers (`popover`)

Keep a `bool` in application state. Declare the anchor element **first**, then guard a scoped `sati.popover(&open, anchor_id)` block inside `if open`:

```odin
package main

import sati "../../src"

draw_preview_options :: proc(show: ^bool, guides: ^bool) {
	if sati.button("Preview options", id = "preview.options") {
		show^ = !show^
	}
	if show^ {
		sati.popover(show, "preview.options", id = "preview.popover")
		sati.checkbox("Show guides", guides, id = "preview.guides")
		if sati.button("Done", id = "preview.done") {
			show^ = false
		}
	}
}
```

Wait to close `popover` cleanly at the end of its surrounding lexical block (or pair `open_popover` / `close_popover` explicitly). The target element referenced by `popover`'s second argument must have been declared earlier in the same frame.

### Modal dialogs (`modal`)

Use `if show_dialog { sati.modal(&show_dialog, id = "confirm_dlg") ... }` for centered confirmation dialogs. By default, `DEFAULT_MODAL` sets a dark backdrop at `z_index = 200` and enables both `dismiss_on_outside_click` and `dismiss_on_escape`. Escape and outside backdrop clicks flip `show_dialog = false` automatically.

### Standard composed menus and tooltips

- **`dropdown(&selected, options, config, id)`** shows the currently selected label (or `placeholder`) and opens a virtualized `popover` list on click or `Up`/`Down`.
- **`context_menu(target, items, config, id)`** opens when `target` receives a right-press (`secondary_pressed`), renders `Menu_Item` rows (`{label, shortcut, disabled, separator}`), supports `Up`/`Down`/`Enter`/`Space`/`Escape`/outside-click, and returns `(clicked_index, clicked)`.
- **`tooltip(target, label, config, id)`** displays a non-blocking floating tooltip (`pointer_blocker = false`, `z_index = 150`) anchored to `target` after hovering for `delay_seconds` (default `0.4s`).

## Focus, shortcuts, and keys

- Interactive elements registered with `interact` join Tab order in declaration order unless `pointer_only = true` or `disabled = true`.
- `begin_focus_scope` / `end_focus_scope` restrict pointer hit testing and Tab navigation to elements registered within that scope; `popover`, `modal`, and `context_menu` manage their own `Focus_Scope` automatically and restore prior focus on close.
- Call `set_focus(id, visible = true)` to move focus programmatically and `get_focus()` to read the focused `Element_ID`.
- Query keyboard events against a focused control with `key_pressed(key, id, modifiers)` or globally with `shortcut_pressed(key, modifiers)`. Both return `true` once per matching unconsumed event and mark it `consumed`. Use `sati.PRIMARY_MODIFIER` (`.Super` on macOS, `.Ctrl` on Linux/Windows) and `sati.WORD_MODIFIER` (`.Alt` on macOS, `.Ctrl` elsewhere).

## Internal and OS drag-and-drop

### Internal `drag_source` and `drop_target`

1. Register an element as draggable with `interact` + `drag_source(kind, payload, id)`. Once pointer movement exceeds `DRAG_START_DISTANCE` (`5` logical units), Sati activates the drag, clones `payload` for the drag lifetime, and switches the cursor to `.Grabbing`. `Escape` or losing window focus cancels the drag cleanly.
2. Call `drop_target(kind, id)` on any container matching the same nonzero `kind: u32`:

```odin
package main

import sati "../../src"

draw_transfer :: proc(reviewed: ^bool) {
	KIND :: u32(1)
	{
		sati.box({width = sati.fixed(160), height = sati.fixed(32)}, "proof")
		_ = sati.interact()
		payload := [1]u8{7}
		_ = sati.drag_source(KIND, payload[:])
		sati.text("Proof 7")
	}
	{
		sati.box({width = sati.fixed(160), height = sati.fixed(56)}, "review")
		drop := sati.drop_target(KIND)
		if drop.dropped && len(drop.payload) == 1 && drop.payload[0] == 7 {
			reviewed^ = true
		}
		sati.text(reviewed^ ? "Proof in review" : "Drop proof here")
	}
}
```

Use `is_dragging(kind)` to inspect drag state globally (for example, to draw a floating drag preview card following `position`). Copy any `drop.payload` bytes you want to retain past the current frame.

### External OS drops (`poll_external_drop`)

Consume operating-system file and text drops each frame by draining `for ev, ok := sati.poll_external_drop(); ok; ev, ok = sati.poll_external_drop()` and handling `.Begin`, `.Position`, `.File`, `.Text`, and `.Complete`. Clone `ev.data` if you keep it beyond the current frame.

Next chapter · [Painting, typography, and motion](06-paint-and-motion.md).
