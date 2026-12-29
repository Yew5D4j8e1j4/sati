package main

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:time"
import sati "../../src"
import kde "../../src/widgets/kde"

Bench_Tab :: enum {
	Table_10K,
	Waveforms,
	Heavy_Controls,
	Telemetry,
}

BENCH_TABS_INIT := [4]kde.KDE_Tab{
	{key = u64(Bench_Tab.Table_10K),      label = "10,000-row table", width = 140},
	{key = u64(Bench_Tab.Waveforms),      label = "Live waveforms",   width = 125},
	{key = u64(Bench_Tab.Heavy_Controls), label = "200+ controls",    width = 120},
	{key = u64(Bench_Tab.Telemetry),      label = "Telemetry",        width = 96},
}

Frame_Sample :: struct {
	frame_idx:          u64,
	inter_frame_us:     f64,
	prepare_us:         f64,
	ui_build_us:        f64,
	layout_solve_us:    f64,
	text_wrap_us:       f64,
	prepare_geom_us:    f64,
	hit_geom_us:        f64,
	paint_build_us:     f64,
	dirty_hash_us:      f64,
	acquire_us:         f64,
	gpu_collect_us:     f64,
	gpu_submit_wait_us: f64,
	cpu_raster_us:      f64,
	present_us:         f64,
	backend_wall_us:    f64,
	post_present_us:    f64,
	total_us:           f64,
	unaccounted_us:     f64,
	damage_pct:         f64,
	paint_clip_pct:     f64,
	full_paint:         bool,
	render_result:      sati.Render_Result,
	events_in_batch:    u32,
	pointer_moves:      u32,
	dropped_stale:      bool,
	elements:           u64,
	commands:           u64,
	gradients:          u64,
	clip_nodes:         u64,
	polyline_points:    u64,
	layer_passes:       u64,
	text_glyphs:        u64,
	font_shape_calls:   u64,
	font_cache_hits:    u64,
	font_cache_misses:  u64,
	scratch_bytes:      u64,
	win_w:              i32,
	win_h:              i32,
}

BENCH_RING_CAP :: 240
BENCH_HEAVY_ROWS :: 40
BENCH_TABLE_ROWS :: 10000

Bench_State :: struct {
	tabs:              [4]kde.KDE_Tab,
	selected_tab:      u64,
	table_selected:    int,
	table_auto_scroll: kde.KDE_Check_State,
	table_virtualized: kde.KDE_Check_State,
	table_auto_row:    int,
	wave_running:      bool,
	wave_phase:        f32,
	heavy_split_w:     f32,
	heavy_checks:      [BENCH_HEAVY_ROWS]kde.KDE_Check_State,
	heavy_sliders:     [BENCH_HEAVY_ROWS]i32,
	heavy_clicks:      [BENCH_HEAVY_ROWS]int,
	outline_bd:        [1]sati.Border,
	last_frame_tick:   time.Tick,
	has_last_tick:     bool,
	has_drawn:         bool,
	frame_counter:     u64,
	ring:              [BENCH_RING_CAP]Frame_Sample,
	ring_count:        int,
	ring_head:         int,
	prev_font_hits:    u64,
	prev_font_misses:  u64,
	prev_font_shapes:  u64,
	// CSV recording
	csv_path:          string,
	csv_file:          ^os.File,
	csv_recording:     bool,
	csv_written:       u64,
	csv_target_frames: u64,
	csv_done:          bool,
}

bench: Bench_State

bench_init :: proc() {
	bench.tabs = BENCH_TABS_INIT
	if bench.selected_tab == 0 {
		bench.selected_tab = u64(Bench_Tab.Table_10K)
	}
	bench.wave_running = true
	bench.table_virtualized = .On
	bench.heavy_split_w = 240
	for i in 0 ..< BENCH_HEAVY_ROWS {
		bench.heavy_checks[i] = (i % 3) == 0 ? .On : .Off
		bench.heavy_sliders[i] = i32((i * 17) % 100)
	}
}

bench_destroy :: proc() {
	bench_stop_csv()
}

