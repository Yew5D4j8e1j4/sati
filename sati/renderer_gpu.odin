#+private
package sati

import "core:fmt"
import "core:math"
import "core:mem"
import SDL "vendor:sdl3"

Gpu_Clip :: struct {
	bounds: SDL.FRect,
	radii:  [4]f32,
	link:   [4]u32,
}
#assert(size_of(Gpu_Clip) == 48)
#assert(CLIP_CAPACITY * size_of(Gpu_Clip) <= 16384)

QuadInstance :: struct {
	bounds       : SDL.FRect,  
	radii        : [4]f32,     
	fill         : SDL.FColor, 
	border_color : SDL.FColor, 
	border_width : [4]f32,     
	uv_rect      : [4]f32,     

	clip         : ClipRect,
	kind         : u32,        
	texture_slot : u32,        

	overlay      : [4]f32,     

	effect       : [4]f32,     
	rounded_clip : u32,        
}

KIND_RECT     :: 0
KIND_GLYPH    :: 1
KIND_IMAGE    :: 2
KIND_SHADOW   :: 3
KIND_GRADIENT :: 4

SAMPLER_SLOT_CAPACITY :: 16



QUAD_VERTEX_COUNT   :: 4
QUAD_INSTANCE_BYTES :: 156
QUAD_VECTOR_BYTES   :: 16

#assert(size_of(QuadInstance) == QUAD_INSTANCE_BYTES)
#assert(size_of(SDL.FRect) == QUAD_VECTOR_BYTES)
#assert(size_of(SDL.FColor) == QUAD_VECTOR_BYTES)
#assert(size_of(ClipRect) == QUAD_VECTOR_BYTES)
#assert(offset_of(QuadInstance, uv_rect) == 80)
#assert(offset_of(QuadInstance, clip) == 96)
#assert(offset_of(QuadInstance, effect) == 136)
#assert(offset_of(QuadInstance, kind) == 112)
#assert(offset_of(QuadInstance, texture_slot) == 116)
#assert(offset_of(QuadInstance, overlay) == 120)
#assert(offset_of(QuadInstance, rounded_clip) == 152)

GPU_INSTANCE_BUFFER_SLOT    :: 0
GPU_VIEWPORT_UNIFORM_SLOT   :: 0

GPU_TEXTURE_SAMPLER_SLOT    :: 0

QUAD_INSTANCE_CAPACITY   :: 2048
QUAD_VERTEX_BUFFER_BYTES :: u32(QUAD_INSTANCE_CAPACITY * QUAD_INSTANCE_BYTES)

GPU_BATCH_CAPACITY :: (QUAD_INSTANCE_CAPACITY + SAMPLER_SLOT_CAPACITY - 1) /
                     SAMPLER_SLOT_CAPACITY
#assert(GPU_BATCH_CAPACITY * SAMPLER_SLOT_CAPACITY >= QUAD_INSTANCE_CAPACITY)

GpuBatch :: struct {
	first_instance : u32,
	instance_count : u32,
	textures       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUTexture,

	samplers       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUSampler,
	texture_count  : u32,
}

ATLAS_SIZE :: 1024

ATLAS_PAGE_CAPACITY :: 4

ATLAS_GAP_PX :: 1

GLYPH_CAPACITY :: 512
GLYPH_HASH_CAPACITY :: 1024 

#assert(ATLAS_PAGE_CAPACITY > 0)
#assert(GLYPH_CAPACITY >= ATLAS_PAGE_CAPACITY)
#assert(GLYPH_HASH_CAPACITY >= GLYPH_CAPACITY * 2)

Glyph :: struct {

	font           : Font,
	char           : u32,
	pixel_size     : u16,
	x              : u16, 
	y              : u16,
	width          : u16,
	height         : u16,
	page           : u8,

	last_used_frame: u32,

}

AtlasPage :: struct {

	pixels          : []u8,
	cursor_x        : int,
	cursor_y        : int,
	shelf_height    : int,
	used_height     : int,
	dirty           : bool,
	glyph_count     : int,
	last_used_frame : u32,
	texture         : ^SDL.GPUTexture,
}

GlyphAtlas :: struct {
	pages       : [ATLAS_PAGE_CAPACITY]AtlasPage,
	glyphs      : [GLYPH_CAPACITY]Glyph,

	glyph_hash  : [GLYPH_HASH_CAPACITY]int,
	glyph_count : int,
	frame       : u32,
	sampler     : ^SDL.GPUSampler,
	transfer    : ^SDL.GPUTransferBuffer,
}

GpuImage :: struct {
	handle: rawptr,
	version: u64,
	texture     : ^SDL.GPUTexture,
}

IMAGE_BYTES_PER_PIXEL :: 4

IMAGE_ALPHA_CHANNEL :: IMAGE_BYTES_PER_PIXEL - 1

LINEAR_FRACTION_MAX :: 65535

IMAGE_TEXTURE_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

SCENE_COLOR_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

quad_vertex_spirv    :: #load("../shaders/quad.vert.spv")
quad_fragment_spirv  :: #load("../shaders/quad.frag.spv")
present_vertex_spirv :: #load("../shaders/present.vert.spv")
present_fragment_spirv :: #load("../shaders/present.frag.spv")

PRESENT_VERTEX_COUNT :: 3

GPURenderer :: struct {
	window             : ^SDL.Window,
	device             : ^SDL.GPUDevice,
	swapchain_format   : SDL.GPUTextureFormat,
	pipeline           : ^SDL.GPUGraphicsPipeline,
	present_pipeline   : ^SDL.GPUGraphicsPipeline,
	present_sampler    : ^SDL.GPUSampler,
	vertex_buffer      : ^SDL.GPUBuffer,
	transfer_buffer    : ^SDL.GPUTransferBuffer,
	image_sampler      : ^SDL.GPUSampler,
	fallback_texture   : ^SDL.GPUTexture,

	offscreen_texture  : ^SDL.GPUTexture,
	offscreen_width    : u32,
	offscreen_height   : u32,
	instances          : [QUAD_INSTANCE_CAPACITY]QuadInstance,
	batches            : [GPU_BATCH_CAPACITY]GpuBatch,
	batch_count        : u32,

	device_lost        : bool,
	instance_overflow  : bool,
}

// Only renderer-owned storage is reachable by backend functions.
Renderer :: struct {
	allocator: mem.Allocator,
	gpu: GPURenderer,
	atlas: GlyphAtlas,
	image_pool: [IMAGE_CAPACITY]GpuImage,
	srgb_byte_to_linear: [256]u16,
	linear_to_srgb_byte: [LINEAR_FRACTION_MAX + 1]u8,
	gpu_clips: [CLIP_CAPACITY]Gpu_Clip,
	gpu_clip_active: u32,
	gpu_recovery_not_before: u64,
	warnings: bit_set[Render_Warning],
}

Render_Warning :: enum { Device_Lost, Instance_Overflow, Atlas_Full, Unknown_Image }

GPU_RECOVERY_RETRY_MS :: 1000
GPU_RECOVERY_IDLE_MS  :: 16

gpu_build_color_tables :: proc(ui: ^Renderer) {
	for code in 0 ..= 255 {
		linear := srgb_to_linear_f32(f32(code) / 255.0)
		ui.srgb_byte_to_linear[code] = u16(math.round(linear * LINEAR_FRACTION_MAX))
	}

	for fraction in 0 ..= LINEAR_FRACTION_MAX {
		linear := f32(fraction) / LINEAR_FRACTION_MAX
		encoded := f32(0)
		if linear <= 0.0031308 {
			encoded = linear * 12.92
		} else {
			encoded = 1.055 * math.pow(linear, 1.0 / 2.4) - 0.055
		}
		ui.linear_to_srgb_byte[fraction] = u8(clamp(math.round(encoded * 255.0), 0, 255))
	}

	assert(ui.srgb_byte_to_linear[0] == 0, "sRGB table: code 0 must decode to black")
	assert(
		ui.srgb_byte_to_linear[255] == LINEAR_FRACTION_MAX,
		"sRGB table: code 255 must decode to white",
	)
	assert(ui.linear_to_srgb_byte[0] == 0, "sRGB table: black must encode to code 0")
	assert(
		ui.linear_to_srgb_byte[LINEAR_FRACTION_MAX] == 255,
		"sRGB table: white must encode to code 255",
	)
}

