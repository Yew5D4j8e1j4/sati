package sati

import "base:runtime"
import "core:c"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"
import "core:fmt"

// Initial capacity; the registry, decode queue and GPU lookup grow on demand.
IMAGE_CAPACITY :: 128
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
	path: cstring,
	width, height: u32,
	raster_size: [2]c.int,
	revision: u64,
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
	if needed > max(int) / size_of(T) {return false}
	capacity := max(IMAGE_CAPACITY, len(storage^))
	for capacity < needed {
		if capacity > max(int) / size_of(T) / 2 {
			capacity = needed
			break
		}
		capacity *= 2
	}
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
	if entry.handle != handle || entry.path == nil { return nil }
	return entry
}

// Resource identity and CPU metadata survive device loss. Only this layer opens files.
images_acquire :: proc(images: ^Images, path: cstring, mipmaps: bool, raster_size: [2]c.int, revision: u64) -> Image_Handle {
	source := string(path)
	if len(source) == 0 || len(source) == max(int) {return INVALID_IMAGE_HANDLE}
	free_index := -1
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path == nil && entry.handle <= max(int) - IMAGE_INDEX_STRIDE && free_index < 0 {
			free_index = image_index
		}
		if entry.path != nil && entry.mipmaps == mipmaps && entry.raster_size == raster_size &&
		   entry.revision == revision && string(entry.path) == source {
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
		   !image_grow(&images.entries, images.entry_count + 1, images.allocator) {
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
	entry.raster_size, entry.revision = raster_size, revision
	return entry.handle
}

// Queue an image without reading the file or uploading on the calling thread.
// A valid handle can be Loading or Failed: check get_image_status for completion.
// Pass mipmaps = false to use a single texture level. Small single-level
// images may share an atlas page; mipmapped images own their textures.
load_image :: proc(path: cstring, mipmaps := true, ui: ^Context = nil) -> Image_Handle {
	return image_load(get_context_state(ui), path, mipmaps, {}, 0)
}

SVG_Config :: struct {
	width, height: f32,
	revision: u64,
	mipmaps: bool,
}

load_svg :: proc(path: cstring, config: SVG_Config, ui: ^Context = nil) -> Image_Handle {
	state := get_context_state(ui)
	if state == nil || state.headless {return INVALID_IMAGE_HANDLE}
	density := state.layout.pixel_density
	if !state.in_frame {
		current := SDL.GetWindowPixelDensity(state.platform_window)
		if current > 0 && !math.is_inf(current) {density = current}
	}
	size := [2]f32{config.width, config.height}
	raster: [2]c.int
	for axis in 0 ..< 2 {
		value := f64(size[axis])
		pixels := math.round(value * f64(density))
		if !(value >= 0 && pixels <= f64(max(c.int))) {return INVALID_IMAGE_HANDLE}
		if value > 0 {raster[axis] = c.int(max(pixels, 1))}
	}
	if raster == {} {return INVALID_IMAGE_HANDLE}
	return image_load(state, path, config.mipmaps, raster, config.revision)
}

@(private)
image_load :: proc(state: ^State, path: cstring, mipmaps: bool, raster_size: [2]c.int, revision: u64) -> Image_Handle {
	if state == nil || state.headless || path == nil || (cast(^u8)path)^ == 0 {
		log_error("Image: cannot load the image", "a windowed context and a nonempty path are required", "")
		return INVALID_IMAGE_HANDLE
	}
	handle := images_acquire(&state.images, path, mipmaps, raster_size, revision)
	if entry := image_entry(&state.images, handle); entry != nil && entry.status == .Invalid {
		queue_image_decode(&state.images.loader, entry, handle, state.images.allocator)
		request_frame(state.ui_context)
	}
	return handle
}

// Completed loads become Ready or Failed during begin_frame.
get_image_status :: proc(handle: Image_Handle, ui: ^Context = nil) -> Image_Status {
	state := get_context_state(ui)
	if state == nil {return .Invalid}
	entry := image_entry(&state.images, handle)
	if entry == nil {return .Invalid}
	if entry.status == .Ready &&
	   (!gpu_available(&state.renderer) || !gpu_image_ready(&state.renderer, handle)) {return .Loading}
	return entry.status
}

// Release the slot between frames. The released handle stays invalid.
destroy_image :: proc(handle: Image_Handle, ui: ^Context = nil) {
	state := get_context_state(ui)
	if state == nil || state.in_frame || state.frame_prepared || !state.headless && !SDL.IsMainThread() {
		log_error("Image: cannot release the image", "release images between frames on a live context", "")
		return
	}
	entry := image_entry(&state.images, handle)
	if entry == nil { return }
	gpu_forget_image(&state.renderer, handle)
	mem.free(rawptr(entry.path), state.images.allocator)
	entry^ = {handle = handle}
	image_cancel(&state.images.loader, handle)
	request_frame(ui)
}

// Returns zero dimensions until the first successful upload.
get_image_size :: proc(handle: Image_Handle, ui: ^Context = nil) -> (f32, f32) {
	state := get_context_state(ui)
	if state == nil {return 0, 0}
	return image_dimensions(image_entry(&state.images, handle))
}

@(private)
image_dimensions :: proc(entry: ^Image_Resource) -> (f32, f32) {
	if entry == nil {return 0, 0}
	return f32(entry.width), f32(entry.height)
}

// Fit proportionally inside the maxima. A minimum takes precedence if the aspect ratio
// makes the bounds incompatible. Without image dimensions, reserve a 100 x 100 box.
fit_image_size :: proc(image: Image_Handle, width_max: f32 = 200.0, height_max: f32 = 200.0,
	width_min: f32 = 0.0, height_min: f32 = 0.0, ui: ^Context = nil) -> Sizing {
	state := get_context_state(ui)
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
	path: [^]u8,
	raster_size: [2]c.int,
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
	decoding: bool,
	window_id: SDL.WindowID,
	wake_event: u32,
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
		loader.decoding = true
		sync.mutex_unlock(&loader.mutex)

		surface := image_decode(cstring(job.path), job.raster_size)
		SDL.free(job.path)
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
		loader.decoding = false
		wake := loader.result_count == 0 && loader.wake_event != 0
		loader.results[loader.result_count] = {handle = job.handle, surface = surface, bytes = bytes}
		loader.result_count += 1
		loader.result_bytes += bytes
		sync.cond_signal(&loader.changed)
		if wake {
			event: SDL.Event
			event.user = {type = SDL.EventType(loader.wake_event), windowID = loader.window_id, data1 = &frame_wake_event}
			sync.mutex_unlock(&loader.mutex)
			_ = SDL.PushEvent(&event)
			sync.mutex_lock(&loader.mutex)
		}
	}
	sync.mutex_unlock(&loader.mutex)
	return 0
}

@(private)
image_decode :: proc(path: cstring, raster_size: [2]c.int) -> ^SDL.Surface {
	source: ^SDL.Surface
	if raster_size == {} {
		source = SDL_IMG.Load(path)
	} else if stream := SDL.IOFromFile(path, "rb"); stream != nil {
		source = SDL_IMG.LoadSizedSVG_IO(stream, raster_size.x, raster_size.y)
		_ = SDL.CloseIO(stream)
	}
	if source != nil {
		defer SDL.DestroySurface(source)
		if surface := SDL.ConvertSurfaceAndColorspace(source, .RGBA32, nil, .SRGB, 0); surface != nil {
			if image_premultiply(surface) {return surface}
			SDL.DestroySurface(surface)
		}
	}
	log_error("Image: failed to decode file", sdl_error(), string(path))
	return nil
}

@(private)
image_srgb_table :: proc() -> (linear_rgb: [256]f32) {
	for &value, encoded in linear_rgb {value = srgb_to_linear_f32(f32(encoded) / 255)}
	return
}

@(private)
image_premultiply :: proc(surface: ^SDL.Surface) -> bool {
	if !SDL.LockSurface(surface) {return false}
	defer SDL.UnlockSurface(surface)
	pixels := cast([^]u8)surface.pixels
	linear_rgb := image_srgb_table()
	for y in 0 ..< int(surface.h) {
		row := pixels[y * int(surface.pitch):]
		for x in 0 ..< int(surface.w) {
			pixel := row[x * IMAGE_BYTES_PER_PIXEL:][:IMAGE_BYTES_PER_PIXEL]
			alpha := pixel[3]
			if alpha == 255 {continue}
			if alpha == 0 {
				pixel[0], pixel[1], pixel[2] = 0, 0, 0
				continue
			}
			coverage := f32(alpha) / 255
			for &channel in pixel[:3] {
				channel = u8(math.round(linear_to_srgb_f32(linear_rgb[channel] * coverage) * 255))
			}
		}
	}
	return true
}

@(private)
queue_image_decode :: proc(loader: ^Image_Loader, entry: ^Image_Resource, handle: Image_Handle, allocator: mem.Allocator) {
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
		if !image_grow(&fresh, len(loader.jobs) + 1, allocator) {
			entry.status = .Failed
			log_error("Image: could not grow the decode queue", "out of memory", "the image is not drawn")
			return
		}
		for i in 0 ..< loader.count {fresh[i] = loader.jobs[(loader.head + i) % len(loader.jobs)]}
		delete(loader.jobs, allocator)
		loader.jobs, loader.head = fresh, 0
	}
	path := SDL.strdup(entry.path)
	if path == nil {
		entry.status = .Failed
		log_error("Image: could not copy the decoder path", sdl_error(), string(entry.path))
		return
	}
	tail := (loader.head + loader.count) % len(loader.jobs)
	loader.jobs[tail] = {handle, path, entry.raster_size}
	loader.count += 1
	entry.status = .Loading
	sync.cond_signal(&loader.changed)
}

