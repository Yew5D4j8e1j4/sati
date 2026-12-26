package renderer

import "core:os"
import "core:math"
import "core:testing"

// --- src/raster/raster_test.odin ---

// Reference hashes over pixel words (independent of machine byte order).
// Each reference was rendered into a 64x48 QImage with Qt 6.12.1.
pixel_hash :: proc(pixels: []u32) -> u32 {
	hash: u32 = 2166136261
	for pixel in pixels {hash = (hash ~ pixel) * 16777619}
	return hash
}

@(test)
solid_brush_premultiplication_uses_qt_precision :: proc(t: ^testing.T) {
	// Qt's QRgba64 conversion produces 137 here; packed BYTE_MUL produces 136.
	testing.expect_value(t, argb(229, 229, 229, 152), u32(0x98898989))
}

@(test)
solid_geometry_matches_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	brush := Brush{argb(139, 28, 191, 123), .Source_Over}
	clip := Clip{6, 5, 49, 39}
	background := argb(41, 72, 93, 100)
	scratch := init_scratch()
	defer destroy_scratch(&scratch)

	for &pixel in pixels {pixel = background}
	testing.expect(t, fill_rect(target, {4.15, 7.32, 29.137, 19.725}, brush, clip, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x18f368c2))

	for &pixel in pixels {pixel = background}
	brush_at_edge := Brush{argb(238, 227, 48, 119), .Source_Over}
	testing.expect(t, fill_rect(target, {0.498046875, 16.423828125, -7.9833984375, 2.7470703125}, brush_at_edge, target_clip(target), true))
	testing.expect_value(t, pixels[17 * target.stride], u32(0x88434a27))

	curve := [?]Path_Element{
		Move_To{{4.2, 12.1}},
		Cubic_To{{24.31, 1.34}, {52.31, 26.6}, {39.98, 37.1}},
		Cubic_To{{27.8, 41.9}, {4.5, 22.1}, {4.2, 12.1}},
		Close_Path{},
	}
	for &pixel in pixels {pixel = background}
	testing.expect(t, fill_path(target, &scratch, curve[:], brush, .Odd_Even, clip))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x69442e42))

	polygon := [?]Path_Element{
		Move_To{{1.28, 3.31}},
		Line_To{{46.61, 32.19}},
		Line_To{{30.87, 42.71}},
		Close_Path{},
	}
	for &pixel in pixels {pixel = background}
	testing.expect(t, fill_path(target, &scratch, polygon[:], brush, .Odd_Even, clip, false))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x7f16b8de))

	for &pixel in pixels {pixel = background}
	testing.expect(t, stroke_rect(target, &scratch, {4.75, 5.125, 32.5, 22}, 3.5, brush, clip))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x2ce9916c))
}

@(test)
image_and_mask_match_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	clip := Clip{0, 4, 49, 39}
	background := argb(41, 72, 93, 100)
	image: [36]u32
	mask: [36]u8
	for &alpha, i in mask {
		alpha = u8((i * 41) % 256)
		image[i] = argb(201, 67, 33, alpha)
	}

	for &pixel in pixels {pixel = background}
	testing.expect(t, blit_image(target, {image[:], 9, 4, 9}, -2, 3, .Source_Over, clip))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xc0e1be12))

	for &pixel in pixels {pixel = background}
	testing.expect(t, blit_mask(target, {mask[:], 9, 4, 9}, 3, 7, {color = argb(201, 67, 33)}, clip))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xcfd74747))
}

@(test)
invalid_paths_do_not_paint_and_row_padding_is_preserved :: proc(t: ^testing.T) {
	pixels := [8]u32{0, 0, 17, 18, 0, 0, 19, 20}
	target := Target{pixels[:], 2, 2, 4}
	clip := target_clip(target)
	scratch := init_scratch()
	defer destroy_scratch(&scratch)
	brush := Brush{argb(10, 20, 30), .Source}
	invalid := [?]Path_Element{Move_To{{0, 0}}, Line_To{{1, 2}}, Line_To{{1e9, 0}}}
	before := pixels
	testing.expect(t, !fill_path(target, &scratch, invalid[:], brush, .Winding, clip))
	testing.expect_value(t, pixels, before)
	testing.expect(t, fill_rect(target, {0, 0, 2, 2}, brush, clip))
	testing.expect_value(t, pixels, [8]u32{brush.color, brush.color, 17, 18, brush.color, brush.color, 19, 20})
}

