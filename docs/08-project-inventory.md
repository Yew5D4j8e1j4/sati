# 8. Project: a searchable inventory

This application combines a persistent search field, a virtual list, stable record identity, and a dialog that shows the selected record. Save it as `inventory/main.odin` next to `sati/` and run `odin run inventory` from the repository root.

The visible row index can change when you filter. The application uses the selected record’s source index to preserve the selection during filtering. Rebuilding the filtered row mapping translates the previous selection to its new position, or starts at the first match if the old record is gone.

```odin
package main

import "core:fmt"
import "core:strings"
import sati "../sati"

RECORDS := [?]string{
    "North ridge", "East approach", "Shelter basin", "Lower ridge",
    "Timberline", "West approach", "Southern contour", "Upper basin",
}

Inventory :: struct {
    query: [dynamic]u8,
    matches: [len(RECORDS)]int,
    count: int,
    selected_row: int,
    details: sati.Overlay_State,
}

filter_records :: proc(inventory: ^Inventory) {
    previous_source := -1
    if inventory.count > 0 {
        previous_source = inventory.matches[inventory.selected_row]
    }
    inventory.count = 0
    inventory.selected_row = 0
    query := strings.to_lower(string(inventory.query[:]), context.temp_allocator)
    for record, source in RECORDS {
        name := strings.to_lower(record, context.temp_allocator)
        if query != "" && !strings.contains(name, query) {continue}
        row := inventory.count
        inventory.matches[row] = source
        if source == previous_source {inventory.selected_row = row}
        inventory.count += 1
    }
}

draw_inventory :: proc(inventory: ^Inventory) {
    theme := sati.get_palette()
    sati.box({
        width = sati.grow(), height = sati.grow(), padding = sati.insets(20), child_gap = 12,
        layout_direction = .TopToBottom, color = theme.color_background,
    }, "inventory")
    sati.label("Field inventory", {font_size = 24})

    search := sati.search_input(&inventory.query, {
        width = sati.grow(), placeholder = "Filter by name",
    }, "inventory.query")
    if search.changed {filter_records(inventory)}

    sati.label(fmt.tprintf("%d matching records", inventory.count))
    activated := false
    if inventory.count > 0 {
        list: sati.List_Scope
        result := sati.virtual_list(&list, inventory.count, &inventory.selected_row, {
            width = sati.grow(), height = 160, row_height = 30,
        }, "inventory.results")
        for row in result.first ..< result.last {
            ink: sati.RGBA
            if sati.list_row(&list, row, &ink) != nil {
                sati.label(RECORDS[inventory.matches[row]], {color = ink})
            }
        }
        activated = result.activated
    }

    if sati.button("Show details", {disabled = inventory.count == 0}, "inventory.open") || activated {
        sati.open_dialog(&inventory.details, "inventory.details")
    }
    if sati.dialog(&inventory.details) {
        if inventory.count > 0 {
            source := inventory.matches[inventory.selected_row]
            sati.label(RECORDS[source], {font_size = 20})
            sati.label(fmt.tprintf("Record %03d", source + 1))
        }
        if sati.button("Done", id = "inventory.done") {
            sati.close_overlay(&inventory.details)
        }
    }
}

main :: proc() {
    options := sati.WINDOW_DEFAULT
    options.fps = sati.Frame_Mode.OnDemand
    if sati.init("Field inventory", 540, 440, options) != .None {return}
    if !sati.show_window() {return}
    defer sati.deinit()
    _, _ = sati.load_font("assets/Inter-Regular.ttf")

    inventory: Inventory
    inventory.query.allocator = context.allocator
    defer delete(inventory.query)
    filter_records(&inventory)

    for sati.next_frame() {
        if !sati.begin_frame() {continue}
        draw_inventory(&inventory)
        _ = sati.end_frame()
        free_all(context.temp_allocator)
    }
}
```

The match array belongs to the application. Sati receives a row count and a pointer to the selection. The list scope is inside the nonempty branch, so it closes before the details button is submitted. The dialog uses its own stable ID and follows the overlay's focus rules.

To extend this project, keep a separate durable record ID once you allow records to be inserted or removed from the source array. See [Collections](api/widgets.md#collections) for table filtering that takes source indices directly.
