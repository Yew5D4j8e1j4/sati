#+private
package sati

import "base:runtime"
import "core:c"
import "core:sync"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"

// The worker never accesses the image registry or GPU. It owns a job's path
// and decoded surface until it transfers the result under the mutex.
Image_Decode_Job :: struct {
	handle: Image_Handle,
	path: [IMAGE_PATH_CAPACITY_BYTES]u8,
}

Image_Decode_Result :: struct {
	handle: Image_Handle, // zero means the mailbox is empty
	surface: ^SDL.Surface,
}

Image_Loader :: struct {
	thread: ^SDL.Thread, // UI thread only
	mutex: sync.Mutex,
	changed: sync.Cond,
	stopping: bool,
	jobs: [IMAGE_CAPACITY]Image_Decode_Job,
	head, count: int,
	result: Image_Decode_Result, // one slot bounds decoded data waiting for upload
}

image_decode_worker :: proc "c" (data: rawptr) -> c.int {
	context = runtime.default_context()
	loader := cast(^Image_Loader)data
	sync.mutex_lock(&loader.mutex)
	for {
		for !loader.stopping && (loader.count == 0 || loader.result.handle != INVALID_IMAGE_HANDLE) {
			sync.cond_wait(&loader.changed, &loader.mutex)
		}
		if loader.stopping {break}
		job := loader.jobs[loader.head]
		loader.head = (loader.head + 1) % IMAGE_CAPACITY
		loader.count -= 1
		sync.mutex_unlock(&loader.mutex)

		surface := image_decode(cstring(&job.path[0]))

		sync.mutex_lock(&loader.mutex)
		loader.result = {job.handle, surface}
		sync.cond_signal(&loader.changed)
	}
	sync.mutex_unlock(&loader.mutex)
	return 0
}

image_decode :: proc(path: cstring) -> ^SDL.Surface {
	source := SDL_IMG.Load(path)
	if source != nil {
		defer SDL.DestroySurface(source)
		if surface := SDL.ConvertSurface(source, .RGBA32); surface != nil {return surface}
	}
	log_error("Image: failed to decode file", sdl_error(), string(path))
	return nil
}

image_enqueue :: proc(loader: ^Image_Loader, entry: ^Image_Resource, handle: Image_Handle) {
	if loader.thread == nil {
		loader.thread = SDL.CreateThread(image_decode_worker, "Sati image decoder", loader)
		if loader.thread == nil {
			log_error("Image: failed to start the decoder", sdl_error(), "the image is not drawn")
			entry.status = .Failed
			return
		}
	}
	sync.mutex_lock(&loader.mutex)
	// Each live handle queues at most one job at a time and IDs are not reused.
	assert(loader.count < IMAGE_CAPACITY)
	tail := (loader.head + loader.count) % IMAGE_CAPACITY
	loader.jobs[tail] = {handle, entry.path}
	loader.count += 1
	entry.status = .Loading
	sync.cond_signal(&loader.changed)
	sync.mutex_unlock(&loader.mutex)
}

image_take_result :: proc(loader: ^Image_Loader) -> Image_Decode_Result {
	sync.mutex_lock(&loader.mutex)
	result := loader.result
	if result.handle != INVALID_IMAGE_HANDLE {
		loader.result = {}
		sync.cond_signal(&loader.changed)
	}
	sync.mutex_unlock(&loader.mutex)
	return result
}

// Called on the UI thread before layout. Submit at most one upload per frame;
// the next decode can run while the UI thread copies this result to the GPU.
images_sync :: proc(images: ^Images, renderer: ^Renderer) {
	if images.loader.thread == nil || !gpu_available(renderer) {return}
	result := image_take_result(&images.loader)
	defer if result.surface != nil {SDL.DestroySurface(result.surface)}
	if entry := image_entry(images, result.handle); entry != nil {
		if result.surface != nil && image_upload_surface(renderer, result.handle, result.surface, entry.mipmaps) {
			entry.width, entry.height = u32(result.surface.w), u32(result.surface.h)
			entry.status = .Ready
		} else {
			entry.status = .Failed
		}
	}

	for &entry, i in images.entries[:images.entry_count] {
		if entry.status == .Ready && !gpu_image_ready(renderer, i + 1) {
			// Device rebuild released the texture; reload without blocking layout.
			image_enqueue(&images.loader, &entry, i + 1)
		}
	}
}

image_upload_surface :: proc(renderer: ^Renderer, handle: Image_Handle, surface: ^SDL.Surface, mipmaps: bool) -> bool {
	if !SDL.LockSurface(surface) {return false}
	defer SDL.UnlockSurface(surface)
	pixels := Image_Pixels{cast([^]u8)surface.pixels, int(surface.w), int(surface.h), int(surface.pitch)}
	return gpu_store_image(renderer, handle, pixels, mipmaps)
}

images_shutdown :: proc(images: ^Images) {
	loader := &images.loader
	if loader.thread == nil {return}
	sync.mutex_lock(&loader.mutex)
	loader.stopping = true
	sync.cond_signal(&loader.changed)
	sync.mutex_unlock(&loader.mutex)
	SDL.WaitThread(loader.thread, nil)
	loader.thread = nil
	if loader.result.surface != nil {SDL.DestroySurface(loader.result.surface)}
	loader.result = {}
}
