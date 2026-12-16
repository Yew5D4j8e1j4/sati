package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import sati "../../src"
import SDL "../../vendor/sdl3"

VIEWPORT_W :: 1920
VIEWPORT_H :: 1080

Bench_Point :: struct {
	name:          string,
	suite:         string,
	submode:       string,
	target_boxes:  u64,
	mode:          string, // "cached", "uncached", "cold_cached"
	iters:         int,
	stats:         sati.Internal_Stats,
	total_cpu_us:  f64,
	total_ms:      f64,
}

Bench_Config :: struct {
	out_path:  string,
	gpu_label: string,
}

parse_args :: proc() -> Bench_Config {
	cfg := Bench_Config{
		out_path  = "/home/mommy/.gemini/antigravity/brain/bf9204bf-babf-41c7-a777-76610bc30bf0/scratch/bench_out.json",
		gpu_label = "auto",
	}
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") {
			cfg.out_path = arg[len("--out="):]
		} else if strings.has_prefix(arg, "--gpu=") {
			cfg.gpu_label = arg[len("--gpu="):]
		}
	}
	return cfg
}

init_bench_ctx :: proc(ctx: ^sati.Context, gpu_pref: sati.GPU_Preference) -> bool {
	opts := sati.Window_Options{
		window_flags             = {.HIDDEN},
		gpu                      = gpu_pref,
		fps                      = sati.Frame_Mode.OnDemand,
		allowed_frames_in_flight = 1,
	}
	if err := sati.init("Sati Painter Benchmark", VIEWPORT_W, VIEWPORT_H, opts, ctx = ctx); err != .None {
		fmt.eprintln("bench: init failed:", err)
		return false
	}
	sati.set_benchmark_viewport({VIEWPORT_W, VIEWPORT_H}, ctx)
	return true
}

sum_cpu_us :: proc(t: sati.Frame_Timings) -> f64 {
	return t.ui_build_us + t.layout_solve_us + t.text_wrap_us + t.prepare_geom_us + t.hit_geom_us + t.paint_build_us + t.gpu_collect_us
}

median_f64 :: proc(vals: []f64) -> f64 {
	if len(vals) == 0 {return 0}
	tmp := slice.clone(vals, context.allocator)
	defer delete(tmp, context.allocator)
	slice.sort(tmp)
	n := len(tmp)
	if n % 2 == 1 {return tmp[n / 2]}
	return 0.5 * (tmp[n / 2 - 1] + tmp[n / 2])
}

run_sample :: proc(
	ctx: ^sati.Context,
	suite, name, submode: string,
	target_boxes: u64,
	force_uncached: bool,
	warmup_iters: int,
	measure_iters: int,
	build_fn: proc(ctx: ^sati.Context, target_boxes: u64, frame_idx: int, submode: string),
	results: ^[dynamic]Bench_Point,
	record_cold := false,
) -> bool {
	sati.set_painter_debug({force_uncached = force_uncached}, ctx)
	sati.invalidate_paint_cache(ctx)
	owned_name := strings.clone(name, context.allocator)

	ui_vals := make([]f64, measure_iters, context.allocator)
	defer delete(ui_vals, context.allocator)
	lay_vals := make([]f64, measure_iters, context.allocator)
	defer delete(lay_vals, context.allocator)
	wrap_vals := make([]f64, measure_iters, context.allocator)
	defer delete(wrap_vals, context.allocator)
	geom_vals := make([]f64, measure_iters, context.allocator)
	defer delete(geom_vals, context.allocator)
	hit_vals := make([]f64, measure_iters, context.allocator)
	defer delete(hit_vals, context.allocator)
	paint_vals := make([]f64, measure_iters, context.allocator)
	defer delete(paint_vals, context.allocator)
	col_vals := make([]f64, measure_iters, context.allocator)
	defer delete(col_vals, context.allocator)
	gpu_vals := make([]f64, measure_iters, context.allocator)
	defer delete(gpu_vals, context.allocator)
	tot_vals := make([]f64, measure_iters, context.allocator)
	defer delete(tot_vals, context.allocator)

	frame_idx := 0
	for _ in 0 ..< warmup_iters {
		free_all(context.temp_allocator)
		if !sati.begin_frame(ctx) {return false}
		build_fn(ctx, target_boxes, frame_idx, submode)
		if !sati.end_frame_offscreen(ctx) {return false}
		if frame_idx == 0 && record_cold {
			st := sati.get_internal_stats(ctx)
			cpu := sum_cpu_us(st.timings)
			append(results, Bench_Point{
				name         = strings.clone(owned_name, context.allocator),
				suite        = suite,
				submode      = submode,
				target_boxes = target_boxes,
				mode         = "cold_cached",
				iters        = 1,
				stats        = st,
				total_cpu_us = cpu,
				total_ms     = (cpu + st.timings.gpu_submit_wait_us) / 1000.0,
			})
		}
		frame_idx += 1
	}

	last_stats: sati.Internal_Stats
	for i in 0 ..< measure_iters {
		free_all(context.temp_allocator)
		if !sati.begin_frame(ctx) {return false}
		build_fn(ctx, target_boxes, frame_idx, submode)
		if !sati.end_frame_offscreen(ctx) {return false}
		st := sati.get_internal_stats(ctx)
		last_stats = st
		t := st.timings
		ui_vals[i] = t.ui_build_us
		lay_vals[i] = t.layout_solve_us
		wrap_vals[i] = t.text_wrap_us
		geom_vals[i] = t.prepare_geom_us
		hit_vals[i] = t.hit_geom_us
		paint_vals[i] = t.paint_build_us
		col_vals[i] = t.gpu_collect_us
		gpu_vals[i] = t.gpu_submit_wait_us
		tot_vals[i] = sum_cpu_us(t) + t.gpu_submit_wait_us
		frame_idx += 1
	}

	last_stats.timings = {
		ui_build_us        = median_f64(ui_vals),
		layout_solve_us    = median_f64(lay_vals),
		text_wrap_us       = median_f64(wrap_vals),
		prepare_geom_us    = median_f64(geom_vals),
		hit_geom_us        = median_f64(hit_vals),
		paint_build_us     = median_f64(paint_vals),
		gpu_collect_us     = median_f64(col_vals),
		gpu_submit_wait_us = median_f64(gpu_vals),
	}
	cpu_med := sum_cpu_us(last_stats.timings)
	tot_med := median_f64(tot_vals)

	append(results, Bench_Point{
		name         = owned_name,
		suite        = suite,
		submode      = submode,
		target_boxes = target_boxes,
		mode         = force_uncached ? "uncached" : "cached",
		iters        = measure_iters,
		stats        = last_stats,
		total_cpu_us = cpu_med,
		total_ms     = tot_med / 1000.0,
	})
	return true
}

