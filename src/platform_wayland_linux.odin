#+build linux
package sati

import "base:runtime"
import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:sys/posix"
import SDL "../vendor/sdl3"

@(private)
WL_MARSHAL_FLAG_DESTROY :: u32(1)
@(private)
WL_SEAT_CAPABILITY_POINTER :: u32(1)
@(private)
WL_SHM_FORMAT_ARGB8888 :: u32(0)
@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_NONE :: u32(0)
@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY :: u32(1)
@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE :: u32(2)
@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_ASK :: u32(4)

@(private)
WL_DISPLAY_GET_REGISTRY :: u32(1)
@(private)
WL_REGISTRY_BIND :: u32(0)
@(private)
WL_COMPOSITOR_CREATE_SURFACE :: u32(0)
@(private)
WL_SHM_CREATE_POOL :: u32(0)
@(private)
WL_SHM_POOL_CREATE_BUFFER :: u32(0)
@(private)
WL_SHM_POOL_DESTROY :: u32(1)
@(private)
WL_BUFFER_DESTROY :: u32(0)
@(private)
WL_SURFACE_DESTROY :: u32(0)
@(private)
WL_SURFACE_ATTACH :: u32(1)
@(private)
WL_SURFACE_DAMAGE :: u32(2)
@(private)
WL_SURFACE_COMMIT :: u32(6)
@(private)
WL_SURFACE_SET_BUFFER_SCALE :: u32(8)
@(private)
WL_SURFACE_OFFSET :: u32(10)
@(private)
WL_SEAT_GET_POINTER :: u32(0)
@(private)
WL_POINTER_RELEASE :: u32(1)
@(private)
WL_DATA_DEVICE_MANAGER_CREATE_DATA_SOURCE :: u32(0)
@(private)
WL_DATA_DEVICE_MANAGER_GET_DATA_DEVICE :: u32(1)
@(private)
WL_DATA_DEVICE_START_DRAG :: u32(0)
@(private)
WL_DATA_DEVICE_RELEASE :: u32(2)
@(private)
WL_DATA_OFFER_DESTROY :: u32(2)
@(private)
WL_DATA_SOURCE_OFFER :: u32(0)
@(private)
WL_DATA_SOURCE_DESTROY :: u32(1)
@(private)
WL_DATA_SOURCE_SET_ACTIONS :: u32(2)

@(private)
WL_Argument :: struct #raw_union {
	i: i32,
	u: u32,
	f: i32,
	s: cstring,
	o: rawptr,
	n: u32,
	a: rawptr,
	h: i32,
}

@(private)
WL_Interface :: struct {
	name:         cstring,
	version:      c.int,
	method_count: c.int,
	methods:      rawptr,
	event_count:  c.int,
	events:       rawptr,
}

@(private)
WL_Registry_Listener :: struct {
	global:        proc "c" (data: rawptr, registry: rawptr, name: u32, iface: cstring, version: u32),
	global_remove: proc "c" (data: rawptr, registry: rawptr, name: u32),
}

@(private)
WL_Seat_Listener :: struct {
	capabilities: proc "c" (data: rawptr, seat: rawptr, caps: u32),
	name:         proc "c" (data: rawptr, seat: rawptr, name: cstring),
}

@(private)
WL_Pointer_Listener :: struct {
	enter:                   proc "c" (data: rawptr, ptr: rawptr, serial: u32, surface: rawptr, sx, sy: i32),
	leave:                   proc "c" (data: rawptr, ptr: rawptr, serial: u32, surface: rawptr),
	motion:                  proc "c" (data: rawptr, ptr: rawptr, time: u32, sx, sy: i32),
	button:                  proc "c" (data: rawptr, ptr: rawptr, serial: u32, time: u32, button: u32, state: u32),
	axis:                    proc "c" (data: rawptr, ptr: rawptr, time: u32, axis: u32, value: i32),
	frame:                   proc "c" (data: rawptr, ptr: rawptr),
	axis_source:             proc "c" (data: rawptr, ptr: rawptr, axis_source: u32),
	axis_stop:               proc "c" (data: rawptr, ptr: rawptr, time: u32, axis: u32),
	axis_discrete:           proc "c" (data: rawptr, ptr: rawptr, axis: u32, discrete: i32),
	axis_value120:           proc "c" (data: rawptr, ptr: rawptr, axis: u32, value120: i32),
	axis_relative_direction: proc "c" (data: rawptr, ptr: rawptr, axis: u32, direction: u32),
	warp:                    proc "c" (data: rawptr, ptr: rawptr, sx, sy: i32),
}

@(private)
WL_Data_Device_Listener :: struct {
	data_offer: proc "c" (data: rawptr, dev: rawptr, offer: rawptr),
	enter:      proc "c" (data: rawptr, dev: rawptr, serial: u32, surface: rawptr, x, y: i32, offer: rawptr),
	leave:      proc "c" (data: rawptr, dev: rawptr),
	motion:     proc "c" (data: rawptr, dev: rawptr, time: u32, x, y: i32),
	drop:       proc "c" (data: rawptr, dev: rawptr),
	selection:  proc "c" (data: rawptr, dev: rawptr, offer: rawptr),
}

