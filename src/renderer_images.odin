#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "../vendor/sdl3"

GPU_Image :: struct {
	handle:  Image_Handle,
	texture: ^SDL.GPUTexture,
	page:    ^Image_Atlas_Page,
	cell:    int,
	uv:      [4]f32,
}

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
	index := image_handle_index(handle)
	if index < 0 || index >= len(renderer.image_pool) {return nil}
	entry := &renderer.image_pool[index]
	return entry.handle == INVALID_IMAGE_HANDLE || entry.handle == handle ? entry : nil
}

gpu_copy_pixel_rows :: proc(image: Image_Pixels, destination: [^]u8) -> bool {
	if image.pixels == nil || destination == nil || image.width <= 0 ||
	   image.height <= 0 || image.width > max(int) / IMAGE_BYTES_PER_PIXEL {return false}

	row_size_bytes := image.width * IMAGE_BYTES_PER_PIXEL
	if image.row_pitch_bytes < row_size_bytes {return false}
	for row_index in 0 ..< image.height {
		mem.copy(destination[row_index * row_size_bytes:], image.pixels[row_index * image.row_pitch_bytes:], row_size_bytes)
	}
	return true
}

gpu_mip_level_count :: proc(width: u32, height: u32) -> u32 {
	if width == 0 || height == 0 {return 0}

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

gpu_generate_image_mipmaps :: proc(command: ^SDL.GPUCommandBuffer, texture: ^SDL.GPUTexture, width, height, levels: u32) {
	w, h := width, height
	for level in 1 ..< levels {
		next_w, next_h := max(w / 2, 1), max(h / 2, 1)
		SDL.BlitGPUTexture(command, {
			source      = {texture = texture, mip_level = level - 1, w = w, h = h},
			destination = {texture = texture, mip_level = level, w = next_w, h = next_h},
			load_op     = .DONT_CARE,
			filter      = .LINEAR,
		})
		w, h = next_w, next_h
	}
}

gpu_append_image :: proc(
	renderer: ^Renderer,
	command: ^Render_Command,
	data: Paint_Image,
	clip: Clip_Rect,
	scale: f32,
) -> bool {
	if !is_finite_bounds(command.bounds) {return true}
	pixel_bounds := device_pixel_rect(command.bounds, scale)
	if gpu_rect_culled(pixel_bounds, clip) {return true}
	entry := gpu_image_slot(renderer, data.handle)
	if entry == nil || entry.texture == nil {
		log_error("SDL_GPU: a ready image has no uploaded texture", "frame rejected", "")
		return false
	}
	slot, bound := gpu_sampler_slot(renderer, entry.texture, renderer.gpu.image_sampler)
	if !bound {return false}
	return gpu_append_instance(renderer, {
		bounds        = pixel_bounds,
		radii         = quad_radii(command.radii, scale),
		uv_rect       = gpu_image_uv(entry, data.uv),
		clip          = clip,
		overlay_index = command.overlay_index,
		kind          = KIND_IMAGE,
		texture_slot  = slot,
		overlay       = command.overlay,
	})
}

gpu_image_ready :: proc(renderer: ^Renderer, handle: Image_Handle) -> bool {
	entry := gpu_image_slot(renderer, handle)
	return entry != nil && entry.texture != nil
}

gpu_forget_image :: proc(renderer: ^Renderer, handle: Image_Handle) {
	entry := gpu_image_slot(renderer, handle)
	if entry == nil {return}
	gpu_release_image(renderer, entry^)
	entry^ = {}
}

IMAGE_ATLAS_SIZE :: 512
IMAGE_ATLAS_CLASSES :: [?]int{16, 24, 36, 48, 68, 96, 128}
IMAGE_ATLAS_CLASS_COUNT :: len(IMAGE_ATLAS_CLASSES)
IMAGE_ATLAS_GUTTER :: 1
IMAGE_ATLAS_CELLS_MAX :: (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0]) * (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0])
IMAGE_ATLAS_RETIRE_FRAMES: u64 : 3

Retired_Image_Tile :: struct {
	page:         ^Image_Atlas_Page,
	cell:         int,
	retire_frame: u64,
}

Image_Atlas_Page :: struct {
	next:     ^Image_Atlas_Page,
	texture:  ^SDL.GPUTexture,
	occupied: [IMAGE_ATLAS_CELLS_MAX / 64]u64,
	class, live: int,
}

image_cell_count :: proc(side: int) -> int {
	cols := IMAGE_ATLAS_SIZE / side
	return cols * cols
}