// Suite A: Dense visible boxes across 1920x1080 (hover 1 cell alternating color each frame)
build_dense_boxes :: proc(ctx: ^sati.Context, target_boxes: u64, frame_idx: int, _submode: string) {
	if sati.box({width = sati.fixed(VIEWPORT_W), height = sati.fixed(VIEWPORT_H), color = sati.RGBA{0.08, 0.08, 0.09, 1}}, "root_a", ctx) {
		cols :: 60
		rows :: 60
		cell_w :: f32(VIEWPORT_W) / cols // 32
		cell_h :: f32(VIEWPORT_H) / rows // 18
		per_layer :: u64(cols * rows)    // 3600

		remaining := target_boxes
		layer_idx := u64(0)
		for remaining > 0 {
			take := min(remaining, per_layer)
			// Topmost layer is fully opaque so pixels terminate early front-to-back cleanly on uncached runs too;
			// lower layers use 0.92 alpha while containers use nil background so all N boxes emit Paint_Rect commands.
			is_top := remaining <= per_layer
			if sati.box({
				width            = sati.fixed(VIEWPORT_W),
				height           = sati.fixed(VIEWPORT_H),
				layout_direction = .TopToBottom,
				floating         = {anchor = .Viewport, target_alignment = {.Start, .Start}, self_alignment = {.Start, .Start}},
			}, sati.id("layer", layer_idx), ctx) {
				row_count := (take + cols - 1) / cols
				for r in 0 ..< row_count {
					row_take := min(take - r * cols, cols)
					if sati.box({width = sati.fixed(VIEWPORT_W), height = sati.fixed(cell_h), layout_direction = .LeftToRight}, sati.id("r", layer_idx * rows + r), ctx) {
						for c in 0 ..< row_take {
							idx := layer_idx * per_layer + r * cols + c
							hovered := idx == target_boxes - 1 && (frame_idx % 2 == 1)
							cr := f32((idx * 17) % 100) / 140.0 + 0.15
							cg := f32((idx * 31) % 100) / 140.0 + 0.15
							cb := f32((idx * 47) % 100) / 140.0 + 0.18
							col := hovered ? sati.RGBA{0.96, 0.78, 0.25, 1} : sati.RGBA{cr, cg, cb, is_top ? f32(1.0) : f32(0.85)}
							_ = sati.box({width = sati.fixed(cell_w), height = sati.fixed(cell_h), color = col}, sati.id("c", idx), ctx)
						}
					}
				}
			}
			remaining -= take
			layer_idx += 1
		}
	}
}

