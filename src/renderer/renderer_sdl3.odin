package renderer

import "core:mem"
import "../layout"
import "core:fmt"
import "core:os"
import "core:strings"
import SDL "../../vendor/sdl3"
import "core:math"

// Paint and resource types

Bounds :: layout.Bounds

Glyph_Rasterizer :: struct {
	data: rawptr,
	rasterize: proc(data: rawptr, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool),
}

RGBA :: [4]f32

Insets        :: struct {left, top, right, bottom: f32}

Corner_Radius :: struct {top_left, top_right, bottom_right, bottom_left: f32}

Gradient_Kind :: enum {
	None,
	Linear,
}

GRADIENT_STOP_MAX :: 4

Gradient_Color_Stop :: struct {
	color:  RGBA,
	offset: f32,
}

Gradient :: struct {
	kind:          Gradient_Kind,
	stops:         [GRADIENT_STOP_MAX]Gradient_Color_Stop,
	count:         u8,
	angle_degrees: f32,
}

Font :: u16

Glyph_Style :: enum {Bold, Italic}

Glyph_Key :: struct {
	font: Font,
	index: u32,
	pixel_size: u16,
	style:      bit_set[Glyph_Style],
}

Text_Glyph :: struct {
	key: Glyph_Key,
	text_offset: i32,
	source: Bounds,
	bounds: Bounds,
	ink: Maybe(RGBA),
}

Glyph_Bitmap :: struct {
	pixels: []u8,
	width, height: int,
	color: bool,
}

IMAGE_CAPACITY :: 128

IMAGE_INDEX_STRIDE :: 1 << (size_of(int) * 4)

Image_Handle :: int

INVALID_IMAGE_HANDLE :: 0

Image_Pixels :: struct {
	pixels: [^]u8,
	width, height, row_pitch_bytes: int,
}

image_handle_index :: proc(handle: Image_Handle) -> int {
	return handle > 0 ? (handle - 1) % IMAGE_INDEX_STRIDE : -1
}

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

IMAGE_BYTES_PER_PIXEL :: 4

Clip_Rect :: struct {
	left, top, right, bottom: f32,
}

Paint_Color :: struct {
	solid:    RGBA,
	gradient: u32,
}

Paint_Gradient :: struct {
	value:  Gradient,
	bounds: Bounds,
}

Paint_Shadow :: struct {
	color:        Paint_Color,
	offset:       [2]f32,
	blur, spread: f32,
	inset:        bool,
}

Paint_Rect :: struct {
	fill:  Paint_Color,
	inset: f32,
}

Paint_Text :: struct {
	glyphs: []Text_Glyph,
	color: Paint_Color,
}

Paint_Image :: struct {
	handle: Image_Handle,
	uv:     [4]f32,
}

Paint_Border :: struct {
	inset: f32,
	width: Insets,
	color: Paint_Color,
}

Paint_Line :: struct {
	a, b:      [2]f32,
	thickness: f32,
	round_cap: bool,
	color:     Paint_Color,
}

Paint_Polyline :: struct {
	start, count: u32,
	thickness:    f32,
	color:        Paint_Color,
}

Paint_Triangle :: struct {
	p0, p1, p2:    [2]f32,
	stroke_width:  f32,
	corner_radius: f32,
	color:         Paint_Color,
}

Paint_Arc :: struct {
	center:                   [2]f32,
	radius:                   f32,
	start_angle, sweep_angle: f32,
	thickness:                f32,
	color:                    Paint_Color,
}

Paint_Data :: union {
	Paint_Rect,
	Paint_Text,
	Paint_Image,
	Paint_Shadow,
	Paint_Border,
	Paint_Line,
	Paint_Polyline,
	Paint_Triangle,
	Paint_Arc,
}

Render_Command :: struct {
	bounds:        Bounds,
	radii:         Corner_Radius,
	clip:          Clip_Rect,
	overlay:       [4]f32,
	overlay_index: u32,
	data:          Paint_Data,
}

Paint_Overlay_Node :: struct {
	parent:   u32,
	gradient: u32,
	tint:     [4]f32,
}

Paint_Frame :: struct {
	commands:        [dynamic]Render_Command,
	gradients:       [dynamic]Paint_Gradient,
	overlay_nodes:   [dynamic]Paint_Overlay_Node,
	polyline_points: [dynamic][2]f32,
	viewport:        [2]f32,
	pixel_density:   f32,
	clear_color:     RGBA,
}

Render_Result :: enum {
	Presented,
	Skipped_Transient,
	Failed,
}

// SDL GPU rendering

GPU_Frame_Stream :: enum {Instances, Gradients, Overlays, Polylines}

GPU_Upload_Buffer :: struct {
	buffer: ^SDL.GPUBuffer,
	transfer: ^SDL.GPUTransferBuffer,
	capacity_bytes: u32,
}

GPU_Renderer :: struct {
	window             : ^SDL.Window,
	device             : ^SDL.GPUDevice,
	swapchain_format   : SDL.GPUTextureFormat,
	quad_pipeline      : ^SDL.GPUGraphicsPipeline,
	present_pipeline   : ^SDL.GPUGraphicsPipeline,
	present_sampler    : ^SDL.GPUSampler,
	streams            : [GPU_Frame_Stream]GPU_Upload_Buffer,
	image_sampler      : ^SDL.GPUSampler,
	fallback_texture   : ^SDL.GPUTexture,

	offscreen_texture  : ^SDL.GPUTexture,
	offscreen_width_px : u32,
	offscreen_height_px: u32,
	device_lost        : bool,
	surface_suspended  : bool,
	prefer_low_power   : bool,
}

Renderer :: struct {
	allocator: mem.Allocator,
	vulkan_environment: [2]cstring,
	gpu: GPU_Renderer,
	present_mode: SDL.GPUPresentMode,
	acquire_failures: u8,
	atlas: Glyph_Atlas,
	image_pool: []GPU_Image,
	image_pages: [IMAGE_ATLAS_CLASS_COUNT]^Image_Atlas_Page,
	instances: [dynamic]Quad_Instance,
	batches: [dynamic]GPU_Batch,
	gradients: [dynamic]GPU_Gradient,
	polyline_points: [dynamic][2]f32,
	retired_image_tiles: [dynamic]Retired_Image_Tile,
	submitted_frames: u64,
	gpu_recovery_not_before_ms: u64,
	warnings: bit_set[Render_Warning],
}

init_storage :: proc(renderer: ^Renderer, allocator: mem.Allocator) {
	renderer.allocator             = allocator
	renderer.instances.allocator   = allocator
	renderer.batches.allocator     = allocator
	renderer.gradients.allocator   = allocator
	renderer.polyline_points.allocator = allocator
	renderer.retired_image_tiles.allocator = allocator
	renderer.atlas.pages.allocator = allocator
	renderer.atlas.raster_pixels.allocator = allocator
	renderer.atlas.glyphs = make(map[Glyph_Key]Glyph, allocator)
}

Render_Warning :: enum { Device_Lost, Frame_Skipped }

GPU_RECOVERY_RETRY_MS           :: 1000
GPU_STORAGE_BUFFER_BYTES_MAX      :: 128 * 1024 * 1024
GPU_POLYLINE_POINTS_MAX           :: min(GPU_STORAGE_BUFFER_BYTES_MAX / size_of([2]f32), 1 << 24)
GPU_INSTANCE_BUFFER_INITIAL_BYTES :: 256 * 1024
GPU_STORAGE_BUFFER_INITIAL_BYTES  :: 4096

@(private)
gpu_create_selected_device :: proc(renderer: ^Renderer, properties: SDL.PropertiesID) -> ^SDL.GPUDevice {
	names := [2]cstring{"VK_DRIVER_FILES", "VK_LOADER_DRIVERS_SELECT"}
	previous: [2]cstring
	modified: [2]bool
	defer for name, index in names {
		if value := previous[index]; value != nil {
			if modified[index] && os.set_env(string(name), string(value)) != nil {
				log_error("Sati: could not restore Vulkan environment", string(name), "")
			}
			delete(value, renderer.allocator)
		} else if modified[index] && !os.unset_env(string(name)) {
			log_error("Sati: could not restore Vulkan environment", string(name), "")
		}
	}
	for requested, index in renderer.vulkan_environment {
		if requested == nil {continue}
		name := names[index]
		if value_before := SDL.getenv_unsafe(name); value_before != nil {
			saved, err := strings.clone_to_cstring(string(value_before), renderer.allocator)
			if err != nil {return nil}
			previous[index] = saved
		}
		if os.set_env(string(name), string(requested)) != nil {return nil}
		modified[index] = true
	}
	return SDL.CreateGPUDeviceWithProperties(properties)
}

@(private)
gpu_create_device :: proc(renderer: ^Renderer, window: ^SDL.Window) -> bool {
	device_properties := SDL.CreateProperties()
	if device_properties == 0 {
		log_error(
			"SDL_GPU: failed to create device properties",
			sdl_error(),
			"the GPU device cannot be configured",
		)
		return false
	}
	defer SDL.DestroyProperties(device_properties)
	if !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true) ||
	   !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, ODIN_DEBUG) ||
	   !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN, renderer.gpu.prefer_low_power) {
		log_error("SDL_GPU: failed to set device properties", sdl_error(), "")
		return false
	}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		// Sati doesn't use these optional Vulkan features, which some mobile GPUs lack.
		if !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false) ||
		   !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_FEATURE_DEPTH_CLAMPING_BOOLEAN, false) ||
		   !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_FEATURE_INDIRECT_DRAW_FIRST_INSTANCE_BOOLEAN, false) ||
		   !SDL.SetBooleanProperty(device_properties, SDL.PROP_GPU_DEVICE_CREATE_FEATURE_ANISOTROPY_BOOLEAN, false) {
			log_error("SDL_GPU: failed to configure Android device features", sdl_error(), "")
			return false
		}
	}
	renderer.gpu.device = gpu_create_selected_device(renderer, device_properties)
	if renderer.gpu.device == nil {
		log_error(
			"SDL_GPU: failed to create the GPU device",
			sdl_error(),
			"a driver was chosen but the device failed; SDL_GPU_DRIVER=vulkan may change it",
		)
		return false
	}

	if !SDL.ClaimWindowForGPUDevice(renderer.gpu.device, window) {
		hint := ""
		if .TRANSPARENT in SDL.GetWindowFlags(window) {
			hint = "transparent GPU windows require Sati's bundled SDL and Vulkan with premultiplied swapchain alpha"
		}
		log_error("SDL_GPU: failed to claim the window for the device", sdl_error(), hint)
		SDL.DestroyGPUDevice(renderer.gpu.device)
		renderer.gpu.device = nil
		return false
	}
	if renderer.present_mode != .VSYNC &&
	   !SDL.SetGPUSwapchainParameters(renderer.gpu.device, window, .SDR, renderer.present_mode) {
		log_warning("Sati: could not restore presentation mode", sdl_error(), "using VSYNC")
		renderer.present_mode = .VSYNC
	}
	return true
}

gpu_present_mode_set :: proc(renderer: ^Renderer, mode: SDL.GPUPresentMode) -> bool {
	if !gpu_available(renderer) {return false}
	if renderer.present_mode == mode {return true}
	if !SDL.SetGPUSwapchainParameters(renderer.gpu.device, renderer.gpu.window, .SDR, mode) {
		log_warning("Sati: could not set presentation mode", sdl_error(), "keeping the current mode")
		return false
	}
	next_format := SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, renderer.gpu.window)
	if next_format != renderer.gpu.swapchain_format {
		prev_format := renderer.gpu.swapchain_format
		renderer.gpu.swapchain_format = next_format
		if !gpu_create_present_pipeline(renderer) {
			renderer.gpu.swapchain_format = prev_format
			if !SDL.SetGPUSwapchainParameters(renderer.gpu.device, renderer.gpu.window, .SDR, renderer.present_mode) {
				gpu_mark_device_lost(renderer, "SDL_GPU: failed to restore swapchain parameters", "the device is rebuilt before the next frame")
			}
			return false
		}
	}
	renderer.present_mode = mode
	return true
}

