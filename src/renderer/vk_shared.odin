#+build linux, windows
package renderer

import "base:runtime"
import vk "vendor:vulkan"

VK_Shared_Context :: struct {
	dev: VK_Device,
	pref: VK_GPU_Preference,
	ref_count: int,
	pipeline_cache: vk.PipelineCache,
	// Pipelines & layouts
	bc_set0, bc_set1, bc_set2: vk.DescriptorSetLayout,
	bc_layout:                 vk.PipelineLayout,
	bc_pipe:                   vk.Pipeline,

	bf_set0, bf_set1, bf_set2: vk.DescriptorSetLayout,
	bf_layout:                 vk.PipelineLayout,
	bf_pipe:                   vk.Pipeline,

	pt_set0, pt_set1, pt_set2: vk.DescriptorSetLayout,
	pt_layout:                 vk.PipelineLayout,
	pt_pipe:                   vk.Pipeline,

	blur_set0:                 vk.DescriptorSetLayout,
	blur_layout:               vk.PipelineLayout,
	blur_pipe:                 vk.Pipeline,
	shader_set0:               vk.DescriptorSetLayout,

	sampler:    vk.Sampler,
	dummy_img:  VK_Image,
}

// Native Sati windows and their Vulkan queues are owned by the window thread.
@(private)
vk_shared_contexts: [VK_GPU_Preference]^VK_Shared_Context

@(private)
vk_shared_acquire :: proc(pref: VK_GPU_Preference) -> ^VK_Shared_Context {
	if shared := vk_shared_contexts[pref]; shared != nil {
		shared.ref_count += 1
		return shared
	}
	shared := new(VK_Shared_Context, runtime.heap_allocator())
	if shared == nil {return nil}
	shared.pref = pref
	shared.ref_count = 1
	ok := false
	defer if !ok {vk_shared_release(shared)}

	dev, device_ok := vk_device_init(pref, runtime.heap_allocator())
	if !device_ok {return nil}
	shared.dev = dev
	when ODIN_OS == .Windows {
		shared.pipeline_cache = vk_windows_open_pipeline_cache(&shared.dev)
	}
	if !vk_shared_init_pipelines(shared) {return nil}
	if !vk_shared_prepare_dummy_image(shared) {return nil}
	vk.DestroyCommandPool(dev.device, dev.cmd_pool, nil)
	shared.dev.cmd_pool = 0

	vk_shared_contexts[pref] = shared
	ok = true
	return shared
}

