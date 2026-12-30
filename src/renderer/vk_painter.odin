#+build linux, windows
package renderer

import "core:math"
import "core:mem"
import "core:slice"
import "core:time"
import plat "../platform"
import vk "vendor:vulkan"

@(private)
VK_BIN_COARSE_SPIRV  :: #load("shaders/bin_coarse.comp.spv")
@(private)
VK_BIN_FINE_SPIRV    :: #load("shaders/bin_fine.comp.spv")
@(private)
VK_PAINT_TILES_SPIRV :: #load("shaders/paint_tiles.comp.spv")
@(private)
VK_BACKDROP_BLUR_SPIRV :: #load("shaders/backdrop_blur.comp.spv")

VK_DMABUF_RING_SLOTS :: 5
VK_ATLAS_PAGE_PX     :: u32(1024)
VK_HEADROOM_ALIGN    :: u32(256)

@(private)
VK_Atlas_Glyph :: struct {
	page_index: int,
	x, y:       u16,
	width:      u16,
	height:     u16,
}

@(private)
VK_Atlas_Page :: struct {
	image:    VK_Image,
	color:    bool,
	cursor_x: u32,
	cursor_y: u32,
	row_h:    u32,
	revision: u32,
}

@(private)
VK_Atlas_Upload :: struct {
	page_index: int,
	x, y:       u32,
	w, h:       u32,
	data_off:   int,
	data_len:   int,
}

@(private)
VK_Image_Entry :: struct {
	image:        VK_Image,
	src_ptr:      rawptr,
	src_revision: u32,
	width:        int,
	height:       int,
	revision:     u32,
}

@(private)
VK_Layer_Entry :: struct {
	image:         VK_Image,
	width:         u32,
	height:        u32,
	revision:      u32,
	last_used_seq: u32,
}

@(private)
VK_Custom_Shader :: struct {
	layout:   vk.PipelineLayout,
	pipe:     vk.Pipeline,
	revision: u32,
}

@(private)
VK_Layer_Pass_Plan :: struct {
	key:         u64,
	size_px:     [2]u32,
	origin_px:   [2]f32,
	clear_color: RGBA,
	chunk_start: int,
	chunk_count: int,
}

@(private)
VK_Frame_Resources :: struct {
	desc_pool:        vk.DescriptorPool,
	desc_pool_chunks: u32,
	params_ubo_cap:   u32,
	persistent_pool:  vk.DescriptorPool,
	bc_sets:          [3]vk.DescriptorSet,
	bf_sets:          [3]vk.DescriptorSet,
	pt_sets:          [3]vk.DescriptorSet,
	persistent_ready: bool,
	cached_cmd:       vk.Buffer,
	cached_aux:       vk.Buffer,
	cached_coarse:    vk.Buffer,
	cached_tl:        vk.Buffer,
	cached_tm:        vk.Buffer,
	cached_th:        vk.Buffer,
	cached_dt:        vk.Buffer,
	cached_tf:        vk.Buffer,
	cached_target:    vk.ImageView,
	cached_textures:  [SAMPLER_SLOT_CAPACITY]vk.ImageView,
	cached_samplers:  [SAMPLER_SLOT_CAPACITY]vk.Sampler,
	cached_tex_count: u32,
	cmd_buf:          VK_Buffer,
	aux_buf:          VK_Buffer,
	params_buf:       VK_Buffer,
	staging_buf:      VK_Buffer,
}

@(private)
VK_DMABUF_Slot :: struct {
	dmabuf:          VK_Platform_Image,
	wl_buf:          VK_Platform_Buffer,
	fence:           vk.Fence,
	cmd:             vk.CommandBuffer,
	res:             VK_Frame_Resources,
	acq_sem:         vk.Semaphore,
	rel_sem:         vk.Semaphore,
	write_sem:       vk.Semaphore,
	wl_acq_tl:       plat.Sync_Timeline,
	wl_rel_tl:       plat.Sync_Timeline,
	acq_pt:          u64,
	gpu_point:       u64,
	rel_pt:          u64,
	explicit_sync:   bool,
	width:           u32,
	height:          u32,
	last_active_w:   u32,
	last_active_h:   u32,
	needs_full_blit: bool,
	stale_rects:     [dynamic]plat.Damage_Rect,
	in_flight:       bool,
}

@(private)
VK_Shared_Resource :: union {VK_Buffer, VK_Image}

@(private)
VK_Retired_Resource :: struct {
	resource: VK_Shared_Resource,
	point: u64,
}

VK_Painter :: struct {
	allocator: mem.Allocator,
	ready:     bool,

	shared: ^VK_Shared_Context,
	cmd_pool: vk.CommandPool,
	offscreen_in_flight: bool,

	using dmabuf_readiness: VK_DMABUF_Readiness,

	// Persistent GPU-side compute buffers (serialized on single GPU queue)
	coarse_buf:     VK_Buffer,
	tile_list_buf:  VK_Buffer,
	tile_meta_buf:  VK_Buffer,
	tile_hash_buf:  VK_Buffer,
	dirty_tile_buf: VK_Buffer,
	indirect_buf:   VK_Buffer,
	tile_frame_buf: VK_Buffer,
	readback_buf:   VK_Buffer,

	// Persistent pooled compute output image (256px headroom)
	output_image: VK_Image,
	blur_scratch: VK_Image,
	active_w:     u32,
	active_h:     u32,
	fine_x:       u32,
	fine_y:       u32,
	cache_valid:  bool,
	frame_seq:    u32,

	// Offscreen command buffer + fence + per-frame resources
	offscreen_cmd:   vk.CommandBuffer,
	offscreen_fence: vk.Fence,
	offscreen_res:   VK_Frame_Resources,

	// Zero-swapchain ring (5 slots)
	slots:            [VK_DMABUF_RING_SLOTS]VK_DMABUF_Slot,
	drm_format:       u32,
	dmabuf_vk_format: vk.Format,
	dmabuf_mods:      [dynamic]u64,
	presenter_bound:  VK_Platform_Presenter,
	win32_acq_sem:    vk.Semaphore,
	win32_acq_pt:     u64,
	win32_acq_init:   bool,
	win32_last_slot:  int,

	// CPU-side 64x64 partial-damage & unchanged-frame tracking
	dmg_curr:     [dynamic]u32,
	dmg_prev:     [dynamic]u32,
	damage_rects: [dynamic]plat.Damage_Rect,
	blit_scratch: [dynamic]vk.ImageBlit,
	damage_w:     u32,
	damage_h:     u32,
	damage_valid: bool,

	// CPU-side command collector buffers (matched to vk_collect.odin)
	commands:        [dynamic]GPU_Command,
	aux:             [dynamic][4]f32,
	aux_upload:      [dynamic][4]f32,
	chunks:          [dynamic]GPU_Painter_Chunk,
	gradients:       [dynamic]GPU_Gradient,
	gradient_hashes: [dynamic]u32,
	clips:           [dynamic]GPU_Clip,
	clip_hashes:     [dynamic]u32,
	overlay_hashes:  [dynamic]u32,
	polyline_points: [dynamic][2]f32,
	table_offsets:   [4]u32,

	// Glyph atlas & decoded image cache
	atlas_pages:       [dynamic]VK_Atlas_Page,
	atlas_glyphs:      map[Glyph_Key]VK_Atlas_Glyph,
	atlas_uploads:     [dynamic]VK_Atlas_Upload,
	image_uploads:     [dynamic]VK_Image_Upload,
	atlas_upload_data: [dynamic]u8,
	atlas_raster_buf:  [dynamic]u8,
	images:            map[Image_Handle]VK_Image_Entry,
	image_revision:    u32,
	layer_cache:       map[u64]VK_Layer_Entry,
	layer_plans:       [dynamic]VK_Layer_Pass_Plan,
	custom_shaders:    map[Shader_Handle]VK_Custom_Shader,
	main_chunk_start:  int,

	// Stats & timing
	debug:               Painter_Debug_Config,
	stats:               Painter_Stats,
	last_collect_us:     f64,
	last_dirty_hash_us:  f64,
	last_acquire_us:     f64,
	last_submit_us:      f64,
	last_present_us:     f64,
	last_damage_pct:     f64,
	last_paint_clip_pct: f64,
	last_full_paint:     bool,
}

@(private)
vk_align_headroom :: proc(v: u32) -> u32 {
	padded := v + 128
	return ((padded + VK_HEADROOM_ALIGN - 1) / VK_HEADROOM_ALIGN) * VK_HEADROOM_ALIGN
}

@(private)
vk_create_shader_module :: proc(dev: ^VK_Device, code: []u8) -> (vk.ShaderModule, bool) {
	if len(code) == 0 || len(code) % 4 != 0 {return 0, false}
	ci := vk.ShaderModuleCreateInfo{
		sType    = .SHADER_MODULE_CREATE_INFO,
		codeSize = len(code),
		pCode    = cast(^u32)raw_data(code),
	}
	mod: vk.ShaderModule
	if vk.CreateShaderModule(dev.device, &ci, nil, &mod) != .SUCCESS {return 0, false}
	return mod, true
}

@(private)
vk_make_set_layout :: proc(dev: ^VK_Device, bindings: []vk.DescriptorSetLayoutBinding) -> (vk.DescriptorSetLayout, bool) {
	ci := vk.DescriptorSetLayoutCreateInfo{
		sType        = .DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
		bindingCount = u32(len(bindings)),
		pBindings    = len(bindings) > 0 ? raw_data(bindings) : nil,
	}
	layout: vk.DescriptorSetLayout
	if vk.CreateDescriptorSetLayout(dev.device, &ci, nil, &layout) != .SUCCESS {return 0, false}
	return layout, true
}

@(private)
vk_make_compute_pipeline :: proc(
	dev: ^VK_Device,
	cache: vk.PipelineCache,
	spirv: []u8,
	set_layouts: []vk.DescriptorSetLayout,
) -> (pl: vk.PipelineLayout, pipe: vk.Pipeline, ok: bool) {
	mod, mod_ok := vk_create_shader_module(dev, spirv)
	if !mod_ok {return 0, 0, false}
	defer vk.DestroyShaderModule(dev.device, mod, nil)

	pl_ci := vk.PipelineLayoutCreateInfo{
		sType          = .PIPELINE_LAYOUT_CREATE_INFO,
		setLayoutCount = u32(len(set_layouts)),
		pSetLayouts    = raw_data(set_layouts),
	}
	if vk.CreatePipelineLayout(dev.device, &pl_ci, nil, &pl) != .SUCCESS {return 0, 0, false}

	p_ci := vk.ComputePipelineCreateInfo{
		sType = .COMPUTE_PIPELINE_CREATE_INFO,
		stage = {
			sType  = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage  = {.COMPUTE},
			module = mod,
			pName  = "main",
		},
		layout = pl,
	}
	if vk.CreateComputePipelines(dev.device, cache, 1, &p_ci, nil, &pipe) != .SUCCESS {
		if pipe != 0 {vk.DestroyPipeline(dev.device, pipe, nil)}
		vk.DestroyPipelineLayout(dev.device, pl, nil)
		return 0, 0, false
	}
	return pl, pipe, true
}