gpu_init :: proc(renderer: ^Renderer, window: ^SDL.Window, prefer_low_power := true) -> bool {
	if size_of(GPU_Gradient) != 96 ||
	   size_of(GPU_Overlay) != 32 || offset_of(GPU_Overlay, tint) != 16 ||
	   size_of([2]f32) != 8 ||
	   size_of(Quad_Instance) != QUAD_INSTANCE_BYTES ||
	   size_of(SDL.FRect) != QUAD_VECTOR_BYTES || size_of(SDL.FColor) != QUAD_VECTOR_BYTES ||
	   size_of(Clip_Rect) != QUAD_VECTOR_BYTES || offset_of(Quad_Instance, uv_rect) != 64 ||
	   offset_of(Quad_Instance, clip) != 80 || offset_of(Quad_Instance, kind) != 96 ||
	   offset_of(Quad_Instance, texture_slot) != 100 || offset_of(Quad_Instance, overlay) != 104 ||
	   offset_of(Quad_Instance, effect) != 120 || offset_of(Quad_Instance, gradient_index) != 136 ||
	   offset_of(Quad_Instance, overlay_index) != 140 {
		log_error("SDL_GPU: incompatible buffer layout", "the CPU structs do not match the shader buffers", "")
		return false
	}
	if window == nil {
		log_error("SDL_GPU: failed to initialize", "a window is required", "")
		return false
	}
	renderer.gpu.window = window
	renderer.gpu.prefer_low_power = prefer_low_power

	if !gpu_create_device(renderer, window) {
		return false
	}

	renderer.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, window)
	renderer.gpu.device_lost = false

	if !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) ||
	   !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {
		gpu_release_device(renderer, true)
		return false
	}

	return true
}

@(private)
gpu_recover_device :: proc(renderer: ^Renderer) -> bool {
	gpu_release_device(renderer, false)

	renderer.gpu.device_lost = true

	if !gpu_create_device(renderer, renderer.gpu.window) {
		return false
	}
	renderer.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, renderer.gpu.window)
	if !gpu_create_quad_pipeline(renderer) || !gpu_create_present_pipeline(renderer) ||
	   !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {
		gpu_release_device(renderer, false)
		renderer.gpu.device_lost = true
		return false
	}

	for &page in renderer.atlas.pages {
		page.dirty = page.used_height_px > 0
	}

	renderer.gpu.device_lost = false
	renderer.acquire_failures = 0
	renderer.warnings -= {.Device_Lost}
	return true
}

@(private)
gpu_release_device :: proc(renderer: ^Renderer, wait_for_idle: bool) {
	if renderer.gpu.device == nil {
		return
	}

	if wait_for_idle {
		if !SDL.WaitForGPUIdle(renderer.gpu.device) {
			log_warning(
				"SDL_GPU: the device did not go idle before shutdown",
				sdl_error(),
				"resources are released anyway; the driver may report in-flight use",
			)
		}
	}

	for stream in renderer.gpu.streams {
		if stream.buffer != nil {SDL.ReleaseGPUBuffer(renderer.gpu.device, stream.buffer)}
		if stream.transfer != nil {SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, stream.transfer)}
	}
	for &page in renderer.atlas.pages {
		if page.texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)
			page.texture = nil
		}
	}
	if renderer.atlas.sampler != nil {
		SDL.ReleaseGPUSampler(renderer.gpu.device, renderer.atlas.sampler)
	}
	if renderer.atlas.transfer_buffer != nil {
		SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, renderer.atlas.transfer_buffer)
	}
	for &image in renderer.image_pool {
		gpu_release_image(renderer, image, immediate = true)
		image = {}
	}
	gpu_flush_retired_image_tiles(renderer)
	if renderer.gpu.image_sampler != nil {
		SDL.ReleaseGPUSampler(renderer.gpu.device, renderer.gpu.image_sampler)
	}
	if renderer.gpu.fallback_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.fallback_texture)
	}
	if renderer.gpu.present_sampler != nil {
		SDL.ReleaseGPUSampler(renderer.gpu.device, renderer.gpu.present_sampler)
	}
	if renderer.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
	}
	if renderer.gpu.quad_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(renderer.gpu.device, renderer.gpu.quad_pipeline)
	}
	if renderer.gpu.present_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(renderer.gpu.device, renderer.gpu.present_pipeline)
	}
	if renderer.gpu.window != nil && !renderer.gpu.surface_suspended {
		SDL.ReleaseWindowFromGPUDevice(renderer.gpu.device, renderer.gpu.window)
	}
	SDL.DestroyGPUDevice(renderer.gpu.device)

	window := renderer.gpu.window
	prefer_low_power := renderer.gpu.prefer_low_power
	renderer.gpu = {}
	renderer.gpu.window = window
	renderer.gpu.prefer_low_power = prefer_low_power

	renderer.atlas.sampler = nil
	renderer.atlas.transfer_buffer = nil
	renderer.atlas.transfer_bytes = 0
}

gpu_shutdown :: proc(renderer: ^Renderer) {
	gpu_release_device(renderer, true)
	for &value in renderer.vulkan_environment {
		if value != nil {delete(value, renderer.allocator)}
		value = nil
	}
	for page in renderer.atlas.pages {
		delete(page.pixels, renderer.allocator)
	}
	delete(renderer.atlas.pages)
	delete(renderer.atlas.raster_pixels)
	delete(renderer.atlas.glyphs)
	delete(renderer.instances)
	delete(renderer.batches)
	delete(renderer.gradients)
	delete(renderer.polyline_points)
	delete(renderer.retired_image_tiles)
	renderer.gpu = {}
	renderer.atlas = {}
	delete(renderer.image_pool, renderer.allocator)
	renderer.image_pool = nil
}

@(private)
GPU_ACQUIRE_FAILURE_LIMIT :: 3

@(private)
gpu_mark_device_lost :: proc(renderer: ^Renderer, operation: string, help: string) {
	renderer.gpu.device_lost = true
	cause := sdl_error()
	if .Device_Lost in renderer.warnings {
		return
	}
	renderer.warnings += {.Device_Lost}
	log_error(operation, cause, help)
}

@(private)
gpu_note_device_failure :: proc(renderer: ^Renderer, operation: string) {
	renderer.acquire_failures += 1
	if renderer.acquire_failures < GPU_ACQUIRE_FAILURE_LIMIT {
		return
	}
	renderer.acquire_failures = 0
	gpu_mark_device_lost(renderer, operation, "the device is rebuilt before the next frame")
}

gpu_available :: proc(renderer: ^Renderer) -> bool {
	return renderer.gpu.device != nil && !renderer.gpu.device_lost
}

ensure_gpu_device :: proc(renderer: ^Renderer) -> bool {
	if !renderer.gpu.device_lost { return renderer.gpu.device != nil }
	if SDL.GetTicks() < renderer.gpu_recovery_not_before_ms { return false }
	if !gpu_recover_device(renderer) {
		renderer.gpu_recovery_not_before_ms = SDL.GetTicks() + GPU_RECOVERY_RETRY_MS
		return false
	}
	return true
}

gpu_suspend_surface :: proc(renderer: ^Renderer) {
	if renderer == nil || renderer.gpu.device == nil || renderer.gpu.window == nil || renderer.gpu.surface_suspended {
		return
	}
	_ = SDL.WaitForGPUIdle(renderer.gpu.device)
	SDL.ReleaseWindowFromGPUDevice(renderer.gpu.device, renderer.gpu.window)
	renderer.gpu.surface_suspended = true
}

gpu_resume_surface :: proc(renderer: ^Renderer) -> bool {
	if renderer == nil || renderer.gpu.window == nil {return false}
	if renderer.gpu.device == nil || renderer.gpu.device_lost {
		return gpu_recover_device(renderer)
	}
	if !renderer.gpu.surface_suspended {return true}
	if !SDL.ClaimWindowForGPUDevice(renderer.gpu.device, renderer.gpu.window) {
		renderer.gpu.surface_suspended = false
		return gpu_recover_device(renderer)
	}
	renderer.gpu.surface_suspended = false
	if renderer.present_mode != .VSYNC &&
	   !SDL.SetGPUSwapchainParameters(renderer.gpu.device, renderer.gpu.window, .SDR, renderer.present_mode) {
		log_warning("Sati: could not restore presentation mode", sdl_error(), "using VSYNC")
		renderer.present_mode = .VSYNC
	}
	next_format := SDL.GetGPUSwapchainTextureFormat(renderer.gpu.device, renderer.gpu.window)
	if next_format != renderer.gpu.swapchain_format {
		renderer.gpu.swapchain_format = next_format
		if !gpu_create_present_pipeline(renderer) {
			return gpu_recover_device(renderer)
		}
	}
	return true
}

gpu_trim_memory :: proc(renderer: ^Renderer) {
	if renderer != nil {
		if renderer.gpu.device != nil && !renderer.gpu.device_lost {
			_ = SDL.WaitForGPUIdle(renderer.gpu.device)
			if renderer.gpu.offscreen_texture != nil {
				SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
				renderer.gpu.offscreen_texture = nil
				renderer.gpu.offscreen_width_px = 0
				renderer.gpu.offscreen_height_px = 0
			}
		}
		delete(renderer.atlas.raster_pixels)
		renderer.atlas.raster_pixels = {}
		renderer.atlas.raster_pixels.allocator = renderer.allocator
	}
}

PRESENT_VERTEX_COUNT :: 3

