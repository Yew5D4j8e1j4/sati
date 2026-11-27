#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

GPU_Image :: struct {
	texture: ^SDL.GPUTexture,
}

IMAGE_BYTES_PER_PIXEL :: 4

IMAGE_TEXTURE_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

gpu_create_image_sampler :: proc(renderer: ^Renderer) -> bool {
	renderer.gpu.image_sampler = SDL.CreateGPUSampler(renderer.gpu.device, {
		min_filter     = .LINEAR,
		mag_filter     = .LINEAR,
		mipmap_mode    = .LINEAR,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,

		max_lod        = 1000,
	})
	if renderer.gpu.image_sampler == nil {
		log_error(
			"SDL_GPU: failed to create the image sampler",
			sdl_error(),
			"LINEAR with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}
	return true
}

gpu_image_slot :: proc(renderer: ^Renderer, handle: Image_Handle) -> ^GPU_Image {
	if handle <= 0 || handle > IMAGE_CAPACITY { return nil }
	return &renderer.image_pool[handle - 1]
}

gpu_copy_pixel_rows :: proc(image: Image_Pixels, destination: [^]u8) -> bool {
	assert(image.pixels != nil, "gpu_copy_pixel_rows: pixels must not be nil")
	assert(destination != nil, "gpu_copy_pixel_rows: destination must not be nil")

	row_size_bytes := image.width * IMAGE_BYTES_PER_PIXEL
	if image.row_pitch_bytes < row_size_bytes { return false }
	for row_index in 0 ..< image.height {
		mem.copy(destination[row_index * row_size_bytes:], image.pixels[row_index * image.row_pitch_bytes:], row_size_bytes)
	}
	return true
}

gpu_mip_level_count :: proc(width: u32, height: u32) -> u32 {
	assert(width > 0, "gpu_mip_level_count: width must be positive")
	assert(height > 0, "gpu_mip_level_count: height must be positive")

	level_count := u32(1)
	level_width := width
	level_height := height
	for level_width > 1 || level_height > 1 {
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
		level_count += 1
	}
	return level_count
}

gpu_upload_image :: proc(renderer: ^Renderer, image: Image_Pixels,
	texture: ^SDL.GPUTexture, level_count: u32) -> bool {
	assert(image.pixels != nil, "gpu_upload_image: pixels must not be nil")
	assert(texture != nil, "gpu_upload_image: texture must not be nil")
	assert(level_count > 0, "gpu_upload_image: a texture has at least one level")

	width := u32(image.width)
	height := u32(image.height)
	upload_size_bytes := width * height * IMAGE_BYTES_PER_PIXEL

	transfer_buffer := SDL.CreateGPUTransferBuffer(renderer.gpu.device, {usage = .UPLOAD, size = upload_size_bytes})
	if transfer_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the image upload buffer",
			sdl_error(),
			fmt.tprintf("one %dx%d image needs %v bytes", width, height, upload_size_bytes),
		)
		return false
	}
	defer SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, transfer_buffer)

	mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, transfer_buffer, true)
	if mapped == nil {
		log_error(
			"SDL_GPU: failed to map the image upload buffer",
			sdl_error(),
			"the device may be lost; this image is not drawn",
		)
		return false
	}

	if !gpu_copy_pixel_rows(image, cast([^]u8)mapped) {
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, transfer_buffer)
		return false
	}

	SDL.UnmapGPUTransferBuffer(renderer.gpu.device, transfer_buffer)
	return gpu_submit_image_copy(renderer, transfer_buffer, texture, width, height, level_count)
}

