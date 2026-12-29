package material

import "core:testing"
import sati "../.."

@(test)
hct_roundtrip_and_baseline_purple_scheme :: proc(t: ^testing.T) {
	seed := hex_rgb(M3_BASELINE_SEED) // #6750A4
	hct := hct_from_rgba(seed)

	// Verify CAM16 HCT for baseline M3 purple #6750A4 (hue ≈ 299°, chroma ≈ 48.7, tone ≈ 39.8).
	testing.expectf(t, abs(hct.hue - 298.98) < 1.0, "baseline purple hue expected ~298.98, got %v", hct.hue)
	testing.expectf(t, abs(hct.chroma - 48.74) < 2.0, "baseline purple chroma expected ~48.7, got %v", hct.chroma)
	testing.expectf(t, abs(hct.tone - 39.77) < 1.0, "baseline purple tone expected ~39.8, got %v", hct.tone)

	// Inverse HCT -> RGBA should preserve tone accurately across light and dark tones.
	for target_tone in ([?]f64{10, 20, 40, 80, 90, 96}) {
		c := hct_to_rgba(hct.hue, 36.0, target_tone)
		back := hct_from_rgba(c)
		testing.expect(t, abs(back.tone - target_tone) < 1.0, "hct_to_rgba should preserve CIE L* tone")
	}

	light := scheme_from_seed(seed, false)
	dark := scheme_from_seed(seed, true)
	testing.expect(t, !light.is_dark && dark.is_dark)
	// Light surface should be much brighter than dark surface.
	testing.expect(t, hct_from_rgba(light.surface).tone > 95.0)
	testing.expect(t, hct_from_rgba(dark.surface).tone < 10.0)
	// Light primary (~40) vs dark primary (~80).
	testing.expect(t, abs(hct_from_rgba(light.primary).tone - 40.0) < 1.5)
	testing.expect(t, abs(hct_from_rgba(dark.primary).tone - 80.0) < 1.5)
}

