# 2. State, identity, and layout

## The core frame rule

In Sati Phoenix, **the frame being built is not the frame receiving the click**:

1. **Input routing** (`begin_frame`) resolves pointer hits, scroll wheel deltas, keyboard navigation, and focus against the **`completed` frame** — the last layout that actually succeeded in `end_frame` and presented to the screen.
2. **Declaration** (between `begin_frame` and `end_frame`) builds a fresh candidate `building` frame while reading those already-resolved interaction results (`button`, `interact`, `get_response`, `previous_bounds`).
3. **Prepaint & Paint** compute layout, resolve clip rectangles, stack floating layers, and generate draw commands.
4. **Publish** (`end_frame`) swaps `building` into `completed` only if declaration, layout, and presentation succeed. If a frame is rejected or presentation transiently skips (e.g., mid-resize), `completed` stays intact so hit targets and input never desync from what is on screen.

## Give controls stable identities

A string key identifies a child relative to its open parent box (or the viewport root when no box is open). For loops or dynamic items, pass `sati.id(label, index)` with a stable record ID rather than a slice index so reordering rows preserves focus and hover capture:

```odin
package main

import sati "../../src"

Record :: struct {
	id:     u64,
	title:  string,
	pinned: bool,
}

draw_records :: proc(records: []Record) {
	sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 4}, "records")
	for &record in records {
		if sati.button(record.title, id = sati.id("pin", record.id)) {
			record.pinned = !record.pinned
		}
	}
}
```

Key rules for `ID`:

- `ID` is `union {string, Element_Key, Scoped_Element_Key, Element_ID}`.
- Passing `{}` (or omitting `id`) to a **declaration** (`box`, `button`, `interact` inside an open box, etc.) assigns an automatic sibling slot scoped to the current parent. Prefer explicit keys whenever siblings can be inserted, removed, or reordered.
- Passing `{}` to a **query** (`interact()`, `get_response()`, `get_element_id()`, `previous_bounds()`, `get_scroll_info()`) refers to the **currently open** box. Passing a string or `id(...)` looks under the open box.
- `get_element_id(id)` returns a resolved `Element_ID` handle (`{}` if unresolved). Use `child_id(parent_id, name, index)` to refer to a child inside a previously closed parent.
- Duplicate keys within the same frame reject the candidate frame cleanly rather than colliding silently.

### Ephemeral widget state with `element_state`

If a widget needs internal UI state across frames (like an animation value, popup open flag, or cached range) without forcing callers to store a struct, use `element_state($T, id)`:

- Entries are double-buffered POD slots keyed by `(Element_ID, typeid)` inside Sati's arena.
- Entries touched during the current frame survive publish; entries no longer rendered are reclaimed in $O(1)$ on swap without destructors. **Do not store owning heap allocations inside `T`**.
- Use `element_state_remove($T, id)` to drop an entry explicitly.

## Boxes, sizing, and lexical scopes

`sati.box` opens an element and automatically closes it via `@(deferred_in_out)` when the surrounding lexical block exits:

- `fit(min = 0, max = 0)`: shrinks to fit children plus padding.
- `grow(min = 0, max = 0, weight = 0)`: fills remaining space on its parent's main axis (or fills cross-axis width/height). Nonzero `weight` distributes space proportionally (`weight <= 0` defaults to equal share `1`).
- `fixed(size)`: exact logical coordinates.
- `percent(fraction)`: fraction of parent's inner dimension in `0..=1` (values `> 1` reject the frame cleanly).
- `layout_direction`: `.LeftToRight` (default) or `.TopToBottom`.
- `alignment`: `{x, y}` using `.Start`, `.Center`, `.End`, or `.Space_Between` (distributes leftover space evenly between children along the parent's flow axis).
- `padding`: `Insets{left, top, right, bottom}` or `insets(value)`.

Manual `open_box` / `close_box` pairs share the exact same underlying path when a lexical scope doesn't fit (always close in exact LIFO order).

### Scoped calls inside `if` conditions

Any scoped procedure (`box`, `open_popover`/`popover`, `open_modal`/`modal`, `table_row`, `table_cell`, `list_row`, `tree_row`) that returns a scope/opened flag using `@(deferred_in_out)` must only keep children inside the successful branch:

```odin
if sati.table_row(&tbl, row, &ink) {
	if sati.table_cell(&tbl, 0) {
		sati.text(name, {color = ink})
	}
}
```

## Published geometry and floating layers

`previous_bounds(id)` returns `(Bounds, bool)` from the `completed` frame. Always check the boolean: newly declared elements have no completed bounds on their first frame.

Set `floating.anchor` to `.Parent`, `.Viewport`, or `.Element` on `Box_Config` to take a box out of normal flow into an independent layer ordered by `floating.z_index`:

- For `.Element`, pass `floating.target` referencing an element declared **earlier** in the same frame.
- `clamp_to_viewport = true` keeps the box within viewport bounds.
- `flip_on_overflow = true` mirrors `target_alignment`, `self_alignment`, and `offset` across an overflowing axis if the flipped placement overflows less.
- `pointer_blocker = true` blocks pointer hits, hover, and wheel scrolling from reaching elements behind the floating layer.
- `window_hit_region` marks custom window chrome regions (`Draggable`, `Resize_*`) queried by `get_window_hit_region`.

Next chapter · [Controls, forms, and custom interaction](03-controls-and-forms.md).
