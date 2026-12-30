package sati

import render "renderer"
import "core:c"
import "core:mem"
import "core:sync"
import "core:strings"
import "core:thread"
import stbi "vendor:stb/image"

@(private)
IMAGE_CAPACITY :: render.IMAGE_CAPACITY
@(private)
IMAGE_INDEX_STRIDE :: render.IMAGE_INDEX_STRIDE

Image_Handle :: render.Image_Handle
INVALID_IMAGE_HANDLE :: render.INVALID_IMAGE_HANDLE

Image_Status :: enum {
	Invalid,
	Loading,
	Ready,
	Failed,
}

@(private)
Image_Resource :: struct {
	handle:         Image_Handle,
	path:           cstring,
	width, height:  u32,
	mipmaps:        bool,
	external:       bool,
	needs_recovery: bool,
	status:         Image_Status,
	premultiplied:  bool,
	revision:       u32,
	vk_image_view:  u64, // non-zero = app-owned external vk.ImageView (never destroyed by Sati)
	cpu_pixels:     []u8,
	cpu_pitch:      int,
}

@(private)
Images :: struct {
	allocator: mem.Allocator,
	entries: []Image_Resource,
	entry_count: int,
	loader: Image_Loader,
}

image_fit :: proc(image: Image_Handle,
	width_max: f32 = 200.0,
	height_max: f32 = 200.0,
	width_min: f32 = 0.0,
	height_min: f32 = 0.0,
	ctx: ^Context = nil) -> Sizing {
	state := get_context_state(ctx)
	if state == nil {
		log_error("Image: cannot size image", "the context is unavailable", "")
		return {}
	}
	if !(0 <= width_min && width_min <= width_max && 0 <= height_min && height_min <= height_max) {
		log_error("Image: invalid sizing bounds", "minimum dimensions must be nonnegative and no greater than the maxima", "")
		return {}
	}

	width, height := image_dimensions(image_entry(&state.images, image))
	if width <= 0 || height <= 0 {
		return {width = fixed(100), height = fixed(100)}
	}
	scale_max := min(f64(width_max) / f64(width), f64(height_max) / f64(height))
	scale_min := max(f64(width_min) / f64(width), f64(height_min) / f64(height))
	scale := max(scale_min, scale_max)
	return {width = fixed(f32(f64(width) * scale)), height = fixed(f32(f64(height) * scale))}
}

@(private)
image_entry :: proc(images: ^Images, handle: Image_Handle) -> ^Image_Resource {
	index := render.image_handle_index(handle)
	if index < 0 || index >= images.entry_count { return nil }
	entry := &images.entries[index]
	if entry.handle != handle || (entry.path == nil && !entry.external) { return nil }
	return entry
}

@(private)
images_acquire :: proc(images: ^Images, path: cstring, mipmaps: bool) -> Image_Handle {
	source := string(path)
	if len(source) == 0 || len(source) == max(int) {return INVALID_IMAGE_HANDLE}
	free_index := -1
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path == nil && !entry.external && entry.handle <= max(int) - IMAGE_INDEX_STRIDE && free_index < 0 {
			free_index = image_index
		}
		if entry.path != nil && entry.mipmaps == mipmaps && string(entry.path) == source {
			return entry.handle
		}
	}
	owned_path, error := strings.clone_to_cstring(source, images.allocator)
	if error != nil {
		log_error("Image: could not copy the file path", "allocation failed", source)
		return INVALID_IMAGE_HANDLE
	}
	if free_index < 0 {
		if images.entry_count == IMAGE_INDEX_STRIDE ||
		   !render.image_grow(&images.entries, images.entry_count + 1, images.allocator) {
			log_error("Image: could not grow the image registry", "out of memory or handle slots", string(path))
			mem.free(rawptr(owned_path), images.allocator)
			return INVALID_IMAGE_HANDLE
		}
		free_index = images.entry_count
		images.entry_count += 1
	}
	entry := &images.entries[free_index]
	entry.handle = entry.handle == INVALID_IMAGE_HANDLE ? free_index + 1 : entry.handle + IMAGE_INDEX_STRIDE
	entry.path = owned_path
	entry.mipmaps = mipmaps
	entry.external = false
	return entry.handle
}

