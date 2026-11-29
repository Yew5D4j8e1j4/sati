package sati

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:mem"
import "core:sync"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"

// Initial capacity; the registry, decode queue and GPU lookup grow on demand.
IMAGE_CAPACITY :: 128
IMAGE_PATH_CAPACITY_BYTES :: 256
IMAGE_INDEX_STRIDE :: 1 << (size_of(int) * 4)

Image_Handle :: int
INVALID_IMAGE_HANDLE :: 0

Image_Status :: enum {
	Invalid,
	Loading,
	Ready,
	Failed,
}

Image_Resource :: struct {
	handle: Image_Handle, // Retained on release so the next occupant gets a new handle.
	path: [IMAGE_PATH_CAPACITY_BYTES]u8,
	path_size_bytes: int,
	width, height: u32,
	mipmaps: bool,
	status: Image_Status,
}

Images :: struct {
	allocator: mem.Allocator,
	entries: []Image_Resource,
	entry_count: int,
	loader: Image_Loader,
}

Image_Pixels :: struct {
	pixels: [^]u8,
	width, height, row_pitch_bytes: int,
}

image_to_rawptr :: proc(handle: Image_Handle) -> rawptr {
	return cast(rawptr) cast(uintptr) handle
}

image_from_rawptr :: proc(value: rawptr) -> Image_Handle {
	return int(cast(uintptr) value)
}

@(private)
image_handle_index :: proc(handle: Image_Handle) -> int {
	return handle > 0 ? (handle - 1) % IMAGE_INDEX_STRIDE : -1
}

@(private)
image_grow :: proc(storage: ^[]$T, needed: int, allocator: mem.Allocator) -> bool {
	if needed <= len(storage^) {return true}
	capacity := max(IMAGE_CAPACITY, len(storage^))
	for capacity < needed {capacity *= 2}
	next, error := make([]T, capacity, allocator)
	if error != nil {return false}
	copy(next, storage^)
	delete(storage^, allocator)
	storage^ = next
	return true
}

image_entry :: proc(images: ^Images, handle: Image_Handle) -> ^Image_Resource {
	index := image_handle_index(handle)
	if index < 0 || index >= images.entry_count { return nil }
	entry := &images.entries[index]
	if entry.handle != handle || entry.path_size_bytes == 0 { return nil }
	return entry
}

// Resource identity and CPU metadata survive device loss. Only this layer opens files.
images_acquire :: proc(images: ^Images, path: cstring, mipmaps: bool) -> Image_Handle {
	source := string(path)
	if len(source) == 0 || len(source) >= IMAGE_PATH_CAPACITY_BYTES {return INVALID_IMAGE_HANDLE}
	free_index := -1
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path_size_bytes == 0 && entry.handle <= max(int) - IMAGE_INDEX_STRIDE && free_index < 0 {
			free_index = image_index
		}
		if entry.path_size_bytes > 0 && entry.mipmaps == mipmaps &&
		   string(entry.path[:entry.path_size_bytes]) == source {
			return entry.handle
		}
	}
	if free_index < 0 {
		if images.entry_count == IMAGE_INDEX_STRIDE ||
		   !image_grow(&images.entries, images.entry_count + 1, images.allocator) {
			log_error("Image: could not grow the image registry", "out of memory or handle slots", string(path))
			return INVALID_IMAGE_HANDLE
		}
		free_index = images.entry_count
		images.entry_count += 1
	}
	entry := &images.entries[free_index]
	entry.handle = entry.handle == INVALID_IMAGE_HANDLE ? free_index + 1 : entry.handle + IMAGE_INDEX_STRIDE
	mem.copy(&entry.path[0], raw_data(source), len(source))
	entry.path_size_bytes = len(source)
	entry.mipmaps = mipmaps
	return entry.handle
}

// Queue an image without reading the file or uploading on the calling thread.
// A valid handle can be Loading or Failed: check image_status for completion.
// Pass mipmaps = false to use a single texture level. Small single-level
// images may share an atlas page; mipmapped images own their textures.
load_image :: proc(path: cstring, mipmaps := true, ui: ^Context = nil) -> Image_Handle {
	state := get_state(ui)
	assert(!state.headless)
	assert(path != nil)
	handle := images_acquire(&state.images, path, mipmaps)
	if entry := image_entry(&state.images, handle); entry != nil && entry.status == .Invalid {
		image_enqueue(&state.images.loader, entry, handle, state.images.allocator)
	}
	return handle
}

