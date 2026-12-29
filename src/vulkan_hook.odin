#+build linux, windows
package sati

import vk "vendor:vulkan"

// Exposes Sati's active Vulkan device handles so applications can run custom compute or
// graphics shaders and composite their output directly into any rich_box({image = handle})
// via register_vulkan_image with zero CPU readback and zero copy.
Vulkan_Context :: struct {
	instance:           vk.Instance,
	physical_device:    vk.PhysicalDevice,
	device:             vk.Device,
	queue:              vk.Queue,
	queue_family_index: u32,
	is_discrete:        bool,
}

// Returns Sati's active Vulkan handles when the Vulkan backend is active; returns ({}, false)
// when running on the CPU backend or in headless mode.
get_vulkan_context :: proc(ctx: ^Context = nil) -> (vk_ctx: Vulkan_Context, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || state.using_cpu_backend || state.vk_surface.vk.shared == nil {return {}, false}
	dev := &state.vk_surface.vk.shared.dev
	if dev.device == nil {return {}, false}
	return Vulkan_Context{
		instance           = dev.instance,
		physical_device    = dev.phys,
		device             = dev.device,
		queue              = dev.queue,
		queue_family_index = dev.queue_family,
		is_discrete        = dev.is_discrete,
	}, true
}

// Registers an app-owned vk.ImageView (in SHADER_READ_ONLY_OPTIMAL layout, R8G8B8A8_UNORM)
// as a Sati Image_Handle for zero-copy compositing in rich_box({image = handle, ...}).
// Sati never destroys the external image or view; call destroy_image(handle) before freeing
// the vk.ImageView on the Vulkan device.
register_vulkan_image :: proc(view: vk.ImageView, width, height: u32, premultiplied := true, ctx: ^Context = nil) -> Image_Handle {
	state := get_context_state(ctx)
	if state == nil || view == 0 || width == 0 || height == 0 {return INVALID_IMAGE_HANDLE}
	handle := images_acquire_external(&state.images, width, height)
	if handle == INVALID_IMAGE_HANDLE {return INVALID_IMAGE_HANDLE}
	entry := image_entry(&state.images, handle)
	if entry == nil {return INVALID_IMAGE_HANDLE}
	entry.vk_image_view = u64(view)
	entry.premultiplied = premultiplied
	entry.revision = 1
	entry.status = .Ready
	request_frame(state.ctx)
	return handle
}

// Replaces the vk.ImageView and/or dimensions bound to an external Vulkan image handle
// (e.g. when resizing a custom 3D viewport or swapping double-buffered render targets).
update_vulkan_image :: proc(handle: Image_Handle, view: vk.ImageView, width, height: u32, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || view == 0 || width == 0 || height == 0 {return false}
	entry := image_entry(&state.images, handle)
	if entry == nil || !entry.external {return false}
	entry.vk_image_view = u64(view)
	entry.width = width
	entry.height = height
	entry.revision += 1
	entry.status = .Ready
	request_frame(state.ctx)
	return true
}
