package sati

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"

// ----------------------------------------------------------------------------
// Search Input (composed on text_input + SDF cross)
// ----------------------------------------------------------------------------

Search_Input_Config :: struct {
	using input: Text_Input_Config,
	show_clear:  bool,
}

DEFAULT_SEARCH_INPUT :: Search_Input_Config{
	input = {
		box = {
			width   = {mode = .Fixed, value = 220},
			height  = {mode = .Fixed, value = 30},
			padding = {left = 8, right = 4, top = 5, bottom = 5},
		},
		font_size   = 13,
		placeholder = "Search...",
	},
	show_clear = true,
}

Search_Input_Result :: struct {
	using text: Text_Input_Result,
	cleared:    bool,
}

search_input :: proc(
	buffer: ^[dynamic]u8,
	config: Search_Input_Config = DEFAULT_SEARCH_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Search_Input_Result {
	if buffer == nil {return {}}
	if buffer.allocator.procedure == nil {buffer.allocator = context.allocator}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}

	palette := get_palette(ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		padding          = {right = 4},
		color            = config.disabled ? Color(palette.color_sidebar) : (config.color != nil ? config.color : Color(palette.color_input)),
		corner_radius    = config.corner_radius,
		shadow           = config.shadow,
		floating         = config.floating,
		pointer_blocker  = config.pointer_blocker,
	}
	if !open_box(outer_cfg, id, ctx) {return {}}
	defer close_box(ctx)
	outer_idx := state.layout.open
	outer_id := Element_ID{state.layout.building.elements[outer_idx].id}

	cleared := false
	clear_key := Scoped_Element_Key{parent = outer_id, key = {name = "clear"}}
	clear_resp := get_response(clear_key, ctx)
	input_id := resolve_element_id(state, Scoped_Element_Key{parent = outer_id, key = {name = "input"}})

	can_clear := config.show_clear && !config.disabled && !config.read_only
	if can_clear && len(buffer^) > 0 {
		esc_clear := input_id.id != 0 && key_pressed(.Escape, input_id, ctx = ctx)
		if clear_resp.pressed || esc_clear {
			clear(buffer)
			cleared = true
			if input_id.id != 0 {set_focus(input_id, visible = true, ctx = ctx)}
			request_frame(ctx)
		}
	}

	transparent_border := [1]Border{{width = insets(0), color = RGBA{}}}
	inner_cfg := config.input
	inner_cfg.box = {
		width   = grow(),
		height  = grow(),
		padding = config.padding,
		color   = RGBA{},
		border  = transparent_border[:],
	}
	inner_res := text_input(buffer, inner_cfg, "input", ctx)
	if cleared {inner_res.changed = true}

	if can_clear && len(buffer^) > 0 {
		if open_box({width = fixed(20), height = fixed(20)}, "clear", ctx) {
			cid := get_element_id({}, ctx)
			cresp := interact(cid, {pointer_only = true, keep_focus = true}, ctx)
			if cresp.hovered {set_cursor(.Pointer, ctx)}
			ccolor := cresp.hovered ? palette.color_text_bright : palette.color_text_secondary
			draw_cross(ccolor, 1.5, ctx)
			close_box(ctx)
		}
	}

	border_color := control_border_color(palette, config.colors, config.disabled, {
		focused = inner_res.focused,
		hovered = inner_res.response.hovered || clear_resp.hovered,
		held    = inner_res.response.held || clear_resp.held,
	})
	if len(config.box.border) != 0 {
		if cloned, err := slice.clone(config.box.border, scratch_allocator(&state.scratch)); err == nil {
			state.layout.building.elements[outer_idx].borders = cloned
		}
	} else {
		outer_border := [1]Border{{width = insets(1), color = border_color}}
		if cloned, err := slice.clone(outer_border[:], scratch_allocator(&state.scratch)); err == nil {
			state.layout.building.elements[outer_idx].borders = cloned
		}
	}

	return {text = inner_res, cleared = cleared}
}

// ----------------------------------------------------------------------------
// Number Input (composed on text_input + SDF chevron steppers)
// ----------------------------------------------------------------------------

Number_Input_State :: struct {
	draft:      [dynamic]u8,
	synced:     bool,
	last_value: f64,
}

Number_Input_Config :: struct {
	using box:     Box_Config,
	min_value:     Maybe(f64),
	max_value:     Maybe(f64),
	step:          f64,
	precision:     int,
	integer:       bool,
	show_steppers: bool,
	read_only:     bool,
	disabled:      bool,
	font:          Font,
	font_size:     u16,
}

DEFAULT_NUMBER_INPUT :: Number_Input_Config{
	box = {
		width   = {mode = .Fixed, value = 140},
		height  = {mode = .Fixed, value = 30},
		padding = {left = 8, right = 4, top = 5, bottom = 5},
	},
	step          = 1,
	precision     = 2,
	show_steppers = true,
	font_size     = 13,
}

