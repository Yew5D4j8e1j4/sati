package kde

import sati "../.."

import "core:c/libc"
import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import "core:time/datetime"
import plat "../../platform"

// Logical sizes and sRGB colors measured on the Qt showcase (Breeze 6.8.4).
// The stock system palette can be supplied by the app instead.
KDE_Palette :: struct {
	window, view, group, ink, disabled, outline, accent, selection, inactive_tab: sati.RGBA,
	inactive_accent, header, inactive_header, alternate_view: sati.RGBA,
	button, disabled_button, disabled_button_ink, focus, hover, highlighted_text, grid: sati.RGBA,
}

kde_focus_color :: proc(p: KDE_Palette) -> sati.RGBA {
	return p.focus.a > 0 ? p.focus : p.accent
}

kde_hover_color :: proc(p: KDE_Palette) -> sati.RGBA {
	if p.hover.a > 0 {return p.hover}
	return kde_focus_color(p)
}

kde_highlighted_text_color :: proc(p: KDE_Palette, bg: sati.RGBA = {}) -> sati.RGBA {
	ref := bg.a > 0 ? bg : p.accent
	lum := 0.2126 * ref.r + 0.7152 * ref.g + 0.0722 * ref.b
	if lum > 0.35 {return p.ink}
	if p.highlighted_text.a > 0 {return p.highlighted_text}
	return sati.RGBA{1, 1, 1, 1}
}

kde_active_accent :: proc(p: KDE_Palette, ctx: ^sati.Context = nil) -> sati.RGBA {
	if !sati.is_window_focused(ctx) && p.inactive_accent.a > 0 {
		return p.inactive_accent
	}
	return p.accent
}

kde_alpha :: proc(c: sati.RGBA, alpha: f32) -> sati.RGBA {
	out := c
	out.a = clamp(alpha, 0, 1)
	return out
}

kde_darken_srgb :: proc(c: sati.RGBA, factor: f32) -> sati.RGBA {
	if factor <= 0 {return c}
	return {clamp(c.r / factor, 0, 1), clamp(c.g / factor, 0, 1), clamp(c.b / factor, 0, 1), c.a}
}

kde_lighten_srgb :: proc(c: sati.RGBA, factor: f32) -> sati.RGBA {
	if factor <= 0 {return c}
	return {clamp(c.r * factor, 0, 1), clamp(c.g * factor, 0, 1), clamp(c.b * factor, 0, 1), c.a}
}

KDE_Mnemonic :: struct {
	display:         string,
	key:             sati.Key,
	underline_start: int,
	underline_end:   int,
}

kde_key_for_ascii :: proc(b: u8) -> sati.Key {
	c := b
	if c >= 'a' && c <= 'z' {c -= 'a' - 'A'}
	if c >= 'A' && c <= 'Z' {return sati.Key(int(sati.Key.A) + int(c - 'A'))}
	if c >= '0' && c <= '9' {return sati.Key(int(sati.Key.Num_0) + int(c - '0'))}
	return .None
}

// Parse Qt-style '&' mnemonics ("&Increment" -> "Increment", .I; "&&" -> literal "&").
kde_parse_mnemonic :: proc(label: string) -> KDE_Mnemonic {
	if strings.index_byte(label, '&') < 0 {
		return {display = label, underline_start = -1, underline_end = -1}
	}
	b := strings.builder_make(0, len(label), context.temp_allocator)
	out := KDE_Mnemonic{underline_start = -1, underline_end = -1}
	i := 0
	for i < len(label) {
		if label[i] == '&' && i + 1 < len(label) {
			next := label[i + 1]
			if next == '&' {
				strings.write_byte(&b, '&')
				i += 2
				continue
			}
			if out.key == .None {
				out.key = kde_key_for_ascii(next)
				out.underline_start = strings.builder_len(b)
				out.underline_end = out.underline_start + 1
			}
			strings.write_byte(&b, next)
			i += 2
			continue
		}
		strings.write_byte(&b, label[i])
		i += 1
	}
	out.display = strings.to_string(b)
	return out
}

kde_alt_held :: proc(ctx: ^sati.Context = nil) -> bool {
	return .Alt in sati.get_modifiers(ctx)
}

kde_mnemonic_text :: proc(label: string, style: KDE_Style, ctx: ^sati.Context = nil, color: sati.Color = nil, size: u16 = 0, bold := false) -> KDE_Mnemonic {
	m := kde_parse_mnemonic(label)
	kde_draw_mnemonic(m, style, ctx, color, size, bold)
	return m
}

@(private)
kde_draw_mnemonic :: proc(m: KDE_Mnemonic, style: KDE_Style, ctx: ^sati.Context = nil, color: sati.Color = nil, size: u16 = 0, bold := false) {
	show_underline := m.underline_start >= 0 && m.underline_end > m.underline_start && kde_alt_held(ctx)
	if !show_underline {
		kde_text(m.display, style, ctx, color, size, bold)
		return
	}
	if sati.box({width = sati.fit(), height = sati.fit()}, ctx = ctx) {
		kde_text(m.display, style, ctx, color, size, bold)
		x0 := kde_text_width(m.display[:m.underline_start], style, ctx)
		x1 := kde_text_width(m.display[:m.underline_end], style, ctx)
		h := f32(size > 0 ? size : style.font_size) + 4
		ink := style.palette.ink
		if c, ok := color.(sati.RGBA); ok {ink = c}
		sati.draw_line({x0, h - 1}, {x1, h - 1}, ink, 1, false, .Local, ctx)
	}
}

@(private)
KDE_Focus_Line_Paint :: struct {
	color: sati.RGBA,
}

@(private)
kde_paint_focus_line :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, data: rawptr) {
	d := cast(^KDE_Focus_Line_Paint)data
	if bounds.width <= 0 || bounds.height <= 0 {return}
	y := bounds.height + 2
	sati.paint_canvas_line(canvas, {0, y}, {bounds.width, y}, d.color, 1, false, .Local)
}

// Breeze Helper::renderFocusLine: 1px horizontal line 2px below the label text bounding box.
@(private)
kde_render_focus_line :: proc(color: sati.RGBA, opacity: f32, ctx: ^sati.Context) {
	if opacity <= 0.001 {return}
	sati.draw_custom(kde_paint_focus_line, KDE_Focus_Line_Paint{color = kde_alpha(color, opacity)}, .Background, ctx)
}

kde_srgb :: proc(rgb: u32) -> sati.RGBA {
	return sati.color_hex(rgb)
}

kde_reference_palette :: proc() -> KDE_Palette {
	return {
		window = kde_srgb(0xeff0f1), view = kde_srgb(0xfcfcfc), group = kde_srgb(0xf3f4f4),
		ink = kde_srgb(0x232627), disabled = kde_srgb(0x7f8c8d), outline = kde_srgb(0xc6c8c9),
		accent = kde_srgb(0x949699), selection = kde_srgb(0xd9d9da), inactive_tab = kde_srgb(0xc7c8c9),
		inactive_accent = kde_srgb(0xd9d9da),
	}
}

kde_menu_bar_color :: proc(palette: KDE_Palette, ctx: ^sati.Context = nil) -> sati.RGBA {
	if !sati.is_window_focused(ctx) && palette.inactive_header.a > 0 {
		return palette.inactive_header
	}
	return palette.header.a > 0 ? palette.header : palette.window
}

KDE_Style :: struct {
	palette: KDE_Palette,
	font, bold_font: sati.Font,
	font_size: u16,
}

kde_text :: proc(value: string, style: KDE_Style, ctx: ^sati.Context = nil, color: sati.Color = nil, size: u16 = 0, bold := false) {
	sati.text(value, {font = bold && style.bold_font != sati.DEFAULT_FONT ? style.bold_font : style.font, font_size = size > 0 ? size : style.font_size, wrap_mode = .None,
	             color = color != nil ? color : sati.Color(style.palette.ink)}, ctx)
}

kde_text_width :: proc(value: string, style: KDE_Style, ctx: ^sati.Context = nil) -> f32 {
	return sati.measure_text_width(value, style.font, style.font_size, ctx)
}

kde_icon :: proc(icon: sati.Image_Handle, size: f32, ctx: ^sati.Context = nil, opacity: f32 = 1) {
	if icon != sati.INVALID_IMAGE_HANDLE {
		if sati.rich_box({width = sati.fixed(size), height = sati.fixed(size), image = icon, opacity = opacity}, ctx = ctx) {}
	}
}

KDE_Button_Config :: struct {
	width:          sati.Axis_Sizing,
	icon:           sati.Image_Handle,
	icon_size:      f32,
	disabled:       bool,
	menu_arrow:     bool,
	checked:        bool,
	keep_focus:     bool,
	flat:           bool,
	default_button: bool,
	auto_repeat:    bool,
	overlay_color:  sati.Color,
}

@(private)
KDE_Button_State :: struct {
	animate_click_until: f64,
	next_repeat:         f64,
}

@(private)
kde_draw_button_frame :: proc(
	elem: sati.Element_ID,
	resp: sati.Response,
	visual_down: bool,
	config: KDE_Button_Config,
	style: KDE_Style,
	ctx: ^sati.Context,
) -> (fill, outline: sati.Color, ink: sati.RGBA, show_shadow: bool) {
	p := style.palette
	base := p.button.a > 0 ? p.button : p.window
	focus := kde_focus_color(p)
	hover := kde_hover_color(p)
	ink = p.ink
	if config.disabled {
		base = p.disabled_button.a > 0 ? p.disabled_button : kde_srgb(0xe3e5e7)
		ink = p.disabled_button_ink.a > 0 ? p.disabled_button_ink : p.disabled
	}
	rim := p.button.a > 0 ? kde_mix_srgb(base, ink, 0.2) : p.outline
	active := sati.is_window_focused(ctx)

	down := visual_down && !config.disabled
	highlight_pen := (resp.hovered || resp.focused || down) && !config.disabled
	bg_t := sati.animate_bool(sati.child_id(elem, "bg_anim", ctx = ctx), down, 100, ctx)
	pen_t := sati.animate_bool(sati.child_id(elem, "pen_anim", ctx = ctx), highlight_pen, 100, ctx)

	if config.flat {
		base_fill := sati.RGBA{}
		base_pen := sati.RGBA{}
		if !config.disabled {
			if config.default_button && active {
				base_fill = kde_alpha(focus, 0.125)
				base_pen = kde_mix_srgb(rim, focus, 0.5)
			}
			if config.checked {
				base_fill = kde_alpha(ink, 0.125)
				base_pen = rim
			}
		}
		if bg_t > 0 {
			fill = kde_mix_srgb(base_fill, kde_alpha(focus, 0.3), bg_t)
		} else if base_fill.a > 0 {
			fill = base_fill
		}
		if pen_t > 0 {
			pen_target := resp.hovered && !resp.focused && !down ? hover : focus
			outline = base_pen.a > 0 ? kde_mix_srgb(base_pen, pen_target, pen_t) : kde_alpha(pen_target, pen_t)
		} else if base_pen.a > 0 {
			outline = base_pen
		}
		return fill, outline, ink, false
	}

	base_fill := base
	base_pen := rim
	if !config.disabled {
		if config.default_button && active {
			base_fill = kde_mix_srgb(base, focus, 0.2)
			base_pen = kde_mix_srgb(rim, focus, 0.5)
		}
		if config.checked {
			base_fill = kde_mix_srgb(base, ink, 0.125)
			base_pen = rim
		}
	}
	fill = bg_t > 0 ? kde_mix_srgb(base_fill, kde_mix_srgb(base, focus, 0.3), bg_t) : base_fill
	pen_target := resp.hovered && !resp.focused && !down ? hover : focus
	outline = pen_t > 0 ? kde_mix_srgb(base_pen, pen_target, pen_t) : base_pen
	show_shadow = active && !config.disabled && !config.checked && !down
	return fill, outline, ink, show_shadow
}

kde_button :: proc(label: string, style: KDE_Style, config: KDE_Button_Config = {},
                   id: sati.ID = {}, ctx: ^sati.Context = nil) -> bool {
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {
		disabled                 = config.disabled,
		keep_focus               = config.keep_focus,
		disable_enter_activation = !config.default_button,
		release_on_pointer_exit  = true,
	}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)

	btn_state, _ := sati.element_state(KDE_Button_State, elem, ctx)
	now := sati.get_frame_time(ctx)
	m := kde_parse_mnemonic(label)
	activated := resp.activated
	if !config.disabled && m.key != .None && sati.shortcut_pressed(m.key, {.Alt}, ctx) {
		activated = true
		if btn_state != nil {
			btn_state.animate_click_until = now + 0.100
			sati.schedule_frame_in(0.100, ctx)
		}
	}
	if config.auto_repeat && !config.disabled && btn_state != nil {
		if resp.pressed {
			btn_state.next_repeat = now + 0.300
			sati.schedule_frame_in(0.300, ctx)
		} else if resp.held && btn_state.next_repeat > 0 {
			if now >= btn_state.next_repeat {
				activated = true
				btn_state.next_repeat = now + 0.100
			}
			sati.schedule_frame_in(f32(max(btn_state.next_repeat - now, 0.01)), ctx)
		} else if !resp.captured {
			btn_state.next_repeat = 0
		}
	}
	anim_down := btn_state != nil && btn_state.animate_click_until > now
	if anim_down {sati.schedule_frame_in(f32(btn_state.animate_click_until - now), ctx)}
	visual_down := resp.held || anim_down

	fill, outline, ink, show_shadow := kde_draw_button_frame(elem, resp, visual_down, config, style, ctx)
	if !sati.configure_rich_box({width = config.width != {} ? config.width : sati.fit(min = 80), height = sati.fixed(34),
	                   padding = sati.insets(1), overlay_color = config.overlay_color}, ctx) {return false}
	shadow := [1]sati.Shadow{{color = sati.RGBA{0, 0, 0, 0.125}, offset = {0, 1}}}
	if sati.rich_box({width = sati.grow(), height = sati.grow(), padding = {left = 7, right = 7}, child_gap = 4,
	        layout_direction = .LeftToRight, alignment = {x = .Center, y = .Center}, corner_radius = sati.corners(5),
	        color = fill, border = {{width = sati.insets(1), color = outline}},
	        shadow = show_shadow ? shadow[:] : nil}, ctx = ctx) {
		kde_icon(config.icon, config.icon_size > 0 ? config.icon_size : 16, ctx, config.disabled ? 0.45 : 1)
		kde_draw_mnemonic(m, style, ctx, ink)
		if config.menu_arrow {
			p := style.palette
			arrow_col := kde_mix_srgb(ink, p.button.a > 0 ? p.button : p.window, 0.15)
			if sati.box({width = sati.fixed(16), height = sati.fixed(16), alignment = {.Center, .Center}}, ctx = ctx) {
				sati.draw_chevron(.Down, arrow_col, 1, ctx)
			}
		}
	}
	return activated
}

KDE_Tool_Popup_Mode :: enum {
	Delayed_Popup,
	Menu_Button_Popup,
	Instant_Popup,
}

KDE_Tool_Button_Config :: struct {
	width:         sati.Axis_Sizing,
	icon:          sati.Image_Handle,
	icon_size:     f32,
	disabled:      bool,
	checked:       bool,
	auto_raise:    bool,
	popup_mode:    KDE_Tool_Popup_Mode,
	has_menu:      bool,
	menu_open:     ^bool,
	overlay_color: sati.Color,
}

@(private)
KDE_Tool_Button_State :: struct {
	was_open: bool,
}

// QToolButton with Breeze InlineLarge menu arrow, TabFocus, and InstantPopup press-to-open.
kde_tool_button :: proc(label: string, style: KDE_Style, config: KDE_Tool_Button_Config = {},
                        id: sati.ID = {}, ctx: ^sati.Context = nil) -> bool {
	instant := config.has_menu && config.popup_mode == .Instant_Popup
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {
		disabled                 = config.disabled,
		keep_focus               = true, // QToolButton uses Qt::TabFocus (click doesn't steal focus)
		activate_on              = instant ? .Press : .Default,
		disable_enter_activation = true,
	}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)

	tb_state, _ := sati.element_state(KDE_Tool_Button_State, elem, ctx)
	menu_is_open := config.menu_open != nil && config.menu_open^
	activated := resp.activated
	if instant && config.menu_open != nil {
		// setNoReplayFor semantics: if menu was open last frame and just closed on this press, don't reopen.
		if resp.pressed || resp.activated {
			if tb_state != nil && tb_state.was_open {
				config.menu_open^ = false
			} else {
				config.menu_open^ = true
			}
			menu_is_open = config.menu_open^
			sati.request_frame(ctx)
		}
	}
	if tb_state != nil {tb_state.was_open = menu_is_open}

	btn_cfg := KDE_Button_Config{
		disabled      = config.disabled,
		checked       = config.checked,
		flat          = config.auto_raise,
		overlay_color = config.overlay_color,
	}
	visual_down := resp.held || menu_is_open
	fill, outline, ink, show_shadow := kde_draw_button_frame(elem, resp, visual_down, btn_cfg, style, ctx)

	inline_large := config.has_menu && label != ""
	if !sati.configure_rich_box({width = config.width != {} ? config.width : sati.fit(), height = sati.fixed(34),
	                   padding = sati.insets(1), overlay_color = config.overlay_color}, ctx) {return false}
	shadow := [1]sati.Shadow{{color = sati.RGBA{0, 0, 0, 0.125}, offset = {0, 1}}}
	if sati.rich_box({width = sati.grow(), height = sati.grow(), padding = {left = 7, right = inline_large ? 0 : 7},
	        layout_direction = .LeftToRight, alignment = {x = .Center, y = .Center}, corner_radius = sati.corners(5),
	        color = fill, border = {{width = sati.insets(1), color = outline}},
	        shadow = show_shadow ? shadow[:] : nil}, ctx = ctx) {
		if sati.box({width = sati.grow(), height = sati.grow(), child_gap = 4, layout_direction = .LeftToRight,
		        alignment = {x = .Center, y = .Center}}, ctx = ctx) {
			kde_icon(config.icon, config.icon_size > 0 ? config.icon_size : 16, ctx, config.disabled ? 0.45 : 1)
			if label != "" {kde_mnemonic_text(label, style, ctx, ink)}
		}
		if inline_large {
			// Breeze SC_ToolButtonMenu: 20px strip shifted 4px inward, 10px arrow in arrowColor.
			p := style.palette
			arrow_col := kde_mix_srgb(ink, p.button.a > 0 ? p.button : p.window, 0.15)
			if sati.box({width = sati.fixed(20), height = sati.grow(), padding = {right = 4}, alignment = {.Center, .Center}}, ctx = ctx) {
				if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
					sati.draw_chevron(.Down, arrow_col, 1, ctx)
				}
			}
		}
	}
	return activated
}

@(private)
kde_mix_srgb :: proc(a, b: sati.RGBA, weight: f32) -> sati.RGBA {
	return {
		math.round((a.r + (b.r - a.r) * weight) * 255) / 255,
		math.round((a.g + (b.g - a.g) * weight) * 255) / 255,
		math.round((a.b + (b.b - a.b) * weight) * 255) / 255,
		a.a + (b.a - a.a) * weight,
	}
}

KDE_Check_State :: enum {Off, Mixed, On}

kde_check :: proc(label: string, value: ^KDE_Check_State, style: KDE_Style, tristate := false,
                  id: sati.ID = {}, ctx: ^sati.Context = nil, overlay_color: sati.Color = nil, disabled := false) -> bool {
	if value == nil {return false}
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {disabled = disabled, disable_enter_activation = true}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	m := kde_parse_mnemonic(label)
	activated := resp.activated || (!disabled && m.key != .None && sati.shortcut_pressed(m.key, {.Alt}, ctx))
	if activated {
		#partial switch value^ {
		case .Off: value^ = tristate ? .Mixed : .On
		case .Mixed: value^ = .On
		case .On: value^ = .Off
		}
	}
	kde_draw_indicator(elem, label, value^, false, resp, style, ctx, overlay_color, disabled)
	return activated
}

kde_radio :: proc(label: string, checked: bool, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil,
                   overlay_color: sati.Color = nil, disabled := false, pointer_only := false) -> bool {
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {
		disabled                 = disabled,
		pointer_only             = pointer_only,
		disable_enter_activation = true,
	}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	m := kde_parse_mnemonic(label)
	activated := resp.activated || (!disabled && m.key != .None && sati.shortcut_pressed(m.key, {.Alt}, ctx))
	kde_draw_indicator(elem, label, checked || activated ? .On : .Off, true, resp, style, ctx, overlay_color, disabled)
	return activated
}

// Exclusive QRadioButton + QButtonGroup: single Tab stop on the active item,
// Left/Right/Up/Down arrow keys immediately move selection and focus without wrap.
kde_radio_group :: proc(selected: ^int, labels: []string, style: KDE_Style, id: sati.ID = {},
                        ctx: ^sati.Context = nil, vertical := false, gap: f32 = 6,
                        overlays: []sati.Color = nil) -> bool {
	if selected == nil || len(labels) == 0 {return false}
	if !sati.open_box({
		width            = sati.fit(),
		height           = sati.fit(),
		layout_direction = vertical ? .TopToBottom : .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = gap,
	}, id, ctx) {return false}
	defer sati.close_box(ctx)

	group_id := sati.get_element_id({}, ctx)
	active_idx := clamp(selected^, 0, len(labels) - 1)
	old := selected^
	focused := sati.get_focus(ctx)

	moved_to := -1
	for _, i in labels {
		item_id := sati.child_id(group_id, "radio", u64(i), ctx)
		item_elem := sati.get_element_id(item_id, ctx)
		if focused == item_elem {
			dir := 0
			if sati.key_pressed(.Left, item_elem, ctx = ctx) || sati.key_pressed(.Up, item_elem, ctx = ctx) {dir = -1}
			if sati.key_pressed(.Right, item_elem, ctx = ctx) || sati.key_pressed(.Down, item_elem, ctx = ctx) {dir = 1}
			next := clamp(i + dir, 0, len(labels) - 1)
			if dir != 0 && next != i {
				selected^ = next
				moved_to = next
			}
			break
		}
	}

	active_idx = clamp(selected^, 0, len(labels) - 1)
	for label, i in labels {
		item_id := sati.child_id(group_id, "radio", u64(i), ctx)
		ov: sati.Color = i < len(overlays) ? overlays[i] : nil
		if kde_radio(label, active_idx == i, style, item_id, ctx, ov, pointer_only = (i != active_idx)) {
			selected^ = i
			sati.set_focus(item_id, false, ctx)
		}
	}
	if moved_to >= 0 {
		sati.set_focus(sati.child_id(group_id, "radio", u64(moved_to), ctx), true, ctx)
	}
	return selected^ != old
}

@(private)
kde_draw_indicator :: proc(elem: sati.Element_ID, label: string, value: KDE_Check_State, radio: bool,
                           resp: sati.Response, style: KDE_Style, ctx: ^sati.Context, overlay_color: sati.Color, disabled := false) {
	p := style.palette
	base_btn := p.button.a > 0 ? p.button : p.window
	focus := kde_focus_color(p)
	hover := kde_hover_color(p)
	ink := disabled ? p.disabled : p.ink
	rim := p.button.a > 0 ? kde_mix_srgb(p.window, p.ink, 0.2) : p.outline

	is_on := value != .Off
	check_t := sati.animate_bool(sati.child_id(elem, "chk_anim", ctx = ctx), is_on, 100, ctx)
	hover_t := sati.animate_bool(sati.child_id(elem, "hov_anim", ctx = ctx), resp.hovered && !disabled, 100, ctx)
	focus_t := sati.animate_bool(sati.child_id(elem, "foc_anim", ctx = ctx), resp.focused && !disabled, 100, ctx)

	fill := resp.held && !disabled ? kde_darken_srgb(base_btn, 1.10) : base_btn
	if check_t > 0 && !disabled {
		fill = kde_mix_srgb(fill, focus, 0.3 * check_t)
	}
	border_col := is_on && !disabled ? focus : rim
	if hover_t > 0 {
		border_col = kde_mix_srgb(border_col, hover, hover_t)
	}

	// Breeze: 20x20 indicator (inset 2px -> 16x16 visual box) + 4px item spacing = 24px text start.
	if !sati.configure_rich_box({width = sati.fit(), height = sati.fit(min = 22), child_gap = 4, layout_direction = .LeftToRight,
	                   alignment = {y = .Center}, overlay_color = overlay_color}, ctx) {return}
	if sati.box({width = sati.fixed(20), height = sati.fixed(20), padding = sati.insets(2)}, ctx = ctx) {
		if sati.box({width = sati.fixed(16), height = sati.fixed(16), color = fill,
		        corner_radius = sati.corners(radio ? 8 : 4),
		        border = {width = sati.insets(1), color = border_col}}, ctx = ctx) {
			switch value {
			case .Off:
			case .Mixed:
				// Breeze CheckPartial: 3 horizontal 2x2 squares at (3,7), (7,7), (11,7).
				sati.draw_rect({3, 7, 2, 2}, ink, ctx = ctx)
				sati.draw_rect({7, 7, 2, 2}, ink, ctx = ctx)
				sati.draw_rect({11, 7, 2, 2}, ink, ctx = ctx)
			case .On:
				if radio {
					// Breeze RadioOn: centered 6x6 dot (radius 3) scaled by animation.
					r := 3 * max(check_t, 0.01)
					sati.draw_rect({8 - r, 8 - r, r * 2, r * 2}, ink, sati.corners(r), ctx = ctx)
				} else {
					// Breeze CheckOn: 2px polyline (4,8)->(7,11)->(12.5,5.5).
					sati.draw_polyline({{4, 8}, {7, 11}, {12.5, 5.5}}, ink, 2.0, ctx = ctx)
				}
			}
		}
	}
	if sati.box({width = sati.fit(), height = sati.fit()}, "lbl", ctx) {
		kde_mnemonic_text(label, style, ctx, ink)
		// Breeze renderFocusLine: 1px focus line 2px below label text (never on indicator border).
		kde_render_focus_line(focus, focus_t, ctx)
	}
}

kde_field :: proc(buffer: ^[dynamic]u8, style: KDE_Style, config: sati.Text_Input_Config = {},
                  id: sati.ID = {}, ctx: ^sati.Context = nil) -> sati.Text_Input_Result {
	cfg := kde_field_config(config, style)
	if cfg.password_mask == 0 {cfg.password_mask = '●'}
	p := style.palette
	elem := sati.get_element_id(id, ctx)
	focused := sati.get_focus(ctx) == elem
	hovered := !cfg.disabled && sati.get_hovered_element(ctx) == elem
	outline := p.outline
	if !cfg.disabled {
		if focused {outline = kde_focus_color(p)} else if hovered {outline = kde_hover_color(p)}
	}
	cfg.border = {width = sati.insets(1), color = outline}
	return sati.text_input(buffer, cfg, id, ctx)
}

kde_document_layout :: proc(style: KDE_Style) -> sati.Rich_Text_Layout {
	return {
		bold_font = style.bold_font, heading_size = 20, heading_line_height = 28,
		body_line_height = 18, bullet_indent = 40, bullet_gap = 6, bullet_radius = 3,
	}
}

@(private)
kde_field_config :: proc(config: sati.Text_Input_Config, style: KDE_Style) -> sati.Text_Input_Config {
	cfg := config
	if cfg.width == {} {cfg.width = sati.grow()}
	if cfg.height == {} {cfg.height = sati.fixed(32)}
	cfg.explicit_style = true
	cfg.font = style.font
	cfg.font_size = style.font_size
	cfg.color = style.palette.view
	cfg.text_color = style.palette.ink
	cfg.placeholder_color = style.palette.disabled
	cfg.selection_color = style.palette.selection
	cfg.caret_color = style.palette.ink
	if cfg.padding == {} {cfg.padding = {left = 6, right = 6, top = 5, bottom = 5}}
	if cfg.corner_radius == {} {cfg.corner_radius = sati.corners(cfg.multiline ? 0 : 5)}
	return cfg
}

@(private)
KDE_PROGRESS_THICKNESS :: 6

@(private)
kde_progress_groove :: proc(width: sati.Axis_Sizing, window, ink: sati.RGBA, opacity: f32, ctx: ^sati.Context, clip := false) -> bool {
	rim := ink
	rim.a = 0.2 // Breeze frame contrast for the reference profile.
	return sati.open_box({
		width = width, height = sati.fixed(KDE_PROGRESS_THICKNESS),
		corner_radius = sati.corners(KDE_PROGRESS_THICKNESS * 0.5),
		color = kde_mix_srgb(window, ink, 0.7 * opacity),
		border = {width = sati.insets(1), color = rim},
		clip = {horizontal = clip},
	}, ctx = ctx)
}

@(private)
KDE_Progress_Paint :: struct {
	vertical: bool,
	is_busy:  bool,
	inverted: bool,
	v:        f32,
	now:      f64,
	accent:   sati.RGBA,
}

@(private)
kde_paint_progress_fill :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, data: rawptr) {
	d := cast(^KDE_Progress_Paint)data
	if d.vertical {
		if bounds.height <= 0 {return}
		if d.is_busy {
			phase := f32(math.mod(d.now * 90.0, f64(bounds.height + 28))) - 14
			sati.paint_canvas_rect(canvas, {0, phase, KDE_PROGRESS_THICKNESS, 14}, d.accent, sati.corners(KDE_PROGRESS_THICKNESS * 0.5))
		} else if d.v > 0 {
			fh := bounds.height * d.v
			fy := d.inverted ? f32(0) : (bounds.height - fh)
			sati.paint_canvas_rect(canvas, {0, fy, KDE_PROGRESS_THICKNESS, fh}, d.accent, sati.corners(KDE_PROGRESS_THICKNESS * 0.5))
		}
	} else {
		if bounds.width <= 0 {return}
		if d.is_busy {
			phase := f32(math.mod(d.now * 90.0, f64(bounds.width + 28))) - 14
			sati.paint_canvas_rect(canvas, {phase, 0, 14, KDE_PROGRESS_THICKNESS}, d.accent, sati.corners(KDE_PROGRESS_THICKNESS * 0.5))
		} else if d.v > 0 {
			fw := bounds.width * d.v
			sati.paint_canvas_rect(canvas, {bounds.width - fw, 0, fw, KDE_PROGRESS_THICKNESS}, d.accent, sati.corners(KDE_PROGRESS_THICKNESS * 0.5))
		}
	}
}

KDE_Progress_Config :: struct {
	orientation:         sati.Slider_Orientation, // .Horizontal (default) or .Vertical
	inverted_appearance: bool,
	format:              string, // Qt format placeholders: "%p%", "%v", "%m" (default "%p%")
	minimum:             i32,    // Optional integer range for %v/%m and busy (min == 0 && max == 0)
	maximum:             i32,
	has_range:           bool,
}

// Formats QProgressBar::text() placeholders: %p (truncated percent), %v (value), %m (steps = max - min).
@(private)
kde_progress_format_text :: proc(value_frac: f32, val_i, min_i, max_i: i32, has_range: bool, format: string) -> string {
	pct := int(math.floor(f64(value_frac) * 100.0 + 1e-5))
	f := format != "" ? format : "%p%"
	b := strings.builder_make(0, len(f) + 12, context.temp_allocator)
	for i := 0; i < len(f); i += 1 {
		if f[i] == '%' && i + 1 < len(f) {
			switch f[i + 1] {
			case 'p':
				fmt.sbprintf(&b, "%d", pct)
				i += 1
				continue
			case 'v':
				fmt.sbprintf(&b, "%d", has_range ? val_i : i32(pct))
				i += 1
				continue
			case 'm':
				fmt.sbprintf(&b, "%d", has_range ? (max_i - min_i) : i32(100))
				i += 1
				continue
			}
		}
		strings.write_byte(&b, f[i])
	}
	return strings.to_string(b)
}

