package material

import "core:math"
import sati "../.."

// Material Design 3 Expressive (M3E / M3X):
// - Expressive Spring Physics Motion Scheme (Spatial bouncy & Effects critically-damped springs)
// - Expressive Button (5 sizes XS..XL, Round/Square shapes, spring corner-radius morph on press/toggle)
// - Button Groups (Standard width-expanding spring group & Connected morphing group)
// - Split Button (leading action + trailing morphing dropdown trigger + anchored M3 menu)
// - FAB Menu (FAB morphs to circular close button while opening vertical pill menu items)
// - Floating Toolbar (Standard & Vibrant floating pill bar)
// - Wavy Linear & Circular Progress Indicators
// - Expressive Shape-Morphing Loading Indicator (GPU+CPU SDF smooth-union)

// M3 Expressive Motion Scheme Springs (maps directly onto sati.Spring_Config).
SPRING_FAST_SPATIAL    :: sati.Spring_Config{duration = 0.22, bounce = 0.25}
SPRING_DEFAULT_SPATIAL :: sati.Spring_Config{duration = 0.34, bounce = 0.28}
SPRING_SLOW_SPATIAL    :: sati.Spring_Config{duration = 0.50, bounce = 0.22}

SPRING_FAST_EFFECTS    :: sati.Spring_Config{duration = 0.16, effect = true}
SPRING_DEFAULT_EFFECTS :: sati.Spring_Config{duration = 0.28, effect = true}
SPRING_SLOW_EFFECTS    :: sati.Spring_Config{duration = 0.42, effect = true}

Expressive_Button_Size :: enum u8 {
	S,  // 40dp (default)
	XS, // 32dp
	M,  // 56dp
	L,  // 96dp
	XL, // 136dp
}

Expressive_Button_Shape :: enum u8 {
	Round,  // Pill resting, morphs toward square on press
	Square, // Rounded square resting, morphs tighter on press (or pill when toggled)
}

Expressive_Button_Config :: struct {
	variant:  Button_Variant,
	size:     Expressive_Button_Size,
	shape:    Expressive_Button_Shape,
	icon:     string,
	toggle:   bool,
	selected: bool,
	disabled: bool,
	width:    sati.Axis_Sizing,
}

@(private)
Morph_Spring_State :: struct {
	radius: sati.Spring_F32,
	init:   bool,
}

@(private)
expressive_button_metrics :: proc(size: Expressive_Button_Size) -> (h, pad_x, square_r, pressed_r: f32, role: Type_Role) {
	switch size {
	case .XS: return 32, 12, 12, 8, .Label_Large
	case .S:  return 40, 16, 12, 8, .Label_Large
	case .M:  return 56, 24, 16, 12, .Title_Medium
	case .L:  return 96, 48, 28, 16, .Headline_Small
	case .XL: return 136, 64, 28, 16, .Headline_Large
	}
	return 40, 16, 12, 8, .Label_Large
}

