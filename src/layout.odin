package main

import "core:fmt"
import "core:math"
import SDL "vendor:sdl3"
import sati "../sati"

gallery_page: int
GALLERY_PAGES := [8]string{"Original", "Buttons", "Controls", "Navigation", "Overlays", "Rows", "Inputs", "Images"}

render_frame :: proc(/*I swear if u add a parameter to this again imma crash out*/) {
	sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom,
		color = sati.theme_get().color_background}, "showcase")
	{
		sati.box({width = sati.grow(), padding = {left = 24, right = 24, top = 16, bottom = 8},
			layout_direction = .TopToBottom})
		sati.tabs(GALLERY_PAGES[:], &gallery_page, {width = sati.grow(), item_width = 104, arrows = true}, "showcase.navigation")
	}
	{
		sati.scrollpane({width = sati.grow(), height = sati.grow(), horizontal = gallery_page == 0 || gallery_page == 7,
			layout_direction = .TopToBottom}, sati.id_child("showcase", "page", u32(gallery_page)))
		
			sati.box({width = sati.grow(), padding = 24, layout_direction = .TopToBottom, child_gap = 20})
			switch gallery_page {
			case 0: draw_original_demo()
			case 1: draw_button_demo()
			case 2:
				sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "controls-gallery")
				draw_choice_gallery()
				draw_range_gallery()
			case 3: draw_navigation_gallery()
			case 4: draw_overlay_gallery()
			case 5: draw_rows_gallery()
			case 6: draw_input_gallery()
			case 7: draw_image_gallery()
			}
	}
}

draw_original_demo :: proc() {
	sati.box({padding = 32, child_gap = 20, layout_direction = .TopToBottom})

	sati.text(
		"Clay, Odin, SDL3, StrawBerryyBreastMilk",
		{color = FONT_COLOR, font = mono_font, font_size = 28},
	)

	{
		sati.box(
			{child_gap = 12, child_alignment = {y = .Center}, layout_direction = .LeftToRight},
		)

		{
			sati.box(
				{
					width  = sati.fixed(88),
					height = sati.fixed(88),
					color  = {255, 230, 255, 255},
					border = sati.Border{inset = -3, width = 2, color = {255, 230, 255, 255}},
					shadow = sati.Shadow{color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16},
				},
			)
		}

		{
			sati.box(
				id = "circle",
				config = {
					width  = sati.fixed(88), 
					height = sati.fixed(88),
					corner_radius = 44,
					color = sati.gradient_linear(
						{255, 230, 255, 255},
						{104, 40, 148, 255},
						45,
					),
				},
			)
		}

		{sati.box(
				{
					sizing = {width = sati.fixed(88), height = sati.fixed(88)},
					color = {48, 46, 84, 255},
					corner_radius = sati.Corner_Radius{topLeft = 44, bottomRight = 44},
					border = []sati.Border{
						{
							inset = 0,
							width = 1,
							color = {255, 230, 255, 255},
						},
						{
							inset = 8,
							width = 2,
							color = {168, 166, 200, 255},
						},
					},
				},
			)
		}

		{graves := sati.load_image("assets/Graves.png")
			sati.box(
				{
					image = graves,
					corner_radius = sati.all(12),
					sizing = sati.image_sizing(graves, 120, 160),
				},
			)
		}
		{graves := sati.load_image("assets/graves.jpg")
			sati.box(
				{
					image = graves,
					corner_radius = sati.all(6),
					sizing = sati.image_sizing(graves, 260.0, 260.0),
				},
			)
		}
		{magik  := sati.load_image("assets/magik.jpg")
			sati.box(
				{
					image = magik,
					corner_radius = sati.all(12),
					sizing = sati.image_sizing(magik, 120, 160),
				},
			)
		}
	}
}

button_preview_selected: bool
button_gallery_status := "Tab to focus. Hold Space or the mouse button to press."

