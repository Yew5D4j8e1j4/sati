# 8. Project: a searchable inventory

This standalone application combines a persistent `search_input`, a virtualized list (`virtual_list`), stable source record mapping (`matches`), and a confirmation `modal`. Save it as `examples/inventory/main.odin` and run `odin run examples/inventory -linker:lld` from the repository root.

Because visible row indices change whenever the filter query changes, the app keeps the selected source index via `matches[row]` while rebuilding the filtered slice, restoring `selected_row` if the previously selected record remains visible.

```odin
package main

import "core:fmt"
import "core:strings"
import sati "../../src"

RECORDS := [?]string{
	"North ridge", "East approach", "Shelter basin", "Lower ridge",
	"Timberline", "West approach", "Southern contour", "Upper basin",
}

Inventory :: struct {
	query:        [dynamic]u8,
	matches:      [len(RECORDS)]int,
	count:        int,
	selected_row: int,
	show_details: bool,
}

filter_records :: proc(inventory: ^Inventory) {
	previous_source := -1
	if inventory.count > 0 && inventory.selected_row >= 0 && inventory.selected_row < inventory.count {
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
	{
		sati.box({
			width            = sati.grow(),
			height           = sati.grow(),
			padding          = sati.insets(20),
			child_gap        = 12,
			layout_direction = .TopToBottom,
			color            = theme.color_background,
		}, "inventory")

		sati.text("Field inventory", {font_size = 24, color = theme.color_text_bright})

		search_cfg := sati.DEFAULT_SEARCH_INPUT
		search_cfg.width = sati.grow()
		search_cfg.placeholder = "Filter by name"
		search := sati.search_input(&inventory.query, search_cfg, "inventory.query")
		if search.changed {filter_records(inventory)}

		sati.text(
			fmt.tprintf("%d matching records", inventory.count),
			{font_size = 13, color = theme.color_text_secondary},
		)

		activated := false
		if inventory.count > 0 {
			list_cfg := sati.DEFAULT_VIRTUAL_LIST
			list_cfg.width = sati.grow()
			list_cfg.height = sati.fixed(160)
			list_cfg.row_height = 30
			list: sati.Virtual_List_Scope
			result := sati.virtual_list(&list, inventory.count, &inventory.selected_row, list_cfg, "inventory.results")
			for row in result.first ..< result.last {
				ink: sati.RGBA
				if sati.list_row(&list, row, &ink) {
					sati.text(RECORDS[inventory.matches[row]], {font_size = 13, color = ink})
				}
			}
			activated = result.activated
		}

		btn_cfg := sati.DEFAULT_BUTTON
		btn_cfg.disabled = inventory.count == 0
		if sati.button("Show details", btn_cfg, "inventory.open") || (activated && inventory.count > 0) {
			inventory.show_details = true
		}

		if inventory.show_details {
			sati.modal(&inventory.show_details, id = "inventory.details")
			if inventory.count > 0 && inventory.selected_row >= 0 && inventory.selected_row < inventory.count {
				source := inventory.matches[inventory.selected_row]
				sati.text(RECORDS[source], {font_size = 20, color = theme.color_text_bright})
				sati.text(fmt.tprintf("Record %03d", source + 1), {font_size = 13, color = theme.color_text_secondary})
			}
			if sati.button("Done", id = "inventory.done") {
				inventory.show_details = false
			}
		}
	}
}

main :: proc() {
	options := sati.DEFAULT_WINDOW
	options.fps = sati.Frame_Mode.OnDemand
	if sati.init("Field inventory", 540, 440, options) != .None {return}
	defer sati.deinit()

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