@(test)
clip_masks_and_general_strokes_match_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	full := target_clip(target)
	bg := argb(41, 72, 93, 100)
	fg := Brush{argb(139, 28, 191, 123), .Source_Over}
	scratch := init_scratch()
	defer destroy_scratch(&scratch)

	// Intersected AA path clips
	for &p in pixels {p = bg}
	mask := init_clip_mask()
	defer destroy_clip_mask(&mask)
	c1 := [?]Path_Element{
		Move_To{{8.0, 6.0}}, Line_To{{52.0, 10.0}}, Line_To{{44.0, 42.0}}, Line_To{{12.0, 38.0}}, Close_Path{},
	}
	c2 := [?]Path_Element{
		Move_To{{20.0, 4.0}}, Cubic_To{{58.0, 8.0}, {58.0, 40.0}, {20.0, 44.0}}, Close_Path{},
	}
	testing.expect(t, build_clip_mask(&mask, &scratch, c1[:], .Odd_Even, full, true))
	testing.expect(t, build_clip_mask(&mask, &scratch, c2[:], .Odd_Even, full, true, &mask))
	testing.expect(t, fill_rect(target, {0, 0, 64, 48}, fg, full, true, &mask))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xefe50f74))

	// Open polyline: round cap + round join
	for &p in pixels {p = bg}
	poly := [?]Path_Element{Move_To{{12.0, 34.0}}, Line_To{{30.0, 11.0}}, Line_To{{51.0, 30.0}}}
	testing.expect(t, stroke_path(target, &scratch, poly[:], {width = 4.5, cap = .Round, join = .Round, miter_limit = 2.0}, fg, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x42f9dd24))

	// Closed cubic curve stroke
	for &p in pixels {p = bg}
	cubic := [?]Path_Element{
		Move_To{{10.0, 24.0}},
		Cubic_To{{10.0, 6.0}, {54.0, 6.0}, {54.0, 24.0}},
		Cubic_To{{54.0, 42.0}, {10.0, 42.0}, {10.0, 24.0}},
		Close_Path{},
	}
	testing.expect(t, stroke_path(target, &scratch, cubic[:], {width = 3.0, cap = .Flat, join = .Round, miter_limit = 2.0}, fg, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xa1c89ba8))

	// Dashed polyline with offset
	for &p in pixels {p = bg}
	dash_poly := [?]Path_Element{
		Move_To{{6.0, 12.0}}, Line_To{{56.0, 12.0}}, Line_To{{56.0, 38.0}}, Line_To{{10.0, 38.0}},
	}
	dashes := [?]f64{3.0, 1.5, 1.0, 1.5}
	testing.expect(t, stroke_path(target, &scratch, dash_poly[:], {width = 2.5, cap = .Flat, join = .Bevel, miter_limit = 2.0, dashes = dashes[:], dash_offset = 0.75}, fg, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x97d89525))
}

@(test)
cosmetic_stroker_matches_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	full := target_clip(target)
	bg := argb(41, 72, 93, 100)
	fg := Brush{argb(139, 28, 191, 180), .Source_Over}

	for &p in pixels {p = bg}
	pen_sq := Cosmetic_Pen{width = 0, cap = .Square}
	testing.expect(t, stroke_cosmetic_line(target, {4.2, 5.7}, {58.8, 17.3}, pen_sq, fg, full, false))
	testing.expect(t, stroke_cosmetic_line(target, {55.0, 42.0}, {12.0, 9.0}, pen_sq, fg, full, false))
	testing.expect(t, stroke_cosmetic_line(target, {30.5, 4.0}, {28.2, 44.0}, pen_sq, fg, full, false))
	testing.expect(t, stroke_cosmetic_line(target, {10.0, 40.0}, {10.0, 12.0}, pen_sq, fg, full, false))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x419f7fe3))

	for &p in pixels {p = bg}
	testing.expect(t, stroke_cosmetic_line(target, {4.25, 6.75}, {57.8, 21.3}, {width = 1.0, cap = .Flat}, fg, full, true))
	testing.expect(t, stroke_cosmetic_line(target, {50.5, 41.2}, {15.3, 8.6}, {width = 1.0, cap = .Flat}, fg, full, true))
	testing.expect(t, stroke_cosmetic_line(target, {22.1, 44.0}, {26.9, 5.5}, {width = 0.6, cap = .Square}, fg, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xc6a41f60))

	for &p in pixels {p = bg}
	dashes := [?]f64{4.0, 2.0, 1.0, 2.0}
	pen_dash := Cosmetic_Pen{width = 0, cap = .Flat, dashes = dashes[:], dash_offset = 1.25}
	testing.expect(t, stroke_cosmetic_line(target, {5.5, 10.5}, {59.5, 22.5}, pen_dash, fg, full, true))
	testing.expect(t, stroke_cosmetic_line(target, {58.0, 38.0}, {6.0, 28.0}, pen_dash, fg, full, false))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x347eb7cb))

	for &p in pixels {p = bg}
	cubic := [?]Path_Element{Move_To{{4.0, 24.0}}, Cubic_To{{16.0, 2.0}, {48.0, 46.0}, {60.0, 24.0}}}
	testing.expect(t, stroke_cosmetic_path(target, cubic[:], {width = 1.0, cap = .Flat}, fg, {6, 5, 58, 43}, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xa889d4b3))
}