draw_button_demo :: proc() {
	theme := sati.theme_get()
	heading := sati.widgets_get().button_font
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "button-gallery")
	sati.label("Button states", {font = heading, font_size = 30})
	sati.label("Feedback, focus and persistent selection.", {color = theme.color_text_muted})
	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}

	{
		sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 12})
		sati.label("Interactive preview", {font = heading, font_size = 14})
		icon := sati.load_image("assets/button-preview.png")
		{
			sati.box({
				width = sati.grow(), height = 96, color = theme.color_input, child_gap = 8,
				child_alignment = {x = .Center, y = .Center}, border = sati.Border{width = 1, color = theme.color_line},
			})
			if sati.activated("button-gallery.preview") {
				button_preview_selected = !button_preview_selected
				button_gallery_status = button_preview_selected ? "Preview selected" : "Preview cleared"
			}
			sati.button("Preview", {icon = icon, selected = button_preview_selected}, "button-gallery.preview")
			sati.button("Unavailable", {disabled = true}, "button-gallery.unavailable")
		}
		sati.label(button_gallery_status, {font_size = 12, color = theme.color_text_muted, wrap_mode = .Words})
	}

	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
	{
		sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 12})
		sati.label("Action hierarchy", {font = heading, font_size = 14})
		for variant in ([4]sati.Button_Variant{.Primary, .Default, .Ghost, .Destructive}) {
			desc := BUTTON_ACTIONS[variant]
			{
				sati.box({
					width = sati.grow(), height = 56, padding = {left = 12, right = 12},
					child_alignment = {y = .Center},
					border = sati.Border{width = sati.Border_Width{bottom = 1}, color = theme.color_line},
				})
				{
					sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 2})
					sati.label(desc.name, {font = heading})
					sati.label(desc.description, {font_size = 11, color = theme.color_text_muted})
				}
				if sati.button(desc.action, {variant = variant}, sati.id_child("button-gallery", "action", u32(variant))) {
					button_gallery_status = desc.result
				}
			}
		}
	}
}

gallery_checked: bool
gallery_switch := true
gallery_radio: int

draw_choice_gallery :: proc() {
	theme := sati.theme_get()
	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
	sati.label("Selection controls", {font = sati.widgets_get().button_font, font_size = 14})
	sati.box({width = sati.grow(), padding = 16, color = theme.color_input, child_gap = 24,
		border = sati.Border{width = 1, color = theme.color_line}})
	sati.checkbox("Show guides", &gallery_checked, id = "gallery.check")
	sati.toggle("Live preview", &gallery_switch, id = "gallery.switch")
	{
		radio: sati.Radio_Scope
		sati.radio_group(&radio, 2, &gallery_radio, id = "gallery.radio")
		{sati.radio_item(&radio, 0); sati.label("Compact")}
		{sati.radio_item(&radio, 1); sati.label("Comfortable")}
	}
}

gallery_slider := f32(0.56)
gallery_vertical_slider := f32(0.35)
gallery_scroll := f32(68)
gallery_split := f32(0.45)

draw_range_gallery :: proc() {
	theme := sati.theme_get()
	{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
	sati.label("Continuous controls", {font = sati.widgets_get().button_font, font_size = 14})
	{
		sati.box({width = sati.grow(), padding = 16, child_gap = 24, color = theme.color_input,
			child_alignment = {y = .Center}, border = sati.Border{width = 1, color = theme.color_line}})
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8})
			sati.label(fmt.tprintf("Level  %.0f%%", gallery_slider * 100))
			sati.slider(&gallery_slider, {width = sati.grow()}, "gallery.slider")
			sati.progress(gallery_slider, {width = sati.grow(), height = 4}, "gallery.progress")
			sati.label("Scroll position")
			sati.scrollbar(&gallery_scroll, 100, 300, {width = sati.grow()}, "gallery.scrollbar")
		}
		sati.slider(&gallery_vertical_slider, {height = 126, axis = .Vertical}, "gallery.vertical-slider")
	}
	{
		split: sati.Split_Scope
		sati.split_pane(&split, &gallery_split, {width = sati.grow(), height = 88, color = theme.color_background}, "gallery.split")
		for caption in ([2]string{"Left pane", "Right pane"}) {
			sati.split_section(&split)
			sati.box({width = sati.grow(), height = sati.grow(), color = theme.color_sidebar,
				child_alignment = {x = .Center, y = .Center}})
			sati.label(caption, {color = theme.color_text_secondary})
		}
	}
}

