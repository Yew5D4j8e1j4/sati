package renderer

import "core:mem"
import "core:slice"
import "../layout"
import "core:fmt"
import "core:os"
import "core:strings"
import SDL "../../vendor/sdl3"
import "core:math"
import "core:time"


Painter_Stats :: struct {
	tiles_total:         u32,
	tiles_painted:       u32,
	tiles_cached:        u32,
	tile_overflows:      u32,
	commands_count:      u32,
	whole_frame_skipped: bool,
	cache_hit_ratio:     f32,
}

Painter_Debug_Config :: struct {
	force_uncached:        bool,
	highlight_dirty_tiles: bool,
}

Atlas_Stats :: struct {
	glyph_lookups:        u64,
	glyph_cache_hits:     u64,
	glyph_rasterizations: u64,
	atlas_uploads:        u64,
	atlas_pages:          u64,
	atlas_glyphs_cached:  u64,
	atlas_used_height_px: u64,
}

Renderer_Memory_Stats :: struct {
	gpu_commands:        u64,
	gpu_command_bytes:   u64,
	gpu_aux_vec4s:       u64,
	gpu_aux_bytes:       u64,
	gpu_chunks:          u64,
	coarse_bitset_bytes: u64,
	tile_list_bytes:     u64,
	tile_meta_bytes:     u64,
	tile_hash_bytes:     u64,
	dirty_tiles_bytes:   u64,
	vram_compute_bytes:  u64,
}

GPU_Layer_Cache_Entry :: struct {
	texture:         ^SDL.GPUTexture,
	width_px:        u32,
	height_px:       u32,
	last_used_frame: u64,
	revision:        u32,
}

GPU_Layer_Pass_Plan :: struct {
	key:         u64,
	texture:     ^SDL.GPUTexture,
	size_px:     [2]u32,
	origin_px:   [2]f32,
	clear_color: RGBA,
	opaque:      bool,
	chunk_start: int,
	chunk_count: int,
}

// SDL GPU tiled compute rendering

GPU_Frame_Stream :: enum {Commands, Aux}

GPU_Upload_Buffer :: struct {
	buffer: ^SDL.GPUBuffer,
	transfer: ^SDL.GPUTransferBuffer,
	capacity_bytes: u32,
}

GPU_Compute_Pass_Buffers :: struct {
	coarse_bitset:         ^SDL.GPUBuffer,
	coarse_cap_bytes:      u32,
	tile_cmd_lists:        ^SDL.GPUBuffer,
	tile_list_cap_bytes:   u32,
	tile_meta:             ^SDL.GPUBuffer,
	tile_meta_cap_bytes:   u32,
	tile_hashes:           ^SDL.GPUBuffer,
	tile_hash_cap_bytes:   u32,
	dirty_tiles:           ^SDL.GPUBuffer,
	dirty_cap_bytes:       u32,
	tile_paint_frame:      ^SDL.GPUBuffer,
	paint_frame_cap_bytes: u32,
	indirect_args:         ^SDL.GPUBuffer,
	fine_x:                u32,
	fine_y:                u32,
	cache_valid:           bool,
}

STATS_READBACK_SLOTS :: 3

GPU_Stats_Readback :: struct {
	transfer:       ^SDL.GPUTransferBuffer,
	fence:          ^SDL.GPUFence,
	tiles_total:    u32,
	commands_count: u32,
	active:         bool,
}

GPU_Renderer :: struct {
	window                  : ^SDL.Window,
	device                  : ^SDL.GPUDevice,
	swapchain_format        : SDL.GPUTextureFormat,
	bin_coarse_pipeline     : ^SDL.GPUComputePipeline,
	bin_fine_pipeline       : ^SDL.GPUComputePipeline,
	paint_tiles_pipeline    : ^SDL.GPUComputePipeline,
	present_pipeline        : ^SDL.GPUGraphicsPipeline,
	present_sampler         : ^SDL.GPUSampler,
	streams                 : [GPU_Frame_Stream]GPU_Upload_Buffer,
	image_sampler           : ^SDL.GPUSampler,
	fallback_texture        : ^SDL.GPUTexture,

	offscreen_texture         : ^SDL.GPUTexture,
	offscreen_width_px        : u32,
	offscreen_height_px       : u32,
	offscreen_simultaneous_rw : bool,
	indirect_init_transfer    : ^SDL.GPUTransferBuffer,
	device_lost               : bool,
	surface_suspended         : bool,
	prefer_low_power          : bool,
}

Renderer :: struct {
	allocator: mem.Allocator,
	vulkan_environment: [2]cstring,
	gpu: GPU_Renderer,
	present_mode: SDL.GPUPresentMode,
	allowed_frames_in_flight: u32,
	low_latency:              bool,
	acquire_failures: u8,
	atlas: Glyph_Atlas,
	image_pool: []GPU_Image,
	image_pages: [IMAGE_ATLAS_CLASS_COUNT]^Image_Atlas_Page,
	commands: [dynamic]GPU_Command,
	aux: [dynamic][4]f32,
	aux_upload: [dynamic][4]f32,
	table_offsets: [4]u32,
	chunks: [dynamic]GPU_Painter_Chunk,
	last_chunks_count: u64,
	gradients: [dynamic]GPU_Gradient,
	gradient_hashes: [dynamic]u32,
	clips: [dynamic]GPU_Clip,
	clip_hashes: [dynamic]u32,
	overlay_hashes: [dynamic]u32,
	polyline_points: [dynamic][2]f32,
	retired_image_tiles: [dynamic]Retired_Image_Tile,
	layer_cache: map[u64]GPU_Layer_Cache_Entry,
	layer_plans: [dynamic]GPU_Layer_Pass_Plan,
	main_chunk_start: int,
	main_compute: GPU_Compute_Pass_Buffers,
	layer_compute: GPU_Compute_Pass_Buffers,
	stats_ring: [STATS_READBACK_SLOTS]GPU_Stats_Readback,
	stats_ring_cursor: int,
	stats: Painter_Stats,
	debug: Painter_Debug_Config,
	prev_frame_hash: u64,
	frame_seq: u32,
	submitted_frames: u64,
	gpu_recovery_not_before_ms: u64,
	warnings: bit_set[Render_Warning],
}

init_storage :: proc(renderer: ^Renderer, allocator: mem.Allocator) {
	renderer.allocator                     = allocator
	renderer.commands.allocator            = allocator
	renderer.aux.allocator                 = allocator
	renderer.aux_upload.allocator          = allocator
	renderer.chunks.allocator              = allocator
	renderer.gradients.allocator           = allocator
	renderer.gradient_hashes.allocator     = allocator
	renderer.clips.allocator               = allocator
	renderer.clip_hashes.allocator         = allocator
	renderer.overlay_hashes.allocator      = allocator
	renderer.polyline_points.allocator     = allocator
	renderer.retired_image_tiles.allocator = allocator
	renderer.layer_plans.allocator         = allocator
	renderer.layer_cache = make(map[u64]GPU_Layer_Cache_Entry, allocator)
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
	if !SDL.SetGPUAllowedFramesInFlight(renderer.gpu.device, gpu_frame_limit(renderer.allowed_frames_in_flight, gpu_low_latency_active(renderer))) {
		log_warning("SDL_GPU: could not set allowed frames in flight", sdl_error(), "continuing with backend default")
	}
	return true
}

@(private)
gpu_low_latency_active :: proc(renderer: ^Renderer) -> bool {
	return renderer.low_latency && renderer.present_mode == .MAILBOX
}

@(private)
gpu_frame_limit :: proc(requested: u32, low_latency: bool) -> u32 {
	return clamp(requested, low_latency ? u32(2) : u32(1), u32(3))
}

gpu_wait_swapchain :: proc(renderer: ^Renderer) -> bool {
	if !gpu_available(renderer) || renderer.gpu.surface_suspended || gpu_low_latency_active(renderer) {return false}
	return SDL.WaitForGPUSwapchain(renderer.gpu.device, renderer.gpu.window)
}

gpu_set_frames_in_flight :: proc(renderer: ^Renderer, frames: u32) -> bool {
	if renderer == nil {return false}
	clamped := gpu_frame_limit(frames, false)
	low_latency := gpu_low_latency_active(renderer)
	limit := gpu_frame_limit(clamped, low_latency)
	if gpu_available(renderer) &&
	   limit != gpu_frame_limit(renderer.allowed_frames_in_flight, low_latency) &&
	   !SDL.SetGPUAllowedFramesInFlight(renderer.gpu.device, limit) {
		log_warning("SDL_GPU: could not update allowed frames in flight", sdl_error(), "")
		return false
	}
	renderer.allowed_frames_in_flight = clamped
	return true
}

gpu_present_mode_set :: proc(renderer: ^Renderer, mode: SDL.GPUPresentMode, low_latency := false) -> bool {
	if !gpu_available(renderer) {return false}
	old_limit := gpu_frame_limit(renderer.allowed_frames_in_flight, gpu_low_latency_active(renderer))
	new_limit := gpu_frame_limit(renderer.allowed_frames_in_flight, low_latency)
	if new_limit != old_limit &&
	   !SDL.SetGPUAllowedFramesInFlight(renderer.gpu.device, new_limit) {
		log_warning("SDL_GPU: could not update allowed frames in flight", sdl_error(), "")
		return false
	}
	applied := gpu_swapchain_mode_set(renderer, mode)
	if !applied {
		if new_limit != old_limit && !SDL.SetGPUAllowedFramesInFlight(renderer.gpu.device, old_limit) {
			gpu_mark_device_lost(renderer, "SDL_GPU: failed to restore frames in flight", "the device is rebuilt before the next frame")
		}
		return false
	}
	renderer.low_latency = low_latency
	return true
}

@(private)
gpu_swapchain_mode_set :: proc(renderer: ^Renderer, mode: SDL.GPUPresentMode) -> bool {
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
	   size_of(GPU_Clip) != 48 || offset_of(GPU_Clip, radii) != 16 || offset_of(GPU_Clip, meta) != 32 ||
	   size_of([2]f32) != 8 ||
	   size_of(GPU_Command) != 64 ||
	   size_of(GPU_Bin_Params) != 96 ||
	   size_of(GPU_Present_Params) != 16 {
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
	renderer.gpu.offscreen_simultaneous_rw = SDL.GPUTextureSupportsFormat(
		renderer.gpu.device, SCENE_COLOR_FORMAT, .D2, {.SAMPLER, .COMPUTE_STORAGE_SIMULTANEOUS_READ_WRITE},
	)

	if !gpu_create_compute_pipelines(renderer) || !gpu_create_present_pipeline(renderer) ||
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
	renderer.gpu.offscreen_simultaneous_rw = SDL.GPUTextureSupportsFormat(
		renderer.gpu.device, SCENE_COLOR_FORMAT, .D2, {.SAMPLER, .COMPUTE_STORAGE_SIMULTANEOUS_READ_WRITE},
	)
	if !gpu_create_compute_pipelines(renderer) || !gpu_create_present_pipeline(renderer) ||
	   !gpu_create_atlas(renderer) || !gpu_create_image_sampler(renderer) {
		gpu_release_device(renderer, false)
		renderer.gpu.device_lost = true
		return false
	}

	for &page in renderer.atlas.pages {
		page.dirty = page.used_height_px > 0
		page.revision += 1
	}

	renderer.main_compute.cache_valid = false
	renderer.prev_frame_hash = 0
	renderer.gpu.device_lost = false
	renderer.acquire_failures = 0
	renderer.warnings -= {.Device_Lost}
	return true
}

@(private)
gpu_release_compute_buffers :: proc(device: ^SDL.GPUDevice, buf: ^GPU_Compute_Pass_Buffers) {
	if device == nil || buf == nil {return}
	if buf.coarse_bitset != nil {SDL.ReleaseGPUBuffer(device, buf.coarse_bitset)}
	if buf.tile_cmd_lists != nil {SDL.ReleaseGPUBuffer(device, buf.tile_cmd_lists)}
	if buf.tile_meta != nil {SDL.ReleaseGPUBuffer(device, buf.tile_meta)}
	if buf.tile_hashes != nil {SDL.ReleaseGPUBuffer(device, buf.tile_hashes)}
	if buf.dirty_tiles != nil {SDL.ReleaseGPUBuffer(device, buf.dirty_tiles)}
	if buf.tile_paint_frame != nil {SDL.ReleaseGPUBuffer(device, buf.tile_paint_frame)}
	if buf.indirect_args != nil {SDL.ReleaseGPUBuffer(device, buf.indirect_args)}
	buf^ = {}
}

@(private)
gpu_release_stats_ring :: proc(renderer: ^Renderer) {
	device := renderer.gpu.device
	for &slot in renderer.stats_ring {
		if device != nil {
			if slot.fence != nil {SDL.ReleaseGPUFence(device, slot.fence)}
			if slot.transfer != nil {SDL.ReleaseGPUTransferBuffer(device, slot.transfer)}
		}
		slot = {}
	}
	renderer.stats_ring_cursor = 0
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

	gpu_release_stats_ring(renderer)
	gpu_release_compute_buffers(renderer.gpu.device, &renderer.main_compute)
	gpu_release_compute_buffers(renderer.gpu.device, &renderer.layer_compute)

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
	gpu_release_layer_cache(renderer)
	if renderer.gpu.bin_coarse_pipeline != nil {
		SDL.ReleaseGPUComputePipeline(renderer.gpu.device, renderer.gpu.bin_coarse_pipeline)
	}
	if renderer.gpu.bin_fine_pipeline != nil {
		SDL.ReleaseGPUComputePipeline(renderer.gpu.device, renderer.gpu.bin_fine_pipeline)
	}
	if renderer.gpu.paint_tiles_pipeline != nil {
		SDL.ReleaseGPUComputePipeline(renderer.gpu.device, renderer.gpu.paint_tiles_pipeline)
	}
	if renderer.gpu.present_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(renderer.gpu.device, renderer.gpu.present_pipeline)
	}
	if renderer.gpu.indirect_init_transfer != nil {
		SDL.ReleaseGPUTransferBuffer(renderer.gpu.device, renderer.gpu.indirect_init_transfer)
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
	renderer.prev_frame_hash = 0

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
	delete(renderer.commands)
	delete(renderer.aux)
	delete(renderer.aux_upload)
	delete(renderer.chunks)
	delete(renderer.gradients)
	delete(renderer.gradient_hashes)
	delete(renderer.clips)
	delete(renderer.clip_hashes)
	delete(renderer.overlay_hashes)
	delete(renderer.polyline_points)
	delete(renderer.retired_image_tiles)
	delete(renderer.layer_plans)
	delete(renderer.layer_cache)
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
			gpu_release_stats_ring(renderer)
			gpu_release_compute_buffers(renderer.gpu.device, &renderer.main_compute)
			gpu_release_compute_buffers(renderer.gpu.device, &renderer.layer_compute)
			if renderer.gpu.offscreen_texture != nil {
				SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
				renderer.gpu.offscreen_texture = nil
				renderer.gpu.offscreen_width_px = 0
				renderer.gpu.offscreen_height_px = 0
			}
			gpu_release_layer_cache(renderer)
			renderer.prev_frame_hash = 0
		}
		delete(renderer.atlas.raster_pixels)
		renderer.atlas.raster_pixels = {}
		renderer.atlas.raster_pixels.allocator = renderer.allocator
	}
}

