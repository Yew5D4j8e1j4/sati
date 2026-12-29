package adwaita

import "core:testing"
import sati "../.."

@(test)
adwaita_palettes_and_headless_render :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect_value(t, sati.init_headless(800, 600, ctx = &ctx), sati.Error.None) {return}
	defer {
		clear_theme(&ctx)
		sati.deinit(&ctx)
	}

	set_theme(make_theme(.Light, .Blue), &ctx)
	testing.expect(t, !palette(&ctx).is_dark)

	set_theme(make_theme(.Dark, .Teal), &ctx)
	testing.expect(t, palette(&ctx).is_dark)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, "GNOME User")

	sw := true
	cb := true
	tg := 1
	vt := 0
	spin_v := 4
	combo_i := 0
	exp := true
	sl: f32 = 0.6
	alert_open := false

	for _ in 0 ..< 2 {
		if !testing.expect(t, sati.begin_frame(&ctx)) {return}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), color = palette(&ctx).window_bg}, "root", &ctx) {
			_, _ = header_bar("Settings", {subtitle = "Libadwaita", menu_btn = true}, "hb", &ctx)
			_ = banner("Updates are ready to install", "Restart", "bn", &ctx)
			_ = view_switcher({{label = "General", icon = "⚙"}, {label = "About", icon = "ⓘ"}}, &vt, "vs", &ctx)
			if clamp_box(600, "cl", &ctx) {
				if preferences_group("Account", "Manage your profile settings.", "pg1", &ctx) {
					_ = action_row("Profile", {subtitle = "Edit display name", activatable = true, trailing_text = "Active"}, "ar1", &ctx)
					row_separator("s1", &ctx)
					_ = switch_row("Dark Style", &sw, "Use dark window surfaces", id = "sr1", ctx = &ctx)
					row_separator("s2", &ctx)
					_ = entry_row("Display Name", &buf, id = "er1", ctx = &ctx)
					row_separator("s3", &ctx)
					_ = spin_row("Font Scale", &spin_v, 1, 10, 1, "Multiplier", id = "sp1", ctx = &ctx)
					row_separator("s4", &ctx)
					_ = combo_row("Accent", {"Blue", "Teal", "Green"}, &combo_i, id = "cr1", ctx = &ctx)
					row_separator("s5", &ctx)
					if expander_row("Advanced", &exp, "Extra options", "ex1", &ctx) {
						_ = action_row("Reset Cache", {activatable = true}, "ar2", &ctx)
					}
				}
				_ = button("Save", {style = .Suggested}, "b1", &ctx)
				_ = button("Delete", {style = .Destructive}, "b2", &ctx)
				_ = toggle_group({"List", "Grid"}, &tg, "tg1", ctx = &ctx)
				_, _ = split_button("Open", {"Open in Window", "Open Read-Only"}, .Default, "sb1", ctx = &ctx)
				_ = check_button(&cb, "Enable notifications", id = "cb1", ctx = &ctx)
				_ = radio_button(true, "Automatic", id = "rb1", ctx = &ctx)
				_ = scale(&sl, 0, 1, id = "sc1", ctx = &ctx)
				progress_bar(sl, id = "pb1", ctx = &ctx)
				level_bar(4, 5, id = "lb1", ctx = &ctx)
				spinner(24, "spn1", &ctx)
				_ = status_page("✓", "All Caught Up", "No new notifications.", "Refresh", "stp1", &ctx)
			}
			if alert_dialog(&alert_open, "Discard Changes?", "Unsaved edits will be lost.", "ad1", &ctx) {
				_ = button("Cancel", {style = .Default}, "ac", &ctx)
			}
			_, _ = toast("Settings saved", "Undo", "t1", &ctx)
		}
		if !testing.expect(t, sati.end_frame(&ctx)) {return}
	}

	pixels: [dynamic]u8
	defer delete(pixels)
	if !testing.expect(t, sati.begin_frame(&ctx)) {return}
	if sati.box({width = sati.grow(), height = sati.grow(), color = palette(&ctx).window_bg, padding = sati.insets(16)}, "shot", &ctx) {
		if preferences_group("Demo", "", "pg_s", &ctx) {
			_ = switch_row("Enabled", &sw, id = "sr_s", ctx = &ctx)
		}
	}
	w, h, ok := sati.end_frame_to_pixels(&pixels, &ctx)
	testing.expect(t, ok && w == 800 && h == 600 && len(pixels) == 800 * 600 * 4)
}