@(private)
WL_Data_Source_Listener :: struct {
	target:             proc "c" (data: rawptr, source: rawptr, mime_type: cstring),
	send:               proc "c" (data: rawptr, source: rawptr, mime_type: cstring, fd: i32),
	cancelled:          proc "c" (data: rawptr, source: rawptr),
	dnd_drop_performed: proc "c" (data: rawptr, source: rawptr),
	dnd_finished:       proc "c" (data: rawptr, source: rawptr),
	action:             proc "c" (data: rawptr, source: rawptr, dnd_action: u32),
}

@(private)
WL_API :: struct {
	lib:                       dynlib.Library,
	loaded:                    bool,
	marshal_array_flags:       proc "c" (proxy: rawptr, opcode: u32, iface: rawptr, version: u32, flags: u32, args: [^]WL_Argument) -> rawptr,
	add_listener:              proc "c" (proxy: rawptr, listener: rawptr, data: rawptr) -> c.int,
	get_version:               proc "c" (proxy: rawptr) -> u32,
	proxy_destroy:             proc "c" (proxy: rawptr),
	display_flush:             proc "c" (display: rawptr) -> c.int,
	display_roundtrip:         proc "c" (display: rawptr) -> c.int,
	registry_interface:        ^WL_Interface,
	compositor_interface:      ^WL_Interface,
	shm_interface:             ^WL_Interface,
	shm_pool_interface:        ^WL_Interface,
	buffer_interface:          ^WL_Interface,
	surface_interface:         ^WL_Interface,
	seat_interface:            ^WL_Interface,
	pointer_interface:         ^WL_Interface,
	data_device_mgr_interface: ^WL_Interface,
	data_device_interface:     ^WL_Interface,
	data_source_interface:     ^WL_Interface,
}

@(private)
Wayland_DnD_State :: struct {
	allocator:           mem.Allocator,
	state:               ^State,
	wl:                  WL_API,
	display:             rawptr,
	registry:            rawptr,
	compositor:          rawptr,
	shm:                 rawptr,
	seat:                rawptr,
	pointer:             rawptr,
	data_device_mgr:     rawptr,
	data_device:         rawptr,
	data_device_mgr_ver: u32,
	last_button_serial:  u32,
	drag_serial_counter: u32,

	active_source:            rawptr,
	active_surface:           rawptr,
	active_buffer:            rawptr,
	active_pool:              rawptr,
	active_shm_ptr:           rawptr,
	active_shm_size:          int,
	active_offers:            [dynamic]External_Drag_Offer,
	active_provide_cb:        External_Drag_Provide_Proc,
	active_provide_user_data: rawptr,
	active_accepted_mime:     string,
	active_action:            External_Drag_Action,

	dnd_offer:                rawptr,
	sel_offer:                rawptr,
}

@(private)
wl_registry_listener := WL_Registry_Listener{
	global        = wl_on_registry_global,
	global_remove = wl_on_registry_global_remove,
}

@(private)
wl_seat_listener := WL_Seat_Listener{
	capabilities = wl_on_seat_capabilities,
	name         = wl_on_seat_name,
}

@(private)
wl_pointer_listener := WL_Pointer_Listener{
	enter                   = wl_on_pointer_enter,
	leave                   = wl_on_pointer_leave,
	motion                  = wl_on_pointer_motion,
	button                  = wl_on_pointer_button,
	axis                    = wl_on_pointer_axis,
	frame                   = wl_on_pointer_frame,
	axis_source             = wl_on_pointer_axis_source,
	axis_stop               = wl_on_pointer_axis_stop,
	axis_discrete           = wl_on_pointer_axis_discrete,
	axis_value120           = wl_on_pointer_axis_value120,
	axis_relative_direction = wl_on_pointer_axis_rel_dir,
	warp                    = wl_on_pointer_warp,
}

@(private)
wl_data_device_listener := WL_Data_Device_Listener{
	data_offer = wl_on_device_data_offer,
	enter      = wl_on_device_enter,
	leave      = wl_on_device_leave,
	motion     = wl_on_device_motion,
	drop       = wl_on_device_drop,
	selection  = wl_on_device_selection,
}

@(private)
wl_data_source_listener := WL_Data_Source_Listener{
	target             = wl_on_source_target,
	send               = wl_on_source_send,
	cancelled          = wl_on_source_cancelled,
	dnd_drop_performed = wl_on_source_drop_performed,
	dnd_finished       = wl_on_source_finished,
	action             = wl_on_source_action,
}

@(private)
wl_call :: proc(api: ^WL_API, proxy: rawptr, opcode: u32, iface: rawptr, version: u32, flags: u32, args: []WL_Argument = nil) -> rawptr {
	ptr: [^]WL_Argument = len(args) > 0 ? raw_data(args) : nil
	return api.marshal_array_flags(proxy, opcode, iface, version, flags, ptr)
}

