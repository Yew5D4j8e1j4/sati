#+build windows
package renderer

import "core:math"
import win32 "core:sys/windows"
import "core:time"
import plat "../platform"
import vk "vendor:vulkan"

VK_DMABUF_Readiness :: struct {}

VK_Platform_Image :: VK_Win32_Shared_Image
VK_Platform_Buffer :: plat.Win32_GPU_Buffer
VK_Platform_Presenter :: plat.Win32_DComp_Presenter

VK_Win32_Shared_Image :: struct {
	image:  vk.Image,
	memory: vk.DeviceMemory,
	width:  u32,
	height: u32,
	format: vk.Format,
	layout: vk.ImageLayout,
}

// Import a D3D11 shared NT-handle texture (ID3D11Texture2D with SHARED_NTHANDLE) into Vulkan.
// Mirrors Linux's DMA-BUF image sharing without any swapchain.
vk_import_win32_d3d11_image :: proc(
	dev: ^VK_Device,
	nt_handle: rawptr,
	width, height: u32,
	format: vk.Format,
) -> (out: VK_Win32_Shared_Image, ok: bool) {
	if dev == nil || dev.device == nil || !dev.has_win32_ext_mem || nt_handle == nil || width == 0 || height == 0 {
		return {}, false
	}
	defer if !ok {vk_destroy_win32_image(dev, &out)}

	ext_ci := vk.ExternalMemoryImageCreateInfo{
		sType       = .EXTERNAL_MEMORY_IMAGE_CREATE_INFO,
		handleTypes = {.D3D11_TEXTURE},
	}
	img_ci := vk.ImageCreateInfo{
		sType         = .IMAGE_CREATE_INFO,
		pNext         = &ext_ci,
		imageType     = .D2,
		format        = format,
		extent        = {width, height, 1},
		mipLevels     = 1,
		arrayLayers   = 1,
		samples       = {._1},
		tiling        = .OPTIMAL,
		usage         = {.TRANSFER_DST, .TRANSFER_SRC, .COLOR_ATTACHMENT},
		sharingMode   = .EXCLUSIVE,
		initialLayout = .UNDEFINED,
	}
	if vk.CreateImage(dev.device, &img_ci, nil, &out.image) != .SUCCESS {
		return {}, false
	}

	req: vk.MemoryRequirements
	vk.GetImageMemoryRequirements(dev.device, out.image, &req)

	hprops := vk.MemoryWin32HandlePropertiesKHR{
		sType = .MEMORY_WIN32_HANDLE_PROPERTIES_KHR,
	}
	if vk.GetMemoryWin32HandlePropertiesKHR(dev.device, {.D3D11_TEXTURE}, vk.HANDLE(nt_handle), &hprops) != .SUCCESS {
		return {}, false
	}
	valid_bits := req.memoryTypeBits & hprops.memoryTypeBits
	mem_idx, found := vk_find_memory_type(dev, valid_bits, {.DEVICE_LOCAL})
	if !found {
		mem_idx, found = vk_find_memory_type(dev, valid_bits, {})
	}
	if !found {return {}, false}

	ded_ai := vk.MemoryDedicatedAllocateInfo{
		sType = .MEMORY_DEDICATED_ALLOCATE_INFO,
		image = out.image,
	}
	imp_ai := vk.ImportMemoryWin32HandleInfoKHR{
		sType      = .IMPORT_MEMORY_WIN32_HANDLE_INFO_KHR,
		pNext      = &ded_ai,
		handleType = {.D3D11_TEXTURE},
		handle     = vk.HANDLE(nt_handle),
	}
	ai := vk.MemoryAllocateInfo{
		sType           = .MEMORY_ALLOCATE_INFO,
		pNext           = &imp_ai,
		allocationSize  = req.size,
		memoryTypeIndex = mem_idx,
	}
	if vk.AllocateMemory(dev.device, &ai, nil, &out.memory) != .SUCCESS {
		return {}, false
	}
	if vk.BindImageMemory(dev.device, out.image, out.memory, 0) != .SUCCESS {
		return {}, false
	}

	out.width = width
	out.height = height
	out.format = format
	out.layout = .UNDEFINED
	ok = true
	return out, true
}

