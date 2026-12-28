package kde

import "core:strings"
import "core:testing"
import sati "../.."

@(test)
kde_spin_box_arrows_repeat_acceleration_and_drag_switch :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 50
	cfg := KDE_Spin_Config{accelerated = true}

	frame :: proc(v: ^i32, style: KDE_Style, cfg: KDE_Spin_Config, ctx: ^sati.Context, dt_sec: f32 = 0) -> (bool, bool) {
		if dt_sec > 0 {sati.advance_time(dt_sec, ctx)}
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_spin_box(v, 0, 100, style, "sp", ctx, config = cfg)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&val, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	arr_id := sati.child_id("sp", "arrows", ctx = &ctx)
	ab, ab_ok := sati.previous_bounds(arr_id, &ctx)
	if !testing.expect(t, ab_ok) {return}
	up_pt := [2]f32{ab.x + ab.width * 0.5, ab.y + ab.height * 0.25}
	dn_pt := [2]f32{ab.x + ab.width * 0.5, ab.y + ab.height * 0.75}
	out_pt := [2]f32{ab.x + ab.width + 20, ab.y + ab.height * 0.5}

	// Immediate +1 on press down.
	sati.headless_push_input({kind = .Pointer_Down, position = up_pt, click_count = 1}, &ctx)
	ch1, ok1 := frame(&val, style, cfg, &ctx)
	testing.expect(t, ok1 && ch1 && val == 51)

	// Still held at +400ms: below 500ms repeat threshold, no repeat yet.
	ch2, ok2 := frame(&val, style, cfg, &ctx, 0.40)
	testing.expect(t, ok2 && !ch2 && val == 51)

	// At +510ms: initial 500ms repeat fires -> 52.
	ch3, ok3 := frame(&val, style, cfg, &ctx, 0.11)
	testing.expect(t, ok3 && ch3 && val == 52)

	// At +665ms (+155ms): first interval fires -> 53 (accelerated reduces next interval below 150ms).
	ch4, ok4 := frame(&val, style, cfg, &ctx, 0.155)
	testing.expect(t, ok4 && ch4 && val == 53)

	// Drag into the DOWN arrow half while still holding -> switches direction to -1.
	sati.headless_push_input({kind = .Pointer_Move, position = dn_pt}, &ctx)
	ch5, ok5 := frame(&val, style, cfg, &ctx, 0.155)
	testing.expect(t, ok5 && ch5 && val == 52)

	// Drag outside the arrows while still holding -> stops repeating.
	sati.headless_push_input({kind = .Pointer_Move, position = out_pt}, &ctx)
	ch6, ok6 := frame(&val, style, cfg, &ctx, 0.25)
	testing.expect(t, ok6 && !ch6 && val == 52)

	// Release.
	sati.headless_push_input({kind = .Pointer_Up, position = out_pt, click_count = 1}, &ctx)
	_, ok7 := frame(&val, style, cfg, &ctx, 0.01)
	testing.expect(t, ok7)

	// Ctrl+click Up steps by 10.
	sati.headless_push_input({kind = .Pointer_Down, position = up_pt, modifiers = {.Ctrl}, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = up_pt, modifiers = {.Ctrl}, click_count = 1}, &ctx)
	ch8, ok8 := frame(&val, style, cfg, &ctx, 0.05)
	testing.expect(t, ok8 && ch8 && val == 62)

	// No_Buttons omits the arrows element.
	no_btn_cfg := KDE_Spin_Config{button_symbols = .No_Buttons}
	_, ok9 := frame(&val, style, no_btn_cfg, &ctx, 0.05)
	testing.expect(t, ok9)
	_, has_arr := sati.previous_bounds(arr_id, &ctx)
	testing.expect(t, !has_arr)
}

@(test)
kde_spin_box_wheel_and_scroll_isolation :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 160, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 20
	scroll_y: f32 = 0

	frame :: proc(v: ^i32, sy: ^f32, style: KDE_Style, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := false
		if sati.scroll_pane({width = sati.fixed(300), height = sati.fixed(120)}, "pane", ctx) {
			sy^ = sati.get_scroll_info(sati.get_element_id({}, ctx), ctx).offset.y
			if sati.box({width = sati.grow(), height = sati.fixed(400), layout_direction = .TopToBottom, padding = {8, 8, 8, 8}}, "inner", ctx) {
				changed = kde_spin_box(v, 0, 100, style, "sp", ctx)
			}
		}
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&val, &scroll_y, style, &ctx)
	if !testing.expect(t, ok0) {return}

	vp_id := sati.child_id(sati.child_id("pane", "row", ctx = &ctx), "viewport", ctx = &ctx)
	inner_id := sati.child_id(vp_id, "inner", ctx = &ctx)
	sp_id := sati.child_id(inner_id, "sp", ctx = &ctx)
	edit_b, eb_ok := sati.previous_bounds(sati.child_id(sp_id, "edit", ctx = &ctx), &ctx)
	arr_b, ab_ok := sati.previous_bounds(sati.child_id(sp_id, "arrows", ctx = &ctx), &ctx)
	if !testing.expect(t, eb_ok && ab_ok) {return}

	edit_pt := [2]f32{edit_b.x + edit_b.width * 0.5, edit_b.y + edit_b.height * 0.5}
	arr_pt := [2]f32{arr_b.x + arr_b.width * 0.5, arr_b.y + arr_b.height * 0.5}

	// Wheel over edit field steps value and does NOT scroll parent scroll_pane.
	sati.headless_push_input({kind = .Pointer_Move, position = edit_pt}, &ctx)
	sati.headless_push_input({kind = .Wheel, position = edit_pt, wheel_delta = {0, 1}}, &ctx)
	ch1, ok1 := frame(&val, &scroll_y, style, &ctx)
	testing.expect(t, ok1 && ch1 && val == 21 && scroll_y == 0)

	// Ctrl+wheel over arrows steps by -10 and still does NOT scroll parent.
	sati.headless_push_input({kind = .Pointer_Move, position = arr_pt}, &ctx)
	sati.headless_push_input({kind = .Wheel, position = arr_pt, wheel_delta = {0, -1}, modifiers = {.Ctrl}}, &ctx)
	ch2, ok2 := frame(&val, &scroll_y, style, &ctx)
	testing.expect(t, ok2 && ch2 && val == 11 && scroll_y == 0)

	// Fractional wheel deltas accumulate in wheel_rem (0.4 + 0.4 + 0.4 = 1.2 -> +1 on 3rd).
	sati.headless_push_input({kind = .Wheel, position = edit_pt, wheel_delta = {0, 0.4}}, &ctx)
	ch3, _ := frame(&val, &scroll_y, style, &ctx)
	testing.expect(t, !ch3 && val == 11)

	sati.headless_push_input({kind = .Wheel, position = edit_pt, wheel_delta = {0, 0.4}}, &ctx)
	ch4, _ := frame(&val, &scroll_y, style, &ctx)
	testing.expect(t, !ch4 && val == 11)

	sati.headless_push_input({kind = .Wheel, position = edit_pt, wheel_delta = {0, 0.4}}, &ctx)
	ch5, _ := frame(&val, &scroll_y, style, &ctx)
	testing.expect(t, ch5 && val == 12 && scroll_y == 0)
}

@(test)
kde_spin_box_keyboard_wrapping_and_undo :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 10
	wrapping := false

	frame :: proc(v: ^i32, wrap: bool, style: KDE_Style, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_spin_box(v, 0, 10, style, "sp", ctx, wrapping = wrap)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&val, wrapping, style, &ctx)
	if !testing.expect(t, ok0) {return}

	edit_id := sati.child_id("sp", "edit", ctx = &ctx)
	sati.set_focus(edit_id, true, &ctx)
	_, _ = frame(&val, wrapping, style, &ctx)

	// At max without wrapping: Up stays clamped at 10.
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	ch1, _ := frame(&val, false, style, &ctx)
	testing.expect(t, !ch1 && val == 10)

	// With wrapping: Up from 10 wraps to 0; Down from 0 wraps back to 10.
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	ch2, _ := frame(&val, true, style, &ctx)
	testing.expect(t, ch2 && val == 0)

	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	ch3, _ := frame(&val, true, style, &ctx)
	testing.expect(t, ch3 && val == 10)

	// Page_Down / Ctrl+Down steps by -10 -> 0.
	sati.headless_push_input({kind = .Key_Down, key = .Page_Down}, &ctx)
	ch4, _ := frame(&val, false, style, &ctx)
	testing.expect(t, ch4 && val == 0)

	// Typing a digit pushes undo history; pressing Enter commits and clears undo stack.
	sati.headless_push_text("7", &ctx)
	_, _ = frame(&val, false, style, &ctx)
	testing.expect(t, val == 7)
	edit_el := sati.get_element_id(sati.child_id("sp", "edit", ctx = &ctx), &ctx)
	_, _, can_undo_1, _, _ := sati.get_text_edit_state(edit_el, &ctx)
	testing.expect(t, can_undo_1)

	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	_, _ = frame(&val, false, style, &ctx)
	_, _, can_undo_2, _, _ := sati.get_text_edit_state(edit_el, &ctx)
	testing.expect(t, !can_undo_2)
}

