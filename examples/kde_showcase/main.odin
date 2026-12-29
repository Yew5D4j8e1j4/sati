package main

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:os"
import "base:runtime"
import "core:path/filepath"
import "core:strings"
import "core:time"
import sati "../../src"
import kde "../../src/widgets/kde"

WINDOW_WIDTH :: 1010
WINDOW_HEIGHT :: 690

Page :: enum {Controls, Editors, Views, Dialogs, Layouts, KDE_Widgets, Benchmarks, Drag_And_Drop}
PAGE_NAMES := [Page]string{.Controls="Controls", .Editors="Editors", .Views="Views", .Dialogs="Dialogs", .Layouts="Layouts", .KDE_Widgets="KDE widgets", .Benchmarks="Benchmarks", .Drag_And_Drop="Drag and drop"}
PAGE_HEADERS := [Page]string{.Controls="Buttons and inputs", .Editors="Text editors", .Views="Lists, trees and tables", .Dialogs="Standard dialogs", .Layouts="Tabs, splitters and scroll areas", .KDE_Widgets="KDE Frameworks widgets", .Benchmarks="Stress tests and telemetry", .Drag_And_Drop="Drag and drop"}
PAGE_ICONS := [Page]Icon{.Controls=.Mouse, .Editors=.Editor, .Views=.Views, .Dialogs=.Dialog, .Layouts=.Split, .KDE_Widgets=.KDE, .Benchmarks=.Configure, .Drag_And_Drop=.File}

Icon :: enum {
	Mouse, Editor, Views, Dialog, Split, KDE, Add, Configure, Bold, Undo, Open, Color, Font, Rename, Question, Warning, Folder, File, Search, Rating, Unrated, Rating_Preview, Ok, Cancel, Question_Large, Color_Plane, Clear, Close, Led_On, Led_Off, Remove, Up, Down,
}

ICON_NAMES :: [len(Icon)]string{
	"preferences-desktop-mouse-32", "accessories-text-editor-32", "view-list-details-32",
	"dialog-information-32", "view-split-left-right-32", "preferences-desktop-theme-32",
	"list-add-16", "configure-16", "format-text-bold-22", "edit-undo-22", "document-open-16",
	"color-management-16", "preferences-desktop-font-16", "edit-rename-16", "dialog-question-16",
	"dialog-warning-22", "folder-16", "text-x-generic-16", "edit-find-16", "rating-22", "rating-unrated-22", "rating-preview-22",
	"dialog-ok-16", "dialog-cancel-16", "message-box-question-64", "color-plane", "line-edit-clear-16", "dialog-close-16", "led-on", "led-off",
	"list-remove-16", "arrow-up-16", "arrow-down-16",
}

Trace_Control :: enum {Slider, Dial, Shortcut, Date, Time, Tabs, Editor_Split}

Gallery :: struct {
	page: Page,
	style: kde.KDE_Style,
	shortcut: kde.KDE_Shortcut_Recorder,
	shortcut_pending: bool,
	date: kde.KDE_Date,
	clock: kde.KDE_Time,
	calendar: kde.KDE_Date_Popup,
	kde_date: kde.KDE_Date,
	kde_date_popup: kde.KDE_Date_Popup,
	kde_date_text: [dynamic]u8,
	kde_color: sati.RGBA,
	busy_started: f64,
	busy: [60]sati.Image_Handle,
	icons: [Icon]sati.Image_Handle,
	search, search_applied, name, plain, rich, dialog_text, password: [dynamic]u8,
	search_deadline: f64,
	rich_doc: sati.Rich_Text,
	rich_trace_selection: sati.Text_Selection,
	count: int,
	toolbox_names: [3][dynamic]u8,
	check, mixed, running: kde.KDE_Check_State,
	radio, folder, file, section, toolbox, rating: int,
	descending, banner, input_dialog, question: bool,
	menu: Showcase_Menu,
	menu_row: int,
	menu_pointer: [2]f32,
	combo, sort_column: int,
	file_order: [len(FILE_NAMES)]int,
	ordered_folder, ordered_file: int,
	file_order_ready: bool,
	combo_text: [dynamic]u8,
	combo_items: [dynamic]string,
	root_expanded: bool,
	tree_file: int,
	folder_expanded: [3]bool,
	options_open: bool,
	items_open: bool,
	items: [dynamic]string,
	item_text: [dynamic]u8,
	item_selection: int,
	number_states: [2]sati.Number_Input_State,
	amount: f32,
	decimal: f64,
	dialog_result: string,
	title_focused, has_dialog_result: bool,
	color_dialog: Color_Dialog,
	font_dialog: Font_Dialog,
	page_font_path: string,
	file_dialog: sati.Dialog_Handle,
	tabs: [3]kde.KDE_Tab,
	selected_tab: u64,
	split_width, editor_width, views_width, inspector_width: f32,
	show_inspector, trace_input, screenshot_palette: bool,
	traced_bounds: [Trace_Control][4]int,
}

