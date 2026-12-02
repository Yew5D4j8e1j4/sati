package main

import sati "../sati"
import "core:fmt"
import "core:strings"
import SDL "vendor:sdl3"

Page :: enum { Controls, Forms, Navigation, Collections, Layout, Overlays, Graphics, Motion, Zed }

PAGE_NAMES := [?]string{"Controls", "Forms", "Navigation", "Collections", "Layout", "Overlays", "Graphics", "Motion", "Zed"}
PAGE_DETAILS := [Page]string{
	.Controls = "Set up a contact sheet with buttons, choices, and adjustment controls.",
	.Forms = "Edit a catalog record with validation, numeric fields, and multilingual text.",
	.Navigation = "Switch documents and views, and expand sections of an inspector.",
	.Collections = "Browse an archive with trees, sortable tables, and virtual lists.",
	.Layout = "Arrange a workbench with grids, wrapping tiles, and resizable panes.",
	.Overlays = "Choose an export destination, open menus, and confirm an action.",
	.Graphics = "Inspect image rendering, typography, and drawing primitives.",
	.Motion = "Compare transitions and move items between drop targets.",
	.Zed = "Recreate Zed's agentic workspace with nested resizable docks and panels.",
}

CONTENT_WIDTH :: 1120
PAGE_INSET :: 24
SECTION_GAP :: 16

page_index: int
light_theme: bool

render_frame :: proc() {
	if sati.get_response("studio.theme").activated {
		light_theme = !light_theme
		sati.set_theme(sati.Theme_Mode(light_theme ? .Light : .Dark))
	}
	theme := sati.get_palette()
	viewport := sati.get_viewport_size()
	inset := viewport.x < 540 ? u16(12) : u16(PAGE_INSET)
	sati.box({width = sati.grow(), height = sati.grow(), color = theme.color_background,
		layout_direction = .TopToBottom, child_alignment = {x = .Center}}, "studio")
	{
		sati.box({width = sati.grow(), color = theme.color_header, layout_direction = .TopToBottom,
			child_alignment = {x = .Center}, border = sati.Border{width = sati.Border_Width{bottom = 1}, color = theme.color_line}})
		{
			sati.box({width = sati.grow(max = CONTENT_WIDTH), padding = {left = inset, right = inset, top = 12, bottom = 8},
				layout_direction = .TopToBottom, child_gap = 10})
			{
				sati.box({width = sati.grow(), height = 34, child_gap = 10, child_alignment = {y = .Center}})
				{
					sati.box({width = 30, height = 30, color = theme.color_primary, corner_radius = 6,
						border = sati.Border{width = 1, color = theme.color_accent_border},
						child_alignment = {x = .Center, y = .Center}})
					sati.label("S", {font = medium_font, font_size = 16, color = theme.color_accent_text})
				}
				sati.label(viewport.x < 370 ? "Sati" : "Sati Studio", {font = medium_font, font_size = 17})
				sati.spacer(width = sati.grow(), height = 1)
				sati.button(light_theme ? "Dark theme" : "Light theme", {variant = .Ghost, height = 30}, "studio.theme")
			}
			sati.tabs(PAGE_NAMES[:], &page_index, {
				width = sati.grow(), item_width = clamp((viewport.x - f32(inset) * 2) / 9 - 6, 94, 116),
				item_height = 34, arrows = true,
			}, "studio.tabs")
		}
	}
	page := Page(page_index)
	if page == .Zed {
		zed_page()
	} else {
		sati.scroll_pane({width = sati.grow(max = CONTENT_WIDTH), height = sati.grow(),
			layout_direction = .TopToBottom}, sati.child_id("studio", "page", u32(page)))
		sati.box({width = sati.grow(), padding = {left = inset, right = inset, top = 24, bottom = 28},
			layout_direction = .TopToBottom, child_gap = SECTION_GAP})
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 3})
			sati.label(PAGE_NAMES[page_index], {font = medium_font, font_size = 28})
			note(PAGE_DETAILS[page])
		}
		switch page {
		case .Controls: controls_page()
		case .Forms: forms_page()
		case .Navigation: navigation_page()
		case .Collections: collections_page()
		case .Layout: layout_page()
		case .Overlays: overlays_page()
		case .Graphics: graphics_page()
		case .Motion: motion_page()
		case .Zed:
		}
	}
}

columns :: proc() -> sati.Box_Config {
	return {width = sati.grow(), child_gap = SECTION_GAP,
		layout_direction = sati.get_viewport_size().x < 760 ? .TopToBottom : .LeftToRight}
}

stack :: proc(gap: u16 = 8) -> sati.Box_Config {
	return {width = sati.grow(), child_gap = gap, layout_direction = .TopToBottom}
}

panel :: proc() -> sati.Box_Config {
	theme := sati.get_palette()
	return {width = sati.grow(), padding = 16, child_gap = 14, layout_direction = .TopToBottom,
		color = theme.color_sidebar, corner_radius = 8, border = sati.Border{width = 1, color = theme.color_line}}
}

inset_panel :: proc() -> sati.Box_Config {
	theme := sati.get_palette()
	return {width = sati.grow(), padding = 12, child_gap = 8, layout_direction = .TopToBottom,
		color = theme.color_input, corner_radius = 5, border = sati.Border{width = 1, color = theme.color_line}}
}

heading :: proc(title: string, detail := "") {
	sati.box(stack(4))
	sati.label(title, {font = medium_font, font_size = 17})
	if detail != "" {note(detail)}
}

field_label :: proc(title: string) {
	sati.label(title, {font = medium_font, font_size = 13})
}

note :: proc(value: string) {
	sati.label(value, {font_size = 13, color = sati.get_palette().color_text_secondary, wrap_mode = .Words})
}

