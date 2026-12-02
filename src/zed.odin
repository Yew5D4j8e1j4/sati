package main

import sati "../sati"
import "core:fmt"

ZED_TITLE_HEIGHT :: 34
ZED_STATUS_HEIGHT :: 24
ZED_TAB_HEIGHT :: 32
ZED_PANEL_HEADER :: 32
ZED_ROW_HEIGHT :: 23
ZED_CODE_LINE :: 22
ZED_THREAD_ROW :: 56

Zed_Palette :: struct {
	background, panel, editor, elevated: sati.RGBA,
	hover, active, selected, line, border: sati.RGBA,
	text, muted, subtle, disabled, accent: sati.RGBA,
	accent_fill, status, terminal: sati.RGBA,
	red, yellow, green, blue, purple: sati.RGBA,
	comment, keyword, string, function, type, number: sati.RGBA,
	property, constant, punctuation: sati.RGBA,
	terminal_text, terminal_bright, terminal_dim: sati.RGBA,
}

ZED_DARK := Zed_Palette{
	background = {59, 65, 77, 255},
	panel = {47, 52, 62, 255},
	editor = {40, 44, 51, 255},
	elevated = {47, 52, 62, 255},
	hover = {54, 60, 70, 255},
	active = {69, 74, 86, 255},
	selected = {55, 67, 86, 255},
	line = {54, 60, 70, 255},
	border = {70, 75, 87, 255},
	text = {220, 224, 229, 255},
	muted = {169, 175, 188, 255},
	subtle = {120, 127, 141, 255},
	disabled = {82, 90, 101, 255},
	accent = {116, 173, 232, 255},
	accent_fill = {48, 65, 88, 255},
	status = {59, 65, 77, 255},
	terminal = {40, 44, 52, 255},
	red = {224, 108, 117, 255},
	yellow = {229, 192, 123, 255},
	green = {152, 195, 121, 255},
	blue = {97, 175, 239, 255},
	purple = {198, 120, 221, 255},
	comment = {93, 99, 111, 255},
	keyword = {180, 119, 207, 255},
	string = {161, 193, 129, 255},
	function = {115, 173, 233, 255},
	type = {110, 180, 191, 255},
	number = {191, 149, 106, 255},
	property = {208, 114, 119, 255},
	constant = {223, 193, 132, 255},
	punctuation = {172, 178, 190, 255},
	terminal_text = {171, 178, 191, 255},
	terminal_bright = {220, 224, 229, 255},
	terminal_dim = {99, 109, 131, 255},
}

ZED_LIGHT := Zed_Palette{
	background = {220, 220, 221, 255},
	panel = {235, 235, 236, 255},
	editor = {250, 250, 250, 255},
	elevated = {235, 235, 236, 255},
	hover = {223, 223, 224, 255},
	active = {202, 202, 202, 255},
	selected = {222, 227, 243, 255},
	line = {223, 223, 224, 255},
	border = {201, 201, 202, 255},
	text = {36, 37, 41, 255},
	muted = {88, 88, 90, 255},
	subtle = {128, 130, 136, 255},
	disabled = {180, 180, 187, 255},
	accent = {92, 120, 226, 255},
	accent_fill = {226, 231, 250, 255},
	status = {220, 220, 221, 255},
	terminal = {250, 250, 250, 255},
	red = {211, 96, 79, 255},
	yellow = {173, 110, 37, 255},
	green = {100, 159, 87, 255},
	blue = {56, 130, 183, 255},
	purple = {164, 73, 171, 255},
	comment = {162, 163, 167, 255},
	keyword = {164, 73, 171, 255},
	string = {100, 159, 87, 255},
	function = {91, 121, 227, 255},
	type = {56, 130, 183, 255},
	number = {173, 110, 37, 255},
	property = {211, 96, 79, 255},
	constant = {193, 132, 1, 255},
	punctuation = {36, 37, 41, 255},
	terminal_text = {42, 44, 51, 255},
	terminal_bright = {24, 26, 31, 255},
	terminal_dim = {120, 122, 128, 255},
}

Zed_File :: struct {
	name, language: string,
	crumbs: []string,
	lines: []string,
}

Zed_Node :: struct {
	name, status: string,
	depth, parent, file: int,
	folder: bool,
}

Zed_Thread :: struct {
	title, preview, time, group: string,
	unread: bool,
}

Zed_Term_Kind :: enum {Prompt, Command, Output, Success, Error, Muted}
Zed_Term_Line :: struct {
	text: string,
	kind: Zed_Term_Kind,
}