bench_start_csv :: proc(path: string, target_frames: u64 = 0) -> bool {
	bench_stop_csv()
	f, err := os.open(path, {.Write, .Create, .Trunc}, os.Permissions_Default_File)
	if err != nil {
		fmt.eprintln("Could not open telemetry CSV:", path, err)
		return false
	}
	header := "frame,inter_frame_us,backend,page,tab,win_w,win_h,prepare_us,ui_build_us,layout_solve_us,text_wrap_us,prepare_geom_us,hit_geom_us,paint_build_us,dirty_hash_us,acquire_us,gpu_collect_us,gpu_submit_wait_us,cpu_raster_us,present_us,backend_wall_us,post_present_us,total_us,unaccounted_us,damage_pct,paint_clip_pct,full_paint,render_result,events,pmoves,dropped_stale,elements,commands,gradients,clip_nodes,polyline_points,layer_passes,text_glyphs,font_shapes,font_hits,font_misses,scratch_bytes\n"
	_, _ = os.write_string(f, header)
	bench.csv_file = f
	bench.csv_path = path
	bench.csv_recording = true
	bench.csv_written = 0
	bench.csv_target_frames = target_frames
	bench.csv_done = false
	return true
}

bench_stop_csv :: proc() {
	if bench.csv_file != nil {
		_ = os.close(bench.csv_file)
		bench.csv_file = nil
	}
	bench.csv_recording = false
}

bench_record_frame :: proc(ctx: ^sati.Context) {
	now := time.tick_now()
	inter_us := f64(0)
	if bench.has_last_tick {
		inter_us = f64(time.tick_since(bench.last_frame_tick)) / 1000.0
	}
	bench.last_frame_tick = now
	bench.has_last_tick = true

	st := sati.get_internal_stats(ctx)
	t := st.timings
	pc := st.paint_counts
	win_sz, _ := sati.get_window_size(ctx)

	d_shapes := st.font.shape_calls >= bench.prev_font_shapes ? st.font.shape_calls - bench.prev_font_shapes : 0
	d_hits   := st.font.cache_hits >= bench.prev_font_hits ? st.font.cache_hits - bench.prev_font_hits : 0
	d_misses := st.font.cache_misses >= bench.prev_font_misses ? st.font.cache_misses - bench.prev_font_misses : 0
	bench.prev_font_shapes = st.font.shape_calls
	bench.prev_font_hits = st.font.cache_hits
	bench.prev_font_misses = st.font.cache_misses

	backend_sub := t.dirty_hash_us + t.acquire_us + t.gpu_collect_us + t.gpu_submit_wait_us + t.cpu_raster_us + t.present_us
	unaccounted := t.backend_wall_us - backend_sub
	total := t.prepare_us + t.ui_build_us + t.layout_solve_us + t.text_wrap_us +
	         t.prepare_geom_us + t.hit_geom_us + t.paint_build_us + t.backend_wall_us + t.post_present_us
	res := t.render_result.? or_else .Unchanged

	sample := Frame_Sample{
		frame_idx          = bench.frame_counter,
		inter_frame_us     = inter_us,
		prepare_us         = t.prepare_us,
		ui_build_us        = t.ui_build_us,
		layout_solve_us    = t.layout_solve_us,
		text_wrap_us       = t.text_wrap_us,
		prepare_geom_us    = t.prepare_geom_us,
		hit_geom_us        = t.hit_geom_us,
		paint_build_us     = t.paint_build_us,
		dirty_hash_us      = t.dirty_hash_us,
		acquire_us         = t.acquire_us,
		gpu_collect_us     = t.gpu_collect_us,
		gpu_submit_wait_us = t.gpu_submit_wait_us,
		cpu_raster_us      = t.cpu_raster_us,
		present_us         = t.present_us,
		backend_wall_us    = t.backend_wall_us,
		post_present_us    = t.post_present_us,
		total_us           = total,
		unaccounted_us     = unaccounted,
		damage_pct         = t.damage_area_pct,
		paint_clip_pct     = t.paint_clip_pct,
		full_paint         = t.full_paint,
		render_result      = res,
		events_in_batch    = t.events_in_batch,
		pointer_moves      = t.pointer_moves,
		dropped_stale      = t.dropped_stale,
		elements           = st.elements_total,
		commands           = pc.commands,
		gradients          = pc.gradients,
		clip_nodes         = pc.clip_nodes,
		polyline_points    = pc.polyline_points,
		layer_passes       = pc.layer_passes,
		text_glyphs        = st.text_glyphs,
		font_shape_calls   = d_shapes,
		font_cache_hits    = d_hits,
		font_cache_misses  = d_misses,
		scratch_bytes      = st.frame_scratch_bytes,
		win_w              = win_sz.x,
		win_h              = win_sz.y,
	}
	bench.frame_counter += 1
	bench.ring[bench.ring_head] = sample
	bench.ring_head = (bench.ring_head + 1) % BENCH_RING_CAP
	if bench.ring_count < BENCH_RING_CAP {bench.ring_count += 1}

	if bench.csv_recording && bench.csv_file != nil {
		drv, _ := sati.get_gpu_device_info(ctx)
		line := fmt.tprintf(
			"%d,%.1f,%s,%s,%s,%d,%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			sample.frame_idx, sample.inter_frame_us, drv, PAGE_NAMES[g.page], Bench_Tab(bench.selected_tab),
			sample.win_w, sample.win_h,
			sample.prepare_us, sample.ui_build_us, sample.layout_solve_us, sample.text_wrap_us,
			sample.prepare_geom_us, sample.hit_geom_us, sample.paint_build_us,
			sample.dirty_hash_us, sample.acquire_us, sample.gpu_collect_us, sample.gpu_submit_wait_us,
			sample.cpu_raster_us, sample.present_us, sample.backend_wall_us, sample.post_present_us,
			sample.total_us, sample.unaccounted_us,
			sample.damage_pct, sample.paint_clip_pct, sample.full_paint ? 1 : 0, sample.render_result,
			sample.events_in_batch, sample.pointer_moves, sample.dropped_stale ? 1 : 0,
			sample.elements, sample.commands, sample.gradients, sample.clip_nodes,
			sample.polyline_points, sample.layer_passes, sample.text_glyphs,
			sample.font_shape_calls, sample.font_cache_hits, sample.font_cache_misses, sample.scratch_bytes,
		)
		_, _ = os.write_string(bench.csv_file, line)
		bench.csv_written += 1
		if bench.csv_target_frames > 0 && bench.csv_written >= bench.csv_target_frames {
			bench_stop_csv()
			bench.csv_done = true
		}
	}
}