readout :: proc(value: string) {
	sati.label(value, {font = mono_font, font_size = 12, color = sati.get_palette().color_text_muted, wrap_mode = .Words})
}

contact_saved, contact_discarded: bool
contact_preview := true
contact_guides, contact_live := true, true
contact_metadata := sati.Check_State.Mixed
contact_size: int
contact_layers := [3]bool{true, false, true}
contact_zoom := f32(65)
contact_range := [2]f32{18, 82}
contact_exposure := f32(0.4)
contact_scroll := f32(96)
CONTACT_SIZES := [?]string{"Compact", "Standard", "Large"}
CONTACT_LAYERS := [?]string{"Titles", "Dates", "Ratings"}

controls_page :: proc() {
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Contact sheet actions", "Save the settings, toggle a preview, or discard the sheet.")
			{
				sati.box(stack(8))
				if sati.button("Save preset", {variant = .Primary, width = sati.grow()}, "controls.save") {
					contact_saved, contact_discarded = true, false
				}
				if sati.button("Preview sheet", {width = sati.grow(), selected = contact_preview,
					icon = sati.load_image("assets/button-preview.png")}, "controls.preview") {
					contact_preview = !contact_preview
					contact_discarded = false
				}
			}
			sati.separator()
			{
				sati.box({width = sati.grow(), child_gap = 8, child_alignment = {y = .Center}})
				if sati.button("Discard sheet", {variant = .Destructive}, "controls.discard") {
					contact_discarded, contact_saved, contact_preview = true, false, false
				}
				sati.spacer(width = sati.grow())
				sati.button("Export", {disabled = true, variant = .Ghost}, "controls.unavailable")
			}
			contact_sheet_preview()
		}
		{
			sati.box(panel())
			heading("Sheet options", "Set visibility, density, and the labels under each image.")
			sati.checkbox("Show crop guides", &contact_guides, id = "controls.guides")
			sati.checkbox("Include metadata", &contact_metadata, id = "controls.metadata")
			sati.toggle("Live preview", &contact_live, id = "controls.live")
			sati.separator()
			field_label("Thumbnail density")
			sati.radio_group(CONTACT_SIZES[:], &contact_size, id = "controls.density")
			field_label("Visible labels")
			sati.toggle_group(CONTACT_LAYERS[:], contact_layers[:], id = "controls.layers")
		}
	}
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Range and level", "Use the arrows for fine adjustments or drag the handles.")
			{
				sati.box({width = sati.grow(), child_gap = 16})
				{
					sati.box(stack(8))
					field_label(fmt.tprintf("Zoom · %.0f%%", contact_zoom))
					sati.slider(&contact_zoom, {width = sati.grow(), min = 25, max = 200, step = 1}, "controls.zoom")
					field_label(fmt.tprintf("Rating filter · %.0f–%.0f", contact_range.x, contact_range.y))
					sati.range_slider(&contact_range, {width = sati.grow(), min = 0, max = 100, step = 1}, "controls.range")
				}
				sati.slider(&contact_exposure, {height = 104, axis = .Vertical}, "controls.exposure")
			}
		}
		{
			sati.box(panel())
			heading("Filmstrip scroll", "Drag beyond the track and reverse direction to move again immediately.")
			sati.scrollbar(&contact_scroll, 240, 1080, {width = sati.grow()}, "controls.scrollbar")
			{
				sati.box(inset_panel())
				readout(fmt.tprintf("Frame %02d of 36 · Offset %.0f px", int(contact_scroll / 24) + 1, contact_scroll))
				sati.progress(contact_scroll / 840, {width = sati.grow(), height = 4}, "controls.scroll-progress")
			}
		}
	}
}

contact_sheet_preview :: proc() {
	theme := sati.get_palette()
	sati.box(inset_panel())
	field_label(contact_discarded ? "Sheet discarded" : contact_saved ? "Preset saved" : "Sheet preview")
	if !contact_preview {
		note("Select Preview sheet to show the thumbnails.")
		return
	}
	{
		sati.box({width = sati.grow(), child_gap = 6})
		painting := sati.load_image("assets/image-gallery/painting.png")
		count := contact_size == 2 ? 2 : 3
		for index in 0 ..< count {
			sati.box(stack(4))
			{
				height := f32(54 + 12 * contact_size)
				style := sati.Box_Config{width = sati.grow(), height = height, image = painting,
					image_fit = .Cover, image_focus = {f32(index) / f32(count - 1), 0.5},
					image_zoom = contact_live ? max(1, contact_zoom / 65) : 1, corner_radius = 3}
				if contact_guides {
					style.border = sati.Border{width = 1, inset = 4, color = theme.color_accent_text}
				}
				sati.box(style)
			}
			if contact_metadata != .Unchecked {
				if contact_layers[0] {readout(fmt.tprintf("Frame %02d", index + 1))}
				if contact_layers[1] {readout("06 Feb")}
				if contact_layers[2] {readout(fmt.tprintf("%d/100", 84 - index * 7))}
			}
		}
	}
}

Buffer :: enum { Title, Search, Secret, Notes, Multilingual, RTL, Read_Only, Disabled, Filter, Destination, External }
BUFFER_SEEDS := [Buffer]string{
	.Title = "North ridge study",
	.Secret = "field-notes",
	.Notes = "Survey notes\nThe north ridge is best observed in the early morning. Add more notes to see this field grow.",
	.Multilingual = "Café · Café · Αθήνα · 日本語 · 🏔️",
	.RTL = "ملاحظات الحقل",
	.Read_Only = "FR-0206",
	.Disabled = "Catalog service offline",
	.Search = "",
	.Filter = "",
	.Destination = "",
	.External = "",
}
field_buffers: [Buffer][dynamic]u8
number_edit: [2]sati.Number_Input_State
edition := f64(12)
scale := f64(1.25)
secret_visible: bool
record_status := "Draft"
form_search_result := ""