Number_Input_Result :: struct {
	changed:       bool,
	draft_changed: bool,
	submitted:     bool,
	invalid:       bool,
	focused:       bool,
}

@(private)
Number_View_State :: struct {
	invalid: bool,
}

@(private)
number_clamp_bounds :: proc(val: f64, cfg: Number_Input_Config) -> f64 {
	out := val
	if cfg.integer {out = math.round(out)}
	if lo, has_lo := cfg.min_value.(f64); has_lo {out = max(out, lo)}
	if hi, has_hi := cfg.max_value.(f64); has_hi {out = min(out, hi)}
	return out
}

@(private)
number_format_into :: proc(dst: ^[dynamic]u8, val: f64, cfg: Number_Input_Config) {
	if dst.allocator.procedure == nil {dst.allocator = context.allocator}
	clear(dst)
	text: string
	if cfg.integer {
		text = fmt.tprintf("%d", i64(math.round(val)))
	} else {
		prec := clamp(cfg.precision > 0 ? cfg.precision : 2, 0, 8)
		text = fmt.tprintf("%.*f", prec, val)
		if strings.contains(text, ".") {
			for len(text) > 0 && text[len(text) - 1] == '0' {
				text = text[:len(text) - 1]
			}
			if len(text) > 0 && text[len(text) - 1] == '.' {
				text = text[:len(text) - 1]
			}
		}
		if text == "-0" {text = "0"}
	}
	append(dst, ..transmute([]u8)text)
}

@(private)
number_parse_draft :: proc(text: string, cfg: Number_Input_Config) -> (val: f64, ok: bool) {
	trimmed := strings.trim_space(text)
	if trimmed == "" {return 0, false}
	if cfg.integer {
		iv, iok := strconv.parse_i64(trimmed)
		if !iok {return 0, false}
		val = f64(iv)
	} else {
		fv, fok := strconv.parse_f64(trimmed)
		if !fok || math.is_nan(fv) || math.is_inf(fv) {return 0, false}
		val = fv
	}
	if lo, has_lo := cfg.min_value.(f64); has_lo && val < lo {return val, false}
	if hi, has_hi := cfg.max_value.(f64); has_hi && val > hi {return val, false}
	return val, true
}

