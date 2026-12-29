package material

import sati "../.."

// Material Design 3 Containers & Data Display:
// - Card (Elevated, Filled, Outlined) with @(deferred_in_out) block syntax
// - Chip (Assist, Filter, Input, Suggestion)
// - List Item (1/2/3-line, zero gap between items, state layer + ripple)
// - Divider (horizontal or vertical, optional inset)
// - Badge (small 6dp dot or large 16dp count pill)

Card_Variant :: enum u8 {
	Elevated,
	Filled,
	Outlined,
}

Card_Config :: struct {
	variant:   Card_Variant,
	width:     sati.Axis_Sizing,
	height:    sati.Axis_Sizing,
	direction: sati.Layout_Direction,
	padding:   sati.Insets,
	child_gap: f32,
	clickable: bool,
	disabled:  bool,
}

@(private)
close_card_if :: proc(
	config: Card_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {sati.close_box(ctx)}
}

@(deferred_in_out = close_card_if)
card :: proc(
	config: Card_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)

	bg: sati.RGBA
	border_col: sati.RGBA
	has_border := false
	elev: Elevation_Level = .Level_0

	switch config.variant {
	case .Elevated:
		bg = s.surface_container_low
		elev = .Level_1
	case .Filled:
		bg = s.surface_container_highest
	case .Outlined:
		bg = s.surface
		border_col = s.outline_variant
		has_border = true
	}

	pad := config.padding
	if pad == {} {pad = sati.insets(16)}
	w := config.width.mode != .Fit || config.width.min > 0 || config.width.max > 0 ? config.width : sati.fit()
	h := config.height.mode != .Fit || config.height.min > 0 || config.height.max > 0 ? config.height : sati.fit()
	dir := config.direction != .LeftToRight ? config.direction : sati.Layout_Direction.TopToBottom

	shadows, shadow_count := elevation_shadows(elev, s.shadow)
	borders := [1]sati.Border{{width = sati.insets(1), color = border_col}}

	opened := sati.open_rich_box({
		layout_direction = dir,
		width            = w,
		height           = h,
		padding          = pad,
		child_gap        = config.child_gap > 0 ? config.child_gap : 8,
		color            = bg,
		corner_radius    = shape_corners(.Medium),
		clip             = {horizontal = true, vertical = true},
		border           = has_border ? borders[:] : nil,
		shadow           = shadow_count > 0 ? shadows[:shadow_count] : nil,
	}, id, ctx)
	if opened && config.clickable {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_state_layer(el, resp, s.on_surface, config.disabled, ctx)
	}
	return opened
}

Chip_Variant :: enum u8 {
	Assist,
	Filter,
	Input,
	Suggestion,
}

Chip_Config :: struct {
	variant:   Chip_Variant,
	icon:      string,
	avatar:    string, // 1-2 char initials rendered in a 24dp circular avatar
	selected:  bool,
	elevated:  bool,
	closable:  bool,  // renders trailing X dismiss button (sets dismissed^ = true when clicked)
	dismissed: ^bool,
	disabled:  bool,
}

chip :: proc(
	label: string,
	config: Chip_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	chip_id := id != nil ? id : sati.ID(label)

	is_selected := (config.variant == .Filter || config.variant == .Input) && config.selected
	bg: sati.RGBA
	fg: sati.RGBA
	border_col: sati.RGBA
	has_border := false
	elev: Elevation_Level = .Level_0

	if config.disabled {
		fg = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
		if is_selected || config.elevated {
			bg = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
		} else {
			border_col = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
			has_border = true
		}
	} else if is_selected {
		bg = s.secondary_container
		fg = s.on_secondary_container
		if config.elevated {elev = .Level_1}
	} else if config.elevated {
		bg = s.surface_container_low
		fg = s.on_surface
		elev = .Level_1
	} else {
		fg = config.variant == .Assist ? s.on_surface : s.on_surface_variant
		border_col = s.outline
		has_border = true
	}

	shadows, shadow_count := elevation_shadows(elev, s.shadow)
	borders := [1]sati.Border{{width = sati.insets(1), color = border_col}}
	show_check := config.variant == .Filter && config.selected
	has_leading := show_check || len(config.icon) > 0 || len(config.avatar) > 0
	pad_left: f32 = len(config.avatar) > 0 ? 4 : (has_leading ? 8 : 16)
	pad_right: f32 = config.closable ? 8 : 16

	activated := false
	if sati.rich_box({
		width         = sati.fit(),
		height        = sati.fixed(32),
		padding       = {left = pad_left, right = pad_right},
		child_gap     = 8,
		alignment     = {.Center, .Center},
		color         = bg.a > 0 ? sati.Color(bg) : nil,
		corner_radius = shape_corners(.Small),
		clip          = {horizontal = true, vertical = true},
		border        = has_border ? borders[:] : nil,
		shadow        = shadow_count > 0 ? shadows[:shadow_count] : nil,
	}, chip_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_state_layer(el, resp, fg, config.disabled, ctx)
		if show_check {
			if sati.box({width = sati.fixed(14), height = sati.fixed(14)}, "chk", ctx) {
				sati.draw_checkmark(fg, 1.8, ctx)
			}
		} else if len(config.avatar) > 0 {
			if sati.box({
				width         = sati.fixed(24),
				height        = sati.fixed(24),
				alignment     = {.Center, .Center},
				color         = s.primary_container,
				corner_radius = shape_corners(.Full),
			}, "av", ctx) {
				text(config.avatar, .Label_Small, s.on_primary_container, ctx = ctx)
			}
		} else if len(config.icon) > 0 {
			text(config.icon, .Label_Large, is_selected ? fg : s.primary, ctx = ctx)
		}
		text(label, .Label_Large, fg, ctx = ctx)
		if config.closable && !config.disabled {
			if sati.box({
				width         = sati.fixed(18),
				height        = sati.fixed(18),
				alignment     = {.Center, .Center},
				corner_radius = shape_corners(.Full),
			}, "cls", ctx) {
				c_el := sati.get_element_id(ctx = ctx)
				c_r := sati.interact(c_el, {}, ctx)
				if c_r.hovered || c_r.held {sati.set_cursor(.Pointer, ctx)}
				if c_r.activated {
					if config.dismissed != nil {config.dismissed^ = true}
					sati.request_frame(ctx)
				}
				text("✕", .Label_Small, fg, ctx = ctx)
			}
		}
		activated = resp.activated && !config.disabled
	}
	return activated
}

