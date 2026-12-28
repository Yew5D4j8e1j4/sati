#+build linux:android
package renderer

import "core:time"
import plat "../platform"
import vk "vendor:vulkan"

when ODIN_PLATFORM_SUBTARGET == .Android {

VK_DMABUF_Readiness :: struct {}
VK_Platform_Image :: struct {}
VK_Platform_Buffer :: distinct u64
VK_Platform_Presenter :: struct {}

@(private)
VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR :: vk.StructureType(1000008000)

@(private)
VkAndroidSurfaceCreateInfoKHR :: struct {
	sType:  vk.StructureType,
	pNext:  rawptr,
	flags:  u32,
	window: rawptr,
}

@(private)
PFN_vkCreateAndroidSurfaceKHR :: #type proc "system" (
	instance: vk.Instance,
	pCreateInfo: ^VkAndroidSurfaceCreateInfoKHR,
	pAllocator: ^vk.AllocationCallbacks,
	pSurface: ^vk.SurfaceKHR,
) -> vk.Result

VK_Android_Swapchain :: struct {
	surface:      vk.SurfaceKHR,
	swapchain:    vk.SwapchainKHR,
	images:       [dynamic]vk.Image,
	extent:       vk.Extent2D,
	created_w:    u32,
	created_h:    u32,
	format:       vk.Format,
	surface_gen:  u64,
	acquire_sems: [VK_DMABUF_RING_SLOTS]vk.Semaphore,
	render_sems:  [VK_DMABUF_RING_SLOTS]vk.Semaphore,
	slot_idx:     int,
	sync_ready:   bool,
}

vk_android_swapchain_destroy :: proc(p: ^VK_Painter, swap: ^VK_Android_Swapchain) {
	if swap == nil {return}
	if p != nil && p.shared != nil && p.shared.dev.device != nil {
		dev := p.shared.dev.device
		_ = vk.DeviceWaitIdle(dev)
		if swap.swapchain != 0 {
			vk.DestroySwapchainKHR(dev, swap.swapchain, nil)
			swap.swapchain = 0
		}
		for i in 0 ..< VK_DMABUF_RING_SLOTS {
			if swap.acquire_sems[i] != 0 {
				vk.DestroySemaphore(dev, swap.acquire_sems[i], nil)
				swap.acquire_sems[i] = 0
			}
			if swap.render_sems[i] != 0 {
				vk.DestroySemaphore(dev, swap.render_sems[i], nil)
				swap.render_sems[i] = 0
			}
		}
		if swap.surface != 0 && p.shared.dev.instance != nil {
			vk.DestroySurfaceKHR(p.shared.dev.instance, swap.surface, nil)
			swap.surface = 0
		}
	}
	delete(swap.images)
	swap^ = {}
}