@(private)
wl_load_api :: proc(api: ^WL_API) -> bool {
	lib, ok := dynlib.load_library("libwayland-client.so.0")
	if !ok {return false}
	api.lib = lib

	load_sym :: proc(lib: dynlib.Library, name: string, dst: ^$T) -> bool {
		addr, found := dynlib.symbol_address(lib, name)
		if !found || addr == nil {return false}
		dst^ = cast(T)addr
		return true
	}

	ok = load_sym(lib, "wl_proxy_marshal_array_flags", &api.marshal_array_flags) &&
	     load_sym(lib, "wl_proxy_add_listener", &api.add_listener) &&
	     load_sym(lib, "wl_proxy_get_version", &api.get_version) &&
	     load_sym(lib, "wl_proxy_destroy", &api.proxy_destroy) &&
	     load_sym(lib, "wl_display_flush", &api.display_flush) &&
	     load_sym(lib, "wl_display_roundtrip", &api.display_roundtrip) &&
	     load_sym(lib, "wl_registry_interface", &api.registry_interface) &&
	     load_sym(lib, "wl_compositor_interface", &api.compositor_interface) &&
	     load_sym(lib, "wl_shm_interface", &api.shm_interface) &&
	     load_sym(lib, "wl_shm_pool_interface", &api.shm_pool_interface) &&
	     load_sym(lib, "wl_buffer_interface", &api.buffer_interface) &&
	     load_sym(lib, "wl_surface_interface", &api.surface_interface) &&
	     load_sym(lib, "wl_seat_interface", &api.seat_interface) &&
	     load_sym(lib, "wl_pointer_interface", &api.pointer_interface) &&
	     load_sym(lib, "wl_data_device_manager_interface", &api.data_device_mgr_interface) &&
	     load_sym(lib, "wl_data_device_interface", &api.data_device_interface) &&
	     load_sym(lib, "wl_data_source_interface", &api.data_source_interface)
	if !ok {
		dynlib.unload_library(lib)
		api^ = {}
		return false
	}
	api.loaded = true
	return true
}

@(private)
wayland_dnd_ignore_sigpipe :: proc() {
	_ = posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
}

@(private)
wayland_dnd_init :: proc(state: ^State) {
	if state == nil || state.headless || state.platform_window == nil {return}
	wayland_dnd_ignore_sigpipe()
	props := SDL.GetWindowProperties(state.platform_window)
	display := SDL.GetPointerProperty(props, SDL.PROP_WINDOW_WAYLAND_DISPLAY_POINTER, nil)
	if display == nil {return}

	dnd := new(Wayland_DnD_State, state.allocator)
	if dnd == nil {return}
	dnd.allocator = state.allocator
	dnd.state = state
	dnd.display = display
	if !wl_load_api(&dnd.wl) {
		free(dnd, state.allocator)
		return
	}

	state.sdl_platform.wayland_dnd = dnd
	reg_args := [1]WL_Argument{{n = 0}}
	dnd.registry = wl_call(&dnd.wl, display, WL_DISPLAY_GET_REGISTRY, dnd.wl.registry_interface, 1, 0, reg_args[:])
	if dnd.registry == nil {
		wayland_dnd_shutdown(&state.sdl_platform)
		return
	}
	_ = dnd.wl.add_listener(dnd.registry, &wl_registry_listener, dnd)
	_ = dnd.wl.display_roundtrip(display)
	_ = dnd.wl.display_roundtrip(display)
}

@(private)
wayland_dnd_cleanup_active :: proc(dnd: ^Wayland_DnD_State) {
	if dnd == nil {return}
	src := dnd.active_source
	surf := dnd.active_surface
	buf := dnd.active_buffer
	pool := dnd.active_pool
	dnd.active_source = nil
	dnd.active_surface = nil
	dnd.active_buffer = nil
	dnd.active_pool = nil

	if dnd.wl.loaded {
		if src != nil {
			_ = wl_call(&dnd.wl, src, WL_DATA_SOURCE_DESTROY, nil, dnd.wl.get_version(src), WL_MARSHAL_FLAG_DESTROY)
		}
		if surf != nil {
			_ = wl_call(&dnd.wl, surf, WL_SURFACE_DESTROY, nil, dnd.wl.get_version(surf), WL_MARSHAL_FLAG_DESTROY)
		}
		if buf != nil {
			_ = wl_call(&dnd.wl, buf, WL_BUFFER_DESTROY, nil, dnd.wl.get_version(buf), WL_MARSHAL_FLAG_DESTROY)
		}
		if pool != nil {
			_ = wl_call(&dnd.wl, pool, WL_SHM_POOL_DESTROY, nil, dnd.wl.get_version(pool), WL_MARSHAL_FLAG_DESTROY)
		}
		if dnd.display != nil {
			_ = dnd.wl.display_flush(dnd.display)
		}
	}
	if dnd.active_shm_ptr != nil && dnd.active_shm_size > 0 {
		_ = posix.munmap(dnd.active_shm_ptr, c.size_t(dnd.active_shm_size))
		dnd.active_shm_ptr = nil
		dnd.active_shm_size = 0
	}
	for o in dnd.active_offers {
		if o.mime_type != "" {delete(o.mime_type, dnd.allocator)}
		if o.payload != nil {delete(o.payload, dnd.allocator)}
	}
	delete(dnd.active_offers)
	dnd.active_offers = nil
	dnd.active_provide_cb = nil
	dnd.active_provide_user_data = nil
	if dnd.active_accepted_mime != "" {
		delete(dnd.active_accepted_mime, dnd.allocator)
		dnd.active_accepted_mime = ""
	}
	dnd.active_action = .None
}

