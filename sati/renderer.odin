#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"
import "core:math"

GPU_Renderer :: struct {
	window             : ^SDL.Window,
	device             : ^SDL.GPUDevice,
	swapchain_format   : SDL.GPUTextureFormat,
	quad_pipeline      : ^SDL.GPUGraphicsPipeline,
	present_pipeline   : ^SDL.GPUGraphicsPipeline,
	present_sampler    : ^SDL.GPUSampler,
	vertex_buffer      : ^SDL.GPUBuffer,
	transfer_buffer    : ^SDL.GPUTransferBuffer,
	gradient_buffer    : ^SDL.GPUBuffer,
	gradient_transfer  : ^SDL.GPUTransferBuffer,
	gradients          : [PAINT_GRADIENT_CAPACITY + 1]GPU_Gradient,
	gradient_count     : u32,
	overlay_buffer     : ^SDL.GPUBuffer,
	overlay_transfer   : ^SDL.GPUTransferBuffer,
	overlay_nodes      : [PAINT_OVERLAY_NODE_CAPACITY + 1]Paint_Overlay_Node,
	overlay_node_count : u32,
	image_sampler      : ^SDL.GPUSampler,
	fallback_texture   : ^SDL.GPUTexture,

	offscreen_texture  : ^SDL.GPUTexture,
	offscreen_width_px : u32,
	offscreen_height_px: u32,
	instances          : [QUAD_INSTANCE_CAPACITY]Quad_Instance,
	batches            : [GPU_BATCH_CAPACITY]GPU_Batch,
	batch_count        : u32,

	device_lost        : bool,
	prefer_low_power   : bool,
	instance_overflow  : bool,
}

// Only renderer-owned storage is reachable by backend functions.
Renderer :: struct {
	allocator: mem.Allocator,
	gpu: GPU_Renderer,
	atlas: Glyph_Atlas,
	image_pool: []GPU_Image,
	image_pages: [IMAGE_ATLAS_CLASS_COUNT]^Image_Atlas_Page,
	gpu_clips: [CLIP_CAPACITY]GPU_Clip,
	gpu_recovery_not_before_ms: u64,
	warnings: bit_set[Render_Warning],
}

Render_Warning :: enum { Device_Lost, Instance_Overflow, Atlas_Full, Unknown_Image, Frame_Skipped }

GPU_RECOVERY_RETRY_MS :: 1000
CLIP_CAPACITY :: 128
CLIP_DEPTH_MAX :: 16
PAINT_GRADIENT_CAPACITY :: 512
PAINT_OVERLAY_NODE_CAPACITY :: 1024
PAINT_OVERLAY_DEPTH_MAX :: 16

gpu_paint_supported :: proc(frame: ^Paint_Frame) -> bool {
	if len(frame.clips) > CLIP_CAPACITY || len(frame.gradients) > PAINT_GRADIENT_CAPACITY ||
	   len(frame.overlay_nodes) > PAINT_OVERLAY_NODE_CAPACITY {
		log_error("SDL_GPU: frame exceeds the paint table capacities", "frame rejected", "")
		return false
	}
	for _, index in frame.clips {
		current := u32(index)
		for _ in 0 ..< CLIP_DEPTH_MAX {
			if current == 0 {break}
			current = frame.clips[current].parent_index
		}
		if current != 0 {
			log_error("SDL_GPU: frame exceeds the shader's clip depth", "frame rejected", "")
			return false
		}
	}
	for _, index in frame.overlay_nodes {
		current := u32(index + 1)
		for _ in 0 ..< PAINT_OVERLAY_DEPTH_MAX {
			if current == 0 {break}
			current = frame.overlay_nodes[current - 1].parent
		}
		if current != 0 {
			log_error("SDL_GPU: frame exceeds the shader's overlay depth", "frame rejected", "")
			return false
		}
	}
	return true
}

gpu_create_device :: proc(renderer: ^Renderer, window: ^SDL.Window) -> bool {
	assert(window != nil, "gpu_create_device: window must not be nil")


	device_properties := SDL.CreateProperties()
	if device_properties == 0 {
		log_error(
			"SDL_GPU: failed to create device properties",
			sdl_error(),
			"the GPU device cannot be configured",
		)
		return false
	}
	defer SDL.DestroyProperties(device_properties)
	_ = SDL.SetBooleanProperty(device_properties,
		SDL.PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true)
	_ = SDL.SetBooleanProperty(device_properties,
		SDL.PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, ODIN_DEBUG)
	_ = SDL.SetBooleanProperty(device_properties,
		SDL.PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN, renderer.gpu.prefer_low_power)
	renderer.gpu.device = SDL.CreateGPUDeviceWithProperties(device_properties)
	if renderer.gpu.device == nil {
		log_error(
			"SDL_GPU: failed to create the GPU device",
			sdl_error(),
			"a driver was chosen but the device failed; SDL_GPU_DRIVER=vulkan may change it",
		)
		return false
	}

	if !SDL.ClaimWindowForGPUDevice(renderer.gpu.device, window) {
		log_error(
			"SDL_GPU: failed to claim the window for the device",
			sdl_error(),
			"SDL_GPU cannot claim SDL_WINDOW_TRANSPARENT; leave that flag out of window_flags",
		)
		SDL.DestroyGPUDevice(renderer.gpu.device)
		renderer.gpu.device = nil
		return false
	}
	return true
}