bench_pct :: proc(vals: []f64, p: f64) -> f64 {
	if len(vals) == 0 {return 0}
	tmp := make([]f64, len(vals), context.temp_allocator)
	copy(tmp, vals)
	slice.sort(tmp)
	idx := clamp(int(math.round((p / 100.0) * f64(len(tmp) - 1))), 0, len(tmp) - 1)
	return tmp[idx]
}

draw_benchmarks :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	kde.kde_tabs(bench.tabs[:], &bench.selected_tab, g.style, {handle_ctrl_tab = true}, "bench-tabs", ctx)
	if !sati.open_box({
		width            = sati.grow(),
		height           = sati.grow(),
		color            = p.group,
		padding          = sati.insets(10),
		child_gap        = 8,
		border           = {width = sati.insets(1), color = p.outline},
		corner_radius    = sati.corners(3),
		layout_direction = .TopToBottom,
	}, "bench-pane", ctx) {return}
	defer sati.close_box(ctx)

	switch Bench_Tab(bench.selected_tab) {
	case .Table_10K:      draw_bench_table_10k(ctx)
	case .Waveforms:      draw_bench_waveforms(ctx)
	case .Heavy_Controls: draw_bench_heavy_controls(ctx)
	case .Telemetry:      draw_bench_telemetry(ctx)
	}
}