// M3 Expressive Button with spring-animated corner radius morphing on press and toggle selection.
expressive_button :: proc(
	label: string,
	config: Expressive_Button_Config = {},
	id: sati.ID = {},
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	btn_id := id != nil ? id : sati.ID(label)
	h, pad_x, square_r, pressed_r, role := expressive_button_metrics(config.size)
	dd := density_delta(ctx)
	if config.size == .S || config.size == .M {
		h = max(h + dd, 32)
		pad_x = max(pad_x + dd * 0.5, 12)
	}
	pill_r := h * 0.5

	// Determine resting radius (toggle flips Round <-> Square when selected).
	is_square := config.shape == .Square
	if config.toggle && config.selected {
		is_square = !is_square
	}
	rest_r := is_square ? square_r : pill_r

	// Read previous spring radius (falls back to rest_r on first frame).
	prev_el := sati.get_element_id(btn_id, ctx)
	cur_r := rest_r
	if prev_el.id != 0 {
		if sp, _ := sati.element_state(Morph_Spring_State, prev_el, ctx); sp != nil && sp.init {
			cur_r = clamp(sp.radius.value, 4, pill_r)
		}
	}

	bg, fg, border_col: sati.RGBA
	has_border := false
	elev: Elevation_Level = .Level_0

	if config.disabled {
		fg = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
		if config.variant == .Outlined {
			border_col = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
			has_border = true
		} else if config.variant != .Text {
			bg = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
		}
	} else if config.toggle && !config.selected && (config.variant == .Filled || config.variant == .Tonal) {
		bg = s.surface_container
		fg = s.on_surface_variant
	} else {
		switch config.variant {
		case .Filled:
			bg, fg = s.primary, s.on_primary
		case .Tonal:
			bg, fg = s.secondary_container, s.on_secondary_container
		case .Elevated:
			bg, fg = s.surface_container_low, s.primary
			elev = .Level_1
		case .Outlined:
			fg, border_col, has_border = s.primary, s.outline, true
		case .Text:
			fg = s.primary
		}
	}

	shadows, shadow_count := elevation_shadows(elev, s.shadow)
	borders := [1]sati.Border{{width = sati.insets(1), color = border_col}}
	w := config.width.mode != .Fit || config.width.min > 0 || config.width.max > 0 ? config.width : sati.fit()

	activated := false
	if sati.rich_box({
		width         = w,
		height        = sati.fixed(h),
		padding       = {left = pad_x, right = pad_x},
		child_gap     = 8,
		alignment     = {.Center, .Center},
		color         = bg.a > 0 ? sati.Color(bg) : nil,
		corner_radius = sati.corners(cur_r),
		clip          = {horizontal = true, vertical = true},
		border        = has_border ? borders[:] : nil,
		shadow        = shadow_count > 0 ? shadows[:shadow_count] : nil,
	}, btn_id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		resp := sati.interact(el, {disabled = config.disabled}, ctx)
		if !config.disabled && (resp.hovered || resp.held) {
			sati.set_cursor(.Pointer, ctx)
		}
		target_r := (!config.disabled && (resp.held || resp.pressed)) ? pressed_r : rest_r
		if sp, _ := sati.element_state(Morph_Spring_State, el, ctx); sp != nil {
			if !sp.init || sati.get_platform_metrics(ctx).reduced_motion {
				sp.radius = {value = target_r}
				sp.init = true
			} else {
				settled := sati.step_spring(&sp.radius, target_r, sati.get_frame_dt(ctx), SPRING_FAST_SPATIAL)
				if !settled {sati.request_frame(ctx)}
			}
		}
		draw_state_layer(el, resp, fg, config.disabled, ctx)
		if len(config.icon) > 0 {
			text(config.icon, role, fg, ctx = ctx)
		}
		if len(label) > 0 {
			text(label, role, fg, ctx = ctx)
		}
		activated = resp.activated && !config.disabled
	}
	return activated
}

@(private)
Group_Item_Spring :: struct {
	expand: sati.Spring_F32,
	radius: sati.Spring_F32,
	init:   bool,
}

@(private)
Button_Group_State :: struct {
	pressed_idx: int,
}