gpu_init :: proc(renderer: ^Renderer, window: ^SDL.Window, prefer_low_power := true) -> bool {
	assert(window != nil, "gpu_init: window must not be nil")
	renderer.gpu.window = window
	renderer.gpu.prefer_low_power = prefer_low_power

	if !gpu_create_device(renderer, window) {
		return false
	}

	renderer.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, window)
	renderer.gpu.device_lost = false

	if !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) ||
	   !gpu_create_buffers(renderer) || !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {
		gpu_shutdown(renderer)
		return false
	}

	fmt.eprintln(
		"SDL_GPU:", SDL.GetGPUDeviceDriver(renderer.gpu.device),
		"| device:", SDL.GetStringProperty(
			SDL.GetGPUDeviceProperties(renderer.gpu.device), SDL.PROP_GPU_DEVICE_NAME_STRING, "unknown",
		),
		"| swapchain:", renderer.gpu.swapchain_format,
		"| blending: linear, scene target R8G8B8A8_UNORM_SRGB",
	)
	return true
}

gpu_recover_device :: proc(renderer: ^Renderer) -> bool {
	assert(renderer.gpu.device_lost, "gpu_recover_device: called without a lost device")
	gpu_release_device(renderer, false)

	// gpu_release_device clears this state; keep the lost flag until a new device exists.
	renderer.gpu.device_lost = true

	if !gpu_create_device(renderer, renderer.gpu.window) {
		return false
	}
	renderer.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, renderer.gpu.window)
	if !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) ||
	   !gpu_create_buffers(renderer) || !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {
		gpu_release_device(renderer, false)
		renderer.gpu.device_lost = true
		return false
	}

	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		if renderer.atlas.pages[page_index].used_height_px > 0 {
			renderer.atlas.pages[page_index].dirty = true
		}
	}

	renderer.gpu.device_lost = false
	log_note("SDL_GPU: device rebuilt")
	return true
}

gpu_release_device :: proc(renderer: ^Renderer, wait_for_idle: bool) {
	if renderer.gpu.device == nil {
		return
	}

	if wait_for_idle {
		if !SDL.WaitForGPUIdle(renderer.gpu.device) {
			log_warning(
				"SDL_GPU: the device did not go idle before shutdown",
				sdl_error(),
				"resources are released anyway; the driver may report in-flight use",
			)
		}
	}

	if renderer.gpu.vertex_buffer != nil {
		SDL.ReleaseGPUBuffer(renderer.gpu.device, renderer.gpu.vertex_buffer)
	}
	if renderer.gpu.transfer_buffer != nil {
		SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, renderer.gpu.transfer_buffer)
	}
	if renderer.gpu.gradient_buffer != nil {SDL.ReleaseGPUBuffer(renderer.gpu.device, renderer.gpu.gradient_buffer)}
	if renderer.gpu.gradient_transfer != nil {SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, renderer.gpu.gradient_transfer)}
	if renderer.gpu.overlay_buffer != nil {SDL.ReleaseGPUBuffer(renderer.gpu.device, renderer.gpu.overlay_buffer)}
	if renderer.gpu.overlay_transfer != nil {SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, renderer.gpu.overlay_transfer)}
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		if renderer.atlas.pages[page_index].texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.atlas.pages[page_index].texture)
		}
	}
	if renderer.atlas.sampler != nil {
		SDL.ReleaseGPUSampler(renderer.gpu.device, renderer.atlas.sampler)
	}
	if renderer.atlas.transfer_buffer != nil {
		SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, renderer.atlas.transfer_buffer)
	}
	for &image in renderer.image_pool {
		gpu_release_image(renderer, image)
		image = {}
	}
	if renderer.gpu.image_sampler != nil {
		SDL.ReleaseGPUSampler(renderer.gpu.device, renderer.gpu.image_sampler)
	}
	if renderer.gpu.fallback_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.fallback_texture)
	}
	if renderer.gpu.present_sampler != nil {
		SDL.ReleaseGPUSampler(renderer.gpu.device, renderer.gpu.present_sampler)
	}
	if renderer.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
	}
	if renderer.gpu.quad_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(renderer.gpu.device, renderer.gpu.quad_pipeline)
	}
	if renderer.gpu.present_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(renderer.gpu.device, renderer.gpu.present_pipeline)
	}
	if renderer.gpu.window != nil {
		SDL.ReleaseWindowFromGPUDevice(renderer.gpu.device, renderer.gpu.window)
	}
	SDL.DestroyGPUDevice(renderer.gpu.device)

	window := renderer.gpu.window
	renderer.gpu = {}
	renderer.gpu.window = window

	renderer.atlas.sampler = nil
	renderer.atlas.transfer_buffer = nil
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		renderer.atlas.pages[page_index].texture = nil
	}
}

gpu_shutdown :: proc(renderer: ^Renderer) {
	gpu_release_device(renderer, true)
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		if len(renderer.atlas.pages[page_index].pixels) > 0 {
			_ = mem.free_bytes(renderer.atlas.pages[page_index].pixels, renderer.allocator)
		}
	}
	renderer.gpu = {}
	renderer.atlas = {}
	delete(renderer.image_pool, renderer.allocator)
	renderer.image_pool = nil
}

gpu_mark_device_lost :: proc(renderer: ^Renderer, operation: string, help: string) {
	assert(len(operation) > 0, "gpu_mark_device_lost: operation must not be empty")
	renderer.gpu.device_lost = true
	cause := sdl_error()
	if .Device_Lost in renderer.warnings {
		return
	}
	renderer.warnings += {.Device_Lost}
	log_error(operation, cause, help)
}

gpu_available :: proc(renderer: ^Renderer) -> bool {
	return renderer.gpu.device != nil && !renderer.gpu.device_lost
}

