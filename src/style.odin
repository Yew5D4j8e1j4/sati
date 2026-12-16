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
		color_background         = {0.02121901, 0.02121901, 0.02121901, 1},
		color_recessed           = {0.01228649, 0.01444384, 0.01520851, 1},
		color_input              = {0.01520851, 0.01520851, 0.01444384, 1},
		color_sidebar            = {0.01764195, 0.01764195, 0.01764195, 1},
		color_header             = {0.02518686, 0.02415763, 0.02217388, 1},
		color_menu               = {0.02955683, 0.02732089, 0.02415763, 1},
		color_surface            = {0.03189603, 0.02955683, 0.02842604, 1},
		color_hovered            = {0.05126946, 0.0451862, 0.03688945, 1},
		color_pressed            = {0.01520851, 0.01370208, 0.01228649, 1},
		color_line               = {0.05951124, 0.05126946, 0.0409152, 1},
		color_border             = {0.08021982, 0.06662594, 0.05951124, 1},
		color_border_hovered     = {0.16513219, 0.13286832, 0.09530747, 1},
		color_menu_border        = {0.13286832, 0.1070231, 0.08865559, 1},
		color_text               = {0.83076988, 0.70837578, 0.44520119, 1},
		color_text_bright        = {0.96468625, 0.8796224, 0.57112483, 1},
		color_text_secondary     = {0.50888132, 0.42326767, 0.29177065, 1},
		color_text_muted         = {0.39157248, 0.31854678, 0.23074005, 1},
		color_text_subtle        = {0.28744084, 0.22696587, 0.1746474, 1},
		color_text_disabled      = {0.16513219, 0.14126329, 0.11193243, 1},
		color_accent             = {0.39675523, 0.4677838, 0.13013648, 1},
		color_primary            = {0.05951124, 0.0703601, 0.03560131, 1},
		color_primary_hovered    = {0.08650046, 0.1070231, 0.0451862, 1},
		color_primary_pressed    = {0.03310477, 0.04231141, 0.02028856, 1},
		color_accent_border      = {0.13843162, 0.1714411, 0.06480327, 1},
		color_accent_text        = {0.7156935, 0.76815115, 0.43415364, 1},
		color_selected           = {0.075, 0.068, 0.060, 1},
		color_selected_border    = {0.145, 0.125, 0.105, 1},
		color_selection_inactive = {0.03954624, 0.03688945, 0.03189603, 1},
		color_focus_border       = {0.22696587, 0.37626212, 0.31398871, 1},
		color_text_selection     = {0.05448028, 0.10461648, 0.09084171, 1},
		color_danger             = {0.73791041, 0.3277781, 0.27467731, 1},
		color_danger_border      = {0.38132601, 0.10946171, 0.08228271, 1},
		color_danger_fill        = {0.04231141, 0.02315337, 0.02028856, 1},
		color_danger_hovered     = {0.0703601, 0.02955683, 0.02518686, 1},
		color_danger_pressed     = {0.02955683, 0.01520851, 0.01370208, 1},
		color_folder             = {0.68668531, 0.38132601, 0.09530747, 1},
		color_scroll_thumb       = {0.09989873, 0.08650046, 0.0703601, 1},
		color_success            = {0.47932018, 0.496933, 0.01938236, 1},
		color_success_fill       = {0.03189603, 0.04231141, 0.01680738, 1},
		color_warning            = {0.95597335, 0.50888132, 0.02842604, 1},
		color_warning_fill       = {0.04666509, 0.03433981, 0.01520851, 1},
		color_info               = {0.22696587, 0.37626212, 0.31398871, 1},
		color_info_fill          = {0.01938236, 0.03310477, 0.03189603, 1},
	},
	light = {
		color_background         = {0.96468625, 0.8796224, 0.57112483, 1},
		color_recessed           = {0.7156935, 0.61049557, 0.39675523, 1},
		color_input              = {0.82278575, 0.7156935, 0.4735315, 1},
		color_sidebar            = {0.87136712, 0.76815115, 0.51491767, 1},
		color_header             = {0.79910274, 0.70110189, 0.51491767, 1},
		color_menu               = {0.91309865, 0.80695226, 0.55834039, 1},
		color_surface            = {0.86315721, 0.75294222, 0.4735315, 1},
		color_hovered            = {0.78353779, 0.67954247, 0.4286905, 1},
		color_pressed            = {0.68668531, 0.59061884, 0.3662526, 1},
		color_line               = {0.64447968, 0.54572446, 0.3277781, 1},
		color_border             = {0.44520119, 0.35640014, 0.23839757, 1},
		color_border_hovered     = {0.25818285, 0.19806932, 0.12213877, 1},
		color_menu_border        = {0.3277781, 0.25015828, 0.15592646, 1},
		color_text               = {0.0451862, 0.03954624, 0.03688945, 1},
		color_text_bright        = {0.02121901, 0.02121901, 0.02121901, 1},
		color_text_secondary     = {0.08021982, 0.06662594, 0.05951124, 1},
		color_text_muted         = {0.13286832, 0.1070231, 0.08865559, 1},
		color_text_subtle        = {0.17788842, 0.14126329, 0.08437621, 1},
		color_text_disabled      = {0.23455058, 0.19120168, 0.11697067, 1},
		color_accent             = {0.12213877, 0.15292615, 0.03688945, 1},
		color_primary            = {0.69387176, 0.69387176, 0.41788507, 1},
		color_primary_hovered    = {0.60382734, 0.63075714, 0.34191442, 1},
		color_primary_pressed    = {0.50888132, 0.53947949, 0.25818285, 1},
		color_accent_border      = {0.23455058, 0.26225066, 0.08437621, 1},
		color_accent_text        = {0.04970657, 0.06480327, 0.02315337, 1},
		color_selected           = {0.74540421, 0.75294222, 0.45078578, 1},
		color_selected_border    = {0.28744084, 0.31398871, 0.12213877, 1},
		color_selection_inactive = {0.79910274, 0.7156935, 0.48514994, 1},
		color_focus_border       = {0.02955683, 0.14702727, 0.11697067, 1},
		color_text_selection     = {0.47932018, 0.63075714, 0.50888132, 1},
		color_danger             = {0.26225066, 0.04817182, 0.03433981, 1},
		color_danger_border      = {0.36130678, 0.10946171, 0.08021982, 1},
		color_danger_fill        = {0.89626935, 0.70110189, 0.63075714, 1},
		color_danger_hovered     = {0.83879901, 0.59061884, 0.50288646, 1},
		color_danger_pressed     = {0.7605245, 0.49102085, 0.40197778, 1},
		color_folder             = {0.29613827, 0.14126329, 0.02028856, 1},
		color_scroll_thumb       = {0.40197778, 0.32314321, 0.20507874, 1},
		color_success            = {0.19, 0.17, 0.004, 1},
		color_success_fill       = {0.8, 0.8, 0.45, 1},
		color_warning            = {0.46, 0.18, 0.007, 1},
		color_warning_fill       = {0.93, 0.78, 0.45, 1},
		color_info               = {0.002, 0.133, 0.19, 1},
		color_info_fill          = {0.6, 0.75, 0.6, 1},
	},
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

get_palette :: proc(ctx: ^Context = nil) -> Theme_Palette {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Sati: cannot get theme", "the context is unavailable", "")
		return {}
	}
	if override, ok := state.palette_override.(Theme_Palette); ok {
		return override
	}
	mode := state.theme_mode
	if mode == .System {
		sys := get_platform_metrics(ctx).system_theme
		mode = sys == .Light ? .Light : .Dark
	}
	return mode == .Light ? state.theme.light : state.theme.dark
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
	request_frame(ctx)
}

get_widget_theme :: proc(ctx: ^Context = nil) -> Widget_Theme {
	state := get_context_state(ctx)
	if state == nil {return {}}
	return state.widget_theme
}

resolve_widget_style :: proc(kind: Widget_Kind, ctx: ^Context = nil) -> Resolved_Widget_Style {
	out := Resolved_Widget_Style{
		corner_radius  = 0,
		border_enabled = true,
		border_width   = 1,
	}
	state := get_context_state(ctx)
	if state == nil {return out}
	g := state.widget_theme.global
	w := state.widget_theme.widgets[kind]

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
}
