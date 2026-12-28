package sati

Theme_Mode :: enum {
	Dark,
	Light,
	System,
	Unchanged,
}

Theme_Palette :: struct {
	color_background        : RGBA,
	color_recessed          : RGBA,
	color_input             : RGBA,
	color_sidebar           : RGBA,
	color_header            : RGBA,
	color_menu              : RGBA,
	color_surface           : RGBA,
	color_hovered           : RGBA,
	color_pressed           : RGBA,
	color_line              : RGBA,
	color_border            : RGBA,
	color_border_hovered    : RGBA,
	color_menu_border       : RGBA,
	color_text              : RGBA,
	color_text_bright       : RGBA,
	color_text_secondary    : RGBA,
	color_text_muted        : RGBA,
	color_text_subtle       : RGBA,
	color_text_disabled     : RGBA,
	color_accent            : RGBA,
	color_primary           : RGBA,
	color_primary_hovered   : RGBA,
	color_primary_pressed   : RGBA,
	color_accent_border     : RGBA,
	color_accent_text       : RGBA,
	color_selected          : RGBA,
	color_selected_border   : RGBA,
	color_selection_inactive: RGBA,
	color_focus_border      : RGBA,
	color_text_selection    : RGBA,
	color_danger            : RGBA,
	color_danger_border     : RGBA,
	color_danger_fill       : RGBA,
	color_danger_hovered    : RGBA,
	color_danger_pressed    : RGBA,
	color_folder            : RGBA,
	color_scroll_thumb      : RGBA,
	color_success           : RGBA,
	color_success_fill      : RGBA,
	color_warning           : RGBA,
	color_warning_fill      : RGBA,
	color_info              : RGBA,
	color_info_fill         : RGBA,
}

Theme :: struct {
	name: string,
	dark, light: Theme_Palette,
}