@(private)
image_cancel :: proc(loader: ^Image_Loader, handle: Image_Handle) {
	if loader.thread == nil {return}
	sync.mutex_lock(&loader.mutex)
	for i in 0 ..< loader.count {
		index := (loader.head + i) % len(loader.jobs)
		if loader.jobs[index].handle != handle {continue}
		SDL.free(loader.jobs[index].path)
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
take_decoded_images :: proc(loader: ^Image_Loader, out: []Image_Decode_Result) -> int {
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
images_sync :: proc(images: ^Images, renderer: ^Renderer) -> bool {
	if images.loader.thread == nil || !gpu_available(renderer) {return false}
	results: [IMAGE_UPLOAD_COUNT]Image_Decode_Result
	count := take_decoded_images(&images.loader, results[:])
	gpu_store_images(images, renderer, results[:count])
	return count != 0
}

@(private)
image_loader_pending :: proc(loader: ^Image_Loader) -> (ready, decoding: bool) {
	if loader.thread == nil {return}
	sync.mutex_lock(&loader.mutex)
	ready = loader.result_count != 0
	decoding = loader.decoding || loader.count != 0
	sync.mutex_unlock(&loader.mutex)
	return
}

@(private)
images_recover :: proc(images: ^Images, renderer: ^Renderer) {
	for &entry in images.entries[:images.entry_count] {
		if entry.status == .Ready && !gpu_image_ready(renderer, entry.handle) {
			// Device rebuild released the texture; reload without blocking layout.
			queue_image_decode(&images.loader, &entry, entry.handle, images.allocator)
		}
	}
}

@(private)
images_shutdown :: proc(images: ^Images) {
	loader := &images.loader
	defer delete(images.entries, images.allocator)
	defer for entry in images.entries[:images.entry_count] {
		if entry.path != nil {mem.free(rawptr(entry.path), images.allocator)}
	}
	defer delete(loader.jobs, images.allocator)
	if loader.thread == nil {return}
	sync.mutex_lock(&loader.mutex)
	loader.stopping = true
	sync.cond_signal(&loader.changed)
	sync.mutex_unlock(&loader.mutex)
	SDL.WaitThread(loader.thread, nil)
	loader.thread = nil
	for i in 0 ..< loader.count {SDL.free(loader.jobs[(loader.head + i) % len(loader.jobs)].path)}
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
	if image.pixels == nil || destination == nil || image.width <= 0 ||
	   image.height <= 0 || image.width > max(int) / IMAGE_BYTES_PER_PIXEL {return false}

	row_size_bytes := image.width * IMAGE_BYTES_PER_PIXEL
	if image.row_pitch_bytes < row_size_bytes { return false }
	for row_index in 0 ..< image.height {
		mem.copy(destination[row_index * row_size_bytes:], image.pixels[row_index * image.row_pitch_bytes:], row_size_bytes)
	}
	return true
}

@(private)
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

@(private)
gpu_generate_image_mipmaps :: proc(command: ^SDL.GPUCommandBuffer, texture: ^SDL.GPUTexture, width, height, levels: u32) {
	w, h := width, height
	for level in 1 ..< levels {
		next_w, next_h := max(w / 2, 1), max(h / 2, 1)
		SDL.BlitGPUTexture(command, {
			source = {texture = texture, mip_level = level - 1, w = w, h = h},
			destination = {texture = texture, mip_level = level, w = next_w, h = next_h},
			load_op = .DONT_CARE,
			filter = .LINEAR,
		})
		w, h = next_w, next_h
	}
}

@(private)
gpu_append_image :: proc(
    renderer: ^Renderer,
    command: ^Paint_Command,
    data: Paint_Image,
    clip: Clip_Rect,
    scale: f32,
) -> bool {
    entry := gpu_image_slot(renderer, data.handle)
    if entry == nil || entry.texture == nil {
        log_error("SDL_GPU: a ready image has no uploaded texture", "frame rejected", "")
        return false
    }
    slot, bound := gpu_sampler_slot(renderer, entry.texture, renderer.gpu.image_sampler)
    if !bound {return false}
    return gpu_append_instance(renderer, {
        bounds = device_pixel_rect(command.bounds, scale),
        radii = quad_radii(command.radii, scale),
        uv_rect = gpu_image_uv(entry, data.uv), clip = clip,
        rounded_clip_index = command.rounded_clip_index,
        overlay_index = command.overlay_index,
        kind = KIND_IMAGE, texture_slot = slot, overlay = command.overlay,
    })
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

@(private)
IMAGE_ATLAS_SIZE :: 512
// Include 36 and 68 so common 32px/64px icons fit with their gutter
// without jumping to a cell close to twice as wide.
@(private)
IMAGE_ATLAS_CLASSES :: [?]int{16, 24, 36, 48, 68, 96, 128}
@(private)
IMAGE_ATLAS_CLASS_COUNT :: len(IMAGE_ATLAS_CLASSES)
@(private)
IMAGE_ATLAS_GUTTER :: 1
@(private)
IMAGE_ATLAS_CELLS_MAX :: (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0]) * (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0])

// Small size classes bound internal waste and let a released tile be reused
// without moving any of the other live images or changing their UVs.
@(private)
Image_Atlas_Page :: struct {
	next: ^Image_Atlas_Page,
	texture: ^SDL.GPUTexture,
	occupied: [IMAGE_ATLAS_CELLS_MAX / 64]u64,
	class, live: int,
}

@(private)
image_cell_count :: proc(side: int) -> int {
	cols := IMAGE_ATLAS_SIZE / side
	return cols * cols
}

@(private)
gpu_image_texture :: proc(renderer: ^Renderer, w, h, levels: u32) -> ^SDL.GPUTexture {
	usage: SDL.GPUTextureUsageFlags = {.SAMPLER}
	if levels > 1 {usage += {.COLOR_TARGET}}

	return SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = IMAGE_TEXTURE_FORMAT, usage = usage,
		width = w, height = h, layer_count_or_depth = 1,
		num_levels = levels, sample_count = ._1,
	})
}