draw_bench_table_10k :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	active_accent := kde.kde_active_accent(p, ctx)
	hi_ink := kde.kde_highlighted_text_color(p, active_accent)

	if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight, child_gap = 12, alignment = {y = .Center}}, "bt-hdr", ctx) {
		is_virt := bench.table_virtualized == .On
		row_total := is_virt ? BENCH_TABLE_ROWS : 2000
		label(fmt.tprintf(is_virt ? "Virtualized table: %d rows (only visible rows built)" : "Full unvirtualized table: %d rows (tests paint/render culling)", row_total), ctx)
		sati.box({width = sati.grow()}, "bt-sp", ctx)
		kde.kde_check("Virtualized", &bench.table_virtualized, g.style, id = "bt-virt", ctx = ctx)
		kde.kde_check("Auto-scroll", &bench.table_auto_scroll, g.style, id = "bt-auto", ctx = ctx)
	}

	col_w := [6]f32{80, 110, 80, 80, 80, 0}
	col_names := [6]string{"Bed", "Patient", "HR (bpm)", "SpO2 (%)", "RR (/m)", "Notes"}
	if sati.box({
		width            = sati.grow(),
		height           = sati.fixed(26),
		color            = p.button,
		border           = {width = sati.insets(1), color = p.outline},
		padding          = {left = 8, right = 8},
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	}, "bt-cols", ctx) {
		for name, ci in col_names {
			w := col_w[ci] > 0 ? sati.fixed(col_w[ci]) : sati.grow()
			if sati.box({width = w, height = sati.grow(), alignment = {y = .Center}}, fmt.tprintf("bt-ch-%d", ci), ctx) {
				kde.kde_text(name, g.style, ctx, p.ink, bold = true)
			}
		}
	}

	ROW_H :: f32(26)
	bench.outline_bd[0] = {width = sati.insets(1), color = p.outline}
	sp_cfg := sati.Scroll_Pane_Config{
		width             = sati.grow(),
		height            = sati.grow(),
		color             = p.view,
		border            = bench.outline_bd[0],
		layout_direction  = .TopToBottom,
		clip              = {vertical = true, horizontal = true},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = sati.DEFAULT_SCROLLBAR,
	}
	if sati.open_scroll_pane(sp_cfg, "bt-scroll", ctx) {
		defer sati.close_scroll_pane(sp_cfg, ctx)
		// open_scroll_pane already applied scrollbar drag input to the viewport, so info.offset.y
		// is 100% up-to-date on this exact frame (no disappearing rows during fast scrollbar drag!).
		info := sati.get_scroll_info({}, ctx)
		is_virt := bench.table_virtualized == .On
		total_rows := is_virt ? BENCH_TABLE_ROWS : 2000
		view_h := info.viewport.y > 0 ? info.viewport.y : 420
		scroll_y := info.offset.y
		if bench.table_auto_scroll == .On {
			bench.table_auto_row = (bench.table_auto_row + 3) % max(total_rows - 30, 1)
			scroll_y = f32(bench.table_auto_row) * ROW_H
			sati.set_scroll_offset({0, scroll_y}, {}, ctx)
			sati.request_frame(ctx)
		}

		first_row := is_virt ? clamp(int(math.floor(scroll_y / ROW_H)), 0, total_rows - 1) : 0
		vis_count := int(math.ceil(view_h / ROW_H)) + 2
		last_row := is_virt ? min(total_rows, first_row + vis_count) : total_rows

		if first_row > 0 {
			sati.box({width = sati.grow(), height = sati.fixed(f32(first_row) * ROW_H)}, "bt-top-sp", ctx)
		}
		for row in first_row ..< last_row {
			selected := bench.table_selected == row
			bg := selected ? active_accent : ((row % 2) == 1 ? p.group : p.view)
			fg := selected ? hi_ink : p.ink
			opened := sati.open_box({}, sati.ID(fmt.tprintf("bt-r-%d", row)), ctx)
			if !opened {continue}
			resp := sati.interact({}, {}, ctx)
			if resp.pressed || resp.activated {bench.table_selected = row}
			if sati.configure_box({
				width            = sati.grow(),
				height           = sati.fixed(ROW_H),
				color            = bg,
				padding          = {left = 8, right = 8},
				layout_direction = .LeftToRight,
				alignment        = {y = .Center},
			}, ctx) {
				hr := 72 + ((row * 13) % 58)
				spo2 := 95 + ((row * 7) % 5)
				rr := 14 + ((row * 5) % 14)
				cells := [6]string{
					fmt.tprintf("PICU-%02d", (row % 32) + 1),
					fmt.tprintf("PT-%05d", 10000 + row),
					fmt.tprintf("%d", hr),
					fmt.tprintf("%d%%", spo2),
					fmt.tprintf("%d", rr),
					(row % 7) == 0 ? "Monitoring active" : "Stable baseline",
				}
				for txt, ci in cells {
					w := col_w[ci] > 0 ? sati.fixed(col_w[ci]) : sati.grow()
					if sati.box({width = w, height = sati.grow(), alignment = {y = .Center}}, fmt.tprintf("bt-c-%d-%d", row, ci), ctx) {
						kde.kde_text(txt, g.style, ctx, fg)
					}
				}
			}
			sati.close_box(ctx)
		}
		if last_row < total_rows {
			sati.box({width = sati.grow(), height = sati.fixed(f32(total_rows - last_row) * ROW_H)}, "bt-bot-sp", ctx)
		}
	}
}