gpu_render :: proc(
	renderer: ^Renderer,
	paint_frame: ^Paint_Frame,
	rasterizer: Glyph_Rasterizer,
	reveal_window := false,
) -> Render_Result {
	scale := paint_frame.pixel_density
	clear_color := SDL.FColor(paint_frame.clear_color)
	if !gpu_available(renderer) || !(scale > 0) || math.is_inf(scale) {
		log_error("SDL_GPU: cannot render", "a ready device and a positive finite display scale are required", "")
		return .Failed
	}
	width, height: i32
	if !SDL.GetWindowSizeInPixels(renderer.gpu.window, &width, &height) {
		log_error("SDL_GPU: could not read the drawable size", sdl_error(), "")
		return .Failed
	}
	if width <= 0 || height <= 0 || .MINIMIZED in SDL.GetWindowFlags(renderer.gpu.window) {return .Skipped_Transient}
	renderer.atlas.frame_index += 1
	defer atlas_release_spill(renderer)
	defer clear(&renderer.batches)
	if !gpu_ensure_offscreen(renderer, u32(width), u32(height)) {return .Failed}
	viewport := Clip_Rect{right = f32(width), bottom = f32(height)}
	if !gpu_collect_instances(renderer, paint_frame, viewport, scale, rasterizer) {return .Failed}

	command_buffer := SDL.AcquireGPUCommandBuffer(renderer.gpu.device)
	if command_buffer == nil {
		gpu_note_device_failure(renderer, "SDL_GPU: repeated command buffer acquisition failures")
		if !renderer.gpu.device_lost {
			log_warning("SDL_GPU: failed to acquire a command buffer", sdl_error(), "the frame is skipped and acquisition is retried")
		}
		return .Failed
	}
	submitted := false
	defer if !submitted && !SDL.CancelGPUCommandBuffer(command_buffer) {
		gpu_mark_device_lost(renderer, "SDL_GPU: failed to cancel a command buffer", "the device is rebuilt before the next frame")
	}

	if !upload_frame_buffers(renderer, command_buffer, paint_frame.overlay_nodes[:]) {return .Failed}
	if len(renderer.instances) > 0 {
		viewport_size_px := [2]f32{f32(width), f32(height)}
		SDL.PushGPUVertexUniformData(command_buffer, GPU_VIEWPORT_UNIFORM_SLOT,
			&viewport_size_px, u32(size_of(viewport_size_px)))
	}
	if !gpu_draw_scene(renderer, command_buffer, clear_color) {return .Failed}

	if reveal_window && .HIDDEN in SDL.GetWindowFlags(renderer.gpu.window) && !SDL.ShowWindow(renderer.gpu.window) {
		log_error("SDL: failed to show the first frame", sdl_error(), "check the window and video driver")
		return .Failed
	}

	swapchain_texture: ^SDL.GPUTexture
	if !SDL.WaitAndAcquireGPUSwapchainTexture(command_buffer, renderer.gpu.window, &swapchain_texture, nil, nil) {
		if .MINIMIZED in SDL.GetWindowFlags(renderer.gpu.window) {
			return .Skipped_Transient
		}
		gpu_note_device_failure(renderer, "SDL_GPU: failed to acquire the swapchain texture")
		if !renderer.gpu.device_lost {
			log_warning("SDL_GPU: failed to acquire the swapchain texture", sdl_error(), "the frame is skipped and acquisition is retried")
		}
		return .Failed
	}
	if swapchain_texture == nil {
		renderer.acquire_failures = 0
		return .Skipped_Transient
	}

	presented := gpu_present_scene(renderer, command_buffer, swapchain_texture)
	submitted = true
	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		gpu_mark_device_lost(renderer,
			"SDL_GPU: failed to submit the command buffer",
			"the device is in an error state; it is rebuilt before the next frame",
		)
		return .Failed
	}
	renderer.submitted_frames += 1
	gpu_reclaim_image_tiles(renderer)
	if presented {
		renderer.acquire_failures = 0
	}
	for &page in renderer.atlas.pages {page.dirty = false}
	return presented ? .Presented : .Failed
}

@(private)
upload_frame_buffers :: proc(renderer: ^Renderer, command_buffer: ^SDL.GPUCommandBuffer,
	overlays: []Paint_Overlay_Node) -> bool {
	if len(renderer.instances) == 0 && !atlas_has_pending_upload(renderer) {
		return true
	}
	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	if copy_pass == nil {
		log_error("SDL_GPU: failed to begin the upload pass", sdl_error(), "")
		gpu_note_device_failure(renderer, "SDL_GPU: repeated upload copy pass failures")
		return false
	}
	defer SDL.EndGPUCopyPass(copy_pass)
	if !atlas_upload(renderer, copy_pass) {return false}
	if len(renderer.instances) == 0 {return true}
	return gpu_upload_stream(renderer, copy_pass, .Instances, renderer.instances[:]) &&
	       gpu_upload_stream(renderer, copy_pass, .Gradients, renderer.gradients[:]) &&
	       gpu_upload_stream(renderer, copy_pass, .Overlays, overlays) &&
	       gpu_upload_stream(renderer, copy_pass, .Polylines, renderer.polyline_points[:])
}

@(private)
gpu_draw_scene :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	clear_color: SDL.FColor,
) -> bool {
	color_target := SDL.GPUColorTargetInfo{
		texture     = renderer.gpu.offscreen_texture,
		clear_color = clear_color,
		load_op     = .CLEAR,
		store_op    = .STORE,

		cycle       = false,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	if render_pass == nil {
		log_error("SDL_GPU: failed to begin the scene render pass", sdl_error(), "")
		gpu_note_device_failure(renderer, "SDL_GPU: repeated scene render pass failures")
		return false
	}

	if len(renderer.instances) > 0 {
		SDL.BindGPUGraphicsPipeline(render_pass, renderer.gpu.quad_pipeline)
		paint_buffers := [3]^SDL.GPUBuffer{
			renderer.gpu.streams[.Gradients].buffer,
			renderer.gpu.streams[.Overlays].buffer,
			renderer.gpu.streams[.Polylines].buffer,
		}
		SDL.BindGPUFragmentStorageBuffers(render_pass, 0, &paint_buffers[0], len(paint_buffers))
		for &batch in renderer.batches {
			if batch.instance_count == 0 {continue}
			gpu_draw_batch(renderer, render_pass, &batch)
		}
	}
	SDL.EndGPURenderPass(render_pass)
	return true
}

@(private)
gpu_present_scene :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
) -> bool {
	color_target := SDL.GPUColorTargetInfo{
		texture     = swapchain_texture,
		load_op     = .DONT_CARE,
		store_op    = .STORE,
		cycle       = true,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	if render_pass == nil {
		log_error("SDL_GPU: failed to begin the presentation pass", sdl_error(), "")
		gpu_note_device_failure(renderer, "SDL_GPU: repeated presentation render pass failures")
		return false
	}

	SDL.BindGPUGraphicsPipeline(render_pass, renderer.gpu.present_pipeline)
	binding := SDL.GPUTextureSamplerBinding{
		texture = renderer.gpu.offscreen_texture,
		sampler = renderer.gpu.present_sampler,
	}
	SDL.BindGPUFragmentSamplers(render_pass, 0, &binding, 1)
	SDL.DrawGPUPrimitives(render_pass, PRESENT_VERTEX_COUNT, 1, 0, 0)
	SDL.EndGPURenderPass(render_pass)
	return true
}

@(private)
gpu_ensure_offscreen :: proc(renderer: ^Renderer, width_px, height_px: u32) -> bool {
	if renderer.gpu.offscreen_texture != nil && renderer.gpu.offscreen_width_px == width_px &&
	   renderer.gpu.offscreen_height_px == height_px {
		return true
	}

	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = SCENE_COLOR_FORMAT,
		usage                = {.COLOR_TARGET, .SAMPLER},
		width                = width_px,
		height               = height_px,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to allocate a %dx%d scene texture", width_px, height_px),
			sdl_error(),
			"R8G8B8A8_UNORM_SRGB as a render target and sampler is core Vulkan support",
		)
		gpu_note_device_failure(renderer, "SDL_GPU: repeated scene texture allocation failures")
		return false
	}
	if renderer.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
	}
	renderer.gpu.offscreen_texture = texture
	renderer.gpu.offscreen_width_px = width_px
	renderer.gpu.offscreen_height_px = height_px
	return true
}

@(private)
gpu_draw_batch :: proc(renderer: ^Renderer, render_pass: ^SDL.GPURenderPass, batch: ^GPU_Batch) {
	vertex_binding := SDL.GPUBufferBinding{
		buffer = renderer.gpu.streams[.Instances].buffer,
		offset = batch.instance_start_index * QUAD_INSTANCE_BYTES,
	}
	SDL.BindGPUVertexBuffers(render_pass, GPU_INSTANCE_BUFFER_SLOT, &vertex_binding, 1)

	sampler_bindings: [SAMPLER_SLOT_CAPACITY]SDL.GPUTextureSamplerBinding
	for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
		sampler_bindings[slot] = {
			texture = renderer.gpu.fallback_texture,
			sampler = renderer.atlas.sampler,
		}
	}
	for slot in 0 ..< batch.texture_count {
		sampler_bindings[slot] = {
			texture = batch.textures[slot],
			sampler = batch.samplers[slot],
		}
	}
	SDL.BindGPUFragmentSamplers(
		render_pass, GPU_TEXTURE_SAMPLER_SLOT, &sampler_bindings[0], SAMPLER_SLOT_CAPACITY,
	)
	SDL.DrawGPUPrimitives(render_pass, QUAD_VERTEX_COUNT, batch.instance_count, 0, 0)
}

GPU_INSTANCE_BUFFER_SLOT    :: 0
GPU_VIEWPORT_UNIFORM_SLOT   :: 0

GPU_TEXTURE_SAMPLER_SLOT    :: 0


SCENE_COLOR_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

QUAD_VERTEX_SPIRV      :: #load("shaders/quad.vert.spv")
QUAD_FRAGMENT_SPIRV    :: #load("shaders/quad.frag.spv")
PRESENT_VERTEX_SPIRV   :: #load("shaders/present.vert.spv")
PRESENT_FRAGMENT_SPIRV :: #load("shaders/present.frag.spv")

@(private)
gpu_create_quad_pipeline :: proc(renderer: ^Renderer) -> bool {
	vertex_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size           = uint(len(QUAD_VERTEX_SPIRV)),
		code                = raw_data(QUAD_VERTEX_SPIRV),
		entrypoint          = "main",
		format              = {.SPIRV},
		stage               = .VERTEX,
		num_uniform_buffers = 1,
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the vertex shader",
			sdl_error(),
			"shaders/quad.vert.spv is stale or not SPIR-V; run nu shaders.nu",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size    = uint(len(QUAD_FRAGMENT_SPIRV)),
		code         = raw_data(QUAD_FRAGMENT_SPIRV),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = SAMPLER_SLOT_CAPACITY,
		num_storage_buffers = 3,
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the fragment shader",
			sdl_error(),
			"shaders/quad.frag.spv is stale or not SPIR-V; run nu shaders.nu",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, fragment_shader)

	instance_buffer_description := SDL.GPUVertexBufferDescription{
		slot               = GPU_INSTANCE_BUFFER_SLOT,
		pitch              = u32(size_of(Quad_Instance)),
		input_rate         = .INSTANCE,
		instance_step_rate = 0,
	}
	vertex_attributes := [12]SDL.GPUVertexAttribute{
		gpu_instance_attribute(0, .FLOAT4, offset_of(Quad_Instance, bounds)),
		gpu_instance_attribute(1, .FLOAT4, offset_of(Quad_Instance, radii)),
		gpu_instance_attribute(2, .FLOAT4, offset_of(Quad_Instance, color0)),
		gpu_instance_attribute(3, .FLOAT4, offset_of(Quad_Instance, border_width)),
		gpu_instance_attribute(4, .FLOAT4, offset_of(Quad_Instance, uv_rect)),
		gpu_instance_attribute(5, .FLOAT4, offset_of(Quad_Instance, clip)),
		gpu_instance_attribute(6, .UINT, offset_of(Quad_Instance, kind)),
		gpu_instance_attribute(7, .UINT, offset_of(Quad_Instance, texture_slot)),
		gpu_instance_attribute(8, .FLOAT4, offset_of(Quad_Instance, overlay)),
		gpu_instance_attribute(9, .FLOAT4, offset_of(Quad_Instance, effect)),
		gpu_instance_attribute(10, .UINT, offset_of(Quad_Instance, gradient_index)),
		gpu_instance_attribute(11, .UINT, offset_of(Quad_Instance, overlay_index)),
	}

	blend_state := SDL.GPUColorTargetBlendState{
		src_color_blendfactor = .ONE,
		dst_color_blendfactor = .ONE_MINUS_SRC_ALPHA,
		color_blend_op        = .ADD,
		src_alpha_blendfactor = .ONE,
		dst_alpha_blendfactor = .ONE_MINUS_SRC_ALPHA,
		alpha_blend_op        = .ADD,
		enable_blend          = true,
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = SCENE_COLOR_FORMAT,
		blend_state = blend_state,
	}

	renderer.gpu.quad_pipeline = SDL.CreateGPUGraphicsPipeline(renderer.gpu.device, {
		vertex_shader   = vertex_shader,
		fragment_shader = fragment_shader,
		vertex_input_state = {
			vertex_buffer_descriptions = &instance_buffer_description,
			num_vertex_buffers         = 1,
			vertex_attributes          = &vertex_attributes[0],
			num_vertex_attributes      = u32(len(vertex_attributes)),
		},

		primitive_type = .TRIANGLESTRIP,
		rasterizer_state = {
			fill_mode         = .FILL,
			cull_mode         = .NONE,
			front_face        = .CLOCKWISE,
			enable_depth_clip = true,
		},
		multisample_state = {sample_count = ._1},
		target_info = {
			color_target_descriptions = &color_target,
			num_color_targets         = 1,
		},
	})
	if renderer.gpu.quad_pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the graphics pipeline",
			sdl_error(),
			"the instance attributes or resource counts disagree with shaders/quad.*",
		)
		return false
	}
	return true
}