gpu_image_texture :: proc(renderer: ^Renderer, w, h, levels: u32) -> ^SDL.GPUTexture {
	usage: SDL.GPUTextureUsageFlags = {.SAMPLER}
	if levels > 1 {usage += {.COLOR_TARGET}}

	return SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = IMAGE_TEXTURE_FORMAT,
		usage                = usage,
		width                = w,
		height               = h,
		layer_count_or_depth = 1,
		num_levels           = levels,
		sample_count         = ._1,
	})
}

gpu_image_tile :: proc(renderer: ^Renderer, class, side: int) -> (page: ^Image_Atlas_Page, cell: int) {
	count := image_cell_count(side)
	head := &renderer.image_pages[class]
	page = head^
	for page != nil && page.live == count {page = page.next}
	if page == nil {
		error: mem.Allocator_Error
		page, error = new(Image_Atlas_Page, renderer.allocator)
		if error != nil {return nil, 0}
		page.texture = gpu_image_texture(renderer, IMAGE_ATLAS_SIZE, IMAGE_ATLAS_SIZE, 1)
		if page.texture == nil {
			free(page, renderer.allocator)
			return nil, 0
		}
		page.class, page.next = class, head^
		head^ = page
	}
	for i in 0 ..< count {
		mask := u64(1) << uint(i % 64)
		if page.occupied[i / 64] & mask != 0 {continue}
		page.occupied[i / 64] |= mask
		page.live += 1
		return page, i
	}
	log_error("Image: could not reserve an atlas tile", "page occupancy and live tile count disagree", "")
	return nil, 0
}

gpu_image_uv :: proc(image: ^GPU_Image, uv: [4]f32) -> [4]f32 {
	if image.page == nil {return uv}
	tile := image.uv
	size := tile.zw - tile.xy
	return {tile.x + uv.x * size.x, tile.y + uv.y * size.y,
		tile.x + uv.z * size.x, tile.y + uv.w * size.y}
}

gpu_release_image_tile_now :: proc(renderer: ^Renderer, page: ^Image_Atlas_Page, cell: int) {
	if page == nil {return}
	if cell < 0 || cell >= IMAGE_ATLAS_CELLS_MAX || page.live <= 0 {
		log_error("Image: cannot release an invalid atlas tile", "tile index or page occupancy is invalid", "")
		return
	}
	mask := u64(1) << uint(cell % 64)
	if page.occupied[cell / 64] & mask == 0 {
		log_error("Image: cannot release an unoccupied atlas tile", "", "")
		return
	}
	page.occupied[cell / 64] &= ~mask
	page.live -= 1
	if page.live != 0 {return}
	link := &renderer.image_pages[page.class]
	for link^ != nil && link^ != page {link = &link^.next}
	if link^ == nil {
		log_error("Image: atlas page is missing from its size class", "", "")
		return
	}
	link^ = page.next
	if renderer.gpu.device != nil && page.texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)
	}
	free(page, renderer.allocator)
}

gpu_reclaim_image_tiles :: proc(renderer: ^Renderer) {
	write := 0
	for tile in renderer.retired_image_tiles {
		if renderer.submitted_frames >= tile.retire_frame &&
		   renderer.submitted_frames - tile.retire_frame >= IMAGE_ATLAS_RETIRE_FRAMES {
			gpu_release_image_tile_now(renderer, tile.page, tile.cell)
			continue
		}
		renderer.retired_image_tiles[write] = tile
		write += 1
	}
	resize(&renderer.retired_image_tiles, write)
}

gpu_flush_retired_image_tiles :: proc(renderer: ^Renderer) {
	for tile in renderer.retired_image_tiles {
		gpu_release_image_tile_now(renderer, tile.page, tile.cell)
	}
	clear(&renderer.retired_image_tiles)
}

gpu_release_image :: proc(renderer: ^Renderer, image: GPU_Image, immediate := false) {
	if image.texture == nil && image.page == nil {return}
	page := image.page
	if page == nil {
		if renderer.gpu.device != nil && image.texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, image.texture)
		}
		return
	}
	if image.cell < 0 || image.cell >= IMAGE_ATLAS_CELLS_MAX || page.live <= 0 {
		log_error("Image: cannot release an invalid atlas tile", "tile index or page occupancy is invalid", "")
		return
	}
	mask := u64(1) << uint(image.cell % 64)
	if page.occupied[image.cell / 64] & mask == 0 {
		log_error("Image: cannot release an unoccupied atlas tile", "", "")
		return
	}
	if immediate {
		gpu_release_image_tile_now(renderer, page, image.cell)
		return
	}
	if _, err := append(&renderer.retired_image_tiles, Retired_Image_Tile{
		page         = page,
		cell         = image.cell,
		retire_frame = renderer.submitted_frames,
	}); err != nil {
		if gpu_available(renderer) {
			_ = SDL.WaitForGPUIdle(renderer.gpu.device)
		}
		gpu_release_image_tile_now(renderer, page, image.cell)
	}
}

