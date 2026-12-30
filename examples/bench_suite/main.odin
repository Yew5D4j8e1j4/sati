package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import sati "../../src"

Bench_Kind :: enum {
	Box_Lean,
	Rich_Box_Multi,
	Interact_Targets,
	Button_Widgets,
	Text_Repeated,
	Text_Unique,
	Text_Inputs,
	Flex_Wrap,
	Grid_2D,
	Scroll_Culled,
	Scroll_Blit,
	Layers_3D_FX,
	Blur_Backdrop,
	Path_2D_Clip,
	Animations,
}

Scale_Tier :: enum {
	Small,
	Medium,
	Large,
	Humongous,
}

TIER_NAMES := [Scale_Tier]string{
	.Small     = "Small",
	.Medium    = "Medium",
	.Large     = "Large",
	.Humongous = "Humongous",
}

Bench_Spec :: struct {
	kind:   Bench_Kind,
	name:   string,
	counts: [4]int,
}

BENCH_SPECS := [?]Bench_Spec{
	{.Box_Lean,         "sati.box (lean)",              {50, 500, 2500, 10000}},
	{.Rich_Box_Multi,   "sati.rich_box (2B+1S)",        {50, 500, 2500, 10000}},
	{.Interact_Targets, "sati.interact (hit targets)",  {50, 500, 2500, 10000}},
	{.Button_Widgets,   "sati.button (full widget)",    {50, 500, 2000, 5000}},
	{.Text_Repeated,    "sati.text (cached runs)",      {50, 500, 2000, 5000}},
	{.Text_Unique,      "sati.text (unique strings)",   {50, 250, 1000, 2500}},
	{.Text_Inputs,      "sati.text_input (editable)",   {10, 50, 200, 500}},
	{.Flex_Wrap,        "rich_box (flex_wrap)",         {50, 500, 2000, 5000}},
	{.Grid_2D,          "rich_box (2D grid 6-col)",     {60, 600, 2400, 6000}},
	{.Scroll_Culled,    "scroll + clip (culled rows)",  {100, 1000, 5000, 20000}},
	{.Scroll_Blit,      "scroll blit (active 48px/f)",  {100, 500, 1500, 5000}},
	{.Layers_3D_FX,     "layers (3D + color_filter)",   {4, 16, 48, 96}},
	{.Blur_Backdrop,    "backdrop_blur (sigma=14)",     {1, 4, 12, 24}},
	{.Path_2D_Clip,     "Path_2D + star clip_path",     {10, 50, 150, 300}},
	{.Animations,       "animations (spring+eased+kf)", {50, 500, 2500, 10000}},
}

WARMUP_FRAMES  :: 3
MEASURE_FRAMES :: 6

Runner :: struct {
	spec_idx:    int,
	tier_idx:    int,
	frame_in:    int,
	use_cpu:     bool,
	filter:      string,

	// Accumulators for current (spec, tier)
	sum_wall_us: f64,
	sum_ui:      f64,
	sum_lay:     f64,
	sum_wrap:    f64,
	sum_hit:     f64,
	sum_paint:   f64,
	sum_collect: f64,
	sum_backend: f64,
	last_stats:  sati.Internal_Stats,
	frame_t0:    time.Tick,

	// Pre-allocated resources
	font:        sati.Font,
	unique_strs: [dynamic]string,
	input_bufs:  [dynamic][dynamic]u8,
	path_ribbon: sati.Path_2D,
	path_star:   sati.Path_2D,
	done:        bool,
}

runner: Runner

init_bench_resources :: proc(ctx: ^sati.Context) {
	paths := [?]string{
		"/usr/share/fonts/TTF/AdwaitaSans-Regular.ttf",
		"/usr/share/fonts/noto/NotoSans-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSans.ttf",
	}
	for p in paths {
		if os.exists(p) {
			cp := strings.clone_to_cstring(p, context.temp_allocator)
			if f, err := sati.load_font(cp, ctx = ctx); err == .None && f != 0 {
				runner.font = f
				sati.set_default_font(f, ctx)
				break
			}
		}
	}

	reserve(&runner.unique_strs, 2500)
	for i in 0 ..< 2500 {
		append(&runner.unique_strs, fmt.aprintf("Row item #%04d — value %.2f", i, f32(i) * 0.17))
	}

	reserve(&runner.input_bufs, 500)
	for i in 0 ..< 500 {
		b: [dynamic]u8
		append(&b, fmt.tprintf("Field %d", i))
		append(&runner.input_bufs, b)
	}

	runner.path_ribbon = sati.path_init()
	sati.path_move_to(&runner.path_ribbon, {4, 34})
	sati.path_cubic_to(&runner.path_ribbon, {20, 2}, {44, 44}, {60, 12})
	sati.path_line_to(&runner.path_ribbon, {60, 38})
	sati.path_cubic_to(&runner.path_ribbon, {42, 46}, {22, 20}, {4, 42})
	sati.path_close(&runner.path_ribbon)

	runner.path_star = sati.path_init()
	sati.path_add_star(&runner.path_star, {24, 24}, 22, 10, 5)
}