ZED_FILES := [?]Zed_File{
	{
		name = "zed.odin",
		language = "Odin",
		crumbs = {"src", "zed.odin"},
		lines = {
			"package main",
			"",
			"import sati \"../sati\"",
			"import \"core:fmt\"",
			"",
			"ZED_PANEL_WIDTH :: 240",
			"ZED_TITLE_HEIGHT :: 34",
			"ZED_MIN_WIDTH :: 180",
			"",
			"Zed_Sidebar :: enum {",
			"\tThreads,",
			"\tProject,",
			"}",
			"",
			"Zed_Workspace :: struct {",
			"\tpanel: Zed_Sidebar,",
			"\twidth: f32,",
			"\tvisible: bool,",
			"}",
			"",
			"zed_workspace_init :: proc(workspace: ^Zed_Workspace) {",
			"\tworkspace^ = {",
			"\t\tpanel = .Threads,",
			"\t\twidth = ZED_PANEL_WIDTH,",
			"\t\tvisible = true,",
			"\t}",
			"}",
			"",
			"zed_resize :: proc(workspace: ^Zed_Workspace, delta: f32) {",
			"\tnext := clamp(workspace.width + delta, ZED_MIN_WIDTH, 420)",
			"\tif next == workspace.width {return}",
			"\tworkspace.width = next",
			"\tsati.request_frame()",
			"}",
			"",
			"zed_toggle_panel :: proc(workspace: ^Zed_Workspace, panel: Zed_Sidebar) {",
			"\tif workspace.panel == panel {",
			"\t\tworkspace.visible = !workspace.visible",
			"\t} else {",
			"\t\tworkspace.panel = panel",
			"\t\tworkspace.visible = true",
			"\t}",
			"}",
			"",
			"zed_status :: proc(workspace: ^Zed_Workspace) -> string {",
			"\tif !workspace.visible {",
			"\t\treturn \"panel hidden\"",
			"\t}",
			"\treturn fmt.tprintf(\"%s · %.0f px\", workspace.panel, workspace.width)",
			"}",
			"",
			"zed_sidebar_title :: proc(panel: Zed_Sidebar) -> string {",
			"\tswitch panel {",
			"\tcase .Threads: return \"Threads\"",
			"\tcase .Project: return \"Project\"",
			"\t}",
			"\treturn \"\"",
			"}",
		},
	},
	{
		name = "main.odin",
		language = "Odin",
		crumbs = {"src", "main.odin"},
		lines = {
			"package main",
			"",
			"import sati \"../sati\"",
			"",
			"mono_font, medium_font: sati.Font",
			"",
			"main :: proc() {",
			"\tif sati.init({title = \"Sati Studio\", width = 1080, height = 760}) != .None {",
			"\t\treturn",
			"\t}",
			"\tdefer sati.deinit()",
			"\tdefer demo_deinit()",
			"",
			"\tprimary, error := sati.load_font({path = \"assets/DwellerNerd-Regular.ttf\"})",
			"\tif error != .None {return}",
			"\temoji, emoji_error := sati.load_font({path = \"assets/OpenMoji-Color.ttf\"})",
			"\tif emoji_error == .None {",
			"\t\t_ = sati.add_font_fallback(primary, emoji)",
			"\t}",
			"\tmono_font, _ = sati.load_font({path = \"assets/JetBrainsMonoNerdFont-Regular.ttf\"})",
			"\tmedium_font, _ = sati.load_font({path = \"assets/Inter-Medium.ttf\"})",
			"\tif !demo_init() {return}",
			"",
			"\tfor sati.next_frame() {",
			"\t\tsati.begin_frame()",
			"\t\trender_frame()",
			"\t\tsati.end_frame()",
			"\t\tfree_all(context.temp_allocator)",
			"\t}",
			"}",
		},
	},
	{
		name = "layout.odin",
		language = "Odin",
		crumbs = {"src", "layout.odin"},
		lines = {
			"package main",
			"",
			"import sati \"../sati\"",
			"import \"core:fmt\"",
			"",
			"Page :: enum {",
			"\tControls,",
			"\tForms,",
			"\tNavigation,",
			"\tCollections,",
			"\tLayout,",
			"\tOverlays,",
			"\tGraphics,",
			"\tMotion,",
			"\tZed,",
			"}",
			"",
			"CONTENT_WIDTH :: 1120",
			"PAGE_INSET :: 24",
			"SECTION_GAP :: 16",
			"",
			"page_index: int",
			"light_theme: bool",
			"",
			"render_frame :: proc() {",
			"\ttheme := sati.get_palette()",
			"\tviewport := sati.get_viewport_size()",
			"\tinset := viewport.x < 540 ? u16(12) : u16(PAGE_INSET)",
			"",
			"\tsati.box({width = sati.grow(), height = sati.grow()})",
			"\tpage := Page(page_index)",
			"\tif page == .Zed {",
			"\t\tzed_page()",
			"\t} else {",
			"\t\trender_demo_page(page, inset)",
			"\t}",
			"}",
		},
	},
}

ZED_PROJECT := [?]Zed_Node{
	{name = "sati", depth = 0, parent = -1, folder = true, file = -1},
	{name = "src", depth = 1, parent = 0, folder = true, file = -1},
	{name = "zed.odin", depth = 2, parent = 1, file = 0, status = "A"},
	{name = "main.odin", depth = 2, parent = 1, file = 1, status = "M"},
	{name = "layout.odin", depth = 2, parent = 1, file = 2, status = "M"},
	{name = "sati", depth = 1, parent = 0, folder = true, file = -1},
	{name = "widgets.odin", depth = 2, parent = 5, file = -1},
	{name = "ui.odin", depth = 2, parent = 5, file = -1},
	{name = "assets", depth = 1, parent = 0, folder = true, file = -1},
	{name = "DwellerNerd-Regular.ttf", depth = 2, parent = 8, file = -1},
	{name = "README.md", depth = 1, parent = 0, file = -1},
	{name = "AGENTS.md", depth = 1, parent = 0, file = -1},
	{name = "build.nu", depth = 1, parent = 0, file = -1},
	{name = "docs", depth = 1, parent = 0, folder = true, file = -1},
	{name = ".gitignore", depth = 1, parent = 0, file = -1},
}

ZED_THREADS := [?]Zed_Thread{
	{title = "Recreate the Zed layout", preview = "Match the agentic workspace, panels, and tabs.", time = "2:41 PM", group = "Today", unread = true},
	{title = "Sidebar split behavior", preview = "The project panel should resize independently.", time = "1:18 PM", group = "Today", unread = true},
	{title = "Dweller font audit", preview = "Arabic and Japanese now resolve from the primary face.", time = "11:52 AM", group = "Today"},
	{title = "Native frame pacing", preview = "Remove the redraw timer from the idle path.", time = "10:06 AM", group = "Today"},
	{title = "Tree row hit targets", preview = "Disclosure and selection are separate actions.", time = "4:27 PM", group = "Yesterday"},
	{title = "One Light palette", preview = "Check muted text and selected row contrast.", time = "3:40 PM", group = "Yesterday"},
	{title = "Context menu routing", preview = "Keep focus restoration inside the overlay.", time = "1:12 PM", group = "Yesterday"},
	{title = "Vulkan validation pass", preview = "Run the headless renderer with sync validation.", time = "Tue", group = "Previous 7 days"},
	{title = "Scrollbar thumb sizing", preview = "Keep the minimum thumb above twelve pixels.", time = "Mon", group = "Previous 7 days"},
	{title = "Text shaping cache", preview = "Reuse runs when the revision is unchanged.", time = "Sun", group = "Previous 7 days"},
}

ZED_TERMINAL_LINES := [?]Zed_Term_Line{
	{text = "~/Projects/sati", kind = .Prompt},
	{text = "$ ./build.nu", kind = .Command},
	{text = "odin build src -o:none -linker:lld -out:demo", kind = .Muted},
	{text = "info: compiling package main", kind = .Output},
	{text = "info: linking demo", kind = .Output},
	{text = "build finished in 1.43s", kind = .Success},
	{text = "", kind = .Output},
	{text = "~/Projects/sati", kind = .Prompt},
	{text = "$ ./demo", kind = .Command},
	{text = "sati: renderer ready · vulkan 1.3 · 1080x760", kind = .Muted},
	{text = "sati: 1 window · 4 fonts · 52,462 glyphs", kind = .Muted},
	{text = "warning: unused import in src/layout.odin", kind = .Error},
	{text = "demo: switching to the Zed workspace", kind = .Output},
	{text = "", kind = .Output},
	{text = "~/Projects/sati", kind = .Prompt},
	{text = "$ ▍", kind = .Command},
}

ZED_TITLE_MENU := [?]sati.Menu_Item{
	{label = "New Window", hint = "Ctrl+N"},
	{label = "Open Project…", hint = "Ctrl+O"},
	{separator = true},
	{label = "Settings", hint = "Ctrl+,"},
	{label = "Keymap"},
	{separator = true},
	{label = "About Zed"},
}

ZED_TAB_MENU := [?]sati.Menu_Item{
	{label = "Close", hint = "Ctrl+W"},
	{label = "Close Others"},
	{label = "Close All"},
	{separator = true},
	{label = "Split Right", hint = "Ctrl+\\"},
	{label = "Reveal in Project Panel"},
}

