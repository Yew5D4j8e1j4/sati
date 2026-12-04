# 2. State, identity, and layout

Your application owns values such as the selected document, input buffers, and expansion flags. Sati keeps focus, pointer capture, text editing state, animation tracks, and other interaction data in its context. A stable element ID lets Sati associate that internal state with the same declaration across frames.

## Give controls stable identities

A string key names one child under its parent. For repeated controls, use `id(label, index)` with a stable application key. This keeps focus and animation associated with the record when rows reorder.

```odin
package main

import sati "../sati"

Record :: struct {
    id: u64,
    title: string,
    pinned: bool,
}

draw_records :: proc(records: []Record) {
    sati.box({width = sati.grow(), layout_direction = .TopToBottom}, "records")
    for &record in records {
        if sati.button(record.title, id = sati.id("pin", record.id)) {
            record.pinned = !record.pinned
        }
    }
}
```

Unnamed siblings match by declaration site and occurrence at that site. Use keys when items from the same site can move or disappear. When wrapping a declaration in your own helper, pass its `#caller_location` through to the underlying declaration to keep the caller's site.

On a query such as `interact()` or `get_bounds()`, omitting the ID refers to the open element. A string or `id(...)` looks for a child of the open element, or a top-level child when no box is open. Use `get_element_id()` to retain an element handle, or `child_id(parent_handle, name, index)` to refer to a child from another scope. Handles and Sati-owned state expire when an element disappears from a completed layout.

## Parent boxes decide how children share space

- Use `fit()` to size around content and `grow()` to share available space.
- Use `fixed(160)` or the number `160` for a fixed dimension.
- Use `percent(0.5)` for half the parent's available dimension.
- Set `layout_direction = .TopToBottom` for a column. A box defaults to a horizontal row.
- Use `padding = sati.insets(12)` for uniform inside spacing and `child_gap` between children. Both can use fractional logical units.
- Use a `scroll_pane` with a constrained viewport for content that can exceed the visible area.

## Put a widget's children inside its scope

`box` closes at the end of the surrounding lexical block. Use braces to place boxes next to each other. APIs such as `table_row`, `grid_cell`, and `dialog` also use deferred cleanup. When such a call appears in an `if` condition, put its children in the successful branch.

```odin
if sati.table_row(&table, row, &ink) != nil {
    if sati.table_cell(&table) {
        sati.label(title, {color = ink})
    }
}
```

A guard such as `if sati.table_row(...) == nil {continue}` ends the conditional's scope before the rest of the loop body. Opening the row in the successful branch keeps it open while its cells are submitted.

## Read published geometry

Sati computes layout after UI declaration. During a frame, `get_bounds` exposes geometry from the last completed layout. Always check the returned flag: a newly declared element may not have any previous bounds. Declare a floating box's attachment target before the floating box. Use `get_viewport_size` for the current logical viewport size.

Input resolution uses the previously published hit geometry. Moving a target in your declaration therefore affects routing after that layout is published. This also explains why a popup first needs a published anchor and why a drag should use capture instead of retesting whether the pointer is inside the original box.

Next chapter · [Controls, forms, and custom interaction](03-controls-and-forms.md).