@(test)
kde_spin_box_validation_and_correction_modes :: proc(t: ^testing.T) {
	// Direct validator parity checks matching QSpinBox / QDoubleSpinBox validateAndInterpret.
	int_cfg := KDE_Spin_Config{minimum = 10, maximum = 100, decimals = 0}
	s1, v1 := kde_spin_validate("42", int_cfg)
	testing.expect(t, s1 == .Acceptable && v1 == 42)
	s2, _ := kde_spin_validate("abc", int_cfg)
	testing.expect(t, s2 == .Invalid)
	s3, _ := kde_spin_validate("101", int_cfg)
	testing.expect(t, s3 == .Invalid)
	s4, _ := kde_spin_validate("-", int_cfg)
	testing.expect(t, s4 == .Invalid) // min >= 0 disallows '-'
	s5, _ := kde_spin_validate("1", int_cfg)
	testing.expect(t, s5 == .Intermediate) // could become 10..19
	s6, _ := kde_spin_validate("", int_cfg)
	testing.expect(t, s6 == .Intermediate)

	neg_cfg := KDE_Spin_Config{minimum = -50, maximum = 50, decimals = 0}
	sn, _ := kde_spin_validate("-", neg_cfg)
	testing.expect(t, sn == .Intermediate)

	dbl_cfg := KDE_Spin_Config{minimum = -10, maximum = 10, decimals = 2}
	d1, dv1 := kde_spin_validate("1.25", dbl_cfg)
	testing.expect(t, d1 == .Acceptable && abs(dv1 - 1.25) < 1e-9)
	d2, _ := kde_spin_validate("1.234", dbl_cfg)
	testing.expect(t, d2 == .Invalid) // > decimals
	d3, _ := kde_spin_validate("-.", dbl_cfg)
	testing.expect(t, d3 == .Intermediate)

	// Interactive test for correctionMode & no_keyboard_tracking.
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 42
	cfg := KDE_Spin_Config{
		correction_mode      = .Correct_To_Previous_Value,
		no_keyboard_tracking = true,
	}

	frame :: proc(v: ^i32, style: KDE_Style, cfg: KDE_Spin_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_spin_box(v, 10, 100, style, "sp", ctx, config = cfg)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, _ = frame(&val, style, cfg, &ctx)
	edit_id := sati.child_id("sp", "edit", ctx = &ctx)
	sati.set_focus(edit_id, true, &ctx)
	_, _ = frame(&val, style, cfg, &ctx)

	// Select all and type "75" with no_keyboard_tracking = true -> value stays 42 until Enter.
	sati.headless_push_input({kind = .Key_Down, key = .A, modifiers = {.Ctrl}}, &ctx)
	sati.headless_push_text("75", &ctx)
	ch_defer, _ := frame(&val, style, cfg, &ctx)
	testing.expect(t, !ch_defer && val == 42)

	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	ch_commit, _ := frame(&val, style, cfg, &ctx)
	testing.expect(t, ch_commit && val == 75)

	// Type intermediate "1" (below min 10) and blur with Correct_To_Previous_Value -> stays 75.
	sati.headless_push_input({kind = .Key_Down, key = .A, modifiers = {.Ctrl}}, &ctx)
	sati.headless_push_text("1", &ctx)
	_, _ = frame(&val, style, cfg, &ctx)
	sati.clear_focus(&ctx)
	_, _ = frame(&val, style, cfg, &ctx)
	testing.expect(t, val == 75)

	// Repeat with Correct_To_Nearest_Value -> clamps to 10 on blur.
	cfg.correction_mode = .Correct_To_Nearest_Value
	sati.set_focus(edit_id, true, &ctx)
	_, _ = frame(&val, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .A, modifiers = {.Ctrl}}, &ctx)
	sati.headless_push_text("1", &ctx)
	_, _ = frame(&val, style, cfg, &ctx)
	sati.clear_focus(&ctx)
	ch_near, _ := frame(&val, style, cfg, &ctx)
	testing.expect(t, ch_near && val == 10)
}