// M3 Expressive Standard Button Group: pressing a button springs its width wider while compressing immediate neighbors.
button_group :: proc(
	labels: []string,
	selected: ^int,
	id: sati.ID = "btn_group",
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(labels) == 0 {return false}
	s := scheme(ctx)

	if sati.box({width = sati.fit(), height = sati.fixed(40), child_gap = 8, alignment = {.Start, .Center}}, id, ctx) {
		grp_el := sati.get_element_id(ctx = ctx)
		gs, _ := sati.element_state(Button_Group_State, grp_el, ctx)
		prev_pressed := gs != nil ? gs.pressed_idx : -1
		cur_pressed := -1

		for lbl, i in labels {
			is_sel := selected^ == i
			item_id := sati.id("bg_item", u64(i))
			prev_el := sati.get_element_id(item_id, ctx)

			extra_pad: f32 = 0
			cur_r: f32 = is_sel ? 12 : 20
			if prev_el.id != 0 {
				if sp, _ := sati.element_state(Group_Item_Spring, prev_el, ctx); sp != nil && sp.init {
					extra_pad = clamp(sp.expand.value, -6, 14)
					cur_r = clamp(sp.radius.value, 6, 20)
				}
			}

			bg := disabled ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : (is_sel ? s.primary : s.secondary_container)
			fg := disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (is_sel ? s.on_primary : s.on_secondary_container)
			pad_x := max(16 + extra_pad, 10)

			if sati.rich_box({
				width         = sati.fit(),
				height        = sati.fixed(40),
				padding       = {left = pad_x, right = pad_x},
				alignment     = {.Center, .Center},
				color         = bg,
				corner_radius = sati.corners(cur_r),
				clip          = {horizontal = true, vertical = true},
			}, item_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {disabled = disabled}, ctx)
				if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
				if !disabled && (resp.held || resp.pressed) {cur_pressed = i}
				if resp.activated && !disabled && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}
				// Pressed button expands (+10px), immediate neighbors compress (-5px) so total width stays steady.
				target_exp: f32 = 0
				if !disabled {
					if resp.held || resp.pressed {
						target_exp = 10
					} else if prev_pressed >= 0 && abs(i - prev_pressed) == 1 {
						target_exp = -5
					}
				}
				target_r: f32 = (!disabled && (resp.held || resp.pressed)) ? 8 : (is_sel ? 12 : 20)
				if sp, _ := sati.element_state(Group_Item_Spring, el, ctx); sp != nil {
					if !sp.init || sati.get_platform_metrics(ctx).reduced_motion {
						sp.expand = {value = target_exp}
						sp.radius = {value = target_r}
						sp.init = true
					} else {
						dt := sati.get_frame_dt(ctx)
						s1 := sati.step_spring(&sp.expand, target_exp, dt, SPRING_FAST_SPATIAL)
						s2 := sati.step_spring(&sp.radius, target_r, dt, SPRING_FAST_SPATIAL)
						if !s1 || !s2 {sati.request_frame(ctx)}
					}
				}
				draw_state_layer(el, resp, fg, disabled, ctx)
				text(lbl, .Label_Large, fg, ctx = ctx)
			}
		}
		if gs != nil && gs.pressed_idx != cur_pressed {
			gs.pressed_idx = cur_pressed
			sati.request_frame(ctx)
		}
	}
	return changed
}

// M3 Expressive Connected Button Group: 2dp gaps, pill outer ends, selected segment morphs to full pill.
connected_button_group :: proc(
	labels: []string,
	selected: ^int,
	id: sati.ID = "conn_group",
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) -> (changed: bool) {
	if selected == nil || len(labels) == 0 {return false}
	s := scheme(ctx)
	n := len(labels)

	if sati.box({width = sati.fit(), height = sati.fixed(40), child_gap = 2, alignment = {.Start, .Center}}, id, ctx) {
		for lbl, i in labels {
			is_sel := selected^ == i
			item_id := sati.id("cg_item", u64(i))
			prev_el := sati.get_element_id(item_id, ctx)

			inner_r: f32 = is_sel ? 20 : 8
			if prev_el.id != 0 {
				if sp, _ := sati.element_state(Morph_Spring_State, prev_el, ctx); sp != nil && sp.init {
					inner_r = clamp(sp.radius.value, 4, 20)
				}
			}

			left_r: f32 = (i == 0 || is_sel) ? 20 : inner_r
			right_r: f32 = (i == n - 1 || is_sel) ? 20 : inner_r
			rad := sati.Corner_Radius{
				top_left     = left_r,
				bottom_left  = left_r,
				top_right    = right_r,
				bottom_right = right_r,
			}

			bg := disabled ? with_alpha(s.on_surface, DISABLED_CONT_ALPHA) : (is_sel ? s.primary : s.secondary_container)
			fg := disabled ? with_alpha(s.on_surface, DISABLED_TEXT_ALPHA) : (is_sel ? s.on_primary : s.on_secondary_container)

			if sati.rich_box({
				width         = sati.fit(min = 56),
				height        = sati.fixed(40),
				padding       = {left = 16, right = 16},
				alignment     = {.Center, .Center},
				color         = bg,
				corner_radius = rad,
				clip          = {horizontal = true, vertical = true},
			}, item_id, ctx) {
				el := sati.get_element_id(ctx = ctx)
				resp := sati.interact(el, {disabled = disabled}, ctx)
				if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
				if resp.activated && !disabled && selected^ != i {
					selected^ = i
					changed = true
					sati.request_frame(ctx)
				}
				target_r: f32 = is_sel ? 20 : ((!disabled && (resp.held || resp.pressed)) ? 4 : 8)
				if sp, _ := sati.element_state(Morph_Spring_State, el, ctx); sp != nil {
					if !sp.init || sati.get_platform_metrics(ctx).reduced_motion {
						sp.radius = {value = target_r}
						sp.init = true
					} else {
						if !sati.step_spring(&sp.radius, target_r, sati.get_frame_dt(ctx), SPRING_FAST_SPATIAL) {
							sati.request_frame(ctx)
						}
					}
				}
				draw_state_layer(el, resp, fg, disabled, ctx)
				text(lbl, .Label_Large, fg, ctx = ctx)
			}
		}
	}
	return changed
}

