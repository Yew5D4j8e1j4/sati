package main

import sati "../sati"
import "core:fmt"
import "core:math"
import SDL "vendor:sdl3"

PAGES := [?]string{"Primitives", "Buttons", "Controls", "Navigation", "Overlays", "Rows", "Inputs", "Images"}
page: int

render_frame :: proc() {
	palette := sati.theme_get()
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.color_background,
		layout_direction = .TopToBottom}, "gallery")
	{
		sati.box({width = sati.grow(), padding = {left = 24, right = 24, top = 16, bottom = 8}})
		sati.tabs(PAGES[:], &page, {width = sati.grow(), item_width = 104, arrows = true}, "gallery.tabs")
	}
	{
		sati.scrollpane({width = sati.grow(), height = sati.grow(), horizontal = page == 7,
			layout_direction = .TopToBottom}, sati.id_child("gallery", "page", u32(page)))
		sati.box({width = sati.grow(), padding = 24, child_gap = 16, layout_direction = .TopToBottom})
		sati.label(PAGES[page], {font_size = 30})
		sati.separator({color = palette.color_line})
		switch page {
		case 0: draw_primitives()
		case 1: draw_buttons()
		case 2: draw_controls()
		case 3: draw_navigation()
		case 4: draw_overlays()
		case 5: draw_rows()
		case 6: draw_inputs()
		case 7: draw_images()
		}
	}
}

draw_primitives :: proc() {
	palette := sati.theme_get()
	sati.label("Boxes, borders, gradients and shadows")
	{
		sati.box({child_gap = 16, child_alignment = {y = .Center}})
		{sati.box({width = 88, height = 88, color = palette.color_primary})}
		{sati.box({width = 88, height = 88, corner_radius = 44,
			color = sati.gradient_linear({255, 230, 255, 255}, {104, 40, 148, 255}, 45)})}
		{sati.box({width = 88, height = 88, color = palette.color_surface,
			border = []sati.Border{{width = 1, color = palette.color_text_muted},
				{inset = 8, width = 2, color = palette.color_accent_border}}})}
		{sati.box({width = 88, height = 88, color = palette.color_sidebar,
			shadow = sati.Shadow{color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16}})}
	}
	sati.label("Image sizing")
	{
		sati.box({child_gap = 12})
		for path in ([3]cstring{"assets/Graves.png", "assets/graves.jpg", "assets/magik.jpg"}) {
			handle := sati.load_image(path)
			sati.box({image = handle, sizing = sati.image_sizing(handle, 120, 160)})
		}
	}
	sati.label("Explicit grid tracks")
	{
		columns := [3]f32{100, 100, 100}
		rows := [2]f32{40, 40}
		grid: sati.Grid_Scope
		if sati.grid(&grid, {columns = columns[:], rows = rows[:], column_gap = 6, row_gap = 6}, "primitives.grid") {
			for row in 0 ..< len(rows) {
				for column in 0 ..< len(columns) {
					if sati.grid_cell(&grid, row, column, {color = palette.color_surface,
						child_alignment = {x = .Center, y = .Center}}) {
						sati.label(fmt.tprintf("%d, %d", row, column))
					}
				}
			}
		}
	}
	sati.label("Wrapping tiles")
	{
		pane: sati.Tilepane_Scope
		if sati.tilepane(&pane, {width = sati.grow(), tile_width = 92, tile_height = 48, gap = 6}, "primitives.tiles") {
			for index in 0 ..< 8 {
				if sati.tile(&pane, {color = palette.color_surface, child_alignment = {x = .Center, y = .Center}}) {
					sati.label(fmt.tprintf("Tile %d", index + 1))
				}
			}
		}
	}
}

button_selected: bool
button_status := "Tab to focus. Hold Space or the mouse button to press."
BUTTON_NAMES := [sati.Button_Variant]string{.Primary = "Primary", .Default = "Default", .Ghost = "Ghost", .Destructive = "Destructive"}
BUTTON_ACTIONS := [sati.Button_Variant]string{.Primary = "Apply changes", .Default = "Preferences", .Ghost = "Cancel", .Destructive = "Delete preview"}