gpu_create_device :: proc(ui: ^Renderer, window: ^SDL.Window) -> bool {
	assert(window != nil, "gpu_create_device: window must not be nil")

	shader_formats : SDL.GPUShaderFormat = {.SPIRV}
	if !SDL.GPUSupportsShaderFormats(shader_formats, nil) {
		log_error(
			"SDL_GPU: no driver can run SPIR-V shaders",
			sdl_error(),
			"the Vulkan backend needs Vulkan 1.0 and a working ICD",
		)
		return false
	}

	props := SDL.CreateProperties()
	if props == 0 {
		log_error(
			"SDL_GPU: failed to create device properties",
			sdl_error(),
			"the GPU device cannot be configured",
		)
		return false
	}
	defer SDL.DestroyProperties(props)
	_ = SDL.SetBooleanProperty(props,
		SDL.PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true)
	_ = SDL.SetBooleanProperty(props,
		SDL.PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, ODIN_DEBUG)
	_ = SDL.SetBooleanProperty(props,
		SDL.PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN, true)
	ui.gpu.device = SDL.CreateGPUDeviceWithProperties(props)
	if ui.gpu.device == nil {
		log_error(
			"SDL_GPU: failed to create the GPU device",
			sdl_error(),
			"a driver was chosen but the device failed; SDL_GPU_DRIVER=vulkan may change it",
		)
		return false
	}

	if !SDL.ClaimWindowForGPUDevice(ui.gpu.device, window) {
		log_error(
			"SDL_GPU: failed to claim the window for the device",
			sdl_error(),
			"SDL_GPU cannot claim SDL_WINDOW_TRANSPARENT; leave that flag out of window_flags",
		)
		SDL.DestroyGPUDevice(ui.gpu.device)
		ui.gpu.device = nil
		return false
	}
	return true
}

gpu_init :: proc(ui: ^Renderer, window: ^SDL.Window) -> bool {
	assert(window != nil, "gpu_init: window must not be nil")
	ui.gpu.window = window

	if !gpu_create_device(ui, window) {
		return false
	}

	gpu_build_color_tables(ui)

	ui.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(ui.gpu.device, window)
	ui.gpu.device_lost = false

	if !gpu_create_pipeline(ui) || !gpu_create_present_pipeline(ui) ||
	   !gpu_create_buffers(ui) || !gpu_create_atlas(ui) || !gpu_create_image_sampler(ui) {
		gpu_shutdown(ui)
		return false
	}

	fmt.eprintln(
		"SDL_GPU:", SDL.GetGPUDeviceDriver(ui.gpu.device),
		"| device:", SDL.GetStringProperty(
			SDL.GetGPUDeviceProperties(ui.gpu.device), SDL.PROP_GPU_DEVICE_NAME_STRING, "unknown",
		),
		"| swapchain:", ui.gpu.swapchain_format,
		"| blending: linear, scene target R8G8B8A8_UNORM_SRGB",
	)
	return true
}

gpu_recover_device :: proc(ui: ^Renderer) -> bool {
	assert(ui.gpu.device_lost, "gpu_recover_device: called without a lost device")
	window := ui.gpu.window
	gpu_release_device(ui, false)
	ui.gpu.window = window

	ui.gpu.device_lost = true

	if !gpu_create_device(ui, window) {
		return false
	}
	ui.gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(ui.gpu.device, window)
	if !gpu_create_pipeline(ui) || !gpu_create_present_pipeline(ui) ||
	   !gpu_create_buffers(ui) || !gpu_create_atlas(ui) || !gpu_create_image_sampler(ui) {
		gpu_release_device(ui, false)
		ui.gpu.device_lost = true
		return false
	}

	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if ui.atlas.pages[page].used_height > 0 {
			ui.atlas.pages[page].dirty = true
		}
	}

	ui.gpu.device_lost = false
	log_note("SDL_GPU: device rebuilt")
	return true
}

gpu_release_device :: proc(ui: ^Renderer, wait_for_idle: bool) {
	if ui.gpu.device == nil {
		return
	}

	if wait_for_idle {
		if !SDL.WaitForGPUIdle(ui.gpu.device) {
			log_warning(
				"SDL_GPU: the device did not go idle before shutdown",
				sdl_error(),
				"resources are released anyway; the driver may report in-flight use",
			)
		}
	}

	if ui.gpu.vertex_buffer != nil {
		SDL.ReleaseGPUBuffer(ui.gpu.device, ui.gpu.vertex_buffer)
	}
	if ui.gpu.transfer_buffer != nil {
		SDL.ReleaseGPUTransferBuffer(ui.gpu.device, ui.gpu.transfer_buffer)
	}
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if ui.atlas.pages[page].texture != nil {
			SDL.ReleaseGPUTexture(ui.gpu.device, ui.atlas.pages[page].texture)
		}
	}
	if ui.atlas.sampler != nil {
		SDL.ReleaseGPUSampler(ui.gpu.device, ui.atlas.sampler)
	}
	if ui.atlas.transfer != nil {
		SDL.ReleaseGPUTransferBuffer(ui.gpu.device, ui.atlas.transfer)
	}
	for i in 0 ..< IMAGE_CAPACITY {
		if ui.image_pool[i].texture != nil {
			SDL.ReleaseGPUTexture(ui.gpu.device, ui.image_pool[i].texture)
			ui.image_pool[i].texture = nil
		}
	}
	if ui.gpu.image_sampler != nil {
		SDL.ReleaseGPUSampler(ui.gpu.device, ui.gpu.image_sampler)
	}
	if ui.gpu.fallback_texture != nil {
		SDL.ReleaseGPUTexture(ui.gpu.device, ui.gpu.fallback_texture)
	}
	if ui.gpu.present_sampler != nil {
		SDL.ReleaseGPUSampler(ui.gpu.device, ui.gpu.present_sampler)
	}
	if ui.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(ui.gpu.device, ui.gpu.offscreen_texture)
	}
	if ui.gpu.pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(ui.gpu.device, ui.gpu.pipeline)
	}
	if ui.gpu.present_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(ui.gpu.device, ui.gpu.present_pipeline)
	}
	if ui.gpu.window != nil {
		SDL.ReleaseWindowFromGPUDevice(ui.gpu.device, ui.gpu.window)
	}
	SDL.DestroyGPUDevice(ui.gpu.device)

	window := ui.gpu.window
	ui.gpu = {}
	ui.gpu.window = window

	ui.atlas.sampler = nil
	ui.atlas.transfer = nil
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		ui.atlas.pages[page].texture = nil
	}
}

gpu_shutdown :: proc(ui: ^Renderer) {
	gpu_release_device(ui, true)
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if len(ui.atlas.pages[page].pixels) > 0 {
			_ = mem.free_bytes(ui.atlas.pages[page].pixels, ui.allocator)
		}
	}
	ui.gpu = {}
	ui.atlas = {}
	ui.image_pool = {}
}

