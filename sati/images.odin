package sati

import "core:mem"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"

IMAGE_CAPACITY :: 128
IMAGE_PATH_MAX :: 256

Image_Resource :: struct {
	path: [IMAGE_PATH_MAX]u8,
	path_length: int,
	width, height: u32,
	version: u64,
	failed: bool,
}

Images :: struct {
	entries: [IMAGE_CAPACITY]Image_Resource,
	count: int,
}

Image_Pixels :: struct {
	pixels: [^]u8,
	width, height, pitch: int,
}

Decoded_Image :: struct {
	pixels: Image_Pixels,
	surface: ^SDL.Surface,
}

image_resource :: proc(images: ^Images, handle: rawptr) -> ^Image_Resource {
	for i in 0 ..< images.count {
		if rawptr(&images.entries[i]) == handle { return &images.entries[i] }
	}
	return nil
}

image_decode :: proc(path: cstring) -> (Decoded_Image, bool) {
	source := SDL_IMG.Load(path)
	if source == nil {
		log_error("Image: failed to decode file", sdl_error(), string(path))
		return {}, false
	}
	defer SDL.DestroySurface(source)
	surface := SDL.ConvertSurface(source, .RGBA32)
	if surface == nil { return {}, false }
	if !SDL.LockSurface(surface) {
		SDL.DestroySurface(surface)
		return {}, false
	}
	return {
		pixels = {cast([^]u8)surface.pixels, int(surface.w), int(surface.h), int(surface.pitch)},
		surface = surface,
	}, true
}

// Resource identity and CPU metadata survive device loss. Only this layer opens files.
images_acquire :: proc(images: ^Images, path: cstring) -> ^Image_Resource {
	source := string(path)
	for i in 0 ..< images.count {
		entry := &images.entries[i]
		if entry.path_length > 0 && string(entry.path[:entry.path_length]) == source {
			return entry
		}
	}
	if images.count == IMAGE_CAPACITY || len(source) >= IMAGE_PATH_MAX { return nil }
	entry := &images.entries[images.count]
	mem.copy(&entry.path[0], raw_data(source), len(source))
	entry.path_length = len(source)
	entry.version = 1
	images.count += 1
	return entry
}

// Coordinates CPU resources with the backend through upload/release functions,
// never by reading or modifying texture records.
image_upload :: proc(entry: ^Image_Resource, renderer: ^Renderer) -> bool {
	if entry == nil || entry.path_length == 0 || entry.failed { return false }
	if gpu_image_ready(renderer, entry, entry.version) { return true }
	if !gpu_available(renderer) { return false }
	pixels, ok := image_decode(cstring(&entry.path[0]))
	if !ok { entry.failed = true; return false }
	defer SDL.DestroySurface(pixels.surface)
	defer SDL.UnlockSurface(pixels.surface)
	entry.width, entry.height = u32(pixels.pixels.width), u32(pixels.pixels.height)
	return gpu_store_image(renderer, entry, entry.version, pixels.pixels)
}

images_sync :: proc(images: ^Images, renderer: ^Renderer) {
	for i in 0 ..< images.count {
		entry := &images.entries[i]
		if entry.path_length > 0 && !entry.failed { _ = image_upload(entry, renderer) }
	}
}

img :: load_image

load_image :: proc(path: cstring, ui: ^Context = nil) -> rawptr {
	state := get_state(ui)
	assert(!state.headless)
	assert(path != nil)
	if !gpu_available(&state.renderer) { return nil }
	entry := images_acquire(&state.images, path)
	if !image_upload(entry, &state.renderer) { return nil }
	return entry
}

destroy_image :: proc(handle: rawptr, ui: ^Context = nil) {
	state := get_state(ui)
	assert(!state.in_frame)
	entry := image_resource(&state.images, handle)
	if entry == nil { return }
	gpu_forget_image(&state.renderer, handle)
	entry^ = {version = entry.version + 1}
}

image_size :: proc(handle: rawptr, ui: ^Context = nil) -> (f32, f32) {
	entry := image_resource(&get_state(ui).images, handle)
	if entry == nil { return 0, 0 }
	return f32(entry.width), f32(entry.height)
}