vk_painter_init :: proc(
	p: ^VK_Painter,
	pref: VK_GPU_Preference = .Integrated,
	transparent := false,
	allocator := context.allocator,
) -> bool {
	if p == nil {return false}
	p^ = {allocator = allocator}
	p.commands.allocator = allocator
	p.aux.allocator = allocator
	p.aux_upload.allocator = allocator
	p.chunks.allocator = allocator
	p.gradients.allocator = allocator
	p.gradient_hashes.allocator = allocator
	p.clips.allocator = allocator
	p.clip_hashes.allocator = allocator
	p.overlay_hashes.allocator = allocator
	p.polyline_points.allocator = allocator
	p.atlas_pages.allocator = allocator
	p.atlas_glyphs = make(map[Glyph_Key]VK_Atlas_Glyph, allocator)
	p.atlas_uploads.allocator = allocator
	p.image_uploads.allocator = allocator
	p.atlas_upload_data.allocator = allocator
	p.atlas_raster_buf.allocator = allocator
	p.images = make(map[Image_Handle]VK_Image_Entry, allocator)
	p.layer_cache = make(map[u64]VK_Layer_Entry, allocator)
	p.custom_shaders = make(map[Shader_Handle]VK_Custom_Shader, allocator)
	p.layer_plans.allocator = allocator
	p.dmabuf_mods.allocator = allocator
	p.dmg_curr.allocator = allocator
	p.dmg_prev.allocator = allocator
	p.damage_rects.allocator = allocator
	p.blit_scratch.allocator = allocator
	for &slot in p.slots {
		slot.stale_rects.allocator = allocator
		slot.needs_full_blit = true
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
			for &plane in slot.dmabuf.planes {plane.fd = -1}
		}
	}

	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		p.drm_format = transparent ? DRM_FORMAT_ARGB8888 : DRM_FORMAT_XRGB8888
	}
	p.dmabuf_vk_format = .B8G8R8A8_UNORM
	p.win32_last_slot = -1

	succeeded := false
	defer if !succeeded {vk_painter_destroy(p)}

	p.shared = vk_shared_acquire(pref)
	if p.shared == nil {return false}
	pool_ci := vk.CommandPoolCreateInfo{
		sType = .COMMAND_POOL_CREATE_INFO,
		flags = {.RESET_COMMAND_BUFFER},
		queueFamilyIndex = p.shared.dev.queue_family,
	}
	if vk.CreateCommandPool(p.shared.dev.device, &pool_ci, nil, &p.cmd_pool) != .SUCCESS {return false}
	ok: bool
	if p.indirect_buf, ok = vk_create_buffer(&p.shared.dev, 16, {.STORAGE_BUFFER, .INDIRECT_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}); !ok {return false}

	init_frame_res :: proc(shared: ^VK_Shared_Context, res: ^VK_Frame_Resources) -> bool {
		dev := &shared.dev
		if !vk_ensure_frame_desc_and_ubo(dev, res, 64) {return false}

		pp_sizes := [4]vk.DescriptorPoolSize{
			{type = .STORAGE_BUFFER, descriptorCount = 20},
			{type = .UNIFORM_BUFFER_DYNAMIC, descriptorCount = 4},
			{type = .STORAGE_IMAGE, descriptorCount = 2},
			{type = .COMBINED_IMAGE_SAMPLER, descriptorCount = 16},
		}
		pp_ci := vk.DescriptorPoolCreateInfo{
			sType         = .DESCRIPTOR_POOL_CREATE_INFO,
			maxSets       = 9,
			poolSizeCount = u32(len(pp_sizes)),
			pPoolSizes    = raw_data(pp_sizes[:]),
		}
		if vk.CreateDescriptorPool(dev.device, &pp_ci, nil, &res.persistent_pool) != .SUCCESS {return false}

		layouts := [9]vk.DescriptorSetLayout{
			shared.bc_set0, shared.bc_set1, shared.bc_set2,
			shared.bf_set0, shared.bf_set1, shared.bf_set2,
			shared.pt_set0, shared.pt_set1, shared.pt_set2,
		}
		alloc_out: [9]vk.DescriptorSet
		ai := vk.DescriptorSetAllocateInfo{
			sType              = .DESCRIPTOR_SET_ALLOCATE_INFO,
			descriptorPool     = res.persistent_pool,
			descriptorSetCount = 9,
			pSetLayouts        = raw_data(layouts[:]),
		}
		if vk.AllocateDescriptorSets(dev.device, &ai, raw_data(alloc_out[:])) != .SUCCESS {return false}
		res.bc_sets = {alloc_out[0], alloc_out[1], alloc_out[2]}
		res.bf_sets = {alloc_out[3], alloc_out[4], alloc_out[5]}
		res.pt_sets = {alloc_out[6], alloc_out[7], alloc_out[8]}
		return true
	}

	// Allocate per-slot command buffers, fences & isolated frame resources (zero GPU data races!)
	alloc_cmd_fence :: proc(dev: ^VK_Device, pool: vk.CommandPool) -> (vk.CommandBuffer, vk.Fence, bool) {
		cb_ai := vk.CommandBufferAllocateInfo{
			sType              = .COMMAND_BUFFER_ALLOCATE_INFO,
			commandPool        = pool,
			level              = .PRIMARY,
			commandBufferCount = 1,
		}
		cb: vk.CommandBuffer
		if vk.AllocateCommandBuffers(dev.device, &cb_ai, &cb) != .SUCCESS {return nil, 0, false}
		f_ci := vk.FenceCreateInfo{sType = .FENCE_CREATE_INFO, flags = {.SIGNALED}}
		fence: vk.Fence
		if vk.CreateFence(dev.device, &f_ci, nil, &fence) != .SUCCESS {return nil, 0, false}
		return cb, fence, true
	}

	if p.offscreen_cmd, p.offscreen_fence, ok = alloc_cmd_fence(&p.shared.dev, p.cmd_pool); !ok {return false}
	if !init_frame_res(p.shared, &p.offscreen_res) {return false}
	for &slot in p.slots {
		if slot.cmd, slot.fence, ok = alloc_cmd_fence(&p.shared.dev, p.cmd_pool); !ok {return false}
		if !init_frame_res(p.shared, &slot.res) {return false}
	}

	p.ready = true
	succeeded = true
	return true
}

vk_invalidate_tiles :: proc(p: ^VK_Painter) {
	if p != nil {
		p.cache_valid = false
		p.damage_valid = false
	}
}

vk_painter_destroy :: proc(p: ^VK_Painter) {
	if p == nil {return}
	if p.shared != nil {
		when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {vk_dmabuf_destroy_readiness(p)}
		for &slot in p.slots {
			if slot.in_flight {_ = vk.WaitForFences(p.shared.dev.device, 1, &slot.fence, true, max(u64))}
		}
		if p.offscreen_in_flight {
			_ = vk.WaitForFences(p.shared.dev.device, 1, &p.offscreen_fence, true, max(u64))
		}
		if p.cmd_pool != 0 {vk.DestroyCommandPool(p.shared.dev.device, p.cmd_pool, nil)}
		destroy_frame_res :: proc(dev: ^VK_Device, res: ^VK_Frame_Resources) {
			vk_destroy_buffer(dev, &res.cmd_buf)
			vk_destroy_buffer(dev, &res.aux_buf)
			vk_destroy_buffer(dev, &res.params_buf)
			vk_destroy_buffer(dev, &res.staging_buf)
			if res.desc_pool != 0 {vk.DestroyDescriptorPool(dev.device, res.desc_pool, nil); res.desc_pool = 0}
			if res.persistent_pool != 0 {vk.DestroyDescriptorPool(dev.device, res.persistent_pool, nil); res.persistent_pool = 0}
		}
		for &slot in p.slots {
			when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
				if slot.wl_acq_tl != 0 && p.presenter_bound.destroy_timeline != nil {
					p.presenter_bound.destroy_timeline(p.presenter_bound.data, slot.wl_acq_tl)
					slot.wl_acq_tl = 0
				}
				if slot.wl_rel_tl != 0 && p.presenter_bound.destroy_timeline != nil {
					p.presenter_bound.destroy_timeline(p.presenter_bound.data, slot.wl_rel_tl)
					slot.wl_rel_tl = 0
				}
				if slot.acq_sem != 0 {vk.DestroySemaphore(p.shared.dev.device, slot.acq_sem, nil); slot.acq_sem = 0}
				if slot.rel_sem != 0 {vk.DestroySemaphore(p.shared.dev.device, slot.rel_sem, nil); slot.rel_sem = 0}
				if slot.write_sem != 0 {vk.DestroySemaphore(p.shared.dev.device, slot.write_sem, nil); slot.write_sem = 0}
				if slot.wl_buf != 0 && p.presenter_bound.destroy_buffer != nil {
					p.presenter_bound.destroy_buffer(p.presenter_bound.data, slot.wl_buf)
					slot.wl_buf = 0
				}
				vk_destroy_dmabuf_image(&p.shared.dev, &slot.dmabuf)
			} else when ODIN_OS == .Windows {
				if slot.wl_buf != 0 && p.presenter_bound.destroy_shared_buffer != nil {
					p.presenter_bound.destroy_shared_buffer(p.presenter_bound.data, slot.wl_buf)
					slot.wl_buf = 0
				}
				vk_destroy_win32_image(&p.shared.dev, &slot.dmabuf)
			}
			destroy_frame_res(&p.shared.dev, &slot.res)
			if slot.fence != 0 {vk.DestroyFence(p.shared.dev.device, slot.fence, nil)}
		}
		if p.win32_acq_sem != 0 {
			vk.DestroySemaphore(p.shared.dev.device, p.win32_acq_sem, nil)
			p.win32_acq_sem = 0
		}
		destroy_frame_res(&p.shared.dev, &p.offscreen_res)
		if p.offscreen_fence != 0 {vk.DestroyFence(p.shared.dev.device, p.offscreen_fence, nil)}
		for &pg in p.atlas_pages {vk_destroy_image(&p.shared.dev, &pg.image)}
		for _, &ie in p.images {vk_destroy_image(&p.shared.dev, &ie.image)}
		for _, &le in p.layer_cache {vk_destroy_image(&p.shared.dev, &le.image)}
		for _, cs in p.custom_shaders {
			if cs.pipe != 0 {vk.DestroyPipeline(p.shared.dev.device, cs.pipe, nil)}
			if cs.layout != 0 {vk.DestroyPipelineLayout(p.shared.dev.device, cs.layout, nil)}
		}
		vk_destroy_image(&p.shared.dev, &p.output_image)
		vk_destroy_image(&p.shared.dev, &p.blur_scratch)
		vk_destroy_buffer(&p.shared.dev, &p.coarse_buf)
		vk_destroy_buffer(&p.shared.dev, &p.tile_list_buf)
		vk_destroy_buffer(&p.shared.dev, &p.tile_meta_buf)
		vk_destroy_buffer(&p.shared.dev, &p.tile_hash_buf)
		vk_destroy_buffer(&p.shared.dev, &p.dirty_tile_buf)
		vk_destroy_buffer(&p.shared.dev, &p.indirect_buf)
		vk_destroy_buffer(&p.shared.dev, &p.tile_frame_buf)
		vk_destroy_buffer(&p.shared.dev, &p.readback_buf)

	}
	vk_shared_release(p.shared)
	delete(p.commands)
	delete(p.aux)
	delete(p.aux_upload)
	delete(p.chunks)
	delete(p.gradients)
	delete(p.gradient_hashes)
	delete(p.clips)
	delete(p.clip_hashes)
	delete(p.overlay_hashes)
	delete(p.polyline_points)
	delete(p.atlas_pages)
	delete(p.atlas_glyphs)
	delete(p.atlas_uploads)
	delete(p.image_uploads)
	delete(p.atlas_upload_data)
	delete(p.atlas_raster_buf)
	delete(p.images)
	delete(p.layer_cache)
	delete(p.layer_plans)
	delete(p.custom_shaders)
	delete(p.dmabuf_mods)
	delete(p.dmg_curr)
	delete(p.dmg_prev)
	delete(p.damage_rects)
	delete(p.blit_scratch)
	for &slot in p.slots {delete(slot.stale_rects)}
	p^ = {}
}