Image_Upload :: struct {
	resource: ^Image_Resource,
	surface:  ^SDL.Surface,
	image:    GPU_Image,
	x, y, w, h, levels, offset: u32,
}

gpu_prepare_image :: proc(renderer: ^Renderer, resource: ^Image_Resource, surface: ^SDL.Surface) -> Image_Upload {
	w, h := u32(surface.w), u32(surface.h)
	upload := Image_Upload{resource = resource, surface = surface, w = w, h = h, levels = 1}
	upload.image.handle = resource.handle
	if !resource.mipmaps {
		for side, class in IMAGE_ATLAS_CLASSES {
			if max(w, h) + 2 * IMAGE_ATLAS_GUTTER > u32(side) {continue}
			if page, cell := gpu_image_tile(renderer, class, side); page != nil {
				cols := IMAGE_ATLAS_SIZE / side
				upload.x, upload.y = u32(cell % cols * side), u32(cell / cols * side)
				upload.w += 2 * IMAGE_ATLAS_GUTTER
				upload.h += 2 * IMAGE_ATLAS_GUTTER
				upload.image.page, upload.image.cell, upload.image.texture = page, cell, page.texture
				x, y := f32(upload.x + IMAGE_ATLAS_GUTTER), f32(upload.y + IMAGE_ATLAS_GUTTER)
				upload.image.uv = [4]f32{x, y, x + f32(w), y + f32(h)} / IMAGE_ATLAS_SIZE
				return upload
			}
			break
		}
	}
	if resource.mipmaps {upload.levels = gpu_mip_level_count(w, h)}
	upload.image.texture = gpu_image_texture(renderer, w, h, upload.levels)
	return upload
}

image_copy_with_gutter :: proc(image: Image_Pixels, dest: [^]u8) -> bool {
	row := image.width * IMAGE_BYTES_PER_PIXEL
	if image.row_pitch_bytes < row {return false}
	stride := row + 2 * IMAGE_BYTES_PER_PIXEL
	for y in 0 ..< image.height + 2 {
		src := image.pixels[clamp(y - 1, 0, image.height - 1) * image.row_pitch_bytes:]
		dst := dest[y * stride:]
		mem.copy(dst, src, IMAGE_BYTES_PER_PIXEL)
		mem.copy(dst[IMAGE_BYTES_PER_PIXEL:], src, row)
		mem.copy(dst[IMAGE_BYTES_PER_PIXEL + row:], src[row - IMAGE_BYTES_PER_PIXEL:], IMAGE_BYTES_PER_PIXEL)
	}
	return true
}

gpu_store_images :: proc(images: ^Images, renderer: ^Renderer, results: []Image_Decode_Result) {
	if len(results) == 0 {return}
	gpu_reclaim_image_tiles(renderer)
	uploads, error := make([]Image_Upload, len(results), images.allocator)
	if error != nil {
		log_error("Image: could not allocate the upload batch", "out of memory",
			"the images wait until the next frame")
		for result in results {
			if resource := image_entry(images, result.handle); resource != nil {resource.status = .Failed}
			if result.surface != nil {SDL.DestroySurface(result.surface)}
		}
		return
	}
	defer delete(uploads, images.allocator)
	defer for result in results {
		if result.surface != nil {SDL.DestroySurface(result.surface)}
	}
	count := 0
	total: u64
	defer for upload in uploads[:count] {gpu_release_image(renderer, upload.image, immediate = true)}
	for result in results {
		resource := image_entry(images, result.handle)
		if resource == nil {continue}
		resource.status = .Failed
		surface := result.surface
		if surface == nil {continue}
		if surface.w <= 0 || surface.h <= 0 {
			log_error("Image: decoded surface has invalid dimensions", "the image was not uploaded", string(resource.path))
			continue
		}
		if !image_grow(&renderer.image_pool, image_handle_index(result.handle) + 1, renderer.allocator) {
			log_error("Image: could not grow the GPU lookup", "out of memory", string(resource.path))
			continue
		}
		start := (total + 511) &~ u64(511)
		if start + (u64(surface.w) + 2) * (u64(surface.h) + 2) * IMAGE_BYTES_PER_PIXEL > min(u64(max(u32)), u64(max(int))) {
			log_error("Image: too large for an upload buffer", "byte size exceeds addressable buffer range", string(resource.path))
			continue
		}
		upload := gpu_prepare_image(renderer, resource, surface)
		if upload.image.texture == nil {
			log_error("Image: could not create a texture", sdl_error(), string(resource.path))
			gpu_note_device_failure(renderer, "Image: repeated texture creation failures")
			if renderer.gpu.device_lost {
				resource.status = .Loading
				resource.needs_recovery = true
			}
			continue
		}
		upload.offset = u32(start)
		total = start + u64(upload.w) * u64(upload.h) * IMAGE_BYTES_PER_PIXEL
		uploads[count] = upload
		count += 1
	}
	if count == 0 {return}
	if !gpu_submit_images(renderer, uploads[:count], u32(total)) {
		if renderer.gpu.device_lost {
			for &upload in uploads[:count] {
				if upload.image.texture == nil || upload.resource == nil {continue}
				upload.resource.status = .Loading
				upload.resource.needs_recovery = true
			}
		}
		return
	}
	for &upload in uploads[:count] {
		if upload.image.texture == nil {continue}
		index := image_handle_index(upload.image.handle)
		gpu_release_image(renderer, renderer.image_pool[index])
		renderer.image_pool[index] = upload.image
		upload.image = {}
		upload.resource.width, upload.resource.height = u32(upload.surface.w), u32(upload.surface.h)
		upload.resource.needs_recovery = false
		upload.resource.status = .Ready
	}
}