TILE_SIZE               :: 16
COARSE_SUBTILES         :: 8
COARSE_TILE_SIZE        :: TILE_SIZE * COARSE_SUBTILES
TILE_CMD_CAP            :: 256
ALPHA_BARRIER_MAX_DEPTH :: 4

CMD_RECT                :: 0
CMD_BORDER              :: 1
CMD_SHADOW              :: 2
CMD_GLYPH               :: 3
CMD_COLOR_GLYPH         :: 4
CMD_IMAGE               :: 5
CMD_LAYER               :: 6
CMD_LINE                :: 7
CMD_POLYLINE            :: 8
CMD_TRIANGLE            :: 9
CMD_ARC                 :: 10
CMD_CIRCLE              :: 11
CMD_RING                :: 12
CMD_DIAMOND             :: 13
CMD_SHAPE_GROUP_BEGIN   :: 14
CMD_SHAPE_GROUP_END     :: 15
CMD_ALPHA_BARRIER_BEGIN :: 16
CMD_ALPHA_BARRIER_END   :: 17

CMD_FLAG_GRADIENT       :: u32(1) << 0
CMD_FLAG_HAS_AUX        :: u32(1) << 1
CMD_FLAG_INSET          :: u32(1) << 2
CMD_FLAG_ROUND_CAP      :: u32(1) << 3
CMD_FLAG_FULL_CIRCLE    :: u32(1) << 3
CMD_FLAG_IN_SHAPE_GROUP :: u32(1) << 4

SAMPLER_SLOT_CAPACITY   :: 16
PRESENT_VERTEX_COUNT    :: 3

GPU_Command :: struct {
	bbox: [4]f32,
	meta: [4]u32,
	p0:   [4]f32,
	p1:   [4]f32,
}

GPU_Bin_Params :: struct {
	dims:          [4]u32,
	counts:        [4]u32,
	flags:         [4]u32,
	clear_color:   [4]f32,
	origin:        [4]f32,
	table_offsets: [4]u32,
}

GPU_Present_Params :: struct {
	info: [4]u32,
}

GPU_Painter_Chunk :: struct {
	cmd_start:     u32,
	cmd_count:     u32,
	textures:      [SAMPLER_SLOT_CAPACITY]^SDL.GPUTexture,
	samplers:      [SAMPLER_SLOT_CAPACITY]^SDL.GPUSampler,
	texture_count: u32,
}

GPU_Overlay :: struct {
	links: [4]u32,
	tint:  [4]f32,
}

GPU_Clip :: struct {
	bounds: [4]f32,
	radii:  [4]f32,
	meta:   [4]u32,
}

gpu_get_painter_stats :: proc(renderer: ^Renderer) -> Painter_Stats {
	if renderer == nil {return {}}
	return renderer.stats
}

gpu_set_painter_debug :: proc(renderer: ^Renderer, debug: Painter_Debug_Config) {
	if renderer == nil {return}
	if renderer.debug.force_uncached != debug.force_uncached {
		renderer.prev_frame_hash = 0
	}
	renderer.debug = debug
}

gpu_get_painter_debug :: proc(renderer: ^Renderer) -> Painter_Debug_Config {
	if renderer == nil {return {}}
	return renderer.debug
}

gpu_invalidate_paint_cache :: proc(renderer: ^Renderer) {
	if renderer == nil {return}
	renderer.main_compute.cache_valid = false
	renderer.prev_frame_hash = 0
}

gpu_get_atlas_stats :: proc(renderer: ^Renderer) -> Atlas_Stats {
	if renderer == nil {return {}}
	return renderer.atlas.stats
}

gpu_get_memory_stats :: proc(renderer: ^Renderer) -> Renderer_Memory_Stats {
	if renderer == nil {return {}}
	mc := renderer.main_compute
	vram := u64(mc.coarse_cap_bytes) +
	        u64(mc.tile_list_cap_bytes) +
	        u64(mc.tile_meta_cap_bytes) +
	        u64(mc.tile_hash_cap_bytes) +
	        u64(mc.dirty_cap_bytes) +
	        u64(mc.paint_frame_cap_bytes)
	return {
		gpu_commands        = u64(len(renderer.commands)),
		gpu_command_bytes   = u64(len(renderer.commands)) * u64(size_of(GPU_Command)),
		gpu_aux_vec4s       = u64(len(renderer.aux_upload)),
		gpu_aux_bytes       = u64(len(renderer.aux_upload)) * u64(size_of([4]f32)),
		gpu_chunks          = renderer.last_chunks_count,
		coarse_bitset_bytes = u64(mc.coarse_cap_bytes),
		tile_list_bytes     = u64(mc.tile_list_cap_bytes),
		tile_meta_bytes     = u64(mc.tile_meta_cap_bytes),
		tile_hash_bytes     = u64(mc.tile_hash_cap_bytes),
		dirty_tiles_bytes   = u64(mc.dirty_cap_bytes),
		vram_compute_bytes  = vram,
	}
}

gpu_device_info :: proc(renderer: ^Renderer) -> (driver_name: string, driver_info: string) {
	if renderer == nil || renderer.gpu.device == nil {return "", ""}
	props := SDL.GetGPUDeviceProperties(renderer.gpu.device)
	if props == 0 {
		drv := SDL.GetGPUDeviceDriver(renderer.gpu.device)
		return drv != nil ? string(drv) : "", ""
	}
	name := SDL.GetStringProperty(props, SDL.PROP_GPU_DEVICE_DRIVER_NAME_STRING, nil)
	info := SDL.GetStringProperty(props, SDL.PROP_GPU_DEVICE_DRIVER_INFO_STRING, nil)
	return name != nil ? string(name) : "", info != nil ? string(info) : ""
}

@(private)
atlas_begin_frame_stats :: proc(renderer: ^Renderer) {
	renderer.atlas.stats.glyph_lookups = 0
	renderer.atlas.stats.glyph_cache_hits = 0
	renderer.atlas.stats.glyph_rasterizations = 0
	renderer.atlas.stats.atlas_uploads = 0
}

@(private)
atlas_finalize_frame_stats :: proc(renderer: ^Renderer) {
	used_h: u64
	for page in renderer.atlas.pages {
		used_h += u64(page.used_height_px)
	}
	renderer.atlas.stats.atlas_pages = u64(len(renderer.atlas.pages))
	renderer.atlas.stats.atlas_glyphs_cached = u64(len(renderer.atlas.glyphs))
	renderer.atlas.stats.atlas_used_height_px = used_h
}

@(private)
gpu_poll_stats_ring :: proc(renderer: ^Renderer) {
	device := renderer.gpu.device
	if device == nil {return}
	for &slot in renderer.stats_ring {
		if !slot.active || slot.fence == nil {continue}
		if !SDL.QueryGPUFence(device, slot.fence) {continue}
		SDL.ReleaseGPUFence(device, slot.fence)
		slot.fence = nil
		slot.active = false
		if slot.transfer != nil {
			mapped := cast(^[4]u32)SDL.MapGPUTransferBuffer(device, slot.transfer, false)
			if mapped != nil {
				painted := min(mapped[0], slot.tiles_total)
				overflows := mapped[3]
				SDL.UnmapGPUTransferBuffer(device, slot.transfer)
				renderer.stats.tiles_total = slot.tiles_total
				renderer.stats.tiles_painted = painted
				renderer.stats.tiles_cached = slot.tiles_total - painted
				renderer.stats.tile_overflows = overflows
				renderer.stats.commands_count = slot.commands_count
				renderer.stats.whole_frame_skipped = false
				renderer.stats.cache_hit_ratio = slot.tiles_total > 0 ? f32(slot.tiles_total - painted) / f32(slot.tiles_total) : 1.0
			}
		}
	}
}

@(private)
gpu_acquire_stats_slot :: proc(renderer: ^Renderer) -> ^GPU_Stats_Readback {
	device := renderer.gpu.device
	if device == nil {return nil}
	for offset in 0 ..< STATS_READBACK_SLOTS {
		idx := (renderer.stats_ring_cursor + offset) % STATS_READBACK_SLOTS
		slot := &renderer.stats_ring[idx]
		if slot.active {
			if slot.fence != nil && SDL.QueryGPUFence(device, slot.fence) {
				SDL.ReleaseGPUFence(device, slot.fence)
				slot.fence = nil
				slot.active = false
			} else {
				continue
			}
		}
		if slot.transfer == nil {
			slot.transfer = SDL.CreateGPUTransferBuffer(device, {usage = .DOWNLOAD, size = 16})
			if slot.transfer == nil {return nil}
		}
		renderer.stats_ring_cursor = (idx + 1) % STATS_READBACK_SLOTS
		return slot
	}
	return nil
}

@(private)
gpu_compute_frame_hash :: proc(renderer: ^Renderer, clear_color: [4]f32, width_px, height_px: u32) -> u64 {
	h := u64(0xcbf29ce484222325)
	mix64 :: proc(acc: u64, val: u64) -> u64 {
		x := (acc ~ val) * 0x100000001b3
		return x ~ (x >> 33)
	}
	h = mix64(h, u64(width_px) | (u64(height_px) << 32))
	cc := transmute([4]u32)clear_color
	h = mix64(h, u64(cc[0]) | (u64(cc[1]) << 32))
	h = mix64(h, u64(cc[2]) | (u64(cc[3]) << 32))
	h = mix64(h, u64(len(renderer.commands)))
	words := slice.reinterpret([]u32, mem.slice_to_bytes(renderer.commands[:]))
	for i := 0; i + 1 < len(words); i += 2 {
		h = mix64(h, u64(words[i]) | (u64(words[i + 1]) << 32))
	}
	if len(words) & 1 != 0 {
		h = mix64(h, u64(words[len(words) - 1]))
	}
	return h
}

@(private)
gpu_tile_counts :: proc(width_px, height_px: u32) -> (fine_x, fine_y, coarse_x, coarse_y: u32) {
	fine_x = max((width_px + TILE_SIZE - 1) / TILE_SIZE, 1)
	fine_y = max((height_px + TILE_SIZE - 1) / TILE_SIZE, 1)
	coarse_x = max((fine_x + COARSE_SUBTILES - 1) / COARSE_SUBTILES, 1)
	coarse_y = max((fine_y + COARSE_SUBTILES - 1) / COARSE_SUBTILES, 1)
	return
}

@(private)
gpu_ensure_storage_buffer :: proc(
	device: ^SDL.GPUDevice,
	buf: ^^SDL.GPUBuffer,
	cap: ^u32,
	required: u32,
	usage: SDL.GPUBufferUsageFlags,
) -> (resized: bool, ok: bool) {
	req := max(required, u32(64))
	if buf^ != nil && cap^ >= req {
		return false, true
	}
	next_cap := max(req, cap^ * 2)
	next_buf := SDL.CreateGPUBuffer(device, {usage = usage, size = next_cap})
	if next_buf == nil {return false, false}
	if buf^ != nil {SDL.ReleaseGPUBuffer(device, buf^)}
	buf^ = next_buf
	cap^ = next_cap
	return true, true
}