ZED_PROJECT_MENU := [?]sati.Menu_Item{
	{label = "Open", hint = "Enter"},
	{label = "Open in Split"},
	{separator = true},
	{label = "Rename", hint = "F2"},
	{label = "Duplicate"},
	{label = "Delete", hint = "Del"},
	{separator = true},
	{label = "Copy Path", hint = "Ctrl+Shift+C"},
}

ZED_THREAD_MENU := [?]sati.Menu_Item{
	{label = "Open Thread"},
	{label = "Rename Thread"},
	{separator = true},
	{label = "Copy Summary"},
	{label = "Archive"},
	{label = "Delete Thread"},
}

ZED_EDITOR_MENU := [?]sati.Menu_Item{
	{label = "Go to Definition", hint = "F12"},
	{label = "Find References", hint = "Shift+F12"},
	{separator = true},
	{label = "Rename Symbol", hint = "F2"},
	{label = "Format Document", hint = "Ctrl+Shift+I"},
	{separator = true},
	{label = "Copy Path", hint = "Ctrl+Shift+C"},
	{label = "Reveal in Project Panel"},
}

ZED_TERMINAL_MENU := [?]sati.Menu_Item{
	{label = "New Terminal", hint = "Ctrl+Shift+`"},
	{label = "Split Terminal", hint = "Ctrl+Shift+5"},
	{separator = true},
	{label = "Clear", hint = "Ctrl+K"},
	{label = "Copy Output"},
	{label = "Kill Terminal"},
}

ZED_STATUS_MENU := [?]sati.Menu_Item{
	{label = "Open Branch"},
	{label = "Create Branch…"},
	{label = "Pull", hint = "Ctrl+Shift+P"},
	{label = "Push", hint = "Ctrl+Shift+U"},
	{separator = true},
	{label = "Copy Branch Name"},
}

zed_left_ratio := f32(0.45)
zed_thread_ratio := f32(0.42)
zed_right_ratio := f32(0.60)
zed_editor_ratio := f32(0.64)

zed_tab := 0
zed_tab_open := [3]bool{true, true, true}
zed_tab_dirty := [3]bool{true, false, true}
zed_selected_node := 2
zed_selected_thread := 0
zed_active_line := 17
zed_tab_menu_index := 0
zed_project_menu_row := 2
zed_expanded := [15]bool{0 = true, 1 = true, 2 = true, 3 = true, 4 = true, 8 = true}

zed_title_menu: sati.Overlay_State
zed_tab_menu: sati.Overlay_State
zed_project_menu: sati.Overlay_State
zed_thread_menu: sati.Overlay_State
zed_editor_menu: sati.Overlay_State
zed_terminal_menu: sati.Overlay_State
zed_status_menu: sati.Overlay_State

zed_palette :: proc() -> Zed_Palette {
	return light_theme ? ZED_LIGHT : ZED_DARK
}

zed_glyph :: proc(glyph: string, color: sati.Color, size: u16 = 12) {
	sati.label(glyph, {font = mono_font, font_size = size, color = color})
}

zed_icon_button :: proc(glyph: string, id: sati.ID, palette: Zed_Palette, size: f32 = 24,
	color: sati.Color = nil, glyph_size: u16 = 13) -> bool {
	style := color
	if style == nil {style = palette.muted}
	return sati.button(glyph, {
		variant = .Ghost, width = size, height = size, padding = 0, corner_radius = 4,
		color_hovered = palette.hover, color_pressed = palette.active, color_focus_border = {0, 0, 0, 0},
	}, id, label_style = {font = mono_font, font_size = glyph_size, color = style})
}

zed_active_file :: proc() -> ^Zed_File {
	if zed_tab < 0 || zed_tab >= len(ZED_FILES) || !zed_tab_open[zed_tab] {return nil}
	return &ZED_FILES[zed_tab]
}

zed_open_file :: proc(file: int) {
	if file < 0 || file >= len(ZED_FILES) {return}
	zed_tab_open[file] = true
	zed_tab = file
}

zed_close_tab :: proc(index: int) {
	if index < 0 || index >= len(ZED_FILES) || !zed_tab_open[index] {return}
	zed_tab_open[index] = false
	if zed_tab != index {return}
	zed_tab = -1
	for opened, candidate in zed_tab_open {
		if opened {zed_tab = candidate; break}
	}
}

zed_node_visible :: proc(index: int) -> bool {
	if index < 0 || index >= len(ZED_PROJECT) {return false}
	parent := ZED_PROJECT[index].parent
	for parent >= 0 && parent < len(ZED_PROJECT) {
		if !zed_expanded[parent] {return false}
		parent = ZED_PROJECT[parent].parent
	}
	return true
}

zed_file_glyph :: proc(name: string) -> string {
	if len(name) >= 3 && name[len(name) - 3:] == ".md" {return "\uF02D"}
	if len(name) >= 3 && name[len(name) - 3:] == ".nu" {return "\uE795"}
	return "\uF15B"
}

zed_status_color :: proc(palette: Zed_Palette, status: string) -> sati.RGBA {
	switch status {
	case "M": return palette.yellow
	case "A": return palette.green
	case "D": return palette.red
	}
	return palette.muted
}

zed_keyword :: proc(value: string) -> bool {
	switch value {
	case "package", "import", "proc", "struct", "enum", "union", "bit_set", "map", "dynamic",
		"return", "if", "else", "for", "in", "switch", "case", "when", "defer", "using", "distinct",
		"cast", "transmute", "nil", "true", "false", "and", "or", "not", "or_else", "or_return",
		"break", "continue", "fallthrough", "foreign", "where", "context", "self":
		return true
	}
	return false
}

zed_type_name :: proc(value: string) -> bool {
	switch value {
	case "usize", "isize", "u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64",
		"f16", "f32", "f64", "bool", "string", "str", "byte", "rune", "any", "rawptr",
		"typeid", "int", "uint", "f32le", "f64le":
		return true
	}
	return false
}