@(private)
gpu_create_present_pipeline :: proc(renderer: ^Renderer) -> bool {
	vertex_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size  = uint(len(PRESENT_VERTEX_SPIRV)),
		code       = raw_data(PRESENT_VERTEX_SPIRV),
		entrypoint = "main",
		format     = {.SPIRV},
		stage      = .VERTEX,
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present vertex shader",
			sdl_error(),
			"shaders/present.vert.spv is stale or not SPIR-V; run nu shaders.nu",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(renderer.gpu.device, {
		code_size    = uint(len(PRESENT_FRAGMENT_SPIRV)),
		code         = raw_data(PRESENT_FRAGMENT_SPIRV),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = 1,
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present fragment shader",
			sdl_error(),
			"shaders/present.frag.spv is stale or not SPIR-V; run nu shaders.nu",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, fragment_shader)

	if renderer.gpu.present_sampler == nil {
		renderer.gpu.present_sampler = SDL.CreateGPUSampler(renderer.gpu.device, {
			min_filter     = .NEAREST,
			mag_filter     = .NEAREST,
			mipmap_mode    = .NEAREST,
			address_mode_u = .CLAMP_TO_EDGE,
			address_mode_v = .CLAMP_TO_EDGE,
			address_mode_w = .CLAMP_TO_EDGE,
			max_anisotropy = 1,
			min_lod        = 0,
			max_lod        = 0,
		})
		if renderer.gpu.present_sampler == nil {
			log_error(
				"SDL_GPU: failed to create the present sampler",
				sdl_error(),
				"the scene texture and the swapchain are the same size, so NEAREST is exact",
			)
			return false
		}
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = renderer.gpu.swapchain_format,
		blend_state = {},
	}

	pipeline := SDL.CreateGPUGraphicsPipeline(renderer.gpu.device, {
		vertex_shader   = vertex_shader,
		fragment_shader = fragment_shader,
		primitive_type  = .TRIANGLELIST,
		rasterizer_state = {
			fill_mode         = .FILL,
			cull_mode         = .NONE,
			front_face        = .CLOCKWISE,
			enable_depth_clip = true,
		},
		multisample_state = {sample_count = ._1},
		target_info = {
			color_target_descriptions = &color_target,
			num_color_targets         = 1,
		},
	})
	if pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the present pipeline",
			sdl_error(),
			"the swapchain format may not be renderable with this sampler count",
		)
		return false
	}
	if renderer.gpu.present_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(renderer.gpu.device, renderer.gpu.present_pipeline)
	}
	renderer.gpu.present_pipeline = pipeline
	return true
}

@(private)
gpu_instance_attribute :: proc(
	location: u32,
	format: SDL.GPUVertexElementFormat,
	offset_bytes: uintptr,
) -> SDL.GPUVertexAttribute {
	return {
		location    = location,
		buffer_slot = GPU_INSTANCE_BUFFER_SLOT,
		format      = format,
		offset      = u32(offset_bytes),
	}
}

@(private)
gpu_upload_stream :: proc(renderer: ^Renderer, copy_pass: ^SDL.GPUCopyPass, kind: GPU_Frame_Stream, values: []$T) -> bool {
	limit := kind == .Instances ? u64(max(u32)) : u64(GPU_STORAGE_BUFFER_BYTES_MAX)
	count := len(values)
	element_bytes := size_of(T)
	when T == Paint_Overlay_Node {
		element_bytes = size_of(GPU_Overlay)
		count = max(count, 1)
	} else when T == [2]f32 {
		count = max(count, 1)
	}
	if u64(count) > min(limit, u64(max(int))) / u64(element_bytes) || count == 0 {
		log_error(fmt.tprintf("SDL_GPU: invalid %v buffer size", kind), "the upload exceeds the supported buffer range or is empty", "")
		return false
	}
	required := u32(count * element_bytes)
	device := renderer.gpu.device
	stream := &renderer.gpu.streams[kind]
	if required > stream.capacity_bytes {
		min_capacity := u64(kind == .Instances ? GPU_INSTANCE_BUFFER_INITIAL_BYTES : GPU_STORAGE_BUFFER_INITIAL_BYTES)
		capacity := u32(min(limit, max(u64(required), max(u64(stream.capacity_bytes) * 2, min_capacity))))
		usage: SDL.GPUBufferUsageFlags = kind == .Instances ? {.VERTEX} : {.GRAPHICS_STORAGE_READ}
		buffer := SDL.CreateGPUBuffer(device, {usage = usage, size = capacity})
		if buffer == nil {
			log_error(fmt.tprintf("SDL_GPU: could not allocate %v buffer (%v bytes)", kind, capacity), sdl_error(), "")
			gpu_note_device_failure(renderer, "SDL_GPU: repeated stream buffer allocation failures")
			return false
		}
		transfer := SDL.CreateGPUTransferBuffer(device, {usage = .UPLOAD, size = capacity})
		if transfer == nil {
			log_error(fmt.tprintf("SDL_GPU: could not allocate %v upload buffer (%v bytes)", kind, capacity), sdl_error(), "")
			SDL.ReleaseGPUBuffer(device, buffer)
			gpu_note_device_failure(renderer, "SDL_GPU: repeated stream upload allocation failures")
			return false
		}
		if stream.buffer != nil {
			SDL.ReleaseGPUBuffer(device, stream.buffer)
			SDL.ReleaseGPUTransferBuffer(device, stream.transfer)
		}
		stream^ = {buffer = buffer, transfer = transfer, capacity_bytes = capacity}
	}
	mapped := SDL.MapGPUTransferBuffer(device, stream.transfer, true)
	if mapped == nil {
		log_error(fmt.tprintf("SDL_GPU: could not map the %v upload buffer", kind), sdl_error(), "")
		gpu_note_device_failure(renderer, "SDL_GPU: repeated stream upload map failures")
		return false
	}
	when T == Paint_Overlay_Node {
		packed := cast([^]GPU_Overlay)mapped
		if len(values) == 0 {packed[0] = {}}
		for overlay, index in values {
			packed[index] = {links = {overlay.parent, overlay.gradient, 0, 0}, tint = overlay.tint}
		}
	} else {
		if len(values) == 0 {
			mem.zero(mapped, int(required))
		} else {
			mem.copy(mapped, raw_data(values), int(required))
		}
	}
	SDL.UnmapGPUTransferBuffer(device, stream.transfer)
	SDL.UploadToGPUBuffer(copy_pass, {transfer_buffer = stream.transfer}, {buffer = stream.buffer, size = required}, true)
	return true
}

GPU_Overlay :: struct {
	links: [4]u32,
	tint:  [4]f32,
}

Quad_Instance :: struct {
	bounds       : SDL.FRect,
	radii        : [4]f32,
	color0       : SDL.FColor,
	border_width : [4]f32,
	uv_rect      : [4]f32,

	clip         : Clip_Rect,
	kind         : u32,
	texture_slot : u32,

	overlay      : [4]f32,

	effect       : [4]f32,
	gradient_index: u32,
	overlay_index: u32,
}

KIND_RECT        :: 0
KIND_GLYPH       :: 1
KIND_IMAGE       :: 2
KIND_SHADOW      :: 3
KIND_RING        :: 4
KIND_COLOR_GLYPH :: 5
KIND_LINE        :: 6
KIND_POLYLINE    :: 7
KIND_TRIANGLE    :: 8
KIND_ARC         :: 9

SAMPLER_SLOT_CAPACITY :: 16



QUAD_VERTEX_COUNT   :: 4
QUAD_INSTANCE_BYTES :: 144
QUAD_VECTOR_BYTES   :: 16


GPU_Batch :: struct {
	instance_start_index : u32,
	instance_count : u32,
	textures       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUTexture,

	samplers       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUSampler,
	texture_count  : u32,
}

@(private)
gpu_collect_instances :: proc(
    renderer: ^Renderer, frame: ^Paint_Frame, viewport: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer,
) -> bool {
    if len(frame.gradients) >= GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Gradient) ||
       len(frame.overlay_nodes) > GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Overlay) ||
       len(frame.polyline_points) > GPU_POLYLINE_POINTS_MAX {
        log_error("SDL_GPU: paint tables exceed the portable storage-buffer range", "frame rejected", "")
        return false
    }
    clear(&renderer.instances)
    clear(&renderer.batches)
    clear(&renderer.polyline_points)
    if !gpu_prepare_gradients(renderer, frame.gradients[:], scale) ||
       !gpu_begin_batch(renderer) {return false}
    for &command in frame.commands {
        if !is_finite_clip(command.clip) {continue}
        clip := Clip_Rect{
            max(viewport.left, math.round(command.clip.left * scale)),
            max(viewport.top, math.round(command.clip.top * scale)),
            min(viewport.right, math.round(command.clip.right * scale)),
            min(viewport.bottom, math.round(command.clip.bottom * scale)),
        }
        if clip_rect_empty(clip) {continue}
        if !gpu_collect_primitive(renderer, frame, &command, clip, scale, rasterizer) {return false}
    }
    return true
}

@(private)
gpu_collect_primitive :: proc(
    renderer: ^Renderer, frame: ^Paint_Frame, command: ^Render_Command, clip: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer,
) -> bool {
    element_bounds := device_pixel_rect(command.bounds, scale)
    instance: Quad_Instance
    visible := true
    switch data in command.data {
    case Paint_Rect:
        if !is_finite_bounds(command.bounds) {return true}
        rect_bounds := element_bounds
        radii := quad_radii(command.radii, scale)
        if data.inset > 0 && is_finite_f32(data.inset) {
            inset_px := data.inset * scale
            if rect_bounds.w > 2 * inset_px && rect_bounds.h > 2 * inset_px {
                rect_bounds.x += inset_px
                rect_bounds.y += inset_px
                rect_bounds.w -= 2 * inset_px
                rect_bounds.h -= 2 * inset_px
                radii = {
                    max(radii[0] - inset_px, 0), max(radii[1] - inset_px, 0),
                    max(radii[2] - inset_px, 0), max(radii[3] - inset_px, 0),
                }
            }
        }
        aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
        if aa_pad > 0 {
            rect_bounds.x -= aa_pad
            rect_bounds.y -= aa_pad
            rect_bounds.w += 2 * aa_pad
            rect_bounds.h += 2 * aa_pad
        }
        instance = {
            bounds = rect_bounds, radii = radii,
            color0 = SDL.FColor(data.fill.solid),
            gradient_index = data.fill.gradient,
            clip = clip, kind = KIND_RECT, overlay = command.overlay,
            effect = {aa_pad, 0, 0, 0},
        }
    case Paint_Text:
        return gpu_append_text(renderer, command, data, clip, scale, rasterizer)
    case Paint_Image:
        return gpu_append_image(renderer, command, data, clip, scale)
    case Paint_Shadow:
        if data.inset {
            instance, visible = quad_instance_from_inset_shadow(
                element_bounds, command.radii, data, clip, scale, command.overlay)
        } else {
            instance, visible = quad_instance_from_shadow(
                element_bounds, command.radii, data, clip, scale, command.overlay)
        }
    case Paint_Border:
        instance, visible = quad_instance_from_ring(
            element_bounds, command.radii, data, clip, scale, command.overlay)
    case Paint_Line:
        instance, visible = quad_instance_from_line(
            data.a, data.b, data.thickness, data.round_cap, data.color, clip, scale, command.overlay, command.overlay_index)
    case Paint_Polyline:
        if data.count >= 2 && u64(data.start) + u64(data.count) <= u64(len(frame.polyline_points)) {
            start := int(data.start)
            end := int(u64(data.start) + u64(data.count))
            pts := frame.polyline_points[start:end]
            ok: bool
            instance, visible, ok = quad_instance_from_polyline(
                renderer, pts, data.thickness, data.color, clip, scale, command.overlay, command.overlay_index)
            if !ok {return false}
        } else {
            visible = false
        }
    case Paint_Triangle:
        instance, visible = quad_instance_from_triangle(
            data, clip, scale, command.overlay, command.overlay_index)
    case Paint_Arc:
        instance, visible = quad_instance_from_arc(
            data, clip, scale, command.overlay, command.overlay_index)
    }
    if visible {
        instance.overlay_index = command.overlay_index
        return gpu_append_instance(renderer, instance)
    }
    return true
}