gpu_prepare :: proc(renderer: ^Renderer) -> bool {
	if !renderer.gpu.device_lost { return renderer.gpu.device != nil }
	if SDL.GetTicks() < renderer.gpu_recovery_not_before_ms { return false }
	if !gpu_recover_device(renderer) {
		renderer.gpu_recovery_not_before_ms = SDL.GetTicks() + GPU_RECOVERY_RETRY_MS
		return false
	}
	return true
}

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
		size := u32((renderer.gpu.gradient_count + 1) * size_of(GPU_Gradient))
		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, renderer.gpu.gradient_transfer, true)
		assert(mapped != nil, "gpu_upload_frame: failed to map gradient buffer")
		mem.copy(mapped, &renderer.gpu.gradients[0], int(size))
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

GPU_INSTANCE_BUFFER_SLOT    :: 0
GPU_VIEWPORT_UNIFORM_SLOT   :: 0

GPU_TEXTURE_SAMPLER_SLOT    :: 0

QUAD_VERTEX_BUFFER_BYTES :: u32(QUAD_INSTANCE_CAPACITY * QUAD_INSTANCE_BYTES)

SCENE_COLOR_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

QUAD_VERTEX_SPIRV      :: #load("../shaders/quad.vert.spv")
QUAD_FRAGMENT_SPIRV    :: #load("../shaders/quad.frag.spv")
PRESENT_VERTEX_SPIRV   :: #load("../shaders/present.vert.spv")
PRESENT_FRAGMENT_SPIRV :: #load("../shaders/present.frag.spv")

gpu_create_quad_pipeline :: proc(renderer: ^Renderer) -> bool {
	vertex_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size           = uint(len(QUAD_VERTEX_SPIRV)),
		code                = raw_data(QUAD_VERTEX_SPIRV),
		entrypoint          = "main",
		format              = {.SPIRV},
		stage               = .VERTEX,
		num_uniform_buffers = 1,
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the vertex shader",
			sdl_error(),
			"shaders/quad.vert.spv is stale or not SPIR-V; run ./build.nu --shaders",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size    = uint(len(QUAD_FRAGMENT_SPIRV)),
		code         = raw_data(QUAD_FRAGMENT_SPIRV),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = SAMPLER_SLOT_CAPACITY,
		num_storage_buffers = 2,
		num_uniform_buffers = 1,
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the fragment shader",
			sdl_error(),
			"shaders/quad.frag.spv is stale or not SPIR-V; run ./build.nu --shaders",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, fragment_shader)

	instance_buffer_description := SDL.GPUVertexBufferDescription{
		slot               = GPU_INSTANCE_BUFFER_SLOT,
		pitch              = u32(size_of(Quad_Instance)),
		input_rate         = .INSTANCE,
		instance_step_rate = 0,
	}
	vertex_attributes := [13]SDL.GPUVertexAttribute{
		gpu_instance_attribute(0, .FLOAT4, offset_of(Quad_Instance, bounds)),
		gpu_instance_attribute(1, .FLOAT4, offset_of(Quad_Instance, radii)),
		gpu_instance_attribute(2, .FLOAT4, offset_of(Quad_Instance, color0)),
		gpu_instance_attribute(3, .FLOAT4, offset_of(Quad_Instance, border_width)),
		gpu_instance_attribute(4, .FLOAT4, offset_of(Quad_Instance, uv_rect)),
		gpu_instance_attribute(5, .FLOAT4, offset_of(Quad_Instance, clip)),
		gpu_instance_attribute(6, .UINT, offset_of(Quad_Instance, kind)),
		gpu_instance_attribute(7, .UINT, offset_of(Quad_Instance, texture_slot)),
		gpu_instance_attribute(8, .FLOAT4, offset_of(Quad_Instance, overlay)),
		gpu_instance_attribute(9, .FLOAT4, offset_of(Quad_Instance, effect)),
		gpu_instance_attribute(10, .UINT, offset_of(Quad_Instance, rounded_clip_index)),
		gpu_instance_attribute(11, .UINT, offset_of(Quad_Instance, gradient_index)),
		gpu_instance_attribute(12, .UINT, offset_of(Quad_Instance, overlay_index)),
	}

	blend_state := SDL.GPUColorTargetBlendState{
		src_color_blendfactor = .ONE,
		dst_color_blendfactor = .ONE_MINUS_SRC_ALPHA,
		color_blend_op        = .ADD,
		src_alpha_blendfactor = .ONE,
		dst_alpha_blendfactor = .ONE_MINUS_SRC_ALPHA,
		alpha_blend_op        = .ADD,
		enable_blend          = true,
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = SCENE_COLOR_FORMAT,
		blend_state = blend_state,
	}

	renderer.gpu.quad_pipeline = SDL.CreateGPUGraphicsPipeline(renderer.gpu.device, {
		vertex_shader   = vertex_shader,
		fragment_shader = fragment_shader,
		vertex_input_state = {
			vertex_buffer_descriptions = &instance_buffer_description,
			num_vertex_buffers         = 1,
			vertex_attributes          = &vertex_attributes[0],
			num_vertex_attributes      = u32(len(vertex_attributes)),
		},

		primitive_type = .TRIANGLESTRIP,
		rasterizer_state = {
			fill_mode         = .FILL,
			cull_mode         = .NONE,
			front_face        = .CLOCKWISE,
			enable_depth_clip = true,
		},
		multisample_state = {sample_count = ._1},
		target_info = {
			color_target_descriptions = &color_target,
			num_color_targets         = 1,
		},
	})
	if renderer.gpu.quad_pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the graphics pipeline",
			sdl_error(),
			"the instance attributes or resource counts disagree with shaders/quad.*",
		)
		return false
	}
	return true
}

