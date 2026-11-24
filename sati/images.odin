package sati

import "core:mem"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"

IMAGE_CAPACITY :: 128
IMAGE_PATH_CAPACITY_BYTES :: 256

Image_Handle :: int
INVALID_IMAGE_HANDLE :: 0

Image_Resource :: struct {
	path: [IMAGE_PATH_CAPACITY_BYTES]u8,
	path_size_bytes: int,
	width, height: u32,
	mipmaps: bool,
	failed: bool,
}

Images :: struct {
	entries: [IMAGE_CAPACITY]Image_Resource,
	entry_count: int,
}

Image_Pixels :: struct {
	pixels: [^]u8,
	width, height, row_pitch_bytes: int,
}

Decoded_Image :: struct {
	pixels: Image_Pixels,
	surface: ^SDL.Surface,
}

image_to_rawptr :: proc(handle: Image_Handle) -> rawptr {
	return cast(rawptr) cast(uintptr) handle
}

image_from_rawptr :: proc(value: rawptr) -> Image_Handle {
	return int(cast(uintptr) value)
}

image_entry :: proc(images: ^Images, handle: Image_Handle) -> ^Image_Resource {
	if handle <= 0 || handle > images.entry_count { return nil }
	entry := &images.entries[handle - 1]
	if entry.path_size_bytes == 0 { return nil }
	return entry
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
images_acquire :: proc(images: ^Images, path: cstring, mipmaps: bool) -> Image_Handle {
	source := string(path)
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path_size_bytes > 0 && entry.mipmaps == mipmaps &&
		   string(entry.path[:entry.path_size_bytes]) == source {
			return image_index + 1
		}
	}
	if images.entry_count == IMAGE_CAPACITY || len(source) >= IMAGE_PATH_CAPACITY_BYTES { return INVALID_IMAGE_HANDLE }
	entry := &images.entries[images.entry_count]
	mem.copy(&entry.path[0], raw_data(source), len(source))
	entry.path_size_bytes = len(source)
	entry.mipmaps = mipmaps
	images.entry_count += 1
	return images.entry_count
}

// Coordinates CPU resources with the backend through upload/release functions,
// never by reading or modifying texture records.
image_upload :: proc(images: ^Images, handle: Image_Handle, renderer: ^Renderer) -> bool {
	entry := image_entry(images, handle)
	if entry == nil || entry.failed { return false }
	if gpu_image_ready(renderer, handle) { return true }
	if !gpu_available(renderer) { return false }
	pixels, ok := image_decode(cstring(&entry.path[0]))
	if !ok { entry.failed = true; return false }
	defer SDL.DestroySurface(pixels.surface)
	defer SDL.UnlockSurface(pixels.surface)
	entry.width, entry.height = u32(pixels.pixels.width), u32(pixels.pixels.height)
	return gpu_store_image(renderer, handle, pixels.pixels, entry.mipmaps)
}

images_sync :: proc(images: ^Images, renderer: ^Renderer) {
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path_size_bytes > 0 && !entry.failed { _ = image_upload(images, image_index + 1, renderer) }
	}
}

// Images use one texture level by default. Request mipmaps for smoother downscaling.
load_image :: proc(path: cstring, mipmaps := true, ui: ^Context = nil) -> Image_Handle {
	state := get_state(ui)
	assert(!state.headless)
	assert(path != nil)
	if !gpu_available(&state.renderer) { return INVALID_IMAGE_HANDLE }
	handle := images_acquire(&state.images, path, mipmaps)
	if !image_upload(&state.images, handle, &state.renderer) { return INVALID_IMAGE_HANDLE }
	return handle
}

destroy_image :: proc(handle: Image_Handle, ui: ^Context = nil) {
	state := get_state(ui)
	assert(!state.in_frame)
	entry := image_entry(&state.images, handle)
	if entry == nil { return }
	gpu_forget_image(&state.renderer, handle)
	// Clear the CPU entry so the index no longer resolves and future slot reuse can be added safely.
	entry^ = {}
}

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