// Suite B: Scrolled list with vertical clip culling across 1920x1080
build_scroll_list :: proc(ctx: ^sati.Context, target_boxes: u64, frame_idx: int, _submode: string) {
	if sati.box({
		width            = sati.fixed(VIEWPORT_W),
		height           = sati.fixed(VIEWPORT_H),
		color            = sati.RGBA{0.09, 0.09, 0.10, 1},
		layout_direction = .TopToBottom,
		clip             = {vertical = true},
		scroll           = {vertical = true},
	}, "scroll_root", ctx) {
		row_h :: f32(28)
		for i in 0 ..< target_boxes {
			hovered := i == 5 && (frame_idx % 2 == 1)
			col := hovered ? sati.RGBA{0.34, 0.56, 0.72, 1} : (i % 2 == 0 ? sati.RGBA{0.16, 0.17, 0.18, 1} : sati.RGBA{0.13, 0.14, 0.15, 1})
			_ = sati.box({width = sati.fixed(VIEWPORT_W), height = sati.fixed(row_h), color = col}, sati.id("sr", i), ctx)
		}
	}
}

REPEATED_LABELS := [?]string{
	"Audio Track 01 — Lead Vocal",
	"Compressor Threshold -18.5 dB",
	"Master Bus Peak -1.2 dBFS",
	"Automation Lane: Filter Cutoff",
	"Video Layer 04 — B-Roll Cut",
	"Keyframe 00:04:12.08 Linear",
	"Reverb Decay 1.84 s / Wet 22%",
	"Sampler Slot 03 — Snare Hit",
}

// Suite C: Text-heavy scaling ("repeated" vs "unique")
build_text_heavy :: proc(ctx: ^sati.Context, target_boxes: u64, frame_idx: int, submode: string) {
	if sati.box({
		width            = sati.fixed(VIEWPORT_W),
		height           = sati.fixed(VIEWPORT_H),
		color            = sati.RGBA{0.10, 0.10, 0.11, 1},
		layout_direction = .TopToBottom,
	}, "text_root", ctx) {
		cols :: 10
		rows := (target_boxes + cols - 1) / cols
		col_w :: f32(VIEWPORT_W) / cols
		row_h :: f32(24)
		emitted := u64(0)
		for r in 0 ..< rows {
			if sati.box({
				width            = sati.fixed(VIEWPORT_W),
				height           = sati.fixed(row_h),
				layout_direction = .LeftToRight,
				floating         = r >= 45 ? sati.Floating_Config{anchor = .Viewport, target_alignment = {.Start, .Start}, self_alignment = {.Start, .Start}, offset = {0, f32((r % 45) * 24)}} : sati.Floating_Config{},
			}, sati.id("tr", r), ctx) {
				for c in 0 ..< cols {
					if emitted >= target_boxes {break}
					idx := emitted
					hovered := idx == 3 && (frame_idx % 2 == 1)
					bg := hovered ? sati.RGBA{0.28, 0.42, 0.56, 1} : sati.RGBA{0.15, 0.15, 0.17, 1}
					if sati.box({width = sati.fixed(col_w), height = sati.fixed(row_h), color = bg, padding = sati.insets(4)}, sati.id("tc", idx), ctx) {
						lbl := submode == "unique" ? fmt.tprintf("Item %05d #%d", idx, idx % 97) : REPEATED_LABELS[idx % len(REPEATED_LABELS)]
						sati.text(lbl, {font_size = 13, color = sati.RGBA{0.88, 0.86, 0.80, 1}}, ctx)
					}
					emitted += 1
				}
			}
		}
	}
}

