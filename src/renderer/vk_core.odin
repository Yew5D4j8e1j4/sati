#+build linux, windows
package renderer

import "core:dynlib"
import "core:mem"
import vk "vendor:vulkan"

VK_GPU_Preference :: enum {
	Default,
	Integrated,
	Discrete,
}

VK_Device :: struct {
	allocator:         mem.Allocator,
	lib:               dynlib.Library,
	instance:          vk.Instance,
	phys:              vk.PhysicalDevice,
	device:            vk.Device,
	queue:             vk.Queue,
	queue_family:      u32,
	cmd_pool:          vk.CommandPool,
	mem_props:         vk.PhysicalDeviceMemoryProperties,
	has_drm_mod:       bool,
	has_dmabuf_ext:    bool,
	has_explicit_sync: bool,
	has_sync_file:     bool,
	has_win32_ext_mem: bool,
	has_win32_ext_sem: bool,
	device_luid:       [8]u8,
	device_luid_valid: bool,
	is_discrete:       bool,
	device_name:       [256]u8,
	device_name_len:   int,
}

VK_Buffer :: struct {
	handle: vk.Buffer,
	memory: vk.DeviceMemory,
	size:   vk.DeviceSize,
	mapped: rawptr,
}

VK_Image :: struct {
	handle: vk.Image,
	view:   vk.ImageView,
	memory: vk.DeviceMemory,
	width:  u32,
	height: u32,
	format: vk.Format,
	layout: vk.ImageLayout,
}

@(private)
vk_cached_lib: dynlib.Library