gallery_document: int
gallery_section: int
gallery_segment: int
GALLERY_DOCUMENTS := [5]string{"app.odin", "layout.odin", "theme.odin", "widgets.odin", "image.odin"}
GALLERY_SECTIONS := [3]string{"General", "Appearance", "Advanced"}
GALLERY_SEGMENTS := [3]string{"List", "Grid", "Details"}

draw_navigation_gallery :: proc() {
	theme := sati.theme_get()
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "navigation-gallery")
	sati.label("Navigation & tabs", {font = sati.widgets_get().button_font, font_size = 30})
	sati.label("Document tabs", {font = sati.widgets_get().button_font})
	disabled := [5]bool{false, false, true, false, false}
	sati.tabs(GALLERY_DOCUMENTS[:], &gallery_document, {
		kind = .Document, width = 370, item_width = 100, arrows = true, elide = "…", disabled_items = disabled[:],
	}, "gallery.documents")
	{sati.box({width = sati.grow(), height = 58, padding = 12, color = theme.color_input,
		border = sati.Border{width = 1, color = theme.color_line}, child_alignment = {y = .Center}})
	sati.label(GALLERY_DOCUMENTS[gallery_document], {font = mono_font, color = theme.color_text_secondary})}

	sati.label("Section tabs", {font = sati.widgets_get().button_font})
	sati.tabs(GALLERY_SECTIONS[:], &gallery_section, {width = 312}, "gallery.sections")
	sati.label(GALLERY_SECTIONS[gallery_section], {color = theme.color_text_secondary})

	sati.label("Segmented control", {font = sati.widgets_get().button_font})
	sati.tabs(GALLERY_SEGMENTS[:], &gallery_segment, {kind = .Segmented, width = 226, item_width = 72}, "gallery.segments")
	sati.label(GALLERY_SEGMENTS[gallery_segment], {color = theme.color_text_secondary})
}

Button_Action :: struct {
	name, description, action, result: string,
}

BUTTON_ACTIONS := [sati.Button_Variant]Button_Action{
	.Primary = {name = "Primary", description = "The main action.", action = "Apply changes", result = "Preview changes applied"},
	.Default = {name = "Default", description = "Ordinary actions.", action = "Preferences", result = "Preferences selected"},
	.Ghost = {name = "Ghost", description = "Low visual priority.", action = "Cancel", result = "Preview cancelled"},
	.Destructive = {name = "Destructive", description = "Destructive actions only.", action = "Delete file", result = "Delete preview activated"},
}

OVERLAY_CHOICES := [?]string{"Inter", "Unavailable font", "JetBrains Mono", "Noto Sans"}
OVERLAY_COMMANDS := [?]string{"Refresh preview", "Unavailable command", "Reset preview"}
OVERLAY_DISABLED := [?]bool{false, true, false, false}

gallery_overlay_choice: int
gallery_overlay_result := "Ready"
gallery_guides: bool
gallery_dropdown, gallery_menu, gallery_rich_menu: sati.Popup_State