gpu_create_present_pipeline :: proc(renderer: ^Renderer) -> bool {
	vertex_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size  = uint(len(PRESENT_VERTEX_SPIRV)),
		code       = raw_data(PRESENT_VERTEX_SPIRV),
		entrypoint = "main",
		format     = {.SPIRV},
		stage      = .VERTEX,
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present vertex shader",
			sdl_error(),
			"shaders/present.vert.spv is stale or not SPIR-V; run ./build.nu --shaders",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size    = uint(len(PRESENT_FRAGMENT_SPIRV)),
		code         = raw_data(PRESENT_FRAGMENT_SPIRV),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = 1,
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present fragment shader",
			sdl_error(),
			"shaders/present.frag.spv is stale or not SPIR-V; run ./build.nu --shaders",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, fragment_shader)

	renderer.gpu.present_sampler = SDL.CreateGPUSampler(renderer.gpu.device, {
		min_filter     = .NEAREST,
		mag_filter     = .NEAREST,
		mipmap_mode    = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		max_lod        = 0,
	})
	if renderer.gpu.present_sampler == nil {
		log_error(
			"SDL_GPU: failed to create the present sampler",
			sdl_error(),
			"the scene texture and the swapchain are the same size, so NEAREST is exact",
		)
		return false
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = renderer.gpu.swapchain_format,
		blend_state = {},
	}

	renderer.gpu.present_pipeline = SDL.CreateGPUGraphicsPipeline(renderer.gpu.device, {
		vertex_shader   = vertex_shader,
		fragment_shader = fragment_shader,
		primitive_type  = .TRIANGLELIST,
		rasterizer_state = {
			fill_mode         = .FILL,
			cull_mode         = .NONE,
			front_face        = .CLOCKWISE,
			enable_depth_clip = true,
		},
		multisample_state = {sample_count = ._1},
		target_info = {
			color_target_descriptions = &color_target,
			num_color_targets         = 1,
		},
	})
	if renderer.gpu.present_pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the present pipeline",
			sdl_error(),
			"the swapchain format may not be renderable with this sampler count",
		)
		return false
	}
	return true
}

gpu_instance_attribute :: proc(
	location: u32,
	format: SDL.GPUVertexElementFormat,
	offset_bytes: uintptr,
) -> SDL.GPUVertexAttribute {
	return {
		location    = location,
		buffer_slot = GPU_INSTANCE_BUFFER_SLOT,
		format      = format,
		offset      = u32(offset_bytes),
	}
}

gpu_create_buffers :: proc(renderer: ^Renderer) -> bool {
	renderer.gpu.gradient_buffer = SDL.CreateGPUBuffer(renderer.gpu.device, {
		usage = {.GRAPHICS_STORAGE_READ}, size = GPU_GRADIENT_BUFFER_BYTES,
	})
	renderer.gpu.gradient_transfer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
		usage = .UPLOAD, size = GPU_GRADIENT_BUFFER_BYTES,
	})
	renderer.gpu.overlay_buffer = SDL.CreateGPUBuffer(renderer.gpu.device, {
		usage = {.GRAPHICS_STORAGE_READ}, size = GPU_OVERLAY_BUFFER_BYTES,
	})
	renderer.gpu.overlay_transfer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
		usage = .UPLOAD, size = GPU_OVERLAY_BUFFER_BYTES,
	})
	if renderer.gpu.gradient_buffer == nil || renderer.gpu.gradient_transfer == nil ||
	   renderer.gpu.overlay_buffer == nil || renderer.gpu.overlay_transfer == nil {
		log_error("SDL_GPU: failed to create the paint buffers", sdl_error(),
			fmt.tprintf("paint tables reserve %v + %v bytes",
				GPU_GRADIENT_BUFFER_BYTES, GPU_OVERLAY_BUFFER_BYTES))
		return false
	}
	renderer.gpu.vertex_buffer = SDL.CreateGPUBuffer(renderer.gpu.device, {
		usage = {.VERTEX},
		size  = QUAD_VERTEX_BUFFER_BYTES,
	})
	if renderer.gpu.vertex_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance vertex buffer",
			sdl_error(),
			fmt.tprintf("QUAD_INSTANCE_CAPACITY reserves %v bytes", QUAD_VERTEX_BUFFER_BYTES),
		)
		return false
	}

	renderer.gpu.transfer_buffer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
		usage = .UPLOAD,
		size  = QUAD_VERTEX_BUFFER_BYTES,
	})
	if renderer.gpu.transfer_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance upload buffer",
			sdl_error(),
			fmt.tprintf("QUAD_INSTANCE_CAPACITY reserves %v bytes", QUAD_VERTEX_BUFFER_BYTES),
		)
		return false
	}
	return true
}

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
	color0       : SDL.FColor,
	border_width : [4]f32,
	uv_rect      : [4]f32,

	clip         : Clip_Rect,
	kind         : u32,
	texture_slot : u32,

	overlay      : [4]f32,

	effect       : [4]f32,
	rounded_clip_index : u32,
	gradient_index: u32,
	overlay_index: u32,
}

KIND_RECT     :: 0
KIND_GLYPH    :: 1
KIND_IMAGE    :: 2
KIND_SHADOW   :: 3
KIND_RING     :: 4

SAMPLER_SLOT_CAPACITY :: 16



QUAD_VERTEX_COUNT   :: 4
QUAD_INSTANCE_BYTES :: 148
QUAD_VECTOR_BYTES   :: 16