@(test)
kde_spin_box_properties_and_double_formatting :: proc(t: ^testing.T) {
	// Prefix, suffix, specialValueText, group separator, hex base, double rounding, adaptive step.
	p_cfg := KDE_Spin_Config{minimum = 0, maximum = 10000, decimals = 0, prefix = "$", suffix = " kg", special_value_text = "Auto", show_group_separator = true}
	testing.expect_value(t, kde_spin_format_string(0, p_cfg), "Auto")
	testing.expect_value(t, kde_spin_format_string(1234, p_cfg), "$1,234 kg")

	hex_cfg := KDE_Spin_Config{minimum = 0, maximum = 255, decimals = 0, display_integer_base = 16}
	testing.expect_value(t, kde_spin_format_string(255, hex_cfg), "ff")
	hs, hv := kde_spin_validate("1a", hex_cfg)
	testing.expect(t, hs == .Acceptable && hv == 26)

	dbl_cfg := KDE_Spin_Config{minimum = 0, maximum = 100, decimals = 2}
	testing.expect_value(t, kde_spin_format_string(1.5, dbl_cfg), "1.50")
	testing.expect_value(t, kde_spin_format_string(kde_spin_round(0.1 + 0.2, 2), dbl_cfg), "0.30")

	// Adaptive decimal step (int & double).
	testing.expect_value(t, kde_spin_adaptive_step(50, 1, 0), f64(1))
	testing.expect_value(t, kde_spin_adaptive_step(100, 1, 0), f64(10))
	testing.expect_value(t, kde_spin_adaptive_step(100, -1, 0), f64(1))
	testing.expect(t, abs(kde_spin_adaptive_step(10.0, 1, 2) - 1.0) < 1e-9)
	testing.expect(t, abs(kde_spin_adaptive_step(10.0, -1, 2) - 0.1) < 1e-9)

	// Ctrl+A selects numeric body excluding prefix/suffix; read_only & disabled block stepping.
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 42
	ps_cfg := KDE_Spin_Config{prefix = "$", suffix = " USD"}

	frame :: proc(v: ^i32, style: KDE_Style, cfg: KDE_Spin_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_spin_box(v, 0, 100, style, "sp", ctx, config = cfg)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, _ = frame(&val, style, ps_cfg, &ctx)
	edit_id := sati.child_id("sp", "edit", ctx = &ctx)
	sati.set_focus(edit_id, true, &ctx)
	_, _ = frame(&val, style, ps_cfg, &ctx)

	// "$42 USD" -> body is bytes [1..3] ("42").
	sati.headless_push_input({kind = .Key_Down, key = .A, modifiers = {.Ctrl}}, &ctx)
	_, _ = frame(&val, style, ps_cfg, &ctx)
	sel := sati.get_text_selection(&ctx)
	testing.expect_value(t, sel.anchor, 1)
	testing.expect_value(t, sel.cursor, 3)

	// read_only blocks Up arrow stepping.
	ro_cfg := KDE_Spin_Config{read_only = true}
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	ch_ro, _ := frame(&val, style, ro_cfg, &ctx)
	testing.expect(t, !ch_ro && val == 42)
}

@(test)
kde_spin_box_context_menu :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 320, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 100 // At maximum so Step up is disabled, Step down is enabled.

	frame :: proc(v: ^i32, style: KDE_Style, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_spin_box(v, 0, 100, style, "sp", ctx)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&val, style, &ctx)
	if !testing.expect(t, ok0) {return}

	edit_id := sati.child_id("sp", "edit", ctx = &ctx)
	eb, eb_ok := sati.previous_bounds(edit_id, &ctx)
	if !testing.expect(t, eb_ok) {return}
	pt := [2]f32{eb.x + eb.width * 0.5, eb.y + eb.height * 0.5}

	// Right-click opens context menu.
	sati.headless_push_input({kind = .Pointer_Down, button = .Right, position = pt, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, button = .Right, position = pt, click_count = 1}, &ctx)
	_, ok1 := frame(&val, style, &ctx)
	testing.expect(t, ok1)

	// Render one frame so menu panel holds focus, then Up (selects last enabled item: "Step down"), then Enter.
	_, _ = frame(&val, style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	_, _ = frame(&val, style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	ch2, ok2 := frame(&val, style, &ctx)
	testing.expect(t, ok2 && ch2 && val == 99)
}

@(test)
kde_spin_box_locale_frame_alignment_and_special_value_typing :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	// Context-level locale (de_DE: ',' decimal, '.' group separator).
	sati.set_locale(sati.LOCALE_DE_DE, &ctx)
	testing.expect_value(t, sati.get_locale(&ctx).decimal_point, ",")
	testing.expect_value(t, sati.get_locale(&ctx).group_separator, ".")

	de_cfg := KDE_Spin_Config{minimum = 0, maximum = 10000, decimals = 2, show_group_separator = true}
	testing.expect_value(t, kde_spin_format_string(1234.5, de_cfg, &ctx), "1.234,50")
	ds1, dv1 := kde_spin_validate("1.234,50", de_cfg, &ctx)
	testing.expect(t, ds1 == .Acceptable && abs(dv1 - 1234.5) < 1e-9)
	ds2, dv2 := kde_spin_validate("12,5", de_cfg, &ctx)
	testing.expect(t, ds2 == .Acceptable && abs(dv2 - 12.5) < 1e-9)
	ds3, _ := kde_spin_validate(",", de_cfg, &ctx)
	testing.expect(t, ds3 == .Intermediate)

	// Per-widget locale override (fr_FR: NBSP group separator, ',' decimal).
	fr_cfg := KDE_Spin_Config{minimum = 0, maximum = 10000, decimals = 2, show_group_separator = true, locale = sati.LOCALE_FR_FR}
	testing.expect_value(t, kde_spin_format_string(1234.5, fr_cfg, &ctx), "1\u00a0234,50")

	// Typing a digit while special_value_text ("Auto") is displayed replaces it cleanly.
	sati.set_locale(sati.LOCALE_EN_US, &ctx)
	val: i32 = 0
	sv_cfg := KDE_Spin_Config{
		special_value_text = "Auto",
		no_frame           = true,
		alignment          = .Right,
	}

	frame :: proc(v: ^i32, style: KDE_Style, cfg: KDE_Spin_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_spin_box(v, 0, 100, style, "sp", ctx, config = cfg)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&val, style, sv_cfg, &ctx)
	if !testing.expect(t, ok0) {return}
	edit_id := sati.child_id("sp", "edit", ctx = &ctx)
	sati.set_focus(edit_id, true, &ctx)
	_, _ = frame(&val, style, sv_cfg, &ctx)

	// Cursor is at end of "Auto"; typing "5" must replace "Auto" with "5" instead of failing validation on "Auto5".
	sati.headless_push_text("5", &ctx)
	ch1, ok1 := frame(&val, style, sv_cfg, &ctx)
	testing.expect(t, ok1 && ch1 && val == 5)
}

@(test)
kde_combo_box_keyboard_typeahead_disabled_and_separators :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 320, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	items := [?]KDE_Combo_Item{
		{label = "Apple"},
		{separator = true},
		{label = "Apricot", disabled = true},
		{label = "Banana"},
		{label = "Blueberry"},
		{label = "Cherry"},
	}
	selected := 0

	frame :: proc(sel: ^int, items: []KDE_Combo_Item, style: KDE_Style, ctx: ^sati.Context, dt: f32 = 0) -> (bool, bool) {
		if dt > 0 {sati.advance_time(dt, ctx)}
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_combo_box(sel, nil, style, "cb", ctx, items_override = items)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&selected, items[:], style, &ctx)
	if !testing.expect(t, ok0) {return}

	cb_id := sati.get_element_id("cb", &ctx)
	sati.set_focus(cb_id, true, &ctx)
	_, _ = frame(&selected, items[:], style, &ctx)

	// Down skips separator (1) and disabled Apricot (2) -> lands on Banana (3).
	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	ch1, _ := frame(&selected, items[:], style, &ctx)
	testing.expect(t, ch1 && selected == 3)

	// End jumps to Cherry (5); Home jumps back to Apple (0).
	sati.headless_push_input({kind = .Key_Down, key = .End}, &ctx)
	ch2, _ := frame(&selected, items[:], style, &ctx)
	testing.expect(t, ch2 && selected == 5)

	sati.headless_push_input({kind = .Key_Down, key = .Home}, &ctx)
	ch3, _ := frame(&selected, items[:], style, &ctx)
	testing.expect(t, ch3 && selected == 0)

	// Type-ahead: "b" -> Banana (3); repeating "b" within 400ms cycles to Blueberry (4).
	sati.headless_push_text("b", &ctx)
	ch4, _ := frame(&selected, items[:], style, &ctx, 0.05)
	testing.expect(t, ch4 && selected == 3)

	sati.headless_push_text("b", &ctx)
	ch5, _ := frame(&selected, items[:], style, &ctx, 0.10)
	testing.expect(t, ch5 && selected == 4)

	// After 500ms timeout, typing "ch" jumps to Cherry (5).
	sati.headless_push_text("c", &ctx)
	_, _ = frame(&selected, items[:], style, &ctx, 0.50)
	testing.expect(t, selected == 5)

	// Space opens popup; Home -> Apple (0); Escape closes without changing selected (stays 5) and restores focus.
	sati.headless_push_input({kind = .Key_Down, key = .Space}, &ctx)
	_, _ = frame(&selected, items[:], style, &ctx)
	cs, _ := sati.element_state(KDE_Combo_State, cb_id, &ctx)
	testing.expect(t, cs != nil && cs.open)

	sati.headless_push_input({kind = .Key_Down, key = .Home}, &ctx)
	_, _ = frame(&selected, items[:], style, &ctx)
	cs, _ = sati.element_state(KDE_Combo_State, cb_id, &ctx)
	testing.expect(t, cs != nil && cs.highlighted == 0)

	sati.headless_push_input({kind = .Key_Down, key = .Escape}, &ctx)
	ch_esc, _ := frame(&selected, items[:], style, &ctx)
	cs, _ = sati.element_state(KDE_Combo_State, cb_id, &ctx)
	testing.expect(t, !ch_esc && cs != nil && !cs.open && selected == 5)

	// Next frame restores focus back to cb_id after popover scope ends.
	_, _ = frame(&selected, items[:], style, &ctx)
	testing.expect(t, sati.get_focus(&ctx) == cb_id)

	// F4 opens popup; Home -> Apple (0); Enter commits Apple (0).
	sati.headless_push_input({kind = .Key_Down, key = .F4}, &ctx)
	_, _ = frame(&selected, items[:], style, &ctx)
	cs, _ = sati.element_state(KDE_Combo_State, cb_id, &ctx)
	testing.expect(t, cs != nil && cs.open)

	sati.headless_push_input({kind = .Key_Down, key = .Home}, &ctx)
	_, _ = frame(&selected, items[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	ch_ent, _ := frame(&selected, items[:], style, &ctx)
	cs, _ = sati.element_state(KDE_Combo_State, cb_id, &ctx)
	testing.expect(t, ch_ent && cs != nil && !cs.open && selected == 0)
}

@(test)
kde_combo_box_mouse_press_drag_release_and_wheel_isolation :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 260, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	options := [?]string{"Personal", "Work", "Archive"}
	sel_ro := 0
	sel_ed := 0
	draft := make([dynamic]u8)
	defer delete(draft)
	append(&draft, "Personal")
	scroll_y: f32 = 0

	frame :: proc(sel_ro, sel_ed: ^int, draft: ^[dynamic]u8, opts: []string, sy: ^f32, style: KDE_Style, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := false
		if sati.scroll_pane({width = sati.fixed(320), height = sati.fixed(180)}, "pane", ctx) {
			sy^ = sati.get_scroll_info(sati.get_element_id({}, ctx), ctx).offset.y
			if sati.box({width = sati.grow(), height = sati.fixed(420), layout_direction = .TopToBottom, child_gap = 8, padding = {8, 8, 8, 8}}, "inner", ctx) {
				if kde_combo_box(sel_ro, opts, style, "cb_ro", ctx) {changed = true}
				if kde_editable_combo(draft, sel_ed, opts, style, "cb_ed", ctx).changed {changed = true}
			}
		}
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&sel_ro, &sel_ed, &draft, options[:], &scroll_y, style, &ctx)
	if !testing.expect(t, ok0) {return}

	vp_id := sati.child_id(sati.child_id("pane", "row", ctx = &ctx), "viewport", ctx = &ctx)
	inner_id := sati.child_id(vp_id, "inner", ctx = &ctx)
	ro_id := sati.child_id(inner_id, "cb_ro", ctx = &ctx)
	ed_id := sati.child_id(inner_id, "cb_ed", ctx = &ctx)
	ed_edit_id := sati.child_id(ed_id, "edit", ctx = &ctx)

	ro_b, ro_ok := sati.previous_bounds(ro_id, &ctx)
	ed_b, ed_ok := sati.previous_bounds(ed_edit_id, &ctx)
	if !testing.expect(t, ro_ok && ed_ok) {return}

	// Wheel down over non-editable combo steps to Work (1) without scrolling parent scroll_pane.
	ro_pt := [2]f32{ro_b.x + ro_b.width * 0.5, ro_b.y + ro_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Move, position = ro_pt}, &ctx)
	sati.headless_push_input({kind = .Wheel, position = ro_pt, wheel_delta = {0, -1}}, &ctx)
	ch1, _ := frame(&sel_ro, &sel_ed, &draft, options[:], &scroll_y, style, &ctx)
	testing.expect(t, ch1 && sel_ro == 1 && scroll_y == 0)

	// Wheel down over editable combo's TEXT FIELD steps to Work (1) without scrolling parent scroll_pane.
	ed_pt := [2]f32{ed_b.x + ed_b.width * 0.5, ed_b.y + ed_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Move, position = ed_pt}, &ctx)
	sati.headless_push_input({kind = .Wheel, position = ed_pt, wheel_delta = {0, -1}}, &ctx)
	ch2, _ := frame(&sel_ro, &sel_ed, &draft, options[:], &scroll_y, style, &ctx)
	testing.expect(t, ch2 && sel_ed == 1 && string(draft[:]) == "Work" && scroll_y == 0)

	// Press on non-editable combo opens popup; drag down onto "Archive" (row 2) and release selects Archive (2).
	sati.headless_push_input({kind = .Pointer_Down, position = ro_pt, click_count = 1}, &ctx)
	_, _ = frame(&sel_ro, &sel_ed, &draft, options[:], &scroll_y, style, &ctx)
	cs, _ := sati.element_state(KDE_Combo_State, ro_id, &ctx)
	testing.expect(t, cs != nil && cs.open)

	// Popup sits right below ro_b: row 2 ("Archive") is ~4 + 2*28 + 14 = 74px below ro_b bottom.
	row2_pt := [2]f32{ro_b.x + ro_b.width * 0.5, ro_b.y + ro_b.height + 74}
	sati.headless_push_input({kind = .Pointer_Move, position = row2_pt}, &ctx)
	_, _ = frame(&sel_ro, &sel_ed, &draft, options[:], &scroll_y, style, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = row2_pt, click_count = 1}, &ctx)
	ch3, _ := frame(&sel_ro, &sel_ed, &draft, options[:], &scroll_y, style, &ctx)
	cs, _ = sati.element_state(KDE_Combo_State, ro_id, &ctx)
	testing.expect(t, ch3 && cs != nil && !cs.open && sel_ro == 2)
}