@(private)
Split_Button_State :: struct {
	open: bool,
}

// M3 Expressive Split Button: primary action + 2dp gap + morphing trailing menu trigger with anchored M3 menu.
split_button :: proc(
	label: string,
	menu_items: []string,
	variant: Button_Variant = .Filled,
	icon: string = "",
	id: sati.ID = "split_btn",
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) -> (primary_clicked: bool, menu_index: int) {
	menu_index = -1
	s := scheme(ctx)

	bg, fg, border_col: sati.RGBA
	has_border := false
	switch variant {
	case .Filled:
		bg, fg = s.primary, s.on_primary
	case .Tonal:
		bg, fg = s.secondary_container, s.on_secondary_container
	case .Elevated:
		bg, fg = s.surface_container_low, s.primary
	case .Outlined:
		fg, border_col, has_border = s.primary, s.outline, true
	case .Text:
		fg = s.primary
	}
	if disabled {
		bg = variant == .Outlined || variant == .Text ? {} : with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
		fg = with_alpha(s.on_surface, DISABLED_TEXT_ALPHA)
		border_col = with_alpha(s.on_surface, DISABLED_CONT_ALPHA)
	}
	borders := [1]sati.Border{{width = sati.insets(1), color = border_col}}

	if sati.box({width = sati.fit(), height = sati.fixed(40), child_gap = 2, alignment = {.Start, .Center}}, id, ctx) {
		root_el := sati.get_element_id(ctx = ctx)
		st, _ := sati.element_state(Split_Button_State, root_el, ctx)
		is_open := st != nil && st.open

		// Leading action button (left pill, right 4dp).
		if sati.rich_box({
			width         = sati.fit(),
			height        = sati.fixed(40),
			padding       = {left = 16, right = 14},
			child_gap     = 8,
			alignment     = {.Center, .Center},
			color         = bg.a > 0 ? sati.Color(bg) : nil,
			corner_radius = {top_left = 20, bottom_left = 20, top_right = 4, bottom_right = 4},
			clip          = {horizontal = true, vertical = true},
			border        = has_border ? borders[:] : nil,
		}, "lead", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = disabled}, ctx)
			if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
			draw_state_layer(el, resp, fg, disabled, ctx)
			if len(icon) > 0 {text(icon, .Label_Large, fg, ctx = ctx)}
			text(label, .Label_Large, fg, ctx = ctx)
			primary_clicked = resp.activated && !disabled
		}

		// Trailing dropdown button (morphs to full circle when open!).
		trail_rad := is_open ? sati.corners(20) : sati.Corner_Radius{top_left = 4, bottom_left = 4, top_right = 20, bottom_right = 20}
		if sati.rich_box({
			width         = sati.fixed(40),
			height        = sati.fixed(40),
			alignment     = {.Center, .Center},
			color         = bg.a > 0 ? sati.Color(bg) : nil,
			corner_radius = trail_rad,
			clip          = {horizontal = true, vertical = true},
			border        = has_border ? borders[:] : nil,
		}, "trail", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {disabled = disabled}, ctx)
			if !disabled && (resp.hovered || resp.held) {sati.set_cursor(.Pointer, ctx)}
			if resp.activated && !disabled && st != nil {
				st.open = !st.open
				is_open = st.open
				sati.request_frame(ctx)
			}
			draw_state_layer(el, resp, fg, disabled, ctx)
			if sati.box({width = sati.fixed(12), height = sati.fixed(12)}, "chev", ctx) {
				sati.draw_chevron(is_open ? .Up : .Down, fg, 1.8, ctx)
			}
		}

		if is_open && sati.shortcut_pressed(.Escape, {}, ctx) && st != nil {
			st.open = false
			is_open = false
			sati.request_frame(ctx)
		}
		// Anchored M3 Expressive Menu + invisible click-outside dismissal backdrop.
		if is_open && len(menu_items) > 0 {
			if sati.rich_box({
				width           = sati.grow(),
				height          = sati.grow(),
				consume_pointer = true,
				floating = {
					anchor           = .Viewport,
					target_alignment = {.Start, .Start},
					self_alignment   = {.Start, .Start},
					z_index          = 79,
				},
			}, "menu_bg", ctx) {
				bel := sati.get_element_id(ctx = ctx)
				bresp := sati.interact(bel, {pointer_only = true}, ctx)
				if bresp.pressed || bresp.activated {
					if st != nil {st.open = false}
					sati.request_frame(ctx)
				}
			}
			shadows, shadow_count := elevation_shadows(.Level_2, s.shadow)
			if sati.rich_box({
				layout_direction = .TopToBottom,
				width            = sati.fit(min = 160),
				padding          = {top = 8, bottom = 8},
				color            = s.surface_container,
				corner_radius    = shape_corners(.Extra_Small),
				shadow           = shadows[:shadow_count],
				consume_pointer  = true,
				floating = {
					anchor            = .Parent,
					target_alignment  = {.Start, .End},
					self_alignment    = {.Start, .Start},
					offset            = {0, 4},
					z_index           = 80,
					clamp_to_viewport = true,
				},
			}, "menu", ctx) {
				for item, i in menu_items {
					if sati.rich_box({
						width     = sati.grow(),
						height    = sati.fixed(40),
						padding   = {left = 16, right = 16},
						alignment = {.Start, .Center},
						clip      = {horizontal = true, vertical = true},
					}, sati.id("mi", u64(i)), ctx) {
						mel := sati.get_element_id(ctx = ctx)
						mresp := sati.interact(mel, {}, ctx)
						if mresp.hovered || mresp.held {sati.set_cursor(.Pointer, ctx)}
						draw_state_layer(mel, mresp, s.on_surface, false, ctx)
						text(item, .Label_Large, s.on_surface, ctx = ctx)
						if mresp.activated {
							menu_index = i
							if st != nil {st.open = false}
							sati.request_frame(ctx)
						}
					}
				}
			}
		}
	}
	return primary_clicked, menu_index
}