demo_init :: proc() -> bool {
	for &buffer, field in field_buffers {
		buffer.allocator = context.allocator
		seed := BUFFER_SEEDS[field]
		if _, err := append(&buffer, seed); err != nil {return false}
	}
	for &edit in number_edit {edit.draft.allocator = context.allocator}
	return true
}

demo_deinit :: proc() {
	for &buffer in field_buffers {
		if buffer.allocator.procedure != nil {delete(buffer)}
	}
	for &edit in number_edit {
		if edit.draft.allocator.procedure != nil {delete(edit.draft)}
	}
}

forms_page :: proc() {
	theme := sati.get_palette()
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Catalog record", "Edit the title, edition, and notes for an archive entry.")
			{
				sati.box(stack(5))
				field_label("Title")
				title := sati.text_input(&field_buffers[.Title], {width = sati.grow(), placeholder = "Enter a title",
					invalid = len(field_buffers[.Title]) == 0, max_bytes = 100}, "form.title")
				if title.changed {record_status = "Draft"}
				if title.submitted && len(field_buffers[.Title]) > 0 {record_status = "Record saved"}
				if len(field_buffers[.Title]) == 0 {sati.label("A title is required.", {font_size = 12, color = theme.color_danger})}
			}
			{
				sati.box(stack(5))
				field_label("Edition")
				result := sati.number_input(&edition, &number_edit[0],
					{width = sati.grow(), minimum = 1, maximum = 250, integer = true}, "form.edition")
				if result.invalid {note("Enter a whole number from 1 to 250.")}
			}
			{
				sati.box(stack(5))
				field_label("Notes")
				sati.text_input(&field_buffers[.Notes], {width = sati.grow(), multiline = true, wrap = true,
					auto_grow_rows = {3, 6}}, "form.notes")
			}
			{
				sati.box({width = sati.grow(), child_gap = 10, child_alignment = {y = .Center}})
				if sati.button("Save record", {variant = .Primary, disabled = len(field_buffers[.Title]) == 0}, "form.save") {
					record_status = "Record saved"
				}
				readout(record_status)
			}
		}
		{
			sati.box(panel())
			heading("Preview and access", "Search with Enter, reveal a masked field, or adjust the title sample.")
			{
				sati.box(stack(5))
				field_label("Find a record")
				search := sati.search_input(&field_buffers[.Search], {width = sati.grow(), placeholder = "Search records…"}, "form.search")
				if search.submitted {
					form_search_result = strings.contains(string(field_buffers[.Title][:]), string(field_buffers[.Search][:])) ? "Title matches" : "No title match"
				} else if search.changed {form_search_result = ""}
				if form_search_result != "" {readout(form_search_result)}
			}
			{
				sati.box(stack(5))
				field_label("Review key")
				sati.password_input(&field_buffers[.Secret], &secret_visible, {width = sati.grow()}, "form.password")
			}
			{
				sati.box(stack(5))
				field_label("Preview scale")
				result := sati.number_input(&scale, &number_edit[1], {width = sati.grow(),
					minimum = 0.75, maximum = 2, step = 0.25, unit = "×"}, "form.scale")
				if result.invalid {note("Enter a scale from 0.75 to 2.")}
			}
			{
				sati.box(inset_panel())
				sati.label(string(field_buffers[.Title][:]), {font = medium_font, font_size = u16(14 * scale), wrap_mode = .Words})
			}
		}
	}
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Language and direction")
			sati.text_input(&field_buffers[.Multilingual], {width = sati.grow()}, "form.multilingual")
			sati.text_input(&field_buffers[.RTL], {width = sati.grow(), right_to_left = true}, "form.rtl")
		}
		{
			sati.box(panel())
			heading("Field availability")
			sati.text_input(&field_buffers[.Read_Only], {width = sati.grow(), read_only = true}, "form.read-only")
			sati.text_input(&field_buffers[.Disabled], {width = sati.grow(), disabled = true}, "form.disabled")
		}
	}
}

DOCUMENTS := [?]string{"Survey notes", "Contact sheet", "Archive index", "Retired draft"}
DOCUMENT_DISABLED := [len(DOCUMENTS)]bool{3 = true}
DOCUMENT_DETAILS := [?]string{"North ridge observations", "Selected frames from the survey", "Inventory and metadata", ""}
VIEWS := [?]string{"Grid", "List", "Detail"}
VIEW_DETAILS := [?]string{"Show thumbnails in reading order.", "Show one compact row per item.", "Show the selected item with its caption."}
INSPECTOR_SECTIONS := [?]string{"Identification", "Capture", "Publication"}
INSPECTOR_VALUES := [?]string{"Collection FR-0206  ·  North ridge", "Early light  ·  Field study", "Internal review  ·  Draft"}
document, view: int
inspector_open := [len(INSPECTOR_SECTIONS)]bool{0 = true}
versions_open: bool

navigation_page :: proc() {
	{
		sati.box(panel())
		heading("Open documents", "Move through tabs with the arrow keys. The retired draft is unavailable.")
		sati.tabs(DOCUMENTS[:], &document, {kind = .Document, width = sati.grow(),
			item_width = 116, arrows = true, elide = "…", disabled_items = DOCUMENT_DISABLED[:]}, "nav.documents")
		{
			sati.box(inset_panel())
			field_label(DOCUMENTS[document])
			note(DOCUMENT_DETAILS[document])
		}
	}
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("View mode")
			sati.tabs(VIEWS[:], &view, {kind = .Segmented, width = sati.grow(),
				item_width = 76, arrows = true}, "nav.views")
			{
				sati.box(inset_panel())
				field_label(VIEWS[view])
				note(VIEW_DETAILS[view])
			}
			sati.disclosure("Version history", &versions_open, {width = sati.grow(), variant = .Ghost}, "nav.versions")
			if versions_open {readout("v2 · Edited capture notes\nv1 · Created archive record")}
		}
		{
			sati.box(panel())
			heading("Record inspector", "Keep more than one section open while comparing metadata.")
			accordion: sati.Accordion_Scope
			if sati.accordion(&accordion, inspector_open[:], {width = sati.grow()}, "nav.inspector") {
				for title, index in INSPECTOR_SECTIONS {
					if sati.accordion_section(&accordion, index, title) {
						sati.box(inset_panel())
						note(INSPECTOR_VALUES[index])
					}
				}
			}
		}
	}
}

