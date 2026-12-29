package main

import "core:fmt"
import "core:strings"
import sati "../../src"
import kde "../../src/widgets/kde"

// KPageView searches labels, buttons and combo entries. These are the
// static labels of the showcase's pages, including hidden tab pages.
PAGE_SEARCH_TEXT := #partial [Page][]string{
	.Controls = {"Push buttons", "Count", "Tool button", "Checkbox", "Tri-state", "Radio group",
	             "Line edit", "Combo box", "Spin box", "Decimal", "Date", "Time", "Shortcut", "Slider",
	             "Progress", "Dial", "Increment", "Disabled", "Options", "Show previews",
	             "Include subfolders", "Compact", "Comfortable"},
	.Editors = {"Rich text", "Plain text", "Bold", "Undo"},
	.Dialogs = {"File dialog", "Color dialog", "Font dialog", "Input dialog", "Message box", "Result",
	            "Choose file…", "Choose color…", "Choose font…", "Enter a title…", "Ask a question…"},
	.Layouts = {"Name", "General", "Appearance", "Advanced"},
	.KDE_Widgets = {"Color button", "Date combo box", "Password field", "Rating", "Capacity bar",
	                "Busy indicator and LED", "Inline message", "Close", "Running", "Show message",
	                "Add", "Remove", "Move Up", "Move Down"},
	.Benchmarks = {"10,000-row table", "Live waveforms", "200+ controls", "Telemetry", "Record CSV"},
	.Drag_And_Drop = {"Move between lists", "Drag to another app", "Receive files or text"},
}

search_match :: proc(value, query: string) -> bool {
	return query != "" && strings.contains(strings.to_lower(value, context.temp_allocator), query)
}

plain_count_label :: proc() -> string {
	units := 0
	for char in string(g.plain[:]) {units += char > 0xffff ? 2 : 1}
	return fmt.tprintf("%d characters", units)
}

search_tab :: proc(key: u64, query: string) -> bool {
	switch key {
	case 2:
		for value in PAGE_SEARCH_TEXT[.Layouts] {if search_match(value, query) {return true}}
	case 3:
		for i in 1..=24 {if search_match(fmt.tprintf("Item %d", i), query) {return true}}
	}
	return false
}

page_matches_search :: proc(page: Page, query: string) -> bool {
	if query == "" || search_match(PAGE_NAMES[page], query) {return true}
	for value in PAGE_SEARCH_TEXT[page] {if search_match(value, query) {return true}}
	switch page {
	case .Controls:
		for value in g.combo_items {if search_match(value, query) {return true}}
		return search_match(fmt.tprintf("%d", g.count), query)
	case .Editors: return search_match(plain_count_label(), query)
	case .Dialogs: return search_match(g.has_dialog_result ? g.dialog_result : "No selection", query)
	case .Layouts: return search_tab(3, query)
	case .KDE_Widgets:
		return search_match("The draft has unsaved changes.", query) || search_match(string(g.kde_date_text[:]), query)
	case .Views, .Benchmarks, .Drag_And_Drop:
	}
	return false
}

apply_page_search :: proc(ctx: ^sati.Context) {
	query := strings.to_lower(string(g.search[:]), context.temp_allocator)
	clear(&g.search_applied)
	append(&g.search_applied, query)
	matches: bit_set[Page]
	for page in Page {if page_matches_search(page, query) {matches += {page}}}
	if matches != {} && g.page not_in matches {
		for page in Page {
			if page in matches {g.page = page; break}
		}
	}
	if g.trace_input {fmt.printf("search query=%q visible=%v page=%v\n", query, matches, g.page)}
	sati.request_frame(ctx)
}

search_highlight :: proc(value: string) -> sati.Color {
	if !search_match(value, string(g.search_applied[:])) {return nil}
	return search_highlight_ink()
}

search_highlight_ink :: proc() -> sati.RGBA {
	ink := g.style.palette.accent
	ink.a = 110.0/255.0
	return ink
}

search_label :: proc(value: string, ctx: ^sati.Context) {
	if overlay := search_highlight(value); overlay != nil {
		if sati.rich_box({overlay_color = overlay}, ctx = ctx) {label(value, ctx)}
	} else {
		label(value, ctx)
	}
}

draw_page_search :: proc(ctx: ^sati.Context) {
	changed := kde.kde_field(&g.search, g.style, {placeholder = "Search…",
	         padding = {left = 32, right = 25, top = 5, bottom = 5}}, "page-search", ctx).changed
	if sati.rich_box({width = sati.fixed(16), height = sati.fixed(16),
	             floating = {anchor = .Parent, offset = {12, 17}, z_index = 1}}, "search-icon", ctx) {
		kde.kde_icon(g.icons[.Search], 16, ctx)
	}
	if len(g.search) > 0 {
		opened := sati.open_box({}, "search-clear", ctx)
		clear_response := opened ? sati.interact({}, {pointer_only = true, keep_focus = true}, ctx) : sati.Response{}
		if opened {
			if sati.configure_rich_box({width = sati.fixed(24), height = sati.fixed(32),
				alignment = {x = .Center, y = .Center},
				floating = {anchor = .Parent, target_alignment = {x = .End},
				            self_alignment = {x = .End}, offset = {-4, 9}, z_index = 2}}, ctx) {
				kde.kde_icon(g.icons[.Clear], 16, ctx)
			}
			sati.close_box(ctx)
			if clear_response.activated {
				clear(&g.search)
				sati.set_focus("page-search", true, ctx)
				changed = true
			}
		}
	}
	now := sati.get_frame_time(ctx)
	if changed {g.search_deadline = now + 0.4}
	if g.search_deadline > now {
		sati.schedule_frame_in(f32(g.search_deadline-now), ctx)
	} else if g.search_deadline != 0 {
		g.search_deadline = 0
		apply_page_search(ctx)
	}
}