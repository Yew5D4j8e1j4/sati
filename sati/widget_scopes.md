# Inline widget scopes

Open the widget inside an Odin block. Submit rows, cells, or sections inside
that block; Sati closes each scope at the end of its block.

| Open | Submit inside |
|---|---|
| `list` / `vlist` with `List_Scope` | `list_row` for each index in `[first, last)` |
| `tree` with `Tree_Scope` | `tree_row` for each visible row; `tree_node_index` gives the source index |
| `table` with `Table_Scope` | `table_row`, then `table_column` in column order |
| `tabs` / `radio_group` | `tab_item` / `radio_item` in display order |
| `accordion` / `split_pane` | `accordion_section` for each header; two `split_section` blocks |
| `grid` / `tilepane` | Explicit `grid_cell` coordinates / sequential `tile` blocks |

```odin
{
    view: sati.Table_Scope
    result := sati.table(&view, len(files), &selected, &sort_column, &descending, {
        columns = columns[:], order = order[:], height = 280,
    }, "files")
    for row in result.first ..< result.last {
        sati.table_row(&view, row)
        file := files[sati.table_row_index(&view, row)]
        if sati.table_column(&view) {sati.label(file.name)}
        if sati.table_column(&view) {sati.label(file.size_text)}
    }
    sort_changed = result.sorted
}
// If sort_changed, update order for the next frame.
```

- Virtualized rows expose a half-open display range. Submit in ascending order.
  Sati reserves space for skipped rows. Table selection uses source indices;
  supply `order` as a display-to-source permutation, or `nil` for source order.
- Grid tracks are explicit sizes in layout units. Cells may span tracks and
  may be submitted out of order. TilePane uses equal tile sizes and wraps at
  the available width; flexible widths reflow after Clay measures them.
- Existing label and callback overloads still work. Inline scopes take
  ordinary Odin widget calls, with no content callback or opaque data pointer.