@(private)
gpu_ensure_compute_buffers :: proc(
	renderer: ^Renderer,
	cb: ^GPU_Compute_Pass_Buffers,
	width_px, height_px, max_cmds: u32,
) -> bool {
	device := renderer.gpu.device
	fine_x, fine_y, coarse_x, coarse_y := gpu_tile_counts(width_px, height_px)
	fine_tiles := fine_x * fine_y
	coarse_tiles := coarse_x * coarse_y
	words_per_coarse := max((max_cmds + 31) / 32, 1)

	if cb.fine_x != fine_x || cb.fine_y != fine_y {
		cb.cache_valid = false
		cb.fine_x = fine_x
		cb.fine_y = fine_y
	}

	rw_ro := SDL.GPUBufferUsageFlags{.COMPUTE_STORAGE_READ, .COMPUTE_STORAGE_WRITE}
	if _, ok := gpu_ensure_storage_buffer(device, &cb.coarse_bitset, &cb.coarse_cap_bytes, coarse_tiles * words_per_coarse * 4, rw_ro); !ok {return false}
	if _, ok := gpu_ensure_storage_buffer(device, &cb.tile_cmd_lists, &cb.tile_list_cap_bytes, fine_tiles * TILE_CMD_CAP * 4, rw_ro); !ok {return false}
	if _, ok := gpu_ensure_storage_buffer(device, &cb.tile_meta, &cb.tile_meta_cap_bytes, fine_tiles * 8, rw_ro); !ok {return false}
	if _, ok := gpu_ensure_storage_buffer(device, &cb.dirty_tiles, &cb.dirty_cap_bytes, fine_tiles * 4, rw_ro); !ok {return false}

	hashes_resized, hashes_ok := gpu_ensure_storage_buffer(device, &cb.tile_hashes, &cb.tile_hash_cap_bytes, fine_tiles * 8, {.COMPUTE_STORAGE_WRITE})
	if !hashes_ok {return false}
	if hashes_resized {cb.cache_valid = false}

	paint_resized, paint_ok := gpu_ensure_storage_buffer(device, &cb.tile_paint_frame, &cb.paint_frame_cap_bytes, fine_tiles * 4, {.COMPUTE_STORAGE_WRITE, .GRAPHICS_STORAGE_READ})
	if !paint_ok {return false}
	if paint_resized {cb.cache_valid = false}

	if cb.indirect_args == nil {
		cb.indirect_args = SDL.CreateGPUBuffer(device, {
			usage = {.INDIRECT, .COMPUTE_STORAGE_WRITE},
			size  = 16,
		})
		if cb.indirect_args == nil {return false}
	}
	return true
}

@(private)
gpu_ensure_indirect_init_transfer :: proc(renderer: ^Renderer) -> bool {
	if renderer.gpu.indirect_init_transfer != nil {return true}
	device := renderer.gpu.device
	transfer := SDL.CreateGPUTransferBuffer(device, {usage = .UPLOAD, size = 16})
	if transfer == nil {return false}
	mapped := cast(^[4]u32)SDL.MapGPUTransferBuffer(device, transfer, false)
	if mapped == nil {
		SDL.ReleaseGPUTransferBuffer(device, transfer)
		return false
	}
	mapped^ = {0, 1, 1, 0}
	SDL.UnmapGPUTransferBuffer(device, transfer)
	renderer.gpu.indirect_init_transfer = transfer
	return true
}

@(private)
gpu_reset_indirect_args :: proc(renderer: ^Renderer, command_buffer: ^SDL.GPUCommandBuffer, cb: ^GPU_Compute_Pass_Buffers) -> bool {
	if !gpu_ensure_indirect_init_transfer(renderer) {return false}
	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	if copy_pass == nil {
		gpu_note_device_failure(renderer, "SDL_GPU: failed to begin indirect reset copy pass")
		return false
	}
	SDL.UploadToGPUBuffer(
		copy_pass,
		{transfer_buffer = renderer.gpu.indirect_init_transfer, offset = 0},
		{buffer = cb.indirect_args, offset = 0, size = 16},
		true,
	)
	SDL.EndGPUCopyPass(copy_pass)
	return true
}

@(private)
gpu_dispatch_painter_chunk :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	cb: ^GPU_Compute_Pass_Buffers,
	target: ^SDL.GPUTexture,
	width_px, height_px: u32,
	origin_px: [2]f32,
	clear_color: RGBA,
	chunk: ^GPU_Painter_Chunk,
	force_uncached: bool,
	is_continuation: bool,
	frame_seq: u32,
) -> bool {
	if !gpu_reset_indirect_args(renderer, command_buffer, cb) {return false}

	fine_x, fine_y, coarse_x, coarse_y := gpu_tile_counts(width_px, height_px)
	words_per_coarse := chunk.cmd_count > 0 ? (chunk.cmd_count + 31) / 32 : 0
	premul_clear := color_premultiply(clear_color)

	params := GPU_Bin_Params{
		dims          = {width_px, height_px, fine_x, fine_y},
		counts        = {coarse_x, coarse_y, chunk.cmd_count, words_per_coarse},
		flags         = {force_uncached ? 1 : 0, frame_seq, is_continuation ? 1 : 0, cb.cache_valid ? 1 : 0},
		clear_color   = premul_clear,
		origin        = {origin_px.x, origin_px.y, transmute(f32)chunk.cmd_start, 0},
		table_offsets = renderer.table_offsets,
	}

	cmd_buf := renderer.gpu.streams[.Commands].buffer

	if chunk.cmd_count > 0 {
		rw_coarse := SDL.GPUStorageBufferReadWriteBinding{buffer = cb.coarse_bitset, cycle = true}
		pass := SDL.BeginGPUComputePass(command_buffer, nil, 0, &rw_coarse, 1)
		if pass == nil {
			gpu_note_device_failure(renderer, "SDL_GPU: failed to begin coarse binning pass")
			return false
		}
		SDL.BindGPUComputePipeline(pass, renderer.gpu.bin_coarse_pipeline)
		SDL.BindGPUComputeStorageBuffers(pass, 0, &cmd_buf, 1)
		SDL.PushGPUComputeUniformData(command_buffer, 0, &params, u32(size_of(params)))
		SDL.DispatchGPUCompute(pass, words_per_coarse, coarse_x, coarse_y)
		SDL.EndGPUComputePass(pass)
	}

	{
		rw_fine := [6]SDL.GPUStorageBufferReadWriteBinding{
			{buffer = cb.tile_cmd_lists, cycle = true},
			{buffer = cb.tile_meta, cycle = true},
			{buffer = cb.tile_hashes, cycle = false},
			{buffer = cb.dirty_tiles, cycle = true},
			{buffer = cb.indirect_args, cycle = false},
			{buffer = cb.tile_paint_frame, cycle = false},
		}
		pass := SDL.BeginGPUComputePass(command_buffer, nil, 0, &rw_fine[0], len(rw_fine))
		if pass == nil {
			gpu_note_device_failure(renderer, "SDL_GPU: failed to begin fine binning pass")
			return false
		}
		SDL.BindGPUComputePipeline(pass, renderer.gpu.bin_fine_pipeline)
		ro_fine := [2]^SDL.GPUBuffer{cmd_buf, cb.coarse_bitset}
		SDL.BindGPUComputeStorageBuffers(pass, 0, &ro_fine[0], len(ro_fine))
		SDL.PushGPUComputeUniformData(command_buffer, 0, &params, u32(size_of(params)))
		SDL.DispatchGPUCompute(pass, fine_x, fine_y, 1)
		SDL.EndGPUComputePass(pass)
	}

	{
		rw_tex := SDL.GPUStorageTextureReadWriteBinding{
			texture   = target,
			mip_level = 0,
			layer     = 0,
			cycle     = false,
		}
		pass := SDL.BeginGPUComputePass(command_buffer, &rw_tex, 1, nil, 0)
		if pass == nil {
			gpu_note_device_failure(renderer, "SDL_GPU: failed to begin paint compute pass")
			return false
		}
		SDL.BindGPUComputePipeline(pass, renderer.gpu.paint_tiles_pipeline)

		sampler_bindings: [SAMPLER_SLOT_CAPACITY]SDL.GPUTextureSamplerBinding
		for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
			sampler_bindings[slot] = {
				texture = renderer.gpu.fallback_texture,
				sampler = renderer.atlas.sampler,
			}
		}
		for slot in 0 ..< chunk.texture_count {
			sampler_bindings[slot] = {
				texture = chunk.textures[slot],
				sampler = chunk.samplers[slot],
			}
		}
		SDL.BindGPUComputeSamplers(pass, 0, &sampler_bindings[0], SAMPLER_SLOT_CAPACITY)

		ro_paint := [6]^SDL.GPUBuffer{
			cmd_buf,
			renderer.gpu.streams[.Aux].buffer,
			cb.tile_cmd_lists,
			cb.tile_meta,
			cb.dirty_tiles,
			cb.coarse_bitset,
		}
		SDL.BindGPUComputeStorageBuffers(pass, 0, &ro_paint[0], len(ro_paint))
		SDL.PushGPUComputeUniformData(command_buffer, 0, &params, u32(size_of(params)))
		SDL.DispatchGPUComputeIndirect(pass, cb.indirect_args, 0)
		SDL.EndGPUComputePass(pass)
	}
	return true
}

@(private)
gpu_execute_frame_compute :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	paint_frame: ^Paint_Frame,
	width_px, height_px: u32,
	frame_hash: u64,
) -> (ran_main_compute: bool, ok: bool) {
	if !upload_frame_buffers(renderer, command_buffer, paint_frame.overlay_nodes[:]) {return false, false}

	if len(renderer.layer_plans) > 0 {
		max_layer_cmds: u32 = 1
		for &plan in renderer.layer_plans {
			for idx in plan.chunk_start ..< plan.chunk_start + plan.chunk_count {
				max_layer_cmds = max(max_layer_cmds, renderer.chunks[idx].cmd_count)
			}
		}
		for &plan in renderer.layer_plans {
			if plan.texture == nil {continue}
			if !gpu_ensure_compute_buffers(renderer, &renderer.layer_compute, plan.size_px.x, plan.size_px.y, max_layer_cmds) {
				return false, false
			}
			for chunk_off in 0 ..< plan.chunk_count {
				chunk := &renderer.chunks[plan.chunk_start + chunk_off]
				if !gpu_dispatch_painter_chunk(
					renderer, command_buffer, &renderer.layer_compute,
					plan.texture, plan.size_px.x, plan.size_px.y, plan.origin_px,
					plan.clear_color, chunk, true, chunk_off > 0, 1,
				) {return false, false}
			}
		}
	}

	main_chunks := renderer.main_chunk_start <= len(renderer.chunks) ? renderer.chunks[renderer.main_chunk_start:] : nil
	fine_x, fine_y, _, _ := gpu_tile_counts(width_px, height_px)
	tiles_total := fine_x * fine_y

	can_skip_whole_frame := renderer.main_compute.cache_valid &&
		renderer.main_compute.tile_paint_frame != nil &&
		!renderer.debug.force_uncached &&
		len(renderer.layer_plans) == 0 &&
		len(main_chunks) <= 1 &&
		!atlas_has_pending_upload(renderer) &&
		frame_hash == renderer.prev_frame_hash

	if can_skip_whole_frame {
		renderer.stats = {
			tiles_total         = tiles_total,
			tiles_cached        = tiles_total,
			commands_count      = u32(len(renderer.commands)),
			whole_frame_skipped = true,
			cache_hit_ratio     = 1.0,
		}
		return false, true
	}

	max_main_cmds: u32 = 1
	for &chunk in main_chunks {
		max_main_cmds = max(max_main_cmds, chunk.cmd_count)
	}
	if !gpu_ensure_compute_buffers(renderer, &renderer.main_compute, width_px, height_px, max_main_cmds) {
		return false, false
	}

	renderer.frame_seq += 1
	if renderer.frame_seq == 0 {renderer.frame_seq = 1}

	multi_chunk := len(main_chunks) > 1
	force_uncached := renderer.debug.force_uncached || multi_chunk || paint_frame.origin != {}
	origin_px := [2]f32{math.round(paint_frame.origin.x * paint_frame.pixel_density), math.round(paint_frame.origin.y * paint_frame.pixel_density)}
	if len(main_chunks) == 0 {
		empty_chunk := GPU_Painter_Chunk{}
		if !gpu_dispatch_painter_chunk(
			renderer, command_buffer, &renderer.main_compute,
			renderer.gpu.offscreen_texture, width_px, height_px, origin_px,
			paint_frame.clear_color, &empty_chunk, force_uncached, false, renderer.frame_seq,
		) {return false, false}
	} else {
		for &chunk, chunk_idx in main_chunks {
			if !gpu_dispatch_painter_chunk(
				renderer, command_buffer, &renderer.main_compute,
				renderer.gpu.offscreen_texture, width_px, height_px, origin_px,
				paint_frame.clear_color, &chunk, force_uncached, chunk_idx > 0, renderer.frame_seq,
			) {return false, false}
		}
	}

	renderer.main_compute.cache_valid = !multi_chunk
	renderer.prev_frame_hash = multi_chunk ? 0 : frame_hash
	return true, true
}