cleanup_bench_resources :: proc() {
	for s in runner.unique_strs {delete(s)}
	delete(runner.unique_strs)
	for b in runner.input_bufs {delete(b)}
	delete(runner.input_bufs)
	sati.path_destroy(&runner.path_ribbon)
	sati.path_destroy(&runner.path_star)
}

emit_bench_scene :: proc(kind: Bench_Kind, count: int, frame_idx: int, ctx: ^sati.Context) {
	if !sati.open_box({
		layout_direction = .TopToBottom,
		width            = sati.grow(),
		height           = sati.grow(),
		padding          = sati.insets(8),
		color            = sati.color_hex(0x0E1117),
		clip             = {horizontal = true, vertical = true},
	}, "broot", ctx) {return}
	defer sati.close_box(ctx)

	// Slight per-frame color perturbation on first element so we measure real active rendering, not No_Damage skip.
	pulse := f32(frame_idx % 2) * 0.02

	switch kind {
	case .Box_Lean:
		cols := 25
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(18), child_gap = 2}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					col := sati.RGBA{0.2 + pulse, 0.45, 0.85, 1}
					if sati.box({width = sati.grow(), height = sati.grow(), color = col, corner_radius = sati.corners(3)}, sati.id("b", u64(idx)), ctx) {}
					idx += 1
				}
			}
		}

	case .Rich_Box_Multi:
		borders := [2]sati.Border{
			{width = sati.insets(1), color = sati.color_hex(0x58A6FF)},
			{width = sati.insets(1), color = sati.color_hex(0xD2A8FF), inset = 2},
		}
		shadows := [1]sati.Shadow{{color = {0, 0, 0, 0.35}, offset = {0, 2}, blur = 4}}
		cols := 25
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(20), child_gap = 2}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					if sati.rich_box({
						width = sati.grow(), height = sati.grow(),
						color = sati.RGBA{0.14 + pulse, 0.17, 0.22, 1}, corner_radius = sati.corners(4),
						border = borders[:], shadow = shadows[:],
					}, sati.id("rb", u64(idx)), ctx) {}
					idx += 1
				}
			}
		}

	case .Interact_Targets:
		cols := 25
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(18), child_gap = 2}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					if sati.box({width = sati.grow(), height = sati.grow(), color = sati.RGBA{0.18 + pulse, 0.22, 0.28, 1}}, sati.id("it", u64(idx)), ctx) {
						_ = sati.interact({}, {}, ctx)
					}
					idx += 1
				}
			}
		}

	case .Button_Widgets:
		cols := 12
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(30), child_gap = 4}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					cfg := sati.DEFAULT_BUTTON
					cfg.width = sati.grow()
					cfg.height = sati.fixed(28)
					_ = sati.button("Btn", cfg, sati.id("btn", u64(idx)), ctx)
					idx += 1
				}
			}
		}

	case .Text_Repeated:
		cols := 10
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(18), child_gap = 6}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					sati.text("Cached Text Run", {font = runner.font, font_size = 12, color = sati.RGBA{0.85 + pulse, 0.9, 0.95, 1}}, ctx)
					idx += 1
				}
			}
		}

	case .Text_Unique:
		cols := 5
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(18), child_gap = 8}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					s := runner.unique_strs[idx % len(runner.unique_strs)]
					sati.text(s, {font = runner.font, font_size = 11, color = sati.RGBA{0.85 + pulse, 0.9, 0.95, 1}}, ctx)
					idx += 1
				}
			}
		}

	case .Text_Inputs:
		cols := 5
		rows := (count + cols - 1) / cols
		idx := 0
		for r in 0 ..< rows {
			if sati.box({width = sati.grow(), height = sati.fixed(32), child_gap = 6}, sati.id("r", u64(r)), ctx) {
				for c in 0 ..< cols {
					if idx >= count {break}
					cfg := sati.DEFAULT_TEXT_INPUT
					cfg.width = sati.grow()
					cfg.height = sati.fixed(28)
					cfg.font = runner.font
					_ = sati.text_input(&runner.input_bufs[idx % len(runner.input_bufs)], cfg, sati.id("ti", u64(idx)), ctx)
					idx += 1
				}
			}
		}

	case .Flex_Wrap:
		if sati.rich_box({width = sati.grow(), height = sati.grow(), flex_wrap = true, child_gap = 4, cross_gap = 4}, "fw", ctx) {
			for i in 0 ..< count {
				if sati.box({width = sati.fixed(56), height = sati.fixed(20), color = sati.RGBA{0.2 + pulse, 0.5, 0.85, 1}, corner_radius = sati.corners(10)}, sati.id("c", u64(i)), ctx) {}
			}
		}

	case .Grid_2D:
		if sati.rich_box({width = sati.grow(), height = sati.grow(), grid_columns = 6, child_gap = 4, cross_gap = 4}, "g6", ctx) {
			for i in 0 ..< count {
				if sati.box({width = sati.grow(), height = sati.fixed(18), color = sati.RGBA{0.22 + pulse, 0.35, 0.65, 1}, corner_radius = sati.corners(4)}, sati.id("gc", u64(i)), ctx) {}
			}
		}

	case .Scroll_Culled:
		if sati.box({layout_direction = .TopToBottom, width = sati.grow(), height = sati.grow(), child_gap = 4, scroll = {vertical = true}, clip = {vertical = true}}, "sc", ctx) {
			for i in 0 ..< count {
				if sati.box({width = sati.grow(), height = sati.fixed(28), padding = {left = 10}, alignment = {.Start, .Center}, color = sati.RGBA{0.14 + pulse, 0.17, 0.22, 1}, corner_radius = sati.corners(6)}, sati.id("sr", u64(i)), ctx) {
					sati.text("Scrolled row item", {font = runner.font, font_size = 12, color = {0.9, 0.92, 0.95, 1}}, ctx)
				}
			}
		}

	case .Scroll_Blit:
		sati.set_scroll_offset({0, f32(frame_idx * 48)}, "sb_list", ctx)
		if sati.box({
			layout_direction = .TopToBottom,
			width            = sati.grow(),
			height           = sati.grow(),
			padding          = {12, 12, 12, 12},
			child_gap        = 8,
			color            = sati.RGBA{0.09, 0.10, 0.13, 1},
			scroll           = {vertical = true},
			clip             = {vertical = true},
		}, "sb_list", ctx) {
			for i in 0 ..< count {
				if sati.box({
					layout_direction = .LeftToRight,
					width            = sati.grow(),
					height           = sati.fixed(48),
					padding          = {left = 14, right = 14},
					child_gap        = 12,
					alignment        = {.Start, .Center},
					color            = sati.RGBA{0.15 + f32(i % 4) * 0.02, 0.18, 0.24, 1},
					corner_radius    = sati.corners(8),
					border           = {width = sati.insets(1), color = sati.RGBA{0.28, 0.34, 0.45, 1}},
					shadow           = {color = sati.RGBA{0, 0, 0, 0.35}, offset = {0, 2}, blur = 6},
				}, sati.id("sb_r", u64(i)), ctx) {
					if sati.box({
						width         = sati.fixed(26),
						height        = sati.fixed(26),
						corner_radius = sati.corners(13),
						color         = sati.RGBA{0.22 + f32(i % 5) * 0.12, 0.52, 0.88, 1},
					}, sati.id("sb_d", u64(i)), ctx) {}
					sati.text("Rich scrolled card row with border, shadow, badge and text", {font = runner.font, font_size = 13, color = {0.92, 0.94, 0.97, 1}}, ctx)
				}
			}
		}

	case .Layers_3D_FX:
		if sati.rich_box({width = sati.grow(), height = sati.grow(), flex_wrap = true, child_gap = 8, cross_gap = 8}, "l3d", ctx) {
			ang := 0.25 + pulse * 4.0
			for i in 0 ..< count {
				if sati.rich_box({
					width = sati.fixed(88), height = sati.fixed(64), alignment = {.Center, .Center},
					color = sati.color_hex(0x4361EE), corner_radius = sati.corners(10),
					transform = {rotate_y = ang, perspective = 480},
					color_filter = {hue_rotate = f32((i * 23) % 360)},
					opacity = 0.9,
				}, sati.id("l3", u64(i)), ctx) {
					sati.text("3D", {font = runner.font, font_size = 12, color = {1, 1, 1, 1}}, ctx)
				}
			}
		}

	case .Blur_Backdrop:
		bg := sati.linear_gradient(45, sati.Gradient_Stop{color = sati.color_hex(0xFF477E), offset = 0}, sati.Gradient_Stop{color = sati.color_hex(0x06D6A0), offset = 1})
		if sati.rich_box({width = sati.grow(), height = sati.grow(), flex_wrap = true, child_gap = 12, cross_gap = 12, padding = sati.insets(12), color = bg}, "bbw", ctx) {
			for i in 0 ..< count {
				if sati.rich_box({
					width = sati.fixed(180), height = sati.fixed(110), alignment = {.Center, .Center},
					color = sati.RGBA{1, 1, 1, 0.18 + pulse}, corner_radius = sati.corners(14),
					backdrop_blur = 14,
				}, sati.id("bb", u64(i)), ctx) {
					sati.text("Glass", {font = runner.font, font_size = 13, color = {1, 1, 1, 1}}, ctx)
				}
			}
		}

	case .Path_2D_Clip:
		if sati.rich_box({width = sati.grow(), height = sati.grow(), flex_wrap = true, child_gap = 6, cross_gap = 6}, "pw", ctx) {
			for i in 0 ..< count {
				if (i & 1) == 0 {
					if sati.box({width = sati.fixed(64), height = sati.fixed(48), color = sati.color_hex(0x1B212A), corner_radius = sati.corners(6)}, sati.id("pf", u64(i)), ctx) {
						sati.draw_path_fill(runner.path_ribbon.verbs[:], sati.RGBA{0.15 + pulse, 0.85, 0.72, 1}, .Non_Zero, ctx = ctx)
					}
				} else {
					if sati.rich_box({width = sati.fixed(48), height = sati.fixed(48), color = sati.RGBA{0.98, 0.4 + pulse, 0.25, 1}, clip_path = runner.path_star.verbs[:]}, sati.id("pc", u64(i)), ctx) {}
				}
			}
		}

	case .Animations:
		kfs := [3]sati.Keyframe{{0, 0.8, sati.Easing.Linear}, {0.5, 1.2, sati.Easing.Linear}, {1, 0.8, sati.Easing.Linear}}
		t_on := (frame_idx & 1) == 0
		acc: f32 = 0
		for i in 0 ..< count {
			switch i % 3 {
			case 0: acc += sati.animate_spring_f32(sati.id("sp", u64(i)), t_on ? 1.0 : 0.0, sati.DEFAULT_SPRING, ctx)
			case 1: acc += sati.animate_eased(sati.id("ez", u64(i)), t_on ? 1.0 : 0.0, 400, .Standard, ctx)
			case:   acc += sati.animate_keyframes(sati.id("kf", u64(i)), kfs[:], 1.5, .Loop, true, ctx)
			}
		}
		sati.text(fmt.tprintf("Active animations: %d (sum=%.1f)", count, acc), {font = runner.font, font_size = 16, color = {1, 1, 1, 1}}, ctx)
	}
}