@(private)
vk_ensure_frame_desc_and_ubo :: proc(dev: ^VK_Device, res: ^VK_Frame_Resources, needed_chunks: u32) -> bool {
	if res.desc_pool == 0 || needed_chunks > res.desc_pool_chunks {
		cap := max(u32(64), res.desc_pool_chunks * 2)
		for cap < needed_chunks {cap *= 2}
		pool_sizes := [5]vk.DescriptorPoolSize{
			{type = .STORAGE_BUFFER, descriptorCount = cap * 16},
			{type = .UNIFORM_BUFFER, descriptorCount = cap * 2},
			{type = .UNIFORM_BUFFER_DYNAMIC, descriptorCount = cap * 4},
			{type = .STORAGE_IMAGE, descriptorCount = cap * 4},
			{type = .COMBINED_IMAGE_SAMPLER, descriptorCount = cap * 16},
		}
		dp_ci := vk.DescriptorPoolCreateInfo{
			sType         = .DESCRIPTOR_POOL_CREATE_INFO,
			maxSets       = cap * 12,
			poolSizeCount = u32(len(pool_sizes)),
			pPoolSizes    = raw_data(pool_sizes[:]),
		}
		new_pool: vk.DescriptorPool
		if vk.CreateDescriptorPool(dev.device, &dp_ci, nil, &new_pool) != .SUCCESS {return false}
		if res.desc_pool != 0 {vk.DestroyDescriptorPool(dev.device, res.desc_pool, nil)}
		res.desc_pool = new_pool
		res.desc_pool_chunks = cap
	}
	needed_ubos := max(needed_chunks * 3, u32(256))
	if res.params_buf.handle == 0 || needed_ubos > res.params_ubo_cap {
		ucap := max(u32(256), res.params_ubo_cap * 2)
		for ucap < needed_ubos {ucap *= 2}
		new_buf, ok := vk_create_buffer(dev, vk.DeviceSize(ucap) * 256, {.UNIFORM_BUFFER}, {.HOST_VISIBLE, .HOST_COHERENT}, true)
		if !ok {return false}
		vk_destroy_buffer(dev, &res.params_buf)
		res.params_buf = new_buf
		res.params_ubo_cap = ucap
		res.persistent_ready = false
	}
	return true
}

@(private)
vk_retire_shared :: proc(p: ^VK_Painter, resource: ^$T) -> bool {
	if resource.handle == 0 {return true}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if p.dmabuf_submitted > p.dmabuf_completed {
			if _, err := append(&p.dmabuf_retired, VK_Retired_Resource{resource^, p.dmabuf_submitted}); err != nil {return false}
			resource^ = {}
			return true
		}
	} else when ODIN_PLATFORM_SUBTARGET == .Android {
		if p.shared != nil && p.shared.dev.device != nil {
			_ = vk.DeviceWaitIdle(p.shared.dev.device)
		}
	}
	when T == VK_Buffer {vk_destroy_buffer(&p.shared.dev, resource)}
	else when T == VK_Image {vk_destroy_image(&p.shared.dev, resource)}
	return true
}

@(private)
vk_ensure_buf :: proc(
	dev: ^VK_Device,
	buf: ^VK_Buffer,
	needed: vk.DeviceSize,
	usage: vk.BufferUsageFlags,
	mem_props: vk.MemoryPropertyFlags,
	host_map := false,
	owner: ^VK_Painter = nil,
) -> (resized: bool, ok: bool) {
	req := max(needed, vk.DeviceSize(256))
	if buf.handle != 0 && buf.size >= req {return false, true}
	new_size := max(req, buf.size * 2)
	b, bok := vk_create_buffer(dev, new_size, usage, mem_props, host_map)
	if !bok {return false, false}
	if owner == nil {
		vk_destroy_buffer(dev, buf)
	} else if !vk_retire_shared(owner, buf) {
		vk_destroy_buffer(dev, &b)
		return false, false
	}
	buf^ = b
	return true, true
}

@(private)
vk_ensure_compute_resources :: proc(p: ^VK_Painter, w, h, max_cmds: u32) -> bool {
	// Ensure persistent output_image with 256px headroom
	if p.output_image.handle == 0 || w > p.output_image.width || h > p.output_image.height {
		ow := vk_align_headroom(w)
		oh := vk_align_headroom(h)
		if !vk_retire_shared(p, &p.output_image) {return false}
		img, ok := vk_create_image(&p.shared.dev, ow, oh, .R8G8B8A8_UNORM, {.STORAGE, .SAMPLED, .TRANSFER_SRC, .TRANSFER_DST})
		if !ok {return false}
		p.output_image = img
		p.cache_valid = false
	}

	fine_x, fine_y, coarse_x, coarse_y := gpu_tile_counts(w, h)
	if p.fine_x != fine_x || p.fine_y != fine_y {
		p.fine_x, p.fine_y = fine_x, fine_y
		p.cache_valid = false
	}
	fine_tiles := vk.DeviceSize(fine_x) * vk.DeviceSize(fine_y)
	coarse_tiles := vk.DeviceSize(coarse_x) * vk.DeviceSize(coarse_y)
	words_per_coarse := vk.DeviceSize(max((max_cmds + 31) / 32, 1))

	ssbo := vk.BufferUsageFlags{.STORAGE_BUFFER}
	dev_local := vk.MemoryPropertyFlags{.DEVICE_LOCAL}
	if _, ok := vk_ensure_buf(&p.shared.dev, &p.coarse_buf, coarse_tiles * words_per_coarse * 4, ssbo, dev_local, owner = p); !ok {return false}
	if _, ok := vk_ensure_buf(&p.shared.dev, &p.tile_list_buf, fine_tiles * vk.DeviceSize(TILE_CMD_CAP) * 4, ssbo, dev_local, owner = p); !ok {return false}
	if _, ok := vk_ensure_buf(&p.shared.dev, &p.tile_meta_buf, fine_tiles * 8, ssbo, dev_local, owner = p); !ok {return false}
	if _, ok := vk_ensure_buf(&p.shared.dev, &p.dirty_tile_buf, fine_tiles * 4, ssbo, dev_local, owner = p); !ok {return false}
	if _, ok := vk_ensure_buf(&p.shared.dev, &p.tile_frame_buf, fine_tiles * 4, ssbo, dev_local, owner = p); !ok {return false}
	if h_res, ok := vk_ensure_buf(&p.shared.dev, &p.tile_hash_buf, fine_tiles * 8, ssbo, dev_local, owner = p); !ok {
		return false
	} else if h_res {
		p.cache_valid = false
	}
	return true
}

// -----------------------------------------------------------------------------
// Glyph Atlas & Image Cache (called from vk_collect.odin)
// -----------------------------------------------------------------------------

@(private)
vk_atlas_add_glyph :: proc(p: ^VK_Painter, rasterizer: Glyph_Rasterizer, key: Glyph_Key) -> (VK_Atlas_Glyph, bool) {
	if rasterizer.rasterize == nil {return {}, false}
	clear(&p.atlas_raster_buf)
	bm, ok := rasterizer.rasterize(rasterizer.data, key, &p.atlas_raster_buf)
	if !ok || bm.width <= 0 || bm.height <= 0 {return {}, false}
	bw, bh := u32(bm.width), u32(bm.height)
	pad := u32(1)
	if bw + pad * 2 > VK_ATLAS_PAGE_PX || bh + pad * 2 > VK_ATLAS_PAGE_PX {return {}, false}

	// Find a page of matching color mode with space
	page_idx := -1
	px, py: u32
	for &pg, idx in p.atlas_pages {
		if pg.color != bm.color {continue}
		if pg.cursor_x + bw + pad > VK_ATLAS_PAGE_PX {
			pg.cursor_x = pad
			pg.cursor_y += pg.row_h + pad
			pg.row_h = 0
		}
		if pg.cursor_y + bh + pad <= VK_ATLAS_PAGE_PX {
			page_idx = idx
			px, py = pg.cursor_x, pg.cursor_y
			pg.cursor_x += bw + pad
			pg.row_h = max(pg.row_h, bh)
			break
		}
	}
	if page_idx < 0 {
		fmt: vk.Format = bm.color ? .R8G8B8A8_UNORM : .R8_UNORM
		img, iok := vk_create_image(&p.shared.dev, VK_ATLAS_PAGE_PX, VK_ATLAS_PAGE_PX, fmt, {.SAMPLED, .TRANSFER_DST})
		if !iok {return {}, false}
		pg := VK_Atlas_Page{
			image    = img,
			color    = bm.color,
			cursor_x = pad + bw + pad,
			cursor_y = pad,
			row_h    = bh,
			revision = 1,
		}
		page_idx = len(p.atlas_pages)
		px, py = pad, pad
		append(&p.atlas_pages, pg)
	}

	off := len(p.atlas_upload_data)
	if bm.color {
		for len(p.atlas_upload_data) % 4 != 0 {append(&p.atlas_upload_data, 0)}
		off = len(p.atlas_upload_data)
	}
	append(&p.atlas_upload_data, ..bm.pixels)
	append(&p.atlas_uploads, VK_Atlas_Upload{
		page_index = page_idx,
		x          = px,
		y          = py,
		w          = bw,
		h          = bh,
		data_off   = off,
		data_len   = len(bm.pixels),
	})
	g := VK_Atlas_Glyph{
		page_index = page_idx,
		x          = u16(px),
		y          = u16(py),
		width      = u16(bw),
		height     = u16(bh),
	}
	p.atlas_glyphs[key] = g
	return g, true
}

@(private)
vk_append_text :: proc(
	p: ^VK_Painter,
	command: ^Render_Command,
	data: Paint_Text,
	clip: Clip_Rect,
	scale: f32,
	rasterizer: Glyph_Rasterizer,
) -> bool {
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	for placed in data.glyphs {
		bounds := placed.bounds
		bounds.x += command.bounds.x
		bounds.y += command.bounds.y
		if !is_finite_bounds(bounds) {continue}
		pixel_bounds := device_pixel_rect(bounds, scale)
		if gpu_rect_culled(pixel_bounds, clip) {continue}
		glyph, found := p.atlas_glyphs[placed.key]
		if !found {
			glyph, found = vk_atlas_add_glyph(p, rasterizer, placed.key)
			if !found {continue}
		}
		page := &p.atlas_pages[glyph.page_index]
		source := placed.source
		if placed.key.style != {} && !page.color {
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
		slot, bound := gpu_chunk_sampler_slot(p, page.image.view, p.shared.sampler)
		if !bound {return false}
		width, height := f32(VK_ATLAS_PAGE_PX), f32(VK_ATLAS_PAGE_PX)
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
		dep := gpu_command_dep_hash(p, command.clip_index, command.overlay_index, grad, 0, 0, page.revision)
		if !gpu_append_command(p, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(kind, flags, slot, 0), meta_y, grad, dep},
			p0   = c_uv,
			p1   = color.solid,
		}) {return false}
	}
	return true
}

@(private)
VK_Image_Upload :: struct {
	handle:   Image_Handle,
	w, h:     u32,
	data_off: int,
}

@(private)
vk_queue_image_upload :: proc(p: ^VK_Painter, handle: Image_Handle, pix: Image_Pixels) -> bool {
	// Align to 4 bytes for RGBA8 BufferImageCopy.bufferOffset
	for len(p.atlas_upload_data) % 4 != 0 {
		append(&p.atlas_upload_data, 0)
	}
	data_off := len(p.atlas_upload_data)
	row_bytes := pix.width * 4
	total := row_bytes * pix.height
	if resize(&p.atlas_upload_data, data_off + total) != nil {return false}
	for y in 0 ..< pix.height {
		src := pix.pixels[y * pix.row_pitch_bytes:]
		dst := p.atlas_upload_data[data_off + y * row_bytes:]
		if pix.premultiplied {
			mem.copy(&dst[0], &src[0], row_bytes)
		} else {
			// Premultiply sRGB straight RGBA8 -> sRGB premultiplied RGBA8 (matches Qt/CPU sRGB blending!).
			for x in 0 ..< pix.width {
				off := x * 4
				a := u32(src[off + 3])
				dst[off + 0] = u8((u32(src[off + 0]) * a + 127) / 255)
				dst[off + 1] = u8((u32(src[off + 1]) * a + 127) / 255)
				dst[off + 2] = u8((u32(src[off + 2]) * a + 127) / 255)
				dst[off + 3] = src[off + 3]
			}
		}
	}
	append(&p.image_uploads, VK_Image_Upload{
		handle   = handle,
		w        = u32(pix.width),
		h        = u32(pix.height),
		data_off = data_off,
	})
	return true
}