GRUVBOX :: Theme{
	name = "Gruvbox",
	dark = {
		color_background         = {0.156863, 0.156863, 0.156863, 1},
		color_recessed           = {0.113725, 0.125490, 0.129412, 1},
		color_input              = {0.129412, 0.129412, 0.125490, 1},
		color_sidebar            = {0.141176, 0.141176, 0.141176, 1},
		color_header             = {0.172549, 0.168627, 0.160784, 1},
		color_menu               = {0.188235, 0.180392, 0.168627, 1},
		color_surface            = {0.196078, 0.188235, 0.184314, 1},
		color_hovered            = {0.250980, 0.235294, 0.211765, 1},
		color_pressed            = {0.129412, 0.121569, 0.113725, 1},
		color_line               = {0.270588, 0.250980, 0.223529, 1},
		color_border             = {0.313725, 0.286275, 0.270588, 1},
		color_border_hovered     = {0.443137, 0.400000, 0.341176, 1},
		color_menu_border        = {0.400000, 0.360784, 0.329412, 1},
		color_text               = {0.921569, 0.858824, 0.698039, 1},
		color_text_bright        = {0.984314, 0.945098, 0.780392, 1},
		color_text_secondary     = {0.741176, 0.682353, 0.576471, 1},
		color_text_muted         = {0.658824, 0.600000, 0.517647, 1},
		color_text_subtle        = {0.572549, 0.513725, 0.454902, 1},
		color_text_disabled      = {0.443137, 0.411765, 0.368627, 1},
		color_accent             = {0.662745, 0.713725, 0.396078, 1},
		color_primary            = {0.270588, 0.294118, 0.207843, 1},
		color_primary_hovered    = {0.325490, 0.360784, 0.235294, 1},
		color_primary_pressed    = {0.200000, 0.227451, 0.152941, 1},
		color_accent_border      = {0.407843, 0.450980, 0.282353, 1},
		color_accent_text        = {0.862745, 0.890196, 0.690196, 1},
		color_selected           = {0.303532, 0.289190, 0.271700, 1},
		color_selected_border    = {0.416870, 0.388573, 0.357491, 1},
		color_selection_inactive = {0.219608, 0.211765, 0.196078, 1},
		color_focus_border       = {0.513725, 0.647059, 0.596078, 1},
		color_text_selection     = {0.258824, 0.356863, 0.333333, 1},
		color_danger             = {0.874510, 0.607843, 0.560784, 1},
		color_danger_border      = {0.650980, 0.364706, 0.317647, 1},
		color_danger_fill        = {0.227451, 0.164706, 0.152941, 1},
		color_danger_hovered     = {0.294118, 0.188235, 0.172549, 1},
		color_danger_pressed     = {0.188235, 0.129412, 0.121569, 1},
		color_folder             = {0.847059, 0.650980, 0.341176, 1},
		color_scroll_thumb       = {0.349020, 0.325490, 0.294118, 1},
		color_success            = {0.721569, 0.733333, 0.149020, 1},
		color_success_fill       = {0.196078, 0.227451, 0.137255, 1},
		color_warning            = {0.980392, 0.741176, 0.184314, 1},
		color_warning_fill       = {0.239216, 0.203922, 0.129412, 1},
		color_info               = {0.513725, 0.647059, 0.596078, 1},
		color_info_fill          = {0.149020, 0.200000, 0.196078, 1},
	},
	light = {
		color_background         = {0.984314, 0.945098, 0.780392, 1},
		color_recessed           = {0.862745, 0.803922, 0.662745, 1},
		color_input              = {0.917647, 0.862745, 0.717647, 1},
		color_sidebar            = {0.941176, 0.890196, 0.745098, 1},
		color_header             = {0.905882, 0.854902, 0.745098, 1},
		color_menu               = {0.960784, 0.909804, 0.772549, 1},
		color_surface            = {0.937255, 0.882353, 0.717647, 1},
		color_hovered            = {0.898039, 0.843137, 0.686275, 1},
		color_pressed            = {0.847059, 0.792157, 0.639216, 1},
		color_line               = {0.823529, 0.764706, 0.607843, 1},
		color_border             = {0.698039, 0.631373, 0.525490, 1},
		color_border_hovered     = {0.545098, 0.482353, 0.384314, 1},
		color_menu_border        = {0.607843, 0.537255, 0.431373, 1},
		color_text               = {0.235294, 0.219608, 0.211765, 1},
		color_text_bright        = {0.156863, 0.156863, 0.156863, 1},
		color_text_secondary     = {0.313725, 0.286275, 0.270588, 1},
		color_text_muted         = {0.400000, 0.360784, 0.329412, 1},
		color_text_subtle        = {0.458824, 0.411765, 0.321569, 1},
		color_text_disabled      = {0.521569, 0.474510, 0.376471, 1},
		color_accent             = {0.384314, 0.427451, 0.211765, 1},
		color_primary            = {0.850980, 0.850980, 0.678431, 1},
		color_primary_hovered    = {0.800000, 0.815686, 0.619608, 1},
		color_primary_pressed    = {0.741176, 0.760784, 0.545098, 1},
		color_accent_border      = {0.521569, 0.549020, 0.321569, 1},
		color_accent_text        = {0.247059, 0.282353, 0.164706, 1},
		color_selected           = {0.878431, 0.882353, 0.701961, 1},
		color_selected_border    = {0.572549, 0.596078, 0.384314, 1},
		color_selection_inactive = {0.905882, 0.862745, 0.725490, 1},
		color_focus_border       = {0.188235, 0.419608, 0.376471, 1},
		color_text_selection     = {0.721569, 0.815686, 0.741176, 1},
		color_danger             = {0.549020, 0.243137, 0.203922, 1},
		color_danger_border      = {0.635294, 0.364706, 0.313725, 1},
		color_danger_fill        = {0.952941, 0.854902, 0.815686, 1},
		color_danger_hovered     = {0.925490, 0.792157, 0.737255, 1},
		color_danger_pressed     = {0.886275, 0.729412, 0.666667, 1},
		color_folder             = {0.580392, 0.411765, 0.152941, 1},
		color_scroll_thumb       = {0.666667, 0.603922, 0.490196, 1},
		color_success            = {0.473121, 0.449204, 0.050709, 1},
		color_success_fill       = {0.906332, 0.906332, 0.701411, 1},
		color_warning            = {0.708370, 0.461356, 0.078468, 1},
		color_warning_fill       = {0.968577, 0.896244, 0.701411, 1},
		color_info               = {0.025840, 0.400188, 0.473121, 1},
		color_info_fill          = {0.797738, 0.880825, 0.797738, 1},
	},
}