#assert(size_of(Quad_Instance) == QUAD_INSTANCE_BYTES)
#assert(size_of(SDL.FRect) == QUAD_VECTOR_BYTES)
#assert(size_of(SDL.FColor) == QUAD_VECTOR_BYTES)
#assert(size_of(Clip_Rect) == QUAD_VECTOR_BYTES)
#assert(offset_of(Quad_Instance, uv_rect) == 64)
#assert(offset_of(Quad_Instance, clip) == 80)
#assert(offset_of(Quad_Instance, kind) == 96)
#assert(offset_of(Quad_Instance, texture_slot) == 100)
#assert(offset_of(Quad_Instance, overlay) == 104)
#assert(offset_of(Quad_Instance, effect) == 120)
#assert(offset_of(Quad_Instance, rounded_clip_index) == 136)
#assert(offset_of(Quad_Instance, gradient_index) == 140)
#assert(offset_of(Quad_Instance, overlay_index) == 144)

// Build with -define:SATI_QUAD_INSTANCE_CAPACITY=4096 to raise it.
// 2048 instances is 296 KiB per GPU buffer; vertex + upload take 592 KiB.
QUAD_INSTANCE_CAPACITY   :: #config(SATI_QUAD_INSTANCE_CAPACITY, 2048)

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
    clip_count := u32(len(frame.clips))
    assert(clip_count <= CLIP_CAPACITY)
    renderer.gpu_clips[0] = {}
    for clip_index: u32 = 1; clip_index < clip_count; clip_index += 1 {
        clip := &frame.clips[clip_index]
        assert(clip.parent_index < clip_count)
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
    gpu_prepare_clips(renderer, frame, viewport, scale)
    gpu_prepare_paints(renderer, frame, scale)
    renderer.gpu.instance_overflow = false
    instance_count := 0
    for &command in frame.commands {
        assert(command.rounded_clip_index < u32(len(frame.clips)))
        clip := Clip_Rect{
            max(viewport.left, math.round(command.clip.left * scale)),
            max(viewport.top, math.round(command.clip.top * scale)),
            min(viewport.right, math.round(command.clip.right * scale)),
            min(viewport.bottom, math.round(command.clip.bottom * scale)),
        }
        gpu_collect_primitive(renderer, &command, clip, scale, &instance_count, fonts)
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
            color0 = color_to_fcolor(data.fill.solid),
            gradient_index = data.fill.gradient,
            clip = clip, kind = KIND_RECT, overlay = command.overlay,
        }
    case Paint_Text:
        gpu_append_text(renderer, command, data, clip, scale, instance_count, fonts)
        return
    case Paint_Image:
        gpu_append_image(renderer, command, data, clip, scale, instance_count)
        return
    case Paint_Shadow:
        if data.inset {
            instance, visible = quad_instance_from_inset_shadow(
                element_bounds, command.radii, data, clip, scale, command.overlay)
        } else {
            instance, visible = quad_instance_from_shadow(
                element_bounds, command.radii, data, clip, scale, command.overlay)
        }
    case Paint_Border:
        instance, visible = quad_instance_from_ring(
            element_bounds, command.radii, data, clip, scale, command.overlay)
    }
    if visible {
        instance.rounded_clip_index = command.rounded_clip_index
        instance.overlay_index = command.overlay_index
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
	batch.instance_count += 1
	instance_count^ += 1
	return true
}

quad_instance_from_shadow :: proc(
	element_bounds: SDL.FRect,
	corner_radii: [4]f32,
	shadow: Paint_Shadow,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(shadow.color) || element_bounds.w <= 0 || element_bounds.h <= 0 {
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
		color0       = color_to_fcolor(shadow.color.solid),
		gradient_index = shadow.color.gradient,
		border_width = {0, 0, 0, 0},
		uv_rect      = {0, 0, 0, 0},
		clip         = clip,
		kind         = KIND_SHADOW,
		texture_slot = 0,
		overlay      = overlay,
		effect       = {sigma, shape_width, shape_height, 0},
	}, true
}

quad_instance_from_ring :: proc(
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
	if !paint_color_visible(border.color) || outer.w <= 0 || outer.h <= 0 {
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
		color0       = color_to_fcolor(border.color.solid),
		gradient_index = border.color.gradient,
		border_width = {
			border.width.left * scale,
			border.width.top * scale,
			border.width.right * scale,
			border.width.bottom * scale,
		},
		clip         = clip,
		kind         = KIND_RING,
		overlay      = overlay,
	}, true
}

quad_instance_from_inset_shadow :: proc(
	element_bounds: SDL.FRect,
	corner_radii: [4]f32,
	shadow: Paint_Shadow,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(shadow.color) || element_bounds.w <= 0 || element_bounds.h <= 0 {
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
			color0 = color_to_fcolor(shadow.color.solid),
			gradient_index = shadow.color.gradient,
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
		color0       = color_to_fcolor(shadow.color.solid),
		gradient_index = shadow.color.gradient,
		clip         = clip,
		kind         = KIND_SHADOW,
		overlay      = overlay,
		effect       = {sigma, hole.w, hole.h, 1},
	}, true
}

device_pixel_rect :: proc(bounding_box: Bounds, scale: f32) -> SDL.FRect {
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

color_to_fcolor :: proc(color: RGBA) -> SDL.FColor {
    return SDL.FColor(color_to_linear(color))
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
		color := color_to_linear(stop.color)
		result.colors[i] = {color[0] * color[3], color[1] * color[3], color[2] * color[3], color[3]}
		result.offsets[i] = stop.offset
	}
	return result
}

gpu_prepare_paints :: proc(renderer: ^Renderer, frame: ^Paint_Frame, scale: f32) {
	renderer.gpu.gradient_count = u32(len(frame.gradients))
	renderer.gpu.gradients[0] = {}
	for i in 0 ..< len(frame.gradients) {
		renderer.gpu.gradients[i + 1] = gpu_gradient(frame.gradients[i], scale)
	}
	renderer.gpu.overlay_node_count = u32(len(frame.overlay_nodes))
	renderer.gpu.overlay_nodes[0] = {}
	for i in 0 ..< len(frame.overlay_nodes) {
		renderer.gpu.overlay_nodes[i + 1] = frame.overlay_nodes[i]
	}
}