draw_bench_waveforms :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight, child_gap = 12, alignment = {y = .Center}}, "bw-hdr", ctx) {
		label("4-channel continuous vector waveforms (720 polyline vertices/frame)", ctx)
		sati.box({width = sati.grow()}, "bw-sp", ctx)
		if kde.kde_button(bench.wave_running ? "Pause" : "Resume", g.style, {}, "bw-toggle", ctx) {
			bench.wave_running = !bench.wave_running
		}
	}

	if bench.wave_running {
		bench.wave_phase += 0.045
		sati.request_frame(ctx)
	}

	Channel :: struct {
		name:  string,
		value: string,
		color: sati.RGBA,
		kind:  int,
	}
	channels := [4]Channel{
		{"ECG Lead II", "88 bpm",  {0.12, 0.78, 0.35, 1.0}, 0},
		{"Pleth SpO2",  "99 %",    {0.15, 0.68, 0.95, 1.0}, 1},
		{"Respiration", "18 /min", {0.95, 0.72, 0.15, 1.0}, 2},
		{"Arterial BP", "112/68",  {0.92, 0.28, 0.32, 1.0}, 3},
	}

	PTS :: 180
	pts: [PTS][2]f32
	for ch, ci in channels {
		if sati.open_box({
			width            = sati.grow(),
			height           = sati.grow(),
			color            = {0.06, 0.08, 0.10, 1.0},
			border           = {width = sati.insets(1), color = p.outline},
			corner_radius    = sati.corners(3),
			padding          = sati.insets(8),
			layout_direction = .LeftToRight,
			child_gap        = 10,
		}, fmt.tprintf("bw-ch-%d", ci), ctx) {
			defer sati.close_box(ctx)
			if sati.open_box({width = sati.fixed(110), height = sati.grow(), layout_direction = .TopToBottom, alignment = {y = .Center}, child_gap = 4}, fmt.tprintf("bw-lbl-%d", ci), ctx) {
				defer sati.close_box(ctx)
				kde.kde_text(ch.name, g.style, ctx, ch.color)
				sati.text(ch.value, {font = g.style.font, font_size = 18, color = ch.color}, ctx = ctx)
			}
			if sati.open_box({width = sati.grow(), height = sati.grow(), clip = {vertical = true, horizontal = true}}, fmt.tprintf("bw-plot-%d", ci), ctx) {
				defer sati.close_box(ctx)
				for i in 0 ..< PTS {
					x := f32(i) / f32(PTS - 1)
					t := x * 18.0 + bench.wave_phase
					y: f32 = 0.5
					switch ch.kind {
					case 0:
						cyc := math.mod_f32(t, 3.0)
						if cyc > 1.2 && cyc < 1.32 {y = 0.5 - 0.12 * math.sin_f32((cyc - 1.2) / 0.12 * math.PI)}
						else if cyc >= 1.45 && cyc < 1.52 {y = 0.5 + 0.10}
						else if cyc >= 1.52 && cyc < 1.62 {y = 0.5 - 0.42 * math.sin_f32((cyc - 1.52) / 0.10 * math.PI)}
						else if cyc >= 1.62 && cyc < 1.70 {y = 0.5 + 0.14}
						else if cyc >= 1.95 && cyc < 2.25 {y = 0.5 - 0.14 * math.sin_f32((cyc - 1.95) / 0.30 * math.PI)}
					case 1:
						s := math.sin_f32(t * 2.1) + 0.32 * math.sin_f32(t * 4.2 + 0.7)
						y = 0.5 - 0.28 * s
					case 2:
						y = 0.5 - 0.32 * math.sin_f32(t * 0.75)
					case 3:
						s := math.sin_f32(t * 2.1 + 0.4) + 0.25 * math.sin_f32(t * 4.2 + 1.1)
						y = 0.52 - 0.30 * s
					}
					pts[i] = {x, clamp(y, 0.06, 0.94)}
				}
				sati.draw_polyline(pts[:], ch.color, 2.0, .Normalized, ctx)
			}
		}
	}
}