// Completed loads become Ready or Failed during frame_begin.
image_status :: proc(handle: Image_Handle, ui: ^Context = nil) -> Image_Status {
	state := get_state(ui)
	entry := image_entry(&state.images, handle)
	if entry == nil {return .Invalid}
	if entry.status == .Ready &&
	   (!gpu_available(&state.renderer) || !gpu_image_ready(&state.renderer, handle)) {return .Loading}
	return entry.status
}

// Release the slot between frames. The released handle stays invalid.
destroy_image :: proc(handle: Image_Handle, ui: ^Context = nil) {
	state := get_state(ui)
	assert(!state.in_frame)
	entry := image_entry(&state.images, handle)
	if entry == nil { return }
	gpu_forget_image(&state.renderer, handle)
	entry^ = {handle = handle}
	image_cancel(&state.images.loader, handle)
}

// Returns zero dimensions until the first successful upload.
image_size :: proc(handle: Image_Handle, ui: ^Context = nil) -> (f32, f32) {
	entry := image_entry(&get_state(ui).images, handle)
	if entry == nil { return 0, 0 }
	return f32(entry.width), f32(entry.height)
}

// Fit proportionally inside the maxima. A minimum takes precedence if the aspect ratio
// makes the bounds incompatible. Without image dimensions, reserve a 100 x 100 box.
image_sizing :: proc(image: Image_Handle, width_max: f32 = 200.0, height_max: f32 = 200.0,
	width_min: f32 = 0.0, height_min: f32 = 0.0, ui: ^Context = nil) -> Sizing {
	assert(0 <= width_min && width_min <= width_max, "Sati: image width cannot be less than zero")
	assert(0 <= height_min && height_min <= height_max, "Sati: image height cannot be less than zero")

	width, height := image_size(image, ui)
	if width <= 0 || height <= 0 {
		return {fixed(100), fixed(100)}
	}
	scale_max := min(f64(width_max) / f64(width), f64(height_max) / f64(height))
	scale_min := max(f64(width_min) / f64(width), f64(height_min) / f64(height))
	scale := max(scale_min, scale_max)
	return {fixed(f32(f64(width) * scale)), fixed(f32(f64(height) * scale))}
}

// Asynchronous decoding and registry synchronization.

// The worker never accesses the image registry or GPU. It owns a job's path
// and decoded surface until it transfers the result under the mutex.
@(private)
Image_Decode_Job :: struct {
	handle: Image_Handle,
	path: [IMAGE_PATH_CAPACITY_BYTES]u8,
}

@(private)
Image_Decode_Result :: struct {
	handle: Image_Handle,
	surface: ^SDL.Surface,
	bytes: u64,
}

@(private)
IMAGE_DECODE_RESULT_COUNT :: 16
@(private)
IMAGE_DECODE_RESULT_BYTES :: 16 * 1024 * 1024
@(private)
IMAGE_UPLOAD_COUNT :: 8
@(private)
IMAGE_UPLOAD_BYTES :: 4 * 1024 * 1024

@(private)
Image_Loader :: struct {
	thread: ^SDL.Thread, // UI thread only
	mutex: sync.Mutex,
	changed: sync.Cond,
	stopping: bool,
	jobs: []Image_Decode_Job,
	head, count: int,
	results: [IMAGE_DECODE_RESULT_COUNT]Image_Decode_Result,
	result_count: int,
	result_bytes: u64,
}

@(private)
image_result_fits :: proc(loader: ^Image_Loader, bytes: u64) -> bool {
	// An oversized result may use the mailbox alone.
	return loader.result_count == 0 ||
		(loader.result_count < len(loader.results) && loader.result_bytes + bytes <= IMAGE_DECODE_RESULT_BYTES)
}