kde_progress :: proc(value: f32, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil, display: string = "",
                     height: f32 = 20, text_visible := true, busy := false, disabled := false,
                     config: KDE_Progress_Config = {}) {
	is_busy := busy || (config.has_range && config.minimum == 0 && config.maximum == 0)
	v: f32
	val_i: i32
	if config.has_range && config.maximum > config.minimum {
		val_i = clamp(i32(math.round(f64(value))), config.minimum, config.maximum)
		v = f32(f64(val_i - config.minimum) / f64(config.maximum - config.minimum))
	} else {
		v = math.is_nan(value) ? 0 : clamp(value, 0, 1)
	}
	p := style.palette
	accent := disabled ? p.disabled : kde_active_accent(p, ctx)
	label := display != "" ? display : kde_progress_format_text(v, val_i, config.minimum, config.maximum, config.has_range, config.format)

	if config.orientation == .Vertical {
		rim := p.ink; rim.a = 0.2
		if sati.open_box({width = sati.fixed(max(height, KDE_PROGRESS_THICKNESS)), height = sati.grow(), alignment = {.Center, .Center}}, id, ctx) {
			if sati.open_box({
				width = sati.fixed(KDE_PROGRESS_THICKNESS), height = sati.grow(),
				corner_radius = sati.corners(KDE_PROGRESS_THICKNESS * 0.5),
				color = kde_mix_srgb(p.window, p.ink, 0.14),
				border = {width = sati.insets(1), color = rim},
				clip = {vertical = true},
			}, ctx = ctx) {
				sati.draw_custom(kde_paint_progress_fill, KDE_Progress_Paint{
					vertical = true, is_busy = is_busy, inverted = config.inverted_appearance,
					v = v, now = sati.get_frame_time(ctx), accent = accent,
				}, .Background, ctx)
				if is_busy {sati.request_frame(ctx)}
				sati.close_box(ctx)
			}
			sati.close_box(ctx)
		}
		return
	}

	label_width: f32
	if text_visible && !is_busy {
		label_width = math.ceil(max(kde_text_width(label, style, ctx), kde_text_width("100%", style, ctx)))
	}
	if sati.box({width = sati.grow(), height = sati.fixed(height), layout_direction = .LeftToRight, child_gap = 4,
	        padding = {left = 2, right = 2}, alignment = {y = .Center}}, id, ctx) {
		if kde_progress_groove(sati.grow(), p.window, p.ink, 0.2, ctx, clip = true) {
			if is_busy {
				// Breeze indeterminate progress: 14px scrolling accent segment.
				sati.draw_custom(kde_paint_progress_fill, KDE_Progress_Paint{
					vertical = false, is_busy = true, inverted = config.inverted_appearance,
					v = v, now = sati.get_frame_time(ctx), accent = accent,
				}, .Background, ctx)
				sati.request_frame(ctx)
			} else if v > 0 {
				if config.inverted_appearance {
					sati.draw_custom(kde_paint_progress_fill, KDE_Progress_Paint{
						vertical = false, is_busy = false, inverted = true,
						v = v, accent = accent,
					}, .Background, ctx)
				} else if sati.open_box({width = sati.percent(v), height = sati.grow(), clip = {horizontal = true}}, ctx = ctx) {
					if kde_progress_groove(sati.grow(KDE_PROGRESS_THICKNESS), p.window, accent, 1, ctx) {sati.close_box(ctx)}
					sati.close_box(ctx)
				}
			}
			sati.close_box(ctx)
		}
		if text_visible && !is_busy {
			if sati.box({width = sati.fixed(label_width), height = sati.grow(), alignment = {.Center, .Center}}, ctx = ctx) {
				kde_text(label, style, ctx, disabled ? p.disabled : p.ink)
			}
		}
	}
}

KDE_Tab :: struct {
	key:           u64,
	label:         string,
	width:         f32,
	icon:          sati.Image_Handle,
	disabled:      bool,
	closable:      bool, // Per-tab override or enabled globally via KDE_Tab_Config.closable
	overlay_color: sati.Color,
}

KDE_Tab_Config :: struct {
	movable:         bool,
	closable:        bool, // QTabBar::tabsClosable
	document_mode:   bool,
	drag_distance:   f32, // QApplication::startDragDistance() on the reference desktop: 10.
	handle_ctrl_tab: bool, // Ctrl+Tab / Ctrl+Shift+Tab wraps across enabled tabs
}

KDE_TABS :: KDE_Tab_Config{drag_distance = 10}

@(private)
KDE_Tab_Drag :: struct {
	phase: enum {Idle, Pressed, Dragging},
	key: u64,
	origin: [2]f32,
}

@(private)
KDE_Tab_Motion :: struct {
	offset: f32,
	start, duration: f64,
}

@(private)
kde_tab_x :: proc(items: []KDE_Tab, index: int) -> f32 {
	x: f32
	for tab in items[:index] {x += tab.width}
	return x
}

@(private)
kde_tab_at :: proc(items: []KDE_Tab, position: f32) -> int {
	x := position
	for tab, i in items {
		if x >= 0 && x < tab.width {return i}
		x -= tab.width
	}
	return -1
}

@(private)
kde_tab_offset :: proc(anim: ^KDE_Tab_Motion, now: f64) -> f32 {
	if anim == nil || anim.duration <= 0 {return 0}
	t := clamp(f32((now - anim.start) / anim.duration), 0, 1)
	ease := t < .5 ? 2*t*t : 1 - 2*(1-t)*(1-t)
	return anim.offset * (1 - ease)
}

@(private)
kde_tab_motion :: proc(strip: sati.Element_ID, key: u64, ctx: ^sati.Context) -> ^KDE_Tab_Motion {
	motion, _ := sati.element_state(KDE_Tab_Motion, sati.child_id(strip, "motion", key, ctx), ctx)
	return motion
}

// Horizontal, left-to-right north tabs. The caller owns order and selection;
// keys must be stable and unique, and widths are logical units.
// Returns (selection_changed, tab_moved, closed_key) where closed_key != 0 when a tab's close button was clicked.
kde_tabs :: proc(items: []KDE_Tab, selected: ^u64, style: KDE_Style, config: KDE_Tab_Config = KDE_TABS,
                 id: sati.ID = {}, ctx: ^sati.Context = nil) -> (changed, moved: bool, closed_key: u64) {
	if len(items) == 0 || selected == nil {return}
	for tab in items {
		if !(tab.width > 0) || math.is_inf(tab.width) {return}
	}
	opened := sati.open_box({}, id, ctx)
	owner := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(owner, {
		captures_wheel      = true,
		captures_touch_drag = config.movable,
		touch_drag_axis     = .Horizontal,
	}, ctx) : sati.Response{}
	if !opened {return}
	defer sati.close_box(ctx)
	strip_width := kde_tab_x(items, len(items))
	if !sati.configure_box({width = sati.fixed(strip_width), height = sati.fixed(30), layout_direction = .LeftToRight, clip = {horizontal = true}}, ctx) {
		return
	}
	drag, _ := sati.element_state(KDE_Tab_Drag, owner, ctx)
	if drag == nil {return}
	bounds, has_bounds := sati.previous_bounds(owner, ctx)
	now := sati.get_frame_time(ctx)

	// Ctrl+Tab / Ctrl+Shift+Tab wraps across enabled tabs (QTabWidget).
	if config.handle_ctrl_tab && drag.phase == .Idle {
		ctrl_dir := 0
		if sati.shortcut_pressed(.Tab, {.Ctrl, .Shift}, ctx) {ctrl_dir = -1}
		else if sati.shortcut_pressed(.Tab, {.Ctrl}, ctx)    {ctrl_dir = 1}
		if ctrl_dir != 0 {
			cur_i := -1
			for tab, i in items {if tab.key == selected^ {cur_i = i; break}}
			if cur_i >= 0 {
				for step in 1 ..= len(items) {
					j := (cur_i + ctrl_dir * step) %% len(items)
					if !items[j].disabled {
						if selected^ != items[j].key {selected^ = items[j].key; changed = true}
						break
					}
				}
			}
		}
	}

	if resp.wheel_delta.y != 0 && drag.phase == .Idle {
		dir := resp.wheel_delta.y > 0 ? -1 : 1
		for tab, i in items {
			if tab.key != selected^ {continue}
			for j := i + dir; j >= 0 && j < len(items); j += dir {
				if !items[j].disabled {selected^ = items[j].key; changed = true; break}
			}
			break
		}
	}

	// Hit-test close button on press before starting tab selection/drag.
	close_hit_tab := -1
	if has_bounds && resp.middle_pressed {
		px := resp.middle_origin.x - bounds.x
		i := kde_tab_at(items, px)
		if i >= 0 && !items[i].disabled && (config.closable || items[i].closable) {
			closed_key = items[i].key
			sati.request_frame(ctx)
		}
	}
	if has_bounds && resp.pressed {
		px := resp.press_origin.x - bounds.x
		py := resp.press_origin.y - bounds.y
		i := kde_tab_at(items, px)
		if i >= 0 && !items[i].disabled {
			tab_closable := config.closable || items[i].closable
			tab_right := kde_tab_x(items, i) + items[i].width
			if tab_closable && px >= tab_right - 22 && px <= tab_right - 4 && py >= 6 && py <= 24 {
				close_hit_tab = i
				closed_key = items[i].key
				sati.request_frame(ctx)
			} else {
				changed = selected^ != items[i].key
				selected^ = items[i].key
				if changed {sati.request_frame(ctx)}
				if config.movable {
					drag^ = {.Pressed, selected^, resp.press_origin}
				}
			}
		}
	}
	_ = close_hit_tab

	dragged := -1
	if drag.phase != .Idle {
		for tab, i in items {
			if tab.key == drag.key {dragged = i; break}
		}
		if dragged < 0 || !config.movable || (!resp.captured && !resp.released) || sati.shortcut_pressed(.Escape, {}, ctx) {
			drag^ = {}
		}
	}
	if drag.phase != .Idle && has_bounds {
		// qtbase v6.12.1 qtabbar.cpp: start beyond the Manhattan drag
		// distance; test the leading/trailing edge of the translated tab.
		delta := resp.pointer_position - drag.origin
		if drag.phase == .Pressed && resp.held && abs(delta.x) + abs(delta.y) > config.drag_distance {
			drag.phase = .Dragging
		}
		if drag.phase == .Dragging && resp.held {
			item := items[dragged]
			left := kde_tab_x(items, dragged)
			dir := delta.x < 0 ? -1 : 1
			edge := left + delta.x + (dir > 0 ? item.width - 1 : 0)
			over := kde_tab_at(items, edge)
			if over >= 0 && over != dragged && abs(delta.x) > items[over].width/2 {
				for i := dragged; i != over; i += dir {
					other := items[i+dir]
					if anim := kde_tab_motion(owner, other.key, ctx); anim != nil {
						offset := kde_tab_offset(anim, now)
						anim^ = {offset + f32(dir)*item.width, now, .25}
					}
					items[i], items[i+dir] = other, item
					drag.origin.x += f32(dir)*other.width
				}
				dragged = over
				moved = true
			}
		}
		if resp.released {
			if drag.phase == .Dragging {
				if anim := kde_tab_motion(owner, drag.key, ctx); anim != nil {
					offset := resp.pointer_position.x - drag.origin.x
					anim^ = {offset, now, f64(min(abs(offset)/items[dragged].width, 1))*.25}
				}
			}
			drag^ = {}
		}
	}
	if sati.get_focus(ctx) == owner && drag.phase == .Idle {
		dir := 0
		if sati.key_pressed(.Left, owner, ctx = ctx)  {dir = -1}
		if sati.key_pressed(.Right, owner, ctx = ctx) {dir = 1}
		if sati.key_pressed(.Home, owner, ctx = ctx) {
			for tab in items {
				if !tab.disabled {
					if selected^ != tab.key {selected^ = tab.key; changed = true}
					break
				}
			}
		} else if sati.key_pressed(.End, owner, ctx = ctx) {
			for j := len(items) - 1; j >= 0; j -= 1 {
				if !items[j].disabled {
					if selected^ != items[j].key {selected^ = items[j].key; changed = true}
					break
				}
			}
		} else if dir != 0 {
			for tab, i in items {
				if tab.key != selected^ {continue}
				for j := i+dir; j >= 0 && j < len(items); j += dir {
					if !items[j].disabled {selected^ = items[j].key; changed = true; break}
				}
				break
			}
		}
	}

	x: f32
	hovered := -1
	ptr_local := has_bounds ? (resp.pointer_position - [2]f32{bounds.x, bounds.y}) : [2]f32{-1, -1}
	if has_bounds && resp.hovered {
		hovered = kde_tab_at(items, ptr_local.x)
	}
	for tab, i in items {
		// Register the element state even when stationary so release and
		// neighbor animations keep a stable slot across the reordered frame.
		offset := kde_tab_offset(kde_tab_motion(owner, tab.key, ctx), now)
		following := drag.phase == .Dragging && drag.key == tab.key
		if following {offset = resp.pointer_position.x - drag.origin.x}
		if offset != 0 && !following {sati.request_frame(ctx)}
		active := tab.key == selected^
		p := style.palette
		fill := active ? p.group : (config.document_mode ? p.window : p.inactive_tab)
		if !active && !tab.disabled && i == hovered && drag.phase == .Idle {
			fill = kde_mix_srgb(fill, kde_hover_color(p), 0.2)
		}
		tab_closable := config.closable || tab.closable
		if sati.rich_box({
			width = sati.fixed(tab.width), height = sati.fixed(30), layout_direction = .LeftToRight,
			alignment = {x = .Center, y = .Center}, child_gap = 4, padding = {left = 6, right = 6},
			floating = {anchor = .Parent, offset = {x+offset, 0}, z_index = following ? 3 : active ? 2 : 1, inherit_clip = true},
			color = fill, overlay_color = tab.overlay_color,
			corner_radius = {top_left = active || i == 0 ? 5 : 0, top_right = active || i == len(items)-1 ? 5 : 0},
			border = active ? []sati.Border{{width = {left = 1, right = 1, top = 1}, color = p.outline},
			                            {width = {top = 3}, color = p.accent}} : []sati.Border{{width = {bottom = 1}, color = p.outline}},
		}, sati.child_id(owner, "tab", tab.key, ctx), ctx) {
			if tab.icon != sati.INVALID_IMAGE_HANDLE {
				kde_icon(tab.icon, 16, ctx, tab.disabled ? 0.45 : 1)
			}
			kde_text(tab.label, style, ctx, tab.disabled ? p.disabled : p.ink)
			if tab_closable && !tab.disabled {
				close_hov := i == hovered && ptr_local.x >= x + tab.width - 22 && ptr_local.x <= x + tab.width - 4 && ptr_local.y >= 6 && ptr_local.y <= 24
				x_col := close_hov ? kde_hover_color(p) : p.disabled
				if sati.box({width = sati.fixed(14), height = sati.fixed(14), alignment = {.Center, .Center}}, ctx = ctx) {
					sati.draw_line({3, 3}, {11, 11}, x_col, 1.2, false, .Local, ctx)
					sati.draw_line({11, 3}, {3, 11}, x_col, 1.2, false, .Local, ctx)
				}
			}
		}
		x += tab.width
	}
	return
}

kde_widget_palette :: proc(p: KDE_Palette) -> sati.Theme_Palette {
	return {
		color_background = p.window, color_recessed = p.group, color_input = p.view,
		color_sidebar = p.group, color_header = p.header.a > 0 ? p.header : p.window, color_menu = p.view, color_surface = p.group,
		color_hovered = p.selection, color_pressed = p.selection, color_line = p.outline,
		color_border = p.outline, color_border_hovered = p.accent, color_menu_border = p.outline,
		color_text = p.ink, color_text_bright = p.ink, color_text_secondary = p.ink,
		color_text_muted = p.disabled, color_text_subtle = p.disabled, color_text_disabled = p.disabled,
		color_accent = p.accent, color_primary = p.window, color_primary_hovered = p.selection,
		color_primary_pressed = p.selection, color_accent_border = p.accent, color_accent_text = p.ink,
		color_selected = p.selection, color_selected_border = p.accent,
		color_selection_inactive = p.selection, color_focus_border = p.accent, color_text_selection = p.selection,
		color_scroll_thumb = p.accent,
	}
}

KDE_Slider_Tick_Position :: enum {
	No_Ticks,
	Ticks_Above,
	Ticks_Below,
	Ticks_Both_Sides,
}

KDE_Slider_Config :: struct {
	orientation:         sati.Slider_Orientation, // .Horizontal (default) or .Vertical
	inverted_appearance: bool,
	inverted_controls:   bool,
	no_tracking:         bool, // false (default) = live updates during drag; true = commit on release
	tick_position:       KDE_Slider_Tick_Position,
	tick_interval:       i32, // 0 defaults to page_step
}

@(private)
KDE_Slider_Gesture :: struct {
	mode:         enum {Idle, Thumb, Middle_Thumb, Page},
	click_offset: f32,
	page_delta:   i32,
	press_value:  i32,
	drag_value:   i32,
	next_repeat:  f64,
	wheel_accum:  f32,
}

@(private)
kde_apply_range_wheel :: proc(
	accum: ^f32,
	value: ^i32,
	minimum, maximum, single_step, page_step: i32,
	resp: sati.Response,
	inverted_controls := false,
	wrapping := false,
) {
	delta := resp.wheel_delta.y != 0 ? resp.wheel_delta.y : -resp.wheel_delta.x
	if delta == 0 {return}
	if inverted_controls {delta = -delta}
	if (.Ctrl in resp.wheel_modifiers) || (.Shift in resp.wheel_modifiers) {
		step := i32(delta > 0 ? page_step : -page_step)
		value^ = kde_slider_step(value^, step, minimum, maximum, wrapping)
		accum^ = 0
		return
	}
	// QAbstractSlider::scrollByDelta: wheelScrollLines (3) * singleStep, clamped to [-pageStep, pageStep].
	raw := accum^ + delta * f32(3 * single_step)
	steps := i32(math.trunc(f64(raw)))
	accum^ = raw - f32(steps)
	if steps != 0 {
		clamped := clamp(steps, -page_step, page_step)
		value^ = kde_slider_step(value^, clamped, minimum, maximum, wrapping)
	}
}

@(private)
kde_slider_step :: proc(value, delta, minimum, maximum: i32, wrapping := false) -> i32 {
	if wrapping && maximum > minimum {
		// QDial wrapping: minimum and maximum coincide on the circle, so wrap modulo (max - min)
		// while preserving an exact landing on maximum when stepping upward.
		span := i64(maximum) - i64(minimum)
		raw := i64(value) + i64(delta)
		if delta > 0 && raw == i64(maximum) {return maximum}
		return i32(i64(minimum) + ((raw - i64(minimum)) %% span))
	}
	return i32(clamp(i64(value) + i64(delta), i64(minimum), i64(maximum)))
}

@(private)
kde_slider_value_at :: proc(left, travel: f32, minimum, maximum: i32, inverted := false) -> i32 {
	fraction := f64(clamp(left / travel, 0, 1))
	if inverted {fraction = 1 - fraction}
	return i32(f64(minimum) + math.round(fraction * (f64(maximum) - f64(minimum))))
}

// Breeze QSlider: horizontal/vertical, 20-unit handle + 6-unit groove, page-step repeat stopping at
// pressValue (qslider.cpp:354), middle-click absolute seek, tickmarks, invertedAppearance/Controls, no_tracking.
kde_slider :: proc(value: ^i32, minimum, maximum: i32, style: KDE_Style, page_step: i32 = 10,
                   id: sati.ID = {}, ctx: ^sati.Context = nil, single_step: i32 = 1, disabled := false,
                   config: KDE_Slider_Config = {}) -> bool {
	if value == nil || maximum <= minimum || page_step < 0 {return false}
	vertical := config.orientation == .Vertical
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {
		disabled            = disabled,
		captures_wheel      = true,
		captures_touch_drag = true,
		touch_drag_axis     = vertical ? .Vertical : .Horizontal,
	}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	has_ticks := config.tick_position != .No_Ticks
	cross_dim: f32 = has_ticks ? 28 : 20
	if .Touch_Screen in sati.get_platform_capabilities(ctx) {
		cross_dim = max(cross_dim, 32)
	}
	if vertical {
		if !sati.configure_box({width = sati.fixed(cross_dim), height = sati.grow(min = 20)}, ctx) {return false}
	} else {
		if !sati.configure_box({width = sati.grow(min = 20), height = sati.fixed(cross_dim)}, ctx) {return false}
	}
	state, _ := sati.element_state(KDE_Slider_Gesture, elem, ctx)
	if state == nil {return false}
	bounds, known := sati.previous_bounds(elem, ctx)
	p := style.palette
	old := value^
	range := f64(maximum) - f64(minimum)
	// Vertical QSlider has minimum at bottom unless inverted_appearance is true.
	visual_inv := vertical ? !config.inverted_appearance : config.inverted_appearance
	now := sati.get_frame_time(ctx)

	pick_axis :: proc(pt: [2]f32, b: sati.Bounds, vert: bool) -> f32 {
		return vert ? (pt.y - b.y) : (pt.x - b.x)
	}
	pick_cross :: proc(pt: [2]f32, b: sati.Bounds, vert: bool) -> f32 {
		return vert ? (pt.x - b.x) : (pt.y - b.y)
	}

	if !disabled {
		if known {
			major_len := vertical ? bounds.height : bounds.width
			travel := max(major_len - 20, 1)
			display_val := (config.no_tracking && (state.mode == .Thumb || state.mode == .Middle_Thumb)) ? state.drag_value : clamp(value^, minimum, maximum)
			val_frac := (f64(clamp(display_val, minimum, maximum)) - f64(minimum)) / range
			if visual_inv {val_frac = 1 - val_frac}
			handle_left := f32(math.round(val_frac * f64(travel)))

			if resp.middle_pressed && !resp.captured && !resp.pressed {
				pos := math.round(pick_axis(resp.middle_origin, bounds, vertical))
				v := kde_slider_value_at(pos - 9, travel, minimum, maximum, visual_inv)
				if !config.no_tracking {value^ = v}
				vf := (f64(v) - f64(minimum)) / range
				if visual_inv {vf = 1 - vf}
				left := f32(math.round(vf * f64(travel)))
				state^ = {mode = .Middle_Thumb, click_offset = pos - left, drag_value = v}
				sati.set_focus(elem, false, ctx)
			} else if resp.pressed && state.mode != .Middle_Thumb && !resp.middle_held {
				pos := pick_axis(resp.press_origin, bounds, vertical)
				if pos >= handle_left && pos < handle_left + 20 {
					state^ = {mode = .Thumb, click_offset = pos - handle_left, drag_value = clamp(value^, minimum, maximum)}
				} else {
					// Jump thumb center (radius 10px) directly to cursor and begin dragging immediately.
					v := kde_slider_value_at(pos - 10, travel, minimum, maximum, visual_inv)
					if !config.no_tracking {value^ = v}
					state^ = {mode = .Thumb, click_offset = 10, drag_value = v}
				}
			}
			switch state.mode {
			case .Idle:
			case .Thumb:
				if resp.captured || resp.released {
					pos := pick_axis(resp.pointer_position, bounds, vertical) - state.click_offset
					v := kde_slider_value_at(pos, travel, minimum, maximum, visual_inv)
					state.drag_value = v
					if !config.no_tracking || resp.released || !resp.captured {value^ = v}
				}
				if !resp.captured {state.mode = .Idle}
			case .Middle_Thumb:
				if resp.middle_held || resp.middle_released {
					pos := math.round(pick_axis(resp.middle_position, bounds, vertical)) - state.click_offset
					v := kde_slider_value_at(pos, travel, minimum, maximum, visual_inv)
					state.drag_value = v
					if !config.no_tracking || resp.middle_released || !resp.middle_held {value^ = v}
				}
				if !resp.middle_held {state.mode = .Idle}
			case .Page:
				if resp.captured {
					if now >= state.next_repeat {
						// QSlider stops page-repeating once thumb reaches or crosses pressValue.
						reached := (state.page_delta > 0 && value^ >= state.press_value) ||
						           (state.page_delta < 0 && value^ <= state.press_value)
						if reached {
							state.mode = .Idle
						} else {
							next := kde_slider_step(value^, state.page_delta, minimum, maximum)
							if next == value^ {state.mode = .Idle}
							else {value^ = next; state.next_repeat = now + .05}
						}
					}
					if state.mode == .Page {sati.schedule_frame_in(f32(state.next_repeat - now), ctx)}
				} else {
					state.mode = .Idle
				}
			}
		}
		kde_apply_range_wheel(&state.wheel_accum, value, minimum, maximum, max(single_step, 1), max(page_step, 1), resp, config.inverted_controls)
		kde_range_key(value, minimum, maximum, max(single_step, 0), max(page_step, 0), elem, ctx, config.inverted_controls, false)
	}
	value^ = clamp(value^, minimum, maximum)
	draw_val := (config.no_tracking && (state.mode == .Thumb || state.mode == .Middle_Thumb)) ? state.drag_value : value^
	draw_frac := (f64(draw_val) - f64(minimum)) / range
	if visual_inv {draw_frac = 1 - draw_frac}

	handle_hovered := false
	if !disabled && known && resp.hovered {
		prev_major := vertical ? bounds.height : bounds.width
		prev_travel := max(prev_major - 20, 1)
		prev_cross_mid := (vertical ? bounds.width : bounds.height) * 0.5
		prev_center := 10 + f32(math.round(draw_frac * f64(prev_travel)))
		prev_handle := vertical ? [2]f32{prev_cross_mid, prev_center} : [2]f32{prev_center, prev_cross_mid}
		ptr := resp.pointer_position - [2]f32{bounds.x, bounds.y}
		handle_hovered = math.hypot(ptr.x - prev_handle.x, ptr.y - prev_handle.y) <= 10
	}
	sunken := !disabled && (state.mode == .Thumb || state.mode == .Middle_Thumb)
	btn_fill := disabled ? (p.disabled_button.a > 0 ? p.disabled_button : kde_srgb(0xe3e5e7)) : (p.button.a > 0 ? p.button : p.window)
	btn_rim := p.button.a > 0 ? kde_mix_srgb(btn_fill, disabled ? p.disabled : p.ink, 0.2) : p.outline
	hov_t := sati.animate_bool(sati.child_id(elem, "hov", ctx = ctx), handle_hovered || sunken || resp.focused, 100, ctx)
	target_col := (handle_hovered || sunken) ? kde_hover_color(p) : kde_focus_color(p)
	handle_outline := disabled ? btn_rim : kde_mix_srgb(btn_rim, target_col, hov_t)
	accent := kde_active_accent(p, ctx)

	paint_data := KDE_Slider_Paint{
		vertical      = vertical,
		visual_inv    = visual_inv,
		disabled      = disabled,
		sunken        = sunken,
		has_ticks     = has_ticks,
		tick_position = config.tick_position,
		tick_interval = config.tick_interval > 0 ? config.tick_interval : page_step,
		minimum       = minimum,
		maximum       = maximum,
		draw_frac     = draw_frac,
		unfilled_rim  = kde_mix_srgb(p.window, p.ink, 0.2),
		unfilled_fill = kde_mix_srgb(p.window, p.ink, 0.14),
		accent        = accent,
		accent_inner  = kde_mix_srgb(p.window, accent, 0.7),
		tick_col      = kde_alpha(p.ink, 0.35),
		btn_fill      = btn_fill,
		handle_outline = handle_outline,
	}
	sati.draw_custom(kde_paint_slider_track, paint_data, .Background, ctx)
	sati.draw_custom(kde_paint_slider_handle, paint_data, .Foreground, ctx)
	return old != value^
}

@(private)
KDE_Slider_Paint :: struct {
	vertical, visual_inv, disabled, sunken, has_ticks: bool,
	tick_position: KDE_Slider_Tick_Position,
	tick_interval, minimum, maximum: i32,
	draw_frac: f64,
	unfilled_rim, unfilled_fill, accent, accent_inner, tick_col, btn_fill, handle_outline: sati.RGBA,
}

@(private)
kde_paint_slider_track :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, data: rawptr) {
	d := cast(^KDE_Slider_Paint)data
	major_len := d.vertical ? bounds.height : bounds.width
	travel := max(major_len - 20, 1)
	cross_mid := (d.vertical ? bounds.width : bounds.height) * 0.5
	center_major := 10 + f32(math.round(d.draw_frac * f64(travel)))
	groove_len := max(major_len - 4, 0)
	if d.vertical {
		gx := cross_mid - 3
		sati.paint_canvas_rect(canvas, {gx, 2, 6, groove_len}, d.unfilled_rim, sati.corners(3))
		if groove_len > 2 {sati.paint_canvas_rect(canvas, {gx + 1, 3, 4, groove_len - 2}, d.unfilled_fill, sati.corners(2))}
		if !d.disabled {
			if d.visual_inv {
				fh := clamp(major_len - 2 - center_major, 0, groove_len)
				if fh > 0 {
					sati.paint_canvas_rect(canvas, {gx, center_major, 6, fh}, d.accent, sati.corners(3))
					if fh > 2 {sati.paint_canvas_rect(canvas, {gx + 1, center_major + 1, 4, fh - 2}, d.accent_inner, sati.corners(2))}
				}
			} else {
				fh := clamp(center_major - 2, 0, groove_len)
				if fh > 0 {
					sati.paint_canvas_rect(canvas, {gx, 2, 6, fh}, d.accent, sati.corners(3))
					if fh > 2 {sati.paint_canvas_rect(canvas, {gx + 1, 3, 4, fh - 2}, d.accent_inner, sati.corners(2))}
				}
			}
		}
	} else {
		gy := cross_mid - 3
		sati.paint_canvas_rect(canvas, {2, gy, groove_len, 6}, d.unfilled_rim, sati.corners(3))
		if groove_len > 2 {sati.paint_canvas_rect(canvas, {3, gy + 1, groove_len - 2, 4}, d.unfilled_fill, sati.corners(2))}
		if !d.disabled {
			if d.visual_inv {
				fw := clamp(major_len - 2 - center_major, 0, groove_len)
				if fw > 0 {
					sati.paint_canvas_rect(canvas, {center_major, gy, fw, 6}, d.accent, sati.corners(3))
					if fw > 2 {sati.paint_canvas_rect(canvas, {center_major + 1, gy + 1, fw - 2, 4}, d.accent_inner, sati.corners(2))}
				}
			} else if center_major > 2 {
				fw := clamp(center_major - 2, 0, groove_len)
				sati.paint_canvas_rect(canvas, {2, gy, fw, 6}, d.accent, sati.corners(3))
				if fw > 2 {sati.paint_canvas_rect(canvas, {3, gy + 1, fw - 2, 4}, d.accent_inner, sati.corners(2))}
			}
		}
	}
	if d.has_ticks {
		range := f64(d.maximum) - f64(d.minimum)
		for tv := i64(d.minimum); tv <= i64(d.maximum); tv += i64(d.tick_interval) {
			tf := (f64(tv) - f64(d.minimum)) / range
			if d.visual_inv {tf = 1 - tf}
			tp := 10 + f32(math.round(tf * f64(travel)))
			if d.tick_position == .Ticks_Above || d.tick_position == .Ticks_Both_Sides {
				if d.vertical {sati.paint_canvas_line(canvas, {0, tp}, {4, tp}, d.tick_col, 1, false)}
				else          {sati.paint_canvas_line(canvas, {tp, 0}, {tp, 4}, d.tick_col, 1, false)}
			}
			if d.tick_position == .Ticks_Below || d.tick_position == .Ticks_Both_Sides {
				if d.vertical {sati.paint_canvas_line(canvas, {bounds.width - 4, tp}, {bounds.width, tp}, d.tick_col, 1, false)}
				else          {sati.paint_canvas_line(canvas, {tp, bounds.height - 4}, {tp, bounds.height}, d.tick_col, 1, false)}
			}
		}
	}
}