gpu_create_pipeline :: proc(ui: ^Renderer) -> bool {
	vertex_shader := SDL.CreateGPUShader(ui.gpu.device, {
		code_size           = uint(len(quad_vertex_spirv)),
		code                = raw_data(quad_vertex_spirv),
		entrypoint          = "main",
		format              = {.SPIRV},
		stage               = .VERTEX,
		num_uniform_buffers = 1, 
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the vertex shader",
			sdl_error(),
			"shaders/quad.vert.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(ui.gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(ui.gpu.device, {
		code_size    = uint(len(quad_fragment_spirv)),
		code         = raw_data(quad_fragment_spirv),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = SAMPLER_SLOT_CAPACITY, 
		num_uniform_buffers = 1, 
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the fragment shader",
			sdl_error(),
			"shaders/quad.frag.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(ui.gpu.device, fragment_shader)

	instance_buffer_description := SDL.GPUVertexBufferDescription{
		slot               = GPU_INSTANCE_BUFFER_SLOT,
		pitch              = u32(size_of(QuadInstance)),
		input_rate         = .INSTANCE,
		instance_step_rate = 0,
	}
	vertex_attributes := [12]SDL.GPUVertexAttribute{
		gpu_instance_attribute(0, .FLOAT4, offset_of(QuadInstance, bounds)),
		gpu_instance_attribute(1, .FLOAT4, offset_of(QuadInstance, radii)),
		gpu_instance_attribute(2, .FLOAT4, offset_of(QuadInstance, fill)),
		gpu_instance_attribute(3, .FLOAT4, offset_of(QuadInstance, border_color)),
		gpu_instance_attribute(4, .FLOAT4, offset_of(QuadInstance, border_width)),
		gpu_instance_attribute(5, .FLOAT4, offset_of(QuadInstance, uv_rect)),
		gpu_instance_attribute(6, .FLOAT4, offset_of(QuadInstance, clip)),
		gpu_instance_attribute(7, .UINT, offset_of(QuadInstance, kind)),
		gpu_instance_attribute(8, .UINT, offset_of(QuadInstance, texture_slot)),
		gpu_instance_attribute(9, .FLOAT4, offset_of(QuadInstance, overlay)),
		gpu_instance_attribute(10, .FLOAT4, offset_of(QuadInstance, effect)),
		gpu_instance_attribute(11, .UINT, offset_of(QuadInstance, rounded_clip)),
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

	ui.gpu.pipeline = SDL.CreateGPUGraphicsPipeline(ui.gpu.device, {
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
	if ui.gpu.pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the graphics pipeline",
			sdl_error(),
			"the instance attributes or resource counts disagree with shaders/quad.*",
		)
		return false
	}
	return true
}

gpu_create_present_pipeline :: proc(ui: ^Renderer) -> bool {
	vertex_shader := SDL.CreateGPUShader(ui.gpu.device, {
		code_size  = uint(len(present_vertex_spirv)),
		code       = raw_data(present_vertex_spirv),
		entrypoint = "main",
		format     = {.SPIRV},
		stage      = .VERTEX,
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present vertex shader",
			sdl_error(),
			"shaders/present.vert.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(ui.gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(ui.gpu.device, {
		code_size    = uint(len(present_fragment_spirv)),
		code         = raw_data(present_fragment_spirv),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = 1, 
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present fragment shader",
			sdl_error(),
			"shaders/present.frag.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(ui.gpu.device, fragment_shader)

	ui.gpu.present_sampler = SDL.CreateGPUSampler(ui.gpu.device, {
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
	if ui.gpu.present_sampler == nil {
		log_error(
			"SDL_GPU: failed to create the present sampler",
			sdl_error(),
			"the scene texture and the swapchain are the same size, so NEAREST is exact",
		)
		return false
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = ui.gpu.swapchain_format,
		blend_state = {}, 
	}

	ui.gpu.present_pipeline = SDL.CreateGPUGraphicsPipeline(ui.gpu.device, {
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
	if ui.gpu.present_pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the present pipeline",
			sdl_error(),
			"the swapchain format may not be renderable with this sampler count",
		)
		return false
	}
	return true
}

gpu_instance_attribute :: proc(
	location: u32,
	format: SDL.GPUVertexElementFormat,
	offset: uintptr,
) -> SDL.GPUVertexAttribute {
	return {
		location    = location,
		buffer_slot = GPU_INSTANCE_BUFFER_SLOT,
		format      = format,
		offset      = u32(offset),
	}
}

gpu_create_buffers :: proc(ui: ^Renderer) -> bool {
	ui.gpu.vertex_buffer = SDL.CreateGPUBuffer(ui.gpu.device, {
		usage = {.VERTEX},
		size  = QUAD_VERTEX_BUFFER_BYTES,
	})
	if ui.gpu.vertex_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance vertex buffer",
			sdl_error(),
			fmt.tprintf("QUAD_INSTANCE_CAPACITY reserves %v bytes", QUAD_VERTEX_BUFFER_BYTES),
		)
		return false
	}

	ui.gpu.transfer_buffer = SDL.CreateGPUTransferBuffer(ui.gpu.device, {
		usage = .UPLOAD,
		size  = QUAD_VERTEX_BUFFER_BYTES,
	})
	if ui.gpu.transfer_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance upload buffer",
			sdl_error(),
			fmt.tprintf("QUAD_INSTANCE_CAPACITY reserves %v bytes", QUAD_VERTEX_BUFFER_BYTES),
		)
		return false
	}
	return true
}

gpu_render :: proc(
	ui: ^Renderer,
	render_commands: ^Paint_Frame,
	clear_color: SDL.FColor,
	scale: f32,
	fonts: ^Fonts,
) {
	assert(scale > 0, "gpu_render: scale must be positive")

	if ui.gpu.device_lost {
		if SDL.GetTicks() < ui.gpu_recovery_not_before {
			SDL.Delay(GPU_RECOVERY_IDLE_MS)
			return
		}
		if !gpu_recover_device(ui) {
			ui.gpu_recovery_not_before = SDL.GetTicks() + GPU_RECOVERY_RETRY_MS
			log_warning(
				"SDL_GPU: the device could not be rebuilt",
				"nothing is drawn until a rebuild succeeds",
				fmt.tprintf("it is retried every %d ms; the errors above say what failed",
					GPU_RECOVERY_RETRY_MS),
			)
			return
		}
	}
	assert(ui.gpu.device != nil, "gpu_render: gpu_init must succeed first")

	ui.atlas.frame += 1

	command_buffer := SDL.AcquireGPUCommandBuffer(ui.gpu.device)
	if command_buffer == nil {
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to acquire a command buffer",
			"the device is lost; it is rebuilt before the next frame",
		)
		return
	}

	swapchain_texture : ^SDL.GPUTexture
	width, height : u32
	if !SDL.AcquireGPUSwapchainTexture(
		command_buffer,
		ui.gpu.window,
		&swapchain_texture,
		&width,
		&height,
	) {
		_ = SDL.SubmitGPUCommandBuffer(command_buffer)

		if .MINIMIZED in SDL.GetWindowFlags(ui.gpu.window) {
			return
		}
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to acquire the swapchain texture",
			"the window or the device is unusable; the device is rebuilt next frame",
		)
		return
	}

	if swapchain_texture == nil {
		_ = SDL.SubmitGPUCommandBuffer(command_buffer)
		return
	}

	ui.gpu.batch_count = 0
	gpu_begin_batch(ui, 0)
	viewport := ClipRect{left = 0, top = 0, right = f32(width), bottom = f32(height)}
	instance_count := gpu_collect_instances(ui, render_commands, viewport, scale, fonts)
	if instance_count < 0 {
		gpu_render_target(ui, command_buffer, swapchain_texture, width, height, 0, clear_color)
	} else {
		gpu_render_target(ui, command_buffer, swapchain_texture, width, height,
			instance_count, clear_color)
	}

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to submit the command buffer",
			"the device is in an error state; it is rebuilt before the next frame",
		)
	}
}

gpu_render_target :: proc(
	ui: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
	width, height: u32,
	instance_count: int,
	clear_color: SDL.FColor,
) {
	assert(command_buffer != nil, "gpu_render_target: command buffer must not be nil")
	assert(swapchain_texture != nil, "gpu_render_target: target must not be nil")

	gpu_upload_frame(ui, command_buffer, instance_count)
	if !gpu_ensure_offscreen(ui, width, height) {
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to create the offscreen scene target",
			"linear blending needs an sRGB attachment; the frame is dropped",
		)
		return
	}

	if instance_count > 0 {

		viewport_size := [2]f32{f32(width), f32(height)}
		SDL.PushGPUVertexUniformData(
			command_buffer,
			GPU_VIEWPORT_UNIFORM_SLOT,
			&viewport_size,
			u32(size_of(viewport_size)),
		)
		SDL.PushGPUFragmentUniformData(command_buffer, 0, &ui.gpu_clips, u32(size_of(ui.gpu_clips)))
	}

	gpu_draw_scene(ui, command_buffer, instance_count, clear_color)
	gpu_present_scene(ui, command_buffer, swapchain_texture)
}

gpu_upload_frame :: proc(ui: ^Renderer, command_buffer: ^SDL.GPUCommandBuffer,
	instance_count: int) {
	if instance_count == 0 && !atlas_has_pending_upload(ui) {
		return
	}
	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	atlas_upload(ui, copy_pass)
	if instance_count > 0 {
		assert(instance_count > 0, "gpu_upload_frame: nothing to upload")
		assert(instance_count <= QUAD_INSTANCE_CAPACITY, "gpu_upload_frame: capacity exceeded")

		size := u32(instance_count * QUAD_INSTANCE_BYTES)

		mapped := SDL.MapGPUTransferBuffer(ui.gpu.device, ui.gpu.transfer_buffer, true)
		assert(mapped != nil, "gpu_upload_frame: failed to map transfer buffer")
		mem.copy(mapped, raw_data(ui.gpu.instances[:]), int(size))
		SDL.UnmapGPUTransferBuffer(ui.gpu.device, ui.gpu.transfer_buffer)

		SDL.UploadToGPUBuffer(
			copy_pass,
			{transfer_buffer = ui.gpu.transfer_buffer, offset = 0},
			{buffer = ui.gpu.vertex_buffer, offset = 0, size = size},
			true,
		)
	}
	SDL.EndGPUCopyPass(copy_pass)
}