gpu_render :: proc(
	renderer: ^Renderer,
	paint_frame: ^Paint_Frame,
	rasterizer: Glyph_Rasterizer,
	reveal_window := false,
) -> Render_Result {
	scale := paint_frame.pixel_density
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
	atlas_begin_frame_stats(renderer)
	defer atlas_release_spill(renderer)
	defer clear(&renderer.chunks)
	defer clear(&renderer.layer_plans)

	gpu_poll_stats_ring(renderer)

	width_px, height_px := u32(width), u32(height)
	if !gpu_ensure_offscreen(renderer, width_px, height_px) {return .Failed}
	viewport := Clip_Rect{right = f32(width), bottom = f32(height)}
	if !gpu_collect_commands(renderer, paint_frame, viewport, scale, rasterizer) {return .Failed}
	renderer.last_chunks_count = u64(len(renderer.chunks))

	frame_hash := gpu_compute_frame_hash(renderer, color_premultiply(paint_frame.clear_color), width_px, height_px)

	command_buffer := SDL.AcquireGPUCommandBuffer(renderer.gpu.device)
	if command_buffer == nil {
		gpu_note_device_failure(renderer, "SDL_GPU: repeated command buffer acquisition failures")
		if !renderer.gpu.device_lost {
			log_warning("SDL_GPU: failed to acquire a command buffer", sdl_error(), "the frame is skipped and acquisition is retried")
		}
		return .Failed
	}
	submitted := false
	defer if !submitted {
		// The command buffer may have recorded writes that cached scene and layer data rely on.
		gpu_invalidate_paint_cache(renderer)
		if !SDL.CancelGPUCommandBuffer(command_buffer) {
			gpu_mark_device_lost(renderer, "SDL_GPU: failed to cancel a command buffer", "the device is rebuilt before the next frame")
		}
		if len(renderer.layer_plans) > 0 {gpu_release_layer_cache(renderer)}
	}

	ran_main_compute, compute_ok := gpu_execute_frame_compute(renderer, command_buffer, paint_frame, width_px, height_px, frame_hash)
	if !compute_ok {return .Failed}

	stats_slot: ^GPU_Stats_Readback
	if ran_main_compute {
		stats_slot = gpu_acquire_stats_slot(renderer)
		if stats_slot != nil {
			copy_pass := SDL.BeginGPUCopyPass(command_buffer)
			if copy_pass != nil {
				SDL.DownloadFromGPUBuffer(
					copy_pass,
					{buffer = renderer.main_compute.indirect_args, offset = 0, size = 16},
					{transfer_buffer = stats_slot.transfer, offset = 0},
				)
				SDL.EndGPUCopyPass(copy_pass)
			} else {
				stats_slot = nil
			}
		}
	}

	if reveal_window && .HIDDEN in SDL.GetWindowFlags(renderer.gpu.window) && !SDL.ShowWindow(renderer.gpu.window) {
		log_error("SDL: failed to show the first frame", sdl_error(), "check the window and video driver")
		return .Failed
	}

	swapchain_texture: ^SDL.GPUTexture
	low_latency := gpu_low_latency_active(renderer)
	acquire := low_latency ? SDL.AcquireGPUSwapchainTexture : SDL.WaitAndAcquireGPUSwapchainTexture
	acquired := acquire(command_buffer, renderer.gpu.window, &swapchain_texture, nil, nil)
	if !acquired {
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
		if low_latency {return .Swapchain_Busy}
		return .Skipped_Transient
	}

	presented := gpu_present_scene(renderer, command_buffer, swapchain_texture)
	submitted = true
	if stats_slot != nil {
		fence := SDL.SubmitGPUCommandBufferAndAcquireFence(command_buffer)
		if fence == nil {
			gpu_mark_device_lost(renderer,
				"SDL_GPU: failed to submit the command buffer",
				"the device is in an error state; it is rebuilt before the next frame",
			)
			return .Failed
		}
		fine_x, fine_y, _, _ := gpu_tile_counts(width_px, height_px)
		stats_slot.fence = fence
		stats_slot.tiles_total = fine_x * fine_y
		stats_slot.commands_count = u32(len(renderer.commands))
		stats_slot.active = true
	} else if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		gpu_mark_device_lost(renderer,
			"SDL_GPU: failed to submit the command buffer",
			"the device is in an error state; it is rebuilt before the next frame",
		)
		return .Failed
	}
	renderer.submitted_frames += 1
	gpu_reclaim_image_tiles(renderer)
	gpu_prune_layer_cache(renderer)
	if presented {
		renderer.acquire_failures = 0
	}
	for &page in renderer.atlas.pages {page.dirty = false}
	atlas_finalize_frame_stats(renderer)
	return presented ? .Presented : .Failed
}

@(private)
gpu_render_offscreen_impl :: proc(
	renderer: ^Renderer,
	paint_frame: ^Paint_Frame,
	rasterizer: Glyph_Rasterizer,
	out_rgba: []u8,
) -> (stats: Painter_Stats, collect_us: f64, gpu_us: f64, ok: bool) {
	scale := paint_frame.pixel_density
	if !gpu_available(renderer) || !(scale > 0) || math.is_inf(scale) {return {}, 0, 0, false}
	width_px := u32(math.round(paint_frame.viewport.x * scale))
	height_px := u32(math.round(paint_frame.viewport.y * scale))
	if width_px == 0 || height_px == 0 {
		w, h: i32
		if !SDL.GetWindowSizeInPixels(renderer.gpu.window, &w, &h) || w <= 0 || h <= 0 {return {}, 0, 0, false}
		width_px, height_px = u32(w), u32(h)
	}
	want_pixels := len(out_rgba) > 0
	pixel_bytes := int(width_px) * int(height_px) * 4
	if want_pixels && len(out_rgba) < pixel_bytes {return {}, 0, 0, false}

	renderer.atlas.frame_index += 1
	atlas_begin_frame_stats(renderer)
	defer atlas_release_spill(renderer)
	defer clear(&renderer.chunks)
	defer clear(&renderer.layer_plans)

	if !gpu_ensure_offscreen(renderer, width_px, height_px) {return {}, 0, 0, false}
	viewport := Clip_Rect{right = f32(width_px), bottom = f32(height_px)}

	t_collect := time.tick_now()
	if !gpu_collect_commands(renderer, paint_frame, viewport, scale, rasterizer) {return {}, 0, 0, false}
	renderer.last_chunks_count = u64(len(renderer.chunks))
	frame_hash := gpu_compute_frame_hash(renderer, color_premultiply(paint_frame.clear_color), width_px, height_px)
	collect_us = f64(time.tick_since(t_collect)) / 1000.0

	t_gpu := time.tick_now()
	command_buffer := SDL.AcquireGPUCommandBuffer(renderer.gpu.device)
	if command_buffer == nil {return {}, collect_us, 0, false}
	submitted := false
	defer if !submitted { _ = SDL.CancelGPUCommandBuffer(command_buffer) }

	ran_main_compute, compute_ok := gpu_execute_frame_compute(renderer, command_buffer, paint_frame, width_px, height_px, frame_hash)
	if !compute_ok {return {}, collect_us, 0, false}

	device := renderer.gpu.device
	pixel_transfer: ^SDL.GPUTransferBuffer
	if want_pixels {
		pixel_transfer = SDL.CreateGPUTransferBuffer(device, {usage = .DOWNLOAD, size = u32(pixel_bytes)})
		if pixel_transfer == nil {return {}, collect_us, 0, false}
	}
	defer if pixel_transfer != nil {SDL.ReleaseGPUTransferBuffer(device, pixel_transfer)}

	args_transfer := SDL.CreateGPUTransferBuffer(device, {usage = .DOWNLOAD, size = 16})
	if args_transfer == nil {return {}, collect_us, 0, false}
	defer SDL.ReleaseGPUTransferBuffer(device, args_transfer)

	if want_pixels || ran_main_compute {
		copy_pass := SDL.BeginGPUCopyPass(command_buffer)
		if copy_pass == nil {return {}, collect_us, 0, false}
		if want_pixels {
			SDL.DownloadFromGPUTexture(
				copy_pass,
				{texture = renderer.gpu.offscreen_texture, w = width_px, h = height_px, d = 1},
				{transfer_buffer = pixel_transfer, offset = 0, pixels_per_row = width_px, rows_per_layer = height_px},
			)
		}
		if ran_main_compute {
			SDL.DownloadFromGPUBuffer(
				copy_pass,
				{buffer = renderer.main_compute.indirect_args, offset = 0, size = 16},
				{transfer_buffer = args_transfer, offset = 0},
			)
		}
		SDL.EndGPUCopyPass(copy_pass)
	}

	submitted = true
	fence := SDL.SubmitGPUCommandBufferAndAcquireFence(command_buffer)
	if fence == nil {return {}, collect_us, 0, false}
	defer SDL.ReleaseGPUFence(device, fence)
	if !SDL.WaitForGPUFences(device, true, &fence, 1) {return {}, collect_us, 0, false}
	gpu_us = f64(time.tick_since(t_gpu)) / 1000.0

	if want_pixels {
		mapped_px := SDL.MapGPUTransferBuffer(device, pixel_transfer, false)
		if mapped_px == nil {return {}, collect_us, gpu_us, false}
		mem.copy(raw_data(out_rgba), mapped_px, pixel_bytes)
		SDL.UnmapGPUTransferBuffer(device, pixel_transfer)
	}

	if ran_main_compute {
		mapped_args := cast(^[4]u32)SDL.MapGPUTransferBuffer(device, args_transfer, false)
		if mapped_args == nil {return {}, collect_us, gpu_us, false}
		fine_x, fine_y, _, _ := gpu_tile_counts(width_px, height_px)
		tiles_total := fine_x * fine_y
		painted := min(mapped_args[0], tiles_total)
		overflows := mapped_args[3]
		SDL.UnmapGPUTransferBuffer(device, args_transfer)
		renderer.stats = {
			tiles_total         = tiles_total,
			tiles_painted       = painted,
			tiles_cached        = tiles_total - painted,
			tile_overflows      = overflows,
			commands_count      = u32(len(renderer.commands)),
			whole_frame_skipped = false,
			cache_hit_ratio     = tiles_total > 0 ? f32(tiles_total - painted) / f32(tiles_total) : 1.0,
		}
	}

	renderer.submitted_frames += 1
	gpu_reclaim_image_tiles(renderer)
	gpu_prune_layer_cache(renderer)
	for &page in renderer.atlas.pages {page.dirty = false}
	atlas_finalize_frame_stats(renderer)
	return renderer.stats, collect_us, gpu_us, true
}

gpu_render_offscreen :: proc(
	renderer: ^Renderer,
	paint_frame: ^Paint_Frame,
	rasterizer: Glyph_Rasterizer,
) -> (stats: Painter_Stats, collect_us: f64, gpu_us: f64, ok: bool) {
	return gpu_render_offscreen_impl(renderer, paint_frame, rasterizer, nil)
}

gpu_render_to_pixels :: proc(
	renderer: ^Renderer,
	paint_frame: ^Paint_Frame,
	rasterizer: Glyph_Rasterizer,
	out_rgba: []u8,
) -> (Painter_Stats, bool) {
	if len(out_rgba) == 0 {return {}, false}
	stats, _, _, ok := gpu_render_offscreen_impl(renderer, paint_frame, rasterizer, out_rgba)
	return stats, ok
}

@(private)
pack_aux_tables :: proc(renderer: ^Renderer, overlays: []Paint_Overlay_Node) -> bool {
	poly_vec4s := (len(renderer.polyline_points) + 1) / 2
	total_vec4s := u64(len(renderer.aux)) +
	               u64(len(renderer.gradients)) * 6 +
	               u64(len(overlays)) * 2 +
	               u64(len(renderer.clips)) * 3 +
	               u64(poly_vec4s)
	if total_vec4s > u64(GPU_STORAGE_BUFFER_BYTES_MAX / size_of([4]f32)) {
		log_error("SDL_GPU: packed aux tables exceed portable storage buffer range", "frame rejected", "")
		return false
	}
	clear(&renderer.aux_upload)
	if _, err := append(&renderer.aux_upload, ..renderer.aux[:]); err != nil {return false}

	grad_off := u32(len(renderer.aux_upload))
	for g in renderer.gradients {
		if _, err := append(&renderer.aux_upload, g.colors[0], g.colors[1], g.colors[2], g.colors[3], g.offsets, g.axis); err != nil {return false}
	}

	overlay_off := u32(len(renderer.aux_upload))
	for node in overlays {
		links := [4]f32{transmute(f32)node.parent, transmute(f32)node.gradient, 0, 0}
		if _, err := append(&renderer.aux_upload, links, node.tint); err != nil {return false}
	}

	clip_off := u32(len(renderer.aux_upload))
	for c in renderer.clips {
		meta := [4]f32{transmute(f32)c.meta[0], 0, 0, 0}
		if _, err := append(&renderer.aux_upload, c.bounds, c.radii, meta); err != nil {return false}
	}

	poly_off := u32(len(renderer.aux_upload))
	for idx := 0; idx < len(renderer.polyline_points); idx += 2 {
		p0 := renderer.polyline_points[idx]
		p1 := idx + 1 < len(renderer.polyline_points) ? renderer.polyline_points[idx + 1] : [2]f32{}
		if _, err := append(&renderer.aux_upload, [4]f32{p0.x, p0.y, p1.x, p1.y}); err != nil {return false}
	}

	renderer.table_offsets = {grad_off, overlay_off, clip_off, poly_off}
	return true
}

@(private)
upload_frame_buffers :: proc(renderer: ^Renderer, command_buffer: ^SDL.GPUCommandBuffer,
	overlays: []Paint_Overlay_Node) -> bool {
	if !pack_aux_tables(renderer, overlays) {return false}
	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	if copy_pass == nil {
		log_error("SDL_GPU: failed to begin the upload pass", sdl_error(), "")
		gpu_note_device_failure(renderer, "SDL_GPU: repeated upload copy pass failures")
		return false
	}
	defer SDL.EndGPUCopyPass(copy_pass)
	if !atlas_upload(renderer, copy_pass) {return false}
	return gpu_upload_stream(renderer, copy_pass, .Commands, renderer.commands[:]) &&
	       gpu_upload_stream(renderer, copy_pass, .Aux, renderer.aux_upload[:])
}

@(private)
gpu_present_scene :: proc(
	renderer: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
) -> bool {
	if renderer.main_compute.tile_paint_frame == nil {
		return false
	}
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

	fine_x, fine_y, _, _ := gpu_tile_counts(renderer.gpu.offscreen_width_px, renderer.gpu.offscreen_height_px)
	present_params := GPU_Present_Params{
		info = {
			fine_x,
			fine_y,
			renderer.frame_seq,
			renderer.debug.highlight_dirty_tiles ? 1 : 0,
		},
	}

	SDL.BindGPUGraphicsPipeline(render_pass, renderer.gpu.present_pipeline)
	binding := SDL.GPUTextureSamplerBinding{
		texture = renderer.gpu.offscreen_texture,
		sampler = renderer.gpu.present_sampler,
	}
	SDL.BindGPUFragmentSamplers(render_pass, 0, &binding, 1)
	paint_frame_buf := renderer.main_compute.tile_paint_frame
	SDL.BindGPUFragmentStorageBuffers(render_pass, 0, &paint_frame_buf, 1)
	SDL.PushGPUFragmentUniformData(command_buffer, 0, &present_params, u32(size_of(present_params)))
	SDL.DrawGPUPrimitives(render_pass, PRESENT_VERTEX_COUNT, 1, 0, 0)
	SDL.EndGPURenderPass(render_pass)
	return true
}

