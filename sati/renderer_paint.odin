#+private
package sati

import "core:math"

// std430 vec4 rows. Row zero stores the context's record stride. Each record
// is an axis/count row, its premultiplied colors, then its packed offsets.
// Paint indices remain logical 1-based record indices throughout the renderer.
GPU_Gradient_Row :: [4]f32
#assert(size_of(GPU_Gradient_Row) == 16)

GPU_OVERLAY_BUFFER_BYTES :: u32((PAINT_OVERLAY_NODE_CAPACITY + 1) * size_of(Paint_Overlay_Node))
#assert(size_of(Paint_Overlay_Node) == 32) // uvec4 meta + vec4 tint in std430

gpu_gradient_stride :: proc(stop_count: int) -> int {
	return 1 + stop_count + (stop_count + 3) / 4
}

gpu_reserve_paints :: proc(renderer: ^Renderer, limits: Limits) -> bool {
	stride := gpu_gradient_stride(limits.gradient_stops)
	rows, error := make([]GPU_Gradient_Row, 1 + limits.gradient_paints * stride, renderer.allocator)
	if error != nil {return false}
	rows[0].x = f32(stride)
	renderer.gradient_rows = rows
	renderer.gradient_stride = stride
	return true
}

gpu_pack_gradient :: proc(rows: []GPU_Gradient_Row, paint: ^Paint_Gradient, scale: f32) {
	count := len(paint.stops)
	assert(count >= 2 && count <= GRADIENT_STOP_MAX && gpu_gradient_stride(count) <= len(rows))
	bounds := device_pixel_rect(paint.bounds, scale)
	angle := paint.angle_degrees * math.RAD_PER_DEG
	direction := [2]f32{math.cos_f32(angle), math.sin_f32(angle)}
	extent := max(abs(direction.x) * bounds.w + abs(direction.y) * bounds.h, 1)
	axis := direction / extent
	rows[0] = {
		axis.x, axis.y, 0.5 - (bounds.x + bounds.w * 0.5) * axis.x -
		(bounds.y + bounds.h * 0.5) * axis.y, f32(count),
	}
	offset_rows := rows[1 + count:]
	for i in 0 ..< count {
		stop := paint.stops[i]
		color := paint_color_linear(stop.color)
		color.rgb *= color.a
		rows[1 + i] = color
		offset_rows[i / 4][i % 4] = stop.offset
	}
}

gpu_prepare_paints :: proc(renderer: ^Renderer, frame: ^Paint_Frame, scale: f32) {
	assert(int(frame.gradient_count) <= len(frame.gradients))
	renderer.gpu.gradient_count = frame.gradient_count
	stride := renderer.gradient_stride
	for i: u32 = 0; i < frame.gradient_count; i += 1 {
		start := 1 + int(i) * stride
		gpu_pack_gradient(renderer.gradient_rows[start:start + stride], &frame.gradients[i], scale)
	}
	assert(frame.overlay_node_count <= PAINT_OVERLAY_NODE_CAPACITY)
	renderer.gpu.overlay_node_count = frame.overlay_node_count
	renderer.gpu.overlay_nodes[0] = {}
	for i: u32 = 0; i < frame.overlay_node_count; i += 1 {
		renderer.gpu.overlay_nodes[i + 1] = frame.overlay_nodes[i]
	}
}