@(test)
ellipses_and_rounded_rects_match_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	full := target_clip(target)
	bg := argb(41, 72, 93, 100)
	fill_b := Brush{argb(139, 28, 191, 180), .Source_Over}
	pen_b := Brush{argb(240, 210, 40, 220), .Source_Over}
	scratch := init_scratch()
	defer destroy_scratch(&scratch)

	for &p in pixels {p = bg}
	testing.expect(t, draw_ellipse_midpoint(target, 7, 5, 43, 31, &fill_b, &pen_b, full))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x017e7385))

	for &p in pixels {p = bg}
	ebuf: [6]Path_Element
	epath := ellipse_path({8.25, 6.5, 45.5, 33.0}, &ebuf)
	testing.expect(t, fill_path(target, &scratch, epath, fill_b, .Odd_Even, full, true))
	testing.expect(t, stroke_path(target, &scratch, epath, {width = 2.5, cap = .Flat, join = .Miter, miter_limit = 2.0}, pen_b, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xd49d0a7d))

	for &p in pixels {p = bg}
	rbuf: [10]Path_Element
	rpath := rounded_rect_path({6.5, 5.5, 50.0, 36.0}, 7.5, 5.5, &rbuf)
	testing.expect(t, fill_path(target, &scratch, rpath, fill_b, .Odd_Even, full, true))
	testing.expect(t, stroke_path(target, &scratch, rpath, {width = 2.0, cap = .Flat, join = .Miter, miter_limit = 2.0}, pen_b, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xdd75dc46))
}

@(test)
gradients_match_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	full := target_clip(target)
	bg := argb(41, 72, 93, 100)
	scratch := init_scratch()
	defer destroy_scratch(&scratch)
	g: Raster_Gradient

	for &p in pixels {p = bg}
	s2 := [?]Gradient_Stop{{0.0, 245, 246, 247, 230}, {1.0, 50, 90, 140, 140}}
	testing.expect(t, init_linear_gradient(&g, {0.0, 6.0}, {0.0, 42.0}, s2[:], .Pad))
	testing.expect(t, fill_rect_gradient(target, {5, 4, 54, 40}, &g, full, false))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x4324316f))

	for &p in pixels {p = bg}
	s3 := [?]Gradient_Stop{{0.0, 220, 40, 80, 255}, {0.4, 240, 200, 30, 200}, {1.0, 30, 120, 220, 255}}
	testing.expect(t, init_linear_gradient(&g, {10.0, 8.0}, {38.0, 30.0}, s3[:], .Repeat))
	rbuf: [10]Path_Element
	rpath := rounded_rect_path({4.5, 4.5, 55.0, 39.0}, 8.0, 8.0, &rbuf)
	testing.expect(t, fill_path_gradient(target, &scratch, rpath, &g, .Odd_Even, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xc93135b0))

	for &p in pixels {p = bg}
	sr := [?]Gradient_Stop{{0.0, 255, 100, 60, 240}, {0.5, 80, 220, 140, 200}, {1.0, 40, 40, 180, 255}}
	testing.expect(t, init_radial_gradient(&g, {34.0, 25.0}, 20.0, {24.0, 18.0}, 4.0, sr[:], .Reflect))
	testing.expect(t, fill_rect_gradient(target, {4, 4, 56, 40}, &g, full, false))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0xfa946ad4))
}