List_Item_Config :: struct {
	supporting_text: string,
	overline_text:   string,
	leading_icon:    string,
	trailing_text:   string,
	selected:        bool,
	disabled:        bool,
}

// M3 List Item (56dp 1-line, 72dp 2-line, 88dp 3-line). Flush by default with zero gaps.
list_item :: proc(
	headline: string,
	config: List_Item_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	item_id := id != nil ? id : sati.ID(headline)

	min_h: f32 = 56
	if len(config.supporting_text) > 0 && len(config.overline_text) > 0 {
		min_h = 88
	} else if len(config.supporting_text) > 0 || len(config.overline_text) > 0 {
		min_h = 72
	}

	bg := config.selected ? sati.Color(s.secondary_container) : sati.Color(s.surface)
	fg := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (config.selected ? s.on_secondary_container : s.on_surface)
	sub_fg := config.disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (config.selected ? s.on_secondary_container : s.on_surface_variant)

	activated := false
	if sati.rich_box({
		width     = sati.grow(),
		height    = sati.fit(min = min_h),
		padding   = {left = 16, right = 24, top = 8, bottom = 8},
		child_gap = 16,
		alignment = {.Start, .Center},
		color     = bg,
		clip      = {horizontal = true, vertical = true},
	}, item_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		draw_state_layer(el, resp, fg, config.disabled, ctx)
		if len(config.leading_icon) > 0 {
			if sati.box({width = sati.fixed(24), height = sati.fixed(24), alignment = {.Center, .Center}}, "lead", ctx) {
				text(config.leading_icon, .Title_Medium, sub_fg, ctx = ctx)
			}
		}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), child_gap = 2}, "body", ctx) {
			if len(config.overline_text) > 0 {
				text(config.overline_text, .Label_Small, sub_fg, ctx = ctx)
			}
			text(headline, .Body_Large, fg, ctx = ctx)
			if len(config.supporting_text) > 0 {
				text(config.supporting_text, .Body_Medium, sub_fg, wrap_mode = .Words, ctx = ctx)
			}
		}
		if len(config.trailing_text) > 0 {
			text(config.trailing_text, .Label_Small, sub_fg, ctx = ctx)
		}
		activated = resp.activated && !config.disabled
	}
	return activated
}

// M3 1dp Divider (horizontal by default, optional insets).
divider :: proc(
	inset_left: f32 = 0,
	inset_right: f32 = 0,
	vertical: bool = false,
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) {
	s := scheme(ctx)
	if vertical {
		if sati.box({
			width  = sati.fixed(1),
			height = sati.grow(),
			color  = s.outline_variant,
		}, id, ctx) {}
		return
	}
	if inset_left > 0 || inset_right > 0 {
		if sati.box({width = sati.grow(), padding = {left = inset_left, right = inset_right}}, id, ctx) {
			if sati.box({width = sati.grow(), height = sati.fixed(1), color = s.outline_variant}, "line", ctx) {}
		}
	} else {
		if sati.box({width = sati.grow(), height = sati.fixed(1), color = s.outline_variant}, id, ctx) {}
	}
}

// M3 Badge: 6dp dot when label is empty, 16dp pill when label is non-empty.
badge :: proc(label: string = "", id: sati.ID = {}, ctx: ^sati.Context = nil) {
	s := scheme(ctx)
	if len(label) == 0 {
		if sati.box({
			width         = sati.fixed(6),
			height        = sati.fixed(6),
			color         = s.error,
			corner_radius = shape_corners(.Full),
		}, id, ctx) {}
		return
	}
	if sati.box({
		width         = sati.fit(min = 16),
		height        = sati.fixed(16),
		padding       = {left = 4, right = 4},
		alignment     = {.Center, .Center},
		color         = s.error,
		corner_radius = shape_corners(.Full),
	}, id, ctx) {
		text(label, .Label_Small, s.on_error, ctx = ctx)
	}
}