@(private)
images_acquire_external :: proc(images: ^Images, width, height: u32) -> Image_Handle {
	free_index := -1
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path == nil && !entry.external && entry.handle <= max(int) - IMAGE_INDEX_STRIDE {
			free_index = image_index
			break
		}
	}
	if free_index < 0 {
		if images.entry_count == IMAGE_INDEX_STRIDE ||
		   !render.image_grow(&images.entries, images.entry_count + 1, images.allocator) {
			log_error("Image: could not grow the image registry", "out of memory or handle slots", "")
			return INVALID_IMAGE_HANDLE
		}
		free_index = images.entry_count
		images.entry_count += 1
	}
	entry := &images.entries[free_index]
	entry.handle = entry.handle == INVALID_IMAGE_HANDLE ? free_index + 1 : entry.handle + IMAGE_INDEX_STRIDE
	entry.path = nil
	entry.width = width
	entry.height = height
	entry.mipmaps = false
	entry.external = true
	entry.needs_recovery = false
	entry.status = .Ready
	return entry.handle
}

load_image :: proc(path: cstring, mipmaps := true, ctx: ^Context = nil) -> Image_Handle {
	state := get_context_state(ctx)
	if state == nil || state.headless || path == nil || (cast(^u8)path)^ == 0 {
		log_error("Image: cannot load the image", "a windowed context and a nonempty path are required", "")
		return INVALID_IMAGE_HANDLE
	}
	handle := images_acquire(&state.images, path, mipmaps)
	if entry := image_entry(&state.images, handle); entry != nil && entry.status == .Invalid {
		queue_image_decode(&state.images.loader, entry, handle, state.images.allocator)
		request_frame(state.ctx)
	}
	return handle
}

// Uploads an in-memory 8-bit RGBA image directly without touching disk.
// When `premultiplied` is false, straight sRGB RGBA pixels are premultiplied in linear space.
load_image_rgba :: proc(pixels: []u8, width, height: i32, premultiplied := false, ctx: ^Context = nil) -> Image_Handle {
	state := get_context_state(ctx)
	if state == nil || width <= 0 || height <= 0 {
		log_error("Image: cannot load RGBA image", "a valid context and positive dimensions are required", "")
		return INVALID_IMAGE_HANDLE
	}
	expected_bytes := int(width) * int(height) * IMAGE_BYTES_PER_PIXEL
	if len(pixels) < expected_bytes {
		log_error("Image: cannot load RGBA image", "pixel buffer is smaller than width * height * 4", "")
		return INVALID_IMAGE_HANDLE
	}
	handle := images_acquire_external(&state.images, u32(width), u32(height))
	if handle == INVALID_IMAGE_HANDLE {return INVALID_IMAGE_HANDLE}
	entry := image_entry(&state.images, handle)
	if entry == nil {return INVALID_IMAGE_HANDLE}

	img_pixels := render.Image_Pixels{
		pixels          = raw_data(pixels),
		width           = int(width),
		height          = int(height),
		row_pitch_bytes = int(width) * IMAGE_BYTES_PER_PIXEL,
		premultiplied   = true,
	}
	if !image_store_cpu(&state.images, entry, img_pixels) {
		image_release(&state.images, entry, handle)
		return INVALID_IMAGE_HANDLE
	}
	if !premultiplied {
		image_premultiply_rgba(Decoded_Image{
			pixels = raw_data(entry.cpu_pixels),
			width  = int(width),
			height = int(height),
		})
	}
	entry.premultiplied = true
	entry.revision = 1
	request_frame(state.ctx)
	return handle
}

// Updates an existing RGBA image handle in-place (for streaming pixel canvases, video, live shaders).
// Reuses the backing CPU buffer and Vulkan image when dimensions match, avoiding per-frame allocations.
update_image_rgba :: proc(handle: Image_Handle, pixels: []u8, width, height: i32, premultiplied := false, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || width <= 0 || height <= 0 {return false}
	entry := image_entry(&state.images, handle)
	if entry == nil || !entry.external {return false}
	expected_bytes := int(width) * int(height) * IMAGE_BYTES_PER_PIXEL
	if len(pixels) < expected_bytes {return false}

	img_pixels := render.Image_Pixels{
		pixels          = raw_data(pixels),
		width           = int(width),
		height          = int(height),
		row_pitch_bytes = int(width) * IMAGE_BYTES_PER_PIXEL,
		premultiplied   = true,
	}
	if !image_store_cpu(&state.images, entry, img_pixels) {return false}
	if !premultiplied {
		image_premultiply_rgba(Decoded_Image{
			pixels = raw_data(entry.cpu_pixels),
			width  = int(width),
			height = int(height),
		})
	}
	entry.vk_image_view = 0
	entry.premultiplied = true
	entry.revision += 1
	request_frame(state.ctx)
	return true
}