g := Gallery{
	mixed = .Mixed, amount = 42, clock = {hour = 9, minute = 30}, decimal = 1.25, folder = -1, file = -1, tree_file = -1,
	banner = true, items_open = true, item_selection = -1, root_expanded = true, folder_expanded = {true, true, true}, descending = true, rating = 3, 
	tabs = {{key = 1, label = "Splitter", width = 80}, {key = 2, label = "Toolbox", width = 80},
	        {key = 3, label = "Scroll area", width = 80}},
	selected_tab = 1, split_width = 193, editor_width = 389, views_width = 200, inspector_width = 154,
}

load_showcase_style :: proc(font_path, bold_path: string, ctx: ^sati.Context) -> (kde.KDE_Style, bool) {
	style := kde.KDE_Style{palette = kde.kde_reference_palette(), font_size = 13}
	if !g.screenshot_palette {
		// BreezeGhost's live KDE color sets. The older screenshot palette
		// remains separately selectable for comparison.
		style.palette.header = kde.kde_srgb(0xdee0e2)
		style.palette.inactive_header = kde.kde_srgb(0xeff0f1)
		style.palette.view = kde.kde_srgb(0xffffff)
		style.palette.group = kde.kde_srgb(0xf4f5f5)
		style.palette.button = kde.kde_srgb(0xfcfcfc)
		style.palette.disabled_button = kde.kde_srgb(0xf0f0f0)
		style.palette.disabled_button_ink = kde.kde_srgb(0xa8a9aa)
		style.palette.focus = kde.kde_srgb(0x686b6f)
		style.palette.grid = kde.kde_srgb(0xc4c8cc)
		style.palette.alternate_view = kde.kde_srgb(0xf7f7f7)
		style.palette.ink = kde.kde_srgb(0x232629)
		style.palette.accent = kde.kde_srgb(0x95979a)
	}
	for path, i in ([2]string{font_path, bold_path}) {
		if path == "" {continue}
		filename, _ := strings.clone_to_cstring(path, context.temp_allocator)
		font, err := sati.load_font(filename, ctx = ctx, hinting = .Light)
		if err != .None {
			fmt.eprintln("Could not load the showcase font:", path, err)
			return style, false
		}
		if i == 0 {style.font = font} else {style.bold_font = font}
	}
	palette := kde.kde_widget_palette(style.palette)
	sati.set_theme(sati.Theme{name = "KDE Breeze reference", light = palette, dark = palette}, .Light, ctx)
	if style.font != sati.DEFAULT_FONT && sati.set_default_font(style.font, ctx) != .None {return style, false}
	return style, true
}

load_showcase_icon :: proc(assets: string, icon: Icon, ctx: ^sati.Context) -> sati.Image_Handle {
	names := ICON_NAMES
	path := fmt.tprintf("%s/%s.png", assets, names[icon])
	if (icon == .Bold || icon == .Undo) && !os.is_file(path) {
		path = fmt.tprintf("%s/%s", assets, icon == .Bold ? "format-text-bold-16.png" : "edit-undo-16.png")
	}
	filename, _ := strings.clone_to_cstring(path, context.temp_allocator)
	return sati.load_image(filename, mipmaps = false, ctx = ctx)
}