Archive_Record :: struct {
	title, collection: string,
	frames: int,
}

RECORDS := [?]Archive_Record{
	{"North ridge study", "Survey", 42}, {"Morning transect", "Survey", 29},
	{"Timberline close-up", "Details", 18}, {"Wind exposure", "Survey", 33},
	{"Slope annotations", "Details", 11}, {"Ridge profile", "Maps", 8},
	{"Shelter basin", "Survey", 24}, {"East approach", "Maps", 16},
	{"Stone and lichen", "Details", 35}, {"Southern contour", "Maps", 12},
	{"Treeline sequence", "Survey", 52}, {"Canopy details", "Details", 23},
}
RECORD_COLUMNS := [?]sati.Table_Column{
	{title = "Record", width = 232, sortable = true, movable = true, resize = {minimum = 126, maximum = 400, fit_width = 212}},
	{title = "Collection", width = 154, sortable = true, movable = true, resize = {minimum = 108, maximum = 300, fit_width = 132}},
	{title = "Frames", width = 106, sortable = true, movable = true, numeric = true, resize = {minimum = 78, maximum = 200, fit_width = 95}},
}
ARCHIVE_NODES := [?]sati.Tree_Node{
	{"Field archive", -1, false}, {"Survey", 0, false}, {"North ridge", 1, false}, {"East approach", 1, false},
	{"Details", 0, false}, {"Maps", 0, false}, {"Older surveys", 0, false}, {"2006 expedition", 6, false},
}
QUEUE := [?]string{"Review contact sheets", "Check captions and dates", "Confirm rights", "Prepare export"}
QUEUE_OFFSETS := [?]f32{0, 32, 78, 110, 146}
table_selection, archive_selection, queue_selection, virtual_selection: int
archive_expanded := [len(ARCHIVE_NODES)]bool{0 = true, 1 = true}
archive_pending := [len(ARCHIVE_NODES)]bool{6 = true}
sort_column := -1
sort_descending, archive_multi_enabled: bool
record_selected: [len(RECORDS)]bool
archive_multi: sati.Multi_Selection
column_order := [len(RECORD_COLUMNS)]int{0, 1, 2}
record_indices_filtered: [len(RECORDS)]int
record_indices_filtered_count: int
record_indices_filtered_revision: u64
collection_filter: int
COLLECTIONS := [?]string{"All", "Survey", "Details", "Maps"}

order_names :: proc(a, b: string) -> int {
	if a < b {return -1}
	if a > b {return 1}
	return 0
}

compare_records :: proc(a, b, column: int, _: rawptr) -> int {
	switch column {
	case 0: return order_names(RECORDS[a].title, RECORDS[b].title)
	case 1: return order_names(RECORDS[a].collection, RECORDS[b].collection)
	case 2: return RECORDS[a].frames - RECORDS[b].frames
	}
	return 0
}

update_record_indices_filtered :: proc() {
	record_indices_filtered_count = 0
	record_indices_filtered_revision += 1
	filter := strings.to_lower(string(field_buffers[.Filter][:]), context.temp_allocator)
	for record, index in RECORDS {
		if collection_filter != 0 && record.collection != COLLECTIONS[collection_filter] {continue}
		if filter != "" &&
		   !strings.contains(strings.to_lower(record.title, context.temp_allocator), filter) &&
		   !strings.contains(strings.to_lower(record.collection, context.temp_allocator), filter) {continue}
		record_indices_filtered[record_indices_filtered_count] = index
		record_indices_filtered_count += 1
	}
}