zed_code_spans :: proc(palette: Zed_Palette, line: string, buffer: ^[64]sati.Text_Span) -> []sati.Text_Span {
	count := 0
	index := 0
	after_dot := false
	for index < len(line) {
		character := line[index]
		if character == ' ' || character == '\t' {
			index += 1
			after_dot = false
			continue
		}
		first := index
		color: sati.RGBA
		if character == '/' && index + 1 < len(line) && line[index + 1] == '/' {
			index = len(line)
			color = palette.comment
		} else if character == '"' || character == '\'' {
			quote := character
			index += 1
			for index < len(line) {
				if line[index] == '\\' && index + 1 < len(line) {
					index += 2
					continue
				}
				if line[index] == quote {
					index += 1
					break
				}
				index += 1
			}
			color = palette.string
		} else if character >= '0' && character <= '9' {
			index += 1
			for index < len(line) {
				next := line[index]
				if (next >= '0' && next <= '9') || (next >= 'a' && next <= 'f') ||
				   (next >= 'A' && next <= 'F') || next == 'x' || next == '_' || next == '.' {
					index += 1
				} else {break}
			}
			color = palette.number
		} else if (character >= 'a' && character <= 'z') || (character >= 'A' && character <= 'Z') || character == '_' {
			index += 1
			for index < len(line) {
				next := line[index]
				if (next >= 'a' && next <= 'z') || (next >= 'A' && next <= 'Z') ||
				   (next >= '0' && next <= '9') || next == '_' {
					index += 1
				} else {break}
			}
			word := line[first:index]
			peek := index
			for peek < len(line) && (line[peek] == ' ' || line[peek] == '\t') {peek += 1}
			call := peek < len(line) && (line[peek] == '(' || (line[peek] == '!' && peek + 1 < len(line) && line[peek + 1] == '('))
			switch {
			case zed_keyword(word):
				color = palette.keyword
			case zed_type_name(word) || (word[0] >= 'A' && word[0] <= 'Z'):
				color = palette.type
			case after_dot:
				color = palette.property
			case call:
				color = palette.function
			case:
				all_caps := true
				for ch in word {
					if ch < 'A' || ch > 'Z' {
						if ch != '_' && (ch < '0' || ch > '9') {all_caps = false; break}
					}
				}
				color = all_caps && len(word) > 1 ? palette.constant : palette.text
			}
		} else {
			index += 1
			color = palette.punctuation
			after_dot = character == '.'
		}
		if index <= first || count >= len(buffer) {continue}
		buffer[count] = {first = first, last = index, color = color}
		count += 1
		if character != ' ' && character != '\t' && character != '.' {after_dot = false}
	}
	return buffer[:count]
}

zed_page :: proc() {
	palette := zed_palette()
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.background,
		layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "zed.root")
	{
		zed_title_bar(palette)
		sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom,
			clip = {horizontal = true, vertical = true}}, "zed.workspace")
		{
			zed_panes(palette)
			zed_status_bar(palette)
		}
	}
}

zed_title_bar :: proc(palette: Zed_Palette) {
	title := "sati"
	if file := zed_active_file(); file != nil {title = fmt.tprintf("sati — %s", file.name)}
	sati.box({width = sati.grow(), height = ZED_TITLE_HEIGHT, color = palette.background,
		layout_direction = .LeftToRight, child_gap = 7, child_alignment = {y = .Center},
		padding = {left = 13, right = 10},
		border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.border}}, "zed.titlebar")
	{
		zed_traffic_light({255, 95, 86, 255})
		zed_traffic_light({254, 188, 46, 255})
		zed_traffic_light({39, 201, 63, 255})
		sati.spacer(width = 5, height = 1)
		sati.label("Zed", {font = medium_font, font_size = 12, color = palette.muted})
		sati.spacer(width = sati.grow(), height = 1)
		sati.label(title, {font = medium_font, font_size = 12, color = palette.text})
		sati.spacer(width = sati.grow(), height = 1)
		if zed_icon_button(light_theme ? "\uF186" : "\uF185", "zed.title.theme", palette) {
			light_theme = !light_theme
			sati.set_theme(sati.Theme_Mode(light_theme ? .Light : .Dark))
		}
		_ = zed_icon_button("\uF0DB", "zed.title.split", palette)
		_ = zed_icon_button("\uF007", "zed.title.account", palette)
		_ = zed_icon_button("\uF013", "zed.title.settings", palette)
	}
	_ = sati.context_menu("zed.titlebar", ZED_TITLE_MENU[:], &zed_title_menu, {
		width = 210, color = palette.elevated, corner_radius = 6, padding = 4,
		border = sati.Border{width = 1, color = palette.border},
	})
}

zed_traffic_light :: proc(color: sati.Color) {
	sati.box({width = 12, height = 12, color = color, corner_radius = 6})
}

zed_panes :: proc(palette: Zed_Palette) {
	outer: sati.Split_Scope
	_, opened := sati.split_pane(&outer, &zed_left_ratio, {
		width = sati.grow(), height = sati.grow(), axis = .Horizontal,
		min_first = 260, min_second = 360, divider_width = 1,
	}, "zed.split.main")
	if opened {
		for index in 0 ..< 2 {
			if sati.split_pane_section(&outer) == nil {continue}
			if index == 0 {zed_left_dock(palette)} else {zed_right_area(palette)}
		}
	}
}

zed_left_dock :: proc(palette: Zed_Palette) {
	inner: sati.Split_Scope
	_, opened := sati.split_pane(&inner, &zed_thread_ratio, {
		width = sati.grow(), height = sati.grow(), axis = .Horizontal,
		min_first = 170, min_second = 220, divider_width = 1,
	}, "zed.split.left")
	if opened {
		for index in 0 ..< 2 {
			if sati.split_pane_section(&inner) == nil {continue}
			if index == 0 {zed_threads_panel(palette)} else {zed_agent_panel(palette)}
		}
	}
}

zed_right_area :: proc(palette: Zed_Palette) {
	inner: sati.Split_Scope
	_, opened := sati.split_pane(&inner, &zed_right_ratio, {
		width = sati.grow(), height = sati.grow(), axis = .Horizontal,
		min_first = 210, min_second = 170, divider_width = 1,
	}, "zed.split.right")
	if opened {
		for index in 0 ..< 2 {
			if sati.split_pane_section(&inner) == nil {continue}
			if index == 0 {zed_center(palette)} else {zed_project_panel(palette)}
		}
	}
}

zed_center :: proc(palette: Zed_Palette) {
	inner: sati.Split_Scope
	_, opened := sati.split_pane(&inner, &zed_editor_ratio, {
		width = sati.grow(), height = sati.grow(), axis = .Vertical,
		min_first = 100, min_second = 72, divider_width = 1,
	}, "zed.split.center")
	if opened {
		for index in 0 ..< 2 {
			if sati.split_pane_section(&inner) == nil {continue}
			if index == 0 {zed_editor_panel(palette)} else {zed_terminal_panel(palette)}
		}
	}
}