draw_overlay_gallery :: proc() {
	theme := sati.theme_get()
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "overlay-gallery")
	sati.label("Floating surfaces", {font = sati.widgets_get().button_font, font_size = 30})
	{
		sati.box({width = sati.grow(), padding = 14, child_gap = 10, layout_direction = .TopToBottom,
			color = theme.color_input, border = sati.Border{width = 1, color = theme.color_line}})
		sati.label("Dropdown and menu", {font = sati.widgets_get().button_font})
		{
			sati.box({child_gap = 10})
			if sati.dropdown(OVERLAY_CHOICES[:], &gallery_overlay_choice, &gallery_dropdown,
				{width = 158, disabled_items = OVERLAY_DISABLED[:]}, "gallery.dropdown") {
				gallery_overlay_result = OVERLAY_CHOICES[gallery_overlay_choice]
			}
			if command := sati.menu("Commands", OVERLAY_COMMANDS[:], &gallery_menu,
				{disabled_items = OVERLAY_DISABLED[:3]}, "gallery.commands"); command >= 0 {
				gallery_overlay_result = OVERLAY_COMMANDS[command]
			}
		}
		sati.label(gallery_overlay_result, {color = theme.color_text_secondary})
	}
	{
		sati.box({width = sati.grow(), padding = 14, child_gap = 10, child_alignment = {y = .Center},
			color = theme.color_input, border = sati.Border{width = 1, color = theme.color_line}})
		sati.button("Preview details", id = "gallery.tooltip")
		sati.tooltip("Preview uses the selected typeface.", "gallery.tooltip")
	}
	{
		sati.box({width = sati.grow(), child_alignment = {x = .Right}})
		if sati.button("View options", id = "gallery.rich-menu") {sati.popup_open(&gallery_rich_menu, "gallery.rich-menu")}
		if sati.popup(&gallery_rich_menu, {width = 224, height = 120}) {
			values := [3]string{gallery_guides ? "On" : "Off", "100%", "Fit"}
			for name, index in ([3]string{"Toggle guides", "Reset zoom", "Fit preview"}) {
				if index == 2 {{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}}
				item := sati.id_child("gallery.rich-menu", "option", u32(index))
				if sati.button(sati.Button_Config{variant = .Ghost, width = sati.grow(), height = 28,
					padding = {left = 8, right = 8}, child_alignment = {x = .Left}}, item) != nil {
					sati.label(name, {font_size = 12})
					{sati.box({width = sati.grow(), height = 1})}
					sati.label(values[index], {font = mono_font, font_size = 11, color = theme.color_text_muted})
					if sati.activated(item) {
						if index == 0 {gallery_guides = !gallery_guides}
						gallery_overlay_result = name
						sati.popup_close(&gallery_rich_menu)
					}
				}
			}
		}
	}
}

TABLE_DISABLED := [12]bool{false, false, true, false, false, true, false, false, true, false, false, false}

ROW_GALLERY_VIEWS := [?]string{"Explorer", "Open files", "Symbols", "Build output"}
ROW_GALLERY_VIEW_DISABLED := [?]bool{false, false, false, true}
ROW_GALLERY_NODES := [?]sati.Tree_Node{
	{"Sati", -1, false}, {"Library", 0, false}, {"widgets.odin", 1, false},
	{"theme.odin", 1, false}, {"Native gallery", 0, false}, {"main.odin", 4, false},
	{"Assets", 0, false}, {"Inter-Regular.ttf", 6, false}, {"Archived", 0, true},
}
ROW_GALLERY_FOLDERS := [?]bool{true, true, false, false, true, false, true, false, true}
ROW_GALLERY_NAMES := [?]string{
	"widgets.odin", "theme.odin", "renderer.odin", "layout.odin", "input.odin", "paint.odin",
	"animation.odin", "image.odin", "fonts.odin", "ui.odin", "app.odin", "main.odin",
}
ROW_GALLERY_SIZE_KB := [?]int{124, 6, 68, 18, 45, 22, 21, 31, 19, 25, 28, 4}
ROW_GALLERY_COLUMNS := [?]sati.Table_Column{
	{title = "Name", sortable = true},
	{title = "Size (KB)", width = 99, sortable = true, numeric = true},
	{title = "Language", width = 102},
}

gallery_view, gallery_tree, gallery_file: int
gallery_tree_expanded := [len(ROW_GALLERY_NODES)]bool{0 = true, 1 = true}
gallery_sort_column := -1
gallery_sort_descending, gallery_multi_enabled: bool
gallery_file_flags: [len(ROW_GALLERY_NAMES)]bool
gallery_file_multi: sati.Multi_Selection

gallery_file_compare :: proc(a, b, column: int, _: rawptr) -> int {
	if column == 1 {return ROW_GALLERY_SIZE_KB[a] - ROW_GALLERY_SIZE_KB[b]}
	if ROW_GALLERY_NAMES[a] < ROW_GALLERY_NAMES[b] {return -1}
	if ROW_GALLERY_NAMES[a] > ROW_GALLERY_NAMES[b] {return 1}
	return 0
}

gallery_file_icon :: proc(folder: bool, color: sati.RGBA) {
	sati.box({width = 21, height = 14, layout_direction = .TopToBottom, child_alignment = {y = .Center}})
	if folder {
		{sati.box({width = 6, height = 2, color = color})}
		{sati.box({width = 13, height = 8, color = color})}
	} else {
		sati.box({width = 10, height = 12, border = sati.Border{width = 1, color = color},
			layout_direction = .TopToBottom, padding = 2, child_gap = 2})
		{sati.box({width = 5, height = 1, color = color})}
		{sati.box({width = 5, height = 1, color = color})}
	}
}

