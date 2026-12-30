package sati

import "core:fmt"
import "core:math"
import "core:testing"
import layout_engine "layout"

@(private = "file")
Fuzz_RNG :: struct {
	state: u64,
}

@(private = "file")
fuzz_next_u64 :: proc(r: ^Fuzz_RNG) -> u64 {
	x := r.state
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.state = x
	return x
}

@(private = "file")
fuzz_f32_wild :: proc(r: ^Fuzz_RNG) -> f32 {
	switch fuzz_next_u64(r) % 12 {
	case 0: return 0
	case 1: return -1
	case 2: return 1e6
	case 3: return -1e6
	case 4: return math.nan_f32()
	case 5: return math.inf_f32(1)
	case 6: return math.inf_f32(-1)
	case:
		return f32(int(fuzz_next_u64(r) % 400) - 50)
	}
}

@(test)
fuzz_layout_nan_inf_extreme_and_deep_nesting :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	_ = init_builtin_font(state)

	rng := Fuzz_RNG{state = 0xCAFE_BABE_1234_5678}
	modes := [?]layout_engine.Sizing_Mode{.Fit, .Grow, .Fixed, .Percent, .Intrinsic_Min, .Intrinsic_Max}

	// 1. 60 randomized frames with wild/NaN/Inf sizing, transforms, sticky, grids, and gradients.
	for frame_i in 0 ..< 60 {
		_ = begin_frame(&ctx)
		if box({width = grow(), height = grow(), layout_direction = .TopToBottom, scroll = {vertical = true}}, "f_root", &ctx) {
			n_children := int(fuzz_next_u64(&rng) % 16) + 1
			for c in 0 ..< n_children {
				wm := modes[fuzz_next_u64(&rng) % len(modes)]
				hm := modes[fuzz_next_u64(&rng) % len(modes)]
				wv := fuzz_f32_wild(&rng)
				hv := fuzz_f32_wild(&rng)
				if wm == .Percent {wv = clamp(wv, 0, 1)}
				if hm == .Percent {hv = clamp(hv, 0, 1)}
				cfg := Rich_Box_Config{
					width        = {mode = wm, value = wv},
					height       = {mode = hm, value = hv},
					padding      = {left = fuzz_f32_wild(&rng), top = fuzz_f32_wild(&rng)},
					child_gap    = fuzz_f32_wild(&rng),
					flex_wrap    = (fuzz_next_u64(&rng) & 1) != 0,
					grid_columns = u8(fuzz_next_u64(&rng) % 4),
					transform    = {
						translate = {fuzz_f32_wild(&rng), fuzz_f32_wild(&rng)},
						scale     = {fuzz_f32_wild(&rng), fuzz_f32_wild(&rng)},
						rotate    = fuzz_f32_wild(&rng),
					},
				}
				if (fuzz_next_u64(&rng) % 4) == 0 {
					cfg.sticky_top = f32(0)
				}
				if rich_box(cfg, id("fc", u64(frame_i * 32 + c)), &ctx) {
					_ = interact({}, {}, &ctx)
				}
			}
		}
		_ = end_frame(&ctx)
	}

	// 2. Deep nesting (> MAX_ELEMENT_DEPTH) must cleanly fail frame without stack overflow,
	// and recover on the next frame.
	_ = begin_frame(&ctx)
	opened_count := 0
	for i in 0 ..< MAX_ELEMENT_DEPTH + 40 {
		if open_box({width = fit(), height = fit()}, id("deep", u64(i)), &ctx) {
			opened_count += 1
		} else {
			break
		}
	}
	for _ in 0 ..< opened_count {
		close_box(&ctx)
	}
	deep_ok := end_frame(&ctx)
	testing.expect(t, !deep_ok && opened_count <= MAX_ELEMENT_DEPTH,
		"Exceeding MAX_ELEMENT_DEPTH must cleanly fail frame instead of overflowing stack")

	// Next frame must recover cleanly.
	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "recovered", &ctx) {}
	testing.expect(t, end_frame(&ctx), "Context must recover cleanly after deep-nesting rejection")
}

@(test)
fuzz_text_utf8_bidi_autosize_and_embeds :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(300, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	_ = init_builtin_font(state)

	// Malformed UTF-8, mixed BiDi, control chars, and extreme embed counts.
	bad_samples := [?][]u8{
		{0xFF, 0xFE, 0xFD, 0x80, 0x81},
		{0xC0, 0xAF, 'a', 0xE0, 0x80},
		{0xF4, 0x90, 0x80, 0x80, 'b', 0xEF, 0xBF, 0xBC},
		transmute([]u8)string("Hello שלום 123 مرحبا \uFFFC \uFFFC \u0591\u064B end"),
		transmute([]u8)string("\uFFFC\uFFFC\uFFFC\uFFFC\uFFFC"),
	}

	embeds := [2]Inline_Embed{
		{id = "e0", width = 20, height = 16},
		{id = "e1", width = -10, height = 0},
	}

	for sample, si in bad_samples {
		s := string(sample)
		_ = bidi_has_rtl(s)
		_ = bidi_resolve_visual_runs(s, (si & 1) != 0, context.temp_allocator)

		_ = begin_frame(&ctx)
		if box({width = fixed(f32(si * 40)), height = fixed(30)}, id("tb", u64(si)), &ctx) {
			text(s, {
				font_size     = 24,
				auto_size_min = 10,
				wrap_mode     = si % 2 == 0 ? .Words : .None,
				inline_embeds = embeds[:],
			}, &ctx)
		}
		_ = end_frame(&ctx)
	}
}

