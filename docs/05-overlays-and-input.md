# 5. Popups, focus, and drag-and-drop

## Open an overlay from an anchor

Keep one `Overlay_State` per overlay outside the frame. Declare the trigger with a stable ID. Then declare the popup in the same frame as the trigger's activation. Placement uses the anchor's published bounds.

```odin
package main

import sati "../sati"

draw_preview_options :: proc(options: ^sati.Overlay_State, guides: ^bool) {
    if sati.button("Preview options", id = "preview.options") {
        sati.open_popup(options, "preview.options")
    }
    if sati.popup(options, {width = 220, padding = sati.insets(12), child_gap = 8}) {
        sati.checkbox("Show guides", guides, id = "preview.guides")
        if sati.button("Done", id = "preview.options.done") {
            sati.close_overlay(options)
        }
    }
}
```

Use `open_dialog` and `dialog` for a centered confirmation. Escape dismisses it by default. To allow dismissal by clicking outside, set `dismiss_outside`. Use `close_overlay` after confirming or canceling. For standard overlays, use `dropdown` for a fixed list, `combobox` for a searchable list, and `context_menu` for actions associated with a target. Use `tooltip` for a small explanation on hover or keyboard focus.

## Keep keyboard input with the intended target

Interactive declarations register focus candidates. Normal Tab navigation skips disabled and pointer-only targets. A focus scope restricts candidates and routing while active. Built-in popups manage their own scopes and restore focus when they close.

Register shortcuts on each frame where they are valid. `.Primary` maps to Command on macOS and Control elsewhere. Use a scope for commands tied to a target or modal. Global shortcuts respect active modals unless explicitly allowed. Shortcuts return true when they consume a matched event. `consume_key_press` is for a specific navigation key already routed to the target.

## Transfer an application value

Attach `drag_source` to a stable ID and pass a nonzero application-defined kind and a byte payload. Declare a `drop_target` of the same kind. Treat `hovered` as visual feedback and update your model when `dropped` is true. Copy payloads you need after the frame.

```odin
package main

import sati "../sati"

draw_transfer :: proc(reviewed: ^bool) {
    kind :: 1
    {
        sati.box({width = sati.fixed(160), height = sati.fixed(32)}, "proof")
        sati.interact("proof", {cursor = .Move, touch_drag = true})
        payload := [1]u8{7}
        sati.drag_source(kind, payload[:], "proof")
        sati.label("Proof 7")
    }
    {
        sati.box({width = sati.fixed(160), height = sati.fixed(56)}, "review")
        drop := sati.drop_target(kind, "review")
        if drop.dropped && len(drop.payload) == 1 && drop.payload[0] == 7 {
            reviewed^ = true
        }
        sati.label(reviewed^ ? "Proof in review" : "Drop proof here")
    }
}
```

For files or text dropped by the operating system, use `poll_external_drop` and handle `.File` and `.Text` as application input. That stream also reports the beginning, position updates, and end of the drop.

Next chapter · [Painting and typography](06-paint-and-motion.md).
