package material

import sati "../.."

// Material Design 3 Buttons:
// - Button (Filled, Tonal, Elevated, Outlined, Text)
// - Icon Button (Standard, Filled, Tonal, Outlined; optional toggle)
// - FAB & Extended FAB (Small, Regular, Large; Primary/Surface/Secondary/Tertiary)
// - Segmented Button

Button_Variant :: enum u8 {
	Filled,
	Tonal,
	Elevated,
	Outlined,
	Text,
}

Button_Config :: struct {
	variant:  Button_Variant,
	icon:     string,
	disabled: bool,
	width:    sati.Axis_Sizing,
}

button :: proc(
	label: string,
	config: Button_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	btn_id := id != nil ? id : sati.ID(label)
	prev_el := sati.get_element_id(btn_id, ctx)
	prev_r := prev_el.id != 0 ? sati.interact(prev_el, {disabled = config.disabled}, ctx) : sati.Response{}

	bg: sati.RGBA
	fg: sati.RGBA
	border_col: sati.RGBA
	has_border := false
	elev: Elevation_Level = .Level_0

	if config.disabled {
		fg = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
		switch config.variant {
		case .Filled, .Tonal, .Elevated:
			bg = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
		case .Outlined:
			border_col = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
			has_border = true
		case .Text:
		}
	} else {
		switch config.variant {
		case .Filled:
			bg = s.primary
			fg = s.on_primary
			if prev_r.hovered && !prev_r.held {elev = .Level_1}
		case .Tonal:
			bg = s.secondary_container
			fg = s.on_secondary_container
			if prev_r.hovered && !prev_r.held {elev = .Level_1}
		case .Elevated:
			bg = s.surface_container_low
			fg = s.primary
			elev = (prev_r.hovered && !prev_r.held) ? .Level_2 : .Level_1
		case .Outlined:
			fg = s.primary
			border_col = prev_r.focused ? s.primary : s.outline
			has_border = true
		case .Text:
			fg = s.primary
		}
	}

	has_icon := len(config.icon) > 0
	pad_left: f32 = config.variant == .Text ? 12 : (has_icon ? 16 : 24)
	pad_right: f32 = config.variant == .Text ? (has_icon ? 16 : 12) : 24

	shadows, shadow_count := elevation_shadows(elev, s.shadow)
	borders := [1]sati.Border{{width = sati.insets(1), color = border_col}}
	w := config.width.mode != .Fit || config.width.min > 0 || config.width.max > 0 ? config.width : sati.fit()

	btn_h := max(40 + density_delta(ctx), 32)
	activated := false
	if sati.rich_box({
		width         = w,
		height        = sati.fixed(btn_h),
		padding       = {left = pad_left, right = pad_right},
		child_gap     = 8,
		alignment     = {.Center, .Center},
		color         = bg.a > 0 ? sati.Color(bg) : nil,
		corner_radius = shape_corners(.Full),
		clip          = {horizontal = true, vertical = true},
		border        = has_border ? borders[:] : nil,
		shadow        = shadow_count > 0 ? shadows[:shadow_count] : nil,
	}, btn_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_state_layer(el, resp, fg, config.disabled, ctx)
		if has_icon {
			text(config.icon, .Label_Large, fg, ctx = ctx)
		}
		if len(label) > 0 {
			text(label, .Label_Large, fg, ctx = ctx)
		}
		activated = resp.activated && !config.disabled
	}
	return activated
}

Icon_Button_Variant :: enum u8 {
	Standard,
	Filled,
	Tonal,
	Outlined,
}

Icon_Button_Config :: struct {
	variant:  Icon_Button_Variant,
	toggle:   bool,
	selected: bool,
	disabled: bool,
}

icon_button :: proc(
	icon: string,
	config: Icon_Button_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	btn_id := id != nil ? id : sati.ID(icon)

	bg: sati.RGBA
	fg: sati.RGBA
	border_col: sati.RGBA
	has_border := false

	if config.disabled {
		fg = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
		if config.variant == .Filled || config.variant == .Tonal {
			bg = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
		} else if config.variant == .Outlined {
			border_col = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
			has_border = true
		}
	} else {
		switch config.variant {
		case .Standard:
			fg = (config.toggle && config.selected) ? s.primary : s.on_surface_variant
		case .Filled:
			if !config.toggle || config.selected {
				bg = s.primary
				fg = s.on_primary
			} else {
				bg = s.surface_container_highest
				fg = s.primary
			}
		case .Tonal:
			if !config.toggle || config.selected {
				bg = s.secondary_container
				fg = s.on_secondary_container
			} else {
				bg = s.surface_container_highest
				fg = s.on_surface_variant
			}
		case .Outlined:
			if config.toggle && config.selected {
				bg = s.inverse_surface
				fg = s.inverse_on_surface
			} else {
				fg = s.on_surface_variant
				border_col = s.outline
				has_border = true
			}
		}
	}

	borders := [1]sati.Border{{width = sati.insets(1), color = border_col}}
	activated := false
	if sati.rich_box({
		width         = sati.fixed(40),
		height        = sati.fixed(40),
		alignment     = {.Center, .Center},
		color         = bg.a > 0 ? sati.Color(bg) : nil,
		corner_radius = shape_corners(.Full),
		clip          = {horizontal = true, vertical = true},
		border        = has_border ? borders[:] : nil,
	}, btn_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_state_layer(el, resp, fg, config.disabled, ctx)
		text(icon, .Title_Medium, fg, ctx = ctx)
		activated = resp.activated && !config.disabled
	}
	return activated
}

