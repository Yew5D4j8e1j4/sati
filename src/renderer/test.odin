#+build !js
package renderer

import "core:testing"

@(test)
cpu_multi_rect_damage_and_front_buffer_repair_pixel_exact :: proc(t: ^testing.T) {
	W :: 256
	H :: 256
	r := cpu_init(context.allocator)
	defer cpu_destroy(&r)

	ref_r := cpu_init(context.allocator)
	defer cpu_destroy(&ref_r)

	slot0 := make([]u32, W * H)
	defer delete(slot0)
	slot1 := make([]u32, W * H)
	defer delete(slot1)
	ref_buf := make([]u32, W * H)
	defer delete(ref_buf)

	t0 := Target{pixels = slot0, width = W, height = H, stride = W}
	t1 := Target{pixels = slot1, width = W, height = H, stride = W}
	tref := Target{pixels = ref_buf, width = W, height = H, stride = W}

	make_scene :: proc(tl_col, br_col: [4]f32) -> Paint_Frame {
		f := Paint_Frame{
			viewport        = {f32(W), f32(H)},
			pixel_density   = 1,
			clear_color     = {0.9, 0.9, 0.9, 1},
			opaque_backdrop = true,
		}
		full_clip := Clip_Rect{0, 0, f32(W), f32(H)}
		// Center static rect (never changes, must be preserved by front-buffer repair).
		append(&f.commands, Render_Command{
			bounds = {96, 96, 64, 64},
			clip   = full_clip,
			data   = Paint_Rect{fill = {solid = {0.2, 0.4, 0.8, 1}}},
		})
		// Top-left rect.
		append(&f.commands, Render_Command{
			bounds = {8, 8, 24, 24},
			clip   = full_clip,
			data   = Paint_Rect{fill = {solid = tl_col}},
		})
		// Bottom-right rect.
		append(&f.commands, Render_Command{
			bounds = {210, 210, 24, 24},
			clip   = full_clip,
			data   = Paint_Rect{fill = {solid = br_col}},
		})
		return f
	}

	// Frame 1: full paint into slot0.
	f1 := make_scene({1, 0, 0, 1}, {0, 1, 0, 1})
	defer delete(f1.commands)
	d1, ok1 := cpu_compute_dirty_rects(&r, &f1, W, H)
	testing.expect(t, ok1 && len(d1) == 1)
	testing.expect(t, cpu_render_frame_rects(&r, t0, &f1, d1))

	// Frame 2: both opposite corners change -> must produce 2 disjoint rects, not 1 full bounding box.
	f2 := make_scene({0, 0, 1, 1}, {1, 1, 0, 1})
	defer delete(f2.commands)
	d2, ok2 := cpu_compute_dirty_rects(&r, &f2, W, H)
	testing.expect(t, ok2)
	testing.expect_value(t, len(d2), 2)
	// Paint ONLY d2 into fresh zeroed slot1, then repair (full \ d2) from front buffer slot0.
	testing.expect(t, cpu_render_frame_rects(&r, t1, &f2, d2))
	repair: [dynamic]Clip
	defer delete(repair)
	full := [1]Clip{{0, 0, W, H}}
	cpu_subtract_rects(full[:], d2, W, H, &repair)
	testing.expect(t, len(repair) > 0)
	cpu_copy_rects(t1, t0, repair[:])

	testing.expect(t, cpu_render_frame(&ref_r, tref, &f2))
	for i in 0..<W * H {
		if slot1[i] != ref_buf[i] {
			testing.expect_value(t, slot1[i], ref_buf[i])
			break
		}
	}

	// Frame 3: only top-left changes; reuse slot0 whose stale region is d2 (both corners).
	// Repair must copy ONLY the bottom-right rect from slot1 (front) into slot0!
	d2_copy := make([]Clip, len(d2))
	defer delete(d2_copy)
	copy(d2_copy, d2)

	f3 := make_scene({1, 0, 1, 1}, {1, 1, 0, 1})
	defer delete(f3.commands)
	d3, ok3 := cpu_compute_dirty_rects(&r, &f3, W, H)
	testing.expect(t, ok3)
	testing.expect_value(t, len(d3), 1)
	testing.expect(t, cpu_render_frame_rects(&r, t0, &f3, d3))
	cpu_subtract_rects(d2_copy, d3, W, H, &repair)
	testing.expect_value(t, len(repair), 1)
	cpu_copy_rects(t0, t1, repair[:])

	testing.expect(t, cpu_render_frame(&ref_r, tref, &f3))
	for i in 0..<W * H {
		if slot0[i] != ref_buf[i] {
			testing.expect_value(t, slot0[i], ref_buf[i])
			break
		}
	}
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(test)
	vk_core_dmabuf_image_export_smoke_test :: proc(t: ^testing.T) {
		dev, ok := vk_device_init(.Integrated)
		if !ok {return}
		defer vk_device_destroy(&dev)

		testing.expect(t, vk_device_name(&dev) != "")
		testing.expect(t, dev.has_dmabuf_ext)

		mods := [1]u64{DRM_FORMAT_MOD_LINEAR}
		img, img_ok := vk_create_dmabuf_image(&dev, 256, 256, .B8G8R8A8_UNORM, mods[:])
		testing.expect(t, img_ok)
		if !img_ok {return}
		defer vk_destroy_dmabuf_image(&dev, &img)

		testing.expect(t, img.plane_count >= 1)
		testing.expect(t, img.planes[0].fd >= 0)
		testing.expect(t, img.planes[0].stride >= 256 * 4)
	}

	@(test)
	vk_painter_pixel_parity_test :: proc(t: ^testing.T) {
		vp: VK_Painter
		if !vk_painter_init(&vp, .Integrated) {return}
		defer vk_painter_destroy(&vp)

		W :: 128
		H :: 96
		cpu_r := cpu_init(context.allocator)
		defer cpu_destroy(&cpu_r)

		cpu_buf := make([]u32, W * H)
		defer delete(cpu_buf)
		vk_buf := make([]u8, W * H * 4)
		defer delete(vk_buf)
		cpu_target := Target{pixels = cpu_buf, width = W, height = H, stride = W}

		build_scene :: proc(circle_col: RGBA) -> Paint_Frame {
			f := Paint_Frame{
				viewport        = {f32(W), f32(H)},
				pixel_density   = 1,
				clear_color     = {0.14, 0.16, 0.20, 1.0},
				opaque_backdrop = true,
			}
			full := Clip_Rect{0, 0, f32(W), f32(H)}
			append(&f.commands, Render_Command{
				bounds = {12, 12, 64, 48},
				radii  = {8, 8, 8, 8},
				clip   = full,
				data   = Paint_Rect{fill = {solid = {0.20, 0.55, 0.90, 1.0}}},
			})
			append(&f.commands, Render_Command{
				bounds = {12, 12, 64, 48},
				radii  = {8, 8, 8, 8},
				clip   = full,
				data   = Paint_Border{color = {solid = {0.85, 0.90, 0.95, 1.0}}, width = {1, 1, 1, 1}},
			})
			append(&f.commands, Render_Command{
				bounds = {60, 28, 44, 44},
				clip   = full,
				data   = Paint_Circle{center = {82, 50}, radius = 18, color = {solid = circle_col}},
			})
			return f
		}

		// Frame 1: initial full render; Frame 2: incremental tile-cached update.
		// Use opaque circle so both CPU (sRGB blend) and GPU (linear blend) agree pixel-for-pixel
		// everywhere except anti-aliased 1px fringes.
		for pass in 0 ..< 2 {
			col := pass == 0 ? RGBA{0.95, 0.30, 0.25, 1.0} : RGBA{0.25, 0.85, 0.45, 1.0}
			f := build_scene(col)
			defer delete(f.commands)

			testing.expect(t, cpu_render_frame(&cpu_r, cpu_target, &f))
			testing.expect(t, vk_render_to_pixels(&vp, &f, {}, {}, vk_buf))

			max_diff := 0
			diff_pixels := 0
			for i in 0 ..< W * H {
				cpx := cpu_buf[i]
				cb := int(cpx & 0xFF)
				cg := int((cpx >> 8) & 0xFF)
				cr := int((cpx >> 16) & 0xFF)
				ca := int((cpx >> 24) & 0xFF)

				vr := int(vk_buf[i * 4 + 0])
				vg := int(vk_buf[i * 4 + 1])
				vb := int(vk_buf[i * 4 + 2])
				va := int(vk_buf[i * 4 + 3])

				d := max(abs(cr - vr), max(abs(cg - vg), max(abs(cb - vb), abs(ca - va))))
				if d > max_diff {max_diff = d}
				if d > 2 {diff_pixels += 1}
			}
			// Only 1px AA fringes can differ between linear-space GPU AA and sRGB-space CPU AA.
			// Total perimeter of rect + circle is ~340 px; interior + background (>11,800 px) must match <= 2.
			testing.expectf(t, diff_pixels < 350, "pass %d: %d pixels differed by >2 (max_diff=%d)", pass, diff_pixels, max_diff)
			// Verify exact center of background (4, 4), rect (30, 30), and circle (82, 50).
			check_exact :: proc(t: ^testing.T, cpu_buf: []u32, vk_buf: []u8, x, y: int) {
				idx := y * W + x
				cpx := cpu_buf[idx]
				cb := int(cpx & 0xFF)
				cg := int((cpx >> 8) & 0xFF)
				cr := int((cpx >> 16) & 0xFF)
				ca := int((cpx >> 24) & 0xFF)
				vr := int(vk_buf[idx * 4 + 0])
				vg := int(vk_buf[idx * 4 + 1])
				vb := int(vk_buf[idx * 4 + 2])
				va := int(vk_buf[idx * 4 + 3])
				d := max(abs(cr - vr), max(abs(cg - vg), max(abs(cb - vb), abs(ca - va))))
				testing.expectf(t, d <= 1, "pixel (%d,%d): cpu=(%d,%d,%d,%d) vk=(%d,%d,%d,%d)", x, y, cr, cg, cb, ca, vr, vg, vb, va)
			}
			check_exact(t, cpu_buf, vk_buf, 4, 4)
			check_exact(t, cpu_buf, vk_buf, 30, 30)
			check_exact(t, cpu_buf, vk_buf, 82, 50)
		}
	}

	@(test)
	vk_painter_layer_pass_parity_test :: proc(t: ^testing.T) {
		vp: VK_Painter
		if !vk_painter_init(&vp, .Integrated) {return}
		defer vk_painter_destroy(&vp)

		W :: 128
		H :: 96
		cpu_r := cpu_init(context.allocator)
		defer cpu_destroy(&cpu_r)

		cpu_buf := make([]u32, W * H)
		defer delete(cpu_buf)
		vk_buf := make([]u8, W * H * 4)
		defer delete(vk_buf)
		cpu_target := Target{pixels = cpu_buf, width = W, height = H, stride = W}

		f := Paint_Frame{
			viewport        = {f32(W), f32(H)},
			pixel_density   = 1,
			clear_color     = {0.10, 0.12, 0.15, 1.0},
			opaque_backdrop = true,
		}
		defer delete(f.commands)
		defer delete(f.layer_passes)
		defer delete(f.layer_commands)

		layer_clip := Clip_Rect{0, 0, 64, 48}
		append(&f.layer_commands, Render_Command{
			bounds = {0, 0, 64, 48},
			clip   = layer_clip,
			data   = Paint_Rect{fill = {solid = {0.20, 0.65, 0.35, 1.0}}},
		})
		append(&f.layer_commands, Render_Command{
			bounds = {16, 12, 32, 24},
			clip   = layer_clip,
			data   = Paint_Rect{fill = {solid = {0.90, 0.55, 0.15, 1.0}}},
		})
		append(&f.layer_passes, Paint_Layer_Pass{
			key           = 77,
			size          = {64, 48},
			origin        = {0, 0},
			clear_color   = {0, 0, 0, 0},
			opaque        = true,
			command_start = 0,
			command_count = 2,
		})
		append(&f.commands, Render_Command{
			bounds = {32, 24, 64, 48},
			clip   = {0, 0, f32(W), f32(H)},
			data   = Paint_Layer_Draw{key = 77, opacity = 1.0, opaque = true},
		})

		testing.expect(t, cpu_render_frame(&cpu_r, cpu_target, &f))
		testing.expect(t, vk_render_to_pixels(&vp, &f, {}, {}, vk_buf))

		check_px :: proc(t: ^testing.T, cpu_buf: []u32, vk_buf: []u8, x, y: int) {
			idx := y * W + x
			cpx := cpu_buf[idx]
			cb, cg, cr, ca := int(cpx & 0xFF), int((cpx >> 8) & 0xFF), int((cpx >> 16) & 0xFF), int((cpx >> 24) & 0xFF)
			vr, vg, vb, va := int(vk_buf[idx * 4]), int(vk_buf[idx * 4 + 1]), int(vk_buf[idx * 4 + 2]), int(vk_buf[idx * 4 + 3])
			d := max(abs(cr - vr), max(abs(cg - vg), max(abs(cb - vb), abs(ca - va))))
			testing.expectf(t, d <= 1, "layer pixel (%d,%d): cpu=(%d,%d,%d,%d) vk=(%d,%d,%d,%d)", x, y, cr, cg, cb, ca, vr, vg, vb, va)
		}
		check_px(t, cpu_buf, vk_buf, 8, 8)   // background
		check_px(t, cpu_buf, vk_buf, 40, 32) // outer layer green
		check_px(t, cpu_buf, vk_buf, 64, 48) // inner layer orange
	}

	@(test)
	vk_partial_damage_and_unchanged_skip_test :: proc(t: ^testing.T) {
		vp: VK_Painter
		if !vk_painter_init(&vp, .Integrated) {return}
		defer vk_painter_destroy(&vp)

		make_frame :: proc(w, h: u32, tl_col: RGBA) -> Paint_Frame {
			f := Paint_Frame{
				viewport        = {f32(w), f32(h)},
				pixel_density   = 1,
				clear_color     = {0.1, 0.1, 0.1, 1.0},
				opaque_backdrop = true,
			}
			full := Clip_Rect{0, 0, f32(w), f32(h)}
			append(&f.commands, Render_Command{
				bounds = {8, 8, 24, 24},
				clip   = full,
				data   = Paint_Rect{fill = {solid = tl_col}},
			})
			append(&f.commands, Render_Command{
				bounds = {160, 160, 48, 48},
				clip   = full,
				data   = Paint_Rect{fill = {solid = {0.2, 0.4, 0.8, 1.0}}},
			})
			return f
		}

		// Frame 1: initial full damage
		f1 := make_frame(256, 256, {1, 0, 0, 1})
		defer delete(f1.commands)
		testing.expect(t, vk_collect_frame(&vp, &f1, 256, 256, {}, {}))
		has1, full1 := vk_compute_dirty_rects(&vp, &f1, 256, 256)
		testing.expect(t, has1 && full1 && len(vp.damage_rects) == 1)
		vk_commit_damage_state(&vp, 256, 256)

		// Frame 2: identical -> zero damage (skipped!)
		testing.expect(t, vk_collect_frame(&vp, &f1, 256, 256, {}, {}))
		has2, full2 := vk_compute_dirty_rects(&vp, &f1, 256, 256)
		testing.expect(t, !has2 && !full2 && len(vp.damage_rects) == 0)

		// Frame 3: only top-left 24x24 rect changes -> single 64x64 tile damaged
		f3 := make_frame(256, 256, {0, 1, 0, 1})
		defer delete(f3.commands)
		testing.expect(t, vk_collect_frame(&vp, &f3, 256, 256, {}, {}))
		has3, full3 := vk_compute_dirty_rects(&vp, &f3, 256, 256)
		testing.expect(t, has3 && !full3)
		testing.expect_value(t, len(vp.damage_rects), 1)
		if len(vp.damage_rects) == 1 {
			r := vp.damage_rects[0]
			testing.expect(t, r.left == 0 && r.top == 0 && r.right == 64 && r.bottom == 64)
		}
		vk_commit_damage_state(&vp, 256, 256)

		// Frame 4: resize -> full damage
		f4 := make_frame(320, 256, {0, 1, 0, 1})
		defer delete(f4.commands)
		testing.expect(t, vk_collect_frame(&vp, &f4, 320, 256, {}, {}))
		has4, full4 := vk_compute_dirty_rects(&vp, &f4, 320, 256)
		testing.expect(t, has4 && full4 && len(vp.damage_rects) == 1)
	}
}