@(private)
kde_paint_slider_handle :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, data: rawptr) {
	d := cast(^KDE_Slider_Paint)data
	major_len := d.vertical ? bounds.height : bounds.width
	travel := max(major_len - 20, 1)
	cross_mid := (d.vertical ? bounds.width : bounds.height) * 0.5
	center_major := 10 + f32(math.round(d.draw_frac * f64(travel)))
	handle_pt := d.vertical ? [2]f32{cross_mid, center_major} : [2]f32{center_major, cross_mid}
	if !d.disabled && !d.sunken {
		sati.paint_canvas_circle(canvas, handle_pt + {0, 1}, 8.5, sati.RGBA{0, 0, 0, 0.125})
	}
	sati.paint_canvas_circle(canvas, handle_pt, 8.5, d.btn_fill)
	sati.paint_canvas_circle(canvas, handle_pt, 8.5, d.handle_outline, 1)
}

KDE_Rating_Icons :: struct {selected, unselected, preview: sati.Image_Handle}

KDE_Rating_Config :: struct {
	half_steps: bool, // KF6 KRatingWidget::setHalfStepsEnabled (max = count * 2)
	read_only:  bool,
	disabled:   bool,
}

// KDE Frameworks 6.32 KRatingWidget: whole-star or half-star mode, hover preview,
// click-to-set/clear, and Left/Right/Up/Down/Home/End keyboard support.
kde_rating :: proc(value: ^int, count: int, size: f32, icons: KDE_Rating_Icons,
                   id: sati.ID = {}, ctx: ^sati.Context = nil, config: KDE_Rating_Config = {}) -> bool {
	if value == nil || count <= 0 || !(size > 0) || math.is_inf(size) {return false}
	max_rating := config.half_steps ? count * 2 : count
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {
		disabled            = config.disabled,
		captures_touch_drag = !config.read_only,
		touch_drag_axis     = .Horizontal,
	}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	w := size * f32(count)
	if !sati.configure_box({width = sati.fixed(w), height = sati.fixed(size), layout_direction = .LeftToRight}, ctx) {return false}

	old := clamp(value^, 0, max_rating)
	value^ = old
	hover := -1
	if !config.disabled && !config.read_only {
		if bounds, ok := sati.previous_bounds(elem, ctx); ok && (resp.hovered || resp.pressed || resp.captured) {
			point := (resp.pressed && !resp.captured ? resp.press_origin : resp.pointer_position) - [2]f32{bounds.x, bounds.y}
			if (resp.captured || (point.x >= 0 && point.x < w && point.y >= 0 && point.y < size)) {
				if config.half_steps {
					hover = clamp(int(point.x / (size * 0.5) + 0.5), 0, max_rating)
				} else {
					hover = clamp(int(point.x / size + 0.5), 0, max_rating)
				}
			}
		}
		if resp.pressed && hover >= 0 {
			value^ = hover == value^ ? 0 : hover
		} else if resp.captured && hover >= 0 {
			value^ = hover
		}
		if sati.get_focus(ctx) == elem {
			if sati.key_pressed(.Right, elem, ctx = ctx) || sati.key_pressed(.Up, elem, ctx = ctx) {
				value^ = min(value^ + 1, max_rating)
			} else if sati.key_pressed(.Left, elem, ctx = ctx) || sati.key_pressed(.Down, elem, ctx = ctx) {
				value^ = max(value^ - 1, 0)
			} else if sati.key_pressed(.Home, elem, ctx = ctx) {
				value^ = 0
			} else if sati.key_pressed(.End, elem, ctx = ctx) {
				value^ = max_rating
			}
		}
	}

	rating := clamp(value^, 0, max_rating)
	solid, preview := rating, rating
	if hover >= 0 {solid, preview = min(hover, rating), max(hover, rating)}
	step := config.half_steps ? 2 : 1
	opacity: f32 = config.disabled ? 0.45 : 1
	for i in 0 ..< count {
		threshold := (i + 1) * step
		half_threshold := threshold - 1
		icon := icons.unselected
		if solid >= threshold {
			icon = icons.selected
		} else if config.half_steps && solid >= half_threshold {
			icon = icons.preview != sati.INVALID_IMAGE_HANDLE ? icons.preview : icons.selected
		} else if preview >= threshold || (config.half_steps && preview >= half_threshold) {
			icon = icons.preview
		}
		kde_icon(icon, size, ctx, opacity)
	}
	if old != value^ {sati.request_frame(ctx)}
	return old != value^
}

@(private)
kde_range_key :: proc(value: ^i32, minimum, maximum, single_step, page_step: i32, id: sati.Element_ID, ctx: ^sati.Context,
                      inverted_controls := false, wrapping := false) {
	if sati.get_focus(ctx) != id {return}
	sign: i32 = inverted_controls ? -1 : 1
	if sati.key_pressed(.Left, id, ctx = ctx) || sati.key_pressed(.Down, id, ctx = ctx) {
		value^ = kde_slider_step(value^, -single_step * sign, minimum, maximum, wrapping)
	}
	if sati.key_pressed(.Right, id, ctx = ctx) || sati.key_pressed(.Up, id, ctx = ctx) {
		value^ = kde_slider_step(value^, single_step * sign, minimum, maximum, wrapping)
	}
	if sati.key_pressed(.Page_Down, id, ctx = ctx) {value^ = kde_slider_step(value^, -page_step * sign, minimum, maximum, wrapping)}
	if sati.key_pressed(.Page_Up, id, ctx = ctx) {value^ = kde_slider_step(value^, page_step * sign, minimum, maximum, wrapping)}
	if sati.key_pressed(.Home, id, ctx = ctx) {value^ = minimum}
	if sati.key_pressed(.End, id, ctx = ctx) {value^ = maximum}
}

KDE_Dial_Config :: struct {
	inverted_appearance: bool,
	inverted_controls:   bool,
	no_tracking:         bool,
}

@(private)
kde_dial_value_at :: proc(point: [2]f32, bounds: sati.Bounds, minimum, maximum: i32, wrapping := false, inverted := false) -> i32 {
	x := f64(point.x - bounds.x - bounds.width*.5)
	y := f64(bounds.y + bounds.height*.5 - point.y)
	angle := math.atan2(y, x)
	if angle < -math.PI/2 {angle += 2*math.PI}
	fraction: f64
	if wrapping {
		fraction = clamp((3*math.PI/2 - angle)/(2*math.PI), 0, 1)
	} else {
		fraction = clamp((4*math.PI/3 - angle)/(5*math.PI/3), 0, 1)
	}
	if inverted {fraction = 1 - fraction}
	return i32(f64(minimum) + math.floor(.5 + (f64(maximum)-f64(minimum))*fraction))
}

@(private)
KDE_Dial_State :: struct {
	wheel_accum: f32,
	drag_value:  i32,
	dragging:    bool,
}

// Qt's dial mapping. Breeze reserves 20 px for the handle and paints a two-pass
// 6 px groove; Breeze deliberately omits tickmarks even when notchesVisible=true.
kde_dial :: proc(value: ^i32, minimum, maximum: i32, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil,
                 wrapping := false, single_step: i32 = 1, page_step: i32 = 10, disabled := false,
                 config: KDE_Dial_Config = {}) -> bool {
	if value == nil || maximum <= minimum {return false}
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {disabled = disabled, captures_wheel = true, captures_touch_drag = true}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	if !sati.configure_box({width = sati.grow(), height = sati.fixed(100)}, ctx) {return false}
	bounds, known := sati.previous_bounds(elem, ctx)
	dstate, _ := sati.element_state(KDE_Dial_State, elem, ctx)

	old := value^
	if !disabled {
		if known && (resp.pressed || resp.captured || resp.released) {
			v := kde_dial_value_at(resp.pointer_position, bounds, minimum, maximum, wrapping, config.inverted_appearance)
			if dstate != nil {
				dstate.drag_value = v
				dstate.dragging = resp.captured && !resp.released
			}
			if !config.no_tracking || resp.released || !resp.captured {value^ = v}
		} else if dstate != nil {
			dstate.dragging = false
		}
		if dstate != nil {
			kde_apply_range_wheel(&dstate.wheel_accum, value, minimum, maximum, max(single_step, 1), max(page_step, 1), resp, config.inverted_controls, wrapping)
		}
		kde_range_key(value, minimum, maximum, max(single_step, 1), max(page_step, 1), elem, ctx, config.inverted_controls, wrapping)
	}
	value^ = clamp(value^, minimum, maximum)
	draw_val := (config.no_tracking && dstate != nil && dstate.dragging) ? dstate.drag_value : value^

	fraction := f32((f64(draw_val) - f64(minimum))/(f64(maximum) - f64(minimum)))
	if config.inverted_appearance {fraction = 1 - fraction}
	start := f32(wrapping ? math.PI/2 : 2*math.PI/3)
	span := f32(wrapping ? 2*math.PI : 5*math.PI/3)
	angle := start + span*fraction
	p := style.palette

	handle_hovered := false
	if !disabled && known && resp.hovered {
		prev_r := min(bounds.width, bounds.height)*.5 - 10
		if prev_r > 0 {
			prev_center := [2]f32{bounds.width*.5, bounds.height*.5}
			prev_handle := prev_center + prev_r*[2]f32{math.cos(angle), math.sin(angle)}
			ptr := resp.pointer_position - [2]f32{bounds.x, bounds.y}
			handle_hovered = math.hypot(ptr.x - prev_handle.x, ptr.y - prev_handle.y) <= 10
		}
	}
	sunken := !disabled && resp.captured
	btn_fill := disabled ? (p.disabled_button.a > 0 ? p.disabled_button : kde_srgb(0xe3e5e7)) : (p.button.a > 0 ? p.button : p.window)
	btn_rim := p.button.a > 0 ? kde_mix_srgb(btn_fill, disabled ? p.disabled : p.ink, 0.2) : p.outline
	hov_t := sati.animate_bool(sati.child_id(elem, "hov", ctx = ctx), handle_hovered || sunken || resp.focused, 100, ctx)
	target_col := (handle_hovered || sunken) ? kde_hover_color(p) : kde_focus_color(p)
	handle_outline := disabled ? btn_rim : kde_mix_srgb(btn_rim, target_col, hov_t)
	bg_fg := kde_mix_srgb(p.window, p.ink, 0.2)
	accent := kde_active_accent(p, ctx)

	paint_data := KDE_Dial_Paint{
		disabled       = disabled,
		sunken         = sunken,
		fraction       = fraction,
		start          = start,
		span           = span,
		angle          = angle,
		bg_fg          = bg_fg,
		bg_inner       = kde_mix_srgb(p.window, bg_fg, 0.5),
		accent         = accent,
		accent_inner   = kde_mix_srgb(p.window, accent, 0.5),
		btn_fill       = btn_fill,
		handle_outline = handle_outline,
	}
	sati.draw_custom(kde_paint_dial_groove, paint_data, .Background, ctx)
	sati.draw_custom(kde_paint_dial_handle, paint_data, .Foreground, ctx)
	return old != value^
}

@(private)
KDE_Dial_Paint :: struct {
	disabled, sunken: bool,
	fraction, start, span, angle: f32,
	bg_fg, bg_inner, accent, accent_inner, btn_fill, handle_outline: sati.RGBA,
}

@(private)
kde_paint_dial_groove :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, data: rawptr) {
	d := cast(^KDE_Dial_Paint)data
	radius := min(bounds.width, bounds.height) * 0.5 - 10
	if radius <= 0 {return}
	center := [2]f32{bounds.width * 0.5, bounds.height * 0.5}
	sati.paint_canvas_arc(canvas, center, radius, d.start, d.span, d.bg_fg, 6)
	sati.paint_canvas_arc(canvas, center, radius, d.start, d.span, d.bg_inner, 4)
	if !d.disabled && d.fraction > 0 {
		sati.paint_canvas_arc(canvas, center, radius, d.start, d.span * d.fraction, d.accent, 6)
		sati.paint_canvas_arc(canvas, center, radius, d.start, d.span * d.fraction, d.accent_inner, 4)
	}
}

@(private)
kde_paint_dial_handle :: proc(canvas: ^sati.Paint_Canvas, bounds: sati.Bounds, data: rawptr) {
	d := cast(^KDE_Dial_Paint)data
	radius := min(bounds.width, bounds.height) * 0.5 - 10
	if radius <= 0 {return}
	center := [2]f32{bounds.width * 0.5, bounds.height * 0.5}
	handle := center + radius * [2]f32{math.cos(d.angle), math.sin(d.angle)}
	if !d.disabled && !d.sunken {
		sati.paint_canvas_circle(canvas, handle + {0, 1}, 8.5, sati.RGBA{0, 0, 0, 0.125})
	}
	sati.paint_canvas_circle(canvas, handle, 8.5, d.btn_fill)
	sati.paint_canvas_circle(canvas, handle, 8.5, d.handle_outline, 1)
}

KDE_Key_Combination :: struct {
	key:       sati.Key,
	modifiers: sati.Modifiers,
}

KDE_Shortcut_Value :: struct {
	chords: [4]KDE_Key_Combination,
	count:  int,
}

KDE_Shortcut_Recorder :: struct {
	value:     KDE_Shortcut_Value,
	armed:     bool,
	first_key: sati.Key,
	deadline:  f64,
}

// Kept as a lightweight lifecycle hook; Sati's own input stream now supplies
// all key presses, key releases, and focus changes without an SDL event watch.
kde_shortcut_attach :: proc(recorder: ^KDE_Shortcut_Recorder, ctx: ^sati.Context = nil) -> bool {
	return recorder != nil
}

kde_shortcut_detach :: proc(recorder: ^KDE_Shortcut_Recorder) {
	if recorder == nil {return}
	kde_shortcut_blur(recorder)
}

// Call when the recorder is no longer submitted, e.g. on page navigation.
kde_shortcut_blur :: proc(recorder: ^KDE_Shortcut_Recorder) {
	if recorder == nil {return}
	recorder.armed = false
	recorder.deadline = 0
	recorder.first_key = .None
}

KDE_Shortcut_Config :: struct {
	max_sequence_length:  int, // 0 defaults to 4 (QKeySequenceEdit::maximumSequenceLength, clamped 1..4)
	clear_button_enabled: bool,
	disabled:             bool,
	read_only:            bool,
}

@(private)
kde_shortcut_apply :: proc(recorder: ^KDE_Shortcut_Recorder, event: sati.Key_Event, now: f64, max_len: int) {
	if !event.down {
		if recorder.first_key != .None && event.key == recorder.first_key {
			if recorder.value.count >= max_len {
				recorder.first_key, recorder.deadline = .None, 0
			} else {
				recorder.deadline = now + 1
			}
		}
		return
	}
	if event.repeat {return}
	mods := event.modifiers
	if event.key == .Tab && (mods == {} || mods == {.Shift}) {
		recorder.first_key, recorder.deadline = .None, 0
		return
	}
	// QKeySequenceEdit::keyPressEvent (qkeysequenceedit.cpp:337): Backspace when idle clears the sequence.
	if recorder.first_key == .None && event.key == .Backspace && mods == {} && recorder.value.count > 0 {
		recorder.value = {}
		return
	}
	if recorder.first_key == .None {
		recorder.value.count = 0
		recorder.first_key = event.key
	}
	if plat.is_modifier_key(event.key) || recorder.value.count >= max_len {return}
	recorder.value.chords[recorder.value.count] = {event.key, mods}
	recorder.value.count += 1
}

kde_shortcut_text :: proc(value: KDE_Shortcut_Value, allocator := context.temp_allocator) -> string {
	builder := strings.builder_make(allocator)
	for i in 0..<clamp(value.count, 0, len(value.chords)) {
		chord := value.chords[i]
		if i > 0 {strings.write_string(&builder, ", ")}
		if .Super in chord.modifiers {strings.write_string(&builder, "Meta+")}
		if .Ctrl in chord.modifiers {strings.write_string(&builder, "Ctrl+")}
		if .Alt in chord.modifiers {strings.write_string(&builder, "Alt+")}
		if .Shift in chord.modifiers {strings.write_string(&builder, "Shift+")}
		strings.write_string(&builder, plat.key_name(chord.key))
	}
	return strings.to_string(builder)
}

// Breeze QKeySequenceEdit: 1..4-chord recorder, 1s finish delay, Backspace clear, optional clear button, disabled/read_only.
kde_shortcut :: proc(recorder: ^KDE_Shortcut_Recorder, style: KDE_Style, id: sati.ID = {},
                     ctx: ^sati.Context = nil, config: KDE_Shortcut_Config = {}) -> (changed, pending: bool) {
	if recorder == nil {return}
	max_len := config.max_sequence_length > 0 ? clamp(config.max_sequence_length, 1, len(recorder.value.chords)) : len(recorder.value.chords)
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {disabled = config.disabled}, ctx) : sati.Response{}
	if !opened {return}
	defer sati.close_box(ctx)
	old := recorder.value
	now := sati.get_frame_time(ctx)
	lost_focus := false
	if recorder.armed && !config.disabled && !config.read_only {
		key_buf: [16]sati.Key_Event
		n_keys, lf := sati.consume_key_events(key_buf[:], true, ctx)
		lost_focus = lf
		for event in key_buf[:n_keys] {
			t := event.timestamp_ns > 0 ? f64(event.timestamp_ns) / 1e9 : now
			if recorder.deadline > 0 && t >= recorder.deadline {
				recorder.first_key, recorder.deadline = .None, 0
			}
			kde_shortcut_apply(recorder, event, t, max_len)
			if recorder.value.count >= max_len && recorder.deadline > 0 {
				recorder.first_key, recorder.deadline = .None, 0
			}
		}
	}
	if lost_focus || sati.get_focus(ctx) != elem || config.disabled || config.read_only {
		kde_shortcut_blur(recorder)
	} else {
		recorder.armed = true
		if recorder.deadline > 0 {
			if now >= recorder.deadline {
				recorder.first_key, recorder.deadline = .None, 0
			} else {
				sati.schedule_frame_in(f32(recorder.deadline - now), ctx)
			}
		}
	}
	pending = recorder.first_key != .None && recorder.value.count < max_len
	p := style.palette
	outline := config.disabled ? p.outline : (resp.focused ? kde_focus_color(p) : (resp.hovered ? kde_hover_color(p) : p.outline))
	if sati.configure_box({width = sati.grow(), height = sati.fixed(32), layout_direction = .LeftToRight, alignment = {y = .Center},
	                   padding = {left = 6, top = 1, right = 2, bottom = 1}, color = p.view, corner_radius = sati.corners(5),
	                   border = {width = sati.insets(1), color = outline}}, ctx) {
		if sati.box({width = sati.grow(), height = sati.grow(), alignment = {y = .Center}, clip = {horizontal = true}}, "label", ctx) {
			label := kde_shortcut_text(recorder.value)
			if pending && label != "" {label = fmt.tprintf("%s, ...", label)}
			if !pending && label == "" {label = "Press shortcut"}
			kde_text(label, style, ctx, (config.disabled || recorder.value.count == 0) ? p.disabled : p.ink)
		}
		if config.clear_button_enabled && !config.disabled && !config.read_only && recorder.value.count > 0 {
			copen := sati.open_box({}, "clear", ctx)
			cresp := copen ? sati.interact({}, {pointer_only = true, keep_focus = true, activate_on = .Press}, ctx) : sati.Response{}
			if copen {
				ccol := cresp.hovered ? kde_hover_color(p) : p.disabled
				if sati.configure_box({width = sati.fixed(20), height = sati.fixed(20), alignment = {.Center, .Center}}, ctx) {
					sati.draw_line({6, 6}, {14, 14}, ccol, 1.2, false, .Local, ctx)
					sati.draw_line({14, 6}, {6, 14}, ccol, 1.2, false, .Local, ctx)
				}
				sati.close_box(ctx)
				if cresp.pressed {
					recorder.value = {}
					recorder.first_key, recorder.deadline = .None, 0
					sati.request_frame(ctx)
				}
			}
		}
	}
	return old != recorder.value, pending
}

KDE_Date :: datetime.Date
KDE_Time :: struct {hour, minute, second, msec: int}

KDE_Date_Time_Config :: struct {
	min_date:          KDE_Date,
	max_date:          KDE_Date,
	min_time:          KDE_Time,
	max_time:          KDE_Time,
	has_min_time:      bool,
	has_max_time:      bool,
	wrapping:          bool,
	read_only:         bool,
	disabled:          bool,
	no_calendar_popup: bool, // false (default) = calendar dropdown; true = spin arrows
	use_24h:           Maybe(bool), // nil = infer from display_format or locale.time_format_short
	display_format:    string, // optional Qt format string e.g. "ddd MMM d yyyy", "HH:mm:ss.zzz"
	locale:            sati.Locale,
}

KDE_Calendar_Config :: struct {
	min_date:          KDE_Date,
	max_date:          KDE_Date,
	locale:            sati.Locale,
	show_week_numbers: Maybe(bool), // nil = !compact_calendar (Qt default ISOWeekNumbers)
	grid_visible:      bool,
	read_only:         bool,
	disabled:          bool,
}

KDE_Section_Editor :: struct {
	section:       int,
	digits:        int,
	typed:         int,
	wheel_rem:     f32,
	restore_focus: bool,
}

KDE_Date_Popup :: struct {
	open: bool,
	month: KDE_Date, // Always the first day of the displayed month.
	original: KDE_Date,
	header: enum {Calendar, Months, Year},
	year_draft, menu_draft: [dynamic]u8,
	compact_calendar: bool,
	year_has_focus: bool,
}

KDE_MIN_DATE :: KDE_Date{1752, 9, 14}
KDE_MAX_DATE :: KDE_Date{9999, 12, 31}

kde_local_date :: proc() -> (date: KDE_Date, ok: bool) {
	raw := libc.time(nil)
	if raw == libc.time_t(-1) {return}
	tm := libc.localtime(&raw)
	if tm == nil {return}
	return {i64(tm.tm_year) + 1900, i8(tm.tm_mon) + 1, i8(tm.tm_mday)}, true
}

@(private)
KDE_DT_Section_Kind :: enum u8 {
	None,
	Year,
	Month,
	Day,
	Hour_24,
	Hour_12,
	Minute,
	Second,
	Msec,
	Am_Pm,
}

@(private)
KDE_DT_Section :: struct {
	kind:   KDE_DT_Section_Kind,
	width:  int, // token repeat count: 1=M/d/h, 2=MM/dd/yy, 3=MMM/ddd/zzz, 4=MMMM/dddd/yyyy
	lower:  bool, // true for "ap"
	prefix: string, // literal separator before this section
}

@(private)
KDE_DT_Parsed_Format :: struct {
	sections: [8]KDE_DT_Section,
	count:    int,
	suffix:   string, // trailing literal after last section
	is_24h:   bool,
}

// Parses Qt QDateTimeEdit format strings (yyyy, yy, MMMM, MMM, MM, M, dddd, ddd, dd, d,
// HH, H, hh, h, mm, m, ss, s, zzz, AP, ap, plus 'quoted' and literal separators).
@(private)
kde_dt_parse_format :: proc(format: string) -> KDE_DT_Parsed_Format {
	out: KDE_DT_Parsed_Format
	lit := strings.builder_make(0, len(format), context.temp_allocator)
	i := 0
	for i < len(format) {
		ch := format[i]
		if ch == '\'' {
			i += 1
			for i < len(format) {
				if format[i] == '\'' {
					if i + 1 < len(format) && format[i + 1] == '\'' {
						strings.write_byte(&lit, '\'')
						i += 2
						continue
					}
					i += 1
					break
				}
				strings.write_byte(&lit, format[i])
				i += 1
			}
			continue
		}
		kind := KDE_DT_Section_Kind.None
		width := 0
		lower := false
		switch ch {
		case 'y', 'M', 'd', 'H', 'h', 'm', 's', 'z':
			j := i
			for j < len(format) && format[j] == ch {j += 1}
			width = j - i
			switch ch {
			case 'y': kind = .Year; width = width >= 4 ? 4 : 2
			case 'M': kind = .Month; width = min(width, 4)
			case 'd': kind = .Day; width = min(width, 4)
			case 'H': kind = .Hour_24; width = min(width, 2); out.is_24h = true
			case 'h': kind = .Hour_12; width = min(width, 2)
			case 'm': kind = .Minute; width = min(width, 2)
			case 's': kind = .Second; width = min(width, 2)
			case 'z': kind = .Msec; width = 3
			}
			i = j
		case 'A', 'a':
			if i + 1 < len(format) && (format[i + 1] == 'P' || format[i + 1] == 'p') {
				kind = .Am_Pm
				width = 2
				lower = ch == 'a'
				i += 2
			}
		}
		if kind != .None && out.count < len(out.sections) {
			out.sections[out.count] = {
				kind   = kind,
				width  = width,
				lower  = lower,
				prefix = strings.clone(strings.to_string(lit), context.temp_allocator),
			}
			out.count += 1
			strings.builder_reset(&lit)
		} else if kind == .None {
			strings.write_byte(&lit, ch)
			i += 1
		}
	}
	out.suffix = strings.clone(strings.to_string(lit), context.temp_allocator)
	return out
}

@(private)
kde_dt_format_section :: proc(sec: KDE_DT_Section, date: KDE_Date, tm: KDE_Time, loc: sati.Locale) -> string {
	l := sati.locale_normalized(loc)
	short_days := [7]string{"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"}
	long_days  := [7]string{"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"}
	short_mons := [12]string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}
	long_mons  := [12]string{"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"}
	switch sec.kind {
	case .Year:
		return sec.width >= 4 ? fmt.tprintf("%04d", date.year) : fmt.tprintf("%02d", date.year % 100)
	case .Month:
		m := clamp(int(date.month), 1, 12)
		if sec.width >= 4 {return long_mons[m - 1]}
		if sec.width == 3 {return short_mons[m - 1]}
		return sec.width == 2 ? fmt.tprintf("%02d", m) : fmt.tprintf("%d", m)
	case .Day:
		if sec.width >= 3 {
			dow := int(datetime.day_of_week(kde_date_ordinal(date)))
			return sec.width >= 4 ? long_days[dow] : short_days[dow]
		}
		return sec.width == 2 ? fmt.tprintf("%02d", date.day) : fmt.tprintf("%d", date.day)
	case .Hour_24:
		return sec.width == 2 ? fmt.tprintf("%02d", tm.hour) : fmt.tprintf("%d", tm.hour)
	case .Hour_12:
		h12 := (tm.hour + 11) % 12 + 1
		return sec.width == 2 ? fmt.tprintf("%02d", h12) : fmt.tprintf("%d", h12)
	case .Minute:
		return sec.width == 2 ? fmt.tprintf("%02d", tm.minute) : fmt.tprintf("%d", tm.minute)
	case .Second:
		return sec.width == 2 ? fmt.tprintf("%02d", tm.second) : fmt.tprintf("%d", tm.second)
	case .Msec:
		return fmt.tprintf("%03d", clamp(tm.msec, 0, 999))
	case .Am_Pm:
		s := tm.hour < 12 ? l.am_text : l.pm_text
		return sec.lower ? strings.to_lower(s, context.temp_allocator) : s
	case .None:
	}
	return ""
}

kde_date_text :: proc(value: KDE_Date, loc: sati.Locale = sati.DEFAULT_LOCALE, display_format: string = "") -> string {
	l := sati.locale_normalized(loc)
	fmt_str := display_format != "" ? display_format : l.date_format_short
	pf := kde_dt_parse_format(fmt_str)
	b := strings.builder_make(0, 32, context.temp_allocator)
	for i in 0 ..< pf.count {
		strings.write_string(&b, pf.sections[i].prefix)
		strings.write_string(&b, kde_dt_format_section(pf.sections[i], value, {}, l))
	}
	strings.write_string(&b, pf.suffix)
	return strings.to_string(b)
}

kde_time_text :: proc(value: KDE_Time, loc: sati.Locale = sati.DEFAULT_LOCALE, display_format: string = "") -> string {
	l := sati.locale_normalized(loc)
	fmt_str := display_format != "" ? display_format : l.time_format_short
	pf := kde_dt_parse_format(fmt_str)
	b := strings.builder_make(0, 32, context.temp_allocator)
	for i in 0 ..< pf.count {
		strings.write_string(&b, pf.sections[i].prefix)
		strings.write_string(&b, kde_dt_format_section(pf.sections[i], {}, value, l))
	}
	strings.write_string(&b, pf.suffix)
	return strings.to_string(b)
}

@(private)
kde_date_ordinal :: proc(date: KDE_Date) -> datetime.Ordinal {
	n, _ := datetime.date_to_ordinal(date)
	return n
}

@(private)
kde_resolve_date_bounds :: proc(min_d, max_d: KDE_Date) -> (lo, hi: KDE_Date) {
	lo = min_d.year != 0 ? kde_bound_date(min_d) : KDE_MIN_DATE
	hi = max_d.year != 0 ? kde_bound_date(max_d) : KDE_MAX_DATE
	if kde_date_ordinal(hi) < kde_date_ordinal(lo) {hi = lo}
	return
}

@(private)
kde_bound_date :: proc(date: KDE_Date, min_d: KDE_Date = {}, max_d: KDE_Date = {}) -> KDE_Date {
	lo := min_d.year != 0 ? min_d : KDE_MIN_DATE
	hi := max_d.year != 0 ? max_d : KDE_MAX_DATE
	ordinal := kde_date_ordinal(date)
	if ordinal < kde_date_ordinal(lo) {return lo}
	if ordinal > kde_date_ordinal(hi) {return hi}
	return date
}

// ISO-8601 week number (1..53) matching QDate::weekNumber().
@(private)
kde_iso_week_number :: proc(d: KDE_Date) -> int {
	ord := kde_date_ordinal(d)
	// Odin day_of_week: 0=Sun..6=Sat -> ISO weekday 1=Mon..7=Sun.
	dow := int(datetime.day_of_week(ord))
	iso_dow := dow == 0 ? 7 : dow
	// Thursday of the same ISO week determines the ISO week-year.
	thu_ord := ord + datetime.Ordinal(4 - iso_dow)
	thu, err := datetime.ordinal_to_date(thu_ord)
	if err != .None {return 1}
	jan1_ord := kde_date_ordinal({thu.year, 1, 1})
	return int(thu_ord - jan1_ord) / 7 + 1
}

// Section kind: 0 = Month, 1 = Day, 2 = Year.
@(private)
kde_date_section_order :: proc(loc: sati.Locale) -> (order: [3]int, seps: [3]string, four_digit_year: bool) {
	l := sati.locale_normalized(loc)
	if strings.has_prefix(l.date_format_short, "yyyy") {
		return {2, 0, 1}, {"", "-", "-"}, true
	}
	if strings.has_prefix(l.date_format_short, "dd.") {
		return {1, 0, 2}, {"", ".", "."}, false
	}
	if strings.has_prefix(l.date_format_short, "dd/") {
		return {1, 0, 2}, {"", "/", "/"}, true
	}
	return {0, 1, 2}, {"", "/", "/"}, false
}

@(private)
kde_date_set_kind :: proc(value: ^KDE_Date, kind, num: int, min_d, max_d: KDE_Date, wrapping := false) {
	switch kind {
	case 0: // Month
		m := num
		if wrapping {m = ((m - 1) %% 12) + 1}
		value.month = i8(clamp(m, 1, 12))
	case 1: // Day
		last, _ := datetime.last_day_of_month(value.year, value.month)
		d := num
		if wrapping && last > 0 {d = ((d - 1) %% int(last)) + 1}
		value.day = i8(clamp(d, 1, int(last)))
	case 2: // Year
		y := i64(num)
		lo, hi := kde_resolve_date_bounds(min_d, max_d)
		if wrapping && hi.year >= lo.year {
			span := hi.year - lo.year + 1
			y = lo.year + ((y - lo.year) %% span)
		}
		value.year = clamp(y, lo.year, hi.year)
	}
	last, _ := datetime.last_day_of_month(value.year, value.month)
	value.day = min(value.day, last)
	lo, hi := kde_resolve_date_bounds(min_d, max_d)
	value^ = kde_bound_date(value^, lo, hi)
}

@(private)
KDE_Section_Event :: struct {
	step:     int,
	digit:    int, // -1 when no digit was entered.
	meridiem: int, // -1 when A/P was not pressed.
}