vk_device_init :: proc(pref: VK_GPU_Preference = .Integrated, allocator := context.allocator) -> (dev: VK_Device, ok: bool) {
	dev.allocator = allocator
	if vk_cached_lib == nil {
		when ODIN_OS == .Windows {
			lib, lib_ok := dynlib.load_library("vulkan-1.dll")
		} else when ODIN_PLATFORM_SUBTARGET == .Android {
			lib, lib_ok := dynlib.load_library("libvulkan.so")
		} else {
			lib, lib_ok := dynlib.load_library("libvulkan.so.1")
		}
		if !lib_ok {return}
		vk_cached_lib = lib
	}
	lib := vk_cached_lib
	dev.lib = lib
	defer if !ok {vk_device_destroy(&dev)}

	get_proc, sym_ok := dynlib.symbol_address(lib, "vkGetInstanceProcAddr")
	if !sym_ok || get_proc == nil {return}
	vk.load_proc_addresses_global(get_proc)

	app_info := vk.ApplicationInfo{
		sType              = .APPLICATION_INFO,
		pApplicationName   = "Sati",
		applicationVersion = vk.MAKE_VERSION(0, 1, 0),
		pEngineName        = "Sati",
		engineVersion      = vk.MAKE_VERSION(0, 1, 0),
		apiVersion         = vk.API_VERSION_1_1 when ODIN_PLATFORM_SUBTARGET == .Android else vk.API_VERSION_1_2,
	}
	inst_ci := vk.InstanceCreateInfo{
		sType            = .INSTANCE_CREATE_INFO,
		pApplicationInfo = &app_info,
	}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_inst_exts := [2]cstring{"VK_KHR_surface", "VK_KHR_android_surface"}
		inst_ci.enabledExtensionCount = len(android_inst_exts)
		inst_ci.ppEnabledExtensionNames = raw_data(android_inst_exts[:])
	}

	dev_count: u32
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		if pref == .Integrated {
			if inst, cnt, iok := vk_create_linux_igpu_instance(&inst_ci); iok {
				dev.instance = inst
				dev_count = cnt
			}
		}
	}
	when ODIN_OS == .Windows {
		if pref == .Integrated && !vk_create_windows_integrated_instance(&inst_ci, &dev.instance, &dev_count) {return}
	}
	if dev.instance == nil {
		if vk.CreateInstance(&inst_ci, nil, &dev.instance) != .SUCCESS {return}
		vk.load_proc_addresses_instance(dev.instance)
		if vk.EnumeratePhysicalDevices(dev.instance, &dev_count, nil) != .SUCCESS || dev_count == 0 {return}
	}
	phys_list := make([]vk.PhysicalDevice, int(dev_count), context.temp_allocator)
	if vk.EnumeratePhysicalDevices(dev.instance, &dev_count, raw_data(phys_list)) != .SUCCESS {
		return
	}

	best_phys: vk.PhysicalDevice
	best_family: u32
	best_score := -1
	best_props: vk.PhysicalDeviceProperties

	for p in phys_list {
		props: vk.PhysicalDeviceProperties
		vk.GetPhysicalDeviceProperties(p, &props)
		when ODIN_OS == .Windows {
			if pref == .Integrated && props.deviceType != .INTEGRATED_GPU {continue}
		}

		qf_count: u32
		vk.GetPhysicalDeviceQueueFamilyProperties(p, &qf_count, nil)
		if qf_count == 0 {continue}
		qfs := make([]vk.QueueFamilyProperties, int(qf_count), context.temp_allocator)
		vk.GetPhysicalDeviceQueueFamilyProperties(p, &qf_count, raw_data(qfs))

		fam := -1
		for qf, idx in qfs {
			if .GRAPHICS in qf.queueFlags && .COMPUTE in qf.queueFlags && .TRANSFER in qf.queueFlags {
				fam = idx
				break
			}
		}
		if fam < 0 {continue}

		score := 10
		switch pref {
		case .Integrated:
			if props.deviceType == .INTEGRATED_GPU {score = 100}
			else if props.deviceType == .DISCRETE_GPU {score = 50}
		case .Discrete:
			if props.deviceType == .DISCRETE_GPU {score = 100}
			else if props.deviceType == .INTEGRATED_GPU {score = 50}
		case .Default:
			if props.deviceType == .INTEGRATED_GPU {score = 80}
			else if props.deviceType == .DISCRETE_GPU {score = 90}
		}
		if score > best_score {
			best_score = score
			best_phys = p
			best_family = u32(fam)
			best_props = props
		}
	}
	if best_phys == nil {return}

	dev.phys = best_phys
	dev.queue_family = best_family
	dev.is_discrete = best_props.deviceType == .DISCRETE_GPU
	vk.GetPhysicalDeviceMemoryProperties(dev.phys, &dev.mem_props)
	for b, i in best_props.deviceName {
		if b == 0 {break}
		dev.device_name[i] = b
		dev.device_name_len = i + 1
	}

	ext_count: u32
	_ = vk.EnumerateDeviceExtensionProperties(dev.phys, nil, &ext_count, nil)
	exts := make([]vk.ExtensionProperties, int(ext_count), context.temp_allocator)
	if ext_count > 0 {
		_ = vk.EnumerateDeviceExtensionProperties(dev.phys, nil, &ext_count, raw_data(exts))
	}
	has_ext :: proc(exts: []vk.ExtensionProperties, target: string) -> bool {
		for &e in exts {
			n := 0
			for n < len(e.extensionName) && e.extensionName[n] != 0 {n += 1}
			if string(e.extensionName[:n]) == target {return true}
		}
		return false
	}

	enabled_exts := make([dynamic]cstring, 0, 4, context.temp_allocator)
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
		if !has_ext(exts, "VK_KHR_swapchain") {return}
		append(&enabled_exts, "VK_KHR_swapchain")
	} else when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		has_mem_fd := has_ext(exts, "VK_KHR_external_memory_fd")
		has_dmabuf := has_ext(exts, "VK_EXT_external_memory_dma_buf")
		has_drm_mod := has_ext(exts, "VK_EXT_image_drm_format_modifier")
		has_sem_fd := has_ext(exts, "VK_KHR_external_semaphore_fd")
		if has_mem_fd && has_dmabuf {
			append(&enabled_exts, "VK_KHR_external_memory_fd", "VK_EXT_external_memory_dma_buf")
			dev.has_dmabuf_ext = true
			if has_drm_mod {
				append(&enabled_exts, "VK_EXT_image_drm_format_modifier")
				dev.has_drm_mod = true
			}
		}
		drv_props := vk.PhysicalDeviceDriverProperties{sType = .PHYSICAL_DEVICE_DRIVER_PROPERTIES}
		props2 := vk.PhysicalDeviceProperties2{sType = .PHYSICAL_DEVICE_PROPERTIES_2, pNext = &drv_props}
		vk.GetPhysicalDeviceProperties2(dev.phys, &props2)
		if has_sem_fd {
			append(&enabled_exts, "VK_KHR_external_semaphore_fd")
			dev.has_explicit_sync = drv_props.driverID != .NVIDIA_PROPRIETARY
			info := vk.PhysicalDeviceExternalSemaphoreInfo{
				sType = .PHYSICAL_DEVICE_EXTERNAL_SEMAPHORE_INFO, handleType = {.SYNC_FD},
			}
			props := vk.ExternalSemaphoreProperties{sType = .EXTERNAL_SEMAPHORE_PROPERTIES}
			vk.GetPhysicalDeviceExternalSemaphoreProperties(dev.phys, &info, &props)
			dev.has_sync_file = .EXPORTABLE in props.externalSemaphoreFeatures
		}
	} else when ODIN_OS == .Windows {
		id_props := vk.PhysicalDeviceIDProperties{sType = .PHYSICAL_DEVICE_ID_PROPERTIES}
		props2 := vk.PhysicalDeviceProperties2{sType = .PHYSICAL_DEVICE_PROPERTIES_2, pNext = &id_props}
		vk.GetPhysicalDeviceProperties2(dev.phys, &props2)
		if bool(id_props.deviceLUIDValid) {
			dev.device_luid = id_props.deviceLUID
			dev.device_luid_valid = true
		}
		if has_ext(exts, "VK_KHR_external_memory_win32") {
			append(&enabled_exts, "VK_KHR_external_memory_win32")
			dev.has_win32_ext_mem = true
		}
		if has_ext(exts, "VK_KHR_external_semaphore_win32") {
			append(&enabled_exts, "VK_KHR_external_semaphore_win32")
			dev.has_win32_ext_sem = true
		}
	}

	prio: f32 = 1.0
	queue_ci := vk.DeviceQueueCreateInfo{
		sType            = .DEVICE_QUEUE_CREATE_INFO,
		queueFamilyIndex = dev.queue_family,
		queueCount       = 1,
		pQueuePriorities = &prio,
	}
	vk12_feats := vk.PhysicalDeviceVulkan12Features{
		sType             = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		timelineSemaphore = true,
	}
	dev_ci := vk.DeviceCreateInfo{
		sType                   = .DEVICE_CREATE_INFO,
		pNext                   = nil when ODIN_PLATFORM_SUBTARGET == .Android else &vk12_feats,
		queueCreateInfoCount    = 1,
		pQueueCreateInfos       = &queue_ci,
		enabledExtensionCount   = u32(len(enabled_exts)),
		ppEnabledExtensionNames = len(enabled_exts) > 0 ? raw_data(enabled_exts) : nil,
	}
	if vk.CreateDevice(dev.phys, &dev_ci, nil, &dev.device) != .SUCCESS {
		return
	}
	// Windows can have multiple ICDs active at once. Keep loader trampolines,
	// rather than replacing globals with pointers from the last VkDevice.
	when ODIN_OS == .Linux {vk.load_proc_addresses_device(dev.device)}
	vk.GetDeviceQueue(dev.device, dev.queue_family, 0, &dev.queue)

	pool_ci := vk.CommandPoolCreateInfo{
		sType            = .COMMAND_POOL_CREATE_INFO,
		flags            = {.RESET_COMMAND_BUFFER},
		queueFamilyIndex = dev.queue_family,
	}
	if vk.CreateCommandPool(dev.device, &pool_ci, nil, &dev.cmd_pool) != .SUCCESS {
		return
	}

	ok = true
	return dev, true
}