@(private)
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

@(private)
gpu_image_uv :: proc(image: ^GPU_Image, uv: [4]f32) -> [4]f32 {
	if image.page == nil {return uv}
	tile := image.uv
	size := tile.zw - tile.xy
	return {tile.x + uv.x * size.x, tile.y + uv.y * size.y,
		tile.x + uv.z * size.x, tile.y + uv.w * size.y}
}

@(private)
gpu_release_image :: proc(renderer: ^Renderer, image: GPU_Image) {
	if image.texture == nil {return}
	page := image.page
	if page == nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, image.texture)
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
	page.occupied[image.cell / 64] &= ~mask
	page.live -= 1
	if page.live != 0 {return}
	link := &renderer.image_pages[page.class]
	for link^ != nil && link^ != page {link = &link^.next}
	if link^ == nil {
		log_error("Image: atlas page is missing from its size class", "", "")
		return
	}
	link^ = page.next
	SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)
	free(page, renderer.allocator)
}

@(private)
Image_Upload :: struct {
	resource: ^Image_Resource,
	surface: ^SDL.Surface,
	image: GPU_Image,
	x, y, w, h, levels, offset: u32,
}

@(private)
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

@(private)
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

@(private)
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

@(private)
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
			log_error("Image: could not copy decoded pixels", "invalid or inaccessible surface", string(upload.resource.path))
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
		if !SDL.CancelGPUCommandBuffer(command) {
			gpu_mark_device_lost(renderer, "Image: could not cancel upload commands", "the device is rebuilt before the next frame")
		}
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
		log_error("Image: failed to submit the upload batch", sdl_error(), "the batch is not drawn")
		return false
	}
	return true
}