@(private)
vk_append_image :: proc(
	p: ^VK_Painter,
	command: ^Render_Command,
	data: Paint_Image,
	clip: Clip_Rect,
	scale: f32,
	images: Image_Resolver,
) -> bool {
	if images.resolve == nil || data.handle == INVALID_IMAGE_HANDLE {return true}
	if !is_finite_bounds(command.bounds) {return true}
	pixel_bounds := device_pixel_rect(command.bounds, scale)
	if gpu_rect_culled(pixel_bounds, clip) {return true}
	pix, ok := images.resolve(images.data, data.handle)
	if !ok || pix.width <= 0 || pix.height <= 0 {return true}

	view: vk.ImageView
	img_rev: u32
	if pix.vk_image_view != 0 {
		// Zero-copy external Vulkan image view owned by the application.
		view = vk.ImageView(pix.vk_image_view)
		img_rev = pix.revision != 0 ? pix.revision : data.revision
	} else {
		if pix.pixels == nil {return true}
		entry, exists := &p.images[data.handle]
		if !exists || entry.width != pix.width || entry.height != pix.height {
			if exists && !vk_retire_shared(p, &entry.image) {return false}
			img, iok := vk_create_image(&p.shared.dev, u32(pix.width), u32(pix.height), .R8G8B8A8_UNORM, {.SAMPLED, .TRANSFER_DST})
			if !iok {return false}
			if !vk_queue_image_upload(p, data.handle, pix) {
				vk_destroy_image(&p.shared.dev, &img)
				return false
			}
			p.image_revision += 1
			p.images[data.handle] = {
				image        = img,
				src_ptr      = rawptr(pix.pixels),
				src_revision = pix.revision,
				width        = pix.width,
				height       = pix.height,
				revision     = p.image_revision,
			}
			entry = &p.images[data.handle]
		} else if entry.src_ptr != rawptr(pix.pixels) || entry.src_revision != pix.revision {
			// In-place streaming texture update: reuse existing VK_Image with zero reallocation.
			if !vk_queue_image_upload(p, data.handle, pix) {return false}
			p.image_revision += 1
			entry.src_ptr = rawptr(pix.pixels)
			entry.src_revision = pix.revision
			entry.revision = p.image_revision
		}
		view = entry.image.view
		img_rev = entry.revision
	}

	bbox, visible := clip_pixel_bbox(pixel_bounds, clip)
	if !visible {return true}
	slot, bound := gpu_chunk_sampler_slot(p, view, p.shared.sampler)
	if !bound {return false}
	radii := quad_radii(command.radii, scale)
	flags: u32 = 0
	aux_off: u32 = 0
	if has_rounded_corners(radii) {
		aux_ok: bool
		aux_off, aux_ok = gpu_push_aux(p, radii)
		if !aux_ok {return false}
		flags |= CMD_FLAG_HAS_AUX
	}
	uv := data.uv
	if uv == {} {uv = {0, 0, 1, 1}}
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	dep := gpu_command_dep_hash(p, command.clip_index, command.overlay_index, 0, aux_off, flags != 0 ? 1 : 0, img_rev)
	return gpu_append_command(p, GPU_Command{
		bbox = bbox,
		meta = {gpu_cmd_meta(CMD_IMAGE, flags, slot, 0), meta_y, aux_off, dep},
		p0   = {pixel_bounds.x, pixel_bounds.y, pixel_bounds.w, pixel_bounds.h},
		p1   = uv,
	})
}

@(private)
vk_ensure_layer_image :: proc(p: ^VK_Painter, key: u64, w_px, h_px: u32) -> (vk.ImageView, bool) {
	if entry, ok := &p.layer_cache[key]; ok {
		if entry.width == w_px && entry.height == h_px && entry.image.view != 0 {
			entry.revision += 1
			entry.last_used_seq = p.frame_seq
			return entry.image.view, true
		}
		if !vk_retire_shared(p, &entry.image) {return 0, false}
	}
	// Evict stale offscreen layer images if dynamic keys grow layer_cache beyond cap.
	VK_LAYER_CACHE_MAX :: 64
	if len(p.layer_cache) >= VK_LAYER_CACHE_MAX {
		stale := make([dynamic]u64, 0, 16, context.temp_allocator)
		for k, &le in p.layer_cache {
			if p.frame_seq > le.last_used_seq + 120 {
				_ = vk_retire_shared(p, &le.image)
				append(&stale, k)
			}
		}
		for k in stale {delete_key(&p.layer_cache, k)}
	}
	img, ok := vk_create_image(&p.shared.dev, w_px, h_px, .R8G8B8A8_UNORM, {.STORAGE, .SAMPLED})
	if !ok {return 0, false}
	prev_rev := u32(0)
	if old, ok2 := p.layer_cache[key]; ok2 {prev_rev = old.revision}
	p.layer_cache[key] = {image = img, width = w_px, height = h_px, revision = prev_rev + 1, last_used_seq = p.frame_seq}
	return img.view, true
}

@(private)
vk_append_path :: proc(
	p: ^VK_Painter,
	frame: ^Paint_Frame,
	command: ^Render_Command,
	data: Paint_Path,
	clip: Clip_Rect,
	scale: f32,
) -> bool {
	start := int(data.start)
	end := min(len(frame.path_verbs), start + int(data.count))
	if start >= end {return true}
	if !paint_color_visible(data.color) {return true}

	// Content-hash the path relative to command.bounds origin so scrolling never reallocates GPU textures.
	bx, by := command.bounds.x, command.bounds.y
	h := u64(0x9e3779b97f4a7c15)
	h = hash_u64(h, u64(transmute(u32)scale))
	h = hash_val(h, data.fill_rule)
	h = hash_val(h, data.is_stroke)
	h = hash_val(h, data.stroke)
	h = hash_val(h, data.color)
	for v in frame.path_verbs[start:end] {
		rv := v
		if rv.kind != .Close {
			rv.p0 -= {bx, by}
			if rv.kind == .Cubic_To {
				rv.p1 -= {bx, by}
				rv.p2 -= {bx, by}
			}
		}
		h = hash_val(h, rv)
	}
	handle := Image_Handle(0x8000_0000 | (u32(h ~ (h >> 32)) & 0x7FFF_FFFF))

	rgba, dst_rect, ok := rasterize_path_rgba8(frame, command^, data, f64(scale), context.temp_allocator)
	if !ok {return true}
	if gpu_rect_culled(dst_rect, clip) {return true}
	bbox, visible := clip_pixel_bbox(dst_rect, clip)
	if !visible {return true}

	entry, cached := &p.images[handle]
	w_u := u32(dst_rect.w)
	h_u := u32(dst_rect.h)
	if !cached || entry.image.width != w_u || entry.image.height != h_u {
		if cached && entry.image.handle != 0 {
			if !vk_retire_shared(p, &entry.image) {return false}
		}
		img, img_ok := vk_create_image(&p.shared.dev, w_u, h_u, .R8G8B8A8_UNORM, {.TRANSFER_DST, .SAMPLED})
		if !img_ok {return false}
		p.image_revision += 1
		p.images[handle] = VK_Image_Entry{
			image    = img,
			revision = p.image_revision,
		}
		entry = &p.images[handle]
		if !vk_queue_image_upload(p, handle, Image_Pixels{
			pixels          = raw_data(rgba),
			width           = int(w_u),
			height          = int(h_u),
			row_pitch_bytes = int(w_u) * 4,
			premultiplied   = true,
		}) {return false}
	}

	slot, bound := gpu_chunk_sampler_slot(p, entry.image.view, p.shared.sampler)
	if !bound {return false}
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	dep := gpu_command_dep_hash(p, command.clip_index, command.overlay_index, 0, 0, 0, entry.revision)
	return gpu_append_command(p, GPU_Command{
		bbox = bbox,
		meta = {gpu_cmd_meta(CMD_IMAGE, 0, slot, 0), meta_y, 0, dep},
		p0   = {dst_rect.x, dst_rect.y, dst_rect.w, dst_rect.h},
		p1   = {0, 0, 1, 1},
	})
}

@(private)
vk_append_layer :: proc(
	p: ^VK_Painter,
	command: ^Render_Command,
	data: Paint_Layer_Draw,
	clip: Clip_Rect,
	scale: f32,
) -> bool {
	if !is_finite_bounds(command.bounds) || data.opacity <= 0 {return true}
	entry, ok := &p.layer_cache[data.key]
	if !ok || entry.image.view == 0 {return true}

	xf := data.transform
	needs_mat := transform_needs_matrix(xf)
	has_cf := color_filter_is_active(data.color_filter)
	has_mask := data.mask_gradient != 0
	tx := xf.translate.x * scale
	ty := xf.translate.y * scale

	pixel_bounds := device_pixel_rect(command.bounds, scale)
	radii := quad_radii(command.radii, scale)
	alpha := clamp(data.opacity, 0, 1)

	// Non-normal blend modes run in an isolated chunk so paint_tiles.comp reads the finished backdrop.
	split_blend := data.blend_mode != .Normal
	if split_blend {
		if len(p.chunks) > 0 && p.chunks[len(p.chunks) - 1].cmd_count > 0 {
			if !gpu_begin_chunk(p) {return false}
		} else if len(p.chunks) == 0 {
			if !gpu_begin_chunk(p) {return false}
		}
		p.chunks[len(p.chunks) - 1].blend_mode = data.blend_mode
	}

	flags: u32 = 0
	aux_off: u32 = 0
	aux_cnt: u32 = 0
	bbox: [4]f32
	visible: bool
	need_aux := needs_mat || has_cf || has_mask || has_rounded_corners(radii) || alpha < 1.0

	if needs_mat {
		h := transform_compute_homography(xf, f64(scale))
		if !h.valid {return true}
		orig := transform_resolved_origin(xf)
		psx := pixel_bounds.x + pixel_bounds.w * orig.x
		psy := pixel_bounds.y + pixel_bounds.h * orig.y
		pdx := psx + tx
		pdy := psy + ty

		min_x, min_y, max_x, max_y, proj_ok := transform_project_aabb(
			h,
			f64(pixel_bounds.x), f64(pixel_bounds.y), f64(pixel_bounds.w), f64(pixel_bounds.h),
			f64(psx), f64(psy), f64(pdx), f64(pdy),
		)
		if !proj_ok {return true}
		aa_pad: f32 = 1.5
		padded := VK_FRect{
			f32(min_x) - aa_pad,
			f32(min_y) - aa_pad,
			f32(max_x - min_x) + 2 * aa_pad,
			f32(max_y - min_y) + 2 * aa_pad,
		}
		bbox, visible = clip_pixel_bbox(padded, clip)
		if !visible {return true}

		aux_ok: bool
		aux_off, aux_ok = gpu_push_aux(p,
			radii,
			{alpha, transmute(f32)data.mask_gradient, f32(h.inv20), f32(h.inv21)},
			{pdx, pdy, f32(h.inv00), f32(h.inv01)},
			{f32(h.inv10), f32(h.inv11), psx, psy},
		)
		if !aux_ok {return false}
		flags |= CMD_FLAG_HAS_AUX | CMD_FLAG_TRANSFORMED
		aux_cnt = 4
	} else {
		pixel_bounds.x += tx
		pixel_bounds.y += ty
		if gpu_rect_culled(pixel_bounds, clip) {return true}
		aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
		padded := VK_FRect{pixel_bounds.x - aa_pad, pixel_bounds.y - aa_pad, pixel_bounds.w + 2 * aa_pad, pixel_bounds.h + 2 * aa_pad}
		bbox, visible = clip_pixel_bbox(padded, clip)
		if !visible {return true}
		if need_aux {
			aux_ok: bool
			aux_off, aux_ok = gpu_push_aux(p, radii, {alpha, transmute(f32)data.mask_gradient, 0, 0})
			if !aux_ok {return false}
			flags |= CMD_FLAG_HAS_AUX
			aux_cnt = 2
		}
	}

	if has_mask {
		flags |= CMD_FLAG_MASK_GRADIENT
	}
	if has_cf {
		cm := color_filter_matrix(data.color_filter)
		if _, cf_ok := gpu_push_aux(p, cm[0], cm[1], cm[2]); !cf_ok {return false}
		flags |= CMD_FLAG_COLOR_FILTER
		aux_cnt += 3
	}

	slot, bound := gpu_chunk_sampler_slot(p, entry.image.view, p.shared.sampler)
	if !bound {return false}
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)
	dep := gpu_command_dep_hash(p, command.clip_index, command.overlay_index, data.mask_gradient, aux_off, aux_cnt, entry.revision)
	if !gpu_append_command(p, GPU_Command{
		bbox = bbox,
		meta = {gpu_cmd_meta(CMD_LAYER, flags, slot, 0), meta_y, aux_off, dep},
		p0   = {pixel_bounds.x, pixel_bounds.y, pixel_bounds.w, pixel_bounds.h},
		p1   = {0, 0, 1, 1},
	}) {return false}

	if split_blend {
		if !gpu_begin_chunk(p) {return false}
	}
	return true
}