collections_page :: proc() {
	theme := sati.get_palette()
	{
		sati.box(panel())
		heading("Archive index", "Click a header to sort. Drag headers to reorder, or drag their edges to resize.")
		filter_edit := sati.search_input(&field_buffers[.Filter], {
			width = sati.grow(), placeholder = "Filter by title or collection…",
		}, "archive.filter")
		folder_changed := sati.list(COLLECTIONS[:], &collection_filter,
			{width = sati.grow(), height = 33, row_height = 82, horizontal = true}, "archive.folders").changed
		if filter_edit.changed || folder_changed || record_indices_filtered_revision == 0 {
			update_record_indices_filtered()
		}
		if sati.checkbox("Select multiple records", &archive_multi_enabled, id = "archive.multi") && archive_multi_enabled {
			for &selected, index in record_selected {selected = index == table_selection}
			archive_multi = {items = record_selected[:], anchor = table_selection}
		}
		{
			table: sati.Table_Scope
			result := sati.table(&table, len(RECORDS), &table_selection, &sort_column, &sort_descending, {
				width = sati.grow(), height = 224, columns = RECORD_COLUMNS[:], column_order = column_order[:],
				visible_rows = record_indices_filtered[:record_indices_filtered_count], revision = record_indices_filtered_revision,
				compare = compare_records, row_height = 30,
				multi = archive_multi_enabled ? &archive_multi : nil, color = theme.color_input,
			}, "archive.table")
			for row in result.first ..< result.last {
				ink: sati.RGBA
				if sati.table_row(&table, row, &ink) != nil {
					record := RECORDS[sati.get_table_source_row(&table, row)]
					for display_column in 0 ..< len(RECORD_COLUMNS) {
						column := sati.get_table_source_column(&table, display_column)
						if sati.table_cell(&table) {
							switch column {
							case 0: sati.label(record.title, {color = ink})
							case 1: sati.label(record.collection, {color = ink})
							case 2: sati.label(fmt.tprintf("%d", record.frames), {font = mono_font, color = ink})
							}
						}
					}
				}
			}
		}
		readout(record_indices_filtered_count == 0 ? "No matching records" : fmt.tprintf("%d of %d records", record_indices_filtered_count, len(RECORDS)))
	}
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Folder tree", "Expand Older surveys to load its contents.")
			nodes := ARCHIVE_NODES[:]
			if archive_pending[6] {nodes = nodes[:len(nodes) - 1]}
			result := sati.tree(nodes, &archive_selection, archive_expanded[:len(nodes)], {
				width = sati.grow(), height = 206, color = theme.color_input, children_pending = archive_pending[:len(nodes)],
				revision = archive_pending[6] ? 0 : 1,
			}, "archive.tree")
			if len(result.pending_children) > 0 {
				archive_pending[6] = false
				sati.request_frame()
			}
		}
		{
			sati.box(panel())
			heading("Review queue", "Use variable-height rows for tasks with different amounts of detail.")
			list: sati.List_Scope
			result := sati.virtual_list(&list, len(QUEUE), &queue_selection, {
				width = sati.grow(), height = 158, item_offsets = QUEUE_OFFSETS[:],
				color = theme.color_input,
			}, "archive.queue")
			for row in result.first ..< result.last {
				ink: sati.RGBA
				if sati.list_row(&list, row, &ink) != nil {
					sati.label(row == 1 ? "Check captions and dates\nMatch the original field notes" : QUEUE[row],
						{color = ink, wrap_mode = .Words})
				}
			}
		}
	}
	{
		sati.box(panel())
		heading("Frame inventory", "Scroll or press End to reach the last of 100,000 virtual rows.")
		{
			list: sati.List_Scope
			result := sati.virtual_list(&list, 100_000, &virtual_selection,
				{width = sati.grow(), height = 188, color = theme.color_input}, "archive.inventory")
			for row in result.first ..< result.last {
				ink: sati.RGBA
				if sati.list_row(&list, row, &ink) != nil {
					sati.label(fmt.tprintf("FR-%06d", row + 1), {font = mono_font, color = ink})
				}
			}
		}
		readout(fmt.tprintf("Selected frame · %06d", virtual_selection + 1))
	}
}

layout_ratio := f32(0.56)
layout_vertical: bool
layout_tile: int
WORKBENCH := [?]string{"Survey", "Contact sheets", "Annotations", "Maps", "Proofs", "Exports"}

layout_page :: proc() {
	theme := sati.get_palette()
	{
		sati.box(panel())
		heading("Resizable workbench", "Drag the divider or focus it and use the arrow keys.")
		sati.toggle("Stack panes", &layout_vertical, id = "layout.orientation")
		split: sati.Split_Scope
		_, opened := sati.split_pane(&split, &layout_ratio, {width = sati.grow(), height = 202,
			axis = layout_vertical ? .Vertical : .Horizontal, min_first = 66, min_second = 66}, "layout.split")
		if opened {
			for label, index in ([2]string{"Workspace", "Inspector"}) {
				if sati.split_pane_section(&split) != nil {
					sati.box({width = sati.grow(), height = sati.grow(), padding = 8, child_gap = 5,
						layout_direction = .TopToBottom, color = theme.color_input, corner_radius = 5,
						child_alignment = {x = .Center, y = .Center}, clip = {horizontal = true, vertical = true}})
					field_label(label)
					ratio := index == 0 ? layout_ratio : 1 - layout_ratio
					readout(fmt.tprintf("%.0f%%", ratio * 100))
				}
			}
		}
	}
	{
		sati.box(panel())
		heading("Contact sheet grid", "The cover spans two rows. Each detail occupies its own track.")
		column_width := max(54, (min(sati.get_viewport_size().x, CONTENT_WIDTH) - 110) / 3)
		tracks := [3]f32{column_width, column_width, column_width}
		rows := [2]f32{62, 62}
		{
			grid: sati.Grid_Scope
			if sati.grid(&grid, {columns = tracks[:], rows = rows[:], column_gap = 8, row_gap = 8}, "layout.grid") {
				cell := sati.Grid_Cell_Config{color = theme.color_surface, corner_radius = 5,
					child_alignment = {x = .Center, y = .Center}}
				cover := cell
				cover.row_span, cover.color = 2, theme.color_primary
				if sati.grid_cell(&grid, 0, 0, cover) {field_label("Cover")}
				for label, index in ([4]string{"Detail", "Map", "Notes", "Credits"}) {
					if sati.grid_cell(&grid, index / 2, index % 2 + 1, cell) {field_label(label)}
				}
			}
		}
	}
	{
		sati.box(panel())
		heading("Wrapping workspaces", "Resize the window to reflow the tiles.")
		{
			pane: sati.Tile_Pane_Scope
			if sati.tile_pane(&pane, {width = sati.grow(), tile_width = 130, tile_height = 44, gap = 8}, "layout.tiles") {
				for title, index in WORKBENCH {
					if sati.tile(&pane) {
						id := sati.child_id("layout.tiles", "workspace", u32(index))
						if sati.button(title, {width = sati.grow(), height = sati.grow(),
							selected = index == layout_tile}, id) {layout_tile = index}
					}
				}
			}
		}
	}
	{
		sati.box(panel())
		heading("Two-axis sheet", "Pan across the sheet using the scrollbars or a trackpad.")
		{
			sati.scroll_pane({width = sati.grow(), height = 145, horizontal = true, layout_direction = .TopToBottom,
				color = theme.color_input, padding = 8, child_gap = 4}, "layout.scroll")
			for row in 0 ..< 6 {
				sati.box({child_gap = 4})
				for column in 0 ..< 12 {
					sati.box({width = 106, height = 30, color = theme.color_surface,
						child_alignment = {x = .Center, y = .Center}})
					readout(fmt.tprintf("FR-%02d", row * 12 + column + 1))
				}
			}
		}
	}
}

