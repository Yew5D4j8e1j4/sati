#+build linux
// Qt-1:1 Wayland Screen & XDG Output support, adapted from Qt Base 6.12.1
// src/plugins/platforms/wayland/qwaylandscreen.cpp.
package platform

import "base:runtime"
import "core:strings"

when ODIN_PLATFORM_SUBTARGET != .Android {

foreign import wayland "system:wayland-client"

@(private)
foreign wayland {
	wl_output_interface: Interface
}

@(private)
Output_Request :: enum u32 {
	Release = 0,
}

@(private)
Xdg_Output_Manager_Request :: enum u32 {
	Destroy        = 0,
	Get_Xdg_Output = 1,
}

@(private)
Xdg_Output_Request :: enum u32 {
	Destroy = 0,
}

@(private)
xdg_output_get_types := [?]^Interface{&zxdg_output_v1_interface, &wl_output_interface}

@(private)
xdg_output_manager_requests := [?]Message{
	{"destroy", "", nil},
	{"get_xdg_output", "no", raw_data(xdg_output_get_types[:])},
}

@(private)
zxdg_output_manager_v1_interface := Interface{
	"zxdg_output_manager_v1", 3,
	len(xdg_output_manager_requests), raw_data(xdg_output_manager_requests[:]),
	0, nil,
}

@(private)
xdg_output_requests := [?]Message{
	{"destroy", "", nil},
}

@(private)
xdg_output_events := [?]Message{
	{"logical_position", "ii", nil},
	{"logical_size", "ii", nil},
	{"done", "", nil},
	{"name", "s", nil},
	{"description", "s", nil},
}

@(private)
zxdg_output_v1_interface := Interface{
	"zxdg_output_v1", 3,
	len(xdg_output_requests), raw_data(xdg_output_requests[:]),
	len(xdg_output_events), raw_data(xdg_output_events[:]),
}

// Mirrors QWaylandScreen::Event flags in qwaylandscreen_p.h.
@(private)
WL_Screen_Event :: enum u8 {
	Output_Done,
	Xdg_Output_Done,
	Xdg_Output_Name,
}

@(private)
WL_Screen_Events :: bit_set[WL_Screen_Event; u8]

// Mirrors QWaylandScreen in qwaylandscreen_p.h / qwaylandscreen.cpp.
WL_Screen :: struct {
	backend:          ^Wayland_Backend,
	output_id:        u32,
	output:           Proxy,
	output_version:   u32,
	xdg_output:       Proxy,

	geometry:         [4]i32, // x, y, w, h (raw wl_output geometry + mode)
	xdg_geometry:     [4]i32, // x, y, w, h (zxdg_output_v1 logical pos + size)
	has_xdg_pos:      bool,
	has_xdg_size:     bool,
	physical_size_mm: [2]i32,
	scale:            i32,
	refresh_mhz:      i32,
	transform:        i32,
	name:             string,
	manufacturer:     string,
	model:            string,
	description:      string,

	processed_events: WL_Screen_Events,
	initialized:      bool,
}

@(private)
wl_screen_create :: proc(wb: ^Wayland_Backend, name: u32, version: u32) -> ^WL_Screen {
	s := new(WL_Screen, wb.allocator)
	s.backend = wb
	s.output_id = name
	s.output_version = min(version, 4)
	s.scale = 1
	s.output = bind(wb.registry, name, &wl_output_interface, s.output_version)
	if s.output != nil {
		_ = wl_proxy_add_listener(s.output, &wb_output_listener, s)
	}
	if wb.xdg_output_manager != nil {
		wl_screen_init_xdg_output(s, wb.xdg_output_manager)
	}
	append(&wb.screens, s)
	if s.output_version < 2 { // WL_OUTPUT_DONE_SINCE_VERSION == 2
		s.processed_events += {.Output_Done}
		wl_screen_maybe_initialize(s)
	}
	return s
}

@(private)
wl_screen_init_xdg_output :: proc(s: ^WL_Screen, xdg_mgr: Proxy) {
	if s == nil || s.xdg_output != nil || s.output == nil || xdg_mgr == nil {return}
	s.xdg_output = create_proxy(xdg_mgr, Xdg_Output_Manager_Request.Get_Xdg_Output, &zxdg_output_v1_interface, {}, {o = s.output})
	if s.xdg_output != nil {
		_ = wl_proxy_add_listener(s.xdg_output, &wb_xdg_output_listener, s)
	}
}

@(private)
wl_screen_destroy :: proc(s: ^WL_Screen) {
	if s == nil {return}
	alloc := s.backend.allocator
	if s.xdg_output != nil {
		destroy_proxy(s.xdg_output, Xdg_Output_Request.Destroy)
		s.xdg_output = nil
	}
	if s.output != nil {
		if s.output_version >= 3 { // WL_OUTPUT_RELEASE_SINCE_VERSION == 3
			destroy_proxy(s.output, Output_Request.Release)
		} else {
			wl_proxy_destroy(s.output)
		}
		s.output = nil
	}
	delete(s.name, alloc)
	delete(s.manufacturer, alloc)
	delete(s.model, alloc)
	delete(s.description, alloc)
	free(s, alloc)
}

@(private)
wl_screen_required_events :: proc(s: ^WL_Screen) -> WL_Screen_Events {
	req := WL_Screen_Events{.Output_Done}
	if s.backend.xdg_output_manager != nil {
		if s.backend.xdg_output_manager_version >= 2 {
			req += {.Xdg_Output_Name}
		}
		// For objects version 3 onwards, zxdg_output_v1.done is deprecated.
		if s.backend.xdg_output_manager_version < 3 {
			req += {.Xdg_Output_Done}
		}
	}
	return req
}

@(private)
wl_screen_maybe_initialize :: proc(s: ^WL_Screen) {
	if s.initialized {return}
	req := wl_screen_required_events(s)
	if (s.processed_events & req) != req {return}
	s.initialized = true
}

// Mirrors QWaylandScreen::geometry() (including Mutter bug #2631 workaround).
wl_screen_geometry :: proc(s: ^WL_Screen) -> [4]i32 {
	if s == nil {return {}}
	if s.xdg_output != nil && s.has_xdg_size {
		xdg_bogus := s.scale > 1 && s.xdg_geometry[2] == s.geometry[2] && s.xdg_geometry[3] == s.geometry[3]
		if !xdg_bogus {
			return s.xdg_geometry
		}
	}
	sc := max(s.scale, 1)
	return {s.geometry[0], s.geometry[1], s.geometry[2] / sc, s.geometry[3] / sc}
}

@(private)
wb_output_geometry :: proc "c" (
	data: rawptr, _: Proxy,
	x, y, phys_w, phys_h, subpixel: i32,
	make_str, model_str: cstring,
	transform: i32,
) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil {return}
	_ = subpixel
	s.geometry[0] = x
	s.geometry[1] = y
	s.physical_size_mm = {phys_w, phys_h}
	s.transform = transform
	alloc := s.backend.allocator
	if make_str != nil {
		delete(s.manufacturer, alloc)
		s.manufacturer = strings.clone(string(make_str), alloc)
	}
	if model_str != nil {
		delete(s.model, alloc)
		s.model = strings.clone(string(model_str), alloc)
	}
}

