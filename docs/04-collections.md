# 4. Navigation and collections

Use `tabs` for peer views, `disclosure` for a standalone section, and `accordion` for a set of sections. Store the active tab as an integer. The accordion accepts either a selected-section index or a boolean slice for independently expanded sections. To make tabs appear at the top of a scrollable page, place the tab strip beside the page's scroll scope in a vertical parent.

## Draw only visible rows

Use `list` for a small collection. Use `virtual_list` when the size of the data should have little effect on the number of boxes submitted each frame. Supply the total count, then submit the rows in the half-open range `result.first ..< result.last`.

```odin
package main

import "core:fmt"
import sati "../sati"

draw_inventory :: proc(selected: ^int) {
    list: sati.List_Scope
    result := sati.virtual_list(&list, 100_000, selected, {
        width = sati.grow(), height = 240, row_height = 30,
    }, "inventory")
    for row in result.first ..< result.last {
        ink: sati.RGBA
        if sati.list_row(&list, row, &ink) != nil {
            sati.label(fmt.tprintf("Frame %06d", row + 1), {color = ink})
        }
    }
}
```

For variable-height rows, supply cumulative offsets including the leading zero and one final offset for the full extent. For three rows of heights 28, 46, and 32, pass `{0, 28, 74, 106}`. Update `offsets_revision` when the array contents change. A positive `load_more_threshold` lets the result signal that the built range is near the end. Your application decides when to fetch, and should avoid starting another fetch while one is pending.

## Separate record indices from visual positions

A tree contains flat source nodes. Set each root's `parent` to `-1` and place children after their parent in the source array. Store expansion and selection separately. Set `children_pending` for nodes whose descendants have yet to load. When `Tree_Result.pending_children` reports an expanded pending node, begin loading it and update the tree's revision when the model changes.

For a table, build a row using the index returned by `get_table_source_row`. Likewise, translate a display column through `get_table_source_column` when columns can move. The data may be ordered or filtered independently of its source representation.

```odin
package main

import sati "../sati"

draw_records :: proc(names: []string, selected, sort_column: ^int, descending: ^bool) {
    columns := [?]sati.Table_Column{{title = "Record"}}
    table: sati.Table_Scope
    result := sati.table(&table, len(names), selected, sort_column, descending, {
        width = sati.grow(), height = 200, columns = columns[:],
    }, "records.table")
    for row in result.first ..< result.last {
        ink: sati.RGBA
        if sati.table_row(&table, row, &ink) != nil {
            if sati.table_cell(&table) {
                index := sati.get_table_source_row(&table, row)
                sati.label(names[index], {color = ink})
            }
        }
    }
}
```

To enable sorting, set `sortable` on the relevant columns and supply `compare`. Keep resizable column widths and the `column_order` permutation in application state across frames. Use `visible_rows` for a filtered subset, or `order` for a full permutation. Increment `revision` when changing the supplied row mapping or the data used by the comparator. `Multi_Selection.items` and its range anchor refer to source indices, so sorting leaves the selected records intact.

[See the full table and tree examples in Sati Studio.](../src/layout.odin)

Next chapter · [Popups, focus, and drag-and-drop](05-overlays-and-input.md).