@(private)
vk_shared_init_pipelines :: proc(shared: ^VK_Shared_Context) -> bool {
	ok: bool
	// Descriptor set layouts matching shaders/*.comp
	ssbo_at :: proc(b: u32) -> vk.DescriptorSetLayoutBinding {
		return {binding = b, descriptorType = .STORAGE_BUFFER, descriptorCount = 1, stageFlags = {.COMPUTE}}
	}
	ubo_at :: proc(b: u32) -> vk.DescriptorSetLayoutBinding {
		return {binding = b, descriptorType = .UNIFORM_BUFFER, descriptorCount = 1, stageFlags = {.COMPUTE}}
	}
	ubo_dyn_at :: proc(b: u32) -> vk.DescriptorSetLayoutBinding {
		return {binding = b, descriptorType = .UNIFORM_BUFFER_DYNAMIC, descriptorCount = 1, stageFlags = {.COMPUTE}}
	}
	img_at :: proc(b: u32) -> vk.DescriptorSetLayoutBinding {
		return {binding = b, descriptorType = .STORAGE_IMAGE, descriptorCount = 1, stageFlags = {.COMPUTE}}
	}
	samp_at :: proc(b: u32) -> vk.DescriptorSetLayoutBinding {
		return {binding = b, descriptorType = .COMBINED_IMAGE_SAMPLER, descriptorCount = 1, stageFlags = {.COMPUTE}}
	}

	// bin_coarse: set0=[ssbo0], set1=[ssbo0], set2=[ubo_dyn0]
	bc0_b := [1]vk.DescriptorSetLayoutBinding{ssbo_at(0)}
	bc1_b := [1]vk.DescriptorSetLayoutBinding{ssbo_at(0)}
	bc2_b := [1]vk.DescriptorSetLayoutBinding{ubo_dyn_at(0)}
	if shared.bc_set0, ok = vk_make_set_layout(&shared.dev, bc0_b[:]); !ok {return false}
	if shared.bc_set1, ok = vk_make_set_layout(&shared.dev, bc1_b[:]); !ok {return false}
	if shared.bc_set2, ok = vk_make_set_layout(&shared.dev, bc2_b[:]); !ok {return false}
	bc_sets := [3]vk.DescriptorSetLayout{shared.bc_set0, shared.bc_set1, shared.bc_set2}
	if shared.bc_layout, shared.bc_pipe, ok = vk_make_compute_pipeline(&shared.dev, shared.pipeline_cache, VK_BIN_COARSE_SPIRV, bc_sets[:]); !ok {return false}

	// bin_fine: set0=[ssbo0,1], set1=[ssbo0..5], set2=[ubo_dyn0]
	bf0_b := [2]vk.DescriptorSetLayoutBinding{ssbo_at(0), ssbo_at(1)}
	bf1_b := [6]vk.DescriptorSetLayoutBinding{ssbo_at(0), ssbo_at(1), ssbo_at(2), ssbo_at(3), ssbo_at(4), ssbo_at(5)}
	bf2_b := [1]vk.DescriptorSetLayoutBinding{ubo_dyn_at(0)}
	if shared.bf_set0, ok = vk_make_set_layout(&shared.dev, bf0_b[:]); !ok {return false}
	if shared.bf_set1, ok = vk_make_set_layout(&shared.dev, bf1_b[:]); !ok {return false}
	if shared.bf_set2, ok = vk_make_set_layout(&shared.dev, bf2_b[:]); !ok {return false}
	bf_sets := [3]vk.DescriptorSetLayout{shared.bf_set0, shared.bf_set1, shared.bf_set2}
	if shared.bf_layout, shared.bf_pipe, ok = vk_make_compute_pipeline(&shared.dev, shared.pipeline_cache, VK_BIN_FINE_SPIRV, bf_sets[:]); !ok {return false}

	// paint_tiles: set0=[samp0..15, ssbo16..21], set1=[img0], set2=[ubo_dyn0]
	pt0_b: [22]vk.DescriptorSetLayoutBinding
	for i in u32(0) ..< 16 {pt0_b[i] = samp_at(i)}
	for i in u32(0) ..< 6 {pt0_b[16 + i] = ssbo_at(16 + i)}
	pt1_b := [1]vk.DescriptorSetLayoutBinding{img_at(0)}
	pt2_b := [1]vk.DescriptorSetLayoutBinding{ubo_dyn_at(0)}
	if shared.pt_set0, ok = vk_make_set_layout(&shared.dev, pt0_b[:]); !ok {return false}
	if shared.pt_set1, ok = vk_make_set_layout(&shared.dev, pt1_b[:]); !ok {return false}
	if shared.pt_set2, ok = vk_make_set_layout(&shared.dev, pt2_b[:]); !ok {return false}
	pt_sets := [3]vk.DescriptorSetLayout{shared.pt_set0, shared.pt_set1, shared.pt_set2}
	if shared.pt_layout, shared.pt_pipe, ok = vk_make_compute_pipeline(&shared.dev, shared.pipeline_cache, VK_PAINT_TILES_SPIRV, pt_sets[:]); !ok {return false}

	// backdrop_blur: set0=[img0 (src), img1 (dst), ubo2 (params)]
	blur0_b := [3]vk.DescriptorSetLayoutBinding{img_at(0), img_at(1), ubo_at(2)}
	if shared.blur_set0, ok = vk_make_set_layout(&shared.dev, blur0_b[:]); !ok {return false}
	blur_sets := [1]vk.DescriptorSetLayout{shared.blur_set0}
	if shared.blur_layout, shared.blur_pipe, ok = vk_make_compute_pipeline(&shared.dev, shared.pipeline_cache, VK_BACKDROP_BLUR_SPIRV, blur_sets[:]); !ok {return false}

	// custom runtime_shader: set0=[img0 (target rgba8), ubo1 (GPU_Runtime_Shader_Params)]
	sh0_b := [2]vk.DescriptorSetLayoutBinding{img_at(0), ubo_at(1)}
	if shared.shader_set0, ok = vk_make_set_layout(&shared.dev, sh0_b[:]); !ok {return false}

	// Linear clamp sampler
	samp_ci := vk.SamplerCreateInfo{
		sType        = .SAMPLER_CREATE_INFO,
		magFilter    = .LINEAR,
		minFilter    = .LINEAR,
		mipmapMode   = .NEAREST,
		addressModeU = .CLAMP_TO_EDGE,
		addressModeV = .CLAMP_TO_EDGE,
		addressModeW = .CLAMP_TO_EDGE,
	}
	if vk.CreateSampler(shared.dev.device, &samp_ci, nil, &shared.sampler) != .SUCCESS {return false}

	// 1x1 dummy texture for unbound sampler slots 0..15
	if shared.dummy_img, ok = vk_create_image(&shared.dev, 1, 1, .R8G8B8A8_UNORM, {.SAMPLED, .TRANSFER_DST}); !ok {return false}
	return true
}

