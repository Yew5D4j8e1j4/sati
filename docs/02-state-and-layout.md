# 2. State, identity, and layout

Your application owns values such as the selected document, input buffers, and expansion flags. Sati keeps focus, pointer capture, text editing state, animation tracks, and other interaction data in its context. A stable element ID lets Sati associate that internal state with the same declaration across frames.

## Give controls stable identities

A string ID such as `"settings.guides"` names one element in a context. For repeated controls, derive each ID from the parent and a stable application key. This keeps focus and animation associated with the record when the rows reorder.

```odin
package main

import sati "../sati"

Record :: struct {
    id: u32,
    title: string,
    pinned: bool,
}

draw_records :: proc(records: []Record) {
    sati.box({width = sati.grow(), layout_direction = .TopToBottom}, "records")
    for &record in records {
        row := sati.child_id("records", "pin", record.id)
        sati.checkbox(record.title, &record.pinned, id = row)
    }
}
```

Use automatic IDs for declarations with a stable position among siblings. An omitted ID has meaning at the call site. On `box` it creates an automatic ID, while on queries such as `interact()` and `get_bounds()` it refers to the open element. An explicit ID is useful whenever another procedure must refer to the element later. Use distinct IDs for distinct elements, even when their labels are identical.

## Parent boxes decide how children share space

- Use `fit()` to size around content and `grow()` to share available space.
- Use `fixed(160)` or the number `160` for a fixed dimension.
- Use `percent(0.5)` for half the parent's available dimension.
- Set `layout_direction = .TopToBottom` for a column. A box defaults to a horizontal row.
- Use `padding` for the inside edge of a box and `child_gap` between its children.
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