@(test)
kde_editable_combo_resync_scroll_and_insert_policies :: proc(t: ^testing.T) {
	// Test kde_combo_apply_insert policies directly.
	list := make([dynamic]string)
	defer {
		for s in list {delete(s)}
		delete(list)
	}
	append(&list, strings.clone("Beta"), strings.clone("Delta"))
	sel := 0

	// Insert_At_Bottom (default)
	testing.expect(t, kde_combo_apply_insert(&list, &sel, "Epsilon", {}))
	testing.expect(t, len(list) == 3 && list[2] == "Epsilon" && sel == 2)

	// Duplicate rejected when duplicates_enabled == false -> selects existing index (0) without inserting.
	testing.expect(t, kde_combo_apply_insert(&list, &sel, "Beta", {}))
	testing.expect(t, len(list) == 3 && sel == 0)

	// Insert_At_Top
	testing.expect(t, kde_combo_apply_insert(&list, &sel, "Alpha", {insert_policy = .Insert_At_Top}))
	testing.expect(t, len(list) == 4 && list[0] == "Alpha" && sel == 0)

	// Insert_Alphabetically
	testing.expect(t, kde_combo_apply_insert(&list, &sel, "Charlie", {insert_policy = .Insert_Alphabetically}))
	testing.expect(t, len(list) == 5 && list[2] == "Charlie" && sel == 2)

	// No_Insert rejects
	testing.expect(t, !kde_combo_apply_insert(&list, &sel, "Zeta", {insert_policy = .No_Insert}))
	testing.expect(t, len(list) == 5)

	// max_count enforcement
	testing.expect(t, !kde_combo_apply_insert(&list, &sel, "Zeta", {max_count = 5}))
	testing.expect(t, len(list) == 5)

	// Re-selecting same item in editable combo resets edited draft text (qcombobox.cpp:1662-1665)
	// and popup with > max_visible_items opens cleanly with scroll_pane.
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 260, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	draft := make([dynamic]u8)
	defer delete(draft)
	append(&draft, "Custom Edited")
	ed_sel := 0
	cfg := KDE_Combo_Config{max_visible_items = 3}

	frame :: proc(draft: ^[dynamic]u8, sel: ^int, opts: []string, style: KDE_Style, cfg: KDE_Combo_Config, ctx: ^sati.Context) -> (sati.Text_Input_Result, bool) {
		if !sati.begin_frame(ctx) {return {}, false}
		res := kde_editable_combo(draft, sel, opts, style, "ed", ctx, config = cfg)
		ok := sati.end_frame(ctx)
		return res, ok
	}

	_, ok0 := frame(&draft, &ed_sel, list[:], style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	ed_id := sati.get_element_id("ed", &ctx)
	field_id := sati.child_id(ed_id, "edit", ctx = &ctx)
	sati.set_focus(field_id, true, &ctx)
	_, _ = frame(&draft, &ed_sel, list[:], style, cfg, &ctx)

	// F4 opens scrollable popup (5 items > max_visible_items 3); Enter re-selects index 0 ("Alpha") -> resets draft.
	sati.headless_push_input({kind = .Key_Down, key = .F4}, &ctx)
	_, _ = frame(&draft, &ed_sel, list[:], style, cfg, &ctx)
	cs, _ := sati.element_state(KDE_Combo_State, ed_id, &ctx)
	testing.expect(t, cs != nil && cs.open)

	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	res, _ := frame(&draft, &ed_sel, list[:], style, cfg, &ctx)
	testing.expect(t, res.changed && !cs.open && ed_sel == 0 && string(draft[:]) == "Alpha")
}

@(test)
kde_editable_combo_completer_and_icons :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 260, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	options := [?]string{"Personal", "Projects", "Work"}
	draft := make([dynamic]u8)
	defer delete(draft)
	sel := 0
	cfg := KDE_Combo_Config{completion_mode = .Inline_Completion}

	frame :: proc(draft: ^[dynamic]u8, sel: ^int, opts: []string, style: KDE_Style, cfg: KDE_Combo_Config, ctx: ^sati.Context) -> (sati.Text_Input_Result, bool) {
		if !sati.begin_frame(ctx) {return {}, false}
		res := kde_editable_combo(draft, sel, opts, style, "ed", ctx, config = cfg)
		ok := sati.end_frame(ctx)
		return res, ok
	}

	_, ok0 := frame(&draft, &sel, options[:], style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	ed_id := sati.get_element_id("ed", &ctx)
	field_id := sati.child_id(ed_id, "edit", ctx = &ctx)
	sati.set_focus(field_id, true, &ctx)
	_, _ = frame(&draft, &sel, options[:], style, cfg, &ctx)

	// Inline_Completion: typing "pe" auto-completes to "Personal" with suffix [2..8] selected.
	sati.headless_push_text("pe", &ctx)
	_, _ = frame(&draft, &sel, options[:], style, cfg, &ctx)
	testing.expect_value(t, string(draft[:]), "Personal")
	sel2 := sati.get_text_selection(&ctx)
	testing.expect_value(t, sel2.anchor, 2)
	testing.expect_value(t, sel2.cursor, 8)

	// Popup_Completion: typing "p" opens filtered popup ["Personal", "Projects"]; Down + Enter picks "Projects" (1).
	clear(&draft)
	cfg.completion_mode = .Popup_Completion
	_, _ = frame(&draft, &sel, options[:], style, cfg, &ctx)
	sati.headless_push_text("p", &ctx)
	_, _ = frame(&draft, &sel, options[:], style, cfg, &ctx)
	cs, _ := sati.element_state(KDE_Combo_State, ed_id, &ctx)
	testing.expect(t, cs != nil && cs.completer_open)

	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	_, _ = frame(&draft, &sel, options[:], style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	res, _ := frame(&draft, &sel, options[:], style, cfg, &ctx)
	testing.expect(t, res.changed && sel == 1 && string(draft[:]) == "Projects")
}

@(test)
kde_time_edit_sections_locale_wrapping_and_wheel :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 200, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	tm := KDE_Time{hour = 9, minute = 30}
	cfg := KDE_Date_Time_Config{wrapping = true}
	scroll_y: f32 = 0

	frame :: proc(v: ^KDE_Time, sy: ^f32, style: KDE_Style, cfg: KDE_Date_Time_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := false
		if sati.scroll_pane({width = sati.fixed(320), height = sati.fixed(120)}, "pane", ctx) {
			sy^ = sati.get_scroll_info(sati.get_element_id({}, ctx), ctx).offset.y
			if sati.box({width = sati.grow(), height = sati.fixed(360), layout_direction = .TopToBottom, padding = {8, 8, 8, 8}}, "inner", ctx) {
				changed = kde_time_edit(v, style, "tm", ctx, cfg)
			}
		}
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&tm, &scroll_y, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	vp_id := sati.child_id(sati.child_id("pane", "row", ctx = &ctx), "viewport", ctx = &ctx)
	tm_id := sati.child_id(sati.child_id(vp_id, "inner", ctx = &ctx), "tm", ctx = &ctx)
	sati.set_focus(tm_id, true, &ctx)
	_, _ = frame(&tm, &scroll_y, style, cfg, &ctx)

	// Tab advances Hour (0) -> Minute (1) -> AM/PM (2); 'P' switches to PM (21:30).
	sati.headless_push_input({kind = .Key_Down, key = .Tab}, &ctx)
	_, _ = frame(&tm, &scroll_y, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Tab}, &ctx)
	_, _ = frame(&tm, &scroll_y, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .P}, &ctx)
	ch_pm, _ := frame(&tm, &scroll_y, style, cfg, &ctx)
	testing.expect(t, ch_pm && tm.hour == 21 && tm.minute == 30)

	// Shift+Tab moves back to Minute (1); Shift+Tab again back to Hour (0).
	sati.headless_push_input({kind = .Key_Down, key = .Tab, modifiers = {.Shift}}, &ctx)
	_, _ = frame(&tm, &scroll_y, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Tab, modifiers = {.Shift}}, &ctx)
	_, _ = frame(&tm, &scroll_y, style, cfg, &ctx)

	// Wrapping hour: 21 + 3 -> 0 (via 3 Up steps, or wheel over section).
	tm.hour = 23
	_, _ = frame(&tm, &scroll_y, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	ch_wrap, _ := frame(&tm, &scroll_y, style, cfg, &ctx)
	testing.expect(t, ch_wrap && tm.hour == 0)

	// Wheel over time edit steps hour and does NOT scroll parent scroll_pane.
	tm_b, tb_ok := sati.previous_bounds(tm_id, &ctx)
	if !testing.expect(t, tb_ok) {return}
	pt := [2]f32{tm_b.x + 14, tm_b.y + tm_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Move, position = pt}, &ctx)
	sati.headless_push_input({kind = .Wheel, position = pt, wheel_delta = {0, 1}}, &ctx)
	ch_whl, _ := frame(&tm, &scroll_y, style, cfg, &ctx)
	testing.expect(t, ch_whl && tm.hour == 1 && scroll_y == 0)

	// 24h German locale formatting, seconds/msec custom format, & min/max clamping.
	testing.expect_value(t, kde_time_text({hour = 18, minute = 5}, sati.LOCALE_DE_DE), "18:05")
	testing.expect_value(t, kde_time_text({14, 7, 9, 42}, sati.LOCALE_EN_US, "HH:mm:ss.zzz"), "14:07:09.042")
	testing.expect_value(t, kde_date_text({2026, 12, 19}, sati.LOCALE_EN_US, "ddd MMM d yyyy"), "Sat Dec 19 2026")
	cfg_clamped := KDE_Date_Time_Config{
		locale       = sati.LOCALE_DE_DE,
		min_time     = {hour = 8, minute = 0},
		max_time     = {hour = 17, minute = 0},
		has_min_time = true,
		has_max_time = true,
	}
	tm = {hour = 20, minute = 0}
	_, _ = frame(&tm, &scroll_y, style, cfg_clamped, &ctx)
	testing.expect(t, tm.hour == 17 && tm.minute == 0)
}