@(test)
adwaita_behavior_two_expanders_switch_drag_and_popover_dismiss :: proc(t: ^testing.T) {
	ctx: sati.Context
	if !testing.expect_value(t, sati.init_headless(640, 480, ctx = &ctx), sati.Error.None) {return}
	defer {
		clear_theme(&ctx)
		sati.deinit(&ctx)
	}
	set_theme(make_theme(.Light, .Blue), &ctx)

	exp1, exp2 := true, true
	sw := false
	combo_idx := 0
	sheet_open := true

	run_frame :: proc(exp1, exp2, sw, sheet_open: ^bool, combo_idx: ^int, ctx: ^sati.Context) -> bool {
		if !sati.begin_frame(ctx) {return false}
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), padding = sati.insets(12), child_gap = 8}, "root", ctx) {
			if preferences_group("Group", "", "pg", ctx) {
				if expander_row("First", exp1, id = "ex1", ctx = ctx) {
					_ = action_row("Child 1", id = "c1", ctx = ctx)
				}
				row_separator("s1", ctx)
				if expander_row("Second", exp2, id = "ex2", ctx = ctx) {
					_ = action_row("Child 2", id = "c2", ctx = ctx)
				}
				row_separator("s2", ctx)
				_ = combo_row("Mode", {"Alpha", "Beta"}, combo_idx, id = "cr", ctx = ctx)
			}
			_ = switch_toggle(sw, id = "sw", ctx = ctx)
			if bottom_sheet(sheet_open, "Sheet", "bs", ctx) {
				text("Body", .Body, ctx = ctx)
			}
		}
		return sati.end_frame(ctx)
	}

	// Both expanders open simultaneously must NOT collide!
	if !testing.expect(t, run_frame(&exp1, &exp2, &sw, &sheet_open, &combo_idx, &ctx)) {return}
	testing.expect(t, exp1 && exp2)

	// Escape dismisses open bottom_sheet.
	sati.headless_push_input({kind = .Key_Down, key = .Escape}, &ctx)
	if !testing.expect(t, run_frame(&exp1, &exp2, &sw, &sheet_open, &combo_idx, &ctx)) {return}
	testing.expect(t, !sheet_open)

	// Drag switch thumb from left to right past midpoint -> toggles sw from false to true.
	sw_id := sati.get_element_id(sati.child_id("root", "sw", ctx = &ctx), &ctx)
	sw_b, has_b := sati.previous_bounds(sw_id, &ctx)
	if !testing.expect(t, has_b) {return}
	start_p := [2]f32{sw_b.x + 12, sw_b.y + sw_b.height * 0.5}
	end_p := [2]f32{sw_b.x + 40, sw_b.y + sw_b.height * 0.5}
	sati.headless_push_input({kind = .Pointer_Down, position = start_p, click_count = 1}, &ctx)
	if !testing.expect(t, run_frame(&exp1, &exp2, &sw, &sheet_open, &combo_idx, &ctx)) {return}
	sati.headless_push_input({kind = .Pointer_Move, position = end_p}, &ctx)
	if !testing.expect(t, run_frame(&exp1, &exp2, &sw, &sheet_open, &combo_idx, &ctx)) {return}
	sati.headless_push_input({kind = .Pointer_Up, position = end_p, click_count = 1}, &ctx)
	if !testing.expect(t, run_frame(&exp1, &exp2, &sw, &sheet_open, &combo_idx, &ctx)) {return}
	testing.expect(t, sw, "dragging switch thumb past midpoint should toggle it on")
}
