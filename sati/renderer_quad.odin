#+private
package sati

import "core:math"
import SDL "vendor:sdl3"

GPU_Clip :: struct {
	bounds: SDL.FRect,
	radii:  [4]f32,
	link:   [4]u32,
}
#assert(size_of(GPU_Clip) == 48)
#assert(CLIP_CAPACITY * size_of(GPU_Clip) <= 16384)

Quad_Instance :: struct {
	bounds       : SDL.FRect,  
	radii        : [4]f32,     
	fill         : SDL.FColor, 
	border_color : SDL.FColor, 
	border_width : [4]f32,     
	uv_rect      : [4]f32,     

	clip         : Clip_Rect,
	kind         : u32,        
	texture_slot : u32,        

	overlay      : [4]f32,     

	effect       : [4]f32,     
	rounded_clip_index : u32,        
}

KIND_RECT     :: 0
KIND_GLYPH    :: 1
KIND_IMAGE    :: 2
KIND_SHADOW   :: 3
KIND_GRADIENT :: 4

SAMPLER_SLOT_CAPACITY :: 16



QUAD_VERTEX_COUNT   :: 4
QUAD_INSTANCE_BYTES :: 156
QUAD_VECTOR_BYTES   :: 16

#assert(size_of(Quad_Instance) == QUAD_INSTANCE_BYTES)
#assert(size_of(SDL.FRect) == QUAD_VECTOR_BYTES)
#assert(size_of(SDL.FColor) == QUAD_VECTOR_BYTES)
#assert(size_of(Clip_Rect) == QUAD_VECTOR_BYTES)
#assert(offset_of(Quad_Instance, uv_rect) == 80)
#assert(offset_of(Quad_Instance, clip) == 96)
#assert(offset_of(Quad_Instance, effect) == 136)
#assert(offset_of(Quad_Instance, kind) == 112)
#assert(offset_of(Quad_Instance, texture_slot) == 116)
#assert(offset_of(Quad_Instance, overlay) == 120)
#assert(offset_of(Quad_Instance, rounded_clip_index) == 152)

QUAD_INSTANCE_CAPACITY   :: 2048

GPU_BATCH_CAPACITY :: (QUAD_INSTANCE_CAPACITY + SAMPLER_SLOT_CAPACITY - 1) /
                     SAMPLER_SLOT_CAPACITY
#assert(GPU_BATCH_CAPACITY * SAMPLER_SLOT_CAPACITY >= QUAD_INSTANCE_CAPACITY)

GPU_Batch :: struct {
	instance_start_index : u32,
	instance_count : u32,
	textures       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUTexture,

	samplers       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUSampler,
	texture_count  : u32,
}

gpu_prepare_clips :: proc(renderer: ^Renderer, frame: ^Paint_Frame, viewport: Clip_Rect, scale: f32) {
    assert(frame.clip_count <= CLIP_CAPACITY)
    renderer.gpu_clips[0] = {}
    for clip_index: u32 = 1; clip_index < frame.clip_count; clip_index += 1 {
        clip := &frame.clips[clip_index]
        assert(clip.parent_index < frame.clip_count)
        rect := paint_clip_rect(clip.bounds, clip.axes, {
            viewport.left / scale, viewport.top / scale,
            viewport.right / scale, viewport.bottom / scale,
        })
        left := max(viewport.left, math.round(rect.left * scale))
        top := max(viewport.top, math.round(rect.top * scale))
        right := min(viewport.right, math.round(rect.right * scale))
        bottom := min(viewport.bottom, math.round(rect.bottom * scale))
        renderer.gpu_clips[clip_index] = {
            bounds = {left, top, max(right - left, 0), max(bottom - top, 0)},
            radii = quad_radii(clip.radii, scale),
            link = {clip.parent_index, 0, 0, 0},
        }
    }
}