initialize :: proc(assets, font_path, bold_path: string, ctx: ^sati.Context) -> bool {
	style_ok: bool
	g.style, style_ok = load_showcase_style(font_path, bold_path, ctx)
	if !style_ok {return false}
	g.page_font_path = font_path
	g.kde_color = g.style.palette.accent
	if desktop := os.get_env("XDG_CURRENT_DESKTOP", context.temp_allocator);
	   strings.contains(desktop, "KDE") && os.is_file("/usr/bin/busctl") {
		g.color_dialog.screen_available = true
	}
	if !font_catalog_load(&g.font_dialog, fmt.tprintf("%s/fonts.tsv", assets)) {
		font_dialog_destroy(&g.font_dialog)
		g.font_dialog = {}
		font_catalog_discover(&g.font_dialog)
	}
	for item in ([?]string{"Documentation", "Screenshots", "Examples"}) {
		append(&g.items, strings.clone(item))
	}
	add_password_mask_fallback(&g.style, ctx)
	for &handle, icon in g.icons {
		handle = load_showcase_icon(assets, Icon(icon), ctx)
		if handle == sati.INVALID_IMAGE_HANDLE {return false}
	}
	for &frame, i in g.busy {
		frame = sati.load_image(fmt.ctprintf("%s/busy-%d.png", assets, i), mipmaps = false, ctx = ctx)
		if frame == sati.INVALID_IMAGE_HANDLE {return false}
	}
	append(&g.plain, "Release notes\n\n- Publish the updated guide\n- Review the keyboard shortcuts\n")
	append(&g.rich, "Release notes\nThe updated guide includes keyboard shortcuts.\nBrowse by category\nSearch by action")
	guide := strings.index(string(g.rich[:]), "updated guide")
	if !sati.rich_text_assign(&g.rich_doc, {{start = 0, end = len("Release notes"), mark = .Bold},
	                                        {start = guide, end = guide+len("updated guide"), mark = .Bold}}) {return false}
	if !sati.rich_text_assign_blocks(&g.rich_doc, {
		{.Heading, 16, 12}, {.Paragraph, 12, 12}, {.Bullet, 12, 0}, {.Bullet, 0, 12},
	}) {return false}
	append(&g.password, "example")
	append(&g.combo_text, "Personal")
	for item in ([?]string{"Personal", "Work", "Shared"}) {append(&g.combo_items, strings.clone(item))}
	for value, i in ([?]string{"General", "Appearance", "Advanced"}) {
		append(&g.toolbox_names[i], value)
	}
	return true
}

add_password_mask_fallback :: proc(style: ^kde.KDE_Style, ctx: ^sati.Context) {
	when ODIN_PLATFORM_SUBTARGET == .Android {
		return
	} else when ODIN_OS == .Windows {
		// Segoe UI / Segoe UI Symbol already covers U+25CF (black circle).
		if os.is_file(`C:\Windows\Fonts\seguisym.ttf`) {
			font, load_err := sati.load_font(`C:\Windows\Fonts\seguisym.ttf`, ctx = ctx)
			if load_err == .None && !sati.add_font_fallback(style.font, font, ctx) {
				_ = sati.destroy_font(font, ctx)
			}
		}
		return
	} else {
		state, output, _, err := os.process_exec({
			command = {"fc-match", "-f", "%{file}\\t%{index}", "Noto Sans:charset=25cf"},
		}, context.temp_allocator)
		if err != nil || state.exit_code != 0 {return}
		fields := strings.split(string(output), "\t", context.temp_allocator)
		if len(fields) != 2 || fields[1] != "0" || fields[0] == "" {return}
		filename, _ := strings.clone_to_cstring(fields[0], context.temp_allocator)
		font, load_err := sati.load_font(filename, ctx = ctx)
		if load_err == .None && !sati.add_font_fallback(style.font, font, ctx) {
			_ = sati.destroy_font(font, ctx)
		}
	}
}

SATI_SHOWCASE_GPU :: #config(SATI_SHOWCASE_GPU, "cpu")
showcase_gpu: sati.GPU_Preference = (
	.Integrated when SATI_SHOWCASE_GPU == "igpu" else
	.Discrete   when SATI_SHOWCASE_GPU == "dgpu" else
	.CPU
)

