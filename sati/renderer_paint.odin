#+private
package sati

import "core:math"

// std430, six vec4s. Shared by every glyph/primitive using the same paint domain.
GPU_Gradient :: struct {
	colors: [GRADIENT_STOP_MAX][4]f32,
	offsets: [4]f32,
	axis: [4]f32, // dot(screen.xy, axis.xy) + axis.z; axis.w = stop count
}
#assert(size_of(GPU_Gradient) == 96)

GPU_GRADIENT_BUFFER_BYTES :: u32((PAINT_GRADIENT_CAPACITY + 1) * size_of(GPU_Gradient))
GPU_OVERLAY_BUFFER_BYTES :: u32((PAINT_OVERLAY_NODE_CAPACITY + 1) * size_of(Paint_Overlay_Node))
#assert(size_of(Paint_Overlay_Node) == 32) // uvec4 meta + vec4 tint in std430

gpu_gradient :: proc(paint: Paint_Gradient, scale: f32) -> GPU_Gradient {
	gradient := paint.value
	assert(gradient.count >= 2 && gradient.count <= GRADIENT_STOP_MAX)
	bounds := device_pixel_rect(paint.bounds, scale)
	angle := gradient.angle_degrees * math.RAD_PER_DEG
	direction := [2]f32{math.cos_f32(angle), math.sin_f32(angle)}
	extent := max(abs(direction.x) * bounds.w + abs(direction.y) * bounds.h, 1)
	axis := direction / extent
	result := GPU_Gradient{axis = {
		axis.x, axis.y, 0.5 - (bounds.x + bounds.w * 0.5) * axis.x -
		(bounds.y + bounds.h * 0.5) * axis.y, f32(gradient.count),
	}}
	for i in 0 ..< GRADIENT_STOP_MAX {
		stop := gradient.stops[min(i, int(gradient.count) - 1)]
		color := paint_color_linear(stop.color)
		result.colors[i] = {color[0] * color[3], color[1] * color[3], color[2] * color[3], color[3]}
		result.offsets[i] = stop.offset
	}
	return result
}

gpu_prepare_paints :: proc(renderer: ^Renderer, frame: ^Paint_Frame, scale: f32) {
	assert(frame.gradient_count <= PAINT_GRADIENT_CAPACITY)
	renderer.gpu.gradient_count = frame.gradient_count
	renderer.gpu.gradients[0] = {}
	for i: u32 = 0; i < frame.gradient_count; i += 1 {
		renderer.gpu.gradients[i + 1] = gpu_gradient(frame.gradients[i], scale)
	}
	assert(frame.overlay_node_count <= PAINT_OVERLAY_NODE_CAPACITY)
	renderer.gpu.overlay_node_count = frame.overlay_node_count
	renderer.gpu.overlay_nodes[0] = {}
	for i: u32 = 0; i < frame.overlay_node_count; i += 1 {
		renderer.gpu.overlay_nodes[i + 1] = frame.overlay_nodes[i]
	}
}