// Marks an image handle as modified (e.g. after rendering into an external vk.ImageView in-place)
// so both tile caches and the compositor redraw it on the next frame.
mark_image_dirty :: proc(handle: Image_Handle, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	entry := image_entry(&state.images, handle)
	if entry == nil {return}
	entry.revision += 1
	request_frame(state.ctx)
}

load_images :: proc(paths: []string, mipmaps := true, ctx: ^Context = nil) -> []Image_Handle {
	if len(paths) == 0 {return nil}
	handles, error := make([]Image_Handle, len(paths), context.allocator)
	if error != nil {
		log_error("Image: cannot allocate image handles", "the allocator could not provide the result array", "")
		return nil
	}
	for path, index in paths {
		c_path, c_error := strings.clone_to_cstring(path, context.allocator)
		if c_error != nil {
			handles[index] = INVALID_IMAGE_HANDLE
			log_error("Image: could not convert string to cstring", "allocation failed", path)
			continue
		}
		handles[index] = load_image(c_path, mipmaps, ctx)
		mem.free(rawptr(c_path), context.allocator)
	}
	return handles
}

@(private)
image_release :: proc(images: ^Images, entry: ^Image_Resource, handle: Image_Handle) {
	if entry.path != nil {mem.free(rawptr(entry.path), images.allocator)}
	if entry.cpu_pixels != nil {delete(entry.cpu_pixels, images.allocator)}
	entry^ = {handle = handle}
	image_cancel(&images.loader, handle)
}

@(private)
image_store_cpu :: proc(images: ^Images, entry: ^Image_Resource, pixels: render.Image_Pixels) -> bool {
	if pixels.pixels == nil || pixels.width <= 0 || pixels.height <= 0 {return false}
	row_bytes := pixels.width * IMAGE_BYTES_PER_PIXEL
	total_bytes := row_bytes * pixels.height
	buf := entry.cpu_pixels
	if len(buf) != total_bytes {
		if buf != nil {
			delete(buf, images.allocator)
			entry.cpu_pixels = nil
		}
		new_buf, err := make([]u8, total_bytes, images.allocator)
		if err != nil {return false}
		buf = new_buf
	}
	for y in 0 ..< pixels.height {
		copy(buf[y * row_bytes : (y + 1) * row_bytes], pixels.pixels[y * pixels.row_pitch_bytes : y * pixels.row_pitch_bytes + row_bytes])
	}
	entry.cpu_pixels = buf
	entry.cpu_pitch = row_bytes
	entry.width = u32(pixels.width)
	entry.height = u32(pixels.height)
	entry.premultiplied = pixels.premultiplied
	entry.status = .Ready
	return true
}

@(private)
image_resolve_cpu :: proc(data: rawptr, handle: render.Image_Handle) -> (render.Image_Pixels, bool) {
	images := cast(^Images)data
	if images == nil {return {}, false}
	entry := image_entry(images, handle)
	if entry == nil || entry.status != .Ready {return {}, false}
	if entry.vk_image_view != 0 {
		return {
			width         = int(entry.width),
			height        = int(entry.height),
			premultiplied = entry.premultiplied,
			revision      = entry.revision,
			vk_image_view = entry.vk_image_view,
		}, true
	}
	if len(entry.cpu_pixels) == 0 {return {}, false}
	return {
		pixels          = raw_data(entry.cpu_pixels),
		width           = int(entry.width),
		height          = int(entry.height),
		row_pitch_bytes = entry.cpu_pitch,
		premultiplied   = entry.premultiplied,
		revision        = entry.revision,
	}, true
}

get_image_size :: proc(handle: Image_Handle, ctx: ^Context = nil) -> (f32, f32) {
	state := get_context_state(ctx)
	if state == nil {return 0, 0}
	return image_dimensions(image_entry(&state.images, handle))
}

@(private)
image_dimensions :: proc(entry: ^Image_Resource) -> (f32, f32) {
	if entry == nil {return 0, 0}
	return f32(entry.width), f32(entry.height)
}

@(private)
Image_Decode_Job :: struct {
	handle: Image_Handle,
	path:   cstring,
}

@(private)
Decoded_Image :: struct {
	pixels:        [^]u8,
	width, height: int,
}

@(private)
Image_Decode_Result :: struct {
	handle: Image_Handle,
	image:  Decoded_Image,
}

@(private)
IMAGE_DECODE_THREADS_MAX :: 4

