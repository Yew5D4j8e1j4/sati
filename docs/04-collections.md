# 4. Navigation and collections

## Tabs, radio groups, and disclosures

- **`tabs(&selected, labels, config, id)`** renders a horizontal tab bar (`Left`/`Right` arrow keys or clicks) and returns `true` when `selected^` changes.
- **`radio_group(&selected, labels, config, id)`** renders a single-Tab-stop group (`Up`/`Down`/`Left`/`Right` arrows or clicks) and returns `true` when `selected^` changes.
- **`disclosure(label, &expanded, config, id)`** toggles `expanded^` on click/`Enter`/`Space` and returns `expanded^`, so you can guard the collapsible body directly with `if sati.disclosure("Details", &show_details, id = "details") { ... }`.

Place a `tabs` bar above a `scroll_pane` inside a `.TopToBottom` parent so the tab bar stays pinned while only the body scrolls.

## Draw only visible rows with `virtual_list`

Use `scroll_pane` for small static lists. Use `virtual_list` whenever collections can reach thousands or hundreds of thousands of items: you pass `count`, and `virtual_list` returns `[result.first ..< result.last]` for the visible viewport plus overscan.

```odin
package main

import "core:fmt"
import sati "../../src"

draw_rows :: proc(selected: ^int) {
	list: sati.Virtual_List_Scope
	res := sati.virtual_list(&list, 100_000, selected, id = "rows")
	for row in res.first ..< res.last {
		ink: sati.RGBA
		if sati.list_row(&list, row, &ink) {
			sati.text(fmt.tprintf("Row %06d", row + 1), {font_size = 12, color = ink})
		}
	}
}
```

Key capabilities on `Virtual_List_Config`:

- **Variable row heights (`row_offsets`)**: supply cumulative offsets of length `count + 1` starting at `0` (for row heights 28, 46, 32 pass `{0, 28, 74, 106}`).
- **Multi-selection (`multi_selection: ^Multi_Selection`)**: tracks selected **source** indices across `Shift+Click`/`Shift+Arrow`, `Primary+Click`, and `Primary+A`.
- **Source indirection (`source_rows: []int`)**: maps display row indices (`0..<count`) to source indices so filtering/sorting keeps `Multi_Selection` attached to underlying items.
- **Infinite scroll hint (`load_more_threshold`)**: sets `result.near_end = true` when `last >= count - threshold`.
- **Programmatic scrolling**: call `virtual_scroll_to_row(list.viewport_id, top, height, .Nearest)` once you know the target row span (`virtual_row_span`).

## Composable tables (`table`)

`table` composes on `virtual_list` and adds a pinned horizontally synced header row, clickable column sort indicators, live draggable column resize dividers, and automatic horizontal scrolling:

```odin
package main

import sati "../../src"

draw_records :: proc(names: []string, widths: []f32, order: []int, selected, sort_col: ^int, sort_desc: ^bool, on_sort: proc()) {
	cols := [?]sati.Table_Column{
		{title = "ID", width = 70, min_width = 50, sortable = true, resizable = true},
		{title = "Name", min_width = 140, weight = 1, sortable = true, resizable = true},
	}
	cfg := sati.DEFAULT_TABLE
	cfg.width = sati.grow()
	cfg.height = sati.fixed(260)
	cfg.columns = cols[:]
	cfg.column_widths = widths
	cfg.source_rows = order

	tbl: sati.Table_Scope
	res := sati.table(&tbl, len(order), selected, sort_col, sort_desc, cfg, "records.table")
	if res.sort_changed {on_sort()}

	for row in res.first ..< res.last {
		ink: sati.RGBA
		if sati.table_row(&tbl, row, &ink) {
			src := sati.table_source_row(&tbl, row)
			if sati.table_cell(&tbl, 1) {
				sati.text(names[src], {font_size = 12, color = ink})
			}
		}
	}
}
```

Pass a persistent `[]f32` slice for `column_widths` (matching `len(columns)`) to enable dragging column dividers. Keep `sort_column` and `sort_descending` in app state; Sati flips them and sets `res.sort_changed` so your app can re-sort `source_rows` cleanly.

## Hierarchical trees (`tree`)

`tree` flattens a caller-owned flat preorder `[]Tree_Node` array (`parent = -1` for roots; children follow their parent) using a caller-owned `expanded: []bool` slice, and delegates virtual rendering to `virtual_list`:

- Inside `for row in res.first ..< res.last`, open each visible row with `sati.tree_row(&scope, row, &ink)`.
- Translate display row index `row` back to your flat node index with `sati.tree_node_index(&scope, row)` and its indentation depth with `sati.tree_node_depth(&scope, row)`.
- Built-in interaction supports twistie chevron clicks, branch double-click expand/collapse, `Up`/`Down`/`PageUp`/`PageDown`/`Home`/`End`, and `Right`/`Left` (expand / step into first child / collapse / jump to parent).

See Tabs 2 and 3 in [the demo](../examples/demo/layout.odin) for full working examples of the 10,000-row table and tree.

Next chapter · [Popups, focus, and drag-and-drop](05-overlays-and-input.md).