number_input :: proc(
	value: ^f64,
	edit_state: ^Number_Input_State,
	config: Number_Input_Config = DEFAULT_NUMBER_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Number_Input_Result {
	if value == nil || edit_state == nil {return {}}
	if edit_state.draft.allocator.procedure == nil {edit_state.draft.allocator = context.allocator}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return {}}

	palette := get_palette(ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		padding          = len(config.box.border) == 0 ? insets(1) : Insets{},
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		color            = config.disabled ? Color(palette.color_sidebar) : (config.color != nil ? config.color : Color(palette.color_input)),
		corner_radius    = config.corner_radius,
		shadow           = config.shadow,
		floating         = config.floating,
		pointer_blocker  = config.pointer_blocker,
	}
	if !open_box(outer_cfg, id, ctx) {return {}}
	defer close_box(ctx)
	outer_idx := state.layout.open
	outer_id := Element_ID{state.layout.building.elements[outer_idx].id}

	view, _ := element_state(Number_View_State, outer_id, ctx)
	is_invalid := view != nil && view.invalid

	if !edit_state.synced || (value^ != edit_state.last_value && !is_invalid) {
		clamped := number_clamp_bounds(value^, config)
		value^ = clamped
		edit_state.last_value = clamped
		edit_state.synced = true
		number_format_into(&edit_state.draft, clamped, config)
		is_invalid = false
	}

	input_id := resolve_element_id(state, Scoped_Element_Key{parent = outer_id, key = {name = "input"}})
	steppers_id := resolve_element_id(state, Scoped_Element_Key{parent = outer_id, key = {name = "steppers"}})
	up_resp := steppers_id.id != 0 ? get_response(Scoped_Element_Key{parent = steppers_id, key = {name = "step_up"}}, ctx) : Response{}
	down_resp := steppers_id.id != 0 ? get_response(Scoped_Element_Key{parent = steppers_id, key = {name = "step_down"}}, ctx) : Response{}

	changed := false
	draft_changed := false
	step_dir := 0
	if !config.disabled && !config.read_only {
		if up_resp.activated || (input_id.id != 0 && key_pressed(.Up, input_id, ctx = ctx)) {
			step_dir += 1
		}
		if down_resp.activated || (input_id.id != 0 && key_pressed(.Down, input_id, ctx = ctx)) {
			step_dir -= 1
		}
	}
	if step_dir != 0 {
		step_amt := config.step > 0 ? config.step : 1
		next := number_clamp_bounds(value^ + f64(step_dir) * step_amt, config)
		if next != value^ || is_invalid {
			value^ = next
			edit_state.last_value = next
			number_format_into(&edit_state.draft, next, config)
			is_invalid = false
			changed = true
			draft_changed = true
			request_frame(ctx)
		}
	}

	if !config.disabled && !config.read_only && input_id.id != 0 && key_pressed(.Escape, input_id, ctx = ctx) {
		number_format_into(&edit_state.draft, value^, config)
		is_invalid = false
		draft_changed = true
		request_frame(ctx)
	}

	transparent_border := [1]Border{{width = insets(0), color = RGBA{}}}
	pad := config.padding
	if pad == {} {
		pad = len(config.box.border) == 0 ? Insets{left = 7, right = 4, top = 4, bottom = 4} : Insets{left = 8, right = 4, top = 5, bottom = 5}
	}
	inner_cfg := DEFAULT_TEXT_INPUT
	inner_cfg.box = {
		width   = grow(),
		height  = grow(),
		padding = pad,
		color   = RGBA{},
		border  = transparent_border[:],
	}
	inner_cfg.font = config.font
	inner_cfg.font_size = config.font_size > 0 ? config.font_size : 13
	inner_cfg.read_only = config.read_only
	inner_cfg.disabled = config.disabled

	inner_res := text_input(&edit_state.draft, inner_cfg, "input", ctx)
	if inner_res.changed {
		draft_changed = true
		if parsed, ok := number_parse_draft(string(edit_state.draft[:]), config); ok {
			is_invalid = false
			if parsed != value^ {
				value^ = parsed
				edit_state.last_value = parsed
				changed = true
			}
		} else {
			is_invalid = true
		}
	}
	if inner_res.lost_focus && is_invalid {
		number_format_into(&edit_state.draft, value^, config)
		is_invalid = false
	}

	if view != nil {view.invalid = is_invalid}

	if config.show_steppers && !config.disabled && !config.read_only {
		step_btn :: proc(state: ^State, id_name: string, dir: Shape_Direction, palette: Theme_Palette, ctx: ^Context) {
			if open_box({
				width  = grow(),
				height = grow(),
				border = {{width = {left = 1}, color = palette.color_line}},
			}, id_name, ctx) {
				sid := get_element_id({}, ctx)
				sresp := interact(sid, {pointer_only = true, keep_focus = true}, ctx)
				if sresp.hovered {set_cursor(.Pointer, ctx)}
				elem := &state.layout.building.elements[state.layout.open]
				if sresp.held {elem.color = palette.color_pressed} else if sresp.hovered {elem.color = palette.color_hovered}
				draw_chevron(dir, sresp.hovered ? palette.color_text_bright : palette.color_text_secondary, 1.4, ctx)
				close_box(ctx)
			}
		}
		if open_box({width = fixed(20), height = grow(), layout_direction = .TopToBottom}, "steppers", ctx) {
			step_btn(state, "step_up", .Up, palette, ctx)
			step_btn(state, "step_down", .Down, palette, ctx)
			close_box(ctx)
		}
	}

	border_color := control_border_color(palette, {}, config.disabled, {
		focused = inner_res.focused,
		hovered = inner_res.response.hovered,
		held    = inner_res.response.held,
	})
	if is_invalid && !config.disabled {
		border_color = palette.color_danger_border
	}
	if len(config.box.border) != 0 {
		if cloned, err := slice.clone(config.box.border, scratch_allocator(&state.scratch)); err == nil {
			state.layout.building.elements[outer_idx].borders = cloned
		}
	} else {
		outer_border := [1]Border{{width = insets(1), color = border_color}}
		if cloned, err := slice.clone(outer_border[:], scratch_allocator(&state.scratch)); err == nil {
			state.layout.building.elements[outer_idx].borders = cloned
		}
	}

	return {
		changed       = changed,
		draft_changed = draft_changed,
		submitted     = inner_res.submitted,
		invalid       = is_invalid,
		focused       = inner_res.focused,
	}
}

// ----------------------------------------------------------------------------
// Splitter (anchored overshoot-safe drag divider)
// ----------------------------------------------------------------------------

Splitter_Axis :: enum u8 {
	Horizontal, // Vertical bar dividing left/right panes (.Resize_Horizontal cursor)
	Vertical,   // Horizontal bar dividing top/bottom panes (.Resize_Vertical cursor)
}

Splitter_Config :: struct {
	thickness:     f32,
	step:          f32,
	color:         Color,
	color_hovered: Color,
	color_pressed: Color,
	disabled:      bool,
}