@(private)
wayland_dnd_shutdown :: proc(plat: ^SDL_Platform_State) {
	if plat == nil || plat.wayland_dnd == nil {return}
	dnd := cast(^Wayland_DnD_State)plat.wayland_dnd
	plat.wayland_dnd = nil
	wayland_dnd_cleanup_active(dnd)
	if dnd.wl.loaded {
		wl_destroy_offer(dnd, &dnd.dnd_offer)
		wl_destroy_offer(dnd, &dnd.sel_offer)
		if dnd.pointer != nil {
			if dnd.wl.get_version(dnd.pointer) >= 3 {
				_ = wl_call(&dnd.wl, dnd.pointer, WL_POINTER_RELEASE, nil, dnd.wl.get_version(dnd.pointer), WL_MARSHAL_FLAG_DESTROY)
			} else {
				dnd.wl.proxy_destroy(dnd.pointer)
			}
		}
		if dnd.data_device != nil {
			if dnd.wl.get_version(dnd.data_device) >= 2 {
				_ = wl_call(&dnd.wl, dnd.data_device, WL_DATA_DEVICE_RELEASE, nil, dnd.wl.get_version(dnd.data_device), WL_MARSHAL_FLAG_DESTROY)
			} else {
				dnd.wl.proxy_destroy(dnd.data_device)
			}
		}
		if dnd.data_device_mgr != nil {dnd.wl.proxy_destroy(dnd.data_device_mgr)}
		if dnd.seat != nil {dnd.wl.proxy_destroy(dnd.seat)}
		if dnd.shm != nil {dnd.wl.proxy_destroy(dnd.shm)}
		if dnd.compositor != nil {dnd.wl.proxy_destroy(dnd.compositor)}
		if dnd.registry != nil {dnd.wl.proxy_destroy(dnd.registry)}
		dynlib.unload_library(dnd.wl.lib)
	}
	free(dnd, dnd.allocator)
}

@(private)
wl_create_icon_surface :: proc(dnd: ^Wayland_DnD_State, rgba: []u8, w, h: i32) -> (surface, buffer, pool, shm_ptr: rawptr, shm_size: int, ok: bool) {
	if dnd.compositor == nil || dnd.shm == nil || w <= 0 || h <= 0 {return}
	needed := int(w) * int(h) * 4
	if len(rgba) < needed {return}

	dnd.drag_serial_counter += 1
	shm_name_buf: [64]u8
	c_name := fmt.bprintf(shm_name_buf[:], "/sati-dnd-%d-%d\x00", posix.getpid(), dnd.drag_serial_counter)
	cname := cstring(raw_data(c_name))
	fd := posix.shm_open(cname, {.RDWR, .CREAT, .EXCL}, {.IRUSR, .IWUSR})
	if fd < 0 {return}
	_ = posix.shm_unlink(cname)
	if posix.ftruncate(fd, posix.off_t(needed)) != .OK {
		posix.close(fd)
		return
	}
	mapped := posix.mmap(nil, c.size_t(needed), {.READ, .WRITE}, {.SHARED}, fd, 0)
	if mapped == posix.MAP_FAILED || mapped == nil {
		posix.close(fd)
		return
	}

	// Convert straight RGBA8 to premultiplied little-endian BGRA8 (WL_SHM_FORMAT_ARGB8888).
	dst := slice.from_ptr(cast(^u8)mapped, needed)
	for i := 0; i < needed; i += 4 {
		a := u32(rgba[i + 3])
		r := (u32(rgba[i + 0]) * a + 127) / 255
		g := (u32(rgba[i + 1]) * a + 127) / 255
		b := (u32(rgba[i + 2]) * a + 127) / 255
		dst[i + 0] = u8(b)
		dst[i + 1] = u8(g)
		dst[i + 2] = u8(r)
		dst[i + 3] = u8(a)
	}

	pool_args := [3]WL_Argument{{n = 0}, {h = i32(fd)}, {i = i32(needed)}}
	pool = wl_call(&dnd.wl, dnd.shm, WL_SHM_CREATE_POOL, dnd.wl.shm_pool_interface, dnd.wl.get_version(dnd.shm), 0, pool_args[:])
	posix.close(fd)
	if pool == nil {
		_ = posix.munmap(mapped, c.size_t(needed))
		return
	}

	buf_args := [6]WL_Argument{{n = 0}, {i = 0}, {i = w}, {i = h}, {i = w * 4}, {u = WL_SHM_FORMAT_ARGB8888}}
	buffer = wl_call(&dnd.wl, pool, WL_SHM_POOL_CREATE_BUFFER, dnd.wl.buffer_interface, dnd.wl.get_version(pool), 0, buf_args[:])

	surf_args := [1]WL_Argument{{n = 0}}
	surface = wl_call(&dnd.wl, dnd.compositor, WL_COMPOSITOR_CREATE_SURFACE, dnd.wl.surface_interface, dnd.wl.get_version(dnd.compositor), 0, surf_args[:])
	if buffer == nil || surface == nil {
		if surface != nil {
			_ = wl_call(&dnd.wl, surface, WL_SURFACE_DESTROY, nil, dnd.wl.get_version(surface), WL_MARSHAL_FLAG_DESTROY)
		}
		if buffer != nil {
			_ = wl_call(&dnd.wl, buffer, WL_BUFFER_DESTROY, nil, dnd.wl.get_version(buffer), WL_MARSHAL_FLAG_DESTROY)
		}
		_ = wl_call(&dnd.wl, pool, WL_SHM_POOL_DESTROY, nil, dnd.wl.get_version(pool), WL_MARSHAL_FLAG_DESTROY)
		_ = posix.munmap(mapped, c.size_t(needed))
		return {}, {}, {}, {}, 0, false
	}

	return surface, buffer, pool, mapped, needed, true
}