@(test)
transforms_and_scaled_blits_match_qt :: proc(t: ^testing.T) {
	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}
	full := target_clip(target)
	bg := argb(41, 72, 93, 100)
	scratch := init_scratch()
	defer destroy_scratch(&scratch)

	spr_px: [12 * 8]u32
	for i in 0..<len(spr_px) {
		spr_px[i] = argb(u8((i * 37) % 256), u8((i * 73 + 40) % 256), u8((i * 19 + 100) % 256), u8(120 + (i * 13) % 136))
	}
	spr := Target{spr_px[:], 12, 8, 12}

	for &p in pixels {p = bg}
	testing.expect(t, blit_image_scaled(target, spr, {6.0, 5.0, 42.0, 34.0}, {0, 0, 12, 8}, .Bilinear, .Source_Over, full))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x14d12b36))

	for &p in pixels {p = bg}
	testing.expect(t, blit_image_scaled(target, spr, {8.0, 6.0, 36.0, 28.0}, {2, 1, 8, 6}, .Nearest, .Source_Over, full))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x2a3dc808))

	for &p in pixels {p = bg}
	m := matrix_multiply(
		matrix_multiply(matrix_scale(1.2, 0.85), matrix_rotate(30.0 * math.PI / 180.0)),
		matrix_translate(32.0, 24.0),
	)
	buf, xbuf: [10]Path_Element
	path := rounded_rect_path({-16.0, -10.0, 32.0, 20.0}, 4.0, 4.0, &buf)
	xpath, xok := transform_path(m, path, xbuf[:])
	testing.expect(t, xok)
	testing.expect(t, fill_path(target, &scratch, xpath, {argb(139, 28, 191, 180), .Source_Over}, .Odd_Even, full, true))
	testing.expect_value(t, pixel_hash(pixels[:]), u32(0x1d22899b))
}

@(test)
simd_blenders_match_scalar_bit_for_bit :: proc(t: ^testing.T) {
	src_color := argb(183, 61, 229, 147)
	weight := u32(255 - (src_color >> 24))
	for start in 0..<4 {
		for length in 0..<34 {
			simd_buf: [40]u32
			scalar_buf: [40]u32
			src_buf: [40]u32
			for i in 0..<40 {
				px := argb(u8((i * 53) % 256), u8((i * 97 + 11) % 256), u8((i * 29 + 70) % 256), u8(40 + (i * 17) % 216))
				simd_buf[i] = px
				scalar_buf[i] = px
				src_buf[i] = argb(u8((i * 71 + 5) % 256), u8((i * 31 + 100) % 256), u8((i * 13 + 200) % 256), u8((i * 23) % 256))
			}

			simd_blend_solid(simd_buf[start : start + length], src_color, weight)
			for i in start..<start + length {
				scalar_buf[i] = src_color + multiply(scalar_buf[i], weight)
			}
			testing.expect_value(t, simd_buf, scalar_buf)

			simd_blit_source_over(simd_buf[start : start + length], src_buf[start : start + length])
			for i in start..<start + length {
				s := src_buf[i]
				scalar_buf[i] = s + multiply(scalar_buf[i], 255 - (s >> 24))
			}
			testing.expect_value(t, simd_buf, scalar_buf)
		}
	}
}

// --- src/renderer_cpu/cpu_test.odin ---

