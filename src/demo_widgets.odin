package main

import "core:fmt"
import "core:slice"
import sati "../sati"

Widget_Demo :: struct {
	checked: bool,
	enabled: bool,
	value: f32,
	tab: int,
	selected: int,
	virtual_selected: int,
	activated: int,
	radio, dropdown, section: int,
	dropdown_popup, menu_popup: sati.Popup_State,
	menu_action: int,
	compact, light, details: bool,
	status: string,
	split_ratio: f32,
	tree_selected, table_selected, table_sort: int,
	tree_expanded: [6]bool,
	table_descending: bool,
}

TREE_NODES := [6]sati.Tree_Node{
	{"Documents", -1, false}, {"Notes", 0, false}, {"Archive", 0, false},
	{"2024", 2, false}, {"Pictures", -1, false}, {"Trash", 4, true},
}
TABLE_VALUES := [12]int{5, 3, 9, 1, 7, 2, 8, 4, 6, 0, 11, 10}
table_order: [len(TABLE_VALUES)]int
TABLE_DISABLED := [12]bool{false, false, true, false, false, true, false, false, true, false, false, false}
TABLE_COLUMNS := [3]sati.Table_Column{
	{title = "Value", width = 90, sortable = true}, {title = "Label"}, {title = "Info"},
}

widget_demo := Widget_Demo{enabled = true, value = 0.35, section = -1, menu_action = -1, split_ratio = 0.4,
	table_sort = -1, tree_expanded = {true, false, false, false, false, false}}
WIDGET_TABS := [7]string{"Controls", "Selection", "Scrolling", "More", "Appearance", "Layout", "Data"}
WIDGET_ITEMS := [6]string{"Background", "Surface", "Primary", "Accent", "Text", "Border"}
WIDGET_RADIO := [3]string{"Fast", "Balanced", "Quiet"}
WIDGET_MENU := [3]string{"Refresh", "Unavailable", "Reset value"}
WIDGET_MENU_DISABLED := [3]bool{false, true, false}