// Suite D: Blick-style 10,000-element interactive editor timeline scenarios
build_blick_workload :: proc(ctx: ^sati.Context, _target_boxes: u64, frame_idx: int, submode: string) {
	palette := sati.get_palette(ctx)
	scroll_y := submode == "continuous_scroll" ? f32((frame_idx * 14) % 400) : f32(0)

	if sati.box({
		width            = sati.fixed(VIEWPORT_W),
		height           = sati.fixed(VIEWPORT_H),
		color            = sati.RGBA{0.11, 0.11, 0.12, 1},
		layout_direction = .TopToBottom,
	}, "blick_root", ctx) {
		// Top toolbar
		if sati.box({width = sati.grow(), height = sati.fixed(44), color = palette.color_surface, padding = sati.insets(8), layout_direction = .LeftToRight, child_gap = 10, alignment = {y = .Center}}, "toolbar", ctx) {
			hover_btn := submode == "hover_control" && (frame_idx % 2 == 1)
			btn_col := hover_btn ? sati.RGBA{0.35, 0.58, 0.78, 1} : palette.color_surface
			if sati.box({width = sati.fixed(110), height = sati.fixed(28), color = btn_col, corner_radius = sati.corners(5), alignment = {x = .Center, y = .Center}}, "play_btn", ctx) {
				sati.text("Transport", {font_size = 13}, ctx)
			}
			// Search field with optional blinking cursor
			if sati.box({width = sati.fixed(220), height = sati.fixed(28), color = palette.color_recessed, corner_radius = sati.corners(5), padding = sati.insets(6), alignment = {y = .Center}}, "search_box", ctx) {
				sati.text("Timeline Filter", {font_size = 13}, ctx)
				if submode == "blinking_cursor" && (frame_idx % 2 == 1) {
					sati.draw_rect({106, 5, 2, 18}, sati.RGBA{0.95, 0.85, 0.35, 1}, ctx = ctx)
				}
			}
			// Animated shape group preview in corner
			if sati.box({width = sati.fixed(180), height = sati.fixed(32), color = palette.color_recessed, corner_radius = sati.corners(5)}, "sg_badge", ctx) {
				dx := submode == "animated_shape_group" ? f32((frame_idx % 12) * 3) : f32(0)
				if sati.shape_group({
					fill       = sati.RGBA{0.26, 0.62, 0.78, 1},
					outline    = {color = sati.RGBA{0.95, 0.94, 0.90, 1}, width = 1.5},
					outer_glow = {color = sati.RGBA{0.35, 0.8, 0.95, 0.5}, radius = 5},
					shadow     = {color = sati.RGBA{0, 0, 0, 0.45}, offset = {2, 2}, blur = 3},
				}, ctx = ctx) {
					sati.draw_rect({14, 7, 36, 18}, sati.RGBA{}, sati.corners(4), ctx = ctx, op = .Union, smooth_radius = 6)
					sati.draw_circle({52 + dx, 16}, 10, sati.RGBA{}, ctx = ctx, op = .Smooth_Union, smooth_radius = 6)
				}
			}
		}

		// Dense 10,200-element timeline canvas: 60 tracks x 170 clip segments = 10,200 elements (2400px tall)
		if sati.box({
			width            = sati.grow(),
			height           = sati.grow(),
			layout_direction = .TopToBottom,
			clip             = {vertical = true, horizontal = true},
			scroll           = {vertical = true},
		}, "timeline_body", ctx) {
			if scroll_y > 0 {
				_ = sati.box({width = sati.fixed(1), height = sati.fixed(scroll_y)}, "scroll_spacer", ctx)
			}
			tracks :: 60
			clips_per_track :: 170 // 10,200 clips
			clip_w :: f32(48)
			track_h :: f32(40)
			for t in 0 ..< tracks {
				if sati.box({width = sati.fixed(VIEWPORT_W), height = sati.fixed(track_h), layout_direction = .LeftToRight, padding = sati.insets(2)}, sati.id("trk", u64(t)), ctx) {
					for c in 0 ..< clips_per_track {
						idx := u64(t * clips_per_track + c)
						if c < 40 {
							col := (t + c) % 3 == 0 ? sati.RGBA{0.24, 0.42, 0.56, 1} : ((t + c) % 3 == 1 ? sati.RGBA{0.36, 0.48, 0.28, 1} : sati.RGBA{0.52, 0.34, 0.24, 1})
							if sati.box({width = sati.fixed(clip_w - 2), height = sati.fixed(track_h - 4), color = col, corner_radius = sati.corners(4), padding = sati.insets(3)}, sati.id("clp", idx), ctx) {
								if c % 4 == 0 {
									sati.text(REPEATED_LABELS[idx % len(REPEATED_LABELS)], {font_size = 10, color = sati.RGBA{0.92, 0.90, 0.85, 1}}, ctx)
								}
							}
						} else {
							// Keep remaining offscreen horizontal clips in layout cleanly to reach 10,200 elements
							_ = sati.box({width = sati.fixed(clip_w), height = sati.fixed(track_h - 4), color = sati.RGBA{0.2, 0.3, 0.4, 1}}, sati.id("clp", idx), ctx)
						}
					}
				}
			}

			// Optional stress overlay (350 overlapping shapes in one 128x128 region, toggling top color on alternate frames)
			if submode == "tile_overflow_stress" {
				if sati.box({width = sati.fixed(128), height = sati.fixed(128), floating = {anchor = .Viewport, offset = {180, 140}}}, "stress_ovf", ctx) {
					for k in 0 ..< 350 {
						a := k == 349 ? (frame_idx % 2 == 1 ? f32(0.55) : f32(0.35)) : f32(0.05)
						r_col := (k == 349 && frame_idx % 2 == 1) ? f32(0.25) : f32(0.8)
						sati.draw_rect({f32(k % 16), f32((k / 16) % 16), 80, 80}, sati.RGBA{r_col, 0.3 + f32(k % 10) * 0.05, 0.2, a}, sati.corners(6), ctx = ctx)
					}
				}
			}

			// Moving playhead
			if submode == "moving_playhead" {
				px := f32(120 + (frame_idx * 48) % 1600)
				if sati.box({width = sati.fixed(2), height = sati.fixed(VIEWPORT_H - 44), color = sati.RGBA{0.95, 0.32, 0.28, 1}, floating = {anchor = .Viewport, offset = {px, 44}}}, "playhead", ctx) {}
			}

			// Translucent alpha-barrier popup
			if submode == "translucent_popup" {
				op := f32(0.45) + f32(frame_idx % 5) * 0.1
				if sati.box({
					width            = sati.fixed(420),
					height           = sati.fixed(280),
					color            = sati.RGBA{0.18, 0.20, 0.23, 1},
					corner_radius    = sati.corners(10),
					padding          = sati.insets(16),
					layout_direction = .TopToBottom,
					child_gap        = 10,
					opacity          = op,
					floating         = {anchor = .Viewport, offset = {700, 320}},
				}, "popup_ab", ctx) {
					sati.text("Inspector Overlay", {font_size = 18, color = sati.RGBA{1, 1, 1, 1}}, ctx)
					if sati.box({width = sati.grow(), height = sati.fixed(80), color = sati.RGBA{0.25, 0.55, 0.78, 1}, corner_radius = sati.corners(6), padding = sati.insets(10)}, "pop_in", ctx) {
						sati.text("Uniform subtree opacity via shader alpha barrier.", {color = sati.RGBA{1, 1, 1, 1}}, ctx)
					}
				}
			}
		}
	}
}

