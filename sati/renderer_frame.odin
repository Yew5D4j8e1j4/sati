#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

PRESENT_VERTEX_COUNT :: 3

gpu_render :: proc(
	renderer: ^Renderer,
	paint_frame: ^Paint_Frame,
	clear_color: SDL.FColor,
	scale: f32,
	fonts: ^Fonts,
) {
	assert(scale > 0, "gpu_render: scale must be positive")

	assert(gpu_available(renderer), "gpu_render: gpu_init must succeed first")

	renderer.atlas.frame_index += 1

	command_buffer := SDL.AcquireGPUCommandBuffer(renderer.gpu.device)
	if command_buffer == nil {
		gpu_mark_device_lost(renderer,
			"SDL_GPU: failed to acquire a command buffer",
			"the device is lost; it is rebuilt before the next frame",
		)
		return
	}

	swapchain_texture : ^SDL.GPUTexture
	width_px, height_px : u32
	if !SDL.AcquireGPUSwapchainTexture(
		command_buffer,
		renderer.gpu.window,
		&swapchain_texture,
		&width_px,
		&height_px,
	) {
		_ = SDL.SubmitGPUCommandBuffer(command_buffer)

		if .MINIMIZED in SDL.GetWindowFlags(renderer.gpu.window) {
			return
		}
		gpu_mark_device_lost(renderer,
			"SDL_GPU: failed to acquire the swapchain texture",
			"the window or the device is unusable; the device is rebuilt next frame",
		)
		return
	}

	if swapchain_texture == nil {
		_ = SDL.SubmitGPUCommandBuffer(command_buffer)
		return
	}

	renderer.gpu.batch_count = 0
	gpu_begin_batch(renderer, 0)
	viewport := Clip_Rect{left = 0, top = 0, right = f32(width_px), bottom = f32(height_px)}
	instance_count := gpu_collect_instances(renderer, paint_frame, viewport, scale, fonts)
	gpu_render_target(renderer, command_buffer, swapchain_texture, width_px, height_px,
		max(instance_count, 0), clear_color)

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		gpu_mark_device_lost(renderer,
			"SDL_GPU: failed to submit the command buffer",
			"the device is in an error state; it is rebuilt before the next frame",
		)
	}
}

gpu_render_target :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
	width_px, height_px: u32,
	instance_count: int,
	clear_color: SDL.FColor,
) {
	assert(command_buffer != nil, "gpu_render_target: command buffer must not be nil")
	assert(swapchain_texture != nil, "gpu_render_target: target must not be nil")

	gpu_upload_frame(renderer, command_buffer, instance_count)
	if !gpu_ensure_offscreen(renderer, width_px, height_px) {
		gpu_mark_device_lost(renderer,
			"SDL_GPU: failed to create the offscreen scene target",
			"linear blending needs an sRGB attachment; the frame is dropped",
		)
		return
	}

	if instance_count > 0 {

		viewport_size_px := [2]f32{f32(width_px), f32(height_px)}
		SDL.PushGPUVertexUniformData(
			command_buffer,
			GPU_VIEWPORT_UNIFORM_SLOT,
			&viewport_size_px,
			u32(size_of(viewport_size_px)),
		)
		SDL.PushGPUFragmentUniformData(command_buffer, 0, &renderer.gpu_clips, u32(size_of(renderer.gpu_clips)))
	}

	gpu_draw_scene(renderer, command_buffer, instance_count, clear_color)
	gpu_present_scene(renderer, command_buffer, swapchain_texture)
}

gpu_upload_frame :: proc(renderer: ^Renderer, command_buffer: ^SDL.GPUCommandBuffer,
	instance_count: int) {
	if instance_count == 0 && !atlas_has_pending_upload(renderer) {
		return
	}
	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	atlas_upload(renderer, copy_pass)
	if instance_count > 0 && renderer.gpu.gradient_count > 0 {
		rows := 1 + int(renderer.gpu.gradient_count) * renderer.gradient_stride
		size := u32(rows * size_of(GPU_Gradient_Row))
		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.gradient_transfer, true)
		assert(mapped != nil, "gpu_upload_frame: failed to map gradient buffer")
		mem.copy(mapped, raw_data(renderer.gradient_rows), int(size))
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.gradient_transfer)
		SDL.UploadToGPUBuffer(copy_pass,
			{transfer_buffer = renderer.gpu.gradient_transfer},
			{buffer = renderer.gpu.gradient_buffer, size = size}, true)
	}
	if instance_count > 0 && renderer.gpu.overlay_node_count > 0 {
		size := u32((renderer.gpu.overlay_node_count + 1) * size_of(Paint_Overlay_Node))
		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.overlay_transfer, true)
		assert(mapped != nil, "gpu_upload_frame: failed to map overlay buffer")
		mem.copy(mapped, &renderer.gpu.overlay_nodes[0], int(size))
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.overlay_transfer)
		SDL.UploadToGPUBuffer(copy_pass,
			{transfer_buffer = renderer.gpu.overlay_transfer},
			{buffer = renderer.gpu.overlay_buffer, size = size}, true)
	}
	if instance_count > 0 {
		assert(instance_count <= QUAD_INSTANCE_CAPACITY, "gpu_upload_frame: capacity exceeded")

		upload_size_bytes := u32(instance_count * QUAD_INSTANCE_BYTES)

		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.transfer_buffer, true)
		assert(mapped != nil, "gpu_upload_frame: failed to map transfer buffer")
		mem.copy(mapped, raw_data(renderer.gpu.instances[:]), int(upload_size_bytes))
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.transfer_buffer)

		SDL.UploadToGPUBuffer(
			copy_pass,
			{transfer_buffer = renderer.gpu.transfer_buffer, offset = 0},
			{buffer = renderer.gpu.vertex_buffer, offset = 0, size = upload_size_bytes},
			true,
		)
	}
	SDL.EndGPUCopyPass(copy_pass)
}