@(test)
kde_date_edit_sections_locale_popup_and_spin_arrows :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(420, 360, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	testing.expect_value(t, kde_date_text({2026, 12, 19}, sati.LOCALE_EN_US), "12/19/26")
	testing.expect_value(t, kde_date_text({2026, 12, 19}, sati.LOCALE_DE_DE), "19.12.26")
	testing.expect_value(t, kde_date_text({2026, 12, 19}, sati.LOCALE_C), "2026-12-19")

	d := KDE_Date{2026, 12, 19}
	popup: KDE_Date_Popup
	defer kde_date_popup_destroy(&popup)
	cfg := KDE_Date_Time_Config{wrapping = true}

	frame :: proc(v: ^KDE_Date, pop: ^KDE_Date_Popup, style: KDE_Style, cfg: KDE_Date_Time_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		changed := kde_date_edit(v, pop, style, "dt", ctx, cfg)
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&d, &popup, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	dt_id := sati.get_element_id("dt", &ctx)
	sati.set_focus(dt_id, true, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)

	// Month 12 + Up with wrapping -> Month 1 (2026-01-19).
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	ch1, _ := frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, ch1 && d == KDE_Date{2026, 1, 19})

	// Alt+Down opens calendar popup; Right moves +1 day (2026-01-20); Escape cancels back to 2026-01-19.
	sati.headless_push_input({kind = .Key_Down, key = .Down, modifiers = {.Alt}}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, popup.open)

	// One frame for calendar-keyboard to claim focus, then Right -> 2026-01-20.
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Right}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, d == KDE_Date{2026, 1, 20})

	sati.headless_push_input({kind = .Key_Down, key = .Escape}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, !popup.open && d == KDE_Date{2026, 1, 19})

	// Next frame restores focus to dt_id; F4 opens calendar popup; Right + Enter commits 2026-01-20.
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, sati.get_focus(&ctx) == dt_id)

	sati.headless_push_input({kind = .Key_Down, key = .F4}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, popup.open)
	_, _ = frame(&d, &popup, style, cfg, &ctx)

	sati.headless_push_input({kind = .Key_Down, key = .Right}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, !popup.open && d == KDE_Date{2026, 1, 20})

	// no_calendar_popup = true renders spin arrows instead of calendar dropdown.
	spin_cfg := KDE_Date_Time_Config{no_calendar_popup = true, locale = sati.LOCALE_DE_DE}
	_, _ = frame(&d, &popup, style, spin_cfg, &ctx)
	_, has_arrows := sati.previous_bounds(sati.child_id(dt_id, "arrows", ctx = &ctx), &ctx)
	testing.expect(t, has_arrows)
}

@(test)
kde_calendar_widget_iso_weeks_locale_bounds_and_year_escape :: proc(t: ^testing.T) {
	// ISO week number verification (QDate::weekNumber parity).
	testing.expect_value(t, kde_iso_week_number({2026, 1, 1}), 1)
	testing.expect_value(t, kde_iso_week_number({2026, 12, 19}), 51)
	testing.expect_value(t, kde_iso_week_number({2020, 12, 31}), 53)

	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(400, 320, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	d := KDE_Date{2026, 6, 15}
	popup: KDE_Date_Popup
	defer kde_date_popup_destroy(&popup)
	cfg := KDE_Calendar_Config{
		min_date     = {2026, 6, 10},
		max_date     = {2026, 6, 20},
		locale       = sati.LOCALE_DE_DE,
		grid_visible = true,
	}

	frame :: proc(v: ^KDE_Date, pop: ^KDE_Date_Popup, style: KDE_Style, cfg: KDE_Calendar_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		chosen := kde_calendar_widget(v, pop, style, "cal", ctx, cfg)
		ok := sati.end_frame(ctx)
		return chosen, ok
	}

	_, ok0 := frame(&d, &popup, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}
	_, _ = frame(&d, &popup, style, cfg, &ctx)

	// Down (+7 days -> June 22) must clamp to max_date (June 20).
	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, d == KDE_Date{2026, 6, 20})

	// Home (June 1) must clamp to min_date (June 10).
	sati.headless_push_input({kind = .Key_Down, key = .Home}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, d == KDE_Date{2026, 6, 10})

	// Escape while in .Year header cancels year editing back to .Calendar.
	popup.header = .Year
	sati.headless_push_input({kind = .Key_Down, key = .Escape}, &ctx)
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, popup.header == .Calendar)

	// Enter activates/chooses current date.
	_, _ = frame(&d, &popup, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	chosen, _ := frame(&d, &popup, style, cfg, &ctx)
	testing.expect(t, chosen)
}

@(test)
kde_slider_page_repeat_stop_tracking_vertical_ticks_and_wheel :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	val: i32 = 0
	cfg := KDE_Slider_Config{tick_position = .Ticks_Both_Sides}

	frame :: proc(v: ^i32, style: KDE_Style, cfg: KDE_Slider_Config, ctx: ^sati.Context, dt: f32 = 0) -> (bool, bool) {
		if dt > 0 {sati.advance_time(dt, ctx)}
		if !sati.begin_frame(ctx) {return false, false}
		changed := false
		if sati.box({width = sati.fixed(220), height = sati.fixed(120), layout_direction = .TopToBottom}, "wrap", ctx) {
			changed = kde_slider(v, 0, 100, style, page_step = 10, id = "sl", ctx = ctx, config = cfg)
		}
		ok := sati.end_frame(ctx)
		return changed, ok
	}

	_, ok0 := frame(&val, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	sl_id := sati.child_id("wrap", "sl", ctx = &ctx)
	sb, sb_ok := sati.previous_bounds(sl_id, &ctx)
	if !testing.expect(t, sb_ok) {return}

	// Travel = 220 - 20 = 200. Click on track at value 30 (thumb center = sb.x + 10 + 60 = sb.x + 70):
	// must jump immediately to 30 and begin dragging on pointer move!
	groove_30 := [2]f32{sb.x + 70, sb.y + sb.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = groove_30, click_count = 1}, &ctx)
	ch1, _ := frame(&val, style, cfg, &ctx)
	testing.expect(t, ch1 && val == 30)

	// Continue dragging from 30 -> 60 (x = sb.x + 10 + 120 = sb.x + 130) without releasing.
	groove_60 := [2]f32{sb.x + 130, sb.y + sb.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Move, position = groove_60}, &ctx)
	ch2, _ := frame(&val, style, cfg, &ctx, 0.016)
	testing.expect(t, ch2 && val == 60)
	sati.headless_push_input({kind = .Pointer_Up, position = groove_60, click_count = 1}, &ctx)
	_, _ = frame(&val, style, cfg, &ctx, 0.01)

	// Middle-click jumps directly to ~75 (x = sb.x + 9 + 150 = sb.x + 159).
	mid_75 := [2]f32{sb.x + 159, sb.y + sb.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, button = .Middle, position = mid_75, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, button = .Middle, position = mid_75, click_count = 1}, &ctx)
	ch_mid, _ := frame(&val, style, cfg, &ctx)
	testing.expect(t, ch_mid && val == 75)

	// no_tracking = true: dragging thumb from 75 to 25 does NOT update val until release.
	nt_cfg := KDE_Slider_Config{no_tracking = true}
	_, _ = frame(&val, style, nt_cfg, &ctx)
	sb, _ = sati.previous_bounds(sl_id, &ctx)
	thumb_75 := [2]f32{sb.x + 10 + 150, sb.y + sb.height * 0.5}
	drag_25  := [2]f32{sb.x + 10 + 50, sb.y + sb.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = thumb_75, click_count = 1}, &ctx)
	_, _ = frame(&val, style, nt_cfg, &ctx)
	sati.headless_push_input({kind = .Pointer_Move, position = drag_25}, &ctx)
	ch_drag, _ := frame(&val, style, nt_cfg, &ctx)
	testing.expect(t, !ch_drag && val == 75) // Still 75 while dragging!
	sati.headless_push_input({kind = .Pointer_Up, position = drag_25, click_count = 1}, &ctx)
	ch_rel, _ := frame(&val, style, nt_cfg, &ctx)
	testing.expect(t, ch_rel && val == 25) // Committed on release!

	// inverted_controls = true reverses Right/Left keys & wheel.
	inv_cfg := KDE_Slider_Config{inverted_controls = true}
	sati.set_focus(sl_id, true, &ctx)
	_, _ = frame(&val, style, inv_cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Right}, &ctx)
	ch_inv, _ := frame(&val, style, inv_cfg, &ctx)
	testing.expect(t, ch_inv && val == 24)

	// Vertical orientation renders cleanly without errors.
	vert_cfg := KDE_Slider_Config{orientation = .Vertical, tick_position = .Ticks_Below}
	_, ok_v := frame(&val, style, vert_cfg, &ctx)
	testing.expect(t, ok_v)
}

