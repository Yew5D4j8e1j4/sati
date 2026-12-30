#+build linux, windows
package renderer

import "core:fmt"
import "core:testing"

@(test)
cpu_vs_vulkan_pixel_parity_scene_and_isolated_blur :: proc(t: ^testing.T) {
	vk_p: VK_Painter
	if !vk_painter_init(&vk_p, .Integrated, false, context.allocator) {
		// Skip cleanly on headless CI runners without a Vulkan ICD.
		return
	}
	defer vk_painter_destroy(&vk_p)

	W :: 192
	H :: 160
	full_clip := Clip_Rect{0, 0, f32(W), f32(H)}

	f := Paint_Frame{
		viewport        = {f32(W), f32(H)},
		pixel_density   = 1,
		clear_color     = {0.15, 0.17, 0.22, 1.0},
		opaque_backdrop = true,
	}
	defer delete(f.commands)
	defer delete(f.layer_passes)
	defer delete(f.layer_commands)

	// 1. Rounded solid rect + analytical shadow + border
	append(&f.commands, Render_Command{
		bounds = {16, 16, 72, 48},
		radii  = {8, 8, 8, 8},
		clip   = full_clip,
		data   = Paint_Shadow{offset = {0, 4}, blur = 10, color = {solid = {0, 0, 0, 0.45}}},
	})
	append(&f.commands, Render_Command{
		bounds = {16, 16, 72, 48},
		radii  = {8, 8, 8, 8},
		clip   = full_clip,
		data   = Paint_Rect{fill = {solid = {0.25, 0.52, 0.96, 1.0}}},
	})
	append(&f.commands, Render_Command{
		bounds = {16, 16, 72, 48},
		radii  = {8, 8, 8, 8},
		clip   = full_clip,
		data   = Paint_Border{width = {1, 1, 1, 1}, color = {solid = {0.85, 0.90, 1.0, 1.0}}},
	})

	// 2. Translucent sRGB SrcOver rect
	append(&f.commands, Render_Command{
		bounds = {48, 36, 64, 44},
		radii  = {6, 6, 6, 6},
		clip   = full_clip,
		data   = Paint_Rect{fill = {solid = {0.92, 0.30, 0.25, 0.55}}},
	})

	// 3. Circle + Triangle
	append(&f.commands, Render_Command{
		bounds = {120, 14, 44, 44},
		clip   = full_clip,
		data   = Paint_Circle{center = {142, 36}, radius = 18, color = {solid = {0.20, 0.78, 0.45, 1.0}}},
	})
	append(&f.commands, Render_Command{
		bounds = {118, 72, 50, 44},
		clip   = full_clip,
		data   = Paint_Triangle{p0 = {143, 76}, p1 = {164, 112}, p2 = {122, 112}, color = {solid = {0.95, 0.76, 0.18, 1.0}}},
	})

	// 4. Isolated offscreen blurred layer pass (box.blur = 3.0) composited over the background
	append(&f.layer_commands, Render_Command{
		bounds = {24, 100, 56, 28},
		radii  = {4, 4, 4, 4},
		clip   = {12, 88, 92, 140},
		data   = Paint_Rect{fill = {solid = {0.95, 0.95, 0.98, 1.0}}},
	})
	append(&f.layer_passes, Paint_Layer_Pass{
		key           = 0xCAFE_B102,
		origin        = {12, 88},
		size          = {80, 52},
		clear_color   = {0, 0, 0, 0},
		opaque        = false,
		blur          = 3.0,
		command_start = 0,
		command_count = 1,
	})
	append(&f.commands, Render_Command{
		bounds = {12, 88, 80, 52},
		clip   = full_clip,
		data   = Paint_Layer_Draw{key = 0xCAFE_B102, opacity = 1.0, opaque = false},
	})

	// Render on CPU
	cpu := cpu_init(context.allocator)
	defer cpu_destroy(&cpu)
	cpu_argb := make([]u32, W * H)
	defer delete(cpu_argb)
	testing.expect(t, cpu_render_frame(&cpu, Target{pixels = cpu_argb, width = W, height = H, stride = W}, &f))

	// Render on Vulkan
	vk_rgba := make([]u8, W * H * 4)
	defer delete(vk_rgba)
	testing.expect(t, vk_render_to_pixels(&vk_p, &f, {}, {}, vk_rgba))

	// Compare every pixel (CPU ARGB32 vs Vulkan RGBA8)
	max_diff := 0
	edge_outliers := 0
	total_diff: u64 = 0
	for i in 0 ..< W * H {
		px := cpu_argb[i]
		cr := int((px >> 16) & 0xFF)
		cg := int((px >> 8) & 0xFF)
		cb := int(px & 0xFF)
		vr := int(vk_rgba[i * 4 + 0])
		vg := int(vk_rgba[i * 4 + 1])
		vb := int(vk_rgba[i * 4 + 2])
		dr := abs(cr - vr)
		dg := abs(cg - vg)
		db := abs(cb - vb)
		d := max(dr, max(dg, db))
		if d > max_diff {max_diff = d}
		if d > 8 {edge_outliers += 1}
		total_diff += u64(dr + dg + db)
	}
	mean_diff := f64(total_diff) / f64(W * H * 3)
	outlier_pct := f64(edge_outliers) * 100.0 / f64(W * H)
	testing.expectf(t, mean_diff < 0.5, "CPU vs Vulkan mean channel diff too high: %.3f (max=%d)", mean_diff, max_diff)
	testing.expectf(t, outlier_pct < 1.0, "CPU vs Vulkan outlier pixel rate too high: %.2f%% (max=%d)", outlier_pct, max_diff)
	_ = fmt.tprintf("parity mean=%.3f outliers=%.2f%% max=%d", mean_diff, outlier_pct, max_diff)
}