FAB_Menu_Item :: struct {
	icon:  string,
	label: string,
}

// M3 Expressive FAB Menu: clicking the FAB morphs it into a circular Close button and opens pill actions above it.
fab_menu :: proc(
	open: ^bool,
	icon: string,
	items: []FAB_Menu_Item,
	color_role: FAB_Color = .Primary,
	id: sati.ID = "fab_menu",
	ctx: ^sati.Context = nil,
) -> (clicked_index: int) {
	clicked_index = -1
	if open == nil {return -1}
	s := scheme(ctx)

	bg, fg: sati.RGBA
	switch color_role {
	case .Primary:   bg, fg = s.primary_container, s.on_primary_container
	case .Surface:   bg, fg = s.surface_container_high, s.primary
	case .Secondary: bg, fg = s.secondary_container, s.on_secondary_container
	case .Tertiary:  bg, fg = s.tertiary_container, s.on_tertiary_container
	}

	if sati.box({width = sati.fit(), height = sati.fit()}, id, ctx) {
		shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)
		rad := open^ ? shape_corners(.Full) : shape_corners(.Large)
		btn_bg := open^ ? s.primary : bg
		btn_fg := open^ ? s.on_primary : fg

		if sati.rich_box({
			width         = sati.fixed(56),
			height        = sati.fixed(56),
			alignment     = {.Center, .Center},
			color         = btn_bg,
			corner_radius = rad,
			clip          = {horizontal = true, vertical = true},
			shadow        = shadows[:shadow_count],
		}, "trigger", ctx) {
			el := sati.get_element_id(ctx = ctx)
			resp := sati.interact(el, {}, ctx)
			if resp.hovered || resp.held {sati.set_cursor(.Pointer, ctx)}
			draw_state_layer(el, resp, btn_fg, false, ctx)
			if open^ {
				if sati.box({width = sati.fixed(18), height = sati.fixed(18)}, "x", ctx) {
					sati.draw_cross(btn_fg, 2.2, ctx)
				}
			} else {
				text(icon, .Title_Large, btn_fg, ctx = ctx)
			}
			if resp.activated {
				open^ = !open^
				sati.request_frame(ctx)
			}
		}

		if open^ && sati.shortcut_pressed(.Escape, {}, ctx) {
			open^ = false
			sati.request_frame(ctx)
		}
		if open^ && len(items) > 0 {
			if sati.rich_box({
				width           = sati.grow(),
				height          = sati.grow(),
				consume_pointer = true,
				floating = {
					anchor           = .Viewport,
					target_alignment = {.Start, .Start},
					self_alignment   = {.Start, .Start},
					z_index          = 84,
				},
			}, "fm_bg", ctx) {
				bel := sati.get_element_id(ctx = ctx)
				bresp := sati.interact(bel, {pointer_only = true}, ctx)
				if bresp.pressed || bresp.activated {
					open^ = false
					sati.request_frame(ctx)
				}
			}
			if sati.rich_box({
				layout_direction = .TopToBottom,
				width            = sati.fit(),
				child_gap        = 8,
				alignment        = {.End, .End},
				floating = {
					anchor            = .Parent,
					target_alignment  = {.End, .Start},
					self_alignment    = {.End, .End},
					offset            = {0, -12},
					z_index           = 85,
					clamp_to_viewport = true,
				},
			}, "items", ctx) {
				for item, i in items {
					if sati.rich_box({
						width         = sati.fit(),
						height        = sati.fixed(48),
						padding       = {left = 16, right = 20},
						child_gap     = 12,
						alignment     = {.Center, .Center},
						color         = bg,
						corner_radius = shape_corners(.Full),
						clip          = {horizontal = true, vertical = true},
						shadow        = shadows[:shadow_count],
					}, sati.id("fmi", u64(i)), ctx) {
						iel := sati.get_element_id(ctx = ctx)
						iresp := sati.interact(iel, {}, ctx)
						if iresp.hovered || iresp.held {sati.set_cursor(.Pointer, ctx)}
						draw_state_layer(iel, iresp, fg, false, ctx)
						if len(item.icon) > 0 {text(item.icon, .Title_Medium, fg, ctx = ctx)}
						text(item.label, .Label_Large, fg, ctx = ctx)
						if iresp.activated {
							clicked_index = i
							open^ = false
							sati.request_frame(ctx)
						}
					}
				}
			}
		}
	}
	return clicked_index
}

