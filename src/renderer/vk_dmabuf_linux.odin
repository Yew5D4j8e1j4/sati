#+build linux
package renderer

import "core:c"
import "core:fmt"
import "core:sys/linux"
import "core:math"
import "core:strings"
import "core:sys/posix"
import "core:time"
import plat "../platform"
import vk "vendor:vulkan"

when ODIN_PLATFORM_SUBTARGET != .Android {

VK_Platform_Image :: VK_DMABUF_Image
VK_Platform_Buffer :: plat.DMABUF_Buffer
VK_Platform_Presenter :: plat.DMABUF_Presenter

VK_DMABUF_Plane :: struct {
	fd:     i32,
	offset: u32,
	stride: u32,
}

VK_DMABUF_Image :: struct {
	image:       vk.Image,
	memory:      vk.DeviceMemory,
	width:       u32,
	height:      u32,
	format:      vk.Format,
	modifier:    u64,
	planes:      [4]VK_DMABUF_Plane,
	plane_count: int,
	layout:      vk.ImageLayout,
}

// DRM fourcc codes (little-endian ASCII).
DRM_FORMAT_XRGB8888 :: u32('X') | (u32('R') << 8) | (u32('2') << 16) | (u32('4') << 24)
DRM_FORMAT_ARGB8888 :: u32('A') | (u32('R') << 8) | (u32('2') << 16) | (u32('4') << 24)
DRM_FORMAT_XBGR8888 :: u32('X') | (u32('B') << 8) | (u32('2') << 16) | (u32('4') << 24)
DRM_FORMAT_ABGR8888 :: u32('A') | (u32('B') << 8) | (u32('2') << 16) | (u32('4') << 24)
DRM_FORMAT_MOD_LINEAR :: u64(0)
DRM_FORMAT_MOD_INVALID :: u64(0x00ffffffffffffff)

// On hybrid iGPU + sleeping NVIDIA dGPU laptops, vkCreateInstance loads nvidia_icd.json
// which wakes the dGPU from PCI RTD3 D3cold (~2s stall) and keeps it awake until exit.
// When the caller explicitly asks for .Integrated and hasn't overridden VK_DRIVER_FILES /
// VK_ICD_FILENAMES, build a colon-separated list of non-NVIDIA, non-software ICD manifests.
@(private)
vk_igpu_driver_files :: proc(allocator := context.temp_allocator) -> (cstring, bool) {
	if posix.getenv("VK_DRIVER_FILES") != nil || posix.getenv("VK_ICD_FILENAMES") != nil {
		return nil, false
	}
	dirs := [2]cstring{"/usr/share/vulkan/icd.d", "/etc/vulkan/icd.d"}
	b: strings.Builder
	strings.builder_init(&b, allocator)
	count := 0
	for dir_path in dirs {
		d := posix.opendir(dir_path)
		if d == nil {continue}
		defer posix.closedir(d)
		for {
			ent := posix.readdir(d)
			if ent == nil {break}
			name := string(cstring(&ent.d_name[0]))
			if !strings.has_suffix(name, ".json") {continue}
			lower := strings.to_lower(name, allocator)
			if strings.contains(lower, "nvidia") || strings.contains(lower, "lvp") || strings.contains(lower, "swiftshader") {
				continue
			}
			if count > 0 {strings.write_byte(&b, ':')}
			strings.write_string(&b, string(dir_path))
			strings.write_byte(&b, '/')
			strings.write_string(&b, name)
			count += 1
		}
	}
	if count == 0 {return nil, false}
	return strings.to_cstring(&b) or_else nil, true
}

@(private)
vk_create_linux_igpu_instance :: proc(inst_ci: ^vk.InstanceCreateInfo) -> (vk.Instance, u32, bool) {
	igpu_icds, has_filter := vk_igpu_driver_files(context.temp_allocator)
	if !has_filter || igpu_icds == nil {return nil, 0, false}
	_ = posix.setenv("VK_DRIVER_FILES", igpu_icds, true)
	inst: vk.Instance
	inst_ok := vk.CreateInstance(inst_ci, nil, &inst) == .SUCCESS
	_ = posix.unsetenv("VK_DRIVER_FILES")
	if !inst_ok {return nil, 0, false}
	vk.load_proc_addresses_instance(inst)
	dev_count: u32
	if vk.EnumeratePhysicalDevices(inst, &dev_count, nil) != .SUCCESS || dev_count == 0 {
		vk.DestroyInstance(inst, nil)
		return nil, 0, false
	}
	return inst, dev_count, true
}

// Allocate a DMA-BUF-exportable VkImage (for zero-swapchain Wayland zwp_linux_dmabuf_v1).
vk_create_dmabuf_image :: proc(
	dev: ^VK_Device,
	width, height: u32,
	format: vk.Format,
	compositor_modifiers: []u64,
) -> (out: VK_DMABUF_Image, ok: bool) {
	if dev == nil || dev.device == nil || !dev.has_dmabuf_ext || width == 0 || height == 0 {
		return {}, false
	}
	for &p in out.planes {p.fd = -1}
	defer if !ok {vk_destroy_dmabuf_image(dev, &out)}

	usage := vk.ImageUsageFlags{.TRANSFER_DST, .TRANSFER_SRC, .COLOR_ATTACHMENT}

	valid_mods := make([dynamic]u64, 0, 8, context.temp_allocator)
	if !dev.is_discrete && dev.has_drm_mod && len(compositor_modifiers) > 0 {
		mod_props_list := vk.DrmFormatModifierPropertiesListEXT{
			sType = .DRM_FORMAT_MODIFIER_PROPERTIES_LIST_EXT,
		}
		fmt_props := vk.FormatProperties2{
			sType = .FORMAT_PROPERTIES_2,
			pNext = &mod_props_list,
		}
		vk.GetPhysicalDeviceFormatProperties2(dev.phys, format, &fmt_props)
		if mod_props_list.drmFormatModifierCount > 0 {
			props_arr := make([]vk.DrmFormatModifierPropertiesEXT, int(mod_props_list.drmFormatModifierCount), context.temp_allocator)
			mod_props_list.pDrmFormatModifierProperties = raw_data(props_arr)
			vk.GetPhysicalDeviceFormatProperties2(dev.phys, format, &fmt_props)
			req_feats := vk.FormatFeatureFlags{.TRANSFER_DST, .BLIT_DST}
			for cm in compositor_modifiers {
				if cm == DRM_FORMAT_MOD_INVALID {continue}
				for mp in props_arr {
					if mp.drmFormatModifier == cm &&
					   mp.drmFormatModifierPlaneCount >= 1 && mp.drmFormatModifierPlaneCount <= 4 &&
					   (mp.drmFormatModifierTilingFeatures & req_feats) == req_feats {
						append(&valid_mods, cm)
						break
					}
				}
			}
		}
	}

	ext_img_ci := vk.ExternalMemoryImageCreateInfo{
		sType       = .EXTERNAL_MEMORY_IMAGE_CREATE_INFO,
		handleTypes = {.DMA_BUF_EXT},
	}
	mod_list_ci := vk.ImageDrmFormatModifierListCreateInfoEXT{
		sType                  = .IMAGE_DRM_FORMAT_MODIFIER_LIST_CREATE_INFO_EXT,
		pNext                  = &ext_img_ci,
		drmFormatModifierCount = u32(len(valid_mods)),
		pDrmFormatModifiers    = len(valid_mods) > 0 ? raw_data(valid_mods) : nil,
	}

	use_mod_tiling := dev.has_drm_mod && len(valid_mods) > 0
	img_ci := vk.ImageCreateInfo{
		sType         = .IMAGE_CREATE_INFO,
		pNext         = use_mod_tiling ? rawptr(&mod_list_ci) : rawptr(&ext_img_ci),
		imageType     = .D2,
		format        = format,
		extent        = {width, height, 1},
		mipLevels     = 1,
		arrayLayers   = 1,
		samples       = {._1},
		tiling        = use_mod_tiling ? .DRM_FORMAT_MODIFIER_EXT : .LINEAR,
		usage         = usage,
		sharingMode   = .EXCLUSIVE,
		initialLayout = .UNDEFINED,
	}
	if vk.CreateImage(dev.device, &img_ci, nil, &out.image) != .SUCCESS {return {}, false}

	req: vk.MemoryRequirements
	vk.GetImageMemoryRequirements(dev.device, out.image, &req)
	mem_idx: u32
	found: bool
	if dev.is_discrete {
		mem_idx, found = vk_find_memory_type_excluding(dev, req.memoryTypeBits, {.HOST_VISIBLE}, {.DEVICE_LOCAL})
		if !found {
			mem_idx, found = vk_find_memory_type_excluding(dev, req.memoryTypeBits, {}, {.DEVICE_LOCAL})
		}
		if !found {
			mem_idx, found = vk_find_memory_type(dev, req.memoryTypeBits, {.DEVICE_LOCAL})
		}
	} else {
		mem_idx, found = vk_find_memory_type(dev, req.memoryTypeBits, {.DEVICE_LOCAL})
	}
	if !found {return {}, false}

	ded_ai := vk.MemoryDedicatedAllocateInfo{
		sType = .MEMORY_DEDICATED_ALLOCATE_INFO,
		image = out.image,
	}
	exp_ai := vk.ExportMemoryAllocateInfo{
		sType       = .EXPORT_MEMORY_ALLOCATE_INFO,
		pNext       = &ded_ai,
		handleTypes = {.DMA_BUF_EXT},
	}
	ai := vk.MemoryAllocateInfo{
		sType           = .MEMORY_ALLOCATE_INFO,
		pNext           = &exp_ai,
		allocationSize  = req.size,
		memoryTypeIndex = mem_idx,
	}
	if vk.AllocateMemory(dev.device, &ai, nil, &out.memory) != .SUCCESS {return {}, false}
	if vk.BindImageMemory(dev.device, out.image, out.memory, 0) != .SUCCESS {return {}, false}

	fd_info := vk.MemoryGetFdInfoKHR{
		sType      = .MEMORY_GET_FD_INFO_KHR,
		memory     = out.memory,
		handleType = {.DMA_BUF_EXT},
	}
	raw_fd: c.int = -1
	if vk.GetMemoryFdKHR(dev.device, &fd_info, &raw_fd) != .SUCCESS || raw_fd < 0 {
		return {}, false
	}

	if use_mod_tiling {
		mod_prop := vk.ImageDrmFormatModifierPropertiesEXT{
			sType = .IMAGE_DRM_FORMAT_MODIFIER_PROPERTIES_EXT,
		}
		if vk.GetImageDrmFormatModifierPropertiesEXT(dev.device, out.image, &mod_prop) != .SUCCESS {
			_ = posix.close(posix.FD(raw_fd))
			return {}, false
		}
		out.modifier = mod_prop.drmFormatModifier

		mod_props_list := vk.DrmFormatModifierPropertiesListEXT{
			sType = .DRM_FORMAT_MODIFIER_PROPERTIES_LIST_EXT,
		}
		fmt_props := vk.FormatProperties2{sType = .FORMAT_PROPERTIES_2, pNext = &mod_props_list}
		vk.GetPhysicalDeviceFormatProperties2(dev.phys, format, &fmt_props)
		plane_count := 1
		if mod_props_list.drmFormatModifierCount > 0 {
			props_arr := make([]vk.DrmFormatModifierPropertiesEXT, int(mod_props_list.drmFormatModifierCount), context.temp_allocator)
			mod_props_list.pDrmFormatModifierProperties = raw_data(props_arr)
			vk.GetPhysicalDeviceFormatProperties2(dev.phys, format, &fmt_props)
			for mp in props_arr {
				if mp.drmFormatModifier == out.modifier {
					plane_count = clamp(int(mp.drmFormatModifierPlaneCount), 1, 4)
					break
				}
			}
		}
		plane_aspects := [4]vk.ImageAspectFlags{
			{.MEMORY_PLANE_0_EXT},
			{.MEMORY_PLANE_1_EXT},
			{.MEMORY_PLANE_2_EXT},
			{.MEMORY_PLANE_3_EXT},
		}
		out.plane_count = plane_count
		for i in 0 ..< plane_count {
			sub := vk.ImageSubresource{aspectMask = plane_aspects[i]}
			sl: vk.SubresourceLayout
			vk.GetImageSubresourceLayout(dev.device, out.image, &sub, &sl)
			out.planes[i] = {
				fd     = i32(raw_fd),
				offset = u32(sl.offset),
				stride = u32(sl.rowPitch),
			}
		}
	} else {
		out.modifier = DRM_FORMAT_MOD_LINEAR
		out.plane_count = 1
		sub := vk.ImageSubresource{aspectMask = {.COLOR}}
		sl: vk.SubresourceLayout
		vk.GetImageSubresourceLayout(dev.device, out.image, &sub, &sl)
		out.planes[0] = {
			fd     = i32(raw_fd),
			offset = u32(sl.offset),
			stride = u32(sl.rowPitch),
		}
	}

	out.width = width
	out.height = height
	out.format = format
	out.layout = .UNDEFINED
	ok = true
	return out, true
}

vk_destroy_dmabuf_image :: proc(dev: ^VK_Device, img: ^VK_DMABUF_Image) {
	if img == nil {return}
	if img.planes[0].fd >= 0 {
		_ = posix.close(posix.FD(img.planes[0].fd))
	}
	if dev != nil && dev.device != nil {
		if img.image != 0 {vk.DestroyImage(dev.device, img.image, nil)}
		if img.memory != 0 {vk.FreeMemory(dev.device, img.memory, nil)}
	}
	img^ = {}
	for &p in img.planes {p.fd = -1}
}

vk_create_syncobj_timeline :: proc(dev: ^VK_Device) -> (sem: vk.Semaphore, fd: i32, ok: bool) {
	if dev == nil || dev.device == nil || !dev.has_explicit_sync {return 0, -1, false}
	exp_ci := vk.ExportSemaphoreCreateInfo{
		sType       = .EXPORT_SEMAPHORE_CREATE_INFO,
		handleTypes = {.OPAQUE_FD},
	}
	type_ci := vk.SemaphoreTypeCreateInfo{
		sType         = .SEMAPHORE_TYPE_CREATE_INFO,
		pNext         = &exp_ci,
		semaphoreType = .TIMELINE,
		initialValue  = 0,
	}
	ci := vk.SemaphoreCreateInfo{
		sType = .SEMAPHORE_CREATE_INFO,
		pNext = &type_ci,
	}
	if vk.CreateSemaphore(dev.device, &ci, nil, &sem) != .SUCCESS {return 0, -1, false}
	get_fd := vk.SemaphoreGetFdInfoKHR{
		sType      = .SEMAPHORE_GET_FD_INFO_KHR,
		semaphore  = sem,
		handleType = {.OPAQUE_FD},
	}
	raw_fd: c.int = -1
	if vk.GetSemaphoreFdKHR(dev.device, &get_fd, &raw_fd) != .SUCCESS || raw_fd < 0 {
		vk.DestroySemaphore(dev.device, sem, nil)
		return 0, -1, false
	}
	return sem, i32(raw_fd), true
}

@(private)
vk_create_dmabuf_write_semaphore :: proc(dev: ^VK_Device) -> vk.Semaphore {
	export_info := vk.ExportSemaphoreCreateInfo{
		sType = .EXPORT_SEMAPHORE_CREATE_INFO, handleTypes = {.SYNC_FD},
	}
	info := vk.SemaphoreCreateInfo{sType = .SEMAPHORE_CREATE_INFO, pNext = &export_info}
	sem: vk.Semaphore
	if vk.CreateSemaphore(dev.device, &info, nil, &sem) != .SUCCESS {return 0}
	return sem
}

@(private)
vk_dmabuf_import_write_fence :: proc(dev: ^VK_Device, slot: ^VK_DMABUF_Slot) -> bool {
	info := vk.SemaphoreGetFdInfoKHR{
		sType = .SEMAPHORE_GET_FD_INFO_KHR, semaphore = slot.write_sem, handleType = {.SYNC_FD},
	}
	fd: c.int = -1
	if vk.GetSemaphoreFdKHR(dev.device, &info, &fd) != .SUCCESS {return false}
	// Vulkan represents an already-signaled SYNC_FD with -1.
	if fd == -1 {return true}
	defer _ = posix.close(posix.FD(fd))

	// Linux dma-buf.h: _IOW('b', 3, struct dma_buf_import_sync_file).
	// All exported planes of this image share the same DMA-BUF file.
	DMA_BUF_IOCTL_IMPORT_SYNC_FILE :: u32(0x40086203)
	DMA_BUF_SYNC_WRITE :: u32(2)
	fence := struct {flags: u32, fd: i32}{DMA_BUF_SYNC_WRITE, i32(fd)}
	return linux.ioctl(linux.Fd(slot.dmabuf.planes[0].fd), DMA_BUF_IOCTL_IMPORT_SYNC_FILE, uintptr(&fence)) == 0
}

@(private)
vk_dmabuf_finish_write :: proc(p: ^VK_Painter, slot: ^VK_DMABUF_Slot, submitted: u64, signaled_extra: bool, index, damage_count: int) -> bool {
	waiter := p.dmabuf_waiter
	completed: u64
	if p.dmabuf_trace {
		_ = vk.GetSemaphoreCounterValue(waiter.device, waiter.completed, &completed)
	}
	if slot.explicit_sync {
		if p.dmabuf_trace {fmt.eprintf("dmabuf slot=%d submit=%d completed=%d damage=%d handoff=syncobj\n", index, submitted, completed, damage_count)}
		return true
	}
	if signaled_extra && vk_dmabuf_import_write_fence(&p.shared.dev, slot) {
		if p.dmabuf_trace {fmt.eprintf("dmabuf slot=%d submit=%d completed=%d damage=%d handoff=sync-file\n", index, submitted, completed, damage_count)}
		return true
	}
	if signaled_extra {p.dmabuf_sync_file_failed = true}

	// Without a fence the compositor can consume, publish only after this
	// submission completes. wl_buffer.release covers reuse, not producer writes.
	point := submitted
	info := vk.SemaphoreWaitInfo{
		sType = .SEMAPHORE_WAIT_INFO, semaphoreCount = 1,
		pSemaphores = &waiter.completed, pValues = &point,
	}
	if vk.WaitSemaphores(waiter.device, &info, max(u64)) != .SUCCESS {return false}
	if p.dmabuf_trace {fmt.eprintf("dmabuf slot=%d submit=%d completed_before_wait=%d damage=%d handoff=wait\n", index, submitted, completed, damage_count)}
	return true
}
vk_render_dmabuf :: proc(
	p: ^VK_Painter,
	frame: ^Paint_Frame,
	glyphs: Glyph_Rasterizer,
	images: Image_Resolver,
	presenter: plat.DMABUF_Presenter,
	reveal_window := false,
) -> Render_Result {
	if p == nil || !p.ready || frame == nil || presenter.ready == nil || presenter.import_buffer == nil {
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
	t_ready := time.tick_now()
	chosen, ready := vk_dmabuf_pick_slot(p, presenter)
	if !ready {return .Failed}
	if chosen < 0 {return .Swapchain_Busy}
	slot := &p.slots[chosen]
	p.last_acquire_us = f64(time.tick_since(t_ready)) / 1000.0
	if !vk_collect_frame(p, frame, w, h, glyphs, images) {return .Failed}
	t_hash := time.tick_now()
	has_damage, full_damage := vk_compute_dirty_rects(p, frame, w, h)
	p.last_dirty_hash_us = f64(time.tick_since(t_hash)) / 1000.0
	if !has_damage && !reveal_window {
		if presenter.commit_noop != nil {presenter.commit_noop(presenter.data)}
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

	t_acq := time.tick_now()

	if !slot.explicit_sync && slot.wl_buf == 0 && p.dmabuf_waiter.explicit_sync &&
	   presenter.import_timeline != nil {
		acq_sem, acq_fd, acq_ok := vk_create_syncobj_timeline(&p.shared.dev)
		rel_sem, rel_fd, rel_ok := vk_create_syncobj_timeline(&p.shared.dev)
		if acq_ok && rel_ok {
			wl_acq, ok_a := presenter.import_timeline(presenter.data, acq_fd)
			wl_rel, ok_r := presenter.import_timeline(presenter.data, rel_fd)
			posix.close(posix.FD(acq_fd))
			posix.close(posix.FD(rel_fd))
			if ok_a && ok_r {
				slot.acq_sem = acq_sem
				slot.rel_sem = rel_sem
				slot.wl_acq_tl = wl_acq
				slot.wl_rel_tl = wl_rel
				slot.explicit_sync = true
			} else {
				if ok_a && presenter.destroy_timeline != nil {presenter.destroy_timeline(presenter.data, wl_acq)}
				if ok_r && presenter.destroy_timeline != nil {presenter.destroy_timeline(presenter.data, wl_rel)}
				vk.DestroySemaphore(p.shared.dev.device, acq_sem, nil)
				vk.DestroySemaphore(p.shared.dev.device, rel_sem, nil)
			}
		} else {
			if acq_ok {posix.close(posix.FD(acq_fd)); vk.DestroySemaphore(p.shared.dev.device, acq_sem, nil)}
			if rel_ok {posix.close(posix.FD(rel_fd)); vk.DestroySemaphore(p.shared.dev.device, rel_sem, nil)}
		}
	}

	if slot.wl_buf == 0 || w > slot.width || h > slot.height {
		if slot.wl_buf != 0 {
			presenter.destroy_buffer(presenter.data, slot.wl_buf)
			slot.wl_buf = 0
		}
		vk_destroy_dmabuf_image(&p.shared.dev, &slot.dmabuf)
		sw := vk_align_headroom(w)
		sh := vk_align_headroom(h)
		mods := presenter.modifiers_for_format(presenter.data, p.drm_format)
		dimg, dok := vk_create_dmabuf_image(&p.shared.dev, sw, sh, p.dmabuf_vk_format, mods)
		if !dok {return .Failed}
		desc := plat.DMABUF_Buffer_Desc{
			width       = i32(sw),
			height      = i32(sh),
			drm_format  = p.drm_format,
			modifier    = dimg.modifier,
			plane_count = dimg.plane_count,
		}
		for pi in 0 ..< dimg.plane_count {
			desc.planes[pi] = {fd = dimg.planes[pi].fd, offset = dimg.planes[pi].offset, stride = dimg.planes[pi].stride}
		}
		wl_buf, iok := presenter.import_buffer(presenter.data, desc)
		if !iok {
			vk_destroy_dmabuf_image(&p.shared.dev, &dimg)
			return .Failed
		}
		slot.dmabuf = dimg
		slot.wl_buf = wl_buf
		slot.width = sw
		slot.height = sh
		slot.needs_full_blit = true
		clear(&slot.stale_rects)
	}

	p.last_acquire_us += f64(time.tick_since(t_acq)) / 1000.0
	t_sub := time.tick_now()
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
	submitted := p.dmabuf_submitted + 1
	semaphores := [2]vk.Semaphore{p.dmabuf_waiter.completed, slot.acq_sem}
	points := [2]u64{submitted, slot.acq_pt + 1}
	count := slot.explicit_sync ? u32(2) : u32(1)
	if !slot.explicit_sync && p.shared.dev.has_sync_file && !p.dmabuf_sync_file_failed {
		if slot.write_sem == 0 {slot.write_sem = vk_create_dmabuf_write_semaphore(&p.shared.dev)}
		if slot.write_sem != 0 {
			semaphores[1] = slot.write_sem
			points[1] = 0 // The write fence semaphore is binary.
			count = 2
		} else {
			p.dmabuf_sync_file_failed = true
		}
	}
	tl_si := vk.TimelineSemaphoreSubmitInfo{
		sType = .TIMELINE_SEMAPHORE_SUBMIT_INFO,
		signalSemaphoreValueCount = count, pSignalSemaphoreValues = raw_data(points[:]),
	}
	si := vk.SubmitInfo{
		sType = .SUBMIT_INFO, pNext = &tl_si, commandBufferCount = 1, pCommandBuffers = &slot.cmd,
		signalSemaphoreCount = count, pSignalSemaphores = raw_data(semaphores[:]),
	}
	sync_pts: plat.Sync_Points
	if slot.explicit_sync {
		sync_pts = {
			acquire_timeline = slot.wl_acq_tl, acquire_point = points[1],
			release_timeline = slot.wl_rel_tl, release_point = slot.rel_pt + 1,
		}
	}
	if vk.QueueSubmit(p.shared.dev.queue, 1, &si, 0) != .SUCCESS {return .Failed}
	p.dmabuf_submitted = submitted
	slot.gpu_point = submitted
	if slot.explicit_sync {slot.acq_pt = points[1]}
	if !vk_dmabuf_finish_write(p, slot, submitted, count == 2, chosen, len(p.damage_rects)) {return .Failed}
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
	t_pres := time.tick_now()
	pres_res := presenter.present_buffer(presenter.data, slot.wl_buf, i32(w), i32(h), p.damage_rects[:], sync_pts)
	p.last_present_us = f64(time.tick_since(t_pres)) / 1000.0
	switch pres_res {
	case .Presented:
		slot.rel_pt = sync_pts.release_point
		vk_commit_damage_state(p, w, h)
		return .Presented
	case .Skipped_Transient: return .Skipped_Transient
	case .Busy:              return .Swapchain_Busy
	case .Failed:            return .Failed
	}
	return .Presented
}

}