gpu_collect_instances :: proc(
    renderer: ^Renderer, frame: ^Paint_Frame, viewport: Clip_Rect, scale: f32, fonts: ^Fonts = nil,
) -> int {
    assert(scale > 0)
    assert(frame.command_count <= PAINT_COMMAND_CAPACITY)
    gpu_prepare_clips(renderer, frame, viewport, scale)
    renderer.gpu.instance_overflow = false
    instance_count := 0
    for command_index: u32 = 0; command_index < frame.command_count; command_index += 1 {
        command := &frame.commands[command_index]
        assert(command.rounded_clip_index < frame.clip_count)
        renderer.gpu_clip_active_index = command.rounded_clip_index
        clip := Clip_Rect{
            max(viewport.left, math.round(command.clip.left * scale)),
            max(viewport.top, math.round(command.clip.top * scale)),
            min(viewport.right, math.round(command.clip.right * scale)),
            min(viewport.bottom, math.round(command.clip.bottom * scale)),
        }
        gpu_collect_primitive(renderer, command, clip, scale, &instance_count, fonts)
        if renderer.gpu.instance_overflow {
            return -1
        }
    }
    return instance_count
}

gpu_collect_primitive :: proc(
    renderer: ^Renderer, command: ^Paint_Command, clip: Clip_Rect, scale: f32, instance_count: ^int, fonts: ^Fonts,
) {
    element_bounds := device_pixel_rect(command.bounds, scale)
    instance: Quad_Instance
    visible := true
    switch data in command.data {
    case Paint_Rect:
        instance = {
            bounds = element_bounds, radii = quad_radii(command.radii, scale),
            fill = color_to_fcolor(data.fill),
            border_color = color_to_fcolor(data.border_color),
            border_width = {
                data.border_width.left * scale, data.border_width.top * scale,
                data.border_width.right * scale, data.border_width.bottom * scale,
            },
            clip = clip, kind = KIND_RECT, overlay = command.overlay,
        }
    case Paint_Text:
        gpu_append_text(renderer, command, data, clip, scale, instance_count, fonts)
        return
    case Paint_Image:
        gpu_append_image(renderer, command, data, clip, scale, instance_count)
        return
    case Paint_Gradient:
        instance = quad_instance_from_gradient(
            renderer, element_bounds, command.radii, data, clip, scale, command.overlay)
    case Paint_Shadow:
        if data.inset {
            instance, visible = quad_instance_from_inset_shadow(
                renderer, element_bounds, command.radii, data, clip, scale, command.overlay)
        } else {
            instance, visible = quad_instance_from_shadow(
                renderer, element_bounds, command.radii, data, clip, scale, command.overlay)
        }
    case Paint_Border:
        instance, visible = quad_instance_from_ring(
            renderer, element_bounds, command.radii, data, clip, scale, command.overlay)
    case:
        return
    }
    if visible {
        _ = gpu_append_instance(renderer, instance, instance_count)
    }
}

gpu_append_instance :: proc(renderer: ^Renderer, instance: Quad_Instance, instance_count: ^int) -> bool {
	if instance_count^ == QUAD_INSTANCE_CAPACITY {
		renderer.gpu.instance_overflow = true
		gpu_report_overflow(renderer)
		return false
	}
	assert(renderer.gpu.batch_count > 0, "gpu_append_instance: no active batch")
	batch := &renderer.gpu.batches[renderer.gpu.batch_count - 1]
	assert(batch.instance_start_index + batch.instance_count == u32(instance_count^))
	renderer.gpu.instances[instance_count^] = instance
	renderer.gpu.instances[instance_count^].rounded_clip_index = renderer.gpu_clip_active_index
	batch.instance_count += 1
	instance_count^ += 1
	return true
}