main :: proc() {
	assets := #directory + "/assets"
	when ODIN_OS == .Windows {
		font := `C:\Windows\Fonts\segoeui.ttf`
		bold_font := `C:\Windows\Fonts\segoeuib.ttf`
	} else {
		font := "/usr/share/fonts/noto/NotoSans-Regular.ttf"
		bold_font := "/usr/share/fonts/noto/NotoSans-Bold.ttf"
	}
	if !os.is_file(font) {font = ""}
	capture := ""
	if !os.is_file(bold_font) {bold_font = ""}
	record_csv := ""
	record_frames := u64(0)
	bench_init()
	defer bench_destroy()
	defer destroy_drag_demo()
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--assets", "--font", "--font-bold", "--capture", "--record-csv", "--record-frames", "--bench-tab":
			if i+1 >= len(os.args) {os.exit(2)}
			switch os.args[i] {
			case "--assets": assets = os.args[i+1]
			case "--font": font = os.args[i+1]
			case "--font-bold": bold_font = os.args[i+1]
			case "--capture": capture = os.args[i+1]
			case "--record-csv": record_csv = os.args[i+1]
			case "--record-frames":
				v := u64(0)
				for ch in os.args[i+1] {if ch >= '0' && ch <= '9' {v = v * 10 + u64(ch - '0')}}
				record_frames = v
			case "--bench-tab":
				g.page = .Benchmarks
				switch os.args[i+1] {
				case "table":     bench.selected_tab = u64(Bench_Tab.Table_10K)
				case "waveforms": bench.selected_tab = u64(Bench_Tab.Waveforms)
				case "controls":  bench.selected_tab = u64(Bench_Tab.Heavy_Controls)
				case "telemetry": bench.selected_tab = u64(Bench_Tab.Telemetry)
				}
			}
			i += 1
		case "--editors": g.page = .Editors
		case "--views": g.page = .Views
		case "--layouts": g.page = .Layouts
		case "--dialogs": g.page = .Dialogs
		case "--kde-widgets": g.page = .KDE_Widgets
		case "--benchmarks": g.page = .Benchmarks
		case "--drag-and-drop": g.page = .Drag_And_Drop
		case "--trace-input": g.trace_input = true
		case "--screenshot-palette": g.screenshot_palette = true
		case "--cpu": showcase_gpu = .CPU
		case "--igpu": showcase_gpu = .Integrated
		case "--dgpu": showcase_gpu = .Discrete
		case: fmt.eprintln("Unknown argument:", os.args[i]); os.exit(2)
		}
	}
	ctx: sati.Context
	opts := sati.DEFAULT_WINDOW
	opts.window_flags -= {.TRANSPARENT}
	opts.gpu = showcase_gpu
	opts.app_id = "org.sati.kde-showcase"
	opts.fps = .LowLatency
	opts.allowed_frames_in_flight = 3
	if capture != "" {opts.window_flags += {.HIDDEN}}
	if err := sati.init("Sati KDE Widget Showcase", WINDOW_WIDTH, WINDOW_HEIGHT, opts, draw, &ctx); err != .None {
		fmt.eprintln("Could not start Sati:", err)
		os.exit(1)
	}
	defer sati.deinit(&ctx)
	defer sati.deinit(&dialog_window.ctx)
	defer {
		delete(g.search); delete(g.search_applied); delete(g.name); delete(g.plain); delete(g.rich); delete(g.dialog_text); delete(g.password)
		sati.rich_text_destroy(&g.rich_doc)
		kde.kde_date_popup_destroy(&g.calendar)
		kde.kde_date_popup_destroy(&g.kde_date_popup)
		delete(g.kde_date_text)
		for value in g.items {delete(value)}
		delete(g.items); delete(g.item_text)
		delete(g.dialog_result)
		for value in g.combo_items {delete(value)}
		delete(g.combo_items); delete(g.combo_text)
		color_screen_cancel(&g.color_dialog)
		delete(g.color_dialog.html)
		font_dialog_destroy(&g.font_dialog)
		for &edit in g.color_dialog.fields {delete(edit.draft)}
		for &value in g.toolbox_names {delete(value)}
		for &edit in g.number_states {delete(edit.draft)}
	}
	if !initialize(assets, font, bold_font, &ctx) {os.exit(1)}
	date, date_ok := kde.kde_local_date()
	if !date_ok {
		fmt.eprintln("Could not read the desktop's local date.")
		os.exit(1)
	}
	g.date, g.kde_date = date, date
	g.shortcut.value = {chords = {0 = {key = .K, modifiers = {.Ctrl}}}, count = 1}
	if !kde.kde_shortcut_attach(&g.shortcut, &ctx) {
		fmt.eprintln("Could not attach the shortcut recorder.")
		os.exit(1)
	}
	defer kde.kde_shortcut_detach(&g.shortcut)
	if record_csv != "" {
		_ = bench_start_csv(record_csv, record_frames)
	}
	if capture != "" {
		if !capture_pages(capture, &ctx) {os.exit(1)}
	} else {
		for frame := sati.next_window_frame(); frame != nil; frame = sati.next_window_frame() {
			temp := runtime.default_temp_allocator_temp_begin()
			defer runtime.default_temp_allocator_temp_end(temp)
			if !sati.begin_frame(frame) {continue}
			if frame == &ctx {draw(frame)} else {draw_dialog_window(frame)}
			_ = sati.end_frame(frame)
			if frame == &ctx && bench.csv_done {break}
			if frame == &dialog_window.ctx && g.font_dialog.open {
				font_update_preview(&g.font_dialog, frame)
			}
			sync_dialog_window(&ctx, assets, font, bold_font)
		}
	}
}