draw_buttons :: proc() {
	palette := sati.theme_get()
	sati.label("Interaction states")
	{
		sati.box({width = sati.grow(), height = 80, color = palette.color_input, child_gap = 8,
			child_alignment = {x = .Center, y = .Center}, border = sati.Border{width = 1, color = palette.color_line}})
		if sati.activated("buttons.preview") {button_selected = !button_selected}
		sati.button("Preview", {icon = sati.load_image("assets/button-preview.png"), selected = button_selected}, "buttons.preview")
		sati.button("Unavailable", {disabled = true}, "buttons.disabled")
	}
	sati.label(button_selected ? "Preview selected" : "Preview not selected", {color = palette.color_text_secondary})
	sati.label("Action hierarchy")
	for variant in ([4]sati.Button_Variant{.Primary, .Default, .Ghost, .Destructive}) {
		sati.box({width = sati.grow(), height = 48, child_alignment = {y = .Center}})
		sati.label(BUTTON_NAMES[variant])
		sati.spacer(width = sati.grow(), height = 1)
		if sati.button(BUTTON_ACTIONS[variant], {variant = variant}, sati.id_child("buttons", "action", u32(variant))) {
			button_status = BUTTON_ACTIONS[variant]
		}
	}
	sati.label(button_status, {color = palette.color_text_muted, wrap_mode = .Words})
}

checked: bool
live_preview := true
radio_choice: int
level := f32(0.56)
vertical_level := f32(0.35)
scroll_position := f32(68)
split_ratio := f32(0.45)
RADIO_CHOICES := [?]string{"Compact", "Comfortable"}

draw_controls :: proc() {
	palette := sati.theme_get()
	sati.label("Selection")
	{
		sati.box({child_gap = 24, child_alignment = {y = .Center}})
		sati.checkbox("Show guides", &checked, id = "controls.checkbox")
		sati.toggle("Live preview", &live_preview, id = "controls.toggle")
	}
	sati.radio_group(RADIO_CHOICES[:], &radio_choice, id = "controls.radio")
	sati.separator({color = palette.color_line})
	sati.label("Ranges")
	{
		sati.box({width = sati.grow(), child_gap = 20})
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8})
			sati.label(fmt.tprintf("Level %.0f%%", level * 100))
			sati.slider(&level, {width = sati.grow()}, "controls.slider")
			sati.progress(level, {width = sati.grow(), height = 4}, "controls.progress")
			sati.label("Scroll position")
			sati.scrollbar(&scroll_position, 100, 300, {width = sati.grow()}, "controls.scrollbar")
		}
		sati.slider(&vertical_level, {height = 126, axis = .Vertical}, "controls.vertical")
	}
	sati.label("Resizable split pane")
	{
		split: sati.Split_Scope
		sati.split_pane(&split, &split_ratio, {width = sati.grow(), height = 88}, "controls.split")
		for name in ([2]string{"Left pane", "Right pane"}) {
			sati.split_section(&split)
			sati.box({width = sati.grow(), height = sati.grow(), color = palette.color_sidebar,
				child_alignment = {x = .Center, y = .Center}})
			sati.label(name)
		}
	}
}

DOCUMENTS := [?]string{"app.odin", "layout.odin", "theme.odin", "widgets.odin", "image.odin"}
DOCUMENT_DISABLED := [len(DOCUMENTS)]bool{2 = true}
SECTIONS := [?]string{"General", "Appearance", "Advanced"}
VIEWS := [?]string{"List", "Grid", "Details"}
document, section, view: int
expanded_section := -1

draw_navigation :: proc() {
	sati.label("Document tabs")
	sati.tabs(DOCUMENTS[:], &document, {kind = .Document, width = 370, item_width = 100,
		arrows = true, elide = "…", disabled_items = DOCUMENT_DISABLED[:]}, "navigation.documents")
	sati.label(DOCUMENTS[document], {font = mono_font})
	sati.label("Section tabs")
	sati.tabs(SECTIONS[:], &section, {width = 312}, "navigation.sections")
	sati.label(SECTIONS[section])
	sati.label("Segmented control")
	sati.tabs(VIEWS[:], &view, {kind = .Segmented, width = 226, item_width = 72}, "navigation.views")
	sati.label(VIEWS[view])
	sati.label("Accordion")
	{
		accordion: sati.Accordion_Scope
		if sati.accordion(&accordion, len(SECTIONS), &expanded_section, {width = 312}, "navigation.accordion") {
			for title, index in SECTIONS {
				if sati.accordion_section(&accordion, index, title) {
					sati.box({width = sati.grow(), padding = 12})
					sati.label(fmt.tprintf("%s settings", title))
				}
			}
		}
	}
}