Floating_Toolbar_Style :: enum u8 {
	Standard, // surface_container_high
	Vibrant,  // primary_container
}

Floating_Toolbar_Config :: struct {
	style:    Floating_Toolbar_Style,
	floating: bool, // true -> floats at bottom-center of viewport; false -> inline pill
}

@(private)
close_toolbar_if :: proc(
	config: Floating_Toolbar_Config = {},
	id: sati.ID = "floating_toolbar",
	ctx: ^sati.Context = nil,
	opened: bool = false,
) {
	if opened {sati.close_box(ctx)}
}

// M3 Expressive Floating Toolbar (64dp pill container with Level 3 shadow).
@(deferred_in_out = close_toolbar_if)
floating_toolbar :: proc(
	config: Floating_Toolbar_Config = {},
	id: sati.ID = "floating_toolbar",
	ctx: ^sati.Context = nil,
) -> bool {
	s := scheme(ctx)
	bg := config.style == .Vibrant ? s.primary_container : s.surface_container_high
	shadows, shadow_count := elevation_shadows(.Level_3, s.shadow)

	fl: sati.Floating_Config
	if config.floating {
		fl = {
			anchor           = .Viewport,
			target_alignment = {.Center, .End},
			self_alignment   = {.Center, .End},
			offset           = {0, -20},
			z_index          = 70,
		}
	}

	tb_h := max(64 + density_delta(ctx) * 2, 48)
	return sati.open_rich_box({
		width           = sati.fit(),
		height          = sati.fixed(tb_h),
		padding         = {left = 10, right = 10},
		child_gap       = 4,
		alignment       = {.Center, .Center},
		color           = bg,
		corner_radius   = shape_corners(.Full),
		shadow          = shadows[:shadow_count],
		floating        = fl,
		consume_pointer = config.floating,
	}, id, ctx)
}

