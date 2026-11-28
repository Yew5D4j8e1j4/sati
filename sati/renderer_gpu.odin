#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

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
	instances          : []Quad_Instance,
	batches            : []GPU_Batch,
	instance_capacity  : int,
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
	image_pool: [IMAGE_CAPACITY]GPU_Image,
	gpu_clips: [CLIP_CAPACITY]GPU_Clip,
	gpu_recovery_not_before_ms: u64,
	warnings: bit_set[Render_Warning],
}

Render_Warning :: enum { Device_Lost, Instance_Overflow, Atlas_Full, Unknown_Image, Frame_Skipped }

GPU_RECOVERY_RETRY_MS :: 1000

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

@(private)
gpu_alloc_instance_storage :: proc(renderer: ^Renderer) -> bool {
	capacity := renderer.gpu.instance_capacity
	assert(capacity > 0, "gpu_alloc_instance_storage: capacity must be positive")

	instances, instance_error := make([]Quad_Instance, capacity, renderer.allocator)
	if instance_error != nil {
		log_error(
			"SDL_GPU: failed to allocate the instance storage",
			fmt.tprintf("%v instances need %v KiB", capacity,
				(capacity * size_of(Quad_Instance)) / 1024),
			"lower Options.instance_capacity or free memory",
		)
		return false
	}

	batch_capacity := gpu_batch_capacity(capacity)
	batches, batch_error := make([]GPU_Batch, batch_capacity, renderer.allocator)
	if batch_error != nil {
		delete(instances, renderer.allocator)
		log_error(
			"SDL_GPU: failed to allocate the batch storage",
			fmt.tprintf("%v batches need %v KiB", batch_capacity,
				(batch_capacity * size_of(GPU_Batch)) / 1024),
			"lower Options.instance_capacity or free memory",
		)
		return false
	}

	delete(renderer.gpu.instances, renderer.allocator)
	delete(renderer.gpu.batches, renderer.allocator)
	renderer.gpu.instances = instances
	renderer.gpu.batches = batches
	return true
}

gpu_init :: proc(renderer: ^Renderer, window: ^SDL.Window, prefer_low_power := true) -> bool {
	assert(window != nil, "gpu_init: window must not be nil")
	renderer.gpu.window = window
	renderer.gpu.prefer_low_power = prefer_low_power
	if renderer.gpu.instance_capacity <= 0 {
		renderer.gpu.instance_capacity = DEFAULT_QUAD_INSTANCE_CAPACITY
	}

	if !gpu_create_device(renderer, window) {
		return false
	}

	renderer.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, window)
	renderer.gpu.device_lost = false

	if !gpu_alloc_instance_storage(renderer) ||
	   !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) ||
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
	for image_index in 0 ..< IMAGE_CAPACITY {
		if renderer.image_pool[image_index].texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.image_pool[image_index].texture)
			renderer.image_pool[image_index] = {}
		}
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
	instances := renderer.gpu.instances
	batches := renderer.gpu.batches
	instance_capacity := renderer.gpu.instance_capacity
	renderer.gpu = {}
	renderer.gpu.window = window
	renderer.gpu.instances = instances
	renderer.gpu.batches = batches
	renderer.gpu.instance_capacity = instance_capacity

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
	delete(renderer.gpu.instances, renderer.allocator)
	delete(renderer.gpu.batches, renderer.allocator)
	renderer.gpu = {}
	renderer.atlas = {}
	renderer.image_pool = {}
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