@(private)
gpu_offscreen_usage :: proc(renderer: ^Renderer) -> SDL.GPUTextureUsageFlags {
	if renderer.gpu.offscreen_simultaneous_rw {
		return {.SAMPLER, .COMPUTE_STORAGE_SIMULTANEOUS_READ_WRITE}
	}
	return {.SAMPLER, .COMPUTE_STORAGE_WRITE}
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
		usage                = gpu_offscreen_usage(renderer),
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
			"R8G8B8A8_UNORM as a compute storage texture and sampler is required",
		)
		gpu_note_device_failure(renderer, "SDL_GPU: repeated scene texture allocation failures")
		return false
	}
	if renderer.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, renderer.gpu.offscreen_texture)
	}
	gpu_release_layer_cache(renderer)
	renderer.main_compute.cache_valid = false
	renderer.prev_frame_hash = 0
	renderer.gpu.offscreen_texture = texture
	renderer.gpu.offscreen_width_px = width_px
	renderer.gpu.offscreen_height_px = height_px
	return true
}

SCENE_COLOR_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM

BIN_COARSE_SPIRV       :: #load("shaders/bin_coarse.comp.spv")
BIN_FINE_SPIRV         :: #load("shaders/bin_fine.comp.spv")
PAINT_TILES_SPIRV      :: #load("shaders/paint_tiles.comp.spv")
PRESENT_VERTEX_SPIRV   :: #load("shaders/present.vert.spv")
PRESENT_FRAGMENT_SPIRV :: #load("shaders/present.frag.spv")

@(private)
gpu_create_compute_pipelines :: proc(renderer: ^Renderer) -> bool {
	device := renderer.gpu.device
	renderer.gpu.bin_coarse_pipeline = SDL.CreateGPUComputePipeline(device, {
		code_size                     = uint(len(BIN_COARSE_SPIRV)),
		code                          = raw_data(BIN_COARSE_SPIRV),
		entrypoint                    = "main",
		format                        = {.SPIRV},
		num_readonly_storage_buffers  = 1,
		num_readwrite_storage_buffers = 1,
		num_uniform_buffers           = 1,
		threadcount_x                 = 32,
		threadcount_y                 = 1,
		threadcount_z                 = 1,
	})
	if renderer.gpu.bin_coarse_pipeline == nil {
		log_error("SDL_GPU: failed to create bin_coarse compute pipeline", sdl_error(), "run nu shaders.nu")
		return false
	}

	renderer.gpu.bin_fine_pipeline = SDL.CreateGPUComputePipeline(device, {
		code_size                     = uint(len(BIN_FINE_SPIRV)),
		code                          = raw_data(BIN_FINE_SPIRV),
		entrypoint                    = "main",
		format                        = {.SPIRV},
		num_readonly_storage_buffers  = 2,
		num_readwrite_storage_buffers = 6,
		num_uniform_buffers           = 1,
		threadcount_x                 = 64,
		threadcount_y                 = 1,
		threadcount_z                 = 1,
	})
	if renderer.gpu.bin_fine_pipeline == nil {
		log_error("SDL_GPU: failed to create bin_fine compute pipeline", sdl_error(), "run nu shaders.nu")
		return false
	}

	renderer.gpu.paint_tiles_pipeline = SDL.CreateGPUComputePipeline(device, {
		code_size                      = uint(len(PAINT_TILES_SPIRV)),
		code                           = raw_data(PAINT_TILES_SPIRV),
		entrypoint                     = "main",
		format                         = {.SPIRV},
		num_samplers                   = SAMPLER_SLOT_CAPACITY,
		num_readonly_storage_buffers   = 6,
		num_readwrite_storage_textures = 1,
		num_uniform_buffers            = 1,
		threadcount_x                  = TILE_SIZE,
		threadcount_y                  = TILE_SIZE,
		threadcount_z                  = 1,
	})
	if renderer.gpu.paint_tiles_pipeline == nil {
		log_error("SDL_GPU: failed to create paint_tiles compute pipeline", sdl_error(), "run nu shaders.nu")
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
		code_size           = uint(len(PRESENT_FRAGMENT_SPIRV)),
		code                = raw_data(PRESENT_FRAGMENT_SPIRV),
		entrypoint          = "main",
		format              = {.SPIRV},
		stage               = .FRAGMENT,
		num_samplers        = 1,
		num_storage_buffers = 1,
		num_uniform_buffers = 1,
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
gpu_upload_stream :: proc(renderer: ^Renderer, copy_pass: ^SDL.GPUCopyPass, kind: GPU_Frame_Stream, values: []$T) -> bool {
	limit := u64(GPU_STORAGE_BUFFER_BYTES_MAX)
	count := max(len(values), 1)
	element_bytes := size_of(T)
	if u64(count) > min(limit, u64(max(int))) / u64(element_bytes) {
		log_error(fmt.tprintf("SDL_GPU: invalid %v buffer size", kind), "the upload exceeds the supported buffer range", "")
		return false
	}
	required := u32(count * element_bytes)
	device := renderer.gpu.device
	stream := &renderer.gpu.streams[kind]
	if required > stream.capacity_bytes {
		min_capacity := u64(kind == .Commands ? GPU_INSTANCE_BUFFER_INITIAL_BYTES : GPU_STORAGE_BUFFER_INITIAL_BYTES)
		capacity := u32(min(limit, max(u64(required), max(u64(stream.capacity_bytes) * 2, min_capacity))))
		usage := SDL.GPUBufferUsageFlags{.COMPUTE_STORAGE_READ}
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
	if len(values) == 0 {
		mem.zero(mapped, int(required))
	} else {
		mem.copy(mapped, raw_data(values), int(required))
	}
	SDL.UnmapGPUTransferBuffer(device, stream.transfer)
	SDL.UploadToGPUBuffer(copy_pass, {transfer_buffer = stream.transfer}, {buffer = stream.buffer, size = required}, true)
	return true
}

@(private)
gpu_release_layer_cache :: proc(renderer: ^Renderer) {
	if renderer == nil {return}
	for _, entry in renderer.layer_cache {
		if renderer.gpu.device != nil && entry.texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture)
		}
	}
	clear(&renderer.layer_cache)
}

@(private)
gpu_prune_layer_cache :: proc(renderer: ^Renderer) {
	if renderer == nil || len(renderer.layer_cache) == 0 || renderer.gpu.device == nil {return}
	stale: [32]u64
	stale_count := 0
	for key, entry in renderer.layer_cache {
		if renderer.submitted_frames > entry.last_used_frame + 120 {
			stale[stale_count] = key
			stale_count += 1
			if stale_count == len(stale) {break}
		}
	}
	for i in 0 ..< stale_count {
		key := stale[i]
		if entry, ok := renderer.layer_cache[key]; ok {
			if entry.texture != nil {
				SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture)
			}
			delete_key(&renderer.layer_cache, key)
		}
	}
}

gpu_layer_cached :: proc(renderer: ^Renderer, key: u64, width_px, height_px: u32) -> bool {
	if renderer == nil || key == 0 || width_px == 0 || height_px == 0 {return false}
	entry, ok := renderer.layer_cache[key]
	return ok && entry.texture != nil && entry.width_px == width_px && entry.height_px == height_px
}

@(private)
gpu_ensure_layer_texture :: proc(renderer: ^Renderer, key: u64, width_px, height_px: u32) -> ^SDL.GPUTexture {
	if renderer == nil || renderer.gpu.device == nil || key == 0 || width_px == 0 || height_px == 0 {return nil}
	prev_rev: u32
	if entry, ok := &renderer.layer_cache[key]; ok {
		prev_rev = entry.revision
		if entry.texture != nil && entry.width_px == width_px && entry.height_px == height_px {
			entry.last_used_frame = renderer.submitted_frames
			return entry.texture
		}
		if entry.texture != nil {
			SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture)
			entry.texture = nil
		}
	}
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = SCENE_COLOR_FORMAT,
		usage                = gpu_offscreen_usage(renderer),
		width                = width_px,
		height               = height_px,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error("SDL_GPU: could not allocate offscreen layer texture", sdl_error(), "")
		return nil
	}
	renderer.layer_cache[key] = {
		texture         = texture,
		width_px        = width_px,
		height_px       = height_px,
		last_used_frame = renderer.submitted_frames,
		revision        = prev_rev,
	}
	return texture
}

@(private)
hash_mix_u32 :: proc(h, k: u32) -> u32 {
	v := k * 0xcc9e2d51
	v = (v << 15) | (v >> 17)
	v *= 0x1b873593
	r := h ~ v
	r = (r << 13) | (r >> 19)
	return r * 5 + 0xe6546b64
}

@(private)
hash_words :: proc(seed: u32, words: []u32) -> u32 {
	h := seed
	for w in words {
		h = hash_mix_u32(h, w)
	}
	return h
}

@(private)
pack_half2 :: proc(a, b: f32) -> f32 {
	lo := u32(transmute(u16)f16(a))
	hi := u32(transmute(u16)f16(b))
	return transmute(f32)(lo | (hi << 16))
}

@(private)
clip_pixel_bbox :: proc(rect: SDL.FRect, clip: Clip_Rect) -> ([4]f32, bool) {
	if !is_finite_frect(rect) || !is_finite_clip(clip) || !(rect.w > 0 && rect.h > 0) {
		return {}, false
	}
	x0 := max(rect.x, clip.left)
	y0 := max(rect.y, clip.top)
	x1 := min(rect.x + rect.w, clip.right)
	y1 := min(rect.y + rect.h, clip.bottom)
	if !(x1 > x0 && y1 > y0) {
		return {}, false
	}
	return {x0, y0, x1, y1}, true
}

@(private)
bbox_union :: proc(a, b: [4]f32) -> [4]f32 {
	return {min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])}
}

@(private)
gpu_cmd_meta :: proc(kind, flags, tex_slot, csg_op: u32) -> u32 {
	return (kind & 0xFF) | ((flags & 0xFF) << 8) | ((tex_slot & 0xFF) << 16) | ((csg_op & 0xFF) << 24)
}

@(private)
gpu_command_dep_hash :: proc(
	renderer: ^Renderer,
	clip_index, overlay_index, grad_idx, aux_start, aux_count, tex_revision: u32,
	poly_start: u32 = 0,
	poly_count: u32 = 0,
) -> u32 {
	h := u32(0x811c9dc5)
	if clip_index > 0 && int(clip_index) <= len(renderer.clip_hashes) {
		h = hash_mix_u32(h, renderer.clip_hashes[clip_index - 1])
	}
	if overlay_index > 0 && int(overlay_index) <= len(renderer.overlay_hashes) {
		h = hash_mix_u32(h, renderer.overlay_hashes[overlay_index - 1])
	}
	if grad_idx > 0 && int(grad_idx) < len(renderer.gradient_hashes) {
		h = hash_mix_u32(h, renderer.gradient_hashes[grad_idx])
	}
	if aux_count > 0 && int(aux_start + aux_count) <= len(renderer.aux) {
		words := slice.reinterpret([]u32, mem.slice_to_bytes(renderer.aux[aux_start : aux_start + aux_count]))
		h = hash_words(h, words)
	}
	if poly_count > 0 && int(poly_start + poly_count) <= len(renderer.polyline_points) {
		words := slice.reinterpret([]u32, mem.slice_to_bytes(renderer.polyline_points[poly_start : poly_start + poly_count]))
		h = hash_words(h, words)
	}
	if tex_revision != 0 {
		h = hash_mix_u32(h, tex_revision)
	}
	return h
}

@(private)
gpu_push_aux :: proc(renderer: ^Renderer, values: ..[4]f32) -> (u32, bool) {
	if u64(len(renderer.aux)) + u64(len(values)) > u64(GPU_STORAGE_BUFFER_BYTES_MAX / size_of([4]f32)) {
		log_error("SDL_GPU: aux table exceeds storage buffer range", "frame rejected", "")
		return 0, false
	}
	offset := u32(len(renderer.aux))
	for v in values {
		if _, err := append(&renderer.aux, v); err != nil {
			log_error("SDL_GPU: could not allocate aux data", "frame rejected", "")
			return 0, false
		}
	}
	return offset, true
}

@(private)
gpu_begin_chunk :: proc(renderer: ^Renderer) -> bool {
	if _, err := append(&renderer.chunks, GPU_Painter_Chunk{cmd_start = u32(len(renderer.commands))}); err != nil {
		log_error("SDL_GPU: could not allocate a painter chunk", "frame rejected", "")
		return false
	}
	return true
}

@(private)
gpu_chunk_sampler_slot :: proc(
	renderer: ^Renderer,
	texture: ^SDL.GPUTexture,
	sampler: ^SDL.GPUSampler,
) -> (u32, bool) {
	if texture == nil || sampler == nil {
		log_error("SDL_GPU: could not bind a texture", "missing texture or sampler", "frame rejected")
		return 0, false
	}
	chunk := &renderer.chunks[len(renderer.chunks) - 1]
	for slot in 0 ..< chunk.texture_count {
		if chunk.textures[slot] == texture && chunk.samplers[slot] == sampler {return slot, true}
	}
	if chunk.texture_count == SAMPLER_SLOT_CAPACITY {
		if !gpu_begin_chunk(renderer) {return 0, false}
		chunk = &renderer.chunks[len(renderer.chunks) - 1]
	}
	chunk.textures[chunk.texture_count] = texture
	chunk.samplers[chunk.texture_count] = sampler
	chunk.texture_count += 1
	return chunk.texture_count - 1, true
}