FONT_CHOICES := [?]string{"Inter", "Unavailable", "JetBrains Mono", "Noto Sans"}
COMMANDS := [?]string{"Refresh preview", "Unavailable", "Reset preview"}
FONT_DISABLED := [len(FONT_CHOICES)]bool{1 = true}
COMMAND_DISABLED := [len(COMMANDS)]bool{1 = true}
font_choice: int
overlay_status := "Ready"
guides: bool
font_popup, command_popup, options_popup: sati.Popup_State

draw_overlays :: proc() {
	sati.label("Dropdown and menu")
	{
		sati.box({child_gap = 8})
		if sati.dropdown(FONT_CHOICES[:], &font_choice, &font_popup,
			{width = 158, disabled_items = FONT_DISABLED[:]}, "overlays.font") {
			overlay_status = FONT_CHOICES[font_choice]
		}
		if command := sati.menu("Commands", COMMANDS[:], &command_popup,
			{disabled_items = COMMAND_DISABLED[:]}, "overlays.commands"); command >= 0 {
			overlay_status = COMMANDS[command]
		}
	}
	sati.label(overlay_status)
	sati.label("Tooltip")
	sati.button("Preview details", id = "overlays.tooltip")
	sati.tooltip("The tooltip follows its anchor.", "overlays.tooltip")
	sati.label("Custom popup")
	if sati.button("View options", id = "overlays.options") {sati.popup_open(&options_popup, "overlays.options")}
	if sati.popup(&options_popup, {width = 224, padding = 10, child_gap = 8}) {
		sati.checkbox("Show guides", &guides, id = "overlays.guides")
		if sati.button("Done", {width = sati.grow()}, "overlays.done") {sati.popup_close(&options_popup)}
	}
}

File_Row :: struct {
	name: string,
	size_kb: int,
}
FILE_ROWS := [?]File_Row{
	{"widgets.odin", 124}, {"theme.odin", 6}, {"renderer.odin", 68}, {"layout.odin", 18},
	{"input.odin", 45}, {"paint.odin", 22}, {"animation.odin", 21}, {"image.odin", 31},
	{"fonts.odin", 19}, {"ui.odin", 25}, {"app.odin", 28}, {"main.odin", 4},
}
FILE_DISABLED := [len(FILE_ROWS)]bool{2 = true, 5 = true, 8 = true}
FILE_COLUMNS := [?]sati.Table_Column{{title = "Name", sortable = true},
	{title = "Size (KB)", width = 100, sortable = true, numeric = true}, {title = "Language", width = 90}}
TREE_NODES := [?]sati.Tree_Node{
	{"Sati", -1, false}, {"Library", 0, false}, {"widgets.odin", 1, false}, {"theme.odin", 1, false},
	{"Demo", 0, false}, {"main.odin", 4, false}, {"Assets", 0, false}, {"Inter-Regular.ttf", 6, false}, {"Archived", 0, true},
}
WORKSPACES := [?]string{"Explorer", "Open files", "Symbols", "Build output"}
WORKSPACE_DISABLED := [len(WORKSPACES)]bool{3 = true}
workspace, tree_selected, file_selected, virtual_selected: int
tree_expanded := [len(TREE_NODES)]bool{0 = true, 1 = true}
sort_column := -1
sort_descending, multi_enabled: bool
file_flags: [len(FILE_ROWS)]bool
file_multi: sati.Multi_Selection

file_compare :: proc(a, b, column: int, _: rawptr) -> int {
	if column == 1 {return FILE_ROWS[a].size_kb - FILE_ROWS[b].size_kb}
	if FILE_ROWS[a].name < FILE_ROWS[b].name {return -1}
	if FILE_ROWS[a].name > FILE_ROWS[b].name {return 1}
	return 0
}

