package renderer

import "core:math"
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
		Render_Command{bounds = box, clip = full_clip, data = Paint_Border{inset = nan, width = {1, 1, 1, 1}, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Shadow{blur = inf, inset = true, color = {solid = {0, 0, 0, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Arc{center = {20, 20}, radius = 10, thickness = 2, start_angle = 0, sweep_angle = nan, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Polyline{start = max(u32) - 1, count = 4, thickness = 2, color = {solid = {1, 1, 1, 1}}}},
		Render_Command{bounds = box, clip = full_clip, data = Paint_Polyline{start = 0, count = 5, thickness = 2, color = {solid = {1, 1, 1, 1}}}},
	)

	viewport := Clip_Rect{0, 0, 400, 400}
	ok := gpu_collect_instances(&renderer, &frame, viewport, 2, {})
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
renderer_rounded_quads_pad_aa_margin_and_sharp_quads_stay_exact :: proc(t: ^testing.T) {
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

	clip := Clip_Rect{0, 0, 200, 200}
	box := Bounds{10, 20, 42, 22}
	append(&frame.commands,
		Render_Command{bounds = box, radii = {11, 11, 11, 11}, clip = clip, data = Paint_Rect{fill = {solid = {1, 1, 1, 1}}, inset = 0.5}},
		Render_Command{bounds = box, radii = {11, 11, 11, 11}, clip = clip, data = Paint_Border{width = {1, 1, 1, 1}, color = {solid = {0.5, 0.5, 0.5, 1}}}},
		Render_Command{bounds = box, radii = {0, 0, 0, 0}, clip = clip, data = Paint_Rect{fill = {solid = {1, 0, 0, 1}}}},
	)

	viewport := Clip_Rect{0, 0, 200, 200}
	testing.expect(t, gpu_collect_instances(&renderer, &frame, viewport, 1, {}))
	testing.expect_value(t, len(renderer.instances), 3)

	// Rounded inset fill: shrunk by 0.5 -> {10.5, 20.5, 41, 21}, then padded by 1 -> {9.5, 19.5, 43, 23}
	testing.expect_value(t, renderer.instances[0].bounds, SDL.FRect{9.5, 19.5, 43, 23})
	testing.expect_value(t, renderer.instances[0].effect.x, f32(1.0))

	// Rounded border: {10, 20, 42, 22} padded by 1 -> {9, 19, 44, 24}
	testing.expect_value(t, renderer.instances[1].bounds, SDL.FRect{9, 19, 44, 24})
	testing.expect_value(t, renderer.instances[1].effect.x, f32(1.0))

	// Sharp rect: unpadded {10, 20, 42, 22}
	testing.expect_value(t, renderer.instances[2].bounds, SDL.FRect{10, 20, 42, 22})
	testing.expect_value(t, renderer.instances[2].effect.x, f32(0.0))
}