DEFAULT_SPLITTER :: Splitter_Config{
	thickness = 6,
	step      = 16,
}

splitter :: proc(
	value: ^f32,
	axis: Splitter_Axis,
	min_value, max_value: f32,
	config: Splitter_Config = DEFAULT_SPLITTER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if value == nil || !(max_value >= min_value) {return false}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return false}
	defer close_element(state)

	response := interact(element, {disabled = config.disabled}, ctx)
	thick := config.thickness > 0 ? config.thickness : 6
	cfg := Box_Config{
		width  = axis == .Horizontal ? fixed(thick) : grow(),
		height = axis == .Horizontal ? grow() : fixed(thick),
	}
	if !configure_open_element(state, cfg) {return false}

	palette := get_palette(ctx)
	changed := false
	axis_idx := axis == .Horizontal ? 0 : 1

	if !config.disabled && (response.pressed || response.dragging) {
		current := clamp(value^, min_value, max_value)
		anchor := get_capture_anchor(element, ctx)
		if response.pressed {
			set_capture_anchor({current, response.press_origin[axis_idx]}, element, ctx)
			anchor = {current, response.press_origin[axis_idx]}
		}
		next := clamp(anchor.x + (response.pointer_position[axis_idx] - anchor.y), min_value, max_value)
		if next != value^ {
			value^ = next
			changed = true
			request_frame(ctx)
		}
	}

	if !config.disabled {
		step := config.step > 0 ? config.step : 16
		delta := f32(0)
		if axis == .Horizontal {
			if key_pressed(.Left, element, ctx = ctx) {delta = -step} else if key_pressed(.Right, element, ctx = ctx) {delta = step}
		} else {
			if key_pressed(.Up, element, ctx = ctx) {delta = -step} else if key_pressed(.Down, element, ctx = ctx) {delta = step}
		}
		if delta != 0 {
			next := clamp(value^ + delta, min_value, max_value)
			if next != value^ {
				value^ = next
				changed = true
				request_frame(ctx)
			}
		}
	}

	if config.disabled {
		if response.hovered {set_cursor(.Not_Allowed, ctx)}
	} else if response.hovered || response.captured || response.dragging {
		set_cursor(axis == .Horizontal ? .Resize_Horizontal : .Resize_Vertical, ctx)
	}

	line_color := config.color != nil ? config.color : Color(palette.color_border)
	if !config.disabled {
		if response.held || response.dragging {
			line_color = config.color_pressed != nil ? config.color_pressed : Color(palette.color_accent)
		} else if response.hovered || response.focused {
			line_color = config.color_hovered != nil ? config.color_hovered : Color(palette.color_border_hovered)
		}
	}
	if axis == .Horizontal {
		draw_line({0.5, 0}, {0.5, 1}, line_color, 1, false, .Normalized, ctx)
	} else {
		draw_line({0, 0.5}, {1, 0.5}, line_color, 1, false, .Normalized, ctx)
	}
	return changed
}

// ----------------------------------------------------------------------------
// Dropdown (composed on popover + virtual_list + SDF chevron)
// ----------------------------------------------------------------------------

Dropdown_Config :: struct {
	using box:       Box_Config,
	placeholder:     string,
	max_list_height: f32,
	row_height:      f32,
	disabled:        bool,
}

DEFAULT_DROPDOWN :: Dropdown_Config{
	box = {
		width   = {mode = .Fixed, value = 200},
		height  = {mode = .Fixed, value = 30},
		padding = {left = 8, right = 8},
	},
	placeholder     = "Select...",
	max_list_height = 200,
	row_height      = 26,
}

@(private)
Dropdown_State :: struct {
	open:        bool,
	highlighted: int,
	just_opened: bool,
}