json_escape :: proc(b: ^strings.Builder, s: string) {
	strings.write_byte(b, '"')
	for ch in transmute([]u8)s {
		switch ch {
		case '"':  strings.write_string(b, "\\\"")
		case '\\': strings.write_string(b, "\\\\")
		case '\n': strings.write_string(b, "\\n")
		case '\r': strings.write_string(b, "\\r")
		case '\t': strings.write_string(b, "\\t")
		case:
			if ch < 0x20 {
				fmt.sbprintf(b, "\\u%04x", ch)
			} else if ch >= 0x80 {
				fmt.sbprintf(b, "\\u%04x", ch)
			} else {
				strings.write_byte(b, ch)
			}
		}
	}
	strings.write_byte(b, '"')
}

write_json_results :: proc(path, gpu_label, driver_name, driver_info: string, points: []Bench_Point) -> bool {
	b := strings.builder_make(context.allocator)
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	strings.write_string(&b, "  \"viewport\": [1920, 1080],\n")
	strings.write_string(&b, "  \"gpu_label\": ")
	json_escape(&b, gpu_label)
	strings.write_string(&b, ",\n  \"driver_name\": ")
	json_escape(&b, driver_name)
	strings.write_string(&b, ",\n  \"driver_info\": ")
	json_escape(&b, driver_info)
	strings.write_string(&b, ",\n  \"points\": [\n")

	for pt, i in points {
		st := pt.stats
		tm := st.timings
		fn := st.font
		at := st.atlas
		pc := st.paint_counts
		mm := st.memory
		pa := st.painter

		fmt.sbprintf(&b, "    {{\n")
		fmt.sbprintf(&b, "      \"suite\": ")
		json_escape(&b, pt.suite)
		fmt.sbprintf(&b, ", \"name\": ")
		json_escape(&b, pt.name)
		fmt.sbprintf(&b, ", \"submode\": ")
		json_escape(&b, pt.submode)
		fmt.sbprintf(&b, ", \"mode\": ")
		json_escape(&b, pt.mode)
		fmt.sbprintf(&b, ", \"target_boxes\": %d, \"iters\": %d,\n", pt.target_boxes, pt.iters)
		fmt.sbprintf(&b, "      \"total_cpu_us\": %.3f, \"total_ms\": %.4f,\n", pt.total_cpu_us, pt.total_ms)
		fmt.sbprintf(&b, "      \"timings\": {{\"ui_build_us\": %.3f, \"layout_solve_us\": %.3f, \"text_wrap_us\": %.3f, \"prepare_geom_us\": %.3f, \"hit_geom_us\": %.3f, \"paint_build_us\": %.3f, \"gpu_collect_us\": %.3f, \"gpu_submit_wait_us\": %.3f}},\n",
			tm.ui_build_us, tm.layout_solve_us, tm.text_wrap_us, tm.prepare_geom_us, tm.hit_geom_us, tm.paint_build_us, tm.gpu_collect_us, tm.gpu_submit_wait_us)
		fmt.sbprintf(&b, "      \"ui\": {{\"elements_total\": %d, \"layout_roots\": %d, \"clips_count\": %d, \"layers_count\": %d, \"id_map_entries\": %d, \"element_states_count\": %d, \"frame_scratch_bytes\": %d, \"frame_scratch_blocks\": %d, \"text_scratch_bytes\": %d, \"text_scratch_blocks\": %d, \"element_state_bytes\": %d}},\n",
			st.elements_total, st.layout_roots, st.clips_count, st.layers_count, st.id_map_entries, st.element_states_count,
			st.frame_scratch_bytes, st.frame_scratch_blocks, st.text_scratch_bytes, st.text_scratch_blocks, st.element_state_bytes)
		fmt.sbprintf(&b, "      \"text\": {{\"text_elements\": %d, \"text_lines\": %d, \"text_glyphs\": %d, \"run_cache_entries\": %d, \"font_instances\": %d, \"shape_calls\": %d, \"measure_calls\": %d, \"position_calls\": %d, \"cache_hits\": %d, \"cache_misses\": %d, \"cache_evictions\": %d, \"editable_calls\": %d}},\n",
			st.text_elements, st.text_lines, st.text_glyphs, st.run_cache_entries, st.font_instances,
			fn.shape_calls, fn.measure_calls, fn.position_calls, fn.cache_hits, fn.cache_misses, fn.cache_evictions, fn.editable_calls)
		fmt.sbprintf(&b, "      \"atlas\": {{\"glyph_lookups\": %d, \"glyph_cache_hits\": %d, \"glyph_rasterizations\": %d, \"atlas_uploads\": %d, \"atlas_pages\": %d, \"atlas_glyphs_cached\": %d, \"atlas_used_height_px\": %d}},\n",
			at.glyph_lookups, at.glyph_cache_hits, at.glyph_rasterizations, at.atlas_uploads, at.atlas_pages, at.atlas_glyphs_cached, at.atlas_used_height_px)
		fmt.sbprintf(&b, "      \"paint\": {{\"commands\": %d, \"gradients\": %d, \"overlay_nodes\": %d, \"clip_nodes\": %d, \"polyline_points\": %d, \"layer_passes\": %d, \"opaque_backdrop\": %s}},\n",
			pc.commands, pc.gradients, pc.overlay_nodes, pc.clip_nodes, pc.polyline_points, pc.layer_passes, pc.opaque_backdrop ? "true" : "false")
		fmt.sbprintf(&b, "      \"memory\": {{\"gpu_commands\": %d, \"gpu_command_bytes\": %d, \"gpu_aux_vec4s\": %d, \"gpu_aux_bytes\": %d, \"gpu_chunks\": %d, \"coarse_bitset_bytes\": %d, \"tile_list_bytes\": %d, \"tile_meta_bytes\": %d, \"tile_hash_bytes\": %d, \"dirty_tiles_bytes\": %d, \"vram_compute_bytes\": %d}},\n",
			mm.gpu_commands, mm.gpu_command_bytes, mm.gpu_aux_vec4s, mm.gpu_aux_bytes, mm.gpu_chunks,
			mm.coarse_bitset_bytes, mm.tile_list_bytes, mm.tile_meta_bytes, mm.tile_hash_bytes, mm.dirty_tiles_bytes, mm.vram_compute_bytes)
		fmt.sbprintf(&b, "      \"painter\": {{\"tiles_total\": %d, \"tiles_painted\": %d, \"tiles_cached\": %d, \"tile_overflows\": %d, \"commands_count\": %d, \"whole_frame_skipped\": %s, \"cache_hit_ratio\": %.6f}}\n",
			pa.tiles_total, pa.tiles_painted, pa.tiles_cached, pa.tile_overflows, pa.commands_count, pa.whole_frame_skipped ? "true" : "false", pa.cache_hit_ratio)
		fmt.sbprintf(&b, "    }}%s\n", i + 1 < len(points) ? "," : "")
	}

	strings.write_string(&b, "  ]\n}\n")
	err := os.write_entire_file(path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintln("bench: failed to write output JSON:", path, err)
		return false
	}
	return true
}

