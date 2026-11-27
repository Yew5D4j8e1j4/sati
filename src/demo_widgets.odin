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
}

widget_demo := Widget_Demo{enabled = true, value = 0.35}
WIDGET_TABS := [3]string{"Controls", "Selection", "Scrolling"}
WIDGET_ITEMS := [6]string{"Background", "Surface", "Primary", "Accent", "Text", "Border"}

demo_row_label :: proc(index: int, _: rawptr) -> string {
	return fmt.tprintf("Virtual row %06d", index + 1)
}

draw_widget_demo :: proc() {
	theme := sati.theme_get()
	sati.box({
		width = 660, padding = 16, child_gap = 12, layout_direction = .TopToBottom,
		color = theme.color_background, corner_radius = 16,
		border = sati.Border{width = 1, color = theme.color_border},
	}, "widgets.demo")
	sati.label("Library widgets", {font_size = 22})
	sati.tabs(WIDGET_TABS[:], &widget_demo.tab, id = "widgets.tabs")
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
		sati.label("Click or drag. Arrows step; Home/End jump; Page keys take larger steps.", {font_size = 13})
	case 1:
		{
			sati.box({child_gap = 16})
			if sati.list(WIDGET_ITEMS[:], &widget_demo.selected, {height = 180}, "widgets.list").activated {
				widget_demo.activated += 1
			}
			result := sati.vlist(100_000, &widget_demo.virtual_selected, demo_row_label,
				config = {height = 180}, id = "widgets.vlist")
			if result.activated {widget_demo.activated += 1}
		}
		sati.label(fmt.tprintf("Selection: %s / row %d. Activations: %d",
			WIDGET_ITEMS[widget_demo.selected], widget_demo.virtual_selected + 1, widget_demo.activated),
			{font_size = 14})
		sati.label("Each list is one Tab stop. Up/Down select; Enter or double-click activates.", {font_size = 13})
	case 2:
		{
			sati.scroll_area({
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
	}
}