dropdown :: proc(
	selected: ^int,
	options: []string,
	config: Dropdown_Config = DEFAULT_DROPDOWN,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	palette := get_palette(ctx)
	outer_cfg := Box_Config{
		sizing           = config.sizing,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	}
	if !open_box(outer_cfg, id, ctx) {return false}
	defer close_box(ctx)
	dd_id := get_element_id({}, ctx)
	dd, _ := element_state(Dropdown_State, dd_id, ctx)

	changed := false
	trig_id: Element_ID
	if open_box({
		width            = grow(),
		height           = grow(),
		padding          = config.padding,
		layout_direction = .LeftToRight,
		alignment        = {x = .Space_Between, y = .Center},
		child_gap        = 8,
	}, "trigger", ctx) {
		trig_id = get_element_id({}, ctx)
		resp := interact(trig_id, {disabled = config.disabled}, ctx)
		if resp.hovered {set_cursor(config.disabled ? .Not_Allowed : .Pointer, ctx)}
		if !config.disabled && dd != nil {
			if resp.activated || (resp.focused && (key_pressed(.Down, trig_id, ctx = ctx) || key_pressed(.Up, trig_id, ctx = ctx))) {
				if !dd.open {
					dd.open = true
					dd.highlighted = selected^ >= 0 && selected^ < len(options) ? selected^ : (len(options) > 0 ? 0 : -1)
					dd.just_opened = true
				} else {
					dd.open = false
				}
				request_frame(ctx)
			}
		}

		trig_elem := &state.layout.building.elements[state.layout.open]
		fill, border_col, _ := button_colors(palette, config.disabled, resp.hovered, resp.held)
		trig_elem.color = fill
		b := [1]Border{{width = insets(1), color = resp.focused ? palette.color_focus_border : border_col}}
		if cloned, err := slice.clone(b[:], scratch_allocator(&state.scratch)); err == nil {
			trig_elem.borders = cloned
		}

		has_sel := selected^ >= 0 && selected^ < len(options)
		label := has_sel ? options[selected^] : config.placeholder
		label_color := config.disabled ? palette.color_text_disabled : (has_sel ? palette.color_text : palette.color_text_secondary)
		text(label, {font_size = 12, color = label_color}, ctx)

		if open_box({width = fixed(14), height = fixed(14)}, nil, ctx) {
			is_open := dd != nil && dd.open
			draw_chevron(is_open ? .Up : .Down, palette.color_text_secondary, 1.5, ctx)
			close_box(ctx)
		}
		close_box(ctx)
	}

	if dd != nil && dd.open && !config.disabled && trig_id.id != 0 {
		trig_b, has_tb := previous_bounds(trig_id, ctx)
		pop_w := has_tb ? max(trig_b.width, 120) : (config.width.mode == .Fixed && config.width.value > 0 ? config.width.value : 200)
		row_h := config.row_height > 0 ? config.row_height : 26
		max_h := config.max_list_height > 0 ? config.max_list_height : 200
		list_h := clamp(f32(max(len(options), 1)) * row_h + 2, row_h + 2, max_h)

		pop_cfg := DEFAULT_POPOVER
		pop_cfg.width = fixed(pop_w)
		pop_cfg.padding = {}
		pop_cfg.child_gap = 0
		if handle := open_popover(&dd.open, trig_id, pop_cfg, "popup", ctx); handle.opened {
			defer close_popover(handle, ctx)
			list_cfg := DEFAULT_VIRTUAL_LIST
			list_cfg.width = grow()
			list_cfg.height = fixed(list_h)
			list_cfg.row_height = row_h
			list_cfg.scroll_bar_config.auto_hide = true
			list: Virtual_List_Scope
			{
				vres := virtual_list(&list, len(options), &dd.highlighted, list_cfg, "list", ctx)
				if dd.just_opened && list.focus_id.id != 0 {
					set_focus(list.focus_id, visible = false, ctx = ctx)
					dd.just_opened = false
				}
				if shortcut_pressed(.Escape, {}, ctx) {
					dd.open = false
					set_focus(trig_id, visible = false, ctx = ctx)
					request_frame(ctx)
				}
				for r in vres.first ..< vres.last {
					ink: RGBA
					if list_row(&list, r, &ink) {
						text(options[r], {font_size = 12, color = ink}, ctx)
					}
				}
				chosen := vres.clicked_row >= 0 ? vres.clicked_row : dd.highlighted
				if (vres.clicked_row >= 0 || vres.activated) && chosen >= 0 && chosen < len(options) {
					if selected^ != chosen {
						selected^ = chosen
						changed = true
					}
					dd.open = false
					set_focus(trig_id, visible = false, ctx = ctx)
					request_frame(ctx)
				}
			}
		}
	}

	return changed
}

// ----------------------------------------------------------------------------
// Context Menu (composed on floating backdrop + Focus_Scope + clamp_to_viewport)
// ----------------------------------------------------------------------------

Menu_Item :: struct {
	label:     string,
	shortcut:  string,
	disabled:  bool,
	separator: bool,
}

Context_Menu_Config :: struct {
	width:       f32,
	item_height: f32,
	z_index:     i16,
}

DEFAULT_CONTEXT_MENU :: Context_Menu_Config{
	width       = 180,
	item_height = 26,
	z_index     = 220,
}

@(private)
Context_Menu_State :: struct {
	open:         bool,
	position:     [2]f32,
	active_index: int,
}

@(private)
menu_step_enabled :: proc(items: []Menu_Item, current, delta: int) -> int {
	if len(items) == 0 {return -1}
	idx := current
	for _ in 0 ..< len(items) {
		idx = (idx + delta + len(items)) % len(items)
		item := items[idx]
		if !item.separator && !item.disabled {return idx}
	}
	return -1
}