capture_pages :: proc(dir: string, ctx: ^sati.Context) -> bool {
	sati.set_benchmark_viewport({WINDOW_WIDTH, WINDOW_HEIGHT}, ctx)
	rgba: [dynamic]u8
	defer delete(rgba)
	for frame in 0..<120 {
		if !sati.begin_frame(ctx) {return false}
		draw(ctx)
		if !sati.end_frame_offscreen(ctx) {return false}
		ready := true
		for icon in g.icons {
			status := sati.get_image_status(icon, ctx)
			if status == .Failed {fmt.eprintln("An icon failed to decode."); return false}
			ready = ready && status == .Ready
		}
		if ready {break}
		if frame == 119 {fmt.eprintln("Icon upload did not complete"); return false}
		time.sleep(2*time.Millisecond)
	}
	g.page = .Controls
	for _ in PAGE_NAMES {
		if !sati.begin_frame(ctx) {return false}
		draw(ctx)
		if !sati.end_frame_offscreen(ctx) {return false}
		if !sati.begin_frame(ctx) {return false}
		draw(ctx)
		w,h,ok := sati.end_frame_to_pixels(&rgba, ctx)
		if !ok {return false}
		path, _ := filepath.join({dir, fmt.tprintf("page-%d.png", int(g.page))}, context.temp_allocator)
		img := image.Image{width = int(w), height = int(h), channels = 4, depth = 8, pixels = rgba}
		if err := png.save_to_file(path, &img); err != nil {fmt.eprintln(path, err); return false}
		g.page = Page((int(g.page)+1)%len(PAGE_NAMES))
	}
	return true
}

label :: proc(value: string, ctx: ^sati.Context, size: u16 = 0) {
	kde.kde_text(value, style_for(ctx), ctx, size = size)
}

button :: proc(value: string, id: sati.ID, ctx: ^sati.Context, width: f32 = 0,
               icon: Maybe(Icon) = nil, disabled := false) -> bool {
	cfg := kde.KDE_Button_Config{disabled = disabled, overlay_color = search_highlight(value)}
	if width > 0 {cfg.width = sati.fixed(width)}
	if tag, ok := icon.(Icon); ok {cfg.icon = g.icons[tag]}
	return kde.kde_button(value, g.style, cfg, id, ctx)
}

draw :: proc(ctx: ^sati.Context) {
	// Record the previous completed frame's timings here so live telemetry updates
	// even when Windows' modal move/size loop drives draw() directly via build_ui.
	if bench.has_drawn {
		bench_record_frame(ctx)
	}
	bench.has_drawn = true
	p := g.style.palette
	header := kde.kde_menu_bar_color(p, ctx)
	if g.page != .Controls {kde.kde_shortcut_blur(&g.shortcut)}
	sa := sati.get_platform_metrics(ctx).safe_area
	if !sati.open_box({width = sati.grow(), height = sati.grow(), color = p.window,
	              padding = {left = sa.left, top = sa.top, right = sa.right, bottom = sa.bottom},
	              layout_direction = .TopToBottom}, "window", ctx) {return}
	defer sati.close_box(ctx)
	draw_menu_bar(ctx)
	if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "body", ctx) {
		draw_navigation(header, ctx)
		_ = sati.set_external_drop_enabled(g.page == .Drag_And_Drop, ctx)
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom}, "main", ctx) {
			if sati.box({width = sati.grow(), height = sati.fixed(45), color = header, alignment = {y = .Center},
			             padding = {left = 5}, border = {width = {bottom = 1}, color = p.outline}}, "heading", ctx) {
				if g.menu == .None {sati.window_drag_region(ctx)}
				label(PAGE_HEADERS[g.page], ctx, 18)
			}
			if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom,
			             padding = sati.insets(6), clip = {vertical = true},
			             scroll = g.page == .Benchmarks ? {} : {vertical = true}}, "content", ctx) {
				switch g.page {
				case .Controls: draw_controls(ctx)
				case .Editors: draw_editors(ctx)
				case .Views: draw_views(ctx)
				case .Dialogs: draw_dialogs(ctx)
				case .Layouts: draw_layouts(ctx)
				case .KDE_Widgets: draw_kde(ctx)
				case .Benchmarks: draw_benchmarks(ctx)
				case .Drag_And_Drop: draw_drag_and_drop(ctx)
				}
			}
		}
		if g.show_inspector {draw_inspector(ctx)}
	}
}

