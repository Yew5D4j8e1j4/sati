#+private
package sati

import "core:fmt"
import "core:math"
import "core:mem"
import SDL "vendor:sdl3"

GPU_Image :: struct {
	handle: rawptr,
	version: u64,
	texture     : ^SDL.GPUTexture,
}

IMAGE_BYTES_PER_PIXEL :: 4

IMAGE_ALPHA_CHANNEL_INDEX :: IMAGE_BYTES_PER_PIXEL - 1

LINEAR_FRACTION_MAX :: 65535

IMAGE_TEXTURE_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

gpu_build_color_tables :: proc(renderer: ^Renderer) {
	for code in 0 ..= 255 {
		linear := srgb_to_linear_f32(f32(code) / 255.0)
		renderer.srgb_byte_to_linear[code] = u16(math.round(linear * LINEAR_FRACTION_MAX))
	}

	for fraction in 0 ..= LINEAR_FRACTION_MAX {
		linear := f32(fraction) / LINEAR_FRACTION_MAX
		encoded := f32(0)
		if linear <= 0.0031308 {
			encoded = linear * 12.92
		} else {
			encoded = 1.055 * math.pow(linear, 1.0 / 2.4) - 0.055
		}
		renderer.linear_to_srgb_byte[fraction] = u8(clamp(math.round(encoded * 255.0), 0, 255))
	}

	assert(renderer.srgb_byte_to_linear[0] == 0, "sRGB table: code 0 must decode to black")
	assert(
		renderer.srgb_byte_to_linear[255] == LINEAR_FRACTION_MAX,
		"sRGB table: code 255 must decode to white",
	)
	assert(renderer.linear_to_srgb_byte[0] == 0, "sRGB table: black must encode to code 0")
	assert(
		renderer.linear_to_srgb_byte[LINEAR_FRACTION_MAX] == 255,
		"sRGB table: white must encode to code 255",
	)
}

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