draw_rows_gallery :: proc() {
	theme := sati.theme_get()
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 18}, "rows-gallery")
	sati.label("Structured information", {font = sati.widgets_get().button_font, font_size = 30})
	{
		sati.box({width = 232, layout_direction = .TopToBottom, child_gap = 6})
		sati.label("Workspace views", {font = sati.widgets_get().button_font})
		sati.list(ROW_GALLERY_VIEWS[:], &gallery_view, {width = sati.grow(), height = 122, padding = 5,
			color = theme.color_sidebar, border = sati.Border{width = 1, color = theme.color_line},
			disabled_items = ROW_GALLERY_VIEW_DISABLED[:]}, "gallery.views")
	}
	{
		sati.box({width = sati.grow(), layout_direction = .TopToBottom, border = sati.Border{width = 1, color = theme.color_line}})
		{
			sati.box({width = sati.grow(), height = 42, padding = {left = 10, right = 10},
				child_alignment = {y = .Center}, color = theme.color_header})
			sati.label("Project explorer", {font = sati.widgets_get().button_font})
			{sati.box({width = sati.grow(), height = 1})}
			if sati.activated("gallery.rows.multi") {
				gallery_multi_enabled = !gallery_multi_enabled
				if gallery_multi_enabled {
					for &selected, index in gallery_file_flags {selected = index == gallery_file}
					gallery_file_multi = {items = gallery_file_flags[:], anchor = gallery_file}
				}
			}
			sati.button("Multi-select", {height = 28, selected = gallery_multi_enabled}, "gallery.rows.multi")
		}
		{
			sati.box({width = sati.grow(), height = 234})
			{
				tree: sati.Tree_Scope
				result := sati.tree(&tree, ROW_GALLERY_NODES[:], &gallery_tree, gallery_tree_expanded[:],
					{width = 214, height = sati.grow(), padding = 5, color = theme.color_sidebar}, "gallery.tree")
				for row in result.first ..< result.last {
					foreground: sati.RGBA
					if sati.tree_row(&tree, row, foreground = &foreground) != nil {
						index := sati.tree_node_index(&tree, row)
						folder := ROW_GALLERY_FOLDERS[index]
						gallery_file_icon(folder, folder && !ROW_GALLERY_NODES[index].disabled ? theme.color_folder : foreground)
						sati.label(ROW_GALLERY_NODES[index].label, {font_size = 12, color = foreground})
					}
				}
			}
			{sati.box({width = 1, height = sati.grow(), color = theme.color_line})}
			{
				table: sati.Table_Scope
				result := sati.table(&table, len(ROW_GALLERY_NAMES), &gallery_file, &gallery_sort_column,
					&gallery_sort_descending, {width = sati.grow(), height = sati.grow(), columns = ROW_GALLERY_COLUMNS[:],
						compare = gallery_file_compare, disabled_items = TABLE_DISABLED[:],
						multi = gallery_multi_enabled ? &gallery_file_multi : nil}, "gallery.table")
				for row in result.first ..< result.last {
					foreground: sati.RGBA
					if sati.table_row(&table, row, &foreground) != nil {
						index := sati.table_row_index(&table, row)
						if sati.table_column(&table) {
							gallery_file_icon(false, foreground)
							sati.label(ROW_GALLERY_NAMES[index], {font_size = 12, color = foreground})
						}
						if sati.table_column(&table) {
							sati.label(fmt.tprintf("%d", ROW_GALLERY_SIZE_KB[index]), {font = mono_font, font_size = 12, color = foreground})
						}
						if sati.table_column(&table) {sati.label("Odin", {font_size = 12, color = foreground})}
					}
				}
			}
		}
		{
			sati.box({width = sati.grow(), height = 28, padding = {left = 10, right = 10},
				child_alignment = {y = .Center}, color = theme.color_header})
			count := 1
			if gallery_multi_enabled {
				count = 0
				for selected in gallery_file_flags {if selected {count += 1}}
			}
			sati.label(fmt.tprintf("%d selected", count), {font_size = 11, color = theme.color_text_secondary})
			{sati.box({width = sati.grow(), height = 1})}
			sati.label(fmt.tprintf("%d files", len(ROW_GALLERY_NAMES)), {font = mono_font, font_size = 11, color = theme.color_text_secondary})
		}
	}
}