draw_bench_heavy_controls :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	label(fmt.tprintf("Split-pane stress grid: %d rows (%d interactive Breeze widgets)", BENCH_HEAVY_ROWS, BENCH_HEAVY_ROWS * 5), ctx)
	if !sati.open_box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "bh-split-row", ctx) {return}
	defer sati.close_box(ctx)

	bench.outline_bd[0] = {width = sati.insets(1), color = p.outline}
	left_sp := sati.Scroll_Pane_Config{
		width             = sati.fixed(bench.heavy_split_w),
		height            = sati.grow(),
		color             = p.view,
		border            = bench.outline_bd[0],
		padding           = sati.insets(8),
		child_gap         = 6,
		layout_direction  = .TopToBottom,
		clip              = {vertical = true, horizontal = true},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = sati.DEFAULT_SCROLLBAR,
	}
	if sati.open_scroll_pane(left_sp, "bh-left", ctx) {
		defer sati.close_scroll_pane(left_sp, ctx)
		for i in 0 ..< BENCH_HEAVY_ROWS {
			kde.kde_check(fmt.tprintf("Channel %02d enabled", i + 1), &bench.heavy_checks[i], g.style, id = sati.ID(fmt.tprintf("bh-chk-%d", i)), ctx = ctx)
		}
	}

	kde.kde_splitter(&bench.heavy_split_w, .Horizontal, 140, 420, g.style, {thickness = 1, resize_target = "bh-left", skip_drag_followup = true}, "bh-splitter", ctx)

	right_sp := sati.Scroll_Pane_Config{
		width             = sati.grow(),
		height            = sati.grow(),
		color             = p.view,
		border            = bench.outline_bd[0],
		padding           = sati.insets(8),
		child_gap         = 6,
		layout_direction  = .TopToBottom,
		clip              = {vertical = true, horizontal = true},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = sati.DEFAULT_SCROLLBAR,
	}
	if sati.open_scroll_pane(right_sp, "bh-right", ctx) {
		defer sati.close_scroll_pane(right_sp, ctx)
		for i in 0 ..< BENCH_HEAVY_ROWS {
			if sati.open_box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight, child_gap = 8, alignment = {y = .Center}}, fmt.tprintf("bh-r-%d", i), ctx) {
				defer sati.close_box(ctx)
				kde.kde_slider(&bench.heavy_sliders[i], 0, 100, g.style, id = sati.ID(fmt.tprintf("bh-sl-%d", i)), ctx = ctx)
				kde.kde_progress(f32(bench.heavy_sliders[i]) / 100.0, g.style, sati.ID(fmt.tprintf("bh-pr-%d", i)), ctx)
				if kde.kde_button(fmt.tprintf("Reset (%d)", bench.heavy_clicks[i]), g.style, {}, sati.ID(fmt.tprintf("bh-btn-%d", i)), ctx) {
					bench.heavy_clicks[i] += 1
					bench.heavy_sliders[i] = 50
				}
			}
		}
	}
}