vk_device_name :: proc(dev: ^VK_Device) -> string {
	if dev == nil {return ""}
	return string(dev.device_name[:dev.device_name_len])
}

vk_device_destroy :: proc(dev: ^VK_Device) {
	if dev == nil {return}
	if dev.device != nil {
		_ = vk.DeviceWaitIdle(dev.device)
		if dev.cmd_pool != 0 {
			vk.DestroyCommandPool(dev.device, dev.cmd_pool, nil)
			dev.cmd_pool = 0
		}
		vk.DestroyDevice(dev.device, nil)
		dev.device = nil
	}
	if dev.instance != nil {
		vk.DestroyInstance(dev.instance, nil)
		dev.instance = nil
	}
	// Keep libvulkan loaded process-wide (avoids slow ICD unload teardown).
	dev.lib = nil
	dev^ = {}
}

vk_find_memory_type :: proc(dev: ^VK_Device, type_bits: u32, req: vk.MemoryPropertyFlags) -> (u32, bool) {
	for i in u32(0) ..< dev.mem_props.memoryTypeCount {
		if (type_bits & (1 << i)) != 0 && (dev.mem_props.memoryTypes[i].propertyFlags & req) == req {
			return i, true
		}
	}
	return 0, false
}

vk_find_memory_type_excluding :: proc(
	dev: ^VK_Device,
	type_bits: u32,
	req: vk.MemoryPropertyFlags,
	deny: vk.MemoryPropertyFlags,
) -> (u32, bool) {
	for i in u32(0) ..< dev.mem_props.memoryTypeCount {
		if (type_bits & (1 << i)) == 0 {continue}
		flags := dev.mem_props.memoryTypes[i].propertyFlags
		if (flags & req) == req && (flags & deny) == {} {
			return i, true
		}
	}
	return 0, false
}