advance_bench_ui :: proc(ctx: ^sati.Context) {
	if runner.done {
		sati.request_close(ctx)
		return
	}
	for runner.spec_idx < len(BENCH_SPECS) {
		sp := BENCH_SPECS[runner.spec_idx]
		if len(runner.filter) > 0 && !strings.contains(strings.to_lower(sp.name, context.temp_allocator), runner.filter) {
			runner.spec_idx += 1
			continue
		}
		break
	}
	if runner.spec_idx >= len(BENCH_SPECS) {
		runner.done = true
		sati.request_close(ctx)
		return
	}

	sp := BENCH_SPECS[runner.spec_idx]
	tier := Scale_Tier(runner.tier_idx)
	count := sp.counts[runner.tier_idx]

	// Record previous frame's timings (which completed right before this frame began).
	if runner.frame_in > WARMUP_FRAMES {
		st := sati.get_internal_stats(ctx)
		t := st.timings
		wall_us := f64(time.tick_since(runner.frame_t0)) / 1000.0
		runner.sum_wall_us += wall_us
		runner.sum_ui      += t.ui_build_us
		runner.sum_lay     += t.layout_solve_us + t.prepare_geom_us
		runner.sum_wrap    += t.text_wrap_us
		runner.sum_hit     += t.hit_geom_us
		runner.sum_paint   += t.paint_build_us
		runner.sum_collect += t.gpu_collect_us
		runner.sum_backend += t.backend_wall_us
		runner.last_stats   = st
	}

	if runner.frame_in == WARMUP_FRAMES + MEASURE_FRAMES {
		n := f64(MEASURE_FRAMES)
		st := runner.last_stats
		wall_ms := (runner.sum_wall_us / n) / 1000.0
		fps := wall_ms > 0.001 ? 1000.0 / wall_ms : 0
		fmt.printf("%-28s | %-9s (%5d) | %6.2fms (%5.0f FPS) | ui:%5.2f lay:%5.2f wrap:%4.2f hit:%4.2f pnt:%5.2f rnd:%5.2f | cmds:%5d layP:%3d scr:%5dKB\n",
			sp.name, TIER_NAMES[tier], count,
			wall_ms, fps,
			(runner.sum_ui / n) / 1000.0,
			(runner.sum_lay / n) / 1000.0,
			(runner.sum_wrap / n) / 1000.0,
			(runner.sum_hit / n) / 1000.0,
			(runner.sum_paint / n) / 1000.0,
			(runner.sum_backend / n) / 1000.0,
			st.paint_counts.commands,
			st.paint_counts.layer_passes,
			st.frame_scratch_bytes / 1024,
		)

		// Reset accumulators & move to next tier/spec
		runner.sum_wall_us = 0; runner.sum_ui = 0; runner.sum_lay = 0; runner.sum_wrap = 0
		runner.sum_hit = 0; runner.sum_paint = 0; runner.sum_collect = 0; runner.sum_backend = 0
		runner.frame_in = 0
		runner.tier_idx += 1
		if runner.tier_idx >= len(Scale_Tier) {
			runner.tier_idx = 0
			runner.spec_idx += 1
			fmt.println("------------------------------------------------------------------------------------------------------------------------------------------------------------")
		}
		if runner.spec_idx >= len(BENCH_SPECS) {
			runner.done = true
			sati.request_close(ctx)
			return
		}
		sp = BENCH_SPECS[runner.spec_idx]
		tier = Scale_Tier(runner.tier_idx)
		count = sp.counts[runner.tier_idx]
	}

	runner.frame_t0 = time.tick_now()
	emit_bench_scene(sp.kind, count, runner.frame_in, ctx)
	runner.frame_in += 1
	sati.request_frame(ctx)
}