FORMATS := [?]string{"PNG · Full resolution", "JPEG · Review copy", "WebP · Web preview"}
DESTINATIONS := [?]string{"Archive / 2006 Survey", "Archive / Contact Sheets", "Archive / Maps", "Editorial / Review",
	"Editorial / Published", "Local / Downloads", "Local / Proofs", "Shared / Field Team"}
format_choice: int
destination_choice := -1
export_format, export_destination, export_menu, export_context, export_options, export_dialog: sati.Overlay_State
export_metadata := true
export_status := "Ready to export"

overlays_page :: proc() {
	theme := sati.get_palette()
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Export setup")
			{
				sati.box(stack(5))
				field_label("File format")
				sati.dropdown(FORMATS[:], &format_choice, &export_format, {width = sati.grow()}, "export.format")
			}
			{
				sati.box(stack(5))
				field_label("Destination")
				sati.combobox(DESTINATIONS[:], &destination_choice, &field_buffers[.Destination], &export_destination, {
					width = sati.grow(), allow_empty = true, clearable = true, highlight_matches = true,
					placeholder = "Find a destination…",
				}, "export.destination")
			}
			if sati.button("Export options", {width = sati.grow()}, "export.options") {
				sati.open_popup(&export_options, "export.options")
			}
			if sati.popup(&export_options, {width = 224, padding = 12, child_gap = 8}) {
				sati.checkbox("Include metadata", &export_metadata, id = "export.metadata")
				if sati.button("Done", {width = sati.grow()}, "export.done") {sati.close_overlay(&export_options)}
			}
			if sati.button("Queue export", {width = sati.grow(), variant = .Primary,
				disabled = destination_choice < 0}, "export.queue") {
				sati.open_dialog(&export_dialog, "export.confirm")
			}
			readout(export_status)
		}
		{
			sati.box(panel())
			heading("Review tools", "Right-click the proof or focus it and press Shift+F10.")
			sati.button("North ridge proof", {width = sati.grow(), height = 58, variant = .Ghost,
				color = theme.color_input}, "export.proof")
			proof_menu := [?]sati.Menu_Item{
				{label = "Include metadata", checked = export_metadata},
				{separator = true},
				{label = "Reveal source unavailable", disabled = true},
			}
			if sati.context_menu("export.proof", proof_menu[:], &export_context) == 0 {export_metadata = !export_metadata}
			actions := [?]sati.Menu_Item{
				{label = "Reset export setup", hint = "F8"},
				{label = "Include metadata", checked = export_metadata},
			}
			action := sati.menu("Export actions", actions[:], &export_menu, {width = sati.grow()}, "export.actions")
			reset := sati.shortcut({key = SDL.K_F8})
			if action == 0 || reset {
				format_choice, destination_choice, export_metadata = 0, -1, true
				clear(&field_buffers[.Destination])
				export_status = "Export setup reset"
			}
			if action == 1 {export_metadata = !export_metadata}
			sati.button("Export details", {width = sati.grow()}, "export.details")
			if sati.tooltip_content("export.details", {width = 224, padding = 10}) {
				field_label("Metadata")
				note(export_metadata ? "Titles and capture dates will be embedded." : "Only image pixels will be exported.")
			}
			if sati.link("Inspect image rendering", id = "export.guide") {
				page_index = int(Page.Graphics)
				sati.request_frame()
			}
		}
	}
	if sati.dialog(&export_dialog, {width = 376, padding = 18}) {
		heading("Queue archive export?")
		if destination_choice >= 0 {note(DESTINATIONS[destination_choice]); note(FORMATS[format_choice])}
		{
			sati.box({width = sati.grow(), child_gap = 8, child_alignment = {x = .Right}})
			if sati.button("Cancel", {variant = .Ghost}, "export.cancel") {sati.close_overlay(&export_dialog)}
			if sati.button("Queue export", {variant = .Primary}, "export.commit") {
				export_status = "Export queued"
				sati.close_overlay(&export_dialog)
			}
		}
	}
}

IMAGE_NAMES := [?]string{"Field illustration", "Transparency", "Fine detail"}
IMAGE_PATHS := [?]cstring{"assets/image-gallery/painting.png", "assets/image-gallery/alpha.png", "assets/image-gallery/patterns.png"}
IMAGE_REFERENCES := [?]cstring{"assets/image-gallery/painting-50.png", "assets/image-gallery/alpha-50.png", "assets/image-gallery/patterns-50.png"}
IMAGE_MODES := [?]string{"Contain", "Cover", "Stretch"}
image_sample, image_fit: int
image_zoom := f32(1)
image_mipmaps := true
image_light_backdrop: bool

