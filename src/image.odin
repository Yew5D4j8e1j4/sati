package sati

import render "renderer"
import "core:c"
import "core:fmt"
import "core:mem"
import "core:math"
import "core:sync"
import "core:strings"
import "base:runtime"
import SDL "../vendor/sdl3"
import SDL_IMG "../vendor/sdl3/image"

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
	if state == nil || state.headless || !SDL.IsMainThread() || path == nil || (cast(^u8)path)^ == 0 {
		log_error("Image: cannot load the image", "a windowed context on the main thread and a nonempty path are required", "")
		return INVALID_IMAGE_HANDLE
	}
	handle := images_acquire(&state.images, path, mipmaps)
	if entry := image_entry(&state.images, handle); entry != nil && entry.status == .Invalid {
		queue_image_decode(&state.images.loader, entry, handle, state.images.allocator)
		request_frame(state.ctx)
	}
	return handle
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
	if entry.cpu_pixels != nil {
		delete(entry.cpu_pixels, images.allocator)
		entry.cpu_pixels = nil
	}
	row_bytes := pixels.width * IMAGE_BYTES_PER_PIXEL
	buf, err := make([]u8, row_bytes * pixels.height, images.allocator)
	if err != nil {return false}
	for y in 0..<pixels.height {
		copy(buf[y * row_bytes : (y + 1) * row_bytes], pixels.pixels[y * pixels.row_pitch_bytes : y * pixels.row_pitch_bytes + row_bytes])
	}
	entry.cpu_pixels = buf
	entry.cpu_pitch = row_bytes
	entry.width = u32(pixels.width)
	entry.height = u32(pixels.height)
	entry.status = .Ready
	return true
}

@(private)
image_resolve_cpu :: proc(data: rawptr, handle: render.Image_Handle) -> (render.Image_Pixels, bool) {
	images := cast(^Images)data
	if images == nil {return {}, false}
	entry := image_entry(images, handle)
	if entry == nil || entry.status != .Ready || len(entry.cpu_pixels) == 0 {return {}, false}
	return {
		pixels          = raw_data(entry.cpu_pixels),
		width           = int(entry.width),
		height          = int(entry.height),
		row_pitch_bytes = entry.cpu_pitch,
		premultiplied   = false,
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
	path: [^]u8,
}

@(private)
Image_Decode_Result :: struct {
	handle: Image_Handle,
	surface: ^SDL.Surface,
}

@(private)
IMAGE_DECODE_THREADS_MAX :: 4

@(private)
Image_Loader :: struct {
	threads: []^SDL.Thread,
	allocator: mem.Allocator,
	mutex: sync.Mutex,
	changed: sync.Cond,
	stopping: bool,
	jobs: []Image_Decode_Job,
	head, count: int,
	results: []Image_Decode_Result,
	result_count: int,
	active: int,
	window_id:              SDL.WindowID,
	wake_event:             u32,
	skip_linear_premultiply: bool,
}

@(private)
image_decode_worker :: proc "c" (data: rawptr) -> c.int {
	context = runtime.default_context()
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
		sync.mutex_unlock(&loader.mutex)

		surface := image_decode(cstring(job.path), !skip_premul)
		SDL.free(job.path)

		sync.mutex_lock(&loader.mutex)
		if loader.stopping {
			loader.active -= 1
			sync.mutex_unlock(&loader.mutex)
			if surface != nil {SDL.DestroySurface(surface)}
			return 0
		}
		wake := loader.result_count == 0 && loader.wake_event != 0
		loader.results[loader.result_count] = {handle = job.handle, surface = surface}
		loader.result_count += 1
		loader.active -= 1
		sync.cond_broadcast(&loader.changed)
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
image_should_premultiply :: proc(source: ^SDL.Surface) -> bool {
	if source == nil {return false}
	details := SDL.GetPixelFormatDetails(source.format)
	return details == nil || details.Amask != 0 ||
		SDL.ISPIXELFORMAT_ALPHA(source.format) ||
		SDL.ISPIXELFORMAT_INDEXED(source.format) ||
		SDL.ISPIXELFORMAT_FOURCC(source.format) ||
		SDL.SurfaceHasColorKey(source)
}

@(private)
image_decode :: proc(path: cstring, linear_premultiply := true) -> ^SDL.Surface {
	stream := SDL.IOFromFile(path, "rb")
	if stream == nil {
		log_error("Image: failed to open file", sdl_error(), string(path))
		return nil
	}
	if SDL_IMG.isSVG(stream) {
		_ = SDL.CloseIO(stream)
		log_error("Image: unsupported format", "SVG images are not supported", string(path))
		return nil
	}
	source := SDL_IMG.Load_IO(stream, true)
	if source != nil {
		defer SDL.DestroySurface(source)
		has_alpha := linear_premultiply && image_should_premultiply(source)
		if surface := SDL.ConvertSurfaceAndColorspace(source, .RGBA32, nil, .SRGB, 0); surface != nil {
			if !has_alpha || image_premultiply(surface) {return surface}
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
	if len(loader.threads) == 0 {
		loader.allocator = allocator
		count := int(SDL.GetNumLogicalCPUCores()) - 1
		if count < 1 {count = 1}
		if count > IMAGE_DECODE_THREADS_MAX {count = IMAGE_DECODE_THREADS_MAX}
		threads, error := make([]^SDL.Thread, count, allocator)
		if error != nil {
			entry.status = .Failed
			log_error("Image: could not allocate the decoder pool", "out of memory", "the image is not drawn")
			return
		}
		created := 0
		for i in 0 ..< count {
			threads[i] = SDL.CreateThread(image_decode_worker, "Sati image decoder", loader)
			if threads[i] == nil {
				log_error("Image: failed to start a decoder", sdl_error(), "using the remaining workers")
			} else {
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
	path := SDL.strdup(entry.path)
	if path == nil {
		entry.status = .Failed
		log_error("Image: could not copy the decoder path", sdl_error(), string(entry.path))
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
		copy(loader.results[i:], loader.results[i+1:loader.result_count])
		loader.result_count -= 1
		loader.results[loader.result_count] = {}
		sync.cond_broadcast(&loader.changed)
		break
	}
	sync.mutex_unlock(&loader.mutex)
	if surface != nil {SDL.DestroySurface(surface)}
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
	for thread in loader.threads {
		if thread != nil {SDL.WaitThread(thread, nil)}
	}
	for i in 0 ..< loader.count {SDL.free(loader.jobs[(loader.head + i) % len(loader.jobs)].path)}
	for result in loader.results[:loader.result_count] {
		if result.surface != nil {SDL.DestroySurface(result.surface)}
	}
}

@(private)
IMAGE_BYTES_PER_PIXEL :: render.IMAGE_BYTES_PER_PIXEL