ATLAS_PAGE_SIZE_PX :: 1024

ATLAS_PAGE_CAPACITY :: 4

ATLAS_GAP_PX :: 1

GLYPH_CAPACITY :: 512
GLYPH_HASH_CAPACITY :: 1024

#assert(ATLAS_PAGE_CAPACITY > 0)
#assert(GLYPH_CAPACITY >= ATLAS_PAGE_CAPACITY)
#assert(GLYPH_HASH_CAPACITY >= GLYPH_CAPACITY * 2)

Glyph :: struct {

	font             : Font,
	font_glyph_index : u32,
	pixel_size       : u16,
	x                : u16,
	y                : u16,
	width            : u16,
	height           : u16,
	page_index       : u8,
}

Atlas_Page :: struct {

	pixels          : []u8,
	cursor_x_px     : int,
	cursor_y_px     : int,
	shelf_height_px : int,
	used_height_px  : int,
	dirty           : bool,
	glyph_count     : int,
	frame_last_used : u32,
	texture         : ^SDL.GPUTexture,
}

Glyph_Atlas :: struct {
	pages            : [ATLAS_PAGE_CAPACITY]Atlas_Page,
	glyphs           : [GLYPH_CAPACITY]Glyph,

	glyph_hash_slots : [GLYPH_HASH_CAPACITY]int,
	glyph_count      : int,
	frame_index      : u32,
	sampler          : ^SDL.GPUSampler,
	transfer_buffer  : ^SDL.GPUTransferBuffer,
}

gpu_append_text :: proc(renderer: ^Renderer, command: ^Paint_Command,
	data: Paint_Text, clip: Clip_Rect, scale: f32, instance_count: ^int, fonts: ^Fonts) {
	for placed in data.run.glyphs {
		key := placed.key
		glyph_index := atlas_lookup_glyph(renderer, key.font, key.index, key.pixel_size)
		if glyph_index < 0 { glyph_index = atlas_add_glyph(renderer, fonts, key) }
		if glyph_index < 0 { return }
		glyph := renderer.atlas.glyphs[glyph_index]
		if instance_count^ == QUAD_INSTANCE_CAPACITY {
			renderer.gpu.instance_overflow = true
			gpu_report_overflow(renderer)
			return
		}
		page := &renderer.atlas.pages[glyph.page_index]
		if renderer.gpu.device != nil && !atlas_page_ensure_texture(renderer, glyph.page_index) { return }
		if renderer.gpu.device == nil { continue }
		slot := gpu_sampler_slot(renderer, page.texture, renderer.atlas.sampler, u32(instance_count^))
		bounds := placed.bounds
		bounds.x += command.bounds.x
		bounds.y += command.bounds.y
		source := placed.source
		if !gpu_append_instance(renderer, {
			bounds = device_pixel_rect(bounds, scale),
			color0 = color_to_fcolor(data.color.solid), clip = clip, kind = KIND_GLYPH,
			gradient_index = data.color.gradient,
			rounded_clip_index = command.rounded_clip_index,
			overlay_index = command.overlay_index,
			texture_slot = u32(slot), overlay = command.overlay,
			uv_rect = {
				(f32(glyph.x) + source.x) / ATLAS_PAGE_SIZE_PX,
				(f32(glyph.y) + source.y) / ATLAS_PAGE_SIZE_PX,
				(f32(glyph.x) + source.x + source.width) / ATLAS_PAGE_SIZE_PX,
				(f32(glyph.y) + source.y + source.height) / ATLAS_PAGE_SIZE_PX,
			},
		}, instance_count) { return }
	}
}

gpu_report_atlas_full :: proc(renderer: ^Renderer) {
	if .Atlas_Full in renderer.warnings {
		return
	}
	renderer.warnings += {.Atlas_Full}
	log_warning(
		"SDL_GPU: every glyph atlas page is full and none is free to reuse",
		"later glyphs are not rasterised, so some text is missing",
		"raise ATLAS_PAGE_CAPACITY or ATLAS_PAGE_SIZE_PX; eviction cannot touch a page used this frame",
	)
}

gpu_create_atlas :: proc(renderer: ^Renderer) -> bool {
	renderer.atlas.sampler = SDL.CreateGPUSampler(renderer.gpu.device, {
		min_filter     = .NEAREST,
		mag_filter     = .NEAREST,
		mipmap_mode    = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		max_lod        = 0,
	})
	if renderer.atlas.sampler == nil {
		log_error(
			"SDL_GPU: failed to create the glyph atlas sampler",
			sdl_error(),
			"NEAREST with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}

	// The fixed shader sampler array needs a valid binding even in shape-only batches.
	// A one-texel placeholder avoids allocating a glyph page before any text is drawn.
	renderer.gpu.fallback_texture = SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = .R8_UNORM, usage = {.SAMPLER},
		width = 1, height = 1, layer_count_or_depth = 1,
		num_levels = 1, sample_count = ._1,
	})
	return renderer.gpu.fallback_texture != nil
}

atlas_page_ensure_pixels :: proc(renderer: ^Renderer, page_index: u8) -> bool {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY))
	page := &renderer.atlas.pages[page_index]
	if len(page.pixels) > 0 {
		return true
	}
	pixels, error := mem.alloc_bytes(
		ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX, alignment = 16, allocator = renderer.allocator,
	)
	if error != nil || pixels == nil {
		log_error(
			"SDL_GPU: could not allocate a glyph atlas page",
			"text that needs this page is not drawn",
			fmt.tprintf("ATLAS_PAGE_SIZE_PX reserves %d bytes; check available memory",
				ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX),
		)
		return false
	}
	mem.zero(raw_data(pixels), len(pixels))
	page.pixels = pixels
	return true
}