draw_rows :: proc() {
	palette := sati.theme_get()
	sati.label("List")
	sati.list(WORKSPACES[:], &workspace, {width = 232, height = 122, disabled_items = WORKSPACE_DISABLED[:]}, "rows.list")
	sati.label("Tree and sortable table")
	if sati.checkbox("Multi-select files", &multi_enabled, id = "rows.multi") && multi_enabled {
		for &selected, index in file_flags {selected = index == file_selected}
		file_multi = {items = file_flags[:], anchor = file_selected}
	}
	{
		sati.box({width = sati.grow(), height = 234, child_gap = 8})
		sati.tree(TREE_NODES[:], &tree_selected, tree_expanded[:], {width = 214, height = sati.grow(),
			color = palette.color_sidebar}, "rows.tree")
		{
			table: sati.Table_Scope
			result := sati.table(&table, len(FILE_ROWS), &file_selected, &sort_column, &sort_descending,
				{width = sati.grow(), height = sati.grow(), columns = FILE_COLUMNS[:], compare = file_compare,
					disabled_items = FILE_DISABLED[:], multi = multi_enabled ? &file_multi : nil}, "rows.table")
			for row in result.first ..< result.last {
				foreground: sati.RGBA
				if sati.table_row(&table, row, &foreground) != nil {
					file := FILE_ROWS[sati.table_row_index(&table, row)]
					if sati.table_column(&table) {sati.label(file.name, {color = foreground})}
					if sati.table_column(&table) {sati.label(fmt.tprintf("%d", file.size_kb), {font = mono_font, color = foreground})}
					if sati.table_column(&table) {sati.label("Odin", {color = foreground})}
				}
			}
		}
	}
	sati.label("Virtual list — 100,000 rows")
	{
		list: sati.List_Scope
		result := sati.vlist(&list, 100_000, &virtual_selected, {width = sati.grow(), height = 168}, "rows.virtual")
		for row in result.first ..< result.last {
			foreground: sati.RGBA
			if sati.list_row(&list, row, &foreground) != nil {
				sati.label(fmt.tprintf("Row %d", row + 1), {color = foreground})
			}
		}
	}
}

Input_Field :: enum {Name, Long, Unicode, Workspace, Read_Only, Disabled, Arabic, Search, Notes}
INPUT_SEEDS := [Input_Field]string{
	.Name = "AV office",
	.Long = "Projects / Sati / Source / widgets.odin — a long line with trailing spaces   ",
	.Unicode = "Café · é · 日本語 · 👍🏽 · 👨‍👩‍👧 · 🇯🇲",
	.Read_Only = "Copy this value",	
	.Disabled = "Unavailable",
	.Arabic = "مرحبا بالعالم",
	.Notes = "Project notes\n\nA paragraph can wrap to fit the available width.\n",
	.Workspace = "",
	.Search = "",
}
inputs: [Input_Field][dynamic]u8
number_edits: [2]sati.Number_Input_State
font_size := f64(13)
font_scale := f64(1.25)
inputs_ready: bool

gallery_deinit :: proc() {
	for &buffer in inputs {
		if buffer.allocator.procedure != nil {delete(buffer)}
		buffer = {}
	}
	for &edit in number_edits {
		if edit.draft.allocator.procedure != nil {delete(edit.draft)}
		edit = {}
	}
	inputs_ready = false
}