// M3 Expressive Wavy Linear Progress Indicator (animated sine wave active track + flat inactive track).
wavy_linear_progress :: proc(
	progress: f32 = 0.6,
	width: sati.Axis_Sizing = {},
	id: sati.ID = "wavy_linear",
	ctx: ^sati.Context = nil,
) {
	s := scheme(ctx)
	w := width.mode != .Fit || width.min > 0 || width.max > 0 ? width : sati.grow()
	p := clamp(progress, 0, 1)

	if sati.box({width = w, height = sati.fixed(14)}, id, ctx) {
		el := sati.get_element_id(ctx = ctx)
		bounds, has_bounds := sati.previous_bounds(el, ctx)
		tw := has_bounds ? bounds.width : 220
		cy: f32 = 7
		active_w := tw * p

		// Inactive flat track on the right with a 4dp M3E gap.
		gap_start := active_w + (p > 0 && p < 1 ? 6 : 0)
		if gap_start < tw {
			sati.draw_rect({gap_start, cy - 2, tw - gap_start, 4}, s.surface_container_highest, sati.corners(2), layer = .Background, ctx = ctx)
		}

		if active_w > 2 {
			reduced := sati.get_platform_metrics(ctx).reduced_motion
			phase := reduced ? f32(0) : f32(sati.get_frame_time(ctx) * 5.0)
			if !reduced {sati.request_frame(ctx)}

			MAX_STEPS :: 256
			steps := clamp(int(active_w / 3.0), 24, MAX_STEPS)
			pts: [MAX_STEPS + 1][2]f32
			wavelength: f32 = 24
			amp: f32 = 3.2
			for i in 0 ..= steps {
				x := active_w * (f32(i) / f32(steps))
				y := cy + math.sin(x * (math.TAU / wavelength) - phase) * amp
				pts[i] = {x, y}
			}
			sati.draw_polyline(pts[:steps + 1], s.primary, 3.2, ctx = ctx)
		}
	}
}

// M3 Expressive Wavy Circular Progress Indicator.
wavy_circular_progress :: proc(
	progress: f32 = 0.65,
	size: f32 = 48,
	id: sati.ID = "wavy_circular",
	ctx: ^sati.Context = nil,
) {
	s := scheme(ctx)
	p := clamp(progress, 0, 1)

	if sati.box({width = sati.fixed(size), height = sati.fixed(size)}, id, ctx) {
		c := [2]f32{size * 0.5, size * 0.5}
		base_r := max(size * 0.5 - 6, 8)
		sati.draw_ring(c, base_r, s.surface_container_highest, 3.5, layer = .Background, ctx = ctx)

		if p > 0.01 {
			reduced := sati.get_platform_metrics(ctx).reduced_motion
			phase := reduced ? f32(0) : f32(sati.get_frame_time(ctx) * 4.0)
			if !reduced {sati.request_frame(ctx)}

			STEPS :: 48
			pts: [STEPS + 1][2]f32
			sweep := p * math.TAU
			lobes: f32 = 8
			amp: f32 = 1.8
			for i in 0 ..= STEPS {
				a := -math.PI * 0.5 + sweep * (f32(i) / f32(STEPS))
				r := base_r + math.sin(a * lobes - phase) * amp
				pts[i] = {c.x + math.cos(a) * r, c.y + math.sin(a) * r}
			}
			sati.draw_polyline(pts[:], s.primary, 3.5, ctx = ctx)
		}
	}
}

