#+build windows
package renderer

import "core:fmt"
import "core:os"
import "core:strings"
import "core:path/filepath"
import vk "vendor:vulkan"

@(private)
VK_PIPELINE_CACHE_LIMIT :: 16 * 1024 * 1024

@(private)
vk_windows_cache_path :: proc(props: ^vk.PhysicalDeviceProperties) -> (dir, path: string) {
	root := os.get_env("LOCALAPPDATA", context.temp_allocator)
	if root == "" {return "", ""}
	dir, _ = filepath.join({root, "Sati"}, context.temp_allocator)
	name := fmt.tprintf("vk_pipeline_cache_%08x_%08x_%08x.bin", props.vendorID, props.deviceID, props.driverVersion)
	if dir != "" {path, _ = filepath.join({dir, name}, context.temp_allocator)}
	return
}

@(private)
vk_windows_cache_matches :: proc(data: []u8, props: ^vk.PhysicalDeviceProperties) -> bool {
	header: vk.PipelineCacheHeaderVersionOne
	if len(data) < size_of(header) {return false}
	copy((cast([^]u8)&header)[:size_of(header)], data)
	return header.headerSize == size_of(header) &&
	       header.headerVersion == .ONE &&
	       header.vendorID == props.vendorID &&
	       header.deviceID == props.deviceID &&
	       header.pipelineCacheUUID == props.pipelineCacheUUID
}

@(private)
vk_windows_open_pipeline_cache :: proc(dev: ^VK_Device) -> vk.PipelineCache {
	props: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(dev.phys, &props)
	_, path := vk_windows_cache_path(&props)
	info := vk.PipelineCacheCreateInfo{sType = .PIPELINE_CACHE_CREATE_INFO}
	if path != "" {
		if file, err := os.open(path); err == nil {
			defer os.close(file)
			size, size_err := os.file_size(file)
			if size_err == nil && size > 0 && size <= VK_PIPELINE_CACHE_LIMIT {
				data := make([]u8, int(size), context.temp_allocator)
				if n, read_err := os.read_full(file, data); read_err == nil && n == len(data) && vk_windows_cache_matches(data, &props) {
					info.initialDataSize = len(data)
					info.pInitialData = raw_data(data)
				}
			}
		}
	}
	cache: vk.PipelineCache
	if vk.CreatePipelineCache(dev.device, &info, nil, &cache) == .SUCCESS {return cache}
	if info.initialDataSize != 0 {
		info.initialDataSize = 0
		info.pInitialData = nil
		if vk.CreatePipelineCache(dev.device, &info, nil, &cache) == .SUCCESS {return cache}
	}
	return 0
}

@(private)
vk_windows_save_pipeline_cache :: proc(dev: ^VK_Device, cache: vk.PipelineCache) {
	if cache == 0 {return}
	size: int
	if vk.GetPipelineCacheData(dev.device, cache, &size, nil) != .SUCCESS || size <= 0 || size > VK_PIPELINE_CACHE_LIMIT {return}
	data := make([]u8, size, context.temp_allocator)
	if vk.GetPipelineCacheData(dev.device, cache, &size, raw_data(data)) != .SUCCESS {return}

	props: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(dev.phys, &props)
	dir, path := vk_windows_cache_path(&props)
	if path == "" {return}
	if err := os.mkdir_all(dir); err != nil {return}
	file, err := os.create_temp_file(dir, "vk_pipeline_cache_*.tmp")
	if err != nil {return}
	temporary := strings.clone(os.name(file), context.temp_allocator)
	defer os.remove(temporary)
	n, write_err := os.write(file, data[:size])
	close_err := os.close(file)
	if write_err == nil && n == size && close_err == nil {
		_ = os.rename(temporary, path)
	}
}