@(private)
vk_shared_prepare_dummy_image :: proc(shared: ^VK_Shared_Context) -> bool {
	dev := &shared.dev
	alloc := vk.CommandBufferAllocateInfo{
		sType = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool = dev.cmd_pool,
		level = .PRIMARY,
		commandBufferCount = 1,
	}
	cmd: vk.CommandBuffer
	if vk.AllocateCommandBuffers(dev.device, &alloc, &cmd) != .SUCCESS {return false}
	begin := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(cmd, &begin) != .SUCCESS {return false}
	vk_cmd_transition_image(cmd, shared.dummy_img.handle, .UNDEFINED, .TRANSFER_DST_OPTIMAL,
		{}, {.TRANSFER_WRITE}, {.TOP_OF_PIPE}, {.TRANSFER})
	color: vk.ClearColorValue
	subresources := vk.ImageSubresourceRange{aspectMask = {.COLOR}, levelCount = 1, layerCount = 1}
	vk.CmdClearColorImage(cmd, shared.dummy_img.handle, .TRANSFER_DST_OPTIMAL, &color, 1, &subresources)
	vk_cmd_transition_image(cmd, shared.dummy_img.handle, .TRANSFER_DST_OPTIMAL, .SHADER_READ_ONLY_OPTIMAL,
		{.TRANSFER_WRITE}, {.SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})
	if vk.EndCommandBuffer(cmd) != .SUCCESS {return false}
	info := vk.FenceCreateInfo{sType = .FENCE_CREATE_INFO}
	fence: vk.Fence
	if vk.CreateFence(dev.device, &info, nil, &fence) != .SUCCESS {return false}
	defer vk.DestroyFence(dev.device, fence, nil)
	submit := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &cmd}
	if vk.QueueSubmit(dev.queue, 1, &submit, fence) != .SUCCESS {return false}
	return vk.WaitForFences(dev.device, 1, &fence, true, max(u64)) == .SUCCESS
}

@(private)
vk_shared_release :: proc(shared: ^VK_Shared_Context) {
	if shared == nil {return}
	shared.ref_count -= 1
	if shared.ref_count != 0 {return}
	defer free(shared, runtime.heap_allocator())
	if vk_shared_contexts[shared.pref] == shared {
		vk_shared_contexts[shared.pref] = nil
		when ODIN_OS == .Windows {
			vk_windows_save_pipeline_cache(&shared.dev, shared.pipeline_cache)
		}
	}
	if shared.dev.device == nil {return}
	vk_destroy_image(&shared.dev, &shared.dummy_img)
	if shared.sampler != 0 {vk.DestroySampler(shared.dev.device, shared.sampler, nil)}
	if shared.bc_pipe != 0 {vk.DestroyPipeline(shared.dev.device, shared.bc_pipe, nil)}
	if shared.bc_layout != 0 {vk.DestroyPipelineLayout(shared.dev.device, shared.bc_layout, nil)}
	if shared.bc_set0 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.bc_set0, nil)}
	if shared.bc_set1 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.bc_set1, nil)}
	if shared.bc_set2 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.bc_set2, nil)}
	if shared.bf_pipe != 0 {vk.DestroyPipeline(shared.dev.device, shared.bf_pipe, nil)}
	if shared.bf_layout != 0 {vk.DestroyPipelineLayout(shared.dev.device, shared.bf_layout, nil)}
	if shared.bf_set0 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.bf_set0, nil)}
	if shared.bf_set1 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.bf_set1, nil)}
	if shared.bf_set2 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.bf_set2, nil)}
	if shared.pt_pipe != 0 {vk.DestroyPipeline(shared.dev.device, shared.pt_pipe, nil)}
	if shared.pt_layout != 0 {vk.DestroyPipelineLayout(shared.dev.device, shared.pt_layout, nil)}
	if shared.pt_set0 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.pt_set0, nil)}
	if shared.pt_set1 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.pt_set1, nil)}
	if shared.pt_set2 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.pt_set2, nil)}
	if shared.blur_pipe != 0 {vk.DestroyPipeline(shared.dev.device, shared.blur_pipe, nil)}
	if shared.blur_layout != 0 {vk.DestroyPipelineLayout(shared.dev.device, shared.blur_layout, nil)}
	if shared.blur_set0 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.blur_set0, nil)}
	if shared.shader_set0 != 0 {vk.DestroyDescriptorSetLayout(shared.dev.device, shared.shader_set0, nil)}
	if shared.pipeline_cache != 0 {vk.DestroyPipelineCache(shared.dev.device, shared.pipeline_cache, nil)}
	vk_device_destroy(&shared.dev)
}