// -----------------------------------------------------------------------------
// Core Compute Execution (records into `cmd`, leaves output_image in GENERAL)
// -----------------------------------------------------------------------------

VK_DAMAGE_TILE :: 32

// Hash collected main-scene GPU_Commands into 64x64 tiles to detect unchanged frames
// and produce exact partial damage_buffer rects for KWin + per-slot vkCmdBlitImage.
@(private)
vk_compute_dirty_rects :: proc(
	p: ^VK_Painter,
	frame: ^Paint_Frame,
	w, h: u32,
) -> (has_damage: bool, full_damage: bool) {
	clear(&p.damage_rects)
	cols := int((w + VK_DAMAGE_TILE - 1) / VK_DAMAGE_TILE)
	rows := int((h + VK_DAMAGE_TILE - 1) / VK_DAMAGE_TILE)
	total := cols * rows
	if total <= 0 {return false, false}
	if resize(&p.dmg_curr, total) != nil {
		append(&p.damage_rects, plat.Damage_Rect{0, 0, int(w), int(h)})
		return true, true
	}

	scale := frame.pixel_density > 0 ? frame.pixel_density : f32(1.0)
	ox := math.round(frame.origin.x * scale)
	oy := math.round(frame.origin.y * scale)
	seed := hash_mix_u32(0x811c9dc5, w)
	seed = hash_mix_u32(seed, h)
	clr := transmute([4]u32)frame.clear_color
	seed = hash_words(seed, clr[:])
	seed = hash_mix_u32(seed, transmute(u32)ox)
	seed = hash_mix_u32(seed, transmute(u32)oy)
	for i in 0 ..< total {p.dmg_curr[i] = seed}

	main_cmd_start := len(p.commands)
	if p.main_chunk_start < len(p.chunks) {
		main_cmd_start = int(p.chunks[p.main_chunk_start].cmd_start)
	}
	for i in main_cmd_start ..< len(p.commands) {
		cmd := &p.commands[i]
		x0 := int(math.floor(cmd.bbox[0] - ox))
		y0 := int(math.floor(cmd.bbox[1] - oy))
		x1 := int(math.ceil(cmd.bbox[2] - ox))
		y1 := int(math.ceil(cmd.bbox[3] - oy))
		if x1 <= 0 || y1 <= 0 || x0 >= int(w) || y0 >= int(h) {continue}
		tx0 := clamp(x0 / VK_DAMAGE_TILE, 0, cols - 1)
		ty0 := clamp(y0 / VK_DAMAGE_TILE, 0, rows - 1)
		tx1 := clamp((x1 - 1) / VK_DAMAGE_TILE, 0, cols - 1)
		ty1 := clamp((y1 - 1) / VK_DAMAGE_TILE, 0, rows - 1)
		ch := hash_words(0x9e3779b9, slice.reinterpret([]u32, mem.ptr_to_bytes(cmd)))
		for ty in ty0 ..= ty1 {
			row_off := ty * cols
			for tx in tx0 ..= tx1 {
				p.dmg_curr[row_off + tx] = hash_mix_u32(p.dmg_curr[row_off + tx], ch)
			}
		}
	}

	if !p.damage_valid || w != p.damage_w || h != p.damage_h || len(p.layer_plans) > 0 || len(p.dmg_prev) != total {
		append(&p.damage_rects, plat.Damage_Rect{0, 0, int(w), int(h)})
		return true, true
	}

	for ty in 0 ..< rows {
		row_off := ty * cols
		tx := 0
		for tx < cols {
			if p.dmg_curr[row_off + tx] == p.dmg_prev[row_off + tx] {
				tx += 1
				continue
			}
			run_start := tx
			for tx < cols && p.dmg_curr[row_off + tx] != p.dmg_prev[row_off + tx] {
				tx += 1
			}
			rect := plat.Damage_Rect{
				left   = run_start * VK_DAMAGE_TILE,
				top    = ty * VK_DAMAGE_TILE,
				right  = min(tx * VK_DAMAGE_TILE, int(w)),
				bottom = min((ty + 1) * VK_DAMAGE_TILE, int(h)),
			}
			// Merge vertically with any rect from the previous row that shares [left, right].
			merged := false
			for &prev in p.damage_rects {
				if prev.left == rect.left && prev.right == rect.right && prev.bottom == rect.top {
					prev.bottom = rect.bottom
					merged = true
					break
				}
			}
			if !merged {
				append(&p.damage_rects, rect)
			}
		}
	}
	return len(p.damage_rects) > 0, false
}

@(private)
vk_commit_damage_state :: proc(p: ^VK_Painter, w, h: u32) {
	if resize(&p.dmg_prev, len(p.dmg_curr)) == nil {
		copy(p.dmg_prev[:], p.dmg_curr[:])
		p.damage_w = w
		p.damage_h = h
		p.damage_valid = true
	}
}

@(private)
vk_collect_frame :: proc(
	p: ^VK_Painter,
	frame: ^Paint_Frame,
	w, h: u32,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
) -> bool {
	t_col := time.tick_now()
	p.active_w, p.active_h = w, h
	scale := frame.pixel_density > 0 ? frame.pixel_density : f32(1.0)
	if !gpu_collect_commands(p, frame, Clip_Rect{0, 0, f32(w), f32(h)}, scale, glyphs, images) {return false}
	if !pack_aux_tables(p, frame.overlay_nodes[:]) {return false}
	p.last_collect_us = f64(time.tick_since(t_col)) / 1000.0
	return true
}

