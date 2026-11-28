#+private
package sati

import "core:fmt"
import SDL "vendor:sdl3"

GPU_INSTANCE_BUFFER_SLOT    :: 0
GPU_VIEWPORT_UNIFORM_SLOT   :: 0

GPU_TEXTURE_SAMPLER_SLOT    :: 0

quad_vertex_buffer_bytes :: proc(instance_capacity: int) -> u32 {
	assert(instance_capacity > 0, "quad_vertex_buffer_bytes: capacity must be positive")
	return u32(instance_capacity * QUAD_INSTANCE_BYTES)
}

SCENE_COLOR_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

QUAD_VERTEX_SPIRV      :: #load("../shaders/quad.vert.spv")
QUAD_FRAGMENT_SPIRV    :: #load("../shaders/quad.frag.spv")
PRESENT_VERTEX_SPIRV   :: #load("../shaders/present.vert.spv")
PRESENT_FRAGMENT_SPIRV :: #load("../shaders/present.frag.spv")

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
			"shaders/quad.vert.spv is stale or not SPIR-V; run ./build.sh",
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
		num_storage_buffers = 2,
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
	defer SDL.ReleaseGPUShader(renderer.gpu.device, fragment_shader)

	instance_buffer_description := SDL.GPUVertexBufferDescription{
		slot               = GPU_INSTANCE_BUFFER_SLOT,
		pitch              = u32(size_of(Quad_Instance)),
		input_rate         = .INSTANCE,
		instance_step_rate = 0,
	}
	vertex_attributes := [13]SDL.GPUVertexAttribute{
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
		gpu_instance_attribute(10, .UINT, offset_of(Quad_Instance, rounded_clip_index)),
		gpu_instance_attribute(11, .UINT, offset_of(Quad_Instance, gradient_index)),
		gpu_instance_attribute(12, .UINT, offset_of(Quad_Instance, overlay_index)),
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
			"shaders/present.vert.spv is stale or not SPIR-V; run ./build.sh",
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
			"shaders/present.frag.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(renderer.gpu.device, fragment_shader)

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

	color_target := SDL.GPUColorTargetDescription{
		format      = renderer.gpu.swapchain_format,
		blend_state = {}, 
	}

	renderer.gpu.present_pipeline = SDL.CreateGPUGraphicsPipeline(renderer.gpu.device, {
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
	if renderer.gpu.present_pipeline == nil {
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
	offset_bytes: uintptr,
) -> SDL.GPUVertexAttribute {
	return {
		location    = location,
		buffer_slot = GPU_INSTANCE_BUFFER_SLOT,
		format      = format,
		offset      = u32(offset_bytes),
	}
}

gpu_create_buffers :: proc(renderer: ^Renderer) -> bool {
	assert(renderer.gpu.instance_capacity > 0, "gpu_create_buffers: no instance capacity")
	assert(len(renderer.gpu.instances) == renderer.gpu.instance_capacity,
		"gpu_create_buffers: instance storage does not match the capacity")
	assert(len(renderer.gpu.batches) == gpu_batch_capacity(renderer.gpu.instance_capacity),
		"gpu_create_buffers: batch storage does not match the capacity")

	renderer.gpu.gradient_buffer = SDL.CreateGPUBuffer(renderer.gpu.device, {
		usage = {.GRAPHICS_STORAGE_READ}, size = GPU_GRADIENT_BUFFER_BYTES,
	})
	renderer.gpu.gradient_transfer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
		usage = .UPLOAD, size = GPU_GRADIENT_BUFFER_BYTES,
	})
	renderer.gpu.overlay_buffer = SDL.CreateGPUBuffer(renderer.gpu.device, {
		usage = {.GRAPHICS_STORAGE_READ}, size = GPU_OVERLAY_BUFFER_BYTES,
	})
	renderer.gpu.overlay_transfer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
		usage = .UPLOAD, size = GPU_OVERLAY_BUFFER_BYTES,
	})
	if renderer.gpu.gradient_buffer == nil || renderer.gpu.gradient_transfer == nil ||
	   renderer.gpu.overlay_buffer == nil || renderer.gpu.overlay_transfer == nil {
		log_error("SDL_GPU: failed to create the paint buffers", sdl_error(),
			fmt.tprintf("paint tables reserve %v + %v bytes",
				GPU_GRADIENT_BUFFER_BYTES, GPU_OVERLAY_BUFFER_BYTES))
		return false
	}
	renderer.gpu.vertex_buffer = SDL.CreateGPUBuffer(renderer.gpu.device, {
		usage = {.VERTEX},
		size  = quad_vertex_buffer_bytes(renderer.gpu.instance_capacity),
	})
	if renderer.gpu.vertex_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance vertex buffer",
			sdl_error(),
			fmt.tprintf("%v instances reserve %v bytes", renderer.gpu.instance_capacity,
				quad_vertex_buffer_bytes(renderer.gpu.instance_capacity)),
		)
		return false
	}

	renderer.gpu.transfer_buffer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
		usage = .UPLOAD,
		size  = quad_vertex_buffer_bytes(renderer.gpu.instance_capacity),
	})
	if renderer.gpu.transfer_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance upload buffer",
			sdl_error(),
			fmt.tprintf("%v instances reserve %v bytes", renderer.gpu.instance_capacity,
				quad_vertex_buffer_bytes(renderer.gpu.instance_capacity)),
		)
		return false
	}
	return true
}