context_menu :: proc(
	target: ID,
	items: []Menu_Item,
	config: Context_Menu_Config = DEFAULT_CONTEXT_MENU,
	id: ID = {},
	ctx: ^Context = nil,
) -> (clicked_index: int, clicked: bool) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return -1, false}
	target_id := resolve_element_id(state, target)
	if target_id.id == 0 {return -1, false}

	cm, _ := element_state(Context_Menu_State, target_id, ctx)
	if cm == nil {return -1, false}
	if get_response(target_id, ctx).secondary_pressed {
		cm.open = true
		cm.position = get_pointer_position(ctx)
		cm.active_index = -1
		request_frame(ctx)
	}
	if !cm.open {return -1, false}

	z := config.z_index != 0 ? config.z_index : 220
	if !open_box({
		width           = grow(),
		height          = grow(),
		floating        = {anchor = .Viewport, z_index = z},
		pointer_blocker = true,
	}, id != nil ? id : Element_Key{name = "__menu_bg", index = target_id.id}, ctx) {return -1, false}
	backdrop_id := get_element_id({}, ctx)
	scope := begin_focus_scope(backdrop_id, ctx)
	backdrop_resp := interact(backdrop_id, {pointer_only = true, keep_focus = true}, ctx)
	if backdrop_resp.activated || key_pressed(.Escape, backdrop_id, ctx = ctx) || shortcut_pressed(.Escape, {}, ctx) {
		cm.open = false
		end_focus_scope(scope, ctx)
		close_box(ctx)
		request_frame(ctx)
		return -1, false
	}
	close_box(ctx)

	palette := get_palette(ctx)
	w := config.width > 0 ? config.width : 180
	item_h := config.item_height > 0 ? config.item_height : 26
	menu_border := [1]Border{{width = insets(1), color = palette.color_menu_border}}
	clicked_index = -1

	if open_box({
		width            = fixed(w),
		padding          = insets(4),
		child_gap        = 2,
		layout_direction = .TopToBottom,
		color            = palette.color_menu,
		border           = menu_border[:],
		pointer_blocker  = true,
		floating = {
			anchor            = .Viewport,
			offset            = cm.position,
			z_index           = z + 1,
			clamp_to_viewport = true,
		},
	}, Element_Key{name = "__menu_panel", index = target_id.id}, ctx) {
		panel_id := get_element_id({}, ctx)
		_ = interact(panel_id, {}, ctx)
		if state.interaction.focus.id != panel_id {
			set_focus(panel_id, visible = false, ctx = ctx)
		}
		if key_pressed(.Down, panel_id, ctx = ctx) {
			cm.active_index = menu_step_enabled(items, cm.active_index < 0 ? -1 : cm.active_index, 1)
			request_frame(ctx)
		} else if key_pressed(.Up, panel_id, ctx = ctx) {
			cm.active_index = menu_step_enabled(items, cm.active_index < 0 ? 0 : cm.active_index, -1)
			request_frame(ctx)
		} else if key_pressed(.Enter, panel_id, ctx = ctx) || key_pressed(.Keypad_Enter, panel_id, ctx = ctx) || key_pressed(.Space, panel_id, ctx = ctx) {
			if cm.active_index >= 0 && cm.active_index < len(items) && !items[cm.active_index].separator && !items[cm.active_index].disabled {
				clicked_index = cm.active_index
				clicked = true
				cm.open = false
				request_frame(ctx)
			}
		}

		for item, idx in items {
			if item.separator {
				if open_box({width = grow(), height = fixed(5), alignment = {y = .Center}}, Element_Key{name = "sep", index = u64(idx)}, ctx) {
					draw_line({0, 0.5}, {1, 0.5}, palette.color_line, 1, false, .Normalized, ctx)
					close_box(ctx)
				}
				continue
			}
			if open_box({
				width            = grow(),
				height           = fixed(item_h),
				padding          = {left = 8, right = 8},
				layout_direction = .LeftToRight,
				alignment        = {x = .Space_Between, y = .Center},
				child_gap        = 12,
			}, Element_Key{name = "item", index = u64(idx)}, ctx) {
				item_id := get_element_id({}, ctx)
				iresp := interact(item_id, {disabled = item.disabled, pointer_only = true, keep_focus = true}, ctx)
				if iresp.hovered {
					set_cursor(item.disabled ? .Not_Allowed : .Pointer, ctx)
					if !item.disabled {cm.active_index = idx}
				}
				if !item.disabled && (iresp.hovered || cm.active_index == idx) {
					elem := &state.layout.building.elements[state.layout.open]
					elem.color = iresp.held ? palette.color_pressed : palette.color_hovered
				}
				if !item.disabled && iresp.activated {
					clicked_index = idx
					clicked = true
					cm.open = false
					request_frame(ctx)
				}
				lcol := item.disabled ? palette.color_text_disabled : ((iresp.hovered || cm.active_index == idx) ? palette.color_text_bright : palette.color_text)
				text(item.label, {font_size = 12, color = lcol}, ctx)
				if item.shortcut != "" {
					scol := item.disabled ? palette.color_text_disabled : palette.color_text_secondary
					text(item.shortcut, {font_size = 11, color = scol}, ctx)
				}
				close_box(ctx)
			}
		}
		close_box(ctx)
	}

	end_focus_scope(scope, ctx)
	return clicked_index, clicked
}