@(private)
vk_record_collected_frame :: proc(
	p: ^VK_Painter,
	res: ^VK_Frame_Resources,
	cmd: vk.CommandBuffer,
	frame: ^Paint_Frame,
	w, h: u32,
) -> bool {
	scale := frame.pixel_density > 0 ? frame.pixel_density : f32(1.0)

	max_cmds := max(u32(len(p.commands)), u32(1))
	max_w, max_h := w, h
	for plan in p.layer_plans {
		max_w = max(max_w, plan.size_px.x)
		max_h = max(max_h, plan.size_px.y)
	}
	if !vk_ensure_compute_resources(p, max_w, max_h, max_cmds) {return false}

	// Per-slot host-visible SSBOs for commands + aux (isolated per in-flight slot -> zero flicker!)
	cmd_bytes := max(vk.DeviceSize(len(p.commands)) * size_of(GPU_Command), vk.DeviceSize(size_of(GPU_Command)))
	aux_bytes := max(vk.DeviceSize(len(p.aux_upload)) * size_of([4]f32), vk.DeviceSize(size_of([4]f32)))
	host_ssbo := vk.MemoryPropertyFlags{.HOST_VISIBLE, .HOST_COHERENT}
	if _, ok := vk_ensure_buf(&p.shared.dev, &res.cmd_buf, cmd_bytes, {.STORAGE_BUFFER}, host_ssbo, true); !ok {return false}
	if _, ok := vk_ensure_buf(&p.shared.dev, &res.aux_buf, aux_bytes, {.STORAGE_BUFFER}, host_ssbo, true); !ok {return false}
	if len(p.commands) > 0 {
		mem.copy(res.cmd_buf.mapped, raw_data(p.commands), len(p.commands) * size_of(GPU_Command))
	}
	if len(p.aux_upload) > 0 {
		mem.copy(res.aux_buf.mapped, raw_data(p.aux_upload), len(p.aux_upload) * size_of([4]f32))
	}


	// Flush pending glyph atlas & decoded image uploads in one batch (zero GPU stalls!)
	if (len(p.atlas_uploads) > 0 || len(p.image_uploads) > 0) && len(p.atlas_upload_data) > 0 {
		if _, ok := vk_ensure_buf(&p.shared.dev, &res.staging_buf, vk.DeviceSize(len(p.atlas_upload_data)), {.TRANSFER_SRC}, host_ssbo, true); !ok {
			return false
		}
		mem.copy(res.staging_buf.mapped, raw_data(p.atlas_upload_data), len(p.atlas_upload_data))
		for up in p.atlas_uploads {
			pg := &p.atlas_pages[up.page_index]
			was_undef := pg.image.layout == .UNDEFINED
			if pg.image.layout != .TRANSFER_DST_OPTIMAL {
				vk_cmd_transition_image(cmd, pg.image.handle, pg.image.layout, .TRANSFER_DST_OPTIMAL, {}, {.TRANSFER_WRITE}, {.TOP_OF_PIPE}, {.TRANSFER})
				pg.image.layout = .TRANSFER_DST_OPTIMAL
			}
			if was_undef {
				clr := vk.ClearColorValue{float32 = {0, 0, 0, 0}}
				rng := vk.ImageSubresourceRange{aspectMask = {.COLOR}, levelCount = 1, layerCount = 1}
				vk.CmdClearColorImage(cmd, pg.image.handle, .TRANSFER_DST_OPTIMAL, &clr, 1, &rng)
				vk_cmd_transition_image(cmd, pg.image.handle, .TRANSFER_DST_OPTIMAL, .TRANSFER_DST_OPTIMAL, {.TRANSFER_WRITE}, {.TRANSFER_WRITE}, {.TRANSFER}, {.TRANSFER})
			}
			reg := vk.BufferImageCopy{
				bufferOffset     = vk.DeviceSize(up.data_off),
				imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				imageOffset      = {i32(up.x), i32(up.y), 0},
				imageExtent      = {up.w, up.h, 1},
			}
			vk.CmdCopyBufferToImage(cmd, res.staging_buf.handle, pg.image.handle, .TRANSFER_DST_OPTIMAL, 1, &reg)
		}
		for &pg in p.atlas_pages {
			if pg.image.layout == .TRANSFER_DST_OPTIMAL {
				vk_cmd_transition_image(cmd, pg.image.handle, .TRANSFER_DST_OPTIMAL, .SHADER_READ_ONLY_OPTIMAL, {.TRANSFER_WRITE}, {.SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})
				pg.image.layout = .SHADER_READ_ONLY_OPTIMAL
			}
		}
		for iup in p.image_uploads {
			if entry, found := &p.images[iup.handle]; found {
				src_access := entry.image.layout == .SHADER_READ_ONLY_OPTIMAL ? vk.AccessFlags{.SHADER_READ} : vk.AccessFlags{}
				src_stage := entry.image.layout == .SHADER_READ_ONLY_OPTIMAL ? vk.PipelineStageFlags{.COMPUTE_SHADER} : vk.PipelineStageFlags{.TOP_OF_PIPE}
				vk_cmd_transition_image(cmd, entry.image.handle, entry.image.layout, .TRANSFER_DST_OPTIMAL, src_access, {.TRANSFER_WRITE}, src_stage, {.TRANSFER})
				reg := vk.BufferImageCopy{
					bufferOffset     = vk.DeviceSize(iup.data_off),
					imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
					imageExtent      = {iup.w, iup.h, 1},
				}
				vk.CmdCopyBufferToImage(cmd, res.staging_buf.handle, entry.image.handle, .TRANSFER_DST_OPTIMAL, 1, &reg)
				vk_cmd_transition_image(cmd, entry.image.handle, .TRANSFER_DST_OPTIMAL, .SHADER_READ_ONLY_OPTIMAL, {.TRANSFER_WRITE}, {.SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})
				entry.image.layout = .SHADER_READ_ONLY_OPTIMAL
			}
		}
		clear(&p.atlas_uploads)
		clear(&p.image_uploads)
		clear(&p.atlas_upload_data)
	}

	// Transition output_image -> GENERAL for storage writes
	if p.output_image.layout != .GENERAL {
		vk_cmd_transition_image(cmd, p.output_image.handle, p.output_image.layout, .GENERAL, {}, {.SHADER_WRITE, .SHADER_READ}, {.TOP_OF_PIPE}, {.COMPUTE_SHADER})
		p.output_image.layout = .GENERAL
	}

	has_extra_passes := len(p.layer_plans) > 0 || len(p.chunks) - p.main_chunk_start > 1
	if !has_extra_passes && p.main_chunk_start < len(p.chunks) &&
	   (p.chunks[p.main_chunk_start].backdrop_blur.active || p.chunks[p.main_chunk_start].runtime_shader.active) {
		has_extra_passes = true
	}
	if has_extra_passes {
		needed_chunks := u32(len(p.chunks)) + 4
		if !vk_ensure_frame_desc_and_ubo(&p.shared.dev, res, needed_chunks) {return false}
		_ = vk.ResetDescriptorPool(p.shared.dev.device, res.desc_pool, {})
	}
	p.frame_seq += 1

	mem_barrier :: proc(cmd: vk.CommandBuffer, src_acc, dst_acc: vk.AccessFlags, src_st, dst_st: vk.PipelineStageFlags) {
		mb := vk.MemoryBarrier{sType = .MEMORY_BARRIER, srcAccessMask = src_acc, dstAccessMask = dst_acc}
		vk.CmdPipelineBarrier(cmd, src_st, dst_st, {}, 1, &mb, 0, nil, 0, nil)
	}

	alloc_set :: proc(dev: ^VK_Device, pool: vk.DescriptorPool, layout: vk.DescriptorSetLayout) -> (vk.DescriptorSet, bool) {
		l := layout
		ai := vk.DescriptorSetAllocateInfo{
			sType              = .DESCRIPTOR_SET_ALLOCATE_INFO,
			descriptorPool     = pool,
			descriptorSetCount = 1,
			pSetLayouts        = &l,
		}
		ds: vk.DescriptorSet
		if vk.AllocateDescriptorSets(dev.device, &ai, &ds) != .SUCCESS {return 0, false}
		return ds, true
	}

	dispatch_pass :: proc(
		p: ^VK_Painter,
		res: ^VK_Frame_Resources,
		cmd: vk.CommandBuffer,
		target_view: vk.ImageView,
		pw, ph: u32,
		clear_color: RGBA,
		origin_px: [2]f32,
		chunks: []GPU_Painter_Chunk,
		allow_cache: bool,
		ubo_slot: ^int,
		shaders: Shader_Resolver,
		skip_rect: [4]u32 = {},
	) -> bool {
		fine_x, fine_y, coarse_x, coarse_y := gpu_tile_counts(pw, ph)
		multi_chunk := len(chunks) > 1
		force_uncached := !allow_cache || p.debug.force_uncached || multi_chunk
		cache_ok := allow_cache && p.cache_valid && !multi_chunk

		use_persistent := allow_cache && len(chunks) == 1 && !chunks[0].backdrop_blur.active && !chunks[0].runtime_shader.active

		for chunk, ci in chunks {
			if u32(ubo_slot^) >= res.params_ubo_cap {break}
			words_per_coarse := max((chunk.cmd_count + 31) / 32, 1)

			load_flag: u32 = ci > 0 ? (1 + u32(chunk.blend_mode)) : 0
			params := GPU_Bin_Params{
				dims          = {pw, ph, fine_x, fine_y},
				counts        = {coarse_x, coarse_y, chunk.cmd_count, words_per_coarse},
				flags         = {force_uncached ? 1 : 0, p.frame_seq, load_flag, cache_ok ? 1 : 0},
				clear_color   = clear_color,
				origin        = {origin_px.x, origin_px.y, transmute(f32)chunk.cmd_start, 0},
				table_offsets = p.table_offsets,
				skip_rect     = skip_rect,
			}
			ubo_off := vk.DeviceSize(ubo_slot^) * 256
			dyn_off := u32(ubo_off)
			ubo_slot^ += 1
			mem.copy(rawptr(uintptr(res.params_buf.mapped) + uintptr(ubo_off)), &params, size_of(params))

			init_ind := [4]u32{0, 1, 1, 0}
			vk.CmdUpdateBuffer(cmd, p.indirect_buf.handle, 0, 16, &init_ind)
			mem_barrier(cmd, {.TRANSFER_WRITE}, {.SHADER_READ, .SHADER_WRITE}, {.TRANSFER}, {.COMPUTE_SHADER})

			bc_bind, bf_bind, pt_bind: [3]vk.DescriptorSet
			need_writes := true
			if use_persistent {
				bc_bind = res.bc_sets
				bf_bind = res.bf_sets
				pt_bind = res.pt_sets
				tex_same := res.cached_tex_count == chunk.texture_count
				if tex_same {
					for i in 0 ..< int(chunk.texture_count) {
						if res.cached_textures[i] != chunk.textures[i] || res.cached_samplers[i] != chunk.samplers[i] {
							tex_same = false
							break
						}
					}
				}
				if res.persistent_ready && tex_same &&
				   res.cached_cmd == res.cmd_buf.handle &&
				   res.cached_aux == res.aux_buf.handle &&
				   res.cached_coarse == p.coarse_buf.handle &&
				   res.cached_tl == p.tile_list_buf.handle &&
				   res.cached_tm == p.tile_meta_buf.handle &&
				   res.cached_th == p.tile_hash_buf.handle &&
				   res.cached_dt == p.dirty_tile_buf.handle &&
				   res.cached_tf == p.tile_frame_buf.handle &&
				   res.cached_target == target_view {
					need_writes = false
				}
			} else {
				ok0, ok1, ok2: bool
				bc_bind[0], ok0 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.bc_set0); if !ok0 {return false}
				bc_bind[1], ok1 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.bc_set1); if !ok1 {return false}
				bc_bind[2], ok2 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.bc_set2); if !ok2 {return false}
				bf_bind[0], ok0 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.bf_set0); if !ok0 {return false}
				bf_bind[1], ok1 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.bf_set1); if !ok1 {return false}
				bf_bind[2], ok2 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.bf_set2); if !ok2 {return false}
				pt_bind[0], ok0 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.pt_set0); if !ok0 {return false}
				pt_bind[1], ok1 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.pt_set1); if !ok1 {return false}
				pt_bind[2], ok2 = alloc_set(&p.shared.dev, res.desc_pool, p.shared.pt_set2); if !ok2 {return false}
			}

			if need_writes {
				bi_cmd := vk.DescriptorBufferInfo{buffer = res.cmd_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_crs := vk.DescriptorBufferInfo{buffer = p.coarse_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_ubo := vk.DescriptorBufferInfo{buffer = res.params_buf.handle, offset = 0, range = size_of(GPU_Bin_Params)}
				bi_tl := vk.DescriptorBufferInfo{buffer = p.tile_list_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_tm := vk.DescriptorBufferInfo{buffer = p.tile_meta_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_th := vk.DescriptorBufferInfo{buffer = p.tile_hash_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_dt := vk.DescriptorBufferInfo{buffer = p.dirty_tile_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_in := vk.DescriptorBufferInfo{buffer = p.indirect_buf.handle, offset = 0, range = 16}
				bi_tf := vk.DescriptorBufferInfo{buffer = p.tile_frame_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				bi_aux := vk.DescriptorBufferInfo{buffer = res.aux_buf.handle, offset = 0, range = vk.DeviceSize(vk.WHOLE_SIZE)}
				out_ii := vk.DescriptorImageInfo{imageView = target_view, imageLayout = .GENERAL}
				img_infos: [16]vk.DescriptorImageInfo
				for i in 0 ..< 16 {
					v := i < int(chunk.texture_count) && chunk.textures[i] != 0 ? chunk.textures[i] : p.shared.dummy_img.view
					s := i < int(chunk.texture_count) && chunk.samplers[i] != 0 ? chunk.samplers[i] : p.shared.sampler
					img_infos[i] = {sampler = s, imageView = v, imageLayout = .SHADER_READ_ONLY_OPTIMAL}
				}
				w_all: [36]vk.WriteDescriptorSet
				w_all[0]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bc_bind[0], dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_cmd}
				w_all[1]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bc_bind[1], dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_crs}
				w_all[2]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bc_bind[2], dstBinding = 0, descriptorCount = 1, descriptorType = .UNIFORM_BUFFER_DYNAMIC, pBufferInfo = &bi_ubo}
				w_all[3]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[0], dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_cmd}
				w_all[4]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[0], dstBinding = 1, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_crs}
				w_all[5]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[1], dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_tl}
				w_all[6]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[1], dstBinding = 1, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_tm}
				w_all[7]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[1], dstBinding = 2, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_th}
				w_all[8]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[1], dstBinding = 3, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_dt}
				w_all[9]  = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[1], dstBinding = 4, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_in}
				w_all[10] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[1], dstBinding = 5, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_tf}
				w_all[11] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = bf_bind[2], dstBinding = 0, descriptorCount = 1, descriptorType = .UNIFORM_BUFFER_DYNAMIC, pBufferInfo = &bi_ubo}
				for i in u32(0) ..< 16 {
					w_all[12 + i] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = i, descriptorCount = 1, descriptorType = .COMBINED_IMAGE_SAMPLER, pImageInfo = &img_infos[i]}
				}
				w_all[28] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = 16, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_cmd}
				w_all[29] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = 17, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_aux}
				w_all[30] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = 18, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_tl}
				w_all[31] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = 19, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_tm}
				w_all[32] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = 20, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_dt}
				w_all[33] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[0], dstBinding = 21, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &bi_crs}
				w_all[34] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[1], dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_IMAGE, pImageInfo = &out_ii}
				w_all[35] = {sType = .WRITE_DESCRIPTOR_SET, dstSet = pt_bind[2], dstBinding = 0, descriptorCount = 1, descriptorType = .UNIFORM_BUFFER_DYNAMIC, pBufferInfo = &bi_ubo}
				vk.UpdateDescriptorSets(p.shared.dev.device, 36, raw_data(w_all[:]), 0, nil)

				if use_persistent {
					res.persistent_ready = true
					res.cached_cmd = res.cmd_buf.handle
					res.cached_aux = res.aux_buf.handle
					res.cached_coarse = p.coarse_buf.handle
					res.cached_tl = p.tile_list_buf.handle
					res.cached_tm = p.tile_meta_buf.handle
					res.cached_th = p.tile_hash_buf.handle
					res.cached_dt = p.dirty_tile_buf.handle
					res.cached_tf = p.tile_frame_buf.handle
					res.cached_target = target_view
					res.cached_textures = chunk.textures
					res.cached_samplers = chunk.samplers
					res.cached_tex_count = chunk.texture_count
				}
			}

			// --- 1. bin_coarse ---
			vk.CmdBindPipeline(cmd, .COMPUTE, p.shared.bc_pipe)
			vk.CmdBindDescriptorSets(cmd, .COMPUTE, p.shared.bc_layout, 0, 3, raw_data(bc_bind[:]), 1, &dyn_off)
			vk.CmdDispatch(cmd, words_per_coarse, coarse_x, coarse_y)
			mem_barrier(cmd, {.SHADER_WRITE}, {.SHADER_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER})

			// --- 2. bin_fine ---
			vk.CmdBindPipeline(cmd, .COMPUTE, p.shared.bf_pipe)
			vk.CmdBindDescriptorSets(cmd, .COMPUTE, p.shared.bf_layout, 0, 3, raw_data(bf_bind[:]), 1, &dyn_off)
			vk.CmdDispatch(cmd, fine_x, fine_y, 1)
			mem_barrier(cmd, {.SHADER_WRITE}, {.SHADER_READ, .INDIRECT_COMMAND_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER, .DRAW_INDIRECT})

			// --- 3. paint_tiles (indirect) ---
			vk.CmdBindPipeline(cmd, .COMPUTE, p.shared.pt_pipe)
			vk.CmdBindDescriptorSets(cmd, .COMPUTE, p.shared.pt_layout, 0, 3, raw_data(pt_bind[:]), 1, &dyn_off)
			vk.CmdDispatchIndirect(cmd, p.indirect_buf.handle, 0)
			mem_barrier(cmd, {.SHADER_WRITE}, {.SHADER_READ, .TRANSFER_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER, .TRANSFER})

			// Optional GPU 2-pass separable Gaussian backdrop blur at chunk boundary.
			if chunk.backdrop_blur.active && p.shared.blur_pipe != 0 && u32(ubo_slot^) + 2 <= res.params_ubo_cap {
				bb := chunk.backdrop_blur
				x0 := clamp(bb.region[0] - i32(math.round(origin_px.x)), 0, i32(pw))
				y0 := clamp(bb.region[1] - i32(math.round(origin_px.y)), 0, i32(ph))
				x1 := clamp(bb.region[2] - i32(math.round(origin_px.x)), 0, i32(pw))
				y1 := clamp(bb.region[3] - i32(math.round(origin_px.y)), 0, i32(ph))
				if x1 > x0 && y1 > y0 {
					if p.blur_scratch.handle == 0 || pw > p.blur_scratch.width || ph > p.blur_scratch.height {
						bw := vk_align_headroom(pw)
						bh := vk_align_headroom(ph)
						_ = vk_retire_shared(p, &p.blur_scratch)
						if img, ok := vk_create_image(&p.shared.dev, bw, bh, .R8G8B8A8_UNORM, {.STORAGE, .TRANSFER_SRC, .TRANSFER_DST}); ok {
							p.blur_scratch = img
						}
					}
					if p.blur_scratch.handle != 0 {
						if p.blur_scratch.layout != .GENERAL {
							vk_cmd_transition_image(cmd, p.blur_scratch.handle, p.blur_scratch.layout, .GENERAL, {}, {.SHADER_WRITE, .SHADER_READ}, {.TOP_OF_PIPE}, {.COMPUTE_SHADER})
							p.blur_scratch.layout = .GENERAL
						}
						rad := clamp(i32(math.ceil(bb.sigma * 3.0)), 1, 64)
						hy0 := clamp(y0 - rad, 0, i32(ph))
						hy1 := clamp(y1 + rad, 0, i32(ph))
						shape_local := [4]f32{
							bb.shape[0] - origin_px.x,
							bb.shape[1] - origin_px.y,
							bb.shape[2],
							bb.shape[3],
						}

						// Pass 0: Horizontal (target_view -> blur_scratch)
						h_params := GPU_Backdrop_Blur_Params{
							region     = {x0, hy0, x1, hy1},
							clamp_rect = {0, 0, i32(pw) - 1, i32(ph) - 1},
							shape      = shape_local,
							radii      = bb.radii,
							cfg        = {bb.sigma, f32(rad), 0.0, 0.0},
						}
						h_off := vk.DeviceSize(ubo_slot^) * 256
						ubo_slot^ += 1
						mem.copy(rawptr(uintptr(res.params_buf.mapped) + uintptr(h_off)), &h_params, size_of(h_params))
						if hs0, hok := alloc_set(&p.shared.dev, res.desc_pool, p.shared.blur_set0); hok {
							src_ii := vk.DescriptorImageInfo{imageView = target_view, imageLayout = .GENERAL}
							dst_ii := vk.DescriptorImageInfo{imageView = p.blur_scratch.view, imageLayout = .GENERAL}
							h_ubo  := vk.DescriptorBufferInfo{buffer = res.params_buf.handle, offset = h_off, range = size_of(GPU_Backdrop_Blur_Params)}
							w_h := [3]vk.WriteDescriptorSet{
								{sType = .WRITE_DESCRIPTOR_SET, dstSet = hs0, dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_IMAGE, pImageInfo = &src_ii},
								{sType = .WRITE_DESCRIPTOR_SET, dstSet = hs0, dstBinding = 1, descriptorCount = 1, descriptorType = .STORAGE_IMAGE, pImageInfo = &dst_ii},
								{sType = .WRITE_DESCRIPTOR_SET, dstSet = hs0, dstBinding = 2, descriptorCount = 1, descriptorType = .UNIFORM_BUFFER, pBufferInfo = &h_ubo},
							}
							vk.UpdateDescriptorSets(p.shared.dev.device, 3, raw_data(w_h[:]), 0, nil)
							vk.CmdBindPipeline(cmd, .COMPUTE, p.shared.blur_pipe)
							vk.CmdBindDescriptorSets(cmd, .COMPUTE, p.shared.blur_layout, 0, 1, &hs0, 0, nil)
							vk.CmdDispatch(cmd, u32((x1 - x0 + 15) / 16), u32((hy1 - hy0 + 15) / 16), 1)
							mem_barrier(cmd, {.SHADER_WRITE}, {.SHADER_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER})
						}

						// Pass 1: Vertical + rounded-rect SDF mask (blur_scratch -> target_view)
						v_params := GPU_Backdrop_Blur_Params{
							region     = {x0, y0, x1, y1},
							clamp_rect = {0, hy0, i32(pw) - 1, max(hy1 - 1, hy0)},
							shape      = shape_local,
							radii      = bb.radii,
							cfg        = {bb.sigma, f32(rad), 1.0, 0.0},
						}
						v_off := vk.DeviceSize(ubo_slot^) * 256
						ubo_slot^ += 1
						mem.copy(rawptr(uintptr(res.params_buf.mapped) + uintptr(v_off)), &v_params, size_of(v_params))
						if vs0, vok := alloc_set(&p.shared.dev, res.desc_pool, p.shared.blur_set0); vok {
							src_ii := vk.DescriptorImageInfo{imageView = p.blur_scratch.view, imageLayout = .GENERAL}
							dst_ii := vk.DescriptorImageInfo{imageView = target_view, imageLayout = .GENERAL}
							v_ubo  := vk.DescriptorBufferInfo{buffer = res.params_buf.handle, offset = v_off, range = size_of(GPU_Backdrop_Blur_Params)}
							w_v := [3]vk.WriteDescriptorSet{
								{sType = .WRITE_DESCRIPTOR_SET, dstSet = vs0, dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_IMAGE, pImageInfo = &src_ii},
								{sType = .WRITE_DESCRIPTOR_SET, dstSet = vs0, dstBinding = 1, descriptorCount = 1, descriptorType = .STORAGE_IMAGE, pImageInfo = &dst_ii},
								{sType = .WRITE_DESCRIPTOR_SET, dstSet = vs0, dstBinding = 2, descriptorCount = 1, descriptorType = .UNIFORM_BUFFER, pBufferInfo = &v_ubo},
							}
							vk.UpdateDescriptorSets(p.shared.dev.device, 3, raw_data(w_v[:]), 0, nil)
							vk.CmdBindPipeline(cmd, .COMPUTE, p.shared.blur_pipe)
							vk.CmdBindDescriptorSets(cmd, .COMPUTE, p.shared.blur_layout, 0, 1, &vs0, 0, nil)
							vk.CmdDispatch(cmd, u32((x1 - x0 + 15) / 16), u32((y1 - y0 + 15) / 16), 1)
							mem_barrier(cmd, {.SHADER_WRITE}, {.SHADER_READ, .TRANSFER_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER, .TRANSFER})
						}
					}
				}
			}

			// Optional custom box-level Runtime_Shader compute dispatch at chunk boundary.
			if chunk.runtime_shader.active && p.shared.shader_set0 != 0 && u32(ubo_slot^) + 1 <= res.params_ubo_cap && shaders.resolve != nil {
				rs := chunk.runtime_shader
				if desc, ok := shaders.resolve(shaders.data, rs.handle); ok && len(desc.spirv) > 0 {
					cs, found := p.custom_shaders[rs.handle]
					if !found || cs.revision != desc.revision {
						if found {
							if cs.pipe != 0 {vk.DestroyPipeline(p.shared.dev.device, cs.pipe, nil)}
							if cs.layout != 0 {vk.DestroyPipelineLayout(p.shared.dev.device, cs.layout, nil)}
						}
						spirv_bytes := slice.reinterpret([]u8, desc.spirv)
						sh_sets := [1]vk.DescriptorSetLayout{p.shared.shader_set0}
						if nl, np, cok := vk_make_compute_pipeline(&p.shared.dev, p.shared.pipeline_cache, spirv_bytes, sh_sets[:]); cok {
							cs = VK_Custom_Shader{layout = nl, pipe = np, revision = desc.revision}
							p.custom_shaders[rs.handle] = cs
							found = true
						} else {
							found = false
						}
					}
					if found && cs.pipe != 0 {
						sx0 := clamp(rs.region[0] - i32(math.round(origin_px.x)), 0, i32(pw))
						sy0 := clamp(rs.region[1] - i32(math.round(origin_px.y)), 0, i32(ph))
						sx1 := clamp(rs.region[2] - i32(math.round(origin_px.x)), 0, i32(pw))
						sy1 := clamp(rs.region[3] - i32(math.round(origin_px.y)), 0, i32(ph))
						if sx1 > sx0 && sy1 > sy0 {
							sh_params := GPU_Runtime_Shader_Params{
								region   = {sx0, sy0, sx1, sy1},
								shape    = {rs.shape[0] - origin_px.x, rs.shape[1] - origin_px.y, rs.shape[2], rs.shape[3]},
								radii    = rs.radii,
								uniforms = rs.uniforms,
							}
							sh_off := vk.DeviceSize(ubo_slot^) * 256
							ubo_slot^ += 1
							mem.copy(rawptr(uintptr(res.params_buf.mapped) + uintptr(sh_off)), &sh_params, size_of(sh_params))
							if ss0, sok := alloc_set(&p.shared.dev, res.desc_pool, p.shared.shader_set0); sok {
								dst_ii := vk.DescriptorImageInfo{imageView = target_view, imageLayout = .GENERAL}
								sh_ubo := vk.DescriptorBufferInfo{buffer = res.params_buf.handle, offset = sh_off, range = size_of(GPU_Runtime_Shader_Params)}
								w_sh := [2]vk.WriteDescriptorSet{
									{sType = .WRITE_DESCRIPTOR_SET, dstSet = ss0, dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_IMAGE, pImageInfo = &dst_ii},
									{sType = .WRITE_DESCRIPTOR_SET, dstSet = ss0, dstBinding = 1, descriptorCount = 1, descriptorType = .UNIFORM_BUFFER, pBufferInfo = &sh_ubo},
								}
								vk.UpdateDescriptorSets(p.shared.dev.device, 2, raw_data(w_sh[:]), 0, nil)
								vk.CmdBindPipeline(cmd, .COMPUTE, cs.pipe)
								vk.CmdBindDescriptorSets(cmd, .COMPUTE, cs.layout, 0, 1, &ss0, 0, nil)
								vk.CmdDispatch(cmd, u32((sx1 - sx0 + 15) / 16), u32((sy1 - sy0 + 15) / 16), 1)
								mem_barrier(cmd, {.SHADER_WRITE}, {.SHADER_READ, .TRANSFER_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER, .TRANSFER})
							}
						}
					}
				}
			}
		}
		return true
	}

	// Check if QBackingStore::scroll-style GPU pixel blitting is active for the main scene.
	main_chunks_preview := p.main_chunk_start < len(p.chunks) ? p.chunks[p.main_chunk_start:] : nil
	do_scroll_blit := false
	sb_pres: [4]int
	sb_dx, sb_dy: int
	if frame.scroll_blit.active && p.cache_valid && !p.debug.force_uncached &&
	   len(main_chunks_preview) == 1 && !main_chunks_preview[0].backdrop_blur.active && !main_chunks_preview[0].runtime_shader.active {
		if pres, dx, dy, sb_ok := scroll_blit_pixel_bounds(frame, int(w), int(h)); sb_ok {
			do_scroll_blit = true
			sb_pres = pres
			sb_dx = dx
			sb_dy = dy
		}
	}

	// Allocate p.blur_scratch upfront if any chunk needs backdrop/layer blur or scroll blitting
	// so it is never destroyed mid-command-buffer between passes.
	need_blur := do_scroll_blit
	blur_w, blur_h := w, h
	for ch in p.chunks {
		if ch.backdrop_blur.active {need_blur = true; break}
	}
	if need_blur {
		for plan in p.layer_plans {
			blur_w = max(blur_w, plan.size_px.x)
			blur_h = max(blur_h, plan.size_px.y)
		}
		if p.blur_scratch.handle == 0 || blur_w > p.blur_scratch.width || blur_h > p.blur_scratch.height {
			bw := vk_align_headroom(blur_w)
			bh := vk_align_headroom(blur_h)
			if !vk_retire_shared(p, &p.blur_scratch) {return false}
			if img, ok := vk_create_image(&p.shared.dev, bw, bh, .R8G8B8A8_UNORM, {.STORAGE, .TRANSFER_SRC, .TRANSFER_DST}); ok {
				p.blur_scratch = img
			}
		}
	}

	ubo_slot := 0
	// Execute offscreen layer passes first so their images are ready for CMD_LAYER sampling.
	if len(p.layer_plans) > 0 {
		for plan in p.layer_plans {
			entry, found := &p.layer_cache[plan.key]
			if !found || entry.image.view == 0 {continue}
			if entry.image.layout != .GENERAL {
				vk_cmd_transition_image(cmd, entry.image.handle, entry.image.layout, .GENERAL, {}, {.SHADER_WRITE, .SHADER_READ}, {.TOP_OF_PIPE}, {.COMPUTE_SHADER})
				entry.image.layout = .GENERAL
			}
			lchunks := p.chunks[plan.chunk_start : plan.chunk_start + plan.chunk_count]
			if !dispatch_pass(p, res, cmd, entry.image.view, plan.size_px.x, plan.size_px.y, plan.clear_color, plan.origin_px, lchunks, false, &ubo_slot, frame.shaders) {
				return false
			}
			vk_cmd_transition_image(cmd, entry.image.handle, .GENERAL, .SHADER_READ_ONLY_OPTIMAL, {.SHADER_WRITE}, {.SHADER_READ}, {.COMPUTE_SHADER}, {.COMPUTE_SHADER})
			entry.image.layout = .SHADER_READ_ONLY_OPTIMAL
		}
	}

	// Main scene pass
	if p.main_chunk_start >= len(p.chunks) {
		append(&p.chunks, GPU_Painter_Chunk{})
	}
	main_chunks := p.chunks[p.main_chunk_start:]
	main_origin := [2]f32{math.round(frame.origin.x * scale), math.round(frame.origin.y * scale)}
	skip_rect: [4]u32
	if do_scroll_blit && p.blur_scratch.handle != 0 {
		copy_w := u32(sb_pres[2] - sb_pres[0])
		copy_h := u32(sb_pres[3] - sb_pres[1])
		src_x := i32(sb_pres[0] - sb_dx)
		src_y := i32(sb_pres[1] - sb_dy)
		dst_x := i32(sb_pres[0])
		dst_y := i32(sb_pres[1])

		// Overlap-safe 2-hop GPU copy: output_image[src] -> blur_scratch[0,0] -> output_image[dst].
		vk_cmd_transition_image(cmd, p.output_image.handle, p.output_image.layout, .TRANSFER_SRC_OPTIMAL, {.SHADER_WRITE, .SHADER_READ}, {.TRANSFER_READ}, {.COMPUTE_SHADER}, {.TRANSFER})
		p.output_image.layout = .TRANSFER_SRC_OPTIMAL
		scratch_src_stage := p.blur_scratch.layout == .UNDEFINED ? vk.PipelineStageFlags{.TOP_OF_PIPE} : vk.PipelineStageFlags{.COMPUTE_SHADER, .TRANSFER}
		scratch_src_acc := p.blur_scratch.layout == .UNDEFINED ? vk.AccessFlags{} : vk.AccessFlags{.SHADER_WRITE, .SHADER_READ, .TRANSFER_READ, .TRANSFER_WRITE}
		vk_cmd_transition_image(cmd, p.blur_scratch.handle, p.blur_scratch.layout, .TRANSFER_DST_OPTIMAL, scratch_src_acc, {.TRANSFER_WRITE}, scratch_src_stage, {.TRANSFER})
		p.blur_scratch.layout = .TRANSFER_DST_OPTIMAL

		reg1 := vk.ImageCopy{
			srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			srcOffset      = {src_x, src_y, 0},
			dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			dstOffset      = {0, 0, 0},
			extent         = {copy_w, copy_h, 1},
		}
		vk.CmdCopyImage(cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, p.blur_scratch.handle, .TRANSFER_DST_OPTIMAL, 1, &reg1)

		vk_cmd_transition_image(cmd, p.blur_scratch.handle, .TRANSFER_DST_OPTIMAL, .TRANSFER_SRC_OPTIMAL, {.TRANSFER_WRITE}, {.TRANSFER_READ}, {.TRANSFER}, {.TRANSFER})
		p.blur_scratch.layout = .TRANSFER_SRC_OPTIMAL
		vk_cmd_transition_image(cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, .TRANSFER_DST_OPTIMAL, {.TRANSFER_READ}, {.TRANSFER_WRITE}, {.TRANSFER}, {.TRANSFER})
		p.output_image.layout = .TRANSFER_DST_OPTIMAL

		reg2 := vk.ImageCopy{
			srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			srcOffset      = {0, 0, 0},
			dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			dstOffset      = {dst_x, dst_y, 0},
			extent         = {copy_w, copy_h, 1},
		}
		vk.CmdCopyImage(cmd, p.blur_scratch.handle, .TRANSFER_SRC_OPTIMAL, p.output_image.handle, .TRANSFER_DST_OPTIMAL, 1, &reg2)

		vk_cmd_transition_image(cmd, p.output_image.handle, .TRANSFER_DST_OPTIMAL, .GENERAL, {.TRANSFER_WRITE}, {.SHADER_WRITE, .SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})
		p.output_image.layout = .GENERAL
		skip_rect = {u32(sb_pres[0]), u32(sb_pres[1]), u32(sb_pres[2]), u32(sb_pres[3])}
	}
	if !dispatch_pass(p, res, cmd, p.output_image.view, w, h, frame.clear_color, main_origin, main_chunks, true, &ubo_slot, frame.shaders, skip_rect) {
		return false
	}

	fine_x, fine_y, _, _ := gpu_tile_counts(w, h)
	p.cache_valid = len(main_chunks) <= 1
	p.stats.tiles_total = fine_x * fine_y
	p.stats.commands_count = u32(len(p.commands))
	return true
}