@(private)
image_decode_worker :: proc "c" (data: rawptr) -> c.int {
	context = runtime.default_context()
	loader := cast(^Image_Loader)data
	sync.mutex_lock(&loader.mutex)
	for {
		for !loader.stopping && (loader.count == 0 || loader.result_count == len(loader.results) ||
			loader.result_bytes >= IMAGE_DECODE_RESULT_BYTES) {
			sync.cond_wait(&loader.changed, &loader.mutex)
		}
		if loader.stopping {break}
		job := loader.jobs[loader.head]
		loader.head = (loader.head + 1) % len(loader.jobs)
		loader.count -= 1
		sync.mutex_unlock(&loader.mutex)

		surface := image_decode(cstring(&job.path[0]))
		bytes: u64
		if surface != nil {bytes = u64(surface.pitch) * u64(surface.h)}

		sync.mutex_lock(&loader.mutex)
		for !loader.stopping && !image_result_fits(loader, bytes) {
			sync.cond_wait(&loader.changed, &loader.mutex)
		}
		if loader.stopping {
			if surface != nil {SDL.DestroySurface(surface)}
			break
		}
		loader.results[loader.result_count] = {handle = job.handle, surface = surface, bytes = bytes}
		loader.result_count += 1
		loader.result_bytes += bytes
		sync.cond_signal(&loader.changed)
	}
	sync.mutex_unlock(&loader.mutex)
	return 0
}

@(private)
image_decode :: proc(path: cstring) -> ^SDL.Surface {
	source := SDL_IMG.Load(path)
	if source != nil {
		defer SDL.DestroySurface(source)
		if surface := SDL.ConvertSurface(source, .RGBA32); surface != nil {return surface}
	}
	log_error("Image: failed to decode file", sdl_error(), string(path))
	return nil
}

@(private)
image_enqueue :: proc(loader: ^Image_Loader, entry: ^Image_Resource, handle: Image_Handle, allocator: mem.Allocator) {
	if loader.thread == nil {
		loader.thread = SDL.CreateThread(image_decode_worker, "Sati image decoder", loader)
		if loader.thread == nil {
			log_error("Image: failed to start the decoder", sdl_error(), "the image is not drawn")
			entry.status = .Failed
			return
		}
	}
	sync.mutex_lock(&loader.mutex)
	defer sync.mutex_unlock(&loader.mutex)
	if loader.count == len(loader.jobs) {
		fresh: []Image_Decode_Job
		if !image_grow(&fresh, max(IMAGE_CAPACITY, len(loader.jobs) * 2), allocator) {
			entry.status = .Failed
			log_error("Image: could not grow the decode queue", "out of memory", "the image is not drawn")
			return
		}
		for i in 0 ..< loader.count {fresh[i] = loader.jobs[(loader.head + i) % len(loader.jobs)]}
		delete(loader.jobs, allocator)
		loader.jobs, loader.head = fresh, 0
	}
	tail := (loader.head + loader.count) % len(loader.jobs)
	loader.jobs[tail] = {handle, entry.path}
	loader.count += 1
	entry.status = .Loading
	sync.cond_signal(&loader.changed)
}

@(private)
image_cancel :: proc(loader: ^Image_Loader, handle: Image_Handle) {
	if loader.thread == nil {return}
	sync.mutex_lock(&loader.mutex)
	for i in 0 ..< loader.count {
		if loader.jobs[(loader.head + i) % len(loader.jobs)].handle != handle {continue}
		for j in i ..< loader.count - 1 {
			loader.jobs[(loader.head + j) % len(loader.jobs)] = loader.jobs[(loader.head + j + 1) % len(loader.jobs)]
		}
		loader.count -= 1
		break
	}
	surface: ^SDL.Surface
	for i in 0 ..< loader.result_count {
		if loader.results[i].handle != handle {continue}
		surface = loader.results[i].surface
		loader.result_bytes -= loader.results[i].bytes
		copy(loader.results[i:], loader.results[i+1:loader.result_count])
		loader.result_count -= 1
		loader.results[loader.result_count] = {}
		sync.cond_signal(&loader.changed)
		break
	}
	sync.mutex_unlock(&loader.mutex)
	if surface != nil {SDL.DestroySurface(surface)}
	// If the worker already owns the job, images_sync rejects its result
	// using the full handle, even after the slot has been reassigned.
}