input_query, input_search, input_proportional, input_long, input_unicode, input_rtl, input_readonly, input_disabled: [dynamic]u8
input_notes: [dynamic]u8
input_font_size := f64(13)
input_scale := f64(1.25)
input_size_edit, input_scale_edit: sati.Number_Input_State

input_gallery_init :: proc() {
	input_query = make([dynamic]u8, context.allocator)
	input_search = make([dynamic]u8, context.allocator)
	input_size_edit.draft = make([dynamic]u8, context.allocator)
	input_scale_edit.draft = make([dynamic]u8, context.allocator)
	input_proportional = make([dynamic]u8, context.allocator)
	input_long = make([dynamic]u8, context.allocator)
	input_unicode = make([dynamic]u8, context.allocator)
	input_rtl = make([dynamic]u8, context.allocator)
	input_readonly = make([dynamic]u8, context.allocator)
	input_disabled = make([dynamic]u8, context.allocator)
	input_notes = make([dynamic]u8, context.allocator)
	append(&input_notes, "Project notes\n\nA paragraph can wrap to fit the available width.\n")
	append(&input_proportional, "AV office")
	append(&input_long, "Projects / Sati / Source / widgets.odin — a long line with trailing spaces   ")
	append(&input_unicode, "Café · é · 日本語 · 👍🏽 · 👨‍👩‍👧 · 🇯🇲")
	append(&input_rtl, "مرحبا")
	append(&input_readonly, "Copy this value")
	append(&input_disabled, "Unavailable")
}

input_gallery_deinit :: proc() {
	delete(input_query)
	delete(input_search)
	delete(input_size_edit.draft)
	delete(input_scale_edit.draft)
	delete(input_proportional)
	delete(input_long)
	delete(input_unicode)
	delete(input_rtl)
	delete(input_readonly)
	delete(input_disabled)
	delete(input_notes)
}

draw_input_gallery :: proc() {
	theme := sati.theme_get()
	sati.box({width = sati.grow(max = 800), layout_direction = .TopToBottom, child_gap = 12}, "inputs-gallery")
	sati.label("Text and input", {font = sati.widgets_get().button_font, font_size = 30})
	{
		sati.box({width = sati.grow(), child_gap = 20})
		{
			sati.box({width = sati.grow(max = 358), layout_direction = .TopToBottom, child_gap = 8})
			sati.label("Text fields", {font = sati.widgets_get().button_font})
			sati.text_input(&input_proportional, {width = sati.grow()}, "inputs.proportional")
			sati.text_input(&input_long, {width = sati.grow()}, "inputs.long")
			sati.text_input(&input_unicode, {width = sati.grow()}, "inputs.unicode")
			sati.text_input(&input_query, {width = sati.grow(), placeholder = "Workspace name",
				invalid = len(input_query) == 0}, "inputs.query")
			if len(input_query) == 0 {sati.label("Enter a workspace name.", {font_size = 11, color = theme.color_danger})}
			sati.label("Read-only and disabled", {font = sati.widgets_get().button_font})
			sati.text_input(&input_readonly, {width = sati.grow(), read_only = true}, "inputs.readonly")
			sati.text_input(&input_disabled, {width = sati.grow(), disabled = true}, "inputs.disabled")
			sati.label("Right to left", {font = sati.widgets_get().button_font})
			sati.text_input(&input_rtl, {width = sati.grow(), right_to_left = true}, "inputs.rtl")
		}
		{
			sati.box({width = sati.grow(max = 358), layout_direction = .TopToBottom, child_gap = 8})
			sati.label("Search", {font = sati.widgets_get().button_font})
			when ODIN_OS == .Darwin {SELECT_ALL_HINT :: "⌘A"} else {SELECT_ALL_HINT :: "Ctrl+A"}
			sati.search_input(&input_search, {width = sati.grow(), placeholder = "Search files…"}, "inputs.search",
				shortcut_hint = SELECT_ALL_HINT)
			sati.label("Font size", {font = sati.widgets_get().button_font})
			size := sati.number_input(&input_font_size, &input_size_edit, {width = sati.grow(), minimum = 8, maximum = 32,
				step = 1, integer = true, unit = "px", font = mono_font}, "inputs.font-size")
			if size.invalid {sati.label("Use a whole number from 8 to 32.", {font_size = 11, color = theme.color_danger})}
			sati.label("Scale", {font = sati.widgets_get().button_font})
			scale := sati.number_input(&input_scale, &input_scale_edit, {width = sati.grow(), minimum = 0.5, maximum = 2,
				step = 0.25, unit = "×", font = mono_font}, "inputs.scale")
			if scale.invalid {sati.label("Enter a scale from 0.5 to 2.", {font_size = 11, color = theme.color_danger})}
			sati.label("Typography preview", {font = sati.widgets_get().button_font})
			{
				sati.box({width = sati.grow(), height = 72, padding = 9, child_alignment = {y = .Center}, color = theme.color_sidebar,
					border = sati.Border{width = 1, color = theme.color_line}})
				sati.label("AV office", {font_size = u16(input_font_size * input_scale), wrap_mode = .None})
			}
			sati.label("Notes", {font = sati.widgets_get().button_font})
			sati.text_input(&input_notes, {width = sati.grow(), height = 112, multiline = true, wrap = true}, "inputs.notes")
		}
	}
}