@(private)
wl_actions_mask :: proc(actions: External_Drag_Actions) -> u32 {
	mask: u32 = 0
	if .Copy in actions {mask |= WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY}
	if .Move in actions {mask |= WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE}
	if .Ask in actions {mask |= WL_DATA_DEVICE_MANAGER_DND_ACTION_ASK}
	if mask == 0 {mask = WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY}
	return mask
}

@(private)
wl_action_to_sati :: proc(act: u32) -> External_Drag_Action {
	switch act {
	case WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY: return .Copy
	case WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE: return .Move
	case WL_DATA_DEVICE_MANAGER_DND_ACTION_ASK:  return .Ask
	}
	return .None
}

@(private)
linux_start_external_drag :: proc(state: ^State, req: External_Drag_Request) -> bool {
	if state == nil || state.platform_window == nil {return false}
	has_offers := len(req.offers) > 0 || req.mime_type != "" || req.provide_cb != nil
	if !has_offers {return false}
	dnd := cast(^Wayland_DnD_State)state.sdl_platform.wayland_dnd
	if dnd == nil || !dnd.wl.loaded || dnd.data_device == nil || dnd.data_device_mgr == nil {
		log_warning("Wayland DnD: cannot start external drag", "Wayland data device is unavailable", "")
		return false
	}
	if dnd.last_button_serial == 0 {
		log_warning("Wayland DnD: cannot start external drag", "no active wl_pointer button press serial", "")
		return false
	}

	props := SDL.GetWindowProperties(state.platform_window)
	origin_surface := SDL.GetPointerProperty(props, SDL.PROP_WINDOW_WAYLAND_SURFACE_POINTER, nil)
	if origin_surface == nil {
		log_warning("Wayland DnD: cannot start external drag", "window has no wl_surface", "")
		return false
	}

	wayland_dnd_cleanup_active(dnd)

	src_args := [1]WL_Argument{{n = 0}}
	source := wl_call(&dnd.wl, dnd.data_device_mgr, WL_DATA_DEVICE_MANAGER_CREATE_DATA_SOURCE, dnd.wl.data_source_interface, dnd.wl.get_version(dnd.data_device_mgr), 0, src_args[:])
	if source == nil {return false}

	dnd.active_source = source
	dnd.active_offers.allocator = dnd.allocator
	dnd.active_provide_cb = req.provide_cb
	dnd.active_provide_user_data = req.provide_user_data

	has_utf8_text := false
	has_plain_text := false
	if len(req.offers) > 0 {
		for o in req.offers {
			if o.mime_type == "" {continue}
			if o.mime_type == "text/plain;charset=utf-8" {has_utf8_text = true}
			if o.mime_type == "text/plain" {has_plain_text = true}
			copied_payload: []u8
			if len(o.payload) > 0 {
				copied_payload = slice.clone(o.payload, dnd.allocator)
			}
			append(&dnd.active_offers, External_Drag_Offer{
				mime_type = strings.clone(o.mime_type, dnd.allocator),
				payload   = copied_payload,
			})
		}
	} else if req.mime_type != "" {
		if req.mime_type == "text/plain;charset=utf-8" {has_utf8_text = true}
		if req.mime_type == "text/plain" {has_plain_text = true}
		copied_payload: []u8
		if len(req.payload) > 0 {
			copied_payload = slice.clone(req.payload, dnd.allocator)
		}
		append(&dnd.active_offers, External_Drag_Offer{
			mime_type = strings.clone(req.mime_type, dnd.allocator),
			payload   = copied_payload,
		})
	}
	// Matching QtWayland QWaylandDataDevice::startDrag: Wayland requires at least one MIME offer.
	if len(dnd.active_offers) == 0 {
		append(&dnd.active_offers, External_Drag_Offer{
			mime_type = strings.clone("application/x-qt-avoid-empty-placeholder", dnd.allocator),
			payload   = slice.clone(transmute([]u8)string("1"), dnd.allocator),
		})
	}

	_ = dnd.wl.add_listener(source, &wl_data_source_listener, dnd)

	src_ver := dnd.wl.get_version(source)
	for o in dnd.active_offers {
		mime_c := strings.clone_to_cstring(o.mime_type, context.temp_allocator)
		offer_args := [1]WL_Argument{{s = mime_c}}
		_ = wl_call(&dnd.wl, source, WL_DATA_SOURCE_OFFER, nil, src_ver, 0, offer_args[:])
	}
	if has_utf8_text && !has_plain_text {
		plain_args := [1]WL_Argument{{s = "text/plain"}}
		_ = wl_call(&dnd.wl, source, WL_DATA_SOURCE_OFFER, nil, src_ver, 0, plain_args[:])
	}
	if dnd.data_device_mgr_ver >= 3 {
		act_args := [1]WL_Argument{{u = wl_actions_mask(req.actions)}}
		_ = wl_call(&dnd.wl, source, WL_DATA_SOURCE_SET_ACTIONS, nil, src_ver, 0, act_args[:])
	}

	icon_surface := rawptr(nil)
	icon_buffer := rawptr(nil)
	if len(req.icon_rgba) > 0 && req.icon_w > 0 && req.icon_h > 0 {
		if surf, buf, pool, mapped, shm_sz, icon_ok := wl_create_icon_surface(dnd, req.icon_rgba, req.icon_w, req.icon_h); icon_ok {
			dnd.active_surface = surf
			dnd.active_buffer = buf
			dnd.active_pool = pool
			dnd.active_shm_ptr = mapped
			dnd.active_shm_size = shm_sz
			icon_surface = surf
			icon_buffer = buf
		}
	}

	// QtWayland order: assign drag-icon role via start_drag first, then attach/scale/damage/commit icon surface.
	drag_args := [4]WL_Argument{
		{o = source},
		{o = origin_surface},
		{o = icon_surface},
		{u = dnd.last_button_serial},
	}
	_ = wl_call(&dnd.wl, dnd.data_device, WL_DATA_DEVICE_START_DRAG, nil, dnd.wl.get_version(dnd.data_device), 0, drag_args[:])

	if icon_surface != nil && icon_buffer != nil {
		surf_ver := dnd.wl.get_version(icon_surface)
		buf_scale := i32(1)
		if req.icon_scale > 1.0 && surf_ver >= 3 {
			buf_scale = max(i32(math.round(req.icon_scale)), 1)
			if buf_scale > 1 {
				scale_args := [1]WL_Argument{{i = buf_scale}}
				_ = wl_call(&dnd.wl, icon_surface, WL_SURFACE_SET_BUFFER_SCALE, nil, surf_ver, 0, scale_args[:])
			}
		}
		if surf_ver >= 5 {
			att := [3]WL_Argument{{o = icon_buffer}, {i = 0}, {i = 0}}
			off := [2]WL_Argument{{i = -req.hotspot.x}, {i = -req.hotspot.y}}
			_ = wl_call(&dnd.wl, icon_surface, WL_SURFACE_ATTACH, nil, surf_ver, 0, att[:])
			_ = wl_call(&dnd.wl, icon_surface, WL_SURFACE_OFFSET, nil, surf_ver, 0, off[:])
		} else {
			att := [3]WL_Argument{{o = icon_buffer}, {i = -req.hotspot.x}, {i = -req.hotspot.y}}
			_ = wl_call(&dnd.wl, icon_surface, WL_SURFACE_ATTACH, nil, surf_ver, 0, att[:])
		}
		dmg_w := max((req.icon_w + buf_scale - 1) / buf_scale, 1)
		dmg_h := max((req.icon_h + buf_scale - 1) / buf_scale, 1)
		dmg := [4]WL_Argument{{i = 0}, {i = 0}, {i = dmg_w}, {i = dmg_h}}
		_ = wl_call(&dnd.wl, icon_surface, WL_SURFACE_DAMAGE, nil, surf_ver, 0, dmg[:])
		_ = wl_call(&dnd.wl, icon_surface, WL_SURFACE_COMMIT, nil, surf_ver, 0)
	}

	set_external_drag_state(state, .Active, .None, "")
	_ = dnd.wl.display_flush(dnd.display)
	return true
}