// -----------------------------------------------------------------------------
// Zero-Swapchain DMA-BUF Present (5-slot ring, 256px headroom, zero DeviceWaitIdle)
// -----------------------------------------------------------------------------

@(private)
vk_build_slot_blits :: proc(p: ^VK_Painter, slot: ^VK_DMABUF_Slot, w, h: u32, full_damage: bool) -> bool {
	clear(&p.blit_scratch)
	need_full := full_damage || slot.needs_full_blit || slot.last_active_w != w || slot.last_active_h != h
	if need_full {
		append(&p.blit_scratch, vk.ImageBlit{
			srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			srcOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
			dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			dstOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
		})
	} else if len(p.damage_rects) + len(slot.stale_rects) > 32 {
		l, t, ri, b := i32(w), i32(h), i32(0), i32(0)
		for r in p.damage_rects {
			l = min(l, clamp(i32(r.left), 0, i32(w)))
			t = min(t, clamp(i32(r.top), 0, i32(h)))
			ri = max(ri, clamp(i32(r.right), 0, i32(w)))
			b = max(b, clamp(i32(r.bottom), 0, i32(h)))
		}
		for r in slot.stale_rects {
			l = min(l, clamp(i32(r.left), 0, i32(w)))
			t = min(t, clamp(i32(r.top), 0, i32(h)))
			ri = max(ri, clamp(i32(r.right), 0, i32(w)))
			b = max(b, clamp(i32(r.bottom), 0, i32(h)))
		}
		if l < ri && t < b {
			append(&p.blit_scratch, vk.ImageBlit{
				srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				srcOffsets     = {{l, t, 0}, {ri, b, 1}},
				dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				dstOffsets     = {{l, t, 0}, {ri, b, 1}},
			})
		} else {
			append(&p.blit_scratch, vk.ImageBlit{
				srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				srcOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
				dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				dstOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
			})
		}
	} else {
		push_blit :: proc(out: ^[dynamic]vk.ImageBlit, r: plat.Damage_Rect, w, h: u32) {
			l := clamp(i32(r.left), 0, i32(w))
			t := clamp(i32(r.top), 0, i32(h))
			ri := clamp(i32(r.right), l, i32(w))
			b := clamp(i32(r.bottom), t, i32(h))
			if l < ri && t < b {
				append(out, vk.ImageBlit{
					srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
					srcOffsets     = {{l, t, 0}, {ri, b, 1}},
					dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
					dstOffsets     = {{l, t, 0}, {ri, b, 1}},
				})
			}
		}
		for r in p.damage_rects {push_blit(&p.blit_scratch, r, w, h)}
		for r in slot.stale_rects {push_blit(&p.blit_scratch, r, w, h)}
		if len(p.blit_scratch) == 0 {
			append(&p.blit_scratch, vk.ImageBlit{
				srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				srcOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
				dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				dstOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
			})
		}
	}
	return need_full
}