// Clean Google Material / Chrome Light palette (sRGB).
GOOGLE_LIGHT :: Theme_Palette{
	color_background         = {1.000000, 1.000000, 1.000000, 1}, // #ffffff
	color_recessed           = {0.945098, 0.952941, 0.956863, 1}, // #f1f3f4
	color_input              = {1.000000, 1.000000, 1.000000, 1}, // #ffffff
	color_sidebar            = {0.972549, 0.976471, 0.980392, 1}, // #f8f9fa
	color_header             = {0.972549, 0.976471, 0.980392, 1}, // #f8f9fa
	color_menu               = {1.000000, 1.000000, 1.000000, 1}, // #ffffff
	color_surface            = {0.972549, 0.976471, 0.980392, 1}, // #f8f9fa
	color_hovered            = {0.945098, 0.952941, 0.956863, 1}, // #f1f3f4
	color_pressed            = {0.909804, 0.917647, 0.929412, 1}, // #e8eaed
	color_line               = {0.909804, 0.917647, 0.929412, 1}, // #e8eaed
	color_border             = {0.854902, 0.862745, 0.878431, 1}, // #dadce0
	color_border_hovered     = {0.741176, 0.756863, 0.776471, 1}, // #bdc1c6
	color_menu_border        = {0.854902, 0.862745, 0.878431, 1}, // #dadce0
	color_text               = {0.125490, 0.129412, 0.141176, 1}, // #202124
	color_text_bright        = {0.070588, 0.074510, 0.086275, 1}, // #121316
	color_text_secondary     = {0.372549, 0.388235, 0.407843, 1}, // #5f6368
	color_text_muted         = {0.439216, 0.458824, 0.478431, 1}, // #70757a
	color_text_subtle        = {0.501961, 0.525490, 0.545098, 1}, // #80868b
	color_text_disabled      = {0.603922, 0.627451, 0.650980, 1}, // #9aa0a6
	color_accent             = {0.101961, 0.450980, 0.909804, 1}, // #1a73e8
	color_primary            = {0.909804, 0.941176, 0.996078, 1}, // #e8f0fe
	color_primary_hovered    = {0.823529, 0.890196, 0.988235, 1}, // #d2e3fc
	color_primary_pressed    = {0.682353, 0.796078, 0.980392, 1}, // #aecbfa
	color_accent_border      = {0.101961, 0.450980, 0.909804, 1}, // #1a73e8
	color_accent_text        = {0.094118, 0.352941, 0.858824, 1}, // #185adb
	color_selected           = {0.909804, 0.941176, 0.996078, 1}, // #e8f0fe
	color_selected_border    = {0.101961, 0.450980, 0.909804, 1}, // #1a73e8
	color_selection_inactive = {0.945098, 0.952941, 0.956863, 1}, // #f1f3f4
	color_focus_border       = {0.101961, 0.450980, 0.909804, 1}, // #1a73e8
	color_text_selection     = {0.823529, 0.890196, 0.988235, 1}, // #d2e3fc
	color_danger             = {0.850980, 0.188235, 0.145098, 1}, // #d93025
	color_danger_border      = {0.850980, 0.188235, 0.145098, 1}, // #d93025
	color_danger_fill        = {0.988235, 0.909804, 0.901961, 1}, // #fce8e6
	color_danger_hovered     = {0.980392, 0.823529, 0.811765, 1}, // #fad2cf
	color_danger_pressed     = {0.964706, 0.682353, 0.662745, 1}, // #f6aea9
	color_folder             = {0.372549, 0.388235, 0.407843, 1}, // #5f6368
	color_scroll_thumb       = {0.741176, 0.756863, 0.776471, 1}, // #bdc1c6
	color_success            = {0.094118, 0.501961, 0.219608, 1}, // #188038
	color_success_fill       = {0.901961, 0.956863, 0.917647, 1}, // #e6f4ea
	color_warning            = {0.690196, 0.376471, 0.000000, 1}, // #b06000
	color_warning_fill       = {0.996078, 0.968627, 0.878431, 1}, // #fef7e0
	color_info               = {0.101961, 0.450980, 0.909804, 1}, // #1a73e8
	color_info_fill          = {0.909804, 0.941176, 0.996078, 1}, // #e8f0fe
}