@(private)
wl_on_registry_global :: proc "c" (data: rawptr, registry: rawptr, name: u32, iface_c: cstring, version: u32) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil || iface_c == nil {return}
	iface := string(iface_c)

	bind_global :: proc(api: ^WL_API, reg: rawptr, id: u32, wl_iface: ^WL_Interface, ver: u32) -> rawptr {
		args := [4]WL_Argument{{u = id}, {s = wl_iface.name}, {u = ver}, {n = 0}}
		return wl_call(api, reg, WL_REGISTRY_BIND, wl_iface, ver, 0, args[:])
	}

	switch iface {
	case "wl_compositor":
		dnd.compositor = bind_global(&dnd.wl, registry, name, dnd.wl.compositor_interface, min(version, 5))
	case "wl_shm":
		dnd.shm = bind_global(&dnd.wl, registry, name, dnd.wl.shm_interface, min(version, 1))
	case "wl_seat":
		dnd.seat = bind_global(&dnd.wl, registry, name, dnd.wl.seat_interface, min(version, 5))
		if dnd.seat != nil {
			_ = dnd.wl.add_listener(dnd.seat, &wl_seat_listener, dnd)
		}
	case "wl_data_device_manager":
		v := min(version, 3)
		dnd.data_device_mgr_ver = v
		dnd.data_device_mgr = bind_global(&dnd.wl, registry, name, dnd.wl.data_device_mgr_interface, v)
	}

	if dnd.seat != nil && dnd.data_device_mgr != nil && dnd.data_device == nil {
		args := [2]WL_Argument{{n = 0}, {o = dnd.seat}}
		dnd.data_device = wl_call(
			&dnd.wl,
			dnd.data_device_mgr,
			WL_DATA_DEVICE_MANAGER_GET_DATA_DEVICE,
			dnd.wl.data_device_interface,
			dnd.wl.get_version(dnd.data_device_mgr),
			0,
			args[:],
		)
		if dnd.data_device != nil {
			_ = dnd.wl.add_listener(dnd.data_device, &wl_data_device_listener, dnd)
		}
	}
}