zed_threads_panel :: proc(palette: Zed_Palette) {
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.panel,
		layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "zed.threads")
	{
		sati.box({width = sati.grow(), height = ZED_PANEL_HEADER, padding = {left = 10, right = 6},
			layout_direction = .LeftToRight, child_gap = 2, child_alignment = {y = .Center},
			border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.line}}, "zed.threads.header")
		{
			sati.label("Threads", {font = medium_font, font_size = 12, color = palette.text})
			sati.spacer(width = sati.grow(), height = 1)
			if zed_icon_button("\uF067", "zed.threads.new", palette, 22, palette.muted, 11) {
				zed_selected_thread = 0
			}
			_ = zed_icon_button("\uF141", "zed.threads.more", palette, 22, palette.muted, 12)
		}
		sati.box({width = sati.grow(), padding = {left = 8, right = 8, top = 6, bottom = 6}}, "zed.threads.search")
		{
			sati.box({width = sati.grow(), height = 26, color = palette.editor, corner_radius = 4,
				padding = {left = 7, right = 7}, child_gap = 6, child_alignment = {y = .Center},
				border = sati.Border{width = 1, color = palette.line}}, "zed.threads.search.field")
			{
				zed_glyph("\uF002", palette.subtle, 11)
				sati.label("Search threads", {font_size = 11, color = palette.subtle})
			}
		}
		sati.scroll_pane({width = sati.grow(), height = sati.grow(), bars = true, child_gap = 1,
			padding = {left = 6, right = 6, bottom = 6}}, "zed.threads.scroll")
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 1}, "zed.threads.list")
			{
				group := ""
				hovered_id: sati.ID
				for thread, index in ZED_THREADS {
					if thread.group != group {
						group = thread.group
						sati.box({width = sati.grow(), height = 25, padding = {left = 7, top = 6}},
							sati.child_id("zed.threads.list", "group", u32(index)))
						sati.label(thread.group, {font_size = 10, color = palette.subtle})
					}
					id := sati.child_id("zed.threads.list", "thread", u32(index))
					response := sati.interact(id, {cursor = .Pointer})
					if response.activated {zed_selected_thread = index}
					if response.hovered {hovered_id = id}
					selected := zed_selected_thread == index
					background: sati.Color
					switch {
					case selected: background = palette.selected
					case response.hovered: background = palette.hover
					}
					sati.box({width = sati.grow(), height = ZED_THREAD_ROW, color = background,
						corner_radius = 5, padding = {left = 8, right = 8, top = 6, bottom = 6},
						layout_direction = .TopToBottom, child_gap = 2}, id)
					{
						sati.box({width = sati.grow(), height = 16, layout_direction = .LeftToRight,
							child_gap = 5, child_alignment = {y = .Center}})
						{
							sati.label(thread.title, {font = medium_font, font_size = 11,
								color = selected ? palette.text : palette.muted})
							sati.spacer(width = sati.grow(), height = 1)
							if thread.unread {
								sati.box({width = 5, height = 5, corner_radius = 3, color = palette.accent})
							}
							sati.label(thread.time, {font_size = 10, color = palette.subtle})
						}
						sati.box({width = sati.grow(), layout_direction = .TopToBottom})
						sati.label(thread.preview, {font_size = 10, color = palette.subtle, wrap_mode = .None})
					}
				}
				if hovered_id != nil || zed_thread_menu.open {
					anchor := hovered_id
					if anchor == nil {anchor = "zed.threads.list"}
					_ = sati.context_menu(anchor, ZED_THREAD_MENU[:], &zed_thread_menu, {
						width = 190, color = palette.elevated, corner_radius = 6, padding = 4,
						border = sati.Border{width = 1, color = palette.border},
					})
				}
			}
		}
		sati.box({width = sati.grow(), height = 30, padding = {left = 10, right = 8},
			layout_direction = .LeftToRight, child_gap = 6, child_alignment = {y = .Center},
			border = sati.Border{width = sati.Border_Width{top = 1}, color = palette.line}}, "zed.threads.footer")
		{
			sati.box({width = 7, height = 7, corner_radius = 4, color = palette.green})
			sati.label("Agent Panel", {font_size = 10, color = palette.muted})
			sati.spacer(width = sati.grow(), height = 1)
			sati.label("⌘?", {font = mono_font, font_size = 10, color = palette.subtle})
		}
	}
}

