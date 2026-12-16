package renderer

import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import "core:testing"
import SDL "../../vendor/sdl3"

@(test)
renderer_image_atlas_tile_retirement_delays_reuse :: proc(t: ^testing.T) {
	renderer: Renderer
	renderer.allocator = context.allocator
	renderer.retired_image_tiles.allocator = context.allocator
	defer delete(renderer.retired_image_tiles)
	defer gpu_flush_retired_image_tiles(&renderer)

	page, err := new(Image_Atlas_Page, renderer.allocator)
	if !testing.expect(t, err == nil && page != nil) {return}
	page.class = 0
	page.live = 2
	page.occupied[0] = 0b11
	renderer.image_pages[0] = page

	img0 := GPU_Image{handle = 1, page = page, cell = 0}
	renderer.submitted_frames = 10
	gpu_release_image(&renderer, img0)
	testing.expect_value(t, len(renderer.retired_image_tiles), 1)
	testing.expect(t, (page.occupied[0] & 1) != 0)
	testing.expect_value(t, page.live, 2)

	renderer.submitted_frames = 12
	gpu_reclaim_image_tiles(&renderer)
	testing.expect_value(t, len(renderer.retired_image_tiles), 1)
	testing.expect(t, (page.occupied[0] & 1) != 0)

	renderer.submitted_frames = 13
	gpu_reclaim_image_tiles(&renderer)
	testing.expect_value(t, len(renderer.retired_image_tiles), 0)
	testing.expect(t, (page.occupied[0] & 1) == 0)
	testing.expect_value(t, page.live, 1)

	img1 := GPU_Image{handle = 2, page = page, cell = 1}
	gpu_release_image(&renderer, img1)
	testing.expect_value(t, len(renderer.retired_image_tiles), 1)
}

@(test)
renderer_device_failure_threshold_marks_device_lost :: proc(t: ^testing.T) {
	renderer: Renderer
	for _ in 0 ..< GPU_ACQUIRE_FAILURE_LIMIT - 1 {
		gpu_note_device_failure(&renderer, "test gpu failure")
		testing.expect(t, !renderer.gpu.device_lost)
	}
	gpu_note_device_failure(&renderer, "test gpu failure")
	testing.expect(t, renderer.gpu.device_lost)
	zero_failures: u8 = 0
	testing.expect_value(t, renderer.acquire_failures, zero_failures)
}