@(private)
gpu_append_command :: proc(renderer: ^Renderer, cmd: GPU_Command) -> bool {
	if u64(len(renderer.commands)) >= u64(GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Command)) {
		log_error("SDL_GPU: commands exceed the portable storage-buffer range", "frame rejected", "")
		return false
	}
	if _, err := append(&renderer.commands, cmd); err != nil {
		log_error("SDL_GPU: could not allocate a paint command", "frame rejected", "")
		return false
	}
	renderer.chunks[len(renderer.chunks) - 1].cmd_count += 1
	return true
}

@(private)
Collect_Barrier_Frame :: struct {
	begin_cmd_idx: int,
	opacity:       f32,
	clip_index:    u32,
	overlay_index: u32,
}

@(private)
gpu_collect_command_list :: proc(
	renderer: ^Renderer,
	frame: ^Paint_Frame,
	commands: []Render_Command,
	viewport: Clip_Rect,
	scale: f32,
	rasterizer: Glyph_Rasterizer,
) -> bool {
	barrier_stack: [16]Collect_Barrier_Frame
	barrier_depth := 0

	in_shape_group := false
	group_begin_idx := 0
	group_bbox: [4]f32
	group_member_count: u32 = 0
	group_clip_index: u32 = 0
	group_overlay_index: u32 = 0

	for i := 0; i < len(commands); i += 1 {
		command := &commands[i]
		if !is_finite_clip(command.clip) {continue}
		clip := Clip_Rect{
			max(viewport.left, math.round(command.clip.left * scale)),
			max(viewport.top, math.round(command.clip.top * scale)),
			min(viewport.right, math.round(command.clip.right * scale)),
			min(viewport.bottom, math.round(command.clip.bottom * scale)),
		}
		if clip_rect_empty(clip) {continue}

		#partial switch data in command.data {
		case Paint_Alpha_Barrier_Begin:
			if barrier_depth < len(barrier_stack) {
				barrier_stack[barrier_depth] = {
					begin_cmd_idx = len(renderer.commands),
					opacity       = clamp(data.opacity, 0, 1),
					clip_index    = command.clip_index,
					overlay_index = command.overlay_index,
				}
				barrier_depth += 1
				if !gpu_append_command(renderer, GPU_Command{
					meta = {gpu_cmd_meta(CMD_ALPHA_BARRIER_BEGIN, 0, 0, 0), 0, 0, 0},
					p0   = {clamp(data.opacity, 0, 1), 0, 0, 0},
				}) {return false}
			}
			continue

		case Paint_Alpha_Barrier_End:
			if barrier_depth > 0 {
				barrier_depth -= 1
				b := barrier_stack[barrier_depth]
				chunk := &renderer.chunks[len(renderer.chunks) - 1]
				if len(renderer.commands) <= b.begin_cmd_idx + 1 {
					removed := u32(len(renderer.commands) - b.begin_cmd_idx)
					resize(&renderer.commands, b.begin_cmd_idx)
					if chunk.cmd_count >= removed {
						chunk.cmd_count -= removed
					} else {
						chunk.cmd_count = 0
					}
					continue
				}
				first := renderer.commands[b.begin_cmd_idx + 1]
				ub := first.bbox
				for ci in b.begin_cmd_idx + 2 ..< len(renderer.commands) {
					ub = bbox_union(ub, renderer.commands[ci].bbox)
				}
				renderer.commands[b.begin_cmd_idx].bbox = ub
				if !gpu_append_command(renderer, GPU_Command{
					bbox = ub,
					meta = {gpu_cmd_meta(CMD_ALPHA_BARRIER_END, 0, 0, 0), 0, 0, 0},
					p0   = {b.opacity, 0, 0, 0},
				}) {return false}
			}
			continue

		case Paint_Shape_Group_Begin:
			rect := device_pixel_rect(command.bounds, scale)
			bb, visible := clip_pixel_bbox(rect, clip)
			if !visible {
				// Skip entire shape group until matching End.
				for i + 1 < len(commands) {
					i += 1
					if _, is_end := commands[i].data.(Paint_Shape_Group_End); is_end {break}
				}
				continue
			}
			in_shape_group = true
			group_begin_idx = len(renderer.commands)
			group_bbox = bb
			group_member_count = 0
			group_clip_index = command.clip_index
			group_overlay_index = command.overlay_index
			if !gpu_append_command(renderer, GPU_Command{
				bbox = bb,
				meta = {gpu_cmd_meta(CMD_SHAPE_GROUP_BEGIN, 0, 0, 0), 0, 0, 0},
			}) {return false}
			continue

		case Paint_Shape_Group_End:
			if !in_shape_group {continue}
			in_shape_group = false
			chunk := &renderer.chunks[len(renderer.chunks) - 1]
			if group_member_count == 0 {
				removed := u32(len(renderer.commands) - group_begin_idx)
				resize(&renderer.commands, group_begin_idx)
				if chunk.cmd_count >= removed {
					chunk.cmd_count -= removed
				} else {
					chunk.cmd_count = 0
				}
				continue
			}
			renderer.commands[group_begin_idx].p0[0] = transmute(f32)group_member_count
			style := data.style
			outline_w := sanitize_non_neg_scaled(style.outline_width, scale)
			outline_off := is_finite_f32(style.outline_offset) ? style.outline_offset * scale : 0
			outer_glow_r := sanitize_non_neg_scaled(style.outer_glow_radius, scale)
			inner_glow_r := sanitize_non_neg_scaled(style.inner_glow_radius, scale)
			sh_off_x := is_finite_f32(style.shadow_offset.x) ? style.shadow_offset.x * scale : 0
			sh_off_y := is_finite_f32(style.shadow_offset.y) ? style.shadow_offset.y * scale : 0
			sh_blur := sanitize_non_neg_scaled(style.shadow_blur, scale)
			sh_spread := is_finite_f32(style.shadow_spread) ? style.shadow_spread * scale : 0

			style_off, aux_ok := gpu_push_aux(renderer,
				style.fill.solid,
				style.outline_color.solid,
				style.outer_glow_color,
				style.inner_glow_color,
				style.shadow_color,
				{outline_w, outline_off, outer_glow_r, inner_glow_r},
				{sh_off_x, sh_off_y, sh_blur, sh_spread},
				{transmute(f32)style.fill.gradient, transmute(f32)style.outline_color.gradient, 0, 0},
			)
			if !aux_ok {return false}
			dep := gpu_command_dep_hash(renderer, group_clip_index, group_overlay_index, style.fill.gradient, style_off, 8, 0)
			if style.outline_color.gradient > 0 && int(style.outline_color.gradient) < len(renderer.gradient_hashes) {
				dep = hash_mix_u32(dep, renderer.gradient_hashes[style.outline_color.gradient])
			}
			if !gpu_append_command(renderer, GPU_Command{
				bbox = group_bbox,
				meta = {
					gpu_cmd_meta(CMD_SHAPE_GROUP_END, CMD_FLAG_HAS_AUX, 0, 0),
					(group_clip_index & 0xFFFF) | ((group_overlay_index & 0xFFFF) << 16),
					style_off,
					dep,
				},
				p0   = {transmute(f32)group_member_count, 0, 0, 0},
			}) {return false}
			continue
		}

		if in_shape_group {
			ok, emitted := gpu_collect_group_member(renderer, command, group_bbox, scale)
			if !ok {return false}
			if emitted {group_member_count += 1}
			continue
		}

		if !gpu_collect_primitive(renderer, frame, command, clip, scale, rasterizer) {return false}
	}
	return true
}

@(private)
gpu_collect_commands :: proc(
	renderer: ^Renderer, frame: ^Paint_Frame, viewport: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer,
) -> bool {
	if len(frame.gradients) >= GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Gradient) ||
	   len(frame.overlay_nodes) > GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Overlay) ||
	   len(frame.clip_nodes) > GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Clip) ||
	   len(frame.polyline_points) > GPU_POLYLINE_POINTS_MAX {
		log_error("SDL_GPU: paint tables exceed the portable storage-buffer range", "frame rejected", "")
		return false
	}
	clear(&renderer.commands)
	clear(&renderer.aux)
	clear(&renderer.chunks)
	clear(&renderer.polyline_points)
	clear(&renderer.layer_plans)
	renderer.main_chunk_start = 0

	if !gpu_prepare_gradients(renderer, frame.gradients[:], scale) ||
	   !gpu_prepare_clips(renderer, frame.clip_nodes[:], scale) ||
	   !gpu_prepare_overlays(renderer, frame.overlay_nodes[:]) {return false}

	if len(frame.layer_passes) > 0 && renderer.gpu.device != nil {
		for pass in frame.layer_passes {
			if u64(pass.command_start) + u64(pass.command_count) > u64(len(frame.layer_commands)) {
				log_error("SDL_GPU: layer pass range exceeds layer command buffer", "frame rejected", "")
				return false
			}
			w_px := max(u32(math.ceil(max(pass.size.x, 1) * scale)), 1)
			h_px := max(u32(math.ceil(max(pass.size.y, 1) * scale)), 1)
			tex := gpu_ensure_layer_texture(renderer, pass.key, w_px, h_px)
			if tex == nil {return false}
			// Bump revision BEFORE main scene emits CMD_LAYER so tiles sampling this layer invalidate immediately.
			if entry, found := &renderer.layer_cache[pass.key]; found {
				entry.revision += 1
			}
			origin_px := [2]f32{math.round(pass.origin.x * scale), math.round(pass.origin.y * scale)}
			layer_clip := Clip_Rect{
				origin_px.x, origin_px.y, origin_px.x + f32(w_px), origin_px.y + f32(h_px),
			}
			chunk_start := len(renderer.chunks)
			if !gpu_begin_chunk(renderer) {return false}
			cmds := frame.layer_commands[pass.command_start : pass.command_start + pass.command_count]
			if !gpu_collect_command_list(renderer, frame, cmds, layer_clip, scale, rasterizer) {return false}
			chunk_count := len(renderer.chunks) - chunk_start
			if _, err := append(&renderer.layer_plans, GPU_Layer_Pass_Plan{
				key         = pass.key,
				texture     = tex,
				size_px     = {w_px, h_px},
				origin_px   = origin_px,
				clear_color = pass.clear_color,
				opaque      = pass.opaque,
				chunk_start = chunk_start,
				chunk_count = chunk_count,
			}); err != nil {return false}
		}
	}

	renderer.main_chunk_start = len(renderer.chunks)
	if !gpu_begin_chunk(renderer) {return false}
	origin_px := [2]f32{math.round(frame.origin.x * scale), math.round(frame.origin.y * scale)}
	main_vp := Clip_Rect{origin_px.x, origin_px.y, origin_px.x + viewport.right, origin_px.y + viewport.bottom}
	return gpu_collect_command_list(renderer, frame, frame.commands[:], main_vp, scale, rasterizer)
}

@(private)
gpu_collect_group_member :: proc(
	renderer: ^Renderer,
	command: ^Render_Command,
	group_bbox: [4]f32,
	scale: f32,
) -> (ok: bool, emitted: bool) {
	#partial switch data in command.data {
	case Paint_Rect:
		if !is_finite_bounds(command.bounds) {return true, false}
		rect := device_pixel_rect(command.bounds, scale)
		if !is_finite_frect(rect) || !(rect.w > 0 && rect.h > 0) {return true, false}
		r := quad_radii(command.radii, scale)
		max_r := min(rect.w, rect.h) * 0.5
		r = {min(r[0], max_r), min(r[1], max_r), min(r[2], max_r), min(r[3], max_r)}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_RECT, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {rect.x, rect.y, rect.w, rect.h},
			p1   = {pack_half2(r[0], r[1]), pack_half2(r[2], r[3]), 0, sk},
		}), true

	case Paint_Circle:
		if !is_finite_vec2(data.center) || !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.stroke_width) {return true, false}
		c := data.center * scale
		r := data.radius * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_f32(r) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_CIRCLE, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {c.x, c.y, r, sw},
			p1   = {0, 0, 0, sk},
		}), true

	case Paint_Ring:
		if !is_finite_vec2(data.center) || !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.thickness) || !(data.thickness > 0) {return true, false}
		c := data.center * scale
		r := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r) || !is_finite_f32(ht) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_RING, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {c.x, c.y, r, ht},
			p1   = {0, 0, 0, sk},
		}), true

	case Paint_Diamond:
		if !is_finite_vec2(data.center) || !is_finite_vec2(data.half_size) ||
		   !(data.half_size.x > 0 && data.half_size.y > 0) ||
		   !is_finite_f32(data.corner_radius) || !is_finite_f32(data.stroke_width) {return true, false}
		c := data.center * scale
		hs := data.half_size * scale
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_vec2(hs) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_DIAMOND, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {c.x, c.y, hs.x, hs.y},
			p1   = {cr, sw, 0, sk},
		}), true

	case Paint_Line:
		if !is_finite_vec2(data.a) || !is_finite_vec2(data.b) || !is_finite_f32(data.thickness) || !(data.thickness > 0) {
			return true, false
		}
		p0 := data.a * scale
		p1 := data.b * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_f32(ht) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		flags := CMD_FLAG_IN_SHAPE_GROUP | (data.round_cap ? CMD_FLAG_ROUND_CAP : 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_LINE, flags, 0, u32(data.op)), 0, 0, 0},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {ht, 0, 0, sk},
		}), true

	case Paint_Triangle:
		if !is_finite_vec2(data.p0) || !is_finite_vec2(data.p1) || !is_finite_vec2(data.p2) ||
		   !is_finite_f32(data.stroke_width) || !is_finite_f32(data.corner_radius) {return true, false}
		p0 := data.p0 * scale
		p1 := data.p1 * scale
		p2 := data.p2 * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_vec2(p2) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		flags := CMD_FLAG_IN_SHAPE_GROUP
		aux_off: u32 = 0
		if sk > 0 {
			aux_ok: bool
			aux_off, aux_ok = gpu_push_aux(renderer, {sk, 0, 0, 0})
			if !aux_ok {return false, false}
			flags |= CMD_FLAG_HAS_AUX
		}
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_TRIANGLE, flags, 0, u32(data.op)), 0, aux_off, 0},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {p2.x, p2.y, sw, cr},
		}), true

	case Paint_Arc:
		if !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.start_angle) || !is_finite_f32(data.sweep_angle) ||
		   !is_finite_vec2(data.center) {return true, false}
		sweep := min(abs(data.sweep_angle), 2 * math.PI)
		if !(sweep > 1e-4) {return true, false}
		mid := data.start_angle + data.sweep_angle * 0.5
		c := data.center * scale
		r_px := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r_px) || !is_finite_f32(ht) {return true, false}
		half_ap := sweep * 0.5
		full_circle := sweep >= 2 * math.PI - 1e-4
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		flags := CMD_FLAG_IN_SHAPE_GROUP | (full_circle ? CMD_FLAG_FULL_CIRCLE : 0)
		aux_off: u32 = 0
		if sk > 0 {
			aux_ok: bool
			aux_off, aux_ok = gpu_push_aux(renderer, {sk, 0, 0, 0})
			if !aux_ok {return false, false}
			flags |= CMD_FLAG_HAS_AUX
		}
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_ARC, flags, 0, u32(data.op)), 0, aux_off, 0},
			p0   = {math.cos_f32(mid), math.sin_f32(mid), c.x, c.y},
			p1   = {math.sin_f32(half_ap), math.cos_f32(half_ap), r_px, ht},
		}), true
	}
	return true, false
}