DEFAULT_THEME :: Theme{
	name  = "Default",
	dark  = GRUVBOX.dark,
	light = GOOGLE_LIGHT,
}

Theme_Selection :: union {Theme, Theme_Mode}

set_theme :: proc(selection: Theme_Selection, mode: Theme_Mode = .Unchanged, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot set theme", "the context is unavailable", "")
		return
	}
	previous_theme, previous_mode := state.theme, state.theme_mode
	switch value in selection {
	case Theme:
		state.theme = value
	case Theme_Mode:
		if value != .Unchanged {state.theme_mode = value}
	}
	if mode != .Unchanged {state.theme_mode = mode}
	if state.theme != previous_theme || state.theme_mode != previous_mode {request_frame(ctx)}
}

@(private)
get_palette_ptr :: proc(state: ^State) -> ^Theme_Palette {
	if state == nil {return nil}
	if override, ok := &state.palette_override.(Theme_Palette); ok {
		return override
	}
	mode := state.theme_mode
	if mode == .System {
		sys := state.platform.metrics != nil ? state.platform.metrics(state.platform.data).system_theme : state.metrics.system_theme
		mode = sys == .Light ? .Light : .Dark
	}
	return mode == .Light ? &state.theme.light : &state.theme.dark
}

get_palette :: proc(ctx: ^Context = nil) -> Theme_Palette {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot get theme", "the context is unavailable", "")
		return {}
	}
	return get_palette_ptr(state)^
}

Widget_Kind :: enum u8 {
	Button,
	Icon_Button,
	Checkbox,
	Toggle,
	Slider,
	Range_Slider,
	Scrollbar,
	Text_Input,
	Text_Area,
	Search_Input,
	Number_Input,
	Dropdown,
	Picker,
	Context_Menu,
	Popover,
	Modal,
	Dialog,
	Tooltip,
	Tabs,
	Segmented_Control,
	Radio_Group,
	Disclosure,
	Progress,
	Progress_Circle,
	Badge,
	Chip,
	Spinner,
	Toast,
	Banner,
	Card,
	Toolbar,
	Breadcrumb,
	Divider,
	Splitter,
	Virtual_List,
	Table,
	Tree,
}

Widget_Part_Style :: struct {
	width:          Maybe(f32),
	height:         Maybe(f32),
	corner_radius:  Maybe(f32),
	padding:        Maybe(Insets),
	border_enabled: Maybe(bool),
	border_width:   Maybe(f32),
	border_color:   Color,
	bg_color:       Color,
	hovered_color:  Color,
	pressed_color:  Color,
	text_color:     Color,
}

// Per-widget or global visual style overrides. Nil fields inherit from Global or built-in flat defaults.
Widget_Style :: struct {
	corner_radius:  Maybe(f32),
	border_enabled: Maybe(bool),
	border_width:   Maybe(f32),
	border_color:   Color,
	padding:        Maybe(Insets),
	width:          Maybe(f32),
	height:         Maybe(f32),
	font_size:      Maybe(u16),
	bg_color:       Color,
	text_color:     Color,
	thumb:          Widget_Part_Style,
	fill:           Widget_Part_Style,
	item:           Widget_Part_Style,
}

Widget_Theme :: struct {
	global:  Widget_Style,
	widgets: [Widget_Kind]Widget_Style,
}

Resolved_Widget_Part_Style :: struct {
	width:              f32,
	has_width:          bool,
	height:             f32,
	has_height:         bool,
	corner_radius:      f32,
	has_corner_radius:  bool,
	padding:            Insets,
	has_padding:        bool,
	border_enabled:     bool,
	has_border_enabled: bool,
	border_width:       f32,
	has_border_width:   bool,
	border_color:       Color,
	bg_color:           Color,
	hovered_color:      Color,
	pressed_color:      Color,
	text_color:         Color,
}