quad_instance_from_shadow :: proc(
	renderer: ^Renderer,
	element_bounds: SDL.FRect,
	corner_radii: [4]f32,
	shadow: Paint_Shadow,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if shadow.color.a <= 0 || element_bounds.w <= 0 || element_bounds.h <= 0 {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	blur_padding_px   := 3 * sigma + 1

	shape_left   := element_bounds.x + shadow.offset.x * scale - spread
	shape_top    := element_bounds.y + shadow.offset.y * scale - spread
	shape_width  := element_bounds.w + 2 * spread
	shape_height := element_bounds.h + 2 * spread
	if shape_width <= 0 || shape_height <= 0 {
		return {}, false
	}

	radii := quad_radii(corner_radii, scale)
	return {
		bounds = {
			x = shape_left - blur_padding_px,
			y = shape_top - blur_padding_px,
			w = shape_width + 2 * blur_padding_px,
			h = shape_height + 2 * blur_padding_px,
		},
		radii        = {
			max(radii[0] + spread, 0), max(radii[1] + spread, 0),
			max(radii[2] + spread, 0), max(radii[3] + spread, 0),
		},
		fill         = color_to_fcolor(shadow.color),
		border_color = {0, 0, 0, 0},
		border_width = {0, 0, 0, 0},
		uv_rect      = {0, 0, 0, 0},
		clip         = clip,
		kind         = KIND_SHADOW,
		texture_slot = 0,
		overlay      = overlay,
		effect       = {sigma, shape_width, shape_height, 0},
	}, true
}

quad_instance_from_gradient :: proc(
	renderer: ^Renderer,
	element_bounds: SDL.FRect,
	corner_radii: [4]f32,
	gradient: Paint_Gradient,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> Quad_Instance {
	angle_radians := gradient.angle_degrees * math.RAD_PER_DEG
	direction := [2]f32{math.cos_f32(angle_radians), math.sin_f32(angle_radians)}

	extent := max(abs(direction.x) * element_bounds.w + abs(direction.y) * element_bounds.h, 1)
	return {
		bounds       = element_bounds,
		radii        = quad_radii(corner_radii, scale),
		fill         = color_to_fcolor(gradient.start),
		border_color = color_to_fcolor(gradient.end),
		uv_rect      = {direction.x / extent, direction.y / extent, 0, 0},
		clip         = clip,
		kind         = KIND_GRADIENT,
		overlay      = overlay,
	}
}

quad_instance_from_ring :: proc(
	renderer: ^Renderer,
	element_bounds: SDL.FRect,
	corner_radii: [4]f32,
	border: Paint_Border,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	inset := border.inset * scale
	outer := SDL.FRect{
		x = element_bounds.x + inset,
		y = element_bounds.y + inset,
		w = element_bounds.w - 2 * inset,
		h = element_bounds.h - 2 * inset,
	}
	if border.color.a <= 0 || outer.w <= 0 || outer.h <= 0 {
		return {}, false
	}

	radii := quad_radii(corner_radii, scale)
	radii = {
		max(radii[0] - inset, 0), max(radii[1] - inset, 0),
		max(radii[2] - inset, 0), max(radii[3] - inset, 0),
	}
	return {
		bounds       = outer,
		radii        = radii,
		fill         = {0, 0, 0, 0},
		border_color = color_to_fcolor(border.color),
		border_width = {
			border.width.left * scale,
			border.width.top * scale,
			border.width.right * scale,
			border.width.bottom * scale,
		},
		clip         = clip,
		kind         = KIND_RECT,
		overlay      = overlay,
	}, true
}

quad_instance_from_inset_shadow :: proc(
	renderer: ^Renderer,
	element_bounds: SDL.FRect,
	corner_radii: [4]f32,
	shadow: Paint_Shadow,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if shadow.color.a <= 0 || element_bounds.w <= 0 || element_bounds.h <= 0 {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	hole := SDL.FRect{
		x = element_bounds.x + shadow.offset.x * scale + spread,
		y = element_bounds.y + shadow.offset.y * scale + spread,
		w = element_bounds.w - 2 * spread,
		h = element_bounds.h - 2 * spread,
	}
	if hole.w <= 0 || hole.h <= 0 {
		return {
			bounds = element_bounds,
			radii = quad_radii(corner_radii, scale),
			fill = color_to_fcolor(shadow.color),
			clip = clip,
			kind = KIND_RECT,
			overlay = overlay,
		}, true
	}

	radii := quad_radii(corner_radii, scale)
	return {
		bounds       = element_bounds,
		radii        = radii,
		border_width = {
			max(radii[0] - spread, 0), max(radii[1] - spread, 0),
			max(radii[2] - spread, 0), max(radii[3] - spread, 0),
		},
		uv_rect      = {hole.x - element_bounds.x, hole.y - element_bounds.y, hole.w, hole.h},
		fill         = color_to_fcolor(shadow.color),
		clip         = clip,
		kind         = KIND_SHADOW,
		overlay      = overlay,
		effect       = {sigma, hole.w, hole.h, 1},
	}, true
}

device_pixel_rect :: proc(bounding_box: Paint_Bounds, scale: f32) -> SDL.FRect {
    assert(scale > 0)
    left := math.round(bounding_box.x * scale)
    top := math.round(bounding_box.y * scale)
    right := math.round((bounding_box.x + bounding_box.width) * scale)
    bottom := math.round((bounding_box.y + bounding_box.height) * scale)
    return {x = left, y = top, w = right - left, h = bottom - top}
}

quad_radii :: proc(corner_radii: [4]f32, scale: f32) -> [4]f32 {
    assert(scale > 0)
    return {
        corner_radii[0] * scale,
        corner_radii[1] * scale,
        corner_radii[2] * scale,
        corner_radii[3] * scale,
    }
}

color_to_fcolor :: proc(color: Paint_Color) -> SDL.FColor {
    return {
        srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
        clamp(color.a / 255, 0, 1),
    }
}

fcolor_to_linear :: proc(color: SDL.FColor) -> SDL.FColor {
	return {
		srgb_to_linear_f32(color.r),
		srgb_to_linear_f32(color.g),
		srgb_to_linear_f32(color.b),
		color.a,
	}
}

gpu_report_overflow :: proc(renderer: ^Renderer) {
	if .Instance_Overflow in renderer.warnings {
		return
	}
	renderer.warnings += {.Instance_Overflow}
	log_warning(
		"SDL_GPU: the frame needs more instances than QUAD_INSTANCE_CAPACITY allows",
		"the frame is rejected to avoid drawing partial UI",
		"raise QUAD_INSTANCE_CAPACITY; the vertex buffer size is derived from it",
	)
}

gpu_begin_batch :: proc(renderer: ^Renderer, instance_start_index: u32) {
	assert(renderer.gpu.batch_count < GPU_BATCH_CAPACITY, "gpu_begin_batch: capacity exceeded")
	assert(instance_start_index < QUAD_INSTANCE_CAPACITY, "gpu_begin_batch: no instance space left")
	if renderer.gpu.batch_count > 0 {
		previous := &renderer.gpu.batches[renderer.gpu.batch_count - 1]

		assert(previous.texture_count == SAMPLER_SLOT_CAPACITY)
		assert(previous.instance_count >= SAMPLER_SLOT_CAPACITY)
		assert(previous.instance_start_index + previous.instance_count == instance_start_index)
	}
	renderer.gpu.batch_count += 1
	batch := &renderer.gpu.batches[renderer.gpu.batch_count - 1]
	batch^ = {instance_start_index = instance_start_index}
}

gpu_sampler_slot :: proc(
	renderer: ^Renderer,
	texture: ^SDL.GPUTexture,
	sampler: ^SDL.GPUSampler,
	instance_count: u32,
) -> int {
	assert(texture != nil, "gpu_sampler_slot: texture must not be nil")
	assert(sampler != nil, "gpu_sampler_slot: sampler must not be nil")
	assert(renderer.gpu.batch_count > 0, "gpu_sampler_slot: no active batch")
	batch := &renderer.gpu.batches[renderer.gpu.batch_count - 1]

	for slot in 0 ..< batch.texture_count {
		if batch.textures[slot] == texture {

			assert(batch.samplers[slot] == sampler,
				"gpu_sampler_slot: one texture bound with two samplers")
			return int(slot)
		}
	}
	if batch.texture_count == SAMPLER_SLOT_CAPACITY {
		gpu_begin_batch(renderer, instance_count)
		batch = &renderer.gpu.batches[renderer.gpu.batch_count - 1]
	}
	batch.textures[batch.texture_count] = texture
	batch.samplers[batch.texture_count] = sampler
	batch.texture_count += 1
	return int(batch.texture_count - 1)
}