gpu_draw_scene :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	instance_count: int,
	clear_color: SDL.FColor,
) {
	assert(renderer.gpu.offscreen_texture != nil, "gpu_draw_scene: no offscreen target")
	color_target := SDL.GPUColorTargetInfo{
		texture     = renderer.gpu.offscreen_texture,
		clear_color = {
			srgb_to_linear_f32(clear_color.r),
			srgb_to_linear_f32(clear_color.g),
			srgb_to_linear_f32(clear_color.b),
			clear_color.a,
		},
		load_op     = .CLEAR,
		store_op    = .STORE,

		cycle       = false,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	assert(render_pass != nil, "gpu_draw_scene: BeginGPURenderPass returned nil")

	if instance_count > 0 {
		SDL.BindGPUGraphicsPipeline(render_pass, renderer.gpu.quad_pipeline)
		paint_buffers := [2]^SDL.GPUBuffer{
			renderer.gpu.gradient_buffer, renderer.gpu.overlay_buffer,
		}
		SDL.BindGPUFragmentStorageBuffers(render_pass, 0, &paint_buffers[0], 2)
		for batch_index in 0 ..< renderer.gpu.batch_count {
			gpu_draw_batch(renderer, render_pass, &renderer.gpu.batches[batch_index])
		}
	}
	SDL.EndGPURenderPass(render_pass)
}

gpu_present_scene :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
) {
	assert(renderer.gpu.offscreen_texture != nil, "gpu_present_scene: no offscreen texture")
	color_target := SDL.GPUColorTargetInfo{
		texture     = swapchain_texture,
		clear_color = {0, 0, 0, 1},
		load_op     = .CLEAR,
		store_op    = .STORE,
		cycle       = true,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	assert(render_pass != nil, "gpu_present_scene: BeginGPURenderPass returned nil")

	SDL.BindGPUGraphicsPipeline(render_pass, renderer.gpu.present_pipeline)
	binding := SDL.GPUTextureSamplerBinding{
		texture = renderer.gpu.offscreen_texture,
		sampler = renderer.gpu.present_sampler,
	}
	SDL.BindGPUFragmentSamplers(render_pass, 0, &binding, 1)
	SDL.DrawGPUPrimitives(render_pass, PRESENT_VERTEX_COUNT, 1, 0, 0)
	SDL.EndGPURenderPass(render_pass)
}

gpu_ensure_offscreen :: proc(renderer: ^Renderer, width_px, height_px: u32) -> bool {
	assert(width_px > 0, "gpu_ensure_offscreen: width must be positive")
	assert(height_px > 0, "gpu_ensure_offscreen: height must be positive")
	if renderer.gpu.offscreen_texture != nil && renderer.gpu.offscreen_width_px == width_px &&
	   renderer.gpu.offscreen_height_px == height_px {
		return true
	}

	if renderer.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
		renderer.gpu.offscreen_texture = nil
	}
	renderer.gpu.offscreen_width_px = 0
	renderer.gpu.offscreen_height_px = 0

	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = SCENE_COLOR_FORMAT,
		usage                = {.COLOR_TARGET, .SAMPLER},
		width                = width_px,
		height               = height_px,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to allocate a %dx%d scene texture", width_px, height_px),
			sdl_error(),
			"R8G8B8A8_UNORM_SRGB as a render target and sampler is core Vulkan support",
		)
		return false
	}
	renderer.gpu.offscreen_texture = texture
	renderer.gpu.offscreen_width_px = width_px
	renderer.gpu.offscreen_height_px = height_px
	return true
}

gpu_draw_batch :: proc(renderer: ^Renderer, render_pass: ^SDL.GPURenderPass, batch: ^GPU_Batch) {
	assert(batch.instance_count > 0, "gpu_draw_batch: empty batch")

	assert(batch.texture_count <= SAMPLER_SLOT_CAPACITY, "gpu_draw_batch: too many textures")
	assert(batch.instance_start_index + batch.instance_count <= QUAD_INSTANCE_CAPACITY)

	vertex_binding := SDL.GPUBufferBinding{
		buffer = renderer.gpu.vertex_buffer,
		offset = batch.instance_start_index * QUAD_INSTANCE_BYTES,
	}
	SDL.BindGPUVertexBuffers(render_pass, GPU_INSTANCE_BUFFER_SLOT, &vertex_binding, 1)

	sampler_bindings: [SAMPLER_SLOT_CAPACITY]SDL.GPUTextureSamplerBinding
	for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
		sampler_bindings[slot] = {
			texture = renderer.gpu.fallback_texture,
			sampler = renderer.atlas.sampler,
		}
	}
	for slot in 0 ..< batch.texture_count {
		sampler_bindings[slot] = {
			texture = batch.textures[slot],
			sampler = batch.samplers[slot],
		}
	}
	SDL.BindGPUFragmentSamplers(
		render_pass, GPU_TEXTURE_SAMPLER_SLOT, &sampler_bindings[0], SAMPLER_SLOT_CAPACITY,
	)
	SDL.DrawGPUPrimitives(render_pass, QUAD_VERTEX_COUNT, batch.instance_count, 0, 0)
}