// -----------------------------------------------------------------------------
// Offscreen RGBA8 Pixel Readback (for deterministic tests & --capture)
// -----------------------------------------------------------------------------

vk_render_to_pixels :: proc(
	p: ^VK_Painter,
	frame: ^Paint_Frame,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
	out_rgba: []u8,
) -> bool {
	if p == nil || !p.ready || frame == nil {return false}
	scale := frame.pixel_density > 0 ? frame.pixel_density : 1.0
	w := u32(max(int(math.round(f64(frame.viewport.x * scale))), 1))
	h := u32(max(int(math.round(f64(frame.viewport.y * scale))), 1))
	needed := int(w) * int(h) * 4
	if len(out_rgba) < needed {return false}

	if _, ok := vk_ensure_buf(&p.shared.dev, &p.readback_buf, vk.DeviceSize(needed), {.TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, true); !ok {
		return false
	}
	if p.offscreen_in_flight {return false}
	_ = vk.ResetFences(p.shared.dev.device, 1, &p.offscreen_fence)
	_ = vk.ResetCommandBuffer(p.offscreen_cmd, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(p.offscreen_cmd, &bi) != .SUCCESS {return false}

	if !vk_collect_frame(p, frame, w, h, glyphs, images) {
		_ = vk.EndCommandBuffer(p.offscreen_cmd)
		return false
	}
	if !vk_record_collected_frame(p, &p.offscreen_res, p.offscreen_cmd, frame, w, h) {
		_ = vk.EndCommandBuffer(p.offscreen_cmd)
		return false
	}

	vk_cmd_transition_image(p.offscreen_cmd, p.output_image.handle, .GENERAL, .TRANSFER_SRC_OPTIMAL, {.SHADER_WRITE}, {.TRANSFER_READ}, {.COMPUTE_SHADER}, {.TRANSFER})
	reg := vk.BufferImageCopy{
		imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
		imageExtent      = {w, h, 1},
	}
	vk.CmdCopyImageToBuffer(p.offscreen_cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, p.readback_buf.handle, 1, &reg)
	vk_cmd_transition_image(p.offscreen_cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, .GENERAL, {.TRANSFER_READ}, {.SHADER_WRITE, .SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})

	if vk.EndCommandBuffer(p.offscreen_cmd) != .SUCCESS {return false}
	si := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &p.offscreen_cmd}
	if vk.QueueSubmit(p.shared.dev.queue, 1, &si, p.offscreen_fence) != .SUCCESS {return false}
	p.offscreen_in_flight = true
	if vk.WaitForFences(p.shared.dev.device, 1, &p.offscreen_fence, true, max(u64)) != .SUCCESS {return false}
	p.offscreen_in_flight = false

	mem.copy(raw_data(out_rgba), p.readback_buf.mapped, needed)
	return true
}