graphics_page :: proc() {
	theme := sati.get_palette()
	{
		sati.box(panel())
		heading("Image viewer", "Compare fitting modes, zoom, and mipmaps with the same source image.")
		sati.tabs(IMAGE_NAMES[:], &image_sample, {kind = .Segmented, width = sati.grow(), item_width = 128,
			elide = "…", arrows = true}, "graphics.samples")
		background := image_light_backdrop ? sati.RGBA{238, 227, 195, 255} : theme.color_recessed
		{
			sati.box({width = sati.grow(), height = 254, color = background, corner_radius = 5,
				clip = {horizontal = true, vertical = true}, layout_direction = .TopToBottom,
				child_alignment = {x = .Center, y = .Center}})
			handle := sati.load_image(IMAGE_PATHS[image_sample], mipmaps = image_mipmaps)
			width := clamp(sati.get_viewport_size().x - 108, 180, 508)
			status := sati.image(handle, {width = width, height = 232, fit = sati.Image_Mode(image_fit),
				image_zoom = image_zoom, corner_radius = 4, color = sati.RGBA{}}, "graphics.image")
			if status != .Ready {
				note(status == .Loading ? "Loading image…" : "Image unavailable")
			}
		}
		{
			sati.box(columns())
			{
				sati.box(stack())
				field_label("Fit")
				sati.tabs(IMAGE_MODES[:], &image_fit, {kind = .Segmented, width = sati.grow(),
					item_width = 76, arrows = true}, "graphics.fit")
			}
			{
				sati.box(stack())
				field_label(image_fit == 1 ? fmt.tprintf("Crop zoom · %.0f%%", image_zoom * 100) : "Crop zoom (Cover only)")
				sati.slider(&image_zoom, {width = sati.grow(), min = 1, max = 3, step = 0.05,
					disabled = image_fit != 1}, "graphics.zoom")
			}
		}
		sati.toggle("Mipmaps", &image_mipmaps, id = "graphics.mipmaps")
		sati.checkbox("Light backdrop for alpha", &image_light_backdrop, id = "graphics.backdrop")
	}
	{
		sati.box(panel())
		heading("Downsampling", "Compare matching thumbnails with mipmaps, a single texture level, and an area-averaged reference.")
		{
			sati.box(columns())
			downsample_column("Mipmaps", IMAGE_PATHS[image_sample], true)
			downsample_column("Single level", IMAGE_PATHS[image_sample], false)
			downsample_column("Area reference", IMAGE_REFERENCES[image_sample], false)
		}
	}
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Paint and clipping")
			{
				sati.box({width = sati.grow(), height = 128, color = theme.color_recessed, padding = 15,
					corner_radius = 6, clip = {horizontal = true, vertical = true}})
				{
					sati.box({width = sati.grow(), height = 96, corner_radius = 8,
						color = sati.linear_gradient(105, {color = theme.color_primary, offset = 0},
							{color = theme.color_selected, offset = 0.55}, {color = theme.color_recessed, offset = 1}),
						border = []sati.Border{{width = 1, color = theme.color_accent_border},
							{inset = 4, width = 1, color = theme.color_line}},
						shadow = sati.Shadow{color = {0, 0, 0, 110}, offset = {0, 5}, blur = 12},
						padding = 14, child_gap = 5, child_alignment = {y = .Center}})
					sati.icon(sati.load_image("assets/button-preview.png"), {size = 18, overlay_color = theme.color_accent})
					field_label("North ridge proof")
				}
			}
			note("Three-stop gradient, layered border, rounded clip, and shadow.")
		}
		{
			sati.box(panel())
			heading("Vector drawing")
			{
				sati.box({width = sati.grow(), height = 128, color = theme.color_input, corner_radius = 6,
					clip = {horizontal = true, vertical = true}, child_alignment = {x = .Center, y = .Center}})
				contour := [?]sati.Path_Command{
					{operation = .Move, end = {8, 91}},
					{operation = .Cubic, end = {119, 41}, control = {58, 93}, control_end = {64, 32}},
					{operation = .Quadratic, end = {228, 70}, control = {162, 49}},
					{operation = .Line, end = {228, 101}}, {operation = .Line, end = {8, 101}},
					{operation = .Close},
				}
				peak := [1][3][2]f32{{{86, 43}, {120, 16}, {158, 54}}}
				shapes := [?]sati.Draw_Primitive{
					sati.Draw_Rect{bounds = {8, 9, 220, 92}, radius = 5, color = theme.color_sidebar},
					sati.Draw_Line{start = {8, 78}, end = {228, 78}, width = 1, color = theme.color_line},
					sati.Draw_Circle{center = {178, 34}, radius = 10, color = theme.color_folder},
					sati.Draw_Triangles{triangles = peak[:], color = theme.color_surface},
					sati.Draw_Path{commands = contour[:], fill = theme.color_primary,
						stroke = {width = 2, color = theme.color_accent, join = .Round}},
				}
				sati.canvas(shapes[:], {width = 236, height = 110}, "graphics.contour")
			}
			note("A path, triangles, and basic shapes drawn in a single canvas.")
		}
	}
	{
		sati.box(panel())
		heading("Typography")
		{
			sati.box(inset_panel())
			title := "North ridge · survey notes"
			spans := [?]sati.Text_Span{
				{first = 0, last = len("North ridge"), font = medium_font, color = theme.color_accent, font_size = 23},
				{first = len("North ridge · "), last = len(title), font = mono_font, color = theme.color_text_muted, font_size = 15},
			}
			sati.rich_text(title, spans[:], {font_size = 17, color = theme.color_text, wrap_width = 260}, "graphics.rich")
			sati.text(string(field_buffers[.Multilingual][:]), {font_size = 16, color = theme.color_text, wrap_mode = .Words})
		}
	}
}

downsample_column :: proc(title: string, path: cstring, mipmaps: bool) {
	viewport := sati.get_viewport_size()
	width := clamp((min(viewport.x, CONTENT_WIDTH) - 124) / 3, 120, 240)
	if viewport.x < 760 {width = min(viewport.x - 72, 240)}
	if width <= 0 {return}
	sati.box(stack(5))
	field_label(title)
	sati.image(sati.load_image(path, mipmaps), {width = width, height = width * 2 / 3, fit = .Contain})
}