vk_create_buffer :: proc(
	dev: ^VK_Device,
	size: vk.DeviceSize,
	usage: vk.BufferUsageFlags,
	mem_props: vk.MemoryPropertyFlags,
	host_map := false,
) -> (buf: VK_Buffer, ok: bool) {
	if dev == nil || dev.device == nil || size == 0 {return {}, false}
	ci := vk.BufferCreateInfo{
		sType       = .BUFFER_CREATE_INFO,
		size        = size,
		usage       = usage,
		sharingMode = .EXCLUSIVE,
	}
	if vk.CreateBuffer(dev.device, &ci, nil, &buf.handle) != .SUCCESS {return {}, false}
	defer if !ok {vk_destroy_buffer(dev, &buf)}

	req: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(dev.device, buf.handle, &req)
	mem_idx, found := vk_find_memory_type(dev, req.memoryTypeBits, mem_props)
	if !found {return {}, false}

	ai := vk.MemoryAllocateInfo{
		sType           = .MEMORY_ALLOCATE_INFO,
		allocationSize  = req.size,
		memoryTypeIndex = mem_idx,
	}
	if vk.AllocateMemory(dev.device, &ai, nil, &buf.memory) != .SUCCESS {return {}, false}
	if vk.BindBufferMemory(dev.device, buf.handle, buf.memory, 0) != .SUCCESS {return {}, false}
	if host_map {
		if vk.MapMemory(dev.device, buf.memory, 0, size, {}, &buf.mapped) != .SUCCESS {return {}, false}
	}
	buf.size = size
	ok = true
	return buf, true
}