@(private)
is_finite_frect :: proc(rect: SDL.FRect) -> bool {
	return is_finite_f32(rect.x) && is_finite_f32(rect.y) &&
		is_finite_f32(rect.w) && is_finite_f32(rect.h) &&
		is_finite_f32(rect.x + rect.w) && is_finite_f32(rect.y + rect.h)
}

@(private)
gpu_rect_culled :: proc(bounds: SDL.FRect, clip: Clip_Rect) -> bool {
	return !is_finite_frect(bounds) || !is_finite_clip(clip) ||
		!(bounds.w > 0 && bounds.h > 0) ||
		!(bounds.x < clip.right && bounds.x + bounds.w > clip.left &&
		  bounds.y < clip.bottom && bounds.y + bounds.h > clip.top)
}

@(private)
sanitize_non_neg_scaled :: proc(value, scale: f32) -> f32 {
	scaled := value * scale
	return is_finite_f32(scaled) && scaled > 0 ? scaled : 0
}

@(private)
gpu_append_instance :: proc(renderer: ^Renderer, instance: Quad_Instance) -> bool {
	if gpu_rect_culled(instance.bounds, instance.clip) {
		return true
	}
	if u64(len(renderer.instances)) >= min(u64(max(u32)), u64(max(int))) / QUAD_INSTANCE_BYTES {
		log_error("SDL_GPU: instances exceed the addressable vertex buffer range", "frame rejected", "")
		return false
	}
	if _, error := append(&renderer.instances, instance); error != nil {
		log_error("SDL_GPU: could not allocate a quad instance", "frame rejected", "")
		return false
	}
	renderer.batches[len(renderer.batches) - 1].instance_count += 1
	return true
}