draw_widget_demo :: proc() {
	theme := sati.theme_get()
	sati.box({
		width = 660, padding = 16, child_gap = 12, layout_direction = .TopToBottom,
		color = theme.color_background, corner_radius = 16,
		border = sati.Border{width = 1, color = theme.color_border},
	}, "widgets.demo")
	sati.label("Library widgets", {font_size = 22})
	{
		tabs: sati.Tabs_Scope
		sati.tabs(&tabs, len(WIDGET_TABS), &widget_demo.tab, id = "widgets.tabs")
		for title, index in WIDGET_TABS {
			if sati.tab_item(&tabs, index) {sati.label(title, {font_size = 14})}
		}
	}
	switch widget_demo.tab {
	case 0:
		{
			sati.box({child_gap = 24, child_alignment = {y = .Center}})
			sati.checkbox("Checked", &widget_demo.checked, id = "widgets.check")
			sati.toggle("Enabled", &widget_demo.enabled, id = "widgets.toggle")
		}
		sati.label(fmt.tprintf("Value: %.0f%%", widget_demo.value * 100), {font_size = 16})
		sati.slider(&widget_demo.value, {
			width = 360, disabled = !widget_demo.enabled,
		}, id = "widgets.slider")
		sati.progress(widget_demo.value, {width = 360}, id = "widgets.progress")
		sati.tooltip("Use Space or Enter to enable or disable the slider.", "widgets.toggle")
		sati.label("Click or drag. Arrows step; Home/End jump; Page keys take larger steps.", {font_size = 13})
	case 1:
		{
			sati.box({child_gap = 16})
			if sati.list(WIDGET_ITEMS[:], &widget_demo.selected, {height = 180}, "widgets.list").activated {
				widget_demo.activated += 1
			}
			{
				list: sati.List_Scope
				result := sati.vlist(&list, 100_000, &widget_demo.virtual_selected, {height = 180}, "widgets.vlist")
				if result.activated {widget_demo.activated += 1}
				for index in result.first ..< result.last {
					sati.list_row(&list, index)
					{sati.box({width = 8, height = 8, corner_radius = 4, color = theme.color_accent})}
					sati.label(fmt.tprintf("Virtual row %06d", index + 1), {font_size = 14})
				}
			}
		}
		sati.label(fmt.tprintf("Selection: %s / row %d. Activations: %d",
			WIDGET_ITEMS[widget_demo.selected], widget_demo.virtual_selected + 1, widget_demo.activated),
			{font_size = 14})
		sati.label("Each list is one Tab stop. Up/Down select; Enter or double-click activates.", {font_size = 13})
	case 2:
		{
			sati.scrollpane({
				width = 580, height = 180, horizontal = true, child_gap = 8,
				color = theme.color_surface, corner_radius = 8,
			}, "widgets.scroll")
			for index in 0 ..< 20 {
				{
					sati.box({
						width = 760, height = 36, padding = 8, color = theme.color_background,
						corner_radius = 6,
					})
					sati.label(fmt.tprintf("Scrollable content row %02d — content is wider and taller than the viewport.", index + 1),
						{font_size = 14})
				}
			}
		}
		sati.label("Wheel to scroll; drag a thumb or click its track to page. Bars also support keyboard navigation.",
			{font_size = 13})
	case 3:
		{
			radio: sati.Radio_Scope
			sati.radio_group(&radio, len(WIDGET_RADIO), &widget_demo.radio,
				{layout_direction = .LeftToRight}, "widgets.radio")
			for title, index in WIDGET_RADIO {
				sati.radio_item(&radio, index)
				sati.label(title)
			}
		}
		{
			sati.box({child_gap = 16})
			sati.dropdown(WIDGET_RADIO[:], &widget_demo.dropdown, &widget_demo.dropdown_popup, id = "widgets.dropdown")
			action := sati.menu("Commands", WIDGET_MENU[:], &widget_demo.menu_popup,
				{disabled_items = WIDGET_MENU_DISABLED[:]}, "widgets.menu")
			if action >= 0 {
				widget_demo.menu_action = action
				if action == 2 {widget_demo.value = 0.35}
			}
		}
		sati.label(fmt.tprintf("Mode: %s. Choice: %s. Last command: %d.",
			WIDGET_RADIO[widget_demo.radio], WIDGET_RADIO[widget_demo.dropdown], widget_demo.menu_action), {font_size = 14})
		{
			accordion: sati.Accordion_Scope
			sati.accordion(&accordion, len(WIDGET_RADIO), &widget_demo.section, id = "widgets.accordion")
			for title, index in WIDGET_RADIO {
				if sati.accordion_section(&accordion, index, title) {
					sati.box({width = sati.grow(), padding = 8, color = theme.color_surface})
					sati.label(fmt.tprintf("Section %d: ordinary widgets.", index + 1), {font_size = 14})
				}
			}
		}
		if sati.disclosure("Details", &widget_demo.details, id = "widgets.disclosure") {
			sati.label("Popups trap Tab, dismiss on Escape or outside click, and restore their trigger's focus.",
				{font_size = 14, wrap_mode = .Words})
		}
	case 4:
		if sati.toggle("Compact widgets", &widget_demo.compact, id = "widgets.compact") {
			settings := sati.widgets_get()
			defaults := sati.WIDGETS_DEFAULT
			settings.spacing = widget_demo.compact ? 4 : defaults.spacing
			settings.padding = widget_demo.compact ? 4 : defaults.padding
			settings.control_height = widget_demo.compact ? 32 : defaults.control_height
			settings.row_height = widget_demo.compact ? 26 : defaults.row_height
			settings.corner_radius = widget_demo.compact ? 3 : defaults.corner_radius
		}
		if sati.toggle("Light mode", &widget_demo.light, id = "widgets.light") {
			sati.theme_set(widget_demo.light ? sati.Theme_Mode.Light : sati.Theme_Mode.Dark)
		}
		sati.button("Inherited defaults", id = "widgets.defaults")
		sati.button("Local override", {height = 52, corner_radius = 0, padding = 0}, "widgets.override")
		sati.label("Settings affect widgets only. Raw box/text primitives stay unchanged.", {font_size = 14})
	case 5:
		{
			split: sati.Split_Scope
			sati.split_pane(&split, &widget_demo.split_ratio, {
				width = 600, height = 140, min_first = 60, min_second = 60,
			}, "widgets.split")
			for title in ([2]string{"Left pane", "Right pane"}) {
				sati.split_section(&split)
				sati.box({width = sati.grow(), height = sati.grow(), padding = 8, color = theme.color_surface})
				sati.label(title)
				sati.label("Drag the divider or focus it and use arrows.", {font_size = 13})
			}
		}
		sati.label(fmt.tprintf("Split ratio: %.0f%%", widget_demo.split_ratio * 100), {font_size = 14})
		image := sati.load_image("assets/Graves.png")
		{
			sati.box({child_gap = 12, child_alignment = {y = .Center}, layout_direction = .LeftToRight})
			sati.image(image, {width = 96, height = 96}, id = "widgets.image")
			sati.icon(image, {size = 32}, id = "widgets.icon")
			sati.separator({axis = .Vertical, height = 48})
			sati.spacer(8, 0)
			sati.label("Image and icon widgets use ordinary boxes and the theme.", {font_size = 14})
		}
		draw_demo_grid_and_tiles()
	case 6:
		sorted := false
		{
			sati.box({child_gap = 16})
			{
				tree: sati.Tree_Scope
				result := sati.tree(&tree, TREE_NODES[:], &widget_demo.tree_selected, widget_demo.tree_expanded[:],
					{width = 220, height = 160}, "widgets.tree")
				for row in result.first ..< result.last {
					sati.tree_row(&tree, row)
					node := sati.tree_node_index(&tree, row)
					sati.label(TREE_NODES[node].label, {font_size = 14})
				}
			}
			{
				order := widget_demo.table_sort >= 0 ? table_order[:] : nil
				table: sati.Table_Scope
				result := sati.table(&table, len(TABLE_VALUES), &widget_demo.table_selected,
					&widget_demo.table_sort, &widget_demo.table_descending, {
						width = 400, height = 200, columns = TABLE_COLUMNS[:], order = order,
						disabled_items = TABLE_DISABLED[:],
					}, "widgets.table")
				sorted = result.sorted
				for row in result.first ..< result.last {
					sati.table_row(&table, row)
					index := sati.table_row_index(&table, row)
					if sati.table_column(&table) {sati.label(fmt.tprintf("%d", TABLE_VALUES[index]), {font_size = 14})}
					if sati.table_column(&table) {sati.label(fmt.tprintf("Item %02d", index), {font_size = 14})}
					if sati.table_column(&table) {sati.label("Read-only", {font_size = 13})}
				}
			}
		}
		if sorted {
			for &source, index in table_order {source = index}
			slice.sort_by(table_order[:], proc(a, b: int) -> bool {
				return widget_demo.table_descending ? TABLE_VALUES[a] > TABLE_VALUES[b] : TABLE_VALUES[a] < TABLE_VALUES[b]
			})
			widget_demo.status = widget_demo.table_descending ? "Sorted descending" : "Sorted ascending"
		}
		sati.label(fmt.tprintf("Tree row %d, table row %d. Tables sort by header click.",
			widget_demo.tree_selected, widget_demo.table_selected), {font_size = 14})
	}
}

draw_demo_grid_and_tiles :: proc() {
	theme := sati.theme_get()
	cols := [2]f32{100, 165}
	rows := [2]f32{30, 32}
	{
		grid: sati.Grid_Scope
		if sati.grid(&grid, {columns = cols[:], rows = rows[:], column_gap = 8, row_gap = 4}, "widgets.grid") {
			{
				sati.grid_cell(&grid, 0, 0)
				sati.label("Grid")
			}
			{
				sati.grid_cell(&grid, 0, 1, {color = theme.color_surface, padding = 4})
				sati.label("Two distinct widths", {font_size = 14})
			}
			{
				sati.grid_cell(&grid, 1, 0, {column_span = 2, color = theme.color_surface, padding = 4})
				sati.label("This cell spans both columns", {font_size = 14})
			}
		}
	}
	{
		tiles: sati.Tilepane_Scope
		sati.tilepane(&tiles, {width = 330, tile_width = 100, tile_height = 36, gap = 6}, "widgets.tiles")
		for index in 0 ..< 5 {
			sati.tile(&tiles)
			sati.button(fmt.tprintf("Tile %d", index + 1), {width = sati.grow(), height = sati.grow()})
		}
	}
}