// M3 Expressive Shape-Morphing Loading Indicator (iGPU-first SDF smooth-union morphing).
// Smoothly morphs between 4-lobe clover, soft-burst 6-petal flower, rounded diamond, and pill.
loading_indicator :: proc(
	size: f32 = 48,
	contained: bool = true,
	id: sati.ID = "loading_indicator",
	ctx: ^sati.Context = nil,
) {
	s := scheme(ctx)
	bg := contained ? sati.Color(s.primary_container) : nil
	fg := contained ? s.on_primary_container : s.primary

	if sati.box({
		width         = sati.fixed(size),
		height        = sati.fixed(size),
		color         = bg,
		corner_radius = shape_corners(.Full),
	}, id, ctx) {
		reduced := sati.get_platform_metrics(ctx).reduced_motion
		t := reduced ? f32(0.4) : f32(sati.get_frame_time(ctx))
		if !reduced {sati.request_frame(ctx)}

		c := [2]f32{size * 0.5, size * 0.5}
		rot := t * 2.0
		// Cycle across 3 organic M3E shapes (clover <-> 6-petal burst <-> rounded diamond).
		phase := math.mod(t * 0.65, 3.0)
		if sati.shape_group({fill = fg}, ctx = ctx) {
			if phase < 1.0 {
				// Clover (4 smooth-unioned lobes) -> Diamond
				u := phase
				orbit_r := size * (0.14 * (1 - u) + 0.04 * u)
				lobe_r := size * (0.18 * (1 - u) + 0.14 * u)
				smooth := size * (0.14 + 0.06 * u)
				for i in 0 ..< 4 {
					ang := rot + f32(i) * (math.PI * 0.5)
					p := [2]f32{c.x + math.cos(ang) * orbit_r, c.y + math.sin(ang) * orbit_r}
					sati.draw_circle(p, lobe_r, fg, ctx = ctx, op = .Union, smooth_radius = smooth)
				}
				if u > 0.15 {
					sati.draw_diamond(c, {size * 0.26 * u, size * 0.26 * u}, fg, size * 0.07, ctx = ctx, op = .Union, smooth_radius = smooth)
				}
			} else if phase < 2.0 {
				// Diamond -> 6-petal Soft Burst
				u := phase - 1.0
				orbit_r := size * (0.04 + 0.14 * u)
				lobe_r := size * (0.14 - 0.02 * u)
				smooth := size * (0.12 - 0.04 * u)
				if u < 0.85 {
					sati.draw_diamond(c, {size * 0.26 * (1 - u), size * 0.26 * (1 - u)}, fg, size * 0.07, ctx = ctx, op = .Union, smooth_radius = smooth)
				}
				for i in 0 ..< 6 {
					ang := rot + f32(i) * (math.TAU / 6.0)
					p := [2]f32{c.x + math.cos(ang) * orbit_r, c.y + math.sin(ang) * orbit_r}
					sati.draw_circle(p, lobe_r, fg, ctx = ctx, op = .Union, smooth_radius = smooth)
				}
			} else {
				// 6-petal Soft Burst -> 4-lobe Clover
				u := phase - 2.0
				smooth := size * (0.08 + 0.06 * u)
				for i in 0 ..< 4 {
					ang := rot + f32(i) * (math.PI * 0.5)
					p := [2]f32{c.x + math.cos(ang) * size * 0.14, c.y + math.sin(ang) * size * 0.14}
					sati.draw_circle(p, size * (0.12 + 0.06 * u), fg, ctx = ctx, op = .Union, smooth_radius = smooth)
				}
				if u < 0.85 {
					for i in 0 ..< 2 {
						ang := rot + math.PI * 0.25 + f32(i) * math.PI
						p := [2]f32{c.x + math.cos(ang) * size * 0.16 * (1 - u), c.y + math.sin(ang) * size * 0.16 * (1 - u)}
						sati.draw_circle(p, size * 0.11 * (1 - u), fg, ctx = ctx, op = .Union, smooth_radius = smooth)
					}
				}
			}
		}
	}
}