zed_agent_panel :: proc(palette: Zed_Palette) {
	thread := ZED_THREADS[clamp(zed_selected_thread, 0, len(ZED_THREADS) - 1)]
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.panel,
		layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "zed.agent")
	{
		sati.box({width = sati.grow(), height = ZED_PANEL_HEADER, padding = {left = 10, right = 6},
			layout_direction = .LeftToRight, child_gap = 6, child_alignment = {y = .Center},
			border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.line}}, "zed.agent.header")
		{
			sati.box({width = 18, height = 18, corner_radius = 5, color = palette.accent_fill,
				child_alignment = {x = .Center, y = .Center}})
			zed_glyph("\uF0D0", palette.accent, 10)
			sati.label(thread.title, {font = medium_font, font_size = 11, color = palette.text})
			sati.spacer(width = sati.grow(), height = 1)
			sati.box({width = sati.fit(), height = 20, padding = {left = 6, right = 6}, corner_radius = 4,
				color = palette.hover, layout_direction = .LeftToRight, child_gap = 4,
				child_alignment = {y = .Center}})
			{
				zed_glyph("\uE725", palette.muted, 10)
				sati.label("main", {font = mono_font, font_size = 10, color = palette.muted})
			}
			_ = zed_icon_button("\uF0C9", "zed.agent.history", palette, 22, palette.muted, 11)
			_ = zed_icon_button("\uF141", "zed.agent.more", palette, 22, palette.muted, 12)
		}
		sati.scroll_pane({width = sati.grow(), height = sati.grow(), child_gap = 12,
			padding = {left = 14, right = 14, top = 10, bottom = 12}}, "zed.agent.scroll")
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 16}, "zed.agent.transcript")
			{
				sati.box({width = sati.grow(), height = 20, child_alignment = {x = .Center, y = .Center}})
				sati.label("Today", {font_size = 10, color = palette.subtle})

				sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 4})
				{
					sati.box({width = sati.grow(), height = 20, layout_direction = .LeftToRight,
						child_gap = 6, child_alignment = {y = .Center}})
					{
						sati.box({width = 18, height = 18, corner_radius = 9, color = palette.active,
							child_alignment = {x = .Center, y = .Center}})
						sati.label("M", {font = medium_font, font_size = 10, color = palette.text})
						sati.label("You", {font = medium_font, font_size = 11, color = palette.text})
						sati.label("2:38 PM", {font_size = 10, color = palette.subtle})
					}
					sati.box({width = sati.grow(), layout_direction = .TopToBottom})
					sati.label("Recreate Zed's default workspace as a demo page in Sati. Keep the agent panel, editor, project panel, and terminal resizable.",
						{font_size = 12, color = palette.text, wrap_mode = .Words, line_height = 18})
				}

				sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8})
				{
					sati.box({width = sati.grow(), height = 20, layout_direction = .LeftToRight,
						child_gap = 6, child_alignment = {y = .Center}})
					{
						sati.box({width = 18, height = 18, corner_radius = 5, color = palette.accent_fill,
							child_alignment = {x = .Center, y = .Center}})
						zed_glyph("\uF0D0", palette.accent, 10)
						sati.label("Zed Agent", {font = medium_font, font_size = 11, color = palette.text})
						sati.label("2:41 PM", {font_size = 10, color = palette.subtle})
					}
					sati.box({width = sati.grow(), layout_direction = .TopToBottom})
					sati.label("I mapped the workspace onto nested split panes. The left dock holds the thread list and conversation, the center stack holds the editor and terminal, and the project tree lives on the right.",
						{font_size = 12, color = palette.text, wrap_mode = .Words, line_height = 18})
					sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 8,
						color = palette.editor, corner_radius = 5, padding = 10,
						border = sati.Border{width = 1, color = palette.line}}, "zed.agent.code")
					{
						for code, index in ([5]string{
							"split := sati.Split_Scope",
							"_, opened := sati.split_pane(&split, &ratio, {",
							"\twidth = sati.grow(), height = sati.grow(),",
							"\taxis = .Horizontal,",
							"})",
						}) {
							sati.label(code, {font = mono_font, font_size = 10,
								color = index == 0 ? palette.type : palette.text})
						}
					}
					sati.box({width = sati.grow(), height = 28, color = palette.editor,
						corner_radius = 4, padding = {left = 8, right = 8},
						layout_direction = .LeftToRight, child_gap = 6, child_alignment = {y = .Center},
						border = sati.Border{width = 1, color = palette.line}}, "zed.agent.tool")
					{
						zed_glyph("\uF00C", palette.green, 10)
						sati.label("Read 3 files", {font_size = 10, color = palette.muted})
						sati.spacer(width = sati.grow(), height = 1)
						sati.label("1.2s", {font = mono_font, font_size = 9, color = palette.subtle})
					}
					for change in ([2]string{
						"src/zed.odin  +412  −0",
						"src/layout.odin  +9  −1",
					}) {
						sati.box({width = sati.grow(), height = 24, layout_direction = .LeftToRight,
							child_gap = 6, child_alignment = {y = .Center}})
						{
							zed_glyph("\uF15B", palette.muted, 10)
							sati.label(change, {font = mono_font, font_size = 10, color = palette.muted})
						}
					}
					sati.box({width = sati.grow(), height = 20, layout_direction = .LeftToRight,
						child_gap = 8, child_alignment = {y = .Center}})
					{
						sati.label("12.4k tokens · 8 files", {font_size = 10, color = palette.subtle})
						sati.spacer(width = sati.grow(), height = 1)
						zed_glyph("\uF021", palette.subtle, 10)
						sati.label("Retry", {font_size = 10, color = palette.subtle})
					}
				}
			}
		}
		sati.box({width = sati.grow(), padding = {left = 10, right = 10, top = 8, bottom = 10},
			border = sati.Border{width = sati.Border_Width{top = 1}, color = palette.line}}, "zed.agent.composer")
		{
			sati.box({width = sati.grow(), height = 76, color = palette.editor, corner_radius = 6,
				padding = {left = 9, right = 9, top = 8, bottom = 7},
				layout_direction = .TopToBottom, child_gap = 4,
				border = sati.Border{width = 1, color = palette.border}}, "zed.agent.composer.field")
			{
				sati.box({width = sati.grow(), layout_direction = .TopToBottom})
				sati.label("Ask Zed to edit code, explain something, or run a command…",
					{font_size = 11, color = palette.subtle, wrap_mode = .Words})
				sati.spacer(width = sati.grow(), height = 1)
				sati.box({width = sati.grow(), height = 24, layout_direction = .LeftToRight,
					child_gap = 4, child_alignment = {y = .Center}})
				{
					sati.box({width = sati.fit(), height = 20, padding = {left = 5, right = 5}, corner_radius = 4,
						color = palette.hover, layout_direction = .LeftToRight, child_gap = 3,
						child_alignment = {y = .Center}})
					{
						zed_glyph("\uF0D0", palette.accent, 9)
						sati.label("Claude Sonnet 4.5", {font_size = 10, color = palette.muted})
						zed_glyph("\uF078", palette.subtle, 8)
					}
					sati.spacer(width = sati.grow(), height = 1)
					zed_glyph("@", palette.subtle, 11)
					_ = zed_icon_button("\uF0C6", "zed.agent.attach", palette, 20, palette.subtle, 11)
					send := sati.interact("zed.agent.send", {cursor = .Pointer})
					sati.box({width = 22, height = 22, corner_radius = 11, color = palette.accent,
						child_alignment = {x = .Center, y = .Center}}, "zed.agent.send")
					{
						zed_glyph("\uF1D8", palette.background, 10)
					}
					_ = send
				}
			}
		}
	}
}

zed_editor_panel :: proc(palette: Zed_Palette) {
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.editor,
		layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "zed.editor")
	{
		zed_tab_strip(palette)
		file := zed_active_file()
		if file == nil {
			sati.box({width = sati.grow(), height = sati.grow(), color = palette.editor,
				layout_direction = .TopToBottom, child_gap = 6,
				child_alignment = {x = .Center, y = .Center}}, "zed.editor.empty")
			{
				sati.label("No file open", {font = medium_font, font_size = 14, color = palette.muted})
				sati.label("Choose a file from the project panel.", {font_size = 11, color = palette.subtle})
			}
			return
		}
		sati.box({width = sati.grow(), height = 28, color = palette.panel, padding = {left = 12, right = 12},
			layout_direction = .LeftToRight, child_gap = 5, child_alignment = {y = .Center},
			border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.line}}, "zed.editor.breadcrumbs")
		{
			zed_glyph(zed_file_glyph(file.name), palette.muted, 10)
			for crumb, index in file.crumbs {
				if index > 0 {sati.label("›", {font_size = 11, color = palette.subtle})}
				sati.label(crumb, {font_size = 11, color = index == len(file.crumbs) - 1 ? palette.text : palette.muted})
			}
			sati.spacer(width = sati.grow(), height = 1)
			sati.label(file.language, {font_size = 10, color = palette.subtle})
		}
		zed_code_view(palette, file)
	}
}

zed_tab_strip :: proc(palette: Zed_Palette) {
	hovered_id: sati.ID
	sati.box({width = sati.grow(), height = ZED_TAB_HEIGHT, color = palette.panel,
		layout_direction = .LeftToRight, child_alignment = {y = .Center}, padding = {left = 4, right = 4, top = 1},
		border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.line}}, "zed.tabs")
	{
		for opened, index in zed_tab_open {
			if !opened {continue}
			file := ZED_FILES[index]
			id := sati.child_id("zed.tabs", "tab", u32(index))
			response := sati.interact(id, {cursor = .Pointer})
			if response.hovered {
				hovered_id = id
				zed_tab_menu_index = index
			}
			if response.activated {zed_tab = index}
			active := zed_tab == index
			background: sati.Color
			switch {
			case active: background = palette.editor
			case response.hovered: background = palette.hover
			}
			border: sati.Borders
			radius: sati.Corner_Radius
			if active {
				border = sati.Border{width = sati.Border_Width{top = 1}, color = palette.accent}
				radius = {topLeft = 5, topRight = 5}
			}
			sati.box({width = sati.fit(), height = 30, color = background, padding = {left = 9, right = 5, top = 1},
				layout_direction = .LeftToRight, child_gap = 6, child_alignment = {y = .Center},
				border = border, corner_radius = radius}, id)
			{
				zed_glyph(zed_file_glyph(file.name), active ? palette.muted : palette.subtle, 10)
				sati.label(file.name, {font_size = 11, color = active ? palette.text : palette.muted})
				if zed_tab_dirty[index] {
					sati.box({width = 5, height = 5, corner_radius = 3, color = palette.muted})
				}
				if active || response.hovered {
					if zed_icon_button("\uF00D", sati.child_id(id, "close"), palette, 18, palette.subtle, 9) {
						zed_close_tab(index)
					}
				} else {
					sati.spacer(width = 18, height = 1)
				}
			}
		}
		sati.spacer(width = sati.grow(), height = 1)
		_ = zed_icon_button("\uF067", "zed.tabs.new", palette, 22, palette.muted, 11)
		_ = zed_icon_button("\uF0DB", "zed.tabs.split", palette, 22, palette.muted, 11)
		_ = zed_icon_button("\uF141", "zed.tabs.more", palette, 22, palette.muted, 12)
	}
	if hovered_id != nil || zed_tab_menu.open {
		anchor := hovered_id
		if anchor == nil {anchor = "zed.tabs"}
		action := sati.context_menu(anchor, ZED_TAB_MENU[:], &zed_tab_menu, {
			width = 210, color = palette.elevated, corner_radius = 6, padding = 4,
			border = sati.Border{width = 1, color = palette.border},
		})
		switch action {
		case 0:
			zed_close_tab(zed_tab_menu_index)
		case 1:
			for _, index in zed_tab_open {
				zed_tab_open[index] = index == zed_tab_menu_index
			}
			zed_tab = zed_tab_menu_index
		case 2:
			for _, index in zed_tab_open {zed_tab_open[index] = false}
			zed_tab = -1
		}
	}
}