atlas_page_ensure_texture :: proc(renderer: ^Renderer, page_index: u8) -> bool {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY))
	page := &renderer.atlas.pages[page_index]
	if page.texture != nil {
		return true
	}
	if renderer.gpu.device == nil {
		return false
	}
	if renderer.atlas.transfer_buffer == nil {
		renderer.atlas.transfer_buffer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
			usage = .UPLOAD, size = u32(ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX),
		})
		if renderer.atlas.transfer_buffer == nil { return false }
	}
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = .R8_UNORM,
		usage                = {.SAMPLER},
		width                = ATLAS_PAGE_SIZE_PX,
		height               = ATLAS_PAGE_SIZE_PX,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to create glyph atlas page %d", page_index),
			sdl_error(),
			fmt.tprintf("ATLAS_PAGE_CAPACITY is %d, so it can ask for %d MiB of R8",
				ATLAS_PAGE_CAPACITY,
				ATLAS_PAGE_CAPACITY * ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX / (1024 * 1024)),
		)
		return false
	}
	page.texture = texture
	return true
}

atlas_has_pending_upload :: proc(renderer: ^Renderer) -> bool {
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		if renderer.atlas.pages[page_index].dirty {
			return true
		}
	}
	return false
}

atlas_upload :: proc(renderer: ^Renderer, copy_pass: ^SDL.GPUCopyPass) {
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &renderer.atlas.pages[page_index]
		if !page.dirty {
			continue
		}
		assert(page.used_height_px > 0, "atlas_upload: dirty page with no glyphs")
		assert(len(page.pixels) == ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX,
			"atlas_upload: dirty page without pixel storage")
		if !atlas_page_ensure_texture(renderer, u8(page_index)) {
			gpu_mark_device_lost(renderer,
				"SDL_GPU: failed to create a glyph atlas page",
				"the device is rebuilt before the next frame",
			)
			return
		}

		upload_height_px := u32(page.used_height_px)
		upload_size_bytes := u32(ATLAS_PAGE_SIZE_PX) * upload_height_px

		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, renderer.atlas.transfer_buffer, true)
		assert(mapped != nil, "atlas_upload: failed to map transfer buffer")
		mem.copy(mapped, raw_data(page.pixels), int(upload_size_bytes))
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, renderer.atlas.transfer_buffer)

		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = renderer.atlas.transfer_buffer,
				offset          = 0,
				pixels_per_row  = u32(ATLAS_PAGE_SIZE_PX),
				rows_per_layer  = upload_height_px,
			},
			{texture = page.texture, w = u32(ATLAS_PAGE_SIZE_PX), h = upload_height_px, d = 1},
			true,
		)
		page.dirty = false
	}
}

atlas_glyph_hash :: proc(font: Font, font_glyph_index: u32, pixel_size: u16) -> int {
    hash_value := u64(font)
    hash_value ~= u64(font_glyph_index) * 0x9e3779b185ebca87
    hash_value ~= u64(pixel_size) * 0xc2b2ae3d27d4eb4f
    hash_value ~= hash_value >> 33
    hash_value *= 0xff51afd7ed558ccd
    hash_value ~= hash_value >> 33
    return int(hash_value & u64(GLYPH_HASH_CAPACITY - 1))
}