@(private)
Image_Loader :: struct {
	threads:                 []^thread.Thread,
	allocator:               mem.Allocator,
	mutex:                   sync.Mutex,
	changed:                 sync.Cond,
	stopping:                bool,
	jobs:                    []Image_Decode_Job,
	head, count:             int,
	results:                 []Image_Decode_Result,
	result_count:            int,
	active:                  int,
	wake_fn:                 proc(data: rawptr),
	wake_data:               rawptr,
	skip_linear_premultiply: bool,
}

@(private)
decoded_image_free :: proc(img: Decoded_Image) {
	when ODIN_PLATFORM_SUBTARGET == .Android {
		if img.pixels != nil {free(img.pixels)}
	} else {
		if img.pixels != nil {stbi.image_free(img.pixels)}
	}
}

@(private)
image_decode_worker :: proc(data: rawptr) {
	loader := cast(^Image_Loader)data
	sync.mutex_lock(&loader.mutex)
	for {
		for !loader.stopping && loader.count == 0 {
			sync.cond_wait(&loader.changed, &loader.mutex)
		}
		if loader.stopping {break}
		job := loader.jobs[loader.head]
		loader.head = (loader.head + 1) % len(loader.jobs)
		loader.count -= 1
		loader.active += 1
		skip_premul := loader.skip_linear_premultiply
		alloc := loader.allocator
		sync.mutex_unlock(&loader.mutex)

		img := image_decode(job.path, !skip_premul)
		delete(job.path, alloc)

		sync.mutex_lock(&loader.mutex)
		if loader.stopping {
			loader.active -= 1
			sync.mutex_unlock(&loader.mutex)
			decoded_image_free(img)
			return
		}
		wake := loader.result_count == 0 && loader.wake_fn != nil
		wake_fn := loader.wake_fn
		wake_data := loader.wake_data
		loader.results[loader.result_count] = {handle = job.handle, image = img}
		loader.result_count += 1
		loader.active -= 1
		sync.cond_broadcast(&loader.changed)
		if wake {
			sync.mutex_unlock(&loader.mutex)
			wake_fn(wake_data)
			sync.mutex_lock(&loader.mutex)
		}
	}
	sync.mutex_unlock(&loader.mutex)
}

@(private)
image_decode :: proc(path: cstring, linear_premultiply := true) -> Decoded_Image {
	if path == nil {return {}}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		return android_image_decode(path, linear_premultiply)
	} else when ODIN_OS == .JS {
		return {}
	} else {
		w, h, comp: c.int
		raw := stbi.load(path, &w, &h, &comp, 4)
		if raw == nil || w <= 0 || h <= 0 {
			if raw != nil {stbi.image_free(raw)}
			reason := stbi.failure_reason()
			log_error("Image: failed to decode file", reason != nil ? string(reason) : "unknown error", string(path))
			return {}
		}
		img := Decoded_Image{pixels = raw, width = int(w), height = int(h)}
		if linear_premultiply && (comp == 2 || comp == 4) {
			image_premultiply_rgba(img)
		}
		return img
	}
}

@(private)
image_premultiply_rgba :: proc(img: Decoded_Image) {
	total := img.width * img.height
	for i in 0 ..< total {
		pixel := img.pixels[i * IMAGE_BYTES_PER_PIXEL:][:IMAGE_BYTES_PER_PIXEL]
		alpha := pixel[3]
		if alpha == 255 {continue}
		if alpha == 0 {
			pixel[0], pixel[1], pixel[2] = 0, 0, 0
			continue
		}
		a := u32(alpha)
		for &channel in pixel[:3] {
			channel = u8((u32(channel) * a + 127) / 255)
		}
	}
}

