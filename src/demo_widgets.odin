package main

import "core:fmt"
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
table_cache := sati.Table_Sort_Cache{order = table_order[:]}
TABLE_DISABLED := [12]bool{false, false, true, false, false, true, false, false, true, false, false, false}
TABLE_COLUMNS := [3]sati.Table_Column{
	{title = "Value", width = 90, sortable = true}, {title = "Label"}, {title = "Info"},
}

widget_demo := Widget_Demo{enabled = true, value = 0.35, section = -1, menu_action = -1, split_ratio = 0.4, tree_expanded = {true, false, false, false, false, false}}
WIDGET_TABS := [7]string{"Controls", "Selection", "Scrolling", "More", "Appearance", "Layout", "Data"}
WIDGET_ITEMS := [6]string{"Background", "Surface", "Primary", "Accent", "Text", "Border"}
WIDGET_RADIO := [3]string{"Fast", "Balanced", "Quiet"}
WIDGET_MENU := [3]sati.Menu_Item{
	{label = "Refresh"}, {label = "Unavailable", disabled = true}, {label = "Reset value"},
}

demo_row_label :: proc(index: int, _: rawptr) -> string {
	return fmt.tprintf("Virtual row %06d", index + 1)
}

demo_custom_row :: proc(index: int, _: rawptr, ui: ^sati.Context) {
	{sati.box({width = 8, height = 8, corner_radius = 4, color = sati.theme_get(ui).color_accent}, ui = ui)}
	sati.label(demo_row_label(index, nil), {font_size = 14}, ui)
}

demo_split_content :: proc(index: int, _: rawptr, ui: ^sati.Context) {
	theme := sati.theme_get(ui)
	sati.box({width = sati.grow(), height = sati.grow(), padding = 8, color = theme.color_surface}, ui = ui)
	sati.label(index == 0 ? "Left pane" : "Right pane", ui = ui)
	sati.label("Drag the divider or focus it and use arrows.", {font_size = 13}, ui)
}

demo_table_compare :: proc(a, b: int, _: int, data: rawptr) -> int {
	items := cast(^[len(TABLE_VALUES)]int)data
	return (items^)[a] - (items^)[b]
}

demo_table_cell :: proc(row, col: int, data: rawptr, ui: ^sati.Context) {
	items := cast(^[len(TABLE_VALUES)]int)data
	if col == 0 {
		sati.label(fmt.tprintf("%d", (items^)[row]), {font_size = 14}, ui)
	} else if col == 1 {
		sati.label(fmt.tprintf("Item %02d", row), {font_size = 14}, ui)
	} else {
		sati.label("Read-only", {font_size = 13}, ui)
	}
}

demo_section_content :: proc(index: int, _: rawptr, ui: ^sati.Context) {
	settings := sati.widgets_get(ui)
	sati.box({width = sati.grow(), padding = int(settings.padding), color = sati.theme_get(ui).color_surface}, ui = ui)
	sati.label(fmt.tprintf("Section %d: ordinary widgets, no special event handling.", index + 1),
		{font_size = 14}, ui)
}

draw_widget_demo :: proc() {
	theme := sati.theme_get()
	sati.box({
		width = 660, padding = 16, child_gap = 12, layout_direction = .TopToBottom,
		color = theme.color_background, corner_radius = 16,
		border = sati.Border{width = 1, color = theme.color_border},
	}, "widgets.demo")
	sati.label("Library widgets", {font_size = 22})
	sati.tabs(WIDGET_TABS[:], &widget_demo.tab, {label_style = {font_size = 14}}, id = "widgets.tabs")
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
			result := sati.vlist(100_000, &widget_demo.virtual_selected, demo_row_label,
				config = {height = 180, draw_row = demo_custom_row}, id = "widgets.vlist")
			if result.activated {widget_demo.activated += 1}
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
		sati.radio_group(WIDGET_RADIO[:], &widget_demo.radio, {layout_direction = .LeftToRight}, "widgets.radio")
		{
			sati.box({child_gap = 16})
			sati.dropdown(WIDGET_RADIO[:], &widget_demo.dropdown, &widget_demo.dropdown_popup, id = "widgets.dropdown")
			action := sati.menu("Commands", WIDGET_MENU[:], &widget_demo.menu_popup, id = "widgets.menu")
			if action >= 0 {
				widget_demo.menu_action = action
				if action == 2 {widget_demo.value = 0.35}
			}
		}
		sati.label(fmt.tprintf("Mode: %s. Choice: %s. Last command: %d.",
			WIDGET_RADIO[widget_demo.radio], WIDGET_RADIO[widget_demo.dropdown], widget_demo.menu_action), {font_size = 14})
		sati.accordion(WIDGET_RADIO[:], &widget_demo.section, demo_section_content, id = "widgets.accordion")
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
		sati.split_pane(&widget_demo.split_ratio, demo_split_content, nil, {
			width = 600, height = 140, min_first = 60, min_second = 60,
		}, "widgets.split")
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
	case 6:
		{
			sati.box({child_gap = 16})
			sati.tree(TREE_NODES[:], &widget_demo.tree_selected, widget_demo.tree_expanded[:], {
				width = 240, height = 160, label_style = {font_size = 14},
			}, "widgets.tree")

			result := sati.table(len(TABLE_VALUES), &widget_demo.table_selected,
				&widget_demo.table_sort, &widget_demo.table_descending, {
					width = 400, height = 200, columns = TABLE_COLUMNS[:],
					compare = demo_table_compare, data = &TABLE_VALUES, sort_cache = &table_cache, draw_cell = demo_table_cell,
					disabled_items = TABLE_DISABLED[:],
				}, "widgets.table")
			if result.sorted {
				widget_demo.status = widget_demo.table_descending ? "Sorted descending" : "Sorted ascending"
			}
		}
		sati.label(fmt.tprintf("Tree row %d, table row %d. Tables sort by header click.",
			widget_demo.tree_selected, widget_demo.table_selected), {font_size = 14})
	}
}