@(private)
vk_android_ensure_swapchain :: proc(
	p: ^VK_Painter,
	swap: ^VK_Android_Swapchain,
	nw: rawptr,
	surface_gen: u64,
	req_w, req_h: u32,
) -> bool {
	dev := &p.shared.dev
	if !swap.sync_ready {
		sci := vk.SemaphoreCreateInfo{sType = .SEMAPHORE_CREATE_INFO}
		for i in 0 ..< VK_DMABUF_RING_SLOTS {
			if vk.CreateSemaphore(dev.device, &sci, nil, &swap.acquire_sems[i]) != .SUCCESS {return false}
			if vk.CreateSemaphore(dev.device, &sci, nil, &swap.render_sems[i]) != .SUCCESS {return false}
		}
		swap.sync_ready = true
	}

	need_surface := swap.surface == 0 || swap.surface_gen != surface_gen
	if need_surface {
		_ = vk.DeviceWaitIdle(dev.device)
		if swap.swapchain != 0 {
			vk.DestroySwapchainKHR(dev.device, swap.swapchain, nil)
			swap.swapchain = 0
		}
		if swap.surface != 0 {
			vk.DestroySurfaceKHR(dev.instance, swap.surface, nil)
			swap.surface = 0
		}
		create_fn := cast(PFN_vkCreateAndroidSurfaceKHR)vk.GetInstanceProcAddr(dev.instance, "vkCreateAndroidSurfaceKHR")
		if create_fn == nil {return false}
		ci := VkAndroidSurfaceCreateInfoKHR{
			sType  = VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR,
			window = nw,
		}
		if create_fn(dev.instance, &ci, nil, &swap.surface) != .SUCCESS {return false}
		swap.surface_gen = surface_gen
		swap.created_w = 0
		swap.created_h = 0
	}

	if swap.swapchain != 0 && swap.created_w == req_w && swap.created_h == req_h {
		return true
	}

	_ = vk.DeviceWaitIdle(dev.device)
	caps: vk.SurfaceCapabilitiesKHR
	if vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(dev.phys, swap.surface, &caps) != .SUCCESS {
		return false
	}

	extent := vk.Extent2D{width = req_w, height = req_h}
	if caps.currentExtent.width != max(u32) && caps.currentExtent.width > 0 && caps.currentExtent.height > 0 {
		extent = caps.currentExtent
	} else {
		extent.width = clamp(req_w, caps.minImageExtent.width, caps.maxImageExtent.width)
		extent.height = clamp(req_h, caps.minImageExtent.height, caps.maxImageExtent.height)
	}
	if extent.width == 0 || extent.height == 0 {return false}

	fmt_count: u32
	_ = vk.GetPhysicalDeviceSurfaceFormatsKHR(dev.phys, swap.surface, &fmt_count, nil)
	if fmt_count == 0 {return false}
	fmts := make([]vk.SurfaceFormatKHR, int(fmt_count), context.temp_allocator)
	_ = vk.GetPhysicalDeviceSurfaceFormatsKHR(dev.phys, swap.surface, &fmt_count, raw_data(fmts))
	chosen_fmt := fmts[0]
	for f in fmts {
		if f.format == .R8G8B8A8_UNORM && f.colorSpace == .SRGB_NONLINEAR {
			chosen_fmt = f
			break
		}
	}

	pm_count: u32
	_ = vk.GetPhysicalDeviceSurfacePresentModesKHR(dev.phys, swap.surface, &pm_count, nil)
	present_mode := vk.PresentModeKHR.FIFO
	if pm_count > 0 {
		pms := make([]vk.PresentModeKHR, int(pm_count), context.temp_allocator)
		_ = vk.GetPhysicalDeviceSurfacePresentModesKHR(dev.phys, swap.surface, &pm_count, raw_data(pms))
		for pm in pms {
			if pm == .MAILBOX {
				present_mode = .MAILBOX
				break
			}
		}
	}

	// Keep swapchain queue depth minimal so SurfaceFlinger presents the freshest frame.
	img_count := present_mode == .MAILBOX ? max(caps.minImageCount, u32(3)) : max(caps.minImageCount, u32(2))
	if caps.maxImageCount > 0 && img_count > caps.maxImageCount {
		img_count = caps.maxImageCount
	}

	comp_alpha: vk.CompositeAlphaFlagsKHR = {.OPAQUE}
	if .OPAQUE not_in caps.supportedCompositeAlpha {
		if .INHERIT in caps.supportedCompositeAlpha {
			comp_alpha = {.INHERIT}
		} else if .PRE_MULTIPLIED in caps.supportedCompositeAlpha {
			comp_alpha = {.PRE_MULTIPLIED}
		}
	}

	pre_transform := caps.currentTransform
	if .IDENTITY in caps.supportedTransforms {
		pre_transform = {.IDENTITY}
	}

	old_sc := swap.swapchain
	sc_ci := vk.SwapchainCreateInfoKHR{
		sType            = .SWAPCHAIN_CREATE_INFO_KHR,
		surface          = swap.surface,
		minImageCount    = img_count,
		imageFormat      = chosen_fmt.format,
		imageColorSpace  = chosen_fmt.colorSpace,
		imageExtent      = extent,
		imageArrayLayers = 1,
		imageUsage       = {.COLOR_ATTACHMENT, .TRANSFER_DST},
		imageSharingMode = .EXCLUSIVE,
		preTransform     = pre_transform,
		compositeAlpha   = comp_alpha,
		presentMode      = present_mode,
		clipped          = true,
		oldSwapchain     = old_sc,
	}
	new_sc: vk.SwapchainKHR
	if vk.CreateSwapchainKHR(dev.device, &sc_ci, nil, &new_sc) != .SUCCESS {
		return false
	}
	if old_sc != 0 {
		vk.DestroySwapchainKHR(dev.device, old_sc, nil)
	}
	swap.swapchain = new_sc
	swap.extent = extent
	swap.created_w = req_w
	swap.created_h = req_h
	swap.format = chosen_fmt.format

	sc_img_count: u32
	_ = vk.GetSwapchainImagesKHR(dev.device, swap.swapchain, &sc_img_count, nil)
	resize(&swap.images, int(sc_img_count))
	_ = vk.GetSwapchainImagesKHR(dev.device, swap.swapchain, &sc_img_count, raw_data(swap.images))
	return sc_img_count > 0
}