@(private)
quad_instance_from_shadow :: proc(
	element_bounds: SDL.FRect,
	corner_radii: Corner_Radius,
	shadow: Paint_Shadow,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(shadow.color) || !is_finite_frect(element_bounds) ||
	   !(element_bounds.w > 0 && element_bounds.h > 0) ||
	   !is_finite_f32(shadow.spread) || !is_finite_f32(shadow.blur) ||
	   !is_finite_vec2(shadow.offset) {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	blur_padding_px   := 3 * sigma + 1

	shape_left   := element_bounds.x + shadow.offset.x * scale - spread
	shape_top    := element_bounds.y + shadow.offset.y * scale - spread
	shape_width  := element_bounds.w + 2 * spread
	shape_height := element_bounds.h + 2 * spread
	if !is_finite_f32(shape_width) || !is_finite_f32(shape_height) || !(shape_width > 0 && shape_height > 0) {
		return {}, false
	}

	bounds := SDL.FRect{
		x = shape_left - blur_padding_px,
		y = shape_top - blur_padding_px,
		w = shape_width + 2 * blur_padding_px,
		h = shape_height + 2 * blur_padding_px,
	}
	if !is_finite_frect(bounds) || !is_finite_f32(sigma) {
		return {}, false
	}

	radii := quad_radii(corner_radii, scale)
	return {
		bounds       = bounds,
		radii        = {
			max(radii[0] + spread, 0), max(radii[1] + spread, 0),
			max(radii[2] + spread, 0), max(radii[3] + spread, 0),
		},
		color0       = SDL.FColor(shadow.color.solid),
		gradient_index = shadow.color.gradient,
		border_width = {0, 0, 0, 0},
		uv_rect      = {0, 0, 0, 0},
		clip         = clip,
		kind         = KIND_SHADOW,
		texture_slot = 0,
		overlay      = overlay,
		effect       = {sigma, shape_width, shape_height, 0},
	}, true
}

@(private)
has_rounded_corners :: proc(r: [4]f32) -> bool {
	return r[0] > 0 || r[1] > 0 || r[2] > 0 || r[3] > 0
}

@(private)
quad_instance_from_ring :: proc(
	element_bounds: SDL.FRect,
	corner_radii: Corner_Radius,
	border: Paint_Border,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(border.color) || !is_finite_frect(element_bounds) || !is_finite_f32(border.inset) {
		return {}, false
	}
	inset := border.inset * scale
	outer := SDL.FRect{
		x = element_bounds.x + inset,
		y = element_bounds.y + inset,
		w = element_bounds.w - 2 * inset,
		h = element_bounds.h - 2 * inset,
	}
	if !is_finite_frect(outer) || !(outer.w > 0 && outer.h > 0) {
		return {}, false
	}

	radii := quad_radii(corner_radii, scale)
	radii = {
		max(radii[0] - inset, 0), max(radii[1] - inset, 0),
		max(radii[2] - inset, 0), max(radii[3] - inset, 0),
	}
	aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
	if aa_pad > 0 {
		outer.x -= aa_pad
		outer.y -= aa_pad
		outer.w += 2 * aa_pad
		outer.h += 2 * aa_pad
	}
	return {
		bounds       = outer,
		radii        = radii,
		color0       = SDL.FColor(border.color.solid),
		gradient_index = border.color.gradient,
		border_width = {
			sanitize_non_neg_scaled(border.width.left, scale),
			sanitize_non_neg_scaled(border.width.top, scale),
			sanitize_non_neg_scaled(border.width.right, scale),
			sanitize_non_neg_scaled(border.width.bottom, scale),
		},
		clip         = clip,
		kind         = KIND_RING,
		overlay      = overlay,
		effect       = {aa_pad, 0, 0, 0},
	}, true
}

@(private)
quad_instance_from_inset_shadow :: proc(
	element_bounds: SDL.FRect,
	corner_radii: Corner_Radius,
	shadow: Paint_Shadow,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(shadow.color) || !is_finite_frect(element_bounds) ||
	   !(element_bounds.w > 0 && element_bounds.h > 0) ||
	   !is_finite_f32(shadow.spread) || !is_finite_f32(shadow.blur) ||
	   !is_finite_vec2(shadow.offset) {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	if !is_finite_f32(spread) || !is_finite_f32(sigma) {return {}, false}
	hole := SDL.FRect{
		x = element_bounds.x + shadow.offset.x * scale + spread,
		y = element_bounds.y + shadow.offset.y * scale + spread,
		w = element_bounds.w - 2 * spread,
		h = element_bounds.h - 2 * spread,
	}
	if !is_finite_f32(hole.x) || !is_finite_f32(hole.y) || !is_finite_f32(hole.w) || !is_finite_f32(hole.h) {
		return {}, false
	}
	if !(hole.w > 0 && hole.h > 0) {
		return {
			bounds = element_bounds,
			radii = quad_radii(corner_radii, scale),
			color0 = SDL.FColor(shadow.color.solid),
			gradient_index = shadow.color.gradient,
			clip = clip,
			kind = KIND_RECT,
			overlay = overlay,
		}, true
	}

	radii := quad_radii(corner_radii, scale)
	return {
		bounds       = element_bounds,
		radii        = radii,
		border_width = {
			max(radii[0] - spread, 0), max(radii[1] - spread, 0),
			max(radii[2] - spread, 0), max(radii[3] - spread, 0),
		},
		uv_rect      = {hole.x - element_bounds.x, hole.y - element_bounds.y, hole.w, hole.h},
		color0       = SDL.FColor(shadow.color.solid),
		gradient_index = shadow.color.gradient,
		clip         = clip,
		kind         = KIND_SHADOW,
		overlay      = overlay,
		effect       = {sigma, hole.w, hole.h, 1},
	}, true
}

@(private)
sdf_bounds :: proc(points: [][2]f32, pad: f32) -> SDL.FRect {
	if len(points) == 0 {return {}}
	min_x, min_y := points[0].x, points[0].y
	max_x, max_y := points[0].x, points[0].y
	for p in points[1:] {
		min_x = min(min_x, p.x)
		min_y = min(min_y, p.y)
		max_x = max(max_x, p.x)
		max_y = max(max_y, p.y)
	}
	left   := math.floor(min_x - pad)
	top    := math.floor(min_y - pad)
	right  := math.ceil(max_x + pad)
	bottom := math.ceil(max_y + pad)
	return {x = left, y = top, w = right - left, h = bottom - top}
}

@(private)
quad_instance_from_line :: proc(
	a, b: [2]f32,
	thickness: f32,
	round_cap: bool,
	color: Paint_Color,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
	overlay_index: u32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(color) || !is_finite_f32(thickness) || !(thickness > 0) ||
	   !is_finite_vec2(a) || !is_finite_vec2(b) {
		return {}, false
	}
	p0 := a * scale
	p1 := b * scale
	half_t := max(thickness * scale * 0.5, 0.25)
	if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_f32(half_t) {return {}, false}
	pts := [2][2]f32{p0, p1}
	bounds := sdf_bounds(pts[:], math.ceil(half_t) + 2)
	if !is_finite_frect(bounds) || !(bounds.w > 0 && bounds.h > 0) {return {}, false}
	origin := [2]f32{bounds.x, bounds.y}
	l0 := p0 - origin
	l1 := p1 - origin
	return {
		bounds         = bounds,
		radii          = {l0.x, l0.y, l1.x, l1.y},
		color0         = SDL.FColor(color.solid),
		gradient_index = color.gradient,
		clip           = clip,
		kind           = KIND_LINE,
		overlay        = overlay,
		effect         = {half_t, round_cap ? 0 : 1, 0, 0},
		overlay_index  = overlay_index,
	}, true
}

@(private)
quad_instance_from_polyline :: proc(
	renderer: ^Renderer,
	points: [][2]f32,
	thickness: f32,
	color: Paint_Color,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
	overlay_index: u32,
) -> (Quad_Instance, bool, bool) {
	if !paint_color_visible(color) || !is_finite_f32(thickness) || !(thickness > 0) || len(points) < 2 {
		return {}, false, true
	}
	half_t := max(thickness * scale * 0.5, 0.25)
	pad := math.ceil(half_t) + 2
	if !is_finite_f32(half_t) || !is_finite_f32(pad) {return {}, false, true}
	first := points[0] * scale
	if !is_finite_vec2(first) {return {}, false, true}
	min_pt := first
	max_pt := first
	for p in points[1:] {
		sp := p * scale
		if !is_finite_vec2(sp) {return {}, false, true}
		min_pt.x = min(min_pt.x, sp.x)
		min_pt.y = min(min_pt.y, sp.y)
		max_pt.x = max(max_pt.x, sp.x)
		max_pt.y = max(max_pt.y, sp.y)
	}
	left   := math.floor(min_pt.x - pad)
	top    := math.floor(min_pt.y - pad)
	right  := math.ceil(max_pt.x + pad)
	bottom := math.ceil(max_pt.y + pad)
	bounds := SDL.FRect{x = left, y = top, w = right - left, h = bottom - top}
	if gpu_rect_culled(bounds, clip) {return {}, false, true}
	if u64(len(renderer.polyline_points)) + u64(len(points)) > u64(GPU_POLYLINE_POINTS_MAX) {
		log_error("SDL_GPU: polyline points exceed the portable storage-buffer range", "frame rejected", "")
		return {}, false, false
	}
	start := u32(len(renderer.polyline_points))
	for p in points {
		if _, err := append(&renderer.polyline_points, p * scale); err != nil {
			log_error("SDL_GPU: could not allocate polyline points", "frame rejected", "")
			return {}, false, false
		}
	}
	return {
		bounds         = bounds,
		border_width   = {0, 0, half_t, 0},
		color0         = SDL.FColor(color.solid),
		gradient_index = color.gradient,
		clip           = clip,
		kind           = KIND_POLYLINE,
		overlay        = overlay,
		effect         = {f32(start), f32(len(points)), 0, 0},
		overlay_index  = overlay_index,
	}, true, true
}

@(private)
quad_instance_from_triangle :: proc(
	data: Paint_Triangle,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
	overlay_index: u32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(data.color) || !is_finite_vec2(data.p0) ||
	   !is_finite_vec2(data.p1) || !is_finite_vec2(data.p2) ||
	   !is_finite_f32(data.stroke_width) || !is_finite_f32(data.corner_radius) {
		return {}, false
	}
	p0 := data.p0 * scale
	p1 := data.p1 * scale
	p2 := data.p2 * scale
	stroke_px := sanitize_non_neg_scaled(data.stroke_width, scale)
	radius_px := sanitize_non_neg_scaled(data.corner_radius, scale)
	if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_vec2(p2) {return {}, false}
	pts := [3][2]f32{p0, p1, p2}
	bounds := sdf_bounds(pts[:], math.ceil(stroke_px * 0.5 + radius_px) + 2)
	if !is_finite_frect(bounds) || !(bounds.w > 0 && bounds.h > 0) {return {}, false}
	origin := [2]f32{bounds.x, bounds.y}
	l0 := p0 - origin
	l1 := p1 - origin
	l2 := p2 - origin
	return {
		bounds         = bounds,
		radii          = {l0.x, l0.y, l1.x, l1.y},
		border_width   = {l2.x, l2.y, stroke_px, radius_px},
		color0         = SDL.FColor(data.color.solid),
		gradient_index = data.color.gradient,
		clip           = clip,
		kind           = KIND_TRIANGLE,
		overlay        = overlay,
		overlay_index  = overlay_index,
	}, true
}

@(private)
quad_instance_from_arc :: proc(
	data: Paint_Arc,
	clip: Clip_Rect,
	scale: f32,
	overlay: [4]f32,
	overlay_index: u32,
) -> (Quad_Instance, bool) {
	if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
	   !is_finite_f32(data.radius) || !(data.radius > 0) ||
	   !is_finite_f32(data.start_angle) || !is_finite_f32(data.sweep_angle) ||
	   !is_finite_vec2(data.center) {
		return {}, false
	}
	sweep := min(abs(data.sweep_angle), 2 * math.PI)
	if !(sweep > 1e-4) {return {}, false}
	mid := data.start_angle + data.sweep_angle * 0.5
	c := data.center * scale
	r_px := data.radius * scale
	half_t := max(data.thickness * scale * 0.5, 0.25)
	if !is_finite_vec2(c) || !is_finite_f32(r_px) || !is_finite_f32(half_t) {return {}, false}
	pad := math.ceil(r_px + half_t) + 2
	left   := math.floor(c.x - pad)
	top    := math.floor(c.y - pad)
	right  := math.ceil(c.x + pad)
	bottom := math.ceil(c.y + pad)
	bounds := SDL.FRect{x = left, y = top, w = right - left, h = bottom - top}
	if !is_finite_frect(bounds) || !(bounds.w > 0 && bounds.h > 0) {return {}, false}
	center_local := [2]f32{c.x - left, c.y - top}
	half_ap := sweep * 0.5
	full_circle := sweep >= 2 * math.PI - 1e-4
	return {
		bounds         = bounds,
		radii          = {math.cos_f32(mid), math.sin_f32(mid), center_local.x, center_local.y},
		border_width   = {math.sin_f32(half_ap), math.cos_f32(half_ap), r_px, half_t},
		color0         = SDL.FColor(data.color.solid),
		gradient_index = data.color.gradient,
		clip           = clip,
		kind           = KIND_ARC,
		overlay        = overlay,
		effect         = {full_circle ? 1 : 0, 0, 0, 0},
		overlay_index  = overlay_index,
	}, true
}

@(private)
device_pixel_rect :: proc(bounding_box: Bounds, scale: f32) -> SDL.FRect {
    left := math.round(bounding_box.x * scale)
    top := math.round(bounding_box.y * scale)
    right := math.round((bounding_box.x + bounding_box.width) * scale)
    bottom := math.round((bounding_box.y + bounding_box.height) * scale)
    return {x = left, y = top, w = right - left, h = bottom - top}
}

@(private)
quad_radii :: proc(radii: Corner_Radius, scale: f32) -> [4]f32 {
    return {
        sanitize_non_neg_scaled(radii.top_left, scale),
        sanitize_non_neg_scaled(radii.top_right, scale),
        sanitize_non_neg_scaled(radii.bottom_right, scale),
        sanitize_non_neg_scaled(radii.bottom_left, scale),
    }
}

@(private)
gpu_begin_batch :: proc(renderer: ^Renderer) -> bool {
	if _, error := append(&renderer.batches, GPU_Batch{instance_start_index = u32(len(renderer.instances))}); error != nil {
		log_error("SDL_GPU: could not allocate a draw batch", "frame rejected", "")
		return false
	}
	return true
}

@(private)
gpu_sampler_slot :: proc(
	renderer: ^Renderer,
	texture: ^SDL.GPUTexture,
	sampler: ^SDL.GPUSampler,
) -> (u32, bool) {
	if texture == nil || sampler == nil {
		log_error("SDL_GPU: could not bind a texture", "missing texture or sampler", "frame rejected")
		return 0, false
	}
	batch := &renderer.batches[len(renderer.batches) - 1]

	for slot in 0 ..< batch.texture_count {
		if batch.textures[slot] == texture && batch.samplers[slot] == sampler {return slot, true}
	}
	if batch.texture_count == SAMPLER_SLOT_CAPACITY {
		if !gpu_begin_batch(renderer) {return 0, false}
		batch = &renderer.batches[len(renderer.batches) - 1]
	}
	batch.textures[batch.texture_count] = texture
	batch.samplers[batch.texture_count] = sampler
	batch.texture_count += 1
	return batch.texture_count - 1, true
}

GPU_Gradient :: struct {
	colors: [GRADIENT_STOP_MAX][4]f32,
	offsets: [4]f32,
	axis: [4]f32,
}

@(private)
gpu_gradient :: proc(paint: Paint_Gradient, scale: f32) -> GPU_Gradient {
	gradient := paint.value
	bounds := is_finite_bounds(paint.bounds) ? device_pixel_rect(paint.bounds, scale) : SDL.FRect{}
	if !is_finite_frect(bounds) {bounds = {}}
	angle_deg := is_finite_f32(gradient.angle_degrees) ? gradient.angle_degrees : 0
	angle := angle_deg * math.RAD_PER_DEG
	direction := [2]f32{math.cos_f32(angle), math.sin_f32(angle)}
	extent := max(abs(direction.x) * bounds.w + abs(direction.y) * bounds.h, 1)
	axis := direction / extent
	result := GPU_Gradient{axis = {
		axis.x, axis.y, 0.5 - (bounds.x + bounds.w * 0.5) * axis.x -
		(bounds.y + bounds.h * 0.5) * axis.y, f32(gradient.count),
	}}
	for i in 0 ..< GRADIENT_STOP_MAX {
		stop := gradient.stops[min(i, int(gradient.count) - 1)]
		result.colors[i] = color_premultiply(stop.color)
		result.offsets[i] = stop.offset
	}
	return result
}

@(private)
gpu_prepare_gradients :: proc(renderer: ^Renderer, gradients: []Paint_Gradient, scale: f32) -> bool {
	if non_zero_resize(&renderer.gradients, len(gradients) + 1) != nil {
		log_error("SDL_GPU: could not allocate gradient geometry", "frame rejected", "")
		return false
	}
	renderer.gradients[0] = {}
	for gradient, index in gradients {renderer.gradients[index + 1] = gpu_gradient(gradient, scale)}
	return true
}

ATLAS_PAGE_SIZE_PX :: 1024

ATLAS_CACHE_PAGES :: 4

ATLAS_GAP_PX :: 1

Glyph :: struct {
	x, y, page_index : int,
	width, height: int,
}

Atlas_Page :: struct {
	width_px, height_px: int,
	pixels          : []u8,
	cursor_x_px     : int,
	cursor_y_px     : int,
	shelf_height_px : int,
	used_height_px  : int,
	dirty           : bool,
	color           : bool,
	frame_last_used : u64,
	texture         : ^SDL.GPUTexture,
}

Glyph_Atlas :: struct {
	pages            : [dynamic]Atlas_Page,
	glyphs           : map[Glyph_Key]Glyph,
	raster_pixels    : [dynamic]u8,
	frame_index      : u64,
	sampler          : ^SDL.GPUSampler,
	transfer_buffer  : ^SDL.GPUTransferBuffer,
	transfer_bytes   : u32,
}

@(private)
gpu_append_text :: proc(renderer: ^Renderer, command: ^Render_Command,
	data: Paint_Text, clip: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer) -> bool {
	for placed in data.glyphs {
		bounds := placed.bounds
		bounds.x += command.bounds.x
		bounds.y += command.bounds.y
		if !is_finite_bounds(bounds) {continue}
		pixel_bounds := device_pixel_rect(bounds, scale)
		if gpu_rect_culled(pixel_bounds, clip) {continue}
		glyph, found := renderer.atlas.glyphs[placed.key]
		if !found {
			glyph, found = atlas_add_glyph(renderer, rasterizer, placed.key)
			if !found {return false}
		}
		page := &renderer.atlas.pages[glyph.page_index]
		if !atlas_page_ensure_texture(renderer, page) {return false}
		page.frame_last_used = renderer.atlas.frame_index
		slot, bound := gpu_sampler_slot(renderer, page.texture, renderer.atlas.sampler)
		if !bound {return false}
		source := placed.source
		if placed.key.style != {} && !page.color {
			// Synthetic styles can overhang the unstyled advance without changing caret positions.
			pixel_bounds.w *= f32(glyph.width) / max(source.width, 1)
			pixel_bounds.h *= f32(glyph.height) / max(source.height, 1)
			source.width = f32(glyph.width)
			source.height = f32(glyph.height)
		}
		color := data.color
		if ink, set := placed.ink.?; set {color = {solid = ink}}
		width, height := f32(page.width_px), f32(page.height_px)
		if !gpu_append_instance(renderer, {
			bounds = pixel_bounds,
			color0 = SDL.FColor(color.solid), clip = clip, kind = page.color ? KIND_COLOR_GLYPH : KIND_GLYPH,
			gradient_index = color.gradient,
			overlay_index = command.overlay_index,
			texture_slot = slot, overlay = command.overlay,
			uv_rect = {
				(f32(glyph.x) + source.x) / width,
				(f32(glyph.y) + source.y) / height,
				(f32(glyph.x) + source.x + source.width) / width,
				(f32(glyph.y) + source.y + source.height) / height,
			},
		}) {return false}
	}
	return true
}

@(private)
gpu_create_atlas :: proc(renderer: ^Renderer) -> bool {
	renderer.atlas.sampler = SDL.CreateGPUSampler(renderer.gpu.device, {
		min_filter     = .NEAREST,
		mag_filter     = .NEAREST,
		mipmap_mode    = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		max_lod        = 0,
	})
	if renderer.atlas.sampler == nil {
		log_error(
			"SDL_GPU: failed to create the glyph atlas sampler",
			sdl_error(),
			"NEAREST with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}

	renderer.gpu.fallback_texture = SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = .R8_UNORM, usage = {.SAMPLER},
		width = 1, height = 1, layer_count_or_depth = 1,
		num_levels = 1, sample_count = ._1,
	})
	if renderer.gpu.fallback_texture == nil {
		log_error("SDL_GPU: failed to create the fallback texture", sdl_error(), "")
		return false
	}
	return true
}

@(private)
atlas_page_ensure_pixels :: proc(renderer: ^Renderer, page: ^Atlas_Page) -> bool {
	if len(page.pixels) > 0 {return true}
	stride := page.color ? 4 : 1
	if u64(page.width_px) * u64(page.height_px) > min(u64(max(u32)), u64(max(int))) / u64(stride) {
		log_error("SDL_GPU: glyph page exceeds the addressable upload buffer range", "frame rejected", "")
		return false
	}
	pixels, error := mem.alloc_bytes(
		page.width_px * page.height_px * stride, alignment = 16, allocator = renderer.allocator,
	)
	if error != nil || pixels == nil {
		log_error("SDL_GPU: could not allocate a glyph atlas page", "allocation failed", "frame rejected")
		return false
	}
	mem.zero(raw_data(pixels), len(pixels))
	page.pixels = pixels
	return true
}

@(private)
atlas_page_ensure_texture :: proc(renderer: ^Renderer, page: ^Atlas_Page) -> bool {
	if page.texture != nil {return true}
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = page.color ? .R8G8B8A8_UNORM_SRGB : .R8_UNORM,
		usage                = {.SAMPLER},
		width                = u32(page.width_px),
		height               = u32(page.height_px),
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to create a %dx%d glyph atlas texture", page.width_px, page.height_px),
			sdl_error(), "frame rejected",
		)
		gpu_note_device_failure(renderer, "SDL_GPU: repeated glyph texture allocation failures")
		return false
	}
	page.texture = texture
	return true
}