draw_inputs :: proc() {
	if !inputs_ready {
		for &buffer, field in inputs {
			buffer.allocator = context.allocator
			if _, error := append(&buffer, INPUT_SEEDS[field]); error != nil {
				gallery_deinit()
				sati.label("Could not allocate text buffers.")
				return
			}
		}
		for &edit in number_edits {edit.draft.allocator = context.allocator}
		inputs_ready = true
	}
	palette := sati.theme_get()
	{
		sati.box({width = sati.grow(), child_gap = 20})
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8})
			sati.label("Text fields")
			sati.text_input(&inputs[.Name], {width = sati.grow()}, "inputs.name")
			sati.text_input(&inputs[.Long], {width = sati.grow()}, "inputs.long")
			sati.text_input(&inputs[.Unicode], {width = sati.grow()}, "inputs.unicode")
			sati.text_input(&inputs[.Workspace], {width = sati.grow(), placeholder = "Workspace name",
				invalid = len(inputs[.Workspace]) == 0}, "inputs.workspace")
			if len(inputs[.Workspace]) == 0 {sati.label("Enter a workspace name.", {font_size = 11, color = palette.color_danger})}
			sati.label("Read-only and disabled")
			sati.text_input(&inputs[.Read_Only], {width = sati.grow(), read_only = true}, "inputs.read-only")
			sati.text_input(&inputs[.Disabled], {width = sati.grow(), disabled = true}, "inputs.disabled")
			sati.label("Right to left")
			sati.text_input(&inputs[.Arabic], {width = sati.grow(), right_to_left = true}, "inputs.arabic")
		}
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8})
			sati.label("Search")
			sati.search_input(&inputs[.Search], {width = sati.grow(), placeholder = "Search files…"}, "inputs.search")
			sati.label("Font size")
			size := sati.number_input(&font_size, &number_edits[0], {width = sati.grow(), minimum = 8,
				maximum = 32, step = 1, integer = true, unit = "px", font = mono_font}, "inputs.size")
			if size.invalid {sati.label("Enter a whole number from 8 to 32.", {color = palette.color_danger})}
			sati.label("Scale")
			scale := sati.number_input(&font_scale, &number_edits[1], {width = sati.grow(), minimum = 0.5,
				maximum = 2, step = 0.25, unit = "×", font = mono_font}, "inputs.scale")
			if scale.invalid {sati.label("Enter a scale from 0.5 to 2.", {color = palette.color_danger})}
			{
				sati.box({width = sati.grow(), height = 72, padding = 8, color = palette.color_sidebar,
					child_alignment = {y = .Center}, border = sati.Border{width = 1, color = palette.color_line}})
				sati.label(string(inputs[.Name][:]), {font_size = u16(font_size * font_scale), wrap_mode = .None})
			}
			sati.label("Multiline notes")
			sati.text_input(&inputs[.Notes], {width = sati.grow(), height = 112, multiline = true, wrap = true}, "inputs.notes")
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

draw_images :: proc() {
	theme := sati.theme_get()
	density := f32(1)
	if window := SDL.GetWindowFromID(sati.window_id_get()); window != nil {
		pixels := SDL.GetWindowPixelDensity(window)
		if pixels > 0 && !math.is_inf(pixels) {density = pixels}
	}

	sati.box({layout_direction = .TopToBottom, child_gap = 18}, "images-gallery")
	{
		sati.box({width = 640, layout_direction = .TopToBottom, child_gap = 8})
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
	width := width_px / density
	height := height_px / density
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
				sati.separator({color = theme.color_line})
				sati.label(sample.name, {font_size = 16})
				sati.label(sample.description, {font_size = 12, color = theme.color_text_muted, wrap_mode = .Words})
			}
			{
				sati.box({layout_direction = .LeftToRight, child_gap = 12})
				mipmapped := sati.load_image(sample.path, mipmaps = true)
				single_level := sati.load_image(sample.path, mipmaps = false)
				draw_image_column("Mipmaps on", mipmapped, sample.background, width, height, column_width)
				draw_image_column("Mipmaps off", single_level, sample.background, width, height, column_width)
				if !live {
					reference := single_level
					if gallery_image_scale > 0 {
						reference = sati.load_image(sample.references[gallery_image_scale - 1], mipmaps = false)
					}
					draw_image_column("Area reference", reference, sample.background, width, height, column_width)
				}
			}
		}
	}
}

draw_image_column :: proc(title: string, image: sati.Image_Handle, background: sati.RGBA,
	width, height, column_width: f32,
) {
	theme := sati.theme_get()
	status := sati.image_status(image)
	sati.box({width = column_width, layout_direction = .TopToBottom, child_gap = 4})
	sati.label(title, {font_size = 12})
	{
		sati.box({width = width, height = height, color = background, image = status == .Ready ? image : sati.INVALID_IMAGE_HANDLE})
	}
	switch status {
	case .Ready:
	case .Loading: sati.label("Loading...", {font_size = 11, color = theme.color_text_muted})
	case .Failed, .Invalid: sati.label("Image unavailable", {font_size = 11, color = theme.color_danger})
	}
}