@(private)
queue_image_decode :: proc(loader: ^Image_Loader, entry: ^Image_Resource, handle: Image_Handle, allocator: mem.Allocator) {
	if len(loader.threads) == 0 {
		loader.allocator = allocator
		count := IMAGE_DECODE_THREADS_MAX
		threads, error := make([]^thread.Thread, count, allocator)
		if error != nil {
			entry.status = .Failed
			log_error("Image: could not allocate the decoder pool", "out of memory", "the image is not drawn")
			return
		}
		created := 0
		for i in 0 ..< count {
			threads[i] = thread.create_and_start_with_data(loader, image_decode_worker)
			if threads[i] != nil {
				created += 1
			}
		}
		if created == 0 {
			delete(threads, allocator)
			entry.status = .Failed
			log_error("Image: no decoder started", "the image is not drawn", "")
			return
		}
		loader.threads = threads
	}
	sync.mutex_lock(&loader.mutex)
	defer sync.mutex_unlock(&loader.mutex)
	if loader.count == len(loader.jobs) {
		fresh: []Image_Decode_Job
		if !render.image_grow(&fresh, len(loader.jobs) + 1, allocator) {
			entry.status = .Failed
			log_error("Image: could not grow the decode queue", "out of memory", "the image is not drawn")
			return
		}
		for i in 0 ..< loader.count {fresh[i] = loader.jobs[(loader.head + i) % len(loader.jobs)]}
		delete(loader.jobs, allocator)
		loader.jobs, loader.head = fresh, 0
	}
	if !render.image_grow(&loader.results, loader.result_count + loader.active + loader.count + 1, loader.allocator) {
		entry.status = .Failed
		log_error("Image: could not grow the result queue", "out of memory", "the image is not drawn")
		return
	}
	path, perr := strings.clone_to_cstring(string(entry.path), allocator)
	if perr != nil {
		entry.status = .Failed
		log_error("Image: could not copy the decoder path", "out of memory", string(entry.path))
		return
	}
	tail := (loader.head + loader.count) % len(loader.jobs)
	loader.jobs[tail] = {handle, path}
	loader.count += 1
	entry.status = .Loading
	sync.cond_signal(&loader.changed)
}

@(private)
image_cancel :: proc(loader: ^Image_Loader, handle: Image_Handle) {
	if len(loader.threads) == 0 {return}
	sync.mutex_lock(&loader.mutex)
	for i in 0 ..< loader.count {
		index := (loader.head + i) % len(loader.jobs)
		if loader.jobs[index].handle != handle {continue}
		delete(loader.jobs[index].path, loader.allocator)
		for j in i ..< loader.count - 1 {
			loader.jobs[(loader.head + j) % len(loader.jobs)] = loader.jobs[(loader.head + j + 1) % len(loader.jobs)]
		}
		loader.count -= 1
		break
	}
	img: Decoded_Image
	for i in 0 ..< loader.result_count {
		if loader.results[i].handle != handle {continue}
		img = loader.results[i].image
		copy(loader.results[i:], loader.results[i+1:loader.result_count])
		loader.result_count -= 1
		loader.results[loader.result_count] = {}
		sync.cond_broadcast(&loader.changed)
		break
	}
	sync.mutex_unlock(&loader.mutex)
	decoded_image_free(img)
}

@(private)
take_decoded_images :: proc(loader: ^Image_Loader, allocator: mem.Allocator) -> []Image_Decode_Result {
	sync.mutex_lock(&loader.mutex)
	defer sync.mutex_unlock(&loader.mutex)
	if loader.result_count == 0 {return nil}
	results, error := make([]Image_Decode_Result, loader.result_count, allocator)
	if error != nil {
		log_error("Image: could not allocate the upload batch", "out of memory",
			"the images wait until the next frame")
		return nil
	}
	copy(results, loader.results[:loader.result_count])
	for &result in loader.results[:loader.result_count] {result = {}}
	loader.result_count = 0
	sync.cond_broadcast(&loader.changed)
	return results
}

@(private)
image_loader_pending :: proc(loader: ^Image_Loader) -> (ready, decoding: bool) {
	if len(loader.threads) == 0 {return}
	sync.mutex_lock(&loader.mutex)
	ready = loader.result_count != 0
	decoding = loader.active > 0 || loader.count != 0
	sync.mutex_unlock(&loader.mutex)
	return
}

@(private)
images_shutdown :: proc(images: ^Images) {
	loader := &images.loader
	defer delete(images.entries, images.allocator)
	defer for entry in images.entries[:images.entry_count] {
		if entry.path != nil {mem.free(rawptr(entry.path), images.allocator)}
		if entry.cpu_pixels != nil {delete(entry.cpu_pixels, images.allocator)}
	}
	defer delete(loader.jobs, images.allocator)
	defer delete(loader.results, images.allocator)
	defer delete(loader.threads, images.allocator)
	if len(loader.threads) == 0 {return}
	sync.mutex_lock(&loader.mutex)
	loader.stopping = true
	sync.cond_broadcast(&loader.changed)
	sync.mutex_unlock(&loader.mutex)
	for t in loader.threads {
		if t != nil {
			thread.join(t)
			thread.destroy(t)
		}
	}
	for i in 0 ..< loader.count {delete(loader.jobs[(loader.head + i) % len(loader.jobs)].path, images.allocator)}
	for result in loader.results[:loader.result_count] {
		decoded_image_free(result.image)
	}
}

@(private)
IMAGE_BYTES_PER_PIXEL :: render.IMAGE_BYTES_PER_PIXEL