@(test)
cpu_renderer_executes_paint_frame_commands :: proc(t: ^testing.T) {
	r := cpu_init()
	defer cpu_destroy(&r)

	pixels: [64 * 48]u32
	target := Target{pixels[:], 64, 48, 64}

	frame: Paint_Frame
	defer {
		delete(frame.commands)
		delete(frame.gradients)
		delete(frame.clip_nodes)
		delete(frame.polyline_points)
		delete(frame.layer_passes)
		delete(frame.layer_commands)
	}
	frame.viewport = {64, 48}
	frame.pixel_density = 1.0
	frame.clear_color = {0.94, 0.94, 0.95, 1.0}
	frame.opaque_backdrop = true

	full_clip := Clip_Rect{0, 0, 64, 48}

	// 1. Gradient rounded rect
	append(&frame.gradients, Paint_Gradient{
		value = {
			kind = .Linear,
			count = 2,
			angle_degrees = 180,
			stops = {
				0 = {color = {0.2, 0.4, 0.8, 1.0}, offset = 0.0},
				1 = {color = {0.8, 0.2, 0.4, 1.0}, offset = 1.0},
			},
		},
		bounds = {4, 4, 56, 20},
	})
	append(&frame.commands, Render_Command{
		bounds = {4, 4, 56, 20},
		radii = {6, 6, 6, 6},
		clip = full_clip,
		data = Paint_Rect{fill = {gradient = 1}},
	})

	// 2. Rounded border
	append(&frame.commands, Render_Command{
		bounds = {4, 4, 56, 20},
		radii = {6, 6, 6, 6},
		clip = full_clip,
		data = Paint_Border{width = {1, 1, 1, 1}, color = {solid = {0.1, 0.1, 0.1, 1.0}}},
	})

	// 3. Cosmetic line + polyline + shapes
	append(&frame.commands, Render_Command{
		clip = full_clip,
		data = Paint_Line{a = {4, 28}, b = {60, 28}, thickness = 1.0, color = {solid = {0.2, 0.2, 0.2, 1.0}}},
	})
	append(&frame.polyline_points, [2]f32{6, 44}, [2]f32{16, 32}, [2]f32{26, 44})
	append(&frame.commands, Render_Command{
		clip = full_clip,
		data = Paint_Polyline{start = 0, count = 3, thickness = 2.0, color = {solid = {0.1, 0.6, 0.2, 1.0}}},
	})
	append(&frame.commands, Render_Command{
		clip = full_clip,
		data = Paint_Circle{center = {38, 38}, radius = 6, color = {solid = {0.9, 0.5, 0.1, 0.8}}},
	})
	append(&frame.commands, Render_Command{
		clip = full_clip,
		data = Paint_Ring{center = {38, 38}, radius = 6, thickness = 1.5, color = {solid = {0.1, 0.1, 0.1, 1.0}}},
	})
	append(&frame.commands, Render_Command{
		clip = full_clip,
		data = Paint_Arc{center = {54, 38}, radius = 6, start_angle = 0, sweep_angle = math.PI, thickness = 2.0, color = {solid = {0.5, 0.1, 0.8, 1.0}}},
	})

	// 4. Alpha barrier around a solid rect
	append(&frame.commands, Render_Command{clip = full_clip, data = Paint_Alpha_Barrier_Begin{opacity = 0.5}})
	append(&frame.commands, Render_Command{
		bounds = {20, 10, 24, 12},
		clip = full_clip,
		data = Paint_Rect{fill = {solid = {1.0, 1.0, 1.0, 1.0}}},
	})
	append(&frame.commands, Render_Command{clip = full_clip, data = Paint_Alpha_Barrier_End{opacity = 0.5}})

	testing.expect(t, cpu_render_frame(&r, target, &frame))

	// Clear color pixel in untouched corner (linear 0.94, 0.94, 0.95 -> sRGB 248, 248, 249)
	clear_px := pixels[0]
	testing.expect_value(t, clear_px, argb(248, 248, 249, 255))
	// Center of gradient + 50% white barrier must differ from clear color
	testing.expect(t, pixels[14 * 64 + 32] != clear_px)
	// Circle center must differ from clear color
	testing.expect(t, pixels[38 * 64 + 38] != clear_px)
}