@(private)
kde_section_keys :: proc(
	edit: ^KDE_Section_Editor, elem: sati.Element_ID, max_section: int, clock, read_only, disabled: bool, ctx: ^sati.Context,
) -> KDE_Section_Event {
	event := KDE_Section_Event{digit = -1, meridiem = -1}
	edit.section = clamp(edit.section, 0, max_section)
	if sati.get_focus(ctx) != elem || disabled {
		edit.digits = 0
		return event
	}
	// Tab / Shift+Tab navigate internal sections before letting focus leave (qdatetimeedit.cpp:1292-1308).
	if edit.section < max_section && sati.key_pressed(.Tab, elem, {}, ctx) {
		edit.section += 1
		edit.digits = 0
	} else if edit.section > 0 && sati.key_pressed(.Tab, elem, {.Shift}, ctx) {
		edit.section -= 1
		edit.digits = 0
	}
	if sati.key_pressed(.Left, elem, {.Ctrl}, ctx) || sati.key_pressed(.Left, elem, {}, ctx) {
		edit.section = max(edit.section - 1, 0)
		edit.digits = 0
	}
	if sati.key_pressed(.Right, elem, {.Ctrl}, ctx) || sati.key_pressed(.Right, elem, {}, ctx) {
		edit.section = min(edit.section + 1, max_section)
		edit.digits = 0
	}
	// Separator key advances to next section (QDateTimeEdit::keyPressEvent).
	if !clock && edit.section < max_section &&
	   (sati.key_pressed(.Slash, elem, ctx = ctx) || sati.key_pressed(.Period, elem, ctx = ctx) || sati.key_pressed(.Minus, elem, ctx = ctx)) {
		edit.section += 1
		edit.digits = 0
	}
	if clock && edit.section < max_section && sati.key_pressed(.Semicolon, elem, {.Shift}, ctx) {
		edit.section += 1
		edit.digits = 0
	}
	if read_only {return event}
	if sati.key_pressed(.Up, elem, {.Ctrl}, ctx)     {event.step = 10}
	else if sati.key_pressed(.Up, elem, ctx = ctx)   {event.step = 1}
	if sati.key_pressed(.Down, elem, {.Ctrl}, ctx)   {event.step = -10}
	else if sati.key_pressed(.Down, elem, ctx = ctx) {event.step = -1}
	if sati.key_pressed(.Page_Up, elem, ctx = ctx)   {event.step = 10}
	if sati.key_pressed(.Page_Down, elem, ctx = ctx) {event.step = -10}
	if event.step != 0 || sati.key_pressed(.Enter, elem, ctx = ctx) {edit.digits = 0}
	if clock && max_section == 2 && edit.section == 2 {
		if sati.key_pressed(.A, elem, ctx = ctx) {event.meridiem = 0}
		if sati.key_pressed(.P, elem, ctx = ctx) {event.meridiem = 1}
		return event
	}
	for i in 0..<10 {
		if sati.key_pressed(sati.Key(int(sati.Key.Num_0)+i), elem, ctx = ctx) {event.digit = i; break}
	}
	return event
}

@(private)
kde_numeric_prefix :: proc(edit: ^KDE_Section_Editor, digit, max_value, max_section: int, max_digits := 2, force_exact_digits := false) -> int {
	n := edit.digits == 0 ? digit : edit.typed*10 + digit
	if n > max_value {
		edit.digits = 0
		return -1
	}
	edit.typed = n
	edit.digits += 1
	if edit.digits >= max_digits || (!force_exact_digits && n*10 > max_value) {
		edit.section = min(edit.section + 1, max_section)
		edit.digits = 0
	}
	return n
}

@(private)
kde_sections :: proc(
	parts, separators: []string, edit: ^KDE_Section_Editor, owner: sati.Element_ID, style: KDE_Style,
	disabled: bool, ctx: ^sati.Context,
) -> (wheel_y: f32, wheel_mods: sati.Modifiers) {
	p := style.palette
	ink := disabled ? p.disabled : p.ink
	for value, i in parts {
		if i < len(separators) && separators[i] != "" {kde_text(separators[i], style, ctx, color = ink)}
		opened := sati.open_box({}, sati.id("section", u64(i)), ctx)
		resp := opened ? sati.interact({}, {
			pointer_only   = true,
			keep_focus     = true,
			disabled       = disabled,
			captures_wheel = true,
		}, ctx) : sati.Response{}
		if !opened {continue}
		if resp.wheel_delta.y != 0 {
			wheel_y += resp.wheel_delta.y
			wheel_mods = resp.wheel_modifiers
		}
		if resp.pressed && !disabled {
			edit.section, edit.digits = i, 0
			sati.set_focus(owner, true, ctx)
		}
		selected := !disabled && sati.get_focus(ctx) == owner && edit.section == i
		if sati.configure_box({height = sati.fixed(20), alignment = {y = .Center},
		                  color = selected ? sati.Color(p.selection) : nil}, ctx) {
			kde_text(value, style, ctx, color = ink)
		}
		sati.close_box(ctx)
	}
	return
}

@(private)
kde_arrow_control :: proc(direction: sati.Shape_Direction, width, height: f32, style: KDE_Style,
                          id: sati.ID, ctx: ^sati.Context, disabled := false) -> bool {
	opened := sati.open_box({}, id, ctx)
	resp := opened ? sati.interact({}, {pointer_only = true, keep_focus = true, disabled = disabled}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	col := disabled ? style.palette.disabled : style.palette.ink
	if sati.configure_box({width = sati.fixed(width), height = sati.fixed(height), alignment = {x = .Center, y = .Center}}, ctx) {
		if sati.box({width = sati.fixed(20), height = sati.fixed(17)}, ctx = ctx) {
			sati.draw_chevron(direction, col, 1, ctx)
		}
	}
	return resp.activated
}

@(private)
kde_date_time_box :: proc(style: KDE_Style, resp: sati.Response, disabled: bool, ctx: ^sati.Context) -> bool {
	p := style.palette
	outline := p.outline
	if !disabled {
		if resp.focused {outline = kde_focus_color(p)} else if resp.hovered {outline = kde_hover_color(p)}
	}
	return sati.configure_box({
		width = sati.grow(), height = sati.fixed(32), color = p.view, corner_radius = sati.corners(5),
		layout_direction = .LeftToRight, alignment = {y = .Center}, padding = {left = 6, top = 1, right = 1, bottom = 1},
		border = {width = sati.insets(1), color = outline},
	}, ctx)
}

@(private)
kde_time_to_ms :: proc(t: KDE_Time) -> int {
	return ((clamp(t.hour, 0, 23) * 60 + clamp(t.minute, 0, 59)) * 60 + clamp(t.second, 0, 59)) * 1000 + clamp(t.msec, 0, 999)
}

@(private)
kde_ms_to_time :: proc(ms: int) -> KDE_Time {
	MAX_MS :: ((23 * 60 + 59) * 60 + 59) * 1000 + 999
	c := clamp(ms, 0, MAX_MS)
	return {
		hour   = c / 3_600_000,
		minute = (c / 60_000) % 60,
		second = (c / 1_000) % 60,
		msec   = c % 1_000,
	}
}

// Breeze QTimeEdit: locale-aware 12h & 24h, seconds/msec & custom Qt display_format ("HH:mm:ss.zzz"),
// section Tab/arrow/separator navigation, wheel over sections & arrows, min/max time, wrapping, read_only, disabled.
kde_time_edit :: proc(value: ^KDE_Time, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil,
                      config: KDE_Date_Time_Config = {}) -> bool {
	if value == nil {return false}
	if !sati.open_box({}, id, ctx) {return false}
	defer sati.close_box(ctx)
	elem := sati.get_element_id({}, ctx)
	edit, _ := sati.element_state(KDE_Section_Editor, elem, ctx)
	if edit == nil {return false}

	loc := sati.locale_resolve(config.locale, ctx)
	fmt_str := config.display_format
	if fmt_str == "" {
		if v, ok := config.use_24h.?; ok {
			fmt_str = v ? "HH:mm" : "h:mm AP"
		} else {
			fmt_str = loc.time_format_short
		}
	}
	pf := kde_dt_parse_format(fmt_str)
	if pf.count == 0 {pf = kde_dt_parse_format("h:mm AP")}
	max_section := pf.count - 1
	min_ms := config.has_min_time ? kde_time_to_ms(config.min_time) : 0
	max_ms := config.has_max_time ? kde_time_to_ms(config.max_time) : kde_time_to_ms({23, 59, 59, 999})
	if max_ms < min_ms {max_ms = min_ms}

	old := value^
	value^ = kde_ms_to_time(clamp(kde_time_to_ms(value^), min_ms, max_ms))

	cur_sec := pf.sections[clamp(edit.section, 0, max_section)]
	keys := kde_section_keys(edit, elem, max_section, true, config.read_only, config.disabled, ctx)
	cur_sec = pf.sections[clamp(edit.section, 0, max_section)]
	// Also accept A/P whenever the active section is Am_Pm (regardless of index).
	if !config.disabled && !config.read_only && sati.get_focus(ctx) == elem && cur_sec.kind == .Am_Pm && keys.meridiem < 0 {
		if sati.key_pressed(.A, elem, ctx = ctx) {keys.meridiem = 0}
		if sati.key_pressed(.P, elem, ctx = ctx) {keys.meridiem = 1}
	}

	resp := sati.interact(elem, {
		disabled         = config.disabled,
		captures_wheel   = true,
		captures_tab     = edit.section < max_section,
		captures_backtab = edit.section > 0,
	}, ctx)
	if !kde_date_time_box(style, resp, config.disabled, ctx) {return false}
	step := keys.step

	sec_wheel_y: f32
	sec_wheel_mods: sati.Modifiers
	if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight,
	        alignment = {y = .Center}}, ctx = ctx) {
		parts: [8]string
		seps: [8]string
		for i in 0 ..< pf.count {
			parts[i] = kde_dt_format_section(pf.sections[i], {}, value^, loc)
			seps[i] = pf.sections[i].prefix
		}
		sec_wheel_y, sec_wheel_mods = kde_sections(parts[:pf.count], seps[:pf.count], edit, elem, style, config.disabled, ctx)
		if pf.suffix != "" {kde_text(pf.suffix, style, ctx, color = config.disabled ? style.palette.disabled : style.palette.ink)}
	}

	cur_ms := kde_time_to_ms(value^)
	can_up := !config.read_only && (config.wrapping || cur_ms < max_ms)
	can_down := !config.read_only && (config.wrapping || cur_ms > min_ms)
	arrow_step, arrow_wheel, arrow_mods := kde_spin_arrows(can_up, can_down, config.disabled, style, "arrows", ctx, kb_dir = keys.step)
	if arrow_step != 0 && !config.read_only {
		step += arrow_step
		if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {sati.set_focus(elem, true, ctx)}
	}

	wheel_y := resp.wheel_delta.y + sec_wheel_y + arrow_wheel
	wheel_mods := resp.wheel_delta.y != 0 ? resp.wheel_modifiers : (sec_wheel_y != 0 ? sec_wheel_mods : arrow_mods)
	if !config.disabled && !config.read_only && wheel_y != 0 {
		edit.wheel_rem += wheel_y
		whole := int(math.trunc(f64(edit.wheel_rem)))
		edit.wheel_rem -= f32(whole)
		if whole != 0 {
			mult := .Ctrl in wheel_mods ? 10 : 1
			step += whole * mult
		}
	}

	if !config.disabled && !config.read_only {
		cur_sec = pf.sections[clamp(edit.section, 0, max_section)]
		if keys.digit >= 0 {
			#partial switch cur_sec.kind {
			case .Hour_24:
				if n := kde_numeric_prefix(edit, keys.digit, 23, max_section, 2, true); n >= 0 {value.hour = clamp(n, 0, 23)}
			case .Hour_12:
				if n := kde_numeric_prefix(edit, keys.digit, 12, max_section, 2, false); n > 0 {value.hour = n % 12 + (value.hour / 12) * 12}
			case .Minute:
				if n := kde_numeric_prefix(edit, keys.digit, 59, max_section, 2, true); n >= 0 {value.minute = n}
			case .Second:
				if n := kde_numeric_prefix(edit, keys.digit, 59, max_section, 2, true); n >= 0 {value.second = n}
			case .Msec:
				if n := kde_numeric_prefix(edit, keys.digit, 999, max_section, 3, true); n >= 0 {value.msec = n}
			}
		}
		if cur_sec.kind == .Am_Pm && keys.meridiem >= 0 {value.hour = value.hour % 12 + keys.meridiem * 12}
		if step != 0 {
			#partial switch cur_sec.kind {
			case .Hour_24, .Hour_12:
				h := value.hour + step
				value.hour = config.wrapping ? (h %% 24) : clamp(h, 0, 23)
			case .Minute:
				m := value.minute + step
				value.minute = config.wrapping ? (m %% 60) : clamp(m, 0, 59)
			case .Second:
				s := value.second + step
				value.second = config.wrapping ? (s %% 60) : clamp(s, 0, 59)
			case .Msec:
				ms := value.msec + step
				value.msec = config.wrapping ? (ms %% 1000) : clamp(ms, 0, 999)
			case .Am_Pm:
				half := value.hour / 12 + (step > 0 ? 1 : -1)
				half = config.wrapping ? (half %% 2) : clamp(half, 0, 1)
				value.hour = value.hour % 12 + half * 12
			}
		}
		value^ = kde_ms_to_time(clamp(kde_time_to_ms(value^), min_ms, max_ms))
	}
	if old != value^ {sati.request_frame(ctx)}
	return old != value^
}

// Breeze QDateEdit: locale-aware & custom Qt display_format ("ddd MMM d yyyy", "yyyy-MM-dd", etc.),
// Tab/arrow/separator navigation, wheel over sections & arrow, optional calendar popup or spin arrows,
// min/max date, wrapping, read_only, disabled.
kde_date_edit :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, style: KDE_Style,
                      id: sati.ID = {}, ctx: ^sati.Context = nil, config: KDE_Date_Time_Config = {}) -> bool {
	if value == nil || kde_date_ordinal(value^) == 0 {return false}
	if !sati.open_box({}, id, ctx) {return false}
	defer sati.close_box(ctx)
	elem := sati.get_element_id({}, ctx)
	edit, _ := sati.element_state(KDE_Section_Editor, elem, ctx)
	if edit == nil {return false}

	if edit.restore_focus && (popup == nil || !popup.open) && !config.disabled {
		if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {
			sati.set_focus(elem, true, ctx)
		}
		edit.restore_focus = false
	}

	loc := sati.locale_resolve(config.locale, ctx)
	fmt_str := config.display_format != "" ? config.display_format : loc.date_format_short
	pf := kde_dt_parse_format(fmt_str)
	if pf.count == 0 {pf = kde_dt_parse_format("M/d/yy")}
	max_section := pf.count - 1
	lo_d, hi_d := kde_resolve_date_bounds(config.min_date, config.max_date)

	old := value^
	value^ = kde_bound_date(value^, lo_d, hi_d)

	focused := sati.get_focus(ctx) == elem && !config.disabled
	open_popup_key := !config.no_calendar_popup && popup != nil && focused && !config.read_only &&
	                  (sati.key_pressed(.F4, elem, {}, ctx) || sati.key_pressed(.Down, elem, {.Alt}, ctx))

	keys := kde_section_keys(edit, elem, max_section, false, config.read_only, config.disabled, ctx)
	resp := sati.interact(elem, {
		disabled         = config.disabled,
		captures_wheel   = true,
		captures_tab     = edit.section < max_section,
		captures_backtab = edit.section > 0,
	}, ctx)
	if !kde_date_time_box(style, resp, config.disabled, ctx) {return false}
	step := keys.step

	sec_wheel_y: f32
	sec_wheel_mods: sati.Modifiers
	if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight,
	        alignment = {y = .Center}}, ctx = ctx) {
		parts: [8]string
		seps: [8]string
		for i in 0 ..< pf.count {
			parts[i] = kde_dt_format_section(pf.sections[i], value^, {}, loc)
			seps[i] = pf.sections[i].prefix
		}
		sec_wheel_y, sec_wheel_mods = kde_sections(parts[:pf.count], seps[:pf.count], edit, elem, style, config.disabled, ctx)
		if pf.suffix != "" {kde_text(pf.suffix, style, ctx, color = config.disabled ? style.palette.disabled : style.palette.ink)}
	}

	p := style.palette
	arr_wheel: f32
	arr_mods: sati.Modifiers
	if config.no_calendar_popup || popup == nil {
		cur_ord := kde_date_ordinal(value^)
		can_up := !config.read_only && (config.wrapping || cur_ord < kde_date_ordinal(hi_d))
		can_down := !config.read_only && (config.wrapping || cur_ord > kde_date_ordinal(lo_d))
		a_step, a_wheel, a_mods := kde_spin_arrows(can_up, can_down, config.disabled, style, "arrows", ctx, kb_dir = keys.step)
		if a_step != 0 && !config.read_only {
			step += a_step
			if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {sati.set_focus(elem, true, ctx)}
		}
		arr_wheel, arr_mods = a_wheel, a_mods
	} else {
		arr_open := sati.open_box({}, "calendar-arrow", ctx)
		arr_resp := arr_open ? sati.interact({}, {
			pointer_only   = true,
			keep_focus     = true,
			disabled       = config.disabled || config.read_only,
			activate_on    = .Press,
			captures_wheel = true,
		}, ctx) : sati.Response{}
		if arr_open {
			arr_col := (config.disabled || config.read_only) ? p.disabled :
			           ((arr_resp.hovered || popup.open) ? kde_hover_color(p) : kde_mix_srgb(p.ink, p.window, 0.15))
			arr_w: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 36 : 20
			arr_h: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 28 : 20
			if sati.configure_box({width = sati.fixed(arr_w), height = sati.fixed(arr_h), padding = {right = 2}, alignment = {.Center, .Center}}, ctx) {
				if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {sati.draw_chevron(.Down, arr_col, 1, ctx)}
			}
			sati.close_box(ctx)
		}
		arr_wheel, arr_mods = arr_resp.wheel_delta.y, arr_resp.wheel_modifiers
		if (arr_resp.pressed || open_popup_key) && !config.disabled && !config.read_only {
			popup.open = !popup.open
			if popup.open {
				popup.month = {value.year, value.month, 1}
				popup.original = value^
				popup.header = .Calendar
			}
			sati.request_frame(ctx)
		}
	}

	wheel_y := resp.wheel_delta.y + sec_wheel_y + arr_wheel
	wheel_mods := resp.wheel_delta.y != 0 ? resp.wheel_modifiers : (sec_wheel_y != 0 ? sec_wheel_mods : arr_mods)
	if !config.disabled && !config.read_only && (popup == nil || !popup.open) && wheel_y != 0 {
		edit.wheel_rem += wheel_y
		whole := int(math.trunc(f64(edit.wheel_rem)))
		edit.wheel_rem -= f32(whole)
		if whole != 0 {
			mult := .Ctrl in wheel_mods ? 10 : 1
			step += whole * mult
		}
	}

	if !config.disabled && !config.read_only {
		cur_sec := pf.sections[clamp(edit.section, 0, max_section)]
		kind_idx := cur_sec.kind == .Month ? 0 : (cur_sec.kind == .Day ? 1 : 2)
		cur_by_kind := [3]int{int(value.month), int(value.day), int(value.year)}
		if step != 0 {
			kde_date_set_kind(value, kind_idx, cur_by_kind[kind_idx] + step, lo_d, hi_d, config.wrapping)
		}
		if keys.digit >= 0 && cur_sec.width <= 2 || (keys.digit >= 0 && cur_sec.kind == .Year) {
			four_digit_year := cur_sec.kind == .Year && cur_sec.width >= 4
			max_digits := four_digit_year ? 4 : 2
			limit := kind_idx == 0 ? 12 : (kind_idx == 1 ? 31 : (four_digit_year ? 9999 : 99))
			n := kde_numeric_prefix(edit, keys.digit, limit, max_section, max_digits, kind_idx == 2)
			if (kind_idx != 2 && n > 0) || (kind_idx == 2 && n >= 0 && edit.digits == 0) {
				if kind_idx == 2 && !four_digit_year {n += 2000}
				kde_date_set_kind(value, kind_idx, n, lo_d, hi_d, false)
			}
		}
	}

	if popup != nil && popup.open && !config.no_calendar_popup {
		cal_cfg := KDE_Calendar_Config{
			min_date  = lo_d,
			max_date  = hi_d,
			locale    = loc,
			read_only = config.read_only,
			disabled  = config.disabled,
		}
		cfg := sati.DEFAULT_POPOVER
		cfg.color = style.palette.view
		cfg.width = sati.fixed(343)
		cfg.padding = {}
		cfg.child_gap = 0
		cfg.corner_radius = {}
		cfg.offset = {}
		cfg.border = {width = sati.insets(1), color = style.palette.outline}
		cfg.dismiss_on_escape = false
		scope := sati.open_popover(&popup.open, elem, cfg, "calendar-popup", ctx)
		if scope.opened {
			if popup.header == .Calendar && sati.shortcut_pressed(.Escape, {}, ctx) {
				value^ = popup.original
				popup.open = false
				edit.restore_focus = true
				sati.request_frame(ctx)
			} else if kde_calendar(value, popup, style, ctx, cal_cfg) {
				popup.open = false
				edit.restore_focus = true
				sati.request_frame(ctx)
			}
			sati.close_popover(scope, ctx)
		}
	}
	if old != value^ {sati.request_frame(ctx)}
	return old != value^
}

// Standalone public QCalendarWidget (also used inside QDateEdit popup).
kde_calendar_widget :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, style: KDE_Style,
                            id: sati.ID = {}, ctx: ^sati.Context = nil, config: KDE_Calendar_Config = {}) -> bool {
	if value == nil || popup == nil {return false}
	if popup.month.year == 0 {popup.month = {value.year, value.month, 1}}
	p := style.palette
	if !sati.open_box({
		width = sati.fixed(343), height = sati.fit(), layout_direction = .TopToBottom,
		color = p.view, border = {width = sati.insets(1), color = p.outline},
	}, id, ctx) {return false}
	defer sati.close_box(ctx)
	return kde_calendar(value, popup, style, ctx, config)
}

@(private)
kde_calendar :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, style: KDE_Style, ctx: ^sati.Context,
                     config: KDE_Calendar_Config = {}) -> bool {
	p := style.palette
	loc := sati.locale_resolve(config.locale, ctx)
	lo_d, hi_d := kde_resolve_date_bounds(config.min_date, config.max_date)
	month := &popup.month
	if month.year == 0 {month^ = {value.year, value.month, 1}}
	compact := popup.compact_calendar
	show_weeks := !compact
	if v, ok := config.show_week_numbers.?; ok {show_weeks = v}

	cell_height, header_height: f32 = compact ? 24 : 30, compact ? 40 : 30
	shift: i64
	if sati.box({width = sati.grow(), height = sati.fixed(header_height), color = compact ? p.window : p.accent,
	        layout_direction = .LeftToRight, alignment = {y = .Center}}, "month-bar", ctx) {
		if compact {
			if kde_arrow_control(.Left, 26, header_height, style, "previous-year", ctx, config.disabled) {shift = -12}
		}
		if kde_arrow_control(.Left, 28, header_height, style, "previous-month", ctx, config.disabled) {shift = -1}
		if sati.box({width = sati.grow(), height = sati.grow()}, ctx = ctx) {}
		kde_calendar_month_picker(popup, style, ctx, lo_d, hi_d)
		kde_calendar_year_picker(popup, style, ctx, lo_d, hi_d)
		if sati.box({width = sati.grow(), height = sati.grow()}, ctx = ctx) {}
		if kde_arrow_control(.Right, 28, header_height, style, "next-month", ctx, config.disabled) {shift = 1}
		if compact {
			if kde_arrow_control(.Right, 26, header_height, style, "next-year", ctx, config.disabled) {shift = 12}
		}
	}
	if shift != 0 && !config.disabled {
		month^ = kde_date_shift_month(month^, shift)
		sati.request_frame(ctx)
	}
	chosen := false
	if !config.disabled && !config.read_only {
		if kde_calendar_keyboard(value, popup, lo_d, hi_d, ctx) {chosen = true}
	}

	first_dow := clamp(loc.first_day_of_week, 0, 6) // 0=Sun, 1=Mon
	day_names := [7]string{"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"}
	weekday_bg := p.alternate_view.a > 0 ? p.alternate_view : p.window
	if sati.box({width = sati.grow(), height = sati.fixed(cell_height), color = weekday_bg, layout_direction = .LeftToRight}, "weekdays", ctx) {
		if show_weeks {
			if sati.box({width = sati.fixed(28), height = sati.grow(), alignment = {.Center, .Center}}, "wk-hdr", ctx) {}
		}
		for col in 0..<7 {
			dow := (first_dow + col) % 7
			if sati.box({width = sati.grow(), height = sati.grow(), alignment = {x = .Center, y = .Center}}, ctx = ctx) {
				kde_text(day_names[dow], style, ctx, (dow == 0 || dow == 6) ? kde_srgb(compact ? 0x990000 : 0xff0000) : p.ink,
				         bold = compact)
			}
		}
	}
	start := kde_date_ordinal(month^)
	start_dow := int(datetime.day_of_week(start))
	back := (start_dow - first_dow + 7) % 7
	start -= datetime.Ordinal(back)

	hi_ink := kde_highlighted_text_color(p, p.accent)
	grid_bd := [1]sati.Border{{width = {right = 1, bottom = 1}, color = kde_alpha(p.outline, 0.5)}}
	for row in 0..<6 {
		if sati.box({width = sati.grow(), height = sati.fixed(cell_height), layout_direction = .LeftToRight}, sati.id("week", u64(row)), ctx) {
			if show_weeks {
				if row_first, err := datetime.ordinal_to_date(start + datetime.Ordinal(row * 7)); err == .None {
					if sati.box({width = sati.fixed(28), height = sati.grow(), color = weekday_bg, alignment = {.Center, .Center}}, "wk-num", ctx) {
						kde_text(fmt.tprintf("%d", kde_iso_week_number(row_first)), style, ctx, color = p.disabled)
					}
				}
			}
			for col in 0..<7 {
				d, err := datetime.ordinal_to_date(start + datetime.Ordinal(row*7+col))
				if err != .None {continue}
				dow := (first_dow + col) % 7
				disabled := config.disabled || kde_bound_date(d, lo_d, hi_d) != d
				cell_id := sati.id("day", u64(col))
				opened := sati.open_box({}, cell_id, ctx)
				resp := opened ? sati.interact({}, {disabled = disabled, pointer_only = true, keep_focus = true, captures_wheel = true}, ctx) : sati.Response{}
				if !opened {continue}
				if resp.wheel_delta.y != 0 && !config.disabled {
					month^ = kde_date_shift_month(month^, resp.wheel_delta.y > 0 ? -1 : 1)
					sati.request_frame(ctx)
				}
				if resp.activated && !config.read_only {value^ = d; chosen = true}
				cell_bg := disabled ? p.window : (d == value^ ? p.accent : resp.hovered ? p.selection : p.view)
				if sati.configure_box({
					width = sati.grow(), height = sati.grow(), alignment = {x = .Center, y = .Center},
					corner_radius = sati.corners(compact && d == value^ ? 5 : 0),
					color = cell_bg,
					border = config.grid_visible ? grid_bd[0] : {},
				}, ctx) {
					ink := d == value^ ? hi_ink :
					       (disabled || d.month != month.month) ? p.disabled :
					       (dow == 0 || dow == 6) ? kde_srgb(compact ? 0x990000 : 0xff0000) : p.ink
					kde_text(fmt.tprintf("%d", d.day), style, ctx, ink, bold = compact && d == value^)
				}
				sati.close_box(ctx)
			}
		}
	}
	return chosen
}

kde_date_popup_destroy :: proc(popup: ^KDE_Date_Popup) {
	if popup != nil {
		delete(popup.year_draft)
		delete(popup.menu_draft)
		popup^ = {}
	}
}

@(private)
kde_calendar_month_picker :: proc(popup: ^KDE_Date_Popup, style: KDE_Style, ctx: ^sati.Context,
                                  lo_d: KDE_Date = KDE_MIN_DATE, hi_d: KDE_Date = KDE_MAX_DATE) {
	opened := sati.open_box({}, "month-picker", ctx)
	month_id := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(month_id, {pointer_only = true, keep_focus = true}, ctx) : sati.Response{}
	if !opened {return}
	if sati.configure_box({width = sati.fixed(105), height = sati.fixed(30), layout_direction = .LeftToRight,
	                   child_gap = 4, alignment = {x = .Center, y = .Center}}, ctx) {
		kde_text(fmt.tprintf("%v", datetime.Month(popup.month.month)), style, ctx, bold = !popup.compact_calendar)
		if !popup.compact_calendar {
			if sati.box({width = sati.fixed(20), height = sati.fixed(17)}, ctx = ctx) {sati.draw_chevron(.Down, style.palette.ink, 1, ctx)}
		}
	}
	sati.close_box(ctx)
	if resp.activated {popup.header = popup.header == .Months ? .Calendar : .Months}
	if popup.header != .Months {return}
	open := true
	cfg := sati.DEFAULT_POPOVER
	cfg.color = style.palette.view
	cfg.width = sati.fixed(107)
	cfg.padding = {top = 4, bottom = 4}
	cfg.corner_radius = sati.corners(4)
	cfg.child_gap = 0
	cfg.offset = {}
	cfg.border = {width = sati.insets(1), color = style.palette.outline}
	scope := sati.open_popover(&open, month_id, cfg, "month-menu", ctx)
	if !scope.opened {return}
	defer sati.close_popover(scope, ctx)
	if !open {popup.header = .Calendar; return}
	for i in 1..=12 {
		can_pick := !(popup.month.year == lo_d.year && i < int(lo_d.month)) &&
		            !(popup.month.year == hi_d.year && i > int(hi_d.month))
		mopened := sati.open_box({}, sati.id("month", u64(i)), ctx)
		mresp := mopened ? sati.interact({}, {disabled = !can_pick}, ctx) : sati.Response{}
		if !mopened {continue}
		if sati.configure_box({width = sati.grow(), height = sati.fixed(29), alignment = {y = .Center}, padding = {left = 8},
		                  color = mresp.hovered ? style.palette.selection : style.palette.view}, ctx) {
			kde_text(fmt.tprintf("%v", datetime.Month(i)), style, ctx, can_pick ? style.palette.ink : style.palette.disabled)
		}
		sati.close_box(ctx)
		if mresp.activated {
			popup.month.month = i8(i)
			popup.header = .Calendar
			sati.request_frame(ctx)
		}
	}
}

@(private)
kde_calendar_year_picker :: proc(popup: ^KDE_Date_Popup, style: KDE_Style, ctx: ^sati.Context,
                                 lo_d: KDE_Date = KDE_MIN_DATE, hi_d: KDE_Date = KDE_MAX_DATE) {
	if popup.header != .Year {
		opened := sati.open_box({}, "year-picker", ctx)
		resp := opened ? sati.interact({}, {pointer_only = true, keep_focus = true}, ctx) : sati.Response{}
		if !opened {return}
		if sati.configure_box({width = sati.fixed(48), height = sati.fixed(30), alignment = {x = .Center, y = .Center}}, ctx) {
			kde_text(fmt.tprintf("%04d", popup.month.year), style, ctx, bold = !popup.compact_calendar)
		}
		sati.close_box(ctx)
		if resp.activated {
			popup.header = .Year
			popup.year_has_focus = false
			clear(&popup.year_draft)
			append(&popup.year_draft, fmt.tprintf("%04d", popup.month.year))
			sati.request_frame(ctx)
		}
		return
	}
	// Escape cancels year editing and returns to calendar view (qcalendarwidget.cpp:3159-3163).
	if sati.shortcut_pressed(.Escape, {}, ctx) {
		popup.header = .Calendar
		sati.request_frame(ctx)
		return
	}
	if sati.box({width = sati.fixed(48), height = sati.fixed(30)}, "year-slot", ctx) {
		cfg := sati.Text_Input_Config{width = sati.fixed(48), height = sati.fixed(30), max_bytes = 4,
		                         input_kind = .Number, padding = {left = 3, top = 4}}
		if !popup.year_has_focus {sati.set_focus("year-editor", true, ctx)}
		result := kde_field(&popup.year_draft, style, cfg, "year-editor", ctx)
		if result.focused && !popup.year_has_focus {
			popup.year_has_focus = true
			sati.set_text_selection(sati.get_element_id("year-editor", ctx), 0, len(popup.year_draft), ctx)
		}
		if result.submitted || (popup.year_has_focus && result.lost_focus) {
			year: i64
			valid := len(popup.year_draft) > 0
			for byte in popup.year_draft {
				if byte < '0' || byte > '9' {valid = false; break}
				year = 10*year + i64(byte-'0')
			}
			if valid {
				popup.month.year = clamp(year, lo_d.year, hi_d.year)
				if popup.month.year == lo_d.year {popup.month.month = max(popup.month.month, lo_d.month)}
				if popup.month.year == hi_d.year {popup.month.month = min(popup.month.month, hi_d.month)}
			}
			popup.header = .Calendar
			sati.request_frame(ctx)
		}
		if !popup.year_has_focus {sati.request_frame(ctx)}
	}
}