zed_code_view :: proc(palette: Zed_Palette, file: ^Zed_File) {
	hovered_id: sati.ID
	sati.scroll_pane({width = sati.grow(), height = sati.grow(), color = palette.editor,
		child_gap = 0, bars = true, padding = {top = 8, bottom = 12}}, "zed.editor.scroll")
	{
		sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 0}, "zed.editor.lines")
		{
			for line, index in file.lines {
				id := sati.child_id("zed.editor.lines", "line", u32(index))
				response := sati.interact(id, {cursor = .Text})
				if response.hovered {hovered_id = id}
				if response.activated {zed_active_line = index}
				background: sati.Color
				switch {
				case index == zed_active_line: background = palette.panel
				case response.hovered: background = sati.RGBA{54, 60, 70, 110}
				}
				sati.box({width = sati.grow(), height = ZED_CODE_LINE, color = background,
					layout_direction = .LeftToRight, child_alignment = {y = .Center}}, id)
				{
					number_buffer: [8]u8
					number := fmt.bprintf(number_buffer[:], "%d", index + 1)
					sati.box({width = 52, height = sati.grow(), padding = {right = 14},
						child_alignment = {x = .Right, y = .Center}})
					sati.label(number, {font = mono_font, font_size = 10,
						color = index == zed_active_line ? palette.muted : palette.subtle})
					sati.box({width = sati.grow(), height = sati.grow(), padding = {left = 10},
						child_alignment = {y = .Center}})
					{
						spans_buffer: [64]sati.Text_Span
						spans := zed_code_spans(palette, line, &spans_buffer)
						if len(spans) > 0 {
							sati.rich_text(line, spans, {font = mono_font, font_size = 12, color = palette.text,
								line_height = 19}, sati.child_id(id, "text"))
						}
					}
				}
			}
		}
	}
	if hovered_id != nil || zed_editor_menu.open {
		anchor := hovered_id
		if anchor == nil {anchor = "zed.editor.lines"}
		_ = sati.context_menu(anchor, ZED_EDITOR_MENU[:], &zed_editor_menu, {
			width = 224, color = palette.elevated, corner_radius = 6, padding = 4,
			border = sati.Border{width = 1, color = palette.border},
		})
	}
}

zed_project_panel :: proc(palette: Zed_Palette) {
	hovered_id: sati.ID
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.panel,
		layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "zed.project")
	{
		sati.box({width = sati.grow(), height = ZED_PANEL_HEADER, padding = {left = 10, right = 6},
			layout_direction = .LeftToRight, child_gap = 2, child_alignment = {y = .Center},
			border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.line}}, "zed.project.header")
		{
			sati.label("Project", {font = medium_font, font_size = 12, color = palette.text})
			sati.spacer(width = sati.grow(), height = 1)
			_ = zed_icon_button("\uF0F6", "zed.project.new_file", palette, 22, palette.muted, 11)
			_ = zed_icon_button("\uF07B", "zed.project.new_folder", palette, 22, palette.muted, 11)
			if zed_icon_button("\uF066", "zed.project.collapse", palette, 22, palette.muted, 11) {
				for index in 0 ..< len(zed_expanded) {zed_expanded[index] = false}
				zed_expanded[0] = true
			}
			_ = zed_icon_button("\uF141", "zed.project.more", palette, 22, palette.muted, 12)
		}
		sati.box({width = sati.grow(), padding = {left = 8, right = 8, top = 6, bottom = 5}}, "zed.project.filter")
		{
			sati.box({width = sati.grow(), height = 26, color = palette.editor, corner_radius = 4,
				padding = {left = 7, right = 7}, child_gap = 6, child_alignment = {y = .Center},
				border = sati.Border{width = 1, color = palette.line}}, "zed.project.filter.field")
			{
				zed_glyph("\uF002", palette.subtle, 11)
				sati.label("Filter files", {font_size = 11, color = palette.subtle})
			}
		}
		sati.scroll_pane({width = sati.grow(), height = sati.grow(), bars = true,
			padding = {left = 5, right = 5, bottom = 6}}, "zed.project.scroll")
		{
			sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 0}, "zed.project.list")
			{
				for node, index in ZED_PROJECT {
					if !zed_node_visible(index) {continue}
					id := sati.child_id("zed.project.list", "node", u32(index))
					response := sati.interact(id, {cursor = .Pointer})
					if response.hovered {hovered_id, zed_project_menu_row = id, index}
					if response.activated {
						zed_selected_node = index
						if node.folder {
							zed_expanded[index] = !zed_expanded[index]
						} else if node.file >= 0 {
							zed_open_file(node.file)
						}
					}
					selected := zed_selected_node == index
					background: sati.Color
					switch {
					case selected: background = palette.selected
					case response.hovered: background = palette.hover
					}
					sati.box({width = sati.grow(), height = ZED_ROW_HEIGHT, color = background,
						corner_radius = 3, padding = {left = 4, right = 8},
						layout_direction = .LeftToRight, child_gap = 3, child_alignment = {y = .Center}}, id)
					{
						sati.spacer(width = f32(node.depth * 12 + 2), height = 1)
						if node.folder {
							zed_glyph(zed_expanded[index] ? "\uF078" : "\uF054", palette.subtle, 9)
							zed_glyph(zed_expanded[index] ? "\uF07C" : "\uF07B",
								selected ? palette.accent : palette.muted, 11)
						} else {
							sati.spacer(width = 9, height = 1)
							zed_glyph(zed_file_glyph(node.name), palette.muted, 10)
						}
						sati.label(node.name, {font_size = 11, color = selected ? palette.text : palette.muted})
						sati.spacer(width = sati.grow(), height = 1)
						if len(node.status) > 0 {
							sati.label(node.status, {font = mono_font, font_size = 10,
								color = zed_status_color(palette, node.status)})
						}
					}
				}
			}
		}
		sati.box({width = sati.grow(), height = 28, padding = {left = 9, right = 8},
			layout_direction = .LeftToRight, child_gap = 6, child_alignment = {y = .Center},
			border = sati.Border{width = sati.Border_Width{top = 1}, color = palette.line}}, "zed.project.outline")
		{
			zed_glyph("\uF054", palette.subtle, 9)
			sati.label("Outline", {font_size = 10, color = palette.muted})
			sati.spacer(width = sati.grow(), height = 1)
			sati.label("0", {font = mono_font, font_size = 9, color = palette.subtle})
		}
	}
	if hovered_id != nil || zed_project_menu.open {
		anchor := hovered_id
		if anchor == nil {anchor = "zed.project.list"}
		action := sati.context_menu(anchor, ZED_PROJECT_MENU[:], &zed_project_menu, {
			width = 216, color = palette.elevated, corner_radius = 6, padding = 4,
			border = sati.Border{width = 1, color = palette.border},
		})
		if action == 0 {
			node := ZED_PROJECT[zed_project_menu_row]
			if node.file >= 0 {zed_open_file(node.file)}
		}
	}
}