IMAGE_GALLERY_WIDTH :: 480
IMAGE_GALLERY_HEIGHT :: 320
IMAGE_GALLERY_ZOOMS := [4]f32{100, 50, 25, 10}
IMAGE_GALLERY_SCALES := [5]string{"100%", "50%", "25%", "10%", "Live zoom"}

Image_Gallery_Sample :: struct {
	name, description: string,
	path: cstring,
	references: [3]cstring,
	background: sati.RGBA,
}

IMAGE_GALLERY_SAMPLES := [?]Image_Gallery_Sample{
	{"Fine detail and moire", "Single-pixel patterns, diagonal lines, varying frequencies and saturated colors.",
		"assets/image-gallery/patterns.png",
		{"assets/image-gallery/patterns-50.png", "assets/image-gallery/patterns-25.png", "assets/image-gallery/patterns-10.png"},
		{38, 38, 38, 255}},
	{"Text-heavy screenshot", "Small rasterized glyphs, dark and light text, single-pixel UI separators.",
		"assets/image-gallery/text.png",
		{"assets/image-gallery/text-50.png", "assets/image-gallery/text-25.png", "assets/image-gallery/text-10.png"},
		{38, 38, 38, 255}},
	{"Painted illustration", "Fine foliage, hair, cloth and bright highlights. Compare texture and softness.",
		"assets/image-gallery/painting.png",
		{"assets/image-gallery/painting-50.png", "assets/image-gallery/painting-25.png", "assets/image-gallery/painting-10.png"},
		{38, 38, 38, 255}},
	{"Transparent PNG / dark", "Thin spokes, soft alpha, white and dark shapes; look for pale fringes.",
		"assets/image-gallery/alpha.png",
		{"assets/image-gallery/alpha-50.png", "assets/image-gallery/alpha-25.png", "assets/image-gallery/alpha-10.png"},
		{24, 24, 24, 255}},
	{"Transparent PNG / light", "Exactly the same RGBA pixels over a light background; look for dark fringes.",
		"assets/image-gallery/alpha.png",
		{"assets/image-gallery/alpha-50.png", "assets/image-gallery/alpha-25.png", "assets/image-gallery/alpha-10.png"},
		{238, 238, 238, 255}},
}

gallery_image_scale := 1
gallery_image_zoom := f32(50)
gallery_image_density := f32(1)