@(private)
kde_calendar_keyboard :: proc(value: ^KDE_Date, popup: ^KDE_Date_Popup, lo_d, hi_d: KDE_Date, ctx: ^sati.Context) -> bool {
	if popup.header != .Calendar {return false}
	opened := sati.open_box({}, "calendar-keyboard", ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	if opened {_ = sati.interact(elem, {}, ctx)}
	if !opened {return false}
	defer sati.close_box(ctx)
	if !sati.configure_box({width = sati.fixed(0), height = sati.fixed(0)}, ctx) {return false}
	if !popup.compact_calendar && sati.get_focus(ctx) != elem {sati.set_focus(elem, true, ctx)}
	if sati.key_pressed(.Enter, elem, ctx = ctx) || sati.key_pressed(.Keypad_Enter, elem, ctx = ctx) {
		return true
	}
	days := 0
	if sati.key_pressed(.Right, elem, ctx = ctx) {days = 1}
	if sati.key_pressed(.Left, elem, ctx = ctx) {days = -1}
	if sati.key_pressed(.Up, elem, ctx = ctx) {days = -7}
	if sati.key_pressed(.Down, elem, ctx = ctx) {days = 7}
	if sati.key_pressed(.Page_Up, elem, ctx = ctx) {
		shifted := kde_date_shift_month(value^, -1)
		last, _ := datetime.last_day_of_month(shifted.year, shifted.month)
		value^ = kde_bound_date({shifted.year, shifted.month, min(value.day, last)}, lo_d, hi_d)
		popup.month = {value.year, value.month, 1}
	}
	if sati.key_pressed(.Page_Down, elem, ctx = ctx) {
		shifted := kde_date_shift_month(value^, 1)
		last, _ := datetime.last_day_of_month(shifted.year, shifted.month)
		value^ = kde_bound_date({shifted.year, shifted.month, min(value.day, last)}, lo_d, hi_d)
		popup.month = {value.year, value.month, 1}
	}
	if sati.key_pressed(.Home, elem, ctx = ctx) {
		value^ = kde_bound_date({value.year, value.month, 1}, lo_d, hi_d)
		popup.month = {value.year, value.month, 1}
	}
	if sati.key_pressed(.End, elem, ctx = ctx) {
		last, _ := datetime.last_day_of_month(value.year, value.month)
		value^ = kde_bound_date({value.year, value.month, last}, lo_d, hi_d)
		popup.month = {value.year, value.month, 1}
	}
	if days != 0 {
		d, err := datetime.ordinal_to_date(kde_date_ordinal(value^) + datetime.Ordinal(days))
		if err == .None {
			value^ = kde_bound_date(d, lo_d, hi_d)
			popup.month = {value.year, value.month, 1}
		}
	}
	return false
}

// Selects the contents of an already focused kde_field.
kde_select_field :: proc(id: sati.ID, bytes: int, ctx: ^sati.Context = nil) {
	sati.set_text_selection(sati.get_element_id(id, ctx), 0, bytes, ctx)
}

@(private)
cp_srgb_to_hsv :: proc(r, g, b: f32) -> (h, s, v: f32) {
	cmax := max(r, max(g, b))
	cmin := min(r, min(g, b))
	delta := cmax - cmin
	v = cmax
	s = cmax > 1e-6 ? delta / cmax : 0
	if delta <= 1e-6 {
		h = 0
	} else if cmax == r {
		h = 60.0 * math.mod_f32((g - b) / delta + 6.0, 6.0)
	} else if cmax == g {
		h = 60.0 * ((b - r) / delta + 2.0)
	} else {
		h = 60.0 * ((r - g) / delta + 4.0)
	}
	return
}

@(private)
cp_hsv_to_linear_rgba :: proc(h, s, v, a: f32) -> sati.RGBA {
	hh := math.mod_f32(math.mod_f32(h, 360.0) + 360.0, 360.0)
	c := clamp(v, 0, 1) * clamp(s, 0, 1)
	x := c * (1.0 - abs(math.mod_f32(hh / 60.0, 2.0) - 1.0))
	m := clamp(v, 0, 1) - c
	sr, sg, sb: f32
	switch {
	case hh < 60:  sr, sg, sb = c, x, 0
	case hh < 120: sr, sg, sb = x, c, 0
	case hh < 180: sr, sg, sb = 0, c, x
	case hh < 240: sr, sg, sb = 0, x, c
	case hh < 300: sr, sg, sb = x, 0, c
	case:          sr, sg, sb = c, 0, x
	}
	return {clamp(sr + m, 0, 1), clamp(sg + m, 0, 1), clamp(sb + m, 0, 1), clamp(a, 0, 1)}
}

KDE_Color_Selection :: struct {
	rgb, hsv: [3]int,
}

kde_color_set_rgb :: proc(color: ^KDE_Color_Selection, rgb: [3]int) {
	r, g, b := f32(rgb[0])/255, f32(rgb[1])/255, f32(rgb[2])/255
	h, s, v := cp_srgb_to_hsv(r, g, b)
	color^ = {rgb, {int(h), int(math.round(s*255)), int(math.round(v*255))}}
}

kde_color_set_hsv :: proc(color: ^KDE_Color_Selection, hsv: [3]int) {
	rgb := cp_hsv_to_linear_rgba(f32(hsv[0]), f32(hsv[1])/255, f32(hsv[2])/255, 1)
	color^ = {{int(math.round(rgb.r*255)),
	           int(math.round(rgb.g*255)),
	           int(math.round(rgb.b*255))}, hsv}
}

kde_color_rgba :: proc(color: KDE_Color_Selection) -> sati.RGBA {
	return sati.RGBA{f32(color.rgb[0]) / 255, f32(color.rgb[1]) / 255, f32(color.rgb[2]) / 255, 1}
}

// QColorDialog's hue/saturation plane and separate value strip. The plane
// asset is generated by export-icons.cpp using Qt's integer HSV mapping.
kde_color_plane :: proc(color: ^KDE_Color_Selection, plane: sati.Image_Handle, style: KDE_Style, ctx: ^sati.Context) -> bool {
	previous := color^
	if sati.box({width = sati.fixed(256), height = sati.fixed(210), layout_direction = .LeftToRight,
	        alignment = {y = .Center}, child_gap = 16}, "color-plane-and-value", ctx) {
		opened := sati.open_box({}, "hue-saturation", ctx)
		elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
		resp := opened ? sati.interact(elem, {captures_touch_drag = true}, ctx) : sati.Response{}
		if opened {
			if sati.configure_box({width = sati.fixed(222), height = sati.fixed(202), padding = sati.insets(1),
			                  clip = {horizontal = true, vertical = true},
			                  border = {width = sati.insets(1), color = style.palette.outline}}, ctx) {
				if bounds, known := sati.previous_bounds(elem, ctx); known && (resp.pressed || resp.captured || resp.released) {
					x := clamp(int(resp.pointer_position.x-bounds.x)-1, 0, 219)
					y := clamp(int(resp.pointer_position.y-bounds.y)-1, 0, 199)
					kde_color_set_hsv(color, {clamp(360-x*360/219, 0, 359), 255-y*255/199, color.hsv[2]})
				}
				if sati.rich_box({width = sati.fixed(220), height = sati.fixed(200), image = plane}, ctx = ctx) {
					x := f32((360-color.hsv[0])*219/360)
					y := f32((255-color.hsv[1])*199/255)
					// Foreground rectangles keep the cross above the image.
					sati.draw_rect({x-9, y, 20, 2}, kde_srgb(0), ctx = ctx, layer = .Foreground)
					sati.draw_rect({x, y-9, 2, 20}, kde_srgb(0), ctx = ctx, layer = .Foreground)
				}
			}
			sati.close_box(ctx)
		}
		opened = sati.open_box({}, "value-strip", ctx)
		elem = opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
		resp = opened ? sati.interact(elem, {captures_touch_drag = true, touch_drag_axis = .Vertical}, ctx) : sati.Response{}
		if opened {
			if sati.configure_box({width = sati.fixed(18), height = sati.fixed(210)}, ctx) {
				if .Touch_Screen in sati.get_platform_capabilities(ctx) {
					sati.set_pointer_hit_slop({10, 0}, ctx)
				}
				if bounds, known := sati.previous_bounds(elem, ctx); known && (resp.pressed || resp.captured || resp.released) {
					y := clamp(int(resp.pointer_position.y-bounds.y)-5, 0, 199)
					kde_color_set_hsv(color, {color.hsv[0], color.hsv[1], 255-y*255/199})
				}
				sati.draw_rect({0, 4, 14, 202}, style.palette.outline, ctx = ctx)
				for y in 0..<200 {
					rgb := cp_hsv_to_linear_rgba(f32(color.hsv[0]), f32(color.hsv[1])/255, f32(255-y*255/199)/255, 1)
					sati.draw_rect({1, f32(5+y), 12, 1}, rgb, ctx = ctx)
				}
				y := f32(5+(255-color.hsv[2])*199/255)
				sati.draw_triangle({14,y}, {18,y-5}, {18,y+5}, style.palette.ink, ctx = ctx)
			}
			sati.close_box(ctx)
		}
	}
	if previous != color^ {sati.request_frame(ctx)}
	return previous != color^
}

kde_color_set_initial :: proc(color: ^KDE_Color_Selection, initial: sati.RGBA) {
	kde_color_set_rgb(color, {int(math.round(clamp(initial.r, 0, 1)*255)),
	                          int(math.round(clamp(initial.g, 0, 1)*255)),
	                          int(math.round(clamp(initial.b, 0, 1)*255))})
}

@(private)
kde_field_group :: proc(style: KDE_Style, id: sati.ID, ctx: ^sati.Context, overlay_color: sati.Color = nil, disabled := false, framed := true) -> bool {
	if !sati.open_box({}, id, ctx) {return false}
	owner := sati.get_element_id({}, ctx)
	edit := sati.get_element_id("edit", ctx)
	focused := edit.id != 0 && sati.get_focus(ctx) == edit
	hovered := false
	if !disabled {
		h_el := sati.get_hovered_element(ctx)
		hovered = h_el == owner || sati.is_element_descendant_of(h_el, owner, ctx)
	}
	p := style.palette
	outline := p.outline
	if !disabled {
		if focused {outline = kde_focus_color(p)} else if hovered {outline = kde_hover_color(p)}
	}
	border_w: f32 = framed ? 1 : 0
	configured := sati.configure_rich_box({width = sati.grow(), height = sati.fixed(32), layout_direction = .LeftToRight,
	                             padding = sati.insets(border_w),
	                             alignment = {y = .Center}, color = framed ? sati.Color(p.view) : sati.Color(sati.RGBA{}),
	                             corner_radius = framed ? sati.corners(5) : {},
	                             overlay_color = overlay_color,
	                             border = {{width = sati.insets(border_w), color = framed ? outline : sati.RGBA{}}}}, ctx)
	if !configured {sati.close_box(ctx)}
	return configured
}

@(private)
kde_field_inner :: proc(buffer: ^[dynamic]u8, style: KDE_Style, placeholder: string,
                         ctx: ^sati.Context, read_only := false, disabled := false, password := false,
                         captures_wheel := false, disable_context_menu := false,
                         text_alignment: sati.Text_Alignment = .Left) -> sati.Text_Input_Result {
	cfg := kde_field_config({
		placeholder          = placeholder,
		read_only            = read_only,
		disabled             = disabled,
		password             = password,
		captures_wheel       = captures_wheel,
		disable_context_menu = disable_context_menu,
		text_alignment       = text_alignment,
	}, style)
	if cfg.password_mask == 0 {cfg.password_mask = '●'}
	cfg.color = sati.RGBA{}
	cfg.border = {width = sati.insets(0), color = sati.RGBA{}}
	return sati.text_input(buffer, cfg, "edit", ctx)
}

kde_clearable_field :: proc(buffer: ^[dynamic]u8, placeholder: string, clear_icon: sati.Image_Handle,
                             style: KDE_Style, widget_id: sati.ID, ctx: ^sati.Context = nil,
                             read_only := false, disabled := false) -> sati.Text_Input_Result {
	if buffer == nil || !kde_field_group(style, widget_id, ctx, disabled = disabled) {return {}}
	defer sati.close_box(ctx)
	owner := sati.get_element_id({}, ctx)
	result := kde_field_inner(buffer, style, placeholder, ctx, read_only = read_only, disabled = disabled)
	want_clear := !read_only && !disabled && len(buffer^) > 0
	opacity := sati.animate_bool(sati.child_id(owner, "clr_anim", ctx = ctx), want_clear, 160, ctx)
	if opacity <= 0.001 {return result}
	opened := sati.open_box({}, "clear", ctx)
	resp := opened ? sati.interact({}, {pointer_only = true, keep_focus = true, disabled = !want_clear}, ctx) : sati.Response{}
	if !opened {return result}
	if resp.hovered && want_clear {sati.set_cursor(.Default, ctx)}
	// Qt QLineEditIconButton: 22x18 inset 4px from right edge.
	if sati.configure_box({width = sati.fixed(22), height = sati.fixed(18), padding = {right = 4},
	                  alignment = {x = .Center, y = .Center}}, ctx) {
		icon_alpha := opacity * (resp.held ? 0.65 : 1.0)
		kde_icon(clear_icon, 16, ctx, icon_alpha)
	}
	sati.close_box(ctx)
	if resp.activated {
		clear(buffer)
		sati.set_focus("edit", true, ctx)
		result.changed = true
		sati.request_frame(ctx)
	}
	return result
}

// --- Breeze QComboBox (Non-Editable & Editable) ---

KDE_Combo_Insert_Policy :: enum {
	Insert_At_Bottom,
	No_Insert,
	Insert_At_Top,
	Insert_At_Current,
	Insert_After_Current,
	Insert_Before_Current,
	Insert_Alphabetically,
}

KDE_Combo_Completion_Mode :: enum {
	Inline_Completion,
	Popup_Completion,
	No_Completion,
}

KDE_Combo_Item :: struct {
	label:     string,
	icon:      sati.Image_Handle,
	disabled:  bool,
	separator: bool,
}

KDE_Combo_Config :: struct {
	max_visible_items:  int, // 0 defaults to 10 (QComboBox::maxVisibleItems)
	placeholder_text:   string,
	no_frame:           bool, // false (default) == QComboBox::frame = true
	disabled:           bool,
	insert_policy:      KDE_Combo_Insert_Policy,
	completion_mode:    KDE_Combo_Completion_Mode,
	duplicates_enabled: bool,
	max_count:          int, // 0 = unlimited
	overlay_color:      sati.Color,
}

@(private)
KDE_Combo_State :: struct {
	open:              bool,
	was_open:          bool,
	completer_open:    bool,
	completer_hi:      int,
	highlighted:       int,
	search_buf:        [64]u8,
	search_len:        int,
	last_search_ns:    u64,
	open_press_pos:    [2]f32,
	open_from_press:   bool,
	dragged_from_open: bool,
	restore_focus:     bool,
	prev_draft_len:    int,
}

@(private)
kde_combo_item_selectable :: proc(items: []KDE_Combo_Item, idx: int) -> bool {
	if idx < 0 || idx >= len(items) {return false}
	return !items[idx].disabled && !items[idx].separator
}

@(private)
kde_combo_step_enabled :: proc(items: []KDE_Combo_Item, start, dir: int) -> int {
	if len(items) == 0 || dir == 0 {return -1}
	i := start + dir
	for i >= 0 && i < len(items) {
		if kde_combo_item_selectable(items, i) {return i}
		i += dir
	}
	return -1
}

@(private)
kde_combo_first_enabled :: proc(items: []KDE_Combo_Item) -> int {
	return kde_combo_step_enabled(items, -1, 1)
}

@(private)
kde_combo_last_enabled :: proc(items: []KDE_Combo_Item) -> int {
	return kde_combo_step_enabled(items, len(items), -1)
}

@(private)
kde_combo_items_from_strings :: proc(options: []string) -> []KDE_Combo_Item {
	out := make([]KDE_Combo_Item, len(options), context.temp_allocator)
	for s, i in options {
		out[i] = {label = s}
	}
	return out
}

// Mirrors QAbstractItemView::keyboardSearch used by QComboBoxPrivate::keyboardSearchString
// (qcombobox.cpp:3667-3678) with Qt's 400ms keyboardInputInterval.
@(private)
kde_combo_keyboard_search :: proc(cs: ^KDE_Combo_State, items: []KDE_Combo_Item, current: int, typed: string, now_ns: u64) -> int {
	if len(items) == 0 || len(typed) == 0 {return -1}
	KEY_INTERVAL_NS :: u64(400_000_000)
	timed_out := cs.search_len == 0 || now_ns - cs.last_search_ns > KEY_INTERVAL_NS
	same_single_char := !timed_out && cs.search_len == len(typed) && strings.equal_fold(string(cs.search_buf[:cs.search_len]), typed)

	if timed_out {
		n := min(len(typed), len(cs.search_buf))
		copy(cs.search_buf[:n], typed[:n])
		cs.search_len = n
	} else if !same_single_char {
		avail := len(cs.search_buf) - cs.search_len
		n := min(len(typed), avail)
		copy(cs.search_buf[cs.search_len:cs.search_len + n], typed[:n])
		cs.search_len += n
	}
	cs.last_search_ns = now_ns

	query := strings.to_lower(string(cs.search_buf[:cs.search_len]), context.temp_allocator)
	start := same_single_char ? (current + 1) % len(items) : max(current, 0)
	for offset in 0 ..< len(items) {
		idx := (start + offset) % len(items)
		if !kde_combo_item_selectable(items, idx) {continue}
		lbl := strings.to_lower(items[idx].label, context.temp_allocator)
		if strings.has_prefix(lbl, query) {
			return idx
		}
	}
	return -1
}

// Mirrors QComboBoxPrivate::returnPressed (qcombobox.cpp:1593-1655) for caller-owned dynamic lists.
kde_combo_apply_insert :: proc(items: ^[dynamic]string, selected: ^int, text: string, config: KDE_Combo_Config = {}, allocator := context.allocator) -> bool {
	if items == nil || selected == nil || text == "" || config.insert_policy == .No_Insert {return false}
	if config.max_count > 0 && len(items^) >= config.max_count && config.insert_policy != .Insert_At_Current {
		return false
	}
	if !config.duplicates_enabled {
		for item, i in items^ {
			if item == text {
				selected^ = i
				return true
			}
		}
	}
	cloned := strings.clone(text, allocator)
	idx := -1
	switch config.insert_policy {
	case .No_Insert:
		delete(cloned, allocator)
		return false
	case .Insert_At_Top:
		idx = 0
	case .Insert_At_Bottom:
		idx = len(items^)
	case .Insert_At_Current:
		if len(items^) == 0 || selected^ < 0 || selected^ >= len(items^) {
			idx = 0
		} else {
			items[selected^] = cloned
			return true
		}
	case .Insert_After_Current:
		idx = (len(items^) == 0 || selected^ < 0) ? 0 : min(selected^ + 1, len(items^))
	case .Insert_Before_Current:
		idx = (len(items^) == 0 || selected^ < 0) ? 0 : clamp(selected^, 0, len(items^))
	case .Insert_Alphabetically:
		idx = 0
		lower_new := strings.to_lower(text, context.temp_allocator)
		for item in items^ {
			if lower_new < strings.to_lower(item, context.temp_allocator) {break}
			idx += 1
		}
	}
	if idx >= 0 {
		inject_at(items, idx, cloned)
		selected^ = idx
		return true
	}
	delete(cloned, allocator)
	return false
}

@(private)
kde_combo_popup :: proc(cs: ^KDE_Combo_State, owner, focus_back: sati.Element_ID, items: []KDE_Combo_Item,
                        style: KDE_Style, config: KDE_Combo_Config, ctx: ^sati.Context) -> (picked: int, did_pick: bool) {
	picked = -1
	if !cs.open || len(items) == 0 {return}
	p := style.palette
	max_vis := config.max_visible_items > 0 ? config.max_visible_items : 10
	vis_rows := min(len(items), max_vis)
	needs_scroll := len(items) > max_vis

	cfg := sati.DEFAULT_POPOVER
	if bounds, known := sati.previous_bounds(owner, ctx); known {cfg.width = sati.fixed(bounds.width)}
	cfg.height = sati.fixed(f32(vis_rows) * 28 + 8)
	cfg.padding = sati.insets(4)
	cfg.child_gap = 0
	cfg.offset = {}
	cfg.corner_radius = sati.corners(5)
	cfg.color = p.group
	cfg.border = {width = sati.insets(1), color = p.outline}
	cfg.dismiss_on_escape = false

	scope := sati.open_popover(&cs.open, owner, cfg, "choices", ctx)
	if !scope.opened {return}

	restore_focus := false
	// Track drag-from-open (qcombobox.cpp:1008-1015: manhattanLength > 9 enables release-to-select).
	pointer := sati.get_pointer_position(ctx)
	if cs.open_from_press {
		d := abs(pointer.x - cs.open_press_pos.x) + abs(pointer.y - cs.open_press_pos.y)
		if d > 9 {cs.dragged_from_open = true}
	}
	pointer_released := sati.left_pointer_released(ctx)

	if sati.shortcut_pressed(.Up, {}, ctx) {
		if n := kde_combo_step_enabled(items, cs.highlighted, -1); n >= 0 {cs.highlighted = n}
		sati.request_frame(ctx)
	}
	if sati.shortcut_pressed(.Down, {}, ctx) {
		if n := kde_combo_step_enabled(items, cs.highlighted, 1); n >= 0 {cs.highlighted = n}
		sati.request_frame(ctx)
	}
	if sati.shortcut_pressed(.Page_Up, {}, ctx) {
		target := max(0, cs.highlighted - vis_rows)
		if !kde_combo_item_selectable(items, target) {
			if n := kde_combo_step_enabled(items, target - 1, 1); n >= 0 {target = n}
		}
		if kde_combo_item_selectable(items, target) {cs.highlighted = target}
		sati.request_frame(ctx)
	}
	if sati.shortcut_pressed(.Page_Down, {}, ctx) {
		target := min(len(items) - 1, cs.highlighted + vis_rows)
		if !kde_combo_item_selectable(items, target) {
			if n := kde_combo_step_enabled(items, target + 1, -1); n >= 0 {target = n}
		}
		if kde_combo_item_selectable(items, target) {cs.highlighted = target}
		sati.request_frame(ctx)
	}
	if sati.shortcut_pressed(.Home, {}, ctx) {
		if n := kde_combo_first_enabled(items); n >= 0 {cs.highlighted = n}
		sati.request_frame(ctx)
	}
	if sati.shortcut_pressed(.End, {}, ctx) {
		if n := kde_combo_last_enabled(items); n >= 0 {cs.highlighted = n}
		sati.request_frame(ctx)
	}
	if sati.shortcut_pressed(.Escape, {}, ctx) || sati.navigation_back_targeted(scope.focus_scope.id, ctx) {
		cs.open = false
		cs.open_from_press = false
		cs.dragged_from_open = false
		restore_focus = true
		sati.request_frame(ctx)
	} else if sati.shortcut_pressed(.Enter, {}, ctx) || sati.shortcut_pressed(.Keypad_Enter, {}, ctx) ||
	          sati.shortcut_pressed(.F4, {}, ctx) || sati.shortcut_pressed(.Down, {.Alt}, ctx) || sati.shortcut_pressed(.Up, {.Alt}, ctx) {
		if kde_combo_item_selectable(items, cs.highlighted) {
			picked = cs.highlighted
			did_pick = true
		}
		cs.open = false
		cs.open_from_press = false
		cs.dragged_from_open = false
		restore_focus = true
		sati.request_frame(ctx)
	}

	render_rows :: proc(cs: ^KDE_Combo_State, items: []KDE_Combo_Item, style: KDE_Style,
	                    pointer: [2]f32, pointer_released: bool, picked: ^int, did_pick: ^bool,
	                    restore_focus: ^bool, ctx: ^sati.Context) {
		p := style.palette
		focus := kde_focus_color(p)
		for item, i in items {
			if item.separator {
				if sati.box({width = sati.grow(), height = sati.fixed(9), alignment = {y = .Center}, padding = {left = 6, right = 6}}, sati.id("sep", u64(i)), ctx) {
					if sati.box({width = sati.grow(), height = sati.fixed(1), color = p.outline}, ctx = ctx) {}
				}
				continue
			}
			opened := sati.open_box({}, sati.id("choice", u64(i)), ctx)
			row_id := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
			resp := opened ? sati.interact(row_id, {pointer_only = true, disabled = item.disabled}, ctx) : sati.Response{}
			if !opened {continue}
			// During press-drag-release from combo button, combo still holds pointer capture so resp.hovered
			// is false; check row bounds directly against pointer so dragging highlights & selects cleanly.
			drag_over := false
			if cs.dragged_from_open && !item.disabled {
				if rb, ok := sati.previous_bounds(row_id, ctx); ok {
					drag_over = pointer.x >= rb.x && pointer.x <= rb.x + rb.width &&
					            pointer.y >= rb.y && pointer.y <= rb.y + rb.height
				}
			}
			if (resp.hovered || drag_over) && !item.disabled {cs.highlighted = i}
			is_hi := cs.highlighted == i && !item.disabled
			row_bg: sati.Color = is_hi ? sati.Color(kde_alpha(focus, 0.3)) : nil
			row_bd := [1]sati.Border{{width = sati.insets(1), color = focus}}
			if sati.configure_box({
				width = sati.grow(), height = sati.fixed(28), layout_direction = .LeftToRight,
				alignment = {y = .Center}, child_gap = 6,
				padding = {left = 8, right = 8}, corner_radius = sati.corners(4.5),
				color = row_bg, border = is_hi ? row_bd[0] : {},
			}, ctx) {
				if item.icon != sati.INVALID_IMAGE_HANDLE {
					kde_icon(item.icon, 16, ctx, item.disabled ? 0.45 : 1)
				}
				kde_text(item.label, style, ctx, color = item.disabled ? sati.Color(p.disabled) : sati.Color(p.ink))
			}
			sati.close_box(ctx)
			drag_release_pick := pointer_released && cs.dragged_from_open && (resp.hovered || drag_over) && !item.disabled
			if (resp.activated || drag_release_pick) && !item.disabled {
				picked^ = i
				did_pick^ = true
				cs.open = false
				cs.open_from_press = false
				cs.dragged_from_open = false
				restore_focus^ = true
				sati.request_frame(ctx)
			}
		}
	}

	if needs_scroll {
		scfg := sati.DEFAULT_SCROLL_PANE
		scfg.width = sati.grow()
		scfg.height = sati.grow()
		scfg.scroll = {vertical = true}
		if sati.scroll_pane(scfg, "list_scroll", ctx) {
			render_rows(cs, items, style, pointer, pointer_released, &picked, &did_pick, &restore_focus, ctx)
		}
	} else {
		render_rows(cs, items, style, pointer, pointer_released, &picked, &did_pick, &restore_focus, ctx)
	}

	if pointer_released {
		cs.open_from_press = false
		cs.dragged_from_open = false
	}

	sati.close_popover(scope, ctx)
	if restore_focus || !cs.open {
		cs.restore_focus = true
		if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {
			sati.set_focus(focus_back, true, ctx)
		}
	}
	return
}

// Non-editable Breeze QComboBox (breezestyle.cpp:7848-7928, qcombobox.cpp:3427-3678).
kde_combo_box :: proc(selected: ^int, options: []string, style: KDE_Style, widget_id: sati.ID = {},
                      ctx: ^sati.Context = nil, config: KDE_Combo_Config = {}, items_override: []KDE_Combo_Item = nil) -> bool {
	if selected == nil {return false}
	items := items_override != nil ? items_override : kde_combo_items_from_strings(options)

	opened := sati.open_box({}, widget_id, ctx)
	owner := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(owner, {
		disabled       = config.disabled,
		activate_on    = .Press,
		captures_wheel = true,
	}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)

	cs, _ := sati.element_state(KDE_Combo_State, owner, ctx)
	if cs == nil {return false}
	if cs.restore_focus && !cs.open && !config.disabled {
		if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {
			sati.set_focus(owner, true, ctx)
		}
		cs.restore_focus = false
	}

	p := style.palette
	focused := sati.get_focus(ctx) == owner && !config.disabled
	hovered := resp.hovered && !config.disabled
	down := (resp.held || cs.open) && !config.disabled
	empty := len(items) == 0

	// Breeze button frame animation (breezestyle.cpp:7849-7865).
	bg_anim := sati.animate_bool(sati.child_id(owner, "bg_anim", ctx = ctx), down, 100, ctx)
	pen_anim := sati.animate_bool(sati.child_id(owner, "pen_anim", ctx = ctx), hovered || focused || down, 100, ctx)
	base_bg := config.no_frame ? sati.RGBA{} : p.group
	bg_col := down || bg_anim > 0.001 ? kde_mix_srgb(base_bg, kde_alpha(kde_focus_color(p), 0.22), bg_anim) : base_bg
	pen_col := kde_mix_srgb(p.outline, focused ? kde_focus_color(p) : kde_hover_color(p), pen_anim)
	if config.disabled {pen_col = p.outline}
	border_w: f32 = config.no_frame && !hovered && !focused && !down ? 0 : 1

	if !sati.configure_rich_box({
		width = sati.grow(), height = sati.fixed(32), layout_direction = .LeftToRight,
		padding = {left = 8, right = 2, top = 1, bottom = 1},
		alignment = {y = .Center},
		color = bg_col, corner_radius = sati.corners(5),
		overlay_color = config.overlay_color,
		border = {{width = sati.insets(border_w), color = border_w > 0 ? pen_col : sati.RGBA{}}},
	}, ctx) {return false}

	// Label + optional leading icon (or placeholder when selected < 0).
	if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight, alignment = {y = .Center}, child_gap = 6, clip = {horizontal = true}}, "label", ctx) {
		if selected^ >= 0 && selected^ < len(items) {
			if items[selected^].icon != sati.INVALID_IMAGE_HANDLE {
				kde_icon(items[selected^].icon, 16, ctx, config.disabled ? 0.45 : 1)
			}
			kde_text(items[selected^].label, style, ctx, color = config.disabled ? sati.Color(p.disabled) : sati.Color(p.ink))
		} else if config.placeholder_text != "" {
			kde_text(config.placeholder_text, style, ctx, color = p.disabled)
		}
	}

	// Arrow (SC_ComboBoxArrow: 20x20, 10px chevron).
	arrow_col := (config.disabled || empty) ? p.disabled :
	             ((focused && !hovered) ? p.ink : kde_mix_srgb(p.ink, p.window, 0.15))
	if sati.box({width = sati.fixed(20), height = sati.fixed(20), alignment = {x = .Center, y = .Center}}, "arrow", ctx) {
		if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
			sati.draw_chevron(.Down, arrow_col, 1, ctx)
		}
	}

	// Open/close popup on press, Space, F4, Alt+Down.
	toggle_key := focused && (sati.key_pressed(.Space, owner, {}, ctx) || sati.key_pressed(.F4, owner, {}, ctx) || sati.key_pressed(.Down, owner, {.Alt}, ctx))
	if resp.pressed && !config.disabled {
		if cs.was_open {
			cs.open = false
		} else if !empty {
			cs.open = true
			cs.open_from_press = true
			cs.dragged_from_open = false
			cs.open_press_pos = sati.get_pointer_position(ctx)
			cs.highlighted = kde_combo_item_selectable(items, selected^) ? selected^ : kde_combo_first_enabled(items)
		}
		sati.request_frame(ctx)
	} else if toggle_key && !empty {
		cs.open = !cs.open
		if cs.open {
			cs.open_from_press = false
			cs.dragged_from_open = false
			cs.highlighted = kde_combo_item_selectable(items, selected^) ? selected^ : kde_combo_first_enabled(items)
		}
		sati.request_frame(ctx)
	}

	next := selected^
	if !cs.open && !config.disabled && !empty {
		if focused {
			if sati.key_pressed(.Up, owner, {}, ctx) || sati.key_pressed(.Page_Up, owner, {}, ctx) {
				if n := kde_combo_step_enabled(items, selected^, -1); n >= 0 {next = n}
			} else if sati.key_pressed(.Down, owner, {}, ctx) || sati.key_pressed(.Page_Down, owner, {}, ctx) {
				if n := kde_combo_step_enabled(items, selected^, 1); n >= 0 {next = n}
			} else if sati.key_pressed(.Home, owner, {}, ctx) {
				if n := kde_combo_first_enabled(items); n >= 0 {next = n}
			} else if sati.key_pressed(.End, owner, {}, ctx) {
				if n := kde_combo_last_enabled(items); n >= 0 {next = n}
			} else {
				now_ns := u64(sati.get_frame_time(ctx) * 1e9)
				for {
					typed, tok := sati.consume_typed_text(ctx)
					if !tok {break}
					if found := kde_combo_keyboard_search(cs, items, selected^, typed, now_ns); found >= 0 {
						next = found
					}
				}
			}
		}
		if resp.wheel_delta.y != 0 {
			dir := resp.wheel_delta.y > 0 ? -1 : 1
			if n := kde_combo_step_enabled(items, selected^, dir); n >= 0 {next = n}
		}
	}

	if picked, did_pick := kde_combo_popup(cs, owner, owner, items, style, config, ctx); did_pick {
		next = picked
	}
	cs.was_open = cs.open

	if next != selected^ && 0 <= next && next < len(items) {
		selected^ = next
		sati.request_frame(ctx)
		return true
	}
	return false
}