@(private)
wl_on_registry_global_remove :: proc "c" (_: rawptr, _: rawptr, _: u32) {}

@(private)
wl_on_seat_capabilities :: proc "c" (data: rawptr, seat: rawptr, caps: u32) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil || seat == nil {return}
	has_ptr := (caps & WL_SEAT_CAPABILITY_POINTER) != 0
	if has_ptr && dnd.pointer == nil {
		args := [1]WL_Argument{{n = 0}}
		dnd.pointer = wl_call(&dnd.wl, seat, WL_SEAT_GET_POINTER, dnd.wl.pointer_interface, dnd.wl.get_version(seat), 0, args[:])
		if dnd.pointer != nil {
			_ = dnd.wl.add_listener(dnd.pointer, &wl_pointer_listener, dnd)
		}
	} else if !has_ptr && dnd.pointer != nil {
		if dnd.wl.get_version(dnd.pointer) >= 3 {
			_ = wl_call(&dnd.wl, dnd.pointer, WL_POINTER_RELEASE, nil, dnd.wl.get_version(dnd.pointer), WL_MARSHAL_FLAG_DESTROY)
		} else {
			dnd.wl.proxy_destroy(dnd.pointer)
		}
		dnd.pointer = nil
	}
}

@(private)
wl_on_seat_name :: proc "c" (_: rawptr, _: rawptr, _: cstring) {}

@(private)
wl_on_pointer_enter :: proc "c" (_: rawptr, _: rawptr, _: u32, _: rawptr, _, _: i32) {}
@(private)
wl_on_pointer_leave :: proc "c" (_: rawptr, _: rawptr, _: u32, _: rawptr) {}
@(private)
wl_on_pointer_motion :: proc "c" (_: rawptr, _: rawptr, _: u32, _, _: i32) {}
@(private)
wl_on_pointer_button :: proc "c" (data: rawptr, _: rawptr, serial: u32, _: u32, _: u32, state: u32) {
	dnd := cast(^Wayland_DnD_State)data
	if dnd != nil && state == 1 {
		dnd.last_button_serial = serial
	}
}
@(private)
wl_on_pointer_axis :: proc "c" (_: rawptr, _: rawptr, _: u32, _: u32, _: i32) {}
@(private)
wl_on_pointer_frame :: proc "c" (_: rawptr, _: rawptr) {}
@(private)
wl_on_pointer_axis_source :: proc "c" (_: rawptr, _: rawptr, _: u32) {}
@(private)
wl_on_pointer_axis_stop :: proc "c" (_: rawptr, _: rawptr, _: u32, _: u32) {}
@(private)
wl_on_pointer_axis_discrete :: proc "c" (_: rawptr, _: rawptr, _: u32, _: i32) {}
@(private)
wl_on_pointer_axis_value120 :: proc "c" (_: rawptr, _: rawptr, _: u32, _: i32) {}
@(private)
wl_on_pointer_axis_rel_dir :: proc "c" (_: rawptr, _: rawptr, _: u32, _: u32) {}
@(private)
wl_on_pointer_warp :: proc "c" (_: rawptr, _: rawptr, _, _: i32) {}

@(private)
wl_destroy_offer :: proc(dnd: ^Wayland_DnD_State, slot: ^rawptr) {
	if dnd == nil || slot == nil || slot^ == nil || !dnd.wl.loaded {return}
	offer := slot^
	slot^ = nil
	_ = wl_call(&dnd.wl, offer, WL_DATA_OFFER_DESTROY, nil, dnd.wl.get_version(offer), WL_MARSHAL_FLAG_DESTROY)
}

@(private)
wl_on_device_data_offer :: proc "c" (_: rawptr, _: rawptr, _: rawptr) {}