@(private)
gpu_collect_primitive :: proc(
	renderer: ^Renderer, frame: ^Paint_Frame, command: ^Render_Command, clip: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer,
) -> bool {
	element_bounds := device_pixel_rect(command.bounds, scale)
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)

	switch data in command.data {
	case Paint_Rect:
		if !is_finite_bounds(command.bounds) || !paint_color_visible(data.fill) {return true}
		rect := element_bounds
		r := quad_radii(command.radii, scale)
		if data.inset > 0 && is_finite_f32(data.inset) {
			inset_px := data.inset * scale
			if rect.w > 2 * inset_px && rect.h > 2 * inset_px {
				rect.x += inset_px
				rect.y += inset_px
				rect.w -= 2 * inset_px
				rect.h -= 2 * inset_px
				r = {max(r[0] - inset_px, 0), max(r[1] - inset_px, 0), max(r[2] - inset_px, 0), max(r[3] - inset_px, 0)}
			}
		}
		if !is_finite_frect(rect) || !(rect.w > 0 && rect.h > 0) {return true}
		max_r := min(rect.w, rect.h) * 0.5
		r = {min(r[0], max_r), min(r[1], max_r), min(r[2], max_r), min(r[3], max_r)}
		aa_pad := f32(1.0) if has_rounded_corners(r) else f32(0.0)
		padded := SDL.FRect{rect.x - aa_pad, rect.y - aa_pad, rect.w + 2 * aa_pad, rect.h + 2 * aa_pad}
		bbox, visible := clip_pixel_bbox(padded, clip)
		if !visible {return true}
		flags := data.fill.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.fill.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_RECT, flags, 0, 0), meta_y, data.fill.gradient, dep},
			p0   = {rect.x, rect.y, rect.w, rect.h},
			p1   = {
				pack_half2(r[0], r[1]),
				pack_half2(r[2], r[3]),
				pack_half2(data.fill.solid.r, data.fill.solid.g),
				pack_half2(data.fill.solid.b, data.fill.solid.a),
			},
		})

	case Paint_Text:
		return gpu_append_text(renderer, command, data, clip, scale, rasterizer)

	case Paint_Image:
		return gpu_append_image(renderer, command, data, clip, scale)

	case Paint_Layer_Draw:
		return gpu_append_layer(renderer, command, data, clip, scale)

	case Paint_Shadow:
		if !paint_color_visible(data.color) || !is_finite_frect(element_bounds) ||
		   !(element_bounds.w > 0 && element_bounds.h > 0) ||
		   !is_finite_f32(data.spread) || !is_finite_f32(data.blur) || !is_finite_vec2(data.offset) {
			return true
		}
		spread := data.spread * scale
		sigma := max(data.blur * scale * 0.5, 0)
		if !is_finite_f32(spread) || !is_finite_f32(sigma) {return true}
		radii := quad_radii(command.radii, scale)
		if data.inset {
			hole := SDL.FRect{
				x = element_bounds.x + data.offset.x * scale + spread,
				y = element_bounds.y + data.offset.y * scale + spread,
				w = element_bounds.w - 2 * spread,
				h = element_bounds.h - 2 * spread,
			}
			if !is_finite_frect(hole) {return true}
			if !(hole.w > 0 && hole.h > 0) {
				max_r := min(element_bounds.w, element_bounds.h) * 0.5
				r := [4]f32{min(radii[0], max_r), min(radii[1], max_r), min(radii[2], max_r), min(radii[3], max_r)}
				aa_pad := f32(1.0) if has_rounded_corners(r) else f32(0.0)
				padded := SDL.FRect{element_bounds.x - aa_pad, element_bounds.y - aa_pad, element_bounds.w + 2 * aa_pad, element_bounds.h + 2 * aa_pad}
				bbox, visible := clip_pixel_bbox(padded, clip)
				if !visible {return true}
				flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
				dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
				return gpu_append_command(renderer, GPU_Command{
					bbox = bbox,
					meta = {gpu_cmd_meta(CMD_RECT, flags, 0, 0), meta_y, data.color.gradient, dep},
					p0   = {element_bounds.x, element_bounds.y, element_bounds.w, element_bounds.h},
					p1   = {
						pack_half2(r[0], r[1]),
						pack_half2(r[2], r[3]),
						pack_half2(data.color.solid.r, data.color.solid.g),
						pack_half2(data.color.solid.b, data.color.solid.a),
					},
				})
			}
			aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
			padded := SDL.FRect{element_bounds.x - aa_pad, element_bounds.y - aa_pad, element_bounds.w + 2 * aa_pad, element_bounds.h + 2 * aa_pad}
			bbox, visible := clip_pixel_bbox(padded, clip)
			if !visible {return true}
			hole_radii := [4]f32{max(radii[0] - spread, 0), max(radii[1] - spread, 0), max(radii[2] - spread, 0), max(radii[3] - spread, 0)}
			outer_cx := element_bounds.x + element_bounds.w * 0.5
			outer_cy := element_bounds.y + element_bounds.h * 0.5
			off, aux_ok := gpu_push_aux(renderer, hole_radii, {outer_cx, outer_cy, element_bounds.w, element_bounds.h}, radii)
			if !aux_ok {return false}
			flags := CMD_FLAG_HAS_AUX | CMD_FLAG_INSET | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
			dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 3, 0)
			return gpu_append_command(renderer, GPU_Command{
				bbox = bbox,
				meta = {gpu_cmd_meta(CMD_SHADOW, flags, 0, 0), meta_y, off, dep},
				p0   = {hole.x + hole.w * 0.5, hole.y + hole.h * 0.5, hole.w, hole.h},
				p1   = {
					sigma,
					transmute(f32)data.color.gradient,
					pack_half2(data.color.solid.r, data.color.solid.g),
					pack_half2(data.color.solid.b, data.color.solid.a),
				},
			})
		}

		blur_pad := 3 * sigma + 1
		shape_left := element_bounds.x + data.offset.x * scale - spread
		shape_top := element_bounds.y + data.offset.y * scale - spread
		shape_w := element_bounds.w + 2 * spread
		shape_h := element_bounds.h + 2 * spread
		if !is_finite_f32(shape_w) || !is_finite_f32(shape_h) || !(shape_w > 0 && shape_h > 0) {return true}
		bounds := SDL.FRect{shape_left - blur_pad, shape_top - blur_pad, shape_w + 2 * blur_pad, shape_h + 2 * blur_pad}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		shape_radii := [4]f32{max(radii[0] + spread, 0), max(radii[1] + spread, 0), max(radii[2] + spread, 0), max(radii[3] + spread, 0)}
		off, aux_ok := gpu_push_aux(renderer, shape_radii)
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 1, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_SHADOW, flags, 0, 0), meta_y, off, dep},
			p0   = {shape_left + shape_w * 0.5, shape_top + shape_h * 0.5, shape_w, shape_h},
			p1   = {
				sigma,
				transmute(f32)data.color.gradient,
				pack_half2(data.color.solid.r, data.color.solid.g),
				pack_half2(data.color.solid.b, data.color.solid.a),
			},
		})

	case Paint_Border:
		if !paint_color_visible(data.color) || !is_finite_frect(element_bounds) || !is_finite_f32(data.inset) {return true}
		inset := data.inset * scale
		outer := SDL.FRect{
			x = element_bounds.x + inset,
			y = element_bounds.y + inset,
			w = element_bounds.w - 2 * inset,
			h = element_bounds.h - 2 * inset,
		}
		if !is_finite_frect(outer) || !(outer.w > 0 && outer.h > 0) {return true}
		radii := quad_radii(command.radii, scale)
		r := [4]f32{max(radii[0] - inset, 0), max(radii[1] - inset, 0), max(radii[2] - inset, 0), max(radii[3] - inset, 0)}
		max_r := min(outer.w, outer.h) * 0.5
		r = {min(r[0], max_r), min(r[1], max_r), min(r[2], max_r), min(r[3], max_r)}
		aa_pad := f32(1.0) if has_rounded_corners(r) else f32(0.0)
		padded := SDL.FRect{outer.x - aa_pad, outer.y - aa_pad, outer.w + 2 * aa_pad, outer.h + 2 * aa_pad}
		bbox, visible := clip_pixel_bbox(padded, clip)
		if !visible {return true}
		bw := [4]f32{
			sanitize_non_neg_scaled(data.width.left, scale),
			sanitize_non_neg_scaled(data.width.top, scale),
			sanitize_non_neg_scaled(data.width.right, scale),
			sanitize_non_neg_scaled(data.width.bottom, scale),
		}
		off, aux_ok := gpu_push_aux(renderer, data.color.solid, {transmute(f32)data.color.gradient, 0, 0, 0})
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 2, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_BORDER, flags, 0, 0), meta_y, off, dep},
			p0   = {outer.x, outer.y, outer.w, outer.h},
			p1   = {pack_half2(r[0], r[1]), pack_half2(r[2], r[3]), pack_half2(bw[0], bw[1]), pack_half2(bw[2], bw[3])},
		})

	case Paint_Line:
		if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   !is_finite_vec2(data.a) || !is_finite_vec2(data.b) {return true}
		p0 := data.a * scale
		p1 := data.b * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_f32(ht) {return true}
		pts := [2][2]f32{p0, p1}
		bounds := sdf_bounds(pts[:], math.ceil(ht) + 2)
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := (data.round_cap ? CMD_FLAG_ROUND_CAP : 0) | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_LINE, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {ht, 0, pack_half2(data.color.solid.r, data.color.solid.g), pack_half2(data.color.solid.b, data.color.solid.a)},
		})

	case Paint_Polyline:
		if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   data.count < 2 || u64(data.start) + u64(data.count) > u64(len(frame.polyline_points)) {return true}
		ht := max(data.thickness * scale * 0.5, 0.25)
		pad := math.ceil(ht) + 2
		if !is_finite_f32(ht) || !is_finite_f32(pad) {return true}
		pts := frame.polyline_points[int(data.start) : int(u64(data.start) + u64(data.count))]
		first := pts[0] * scale
		if !is_finite_vec2(first) {return true}
		min_pt, max_pt := first, first
		for pt in pts[1:] {
			sp := pt * scale
			if !is_finite_vec2(sp) {return true}
			min_pt.x = min(min_pt.x, sp.x)
			min_pt.y = min(min_pt.y, sp.y)
			max_pt.x = max(max_pt.x, sp.x)
			max_pt.y = max(max_pt.y, sp.y)
		}
		bounds := SDL.FRect{math.floor(min_pt.x - pad), math.floor(min_pt.y - pad), math.ceil(max_pt.x + pad) - math.floor(min_pt.x - pad), math.ceil(max_pt.y + pad) - math.floor(min_pt.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		if u64(len(renderer.polyline_points)) + u64(len(pts)) > u64(GPU_POLYLINE_POINTS_MAX) {
			log_error("SDL_GPU: polyline points exceed the portable storage-buffer range", "frame rejected", "")
			return false
		}
		start := u32(len(renderer.polyline_points))
		for pt in pts {
			if _, err := append(&renderer.polyline_points, pt * scale); err != nil {
				log_error("SDL_GPU: could not allocate polyline points", "frame rejected", "")
				return false
			}
		}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0, start, u32(len(pts)))
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_POLYLINE, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {transmute(f32)start, transmute(f32)u32(len(pts)), ht, 0},
			p1   = data.color.solid,
		})

	case Paint_Triangle:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.p0) ||
		   !is_finite_vec2(data.p1) || !is_finite_vec2(data.p2) ||
		   !is_finite_f32(data.stroke_width) || !is_finite_f32(data.corner_radius) {return true}
		p0, p1, p2 := data.p0 * scale, data.p1 * scale, data.p2 * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_vec2(p2) {return true}
		pts := [3][2]f32{p0, p1, p2}
		bounds := sdf_bounds(pts[:], math.ceil(sw * 0.5 + cr) + 2)
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		off, aux_ok := gpu_push_aux(renderer, data.color.solid, {transmute(f32)data.color.gradient, 0, 0, 0})
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 2, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_TRIANGLE, flags, 0, 0), meta_y, off, dep},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {p2.x, p2.y, sw, cr},
		})

	case Paint_Arc:
		if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.start_angle) || !is_finite_f32(data.sweep_angle) ||
		   !is_finite_vec2(data.center) {return true}
		sweep := min(abs(data.sweep_angle), 2 * math.PI)
		if !(sweep > 1e-4) {return true}
		mid := data.start_angle + data.sweep_angle * 0.5
		c := data.center * scale
		r_px := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r_px) || !is_finite_f32(ht) {return true}
		pad := math.ceil(r_px + ht) + 2
		bounds := SDL.FRect{math.floor(c.x - pad), math.floor(c.y - pad), math.ceil(c.x + pad) - math.floor(c.x - pad), math.ceil(c.y + pad) - math.floor(c.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		half_ap := sweep * 0.5
		full_circle := sweep >= 2 * math.PI - 1e-4
		off, aux_ok := gpu_push_aux(renderer, data.color.solid, {transmute(f32)data.color.gradient, 0, 0, 0})
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (full_circle ? CMD_FLAG_FULL_CIRCLE : 0) | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 2, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_ARC, flags, 0, 0), meta_y, off, dep},
			p0   = {math.cos_f32(mid), math.sin_f32(mid), c.x, c.y},
			p1   = {math.sin_f32(half_ap), math.cos_f32(half_ap), r_px, ht},
		})

	case Paint_Circle:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.center) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) || !is_finite_f32(data.stroke_width) {return true}
		c := data.center * scale
		r := data.radius * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_f32(r) {return true}
		pad := math.ceil(r + sw * 0.5) + 2
		bounds := SDL.FRect{math.floor(c.x - pad), math.floor(c.y - pad), math.ceil(c.x + pad) - math.floor(c.x - pad), math.ceil(c.y + pad) - math.floor(c.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_CIRCLE, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {c.x, c.y, r, sw},
			p1   = data.color.solid,
		})

	case Paint_Ring:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.center) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.thickness) || !(data.thickness > 0) {return true}
		c := data.center * scale
		r := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r) || !is_finite_f32(ht) {return true}
		pad := math.ceil(r + ht) + 2
		bounds := SDL.FRect{math.floor(c.x - pad), math.floor(c.y - pad), math.ceil(c.x + pad) - math.floor(c.x - pad), math.ceil(c.y + pad) - math.floor(c.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_RING, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {c.x, c.y, r, ht},
			p1   = data.color.solid,
		})

	case Paint_Diamond:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.center) || !is_finite_vec2(data.half_size) ||
		   !(data.half_size.x > 0 && data.half_size.y > 0) ||
		   !is_finite_f32(data.corner_radius) || !is_finite_f32(data.stroke_width) {return true}
		c := data.center * scale
		hs := data.half_size * scale
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_vec2(hs) {return true}
		pad := math.ceil(sw * 0.5) + 2
		bounds := SDL.FRect{math.floor(c.x - hs.x - pad), math.floor(c.y - hs.y - pad), math.ceil(c.x + hs.x + pad) - math.floor(c.x - hs.x - pad), math.ceil(c.y + hs.y + pad) - math.floor(c.y - hs.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_DIAMOND, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {c.x, c.y, hs.x, hs.y},
			p1   = {cr, sw, pack_half2(data.color.solid.r, data.color.solid.g), pack_half2(data.color.solid.b, data.color.solid.a)},
		})

	case Paint_Shape_Group_Begin, Paint_Shape_Group_End, Paint_Alpha_Barrier_Begin, Paint_Alpha_Barrier_End:
		return true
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
has_rounded_corners :: proc(r: [4]f32) -> bool {
	return r[0] > 0 || r[1] > 0 || r[2] > 0 || r[3] > 0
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
gpu_prepare_clips :: proc(renderer: ^Renderer, nodes: []Paint_Clip_Node, scale: f32) -> bool {
	if resize(&renderer.clips, len(nodes)) != nil ||
	   resize(&renderer.clip_hashes, len(nodes)) != nil {
		log_error("SDL_GPU: could not allocate clip geometry", "frame rejected", "")
		return false
	}
	for node, index in nodes {
		rect := device_pixel_rect(node.bounds, scale)
		clip := GPU_Clip{
			bounds = {rect.x, rect.y, rect.w, rect.h},
			radii  = quad_radii(node.radii, scale),
			meta   = {node.parent, 0, 0, 0},
		}
		renderer.clips[index] = clip
		h := hash_words(0x517cc1b7, slice.reinterpret([]u32, mem.ptr_to_bytes(&clip)))
		if node.parent > 0 && int(node.parent) <= index {
			h = hash_mix_u32(h, renderer.clip_hashes[node.parent - 1])
		}
		renderer.clip_hashes[index] = h
	}
	return true
}

@(private)
gpu_prepare_gradients :: proc(renderer: ^Renderer, gradients: []Paint_Gradient, scale: f32) -> bool {
	if non_zero_resize(&renderer.gradients, len(gradients) + 1) != nil ||
	   non_zero_resize(&renderer.gradient_hashes, len(gradients) + 1) != nil {
		log_error("SDL_GPU: could not allocate gradient geometry", "frame rejected", "")
		return false
	}
	renderer.gradients[0] = {}
	renderer.gradient_hashes[0] = 0
	for gradient, index in gradients {
		g := gpu_gradient(gradient, scale)
		renderer.gradients[index + 1] = g
		renderer.gradient_hashes[index + 1] = hash_words(0x9e3779b9, slice.reinterpret([]u32, mem.ptr_to_bytes(&g)))
	}
	return true
}

@(private)
gpu_prepare_overlays :: proc(renderer: ^Renderer, overlays: []Paint_Overlay_Node) -> bool {
	if resize(&renderer.overlay_hashes, len(overlays)) != nil {
		log_error("SDL_GPU: could not allocate overlay hash table", "frame rejected", "")
		return false
	}
	for node, index in overlays {
		h := hash_mix_u32(0x243f6a88, node.parent)
		if node.gradient > 0 && int(node.gradient) < len(renderer.gradient_hashes) {
			h = hash_mix_u32(h, renderer.gradient_hashes[node.gradient])
		}
		tint_words := transmute([4]u32)node.tint
		h = hash_words(h, tint_words[:])
		if node.parent > 0 && int(node.parent) <= index {
			h = hash_mix_u32(h, renderer.overlay_hashes[node.parent - 1])
		}
		renderer.overlay_hashes[index] = h
	}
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
	revision        : u32,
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
	stats            : Atlas_Stats,
}

@(private)
gpu_append_text :: proc(renderer: ^Renderer, command: ^Render_Command,
	data: Paint_Text, clip: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer) -> bool {
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	for placed in data.glyphs {
		bounds := placed.bounds
		bounds.x += command.bounds.x
		bounds.y += command.bounds.y
		if !is_finite_bounds(bounds) {continue}
		pixel_bounds := device_pixel_rect(bounds, scale)
		if gpu_rect_culled(pixel_bounds, clip) {continue}
		renderer.atlas.stats.glyph_lookups += 1
		glyph, found := renderer.atlas.glyphs[placed.key]
		if !found {
			renderer.atlas.stats.glyph_rasterizations += 1
			glyph, found = atlas_add_glyph(renderer, rasterizer, placed.key)
			if !found {return false}
		} else {
			renderer.atlas.stats.glyph_cache_hits += 1
		}
		page := &renderer.atlas.pages[glyph.page_index]
		if !atlas_page_ensure_texture(renderer, page) {return false}
		page.frame_last_used = renderer.atlas.frame_index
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
		if !paint_color_visible(color) {continue}
		bbox, visible := clip_pixel_bbox(pixel_bounds, clip)
		if !visible {continue}
		slot, bound := gpu_chunk_sampler_slot(renderer, page.texture, renderer.atlas.sampler)
		if !bound {return false}
		width, height := f32(page.width_px), f32(page.height_px)
		u0 := (f32(glyph.x) + source.x) / width
		v0 := (f32(glyph.y) + source.y) / height
		u1 := (f32(glyph.x) + source.x + source.width) / width
		v1 := (f32(glyph.y) + source.y + source.height) / height
		fx0 := (bbox[0] - pixel_bounds.x) / pixel_bounds.w
		fy0 := (bbox[1] - pixel_bounds.y) / pixel_bounds.h
		fx1 := (bbox[2] - pixel_bounds.x) / pixel_bounds.w
		fy1 := (bbox[3] - pixel_bounds.y) / pixel_bounds.h
		c_uv := [4]f32{
			u0 + fx0 * (u1 - u0),
			v0 + fy0 * (v1 - v0),
			u0 + fx1 * (u1 - u0),
			v0 + fy1 * (v1 - v0),
		}
		kind := u32(page.color ? CMD_COLOR_GLYPH : CMD_GLYPH)
		flags := (!page.color && color.gradient != 0) ? CMD_FLAG_GRADIENT : 0
		grad := page.color ? u32(0) : color.gradient
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, grad, 0, 0, page.revision)
		if !gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(kind, flags, slot, 0), meta_y, grad, dep},
			p0   = c_uv,
			p1   = color.solid,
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
		atlas.stats.atlas_uploads += 1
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
		page.revision += 1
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
	page.revision += 1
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
	handle:   Image_Handle,
	texture:  ^SDL.GPUTexture,
	page:     ^Image_Atlas_Page,
	cell:     int,
	uv:       [4]f32,
	external: bool,
	revision: u32,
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
	radii := quad_radii(command.radii, scale)
	aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
	padded := SDL.FRect{pixel_bounds.x - aa_pad, pixel_bounds.y - aa_pad, pixel_bounds.w + 2 * aa_pad, pixel_bounds.h + 2 * aa_pad}
	bbox, visible := clip_pixel_bbox(padded, clip)
	if !visible {return true}
	slot, bound := gpu_chunk_sampler_slot(renderer, entry.texture, renderer.gpu.image_sampler)
	if !bound {return false}
	flags: u32 = 0
	aux_off: u32 = 0
	aux_cnt: u32 = 0
	if has_rounded_corners(radii) {
		aux_ok: bool
		aux_off, aux_ok = gpu_push_aux(renderer, radii, {1, 0, 0, 0})
		if !aux_ok {return false}
		flags |= CMD_FLAG_HAS_AUX
		aux_cnt = 2
	}
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, 0, aux_off, aux_cnt, entry.revision)
	return gpu_append_command(renderer, GPU_Command{
		bbox = bbox,
		meta = {gpu_cmd_meta(CMD_IMAGE, flags, slot, 0), meta_y, aux_off, dep},
		p0   = {pixel_bounds.x, pixel_bounds.y, pixel_bounds.w, pixel_bounds.h},
		p1   = gpu_image_uv(entry, data.uv),
	})
}