@(test)
kde_dial_wrapping_tracking_and_progress_formats :: proc(t: ^testing.T) {
	// QProgressBar::text() formatting checks.
	testing.expect_value(t, kde_progress_format_text(0.429, 0, 0, 0, false, ""), "42%")
	testing.expect_value(t, kde_progress_format_text(0.25, 50, 0, 200, true, "%v / %m (%p%)"), "50 / 200 (25%)")

	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 220, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	dial_val: i32 = 100
	dcfg := KDE_Dial_Config{}

	frame :: proc(v: ^i32, style: KDE_Style, dcfg: KDE_Dial_Config, ctx: ^sati.Context) -> (bool, bool) {
		if !sati.begin_frame(ctx) {return false, false}
		ch := kde_dial(v, 0, 100, style, "dl", ctx, wrapping = true, config = dcfg)
		kde_progress(50, style, "pb_h", ctx, config = {has_range = true, minimum = 0, maximum = 200, format = "%v/%m", inverted_appearance = true})
		kde_progress(0, style, "pb_busy", ctx, config = {has_range = true, minimum = 0, maximum = 0})
		kde_progress(0.5, style, "pb_v", ctx, config = {orientation = .Vertical})
		ok := sati.end_frame(ctx)
		return ch, ok
	}

	_, ok0 := frame(&dial_val, style, dcfg, &ctx)
	if !testing.expect(t, ok0) {return}

	dl_id := sati.get_element_id("dl", &ctx)
	sati.set_focus(dl_id, true, &ctx)
	_, _ = frame(&dial_val, style, dcfg, &ctx)

	// Qt QDial wrapping: Up from 100 -> 1; Down from 1 -> 0; Down from 0 -> 99.
	sati.headless_push_input({kind = .Key_Down, key = .Up}, &ctx)
	ch1, _ := frame(&dial_val, style, dcfg, &ctx)
	testing.expect(t, ch1 && dial_val == 1)

	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	ch2, _ := frame(&dial_val, style, dcfg, &ctx)
	testing.expect(t, ch2 && dial_val == 0)

	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	ch3, _ := frame(&dial_val, style, dcfg, &ctx)
	testing.expect(t, ch3 && dial_val == 99)

	// no_tracking = true defers commit until release.
	dcfg.no_tracking = true
	db, db_ok := sati.previous_bounds(dl_id, &ctx)
	if !testing.expect(t, db_ok) {return}
	top_pt := [2]f32{db.x + db.width * 0.5, db.y + 10}
	sati.headless_push_input({kind = .Pointer_Down, position = top_pt, click_count = 1}, &ctx)
	ch_d, _ := frame(&dial_val, style, dcfg, &ctx)
	testing.expect(t, !ch_d && dial_val == 99)
	sati.headless_push_input({kind = .Pointer_Up, position = top_pt, click_count = 1}, &ctx)
	ch_r, _ := frame(&dial_val, style, dcfg, &ctx)
	testing.expect(t, ch_r && dial_val != 99)
}

@(test)
kde_shortcut_max_length_backspace_clear_and_readonly :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(320, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	rec: KDE_Shortcut_Recorder
	cfg := KDE_Shortcut_Config{max_sequence_length = 2, clear_button_enabled = true}

	frame :: proc(r: ^KDE_Shortcut_Recorder, style: KDE_Style, cfg: KDE_Shortcut_Config, ctx: ^sati.Context, dt: f32 = 0) -> (ch, pend, ok: bool) {
		if dt > 0 {sati.advance_time(dt, ctx)}
		if !sati.begin_frame(ctx) {return}
		ch, pend = kde_shortcut(r, style, "sc", ctx, cfg)
		ok = sati.end_frame(ctx)
		return
	}

	_, _, ok0 := frame(&rec, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	sc_id := sati.get_element_id("sc", &ctx)
	sati.set_focus(sc_id, true, &ctx)
	_, _, _ = frame(&rec, style, cfg, &ctx) // arms recorder

	// Record chord 1: Ctrl+K (pending = true until 1s or 2nd chord).
	sati.headless_push_input({kind = .Key_Down, key = .K, modifiers = {.Ctrl}}, &ctx)
	sati.headless_push_input({kind = .Key_Up, key = .K, modifiers = {.Ctrl}}, &ctx)
	ch1, pend1, _ := frame(&rec, style, cfg, &ctx, 0.05)
	testing.expect(t, ch1 && pend1 && rec.value.count == 1)

	// Record chord 2: Ctrl+C -> hits max_sequence_length = 2 -> finishes immediately (!pending).
	sati.headless_push_input({kind = .Key_Down, key = .C, modifiers = {.Ctrl}}, &ctx)
	sati.headless_push_input({kind = .Key_Up, key = .C, modifiers = {.Ctrl}}, &ctx)
	ch2, pend2, _ := frame(&rec, style, cfg, &ctx, 0.05)
	testing.expect(t, ch2 && !pend2 && rec.value.count == 2)
	testing.expect_value(t, kde_shortcut_text(rec.value), "Ctrl+K, Ctrl+C")

	// Backspace when idle clears the recorded sequence.
	sati.headless_push_input({kind = .Key_Down, key = .Backspace}, &ctx)
	ch_bs, _, _ := frame(&rec, style, cfg, &ctx, 0.05)
	testing.expect(t, ch_bs && rec.value.count == 0)

	// Re-record Ctrl+A, then click the clear button.
	sati.headless_push_input({kind = .Key_Down, key = .A, modifiers = {.Ctrl}}, &ctx)
	sati.headless_push_input({kind = .Key_Up, key = .A, modifiers = {.Ctrl}}, &ctx)
	_, _, _ = frame(&rec, style, cfg, &ctx, 0.05)
	_, _, _ = frame(&rec, style, cfg, &ctx, 1.10) // finish 1s delay
	testing.expect(t, rec.value.count == 1)

	clr_b, clr_ok := sati.previous_bounds(sati.child_id(sc_id, "clear", ctx = &ctx), &ctx)
	if !testing.expect(t, clr_ok) {return}
	cpt := [2]f32{clr_b.x + clr_b.width * 0.5, clr_b.y + clr_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = cpt, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = cpt, click_count = 1}, &ctx)
	ch_clr, _, _ := frame(&rec, style, cfg, &ctx, 0.05)
	testing.expect(t, ch_clr && rec.value.count == 0)

	// read_only blocks recording.
	ro_cfg := KDE_Shortcut_Config{read_only = true}
	sati.headless_push_input({kind = .Key_Down, key = .Z, modifiers = {.Ctrl}}, &ctx)
	ch_ro, _, _ := frame(&rec, style, ro_cfg, &ctx, 0.05)
	testing.expect(t, !ch_ro && rec.value.count == 0)
}