zed_terminal_panel :: proc(palette: Zed_Palette) {
	sati.box({width = sati.grow(), height = sati.grow(), color = palette.terminal,
		layout_direction = .TopToBottom, clip = {horizontal = true, vertical = true}}, "zed.terminal")
	{
		sati.box({width = sati.grow(), height = ZED_TAB_HEIGHT, color = palette.panel,
			layout_direction = .LeftToRight, child_alignment = {y = .Center}, padding = {left = 4, right = 4},
			border = sati.Border{width = sati.Border_Width{bottom = 1}, color = palette.line}}, "zed.terminal.tabs")
		{
			for label, index in ([2]string{"Terminal", "Tasks"}) {
				id := sati.child_id("zed.terminal.tabs", "tab", u32(index))
				response := sati.interact(id, {cursor = .Pointer})
				active := index == 0
				background: sati.Color
				switch {
				case active: background = palette.terminal
				case response.hovered: background = palette.hover
				}
				sati.box({width = sati.fit(), height = 30, color = background, corner_radius = {topLeft = 5, topRight = 5},
					padding = {left = 9, right = 10}, layout_direction = .LeftToRight, child_gap = 6,
					child_alignment = {y = .Center}}, id)
				{
					zed_glyph(index == 0 ? "\uF120" : "\uF0AE", active ? palette.muted : palette.subtle, 10)
					sati.label(label, {font_size = 11, color = active ? palette.text : palette.muted})
				}
			}
			sati.spacer(width = sati.grow(), height = 1)
			_ = zed_icon_button("\uF067", "zed.terminal.new", palette, 22, palette.muted, 11)
			_ = zed_icon_button("\uF0DB", "zed.terminal.split", palette, 22, palette.muted, 11)
			_ = zed_icon_button("\uF2ED", "zed.terminal.trash", palette, 22, palette.muted, 11)
			_ = zed_icon_button("\uF00D", "zed.terminal.close", palette, 22, palette.muted, 11)
		}
		response := sati.interact("zed.terminal.content", {cursor = .Text})
		sati.box({width = sati.grow(), height = sati.grow(), color = palette.terminal,
			padding = {left = 14, right = 14, top = 8, bottom = 10},
			layout_direction = .TopToBottom, child_gap = 2}, "zed.terminal.content")
		{
			for line in ZED_TERMINAL_LINES {
				color: sati.RGBA
				switch line.kind {
				case .Prompt: color = palette.green
				case .Command: color = palette.terminal_bright
				case .Output: color = palette.terminal_text
				case .Success: color = palette.green
				case .Error: color = palette.red
				case .Muted: color = palette.terminal_dim
				}
				sati.box({width = sati.grow(), layout_direction = .TopToBottom})
				sati.label(line.text, {font = mono_font, font_size = 11, color = color, line_height = 16})
			}
		}
		if response.hovered || zed_terminal_menu.open {
			_ = sati.context_menu("zed.terminal.content", ZED_TERMINAL_MENU[:], &zed_terminal_menu, {
				width = 224, color = palette.elevated, corner_radius = 6, padding = 4,
				border = sati.Border{width = 1, color = palette.border},
			})
		}
	}
}

zed_status_bar :: proc(palette: Zed_Palette) {
	hovered: sati.ID
	hovered_valid := false
	sati.box({width = sati.grow(), height = ZED_STATUS_HEIGHT, color = palette.status,
		layout_direction = .LeftToRight, child_gap = 2, child_alignment = {y = .Center},
		padding = {left = 8, right = 8}}, "zed.status")
	{
		_ = zed_status_item("\uF0DB", "zed.status.sidebar", palette, 10)
		if zed_status_item(" main", "zed.status.branch", palette, 10) {
			hovered = "zed.status.branch"
			hovered_valid = true
		}
		_ = zed_status_item("↑ 1  ↓ 0", "zed.status.sync", palette, 10)
		_ = zed_status_item("⊘ 0  △ 0", "zed.status.diagnostics", palette, 10)
		sati.spacer(width = sati.grow(), height = 1)
		_ = zed_status_item("Ln 24, Col 18", "zed.status.position", palette, 10)
		_ = zed_status_item("Spaces: 4", "zed.status.indent", palette, 10)
		_ = zed_status_item("UTF-8", "zed.status.encoding", palette, 10)
		_ = zed_status_item("Odin", "zed.status.language", palette, 10)
		_ = zed_status_item("0 problems", "zed.status.problems", palette, 10)
		_ = zed_status_item("\uF0F3", "zed.status.bell", palette, 10)
	}
	if hovered_valid || zed_status_menu.open {
		anchor := hovered
		if anchor == nil {anchor = "zed.status"}
		_ = sati.context_menu(anchor, ZED_STATUS_MENU[:], &zed_status_menu, {
			width = 200, color = palette.elevated, corner_radius = 6, padding = 4,
			border = sati.Border{width = 1, color = palette.border},
		})
	}
}

zed_status_item :: proc(label: string, id: sati.ID, palette: Zed_Palette, font_size: u16) -> bool {
	response := sati.interact(id, {cursor = .Pointer})
	background: sati.Color
	if response.hovered {background = palette.hover}
	sati.box({width = sati.fit(), height = 20, color = background, corner_radius = 3,
		padding = {left = 6, right = 6}, child_alignment = {x = .Center, y = .Center}}, id)
	sati.label(label, {font = mono_font, font_size = font_size, color = palette.muted})
	return response.hovered
}