// ----------------------------------------------------------------------------
// Lightweight Composed Primitives: Tabs, Radio Group, Disclosure, Progress
// ----------------------------------------------------------------------------

Tabs_Config :: struct {
	using box:      Box_Config,
	tab_height:     f32,
	color_selected: Color,
	disabled:       bool,
}

DEFAULT_TABS :: Tabs_Config{
	box = {
		child_gap        = 6,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	},
	tab_height = 28,
}

tabs :: proc(
	selected: ^int,
	labels: []string,
	config: Tabs_Config = DEFAULT_TABS,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	style := config.box
	style.layout_direction = .LeftToRight
	if !open_box(style, id, ctx) {return false}
	defer close_box(ctx)
	tabs_id := get_element_id({}, ctx)
	_ = interact(tabs_id, {disabled = config.disabled}, ctx)

	changed := false
	if !config.disabled && state.interaction.focus.id == tabs_id {
		if key_pressed(.Left, tabs_id, ctx = ctx) && selected^ > 0 {
			selected^ -= 1
			changed = true
			request_frame(ctx)
		} else if key_pressed(.Right, tabs_id, ctx = ctx) && selected^ + 1 < len(labels) {
			selected^ += 1
			changed = true
			request_frame(ctx)
		}
	}

	palette := get_palette(ctx)
	tab_h := config.tab_height > 0 ? config.tab_height : 28
	sel_fill := config.color_selected != nil ? config.color_selected : Color(palette.color_selected)

	for label, idx in labels {
		bcfg := DEFAULT_BUTTON
		bcfg.height = fixed(tab_h)
		bcfg.disabled = config.disabled
		bcfg.keep_focus = true
		if selected^ == idx {
			bcfg.color = sel_fill
			bcfg.border = {{width = insets(1), color = palette.color_selected_border}}
		}
		if button(label, bcfg, Element_Key{name = "tab", index = u64(idx)}, ctx) {
			set_focus(tabs_id, visible = false, ctx = ctx)
			if selected^ != idx {
				selected^ = idx
				changed = true
			}
		}
	}
	return changed
}

Radio_Group_Config :: struct {
	using box: Box_Config,
	disabled:  bool,
}

DEFAULT_RADIO_GROUP :: Radio_Group_Config{
	box = {
		child_gap        = 6,
		layout_direction = .TopToBottom,
	},
}

radio_group :: proc(
	selected: ^int,
	labels: []string,
	config: Radio_Group_Config = DEFAULT_RADIO_GROUP,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}

	if !open_box(config.box, id, ctx) {return false}
	defer close_box(ctx)
	grp_id := get_element_id({}, ctx)
	_ = interact(grp_id, {disabled = config.disabled}, ctx)

	changed := false
	if !config.disabled && state.interaction.focus.id == grp_id {
		if (key_pressed(.Down, grp_id, ctx = ctx) || key_pressed(.Right, grp_id, ctx = ctx)) && selected^ + 1 < len(labels) {
			selected^ += 1
			changed = true
			request_frame(ctx)
		} else if (key_pressed(.Up, grp_id, ctx = ctx) || key_pressed(.Left, grp_id, ctx = ctx)) && selected^ > 0 {
			selected^ -= 1
			changed = true
			request_frame(ctx)
		}
	}

	palette := get_palette(ctx)
	for label, idx in labels {
		if open_box({
			layout_direction = .LeftToRight,
			alignment        = {y = .Center},
			child_gap        = 8,
			padding          = {top = 2, bottom = 2},
		}, Element_Key{name = "item", index = u64(idx)}, ctx) {
			iid := get_element_id({}, ctx)
			resp := interact(iid, {disabled = config.disabled, pointer_only = true, keep_focus = true}, ctx)
			if resp.hovered {set_cursor(config.disabled ? .Not_Allowed : .Pointer, ctx)}
			if !config.disabled && resp.activated {
				set_focus(grp_id, visible = false, ctx = ctx)
				if selected^ != idx {
					selected^ = idx
					changed = true
					request_frame(ctx)
				}
			}

			checked := selected^ == idx
			if open_box({width = fixed(16), height = fixed(16)}, nil, ctx) {
				ring_col: Color = config.disabled ? palette.color_line : (checked ? palette.color_accent : (resp.hovered ? palette.color_border_hovered : palette.color_border))
				draw_arc({8, 8}, 6.5, 0, 2 * math.PI, ring_col, 1.5, .Local, ctx)
				if checked {
					draw_rect({5, 5, 6, 6}, config.disabled ? palette.color_text_disabled : palette.color_accent, corners(3), .Local, .Foreground, ctx)
				}
				close_box(ctx)
			}
			text(label, {font_size = 12, color = control_label_color(palette, config.disabled, resp.hovered)}, ctx)
			close_box(ctx)
		}
	}
	return changed
}