gpu_image_entry :: proc(renderer: ^Renderer, image: rawptr) -> ^GPU_Image {
	if image == nil { return nil }
	for image_index in 0 ..< IMAGE_CAPACITY {
		if renderer.image_pool[image_index].handle == image { return &renderer.image_pool[image_index] }
	}
	return nil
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

gpu_downsample_level :: proc(
	renderer: ^Renderer,
	source: [^]u8,
	source_width: u32,
	source_height: u32,
	destination: [^]u8,
) -> (width: u32, height: u32) {
	assert(source != nil, "gpu_downsample_level: source must not be nil")
	assert(destination != nil, "gpu_downsample_level: destination must not be nil")
	assert(source_width > 0, "gpu_downsample_level: source width must be positive")
	assert(source_height > 0, "gpu_downsample_level: source height must be positive")
	assert(source_width > 1 || source_height > 1, "gpu_downsample_level: no mip below 1x1")

	width = max(source_width / 2, 1)
	height = max(source_height / 2, 1)

	for y in 0 ..< height {
		row_below := min(y * 2 + 1, source_height - 1)
		for x in 0 ..< width {
			column_right := min(x * 2 + 1, source_width - 1)

			texels := [4][^]u8{
				source[(y * 2 * source_width + x * 2) * IMAGE_BYTES_PER_PIXEL:],
				source[(y * 2 * source_width + column_right) * IMAGE_BYTES_PER_PIXEL:],
				source[(row_below * source_width + x * 2) * IMAGE_BYTES_PER_PIXEL:],
				source[(row_below * source_width + column_right) * IMAGE_BYTES_PER_PIXEL:],
			}

			linear_sum := [IMAGE_ALPHA_CHANNEL_INDEX]u32{}
			alpha_sum := u32(0)
			for texel in texels {
				for channel_index in 0 ..< IMAGE_ALPHA_CHANNEL_INDEX {
					linear_sum[channel_index] += u32(renderer.srgb_byte_to_linear[texel[channel_index]])
				}
				alpha_sum += u32(texel[IMAGE_ALPHA_CHANNEL_INDEX])
			}

			target := destination[(y * width + x) * IMAGE_BYTES_PER_PIXEL:]
			for channel_index in 0 ..< IMAGE_ALPHA_CHANNEL_INDEX {
				target[channel_index] = renderer.linear_to_srgb_byte[linear_sum[channel_index] / u32(len(texels))]
			}
			target[IMAGE_ALPHA_CHANNEL_INDEX] = u8(alpha_sum / u32(len(texels)))
		}
	}
	return width, height
}

gpu_upload_image :: proc(renderer: ^Renderer, image: Image_Pixels,
	texture: ^SDL.GPUTexture) -> bool {
	assert(image.pixels != nil, "gpu_upload_image: pixels must not be nil")
	assert(texture != nil, "gpu_upload_image: texture must not be nil")

	width := u32(image.width)
	height := u32(image.height)
	level_count := gpu_mip_level_count(width, height)

	upload_size_bytes := u32(0)
	level_width := width
	level_height := height
	for _ in 0 ..< level_count {
		upload_size_bytes += level_width * level_height * IMAGE_BYTES_PER_PIXEL
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
	}

	transfer_buffer := SDL.CreateGPUTransferBuffer(renderer.gpu.device, {usage = .UPLOAD, size = upload_size_bytes})
	if transfer_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the image upload buffer",
			sdl_error(),
			fmt.tprintf("one %dx%d image plus its mips needs %v bytes", width, height, upload_size_bytes),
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

	pixels := cast([^]u8)mapped
	source_offset_bytes := u32(0)
	source_width := width
	source_height := height
	destination_offset_bytes := width * height * IMAGE_BYTES_PER_PIXEL
	for _ in 1 ..< level_count {
		next_width, next_height := gpu_downsample_level(
			renderer, pixels[source_offset_bytes:],
			source_width,
			source_height,
			pixels[destination_offset_bytes:],
		)
		source_offset_bytes = destination_offset_bytes
		source_width = next_width
		source_height = next_height
		destination_offset_bytes += next_width * next_height * IMAGE_BYTES_PER_PIXEL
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
	offset_bytes := u32(0)
	level_width := width
	level_height := height
	for level_index in 0 ..< level_count {
		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = transfer_buffer,
				offset          = offset_bytes,
				pixels_per_row  = level_width,
				rows_per_layer  = level_height,
			},
			{
				texture   = texture,
				mip_level = level_index,
				w         = level_width,
				h         = level_height,
				d         = 1,
			},

			false,
		)
		offset_bytes += level_width * level_height * IMAGE_BYTES_PER_PIXEL
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
	}
	SDL.EndGPUCopyPass(copy_pass)

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		log_error(
			"SDL_GPU: failed to submit the image upload",
			sdl_error(),
			"the device is in an error state; this image is not drawn",
		)
		return false
	}
	if !SDL.WaitForGPUIdle(renderer.gpu.device) {
		log_warning(
			"SDL_GPU: the device did not go idle after an image upload",
			sdl_error(),
			"the upload buffer is released anyway; the driver may report in-flight use",
		)
	}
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
    entry := gpu_image_entry(renderer, data.handle)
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

gpu_image_ready :: proc(renderer: ^Renderer, handle: rawptr, version: u64) -> bool {
	entry := gpu_image_entry(renderer, handle)
	return entry != nil && entry.version == version && entry.texture != nil
}

gpu_forget_image :: proc(renderer: ^Renderer, handle: rawptr) {
	entry := gpu_image_entry(renderer, handle)
	if entry == nil { return }
	if entry.texture != nil && renderer.gpu.device != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture)
	}
	entry^ = {}
}

gpu_store_image :: proc(renderer: ^Renderer, handle: rawptr, version: u64,
	image: Image_Pixels) -> bool {
	entry := gpu_image_entry(renderer, handle)
	if entry == nil {
		for image_index in 0 ..< IMAGE_CAPACITY {
			if renderer.image_pool[image_index].handle == nil { entry = &renderer.image_pool[image_index]; break }
		}
	}
	if entry == nil || !gpu_available(renderer) { return false }
	width, height := u32(image.width), u32(image.height)
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = IMAGE_TEXTURE_FORMAT, usage = {.SAMPLER},
		width = width, height = height, layer_count_or_depth = 1,
		num_levels = gpu_mip_level_count(width, height), sample_count = ._1,
	})
	if texture == nil { return false }
	if !gpu_upload_image(renderer, image, texture) {
		SDL.ReleaseGPUTexture(renderer.gpu.device, texture)
		return false
	}
	if entry.texture != nil { SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture) }
	entry^ = {handle = handle, version = version, texture = texture}
	return true
}