Resolved_Widget_Style :: struct {
	corner_radius:      f32,
	border_enabled:     bool,
	has_border_enabled: bool,
	border_width:       f32,
	has_border_width:   bool,
	border_color:       Color,
	padding:            Insets,
	has_padding:        bool,
	width:              f32,
	has_width:          bool,
	height:             f32,
	has_height:         bool,
	font_size:          u16,
	has_font_size:      bool,
	bg_color:           Color,
	text_color:         Color,
	thumb:              Resolved_Widget_Part_Style,
	fill:               Resolved_Widget_Part_Style,
	item:               Resolved_Widget_Part_Style,
}

set_widget_theme :: proc(wt: Widget_Theme, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	state.widget_theme = wt
	state.resolved_styles_ready = false
	request_frame(ctx)
}

get_widget_theme :: proc(ctx: ^Context = nil) -> Widget_Theme {
	state := get_context_state(ctx)
	if state == nil {return {}}
	return state.widget_theme
}

@(private)
rebuild_resolved_widget_styles :: proc(state: ^State) {
	g := &state.widget_theme.global
	for kind in Widget_Kind {
		state.resolved_widget_styles[kind] = compute_resolved_widget_style(&state.widget_theme.widgets[kind], g)
	}
	state.resolved_styles_ready = true
}

@(private)
resolve_widget_style_ptr :: proc(kind: Widget_Kind, ctx: ^Context = nil) -> ^Resolved_Widget_Style {
	state := get_context_state(ctx)
	if state == nil {return nil}
	if !state.resolved_styles_ready {
		rebuild_resolved_widget_styles(state)
	}
	return &state.resolved_widget_styles[kind]
}

resolve_widget_style :: proc(kind: Widget_Kind, ctx: ^Context = nil) -> Resolved_Widget_Style {
	if ptr := resolve_widget_style_ptr(kind, ctx); ptr != nil {
		return ptr^
	}
	return {
		corner_radius  = 0,
		border_enabled = true,
		border_width   = 1,
	}
}

@(private)
compute_resolved_widget_style :: proc(w, g: ^Widget_Style) -> Resolved_Widget_Style {
	out := Resolved_Widget_Style{
		corner_radius  = 0,
		border_enabled = true,
		border_width   = 1,
	}

	if v, ok := w.corner_radius.(f32); ok {
		out.corner_radius = max(v, 0)
	} else if gv, gok := g.corner_radius.(f32); gok {
		out.corner_radius = max(gv, 0)
	}

	if v, ok := w.border_enabled.(bool); ok {
		out.border_enabled = v
		out.has_border_enabled = true
	} else if gv, gok := g.border_enabled.(bool); gok {
		out.border_enabled = gv
		out.has_border_enabled = true
	}

	if v, ok := w.border_width.(f32); ok {
		out.border_width = max(v, 0)
		out.has_border_width = true
	} else if gv, gok := g.border_width.(f32); gok {
		out.border_width = max(gv, 0)
		out.has_border_width = true
	}
	if out.border_width <= 0 {
		out.border_enabled = false
	}

	if w.border_color != nil {
		out.border_color = w.border_color
	} else if g.border_color != nil {
		out.border_color = g.border_color
	}

	if v, ok := w.padding.(Insets); ok {
		out.padding = v
		out.has_padding = true
	} else if gv, gok := g.padding.(Insets); gok {
		out.padding = gv
		out.has_padding = true
	}

	if v, ok := w.width.(f32); ok {
		out.width = v
		out.has_width = true
	} else if gv, gok := g.width.(f32); gok {
		out.width = gv
		out.has_width = true
	}

	if v, ok := w.height.(f32); ok {
		out.height = v
		out.has_height = true
	} else if gv, gok := g.height.(f32); gok {
		out.height = gv
		out.has_height = true
	}

	if v, ok := w.font_size.(u16); ok {
		out.font_size = v
		out.has_font_size = true
	} else if gv, gok := g.font_size.(u16); gok {
		out.font_size = gv
		out.has_font_size = true
	}

	if w.bg_color != nil {
		out.bg_color = w.bg_color
	} else if g.bg_color != nil {
		out.bg_color = g.bg_color
	}

	if w.text_color != nil {
		out.text_color = w.text_color
	} else if g.text_color != nil {
		out.text_color = g.text_color
	}

	out.thumb = resolve_widget_part_style(w.thumb, g.thumb)
	out.fill  = resolve_widget_part_style(w.fill, g.fill)
	out.item  = resolve_widget_part_style(w.item, g.item)

	return out
}