// Editable Breeze QComboBox with caller-owned draft (breezestyle.cpp:7837-7906, qcombobox.cpp:3427-3665).
kde_editable_combo :: proc(draft: ^[dynamic]u8, selected: ^int, options: []string, style: KDE_Style,
                            widget_id: sati.ID, ctx: ^sati.Context = nil, overlay_color: sati.Color = nil, disabled := false,
                            config: KDE_Combo_Config = {}, items_override: []KDE_Combo_Item = nil) -> sati.Text_Input_Result {
	cfg := config
	if overlay_color != nil {cfg.overlay_color = overlay_color}
	if disabled {cfg.disabled = true}
	if draft == nil || selected == nil || !kde_field_group(style, widget_id, ctx, cfg.overlay_color, cfg.disabled, framed = !cfg.no_frame) {return {}}
	defer sati.close_box(ctx)

	items := items_override != nil ? items_override : kde_combo_items_from_strings(options)
	owner := sati.get_element_id({}, ctx)
	cs, _ := sati.element_state(KDE_Combo_State, owner, ctx)
	if cs == nil {return {}}
	p := style.palette

	// Optional leading icon for current matching item in editable mode (QComboBox icon).
	if selected^ >= 0 && selected^ < len(items) && items[selected^].icon != sati.INVALID_IMAGE_HANDLE &&
	   string(draft[:]) == items[selected^].label {
		if sati.box({width = sati.fixed(22), height = sati.fixed(20), padding = {left = 6}, alignment = {y = .Center}}, "lead_icon", ctx) {
			kde_icon(items[selected^].icon, 16, ctx, cfg.disabled ? 0.45 : 1)
		}
	}

	pre_len := len(draft^)
	result := kde_field_inner(draft, style, cfg.placeholder_text, ctx, disabled = cfg.disabled, captures_wheel = true)
	field := sati.get_element_id("edit", ctx)
	if cs.restore_focus && !cs.open && !cs.completer_open && !cfg.disabled {
		if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {
			sati.set_focus(field, true, ctx)
		}
		cs.restore_focus = false
	}

	// QCompleter prefix auto-completion (Inline_Completion or Popup_Completion).
	if !cfg.disabled && len(items) > 0 && cfg.completion_mode != .No_Completion {
		typed_forward := result.changed && len(draft^) > pre_len
		if typed_forward && len(draft^) > 0 {
			prefix_lower := strings.to_lower(string(draft[:]), context.temp_allocator)
			if cfg.completion_mode == .Inline_Completion {
				is_owner, _, _, _, _ := sati.get_text_edit_state(field, ctx)
				at_end := is_owner && sati.get_text_selection(ctx).cursor == len(draft^)
				if at_end {
					for item in items {
						if item.disabled || item.separator || len(item.label) <= len(draft^) {continue}
						if strings.has_prefix(strings.to_lower(item.label, context.temp_allocator), prefix_lower) {
							typed_len := len(draft^)
							clear(draft)
							append(draft, item.label)
							sati.set_text_selection(field, typed_len, len(draft^), ctx)
							break
						}
					}
				}
			} else if cfg.completion_mode == .Popup_Completion {
				cs.completer_open = true
				cs.completer_hi = 0
				sati.request_frame(ctx)
			}
		} else if result.changed && len(draft^) == 0 {
			cs.completer_open = false
		}
	}
	cs.prev_draft_len = len(draft^)

	// Breeze SC_ComboBoxArrow: 20x20 inset 2px from right, 10px chevron, opens on press, animated hover.
	arrow_open := sati.open_box({}, "arrow", ctx)
	arrow_resp := arrow_open ? sati.interact({}, {
		pointer_only   = true,
		keep_focus     = true,
		disabled       = cfg.disabled || len(items) == 0,
		activate_on    = .Press,
		captures_wheel = true,
	}, ctx) : sati.Response{}
	if arrow_open {
		arrow_hover_anim := sati.animate_bool(sati.child_id(owner, "arr_hov", ctx = ctx), !cfg.disabled && len(items) > 0 && (arrow_resp.hovered || cs.open), 100, ctx)
		arrow_col := (cfg.disabled || len(items) == 0) ? p.disabled :
		             kde_mix_srgb(kde_mix_srgb(p.ink, p.window, 0.15), kde_hover_color(p), arrow_hover_anim)
		arr_w: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 36 : 20
		arr_h: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 28 : 20
		if sati.configure_box({width = sati.fixed(arr_w), height = sati.fixed(arr_h), padding = {right = 2},
		                  alignment = {x = .Center, y = .Center}}, ctx) {
			if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
				sati.draw_chevron(.Down, arrow_col, 1, ctx)
			}
		}
		sati.close_box(ctx)
	}

	toggle_key := sati.key_pressed(.F4, field, {}, ctx) || sati.key_pressed(.Down, field, {.Alt}, ctx)
	if arrow_resp.pressed && !cfg.disabled {
		if cs.was_open {
			cs.open = false
		} else if len(items) > 0 {
			cs.open = true
			cs.open_from_press = true
			cs.dragged_from_open = false
			cs.open_press_pos = sati.get_pointer_position(ctx)
			cs.highlighted = kde_combo_item_selectable(items, selected^) ? selected^ : kde_combo_first_enabled(items)
		}
		sati.request_frame(ctx)
	} else if toggle_key && !cfg.disabled {
		cs.open = !cs.open && len(items) > 0
		if cs.open {
			cs.open_from_press = false
			cs.dragged_from_open = false
			cs.highlighted = kde_combo_item_selectable(items, selected^) ? selected^ : kde_combo_first_enabled(items)
		}
		sati.request_frame(ctx)
	}

	next := selected^
	force_sync_draft := false
	if !cs.open && !cfg.disabled && len(items) > 0 {
		// Up/Down/PageUp/PageDown (ignoring Ctrl+Up/Down per qcombobox.cpp:3514, 3524).
		if sati.key_pressed(.Up, field, {}, ctx) || sati.key_pressed(.Page_Up, field, {}, ctx) {
			if n := kde_combo_step_enabled(items, selected^, -1); n >= 0 {next = n}
		} else if sati.key_pressed(.Down, field, {}, ctx) || sati.key_pressed(.Page_Down, field, {}, ctx) {
			if n := kde_combo_step_enabled(items, selected^, 1); n >= 0 {next = n}
		}
		// Wheel over EITHER the edit field OR the arrow steps items and blocks parent scroll_pane.
		wheel_y := result.response.wheel_delta.y + arrow_resp.wheel_delta.y
		if wheel_y != 0 {
			dir := wheel_y > 0 ? -1 : 1
			if n := kde_combo_step_enabled(items, selected^, dir); n >= 0 {next = n}
		}
	}

	if picked, did_pick := kde_combo_popup(cs, owner, field, items, style, cfg, ctx); did_pick {
		next = picked
		force_sync_draft = true // Re-selecting the same item resets edited draft text (qcombobox.cpp:1662-1665).
		cs.completer_open = false
	}
	// QCompleter Popup_Completion filtered popup.
	if cs.completer_open && !cs.open && cfg.completion_mode == .Popup_Completion && len(draft^) > 0 {
		prefix_lower := strings.to_lower(string(draft[:]), context.temp_allocator)
		matches := make([dynamic]int, 0, len(items), context.temp_allocator)
		for item, i in items {
			if item.disabled || item.separator {continue}
			if strings.has_prefix(strings.to_lower(item.label, context.temp_allocator), prefix_lower) {
				append(&matches, i)
			}
		}
		if len(matches) == 0 {
			cs.completer_open = false
		} else {
			cs.completer_hi = clamp(cs.completer_hi, 0, len(matches) - 1)
			pcfg := sati.DEFAULT_POPOVER
			if bounds, known := sati.previous_bounds(owner, ctx); known {pcfg.width = sati.fixed(bounds.width)}
			vis := min(len(matches), cfg.max_visible_items > 0 ? cfg.max_visible_items : 10)
			pcfg.height = sati.fixed(f32(vis) * 28 + 8)
			pcfg.padding = sati.insets(4)
			pcfg.child_gap = 0
			pcfg.offset = {}
			pcfg.corner_radius = sati.corners(5)
			pcfg.color = p.group
			pcfg.border = {width = sati.insets(1), color = p.outline}
			pcfg.dismiss_on_escape = false
			pscope := sati.open_popover(&cs.completer_open, owner, pcfg, "completer", ctx)
			if pscope.opened {
				if sati.shortcut_pressed(.Up, {}, ctx)   {cs.completer_hi = max(0, cs.completer_hi - 1)}
				if sati.shortcut_pressed(.Down, {}, ctx) {cs.completer_hi = min(len(matches) - 1, cs.completer_hi + 1)}
				if sati.shortcut_pressed(.Escape, {}, ctx) || sati.navigation_back_targeted(pscope.focus_scope.id, ctx) {
					cs.completer_open = false
					cs.restore_focus = true
				} else if sati.shortcut_pressed(.Enter, {}, ctx) || sati.shortcut_pressed(.Keypad_Enter, {}, ctx) {
					next = matches[cs.completer_hi]
					force_sync_draft = true
					cs.completer_open = false
					cs.restore_focus = true
				}
				focus := kde_focus_color(p)
				for orig_idx, mi in matches {
					item := items[orig_idx]
					op := sati.open_box({}, sati.id("comp", u64(orig_idx)), ctx)
					r := op ? sati.interact({}, {pointer_only = true}, ctx) : sati.Response{}
					if !op {continue}
					if r.hovered {cs.completer_hi = mi}
					is_hi := cs.completer_hi == mi
					row_bd := [1]sati.Border{{width = sati.insets(1), color = focus}}
					if sati.configure_box({
						width = sati.grow(), height = sati.fixed(28), layout_direction = .LeftToRight,
						alignment = {y = .Center}, child_gap = 6,
						padding = {left = 8, right = 8}, corner_radius = sati.corners(4.5),
						color = is_hi ? sati.Color(kde_alpha(focus, 0.3)) : nil,
						border = is_hi ? row_bd[0] : {},
					}, ctx) {
						if item.icon != sati.INVALID_IMAGE_HANDLE {kde_icon(item.icon, 16, ctx)}
						kde_text(item.label, style, ctx)
					}
					sati.close_box(ctx)
					if r.activated {
						next = orig_idx
						force_sync_draft = true
						cs.completer_open = false
						cs.restore_focus = true
					}
				}
				sati.close_popover(pscope, ctx)
			}
		}
	}
	cs.was_open = cs.open

	if (next != selected^ || force_sync_draft) && 0 <= next && next < len(items) {
		selected^ = next
		clear(draft)
		append(draft, items[next].label)
		result.changed = true
		sati.request_frame(ctx)
	}
	return result
}

// --- Breeze QSpinBox / QDoubleSpinBox & Shared Spin Arrows ---

KDE_Spin_Correction_Mode :: enum {
	Correct_To_Previous_Value,
	Correct_To_Nearest_Value,
}

KDE_Spin_Step_Type :: enum {
	Default,
	Adaptive_Decimal,
}

KDE_Spin_Button_Symbols :: enum {
	Up_Down_Arrows,
	Plus_Minus,
	No_Buttons,
}

@(private)
KDE_Spin_Validator_State :: enum {
	Invalid,
	Intermediate,
	Acceptable,
}

@(private)
KDE_Spin_Repeat :: struct {
	dir:         int, // -1, 0, +1 (magnitude 1 or 10)
	next_repeat: f64,
	interval:    f64,
}

// Unified 20x20 Breeze spin arrow control supporting press-immediate, 500ms/150ms repeat,
// 5% acceleration down to 10ms, drag-switching between Up and Down (qabstractspinbox.cpp:1299-1307),
// UpDownArrows / PlusMinus / NoButtons symbols, and keyboard press visual highlight.
@(private)
kde_spin_arrows :: proc(can_up, can_down, disabled: bool, style: KDE_Style, id: sati.ID, ctx: ^sati.Context,
                        accelerated := false, symbols: KDE_Spin_Button_Symbols = .Up_Down_Arrows,
                        kb_dir: int = 0) -> (step: int, wheel_delta: f32, wheel_mods: sati.Modifiers) {
	if symbols == .No_Buttons {return}
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {
		pointer_only   = true,
		keep_focus     = true,
		disabled       = disabled,
		captures_wheel = true,
	}, ctx) : sati.Response{}
	if !opened {return}
	defer sati.close_box(ctx)
	arr_w: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 36 : 20
	arr_h: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 28 : 20
	if !sati.configure_box({width = sati.fixed(arr_w), height = sati.fixed(arr_h), padding = {right = 2},
	                   layout_direction = .TopToBottom, alignment = {.Center, .Center}}, ctx) {return}

	rep, _ := sati.element_state(KDE_Spin_Repeat, elem, ctx)
	bounds, known := sati.previous_bounds(elem, ctx)
	now := sati.get_frame_time(ctx)
	wheel_delta = resp.wheel_delta.y
	wheel_mods = resp.wheel_modifiers

	ptr := resp.pointer_position - [2]f32{bounds.x, bounds.y}
	in_box := known && ptr.x >= 0 && ptr.x < bounds.width && ptr.y >= 0 && ptr.y < bounds.height
	hover_up := !disabled && (resp.hovered || resp.captured) && in_box && ptr.y < bounds.height * 0.5
	hover_dn := !disabled && (resp.hovered || resp.captured) && in_box && ptr.y >= bounds.height * 0.5

	if !disabled && rep != nil {
		if resp.pressed && in_box {
			press_y := resp.press_origin.y - bounds.y
			mult := .Ctrl in resp.press_modifiers ? 10 : 1
			if press_y < bounds.height * 0.5 && can_up {
				step = mult
				rep^ = {dir = mult, next_repeat = now + 0.500, interval = 0.150}
				sati.schedule_frame_in(0.500, ctx)
			} else if press_y >= bounds.height * 0.5 && can_down {
				step = -mult
				rep^ = {dir = -mult, next_repeat = now + 0.500, interval = 0.150}
				sati.schedule_frame_in(0.500, ctx)
			}
		} else if resp.captured && rep.dir != 0 {
			// QAbstractSpinBox::mouseMoveEvent: switch direction if dragged onto the opposite arrow;
			// cancel/reset if dragged outside both arrows or at limit.
			mult := abs(rep.dir)
			want_dir := 0
			if hover_up && can_up {want_dir = mult}
			else if hover_dn && can_down {want_dir = -mult}
			if want_dir == 0 {
				rep^ = {}
			} else {
				if (want_dir > 0) != (rep.dir > 0) {
					rep.dir = want_dir
					step = want_dir
					rep.interval = 0.150
					rep.next_repeat = now + 0.500
				} else if now >= rep.next_repeat {
					step = rep.dir
					if accelerated {rep.interval = max(0.010, rep.interval * 0.95)}
					rep.next_repeat = now + rep.interval
				}
				sati.schedule_frame_in(f32(max(rep.next_repeat - now, 0.01)), ctx)
			}
		} else if !resp.captured {
			rep^ = {}
		}
	}

	p := style.palette
	base_arrow := kde_mix_srgb(p.ink, p.view, 0.15)
	hover_col := kde_hover_color(p)
	up_col := (disabled || !can_up) ? p.disabled : ((hover_up || kb_dir > 0) ? hover_col : base_arrow)
	dn_col := (disabled || !can_down) ? p.disabled : ((hover_dn || kb_dir < 0) ? hover_col : base_arrow)

	if sati.box({width = sati.grow(), height = sati.fixed(10), alignment = {.Center, .Center}}, ctx = ctx) {
		if symbols == .Plus_Minus {
			sati.draw_line({5, 5}, {13, 5}, up_col, 1, false, .Local, ctx)
			sati.draw_line({9, 1}, {9, 9}, up_col, 1, false, .Local, ctx)
		} else if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
			sati.draw_chevron(.Up, up_col, 1, ctx)
		}
	}
	if sati.box({width = sati.grow(), height = sati.fixed(10), alignment = {.Center, .Center}}, ctx = ctx) {
		if symbols == .Plus_Minus {
			sati.draw_line({5, 5}, {13, 5}, dn_col, 1, false, .Local, ctx)
		} else if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
			sati.draw_chevron(.Down, dn_col, 1, ctx)
		}
	}
	return
}

@(private)
KDE_Spin_State :: struct {
	draft_buf:    [128]u8,
	draft_len:    int,
	prev_buf:     [128]u8,
	prev_len:     int,
	wheel_rem:    f32,
	synced:       bool,
	last_val:     f64,
	was_focused:         bool,
	pending_emit:        bool,
	pending_select_body: bool,
}

KDE_Spin_Config :: struct {
	minimum:              f64,
	maximum:              f64,
	single_step:          f64,
	decimals:             int,
	wrapping:             bool,
	disabled:             bool,
	read_only:            bool,
	accelerated:          bool,
	no_keyboard_tracking: bool, // false (default) == Qt keyboardTracking = true
	correction_mode:      KDE_Spin_Correction_Mode,
	step_type:            KDE_Spin_Step_Type,
	button_symbols:       KDE_Spin_Button_Symbols,
	prefix:               string,
	suffix:               string,
	special_value_text:   string,
	show_group_separator: bool,
	display_integer_base: int, // 0 or 10 = decimal; 2..36 supported for integer spin boxes
	no_frame:             bool,
	alignment:            sati.Text_Alignment,
	locale:               sati.Locale,
}

@(private)
kde_spin_set_buf :: proc(buf: ^[128]u8, length: ^int, s: string) {
	n := min(len(s), len(buf^))
	copy(buf[:n], s[:n])
	length^ = n
}

@(private)
kde_spin_round :: proc(v: f64, decimals: int) -> f64 {
	if decimals <= 0 {return math.round(v)}
	scale := math.pow10_f64(f64(decimals))
	r := math.round(v * scale) / scale
	return r == 0 ? 0 : r
}

@(private)
kde_spin_adaptive_step :: proc(v: f64, steps: int, decimals: int) -> f64 {
	if decimals <= 0 {
		// QSpinBoxPrivate::calculateAdaptiveDecimalStep (qspinbox.cpp:1147-1161)
		iv := i64(math.round(v))
		av := abs(iv)
		if av < 100 {return 1}
		val_neg := iv < 0
		step_neg := steps < 0
		comp := i64(val_neg == step_neg ? 0 : 1)
		lg := int(math.log10(f64(av - comp))) - 1
		return math.pow10_f64(f64(max(lg, 0)))
	}
	// QDoubleSpinBoxPrivate::calculateAdaptiveDecimalStep (qspinbox.cpp:1397-1416)
	min_step := math.pow10_f64(f64(-decimals))
	av := abs(v)
	if av < min_step {return min_step}
	if (v < 0) != (steps < 0) {av /= 1.01}
	shift := math.pow10_f64(1 - math.floor(math.log10(av)))
	abs_rounded := math.round(av * shift) / shift
	lg := math.floor(math.log10(abs_rounded)) - 1
	return max(min_step, math.pow10_f64(lg))
}

@(private)
kde_spin_format_string :: proc(v: f64, config: KDE_Spin_Config, ctx: ^sati.Context = nil) -> string {
	if config.special_value_text != "" && abs(v - config.minimum) < 1e-9 {
		return config.special_value_text
	}
	loc := sati.locale_resolve(config.locale, ctx)
	num_str: string
	base := config.display_integer_base
	if config.decimals <= 0 {
		iv := i64(math.round(v))
		num_str = sati.locale_format_int(iv, loc, config.show_group_separator, base, context.temp_allocator)
	} else {
		num_str = sati.locale_format_float(kde_spin_round(v, config.decimals), config.decimals, loc, config.show_group_separator, context.temp_allocator)
	}
	if config.prefix == "" && config.suffix == "" {return num_str}
	return fmt.tprintf("%s%s%s", config.prefix, num_str, config.suffix)
}

// Mirrors QSpinBoxPrivate::validateAndInterpret & QDoubleSpinBoxPrivate::validateAndInterpret
// (qspinbox.cpp:1079-1145, 1265-1384) with Locale-aware decimal/group/sign handling.
@(private)
kde_spin_validate :: proc(raw: string, config: KDE_Spin_Config, ctx: ^sati.Context = nil) -> (state: KDE_Spin_Validator_State, parsed: f64) {
	if config.special_value_text != "" && raw == config.special_value_text {
		return .Acceptable, config.minimum
	}
	loc := sati.locale_resolve(config.locale, ctx)
	s := raw
	if config.prefix != "" {
		if strings.has_prefix(s, config.prefix) {
			s = s[len(config.prefix):]
		} else if strings.has_prefix(config.prefix, s) {
			return .Intermediate, config.minimum
		} else {
			return .Invalid, config.minimum
		}
	}
	if config.suffix != "" {
		if strings.has_suffix(s, config.suffix) {
			s = s[:len(s) - len(config.suffix)]
		} else {
			return .Invalid, config.minimum
		}
	}
	s = strings.trim_space(s)
	min_v := config.minimum
	max_v := config.maximum

	// Normalize locale negative/positive signs to ASCII '-'/'+' for parsing.
	if loc.negative_sign != "-" && strings.has_prefix(s, loc.negative_sign) {
		s = fmt.tprintf("-%s", s[len(loc.negative_sign):])
	} else if loc.positive_sign != "+" && strings.has_prefix(s, loc.positive_sign) {
		s = fmt.tprintf("+%s", s[len(loc.positive_sign):])
	}

	if max_v != min_v && (len(s) == 0 || (min_v < 0 && s == "-") || (max_v >= 0 && s == "+")) {
		return .Intermediate, min_v
	}
	if len(s) > 0 && s[0] == '-' && min_v >= 0 {
		return .Invalid, min_v
	}

	// Strip optional locale group separators when enabled (or range >= 1000).
	clean := s
	if loc.group_separator != "" && strings.contains(s, loc.group_separator) {
		if !config.show_group_separator && max_v < 1000 && min_v > -1000 {
			return .Invalid, min_v
		}
		dup_sep := fmt.tprintf("%s%s", loc.group_separator, loc.group_separator)
		if strings.contains(s, dup_sep) || strings.has_prefix(s, loc.group_separator) {return .Invalid, min_v}
		clean, _ = strings.remove_all(s, loc.group_separator, context.temp_allocator)
	}

	if config.decimals <= 0 {
		base := (config.display_integer_base >= 2 && config.display_integer_base <= 36) ? config.display_integer_base : 10
		iv, ok := strconv.parse_i64_of_base(clean, base)
		if !ok {return .Invalid, min_v}
		fv := f64(iv)
		if fv >= min_v && fv <= max_v {return .Acceptable, fv}
		if min_v == max_v {return .Invalid, min_v}
		if (fv >= 0 && fv > max_v) || (fv < 0 && fv < min_v) {return .Invalid, min_v}
		return .Intermediate, fv
	}

	// Normalize locale decimal point to '.' for float parsing (rejecting foreign '.' if decimal_point != ".").
	if loc.decimal_point != "." {
		if strings.index_byte(clean, '.') >= 0 {return .Invalid, min_v}
		clean, _ = strings.replace_all(clean, loc.decimal_point, ".", context.temp_allocator)
	}

	// Double spin box validation.
	if max_v != min_v && (clean == "." || (min_v < 0 && clean == "-.") || (max_v >= 0 && clean == "+.")) {
		return .Intermediate, min_v
	}
	dot := strings.index_byte(clean, '.')
	if dot >= 0 {
		if strings.index_byte(clean[dot + 1:], '.') >= 0 {return .Invalid, min_v}
		if len(clean) - dot - 1 > config.decimals {return .Invalid, min_v}
	}
	for b, i in clean {
		if (b >= '0' && b <= '9') || b == '.' {continue}
		if (b == '-' || b == '+') && i == 0 {continue}
		return .Invalid, min_v
	}
	fv, ok := strconv.parse_f64(clean)
	if !ok || math.is_nan(fv) || math.is_inf(fv) {return .Invalid, min_v}
	if fv >= min_v && fv <= max_v {return .Acceptable, kde_spin_round(fv, config.decimals)}
	if min_v == max_v {return .Invalid, min_v}
	if (fv >= 0 && fv > max_v) || (fv < 0 && fv < min_v) {return .Invalid, min_v}
	return .Intermediate, fv
}

@(private)
kde_spin_select_body :: proc(field: sati.Element_ID, total_len: int, config: KDE_Spin_Config, st: ^KDE_Spin_State, ctx: ^sati.Context) {
	is_owner, _, _, _, _ := sati.get_text_edit_state(field, ctx)
	if !is_owner {
		if st != nil {st.pending_select_body = true}
		return
	}
	start := min(len(config.prefix), total_len)
	end := max(start, total_len - len(config.suffix))
	sati.set_text_selection(field, start, end, ctx)
	if st != nil {st.pending_select_body = false}
}