vk_destroy_buffer :: proc(dev: ^VK_Device, buf: ^VK_Buffer) {
	if dev == nil || dev.device == nil || buf == nil {return}
	if buf.mapped != nil && buf.memory != 0 {
		vk.UnmapMemory(dev.device, buf.memory)
	}
	if buf.handle != 0 {vk.DestroyBuffer(dev.device, buf.handle, nil)}
	if buf.memory != 0 {vk.FreeMemory(dev.device, buf.memory, nil)}
	buf^ = {}
}

vk_create_image :: proc(
	dev: ^VK_Device,
	width, height: u32,
	format: vk.Format,
	usage: vk.ImageUsageFlags,
) -> (img: VK_Image, ok: bool) {
	if dev == nil || dev.device == nil || width == 0 || height == 0 {return {}, false}
	ci := vk.ImageCreateInfo{
		sType         = .IMAGE_CREATE_INFO,
		imageType     = .D2,
		format        = format,
		extent        = {width, height, 1},
		mipLevels     = 1,
		arrayLayers   = 1,
		samples       = {._1},
		tiling        = .OPTIMAL,
		usage         = usage,
		sharingMode   = .EXCLUSIVE,
		initialLayout = .UNDEFINED,
	}
	if vk.CreateImage(dev.device, &ci, nil, &img.handle) != .SUCCESS {return {}, false}
	defer if !ok {vk_destroy_image(dev, &img)}

	req: vk.MemoryRequirements
	vk.GetImageMemoryRequirements(dev.device, img.handle, &req)
	mem_idx, found := vk_find_memory_type(dev, req.memoryTypeBits, {.DEVICE_LOCAL})
	if !found {return {}, false}

	ai := vk.MemoryAllocateInfo{
		sType           = .MEMORY_ALLOCATE_INFO,
		allocationSize  = req.size,
		memoryTypeIndex = mem_idx,
	}
	if vk.AllocateMemory(dev.device, &ai, nil, &img.memory) != .SUCCESS {return {}, false}
	if vk.BindImageMemory(dev.device, img.handle, img.memory, 0) != .SUCCESS {return {}, false}

	vci := vk.ImageViewCreateInfo{
		sType    = .IMAGE_VIEW_CREATE_INFO,
		image    = img.handle,
		viewType = .D2,
		format   = format,
		subresourceRange = {
			aspectMask     = {.COLOR},
			baseMipLevel   = 0,
			levelCount     = 1,
			baseArrayLayer = 0,
			layerCount     = 1,
		},
	}
	if vk.CreateImageView(dev.device, &vci, nil, &img.view) != .SUCCESS {return {}, false}

	img.width = width
	img.height = height
	img.format = format
	img.layout = .UNDEFINED
	ok = true
	return img, true
}

vk_destroy_image :: proc(dev: ^VK_Device, img: ^VK_Image) {
	if dev == nil || dev.device == nil || img == nil {return}
	if img.view != 0 {vk.DestroyImageView(dev.device, img.view, nil)}
	if img.handle != 0 {vk.DestroyImage(dev.device, img.handle, nil)}
	if img.memory != 0 {vk.FreeMemory(dev.device, img.memory, nil)}
	img^ = {}
}

vk_cmd_transition_image :: proc(
	cmd: vk.CommandBuffer,
	image: vk.Image,
	old_layout, new_layout: vk.ImageLayout,
	src_access, dst_access: vk.AccessFlags,
	src_stage, dst_stage: vk.PipelineStageFlags,
) {
	barrier := vk.ImageMemoryBarrier{
		sType               = .IMAGE_MEMORY_BARRIER,
		srcAccessMask       = src_access,
		dstAccessMask       = dst_access,
		oldLayout           = old_layout,
		newLayout           = new_layout,
		srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		image               = image,
		subresourceRange = {
			aspectMask     = {.COLOR},
			baseMipLevel   = 0,
			levelCount     = 1,
			baseArrayLayer = 0,
			layerCount     = 1,
		},
	}
	vk.CmdPipelineBarrier(cmd, src_stage, dst_stage, {}, 0, nil, 0, nil, 1, &barrier)
}
