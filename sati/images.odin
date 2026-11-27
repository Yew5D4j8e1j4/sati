package sati

import "core:mem"

IMAGE_CAPACITY :: 128
IMAGE_PATH_CAPACITY_BYTES :: 256

Image_Handle :: int
INVALID_IMAGE_HANDLE :: 0

Image_Status :: enum {
	Invalid,
	Loading,
	Ready,
	Failed,
}

Image_Resource :: struct {
	path: [IMAGE_PATH_CAPACITY_BYTES]u8,
	path_size_bytes: int,
	width, height: u32,
	mipmaps: bool,
	status: Image_Status,
}

Images :: struct {
	entries: [IMAGE_CAPACITY]Image_Resource,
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

image_entry :: proc(images: ^Images, handle: Image_Handle) -> ^Image_Resource {
	if handle <= 0 || handle > images.entry_count { return nil }
	entry := &images.entries[handle - 1]
	if entry.path_size_bytes == 0 { return nil }
	return entry
}

// Resource identity and CPU metadata survive device loss. Only this layer opens files.
images_acquire :: proc(images: ^Images, path: cstring, mipmaps: bool) -> Image_Handle {
	source := string(path)
	if len(source) == 0 || len(source) >= IMAGE_PATH_CAPACITY_BYTES {return INVALID_IMAGE_HANDLE}
	for image_index in 0 ..< images.entry_count {
		entry := &images.entries[image_index]
		if entry.path_size_bytes > 0 && entry.mipmaps == mipmaps &&
		   string(entry.path[:entry.path_size_bytes]) == source {
			return image_index + 1
		}
	}
	if images.entry_count == IMAGE_CAPACITY { return INVALID_IMAGE_HANDLE }
	entry := &images.entries[images.entry_count]
	mem.copy(&entry.path[0], raw_data(source), len(source))
	entry.path_size_bytes = len(source)
	entry.mipmaps = mipmaps
	images.entry_count += 1
	return images.entry_count
}

// Queue an image without reading the file or uploading on the calling thread.
// A valid handle can be Loading or Failed: check image_status for completion.
// Pass mipmaps = false to use a single texture level.
load_image :: proc(path: cstring, mipmaps := true, ui: ^Context = nil) -> Image_Handle {
	state := get_state(ui)
	assert(!state.headless)
	assert(path != nil)
	handle := images_acquire(&state.images, path, mipmaps)
	if entry := image_entry(&state.images, handle); entry != nil && entry.status == .Invalid {
		image_enqueue(&state.images.loader, entry, handle)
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

destroy_image :: proc(handle: Image_Handle, ui: ^Context = nil) {
	state := get_state(ui)
	assert(!state.in_frame)
	entry := image_entry(&state.images, handle)
	if entry == nil { return }
	gpu_forget_image(&state.renderer, handle)
	// Clear the CPU entry so the index no longer resolves and future slot reuse can be added safely.
	entry^ = {}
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