@(private)
atlas_has_pending_upload :: proc(renderer: ^Renderer) -> bool {
	for page in renderer.atlas.pages {if page.dirty {return true}}
	return false
}

@(private)
atlas_upload :: proc(renderer: ^Renderer, copy_pass: ^SDL.GPUCopyPass) -> bool {
	atlas := &renderer.atlas
	required: u32
	for page in atlas.pages {
		if page.dirty {required = max(required, u32(page.width_px * page.used_height_px * (page.color ? 4 : 1)))}
	}
	if required == 0 {return true}
	if required > atlas.transfer_bytes {
		capacity := max(required, ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX)
		transfer := SDL.CreateGPUTransferBuffer(renderer.gpu.device, {usage = .UPLOAD, size = capacity})
		if transfer == nil {
			log_error("SDL_GPU: could not allocate the glyph atlas upload buffer", sdl_error(), "frame rejected")
			gpu_note_device_failure(renderer, "SDL_GPU: repeated glyph upload allocation failures")
			return false
		}
		if atlas.transfer_buffer != nil {
			SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, atlas.transfer_buffer)
		}
		atlas.transfer_buffer, atlas.transfer_bytes = transfer, capacity
	}
	for &page in atlas.pages {
		if !page.dirty {continue}
		if !atlas_page_ensure_texture(renderer, &page) {return false}
		upload_height_px := u32(page.used_height_px)
		upload_size_bytes := page.width_px * page.used_height_px * (page.color ? 4 : 1)
		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, atlas.transfer_buffer, true)
		if mapped == nil {
			log_error("SDL_GPU: failed to map glyph upload buffer", sdl_error(), "frame rejected")
			gpu_note_device_failure(renderer, "SDL_GPU: repeated glyph upload map failures")
			return false
		}
		mem.copy(mapped, raw_data(page.pixels), upload_size_bytes)
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, atlas.transfer_buffer)

		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = atlas.transfer_buffer,
				offset          = 0,
				pixels_per_row  = u32(page.width_px),
				rows_per_layer  = upload_height_px,
			},
			{texture = page.texture, w = u32(page.width_px), h = upload_height_px, d = 1},
			true,
		)
	}
	return true
}

@(private)
atlas_release_spill :: proc(renderer: ^Renderer) {
	atlas := &renderer.atlas
	if len(atlas.pages) <= ATLAS_CACHE_PAGES {return}
	for key, glyph in atlas.glyphs {
		if glyph.page_index >= ATLAS_CACHE_PAGES {delete_key(&atlas.glyphs, key)}
	}
	for page in atlas.pages[ATLAS_CACHE_PAGES:] {
		if page.texture != nil {SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)}
		delete(page.pixels, renderer.allocator)
	}
	resize(&atlas.pages, ATLAS_CACHE_PAGES)
}

@(private)
atlas_glyph_position :: proc(page: ^Atlas_Page, width, height: int) -> (x, y: int, fits: bool) {
	if width > page.width_px || height > page.height_px {return}
	x, y = page.cursor_x_px, page.cursor_y_px
	if width > page.width_px - x {
		x = 0
		y += page.shelf_height_px + ATLAS_GAP_PX
	}
	fits = height <= page.height_px - y
	return
}

@(private)
atlas_select_page :: proc(renderer: ^Renderer, width, height: int, color: bool) -> (int, bool) {
	atlas := &renderer.atlas
	if len(atlas.pages) == 0 {
		if resize(&atlas.pages, ATLAS_CACHE_PAGES) != nil {return 0, false}
		for &page in atlas.pages {
			page.width_px, page.height_px = ATLAS_PAGE_SIZE_PX, ATLAS_PAGE_SIZE_PX
		}
	}
	oldest := -1
	for &page, index in atlas.pages {
		if _, _, fits := atlas_glyph_position(&page, width, height); fits {
			if page.pixels == nil && page.texture == nil {
				page.color = color
				return index, true
			}
			if page.color == color {return index, true}
		}
		if index < ATLAS_CACHE_PAGES && max(width, height) <= ATLAS_PAGE_SIZE_PX &&
		   page.frame_last_used != atlas.frame_index &&
		   (oldest < 0 || page.frame_last_used < atlas.pages[oldest].frame_last_used) {
			oldest = index
		}
	}
	if oldest >= 0 {
		for key, glyph in atlas.glyphs {
			if glyph.page_index == oldest {delete_key(&atlas.glyphs, key)}
		}
		page := &atlas.pages[oldest]
		if page.color == color {
			mem.zero_slice(page.pixels)
		} else {
			if page.texture != nil {SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)}
			delete(page.pixels, renderer.allocator)
			page.texture, page.pixels = nil, nil
			page.color = color
		}
		page.cursor_x_px, page.cursor_y_px, page.shelf_height_px, page.used_height_px = 0, 0, 0, 0
		page.dirty = false
		return oldest, true
	}
	page := Atlas_Page{width_px = max(width, ATLAS_PAGE_SIZE_PX), height_px = max(height, ATLAS_PAGE_SIZE_PX), color = color}
	if _, error := append(&atlas.pages, page); error != nil {return 0, false}
	return len(atlas.pages) - 1, true
}

@(private)
atlas_add_glyph :: proc(renderer: ^Renderer, rasterizer: Glyph_Rasterizer, key: Glyph_Key) -> (Glyph, bool) {
	if rasterizer.rasterize == nil {return {}, false}
	atlas := &renderer.atlas
	bitmap, ok := rasterizer.rasterize(rasterizer.data, key, &atlas.raster_pixels)
	if !ok {
		log_error(fmt.tprintf("Could not rasterize glyph %v in font %v", key.index, key.font), sdl_error(), "frame rejected")
		return {}, false
	}
	if bitmap.width <= 0 || bitmap.height <= 0 {
		log_error("A visible glyph has no rasterized pixels", "frame rejected", "")
		return {}, false
	}
	page_index, selected := atlas_select_page(renderer, bitmap.width, bitmap.height, bitmap.color)
	if !selected {
		log_error("SDL_GPU: could not grow glyph atlas page storage", "allocation failed", "frame rejected")
		return {}, false
	}
	page := &atlas.pages[page_index]
	if !atlas_page_ensure_pixels(renderer, page) {return {}, false}
	x, y, fits := atlas_glyph_position(page, bitmap.width, bitmap.height)
	if !fits {
		log_error("SDL_GPU: glyph does not fit the selected atlas page", "frame rejected", "")
		return {}, false
	}
	_, slot, _, error := map_entry(&atlas.glyphs, key)
	if error != nil {
		log_error("SDL_GPU: could not index a glyph", "allocation failed", "frame rejected")
		return {}, false
	}
	if y != page.cursor_y_px {page.shelf_height_px = 0}
	page.cursor_x_px, page.cursor_y_px = x + bitmap.width + ATLAS_GAP_PX, y
	page.shelf_height_px = max(page.shelf_height_px, bitmap.height)
	page.used_height_px = max(page.used_height_px, y + bitmap.height)
	page.dirty = true
	stride := bitmap.color ? 4 : 1
	row_bytes := bitmap.width * stride
	for row_index in 0 ..< bitmap.height {
		destination := ((y + row_index) * page.width_px + x) * stride
		copy(page.pixels[destination:][:row_bytes], bitmap.pixels[row_index * row_bytes:][:row_bytes])
	}
	slot^ = {x, y, page_index, bitmap.width, bitmap.height}
	return slot^, true
}

@(private)
is_finite_f32 :: proc(value: f32) -> bool {
	return !math.is_nan(value) && !math.is_inf(value)
}

is_finite_clip :: proc(clip: Clip_Rect) -> bool {
	return is_finite_f32(clip.left) && is_finite_f32(clip.top) &&
		is_finite_f32(clip.right) && is_finite_f32(clip.bottom)
}

@(private)
sdl_error :: proc() -> string {
	return string(SDL.GetError())
}

@(private)
log_error :: proc(operation, cause, help: string) {
	fmt.eprintln("error:", operation)
	if len(cause) > 0 {
		fmt.eprintln("  cause:", cause)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

@(private)
log_warning :: proc(operation, detail, help: string) {
	fmt.eprintln("warning:", operation)
	if len(detail) > 0 {
		fmt.eprintln("  note:", detail)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

paint_color_visible :: proc(color: Paint_Color) -> bool {
	return color.gradient != 0 || color.solid.a > 0
}

@(private)
is_finite_vec2 :: proc(point: [2]f32) -> bool {
	return is_finite_f32(point.x) && is_finite_f32(point.y)
}

is_finite_bounds :: proc(box: Bounds) -> bool {
	return is_finite_f32(box.x) && is_finite_f32(box.y) &&
		is_finite_f32(box.width) && is_finite_f32(box.height) &&
		is_finite_f32(box.x + box.width) && is_finite_f32(box.y + box.height)
}

clip_rect_empty :: proc(clip: Clip_Rect) -> bool {
	return !is_finite_clip(clip) || !(clip.right > clip.left && clip.bottom > clip.top)
}

color_premultiply :: proc(color: RGBA) -> [4]f32 {
	return {color.r * color.a, color.g * color.a, color.b * color.a, color.a}
}

// Image textures and uploads

GPU_Image :: struct {
	handle:  Image_Handle,
	texture: ^SDL.GPUTexture,
	page:    ^Image_Atlas_Page,
	cell:    int,
	uv:      [4]f32,
}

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
	if image.row_pitch_bytes < row_size_bytes {return false}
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
			source      = {texture = texture, mip_level = level - 1, w = w, h = h},
			destination = {texture = texture, mip_level = level, w = next_w, h = next_h},
			load_op     = .DONT_CARE,
			filter      = .LINEAR,
		})
		w, h = next_w, next_h
	}
}