main :: proc() {
	defer cleanup_bench_resources()
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--cpu" {
			runner.use_cpu = true
		} else if os.args[i] == "--filter" && i + 1 < len(os.args) {
			runner.filter = strings.to_lower(os.args[i + 1], context.temp_allocator)
			i += 1
		}
	}

	opts := sati.DEFAULT_WINDOW
	opts.window_flags = {.HIGH_PIXEL_DENSITY}
	opts.fps = .Uncapped
	opts.gpu = runner.use_cpu ? .CPU : .Integrated
	opts.scratch_bytes = 16 * 1024 * 1024 // 16 MB scratch headroom for Humongous 20k-element stress tiers
	opts.app_id = "sati-bench-suite"

	if sati.open_window(advance_bench_ui, "Sati Scale Benchmark Suite", 1280, 800, opts) != .None {
		fmt.eprintln("Failed to open Sati benchmark window")
		return
	}
	init_bench_resources(nil)
	drv, dev := sati.get_gpu_device_info(nil)
	fmt.printf("============================================================================================================================================================\n")
	fmt.printf("SATI SCALE BENCHMARK SUITE  |  Renderer: %s (%s)  |  Viewport: 1280x800  |  Mode: Uncapped (Small / Medium / Large / Humongous)\n", drv, dev)
	fmt.printf("============================================================================================================================================================\n")
	fmt.printf("%-28s | %-17s | %-19s | %-57s | %s\n",
		"Benchmark", "Scale (N)", "Total (FPS)", "Stage Breakdown (ms): ui / lay / wrap / hit / pnt / rnd", "Counts & Scratch")
	fmt.printf("------------------------------------------------------------------------------------------------------------------------------------------------------------\n")
	sati.run()
}