vk_render_android :: proc(
	p: ^VK_Painter,
	swap: ^VK_Android_Swapchain,
	frame: ^Paint_Frame,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
) -> Render_Result {
	if p == nil || !p.ready || swap == nil || frame == nil {return .Failed}

	nw, surface_gen, pix_w, pix_h, has_win := plat.android_acquire_native_window()
	if !has_win || nw == nil || pix_w <= 0 || pix_h <= 0 {
		return .Skipped_Transient
	}
	defer plat.android_release_native_window(nw)

	w := u32(pix_w)
	h := u32(pix_h)

	if !vk_android_ensure_swapchain(p, swap, nw, surface_gen, w, h) {
		return .Skipped_Transient
	}

	dev := &p.shared.dev
	cur_slot_idx := swap.slot_idx
	slot := &p.slots[cur_slot_idx]
	if slot.in_flight {
		_ = vk.WaitForFences(dev.device, 1, &slot.fence, true, max(u64))
		slot.in_flight = false
	}

	acq_sem := swap.acquire_sems[cur_slot_idx]
	ren_sem := swap.render_sems[cur_slot_idx]

	t_acq := time.tick_now()
	img_idx: u32
	acq_res := vk.AcquireNextImageKHR(dev.device, swap.swapchain, 100_000_000, acq_sem, 0, &img_idx)
	if acq_res == .ERROR_OUT_OF_DATE_KHR {
		swap.created_w = 0
		swap.created_h = 0
		return .Skipped_Transient
	}
	if acq_res == .TIMEOUT || acq_res == .NOT_READY {
		return .Swapchain_Busy
	}
	if acq_res != .SUCCESS && acq_res != .SUBOPTIMAL_KHR {
		return .Skipped_Transient
	}
	p.last_acquire_us = f64(time.tick_since(t_acq)) / 1000.0
	swap.slot_idx = (cur_slot_idx + 1) % VK_DMABUF_RING_SLOTS

	_ = vk.ResetFences(dev.device, 1, &slot.fence)
	_ = vk.ResetCommandBuffer(slot.cmd, {})

	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(slot.cmd, &bi) != .SUCCESS {return .Failed}

	t_col := time.tick_now()
	if !vk_collect_frame(p, frame, w, h, glyphs, images) {
		_ = vk.EndCommandBuffer(slot.cmd)
		return .Failed
	}
	p.last_collect_us = f64(time.tick_since(t_col)) / 1000.0

	if !vk_record_collected_frame(p, &slot.res, slot.cmd, frame, w, h) {
		_ = vk.EndCommandBuffer(slot.cmd)
		return .Failed
	}

	swap_img := swap.images[img_idx]
	vk_cmd_transition_image(slot.cmd, p.output_image.handle, .GENERAL, .TRANSFER_SRC_OPTIMAL, {.SHADER_WRITE}, {.TRANSFER_READ}, {.COMPUTE_SHADER}, {.TRANSFER})
	vk_cmd_transition_image(slot.cmd, swap_img, .UNDEFINED, .TRANSFER_DST_OPTIMAL, {}, {.TRANSFER_WRITE}, {.TOP_OF_PIPE}, {.TRANSFER})

	blit := vk.ImageBlit{
		srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
		srcOffsets     = {{0, 0, 0}, {i32(w), i32(h), 1}},
		dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
		dstOffsets     = {{0, 0, 0}, {i32(swap.extent.width), i32(swap.extent.height), 1}},
	}
	vk.CmdBlitImage(slot.cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, swap_img, .TRANSFER_DST_OPTIMAL, 1, &blit, .NEAREST)

	vk_cmd_transition_image(slot.cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, .GENERAL, {.TRANSFER_READ}, {.SHADER_WRITE, .SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})
	vk_cmd_transition_image(slot.cmd, swap_img, .TRANSFER_DST_OPTIMAL, .PRESENT_SRC_KHR, {.TRANSFER_WRITE}, {}, {.TRANSFER}, {.BOTTOM_OF_PIPE})

	if vk.EndCommandBuffer(slot.cmd) != .SUCCESS {return .Failed}

	t_sub := time.tick_now()
	wait_stage := vk.PipelineStageFlags{.TRANSFER}
	si := vk.SubmitInfo{
		sType                = .SUBMIT_INFO,
		waitSemaphoreCount   = 1,
		pWaitSemaphores      = &acq_sem,
		pWaitDstStageMask    = &wait_stage,
		commandBufferCount   = 1,
		pCommandBuffers      = &slot.cmd,
		signalSemaphoreCount = 1,
		pSignalSemaphores    = &ren_sem,
	}
	if vk.QueueSubmit(dev.queue, 1, &si, slot.fence) != .SUCCESS {return .Failed}
	slot.in_flight = true
	p.last_submit_us = f64(time.tick_since(t_sub)) / 1000.0

	t_pres := time.tick_now()
	pi := vk.PresentInfoKHR{
		sType              = .PRESENT_INFO_KHR,
		waitSemaphoreCount = 1,
		pWaitSemaphores    = &ren_sem,
		swapchainCount     = 1,
		pSwapchains        = &swap.swapchain,
		pImageIndices      = &img_idx,
	}
	pres_res := vk.QueuePresentKHR(dev.queue, &pi)
	p.last_present_us = f64(time.tick_since(t_pres)) / 1000.0
	if pres_res == .ERROR_OUT_OF_DATE_KHR || pres_res == .SUBOPTIMAL_KHR {
		swap.created_w = 0
		swap.created_h = 0
	}
	return .Presented
}

} // when ODIN_PLATFORM_SUBTARGET == .Android