@(test)
cpu_renderer_clips_layers_images_and_text :: proc(t: ^testing.T) {
	r := cpu_init()
	defer cpu_destroy(&r)

	pixels: [32 * 32]u32
	target := Target{pixels[:], 32, 32, 32}

	frame: Paint_Frame
	defer {
		delete(frame.commands)
		delete(frame.clip_nodes)
		delete(frame.layer_passes)
		delete(frame.layer_commands)
	}
	frame.viewport = {32, 32}
	frame.pixel_density = 1.0
	frame.clear_color = {0, 0, 0, 1}
	frame.opaque_backdrop = true
	full_clip := Clip_Rect{0, 0, 32, 32}

	// Offscreen layer pass
	append(&frame.layer_commands, Render_Command{
		bounds = {0, 0, 10, 10},
		clip = {0, 0, 10, 10},
		data = Paint_Rect{fill = {solid = {0, 1, 0, 1}}},
	})
	append(&frame.layer_passes, Paint_Layer_Pass{
		key = 42,
		origin = {0, 0},
		size = {10, 10},
		clear_color = {0, 0, 0, 0},
		opaque = false,
		command_start = 0,
		command_count = 1,
	})

	// Rounded clip node
	append(&frame.clip_nodes, Paint_Clip_Node{
		parent = 0,
		bounds = {4, 4, 24, 24},
		radii = {8, 8, 8, 8},
	})
	append(&frame.commands, Render_Command{
		bounds = {2, 2, 10, 10},
		clip = full_clip,
		clip_index = 1,
		data = Paint_Layer_Draw{key = 42, opacity = 1.0, opaque = true},
	})

	// Mock 2x2 red image
	img_bytes := [16]u8{
		255, 0, 0, 255, 255, 0, 0, 255,
		255, 0, 0, 255, 255, 0, 0, 255,
	}
	resolve_img :: proc(data: rawptr, handle: Image_Handle) -> (Image_Pixels, bool) {
		if handle != 7 {return {}, false}
		return {pixels = cast([^]u8)data, width = 2, height = 2, row_pitch_bytes = 8}, true
	}
	append(&frame.commands, Render_Command{
		bounds = {16, 16, 8, 8},
		clip = full_clip,
		data = Paint_Image{handle = 7, uv = {0, 0, 1, 1}},
	})

	// Mock 3x3 A8 glyph
	rasterize_glyph :: proc(data: rawptr, key: Glyph_Key, buf: ^[dynamic]u8) -> (Glyph_Bitmap, bool) {
		resize(buf, 9)
		for &b in buf {b = 255}
		return {pixels = buf[:], width = 3, height = 3, color = false}, true
	}
	glyphs_arr := [1]Text_Glyph{{key = {font = 1, index = 65, pixel_size = 12}, bounds = {20, 6, 3, 3}}}
	append(&frame.commands, Render_Command{
		clip = full_clip,
		data = Paint_Text{glyphs = glyphs_arr[:], color = {solid = {0, 0, 1, 1}}},
	})

	testing.expect(t, cpu_render_frame(&r, target, &frame, {nil, rasterize_glyph}, {&img_bytes[0], resolve_img}))

	// Outside rounded clip corner (4,4) should still be black
	testing.expect_value(t, pixels[4 * 32 + 4], argb(0, 0, 0, 255))
	// Inside layer + clip (8,8) should be green
	testing.expect_value(t, pixels[8 * 32 + 8], argb(0, 255, 0, 255))
	// Scaled red image at (18,18)
	testing.expect_value(t, pixels[18 * 32 + 18], argb(255, 0, 0, 255))
	// Blue glyph at (21,7)
	testing.expect_value(t, pixels[7 * 32 + 21], argb(0, 0, 255, 255))
}

@(test)
dirty_tile_partial_repaint_matches_full_repaint :: proc(t: ^testing.T) {
	r := cpu_init()
	defer cpu_destroy(&r)

	w :: 256
	h :: 192
	partial_px: [w * h]u32
	full_px: [w * h]u32
	partial_target := Target{partial_px[:], w, h, w}
	full_target := Target{full_px[:], w, h, w}

	frame: Paint_Frame
	defer delete(frame.commands)
	frame.viewport = {w, h}
	frame.pixel_density = 1.0
	frame.clear_color = {0.9, 0.9, 0.9, 1.0}
	frame.opaque_backdrop = true
	full_clip := Clip_Rect{0, 0, w, h}

	append(&frame.commands, Render_Command{
		bounds = {10, 10, 80, 30},
		radii = {4, 4, 4, 4},
		clip = full_clip,
		data = Paint_Rect{fill = {solid = {0.2, 0.5, 0.8, 1.0}}},
	})
	append(&frame.commands, Render_Command{
		bounds = {140, 130, 50, 28},
		radii = {4, 4, 4, 4},
		clip = full_clip,
		data = Paint_Rect{fill = {solid = {0.7, 0.7, 0.7, 1.0}}},
	})

	// Frame 1: full damage
	dmg1, has1 := cpu_compute_dirty_rect(&r, &frame, w, h)
	testing.expect(t, has1)
	testing.expect_value(t, dmg1, Clip{0, 0, w, h})
	testing.expect(t, cpu_render_frame(&r, partial_target, &frame, {}, {}, dmg1))

	// Frame 2: identical frame -> zero damage
	_, has2 := cpu_compute_dirty_rect(&r, &frame, w, h)
	testing.expect(t, !has2)

	// Frame 3: hover change on the second button only (140..190, 130..158)
	frame.commands[1].data = Paint_Rect{fill = {solid = {0.3, 0.6, 0.95, 1.0}}}
	dmg3, has3 := cpu_compute_dirty_rect(&r, &frame, w, h)
	testing.expect(t, has3)
	// Must be strictly smaller than full frame (only tiles covering x=128..192, y=128..192)
	testing.expect(t, dmg3.left >= 128 && dmg3.top >= 128 && dmg3.right <= 256 && dmg3.bottom <= 192)
	testing.expect(t, cpu_render_frame(&r, partial_target, &frame, {}, {}, dmg3))

	// Compare against a clean full repaint
	testing.expect(t, cpu_render_frame(&r, full_target, &frame))
	testing.expect_value(t, partial_px, full_px)
}