@(private)
resolve_widget_part_style :: proc(w, g: Widget_Part_Style) -> Resolved_Widget_Part_Style {
	out := Resolved_Widget_Part_Style{
		border_enabled = false,
		border_width   = 1,
	}
	if v, ok := w.width.(f32); ok {
		out.width = v; out.has_width = true
	} else if gv, gok := g.width.(f32); gok {
		out.width = gv; out.has_width = true
	}
	if v, ok := w.height.(f32); ok {
		out.height = v; out.has_height = true
	} else if gv, gok := g.height.(f32); gok {
		out.height = gv; out.has_height = true
	}
	if v, ok := w.corner_radius.(f32); ok {
		out.corner_radius = max(v, 0); out.has_corner_radius = true
	} else if gv, gok := g.corner_radius.(f32); gok {
		out.corner_radius = max(gv, 0); out.has_corner_radius = true
	}
	if v, ok := w.padding.(Insets); ok {
		out.padding = v; out.has_padding = true
	} else if gv, gok := g.padding.(Insets); gok {
		out.padding = gv; out.has_padding = true
	}
	if v, ok := w.border_enabled.(bool); ok {
		out.border_enabled = v; out.has_border_enabled = true
	} else if gv, gok := g.border_enabled.(bool); gok {
		out.border_enabled = gv; out.has_border_enabled = true
	}
	if v, ok := w.border_width.(f32); ok {
		out.border_width = max(v, 0); out.has_border_width = true
	} else if gv, gok := g.border_width.(f32); gok {
		out.border_width = max(gv, 0); out.has_border_width = true
	}
	if out.border_width <= 0 {out.border_enabled = false}
	out.border_color = w.border_color != nil ? w.border_color : g.border_color
	out.bg_color      = w.bg_color != nil ? w.bg_color : g.bg_color
	out.hovered_color = w.hovered_color != nil ? w.hovered_color : g.hovered_color
	out.pressed_color = w.pressed_color != nil ? w.pressed_color : g.pressed_color
	out.text_color    = w.text_color != nil ? w.text_color : g.text_color
	return out
}

Theme_Scope_Guard :: struct {
	ctx:                 ^Context,
	prev_palette:        Maybe(Theme_Palette),
	prev_widget_theme:   Widget_Theme,
	active:              bool,
}

// Temporarily overrides palette and widget_theme for a subtree without requesting frames.
@(deferred_in_out = theme_scope_end)
theme_scope :: proc(palette: Theme_Palette, widget_theme: Widget_Theme, ctx: ^Context = nil) -> Theme_Scope_Guard {
	state := get_context_state(ctx)
	if state == nil {return {}}
	guard := Theme_Scope_Guard{
		ctx               = ctx,
		prev_palette      = state.palette_override,
		prev_widget_theme = state.widget_theme,
		active            = true,
	}
	state.palette_override = palette
	state.widget_theme = widget_theme
	state.resolved_styles_ready = false
	return guard
}

@(private)
theme_scope_end :: proc(_: Theme_Palette, _: Widget_Theme, _: ^Context, guard: Theme_Scope_Guard) {
	end_theme_scope(guard)
}

end_theme_scope :: proc(guard: Theme_Scope_Guard) {
	if !guard.active {return}
	state := get_context_state(guard.ctx)
	if state == nil {return}
	state.palette_override = guard.prev_palette
	state.widget_theme = guard.prev_widget_theme
	state.resolved_styles_ready = false
}