draw_bench_telemetry :: proc(ctx: ^sati.Context) {
	p := g.style.palette
	drv, dev_info := sati.get_gpu_device_info(ctx)
	cur_gpu := sati.get_gpu_preference(ctx)
	cur_fps := sati.get_fps(ctx)

	// Renderer backend & frame pacing controls with hover tooltips
	if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight, child_gap = 8, alignment = {y = .Center}}, "btel-gpu-row", ctx) {
		label("Renderer:", ctx)
		GPU_Opt :: struct {pref: sati.GPU_Preference, label, tip: string}
		when ODIN_OS == .Windows {
			gpu_opts := [3]GPU_Opt{
				{.CPU,        "CPU",  "Software rasterizer via native GDI DIB sections with multi-rect dirty tracking."},
				{.Integrated, "iGPU", "Direct Vulkan 1.2 compute shaders on integrated GPU via zero-swapchain DirectComposition and ID3D11Fence sync."},
				{.Discrete,   "dGPU", "Direct Vulkan 1.2 compute shaders on discrete GPU via zero-swapchain DirectComposition."},
			}
		} else {
			gpu_opts := [3]GPU_Opt{
				{.CPU,        "CPU",  "Software rasterizer via native Wayland wl_shm ring buffers with multi-rect dirty tracking."},
				{.Integrated, "iGPU", "Direct Vulkan 1.2 compute shaders on integrated GPU via zero-swapchain DMA-BUF and explicit syncobj timelines."},
				{.Discrete,   "dGPU", "Direct Vulkan 1.2 compute shaders on discrete GPU via zero-swapchain DMA-BUF."},
			}
		}
		for opt, oi in gpu_opts {
			btn_id := sati.ID(fmt.tprintf("btel-gpu-%d", oi))
			active := cur_gpu == opt.pref
			if kde.kde_button(opt.label, g.style, {checked = active, width = sati.fit()}, btn_id, ctx) && !active {
				if sati.set_gpu_preference(opt.pref, ctx) {
					bench.ring_count = 0
					bench.ring_head = 0
				}
			}
			sati.tooltip(btn_id, opt.tip, id = sati.ID(fmt.tprintf("btel-gtip-%d", oi)), ctx = ctx)
		}
		sati.box({width = sati.grow()}, "btel-gsp", ctx)
		label(fmt.tprintf("%s (%s)", drv, dev_info), ctx)
	}

	if sati.box({width = sati.grow(), height = sati.fit(), layout_direction = .LeftToRight, child_gap = 8, alignment = {y = .Center}}, "btel-fps-row", ctx) {
		label("Pacing:", ctx)
		FPS_Opt :: struct {mode: sati.Frame_Mode, label, tip: string}
		fps_opts := [5]FPS_Opt{
			{.LowLatency, "LowLatency", "Event-driven rendering: draws immediately on input or resize, sleeps when idle (lowest input latency)."},
			{.OnDemand,   "OnDemand",   "Event-driven rendering: draws only when input, timers, or animations request a frame."},
			{.Vsync,      "Vsync",      "Continuous rendering synchronized to display refresh cadence."},
			{.Adaptive,   "Adaptive",   "Continuous rendering that drops to immediate presentation if a frame misses vblank."},
			{.Uncapped,   "Uncapped",   "Continuous rendering as fast as possible with no frame-rate cap (stress testing)."},
		}
		cur_mode, is_mode := cur_fps.(sati.Frame_Mode)
		for opt, fi in fps_opts {
			btn_id := sati.ID(fmt.tprintf("btel-fps-%d", fi))
			active := is_mode && cur_mode == opt.mode
			if kde.kde_button(opt.label, g.style, {checked = active, width = sati.fit()}, btn_id, ctx) && !active {
				_ = sati.set_fps(opt.mode, ctx)
				bench.ring_count = 0
				bench.ring_head = 0
			}
			sati.tooltip(btn_id, opt.tip, id = sati.ID(fmt.tprintf("btel-ftip-%d", fi)), ctx = ctx)
		}
		sati.box({width = sati.grow()}, "btel-fsp", ctx)
		if kde.kde_button("Reset stats", g.style, {width = sati.fit()}, "btel-rst", ctx) {
			bench.ring_count = 0
			bench.ring_head = 0
		}
		if bench.csv_recording {
			if kde.kde_button(fmt.tprintf("Stop CSV (%d)", bench.csv_written), g.style, {width = sati.fit()}, "btel-rec", ctx) {
				bench_stop_csv()
			}
		} else {
			if kde.kde_button("Record CSV", g.style, {width = sati.fit()}, "btel-rec", ctx) {
				_ = bench_start_csv("sati_telemetry.csv")
			}
		}
	}

	n := bench.ring_count
	if n == 0 {
		label("No frame samples collected yet.", ctx)
		return
	}

	extract :: proc(n: int, get: proc(s: ^Frame_Sample) -> f64) -> (p50, p95, mx: f64) {
		vals := make([]f64, n, context.temp_allocator)
		for i in 0 ..< n {
			vals[i] = get(&bench.ring[i])
		}
		p50 = bench_pct(vals, 50)
		p95 = bench_pct(vals, 95)
		for v in vals {if v > mx {mx = v}}
		return
	}

	Row :: struct {
		name: string,
		get:  proc(s: ^Frame_Sample) -> f64,
		unit: string,
	}
	rows := [?]Row{
		{"Total frame",    proc(s: ^Frame_Sample) -> f64 {return s.total_us},           "us"},
		{"UI build",       proc(s: ^Frame_Sample) -> f64 {return s.ui_build_us},        "us"},
		{"Layout solve",   proc(s: ^Frame_Sample) -> f64 {return s.layout_solve_us},    "us"},
		{"Text wrap",      proc(s: ^Frame_Sample) -> f64 {return s.text_wrap_us},       "us"},
		{"Paint build",    proc(s: ^Frame_Sample) -> f64 {return s.paint_build_us},     "us"},
		{"Dirty hash",     proc(s: ^Frame_Sample) -> f64 {return s.dirty_hash_us},      "us"},
		{"Acquire slot",   proc(s: ^Frame_Sample) -> f64 {return s.acquire_us},         "us"},
		{"GPU collect",    proc(s: ^Frame_Sample) -> f64 {return s.gpu_collect_us},     "us"},
		{"GPU submit",     proc(s: ^Frame_Sample) -> f64 {return s.gpu_submit_wait_us}, "us"},
		{"CPU raster",     proc(s: ^Frame_Sample) -> f64 {return s.cpu_raster_us},      "us"},
		{"Present commit", proc(s: ^Frame_Sample) -> f64 {return s.present_us},         "us"},
		{"Backend wall",   proc(s: ^Frame_Sample) -> f64 {return s.backend_wall_us},    "us"},
		{"Unaccounted",    proc(s: ^Frame_Sample) -> f64 {return s.unaccounted_us},     "us"},
		{"Damage area",    proc(s: ^Frame_Sample) -> f64 {return s.damage_pct},         "%"},
	}

	bench.outline_bd[0] = {width = sati.insets(1), color = p.outline}
	tel_sp := sati.Scroll_Pane_Config{
		width             = sati.grow(),
		height            = sati.grow(),
		color             = p.view,
		border            = bench.outline_bd[0],
		layout_direction  = .TopToBottom,
		clip              = {vertical = true, horizontal = true},
		scroll            = {vertical = true},
		scroll_bar        = true,
		scroll_bar_config = sati.DEFAULT_SCROLLBAR,
	}
	if sati.open_scroll_pane(tel_sp, "btel-list", ctx) {
		defer sati.close_scroll_pane(tel_sp, ctx)
		if sati.box({width = sati.grow(), height = sati.fixed(26), color = p.button, padding = {left = 10, right = 10}, layout_direction = .LeftToRight, alignment = {y = .Center}}, "btel-h", ctx) {
			hdrs := [4]string{"Stage / Metric", "p50", "p95", "Max"}
			ws := [4]f32{220, 120, 120, 120}
			for h, hi in hdrs {
				if sati.box({width = sati.fixed(ws[hi]), height = sati.grow(), alignment = {y = .Center}}, fmt.tprintf("btel-hc-%d", hi), ctx) {
					kde.kde_text(h, g.style, ctx, p.ink, bold = true)
				}
			}
		}
		for r, ri in rows {
			p50, p95, mx := extract(n, r.get)
			bg := (ri % 2) == 1 ? p.group : p.view
			if sati.open_box({width = sati.grow(), height = sati.fixed(24), color = bg, padding = {left = 10, right = 10}, layout_direction = .LeftToRight, alignment = {y = .Center}}, fmt.tprintf("btel-r-%d", ri), ctx) {
				defer sati.close_box(ctx)
				vals := [4]string{
					r.name,
					fmt.tprintf("%.1f %s", p50, r.unit),
					fmt.tprintf("%.1f %s", p95, r.unit),
					fmt.tprintf("%.1f %s", mx, r.unit),
				}
				ws := [4]f32{220, 120, 120, 120}
				for v, vi in vals {
					if sati.box({width = sati.fixed(ws[vi]), height = sati.grow(), alignment = {y = .Center}}, fmt.tprintf("btel-c-%d-%d", ri, vi), ctx) {
						kde.kde_text(v, g.style, ctx, p.ink)
					}
				}
			}
		}
		latest := bench.ring[(bench.ring_head + BENCH_RING_CAP - 1) % BENCH_RING_CAP]
		summary := fmt.tprintf(
			"Latest frame #%d: elements=%d  commands=%d  polylines=%d  glyphs=%d  font_misses=%d  scratch=%d KB",
			latest.frame_idx, latest.elements, latest.commands, latest.polyline_points,
			latest.text_glyphs, latest.font_cache_misses, latest.scratch_bytes / 1024,
		)
		if sati.open_box({width = sati.grow(), height = sati.fixed(28), padding = {left = 10, right = 10}, alignment = {y = .Center}}, "btel-sum-box", ctx) {
			defer sati.close_box(ctx)
			label(summary, ctx)
		}
	}
}
