#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

IMAGE_ATLAS_SIZE :: 512
// Include 36 and 68 so common 32px/64px icons fit with their gutter
// without jumping to a cell close to twice as wide.
IMAGE_ATLAS_CLASSES :: [?]int{16, 24, 36, 48, 68, 96, 128}
IMAGE_ATLAS_CLASS_COUNT :: len(IMAGE_ATLAS_CLASSES)
IMAGE_ATLAS_GUTTER :: 1
IMAGE_ATLAS_CELLS_MAX :: (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0]) * (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0])

// Small size classes bound internal waste and let a released tile be reused
// without moving any of the other live images or changing their UVs.
Image_Atlas_Page :: struct {
	next: ^Image_Atlas_Page,
	texture: ^SDL.GPUTexture,
	occupied: [IMAGE_ATLAS_CELLS_MAX / 64]u64,
	class, live: int,
}

image_cell_count :: proc(side: int) -> int {
	cols := IMAGE_ATLAS_SIZE / side
	return cols * cols
}

gpu_image_texture :: proc(renderer: ^Renderer, w, h, levels: u32) -> ^SDL.GPUTexture {
	return SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = IMAGE_TEXTURE_FORMAT, usage = {.SAMPLER},
		width = w, height = h, layer_count_or_depth = 1,
		num_levels = levels, sample_count = ._1,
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
	unreachable()
}

gpu_image_uv :: proc(image: ^GPU_Image, uv: [4]f32) -> [4]f32 {
	if image.page == nil {return uv}
	tile := image.uv
	size := tile.zw - tile.xy
	return {tile.x + uv.x * size.x, tile.y + uv.y * size.y,
		tile.x + uv.z * size.x, tile.y + uv.w * size.y}
}

gpu_release_image :: proc(renderer: ^Renderer, image: GPU_Image) {
	if image.texture == nil {return}
	page := image.page
	if page == nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, image.texture)
		return
	}
	mask := u64(1) << uint(image.cell % 64)
	assert(page.occupied[image.cell / 64] & mask != 0)
	page.occupied[image.cell / 64] &= ~mask
	page.live -= 1
	if page.live != 0 {return}
	link := &renderer.image_pages[page.class]
	for link^ != page {
		assert(link^ != nil)
		link = &link^.next
	}
	link^ = page.next
	SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)
	free(page, renderer.allocator)
}

Image_Upload :: struct {
	resource: ^Image_Resource,
	surface: ^SDL.Surface,
	image: GPU_Image,
	x, y, w, h, levels, offset: u32,
}

gpu_prepare_image :: proc(renderer: ^Renderer, resource: ^Image_Resource, surface: ^SDL.Surface) -> Image_Upload {
	w, h := u32(surface.w), u32(surface.h)
	upload := Image_Upload{resource = resource, surface = surface, w = w, h = h, levels = 1}
	upload.image.handle = resource.handle
	// No whole-atlas mip generation: downsampling across tiles leaks neighbors.
	// Keep existing mipmapped and larger images on their standalone path.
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
			// If allocating a page failed, try the smaller standalone allocation.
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
	// Extrusion makes linear sampling at the image edges match a standalone
	// clamped texture, even with no empty space between adjacent cells.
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
	defer for result in results {
		if result.surface != nil {SDL.DestroySurface(result.surface)}
	}
	uploads: [IMAGE_UPLOAD_COUNT]Image_Upload
	count := 0
	total: u64
	defer for upload in uploads[:count] {gpu_release_image(renderer, upload.image)}
	for result in results {
		resource := image_entry(images, result.handle)
		if resource == nil {continue} // A completion for a released generation.
		resource.status = .Failed
		surface := result.surface
		if surface == nil {continue}
		if surface.w <= 0 || surface.h <= 0 {continue}
		if !image_grow(&renderer.image_pool, image_handle_index(result.handle) + 1, renderer.allocator) {
			log_error("Image: could not grow the GPU lookup", "out of memory", string(resource.path[:resource.path_size_bytes]))
			continue
		}
		start := (total + 511) &~ u64(511)
		if start + (u64(surface.w) + 2) * (u64(surface.h) + 2) * IMAGE_BYTES_PER_PIXEL > min(u64(max(u32)), u64(max(int))) {
			log_error("Image: too large for an upload buffer", "byte size exceeds addressable buffer range", string(resource.path[:resource.path_size_bytes]))
			continue
		}
		upload := gpu_prepare_image(renderer, resource, surface)
		if upload.image.texture == nil {
			log_error("Image: could not create a texture", sdl_error(), string(resource.path[:resource.path_size_bytes]))
			continue
		}
		upload.offset = u32(start)
		total = start + u64(upload.w) * u64(upload.h) * IMAGE_BYTES_PER_PIXEL
		uploads[count] = upload
		count += 1
	}
	if count == 0 {return}
	if !gpu_submit_images(renderer, uploads[:count], u32(total)) {return}
	for &upload in uploads[:count] {
		if upload.image.texture == nil {continue}
		index := image_handle_index(upload.image.handle)
		gpu_release_image(renderer, renderer.image_pool[index])
		renderer.image_pool[index] = upload.image
		upload.image = {} // Registry now owns the texture or tile.
		upload.resource.width, upload.resource.height = u32(upload.surface.w), u32(upload.surface.h)
		upload.resource.status = .Ready
	}
}

gpu_submit_images :: proc(renderer: ^Renderer, uploads: []Image_Upload, size: u32) -> bool {
	device := renderer.gpu.device
	transfer := SDL.CreateGPUTransferBuffer(device, {usage = .UPLOAD, size = size})
	if transfer == nil {
		log_error("Image: could not allocate the upload batch", sdl_error(), fmt.tprintf("%v bytes", size))
		return false
	}
	defer SDL.ReleaseGPUTransferBuffer(device, transfer)
	mapped := cast([^]u8)SDL.MapGPUTransferBuffer(device, transfer, true)
	if mapped == nil {
		log_error("Image: could not map the upload batch", sdl_error(), "the batch is not drawn")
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
			log_error("Image: could not copy decoded pixels", "invalid or inaccessible surface", string(upload.resource.path[:upload.resource.path_size_bytes]))
			gpu_release_image(renderer, upload.image)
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
		return false
	}
	pass := SDL.BeginGPUCopyPass(command)
	if pass == nil {
		log_error("Image: could not begin the upload copy pass", sdl_error(), "the batch is not drawn")
		_ = SDL.CancelGPUCommandBuffer(command)
		return false
	}
	for upload in uploads {
		if upload.image.texture == nil {continue}
		SDL.UploadToGPUTexture(pass,
			{transfer_buffer = transfer, offset = upload.offset, pixels_per_row = upload.w, rows_per_layer = upload.h},
			{texture = upload.image.texture, x = upload.x, y = upload.y, w = upload.w, h = upload.h, d = 1},
			false) // Preserve other tiles on the same page.
	}
	SDL.EndGPUCopyPass(pass)
	for upload in uploads {
		if upload.image.texture != nil && upload.levels > 1 {
			SDL.GenerateMipmapsForGPUTexture(command, upload.image.texture)
		}
	}
	if !SDL.SubmitGPUCommandBuffer(command) {
		log_error("Image: failed to submit the upload batch", sdl_error(), "the batch is not drawn")
		return false
	}
	return true
}
