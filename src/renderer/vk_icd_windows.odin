#+build windows
package renderer

import "core:os"
import "core:slice"
import "core:strings"
import win32 "core:sys/windows"
import vk "vendor:vulkan"

@(private)
vk_windows_driver_override :: proc() -> bool {
	for name in ([?]string{"VK_DRIVER_FILES", "VK_ICD_FILENAMES"}) {
		key := win32.utf8_to_wstring(name, context.temp_allocator)
		if win32.GetEnvironmentVariableW(key, nil, 0) != 0 ||
		   win32.GetLastError() != win32.ERROR_ENVVAR_NOT_FOUND {
			return true
		}
	}
	return false
}

@(private)
vk_windows_registry_string :: proc(key: win32.HKEY, subkey: win32.LPCWSTR, name: string) -> string {
	value := win32.utf8_to_wstring(name, context.temp_allocator)
	size: u32
	if win32.RegGetValueW(key, subkey, value, win32.RRF_RT_REG_SZ, nil, nil, &size) != 0 ||
	   size < 2 || size % 2 != 0 {
		return ""
	}
	buf := make([]u16, int(size/2), context.temp_allocator)
	if win32.RegGetValueW(key, subkey, value, win32.RRF_RT_REG_SZ, nil, raw_data(buf), &size) != 0 {
		return ""
	}
	text, _ := win32.wstring_to_utf8(win32.wstring(raw_data(buf)), -1, context.temp_allocator)
	return text
}

// Limit automatic discovery to AMD/Intel PCI display drivers. Vulkan still
// checks the physical device type before opening the device.
@(private)
vk_windows_integrated_manifests :: proc() -> string {
	class := win32.utf8_to_wstring(`SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}`, context.temp_allocator)
	key: win32.HKEY
	if win32.RegOpenKeyExW(win32.HKEY_LOCAL_MACHINE, class, 0, win32.KEY_READ | win32.KEY_WOW64_64KEY, &key) != 0 {
		return ""
	}
	defer win32.RegCloseKey(key)

	paths := make([dynamic]string, 0, 2, context.temp_allocator)
	for index: u32 = 0; ; index += 1 {
		name: [256]u16
		length := u32(len(name))
		status := win32.RegEnumKeyExW(key, index, &name[0], &length, nil, nil, nil, nil)
		ERROR_NO_MORE_ITEMS :: 259
		if status == ERROR_NO_MORE_ITEMS {break}
		if status != 0 {return ""}
		subkey := win32.wstring(&name[0])
		id := strings.to_lower(vk_windows_registry_string(key, subkey, "MatchingDeviceId"), context.temp_allocator)
		if !strings.has_prefix(id, `pci\ven_1002&`) &&
		   !strings.has_prefix(id, `pci\ven_8086&`) {continue}
		path := vk_windows_registry_string(key, subkey, "VulkanDriverName")
		if path == "" || strings.contains(path, ";") || !os.is_file(path) {continue}
		if !strings.has_suffix(strings.to_lower(path, context.temp_allocator), ".json") {continue}
		if !slice.contains(paths[:], path) {append(&paths, path)}
	}
	return strings.join(paths[:], ";", context.temp_allocator)
}

@(private)
vk_create_windows_integrated_instance :: proc(info: ^vk.InstanceCreateInfo, instance: ^vk.Instance, count: ^u32) -> bool {
	if !vk_windows_driver_override() {
		// The implicit-layer filter was introduced in Vulkan Loader 1.3.234.
		version: u32
		if vk.EnumerateInstanceVersion == nil || vk.EnumerateInstanceVersion(&version) != .SUCCESS ||
		   version < vk.MAKE_VERSION(1, 3, 234) {return false}
		if !vk_windows_can_filter_drivers() {return false}
		files := vk_windows_integrated_manifests()
		if files == "" {return false}
		driver_key := win32.utf8_to_wstring("VK_DRIVER_FILES", context.temp_allocator)
		if !win32.SetEnvironmentVariableW(driver_key, win32.utf8_to_wstring(files, context.temp_allocator)) {return false}
		defer win32.SetEnvironmentVariableW(driver_key, nil)

		// An ICD override does not disable vendor layers. Both NVIDIA implicit
		// layers on hybrid systems can load the same driver DLL as the ICD.
		layer_key := win32.utf8_to_wstring("VK_LOADER_LAYERS_DISABLE", context.temp_allocator)
		old_size := win32.GetEnvironmentVariableW(layer_key, nil, 0)
		old_value: win32.LPCWSTR
		filter := "~implicit~"
		if old_size > 0 {
			old := make([]u16, int(old_size), context.temp_allocator)
			n := win32.GetEnvironmentVariableW(layer_key, raw_data(old), old_size)
			if n >= old_size {return false}
			old_value = win32.wstring(raw_data(old))
			existing, err := win32.utf16_to_utf8_alloc(old[:n], context.temp_allocator)
			if err != nil {return false}
			if existing != "" {filter = strings.concatenate({existing, ",", filter}, context.temp_allocator)}
		} else if win32.GetLastError() != win32.ERROR_ENVVAR_NOT_FOUND {
			old_value = win32.utf8_to_wstring("", context.temp_allocator)
		}
		if !win32.SetEnvironmentVariableW(layer_key, win32.utf8_to_wstring(filter, context.temp_allocator)) {return false}
		defer win32.SetEnvironmentVariableW(layer_key, old_value)

		return vk_windows_create_instance(info, instance, count)
	}
	return vk_windows_create_instance(info, instance, count)
}

@(private)
vk_windows_create_instance :: proc(info: ^vk.InstanceCreateInfo, instance: ^vk.Instance, count: ^u32) -> bool {
	if vk.CreateInstance(info, nil, instance) != .SUCCESS {return false}
	vk.load_proc_addresses_instance(instance^)
	return vk.EnumeratePhysicalDevices(instance^, count, nil) == .SUCCESS && count^ > 0
}

@(private)
vk_windows_can_filter_drivers :: proc() -> bool {
	// Elevated processes cannot rely on the loader honoring driver overrides.
	token: win32.HANDLE
	if !win32.OpenProcessToken(win32.GetCurrentProcess(), win32.TOKEN_QUERY, &token) {return false}
	defer win32.CloseHandle(token)
	elevated: win32.DWORD
	size: win32.DWORD
	return bool(win32.GetTokenInformation(token, .TokenElevation, &elevated, size_of(elevated), &size)) && elevated == 0
}