draw_image_gallery :: proc() {
	theme := sati.theme_get()
	heading := sati.widgets_get().button_font
	window := SDL.GetKeyboardFocus()
	if window == nil {window = SDL.GetMouseFocus()}
	if window != nil {
		density := SDL.GetWindowPixelDensity(window)
		if density > 0 && !math.is_inf(density) {gallery_image_density = density}
	}

	sati.box({layout_direction = .TopToBottom, child_gap = 18}, "images-gallery")
	{
		sati.box({width = 640, layout_direction = .TopToBottom, child_gap = 8})
		sati.label("Image sampling", {font = heading, font_size = 30})
		sati.label("Compare the same source pixels at the same physical display size. Scroll sideways for larger zooms.",
			{color = theme.color_text_muted, wrap_mode = .Words})
		sati.tabs(IMAGE_GALLERY_SCALES[:], &gallery_image_scale, {
			kind = .Segmented, width = 440, item_width = 80, arrows = true,
		}, "images-gallery.scale")
		if gallery_image_scale == len(IMAGE_GALLERY_ZOOMS) {
			sati.label(fmt.tprintf("Live zoom: %.1f%%", gallery_image_zoom), {font = mono_font})
			sati.slider(&gallery_image_zoom, {width = 440, min = 10, max = 200, step = 0.25}, "images-gallery.zoom")
			sati.label("Drag the slider slowly to reveal temporal aliasing. Reference images are shown at the fixed scales only.",
				{color = theme.color_text_muted, wrap_mode = .Words})
		}
	}
	live := gallery_image_scale == len(IMAGE_GALLERY_ZOOMS)
	zoom := gallery_image_zoom
	if !live {zoom = IMAGE_GALLERY_ZOOMS[gallery_image_scale]}
	width_px := math.round(f32(IMAGE_GALLERY_WIDTH) * zoom / 100)
	height_px := math.round(f32(IMAGE_GALLERY_HEIGHT) * zoom / 100)
	width := width_px / gallery_image_density
	height := height_px / gallery_image_density
	column_width := max(width, 150)
	{
		sati.box({width = 640, layout_direction = .TopToBottom, child_gap = 4})
		sati.label(fmt.tprintf("480 x 320 source  /  %.0f x %.0f display pixels", width_px, height_px), {font = mono_font})
		if !live {
			sati.label("Area reference: CPU box average in linear light with premultiplied alpha, displayed at 1:1.",
				{font_size = 12, color = theme.color_text_muted, wrap_mode = .Words})
		}
	}

	for sample, index in IMAGE_GALLERY_SAMPLES {
		{
			sati.box({layout_direction = .TopToBottom, child_gap = 8}, sati.id_child("images-gallery", "sample", u32(index)))
			{
				sati.box({width = 640, layout_direction = .TopToBottom, child_gap = 4})
				{sati.box({width = sati.grow(), height = 1, color = theme.color_line})}
				sati.label(sample.name, {font = heading, font_size = 16})
				sati.label(sample.description, {font_size = 12, color = theme.color_text_muted, wrap_mode = .Words})
			}
			{
				sati.box({layout_direction = .LeftToRight, child_gap = 12})
				mipmapped := sati.load_image(sample.path, mipmaps = true)
				single_level := sati.load_image(sample.path, mipmaps = false)
				draw_image_gallery_column("Mipmaps on", mipmapped, sample.background, width, height, column_width)
				draw_image_gallery_column("Mipmaps off", single_level, sample.background, width, height, column_width)
				if !live {
					reference := single_level
					if gallery_image_scale > 0 {
						reference = sati.load_image(sample.references[gallery_image_scale - 1], mipmaps = false)
					}
					draw_image_gallery_column("Area reference", reference, sample.background, width, height, column_width)
				}
			}
		}
	}
}

draw_image_gallery_column :: proc(title: string, image: sati.Image_Handle, background: sati.RGBA,
	width, height, column_width: f32,
) {
	theme := sati.theme_get()
	status := sati.image_status(image)
	sati.box({width = column_width, layout_direction = .TopToBottom, child_gap = 4})
	sati.label(title, {font = sati.widgets_get().button_font, font_size = 12})
	{
		sati.box({width = width, height = height, color = background, image = status == .Ready ? image : sati.INVALID_IMAGE_HANDLE})
	}
	switch status {
	case .Ready:
	case .Loading: sati.label("Loading...", {font_size = 11, color = theme.color_text_muted})
	case .Failed, .Invalid: sati.label("Image unavailable", {font_size = 11, color = theme.color_danger})
	}
}