@(private)
wb_output_mode :: proc "c" (data: rawptr, _: Proxy, flags: u32, width, height, refresh: i32) {
	s := cast(^WL_Screen)data
	if s == nil {return}
	// WL_OUTPUT_MODE_CURRENT == 0x1
	if (flags & 1) != 0 {
		s.geometry[2] = width
		s.geometry[3] = height
		s.refresh_mhz = refresh
	}
}

@(private)
wb_output_done :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil {return}
	s.processed_events += {.Output_Done}
	wl_screen_maybe_initialize(s)
}

@(private)
wb_output_scale :: proc "c" (data: rawptr, _: Proxy, factor: i32) {
	s := cast(^WL_Screen)data
	if s == nil {return}
	s.scale = max(factor, 1)
}

@(private)
wb_output_name :: proc "c" (data: rawptr, _: Proxy, name: cstring) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil || name == nil {return}
	alloc := s.backend.allocator
	delete(s.name, alloc)
	s.name = strings.clone(string(name), alloc)
}

@(private)
wb_output_description :: proc "c" (data: rawptr, _: Proxy, desc: cstring) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil || desc == nil {return}
	alloc := s.backend.allocator
	delete(s.description, alloc)
	s.description = strings.clone(string(desc), alloc)
}

@(private)
wb_output_listener := struct {
	geometry:    proc "c" (rawptr, Proxy, i32, i32, i32, i32, i32, cstring, cstring, i32),
	mode:        proc "c" (rawptr, Proxy, u32, i32, i32, i32),
	done:        proc "c" (rawptr, Proxy),
	scale:       proc "c" (rawptr, Proxy, i32),
	name:        proc "c" (rawptr, Proxy, cstring),
	description: proc "c" (rawptr, Proxy, cstring),
}{wb_output_geometry, wb_output_mode, wb_output_done, wb_output_scale, wb_output_name, wb_output_description}

@(private)
wb_xdg_output_logical_position :: proc "c" (data: rawptr, _: Proxy, x, y: i32) {
	s := cast(^WL_Screen)data
	if s == nil {return}
	s.xdg_geometry[0] = x
	s.xdg_geometry[1] = y
	s.has_xdg_pos = true
}

@(private)
wb_xdg_output_logical_size :: proc "c" (data: rawptr, _: Proxy, w, h: i32) {
	s := cast(^WL_Screen)data
	if s == nil {return}
	s.xdg_geometry[2] = w
	s.xdg_geometry[3] = h
	s.has_xdg_size = true
}

@(private)
wb_xdg_output_done :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil {return}
	s.processed_events += {.Xdg_Output_Done}
	wl_screen_maybe_initialize(s)
}

@(private)
wb_xdg_output_name :: proc "c" (data: rawptr, _: Proxy, name: cstring) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil || name == nil {return}
	alloc := s.backend.allocator
	delete(s.name, alloc)
	s.name = strings.clone(string(name), alloc)
	s.processed_events += {.Xdg_Output_Name}
	wl_screen_maybe_initialize(s)
}

@(private)
wb_xdg_output_description :: proc "c" (data: rawptr, _: Proxy, desc: cstring) {
	context = runtime.default_context()
	s := cast(^WL_Screen)data
	if s == nil || desc == nil {return}
	alloc := s.backend.allocator
	delete(s.description, alloc)
	s.description = strings.clone(string(desc), alloc)
}

@(private)
wb_xdg_output_listener := struct {
	logical_position: proc "c" (rawptr, Proxy, i32, i32),
	logical_size:     proc "c" (rawptr, Proxy, i32, i32),
	done:             proc "c" (rawptr, Proxy),
	name:             proc "c" (rawptr, Proxy, cstring),
	description:      proc "c" (rawptr, Proxy, cstring),
}{wb_xdg_output_logical_position, wb_xdg_output_logical_size, wb_xdg_output_done, wb_xdg_output_name, wb_xdg_output_description}

}