vk_destroy_win32_image :: proc(dev: ^VK_Device, img: ^VK_Win32_Shared_Image) {
	if img == nil {return}
	if dev != nil && dev.device != nil {
		if img.image != 0 {vk.DestroyImage(dev.device, img.image, nil)}
		if img.memory != 0 {vk.FreeMemory(dev.device, img.memory, nil)}
	}
	img^ = {}
}

// Import a shared ID3D11Fence NT handle into a Vulkan 1.2 timeline semaphore for GPU-GPU sync.
vk_import_win32_fence_semaphore :: proc(dev: ^VK_Device, nt_handle: rawptr) -> (vk.Semaphore, bool) {
	if dev == nil || dev.device == nil || !dev.has_win32_ext_sem || nt_handle == nil {
		return 0, false
	}
	type_ci := vk.SemaphoreTypeCreateInfo{
		sType         = .SEMAPHORE_TYPE_CREATE_INFO,
		semaphoreType = .TIMELINE,
		initialValue  = 0,
	}
	ci := vk.SemaphoreCreateInfo{
		sType = .SEMAPHORE_CREATE_INFO,
		pNext = &type_ci,
	}
	sem: vk.Semaphore
	if vk.CreateSemaphore(dev.device, &ci, nil, &sem) != .SUCCESS {
		return 0, false
	}
	imp := vk.ImportSemaphoreWin32HandleInfoKHR{
		sType      = .IMPORT_SEMAPHORE_WIN32_HANDLE_INFO_KHR,
		semaphore  = sem,
		handleType = {.D3D12_FENCE},
		handle     = vk.HANDLE(nt_handle),
	}
	if vk.ImportSemaphoreWin32HandleKHR(dev.device, &imp) != .SUCCESS {
		vk.DestroySemaphore(dev.device, sem, nil)
		return 0, false
	}
	return sem, true
}