@(private)
gpu_append_image :: proc(
	renderer: ^Renderer,
	command: ^Render_Command,
	data: Paint_Image,
	clip: Clip_Rect,
	scale: f32,
) -> bool {
	if !is_finite_bounds(command.bounds) {return true}
	pixel_bounds := device_pixel_rect(command.bounds, scale)
	if gpu_rect_culled(pixel_bounds, clip) {return true}
	entry := gpu_image_slot(renderer, data.handle)
	if entry == nil || entry.texture == nil {
		log_error("SDL_GPU: a ready image has no uploaded texture", "frame rejected", "")
		return false
	}
	slot, bound := gpu_sampler_slot(renderer, entry.texture, renderer.gpu.image_sampler)
	if !bound {return false}
	return gpu_append_instance(renderer, {
		bounds        = pixel_bounds,
		radii         = quad_radii(command.radii, scale),
		uv_rect       = gpu_image_uv(entry, data.uv),
		clip          = clip,
		overlay_index = command.overlay_index,
		kind          = KIND_IMAGE,
		texture_slot  = slot,
		overlay       = command.overlay,
	})
}

gpu_image_ready :: proc(renderer: ^Renderer, handle: Image_Handle) -> bool {
	entry := gpu_image_slot(renderer, handle)
	return entry != nil && entry.texture != nil
}

gpu_forget_image :: proc(renderer: ^Renderer, handle: Image_Handle) {
	entry := gpu_image_slot(renderer, handle)
	if entry == nil {return}
	gpu_release_image(renderer, entry^)
	entry^ = {}
}

IMAGE_ATLAS_SIZE :: 512
IMAGE_ATLAS_CLASSES :: [?]int{16, 24, 36, 48, 68, 96, 128}
IMAGE_ATLAS_CLASS_COUNT :: len(IMAGE_ATLAS_CLASSES)
IMAGE_ATLAS_GUTTER :: 1
IMAGE_ATLAS_CELLS_MAX :: (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0]) * (IMAGE_ATLAS_SIZE / IMAGE_ATLAS_CLASSES[0])
IMAGE_ATLAS_RETIRE_FRAMES: u64 : 3

Retired_Image_Tile :: struct {
	page:         ^Image_Atlas_Page,
	cell:         int,
	retire_frame: u64,
}

Image_Atlas_Page :: struct {
	next:     ^Image_Atlas_Page,
	texture:  ^SDL.GPUTexture,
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
		type                 = .D2,
		format               = IMAGE_TEXTURE_FORMAT,
		usage                = usage,
		width                = w,
		height               = h,
		layer_count_or_depth = 1,
		num_levels           = levels,
		sample_count         = ._1,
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
gpu_release_image_tile_now :: proc(renderer: ^Renderer, page: ^Image_Atlas_Page, cell: int) {
	if page == nil {return}
	if cell < 0 || cell >= IMAGE_ATLAS_CELLS_MAX || page.live <= 0 {
		log_error("Image: cannot release an invalid atlas tile", "tile index or page occupancy is invalid", "")
		return
	}
	mask := u64(1) << uint(cell % 64)
	if page.occupied[cell / 64] & mask == 0 {
		log_error("Image: cannot release an unoccupied atlas tile", "", "")
		return
	}
	page.occupied[cell / 64] &= ~mask
	page.live -= 1
	if page.live != 0 {return}
	link := &renderer.image_pages[page.class]
	for link^ != nil && link^ != page {link = &link^.next}
	if link^ == nil {
		log_error("Image: atlas page is missing from its size class", "", "")
		return
	}
	link^ = page.next
	if renderer.gpu.device != nil && page.texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, page.texture)
	}
	free(page, renderer.allocator)
}

@(private)
gpu_reclaim_image_tiles :: proc(renderer: ^Renderer) {
	write := 0
	for tile in renderer.retired_image_tiles {
		if renderer.submitted_frames >= tile.retire_frame &&
		   renderer.submitted_frames - tile.retire_frame >= IMAGE_ATLAS_RETIRE_FRAMES {
			gpu_release_image_tile_now(renderer, tile.page, tile.cell)
			continue
		}
		renderer.retired_image_tiles[write] = tile
		write += 1
	}
	resize(&renderer.retired_image_tiles, write)
}

@(private)
gpu_flush_retired_image_tiles :: proc(renderer: ^Renderer) {
	for tile in renderer.retired_image_tiles {
		gpu_release_image_tile_now(renderer, tile.page, tile.cell)
	}
	clear(&renderer.retired_image_tiles)
}

@(private)
gpu_release_image :: proc(renderer: ^Renderer, image: GPU_Image, immediate := false) {
	if image.texture == nil && image.page == nil {return}
	page := image.page
	if page == nil {
		if renderer.gpu.device != nil && image.texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, image.texture)
		}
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
	if immediate {
		gpu_release_image_tile_now(renderer, page, image.cell)
		return
	}
	if _, err := append(&renderer.retired_image_tiles, Retired_Image_Tile{
		page         = page,
		cell         = image.cell,
		retire_frame = renderer.submitted_frames,
	}); err != nil {
		if gpu_available(renderer) {
			_ = SDL.WaitForGPUIdle(renderer.gpu.device)
		}
		gpu_release_image_tile_now(renderer, page, image.cell)
	}
}

Image_Upload_Result :: enum {Failed, Retry_After_Recovery, Uploaded}

Image_Upload_Request :: struct {
	handle: Image_Handle,
	mipmaps: bool,
	pixels: Image_Pixels,
	result: Image_Upload_Result,
}

Image_Upload :: struct {
	request: ^Image_Upload_Request,
	image:    GPU_Image,
	x, y, w, h, levels, offset: u32,
}

@(private)
gpu_prepare_image :: proc(renderer: ^Renderer, request: ^Image_Upload_Request) -> Image_Upload {
	w, h := u32(request.pixels.width), u32(request.pixels.height)
	upload := Image_Upload{request = request, w = w, h = h, levels = 1}
	upload.image.handle = request.handle
	if !request.mipmaps {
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
			break
		}
	}
	if request.mipmaps {upload.levels = gpu_mip_level_count(w, h)}
	upload.image.texture = gpu_image_texture(renderer, w, h, upload.levels)
	return upload
}

@(private)
image_copy_with_gutter :: proc(image: Image_Pixels, dest: [^]u8) -> bool {
	row := image.width * IMAGE_BYTES_PER_PIXEL
	if image.row_pitch_bytes < row {return false}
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

gpu_store_images :: proc(renderer: ^Renderer, requests: []Image_Upload_Request) {
	if len(requests) == 0 {return}
	gpu_reclaim_image_tiles(renderer)
	uploads, error := make([]Image_Upload, len(requests), renderer.allocator)
	if error != nil {
		log_error("Image: could not allocate the upload batch", "out of memory", "")
		return
	}
	defer delete(uploads, renderer.allocator)
	count := 0
	total: u64
	defer for upload in uploads[:count] {gpu_release_image(renderer, upload.image, immediate = true)}
	for &request in requests {
		w, h := request.pixels.width, request.pixels.height
		if w <= 0 || h <= 0 {continue}
		if !image_grow(&renderer.image_pool, image_handle_index(request.handle) + 1, renderer.allocator) {
			log_error("Image: could not grow the GPU lookup", "out of memory", "")
			continue
		}
		start := (total + 511) &~ u64(511)
		if start + (u64(w) + 2) * (u64(h) + 2) * IMAGE_BYTES_PER_PIXEL > min(u64(max(u32)), u64(max(int))) {
			log_error("Image: too large for an upload buffer", "byte size exceeds addressable buffer range", "")
			continue
		}
		upload := gpu_prepare_image(renderer, &request)
		if upload.image.texture == nil {
			log_error("Image: could not create a texture", sdl_error(), "")
			gpu_note_device_failure(renderer, "Image: repeated texture creation failures")
			if renderer.gpu.device_lost {request.result = .Retry_After_Recovery}
			continue
		}
		upload.offset = u32(start)
		total = start + u64(upload.w) * u64(upload.h) * IMAGE_BYTES_PER_PIXEL
		uploads[count] = upload
		count += 1
	}
	if count == 0 {return}
	if !gpu_submit_images(renderer, uploads[:count], u32(total)) {
		if renderer.gpu.device_lost {
			for upload in uploads[:count] {
				if upload.image.texture != nil {upload.request.result = .Retry_After_Recovery}
			}
		}
		return
	}
	for &upload in uploads[:count] {
		if upload.image.texture == nil {continue}
		index := image_handle_index(upload.image.handle)
		gpu_release_image(renderer, renderer.image_pool[index])
		renderer.image_pool[index] = upload.image
		upload.image = {}
		upload.request.result = .Uploaded
	}
}

@(private)
gpu_submit_images :: proc(renderer: ^Renderer, uploads: []Image_Upload, size: u32) -> bool {
	device := renderer.gpu.device
	transfer := SDL.CreateGPUTransferBuffer(device, {usage = .UPLOAD, size = size})
	if transfer == nil {
		log_error("Image: could not allocate the upload batch", sdl_error(), fmt.tprintf("%v bytes", size))
		gpu_note_device_failure(renderer, "Image: repeated upload buffer allocation failures")
		return false
	}
	defer SDL.ReleaseGPUTransferBuffer(device, transfer)
	mapped := cast([^]u8)SDL.MapGPUTransferBuffer(device, transfer, true)
	if mapped == nil {
		log_error("Image: could not map the upload batch", sdl_error(), "the batch is not drawn")
		gpu_note_device_failure(renderer, "Image: repeated upload buffer map failures")
		return false
	}
	copied := 0
	for &upload in uploads {
		pixels := upload.request.pixels
		dst := mapped[upload.offset:]
		ok := upload.image.page != nil ? image_copy_with_gutter(pixels, dst) : gpu_copy_pixel_rows(pixels, dst)
		if !ok {
			log_error("Image: could not copy decoded pixels", "invalid pixel data", "")
			gpu_release_image(renderer, upload.image, immediate = true)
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
		gpu_note_device_failure(renderer, "Image: repeated upload command buffer acquisition failures")
		return false
	}
	pass := SDL.BeginGPUCopyPass(command)
	if pass == nil {
		log_error("Image: could not begin the upload copy pass", sdl_error(), "the batch is not drawn")
		if !SDL.CancelGPUCommandBuffer(command) {
			gpu_mark_device_lost(renderer, "Image: could not cancel upload commands", "the device is rebuilt before the next frame")
		} else {
			gpu_note_device_failure(renderer, "Image: repeated upload copy pass failures")
		}
		return false
	}
	for upload in uploads {
		if upload.image.texture == nil {continue}
		SDL.UploadToGPUTexture(pass,
			{transfer_buffer = transfer, offset = upload.offset, pixels_per_row = upload.w, rows_per_layer = upload.h},
			{texture = upload.image.texture, x = upload.x, y = upload.y, w = upload.w, h = upload.h, d = 1},
			false)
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
		gpu_mark_device_lost(renderer, "Image: failed to submit the upload batch", "the device is rebuilt before the next frame")
		return false
	}
	return true
}