@(test)
renderer_nan_inf_negative_radii_and_polyline_safety :: proc(t: ^testing.T) {
	radii := quad_radii({-10, math.nan_f32(), math.inf_f32(1), 6}, 2)
	testing.expect_value(t, radii, [4]f32{0, 0, 0, 12})

	renderer: Renderer
	init_storage(&renderer, context.allocator)
	defer gpu_shutdown(&renderer)

	frame: Paint_Frame
	defer delete(frame.commands)
	defer delete(frame.clip_nodes)
	defer delete(frame.polyline_points)

	append(&frame.polyline_points,
		[2]f32{10, 10}, [2]f32{30, 10}, [2]f32{30, 30}, [2]f32{50, 30}, [2]f32{60, 40},
	)
	full_clip := Clip_Rect{0, 0, 200, 200}
	nan := math.nan_f32()
	inf := math.inf_f32(1)
	box := Bounds{10, 10, 80, 40}

	// Hostile / malformed commands must be cleanly dropped without NaNs or panics.
	append(&frame.commands,
		Render_Command{bounds = box, clip = {nan, 0, 200, 200}, data = Paint_Rect{fill = {solid = {1, 0, 0, 1}}}},
		Render_Command{bounds = {0, 0, inf, 50}, clip = full_clip, data = Paint_Rect{fill = {solid = {1, 0, 0, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Border{inset = nan, width = {1, 1, 1, 1}, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Shadow{blur = inf, inset = true, color = {solid = {0, 0, 0, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Arc{center = {20, 20}, radius = 10, thickness = 2, start_angle = 0, sweep_angle = nan, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Polyline{start = max(u32) - 1, count = 4, thickness = 2, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Polyline{start = 0, count = 5, thickness = 2, color = {solid = {1, 1, 1, 1}}}},
	)

	viewport := Clip_Rect{0, 0, 400, 400}
	ok := gpu_collect_commands(&renderer, &frame, viewport, 2, {})
	testing.expect(t, ok)
	if !testing.expect_value(t, len(renderer.commands), 1) {return}
	testing.expect_value(t, renderer.commands[0].meta.x & 0xFF, u32(CMD_POLYLINE))
	testing.expect_value(t, renderer.commands[0].p0.x, f32(0))
	testing.expect_value(t, transmute(u32)renderer.commands[0].p0.y, u32(5))
	testing.expect_value(t, len(renderer.polyline_points), 5)
	testing.expect_value(t, renderer.polyline_points[4], [2]f32{120, 80})
}

@(test)
renderer_empty_chunk_avoided_for_culled_image :: proc(t: ^testing.T) {
	renderer: Renderer
	init_storage(&renderer, context.allocator)
	defer gpu_shutdown(&renderer)
	renderer.image_pool = make([]GPU_Image, 1, context.allocator)

	renderer.gpu.image_sampler = cast(^SDL.GPUSampler)uintptr(1)
	defer {renderer.gpu.image_sampler = nil}
	if !testing.expect(t, gpu_begin_chunk(&renderer)) {return}
	for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
		renderer.chunks[0].textures[slot] = cast(^SDL.GPUTexture)uintptr(slot + 1)
		renderer.chunks[0].samplers[slot] = renderer.gpu.image_sampler
	}
	renderer.chunks[0].texture_count = SAMPLER_SLOT_CAPACITY
	renderer.image_pool[0] = {
		handle  = 1,
		texture = cast(^SDL.GPUTexture)uintptr(SAMPLER_SLOT_CAPACITY + 1),
	}

	clip := Clip_Rect{0, 0, 100, 100}
	offscreen := Render_Command{bounds = {200, 200, 20, 20}, clip = clip}
	subpixel := Render_Command{bounds = {10, 10, 0.2, 10}, clip = clip}
	img := Paint_Image{handle = 1, uv = {0, 0, 1, 1}}
	testing.expect(t, gpu_append_image(&renderer, &offscreen, img, clip, 1))
	testing.expect(t, gpu_append_image(&renderer, &subpixel, img, clip, 1))
	testing.expect_value(t, len(renderer.chunks), 1)
	testing.expect_value(t, len(renderer.commands), 0)
}

@(test)
renderer_rounded_quads_pad_aa_margin_and_sharp_quads_stay_exact :: proc(t: ^testing.T) {
	renderer: Renderer
	init_storage(&renderer, context.allocator)
	defer gpu_shutdown(&renderer)

	frame: Paint_Frame
	defer delete(frame.commands)
	defer delete(frame.clip_nodes)

	clip := Clip_Rect{0, 0, 200, 200}
	box := Bounds{10, 20, 42, 22}
	append(&frame.commands,
		Render_Command{bounds = box, radii = {11, 11, 11, 11}, clip = clip, data = Paint_Rect{fill = {solid = {1, 1, 1, 1}}, inset = 0.5}},
		Render_Command{bounds = box, radii = {11, 11, 11, 11}, clip = clip, data = Paint_Border{width = {1, 1, 1, 1}, color = {solid = {0.5, 0.5, 0.5, 1}}}},
		Render_Command{bounds = box, radii = {0, 0, 0, 0}, clip = clip, data = Paint_Rect{fill = {solid = {1, 0, 0, 1}}}},
	)

	viewport := Clip_Rect{0, 0, 200, 200}
	testing.expect(t, gpu_collect_commands(&renderer, &frame, viewport, 1, {}))
	if !testing.expect_value(t, len(renderer.commands), 3) {return}

	// Rounded inset fill: shrunk by 0.5 -> {10.5, 20.5, 41, 21}, padded by 1 -> {9.5, 19.5, 52.5, 42.5}
	testing.expect_value(t, renderer.commands[0].p0, [4]f32{10.5, 20.5, 41, 21})
	testing.expect_value(t, renderer.commands[0].bbox, [4]f32{9.5, 19.5, 52.5, 42.5})

	// Rounded border: padded by 1 -> {9, 19, 53, 43}
	testing.expect_value(t, renderer.commands[1].p0, [4]f32{10, 20, 42, 22})
	testing.expect_value(t, renderer.commands[1].bbox, [4]f32{9, 19, 53, 43})

	// Sharp rect: unpadded {10, 20, 52, 42}
	testing.expect_value(t, renderer.commands[2].p0, [4]f32{10, 20, 42, 22})
	testing.expect_value(t, renderer.commands[2].bbox, [4]f32{10, 20, 52, 42})
}

@(test)
renderer_rounded_clip_nodes_scale_and_propagate :: proc(t: ^testing.T) {
	renderer: Renderer
	init_storage(&renderer, context.allocator)
	defer gpu_shutdown(&renderer)

	frame: Paint_Frame
	defer delete(frame.commands)
	defer delete(frame.clip_nodes)

	append(&frame.clip_nodes, Paint_Clip_Node{
		parent = 0,
		bounds = {10, 20, 100, 60},
		radii  = {8, 8, 8, 8},
	})
	append(&frame.commands, Render_Command{
		bounds     = {10, 20, 40, 20},
		clip       = {0, 0, 200, 200},
		clip_index = 1,
		data       = Paint_Rect{fill = {solid = {1, 1, 1, 1}}},
	})

	viewport := Clip_Rect{0, 0, 400, 400}
	testing.expect(t, gpu_collect_commands(&renderer, &frame, viewport, 2, {}))
	if !testing.expect_value(t, len(renderer.clips), 1) {return}
	testing.expect_value(t, renderer.clips[0].bounds, [4]f32{20, 40, 200, 120})
	testing.expect_value(t, renderer.clips[0].radii, [4]f32{16, 16, 16, 16})
	testing.expect_value(t, renderer.clips[0].meta, [4]u32{0, 0, 0, 0})
	if !testing.expect_value(t, len(renderer.commands), 1) {return}
	testing.expect_value(t, renderer.commands[0].meta.y & 0xFFFF, u32(1))
}

@(test)
renderer_external_image_skips_release_and_layer_draw_collects_cleanly :: proc(t: ^testing.T) {
	renderer: Renderer
	init_storage(&renderer, context.allocator)
	defer gpu_shutdown(&renderer)

	sentinel := cast(^SDL.GPUTexture)rawptr(uintptr(0x1234))
	handle: Image_Handle = 1
	testing.expect(t, gpu_register_external_image(&renderer, handle, sentinel))
	testing.expect(t, gpu_image_ready(&renderer, handle))
	rev1 := renderer.image_pool[0].revision
	testing.expect(t, gpu_register_external_image(&renderer, handle, sentinel))
	rev2 := renderer.image_pool[0].revision
	testing.expect(t, rev2 > rev1)

	gpu_forget_image(&renderer, handle)
	testing.expect(t, !gpu_image_ready(&renderer, handle))

	testing.expect(t, !gpu_layer_cached(&renderer, 42, 64, 64))
	renderer.layer_cache[42] = {texture = sentinel, width_px = 64, height_px = 64, last_used_frame = 0, revision = 1}
	testing.expect(t, gpu_layer_cached(&renderer, 42, 64, 64))
	testing.expect(t, !gpu_layer_cached(&renderer, 42, 32, 64))

	frame: Paint_Frame
	defer delete(frame.commands)
	defer delete(frame.layer_passes)
	defer delete(frame.layer_commands)
	defer delete(frame.clip_nodes)
	append(&frame.commands, Render_Command{
		bounds = {10, 10, 64, 64},
		clip   = {0, 0, 200, 200},
		data   = Paint_Layer_Draw{key = 42, opacity = 0.5, opaque = false},
	})
	renderer.gpu.image_sampler = cast(^SDL.GPUSampler)rawptr(uintptr(0x5678))
	defer {renderer.gpu.image_sampler = nil}
	testing.expect(t, gpu_collect_commands(&renderer, &frame, {0, 0, 200, 200}, 1, {}))
	if !testing.expect_value(t, len(renderer.commands), 1) {return}
	testing.expect_value(t, renderer.commands[0].meta.x & 0xFF, u32(CMD_LAYER))
	testing.expect(t, (renderer.commands[0].meta.x & (CMD_FLAG_HAS_AUX << 8)) != 0)
	aux_off := renderer.commands[0].meta.z
	testing.expect_value(t, renderer.aux[aux_off + 1].x, f32(0.5))
	clear(&renderer.layer_cache) // Clear non-owned sentinel before gpu_shutdown.
}

@(private)
expect_pixels_exact :: proc(t: ^testing.T, label: string, cached, uncached: []u8, width, height: u32) {
	expected := int(width) * int(height) * 4
	if !testing.expect(t, len(cached) >= expected && len(uncached) >= expected, label) {return}
	diffs := 0
	first_x, first_y: u32
	first_c, first_u: [4]u8
	for y in 0 ..< height {
		for x in 0 ..< width {
			idx := int(y * width + x) * 4
			c := [4]u8{cached[idx], cached[idx + 1], cached[idx + 2], cached[idx + 3]}
			u := [4]u8{uncached[idx], uncached[idx + 1], uncached[idx + 2], uncached[idx + 3]}
			if c != u {
				if diffs == 0 {
					first_x, first_y = x, y
					first_c, first_u = c, u
				}
				diffs += 1
			}
		}
	}
	if diffs != 0 {
		testing.expect(t, false, fmt.tprintf(
			"%s: %d pixel diffs (first at (%d,%d): cached=%v vs uncached=%v)",
			label, diffs, first_x, first_y, first_c, first_u,
		))
	}
}

@(private)
reset_test_frame :: proc(frame: ^Paint_Frame, width, height: f32, clear_color := RGBA{0.08, 0.08, 0.1, 1}) {
	clear(&frame.commands)
	clear(&frame.layer_passes)
	clear(&frame.layer_commands)
	clear(&frame.gradients)
	clear(&frame.overlay_nodes)
	clear(&frame.clip_nodes)
	clear(&frame.polyline_points)
	frame.viewport = {width, height}
	frame.pixel_density = 1
	frame.clear_color = clear_color
	frame.opaque_backdrop = false
}

@(private)
upload_solid_gpu_texture :: proc(device: ^SDL.GPUDevice, tex: ^SDL.GPUTexture, w, h: u32, rgba: [4]u8) -> bool {
	if device == nil || tex == nil {return false}
	byte_count := w * h * 4
	transfer := SDL.CreateGPUTransferBuffer(device, {usage = .UPLOAD, size = byte_count})
	if transfer == nil {return false}
	defer SDL.ReleaseGPUTransferBuffer(device, transfer)
	mapped := cast([^]u8)SDL.MapGPUTransferBuffer(device, transfer, false)
	if mapped == nil {return false}
	for i in 0 ..< int(w * h) {
		mapped[i * 4 + 0] = rgba.r
		mapped[i * 4 + 1] = rgba.g
		mapped[i * 4 + 2] = rgba.b
		mapped[i * 4 + 3] = rgba.a
	}
	SDL.UnmapGPUTransferBuffer(device, transfer)
	cmd := SDL.AcquireGPUCommandBuffer(device)
	if cmd == nil {return false}
	cp := SDL.BeginGPUCopyPass(cmd)
	if cp == nil {
		_ = SDL.CancelGPUCommandBuffer(cmd)
		return false
	}
	SDL.UploadToGPUTexture(cp, {transfer_buffer = transfer, offset = 0, pixels_per_row = w, rows_per_layer = h}, {texture = tex, w = w, h = h, d = 1}, false)
	SDL.EndGPUCopyPass(cp)
	fence := SDL.SubmitGPUCommandBufferAndAcquireFence(cmd)
	if fence == nil {return false}
	defer SDL.ReleaseGPUFence(device, fence)
	return SDL.WaitForGPUFences(device, true, &fence, 1)
}

@(private)
Captured_Step :: struct {
	w, h:   u32,
	pixels: []u8,
}

@(private)
run_painter_scenarios :: proc(
	t: ^testing.T,
	cached_mode: bool,
	captures: ^[dynamic]Captured_Step,
	step_cursor: ^int,
) {
	W :: 128
	H :: 128
	win := SDL.CreateWindow(cached_mode ? "sati-test-cached" : "sati-test-uncached", W, H, {.HIDDEN})
	if !testing.expect(t, win != nil, fmt.tprintf("CreateWindow failed: %s", SDL.GetError())) {return}
	defer SDL.DestroyWindow(win)

	renderer: Renderer
	init_storage(&renderer, context.allocator)
	defer gpu_shutdown(&renderer)
	if !testing.expect(t, gpu_init(&renderer, win), fmt.tprintf("gpu_init failed: %s", SDL.GetError())) {return}
	if !cached_mode {
		gpu_set_painter_debug(&renderer, {force_uncached = true})
	}

	frame: Paint_Frame
	defer delete(frame.commands)
	defer delete(frame.layer_passes)
	defer delete(frame.layer_commands)
	defer delete(frame.gradients)
	defer delete(frame.overlay_nodes)
	defer delete(frame.clip_nodes)
	defer delete(frame.polyline_points)

	scratch := make([]u8, 256 * 256 * 4, context.allocator)
	defer delete(scratch, context.allocator)

	record_or_compare :: proc(
		t: ^testing.T,
		label: string,
		cached_mode: bool,
		renderer: ^Renderer,
		frame: ^Paint_Frame,
		scratch: []u8,
		captures: ^[dynamic]Captured_Step,
		cursor: ^int,
	) -> (stats: Painter_Stats, ok: bool) {
		s, r_ok := gpu_render_to_pixels(renderer, frame, {}, scratch)
		if !testing.expect(t, r_ok, label) {return {}, false}
		w := u32(math.round(frame.viewport.x * frame.pixel_density))
		h := u32(math.round(frame.viewport.y * frame.pixel_density))
		byte_len := int(w) * int(h) * 4
		if cached_mode {
			copied, err := slice.clone(scratch[:byte_len], context.allocator)
			if !testing.expect(t, err == nil, label) {return {}, false}
			append(captures, Captured_Step{w = w, h = h, pixels = copied})
		} else {
			idx := cursor^
			cursor^ += 1
			if !testing.expect(t, idx < len(captures^), label) {return {}, false}
			cap_step := captures[idx]
			if !testing.expect(t, cap_step.w == w && cap_step.h == h, label) {return {}, false}
			expect_pixels_exact(t, label, cap_step.pixels, scratch, w, h)
		}
		return s, true
	}

	full_clip := Clip_Rect{0, 0, W, H}

	// 1. Initial render (all 64 tiles of 128x128 painted)
	reset_test_frame(&frame, W, H)
	append(&frame.commands,
		Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.1, 0.12, 0.16, 1}}}},
		Render_Command{bounds = {4, 4, 24, 24}, radii = {4, 4, 4, 4}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.2, 0.5, 0.8, 1}}}},
		Render_Command{bounds = {64, 64, 48, 32}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.7, 0.3, 0.2, 1}}}},
	)
	if s, ok := record_or_compare(t, "1_initial_render", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		testing.expect_value(t, s.tiles_total, u32(64))
		testing.expect_value(t, s.tiles_painted, u32(64))
		testing.expect(t, !s.whole_frame_skipped)
		btn_idx := (16 * W + 16) * 4
		bg_idx := (2 * W + 2) * 4
		testing.expect(t, scratch[btn_idx + 2] > 200 && scratch[btn_idx + 0] < 140,
			fmt.tprintf("expected blue button pixel at (16,16), got %v", scratch[btn_idx : btn_idx + 4]))
		testing.expect(t, scratch[bg_idx + 2] < 130 && scratch[bg_idx + 3] == 255,
			fmt.tprintf("expected dark opaque background at (2,2), got %v", scratch[bg_idx : bg_idx + 4]))
	}

	// 2. Identical next frame triggers whole-frame skip (0 tiles painted)
	if s, ok := record_or_compare(t, "2_whole_frame_skip", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		testing.expect(t, s.whole_frame_skipped, "expected whole_frame_skipped on identical frame")
		testing.expect_value(t, s.tiles_painted, u32(0))
	}

	// 3. Hovered button color change only repaints overlapping tiles (4x4..28x28 covers 4 tiles)
	frame.commands[1].data = Paint_Rect{fill = {solid = {0.35, 0.75, 0.95, 1}}}
	if s, ok := record_or_compare(t, "3_hovered_button", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		testing.expect(t, !s.whole_frame_skipped)
		testing.expect(t, s.tiles_painted > 0 && s.tiles_painted <= 4,
			fmt.tprintf("expected <= 4 tiles painted for small button hover, got %d", s.tiles_painted))
	}

	// 4. Moving cursor across frames
	append(&frame.commands, Render_Command{bounds = {40, 20, 2, 14}, clip = full_clip, data = Paint_Rect{fill = {solid = {1, 1, 1, 1}}}})
	_, _ = record_or_compare(t, "4a_cursor_pos1", cached_mode, &renderer, &frame, scratch, captures, step_cursor)
	frame.commands[len(frame.commands) - 1].bounds.x = 80
	if s, ok := record_or_compare(t, "4b_cursor_pos2", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		testing.expect(t, s.tiles_painted > 0 && s.tiles_painted <= 6)
	}

	// 5. Scrolling with rounded clips, gradients, and nested solid + gradient overlays
	for scroll_step in 0 ..< 2 {
		reset_test_frame(&frame, W, H)
		y_off := f32(scroll_step * 18)
		append(&frame.gradients,
			Paint_Gradient{
				value = {
					kind = .Linear,
					stops = {
						0 = {color = {0.2, 0.6, 0.9, 1}, offset = 0},
						1 = {color = {0.9, 0.3, 0.5, 1}, offset = 1},
					},
					count = 2, angle_degrees = 45,
				},
				bounds = {16, 16 - y_off, 96, 80},
			},
			Paint_Gradient{
				value = {
					kind = .Linear,
					stops = {
						0 = {color = {0.1, 0.9, 0.4, 0.4}, offset = 0},
						1 = {color = {0.9, 0.8, 0.1, 0.4}, offset = 1},
					},
					count = 2, angle_degrees = 90,
				},
				bounds = {0, 0, W, H},
			},
		)
		append(&frame.clip_nodes, Paint_Clip_Node{parent = 0, bounds = {12, 12, 104, 104}, radii = {14, 14, 14, 14}})
		append(&frame.overlay_nodes,
			Paint_Overlay_Node{parent = 0, tint = {0.1, 0.05, 0.0, 0.8}},
			Paint_Overlay_Node{parent = 1, gradient = 2, tint = {0, 0, 0, 1}},
		)
		append(&frame.commands,
			Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.06, 0.07, 0.09, 1}}}},
			Render_Command{
				bounds = {16, 16 - y_off, 96, 80}, radii = {8, 8, 8, 8},
				clip = {12, 12, 116, 116}, clip_index = 1, overlay_index = 2,
				data = Paint_Rect{fill = {gradient = 1}},
			},
		)
		_, _ = record_or_compare(t, fmt.tprintf("5_scroll_clip_grad_overlay_%d", scroll_step), cached_mode, &renderer, &frame, scratch, captures, step_cursor)
	}

	// 6. Nested alpha barriers (depth 1 and depth 2) with overlapping opaque children
	reset_test_frame(&frame, W, H, {0, 0, 0, 0})
	append(&frame.commands,
		Render_Command{bounds = {10, 10, 100, 100}, clip = full_clip, data = Paint_Alpha_Barrier_Begin{opacity = 0.5}},
		Render_Command{bounds = {20, 20, 60, 60}, clip = full_clip, data = Paint_Rect{fill = {solid = {1, 0, 0, 1}}}},
		Render_Command{bounds = {40, 30, 30, 30}, clip = full_clip, data = Paint_Rect{fill = {solid = {0, 0, 1, 1}}}},
		Render_Command{bounds = {50, 50, 30, 30}, clip = full_clip, data = Paint_Alpha_Barrier_Begin{opacity = 0.5}},
		Render_Command{bounds = {50, 50, 20, 20}, clip = full_clip, data = Paint_Rect{fill = {solid = {0, 1, 0, 1}}}},
		Render_Command{bounds = {50, 50, 30, 30}, clip = full_clip, data = Paint_Alpha_Barrier_End{opacity = 0.5}},
		Render_Command{bounds = {10, 10, 100, 100}, clip = full_clip, data = Paint_Alpha_Barrier_End{opacity = 0.5}},
	)
	if _, ok := record_or_compare(t, "6_nested_alpha_barriers", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		idx := (40 * W + 45) * 4
		a := scratch[idx + 3]
		testing.expect(t, a >= 126 && a <= 130, fmt.tprintf("alpha barrier overlap pixel alpha=%d, expected ~128", a))
		testing.expect_value(t, scratch[idx + 0], u8(0))
	}

	// 7. Animated SDF shape groups (all CSG ops) + Circle + Ring + Diamond
	csg_ops := [?]Shape_Combine_Op{.Union, .Subtract, .Intersect, .Smooth_Union, .Smooth_Subtract, .Smooth_Intersect}
	for op, step_i in csg_ops {
		reset_test_frame(&frame, W, H)
		shift := f32(step_i * 2)
		append(&frame.commands,
			Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.1, 0.1, 0.12, 1}}}},
			Render_Command{bounds = {16, 16, 80, 64}, clip = full_clip, data = Paint_Shape_Group_Begin{member_count = 3}},
			Render_Command{bounds = {20, 24, 44, 44}, radii = {8, 8, 8, 8}, clip = full_clip, data = Paint_Rect{op = .Union, smooth_radius = 8}},
			Render_Command{bounds = {30, 20, 50, 50}, clip = full_clip, data = Paint_Circle{center = {54 + shift, 46}, radius = 16, op = op, smooth_radius = 8}},
			Render_Command{bounds = {20, 20, 60, 60}, clip = full_clip, data = Paint_Diamond{center = {40, 54}, half_size = {12, 12}, corner_radius = 2, op = op, smooth_radius = 6}},
			Render_Command{bounds = {16, 16, 80, 64}, clip = full_clip, data = Paint_Shape_Group_End{
				member_count = 3,
				style = {
					fill              = {solid = {0.25, 0.65, 0.9, 1}},
					outline_color     = {solid = {1, 1, 1, 1}},
					outline_width     = 2,
					outer_glow_color  = {0.3, 0.8, 1, 0.6},
					outer_glow_radius = 6,
					inner_glow_color  = {1, 1, 0.6, 0.4},
					inner_glow_radius = 4,
					shadow_color      = {0, 0, 0, 0.7},
					shadow_offset     = {2, 4},
					shadow_blur       = 4,
				},
			}},
			Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Circle{center = {104, 24}, radius = 12, color = {solid = {0.9, 0.4, 0.2, 1}}}},
			Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Ring{center = {104, 60}, radius = 12, thickness = 4, color = {solid = {0.4, 0.9, 0.5, 1}}}},
			Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Diamond{center = {104, 96}, half_size = {12, 10}, corner_radius = 2, color = {solid = {0.9, 0.8, 0.2, 1}}}},
		)
		if _, ok := record_or_compare(t, fmt.tprintf("7_shape_group_%v", op), cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
			cir_idx := (24 * W + 104) * 4
			ring_idx := (60 * W + 92) * 4
			testing.expect(t, scratch[cir_idx + 0] > 200, fmt.tprintf("expected orange circle at (104,24), got %v", scratch[cir_idx : cir_idx + 4]))
			testing.expect(t, scratch[ring_idx + 1] > 200, fmt.tprintf("expected green ring at (92,60), got %v", scratch[ring_idx : ring_idx + 4]))
		}
	}

	// 8. External GPU texture revision update + cached layer_box re-capture invalidation
	ext_tex := SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = .R8G8B8A8_UNORM, usage = {.SAMPLER}, width = 16, height = 16, layer_count_or_depth = 1, num_levels = 1,
	})
	defer if ext_tex != nil {SDL.ReleaseGPUTexture(renderer.gpu.device, ext_tex)}
	if testing.expect(t, upload_solid_gpu_texture(renderer.gpu.device, ext_tex, 16, 16, {255, 0, 0, 255}) &&
	                     gpu_register_external_image(&renderer, 1, ext_tex)) {
		reset_test_frame(&frame, W, H)
		append(&frame.layer_commands, Render_Command{bounds = {0, 0, 48, 48}, clip = {0, 0, 48, 48}, data = Paint_Rect{fill = {solid = {0.8, 0.2, 0.8, 1}}}})
		append(&frame.layer_passes, Paint_Layer_Pass{key = 9001, origin = {0, 0}, size = {48, 48}, opaque = true, command_start = 0, command_count = 1})
		append(&frame.commands,
			Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.05, 0.05, 0.05, 1}}}},
			Render_Command{bounds = {8, 8, 16, 16}, clip = full_clip, data = Paint_Image{handle = 1, uv = {0, 0, 1, 1}}},
			Render_Command{bounds = {48, 48, 48, 48}, clip = full_clip, data = Paint_Layer_Draw{key = 9001, opacity = 1, opaque = true}},
		)
		_, _ = record_or_compare(t, "8a_ext_tex_and_layer_initial", cached_mode, &renderer, &frame, scratch, captures, step_cursor)

		if testing.expect(t, upload_solid_gpu_texture(renderer.gpu.device, ext_tex, 16, 16, {0, 255, 0, 255}) &&
		                     gpu_register_external_image(&renderer, 1, ext_tex)) {
			frame.layer_commands[0].data = Paint_Rect{fill = {solid = {0.1, 0.85, 0.9, 1}}}
			_, _ = record_or_compare(t, "8b_ext_tex_rev_and_layer_update", cached_mode, &renderer, &frame, scratch, captures, step_cursor)
		}
	}

	// 9. Tile overflow (>300 overlapping shapes in one 16x16 tile -> coarse-bitset fallback)
	reset_test_frame(&frame, W, H)
	append(&frame.commands, Render_Command{bounds = {0, 0, W, H}, clip = full_clip, data = Paint_Rect{fill = {solid = {0.05, 0.05, 0.05, 1}}}})
	for i in 0 ..< 320 {
		t_col := f32(i % 20) / 20.0
		inset := f32(i % 8)
		append(&frame.commands, Render_Command{
			bounds = {16 + inset, 16 + inset, 32 - inset, 32 - inset},
			clip   = full_clip,
			data   = Paint_Rect{fill = {solid = {t_col, 0.3, 1.0 - t_col, 0.15}}},
		})
	}
	if s, ok := record_or_compare(t, "9_tile_overflow_320_shapes", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		testing.expect(t, s.tile_overflows > 0, fmt.tprintf("expected tile_overflows > 0 for 320 shapes per tile, got %d", s.tile_overflows))
	}

	// 10. Resize invalidation (change viewport to 192x160 and verify clean repaint)
	reset_test_frame(&frame, 192, 160)
	resize_clip := Clip_Rect{0, 0, 192, 160}
	append(&frame.commands,
		Render_Command{bounds = {0, 0, 192, 160}, clip = resize_clip, data = Paint_Rect{fill = {solid = {0.15, 0.2, 0.25, 1}}}},
		Render_Command{bounds = {140, 110, 40, 32}, radii = {6, 6, 6, 6}, clip = resize_clip, data = Paint_Rect{fill = {solid = {0.9, 0.5, 0.1, 1}}}},
	)
	if s, ok := record_or_compare(t, "10_resize_invalidation", cached_mode, &renderer, &frame, scratch, captures, step_cursor); ok && cached_mode {
		testing.expect_value(t, s.tiles_total, u32(12 * 10))
		testing.expect_value(t, s.tiles_painted, u32(12 * 10))
	}
}

@(test)
renderer_gpu_cached_matches_uncached_pixel_exact :: proc(t: ^testing.T) {
	if !SDL.Init({.VIDEO}) {
		testing.expect(t, false, fmt.tprintf("SDL.Init failed: %s", SDL.GetError()))
		return
	}
	defer SDL.Quit()

	captures: [dynamic]Captured_Step
	defer {
		for c in captures {delete(c.pixels, context.allocator)}
		delete(captures)
	}
	cursor := 0
	run_painter_scenarios(t, true, &captures, &cursor)
	run_painter_scenarios(t, false, &captures, &cursor)
	testing.expect_value(t, cursor, len(captures))
}