@(test)
material_widgets_headless_render_and_interact :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect_value(t, sati.init_headless(640, 480, ctx = &ctx), sati.Error.None) {return}
	defer {
		clear_theme(&ctx)
		sati.deinit(&ctx)
	}

	set_theme(theme_from_seed(hex_rgb(M3_BASELINE_SEED), .Light), &ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, "hello@material.dev")

	checked := false
	sw_on := true
	seg_idx := 0
	tab_idx := 0
	nav_idx := 0
	slider_val: f32 = 0.5
	dlg_open := false

	for _ in 0 ..< 2 {
		if !testing.expect(t, sati.begin_frame(&ctx)) {return}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), color = scheme(&ctx).surface}, "root", &ctx) {
			_ = top_app_bar("Material 3", {nav_icon = "≡"}, "bar", &ctx)
			_ = tabs({"Overview", "Inputs", "Nav"}, &tab_idx, "tabs", &ctx)
			if card({variant = .Elevated, width = sati.grow()}, "card1", &ctx) {
				_ = button("Filled", {variant = .Filled}, "b1", &ctx)
				_ = button("Tonal", {variant = .Tonal}, "b2", &ctx)
				_ = button("Outlined", {variant = .Outlined}, "b3", &ctx)
				_ = icon_button("★", {variant = .Filled, toggle = true, selected = true}, "ib1", &ctx)
				_ = fab("+", {label = "Create"}, "fab1", &ctx)
				_ = segmented_button({"Day", "Week", "Month"}, &seg_idx, "seg", ctx = &ctx)
				_ = text_field(&buf, {variant = .Outlined, label = "Email", supporting_text = "Work address"}, "tf1", &ctx)
				_ = checkbox(&checked, {label = "Accept"}, "cb1", &ctx)
				_ = switch_toggle(&sw_on, {label = "Dark mode", show_icons = true}, "sw1", &ctx)
				_ = radio_button(true, "Option A", id = "rb1", ctx = &ctx)
				_ = slider(&slider_val, {min_value = 0, max_value = 1, steps = 5}, "sl1", &ctx)
				linear_progress(0.65, id = "lp1", ctx = &ctx)
				circular_progress(0.4, id = "cp1", ctx = &ctx)
				_ = chip("Filter", {variant = .Filter, selected = true}, "ch1", &ctx)
				_ = list_item("Headline", {supporting_text = "Supporting text", trailing_text = "100+"}, "li1", &ctx)
				divider(id = "div1", ctx = &ctx)
				badge("3", "bdg1", &ctx)
			}
			_ = navigation_bar({
				{label = "Home", icon = "⌂"},
				{label = "Explore", icon = "◎"},
			}, &nav_idx, "nbar", &ctx)
			if dialog(&dlg_open, {title = "Confirm"}, "dlg", &ctx) {
				text("Are you sure?", .Body_Medium, ctx = &ctx)
			}
			_ = snackbar("Saved draft", "Undo", "snk", &ctx)
		}
		if !testing.expect(t, sati.end_frame(&ctx)) {return}
	}

	pixels: [dynamic]u8
	defer delete(pixels)
	if !testing.expect(t, sati.begin_frame(&ctx)) {return}
	if sati.box({width = sati.grow(), height = sati.grow(), color = scheme(&ctx).surface, padding = sati.insets(16), child_gap = 12}, "shot", &ctx) {
		_ = button("Save", {variant = .Filled}, "save_btn", &ctx)
		_ = switch_toggle(&sw_on, {label = "Active", show_icons = true}, "shot_sw", &ctx)
		_ = expressive_button("Morph", {variant = .Filled, size = .M, shape = .Round}, "eb1", &ctx)
		_ = button_group({"One", "Two"}, &seg_idx, "bg1", ctx = &ctx)
		_ = connected_button_group({"A", "B", "C"}, &seg_idx, "cg1", ctx = &ctx)
		_, _ = split_button("Send", {"Schedule", "Save Draft"}, .Filled, id = "sb1", ctx = &ctx)
		fm_open := false
		_ = fab_menu(&fm_open, "+", {{icon = "✎", label = "Note"}}, id = "fm1", ctx = &ctx)
		if floating_toolbar({style = .Vibrant}, "ft1", &ctx) {
			_ = icon_button("★", {variant = .Standard}, "ft_i1", &ctx)
		}
		wavy_linear_progress(0.6, id = "wlp1", ctx = &ctx)
		wavy_circular_progress(0.6, id = "wcp1", ctx = &ctx)
		loading_indicator(48, true, "li_exp", &ctx)
	}
	w, h, ok := sati.end_frame_to_pixels(&pixels, &ctx)
	testing.expect(t, ok && w == 640 && h == 480 && len(pixels) == 640 * 480 * 4)
}