@(private)
kde_spin_core :: proc(value: ^f64, style: KDE_Style, config: KDE_Spin_Config, id: sati.ID, ctx: ^sati.Context) -> bool {
	if value == nil || config.maximum < config.minimum {return false}
	if !kde_field_group(style, id, ctx, disabled = config.disabled, framed = !config.no_frame) {return false}
	defer sati.close_box(ctx)

	owner := sati.get_element_id({}, ctx)
	st, _ := sati.element_state(KDE_Spin_State, owner, ctx)
	if st == nil {return false}
	old := value^
	value^ = clamp(kde_spin_round(value^, config.decimals), config.minimum, config.maximum)

	if !st.synced || (!st.pending_emit && abs(st.last_val - value^) > 1e-9) {
		formatted := kde_spin_format_string(value^, config, ctx)
		kde_spin_set_buf(&st.draft_buf, &st.draft_len, formatted)
		kde_spin_set_buf(&st.prev_buf, &st.prev_len, formatted)
		st.last_val = value^
		st.synced = true
	}

	// Allocate temp dynamic slice header in temp_allocator so KDE_Spin_State never leaks heap memory
	// and kde_field_inner never receives a stack-local address.
	draft := new([dynamic]u8, context.temp_allocator)
	draft^ = make([dynamic]u8, st.draft_len, max(st.draft_len + 16, 64), context.temp_allocator)
	copy(draft[:], st.draft_buf[:st.draft_len])

	field := sati.get_element_id("edit", ctx)
	pre_focused := sati.get_focus(ctx) == field
	// Typing while specialValueText is displayed replaces specialValueText cleanly instead of appending to it.
	if pre_focused && !config.disabled && !config.read_only && config.special_value_text != "" &&
	   string(st.draft_buf[:st.draft_len]) == config.special_value_text {
		if sati.has_pending_text_input(ctx) {
			sati.set_text_selection(field, 0, st.draft_len, ctx)
		}
	}
	// Prefix/suffix-aware Ctrl+A, Shift+Home, Shift+End before text_input consumes them (qabstractspinbox.cpp:1036-1065).
	if pre_focused && !config.disabled && (config.prefix != "" || config.suffix != "") {
		if sati.key_pressed(.A, field, {.Ctrl}, ctx) {
			kde_spin_select_body(field, st.draft_len, config, st, ctx)
		} else if sati.key_pressed(.Home, field, {.Shift}, ctx) {
			sati.set_text_cursor(field, min(len(config.prefix), st.draft_len), ctx)
		} else if sati.key_pressed(.End, field, {.Shift}, ctx) {
			start := min(len(config.prefix), st.draft_len)
			sati.set_text_cursor(field, max(start, st.draft_len - len(config.suffix)), ctx)
		}
	}

	res := kde_field_inner(draft, style, "", ctx,
		read_only = config.read_only,
		disabled = config.disabled,
		captures_wheel = true,
		disable_context_menu = true,
		text_alignment = config.alignment,
	)
	focused := sati.get_focus(ctx) == field
	if st.pending_select_body && focused {
		kde_spin_select_body(field, st.draft_len, config, st, ctx)
	}

	if res.changed {
		new_text := string(draft[:])
		vstate, parsed := kde_spin_validate(new_text, config, ctx)
		switch vstate {
		case .Invalid:
			// QLineEdit validator rejection: revert to previous valid/intermediate text.
			clear(draft)
			append(draft, ..st.prev_buf[:st.prev_len])
			sati.clamp_text_selection(field, string(draft[:]), ctx)
			sati.request_frame(ctx)
		case .Intermediate:
			kde_spin_set_buf(&st.draft_buf, &st.draft_len, new_text)
			kde_spin_set_buf(&st.prev_buf, &st.prev_len, new_text)
			st.pending_emit = true
		case .Acceptable:
			kde_spin_set_buf(&st.draft_buf, &st.draft_len, new_text)
			kde_spin_set_buf(&st.prev_buf, &st.prev_len, new_text)
			if !config.no_keyboard_tracking {
				value^ = parsed
				st.last_val = parsed
				st.pending_emit = false
			} else {
				st.pending_emit = true
			}
		}
	}

	can_up := !config.read_only && (config.wrapping || value^ < config.maximum - 1e-9)
	can_down := !config.read_only && (config.wrapping || value^ > config.minimum + 1e-9)

	key_steps := 0
	if focused && !config.disabled && !config.read_only {
		if sati.key_pressed(.Up, field, {.Ctrl}, ctx)   {if can_up {key_steps += 10}}
		else if sati.key_pressed(.Up, field, {}, ctx)   {if can_up {key_steps += 1}}
		if sati.key_pressed(.Down, field, {.Ctrl}, ctx) {if can_down {key_steps -= 10}}
		else if sati.key_pressed(.Down, field, {}, ctx) {if can_down {key_steps -= 1}}
		if sati.key_pressed(.Page_Up, field, {}, ctx)   {if can_up {key_steps += 10}}
		if sati.key_pressed(.Page_Down, field, {}, ctx) {if can_down {key_steps -= 10}}
	}

	arrow_step, arrow_wheel_y, arrow_wheel_mods := kde_spin_arrows(
		can_up, can_down, config.disabled, style, "arrows", ctx,
		accelerated = config.accelerated, symbols = config.button_symbols, kb_dir = key_steps,
	)

	// Wheel over EITHER the edit field OR the arrows (with fractional remainder).
	wheel_y := res.response.wheel_delta.y + arrow_wheel_y
	wheel_mods := res.response.wheel_delta.y != 0 ? res.response.wheel_modifiers : arrow_wheel_mods
	wheel_steps := 0
	if !config.disabled && !config.read_only && wheel_y != 0 {
		st.wheel_rem += wheel_y
		whole := int(math.trunc(f64(st.wheel_rem)))
		st.wheel_rem -= f32(whole)
		if whole != 0 {
			allowed := (whole > 0 && can_up) || (whole < 0 && can_down)
			if allowed {
				mult := .Ctrl in wheel_mods ? 10 : 1
				wheel_steps = whole * mult
			}
		}
	}

	// QAbstractSpinBox::contextMenuEvent: standard edit menu + Step up / Step down.
	menu_step := 0
	if !config.disabled {
		if res.response.secondary_pressed && !focused {
			sati.set_focus(field, true, ctx)
			focused = true
		}
		is_owner, has_sel, ed_undo, ed_redo, _ := sati.get_text_edit_state(field, ctx)
		can_undo := is_owner && !config.read_only && ed_undo
		can_redo := is_owner && !config.read_only && ed_redo
		can_cut := is_owner && !config.read_only && has_sel
		can_copy := is_owner && has_sel
		can_paste := !config.read_only && sati.has_clipboard_text(ctx)
		menu_items := [?]sati.Menu_Item{
			{label = "Undo", shortcut = "Ctrl+Z", disabled = !can_undo},
			{label = "Redo", shortcut = "Ctrl+Y", disabled = !can_redo},
			{separator = true},
			{label = "Cut", shortcut = "Ctrl+X", disabled = !can_cut},
			{label = "Copy", shortcut = "Ctrl+C", disabled = !can_copy},
			{label = "Paste", shortcut = "Ctrl+V", disabled = !can_paste},
			{separator = true},
			{label = "Select All", shortcut = "Ctrl+A", disabled = st.draft_len == 0},
			{separator = true},
			{label = "Step up", disabled = !can_up},
			{label = "Step down", disabled = !can_down},
		}
		if idx, clicked := sati.context_menu(field, menu_items[:], ctx = ctx); clicked {
			switch idx {
			case 0: sati.push_text_command(field, .Undo, ctx)
			case 1: sati.push_text_command(field, .Redo, ctx)
			case 3: sati.push_text_command(field, .Cut, ctx)
			case 4: sati.push_text_command(field, .Copy, ctx)
			case 5: sati.push_text_command(field, .Paste, ctx)
			case 7: kde_spin_select_body(field, st.draft_len, config, st, ctx)
			case 9: menu_step = 1
			case 10: menu_step = -1
			}
		}
	}

	total_steps := arrow_step + key_steps + wheel_steps + menu_step
	if total_steps != 0 {
		if st.pending_emit {
			vstate, parsed := kde_spin_validate(string(st.draft_buf[:st.draft_len]), config, ctx)
			if vstate == .Acceptable {
				value^ = parsed
			} else if vstate == .Intermediate && config.correction_mode == .Correct_To_Nearest_Value {
				value^ = clamp(kde_spin_round(parsed, config.decimals), config.minimum, config.maximum)
			}
		}
		step_size := config.single_step > 0 ? config.single_step : 1
		if config.step_type == .Adaptive_Decimal {
			step_size = kde_spin_adaptive_step(value^, total_steps, config.decimals)
		}
		next := value^ + f64(total_steps) * step_size
		if config.wrapping {
			// Mirror QAbstractSpinBoxPrivate::bound: clamp to boundary first unless already at boundary.
			if next > config.maximum + 1e-9 {
				next = abs(value^ - config.maximum) <= 1e-9 ? config.minimum : config.maximum
			} else if next < config.minimum - 1e-9 {
				next = abs(value^ - config.minimum) <= 1e-9 ? config.maximum : config.minimum
			}
		}
		value^ = clamp(kde_spin_round(next, config.decimals), config.minimum, config.maximum)
		formatted := kde_spin_format_string(value^, config, ctx)
		kde_spin_set_buf(&st.draft_buf, &st.draft_len, formatted)
		kde_spin_set_buf(&st.prev_buf, &st.prev_len, formatted)
		st.last_val = value^
		st.pending_emit = false
		if .Touch_Screen not_in sati.get_platform_capabilities(ctx) || key_steps != 0 {
			sati.set_focus(field, true, ctx)
			kde_spin_select_body(field, st.draft_len, config, st, ctx)
		}
		sati.request_frame(ctx)
	}

	// Commit on Enter (clearing undo + selecting body) or focus-out (applying correctionMode).
	if res.submitted || (st.was_focused && !focused) {
		if res.submitted {sati.text_clear_undo(field, ctx)}
		vstate, parsed := kde_spin_validate(string(st.draft_buf[:st.draft_len]), config, ctx)
		if vstate == .Acceptable {
			value^ = parsed
		} else if vstate == .Intermediate && config.correction_mode == .Correct_To_Nearest_Value {
			value^ = clamp(kde_spin_round(parsed, config.decimals), config.minimum, config.maximum)
		}
		formatted := kde_spin_format_string(value^, config, ctx)
		kde_spin_set_buf(&st.draft_buf, &st.draft_len, formatted)
		kde_spin_set_buf(&st.prev_buf, &st.prev_len, formatted)
		st.last_val = value^
		st.pending_emit = false
		if res.submitted {kde_spin_select_body(field, st.draft_len, config, st, ctx)}
		sati.request_frame(ctx)
	}
	st.was_focused = focused
	return abs(old - value^) > 1e-9
}

kde_spin_box :: proc(value: ^i32, minimum, maximum: i32, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil,
                     single_step: i32 = 1, wrapping := false, disabled := false, read_only := false,
                     config: KDE_Spin_Config = {}) -> bool {
	if value == nil {return false}
	cfg := config
	cfg.minimum = f64(minimum)
	cfg.maximum = f64(maximum)
	cfg.single_step = f64(max(single_step, 1))
	cfg.decimals = 0
	cfg.wrapping = wrapping || config.wrapping
	cfg.disabled = disabled || config.disabled
	cfg.read_only = read_only || config.read_only
	v := f64(value^)
	changed := kde_spin_core(&v, style, cfg, id, ctx)
	value^ = i32(math.round(v))
	return changed
}

kde_double_spin_box :: proc(value: ^f64, minimum, maximum: f64, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil,
                            single_step: f64 = 1.0, decimals: int = 2, wrapping := false,
                            disabled := false, read_only := false, config: KDE_Spin_Config = {}) -> bool {
	if value == nil {return false}
	cfg := config
	cfg.minimum = minimum
	cfg.maximum = maximum
	cfg.single_step = single_step
	cfg.decimals = max(decimals, 0)
	cfg.wrapping = wrapping || config.wrapping
	cfg.disabled = disabled || config.disabled
	cfg.read_only = read_only || config.read_only
	return kde_spin_core(value, style, cfg, id, ctx)
}

// KColorButton paints a recessed swatch inside its Breeze push-button bevel.
kde_color_button :: proc(color: sati.RGBA, style: KDE_Style, id: sati.ID, ctx: ^sati.Context = nil, disabled := false) -> bool {
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {disabled = disabled, disable_enter_activation = true}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	p := style.palette
	fill, outline, _, show_shadow := kde_draw_button_frame(elem, resp, resp.held, {disabled = disabled}, style, ctx)
	if !sati.configure_box({width = sati.grow(min = 80), height = sati.fixed(32), padding = sati.insets(1)}, ctx) {return false}
	shadow := [1]sati.Shadow{{color = sati.RGBA{0, 0, 0, 0.125}, offset = {0, 1}}}
	if sati.rich_box({width = sati.grow(), height = sati.grow(), padding = sati.insets(5), corner_radius = sati.corners(5),
	        color = fill, border = {{width = sati.insets(1), color = outline}},
	        shadow = show_shadow ? shadow[:] : nil}, ctx = ctx) {
		swatch_fill := disabled ? p.window : color
		if sati.box({width = sati.grow(), height = sati.grow(), color = swatch_fill,
		        border = {width = sati.insets(1), color = p.outline}}, ctx = ctx) {}
	}
	return resp.activated
}

KDE_Password_Reveal_Mode :: enum {
	Always,
	Only_New,
	Never,
}

@(private)
KDE_Password_State :: struct {
	revealed:          bool,
	inited:            bool,
	started_non_empty: bool,
	cleared_once:      bool,
}

// KPasswordLineEdit: QLineEdit in Password mode with trailing visibility toggle button.
// Supports .Always, .Only_On_New (hides toggle on pre-populated password until cleared), .Never, read_only, disabled.
kde_password_field :: proc(buffer: ^[dynamic]u8, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil,
                           reveal_mode: KDE_Password_Reveal_Mode = .Always, placeholder: string = "",
                           disabled := false, read_only := false) -> sati.Text_Input_Result {
	if buffer == nil || !kde_field_group(style, id, ctx, disabled = disabled) {return {}}
	defer sati.close_box(ctx)
	owner := sati.get_element_id({}, ctx)
	pst, _ := sati.element_state(KDE_Password_State, owner, ctx)
	if pst != nil {
		if !pst.inited {
			pst.inited = true
			pst.started_non_empty = len(buffer^) > 0
		}
		if len(buffer^) == 0 {
			pst.cleared_once = true
			pst.revealed = false
		}
	}
	allow_reveal := reveal_mode == .Always ||
	                (reveal_mode == .Only_New && (pst == nil || !pst.started_non_empty || pst.cleared_once))
	revealed := pst != nil && pst.revealed && allow_reveal
	res := kde_field_inner(buffer, style, placeholder, ctx, read_only = read_only, disabled = disabled, password = !revealed)

	show_toggle := !disabled && allow_reveal && (revealed || len(buffer^) > 0)
	if show_toggle && pst != nil {
		opened := sati.open_box({}, "reveal", ctx)
		resp := opened ? sati.interact({}, {pointer_only = true, keep_focus = true}, ctx) : sati.Response{}
		if opened {
			if resp.hovered {sati.set_cursor(.Default, ctx)}
			p := style.palette
			ink := resp.hovered || resp.held ? kde_hover_color(p) : kde_mix_srgb(p.ink, p.view, 0.2)
			rev_w: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 36 : 22
			rev_h: f32 = .Touch_Screen in sati.get_platform_capabilities(ctx) ? 28 : 18
			if sati.configure_box({width = sati.fixed(rev_w), height = sati.fixed(rev_h), padding = {right = 4},
			                  alignment = {.Center, .Center}}, ctx) {
				sati.draw_circle({9, 9}, 5.5, ink, 1.25, ctx = ctx)
				sati.draw_circle({9, 9}, 2.2, ink, ctx = ctx)
				if !revealed {
					sati.draw_line({3, 14}, {15, 4}, ink, 1.4, true, .Local, ctx)
				}
			}
			sati.close_box(ctx)
			if resp.activated {
				pst.revealed = !pst.revealed
				if .Touch_Screen not_in sati.get_platform_capabilities(ctx) {
					sati.set_focus("edit", true, ctx)
				}
				sati.request_frame(ctx)
			}
		}
	}
	return res
}

KDE_Message_Type :: enum {
	Positive,
	Information,
	Warning,
	Error,
}

@(private)
KDE_Message_State :: struct {
	progress:  f32,
	last_time: f64,
	inited:    bool,
}

// KMessageWidget: dynamic 0.2 accent blend over parent window, 2.4px radius,
// selectable text, optional action buttons, optional flat close button, and 500ms animation.
// Returns the clicked action index (0..len(actions)-1) or -1 if none was clicked.
kde_message_widget :: proc(visible: ^bool, message: string, type: KDE_Message_Type, style: KDE_Style,
                           icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE, close_icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE,
                           id: sati.ID = {}, ctx: ^sati.Context = nil, close_button_visible := true, actions: []string = nil) -> int {
	if visible == nil {return -1}
	elem := sati.get_element_id(id, ctx)
	mst, _ := sati.element_state(KDE_Message_State, elem, ctx)
	target := f32(visible^ ? 1 : 0)
	progress := target
	now := sati.get_frame_time(ctx)
	if mst != nil {
		if !mst.inited {
			mst.progress = target
			mst.last_time = now
			mst.inited = true
		} else if mst.progress != target {
			dt := f32(clamp(now - mst.last_time, 0, 0.05))
			step := dt / 0.500
			if target > mst.progress {mst.progress = min(mst.progress + step, 1)}
			else {mst.progress = max(mst.progress - step, 0)}
			if mst.progress != target {sati.request_frame(ctx)}
		}
		mst.last_time = now
		progress = mst.progress
	}
	if progress <= 0.001 {return -1}

	p := style.palette
	accent: sati.RGBA
	switch type {
	case .Positive:    accent = kde_srgb(0x27ae60)
	case .Information: accent = kde_srgb(0x3daee9)
	case .Warning:     accent = kde_srgb(0xf67400)
	case .Error:       accent = kde_srgb(0xda4453)
	}
	fill := kde_mix_srgb(p.window, accent, 0.2)
	h_factor := min(progress * 2, 1)
	opacity := progress * progress
	clicked_action := -1
	if sati.rich_box({width = sati.grow(), height = sati.fixed(42 * h_factor), color = fill, opacity = opacity,
	        padding = sati.insets(6), layout_direction = .LeftToRight, child_gap = 6,
	        alignment = {y = .Center}, corner_radius = sati.corners(2.4), clip = {vertical = true},
	        border = {{width = sati.insets(1), color = accent}}}, id, ctx) {
		kde_icon(icon, 22, ctx)
		sati.selectable_text(message, {font = style.font, font_size = style.font_size, color = p.ink,
		                          width = sati.grow(), height = sati.fit()}, "msg-text", ctx)
		for act, i in actions {
			if kde_button(act, style, {width = sati.fit(min = 52)}, sati.Element_Key{name = "msg-act", index = u64(i)}, ctx) {
				clicked_action = i
			}
		}
		if close_button_visible {
			if kde_button("", style, {width = sati.fixed(28), icon = close_icon, flat = true}, "close-message", ctx) {
				visible^ = false
				sati.request_frame(ctx)
			}
		}
	}
	return clicked_action
}

// KTitleWidget: Breeze banner header with bold title, optional subtitle comment, and optional icon.
kde_title_widget :: proc(title: string, style: KDE_Style, comment: string = "",
                         icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE, id: sati.ID = {}, ctx: ^sati.Context = nil) {
	p := style.palette
	if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight, child_gap = 10,
	        padding = {left = 8, right = 8, top = 6, bottom = 6}, alignment = {y = .Center}}, id, ctx) {
		if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .TopToBottom, child_gap = 2}, ctx = ctx) {
			kde_text(title, style, ctx, p.ink, size = style.font_size + 4, bold = true)
			if comment != "" {
				kde_text(comment, style, ctx, p.disabled)
			}
		}
		if icon != sati.INVALID_IMAGE_HANDLE {kde_icon(icon, 24, ctx)}
	}
}

// KCollapsibleGroupBox: 20x20 hover-tinted chevron, toggles on press/Space/Enter/Alt+mnemonic, 150ms height animation.
kde_collapsible_group_box_open :: proc(title: string, expanded: ^bool, style: KDE_Style,
                                       id: sati.ID = {}, ctx: ^sati.Context = nil, disabled := false) -> bool {
	if expanded == nil {return false}
	if !sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .TopToBottom}, id, ctx) {return false}
	owner := sati.get_element_id({}, ctx)
	p := style.palette

	h_open := sati.open_box({}, "header", ctx)
	resp := h_open ? sati.interact({}, {activate_on = .Press, disabled = disabled}, ctx) : sati.Response{}
	if h_open {
		m := kde_parse_mnemonic(title)
		mnemonic_hit := !disabled && m.key != .None && sati.shortcut_pressed(m.key, {.Alt}, ctx)
		if !disabled && (resp.pressed || resp.activated || mnemonic_hit) {
			expanded^ = !expanded^
			sati.request_frame(ctx)
		}
		arr_col := disabled ? p.disabled : ((resp.hovered || resp.focused) ? kde_hover_color(p) : p.ink)
		if sati.configure_box({width = sati.grow(), height = sati.fixed(22), layout_direction = .LeftToRight,
		                  child_gap = 4, alignment = {y = .Center}}, ctx) {
			if sati.box({width = sati.fixed(20), height = sati.fixed(20), alignment = {.Center, .Center}}, ctx = ctx) {
				if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
					sati.draw_chevron(expanded^ ? .Down : .Right, arr_col, 1, ctx)
				}
			}
			kde_mnemonic_text(title, style, ctx, color = disabled ? sati.Color(p.disabled) : sati.Color(p.ink))
		}
		sati.close_box(ctx)
	}

	t := sati.animate_bool(sati.child_id(owner, "col_anim", ctx = ctx), expanded^, 150, ctx)
	if t <= 0.001 {
		sati.close_box(ctx)
		return false
	}
	body_id := sati.child_id(owner, "body", ctx = ctx)
	h := sati.fit()
	if t < 0.999 {
		if prev, ok := sati.previous_bounds(body_id, ctx); ok && prev.height > 0 {
			h = sati.fixed(prev.height * t)
		}
	}
	if !sati.open_box({width = sati.grow(), height = h, padding = {left = 20, top = 4}, child_gap = 6,
	              layout_direction = .TopToBottom, clip = {vertical = t < 0.999}}, body_id, ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

kde_collapsible_group_box_close :: proc(ctx: ^sati.Context = nil) {
	sati.close_box(ctx) // body
	sati.close_box(ctx) // outer
}

@(private)
kde_full_date_text :: proc(date: KDE_Date) -> string {
	return fmt.tprintf("%d/%d/%04d", date.month, date.day, date.year)
}

@(private)
kde_full_date_parse :: proc(text: string) -> (date: KDE_Date, ok: bool) {
	parts := strings.split(text, "/", context.temp_allocator)
	if len(parts) != 3 || len(parts[2]) != 4 {return}
	parts_int: [3]int
	for part, i in parts {
		n, valid := strconv.parse_int(part, 10)
		if !valid {return}
		parts_int[i] = n
	}
	d, err := datetime.components_to_date(parts_int[2], parts_int[0], parts_int[1])
	return d, err == .None && kde_bound_date(d) == d
}

@(private)
kde_date_shift_month :: proc(date: KDE_Date, months: i64) -> KDE_Date {
	m := date.year*12 + i64(date.month)-1 + months
	m = clamp(m, KDE_MIN_DATE.year*12+i64(KDE_MIN_DATE.month)-1, KDE_MAX_DATE.year*12+11)
	last, _ := datetime.last_day_of_month(m/12, m%12+1)
	return {m/12, i8(m%12+1), min(date.day, last)}
}

@(private)
kde_date_shift_day :: proc(date: KDE_Date, days: int) -> KDE_Date {
	ordinal := clamp(kde_date_ordinal(date)+datetime.Ordinal(days), kde_date_ordinal(KDE_MIN_DATE), kde_date_ordinal(KDE_MAX_DATE))
	shifted, _ := datetime.ordinal_to_date(ordinal)
	return shifted
}

@(private)
kde_date_week_choices :: proc(date: KDE_Date, style: KDE_Style, ctx: ^sati.Context) -> (KDE_Date, bool) {
	jan := kde_date_ordinal({date.year, 1, 1})
	jan_fourth := jan + 3
	week_one := jan_fourth - datetime.Ordinal((int(datetime.day_of_week(jan_fourth))+6)%7)
	week_start := jan - datetime.Ordinal((int(datetime.day_of_week(jan))+6)%7)
	dec := kde_date_ordinal({date.year, 12, 31})
	ordinal := kde_date_ordinal(date)
	weekday := (int(datetime.day_of_week(ordinal))+6)%7
	current := int((ordinal-week_start)/7)
	labels: [54]string
	count := int((dec-week_start)/7)+1
	for i in 0..<count {
		monday := week_start + datetime.Ordinal(i*7)
		week := int((monday-week_one)/7)+1
		suffix := ""
		if week < 1 {
			previous_fourth := kde_date_ordinal({date.year-1, 1, 4})
			previous_monday := previous_fourth - datetime.Ordinal((int(datetime.day_of_week(previous_fourth))+6)%7)
			week, suffix = int((monday-previous_monday)/7)+1, "*"
		} else if monday+3 > dec {
			week, suffix = 1, "*"
		}
		labels[i] = fmt.tprintf("Week %d%s", week, suffix)
	}
	cfg := sati.DEFAULT_DROPDOWN
	cfg.width, cfg.height = sati.fixed(89), sati.fixed(32)
	cfg.padding = {left = 5, right = 3}
	cfg.color, cfg.font_size, cfg.corner_radius = style.palette.window, style.font_size, sati.corners(4)
	if sati.dropdown(&current, labels[:count], cfg, "week", ctx) {
		d, err := datetime.ordinal_to_date(week_start + datetime.Ordinal(current*7+weekday))
		if err == .None {return kde_bound_date(d), true}
	}
	return date, false
}

// KDateComboBox uses four digits in the short-date editor and adds the
// relative date actions below the calendar.
kde_date_combo :: proc(value: ^KDE_Date, draft: ^[dynamic]u8, popup: ^KDE_Date_Popup,
                       style: KDE_Style, id: sati.ID, ctx: ^sati.Context = nil, disabled := false, read_only := false) -> bool {
	if value == nil || draft == nil || popup == nil || !kde_field_group(style, id, ctx, disabled = disabled) {return false}
	defer sati.close_box(ctx)
	old := value^
	field_id := sati.get_element_id("edit", ctx)
	open_key := !disabled && !read_only && sati.get_focus(ctx) == field_id &&
	            (sati.key_pressed(.F4, field_id, {}, ctx) || sati.key_pressed(.Down, field_id, {.Alt}, ctx))
	if !popup.open && !disabled && !read_only {
		if sati.key_pressed(.Up, field_id, ctx = ctx) {
			value^ = kde_date_shift_day(value^, 1)
		} else if sati.key_pressed(.Down, field_id, ctx = ctx) {
			value^ = kde_date_shift_day(value^, -1)
		} else if sati.key_pressed(.Page_Up, field_id, ctx = ctx) {
			value^ = kde_date_shift_month(value^, 1)
		} else if sati.key_pressed(.Page_Down, field_id, ctx = ctx) {
			value^ = kde_date_shift_month(value^, -1)
		}
	}
	if old != value^ || (len(draft^) == 0 && sati.get_focus(ctx) != field_id) {
		clear(draft)
		append(draft, kde_full_date_text(value^))
	}
	field := kde_field_inner(draft, style, "", ctx, read_only = read_only, disabled = disabled, captures_wheel = true)
	if !popup.open && !disabled && !read_only && field.response.wheel_delta.y != 0 {
		value^ = kde_date_shift_day(value^, field.response.wheel_delta.y > 0 ? 1 : -1)
		clear(draft)
		append(draft, kde_full_date_text(value^))
	}
	if old == value^ && !disabled && !read_only && (field.submitted || field.lost_focus) {
		if date, ok := kde_full_date_parse(string(draft^[:])); ok {value^ = date}
	}
	if (!disabled && !read_only) && (kde_arrow_control(.Down, 24, 32, style, "calendar-arrow", ctx, disabled || read_only) || open_key) {
		popup.open = !popup.open
		popup.original = value^
		popup.month = {value.year, value.month, 1}
		popup.header = .Calendar
		popup.compact_calendar = true
		clear(&popup.menu_draft)
		append(&popup.menu_draft, kde_full_date_text(value^))
	}
	if popup.open {
		cfg := sati.DEFAULT_POPOVER
		cfg.width = sati.fixed(288)
		cfg.color = style.palette.window
		cfg.padding = sati.insets(4)
		cfg.offset = {}
		cfg.child_gap = 0
		cfg.corner_radius = sati.corners(4)
		cfg.border = {width = sati.insets(1), color = style.palette.outline}
		cfg.dismiss_on_escape = false
		scope := sati.open_popover(&popup.open, sati.get_element_id({}, ctx), cfg, "kde-date-menu", ctx)
		if scope.opened {
			if popup.header == .Calendar && (sati.shortcut_pressed(.Escape, {}, ctx) || sati.navigation_back_targeted(scope.focus_scope.id, ctx)) {
				value^ = popup.original
				popup.open = false
				sati.request_frame(ctx)
			} else if kde_calendar(value, popup, style, ctx) {
				popup.open = false
				sati.request_frame(ctx)
			}
			if sati.box({width = sati.grow(), height = sati.fixed(34), child_gap = 2, layout_direction = .LeftToRight},
			       "calendar-entry-row", ctx) {
				entry_field := kde_field(&popup.menu_draft, style, {}, "calendar-date", ctx)
				if entry_field.submitted {
					if date, ok := kde_full_date_parse(string(popup.menu_draft[:])); ok {
						value^ = date
						popup.open = false
					}
				}
				if date, changed := kde_date_week_choices(value^, style, ctx); changed {
					value^ = date
					popup.month = {date.year, date.month, 1}
					clear(&popup.menu_draft)
					append(&popup.menu_draft, kde_full_date_text(date))
				}
			}
			if sati.box({width = sati.grow(), height = sati.fixed(1), color = style.palette.outline}, ctx = ctx) {}
			if today, ok := kde_local_date(); ok {
				labels := [9]string{"Next Year", "Next Month", "Next Week", "Tomorrow", "Today", "Yesterday",
				                    "Last Week", "Last Month", "Last Year"}
				dates := [9]KDE_Date{kde_date_shift_month(today, 12), kde_date_shift_month(today, 1),
				                     kde_date_shift_day(today, 7), kde_date_shift_day(today, 1), today,
				                     kde_date_shift_day(today, -1), kde_date_shift_day(today, -7),
				                     kde_date_shift_month(today, -1), kde_date_shift_month(today, -12)}
				for label, i in labels {
					opened := sati.open_box({}, sati.Element_Key{name = "relative-date", index = u64(i)}, ctx)
					resp := opened ? sati.interact({}, {}, ctx) : sati.Response{}
					if !opened {continue}
					if sati.configure_box({width = sati.grow(), height = sati.fixed(29), alignment = {y = .Center},
					                  padding = {left = 15}, color = (resp.hovered || resp.focused) ? style.palette.selection : style.palette.window}, ctx) {
						kde_text(label, style, ctx)
					}
					sati.close_box(ctx)
					if resp.activated {value^ = dates[i]; popup.open = false}
				}
			}
			sati.close_popover(scope, ctx)
		}
	}
	if old != value^ {
		clear(draft)
		append(draft, kde_full_date_text(value^))
		sati.request_frame(ctx)
	}
	return old != value^
}

// The toolbar queries and edits the same history and insertion marks as its
// associated text field. Undo is routed through the normal editor command.
kde_editor_state :: proc(field: sati.Element_ID, ctx: ^sati.Context = nil) -> (bold, can_undo: bool) {
	_, _, cu, _, rb := sati.get_text_edit_state(field, ctx)
	return rb, cu
}

kde_editor_undo :: proc(field: sati.Element_ID, ctx: ^sati.Context = nil) {
	if field.id == 0 {return}
	sati.set_focus(field, true, ctx)
	sati.push_text_command(field, .Undo, ctx)
}

// --- Phase 0: Shared Breeze Layout & Dialog Helpers ---

KDE_Group_Box_Config :: struct {
	width:           sati.Axis_Sizing,
	flat:            bool,
	checkable:       bool,
	checked:         ^bool,
	content_padding: sati.Insets,
	child_gap:       f32,
}

kde_group_box_open :: proc(title: string, style: KDE_Style, config: KDE_Group_Box_Config = {},
                           id: sati.ID = {}, ctx: ^sati.Context = nil) -> bool {
	p := style.palette
	w := config.width != {} ? config.width : sati.grow()
	gap := config.child_gap > 0 ? config.child_gap : 6
	pad := config.content_padding != {} ? config.content_padding : sati.insets(6)
	outer_pad := config.flat ? sati.insets(0) : sati.insets(2) // Breeze Frame_FrameWidth = 2
	bg: sati.Color = config.flat ? nil : sati.Color(p.group)
	bd := config.flat ? sati.Border{} : sati.Border{width = sati.insets(1), color = p.outline}

	if !sati.open_box({
		width = w, height = sati.fit(), layout_direction = .TopToBottom,
		padding = outer_pad, corner_radius = config.flat ? {} : sati.corners(5),
		color = bg, border = bd,
	}, id, ctx) {return false}

	// Title row: Breeze GroupBox_TitleMarginWidth = 4 top/bottom, horizontally centered.
	if sati.box({width = sati.grow(), height = sati.fit(), padding = {top = 4, bottom = 4},
	        layout_direction = .LeftToRight, alignment = {x = .Center, y = .Center}}, "title", ctx) {
		if config.checkable && config.checked != nil {
			st := config.checked^ ? KDE_Check_State.On : KDE_Check_State.Off
			if kde_check(title, &st, style, false, "check", ctx) {
				config.checked^ = st == .On
			}
		} else if config.flat {
			kde_mnemonic_text(title, style, ctx, size = style.font_size + 1, bold = true)
		} else {
			kde_mnemonic_text(title, style, ctx)
		}
	}

	if !sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .TopToBottom,
	              padding = pad, child_gap = gap}, "content", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

kde_group_box_close :: proc(ctx: ^sati.Context = nil) {
	sati.close_box(ctx) // content
	sati.close_box(ctx) // outer group
}

@(private)
KDE_Form_State :: struct {
	label_width: f32,
}

KDE_Form :: struct {
	id:           sati.Element_ID,
	style:        KDE_Style,
	label_width:  f32,
	next_width:   f32,
	opened:       bool,
	row_index:    u64,
}

kde_form_begin :: proc(style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil, spacing: f32 = 6) -> KDE_Form {
	if !sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .TopToBottom, child_gap = spacing}, id, ctx) {
		return {}
	}
	el_id := sati.get_element_id({}, ctx)
	st, _ := sati.element_state(KDE_Form_State, el_id, ctx = ctx)
	lw := st != nil ? st.label_width : 0
	return {id = el_id, style = style, label_width = lw, opened = true}
}

// Opens a QFormLayout row with Breeze AlignRight label and AllNonFixedFieldsGrow field column.
// Uses Qt's min(rowHeight, labelHeight * 7 / 4) vertical label alignment rule automatically.
kde_form_row_open :: proc(form: ^KDE_Form, label: string, ctx: ^sati.Context = nil, buddy: sati.ID = {},
                          overlay_color: sati.Color = nil) -> bool {
	if form == nil || !form.opened {return false}
	row_id := sati.child_id(form.id, "row", form.row_index, ctx)
	form.row_index += 1
	m := kde_parse_mnemonic(label)
	measured := math.ceil(kde_text_width(m.display, form.style, ctx))
	if measured > form.next_width {form.next_width = measured}
	if m.key != .None && buddy != {} && sati.shortcut_pressed(m.key, {.Alt}, ctx) {
		sati.set_focus(buddy, true, ctx)
	}
	if !sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight,
	              child_gap = 6, alignment = {y = .Start}}, row_id, ctx) {return false}
	prev, _ := sati.previous_bounds(row_id, ctx)
	label_h := f32(form.style.font_size) + 5
	cap_h := math.floor(label_h * 7.0 / 4.0)
	col_h := prev.height > 0 ? min(prev.height, cap_h) : label_h
	lw := form.label_width > 0 ? form.label_width : measured
	if sati.rich_box({width = sati.fixed(lw), height = sati.fixed(col_h), alignment = {x = .End, y = .Center},
	        overlay_color = overlay_color}, "label", ctx) {
		kde_mnemonic_text(label, form.style, ctx)
	}
	if !sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight,
	              child_gap = 6, alignment = {y = .Center}}, "field", ctx) {
		sati.close_box(ctx)
		return false
	}
	return true
}