gpu_draw_scene :: proc(
	ui: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	instance_count: int,
	clear_color: SDL.FColor,
) {
	assert(ui.gpu.offscreen_texture != nil, "gpu_draw_scene: no offscreen target")
	color_target := SDL.GPUColorTargetInfo{
		texture     = ui.gpu.offscreen_texture,
		clear_color = fcolor_to_linear(clear_color),
		load_op     = .CLEAR,
		store_op    = .STORE,

		cycle       = false,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	assert(render_pass != nil, "gpu_draw_scene: BeginGPURenderPass returned nil")

	if instance_count > 0 {
		SDL.BindGPUGraphicsPipeline(render_pass, ui.gpu.pipeline)
		for index in 0 ..< ui.gpu.batch_count {
			gpu_draw_batch(ui, render_pass, &ui.gpu.batches[index])
		}
	}
	SDL.EndGPURenderPass(render_pass)
}

gpu_present_scene :: proc(
	ui: ^Renderer,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
) {
	assert(ui.gpu.offscreen_texture != nil, "gpu_present_scene: no offscreen texture")
	color_target := SDL.GPUColorTargetInfo{
		texture     = swapchain_texture,
		clear_color = {0, 0, 0, 1},
		load_op     = .CLEAR,
		store_op    = .STORE,
		cycle       = true,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	assert(render_pass != nil, "gpu_present_scene: BeginGPURenderPass returned nil")

	SDL.BindGPUGraphicsPipeline(render_pass, ui.gpu.present_pipeline)
	binding := SDL.GPUTextureSamplerBinding{
		texture = ui.gpu.offscreen_texture,
		sampler = ui.gpu.present_sampler,
	}
	SDL.BindGPUFragmentSamplers(render_pass, 0, &binding, 1)
	SDL.DrawGPUPrimitives(render_pass, PRESENT_VERTEX_COUNT, 1, 0, 0)
	SDL.EndGPURenderPass(render_pass)
}

gpu_ensure_offscreen :: proc(ui: ^Renderer, width, height: u32) -> bool {
	assert(width > 0, "gpu_ensure_offscreen: width must be positive")
	assert(height > 0, "gpu_ensure_offscreen: height must be positive")
	if ui.gpu.offscreen_texture != nil && ui.gpu.offscreen_width == width &&
	   ui.gpu.offscreen_height == height {
		return true
	}

	if ui.gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(ui.gpu.device, ui.gpu.offscreen_texture)
		ui.gpu.offscreen_texture = nil
	}
	ui.gpu.offscreen_width = 0
	ui.gpu.offscreen_height = 0

	texture := SDL.CreateGPUTexture(ui.gpu.device, {
		type                 = .D2,
		format               = SCENE_COLOR_FORMAT,
		usage                = {.COLOR_TARGET, .SAMPLER},
		width                = width,
		height               = height,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to allocate a %dx%d scene texture", width, height),
			sdl_error(),
			"R8G8B8A8_UNORM_SRGB as a render target and sampler is core Vulkan support",
		)
		return false
	}
	ui.gpu.offscreen_texture = texture
	ui.gpu.offscreen_width = width
	ui.gpu.offscreen_height = height
	return true
}

gpu_mark_device_lost :: proc(ui: ^Renderer, operation: string, help: string) {
	assert(len(operation) > 0, "gpu_mark_device_lost: operation must not be empty")
	ui.gpu.device_lost = true
	cause := sdl_error()
	if .Device_Lost in ui.warnings {
		return
	}
	ui.warnings += {.Device_Lost}
	log_error(operation, cause, help)
}

gpu_draw_batch :: proc(ui: ^Renderer, render_pass: ^SDL.GPURenderPass, batch: ^GpuBatch) {
	assert(batch.instance_count > 0, "gpu_draw_batch: empty batch")

	assert(batch.texture_count <= SAMPLER_SLOT_CAPACITY, "gpu_draw_batch: too many textures")
	assert(batch.first_instance + batch.instance_count <= QUAD_INSTANCE_CAPACITY)

	vertex_binding := SDL.GPUBufferBinding{
		buffer = ui.gpu.vertex_buffer,
		offset = batch.first_instance * QUAD_INSTANCE_BYTES,
	}
	SDL.BindGPUVertexBuffers(render_pass, GPU_INSTANCE_BUFFER_SLOT, &vertex_binding, 1)

	sampler_bindings: [SAMPLER_SLOT_CAPACITY]SDL.GPUTextureSamplerBinding
	for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
		sampler_bindings[slot] = {
			texture = ui.gpu.fallback_texture,
			sampler = ui.atlas.sampler,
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

gpu_prepare_clips :: proc(ui: ^Renderer, frame: ^Paint_Frame, viewport: ClipRect, scale: f32) {
    assert(frame.clip_count <= CLIP_CAPACITY)
    ui.gpu_clips[0] = {}
    for index: u32 = 1; index < frame.clip_count; index += 1 {
        clip := &frame.clips[index]
        assert(clip.parent < frame.clip_count)
        rect := paint_clip_rect(clip.bounds, clip.axes, {
            viewport.left / scale, viewport.top / scale,
            viewport.right / scale, viewport.bottom / scale,
        })
        left := max(viewport.left, math.round(rect.left * scale))
        top := max(viewport.top, math.round(rect.top * scale))
        right := min(viewport.right, math.round(rect.right * scale))
        bottom := min(viewport.bottom, math.round(rect.bottom * scale))
        ui.gpu_clips[index] = {
            bounds = {left, top, max(right - left, 0), max(bottom - top, 0)},
            radii = quad_radii(clip.radii, scale),
            link = {clip.parent, 0, 0, 0},
        }
    }
}

gpu_collect_instances :: proc(
    ui: ^Renderer, frame: ^Paint_Frame, viewport: ClipRect, scale: f32, fonts: ^Fonts = nil,
) -> int {
    assert(scale > 0)
    assert(frame.count <= PAINT_COMMAND_CAPACITY)
    gpu_prepare_clips(ui, frame, viewport, scale)
    ui.gpu.instance_overflow = false
    count := 0
    for index: u32 = 0; index < frame.count; index += 1 {
        command := &frame.commands[index]
        assert(command.rounded_clip < frame.clip_count)
        ui.gpu_clip_active = command.rounded_clip
        clip := ClipRect{
            max(viewport.left, math.round(command.clip.left * scale)),
            max(viewport.top, math.round(command.clip.top * scale)),
            min(viewport.right, math.round(command.clip.right * scale)),
            min(viewport.bottom, math.round(command.clip.bottom * scale)),
        }
        gpu_collect_primitive(ui, command, clip, scale, &count, fonts)
        if ui.gpu.instance_overflow {
            return -1
        }
    }
    return count
}

gpu_collect_primitive :: proc(
    ui: ^Renderer, command: ^Paint_Command, clip: ClipRect, scale: f32, count: ^int, fonts: ^Fonts,
) {
    element := device_pixel_rect(command.bounds, scale)
    instance: QuadInstance
    visible := true
    switch data in command.data {
    case Paint_Rect:
        instance = {
            bounds = element, radii = quad_radii(command.radii, scale),
            fill = color_to_fcolor(data.fill),
            border_color = color_to_fcolor(data.border_color),
            border_width = {
                data.border_width.left * scale, data.border_width.top * scale,
                data.border_width.right * scale, data.border_width.bottom * scale,
            },
            clip = clip, kind = KIND_RECT, overlay = command.overlay,
        }
    case Paint_Text:
        gpu_append_text(ui, command, data, clip, scale, count, fonts)
        return
    case Paint_Image:
        gpu_append_image(ui, command, data, clip, scale, count)
        return
    case Paint_Gradient:
        instance = quad_instance_from_gradient(
            ui, element, command.radii, data, clip, scale, command.overlay)
    case Paint_Shadow:
        if data.inset {
            instance, visible = quad_instance_from_inset_shadow(
                ui, element, command.radii, data, clip, scale, command.overlay)
        } else {
            instance, visible = quad_instance_from_shadow(
                ui, element, command.radii, data, clip, scale, command.overlay)
        }
    case Paint_Border:
        instance, visible = quad_instance_from_ring(
            ui, element, command.radii, data, clip, scale, command.overlay)
    case:
        return
    }
    if visible {
        _ = gpu_append_instance(ui, instance, count)
    }
}

gpu_append_instance :: proc(ui: ^Renderer, instance: QuadInstance, instance_count: ^int) -> bool {
	if instance_count^ == QUAD_INSTANCE_CAPACITY {
		ui.gpu.instance_overflow = true
		gpu_report_overflow(ui)
		return false
	}
	assert(ui.gpu.batch_count > 0, "gpu_append_instance: no active batch")
	batch := &ui.gpu.batches[ui.gpu.batch_count - 1]
	assert(batch.first_instance + batch.instance_count == u32(instance_count^))
	ui.gpu.instances[instance_count^] = instance
	ui.gpu.instances[instance_count^].rounded_clip = ui.gpu_clip_active
	batch.instance_count += 1
	instance_count^ += 1
	return true
}

gpu_append_text :: proc(ui: ^Renderer, command: ^Paint_Command,
	data: Paint_Text, clip: ClipRect, scale: f32, instance_count: ^int, fonts: ^Fonts) {
	for placed in data.run.glyphs {
		key := placed.key
		index := atlas_lookup_glyph(ui, key.font, key.index, key.pixel_size)
		if index < 0 { index = atlas_add_glyph(ui, fonts, key) }
		if index < 0 { return }
		glyph := ui.atlas.glyphs[index]
		if instance_count^ == QUAD_INSTANCE_CAPACITY {
			ui.gpu.instance_overflow = true
			gpu_report_overflow(ui)
			return
		}
		page := &ui.atlas.pages[glyph.page]
		if ui.gpu.device != nil && !atlas_page_ensure_texture(ui, glyph.page) { return }
		if ui.gpu.device == nil { continue }
		slot := gpu_sampler_slot(ui, page.texture, ui.atlas.sampler, u32(instance_count^))
		bounds := placed.bounds
		bounds.x += command.bounds.x
		bounds.y += command.bounds.y
		source := placed.source
		if !gpu_append_instance(ui, {
			bounds = device_pixel_rect(bounds, scale),
			fill = color_to_fcolor(data.color), clip = clip, kind = KIND_GLYPH,
			texture_slot = u32(slot), overlay = command.overlay,
			uv_rect = {
				(f32(glyph.x) + source.x) / ATLAS_SIZE,
				(f32(glyph.y) + source.y) / ATLAS_SIZE,
				(f32(glyph.x) + source.x + source.width) / ATLAS_SIZE,
				(f32(glyph.y) + source.y + source.height) / ATLAS_SIZE,
			},
		}, instance_count) { return }
	}
}

quad_instance_from_shadow :: proc(
	ui: ^Renderer,
	element: SDL.FRect,
	corner_radius: [4]f32,
	shadow: Paint_Shadow,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> (QuadInstance, bool) {
	if shadow.color.a <= 0 || element.w <= 0 || element.h <= 0 {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	grow   := 3 * sigma + 1

	shape_left   := element.x + shadow.offset.x * scale - spread
	shape_top    := element.y + shadow.offset.y * scale - spread
	shape_width  := element.w + 2 * spread
	shape_height := element.h + 2 * spread
	if shape_width <= 0 || shape_height <= 0 {
		return {}, false
	}

	radii := quad_radii(corner_radius, scale)
	return {
		bounds = {
			x = shape_left - grow,
			y = shape_top - grow,
			w = shape_width + 2 * grow,
			h = shape_height + 2 * grow,
		},
		radii        = {
			max(radii[0] + spread, 0), max(radii[1] + spread, 0),
			max(radii[2] + spread, 0), max(radii[3] + spread, 0),
		},
		fill         = color_to_fcolor(shadow.color),
		border_color = {0, 0, 0, 0},
		border_width = {0, 0, 0, 0},
		uv_rect      = {0, 0, 0, 0},
		clip         = clip,
		kind         = KIND_SHADOW,
		texture_slot = 0,
		overlay      = overlay,
		effect       = {sigma, shape_width, shape_height, 0},
	}, true
}

quad_instance_from_gradient :: proc(
	ui: ^Renderer,
	element: SDL.FRect,
	corner_radius: [4]f32,
	gradient: Paint_Gradient,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> QuadInstance {
	radians := gradient.angle_degrees * math.RAD_PER_DEG
	direction := [2]f32{math.cos_f32(radians), math.sin_f32(radians)}

	extent := max(abs(direction.x) * element.w + abs(direction.y) * element.h, 1)
	return {
		bounds       = element,
		radii        = quad_radii(corner_radius, scale),
		fill         = color_to_fcolor(gradient.start),
		border_color = color_to_fcolor(gradient.end),
		uv_rect      = {direction.x / extent, direction.y / extent, 0, 0},
		clip         = clip,
		kind         = KIND_GRADIENT,
		overlay      = overlay,
	}
}

quad_instance_from_ring :: proc(
	ui: ^Renderer,
	element: SDL.FRect,
	corner_radius: [4]f32,
	border: Paint_Border,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> (QuadInstance, bool) {
	inset := border.inset * scale
	outer := SDL.FRect{
		x = element.x + inset,
		y = element.y + inset,
		w = element.w - 2 * inset,
		h = element.h - 2 * inset,
	}
	if border.color.a <= 0 || outer.w <= 0 || outer.h <= 0 {
		return {}, false
	}

	radii := quad_radii(corner_radius, scale)
	radii = {
		max(radii[0] - inset, 0), max(radii[1] - inset, 0),
		max(radii[2] - inset, 0), max(radii[3] - inset, 0),
	}
	return {
		bounds       = outer,
		radii        = radii,
		fill         = {0, 0, 0, 0},
		border_color = color_to_fcolor(border.color),
		border_width = {
			border.width.left * scale,
			border.width.top * scale,
			border.width.right * scale,
			border.width.bottom * scale,
		},
		clip         = clip,
		kind         = KIND_RECT,
		overlay      = overlay,
	}, true
}

quad_instance_from_inset_shadow :: proc(
	ui: ^Renderer,
	element: SDL.FRect,
	corner_radius: [4]f32,
	shadow: Paint_Shadow,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> (QuadInstance, bool) {
	if shadow.color.a <= 0 || element.w <= 0 || element.h <= 0 {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	hole := SDL.FRect{
		x = element.x + shadow.offset.x * scale + spread,
		y = element.y + shadow.offset.y * scale + spread,
		w = element.w - 2 * spread,
		h = element.h - 2 * spread,
	}
	if hole.w <= 0 || hole.h <= 0 {
		return {
			bounds = element,
			radii = quad_radii(corner_radius, scale),
			fill = color_to_fcolor(shadow.color),
			clip = clip,
			kind = KIND_RECT,
			overlay = overlay,
		}, true
	}

	radii := quad_radii(corner_radius, scale)
	return {
		bounds       = element,
		radii        = radii,
		border_width = {
			max(radii[0] - spread, 0), max(radii[1] - spread, 0),
			max(radii[2] - spread, 0), max(radii[3] - spread, 0),
		},
		uv_rect      = {hole.x - element.x, hole.y - element.y, hole.w, hole.h},
		fill         = color_to_fcolor(shadow.color),
		clip         = clip,
		kind         = KIND_SHADOW,
		overlay      = overlay,
		effect       = {sigma, hole.w, hole.h, 1},
	}, true
}

device_pixel_rect :: proc(bounding_box: Paint_Bounds, scale: f32) -> SDL.FRect {
    assert(scale > 0)
    left := math.round(bounding_box.x * scale)
    top := math.round(bounding_box.y * scale)
    right := math.round((bounding_box.x + bounding_box.width) * scale)
    bottom := math.round((bounding_box.y + bounding_box.height) * scale)
    return {x = left, y = top, w = right - left, h = bottom - top}
}

quad_radii :: proc(corner_radius: [4]f32, scale: f32) -> [4]f32 {
    assert(scale > 0)
    return {
        corner_radius[0] * scale,
        corner_radius[1] * scale,
        corner_radius[2] * scale,
        corner_radius[3] * scale,
    }
}

color_to_fcolor :: proc(color: Paint_Color) -> SDL.FColor {
    return {
        srgb_to_linear_f32(clamp(color.r, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.g, 0, 255) / 255),
        srgb_to_linear_f32(clamp(color.b, 0, 255) / 255),
        clamp(color.a / 255, 0, 1),
    }
}

fcolor_to_linear :: proc(color: SDL.FColor) -> SDL.FColor {
	return {
		srgb_to_linear_f32(color.r),
		srgb_to_linear_f32(color.g),
		srgb_to_linear_f32(color.b),
		color.a,
	}
}

gpu_report_overflow :: proc(ui: ^Renderer) {
	if .Instance_Overflow in ui.warnings {
		return
	}
	ui.warnings += {.Instance_Overflow}
	log_warning(
		"SDL_GPU: the frame needs more instances than QUAD_INSTANCE_CAPACITY allows",
		"the frame is rejected to avoid drawing partial UI",
		"raise QUAD_INSTANCE_CAPACITY; the vertex buffer size is derived from it",
	)
}

gpu_report_atlas_full :: proc(ui: ^Renderer) {
	if .Atlas_Full in ui.warnings {
		return
	}
	ui.warnings += {.Atlas_Full}
	log_warning(
		"SDL_GPU: every glyph atlas page is full and none is free to reuse",
		"later glyphs are not rasterised, so some text is missing",
		"raise ATLAS_PAGE_CAPACITY or ATLAS_SIZE; eviction cannot touch a page used this frame",
	)
}

gpu_create_atlas :: proc(ui: ^Renderer) -> bool {
	ui.atlas.sampler = SDL.CreateGPUSampler(ui.gpu.device, {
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
	if ui.atlas.sampler == nil {
		log_error(
			"SDL_GPU: failed to create the glyph atlas sampler",
			sdl_error(),
			"NEAREST with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}

	// The fixed shader sampler array needs a valid binding even in shape-only batches.
	// A one-texel placeholder avoids allocating a glyph page before any text is drawn.
	ui.gpu.fallback_texture = SDL.CreateGPUTexture(ui.gpu.device, {
		type = .D2, format = .R8_UNORM, usage = {.SAMPLER},
		width = 1, height = 1, layer_count_or_depth = 1,
		num_levels = 1, sample_count = ._1,
	})
	return ui.gpu.fallback_texture != nil
}

atlas_page_ensure_pixels :: proc(ui: ^Renderer, page_index: u8) -> bool {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY))
	page := &ui.atlas.pages[page_index]
	if len(page.pixels) > 0 {
		return true
	}
	pixels, error := mem.alloc_bytes(
		ATLAS_SIZE * ATLAS_SIZE, alignment = 16, allocator = ui.allocator,
	)
	if error != nil || pixels == nil {
		log_error(
			"SDL_GPU: could not allocate a glyph atlas page",
			"text that needs this page is not drawn",
			fmt.tprintf("ATLAS_SIZE reserves %d bytes; check available memory",
				ATLAS_SIZE * ATLAS_SIZE),
		)
		return false
	}
	mem.zero(raw_data(pixels), len(pixels))
	page.pixels = pixels
	return true
}

atlas_page_ensure_texture :: proc(ui: ^Renderer, page_index: u8) -> bool {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY))
	page := &ui.atlas.pages[page_index]
	if page.texture != nil {
		return true
	}
	if ui.gpu.device == nil {
		return false
	}
	if ui.atlas.transfer == nil {
		ui.atlas.transfer = SDL.CreateGPUTransferBuffer(ui.gpu.device, {
			usage = .UPLOAD, size = u32(ATLAS_SIZE * ATLAS_SIZE),
		})
		if ui.atlas.transfer == nil { return false }
	}
	texture := SDL.CreateGPUTexture(ui.gpu.device, {
		type                 = .D2,
		format               = .R8_UNORM,
		usage                = {.SAMPLER},
		width                = ATLAS_SIZE,
		height               = ATLAS_SIZE,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to create glyph atlas page %d", page_index),
			sdl_error(),
			fmt.tprintf("ATLAS_PAGE_CAPACITY is %d, so it can ask for %d MiB of R8",
				ATLAS_PAGE_CAPACITY,
				ATLAS_PAGE_CAPACITY * ATLAS_SIZE * ATLAS_SIZE / (1024 * 1024)),
		)
		return false
	}
	page.texture = texture
	return true
}

atlas_has_pending_upload :: proc(ui: ^Renderer) -> bool {
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if ui.atlas.pages[page].dirty {
			return true
		}
	}
	return false
}

atlas_upload :: proc(ui: ^Renderer, copy_pass: ^SDL.GPUCopyPass) {
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &ui.atlas.pages[page_index]
		if !page.dirty {
			continue
		}
		assert(page.used_height > 0, "atlas_upload: dirty page with no glyphs")
		assert(len(page.pixels) == ATLAS_SIZE * ATLAS_SIZE,
			"atlas_upload: dirty page without pixel storage")
		if !atlas_page_ensure_texture(ui, u8(page_index)) {
			gpu_mark_device_lost(ui,
				"SDL_GPU: failed to create a glyph atlas page",
				"the device is rebuilt before the next frame",
			)
			return
		}

		height := u32(page.used_height)
		size := u32(ATLAS_SIZE) * height

		mapped := SDL.MapGPUTransferBuffer(ui.gpu.device, ui.atlas.transfer, true)
		assert(mapped != nil, "atlas_upload: failed to map transfer buffer")
		mem.copy(mapped, raw_data(page.pixels), int(size))
		SDL.UnmapGPUTransferBuffer(ui.gpu.device, ui.atlas.transfer)

		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = ui.atlas.transfer,
				offset          = 0,
				pixels_per_row  = u32(ATLAS_SIZE),
				rows_per_layer  = height,
			},
			{texture = page.texture, w = u32(ATLAS_SIZE), h = height, d = 1},
			true,
		)
		page.dirty = false
	}
}

atlas_glyph_hash :: proc(font: Font, char: u32, pixel_size: u16) -> int {
    h := u64(font)
    h ~= u64(char) * 0x9e3779b185ebca87
    h ~= u64(pixel_size) * 0xc2b2ae3d27d4eb4f
    h ~= h >> 33
    h *= 0xff51afd7ed558ccd
    h ~= h >> 33
    return int(h & u64(GLYPH_HASH_CAPACITY - 1))
}

atlas_index_glyph :: proc(ui: ^Renderer, index: int) {
    glyph := &ui.atlas.glyphs[index]
    slot := atlas_glyph_hash(glyph.font, glyph.char, glyph.pixel_size)
    for ui.atlas.glyph_hash[slot] != 0 {
        slot = (slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    ui.atlas.glyph_hash[slot] = index + 1
}

atlas_lookup_glyph :: proc(ui: ^Renderer, font: Font,
	char: u32, pixel_size: u16) -> int {
    slot := atlas_glyph_hash(font, char, pixel_size)
    for ui.atlas.glyph_hash[slot] != 0 {
        i := ui.atlas.glyph_hash[slot] - 1
        glyph := &ui.atlas.glyphs[i]
        if glyph.font == font && glyph.char == char && glyph.pixel_size == pixel_size {
            glyph.last_used_frame = ui.atlas.frame

            if glyph.width > 0 {
                ui.atlas.pages[glyph.page].last_used_frame = ui.atlas.frame
            }
            return i
        }
        slot = (slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    return -1
}

atlas_commit_glyph :: proc(ui: ^Renderer, glyph: Glyph) -> int {
	assert(ui.atlas.glyph_count < GLYPH_CAPACITY, "atlas_commit_glyph: capacity exceeded")
	index := ui.atlas.glyph_count
	ui.atlas.glyphs[index] = glyph
	ui.atlas.glyphs[index].last_used_frame = ui.atlas.frame
	if glyph.width > 0 {
		ui.atlas.pages[glyph.page].glyph_count += 1

		ui.atlas.pages[glyph.page].last_used_frame = ui.atlas.frame
	}
	ui.atlas.glyph_count += 1
	atlas_index_glyph(ui, index)
	return index
}

atlas_page_fits :: proc(page: ^AtlasPage, width: int, height: int) -> bool {
	assert(width > 0, "atlas_page_fits: width must be positive")
	assert(height > 0, "atlas_page_fits: height must be positive")

	x := page.cursor_x
	y := page.cursor_y
	shelf := page.shelf_height
	if x + width + ATLAS_GAP_PX > ATLAS_SIZE {
		x = 0
		y += shelf + ATLAS_GAP_PX
	}
	return y + height + ATLAS_GAP_PX <= ATLAS_SIZE
}

atlas_select_page :: proc(ui: ^Renderer, width: int, height: int) -> (^AtlasPage, u8) {
	assert(width > 0, "atlas_select_page: width must be positive")
	assert(height > 0, "atlas_select_page: height must be positive")

	for attempt in 0 ..= ATLAS_PAGE_CAPACITY {
		for index in 0 ..< ATLAS_PAGE_CAPACITY {
			page := &ui.atlas.pages[index]
			if atlas_page_fits(page, width, height) {
				if !atlas_page_ensure_pixels(ui, u8(index)) {
					return nil, 0
				}
				if ui.gpu.device != nil && !atlas_page_ensure_texture(ui, u8(index)) {
					return nil, 0
				}
				return page, u8(index)
			}
		}
		if !atlas_evict_page(ui) {
			break
		}
	}
	return nil, 0
}

atlas_evict_page :: proc(ui: ^Renderer) -> bool {
	oldest := -1
	for index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &ui.atlas.pages[index]
		if page.glyph_count == 0 || page.last_used_frame == ui.atlas.frame {
			continue
		}
		if oldest < 0 || page.last_used_frame < ui.atlas.pages[oldest].last_used_frame {
			oldest = index
		}
	}
	if oldest < 0 {
		return false
	}

	released := atlas_remove_page_glyphs(ui, u8(oldest))
	page := &ui.atlas.pages[oldest]

	if len(page.pixels) > 0 {
		mem.zero(raw_data(page.pixels), len(page.pixels))
	}
	page.cursor_x = 0
	page.cursor_y = 0
	page.shelf_height = 0
	page.used_height = 0
	page.glyph_count = 0

	log_note(
		"SDL_GPU: evicted glyph atlas page", oldest, "releasing", released, "glyph(s)",
	)
	return true
}

atlas_remove_page_glyphs :: proc(ui: ^Renderer, page_index: u8) -> int {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY), "atlas_remove_page_glyphs: no such page")
	removed := 0
	write := 0
	for read in 0 ..< ui.atlas.glyph_count {
		glyph := ui.atlas.glyphs[read]
		if glyph.width > 0 && glyph.page == page_index {
			removed += 1
			continue
		}
		ui.atlas.glyphs[write] = glyph
		write += 1
	}
	ui.atlas.glyph_count = write
	ui.atlas.glyph_hash = {}
	for i in 0 ..< ui.atlas.glyph_count {
	    atlas_index_glyph(ui, i)
	}
	return removed
}

atlas_reserve_rect :: proc(page: ^AtlasPage, width: int, height: int) -> (x: int, y: int) {
	assert(width > 0, "atlas_reserve_rect: width must be positive")
	assert(height > 0, "atlas_reserve_rect: height must be positive")

	if page.cursor_x + width + ATLAS_GAP_PX > ATLAS_SIZE {
		page.cursor_x = 0
		page.cursor_y += page.shelf_height + ATLAS_GAP_PX
		page.shelf_height = 0
	}
	assert(page.cursor_y + height + ATLAS_GAP_PX <= ATLAS_SIZE,
		"atlas_reserve_rect: page was selected without room")

	x = page.cursor_x
	y = page.cursor_y
	page.cursor_x = x + width + ATLAS_GAP_PX
	page.shelf_height = max(page.shelf_height, height)
	page.used_height = max(page.used_height, y + height)
	page.dirty = true
	return x, y
}

atlas_add_glyph :: proc(ui: ^Renderer, fonts: ^Fonts, key: Glyph_Key) -> int {
	if fonts == nil { return -1 }
	for ui.atlas.glyph_count == GLYPH_CAPACITY {
		if atlas_evict_page(ui) { continue }
		gpu_report_atlas_full(ui)
		return -1
	}
	bitmap, ok := font_rasterize(fonts, key, ui.allocator)
	if !ok { return -1 }
	defer delete(bitmap.pixels, ui.allocator)
	if bitmap.width == 0 || bitmap.height == 0 { return -1 }
	page, page_index := atlas_select_page(ui, bitmap.width, bitmap.height)
	if page == nil { gpu_report_atlas_full(ui); return -1 }
	x, y := atlas_reserve_rect(page, bitmap.width, bitmap.height)
	for row in 0 ..< bitmap.height {
		copy(page.pixels[(y + row) * ATLAS_SIZE + x:],
			bitmap.pixels[row * bitmap.width:(row + 1) * bitmap.width])
	}
	return atlas_commit_glyph(ui, {
		font = key.font, char = key.index, pixel_size = key.pixel_size,
		x = u16(x), y = u16(y), width = u16(bitmap.width), height = u16(bitmap.height),
		page = page_index,
	})
}

gpu_create_image_sampler :: proc(ui: ^Renderer) -> bool {
	ui.gpu.image_sampler = SDL.CreateGPUSampler(ui.gpu.device, {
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
	if ui.gpu.image_sampler == nil {
		log_error(
			"SDL_GPU: failed to create the image sampler",
			sdl_error(),
			"LINEAR with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}
	return true
}

gpu_image_entry :: proc(ui: ^Renderer, image: rawptr) -> ^GpuImage {
	if image == nil { return nil }
	for i in 0 ..< IMAGE_CAPACITY {
		if ui.image_pool[i].handle == image { return &ui.image_pool[i] }
	}
	return nil
}

gpu_copy_pixel_rows :: proc(image: Image_Pixels, destination: [^]u8) -> bool {
	assert(image.pixels != nil, "gpu_copy_pixel_rows: pixels must not be nil")
	assert(destination != nil, "gpu_copy_pixel_rows: destination must not be nil")

	row_bytes := image.width * IMAGE_BYTES_PER_PIXEL
	if image.pitch < row_bytes { return false }
	for row in 0 ..< image.height {
		mem.copy(destination[row * row_bytes:], image.pixels[row * image.pitch:], row_bytes)
	}
	return true
}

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

gpu_downsample_level :: proc(
	ui: ^Renderer,
	source: [^]u8,
	source_width: u32,
	source_height: u32,
	destination: [^]u8,
) -> (width: u32, height: u32) {
	assert(source != nil, "gpu_downsample_level: source must not be nil")
	assert(destination != nil, "gpu_downsample_level: destination must not be nil")
	assert(source_width > 0, "gpu_downsample_level: source width must be positive")
	assert(source_height > 0, "gpu_downsample_level: source height must be positive")
	assert(source_width > 1 || source_height > 1, "gpu_downsample_level: no mip below 1x1")

	width = max(source_width / 2, 1)
	height = max(source_height / 2, 1)

	for y in 0 ..< height {
		row_below := min(y * 2 + 1, source_height - 1)
		for x in 0 ..< width {
			column_right := min(x * 2 + 1, source_width - 1)

			texels := [4][^]u8{
				source[(y * 2 * source_width + x * 2) * IMAGE_BYTES_PER_PIXEL:],
				source[(y * 2 * source_width + column_right) * IMAGE_BYTES_PER_PIXEL:],
				source[(row_below * source_width + x * 2) * IMAGE_BYTES_PER_PIXEL:],
				source[(row_below * source_width + column_right) * IMAGE_BYTES_PER_PIXEL:],
			}

			linear_sum := [IMAGE_ALPHA_CHANNEL]u32{}
			alpha_sum := u32(0)
			for texel in texels {
				for channel in 0 ..< IMAGE_ALPHA_CHANNEL {
					linear_sum[channel] += u32(ui.srgb_byte_to_linear[texel[channel]])
				}
				alpha_sum += u32(texel[IMAGE_ALPHA_CHANNEL])
			}

			target := destination[(y * width + x) * IMAGE_BYTES_PER_PIXEL:]
			for channel in 0 ..< IMAGE_ALPHA_CHANNEL {
				target[channel] = ui.linear_to_srgb_byte[linear_sum[channel] / u32(len(texels))]
			}
			target[IMAGE_ALPHA_CHANNEL] = u8(alpha_sum / u32(len(texels)))
		}
	}
	return width, height
}

gpu_upload_image :: proc(ui: ^Renderer, image: Image_Pixels,
	texture: ^SDL.GPUTexture) -> bool {
	assert(image.pixels != nil, "gpu_upload_image: pixels must not be nil")
	assert(texture != nil, "gpu_upload_image: texture must not be nil")

	width := u32(image.width)
	height := u32(image.height)
	level_count := gpu_mip_level_count(width, height)

	size := u32(0)
	level_width := width
	level_height := height
	for level in 0 ..< level_count {
		size += level_width * level_height * IMAGE_BYTES_PER_PIXEL
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
	}

	transfer := SDL.CreateGPUTransferBuffer(ui.gpu.device, {usage = .UPLOAD, size = size})
	if transfer == nil {
		log_error(
			"SDL_GPU: failed to create the image upload buffer",
			sdl_error(),
			fmt.tprintf("one %dx%d image plus its mips needs %v bytes", width, height, size),
		)
		return false
	}
	defer SDL.ReleaseGPUTransferBuffer(ui.gpu.device, transfer)

	mapped := SDL.MapGPUTransferBuffer(ui.gpu.device, transfer, true)
	if mapped == nil {
		log_error(
			"SDL_GPU: failed to map the image upload buffer",
			sdl_error(),
			"the device may be lost; this image is not drawn",
		)
		return false
	}

	if !gpu_copy_pixel_rows(image, cast([^]u8)mapped) {
		SDL.UnmapGPUTransferBuffer(ui.gpu.device, transfer)
		return false
	}

	pixels := cast([^]u8)mapped
	source_offset := u32(0)
	source_width := width
	source_height := height
	destination_offset := width * height * IMAGE_BYTES_PER_PIXEL
	for level in 1 ..< level_count {
		next_width, next_height := gpu_downsample_level(
			ui, pixels[source_offset:],
			source_width,
			source_height,
			pixels[destination_offset:],
		)
		source_offset = destination_offset
		source_width = next_width
		source_height = next_height
		destination_offset += next_width * next_height * IMAGE_BYTES_PER_PIXEL
	}

	SDL.UnmapGPUTransferBuffer(ui.gpu.device, transfer)
	return gpu_submit_image_copy(ui, transfer, texture, width, height, level_count)
}

gpu_submit_image_copy :: proc(
	ui: ^Renderer,
	transfer: ^SDL.GPUTransferBuffer,
	texture: ^SDL.GPUTexture,
	width: u32,
	height: u32,
	level_count: u32,
) -> bool {
	assert(transfer != nil, "gpu_submit_image_copy: transfer must not be nil")
	assert(texture != nil, "gpu_submit_image_copy: texture must not be nil")
	assert(level_count > 0, "gpu_submit_image_copy: a texture has at least one level")

	command_buffer := SDL.AcquireGPUCommandBuffer(ui.gpu.device)
	if command_buffer == nil {
		log_error(
			"SDL_GPU: failed to acquire a command buffer for the image upload",
			sdl_error(),
			"the device may be lost; this image is not drawn",
		)
		return false
	}

	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	offset := u32(0)
	level_width := width
	level_height := height
	for level in 0 ..< level_count {
		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = transfer,
				offset          = offset,
				pixels_per_row  = level_width,
				rows_per_layer  = level_height,
			},
			{
				texture   = texture,
				mip_level = level,
				w         = level_width,
				h         = level_height,
				d         = 1,
			},

			false,
		)
		offset += level_width * level_height * IMAGE_BYTES_PER_PIXEL
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
	}
	SDL.EndGPUCopyPass(copy_pass)

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		log_error(
			"SDL_GPU: failed to submit the image upload",
			sdl_error(),
			"the device is in an error state; this image is not drawn",
		)
		return false
	}
	if !SDL.WaitForGPUIdle(ui.gpu.device) {
		log_warning(
			"SDL_GPU: the device did not go idle after an image upload",
			sdl_error(),
			"the upload buffer is released anyway; the driver may report in-flight use",
		)
	}
	return true
}

gpu_append_image :: proc(
    ui: ^Renderer,
    command: ^Paint_Command,
    data: Paint_Image,
    clip: ClipRect,
    scale: f32,
    instance_count: ^int,
) {
    entry := gpu_image_entry(ui, data.handle)
    if entry == nil {
        gpu_report_unknown_image(ui)
        return
    }
    if entry.texture == nil {
        return
    }
    if instance_count^ == QUAD_INSTANCE_CAPACITY {
        ui.gpu.instance_overflow = true
        gpu_report_overflow(ui)
        return
    }
    if instance_count^ == QUAD_INSTANCE_CAPACITY {
        ui.gpu.instance_overflow = true
        gpu_report_overflow(ui)
        return
    }
    slot := gpu_sampler_slot(ui, entry.texture, ui.gpu.image_sampler, u32(instance_count^))
    _ = gpu_append_instance(ui, {
        bounds = device_pixel_rect(command.bounds, scale),
        radii = quad_radii(command.radii, scale),
        uv_rect = data.uv, clip = clip,
        kind = KIND_IMAGE, texture_slot = u32(slot), overlay = command.overlay,
    }, instance_count)
}

gpu_begin_batch :: proc(ui: ^Renderer, first_instance: u32) {
	assert(ui.gpu.batch_count < GPU_BATCH_CAPACITY, "gpu_begin_batch: capacity exceeded")
	assert(first_instance < QUAD_INSTANCE_CAPACITY, "gpu_begin_batch: no instance space left")
	if ui.gpu.batch_count > 0 {
		previous := &ui.gpu.batches[ui.gpu.batch_count - 1]

		assert(previous.texture_count == SAMPLER_SLOT_CAPACITY)
		assert(previous.instance_count >= SAMPLER_SLOT_CAPACITY)
		assert(previous.first_instance + previous.instance_count == first_instance)
	}
	ui.gpu.batch_count += 1
	batch := &ui.gpu.batches[ui.gpu.batch_count - 1]
	batch^ = {first_instance = first_instance}
}

gpu_sampler_slot :: proc(
	ui: ^Renderer,
	texture: ^SDL.GPUTexture,
	sampler: ^SDL.GPUSampler,
	instance_count: u32,
) -> int {
	assert(texture != nil, "gpu_sampler_slot: texture must not be nil")
	assert(sampler != nil, "gpu_sampler_slot: sampler must not be nil")
	assert(ui.gpu.batch_count > 0, "gpu_sampler_slot: no active batch")
	batch := &ui.gpu.batches[ui.gpu.batch_count - 1]

	for slot in 0 ..< batch.texture_count {
		if batch.textures[slot] == texture {

			assert(batch.samplers[slot] == sampler,
				"gpu_sampler_slot: one texture bound with two samplers")
			return int(slot)
		}
	}
	if batch.texture_count == SAMPLER_SLOT_CAPACITY {
		gpu_begin_batch(ui, instance_count)
		batch = &ui.gpu.batches[ui.gpu.batch_count - 1]
	}
	batch.textures[batch.texture_count] = texture
	batch.samplers[batch.texture_count] = sampler
	batch.texture_count += 1
	return int(batch.texture_count - 1)
}

gpu_report_unknown_image :: proc(ui: ^Renderer) {
	if .Unknown_Image in ui.warnings {
		return
	}
	ui.warnings += {.Unknown_Image}
	log_warning(
		"SDL_GPU: an image command has no uploaded resource in this renderer",
		"the image is not drawn",
		"load images with img",
	)
}

gpu_available :: proc(renderer: ^Renderer) -> bool {
	return renderer.gpu.device != nil && !renderer.gpu.device_lost
}

gpu_image_ready :: proc(renderer: ^Renderer, handle: rawptr, version: u64) -> bool {
	entry := gpu_image_entry(renderer, handle)
	return entry != nil && entry.version == version && entry.texture != nil
}

gpu_forget_image :: proc(renderer: ^Renderer, handle: rawptr) {
	entry := gpu_image_entry(renderer, handle)
	if entry == nil { return }
	if entry.texture != nil && renderer.gpu.device != nil {
		SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture)
	}
	entry^ = {}
}

gpu_store_image :: proc(renderer: ^Renderer, handle: rawptr, version: u64,
	image: Image_Pixels) -> bool {
	entry := gpu_image_entry(renderer, handle)
	if entry == nil {
		for i in 0 ..< IMAGE_CAPACITY {
			if renderer.image_pool[i].handle == nil { entry = &renderer.image_pool[i]; break }
		}
	}
	if entry == nil || !gpu_available(renderer) { return false }
	width, height := u32(image.width), u32(image.height)
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = IMAGE_TEXTURE_FORMAT, usage = {.SAMPLER},
		width = width, height = height, layer_count_or_depth = 1,
		num_levels = gpu_mip_level_count(width, height), sample_count = ._1,
	})
	if texture == nil { return false }
	if !gpu_upload_image(renderer, image, texture) {
		SDL.ReleaseGPUTexture(renderer.gpu.device, texture)
		return false
	}
	if entry.texture != nil { SDL.ReleaseGPUTexture(renderer.gpu.device, entry.texture) }
	entry^ = {handle = handle, version = version, texture = texture}
	return true
}

gpu_prepare :: proc(renderer: ^Renderer) -> bool {
	if !renderer.gpu.device_lost { return renderer.gpu.device != nil }
	if SDL.GetTicks() < renderer.gpu_recovery_not_before { return false }
	if !gpu_recover_device(renderer) {
		renderer.gpu_recovery_not_before = SDL.GetTicks() + GPU_RECOVERY_RETRY_MS
		return false
	}
	return true
}