@(test)
kde_tabs_closable_ctrl_tab_home_end_and_drag :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 120, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	tabs := [3]KDE_Tab{
		{key = 1, label = "One", width = 100},
		{key = 2, label = "Two", width = 100, disabled = true},
		{key = 3, label = "Three", width = 100},
	}
	selected: u64 = 1
	cfg := KDE_Tab_Config{movable = true, closable = true, drag_distance = 10, handle_ctrl_tab = true}

	frame :: proc(tabs: []KDE_Tab, sel: ^u64, style: KDE_Style, cfg: KDE_Tab_Config, ctx: ^sati.Context) -> (ch, mv: bool, closed: u64, ok: bool) {
		if !sati.begin_frame(ctx) {return}
		ch, mv, closed = kde_tabs(tabs, sel, style, cfg, "tb", ctx)
		ok = sati.end_frame(ctx)
		return
	}

	_, _, _, ok0 := frame(tabs[:], &selected, style, cfg, &ctx)
	if !testing.expect(t, ok0) {return}

	// Ctrl+Tab wraps across enabled tabs (1 -> skips disabled 2 -> 3 -> wraps to 1).
	sati.headless_push_input({kind = .Key_Down, key = .Tab, modifiers = {.Ctrl}}, &ctx)
	ch1, _, _, _ := frame(tabs[:], &selected, style, cfg, &ctx)
	testing.expect(t, ch1 && selected == 3)

	sati.headless_push_input({kind = .Key_Down, key = .Tab, modifiers = {.Ctrl, .Shift}}, &ctx)
	ch2, _, _, _ := frame(tabs[:], &selected, style, cfg, &ctx)
	testing.expect(t, ch2 && selected == 1)

	// Home / End on focused tab bar.
	tb_id := sati.get_element_id("tb", &ctx)
	sati.set_focus(tb_id, true, &ctx)
	_, _, _, _ = frame(tabs[:], &selected, style, cfg, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .End}, &ctx)
	ch3, _, _, _ := frame(tabs[:], &selected, style, cfg, &ctx)
	testing.expect(t, ch3 && selected == 3)

	sati.headless_push_input({kind = .Key_Down, key = .Home}, &ctx)
	ch4, _, _, _ := frame(tabs[:], &selected, style, cfg, &ctx)
	testing.expect(t, ch4 && selected == 1)

	// Clicking tab 3's close button returns closed_key == 3 without changing selected.
	tb_b, tb_ok := sati.previous_bounds(tb_id, &ctx)
	if !testing.expect(t, tb_ok) {return}
	close3_pt := [2]f32{tb_b.x + 288, tb_b.y + 15}
	sati.headless_push_input({kind = .Pointer_Down, position = close3_pt, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = close3_pt, click_count = 1}, &ctx)
	ch_c, _, closed_k, _ := frame(tabs[:], &selected, style, cfg, &ctx)
	testing.expect(t, !ch_c && closed_k == 3 && selected == 1)
}

@(test)
kde_splitter_and_toolbox_interactions :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 220, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	split_w: f32 = 120
	tb_idx := 0
	tb_items := [3]KDE_Toolbox_Item{
		{title = "General"},
		{title = "Disabled", disabled = true},
		{title = "Advanced"},
	}

	frame :: proc(sw: ^f32, ti: ^int, items: []KDE_Toolbox_Item, style: KDE_Style, ctx: ^sati.Context) -> (sp_ch, tb_ch, ok: bool) {
		if !sati.begin_frame(ctx) {return}
		if sati.box({width = sati.grow(), height = sati.fixed(80), layout_direction = .LeftToRight}, "row", ctx) {
			if sati.box({width = sati.fixed(sw^), height = sati.grow()}, "left", ctx) {}
			sp_ch = kde_splitter(sw, .Horizontal, 60, 260, style, {thickness = 6, resize_target = "left"}, "sp", ctx)
			if sati.box({width = sati.grow(), height = sati.grow()}, "right", ctx) {}
		}
		for _, i in items {
			if kde_toolbox_header(items, ti, i, style, sati.id("tb", u64(i)), ctx) {tb_ch = true}
		}
		ok = sati.end_frame(ctx)
		return
	}

	_, _, ok0 := frame(&split_w, &tb_idx, tb_items[:], style, &ctx)
	if !testing.expect(t, ok0) {return}

	// Drag splitter right by 40px -> split_w becomes 160.
	sp_id := sati.child_id("row", "sp", ctx = &ctx)
	sp_b, sp_ok := sati.previous_bounds(sp_id, &ctx)
	if !testing.expect(t, sp_ok) {return}
	p0 := [2]f32{sp_b.x + sp_b.width * 0.5, sp_b.y + sp_b.height * 0.5}
	p1 := [2]f32{p0.x + 40, p0.y}
	sati.headless_push_input({kind = .Pointer_Down, position = p0, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Move, position = p1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = p1, click_count = 1}, &ctx)
	sp_ch, _, _ := frame(&split_w, &tb_idx, tb_items[:], style, &ctx)
	testing.expect(t, sp_ch && abs(split_w - 160) < 1)

	// Toolbox keyboard Down skips disabled item (1) and lands on Advanced (2).
	tb0_id := sati.get_element_id(sati.id("tb", u64(0)), &ctx)
	sati.set_focus(tb0_id, true, &ctx)
	_, _, _ = frame(&split_w, &tb_idx, tb_items[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	_, tb_ch, _ := frame(&split_w, &tb_idx, tb_items[:], style, &ctx)
	testing.expect(t, tb_ch && tb_idx == 2)
}

@(test)
kde_kf6_rating_password_message_collapsible_and_date_combo :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(420, 360, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	rating := 4
	pw := make([dynamic]u8)
	defer delete(pw)
	append(&pw, "secret")
	msg_vis := true
	expanded := false
	d := KDE_Date{2026, 5, 10}
	d_draft := make([dynamic]u8)
	defer delete(d_draft)
	d_pop: KDE_Date_Popup
	defer kde_date_popup_destroy(&d_pop)
	actions := [?]string{"Save", "Discard"}

	frame :: proc(rating: ^int, pw: ^[dynamic]u8, msg_vis, expanded: ^bool, d: ^KDE_Date, d_draft: ^[dynamic]u8,
	              d_pop: ^KDE_Date_Popup, actions: []string, style: KDE_Style, ctx: ^sati.Context) -> (act_idx: int, ok: bool) {
		if !sati.begin_frame(ctx) {return -1, false}
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom, child_gap = 6, padding = {6, 6, 6, 6}}, "root", ctx) {
			kde_title_widget("KF6 Demo", style, "Subtitle", id = "title", ctx = ctx)
			kde_rating(rating, 5, 20, {}, "rat", ctx, {half_steps = true})
			kde_password_field(pw, style, "pw", ctx, reveal_mode = .Only_New)
			act_idx = kde_message_widget(msg_vis, "Unsaved changes", .Warning, style, id = "msg", ctx = ctx, actions = actions)
			if kde_collapsible_group_box_open("&Details", expanded, style, "col", ctx) {
				kde_text("Body", style, ctx)
				kde_collapsible_group_box_close(ctx)
			}
			kde_date_combo(d, d_draft, d_pop, style, "dc", ctx)
		}
		ok = sati.end_frame(ctx)
		return
	}

	_, ok0 := frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	if !testing.expect(t, ok0) {return}

	root_id := sati.get_element_id("root", &ctx)
	// KRatingWidget half-steps keyboard: End -> 10, Left -> 9.
	rat_id := sati.child_id(root_id, "rat", ctx = &ctx)
	sati.set_focus(rat_id, true, &ctx)
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .End}, &ctx)
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	testing.expect_value(t, rating, 10)
	sati.headless_push_input({kind = .Key_Down, key = .Left}, &ctx)
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	testing.expect_value(t, rating, 9)

	// KPasswordLineEdit .Only_On_New hides reveal toggle when pre-populated; shows after clearing + retyping.
	pw_id := sati.child_id(root_id, "pw", ctx = &ctx)
	_, has_rev1 := sati.previous_bounds(sati.child_id(pw_id, "reveal", ctx = &ctx), &ctx)
	testing.expect(t, !has_rev1)
	clear(&pw)
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	append(&pw, "newpw")
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	_, has_rev2 := sati.previous_bounds(sati.child_id(pw_id, "reveal", ctx = &ctx), &ctx)
	testing.expect(t, has_rev2)

	// KMessageWidget action button click returns index 0 ("Save").
	msg_id := sati.child_id(root_id, "msg", ctx = &ctx)
	act0_b, act0_ok := sati.previous_bounds(sati.child_id(msg_id, "msg-act", 0, &ctx), &ctx)
	if !testing.expect(t, act0_ok) {return}
	apt := [2]f32{act0_b.x + act0_b.width * 0.5, act0_b.y + act0_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = apt, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = apt, click_count = 1}, &ctx)
	act_idx, _ := frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	testing.expect_value(t, act_idx, 0)

	// KCollapsibleGroupBox Alt+D mnemonic toggles expanded -> true.
	sati.headless_push_input({kind = .Key_Down, key = .D, modifiers = {.Alt}}, &ctx)
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	testing.expect(t, expanded)

	// KDateComboBox wheel steps day +1 (May 10 -> May 11).
	dc_edit_id := sati.child_id(sati.child_id(root_id, "dc", ctx = &ctx), "edit", ctx = &ctx)
	dc_b, dc_ok := sati.previous_bounds(dc_edit_id, &ctx)
	if !testing.expect(t, dc_ok) {return}
	dpt := [2]f32{dc_b.x + dc_b.width * 0.5, dc_b.y + dc_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Move, position = dpt}, &ctx)
	sati.headless_push_input({kind = .Wheel, position = dpt, wheel_delta = {0, 1}}, &ctx)
	_, _ = frame(&rating, &pw, &msg_vis, &expanded, &d, &d_draft, &d_pop, actions[:], style, &ctx)
	testing.expect(t, d == KDE_Date{2026, 5, 11})
}