kde_form_row_close :: proc(ctx: ^sati.Context = nil) {
	sati.close_box(ctx) // field
	sati.close_box(ctx) // row
}

kde_form_end :: proc(form: ^KDE_Form, ctx: ^sati.Context = nil) {
	if form == nil || !form.opened {return}
	sati.close_box(ctx)
	if st, _ := sati.element_state(KDE_Form_State, form.id, ctx = ctx); st != nil {
		if abs(st.label_width - form.next_width) > 0.5 {
			st.label_width = form.next_width
			sati.request_frame(ctx)
		}
	}
	form.opened = false
}

// Shared QDialogButtonBox helper: handles KDE role alignment, autoDefault transfer on focus,
// Breeze Button_MinWidth = 80, and unconsumed Enter / Keypad_Enter submission.
KDE_Dialog_Button_Box :: struct {
	style:          KDE_Style,
	active_window:  bool,
	enter_pressed:  bool,
	escape_pressed: bool,
	focused_in_box: sati.Element_ID,
	opened:         bool,
}

kde_dialog_button_box_begin :: proc(style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil) -> KDE_Dialog_Button_Box {
	if !sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight,
	              alignment = {x = .End, y = .Center}, child_gap = 6}, id, ctx) {
		return {}
	}
	active := sati.is_window_focused(ctx)
	focused := sati.get_focus(ctx)
	box_id := sati.get_element_id({}, ctx)
	focused_in_box := sati.Element_ID{}
	if focused.id != 0 && sati.is_element_descendant_of(focused, box_id, ctx) {
		focused_in_box = focused
	}
	enter := sati.shortcut_pressed(.Enter, {}, ctx) || sati.shortcut_pressed(.Keypad_Enter, {}, ctx)
	esc := sati.shortcut_pressed(.Escape, {}, ctx)
	return {
		style          = style,
		active_window  = active,
		enter_pressed  = enter,
		escape_pressed = esc,
		focused_in_box = focused_in_box,
		opened         = true,
	}
}

kde_dialog_button_box_button :: proc(dbb: ^KDE_Dialog_Button_Box, label: string, primary := false,
                                     icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE, id: sati.ID = {},
                                     ctx: ^sati.Context = nil, is_cancel := false, disabled := false) -> bool {
	if dbb == nil || !dbb.opened {return false}
	btn_id := sati.get_element_id(id, ctx)
	is_default := false
	if dbb.focused_in_box.id != 0 {
		is_default = dbb.focused_in_box == btn_id
	} else {
		is_default = primary
	}
	clicked := kde_button(label, dbb.style, {
		width          = sati.fit(min = 80),
		icon           = icon,
		default_button = is_default && !disabled,
		disabled       = disabled,
	}, id, ctx)
	if !clicked && !disabled && is_default && dbb.enter_pressed {
		clicked = true
		dbb.enter_pressed = false
	}
	if !clicked && !disabled && is_cancel && dbb.escape_pressed {
		clicked = true
		dbb.escape_pressed = false
	}
	return clicked
}

kde_dialog_button_box_end :: proc(dbb: ^KDE_Dialog_Button_Box, ctx: ^sati.Context = nil) {
	if dbb == nil || !dbb.opened {return}
	sati.close_box(ctx)
	dbb.opened = false
}

// --- Breeze QSplitter & QToolBox ---

KDE_Splitter_Config :: struct {
	thickness:          f32, // 0 defaults to 1px Breeze hairline
	resize_target:      sati.ID,
	skip_drag_followup: bool,
	collapse_threshold: f32, // >0 enables QSplitter::childrenCollapsible collapse/restore
	rubber_band:        bool, // true == QSplitter::opaqueResize = false
	disabled:           bool,
}

// Breeze QSplitter handle wrapping Sati's splitter with Breeze outline/hover/focus colors.
kde_splitter :: proc(value: ^f32, axis: sati.Splitter_Axis, min_value, max_value: f32, style: KDE_Style,
                     config: KDE_Splitter_Config = {}, id: sati.ID = {}, ctx: ^sati.Context = nil) -> bool {
	p := style.palette
	scfg := sati.DEFAULT_SPLITTER
	scfg.thickness = config.thickness > 0 ? config.thickness : 1
	scfg.color = p.outline
	scfg.color_hovered = kde_hover_color(p)
	scfg.color_pressed = kde_focus_color(p)
	scfg.resize_target = config.resize_target
	scfg.skip_drag_followup = config.skip_drag_followup
	scfg.collapse_threshold = config.collapse_threshold
	scfg.resize_mode = config.rubber_band ? .Rubber_Band : .Live
	scfg.disabled = config.disabled
	return sati.splitter(value, axis, min_value, max_value, scfg, id, ctx)
}

KDE_Toolbox_Item :: struct {
	title:         string,
	icon:          sati.Image_Handle,
	disabled:      bool,
	overlay_color: sati.Color,
}

// Breeze QToolBox tab header with Up/Down/Home/End keyboard navigation across items.
kde_toolbox_header :: proc(items: []KDE_Toolbox_Item, current: ^int, index: int, style: KDE_Style,
                           id: sati.ID = {}, ctx: ^sati.Context = nil) -> bool {
	if current == nil || index < 0 || index >= len(items) {return false}
	item := items[index]
	p := style.palette
	opened := sati.open_box({}, id, ctx)
	elem := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
	resp := opened ? sati.interact(elem, {disabled = item.disabled}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)

	changed := false
	if !item.disabled && resp.activated && current^ != index {
		current^ = index
		changed = true
		sati.request_frame(ctx)
	}
	if sati.get_focus(ctx) == elem && !item.disabled {
		if sati.key_pressed(.Down, elem, ctx = ctx) {
			for j := index + 1; j < len(items); j += 1 {
				if !items[j].disabled {current^ = j; changed = true; break}
			}
		} else if sati.key_pressed(.Up, elem, ctx = ctx) {
			for j := index - 1; j >= 0; j -= 1 {
				if !items[j].disabled {current^ = j; changed = true; break}
			}
		} else if sati.key_pressed(.Home, elem, ctx = ctx) {
			for j in 0 ..< len(items) {
				if !items[j].disabled {current^ = j; changed = true; break}
			}
		} else if sati.key_pressed(.End, elem, ctx = ctx) {
			for j := len(items) - 1; j >= 0; j -= 1 {
				if !items[j].disabled {current^ = j; changed = true; break}
			}
		}
		if changed {sati.request_frame(ctx)}
	}

	selected := current^ == index
	line := item.disabled ? p.outline : (selected ? kde_focus_color(p) : (resp.hovered || resp.focused ? kde_hover_color(p) : p.outline))
	icon_w: f32 = item.icon != sati.INVALID_IMAGE_HANDLE ? 22 : 0
	tab_w := max(f32(80), kde_text_width(item.title, style, ctx) + 16 + icon_w)
	if sati.configure_rich_box({
		width = sati.grow(), height = sati.fixed(30), layout_direction = .LeftToRight,
		alignment = {y = .End}, overlay_color = item.overlay_color,
	}, ctx) {
		if sati.box({width = sati.grow(), height = sati.fixed(1), color = line}, ctx = ctx) {}
		if sati.box({
			width = sati.fixed(tab_w), height = sati.grow(), layout_direction = .LeftToRight,
			alignment = {x = .Center, y = .Center}, child_gap = 6,
			corner_radius = {top_left = 4.5, top_right = 4.5},
			border = {width = {top = 1, left = 1, right = 1}, color = line},
		}, ctx = ctx) {
			if item.icon != sati.INVALID_IMAGE_HANDLE {kde_icon(item.icon, 16, ctx, item.disabled ? 0.45 : 1)}
			kde_text(item.title, style, ctx, item.disabled ? p.disabled : p.ink)
		}
		if sati.box({width = sati.grow(), height = sati.fixed(1), color = line}, ctx = ctx) {}
	}
	return changed
}

// --- Breeze QListWidget, QTreeWidget & QTableWidget ---

@(private)
KDE_Item_Search_State :: struct {
	buf:          [64]u8,
	length:       int,
	last_time_ns: u64,
}

// Keyboard navigation + 400ms type-ahead search matching QAbstractItemView::keyPressEvent / keyboardSearch.
kde_item_view_nav :: proc(selected: ^int, labels: []string, owner: sati.Element_ID, ctx: ^sati.Context, page_size := 10) -> (changed, activated: bool) {
	if selected == nil || len(labels) == 0 || sati.get_focus(ctx) != owner {return}
	old := selected^
	n := len(labels)
	if sati.key_pressed(.Down, owner, ctx = ctx) {
		selected^ = clamp(old < 0 ? 0 : old + 1, 0, n - 1)
	} else if sati.key_pressed(.Up, owner, ctx = ctx) {
		selected^ = clamp(old < 0 ? n - 1 : old - 1, 0, n - 1)
	} else if sati.key_pressed(.Page_Down, owner, ctx = ctx) {
		selected^ = clamp((old < 0 ? 0 : old) + max(page_size, 1), 0, n - 1)
	} else if sati.key_pressed(.Page_Up, owner, ctx = ctx) {
		selected^ = clamp((old < 0 ? n - 1 : old) - max(page_size, 1), 0, n - 1)
	} else if sati.key_pressed(.Home, owner, ctx = ctx) {
		selected^ = 0
	} else if sati.key_pressed(.End, owner, ctx = ctx) {
		selected^ = n - 1
	} else if sati.key_pressed(.Enter, owner, ctx = ctx) || sati.key_pressed(.Keypad_Enter, owner, ctx = ctx) {
		if selected^ >= 0 && selected^ < n {activated = true}
	} else {
		ss, _ := sati.element_state(KDE_Item_Search_State, owner, ctx)
		if ss != nil {
			now_ns := u64(sati.get_frame_time(ctx) * 1e9)
			for {
				typed, tok := sati.consume_typed_text(ctx)
				if !tok {break}
				KEY_INTERVAL_NS :: u64(400_000_000)
				timed_out := ss.length == 0 || now_ns - ss.last_time_ns > KEY_INTERVAL_NS
				same_char := !timed_out && ss.length == len(typed) && strings.equal_fold(string(ss.buf[:ss.length]), typed)
				if timed_out {
					k := min(len(typed), len(ss.buf))
					copy(ss.buf[:k], typed[:k])
					ss.length = k
				} else if !same_char {
					avail := len(ss.buf) - ss.length
					k := min(len(typed), avail)
					copy(ss.buf[ss.length:ss.length + k], typed[:k])
					ss.length += k
				}
				ss.last_time_ns = now_ns
				query := strings.to_lower(string(ss.buf[:ss.length]), context.temp_allocator)
				start := same_char ? (max(selected^, 0) + 1) % n : max(selected^, 0)
				for off in 0 ..< n {
					idx := (start + off) % n
					if strings.has_prefix(strings.to_lower(labels[idx], context.temp_allocator), query) {
						selected^ = idx
						break
					}
				}
			}
		}
	}
	changed = selected^ != old
	if changed {sati.request_frame(ctx)}
	return
}

// Breeze QListWidget item row with active/inactive accent selection, hover border, icon, and double-click.
kde_list_item :: proc(label: string, selected: bool, style: KDE_Style, id: sati.ID, ctx: ^sati.Context = nil,
                      icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE, indent: f32 = 6, height: f32 = 26,
                      disabled := false) -> (clicked, double_clicked: bool) {
	opened := sati.open_box({}, id, ctx)
	resp := opened ? sati.interact({}, {disabled = disabled}, ctx) : sati.Response{}
	if !opened {return}
	defer sati.close_box(ctx)
	p := style.palette
	accent := kde_active_accent(p, ctx)
	focus := kde_focus_color(p)
	fill: sati.Color = nil
	show_bd := false
	if !disabled {
		if selected {
			fill = resp.hovered ? sati.Color(kde_lighten_srgb(accent, 1.1)) : sati.Color(accent)
			show_bd = resp.focused
		} else if resp.hovered || resp.focused {
			fill = sati.Color(kde_alpha(focus, 0.3))
			show_bd = true
		}
	}
	bd := [1]sati.Border{{width = sati.insets(1), color = focus}}
	ink := disabled ? p.disabled : (selected ? kde_highlighted_text_color(p, accent) : p.ink)
	if sati.configure_box({
		width = sati.grow(), height = sati.fixed(height), layout_direction = .LeftToRight,
		alignment = {y = .Center}, padding = {left = indent, right = 4}, child_gap = 5,
		corner_radius = sati.corners(5), color = fill,
		border = show_bd ? bd[0] : {},
	}, ctx) {
		if icon != sati.INVALID_IMAGE_HANDLE {kde_icon(icon, 16, ctx, disabled ? 0.45 : 1)}
		kde_text(label, style, ctx, ink)
	}
	if !disabled {
		clicked = resp.pressed || resp.activated
		double_clicked = resp.pressed && resp.click_count >= 2
	}
	return
}

// Breeze QTreeWidget row with branch lines, 20x20 expand chevron, double-click toggle, and Left/Right expand/collapse.
kde_tree_item :: proc(label: string, selected: bool, has_children: bool, expanded: ^bool, level: int,
                      style: KDE_Style, id: sati.ID, ctx: ^sati.Context = nil, icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE,
                      has_sibling := false, ancestor_lines: u32 = 0) -> (clicked, toggled: bool) {
	if !sati.open_box({width = sati.grow(), height = sati.fixed(26), layout_direction = .LeftToRight,
	              alignment = {y = .Center}}, id, ctx) {return}
	defer sati.close_box(ctx)
	p := style.palette
	branch_col := kde_alpha(p.ink, 0.25)
	if level > 0 {
		indent := f32(level) * 20
		if sati.box({width = sati.fixed(indent), height = sati.grow()}, ctx = ctx) {
			for anc in 0 ..< level - 1 {
				if (ancestor_lines & (1 << u32(anc))) != 0 {
					ax := f32(anc) * 20 + 9
					sati.draw_rect({ax, 0, 1, 26}, branch_col, ctx = ctx)
				}
			}
			cx := indent - 11
			sati.draw_rect({cx, 0, 1, has_sibling ? 26 : 14}, branch_col, ctx = ctx)
			sati.draw_rect({cx, 13, 11, 1}, branch_col, ctx = ctx)
		}
	}
	if has_children && expanded != nil {
		opened := sati.open_box({}, "expand", ctx)
		arrow := opened ? sati.interact({}, {pointer_only = true, activate_on = .Press}, ctx) : sati.Response{}
		if opened {
			if arrow.pressed {expanded^ = !expanded^; toggled = true; sati.request_frame(ctx)}
			arr_col := arrow.hovered ? kde_hover_color(p) : p.ink
			if sati.configure_box({width = sati.fixed(20), height = sati.fixed(20), alignment = {.Center, .Center}}, ctx) {
				if sati.box({width = sati.fixed(10), height = sati.fixed(10)}, ctx = ctx) {
					sati.draw_chevron(expanded^ ? .Down : .Right, arr_col, 1, ctx)
				}
			}
			sati.close_box(ctx)
		}
	} else {
		if sati.box({width = sati.fixed(20), height = sati.fixed(20)}, ctx = ctx) {}
	}
	lbl_id := sati.get_element_id("label", ctx)
	if has_children && expanded != nil && sati.get_focus(ctx) == lbl_id {
		if !expanded^ && sati.key_pressed(.Right, lbl_id, ctx = ctx) {expanded^ = true; toggled = true; sati.request_frame(ctx)}
		else if expanded^ && sati.key_pressed(.Left, lbl_id, ctx = ctx) {expanded^ = false; toggled = true; sati.request_frame(ctx)}
	}
	c, dbl := kde_list_item(label, selected, style, "label", ctx, icon = icon, indent = 4)
	clicked = c
	if dbl && has_children && expanded != nil {
		expanded^ = !expanded^
		toggled = true
		sati.request_frame(ctx)
	}
	return
}

// Breeze QTableWidget header cell with sort indicator chevron.
kde_table_header_cell :: proc(title: string, column: int, sort_column: ^int, descending: ^bool,
                              style: KDE_Style, id: sati.ID, ctx: ^sati.Context = nil, show_right_border := true) -> bool {
	p := style.palette
	opened := sati.open_box({}, id, ctx)
	resp := opened ? sati.interact({}, {}, ctx) : sati.Response{}
	if !opened {return false}
	defer sati.close_box(ctx)
	if resp.activated && sort_column != nil && descending != nil {
		descending^ = column == sort_column^ && !descending^
		sort_column^ = column
		sati.request_frame(ctx)
	}
	base := p.button.a > 0 ? p.button : p.window
	fill := base
	if resp.held {fill = kde_alpha(kde_focus_color(p), 0.2)}
	else if resp.hovered {fill = kde_alpha(kde_hover_color(p), 0.2)}
	rim := kde_alpha(p.ink, 0.2)
	sorted := sort_column != nil && sort_column^ == column
	desc := descending != nil && descending^
	if sati.configure_box({
		width = sati.grow(), height = sati.fixed(30), color = fill,
		padding = {left = 6, right = sorted ? 20 : 6},
		border = {width = {bottom = 1, right = show_right_border ? 1 : 0}, color = rim},
		alignment = {x = .Center, y = .Center},
	}, ctx) {
		kde_text(title, style, ctx)
		if sorted {
			if sati.rich_box({
				width = sati.fixed(10), height = sati.fixed(10),
				floating = {anchor = .Parent, target_alignment = {x = .End, y = .Center},
				            self_alignment = {x = .End, y = .Center}, offset = {-6, 0}, inherit_clip = true},
			}, ctx = ctx) {
				sati.draw_chevron(desc ? .Down : .Up, p.ink, 1, ctx)
			}
		}
	}
	return resp.activated
}

// Breeze QTableWidget row container with alternating colors, grid border, and hover/selection highlight.
kde_table_row_open :: proc(selected: bool, row_index: int, style: KDE_Style, id: sati.ID, ctx: ^sati.Context = nil,
                           height: f32 = 30) -> (opened, clicked, double_clicked: bool) {
	op := sati.open_box({}, id, ctx)
	resp := op ? sati.interact({}, {}, ctx) : sati.Response{}
	if !op {return}
	p := style.palette
	alternate := p.alternate_view.a > 0 ? p.alternate_view : p.window
	grid := p.grid.a > 0 ? p.grid : p.outline
	accent := kde_active_accent(p, ctx)
	focus := kde_focus_color(p)
	fill := row_index % 2 == 0 ? p.view : alternate
	if selected {
		fill = resp.hovered ? kde_lighten_srgb(accent, 1.1) : accent
	} else if resp.hovered {
		fill = kde_alpha(focus, 0.3)
	}
	if !sati.configure_box({
		width = sati.grow(), height = sati.fixed(height), layout_direction = .LeftToRight,
		padding = {bottom = 1}, color = fill,
		border = {width = {bottom = 1}, color = grid},
	}, ctx) {
		sati.close_box(ctx)
		return
	}
	return true, resp.pressed || resp.activated, resp.pressed && resp.click_count >= 2
}

kde_table_row_close :: proc(ctx: ^sati.Context = nil) {
	sati.close_box(ctx)
}

kde_table_cell :: proc(text: string, selected: bool, style: KDE_Style, ctx: ^sati.Context = nil,
                       icon: sati.Image_Handle = sati.INVALID_IMAGE_HANDLE, show_right_border := true) {
	p := style.palette
	grid := p.grid.a > 0 ? p.grid : p.outline
	accent := kde_active_accent(p, ctx)
	ink := selected ? kde_highlighted_text_color(p, accent) : p.ink
	if sati.box({
		width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight,
		padding = {left = 5, right = 5}, child_gap = 6, alignment = {y = .Center},
		border = show_right_border ? sati.Border{width = {right = 1}, color = grid} : {},
	}, ctx = ctx) {
		if icon != sati.INVALID_IMAGE_HANDLE {kde_icon(icon, 16, ctx)}
		kde_text(text, style, ctx, ink)
	}
}

// --- Breeze QMenuBar & QMenu ---

KDE_Menu_Action :: struct {
	label:     string,
	shortcut:  string,
	icon:      sati.Image_Handle,
	checkable: bool,
	checked:   bool,
	disabled:  bool,
	separator: bool,
}

KDE_Menu_Bar_Menu :: struct {
	title:   string, // Supports '&' mnemonic e.g. "&File", "&View"
	items:   []KDE_Menu_Action,
	width:   f32, // 0 defaults to 176
	disabled: bool,
}

@(private)
KDE_Menu_Bar_State :: struct {
	open_menu:    int, // -1 when closed
	active_row:   int,
	last_pointer: [2]f32,
	inited:       bool,
}

@(private)
kde_menu_step_enabled :: proc(items: []KDE_Menu_Action, start, dir: int) -> int {
	if len(items) == 0 || dir == 0 {return -1}
	n := len(items)
	idx := start
	for _ in 0 ..< n {
		idx = (idx + dir) %% n
		if !items[idx].disabled && !items[idx].separator {return idx}
	}
	return -1
}

// Breeze QMenuBar: Alt+mnemonic & F10 activation, hover-switch between open menus,
// Left/Right menu switching, Up/Down/Home/End/Tab skipping separators & disabled items,
// Enter activation (Breeze SH_Menu_SpaceActivatesItem = false), Escape close, checkable rows.
// Returns (menu_index, item_index, activated).
kde_menu_bar :: proc(menus: []KDE_Menu_Bar_Menu, style: KDE_Style, id: sati.ID = {}, ctx: ^sati.Context = nil) -> (menu_idx, item_idx: int, activated: bool) {
	menu_idx, item_idx = -1, -1
	if len(menus) == 0 {return}
	p := style.palette
	if !sati.open_box({
		width = sati.grow(), height = sati.fit(min = 28), color = kde_menu_bar_color(p, ctx),
		layout_direction = .LeftToRight, alignment = {y = .Center},
		border = {width = {bottom = 1}, color = p.outline},
	}, id, ctx) {return}
	owner := sati.get_element_id({}, ctx)
	st, _ := sati.element_state(KDE_Menu_Bar_State, owner, ctx)
	if st == nil {sati.close_box(ctx); return}
	if !st.inited {
		st.open_menu = -1
		st.active_row = -1
		st.inited = true
	}
	if st.open_menu >= len(menus) {st.open_menu = -1}

	opened_via_key := false
	if sati.shortcut_pressed(.F10, {}, ctx) {
		for m, i in menus {
			if !m.disabled {
				st.open_menu = i
				st.active_row = kde_menu_step_enabled(m.items, -1, 1)
				st.last_pointer = sati.get_pointer_position(ctx)
				opened_via_key = true
				sati.request_frame(ctx)
				break
			}
		}
	}
	if !opened_via_key {
		for m, i in menus {
			if m.disabled {continue}
			mn := kde_parse_mnemonic(m.title)
			if mn.key != .None && sati.shortcut_pressed(mn.key, {.Alt}, ctx) {
				st.open_menu = i
				st.active_row = kde_menu_step_enabled(m.items, -1, 1)
				st.last_pointer = sati.get_pointer_position(ctx)
				opened_via_key = true
				sati.request_frame(ctx)
				break
			}
		}
	}

	if st.open_menu >= 0 {
		if sati.shortcut_pressed(.Right, {}, ctx) {
			for step in 1 ..= len(menus) {
				j := (st.open_menu + step) %% len(menus)
				if !menus[j].disabled {
					st.open_menu = j
					st.active_row = kde_menu_step_enabled(menus[j].items, -1, 1)
					sati.request_frame(ctx)
					break
				}
			}
		} else if sati.shortcut_pressed(.Left, {}, ctx) {
			for step in 1 ..= len(menus) {
				j := (st.open_menu - step) %% len(menus)
				if !menus[j].disabled {
					st.open_menu = j
					st.active_row = kde_menu_step_enabled(menus[j].items, -1, 1)
					sati.request_frame(ctx)
					break
				}
			}
		} else if sati.shortcut_pressed(.Escape, {}, ctx) {
			st.open_menu = -1
			st.active_row = -1
			sati.request_frame(ctx)
		}
	}

	select_row := st.open_menu >= 0 && (sati.shortcut_pressed(.Enter, {}, ctx) || sati.shortcut_pressed(.Keypad_Enter, {}, ctx))

	anchors := make([]sati.Element_ID, len(menus), context.temp_allocator)
	for m, i in menus {
		mn := kde_parse_mnemonic(m.title)
		opened := sati.open_box({}, sati.Element_Key{name = "mb-item", index = u64(i)}, ctx)
		anchor := opened ? sati.get_element_id({}, ctx) : sati.Element_ID{}
		resp := opened ? sati.interact(anchor, {activate_on = .Press, disabled = m.disabled}, ctx) : sati.Response{}
		if !opened {continue}
		anchors[i] = anchor
		if !m.disabled && resp.pressed && !opened_via_key && !select_row {
			if st.open_menu == i {
				st.open_menu = -1
				st.active_row = -1
			} else {
				st.open_menu = i
				st.active_row = -1
				st.last_pointer = sati.get_pointer_position(ctx)
			}
			sati.request_frame(ctx)
		}
		is_open := st.open_menu == i
		is_hot := !m.disabled && resp.hovered
		fill: sati.Color
		ink := m.disabled ? p.disabled : p.ink
		if is_open {
			fc := kde_focus_color(p)
			fill = fc
			ink = kde_highlighted_text_color(p, fc)
		} else if is_hot {
			hc := kde_hover_color(p)
			fill = hc
			ink = kde_highlighted_text_color(p, hc)
		}
		item_w := math.ceil(kde_text_width(mn.display, style, ctx)) + 20
		if sati.configure_box({
			width = sati.fixed(item_w), height = sati.fixed(f32(style.font_size) + 14),
			color = fill, corner_radius = sati.corners(4.5), alignment = {.Center, .Center},
		}, ctx) {
			kde_mnemonic_text(m.title, style, ctx, ink)
		}
		sati.close_box(ctx)
	}
	sati.close_box(ctx)

	if st.open_menu < 0 {return}

	// Hover-switch between open menus when pointer moves onto another top-level menu item.
	pointer := sati.get_pointer_position(ctx)
	if sati.get_last_pointer_kind(ctx) != .Touch && pointer != st.last_pointer {
		st.last_pointer = pointer
		for i in 0 ..< len(menus) {
			if i == st.open_menu || menus[i].disabled {continue}
			if b, ok := sati.previous_bounds(anchors[i], ctx); ok &&
			   pointer.x >= b.x && pointer.x < b.x + b.width && pointer.y >= b.y && pointer.y < b.y + b.height {
				st.open_menu = i
				st.active_row = -1
				sati.request_frame(ctx)
				break
			}
		}
	}

	cur_idx := st.open_menu
	cur_menu := menus[cur_idx]
	open := true
	pcfg := sati.DEFAULT_POPOVER
	pcfg.width = sati.fixed(cur_menu.width > 0 ? cur_menu.width : 176)
	pcfg.padding = sati.insets(4)
	pcfg.child_gap = 0
	pcfg.offset = {}
	pcfg.color = p.group
	pcfg.corner_radius = sati.corners(5)
	pcfg.border = {width = sati.insets(1), color = p.outline}
	pcfg.dismiss_on_escape = false

	popup := sati.open_popover(&open, anchors[cur_idx], pcfg, sati.Element_Key{name = "mb-popup", index = u64(owner.id)}, ctx)
	if popup.opened {
		panel := sati.get_element_id({}, ctx)
		_ = sati.interact(panel, {}, ctx)
		if sati.get_focus(ctx) != panel {sati.set_focus(panel, false, ctx)}
		if sati.navigation_back_targeted(popup.focus_scope.id, ctx) {
			open = false
		}
		if sati.shortcut_pressed(.Down, {}, ctx) || sati.shortcut_pressed(.Tab, {}, ctx) {
			st.active_row = kde_menu_step_enabled(cur_menu.items, st.active_row, 1)
			sati.request_frame(ctx)
		} else if sati.shortcut_pressed(.Up, {}, ctx) || sati.shortcut_pressed(.Tab, {.Shift}, ctx) {
			start := st.active_row < 0 ? len(cur_menu.items) : st.active_row
			st.active_row = kde_menu_step_enabled(cur_menu.items, start, -1)
			sati.request_frame(ctx)
		} else if sati.shortcut_pressed(.Home, {}, ctx) {
			st.active_row = kde_menu_step_enabled(cur_menu.items, -1, 1)
			sati.request_frame(ctx)
		} else if sati.shortcut_pressed(.End, {}, ctx) {
			st.active_row = kde_menu_step_enabled(cur_menu.items, len(cur_menu.items), -1)
			sati.request_frame(ctx)
		}

		focus := kde_focus_color(p)
		for act, i in cur_menu.items {
			if act.separator {
				if sati.box({width = sati.grow(), height = sati.fixed(9), alignment = {y = .Center}, padding = {left = 6, right = 6}}, sati.Element_Key{name = "sep", index = u64(i)}, ctx) {
					if sati.box({width = sati.grow(), height = sati.fixed(1), color = p.outline}, ctx = ctx) {}
				}
				continue
			}
			op := sati.open_box({}, sati.Element_Key{name = "row", index = u64(i)}, ctx)
			r := op ? sati.interact({}, {keep_focus = true, pointer_only = true, disabled = act.disabled}, ctx) : sati.Response{}
			if !op {continue}
			if r.hovered && !act.disabled {st.active_row = i}
			is_sel := !act.disabled && (i == st.active_row || r.hovered)
			is_sun := !act.disabled && r.held
			row_fill: sati.Color
			row_bd := [1]sati.Border{{width = sati.insets(1), color = focus}}
			row_ink := act.disabled ? p.disabled : p.ink
			if is_sun {
				row_fill = focus
				row_ink = kde_highlighted_text_color(p, focus)
			} else if is_sel {
				row_fill = kde_alpha(focus, 0.3)
			}
			if sati.configure_box({
				width = sati.grow(), height = sati.fixed(29), color = row_fill,
				border = (is_sel || is_sun) ? row_bd[0] : {},
				layout_direction = .LeftToRight, child_gap = 6, padding = {left = 8, right = 8},
				corner_radius = sati.corners(4.5), alignment = {y = .Center},
			}, ctx) {
				if act.checkable {
					if sati.box({width = sati.fixed(20), height = sati.fixed(20), padding = sati.insets(2)}, ctx = ctx) {
						base_btn := p.button.a > 0 ? p.button : p.window
						chk_fill := act.checked ? kde_alpha(focus, 0.3) : base_btn
						chk_bd := act.checked ? focus : p.outline
						if sati.box({width = sati.fixed(16), height = sati.fixed(16), color = chk_fill,
						        corner_radius = sati.corners(4), border = {width = sati.insets(1), color = chk_bd}}, ctx = ctx) {
							if act.checked {sati.draw_polyline({{4, 8}, {7, 11}, {12.5, 5.5}}, row_ink, 2.0, ctx = ctx)}
						}
					}
				} else if act.icon != sati.INVALID_IMAGE_HANDLE {
					kde_icon(act.icon, 16, ctx, act.disabled ? 0.45 : 1)
				}
				if sati.box({width = sati.grow(), height = sati.grow(), alignment = {y = .Center}}, ctx = ctx) {
					kde_text(act.label, style, ctx, row_ink)
				}
				if act.shortcut != "" {
					kde_text(act.shortcut, style, ctx, p.disabled)
				}
			}
			sati.close_box(ctx)
			if !act.disabled && (r.activated || (select_row && i == st.active_row)) {
				menu_idx = cur_idx
				item_idx = i
				activated = true
				open = false
			}
		}
		sati.close_popover(popup, ctx)
	}
	if !open {
		st.open_menu = -1
		st.active_row = -1
		sati.request_frame(ctx)
	}
	return
}