// Zero-swapchain Windows 11 DirectComposition present (5-slot ring, 256px headroom,
// partial vkCmdBlitImage, IDCompositionTexture::SetSourceRect crop,
// IDCompositionDynamicTexture dirty rects, and ID3D11Fence GPU-GPU sync).
vk_render_win32_dcomp :: proc(
	p: ^VK_Painter,
	frame: ^Paint_Frame,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
	presenter: plat.Win32_DComp_Presenter,
	reveal_window := false,
) -> Render_Result {
	if p == nil || !p.ready || frame == nil || presenter.ready == nil || presenter.create_shared_buffer == nil {
		return .Failed
	}
	if !presenter.ready(presenter.data) {return .Swapchain_Busy}
	p.presenter_bound = presenter

	scale := frame.pixel_density > 0 ? frame.pixel_density : 1.0
	w := u32(max(int(math.round(f64(frame.viewport.x * scale))), 1))
	h := u32(max(int(math.round(f64(frame.viewport.y * scale))), 1))

	p.last_dirty_hash_us = 0
	p.last_acquire_us = 0
	p.last_submit_us = 0
	p.last_present_us = 0
	p.last_damage_pct = 0
	p.last_paint_clip_pct = 0
	p.last_full_paint = false
	if !vk_collect_frame(p, frame, w, h, glyphs, images) {return .Failed}
	t_hash := time.tick_now()
	has_damage, full_damage := vk_compute_dirty_rects(p, frame, w, h)
	p.last_dirty_hash_us = f64(time.tick_since(t_hash)) / 1000.0
	if !has_damage && !reveal_window {
		return .Unchanged
	}
	if !has_damage && reveal_window {
		append(&p.damage_rects, plat.Damage_Rect{0, 0, int(w), int(h)})
		full_damage = true
	}
	total_px := f64(w) * f64(h)
	dmg_px: f64
	for rc in p.damage_rects {
		dmg_px += f64(max(0, rc.right - rc.left) * max(0, rc.bottom - rc.top))
	}
	p.last_damage_pct = total_px > 0 ? (dmg_px * 100.0 / total_px) : 0
	p.last_full_paint = full_damage

	// Lazily initialize shared acquire timeline semaphore once per painter.
	if !p.win32_acq_init && p.shared.dev.has_win32_ext_sem && presenter.create_acquire_fence != nil {
		p.win32_acq_init = true
		if fh, fok := presenter.create_acquire_fence(presenter.data); fok && fh != nil {
			sem, sok := vk_import_win32_fence_semaphore(&p.shared.dev, fh)
			win32.CloseHandle(win32.HANDLE(fh))
			if sok {
				p.win32_acq_sem = sem
			}
		}
	}

	t_acq := time.tick_now()
	chosen := -1
	start_idx := p.win32_last_slot >= 0 ? (p.win32_last_slot + 1) % VK_DMABUF_RING_SLOTS : 0
	for k in 0 ..< VK_DMABUF_RING_SLOTS {
		i := (start_idx + k) % VK_DMABUF_RING_SLOTS
		// Never reuse the currently displayed front slot: on cross-adapter dGPU,
		// GetAvailableFence can report ready before DWM swaps, and re-submitting the
		// exact same IDCompositionTexture* causes DWM to skip recompositing.
		if i == p.win32_last_slot {continue}
		s := &p.slots[i]
		if s.wl_buf != 0 && presenter.buffer_busy(presenter.data, s.wl_buf) {
			continue
		}
		if !s.in_flight || vk.GetFenceStatus(p.shared.dev.device, s.fence) == .SUCCESS {
			chosen = i
			break
		}
		if chosen < 0 {chosen = i}
	}
	if chosen < 0 && presenter.wait_any_buffer != nil {
		if presenter.wait_any_buffer(presenter.data, 50) {
			for k in 0 ..< VK_DMABUF_RING_SLOTS {
				i := (start_idx + k) % VK_DMABUF_RING_SLOTS
				if i == p.win32_last_slot {continue}
				s := &p.slots[i]
				if s.wl_buf == 0 || !presenter.buffer_busy(presenter.data, s.wl_buf) {
					chosen = i
					break
				}
			}
		}
	}
	if chosen < 0 {return .Swapchain_Busy}
	slot := &p.slots[chosen]

	if slot.in_flight {
		_ = vk.WaitForFences(p.shared.dev.device, 1, &slot.fence, true, max(u64))
		slot.in_flight = false
	}

	// Reallocate ONLY this slot if the window grew past its 256px headroom.
	if slot.wl_buf == 0 || w > slot.width || h > slot.height {
		if slot.wl_buf != 0 {
			presenter.destroy_shared_buffer(presenter.data, slot.wl_buf)
			slot.wl_buf = 0
		}
		vk_destroy_win32_image(&p.shared.dev, &slot.dmabuf)
		sw := vk_align_headroom(w)
		sh := vk_align_headroom(h)
		info, cok := presenter.create_shared_buffer(presenter.data, sw, sh)
		if !cok || info.nt_handle == nil {return .Failed}
		wimg, iok := vk_import_win32_d3d11_image(&p.shared.dev, info.nt_handle, sw, sh, p.dmabuf_vk_format)
		win32.CloseHandle(win32.HANDLE(info.nt_handle))
		if !iok {
			presenter.destroy_shared_buffer(presenter.data, info.handle)
			return .Failed
		}
		slot.dmabuf = wimg
		slot.wl_buf = info.handle
		slot.width = sw
		slot.height = sh
		slot.needs_full_blit = true
		clear(&slot.stale_rects)
	}

	p.last_acquire_us = f64(time.tick_since(t_acq)) / 1000.0
	t_sub := time.tick_now()
	_ = vk.ResetFences(p.shared.dev.device, 1, &slot.fence)
	_ = vk.ResetCommandBuffer(slot.cmd, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(slot.cmd, &bi) != .SUCCESS {return .Failed}

	if !vk_record_collected_frame(p, &slot.res, slot.cmd, frame, w, h) {
		_ = vk.EndCommandBuffer(slot.cmd)
		return .Failed
	}

	need_full := vk_build_slot_blits(p, slot, w, h, full_damage)
	blit_px: f64
	for b in p.blit_scratch {
		blit_px += f64(max(i32(0), b.dstOffsets[1].x - b.dstOffsets[0].x) * max(i32(0), b.dstOffsets[1].y - b.dstOffsets[0].y))
	}
	p.last_paint_clip_pct = total_px > 0 ? (blit_px * 100.0 / total_px) : 0
	p.last_full_paint = need_full

	vk_cmd_transition_image(slot.cmd, p.output_image.handle, .GENERAL, .TRANSFER_SRC_OPTIMAL, {.SHADER_WRITE}, {.TRANSFER_READ}, {.COMPUTE_SHADER}, {.TRANSFER})
	vk_cmd_transition_image(slot.cmd, slot.dmabuf.image, slot.dmabuf.layout, .TRANSFER_DST_OPTIMAL, {}, {.TRANSFER_WRITE}, {.TOP_OF_PIPE}, {.TRANSFER})
	vk.CmdBlitImage(slot.cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, slot.dmabuf.image, .TRANSFER_DST_OPTIMAL, u32(len(p.blit_scratch)), raw_data(p.blit_scratch), .NEAREST)
	vk_cmd_transition_image(slot.cmd, p.output_image.handle, .TRANSFER_SRC_OPTIMAL, .GENERAL, {.TRANSFER_READ}, {.SHADER_WRITE, .SHADER_READ}, {.TRANSFER}, {.COMPUTE_SHADER})
	vk_cmd_transition_image(slot.cmd, slot.dmabuf.image, .TRANSFER_DST_OPTIMAL, .GENERAL, {.TRANSFER_WRITE}, {.MEMORY_READ}, {.TRANSFER}, {.BOTTOM_OF_PIPE})
	slot.dmabuf.layout = .GENERAL

	if vk.EndCommandBuffer(slot.cmd) != .SUCCESS {return .Failed}

	si := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &slot.cmd}
	tl_si: vk.TimelineSemaphoreSubmitInfo
	acq_val: u64 = 0
	if p.win32_acq_sem != 0 {
		p.win32_acq_pt += 1
		acq_val = p.win32_acq_pt
		tl_si = {
			sType                     = .TIMELINE_SEMAPHORE_SUBMIT_INFO,
			signalSemaphoreValueCount = 1,
			pSignalSemaphoreValues    = &acq_val,
		}
		si.pNext = &tl_si
		si.signalSemaphoreCount = 1
		si.pSignalSemaphores = &p.win32_acq_sem
	}
	if vk.QueueSubmit(p.shared.dev.queue, 1, &si, slot.fence) != .SUCCESS {return .Failed}
	slot.in_flight = true
	if p.win32_acq_sem == 0 {
		// Fallback when VK_KHR_external_semaphore_win32 is unavailable: wait for blit before DComp::Commit.
		_ = vk.WaitForFences(p.shared.dev.device, 1, &slot.fence, true, max(u64))
		slot.in_flight = false
	}
	p.last_submit_us = f64(time.tick_since(t_sub)) / 1000.0

	slot.needs_full_blit = false
	slot.last_active_w = w
	slot.last_active_h = h
	clear(&slot.stale_rects)
	for i in 0 ..< VK_DMABUF_RING_SLOTS {
		if i == chosen {continue}
		other := &p.slots[i]
		if full_damage || other.needs_full_blit || len(other.stale_rects) + len(p.damage_rects) > 32 {
			other.needs_full_blit = true
			clear(&other.stale_rects)
		} else {
			for r in p.damage_rects {append(&other.stale_rects, r)}
		}
	}
	vk_commit_damage_state(p, w, h)

	t_pres := time.tick_now()
	pres_res := presenter.present_buffer(presenter.data, slot.wl_buf, w, h, p.damage_rects[:], acq_val, reveal_window)
	p.last_present_us = f64(time.tick_since(t_pres)) / 1000.0
	if pres_res == .Presented {
		p.win32_last_slot = chosen
	}
	switch pres_res {
	case .Presented:         return .Presented
	case .Skipped_Transient: return .Skipped_Transient
	case .Busy:              return .Swapchain_Busy
	case .Failed:            return .Failed
	}
	return .Presented
}