main :: proc() {
	cfg := parse_args()
	gpu_pref := sati.GPU_Preference.Default
	if strings.contains(cfg.gpu_label, "cpu") || strings.contains(cfg.gpu_label, "CPU") {
		gpu_pref = .CPU
	} else if strings.contains(cfg.gpu_label, "radeon") || strings.contains(cfg.gpu_label, "AMD") {
		gpu_pref = .Integrated
	} else if strings.contains(cfg.gpu_label, "nvidia") || strings.contains(cfg.gpu_label, "NVIDIA") {
		gpu_pref = .Discrete
	}

	results: [dynamic]Bench_Point
	defer {
		for pt in results {delete(pt.name, context.allocator)}
		delete(results)
	}

	drv_name, drv_info: string
	defer {
		delete(drv_name, context.allocator)
		delete(drv_info, context.allocator)
	}

	// Run Suite A: Dense Visible Boxes (100 -> 1,000,000)
	fmt.println("Running Suite A: Dense Visible Boxes (100 -> 1,000,000)...")
	{
		ctx: sati.Context
		if !init_bench_ctx(&ctx, gpu_pref) {os.exit(1)}
		defer sati.deinit(&ctx)
		if gpu_pref == .CPU {
			drv_name = strings.clone("cpu", context.allocator)
			drv_info = strings.clone("Odin SIMD + 64x64 Dirty Tiles", context.allocator)
		} else {
			dn, di := sati.get_gpu_device_info(&ctx)
			drv_name = strings.clone(dn, context.allocator)
			drv_info = strings.clone(di, context.allocator)
		}
		fmt.printf("  Device: %s | %s\n", drv_name, drv_info)

		counts := [?]u64{100, 500, 1_000, 5_000, 10_000, 30_000, 50_000, 100_000, 250_000, 500_000, 1_000_000}
		for n in counts {
			warm := n >= 250_000 ? 2 : (n >= 50_000 ? 3 : 5)
			for mode_uncached in ([2]bool{false, true}) {
			label := fmt.aprintf("dense_%d", n)
			defer delete(label)
				if !run_sample(&ctx, "dense_visible", label, "hover_1", n, mode_uncached, 2, warm, build_dense_boxes, &results) {
					fmt.eprintln("Suite A failed at", n)
					os.exit(1)
				}
			}
			c := results[len(results) - 2]
			u := results[len(results) - 1]
			fmt.printf("  n=%-9d | cached: %7.2f ms (gpu=%6.2f ms, tiles=%4d/%d, ovf=%d) | uncached: %7.2f ms (gpu=%6.2f ms)\n",
				n, c.total_ms, c.stats.timings.gpu_submit_wait_us / 1000.0, c.stats.painter.tiles_painted, c.stats.painter.tiles_total, c.stats.painter.tile_overflows,
				u.total_ms, u.stats.timings.gpu_submit_wait_us / 1000.0)
		}
	}

	// Run Suite B: Clip-Culled Scroll List (100 -> 1,000,000)
	fmt.println("Running Suite B: Clip-Culled Scroll List (100 -> 1,000,000)...")
	{
		ctx: sati.Context
		if !init_bench_ctx(&ctx, gpu_pref) {os.exit(1)}
		defer sati.deinit(&ctx)

		counts := [?]u64{100, 1_000, 5_000, 10_000, 30_000, 100_000, 250_000, 500_000, 1_000_000}
		for n in counts {
			warm := n >= 250_000 ? 2 : 5
			for mode_uncached in ([2]bool{false, true}) {
				label := fmt.aprintf("scroll_%d", n)
				defer delete(label)
				if !run_sample(&ctx, "scroll_culled", label, "hover_visible", n, mode_uncached, 2, warm, build_scroll_list, &results) {
					fmt.eprintln("Suite B failed at", n)
					os.exit(1)
				}
			}
			c := results[len(results) - 2]
			u := results[len(results) - 1]
			fmt.printf("  n=%-9d | elems=%-7d cmds=%-4d | cached: %6.2f ms | uncached: %6.2f ms\n",
				n, c.stats.elements_total, c.stats.paint_counts.commands, c.total_ms, u.total_ms)
		}
	}

	// Run Suite C: Text-Heavy Scaling (100 -> 30,000, repeated vs unique)
	fmt.println("Running Suite C: Text-Heavy UI Scaling (100 -> 30,000)...")
	for submode in ([2]string{"repeated", "unique"}) {
		counts := [?]u64{100, 500, 1_000, 2_500, 5_000, 10_000, 30_000}
		for n in counts {
			// Fresh context per point so cold_cached vs warm_cached Font/Atlas growth are isolated cleanly!
			ctx: sati.Context
			if !init_bench_ctx(&ctx, gpu_pref) {os.exit(1)}
			warm := n >= 10_000 ? 2 : 4
			label := fmt.aprintf("text_%s_%d", submode, n)
			defer delete(label)
			ok := run_sample(&ctx, "text_heavy", label, submode, n, false, 2, warm, build_text_heavy, &results, record_cold = true) &&
			      run_sample(&ctx, "text_heavy", label, submode, n, true, 1, warm, build_text_heavy, &results)
			sati.deinit(&ctx)
			if !ok {
				fmt.eprintln("Suite C failed at", submode, n)
				os.exit(1)
			}
			c := results[len(results) - 2]
			u := results[len(results) - 1]
			fmt.printf("  %-8s n=%-6d | runs=%-6d glyphs=%-7d hits=%-6d misses=%-6d | cached: %6.2f ms | uncached: %6.2f ms\n",
				submode, n, c.stats.run_cache_entries, c.stats.text_glyphs, c.stats.font.cache_hits, c.stats.font.cache_misses, c.total_ms, u.total_ms)
		}
	}

	// Run Suite D: Blick-Style 10,000-element Timeline Workloads
	fmt.println("Running Suite D: Blick-Style Workloads (10,000 elements)...")
	{
		ctx: sati.Context
		if !init_bench_ctx(&ctx, gpu_pref) {os.exit(1)}
		defer sati.deinit(&ctx)

		workloads := [?]string{
			"idle_identical",
			"hover_control",
			"blinking_cursor",
			"moving_playhead",
			"translucent_popup",
			"animated_shape_group",
			"continuous_scroll",
			"tile_overflow_stress",
		}
		for w in workloads {
			for mode_uncached in ([2]bool{false, true}) {
				warmup := w == "idle_identical" ? 2 : 2
				// For idle_identical, keep frame content unchanged across warmup + measure!
				ok := run_sample(&ctx, "blick_workloads", w, w, 10_000, mode_uncached, warmup, 5, build_blick_workload, &results)
				if !ok {
					fmt.eprintln("Suite D failed at", w)
					os.exit(1)
				}
			}
			c := results[len(results) - 2]
			u := results[len(results) - 1]
			fmt.printf("  %-22s | cached: %6.2f ms (gpu=%5.2f ms, tiles=%4d/%d, skip=%v) | uncached: %6.2f ms (gpu=%5.2f ms)\n",
				w, c.total_ms, c.stats.timings.gpu_submit_wait_us / 1000.0, c.stats.painter.tiles_painted, c.stats.painter.tiles_total, c.stats.painter.whole_frame_skipped,
				u.total_ms, u.stats.timings.gpu_submit_wait_us / 1000.0)
		}
	}

	// Run Suite E: Qt tst_qpainter-inspired 2D Primitives (1,000 primitives @ 1920x1080)
	fmt.println("Running Suite E: Qt-Inspired 2D Primitives (1,000 primitives)...")
	{
		ctx: sati.Context
		if !init_bench_ctx(&ctx, gpu_pref) {os.exit(1)}
		defer sati.deinit(&ctx)

		prim_cases := [?]string{
			"fill_rects_1000",
			"rounded_rects_1000",
			"gradients_1000",
			"lines_1000",
			"circles_1000",
		}
		for pc in prim_cases {
			for mode_uncached in ([2]bool{false, true}) {
				ok := run_sample(&ctx, "primitives_qt", pc, pc, 1_000, mode_uncached, 2, 5, build_qt_primitives, &results)
				if !ok {
					fmt.eprintln("Suite E failed at", pc)
					os.exit(1)
				}
			}
			c := results[len(results) - 2]
			u := results[len(results) - 1]
			fmt.printf("  %-22s | cached: %6.2f ms (exec=%5.2f ms) | uncached: %6.2f ms (exec=%5.2f ms)\n",
				pc, c.total_ms, c.stats.timings.gpu_submit_wait_us / 1000.0, u.total_ms, u.stats.timings.gpu_submit_wait_us / 1000.0)
		}
	}

	_ = SDL.GetTicks()
	if !write_json_results(cfg.out_path, cfg.gpu_label, drv_name, drv_info, results[:]) {
		os.exit(1)
	}
	fmt.printf("Saved %d benchmark records to %s\n", len(results), cfg.out_path)
}