FAB_Size :: enum u8 {
	Regular, // 56x56, Large (16dp) radius
	Small,   // 40x40, Medium (12dp) radius
	Medium,  // 72x72, Large_Increased (20dp) M3 Expressive FAB
	Large,   // 96x96, Extra_Large (28dp) radius
}

FAB_Color :: enum u8 {
	Primary,
	Surface,
	Secondary,
	Tertiary,
}

FAB_Config :: struct {
	size:       FAB_Size,
	color_role: FAB_Color,
	label:      string, // Non-empty renders an Extended FAB (height 56dp, Large radius).
	lowered:    bool,   // Level 1 instead of Level 3.
	disabled:   bool,
}

fab :: proc(
	icon: string,
	config: FAB_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	fab_id := id != nil ? id : (len(config.label) > 0 ? sati.ID(config.label) : sati.ID(icon))

	bg, fg: sati.RGBA
	switch config.color_role {
	case .Primary:
		bg, fg = s.primary_container, s.on_primary_container
	case .Surface:
		bg, fg = config.lowered ? s.surface_container_low : s.surface_container_high, s.primary
	case .Secondary:
		bg, fg = s.secondary_container, s.on_secondary_container
	case .Tertiary:
		bg, fg = s.tertiary_container, s.on_tertiary_container
	}

	prev_fab := sati.get_element_id(fab_id, ctx)
	prev_fr := prev_fab.id != 0 ? sati.interact(prev_fab, {disabled = config.disabled}, ctx) : sati.Response{}
	elev: Elevation_Level = config.lowered ? .Level_1 : .Level_3
	if !config.disabled && prev_fr.hovered && !prev_fr.held {
		elev = config.lowered ? .Level_2 : .Level_4
	}
	shadows, shadow_count := elevation_shadows(elev, s.shadow)

	extended := len(config.label) > 0
	w, h: sati.Axis_Sizing
	rad: Shape_Token
	pad: sati.Insets
	icon_role: Type_Role = .Title_Large
	if extended {
		w = sati.fit(min = 80)
		h = sati.fixed(56)
		rad = .Large
		pad = {left = 16, right = 20}
		icon_role = .Title_Medium
	} else {
		switch config.size {
		case .Small:
			w, h = sati.fixed(40), sati.fixed(40)
			rad = .Medium
			icon_role = .Title_Medium
		case .Regular:
			w, h = sati.fixed(56), sati.fixed(56)
			rad = .Large
			icon_role = .Title_Large
		case .Medium:
			w, h = sati.fixed(72), sati.fixed(72)
			rad = .Large
			icon_role = .Headline_Small
		case .Large:
			w, h = sati.fixed(96), sati.fixed(96)
			rad = .Extra_Large
			icon_role = .Headline_Large
		}
	}

	activated := false
	if sati.rich_box({
		width         = w,
		height        = h,
		padding       = pad,
		child_gap     = 12,
		alignment     = {.Center, .Center},
		color         = bg,
		corner_radius = shape_corners(rad),
		clip          = {horizontal = true, vertical = true},
		shadow        = shadow_count > 0 ? shadows[:shadow_count] : nil,
	}, fab_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_state_layer(el, resp, fg, config.disabled, ctx)
		if len(icon) > 0 {
			text(icon, icon_role, fg, ctx = ctx)
		}
		if extended {
			text(config.label, .Label_Large, fg, ctx = ctx)
		}
		activated = resp.activated && !config.disabled
	}
	return activated
}

// M3 Single-select Segmented Button group (40dp pill height, outline dividers, checkmark on active).
segmented_button :: proc(
	options: []string,
	selected: ^int,
	id: sati.ID = "segmented",
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(options) == 0 {return false}
	s := scheme(ctx)
	border_col := disabled ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : s.outline

	seg_h := max(40 + density_delta(ctx), 32)
	inner_r := f32(seg_h - 2) * 0.5
	if sati.box({
		width         = sati.fit(),
		height        = sati.fixed(seg_h),
		padding       = sati.insets(1),
		corner_radius = shape_corners(.Full),
		border        = {width = sati.insets(1), color = border_col},
		clip          = {horizontal = true, vertical = true},
	}, id, ctx) {
		for opt, i in options {
			is_sel := selected^ == i
			seg_id := sati.id("seg", u64(i))
			bg := is_sel ? sati.Color(s.secondary_container) : nil
			fg := disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (is_sel ? s.on_secondary_container : s.on_surface)
			div_border := [1]sati.Border{{width = {left = 1}, color = border_col}}
			seg_radii: sati.Corner_Radius
			if i == 0 {
				seg_radii.top_left = inner_r
				seg_radii.bottom_left = inner_r
			}
			if i == len(options) - 1 {
				seg_radii.top_right = inner_r
				seg_radii.bottom_right = inner_r
			}
			if sati.rich_box({
				width         = sati.fit(min = 64),
				height        = sati.grow(),
				padding       = {left = 16, right = 16},
				child_gap     = 8,
				alignment     = {.Center, .Center},
				color         = bg,
				corner_radius = seg_radii,
				border        = i > 0 ? div_border[:] : nil,
				clip          = {horizontal = true, vertical = true},
			}, seg_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {disabled = disabled}, ctx)
				if !disabled && (resp.hovered || resp.held) {
					sati.set_cursor(.Pointer, ctx)
				}
				if resp.activated && !disabled && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}
				draw_state_layer(el, resp, fg, disabled, ctx)
				if is_sel {
					if sati.box({width = sati.fixed(14), height = sati.fixed(14)}, "chk", ctx) {
						sati.draw_checkmark(fg, 1.8, ctx)
					}
				}
				text(opt, .Label_Large, fg, ctx = ctx)
			}
		}
	}
	return changed
}