@(test)
cpu_renderer_overlay_nodes_tint_and_invalidate_dirty_tiles :: proc(t: ^testing.T) {
	r := cpu_init()
	defer cpu_destroy(&r)

	w :: 64
	h :: 64
	pixels: [w * h]u32
	target := Target{pixels[:], w, h, w}

	frame: Paint_Frame
	defer {
		delete(frame.commands)
		delete(frame.overlay_nodes)
	}
	frame.viewport = {w, h}
	frame.pixel_density = 1.0
	frame.clear_color = {0, 0, 0, 1}
	frame.opaque_backdrop = true

	// Premultiplied linear red at 50% alpha: tint = {0.5, 0, 0, 0.5}
	append(&frame.overlay_nodes, Paint_Overlay_Node{
		parent = 0,
		tint   = {0.5, 0.0, 0.0, 0.5},
	})
	append(&frame.commands, Render_Command{
		bounds        = {8, 8, 20, 20},
		clip          = {0, 0, w, h},
		overlay_index = 1,
		data          = Paint_Rect{fill = {solid = {0.0, 1.0, 0.0, 1.0}}},
	})

	dmg1, has1 := cpu_compute_dirty_rect(&r, &frame, w, h)
	testing.expect(t, has1)
	testing.expect(t, cpu_render_frame(&r, target, &frame, {}, {}, dmg1))

	// Linear green (0, 1, 0) tinted with premul red (0.5, 0, 0, 0.5) -> linear (0.5, 0.5, 0.0)
	// sRGB(0.5) = round((1.055 * 0.5^(1/2.4) - 0.055) * 255) = 188
	expected := argb(188, 188, 0, 255)
	testing.expect_value(t, pixels[16 * w + 16], expected)

	// Changing the overlay tint in place must invalidate dirty tiles
	frame.overlay_nodes[0].tint = {0.0, 0.0, 0.5, 0.5}
	dmg2, has2 := cpu_compute_dirty_rect(&r, &frame, w, h)
	testing.expect(t, has2)
	testing.expect(t, cpu_render_frame(&r, target, &frame, {}, {}, dmg2))
	testing.expect_value(t, pixels[16 * w + 16], argb(0, 188, 188, 255))
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {


	@(test)
	noto_sans_glyphs_match_qt :: proc(t: ^testing.T) {
		font_path :: "/usr/share/fonts/noto/NotoSans-Regular.ttf"
		if !os.exists(font_path) {return}

		font, ok := ft_open(font_path, 13 * 64)
		testing.expect(t, ok)
		if !ok {return}
		defer ft_close(font)

		pixels: [64 * 48]u32
		target := Target{pixels[:], 64, 48, 64}
		full := target_clip(target)
		bg := argb(41, 72, 93, 100)
		for &p in pixels {p = bg}

		brush := Brush{argb(35, 38, 39, 255), .Source_Over}
		testing.expect(t, ft_draw_glyph(target, font, ft_glyph_index(font, 'A'), 8, 28, brush, full))
		testing.expect(t, ft_draw_glyph(target, font, ft_glyph_index(font, 'g'), 22, 28, brush, full))
		testing.expect(t, ft_draw_glyph(target, font, ft_glyph_index(font, 'W'), 34, 28, brush, full))

		hash: u32 = 2166136261
		for p in pixels {hash = (hash ~ p) * 16777619}
		testing.expect_value(t, hash, u32(0x0b7e6d46))
	}
}