@(private)
wl_on_device_enter :: proc "c" (data: rawptr, _: rawptr, _: u32, _: rawptr, _, _: i32, offer: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil {return}
	if dnd.dnd_offer != offer {
		wl_destroy_offer(dnd, &dnd.dnd_offer)
		dnd.dnd_offer = offer
	}
}

@(private)
wl_on_device_leave :: proc "c" (data: rawptr, _: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil {return}
	wl_destroy_offer(dnd, &dnd.dnd_offer)
}

@(private)
wl_on_device_motion :: proc "c" (_: rawptr, _: rawptr, _: u32, _, _: i32) {}

@(private)
wl_on_device_drop :: proc "c" (data: rawptr, _: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil {return}
	wl_destroy_offer(dnd, &dnd.dnd_offer)
}

@(private)
wl_on_device_selection :: proc "c" (data: rawptr, _: rawptr, offer: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil {return}
	if dnd.sel_offer != offer {
		wl_destroy_offer(dnd, &dnd.sel_offer)
		dnd.sel_offer = offer
	}
}

@(private)
wl_find_offer_payload :: proc(dnd: ^Wayland_DnD_State, mime: string) -> (payload: []u8, owned_temp: bool) {
	if dnd == nil {return nil, false}
	for o in dnd.active_offers {
		if o.mime_type == mime && len(o.payload) > 0 {
			return o.payload, false
		}
	}
	if mime == "text/plain" {
		for o in dnd.active_offers {
			if o.mime_type == "text/plain;charset=utf-8" && len(o.payload) > 0 {
				return o.payload, false
			}
		}
	}
	if dnd.active_provide_cb != nil {
		if bytes, ok := dnd.active_provide_cb(mime, dnd.active_provide_user_data, context.temp_allocator); ok && len(bytes) > 0 {
			return bytes, true
		}
	}
	if len(dnd.active_offers) > 0 && len(dnd.active_offers[0].payload) > 0 {
		return dnd.active_offers[0].payload, false
	}
	return nil, false
}

@(private)
wl_on_source_target :: proc "c" (data: rawptr, source: rawptr, mime_c: cstring) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil || dnd.active_source != source {return}
	if dnd.active_accepted_mime != "" {
		delete(dnd.active_accepted_mime, dnd.allocator)
		dnd.active_accepted_mime = ""
	}
	if mime_c != nil {
		dnd.active_accepted_mime = strings.clone(string(mime_c), dnd.allocator)
	}
	if dnd.state != nil {
		set_external_drag_state(dnd.state, .Active, dnd.active_action, dnd.active_accepted_mime)
		request_frame(dnd.state.ctx)
	}
}

@(private)
wl_on_source_send :: proc "c" (data: rawptr, _: rawptr, mime_c: cstring, fd: i32) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	pfd := posix.FD(fd)
	defer posix.close(pfd)
	if dnd == nil {return}

	mime := mime_c != nil ? string(mime_c) : ""
	payload, _ := wl_find_offer_payload(dnd, mime)
	if len(payload) == 0 {return}

	// Match QtWayland QWaylandDataSource::data_source_send: ignore SIGPIPE and clear O_NONBLOCK
	// so large payloads (>64KB pipe buffer) write completely without truncating on EAGAIN.
	wayland_dnd_ignore_sigpipe()
	_ = posix.fcntl(pfd, .SETFL, c.int(posix.O_WRONLY))

	written := 0
	for written < len(payload) {
		rem := len(payload) - written
		n := posix.write(pfd, raw_data(payload[written:]), c.size_t(rem))
		if n < 0 {
			if posix.errno() == .EINTR {continue}
			break
		}
		if n == 0 {break}
		written += int(n)
	}
}

@(private)
wl_on_source_cancelled :: proc "c" (data: rawptr, source: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd != nil && dnd.active_source == source {
		if dnd.state != nil {
			set_external_drag_state(dnd.state, .Cancelled, .None, "", emit_result = true)
			request_frame(dnd.state.ctx)
		}
		wayland_dnd_cleanup_active(dnd)
	}
}

@(private)
wl_on_source_drop_performed :: proc "c" (data: rawptr, source: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd != nil && dnd.active_source == source && dnd.state != nil {
		set_external_drag_state(dnd.state, .Dropped, dnd.active_action, dnd.active_accepted_mime)
		request_frame(dnd.state.ctx)
	}
}

@(private)
wl_on_source_finished :: proc "c" (data: rawptr, source: rawptr) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd != nil && dnd.active_source == source {
		if dnd.state != nil {
			set_external_drag_state(dnd.state, .Finished, dnd.active_action, dnd.active_accepted_mime, emit_result = true)
			request_frame(dnd.state.ctx)
		}
		wayland_dnd_cleanup_active(dnd)
	}
}

@(private)
wl_on_source_action :: proc "c" (data: rawptr, source: rawptr, dnd_action: u32) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	if dnd == nil || dnd.active_source != source {return}
	dnd.active_action = wl_action_to_sati(dnd_action)
	if dnd.state != nil {
		set_external_drag_state(dnd.state, .Active, dnd.active_action, dnd.active_accepted_mime)
		request_frame(dnd.state.ctx)
	}
}
