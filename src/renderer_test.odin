package sati

import "core:math"
import "core:testing"
import SDL "../vendor/sdl3"
import SDL_TTF "../vendor/sdl3/ttf"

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
	renderer.allocator = context.allocator
	renderer.instances.allocator = context.allocator
	renderer.batches.allocator = context.allocator
	renderer.gradients.allocator = context.allocator
	renderer.polyline_points.allocator = context.allocator
	defer delete(renderer.instances)
	defer delete(renderer.batches)
	defer delete(renderer.gradients)
	defer delete(renderer.polyline_points)

	frame: Paint_Frame
	defer delete(frame.commands)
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
		Render_Command{bounds = box, clip = full_clip, data = Paint_Border{inset = nan, width = insets(1), color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Shadow{blur = inf, inset = true, color = {solid = {0, 0, 0, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Arc{center = {20, 20}, radius = 10, thickness = 2, start_angle = 0, sweep_angle = nan, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Polyline{start = max(u32) - 1, count = 4, thickness = 2, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Polyline{start = 0, count = 5, thickness = 2, color = {solid = {1, 1, 1, 1}}}},
	)

	viewport := Clip_Rect{0, 0, 400, 400}
	ok := gpu_collect_instances(&renderer, &frame, viewport, 2, nil)
	testing.expect(t, ok)
	testing.expect_value(t, len(renderer.instances), 1)
	testing.expect_value(t, renderer.instances[0].kind, u32(KIND_POLYLINE))
	testing.expect_value(t, renderer.instances[0].effect, [4]f32{0, 5, 0, 0})
	testing.expect_value(t, len(renderer.polyline_points), 5)
	testing.expect_value(t, renderer.polyline_points[4], [2]f32{120, 80})
}

@(test)
renderer_empty_batch_avoided_for_culled_image :: proc(t: ^testing.T) {
	renderer: Renderer
	renderer.allocator = context.allocator
	renderer.instances.allocator = context.allocator
	renderer.batches.allocator = context.allocator
	renderer.image_pool = make([]GPU_Image, 1, context.allocator)
	defer delete(renderer.instances)
	defer delete(renderer.batches)
	defer delete(renderer.image_pool, context.allocator)

	renderer.gpu.image_sampler = cast(^SDL.GPUSampler)uintptr(1)
	if !testing.expect(t, gpu_begin_batch(&renderer)) {return}
	for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
		renderer.batches[0].textures[slot] = cast(^SDL.GPUTexture)uintptr(slot + 1)
		renderer.batches[0].samplers[slot] = renderer.gpu.image_sampler
	}
	renderer.batches[0].texture_count = SAMPLER_SLOT_CAPACITY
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
	testing.expect_value(t, len(renderer.batches), 1)
	testing.expect_value(t, len(renderer.instances), 0)
}

@(test)
paint_rounded_triangle_not_prematurely_culled :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(200, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	if open_box({width = fixed(100), height = fixed(100)}, "tri_box", &ctx) {
		draw_triangle(
			{-5, 20}, {-15, 40}, {-5, 60},
			Color(RGBA{1, 1, 1, 1}),
			corner_radius = 10,
			space = .Local,
			ctx = &ctx,
		)
		close_box(&ctx)
	}
	if !testing.expect(t, end_frame(&ctx)) {return}

	paint_frame: Paint_Frame
	paint_scratch: Paint_Scratch
	defer delete(paint_frame.commands)
	defer delete(paint_frame.gradients)
	defer delete(paint_frame.overlay_nodes)
	defer delete(paint_frame.polyline_points)
	defer delete(paint_scratch.clip_rects)
	defer delete(paint_scratch.overlay_stack)

	ok := build_paint_frame(&state.layout.completed, &state.images, {0, 0, 0, 1}, &paint_frame, &paint_scratch)
	testing.expect(t, ok)
	tri_count := 0
	for cmd in paint_frame.commands {
		if _, is_tri := cmd.data.(Paint_Triangle); is_tri {tri_count += 1}
	}
	testing.expect_value(t, tri_count, 1)
}

@(test)
image_should_premultiply_handles_indexed_colorkey_and_high_bit_depth :: proc(t: ^testing.T) {
	rgb := SDL.CreateSurface(2, 2, .RGB24)
	if !testing.expect(t, rgb != nil) {return}
	defer SDL.DestroySurface(rgb)
	testing.expect(t, !image_should_premultiply(rgb))

	rgb_key := SDL.CreateSurface(2, 2, .RGB24)
	if !testing.expect(t, rgb_key != nil) {return}
	defer SDL.DestroySurface(rgb_key)
	testing.expect(t, SDL.SetSurfaceColorKey(rgb_key, true, 0))
	testing.expect(t, image_should_premultiply(rgb_key))

	indexed := SDL.CreateSurface(2, 2, .INDEX8)
	if !testing.expect(t, indexed != nil) {return}
	defer SDL.DestroySurface(indexed)
	testing.expect(t, image_should_premultiply(indexed))

	rgba32 := SDL.CreateSurface(2, 2, .RGBA32)
	if !testing.expect(t, rgba32 != nil) {return}
	defer SDL.DestroySurface(rgba32)
	testing.expect(t, image_should_premultiply(rgba32))

	rgba64 := SDL.CreateSurface(2, 2, .RGBA64)
	if !testing.expect(t, rgba64 != nil) {return}
	defer SDL.DestroySurface(rgba64)
	testing.expect(t, image_should_premultiply(rgba64))
}

@(test)
font_graphemes_skip_unmapped_zero_length_cluster :: proc(t: ^testing.T) {
	line := "e\u0301"
	clusters := [3]SDL_TTF.SubString{
		{offset = 0, length = 1, rect = {x = 0}},
		{offset = 1, length = 0, rect = {x = 10}},
		{offset = 1, length = 2, rect = {x = 10}},
	}
	editable: Text_Run_Buffer
	defer delete(editable.clusters)
	defer delete(editable.visual_order)
	defer delete(editable.glyphs)

	run := Text_Run{width = 20}
	ok := font_cluster_advances(&run, &editable, clusters[:], len(line), 1, 0)
	testing.expect(t, ok)
	testing.expect_value(t, editable.clusters[0].visual_index, 0)
	testing.expect_value(t, editable.clusters[1].visual_index, -1)
	testing.expect_value(t, editable.clusters[2].visual_index, 1)
	testing.expect_value(t, len(run.visual_order), 2)

	replacements: [3]Text_Cluster_Fallback
	replacements[0].incomplete = true
	replacements[2].incomplete = true
	merged, added_ops, resolve_ok := font_graphemes_resolve(nil, nil, line, clusters[:], &run, replacements[:], 16, 1)
	testing.expect(t, resolve_ok)
	testing.expect_value(t, merged, 0)
	testing.expect_value(t, added_ops, 0)
}