draw_navigation :: proc(header: sati.RGBA, ctx: ^sati.Context) {
	p := g.style.palette
	if sati.box({width = sati.fixed(120), height = sati.grow(), color = p.view,
	             layout_direction = .TopToBottom, border = {width = {right = 1}, color = p.outline}},
	            "navigation", ctx) {
		// Breeze KPageView::Search header: shares Active/Inactive header bg, bottom separator, and right vertical rule.
		if sati.box({width = sati.grow(), height = sati.fixed(45), color = header,
		             padding = {top = 6, bottom = 6, left = 4, right = 4}, alignment = {y = .Center},
		             border = {width = {bottom = 1}, color = p.outline}},
		            "search-slot", ctx) {
			draw_page_search(ctx)
		}
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom,
		             padding = {top = 2, bottom = 2, left = 2, right = 2}, child_gap = 2,
		             clip = {vertical = true}, scroll = {vertical = true}}, "nav-list", ctx) {
			visible_pages: [len(Page)]Page
			visible_count := 0
			for _, page in PAGE_NAMES {
				if page_matches_search(page, string(g.search_applied[:])) {
					visible_pages[visible_count] = page
					visible_count += 1
				}
			}
			focused := sati.get_focus(ctx)
			for idx in 0..<visible_count {
				page := visible_pages[idx]
				nav_id := sati.get_element_id(sati.ID(fmt.tprintf("page-%d", page)), ctx)
				if focused == nav_id {
					next_idx := idx
					if sati.key_pressed(.Up, nav_id, ctx = ctx)   {next_idx = max(0, idx - 1)}
					if sati.key_pressed(.Down, nav_id, ctx = ctx) {next_idx = min(visible_count - 1, idx + 1)}
					if sati.key_pressed(.Home, nav_id, ctx = ctx) {next_idx = 0}
					if sati.key_pressed(.End, nav_id, ctx = ctx)  {next_idx = visible_count - 1}
					if next_idx != idx {
						g.page = visible_pages[next_idx]
						sati.set_focus(sati.ID(fmt.tprintf("page-%d", g.page)), true, ctx)
					}
					break
				}
			}
			active_accent := kde.kde_active_accent(p, ctx)
			hi_ink := kde.kde_highlighted_text_color(p, active_accent)
			focus := kde.kde_focus_color(p)
			for idx in 0..<visible_count {
				page := visible_pages[idx]
				name := PAGE_NAMES[page]
				nav_id := sati.ID(fmt.tprintf("page-%d", page))
				opened := sati.open_box({}, nav_id, ctx)
				if !opened {continue}
				resp := sati.interact({}, {}, ctx)
				if resp.pressed || resp.activated {g.page = page}
				selected := g.page == page
				fill: sati.Color
				bd := sati.Border{width = sati.insets(1), color = kde.kde_alpha(focus, 0.8)}
				show_bd := false
				if selected {
					fill = resp.hovered ? kde.kde_lighten_srgb(active_accent, 1.1) : active_accent
				} else if resp.hovered || resp.focused {
					fill = kde.kde_alpha(focus, 0.3)
					show_bd = true
				}
				if sati.configure_box({width = sati.grow(), height = sati.fixed(59), child_gap = 2,
				                       layout_direction = .TopToBottom, alignment = {x = .Center, y = .Center},
				                       color = fill, corner_radius = sati.corners(5),
				                       border = show_bd ? bd : {}}, ctx) {
					kde.kde_icon(g.icons[PAGE_ICONS[page]], 32, ctx)
					// KPageListView explicitly uses bold font (kpageview_p.cpp:91-93).
					kde.kde_text(name, g.style, ctx, selected ? hi_ink : p.ink, bold = true)
				}
				sati.close_box(ctx)
			}
		}
	}
}