motion_playing, motion_busy: bool
process_amount := f32(0.68)
asset_folder := [3]bool{false, false, true}
ASSETS := [?]string{"Ridge profile", "Timberline", "East approach"}
DEMO_ASSET_KIND :: 1
drop_asset := -1
external_status := "Drop a file or text from another app onto this window."
FRAME_MODES := [?]string{"On demand", "VSync", "Adaptive", "Uncapped", "30 FPS"}
FRAME_RATES := [len(FRAME_MODES)]i32{-1, 0, -2, -3, 30}
frame_mode: int
frame_mode_failed: bool

motion_page :: proc() {
	theme := sati.get_palette()
	{
		sati.box(columns())
		{
			sati.box(panel())
			heading("Transitions", "Run the same change using a tween and a spring.")
			if sati.button(motion_playing ? "Return markers" : "Move markers", {variant = .Primary}, "motion.play") {
				motion_playing = !motion_playing
			}
			tween := sati.animate(motion_playing, sati.tween(0.46), id = "motion.tween")
			spring := sati.animate(motion_playing, sati.spring(0.52, bounce = 0.27), id = "motion.spring")
			ink := sati.animate(motion_playing ? theme.color_accent : theme.color_text_muted, sati.tween(0.32),
				id = "motion.ink")
			motion_track("Tween", tween, ink)
			motion_track("Spring", spring, ink)
		}
		{
			sati.box(panel())
			heading("Progress", "Adjust a known amount or switch to an indeterminate state.")
			sati.toggle("Waiting for source", &motion_busy, id = "motion.wait")
			sati.slider(&process_amount, {width = sati.grow(), disabled = motion_busy}, "motion.amount")
			{
				sati.box(inset_panel())
				sati.progress(process_amount, {width = sati.grow(), height = 6, indeterminate = motion_busy,
					motion = sati.tween(0.24)}, "motion.bar")
				{
					sati.box({child_gap = 10, child_alignment = {y = .Center}})
					sati.progress_circle(process_amount, {size = 26, stroke_width = 3, indeterminate = motion_busy}, "motion.circle")
					readout(motion_busy ? "Waiting…" : fmt.tprintf("%.0f%% processed", process_amount * 100))
				}
			}
		}
	}
	{
		sati.box(panel(), "motion.routing")
		heading("Proof routing", "Drag a proof to move it, or focus it and press Enter.")
		next := asset_folder
		{
			sati.box(columns())
			asset_lane(false, &next)
			asset_lane(true, &next)
		}
		for review, index in next {
			if asset_folder[index] == review {continue}
			asset_folder[index] = review
			drop_asset = index
			sati.request_frame()
		}
		if drop_asset >= 0 {
			readout(fmt.tprintf("%s moved to %s", ASSETS[drop_asset], asset_folder[drop_asset] ? "In review" : "Inbox"))
		}
	}
	{
		for {
			event, found := sati.poll_external_drop()
			if !found {break}
			if event.kind != .File && event.kind != .Text {continue}
			clear(&field_buffers[.External])
			if _, err := append(&field_buffers[.External], event.text); err == nil {
				external_status = event.kind == .File ? "File received" : "Text received"
			}
		}
		sati.box(panel())
		heading("External drops")
		note(external_status)
		if len(field_buffers[.External]) > 0 {readout(string(field_buffers[.External][:]))}
	}
	{
		sati.box(panel())
		heading("Frame pacing", "Change how the demo schedules and presents frames.")
		next := frame_mode
		if sati.tabs(FRAME_MODES[:], &next, {kind = .Segmented, width = sati.grow(),
			item_width = 88, arrows = true}, "motion.fps") {
			frame_mode_failed = !sati.set_fps(FRAME_RATES[next])
			if !frame_mode_failed {frame_mode = next}
		}
		if frame_mode_failed {note("The selected presentation mode is unavailable.")}
	}
}

motion_track :: proc(label: string, fraction: f32, ink: sati.RGBA) {
	theme := sati.get_palette()
	sati.box(stack(5))
	field_label(label)
	{
		sati.box({width = sati.grow(), height = 24, child_gap = 4, padding = {left = 4, right = 4},
			child_alignment = {y = .Center}, color = theme.color_input, corner_radius = 5,
			clip = {horizontal = true, vertical = true}})
		sati.spacer(width = sati.percent(clamp(fraction * 0.85 + 0.04, 0.01, 0.92)))
		sati.box({width = 12, height = 12, corner_radius = 6, color = ink})
	}
}

asset_lane :: proc(review: bool, next: ^[len(ASSETS)]bool) {
	title := review ? "In review" : "Inbox"
	lane := sati.child_id("motion.routing", "lane", u32(review))
	drop := sati.drop_target(DEMO_ASSET_KIND, lane)
	if drop.dropped && len(drop.payload) == 1 && int(drop.payload[0]) < len(ASSETS) {
		next[drop.payload[0]] = review
	}
	theme := sati.get_palette()
	style := inset_panel()
	style.height = f32(158)
	if drop.hovered {
		style.color = theme.color_selected
		style.border = sati.Border{width = 1, color = theme.color_accent_border}
	}
	sati.box(style, lane)
	field_label(title)
	for asset, index in ASSETS {
		if asset_folder[index] != review {continue}
		id := sati.child_id("motion.routing", "proof", u32(index))
		response := sati.interact(id, {cursor = .Move, touch_drag = true})
		if response.captured {sati.set_cursor(.Move)}
		if response.activated {next[index] = !review}
		payload := [1]u8{u8(index)}
		sati.drag_source(DEMO_ASSET_KIND, payload[:], id)
		sati.box({width = sati.grow(), height = 30, padding = {left = 8}, corner_radius = 4,
			color = response.hovered || response.focused ? theme.color_hovered : theme.color_surface,
			border = response.focused ? sati.Borders(sati.Border{width = 1, color = theme.color_focus_border}) : nil,
			child_alignment = {y = .Center}}, id)
		sati.label(asset)
	}
}