@(test)
material_behavior_contrast_switch_drag_sheets_and_range_slider :: proc(t: ^testing.T) {
	// Verify Contrast_Level widens primary contrast properly.
	seed := hex_rgb(M3_BASELINE_SEED)
	std_l := scheme_from_seed(seed, false, .Tonal_Spot, .Standard)
	high_l := scheme_from_seed(seed, false, .Tonal_Spot, .High)
	testing.expect(t, hct_from_rgba(high_l.primary).tone < hct_from_rgba(std_l.primary).tone - 10.0)

	ctx: sati.Context
	if !testing.expect_value(t, sati.init_headless(640, 480, ctx = &ctx), sati.Error.None) {return}
	defer {
		clear_theme(&ctx)
		sati.deinit(&ctx)
	}
	set_theme(theme_from_seed(seed, .Light, .Tonal_Spot, density = .Compact), &ctx)

	sw := false
	bs_open := true
	ss_open := false
	lo: f32 = 0.2
	hi: f32 = 0.8

	run_frame :: proc(sw, bs_open, ss_open: ^bool, lo, hi: ^f32, ctx: ^sati.Context) -> bool {
		if !sati.begin_frame(ctx) {return false}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 10}, "root", ctx) {
			_ = switch_toggle(sw, {label = "Enable"}, "sw", ctx)
			_ = range_slider(lo, hi, 0, 1, sati.fixed(220), id = "rs", ctx = ctx)
			if bottom_sheet(bs_open, "Sheet", "bs", ctx) {text("Body", .Body_Medium, ctx = ctx)}
			if side_sheet(ss_open, "Side", "ss", ctx) {text("Side", .Body_Medium, ctx = ctx)}
		}
		return sati.end_frame(ctx)
	}

	if !testing.expect(t, run_frame(&sw, &bs_open, &ss_open, &lo, &hi, &ctx)) {return}
	// Escape dismisses bottom_sheet.
	sati.headless_push_input({kind = .Key_Down, key = .Escape}, &ctx)
	if !testing.expect(t, run_frame(&sw, &bs_open, &ss_open, &lo, &hi, &ctx)) {return}
	testing.expect(t, !bs_open)

	// Drag switch thumb past midpoint -> flips sw to true.
	sw_id := sati.get_element_id(sati.child_id("root", "sw", ctx = &ctx), &ctx)
	sw_b, has_b := sati.previous_bounds(sw_id, &ctx)
	if !testing.expect(t, has_b) {return}
	p0 := [2]f32{sw_b.x + 14, sw_b.y + sw_b.height * 0.5}
	p1 := [2]f32{sw_b.x + 42, sw_b.y + sw_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = p0, click_count = 1}, &ctx)
	if !testing.expect(t, run_frame(&sw, &bs_open, &ss_open, &lo, &hi, &ctx)) {return}
	sati.headless_push_input({kind = .Pointer_Move, position = p1}, &ctx)
	if !testing.expect(t, run_frame(&sw, &bs_open, &ss_open, &lo, &hi, &ctx)) {return}
	sati.headless_push_input({kind = .Pointer_Up, position = p1, click_count = 1}, &ctx)
	if !testing.expect(t, run_frame(&sw, &bs_open, &ss_open, &lo, &hi, &ctx)) {return}
	testing.expect(t, sw, "dragging M3 switch thumb past midpoint should toggle it on")
}

