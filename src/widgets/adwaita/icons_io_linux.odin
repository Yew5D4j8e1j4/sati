#+build linux
package adwaita

import "core:fmt"
import "core:os"

when ODIN_PLATFORM_SUBTARGET != .Android {
	@(private)
	SYMBOLIC_DIRS := [?]string{
		"/usr/share/icons/Adwaita/symbolic/actions",
		"/usr/share/icons/Adwaita/symbolic/categories",
		"/usr/share/icons/Adwaita/symbolic/status",
		"/usr/share/icons/Adwaita/symbolic/places",
		"/usr/share/icons/Adwaita/symbolic/devices",
		"/usr/share/icons/Adwaita/symbolic/emblems",
		"/usr/share/icons/Adwaita/symbolic/ui",
		"/usr/share/icons/Adwaita/symbolic/legacy",
	}

	@(private)
	read_symbolic_svg_file :: proc(name: string, allocator := context.temp_allocator) -> ([]u8, bool) {
		for dir in SYMBOLIC_DIRS {
			path := fmt.tprintf("%s/%s.svg", dir, name)
			if data, err := os.read_entire_file(path, allocator); err == nil && len(data) > 0 {
				return data, true
			}
		}
		return nil, false
	}
} else {
	@(private)
	read_symbolic_svg_file :: proc(_: string, _ := context.temp_allocator) -> ([]u8, bool) {
		return nil, false
	}
}