Disclosure_Config :: struct {
	using box: Box_Config,
	disabled:  bool,
}

DEFAULT_DISCLOSURE :: Disclosure_Config{
	box = {
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = 6,
		padding          = {top = 4, bottom = 4, left = 4, right = 4},
	},
}

disclosure :: proc(
	label: string,
	expanded: ^bool,
	config: Disclosure_Config = DEFAULT_DISCLOSURE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool {
	if expanded == nil {return false}
	state := get_context_state(ctx)
	element := open_element(state, id, .Control)
	if element.id == 0 {return expanded^}
	defer close_element(state)

	resp := interact(element, {disabled = config.disabled}, ctx)
	if resp.hovered {set_cursor(config.disabled ? .Not_Allowed : .Pointer, ctx)}
	if !config.disabled && resp.activated {
		expanded^ = !expanded^
		request_frame(ctx)
	}

	palette := get_palette(ctx)
	style := config.box
	if style.color == nil && !config.disabled {
		if resp.held {style.color = palette.color_pressed} else if resp.hovered {style.color = palette.color_hovered}
	}
	if !configure_open_element(state, style) {return expanded^}

	if open_box({width = fixed(14), height = fixed(14)}, nil, ctx) {
		draw_chevron(expanded^ ? .Down : .Right, config.disabled ? palette.color_text_disabled : palette.color_text_secondary, 1.5, ctx)
		close_box(ctx)
	}
	if label != "" {
		text(label, {font_size = 12, color = control_label_color(palette, config.disabled, resp.hovered)}, ctx)
	}
	return expanded^
}

Progress_Config :: struct {
	using box:  Box_Config,
	color_fill: Color,
}

DEFAULT_PROGRESS :: Progress_Config{
	box = {
		width  = {mode = .Fixed, value = 200},
		height = {mode = .Fixed, value = 8},
	},
}

progress :: proc(
	fraction: f32,
	config: Progress_Config = DEFAULT_PROGRESS,
	id: ID = {},
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	palette := get_palette(ctx)
	style := config.box
	if style.color == nil {style.color = palette.color_input}
	border := [1]Border{{width = insets(1), color = palette.color_border}}
	if len(style.border) == 0 {style.border = border[:]}
	style.padding = insets(1)
	style.layout_direction = .LeftToRight
	if open_box(style, id, ctx) {
		f := clamp(fraction, 0, 1)
		if f > 0 {
			fill_col := config.color_fill != nil ? config.color_fill : Color(palette.color_accent)
			open_box({width = percent(f), height = grow(), color = fill_col, corner_radius = style.corner_radius}, nil, ctx)
			close_box(ctx)
		}
		close_box(ctx)
	}
}

Progress_Circle_Config :: struct {
	size:        f32,
	thickness:   f32,
	color_track: Color,
	color_fill:  Color,
}

DEFAULT_PROGRESS_CIRCLE :: Progress_Circle_Config{
	size      = 36,
	thickness = 3,
}

progress_circle :: proc(
	fraction: f32,
	config: Progress_Circle_Config = DEFAULT_PROGRESS_CIRCLE,
	id: ID = {},
	ctx: ^Context = nil,
) {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return}
	palette := get_palette(ctx)
	size := config.size > 0 ? config.size : 36
	thick := config.thickness > 0 ? config.thickness : 3
	if open_box({width = fixed(size), height = fixed(size)}, id, ctx) {
		center := [2]f32{size * 0.5, size * 0.5}
		radius := max(size * 0.5 - thick * 0.5 - 1, 1)
		track := config.color_track != nil ? config.color_track : Color(palette.color_line)
		fill := config.color_fill != nil ? config.color_fill : Color(palette.color_accent)
		draw_arc(center, radius, 0, 2 * math.PI, track, thick, .Local, ctx)
		f := clamp(fraction, 0, 1)
		if f > 0 {
			draw_arc(center, radius, -math.PI * 0.5, f * 2 * math.PI, fill, thick, .Local, ctx)
		}
		close_box(ctx)
	}
}