@(test)
material_new_widgets_and_sheet_drag :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect(t, sati.init_headless(960, 720, ctx = &ctx) == .None) {return}
	defer {
		clear_theme(&ctx)
		sati.deinit(&ctx)
	}
	set_theme(theme_from_seed(hex_rgb(M3_BASELINE_SEED), .Light, .Tonal_Spot), &ctx)

	bs_open := true
	mn_open := true
	dr_open := false
	sv_open := false
	fs_open := false
	dr_sel := 0
	dd_sel := 0
	tab_sel := 0
	sel_d := Date{2026, 12, 10}
	end_d := Date{2026, 12, 18}
	sel_t := Time_Of_Day{14, 30}
	cv: f32 = 0.2
	vv: f32 = 0.6
	ref := false
	sbuf: [dynamic]u8
	defer delete(sbuf)

	run_frame := proc(
		bs_open, mn_open, dr_open, sv_open, fs_open, ref: ^bool,
		dr_sel, dd_sel, tab_sel: ^int,
		sel_d, end_d: ^Date,
		sel_t: ^Time_Of_Day,
		cv, vv: ^f32,
		sbuf: ^[dynamic]u8,
		ctx: ^sati.Context,
	) -> bool {
		if !sati.begin_frame(ctx) {return false}
		s := scheme(ctx)
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), color = s.surface}, "root", ctx) {
			_ = top_app_bar("Test", {nav_icon = "≡", style = .Medium}, "ab", ctx)
			_ = tabs({"One", "Two", "Three"}, tab_sel, "st", ctx, secondary = true, scrollable = true)
			_ = exposed_dropdown_menu("Country", {"US", "CA", "JP"}, dd_sel, true, sati.fixed(200), s.surface, false, "dd", ctx)
			_ = slider(cv, {min_value = -1, max_value = 1, centered = true}, "cs", ctx)
			_ = slider(vv, {min_value = 0, max_value = 1, vertical = true}, "vs", ctx)
			_ = date_picker(sel_d, end_d, {2026, 12, 28}, nil, "dp", ctx)
			_ = time_picker(sel_t, "tp", ctx)
			_ = pull_to_refresh(ref, "Pull", "ptr", ctx)
			_ = carousel({{title = "A", color = s.primary_container, fg = s.on_primary_container}}, 120, "car", ctx)
			_, _ = bottom_app_bar({"✓", "✎"}, "+", "bab", ctx)
			if docked_toolbar(true, "dtb", ctx) {
				_ = button("OK", {variant = .Filled}, "ok", ctx)
			}
			_ = menu(mn_open, {{label = "Cut", trailing_text = "Ctrl+X"}}, 180, "mn", ctx)
		}
		_ = navigation_drawer(dr_open, {{label = "Inbox", icon = "✉"}}, dr_sel, "Drawer", true, "dr", ctx)
		_ = search_view(sv_open, sbuf, {"Item 1"}, "Search", "sv", ctx)
		if fullscreen_dialog(fs_open, "New", "Save", nil, "fs", ctx) {
			text("Body", .Body_Medium, ctx = ctx)
		}
		if bottom_sheet(bs_open, "Sheet", "bs", ctx) {
			text("Drag me", .Body_Medium, ctx = ctx)
		}
		return sati.end_frame(ctx)
	}

	// Render initial frame with bottom_sheet and menu open.
	if !testing.expect(t, run_frame(&bs_open, &mn_open, &dr_open, &sv_open, &fs_open, &ref, &dr_sel, &dd_sel, &tab_sel, &sel_d, &end_d, &sel_t, &cv, &vv, &sbuf, &ctx)) {return}
	if !testing.expect(t, run_frame(&bs_open, &mn_open, &dr_open, &sv_open, &fs_open, &ref, &dr_sel, &dd_sel, &tab_sel, &sel_d, &end_d, &sel_t, &cv, &vv, &sbuf, &ctx)) {return}

	// Verify dragging the bottom_sheet handle down >= 80px dismisses it!
	// Handle hit area is centered horizontally (x = 480) near the top of the 200px bottom sheet (y ~ 540).
	start_pt := [2]f32{480, 540}
	end_pt := [2]f32{480, 650}
	sati.headless_push_input({kind = .Pointer_Move, position = start_pt}, &ctx)
	sati.headless_push_input({kind = .Pointer_Down, position = start_pt, click_count = 1}, &ctx)
	if !testing.expect(t, run_frame(&bs_open, &mn_open, &dr_open, &sv_open, &fs_open, &ref, &dr_sel, &dd_sel, &tab_sel, &sel_d, &end_d, &sel_t, &cv, &vv, &sbuf, &ctx)) {return}
	sati.headless_push_input({kind = .Pointer_Move, position = end_pt}, &ctx)
	if !testing.expect(t, run_frame(&bs_open, &mn_open, &dr_open, &sv_open, &fs_open, &ref, &dr_sel, &dd_sel, &tab_sel, &sel_d, &end_d, &sel_t, &cv, &vv, &sbuf, &ctx)) {return}
	sati.headless_push_input({kind = .Pointer_Up, position = end_pt, click_count = 1}, &ctx)
	if !testing.expect(t, run_frame(&bs_open, &mn_open, &dr_open, &sv_open, &fs_open, &ref, &dr_sel, &dd_sel, &tab_sel, &sel_d, &end_d, &sel_t, &cv, &vv, &sbuf, &ctx)) {return}
	testing.expect(t, !bs_open, "dragging bottom_sheet handle down >= 80px should dismiss it")
}