gpu_submit_image_copy :: proc(
	renderer: ^Renderer,
	transfer_buffer: ^SDL.GPUTransferBuffer,
	texture: ^SDL.GPUTexture,
	width: u32,
	height: u32,
	level_count: u32,
) -> bool {
	assert(transfer_buffer != nil, "gpu_submit_image_copy: transfer must not be nil")
	assert(texture != nil, "gpu_submit_image_copy: texture must not be nil")
	assert(level_count > 0, "gpu_submit_image_copy: a texture has at least one level")

	command_buffer := SDL.AcquireGPUCommandBuffer(renderer.gpu.device)
	if command_buffer == nil {
		log_error(
			"SDL_GPU: failed to acquire a command buffer for the image upload",
			sdl_error(),
			"the device may be lost; this image is not drawn",
		)
		return false
	}

	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	SDL.UploadToGPUTexture(
		copy_pass,
		{
			transfer_buffer = transfer_buffer,
			offset          = 0,
			pixels_per_row  = width,
			rows_per_layer  = height,
		},
		{
			texture   = texture,
			mip_level = 0,
			w         = width,
			h         = height,
			d         = 1,
		},

		false,
	)
	SDL.EndGPUCopyPass(copy_pass)

	if level_count > 1 {
		SDL.GenerateMipmapsForGPUTexture(command_buffer, texture)
	}

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		log_error(
			"SDL_GPU: failed to submit the image upload",
			sdl_error(),
			"the device is in an error state; this image is not drawn",
		)
		return false
	}
	// Later draws follow this submission; SDL defers freeing the transfer buffer until safe.
	return true
}

gpu_append_image :: proc(
    renderer: ^Renderer,
    command: ^Paint_Command,
    data: Paint_Image,
    clip: Clip_Rect,
    scale: f32,
    instance_count: ^int,
) {
    entry := gpu_image_slot(renderer, data.handle)
    if entry == nil {
        gpu_report_unknown_image(renderer)
        return
    }
    if entry.texture == nil {
        return
    }
    if instance_count^ == QUAD_INSTANCE_CAPACITY {
        renderer.gpu.instance_overflow = true
        gpu_report_overflow(renderer)
        return
    }
    slot := gpu_sampler_slot(renderer, entry.texture, renderer.gpu.image_sampler, u32(instance_count^))
    _ = gpu_append_instance(renderer, {
        bounds = device_pixel_rect(command.bounds, scale),
        radii = quad_radii(command.radii, scale),
        uv_rect = data.uv, clip = clip,
        rounded_clip_index = command.rounded_clip_index,
        overlay_index = command.overlay_index,
        kind = KIND_IMAGE, texture_slot = u32(slot), overlay = command.overlay,
    }, instance_count)
}

gpu_report_unknown_image :: proc(renderer: ^Renderer) {
	if .Unknown_Image in renderer.warnings {
		return
	}
	renderer.warnings += {.Unknown_Image}
	log_warning(
		"SDL_GPU: an image command has no uploaded resource in this renderer",
		"the image is not drawn",
		"load images with img",
	)
}

gpu_image_ready :: proc(renderer: ^Renderer, handle: Image_Handle) -> bool {
	entry := gpu_image_slot(renderer, handle)
	return entry != nil && entry.texture != nil
}

gpu_forget_image :: proc(renderer: ^Renderer, handle: Image_Handle) {
	entry := gpu_image_slot(renderer, handle)
	if entry == nil { return }
	if entry.texture != nil && renderer.gpu.device != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture)
	}
	entry^ = {}
}

gpu_store_image :: proc(renderer: ^Renderer, handle: Image_Handle, image: Image_Pixels, mipmaps: bool) -> bool {
	entry := gpu_image_slot(renderer, handle)
	if entry == nil || !gpu_available(renderer) { return false }
	width, height := u32(image.width), u32(image.height)
	level_count := mipmaps ? gpu_mip_level_count(width, height) : u32(1)
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = IMAGE_TEXTURE_FORMAT, usage = {.SAMPLER},
		width = width, height = height, layer_count_or_depth = 1,
		num_levels = level_count, sample_count = ._1,
	})
	if texture == nil { return false }
	if !gpu_upload_image(renderer, image, texture, level_count) {
		SDL.ReleaseGPUTexture(renderer.gpu.device, texture)
		return false
	}
	if entry.texture != nil { SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture) }
	entry^ = {texture = texture}
	return true
}