@(private)
image_take_results :: proc(loader: ^Image_Loader, out: []Image_Decode_Result) -> int {
	sync.mutex_lock(&loader.mutex)
	defer sync.mutex_unlock(&loader.mutex)
	count := 0
	bytes: u64
	for i in 0 ..< min(len(out), loader.result_count) {
		result := loader.results[i]
		// Include a conservative one-pixel atlas border in the upload estimate.
		cost: u64
		if result.surface != nil {
			cost = (u64(result.surface.w) + 2) * (u64(result.surface.h) + 2) * IMAGE_BYTES_PER_PIXEL
		}
		if count > 0 && bytes + cost > IMAGE_UPLOAD_BYTES {break}
		out[count] = result
		count += 1
		bytes += cost
		loader.result_bytes -= result.bytes
	}
	if count > 0 {
		copy(loader.results[:], loader.results[count:loader.result_count])
		loader.result_count -= count
		for &result in loader.results[loader.result_count:] {result = {}}
		sync.cond_signal(&loader.changed)
	}
	return count
}

// Consume a bounded batch before layout without waiting for the decoder.
@(private)
images_sync :: proc(images: ^Images, renderer: ^Renderer) {
	if images.loader.thread == nil || !gpu_available(renderer) {return}
	results: [IMAGE_UPLOAD_COUNT]Image_Decode_Result
	count := image_take_results(&images.loader, results[:])
	gpu_store_images(images, renderer, results[:count])

	for &entry in images.entries[:images.entry_count] {
		if entry.status == .Ready && !gpu_image_ready(renderer, entry.handle) {
			// Device rebuild released the texture; reload without blocking layout.
			image_enqueue(&images.loader, &entry, entry.handle, images.allocator)
		}
	}
}

@(private)
images_shutdown :: proc(images: ^Images) {
	loader := &images.loader
	defer delete(images.entries, images.allocator)
	defer delete(loader.jobs, images.allocator)
	if loader.thread == nil {return}
	sync.mutex_lock(&loader.mutex)
	loader.stopping = true
	sync.cond_signal(&loader.changed)
	sync.mutex_unlock(&loader.mutex)
	SDL.WaitThread(loader.thread, nil)
	loader.thread = nil
	for result in loader.results[:loader.result_count] {
		if result.surface != nil {SDL.DestroySurface(result.surface)}
	}
}

// GPU textures, uploads, and drawing.

@(private)
GPU_Image :: struct {
	handle: Image_Handle,
	texture: ^SDL.GPUTexture,
	page: ^Image_Atlas_Page,
	cell: int,
	// Normalized bounds of the original image, excluding the replicated gutter.
	uv: [4]f32,
}

@(private)
IMAGE_BYTES_PER_PIXEL :: 4

@(private)
IMAGE_TEXTURE_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

@(private)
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

@(private)
gpu_image_slot :: proc(renderer: ^Renderer, handle: Image_Handle) -> ^GPU_Image {
	index := image_handle_index(handle)
	if index < 0 || index >= len(renderer.image_pool) {return nil}
	entry := &renderer.image_pool[index]
	return entry.handle == INVALID_IMAGE_HANDLE || entry.handle == handle ? entry : nil
}

@(private)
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

@(private)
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

@(private)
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
        uv_rect = gpu_image_uv(entry, data.uv), clip = clip,
        rounded_clip_index = command.rounded_clip_index,
        overlay_index = command.overlay_index,
        kind = KIND_IMAGE, texture_slot = u32(slot), overlay = command.overlay,
    }, instance_count)
}

@(private)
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

@(private)
gpu_image_ready :: proc(renderer: ^Renderer, handle: Image_Handle) -> bool {
	entry := gpu_image_slot(renderer, handle)
	return entry != nil && entry.texture != nil
}

@(private)
gpu_forget_image :: proc(renderer: ^Renderer, handle: Image_Handle) {
	entry := gpu_image_slot(renderer, handle)
	if entry == nil { return }
	gpu_release_image(renderer, entry^)
	entry^ = {}
}