@(test)
kde_views_list_tree_and_table_interactions :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(360, 260, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	labels := [?]string{"Alpha", "Beta", "Gamma"}
	sel := 0
	tree_exp := false
	sort_col := 0
	sort_desc := false
	tbl_sel := -1

	frame :: proc(sel: ^int, labels: []string, tree_exp: ^bool, sort_col: ^int, sort_desc: ^bool, tbl_sel: ^int,
	              style: KDE_Style, ctx: ^sati.Context, dt: f32 = 0) -> (nav_ch, nav_act, tree_tog, ok: bool) {
		if dt > 0 {sati.advance_time(dt, ctx)}
		if !sati.begin_frame(ctx) {return}
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom, child_gap = 4}, "vroot", ctx) {
			if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .TopToBottom}, "lv", ctx) {
				lv_id := sati.get_element_id({}, ctx)
				_ = sati.interact(lv_id, {}, ctx)
				nav_ch, nav_act = kde_item_view_nav(sel, labels, lv_id, ctx)
				for lbl, i in labels {
					if c, _ := kde_list_item(lbl, sel^ == i, style, sati.id("li", u64(i)), ctx); c {sel^ = i}
				}
			}
			_, tree_tog = kde_tree_item("Branch", true, true, tree_exp, 0, style, "tr", ctx)
			if sati.box({width = sati.grow(), height = sati.fixed(30), layout_direction = .LeftToRight}, "th", ctx) {
				kde_table_header_cell("Name", 0, sort_col, sort_desc, style, "h0", ctx)
				kde_table_header_cell("Kind", 1, sort_col, sort_desc, style, "h1", ctx, show_right_border = false)
			}
			if op, clk, _ := kde_table_row_open(tbl_sel^ == 0, 0, style, "r0", ctx); op {
				if clk {tbl_sel^ = 0}
				kde_table_cell("notes.txt", tbl_sel^ == 0, style, ctx)
				kde_table_cell("Text", tbl_sel^ == 0, style, ctx, show_right_border = false)
				kde_table_row_close(ctx)
			}
		}
		ok = sati.end_frame(ctx)
		return
	}

	_, _, _, ok0 := frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)
	if !testing.expect(t, ok0) {return}

	vroot := sati.get_element_id("vroot", &ctx)
	lv_id := sati.child_id(vroot, "lv", ctx = &ctx)
	sati.set_focus(lv_id, true, &ctx)
	_, _, _, _ = frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)

	// Type-ahead "g" jumps to Gamma (2); Enter activates.
	sati.headless_push_text("g", &ctx)
	ch1, _, _, _ := frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx, 0.05)
	testing.expect(t, ch1 && sel == 2)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	_, act1, _, _ := frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx, 0.05)
	testing.expect(t, act1)

	// Tree item Right expands, Left collapses.
	tr_lbl := sati.child_id(sati.child_id(vroot, "tr", ctx = &ctx), "label", ctx = &ctx)
	sati.set_focus(tr_lbl, true, &ctx)
	_, _, _, _ = frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Right}, &ctx)
	_, _, tog1, _ := frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)
	testing.expect(t, tog1 && tree_exp)
	sati.headless_push_input({kind = .Key_Down, key = .Left}, &ctx)
	_, _, tog2, _ := frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)
	testing.expect(t, tog2 && !tree_exp)

	// Table header click sorts by column 1; row click selects row 0.
	h1_b, h1_ok := sati.previous_bounds(sati.child_id(sati.child_id(vroot, "th", ctx = &ctx), "h1", ctx = &ctx), &ctx)
	if !testing.expect(t, h1_ok) {return}
	hpt := [2]f32{h1_b.x + h1_b.width * 0.5, h1_b.y + h1_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = hpt, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = hpt, click_count = 1}, &ctx)
	_, _, _, _ = frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)
	testing.expect(t, sort_col == 1 && !sort_desc)

	r0_b, r0_ok := sati.previous_bounds(sati.child_id(vroot, "r0", ctx = &ctx), &ctx)
	if !testing.expect(t, r0_ok) {return}
	rpt := [2]f32{r0_b.x + r0_b.width * 0.5, r0_b.y + r0_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = rpt, click_count = 1}, &ctx)
	sati.headless_push_input({kind = .Pointer_Up, position = rpt, click_count = 1}, &ctx)
	_, _, _, _ = frame(&sel, labels[:], &tree_exp, &sort_col, &sort_desc, &tbl_sel, style, &ctx)
	testing.expect_value(t, tbl_sel, 0)
}

@(test)
kde_dialog_button_box_and_menu_bar_interactions :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(420, 260, ctx = &ctx) == .None) {return}
	defer sati.deinit(&ctx)
	style := KDE_Style{palette = kde_reference_palette(), font_size = 13}

	file_items := [?]KDE_Menu_Action{
		{label = "New", shortcut = "Ctrl+N"},
		{separator = true},
		{label = "Disabled", disabled = true},
		{label = "Quit", shortcut = "Ctrl+Q"},
	}
	view_items := [?]KDE_Menu_Action{
		{label = "Inspector", checkable = true, checked = true},
	}
	menus := [?]KDE_Menu_Bar_Menu{
		{title = "&File", items = file_items[:]},
		{title = "&View", items = view_items[:]},
	}

	frame :: proc(menus: []KDE_Menu_Bar_Menu, style: KDE_Style, ctx: ^sati.Context) -> (mi, ii: int, m_act, ok_hit, cancel_hit, ok: bool) {
		if !sati.begin_frame(ctx) {return -1, -1, false, false, false, false}
		if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom, child_gap = 12}, "mroot", ctx) {
			mi, ii, m_act = kde_menu_bar(menus, style, "mb", ctx)
			dbb := kde_dialog_button_box_begin(style, "dbb", ctx)
			if dbb.opened {
				ok_hit = kde_dialog_button_box_button(&dbb, "OK", true, id = "ok", ctx = ctx)
				cancel_hit = kde_dialog_button_box_button(&dbb, "Cancel", false, id = "cancel", ctx = ctx, is_cancel = true)
				kde_dialog_button_box_end(&dbb, ctx)
			}
		}
		ok = sati.end_frame(ctx)
		return
	}

	_, _, _, _, _, ok0 := frame(menus[:], style, &ctx)
	if !testing.expect(t, ok0) {return}

	// DialogButtonBox: Enter triggers default "OK" when nothing in box focused; Escape triggers "Cancel".
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	_, _, _, ok1, can1, _ := frame(menus[:], style, &ctx)
	testing.expect(t, ok1 && !can1)

	sati.headless_push_input({kind = .Key_Down, key = .Escape}, &ctx)
	_, _, _, ok2, can2, _ := frame(menus[:], style, &ctx)
	testing.expect(t, !ok2 && can2)

	// DialogButtonBox: when "Cancel" has focus, Enter activates "Cancel" (not "OK")!
	mroot := sati.get_element_id("mroot", &ctx)
	can_id := sati.child_id(sati.child_id(mroot, "dbb", ctx = &ctx), "cancel", ctx = &ctx)
	sati.set_focus(can_id, true, &ctx)
	_, _, _, _, _, _ = frame(menus[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	_, _, _, ok3, can3, _ := frame(menus[:], style, &ctx)
	testing.expect(t, !ok3 && can3)

	// QMenuBar: Alt+F opens File menu (row 0 = "New"); Down skips separator (1) & disabled (2) -> lands on "Quit" (3).
	sati.headless_push_input({kind = .Key_Down, key = .F, modifiers = {.Alt}}, &ctx)
	_, _, _, _, _, _ = frame(menus[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Down}, &ctx)
	_, _, _, _, _, _ = frame(menus[:], style, &ctx)

	// Breeze SH_Menu_SpaceActivatesItem = false: Space must NOT activate.
	sati.headless_push_input({kind = .Key_Down, key = .Space}, &ctx)
	_, _, act_sp, _, _, _ := frame(menus[:], style, &ctx)
	testing.expect(t, !act_sp)

	// Enter activates menu 0, item 3 ("Quit").
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	mi, ii, act_ent, _, _, _ := frame(menus[:], style, &ctx)
	testing.expect(t, act_ent && mi == 0 && ii == 3)

	// F10 opens File menu; Right switches to View menu (1); Enter activates item 0 ("Inspector").
	sati.headless_push_input({kind = .Key_Down, key = .F10}, &ctx)
	_, _, _, _, _, _ = frame(menus[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Right}, &ctx)
	_, _, _, _, _, _ = frame(menus[:], style, &ctx)
	sati.headless_push_input({kind = .Key_Down, key = .Enter}, &ctx)
	mi2, ii2, act2, _, _, _ := frame(menus[:], style, &ctx)
	testing.expect(t, act2 && mi2 == 1 && ii2 == 0)
}