build_qt_primitives :: proc(ctx: ^sati.Context, n: u64, frame_idx: int, submode: string) {
	bg := sati.RGBA{0.93, 0.94, 0.95, 1.0}
	if sati.box({width = sati.fixed(VIEWPORT_W), height = sati.fixed(VIEWPORT_H), color = bg}, "prim-root", ctx) {
		count := int(n)
		// Deterministic pseudo-random layout matching Qt tst_qpainter 1000-primitive fills/strokes.
		seed: u32 = 0x12345678
		next_u32 :: proc(s: ^u32) -> u32 {
			s^ = s^ * 1664525 + 1013904223
			return s^
		}
		for i in 0..<count {
			x := f32(next_u32(&seed) % (VIEWPORT_W - 140)) + 10
			y := f32(next_u32(&seed) % (VIEWPORT_H - 90)) + 10
			w := f32(20 + next_u32(&seed) % 100)
			h := f32(16 + next_u32(&seed) % 64)
			r := f32(next_u32(&seed) % 200) / 255.0
			g := f32(next_u32(&seed) % 200) / 255.0
			b := f32(next_u32(&seed) % 200) / 255.0
			a: f32 = (i == 0 && (frame_idx & 1) == 1) ? 0.95 : 0.72
			col := sati.RGBA{r, g, b, a}

			switch submode {
			case "fill_rects_1000":
				sati.draw_rect({x, y, w, h}, col, ctx = ctx)
			case "rounded_rects_1000":
				sati.draw_rect({x, y, w, h}, col, radii = sati.corners(8), ctx = ctx)
			case "gradients_1000":
				grad := sati.linear_gradient(180, {col, 0.0}, {sati.RGBA{b, r, g, a}, 1.0})
				sati.draw_rect({x, y, w, h}, grad, radii = sati.corners(6), ctx = ctx)
			case "lines_1000":
				thick: f32 = (i % 2 == 0) ? 1.0 : 2.5
				sati.draw_line({x, y}, {x + w, y + h}, col, thick, cap = (i % 2 != 0), ctx = ctx)
			case "circles_1000":
				rad := min(w, h) * 0.5
				sati.draw_circle({x + rad, y + rad}, rad, col, ctx = ctx)
				sati.draw_ring({x + rad, y + rad}, rad, sati.RGBA{0.1, 0.1, 0.1, 0.85}, 1.5, ctx = ctx)
			}
		}
	}
}