atlas_index_glyph :: proc(renderer: ^Renderer, glyph_index: int) {
    glyph := &renderer.atlas.glyphs[glyph_index]
    hash_slot := atlas_glyph_hash(glyph.font, glyph.font_glyph_index, glyph.pixel_size)
    for renderer.atlas.glyph_hash_slots[hash_slot] != 0 {
        hash_slot = (hash_slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    renderer.atlas.glyph_hash_slots[hash_slot] = glyph_index + 1
}

atlas_lookup_glyph :: proc(renderer: ^Renderer, font: Font,
	font_glyph_index: u32, pixel_size: u16) -> int {
    hash_slot := atlas_glyph_hash(font, font_glyph_index, pixel_size)
    for renderer.atlas.glyph_hash_slots[hash_slot] != 0 {
        glyph_index := renderer.atlas.glyph_hash_slots[hash_slot] - 1
        glyph := &renderer.atlas.glyphs[glyph_index]
        if glyph.font == font && glyph.font_glyph_index == font_glyph_index && glyph.pixel_size == pixel_size {
            if glyph.width > 0 {
                renderer.atlas.pages[glyph.page_index].frame_last_used = renderer.atlas.frame_index
            }
            return glyph_index
        }
        hash_slot = (hash_slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    return -1
}

atlas_commit_glyph :: proc(renderer: ^Renderer, glyph: Glyph) -> int {
	assert(renderer.atlas.glyph_count < GLYPH_CAPACITY, "atlas_commit_glyph: capacity exceeded")
	glyph_index := renderer.atlas.glyph_count
	renderer.atlas.glyphs[glyph_index] = glyph
	if glyph.width > 0 {
		renderer.atlas.pages[glyph.page_index].glyph_count += 1

		renderer.atlas.pages[glyph.page_index].frame_last_used = renderer.atlas.frame_index
	}
	renderer.atlas.glyph_count += 1
	atlas_index_glyph(renderer, glyph_index)
	return glyph_index
}

atlas_page_fits :: proc(page: ^Atlas_Page, width: int, height: int) -> bool {
	assert(width > 0, "atlas_page_fits: width must be positive")
	assert(height > 0, "atlas_page_fits: height must be positive")

	x := page.cursor_x_px
	y := page.cursor_y_px
	shelf_height_px := page.shelf_height_px
	if x + width + ATLAS_GAP_PX > ATLAS_PAGE_SIZE_PX {
		x = 0
		y += shelf_height_px + ATLAS_GAP_PX
	}
	return y + height + ATLAS_GAP_PX <= ATLAS_PAGE_SIZE_PX
}

atlas_select_page :: proc(renderer: ^Renderer, width: int, height: int) -> (^Atlas_Page, u8) {
	assert(width > 0, "atlas_select_page: width must be positive")
	assert(height > 0, "atlas_select_page: height must be positive")
	// No shelf or eviction can make a glyph larger than an empty page fit.
	if max(width, height) > ATLAS_PAGE_SIZE_PX - ATLAS_GAP_PX {
		return nil, 0
	}

	for _ in 0 ..= ATLAS_PAGE_CAPACITY {
		for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
			page := &renderer.atlas.pages[page_index]
			if atlas_page_fits(page, width, height) {
				if !atlas_page_ensure_pixels(renderer, u8(page_index)) {
					return nil, 0
				}
				if renderer.gpu.device != nil && !atlas_page_ensure_texture(renderer, u8(page_index)) {
					return nil, 0
				}
				return page, u8(page_index)
			}
		}
		if !atlas_evict_page(renderer) {
			break
		}
	}
	return nil, 0
}

atlas_evict_page :: proc(renderer: ^Renderer) -> bool {
	oldest_page_index := -1
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &renderer.atlas.pages[page_index]
		if page.glyph_count == 0 || page.frame_last_used == renderer.atlas.frame_index {
			continue
		}
		if oldest_page_index < 0 || page.frame_last_used < renderer.atlas.pages[oldest_page_index].frame_last_used {
			oldest_page_index = page_index
		}
	}
	if oldest_page_index < 0 {
		return false
	}

	released_glyph_count := atlas_remove_page_glyphs(renderer, u8(oldest_page_index))
	page := &renderer.atlas.pages[oldest_page_index]

	if len(page.pixels) > 0 {
		mem.zero(raw_data(page.pixels), len(page.pixels))
	}
	page.cursor_x_px = 0
	page.cursor_y_px = 0
	page.shelf_height_px = 0
	page.used_height_px = 0
	page.glyph_count = 0

	log_note(
		"SDL_GPU: evicted glyph atlas page", oldest_page_index, "releasing", released_glyph_count, "glyph(s)",
	)
	return true
}

atlas_remove_page_glyphs :: proc(renderer: ^Renderer, page_index: u8) -> int {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY), "atlas_remove_page_glyphs: no such page")
	removed_glyph_count := 0
	write_index := 0
	for read_index in 0 ..< renderer.atlas.glyph_count {
		glyph := renderer.atlas.glyphs[read_index]
		if glyph.width > 0 && glyph.page_index == page_index {
			removed_glyph_count += 1
			continue
		}
		renderer.atlas.glyphs[write_index] = glyph
		write_index += 1
	}
	renderer.atlas.glyph_count = write_index
	renderer.atlas.glyph_hash_slots = {}
	for glyph_index in 0 ..< renderer.atlas.glyph_count {
	    atlas_index_glyph(renderer, glyph_index)
	}
	return removed_glyph_count
}

atlas_reserve_rect :: proc(page: ^Atlas_Page, width: int, height: int) -> (x: int, y: int) {
	assert(width > 0, "atlas_reserve_rect: width must be positive")
	assert(height > 0, "atlas_reserve_rect: height must be positive")

	if page.cursor_x_px + width + ATLAS_GAP_PX > ATLAS_PAGE_SIZE_PX {
		page.cursor_x_px = 0
		page.cursor_y_px += page.shelf_height_px + ATLAS_GAP_PX
		page.shelf_height_px = 0
	}
	assert(page.cursor_y_px + height + ATLAS_GAP_PX <= ATLAS_PAGE_SIZE_PX,
		"atlas_reserve_rect: page was selected without room")

	x = page.cursor_x_px
	y = page.cursor_y_px
	page.cursor_x_px = x + width + ATLAS_GAP_PX
	page.shelf_height_px = max(page.shelf_height_px, height)
	page.used_height_px = max(page.used_height_px, y + height)
	page.dirty = true
	return x, y
}

atlas_add_glyph :: proc(renderer: ^Renderer, fonts: ^Fonts, key: Glyph_Key) -> int {
	if fonts == nil { return -1 }
	for renderer.atlas.glyph_count == GLYPH_CAPACITY {
		if atlas_evict_page(renderer) { continue }
		gpu_report_atlas_full(renderer)
		return -1
	}
	bitmap, ok := font_rasterize(fonts, key, renderer.allocator)
	if !ok { return -1 }
	defer delete(bitmap.pixels, renderer.allocator)
	if bitmap.width == 0 || bitmap.height == 0 { return -1 }
	page, page_index := atlas_select_page(renderer, bitmap.width, bitmap.height)
	if page == nil { gpu_report_atlas_full(renderer); return -1 }
	x, y := atlas_reserve_rect(page, bitmap.width, bitmap.height)
	for row_index in 0 ..< bitmap.height {
		copy(page.pixels[(y + row_index) * ATLAS_PAGE_SIZE_PX + x:],
			bitmap.pixels[row_index * bitmap.width:(row_index + 1) * bitmap.width])
	}
	return atlas_commit_glyph(renderer, {
		font = key.font, font_glyph_index = key.index, pixel_size = key.pixel_size,
		x = u16(x), y = u16(y), width = u16(bitmap.width), height = u16(bitmap.height),
		page_index = page_index,
	})
}