@(private)
gpu_append_layer :: proc(
	renderer: ^Renderer,
	command: ^Render_Command,
	data: Paint_Layer_Draw,
	clip: Clip_Rect,
	scale: f32,
) -> bool {
	if !is_finite_bounds(command.bounds) || data.opacity <= 0 {return true}
	pixel_bounds := device_pixel_rect(command.bounds, scale)
	if gpu_rect_culled(pixel_bounds, clip) {return true}
	entry, ok := &renderer.layer_cache[data.key]
	if !ok || entry.texture == nil {return true}
	entry.last_used_frame = renderer.submitted_frames
	radii := quad_radii(command.radii, scale)
	aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
	padded := SDL.FRect{pixel_bounds.x - aa_pad, pixel_bounds.y - aa_pad, pixel_bounds.w + 2 * aa_pad, pixel_bounds.h + 2 * aa_pad}
	bbox, visible := clip_pixel_bbox(padded, clip)
	if !visible {return true}
	slot, bound := gpu_chunk_sampler_slot(renderer, entry.texture, renderer.gpu.image_sampler)
	if !bound {return false}
	alpha := clamp(data.opacity, 0, 1)
	flags: u32 = 0
	aux_off: u32 = 0
	aux_cnt: u32 = 0
	if has_rounded_corners(radii) || alpha < 1.0 {
		aux_ok: bool
		aux_off, aux_ok = gpu_push_aux(renderer, radii, {alpha, 0, 0, 0})
		if !aux_ok {return false}
		flags |= CMD_FLAG_HAS_AUX
		aux_cnt = 2
	}
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, 0, aux_off, aux_cnt, entry.revision)
	return gpu_append_command(renderer, GPU_Command{
		bbox = bbox,
		meta = {gpu_cmd_meta(CMD_LAYER, flags, slot, 0), meta_y, aux_off, dep},
		p0   = {pixel_bounds.x, pixel_bounds.y, pixel_bounds.w, pixel_bounds.h},
		p1   = {0, 0, 1, 1},
	})
}

gpu_register_external_image :: proc(
	renderer: ^Renderer,
	handle: Image_Handle,
	texture: ^SDL.GPUTexture,
) -> bool {
	if renderer == nil || handle == INVALID_IMAGE_HANDLE || texture == nil {return false}
	index := image_handle_index(handle)
	if index < 0 || !image_grow(&renderer.image_pool, index + 1, renderer.allocator) {return false}
	entry := &renderer.image_pool[index]
	prev_rev := entry.revision
	if entry.handle != INVALID_IMAGE_HANDLE {
		gpu_release_image(renderer, entry^)
	}
	entry^ = {
		handle   = handle,
		texture  = texture,
		uv       = {0, 0, 1, 1},
		external = true,
		revision = prev_rev + 1,
	}
	return true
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
	if image.external {return}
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
		prev_rev := renderer.image_pool[index].revision
		gpu_release_image(renderer, renderer.image_pool[index])
		upload.image.revision = prev_rev + 1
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