@(test)
fuzz_path_combine_degenerate_and_random_polygons :: proc(t: ^testing.T) {
	rng := Fuzz_RNG{state = 0xDEAD_BEEF_9988_7766}
	ops := [4]Path_Bool_Op{.Union, .Difference, .Intersection, .Xor}

	// 1. Random polygons + NaN/Inf/zero-length/collinear edges across all 4 boolean ops.
	for iter in 0 ..< 40 {
		pa := path_init(context.allocator)
		defer path_destroy(&pa)
		pb := path_init(context.allocator)
		defer path_destroy(&pb)

		n_a := int(fuzz_next_u64(&rng) % 10) + 2
		for j in 0 ..< n_a {
			pt := [2]f32{fuzz_f32_wild(&rng), fuzz_f32_wild(&rng)}
			if j == 0 {path_move_to(&pa, pt)} else {path_line_to(&pa, pt)}
		}
		path_close(&pa)

		n_b := int(fuzz_next_u64(&rng) % 10) + 2
		for j in 0 ..< n_b {
			pt := [2]f32{fuzz_f32_wild(&rng), fuzz_f32_wild(&rng)}
			if j == 0 {path_move_to(&pb, pt)} else {path_line_to(&pb, pt)}
		}
		path_close(&pb)

		tol := iter % 5 == 0 ? math.nan_f32() : (iter % 3 == 0 ? f32(0) : f32(0.25))
		res := path_combine(pa.verbs[:], pb.verbs[:], ops[iter % 4], tol, context.allocator)
		path_destroy(&res)
	}

	// 2. Huge 5,000-edge path must stay capped by PATH_BOOL_MAX_EDGES without hanging/OOM.
	huge_a := path_init(context.allocator)
	defer path_destroy(&huge_a)
	path_move_to(&huge_a, {0, 0})
	for i in 1 ..< 5000 {
		ang := f32(i) * (math.TAU / 5000.0)
		path_line_to(&huge_a, {100 + math.cos_f32(ang) * 50, 100 + math.sin_f32(ang) * 50})
	}
	path_close(&huge_a)
	huge_b := path_init(context.allocator)
	defer path_destroy(&huge_b)
	path_add_rect(&huge_b, {80, 80, 80, 80})

	res_huge := path_combine(huge_a.verbs[:], huge_b.verbs[:], .Intersection, 0.25, context.allocator)
	defer path_destroy(&res_huge)
	testing.expect(t, len(res_huge.verbs) > 0, "Capped huge polygon intersection must still produce valid output")
}

@(test)
fuzz_input_touch_storm_and_queue_bounds :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(400, 400, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "storm_root", &ctx) {
		_ = interact({}, {intercept_drag = true, drag_slop = 8}, &ctx)
	}
	_ = end_frame(&ctx)

	// Flood 10,000 wild input events in a single frame (including NaN/Inf coords, 8-finger touch, pinch).
	rng := Fuzz_RNG{state = 0x1122_3344_5566_7788}
	for i in 0 ..< 10_000 {
		pos := [2]f32{fuzz_f32_wild(&rng), fuzz_f32_wild(&rng)}
		switch i % 6 {
		case 0: input_push(&state.interaction, {kind = .Pointer_Move, position = pos})
		case 1: input_push(&state.interaction, {kind = .Pointer_Down, position = pos, click_count = 1})
		case 2: input_push(&state.interaction, {kind = .Pointer_Up, position = pos, click_count = 1})
		case 3: input_push(&state.interaction, {kind = .Touch_Down, pointer_id = u64(i % 10), position = pos})
		case 4: input_push(&state.interaction, {kind = .Touch_Move, pointer_id = u64(i % 10), position = pos})
		case 5: input_push(&state.interaction, {kind = .Pinch, position = pos, pinch_scale = fuzz_f32_wild(&rng)})
		}
	}
	testing.expect(t, len(state.interaction.input.events) <= 4096,
		"input.events must be capped to prevent unbounded per-frame queue growth")

	// Flood 1,000 semantics actions -> must be capped at 256 without leaking cloned strings.
	for i in 0 ..< 1000 {
		_ = semantics_queue_action({target = {u64(i + 1)}, kind = .Set_Text, text = "flood"}, &ctx)
	}
	testing.expect(t, len(state.semantics.pending_actions) <= 256,
		"semantics.pending_actions must be capped at 256")

	_ = begin_frame(&ctx)
	if box({width = grow(), height = grow()}, "storm_root", &ctx) {
		_ = interact({}, {intercept_drag = true, drag_slop = 8}, &ctx)
		_ = transform_gesture({}, &ctx)
	}
	testing.expect(t, end_frame(&ctx), "Frame after 10k-event storm must succeed cleanly")
}

@(test)
soak_dynamic_id_and_cache_bounds :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 240, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	_ = init_builtin_font(state)

	// Run 350 frames with rotating unique shared_element keys, dynamic text strings, and varying font sizes.
	for f in 0 ..< 350 {
		advance_time(0.016, &ctx)
		_ = begin_frame(&ctx)
		if box({width = grow(), height = grow(), layout_direction = .TopToBottom}, "soak_root", &ctx) {
			key := fmt.tprintf("dyn_hero_%d", f)
			_ = shared_element_transform(key, "card", ctx = &ctx)
			if box({width = fixed(80), height = fixed(40)}, "card", &ctx) {
				msg := fmt.tprintf("Frame counter %d", f)
				fs := u16(10 + (f % 45))
				text(msg, {font_size = fs}, &ctx)
			}
		}
		_ = end_frame(&ctx)
	}

	testing.expectf(t, len(state.shared_elements) <= 256,
		"shared_elements must stay bounded <= 256, got %d", len(state.shared_elements))
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		testing.expectf(t, len(state.fonts.cpu_ft_cache.faces) <= 128,
			"cpu_ft_cache.faces must stay bounded <= 128, got %d", len(state.fonts.cpu_ft_cache.faces))
	}
}