gpu_submit_images :: proc(renderer: ^Renderer, uploads: []Image_Upload, size: u32) -> bool {
	device := renderer.gpu.device
	transfer := SDL.CreateGPUTransferBuffer(device, {usage = .UPLOAD, size = size})
	if transfer == nil {
		log_error("Image: could not allocate the upload batch", sdl_error(), fmt.tprintf("%v bytes", size))
		gpu_note_device_failure(renderer, "Image: repeated upload buffer allocation failures")
		return false
	}
	defer SDL.ReleaseGPUTransferBuffer(device, transfer)
	mapped := cast([^]u8)SDL.MapGPUTransferBuffer(device, transfer, true)
	if mapped == nil {
		log_error("Image: could not map the upload batch", sdl_error(), "the batch is not drawn")
		gpu_note_device_failure(renderer, "Image: repeated upload buffer map failures")
		return false
	}
	copied := 0
	for &upload in uploads {
		surface := upload.surface
		ok := false
		if SDL.LockSurface(surface) {
			pixels := Image_Pixels{cast([^]u8)surface.pixels, int(surface.w), int(surface.h), int(surface.pitch)}
			if pixels.pixels != nil {
				dst := mapped[upload.offset:]
				ok = upload.image.page != nil ? image_copy_with_gutter(pixels, dst) : gpu_copy_pixel_rows(pixels, dst)
			}
			SDL.UnlockSurface(surface)
		}
		if !ok {
			log_error("Image: could not copy decoded pixels", "invalid or inaccessible surface", string(upload.resource.path))
			gpu_release_image(renderer, upload.image, immediate = true)
			upload.image = {}
			continue
		}
		copied += 1
	}
	SDL.UnmapGPUTransferBuffer(device, transfer)
	if copied == 0 {return false}
	command := SDL.AcquireGPUCommandBuffer(device)
	if command == nil {
		log_error("Image: could not acquire an upload command buffer", sdl_error(), "the batch is not drawn")
		gpu_note_device_failure(renderer, "Image: repeated upload command buffer acquisition failures")
		return false
	}
	pass := SDL.BeginGPUCopyPass(command)
	if pass == nil {
		log_error("Image: could not begin the upload copy pass", sdl_error(), "the batch is not drawn")
		if !SDL.CancelGPUCommandBuffer(command) {
			gpu_mark_device_lost(renderer, "Image: could not cancel upload commands", "the device is rebuilt before the next frame")
		} else {
			gpu_note_device_failure(renderer, "Image: repeated upload copy pass failures")
		}
		return false
	}
	for upload in uploads {
		if upload.image.texture == nil {continue}
		SDL.UploadToGPUTexture(pass,
			{transfer_buffer = transfer, offset = upload.offset, pixels_per_row = upload.w, rows_per_layer = upload.h},
			{texture = upload.image.texture, x = upload.x, y = upload.y, w = upload.w, h = upload.h, d = 1},
			false)
	}
	SDL.EndGPUCopyPass(pass)
	vulkan := SDL.GetGPUDeviceDriver(device) == "vulkan"
	for upload in uploads {
		if upload.image.texture == nil || upload.levels <= 1 {continue}
		if vulkan {
			gpu_generate_image_mipmaps(command, upload.image.texture, upload.w, upload.h, upload.levels)
		} else {
			SDL.GenerateMipmapsForGPUTexture(command, upload.image.texture)
		}
	}
	if !SDL.SubmitGPUCommandBuffer(command) {
		gpu_mark_device_lost(renderer, "Image: failed to submit the upload batch", "the device is rebuilt before the next frame")
		return false
	}
	return true
}
