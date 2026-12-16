#+build linux
package platform

import "base:runtime"
import "core:c"
import "core:mem"
import "core:strings"
import "core:sys/posix"

// --- src/presentation/wayland_shm/protocol_linux.odin ---

foreign import wayland "system:wayland-client"

@(private)
Proxy :: distinct rawptr

@(private)
Argument :: struct #raw_union {
	i: i32,
	u: u32,
	s: cstring,
	o: Proxy,
	fd: c.int,
}

@(private)
Message :: struct {
	name, signature: cstring,
	types: [^]^Interface,
}

@(private)
Interface :: struct {
	name: cstring,
	version, request_count: c.int,
	requests: [^]Message,
	event_count: c.int,
	events: [^]Message,
}

@(private)
foreign wayland {
	wl_display_connect :: proc "c" (name: cstring) -> Proxy ---
	wl_display_disconnect :: proc "c" (display: Proxy) ---
	wl_display_get_fd :: proc "c" (display: Proxy) -> posix.FD ---
	wl_display_dispatch :: proc "c" (display: Proxy) -> c.int ---
	wl_display_dispatch_pending :: proc "c" (display: Proxy) -> c.int ---
	wl_display_prepare_read :: proc "c" (display: Proxy) -> c.int ---
	wl_display_read_events :: proc "c" (display: Proxy) -> c.int ---
	wl_display_cancel_read :: proc "c" (display: Proxy) ---
	wl_display_flush :: proc "c" (display: Proxy) -> c.int ---
	wl_display_roundtrip :: proc "c" (display: Proxy) -> c.int ---
	wl_proxy_add_listener :: proc "c" (proxy: Proxy, listener, data: rawptr) -> c.int ---
	wl_proxy_destroy :: proc "c" (proxy: Proxy) ---
	wl_proxy_get_version :: proc "c" (proxy: Proxy) -> u32 ---
	wl_proxy_marshal_array_flags :: proc "c" (proxy: Proxy, opcode: u32, iface: ^Interface, version, flags: u32, args: [^]Argument) -> Proxy ---

	wl_registry_interface: Interface
	wl_compositor_interface: Interface
	wl_surface_interface: Interface
	wl_shm_interface: Interface
	wl_shm_pool_interface: Interface
	wl_buffer_interface: Interface
	wl_seat_interface: Interface
	wl_pointer_interface: Interface
	wl_keyboard_interface: Interface
	wl_data_device_manager_interface: Interface
	wl_data_device_interface: Interface
	wl_data_offer_interface: Interface
	wl_data_source_interface: Interface
}

@(private)
Surface_Request :: enum u32 {
	Destroy = 0, Attach = 1, Commit = 6, Set_Buffer_Scale = 8, Damage_Buffer = 9,
}

// Version 1 of the stable xdg-shell and optional xdg-decoration protocols.
// The wire opcodes below follow the XML order; unused constructors are never sent.
@(private)
Shell_Request :: enum u32 {Destroy, Create_Positioner, Get_Surface, Pong}
@(private)
Xdg_Surface_Request :: enum u32 {Destroy, Get_Toplevel, Get_Popup, Set_Geometry, Ack_Configure}
@(private)
Toplevel_Request :: enum u32 {Destroy, Set_Parent, Set_Title, Set_App_Id, Show_Menu, Move, Resize, Set_Max_Size, Set_Min_Size}
@(private)
Decoration_Manager_Request :: enum u32 {Destroy, Get_Toplevel_Decoration}
@(private)
Decoration_Request :: enum u32 {Destroy, Set_Mode}

@(private)
shell_positioner_types := [?]^Interface{&xdg_positioner_interface}
@(private)
shell_surface_types := [?]^Interface{&xdg_surface_interface, &wl_surface_interface}
@(private)
xdg_toplevel_types := [?]^Interface{&xdg_toplevel_interface}
@(private)
xdg_popup_types := [?]^Interface{&xdg_popup_interface, nil, &xdg_positioner_interface}
@(private)
decoration_types := [?]^Interface{&decoration_interface, &xdg_toplevel_interface}

@(private)
shell_requests := [?]Message{
	{"destroy", "", nil},
	{"create_positioner", "n", raw_data(shell_positioner_types[:])},
	{"get_xdg_surface", "no", raw_data(shell_surface_types[:])},
	{"pong", "u", nil},
}
@(private)
shell_events := [?]Message{{"ping", "u", nil}}
@(private)
shell_interface := Interface{"xdg_wm_base", 1, len(shell_requests), raw_data(shell_requests[:]), len(shell_events), raw_data(shell_events[:])}

@(private)
xdg_surface_requests := [?]Message{
	{"destroy", "", nil},
	{"get_toplevel", "n", raw_data(xdg_toplevel_types[:])},
	{"get_popup", "n?oo", raw_data(xdg_popup_types[:])},
	{"set_window_geometry", "iiii", nil},
	{"ack_configure", "u", nil},
}
@(private)
xdg_surface_events := [?]Message{{"configure", "u", nil}}
@(private)
xdg_surface_interface := Interface{"xdg_surface", 1, len(xdg_surface_requests), raw_data(xdg_surface_requests[:]), len(xdg_surface_events), raw_data(xdg_surface_events[:])}

@(private)
toplevel_requests := [?]Message{
	{"destroy", "", nil},
	{"set_parent", "?o", nil},
	{"set_title", "s", nil},
	{"set_app_id", "s", nil},
	{"show_window_menu", "ouii", nil},
	{"move", "ou", nil},
	{"resize", "ouu", nil},
	{"set_max_size", "ii", nil},
	{"set_min_size", "ii", nil},
}
@(private)
toplevel_events := [?]Message{{"configure", "iia", nil}, {"close", "", nil}}
@(private)
xdg_toplevel_interface := Interface{"xdg_toplevel", 1, len(toplevel_requests), raw_data(toplevel_requests[:]), len(toplevel_events), raw_data(toplevel_events[:])}

@(private)
decoration_manager_requests := [?]Message{{"destroy", "", nil}, {"get_toplevel_decoration", "no", raw_data(decoration_types[:])}}
@(private)
decoration_manager_interface := Interface{"zxdg_decoration_manager_v1", 1, len(decoration_manager_requests), raw_data(decoration_manager_requests[:]), 0, nil}

@(private)
decoration_requests := [?]Message{{"destroy", "", nil}, {"set_mode", "u", nil}}
@(private)
decoration_events := [?]Message{{"configure", "u", nil}}
@(private)
decoration_interface := Interface{"zxdg_toplevel_decoration_v1", 1, len(decoration_requests), raw_data(decoration_requests[:]), len(decoration_events), raw_data(decoration_events[:])}

@(private)
send :: proc "contextless" (proxy: Proxy, opcode: $Opcode, args: ..Argument) {
	_ = wl_proxy_marshal_array_flags(proxy, u32(opcode), nil, wl_proxy_get_version(proxy), 0, raw_data(args))
}

@(private)
create_proxy :: proc(proxy: Proxy, opcode: $Opcode, iface: ^Interface, args: ..Argument) -> Proxy {
	return wl_proxy_marshal_array_flags(proxy, u32(opcode), iface, wl_proxy_get_version(proxy), 0, raw_data(args))
}

@(private)
destroy_proxy :: proc(proxy: Proxy, opcode: $Opcode) {
	if proxy != nil {
		_ = wl_proxy_marshal_array_flags(proxy, u32(opcode), nil, wl_proxy_get_version(proxy), 1, nil)
	}
}

@(private)
bind :: proc "contextless" (registry: Proxy, name: u32, iface: ^Interface, version: u32) -> Proxy {
	args := [?]Argument{{u = name}, {s = iface.name}, {u = version}, {}}
	return wl_proxy_marshal_array_flags(registry, 0, iface, version, 0, raw_data(args[:]))
}

// --- src/presentation/wayland_shm/buffer_linux.odin ---

foreign import libc "system:c"
@(private)
foreign libc {
	memfd_create :: proc "c" (name: cstring, flags: c.uint) -> posix.FD ---
}

@(private)
BUFFER_COUNT :: 5
@(private)
MAX_BUFFER_BYTES :: 256 * 1024 * 1024
@(private)
POOL_GRANULARITY :: 1024 * 1024

@(private)
Buffer :: struct {
	handle, pool:  Proxy,
	pixels:        []u32,
	width, height: i32,
	busy:          bool,
	last_commit:   u64,
}

@(private)
available_buffer :: proc(window: ^Window, width, height: i32) -> ^Buffer {
	exact, reusable, empty: ^Buffer
	count := int(width) * int(height)
	for &buffer in window.buffers {
		if buffer.busy {continue}
		if buffer.handle != nil && buffer.width == width && buffer.height == height {
			if exact == nil || buffer.last_commit > exact.last_commit {exact = &buffer}
		} else if len(buffer.pixels) >= count {
			if reusable == nil || len(buffer.pixels) < len(reusable.pixels) {reusable = &buffer}
		} else if empty == nil || len(buffer.pixels) < len(empty.pixels) {
			empty = &buffer
		}
	}
	if exact != nil {return exact}
	if reusable != nil {return reusable}
	return empty
}

@(private)
prepare_buffer :: proc(buffer: ^Buffer, shm: Proxy, width, height: i32, transparent: bool) -> bool {
	if buffer.handle != nil && buffer.width == width && buffer.height == height {return true}
	needed := int(width) * int(height) * size_of(u32)
	if needed > len(buffer.pixels) * size_of(u32) {
		release_storage(buffer)
		size := (needed + POOL_GRANULARITY - 1) / POOL_GRANULARITY * POOL_GRANULARITY
		fd := memfd_create("sati-wayland-shm", 1) // MFD_CLOEXEC
		if fd < 0 {return false}
		defer posix.close(fd)
		if posix.ftruncate(fd, posix.off_t(size)) != .OK {return false}
		mapped := posix.mmap(nil, c.size_t(size), {.READ, .WRITE}, {.SHARED}, fd, 0)
		if mapped == posix.MAP_FAILED || mapped == nil {return false}
		buffer.pixels = ([^]u32)(mapped)[:size / size_of(u32)]
		buffer.pool = create_proxy(shm, 0, &wl_shm_pool_interface, {}, {fd = c.int(fd)}, {i = i32(size)})
		if buffer.pool == nil {
			release_storage(buffer)
			return false
		}
	}
	destroy_proxy(buffer.handle, 0)
	// ARGB8888 = 0, XRGB8888 = 1; both are mandatory wl_shm formats.
	format: u32 = transparent ? 0 : 1
	buffer.handle = create_proxy(buffer.pool, 0, &wl_buffer_interface, {}, {i = 0}, {i = width}, {i = height}, {i = width * 4}, {u = format})
	if buffer.handle == nil {return false}
	if wl_proxy_add_listener(buffer.handle, &buffer_listener, buffer) != 0 {
		destroy_proxy(buffer.handle, 0)
		buffer.handle = nil
		return false
	}
	buffer.width, buffer.height = width, height
	return true
}

@(private)
release_storage :: proc(buffer: ^Buffer) {
	destroy_proxy(buffer.handle, 0)
	destroy_proxy(buffer.pool, 1)
	if len(buffer.pixels) > 0 {
		_ = posix.munmap(raw_data(buffer.pixels), c.size_t(len(buffer.pixels) * size_of(u32)))
	}
	buffer^ = {}
}

@(private)
buffer_listener := [?]proc "c" (rawptr, Proxy){buffer_released}

@(private)
buffer_released :: proc "c" (data: rawptr, _: Proxy) {
	(cast(^Buffer)data).busy = false
}

// --- src/presentation/wayland_shm/window_linux.odin ---

Options :: struct {
	title, app_id: cstring,
	width, height: i32,
	transparent:   bool,
}

Frame :: struct {
	// Native-endian premultiplied 0xAARRGGBB. The slice is borrowed for the duration of paint.
	pixels:                        []u32,
	width, height:                 i32,
	logical_width, logical_height: i32,
	scale:                         i32,
}

Paint :: proc(frame: Frame, data: rawptr)
Open_Error :: enum {None, Invalid_Options, Out_Of_Memory, Connect, Globals, Surface}
Present_Result :: enum {Idle, Busy, Presented, Closed, Failed}

Window :: struct {
	allocator:          mem.Allocator,
	display, registry:  Proxy,
	compositor, shm:    Proxy,
	shell, decoration_manager: Proxy,
	surface, xdg_surface, toplevel, decoration: Proxy,
	width, height:      i32,
	pending_width, pending_height: i32,
	scale:              i32,
	serial:             u32,
	configured:         bool,
	ack_pending:        bool,
	dirty:              bool,
	closed:             bool,
	transparent:        bool,
	commit_count:       u64,
	buffers:            [BUFFER_COUNT]Buffer,
}

open :: proc(options: Options, allocator := context.allocator) -> (^Window, Open_Error) {
	if options.width <= 0 || options.height <= 0 {return nil, .Invalid_Options}
	window, err := new(Window, allocator)
	if err != nil {return nil, .Out_Of_Memory}
	window.allocator = allocator
	window.width, window.height = options.width, options.height
	window.scale = 1
	window.transparent = options.transparent

	ok := false
	defer if !ok {close(window)}
	window.display = wl_display_connect(nil)
	if window.display == nil {return nil, .Connect}
	window.registry = create_proxy(window.display, 1, &wl_registry_interface, {})
	if window.registry == nil ||
	   wl_proxy_add_listener(window.registry, &registry_listener, window) != 0 ||
	   wl_display_roundtrip(window.display) < 0 ||
	   window.compositor == nil || window.shm == nil || window.shell == nil {
		return nil, .Globals
	}

	window.surface = create_proxy(window.compositor, 0, &wl_surface_interface, {})
	if window.surface == nil || wl_proxy_add_listener(window.surface, &surface_listener, window) != 0 {
		return nil, .Surface
	}
	window.xdg_surface = create_proxy(window.shell, Shell_Request.Get_Surface, &xdg_surface_interface, {}, {o = window.surface})
	if window.xdg_surface == nil || wl_proxy_add_listener(window.xdg_surface, &xdg_surface_listener, window) != 0 {
		return nil, .Surface
	}
	window.toplevel = create_proxy(window.xdg_surface, Xdg_Surface_Request.Get_Toplevel, &xdg_toplevel_interface, {})
	if window.toplevel == nil || wl_proxy_add_listener(window.toplevel, &toplevel_listener, window) != 0 {
		return nil, .Surface
	}
	send(window.toplevel, Toplevel_Request.Set_Title, {s = options.title != nil ? options.title : "Sati"})
	send(window.toplevel, Toplevel_Request.Set_App_Id, {s = options.app_id != nil ? options.app_id : "org.sati"})
	send(window.toplevel, Toplevel_Request.Set_Min_Size, {i = 1}, {i = 1})
	if window.decoration_manager != nil {
		window.decoration = create_proxy(window.decoration_manager, Decoration_Manager_Request.Get_Toplevel_Decoration,
			&decoration_interface, {}, {o = window.toplevel})
		if window.decoration == nil || wl_proxy_add_listener(window.decoration, &decoration_listener, window) != 0 {
			return nil, .Surface
		}
		send(window.decoration, Decoration_Request.Set_Mode, {u = 2}) // server-side
	}

	send(window.surface, Surface_Request.Commit) // Request the initial configure without attaching a buffer.
	ok = true
	return window, .None
}

close :: proc(window: ^Window) {
	if window == nil {return}
	if window.display != nil {
		destroy_proxy(window.decoration, Decoration_Request.Destroy)
		destroy_proxy(window.toplevel, Toplevel_Request.Destroy)
		destroy_proxy(window.xdg_surface, Xdg_Surface_Request.Destroy)
		destroy_proxy(window.surface, Surface_Request.Destroy)
		for &buffer in window.buffers {release_storage(&buffer)}
		destroy_proxy(window.decoration_manager, Decoration_Manager_Request.Destroy)
		destroy_proxy(window.shell, Shell_Request.Destroy)
		for proxy in ([3]Proxy{window.shm, window.compositor, window.registry}) {
			if proxy != nil {wl_proxy_destroy(proxy)}
		}
		wl_display_disconnect(window.display)
	}
	free(window, window.allocator)
}

// All calls belong on the thread that owns the connection. Invalidate before
// presenting whenever the scene changes. Calls to present coalesce redraws.
invalidate :: proc(window: ^Window) {
	window.dirty = true
}

// Wait for compositor events (including configures, releases, and close).
// Call after present returns Idle or Busy. A redraw requested from inside the
// paint callback is still pending after present returns Presented.
dispatch :: proc(window: ^Window) -> bool {
	return !window.closed && wl_display_dispatch(window.display) >= 0
}

// Paint the newest configured size into a released buffer and commit it.
// Busy never waits or overwrites a buffer still owned by the compositor.
present :: proc(window: ^Window, paint: Paint, data: rawptr = nil) -> Present_Result {
	if paint == nil || wl_display_dispatch_pending(window.display) < 0 {return .Failed}
	if window.closed {return .Closed}
	if !window.configured || !window.dirty {return .Idle}

	width := i64(window.width) * i64(window.scale)
	height := i64(window.height) * i64(window.scale)
	if width <= 0 || height <= 0 || width > MAX_BUFFER_BYTES / 4 / height {return .Failed}
	buffer := available_buffer(window, i32(width), i32(height))
	if buffer == nil {return .Busy}
	if !prepare_buffer(buffer, window.shm, i32(width), i32(height), window.transparent) {return .Failed}

	frame := Frame{
		pixels         = buffer.pixels[:int(width * height)],
		width          = i32(width),
		height         = i32(height),
		logical_width  = window.width,
		logical_height = window.height,
		scale          = window.scale,
	}
	window.dirty = false
	paint(frame, data)
	if window.ack_pending {
		send(window.xdg_surface, Xdg_Surface_Request.Ack_Configure, {u = window.serial})
		window.ack_pending = false
	}
	send(window.surface, Surface_Request.Set_Buffer_Scale, {i = window.scale})
	send(window.surface, Surface_Request.Attach, {o = buffer.handle}, {i = 0}, {i = 0})
	send(window.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = frame.width}, {i = frame.height})
	send(window.surface, Surface_Request.Commit)
	window.commit_count += 1
	buffer.last_commit = window.commit_count
	buffer.busy = true
	if wl_display_flush(window.display) < 0 && posix.get_errno() != .EAGAIN {return .Failed}
	return .Presented
}

@(private)
registry_listener := struct {
	global: proc "c" (data: rawptr, proxy: Proxy, name: u32, iface: cstring, version: u32),
	remove: proc "c" (data: rawptr, proxy: Proxy, name: u32),
}{registry_global, registry_remove}

@(private)
registry_global :: proc "c" (data: rawptr, registry: Proxy, name: u32, iface: cstring, version: u32) {
	window := cast(^Window)data
	switch string(iface) {
	case "wl_compositor":
		version := min(version, u32(wl_surface_interface.version), 6)
		if version >= 4 && window.compositor == nil {
			window.compositor = bind(registry, name, &wl_compositor_interface, version)
		}
	case "wl_shm":
		if window.shm == nil {window.shm = bind(registry, name, &wl_shm_interface, 1)}
	case "xdg_wm_base":
		if window.shell == nil {
			window.shell = bind(registry, name, &shell_interface, 1)
			if window.shell != nil {_ = wl_proxy_add_listener(window.shell, &shell_listener, nil)}
		}
	case "zxdg_decoration_manager_v1":
		if window.decoration_manager == nil {window.decoration_manager = bind(registry, name, &decoration_manager_interface, 1)}
	}
}

@(private)
registry_remove :: proc "c" (_: rawptr, _: Proxy, _: u32) {}

@(private)
shell_listener := [?]proc "c" (rawptr, Proxy, u32){shell_ping}
@(private)
shell_ping :: proc "c" (_: rawptr, shell: Proxy, serial: u32) {
	send(shell, Shell_Request.Pong, {u = serial})
}

@(private)
surface_listener := struct {
	enter, leave: proc "c" (rawptr, Proxy, Proxy),
	preferred_scale: proc "c" (rawptr, Proxy, i32),
	preferred_transform: proc "c" (rawptr, Proxy, u32),
}{output_changed, output_changed, preferred_scale, preferred_transform}

@(private)
output_changed :: proc "c" (_: rawptr, _: Proxy, _: Proxy) {}
@(private)
preferred_transform :: proc "c" (_: rawptr, _: Proxy, _: u32) {}
@(private)
preferred_scale :: proc "c" (data: rawptr, _: Proxy, scale: i32) {
	window := cast(^Window)data
	if scale > 0 && scale != window.scale {
		window.scale = scale
		window.dirty = true
	}
}

@(private)
xdg_surface_listener := [?]proc "c" (rawptr, Proxy, u32){configured}
@(private)
configured :: proc "c" (data: rawptr, _: Proxy, serial: u32) {
	window := cast(^Window)data
	if window.pending_width > 0 {window.width = window.pending_width}
	if window.pending_height > 0 {window.height = window.pending_height}
	window.pending_width, window.pending_height = 0, 0
	window.serial = serial
	window.configured = true
	window.ack_pending = true
	window.dirty = true
}

@(private)
toplevel_listener := struct {
	configure: proc "c" (rawptr, Proxy, i32, i32, rawptr),
	close: proc "c" (rawptr, Proxy),
}{toplevel_configure, toplevel_close}

@(private)
toplevel_configure :: proc "c" (data: rawptr, _: Proxy, width, height: i32, _: rawptr) {
	window := cast(^Window)data
	window.pending_width, window.pending_height = width, height
}

@(private)
toplevel_close :: proc "c" (data: rawptr, _: Proxy) {
	(cast(^Window)data).closed = true
}

@(private)
decoration_listener := [?]proc "c" (rawptr, Proxy, u32){decoration_configure}
@(private)
decoration_configure :: proc "c" (_: rawptr, _: Proxy, _: u32) {}

// --- src/presentation/wayland_shm/external_linux.odin ---

SHM_Damage_Rect :: struct {
	left, top, right, bottom: i32,
}

// Attaches a 5-buffer wl_shm presentation ring to an externally-owned
// wl_display and wl_surface (e.g. an SDL window on native Wayland).
// Never destroys the caller's display or surface.
External_Surface :: struct {
	allocator:    mem.Allocator,
	display:      Proxy,
	surface:      Proxy,
	registry:     Proxy,
	shm:          Proxy,
	transparent:  bool,
	commit_count: u64,
	buffers:      [BUFFER_COUNT]Buffer,
	slot_valid:   [BUFFER_COUNT]bool,
	slot_dirty:   [BUFFER_COUNT]SHM_Damage_Rect,
}

attach_external :: proc(display, surface: rawptr, transparent := false, allocator := context.allocator) -> (^External_Surface, bool) {
	if display == nil || surface == nil {return nil, false}
	ext, err := new(External_Surface, allocator)
	if err != nil {return nil, false}
	ext.allocator = allocator
	ext.display = Proxy(display)
	ext.surface = Proxy(surface)
	ext.transparent = transparent

	ok := false
	defer if !ok {detach_external(ext)}

	ext.registry = create_proxy(ext.display, 1, &wl_registry_interface, {})
	if ext.registry == nil ||
	   wl_proxy_add_listener(ext.registry, &ext_registry_listener, ext) != 0 ||
	   wl_display_roundtrip(ext.display) < 0 ||
	   ext.shm == nil {
		return nil, false
	}
	ok = true
	return ext, true
}

detach_external :: proc(ext: ^External_Surface) {
	if ext == nil {return}
	for &buffer in ext.buffers {release_storage(&buffer)}
	if ext.shm != nil {wl_proxy_destroy(ext.shm)}
	if ext.registry != nil {wl_proxy_destroy(ext.registry)}
	free(ext, ext.allocator)
}

@(private)
union_damage :: proc(a, b: SHM_Damage_Rect) -> SHM_Damage_Rect {
	if a.left >= a.right || a.top >= a.bottom {return b}
	if b.left >= b.right || b.top >= b.bottom {return a}
	return {min(a.left, b.left), min(a.top, b.top), max(a.right, b.right), max(a.bottom, b.bottom)}
}

external_acquire :: proc(ext: ^External_Surface, width, height: i32) -> (pixels: []u32, slot: int, slot_dirty: SHM_Damage_Rect, full_paint: bool, ok: bool) {
	if ext == nil || width <= 0 || height <= 0 {return nil, -1, {}, true, false}
	if i64(width) > MAX_BUFFER_BYTES / 4 / i64(height) {return nil, -1, {}, true, false}
	_ = wl_display_dispatch_pending(ext.display)

	// Select newest-free matching buffer (smallest accumulated dirty region), or smallest reusable/empty slot.
	exact, reusable, empty := -1, -1, -1
	count := int(width) * int(height)
	for i in 0..<BUFFER_COUNT {
		buf := &ext.buffers[i]
		if buf.busy {continue}
		if buf.handle != nil && buf.width == width && buf.height == height {
			if exact < 0 || buf.last_commit > ext.buffers[exact].last_commit {exact = i}
		} else if len(buf.pixels) >= count {
			if reusable < 0 || len(buf.pixels) < len(ext.buffers[reusable].pixels) {reusable = i}
		} else if empty < 0 || len(buf.pixels) < len(ext.buffers[empty].pixels) {
			empty = i
		}
	}
	chosen := exact
	if chosen < 0 {chosen = reusable}
	if chosen < 0 {chosen = empty}
	if chosen < 0 {return nil, -1, {}, true, false}

	buf := &ext.buffers[chosen]
	same_size := buf.handle != nil && buf.width == width && buf.height == height
	if !prepare_buffer(buf, ext.shm, width, height, ext.transparent) {return nil, -1, {}, true, false}
	if !same_size {
		ext.slot_valid[chosen] = false
		ext.slot_dirty[chosen] = {0, 0, width, height}
	}
	needs_full := !ext.slot_valid[chosen]
	dirty := needs_full ? SHM_Damage_Rect{0, 0, width, height} : ext.slot_dirty[chosen]
	return buf.pixels[:count], chosen, dirty, needs_full, true
}

external_commit :: proc(ext: ^External_Surface, slot: int, width, height: i32, damage: SHM_Damage_Rect = {}) -> bool {
	if ext == nil || slot < 0 || slot >= BUFFER_COUNT {return false}
	buf := &ext.buffers[slot]
	if buf.handle == nil {return false}

	dmg := damage
	if dmg.left >= dmg.right || dmg.top >= dmg.bottom {
		dmg = {0, 0, width, height}
	}
	dmg.left = clamp(dmg.left, 0, width)
	dmg.top = clamp(dmg.top, 0, height)
	dmg.right = clamp(dmg.right, dmg.left, width)
	dmg.bottom = clamp(dmg.bottom, dmg.top, height)

	send(ext.surface, Surface_Request.Attach, {o = buf.handle}, {i = 0}, {i = 0})
	send(ext.surface, Surface_Request.Damage_Buffer, {i = dmg.left}, {i = dmg.top}, {i = dmg.right - dmg.left}, {i = dmg.bottom - dmg.top})
	send(ext.surface, Surface_Request.Commit)
	ext.commit_count += 1
	buf.last_commit = ext.commit_count
	buf.busy = true

	ext.slot_valid[slot] = true
	ext.slot_dirty[slot] = {}
	for j in 0..<BUFFER_COUNT {
		if j == slot || !ext.slot_valid[j] {continue}
		ext.slot_dirty[j] = union_damage(ext.slot_dirty[j], dmg)
	}

	if wl_display_flush(ext.display) < 0 && posix.get_errno() != .EAGAIN {return false}
	return true
}

// Commit the surface without attaching a new buffer so SDL's Wayland
// surface_frame_done callback fires during interactive resize even when
// the current frame's pixels did not change.
external_commit_noop :: proc(ext: ^External_Surface) -> bool {
	if ext == nil {return false}
	send(ext.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = 1}, {i = 1})
	send(ext.surface, Surface_Request.Commit)
	if wl_display_flush(ext.display) < 0 && posix.get_errno() != .EAGAIN {return false}
	return true
}

@(private)
ext_registry_listener := struct {
	global: proc "c" (data: rawptr, proxy: Proxy, name: u32, iface: cstring, version: u32),
	remove: proc "c" (data: rawptr, proxy: Proxy, name: u32),
}{ext_registry_global, registry_remove}

@(private)
ext_registry_global :: proc "c" (data: rawptr, registry: Proxy, name: u32, iface: cstring, version: u32) {
	ext := cast(^External_Surface)data
	if string(iface) == "wl_shm" && ext.shm == nil {
		ext.shm = bind(registry, name, &wl_shm_interface, 1)
	}
}

// -----------------------------------------------------------------------------
// Native Wayland Backend (wl_seat, xkbcommon, cursor-shape, xdg_popup,
// xdg_wm_dialog_v1, wl_data_device clipboard/DND, primary-selection, IME v3)
// -----------------------------------------------------------------------------

foreign import xkb "system:xkbcommon"

@(private)
foreign xkb {
	xkb_context_new :: proc "c" (flags: c.int) -> rawptr ---
	xkb_context_unref :: proc "c" (ctx: rawptr) ---
	xkb_keymap_new_from_buffer :: proc "c" (ctx: rawptr, buffer: cstring, length: c.size_t, format: c.int, flags: c.int) -> rawptr ---
	xkb_keymap_unref :: proc "c" (keymap: rawptr) ---
	xkb_keymap_key_repeats :: proc "c" (keymap: rawptr, key: u32) -> c.int ---
	xkb_state_new :: proc "c" (keymap: rawptr) -> rawptr ---
	xkb_state_unref :: proc "c" (state: rawptr) ---
	xkb_state_update_mask :: proc "c" (state: rawptr, depressed_mods, latched_mods, locked_mods, depressed_layout, latched_layout, locked_layout: u32) -> c.int ---
	xkb_state_key_get_one_sym :: proc "c" (state: rawptr, key: u32) -> u32 ---
	xkb_state_key_get_utf8 :: proc "c" (state: rawptr, key: u32, buffer: [^]u8, size: c.size_t) -> c.int ---
	xkb_state_mod_name_is_active :: proc "c" (state: rawptr, name: cstring, type: c.int) -> c.int ---
}

@(private)
XKB_KEYMAP_FORMAT_TEXT_V1 :: 1
@(private)
XKB_STATE_MODS_EFFECTIVE :: 8

// Additional Wayland protocol interfaces (opcodes & signatures verified from system XMLs).

@(private)
Seat_Request :: enum u32 {Get_Pointer = 0, Get_Keyboard = 1, Get_Touch = 2, Release = 3}
@(private)
Pointer_Request :: enum u32 {Set_Cursor = 0, Release = 1}
@(private)
Keyboard_Request :: enum u32 {Release = 0}

@(private)
Data_Device_Manager_Request :: enum u32 {Create_Data_Source = 0, Get_Data_Device = 1, Release = 2}
@(private)
Data_Device_Request :: enum u32 {Start_Drag = 0, Set_Selection = 1, Release = 2}
@(private)
Data_Offer_Request :: enum u32 {Accept = 0, Receive = 1, Destroy = 2, Finish = 3, Set_Actions = 4}
@(private)
Data_Source_Request :: enum u32 {Offer = 0, Destroy = 1, Set_Actions = 2}

@(private)
Positioner_Request :: enum u32 {Destroy = 0, Set_Size = 1, Set_Anchor_Rect = 2, Set_Anchor = 3, Set_Gravity = 4, Set_Constraint_Adjustment = 5, Set_Offset = 6}
@(private)
Popup_Request :: enum u32 {Destroy = 0, Grab = 1, Reposition = 2}

@(private)
Cursor_Shape_Manager_Request :: enum u32 {Destroy = 0, Get_Pointer = 1}
@(private)
Cursor_Shape_Device_Request :: enum u32 {Destroy = 0, Set_Shape = 1}

@(private)
Wm_Dialog_Request :: enum u32 {Destroy = 0, Get_Xdg_Dialog = 1}
@(private)
Xdg_Dialog_Request :: enum u32 {Destroy = 0, Set_Modal = 1, Unset_Modal = 2}

@(private)
Text_Input_Manager_V3_Request :: enum u32 {Destroy = 0, Get_Text_Input = 1}
@(private)
Text_Input_V3_Request :: enum u32 {Destroy = 0, Enable = 1, Disable = 2, Set_Surrounding_Text = 3, Set_Text_Change_Cause = 4, Set_Content_Type = 5, Set_Cursor_Rectangle = 6, Commit = 7}

@(private)
Primary_Selection_Manager_Request :: enum u32 {Create_Source = 0, Get_Device = 1, Destroy = 2}
@(private)
Primary_Selection_Device_Request :: enum u32 {Set_Selection = 0, Destroy = 1}
@(private)
Primary_Selection_Offer_Request :: enum u32 {Receive = 0, Destroy = 1}
@(private)
Primary_Selection_Source_Request :: enum u32 {Offer = 0, Destroy = 1}

// Protocol interface descriptors
@(private)
xdg_positioner_requests := [?]Message{
	{"destroy", "", nil},
	{"set_size", "ii", nil},
	{"set_anchor_rect", "iiii", nil},
	{"set_anchor", "u", nil},
	{"set_gravity", "u", nil},
	{"set_constraint_adjustment", "u", nil},
	{"set_offset", "ii", nil},
}
@(private)
xdg_positioner_interface := Interface{"xdg_positioner", 1, len(xdg_positioner_requests), raw_data(xdg_positioner_requests[:]), 0, nil}

@(private)
xdg_popup_grab_types := [?]^Interface{&wl_seat_interface, nil}
@(private)
xdg_popup_requests := [?]Message{
	{"destroy", "", nil},
	{"grab", "ou", raw_data(xdg_popup_grab_types[:])},
}
@(private)
xdg_popup_events := [?]Message{
	{"configure", "iiii", nil},
	{"popup_done", "", nil},
}
@(private)
xdg_popup_interface := Interface{"xdg_popup", 1, len(xdg_popup_requests), raw_data(xdg_popup_requests[:]), len(xdg_popup_events), raw_data(xdg_popup_events[:])}

@(private)
cursor_shape_get_pointer_types := [?]^Interface{&wp_cursor_shape_device_v1_interface, &wl_pointer_interface}
@(private)
cursor_shape_manager_requests := [?]Message{
	{"destroy", "", nil},
	{"get_pointer", "no", raw_data(cursor_shape_get_pointer_types[:])},
}
@(private)
wp_cursor_shape_manager_v1_interface := Interface{"wp_cursor_shape_manager_v1", 1, len(cursor_shape_manager_requests), raw_data(cursor_shape_manager_requests[:]), 0, nil}

@(private)
cursor_shape_device_requests := [?]Message{
	{"destroy", "", nil},
	{"set_shape", "uu", nil},
}
@(private)
wp_cursor_shape_device_v1_interface := Interface{"wp_cursor_shape_device_v1", 1, len(cursor_shape_device_requests), raw_data(cursor_shape_device_requests[:]), 0, nil}

@(private)
xdg_wm_dialog_types := [?]^Interface{&xdg_dialog_v1_interface, &xdg_toplevel_interface}
@(private)
xdg_wm_dialog_requests := [?]Message{
	{"destroy", "", nil},
	{"get_xdg_dialog", "no", raw_data(xdg_wm_dialog_types[:])},
}
@(private)
xdg_wm_dialog_v1_interface := Interface{"xdg_wm_dialog_v1", 1, len(xdg_wm_dialog_requests), raw_data(xdg_wm_dialog_requests[:]), 0, nil}

@(private)
xdg_dialog_requests := [?]Message{
	{"destroy", "", nil},
	{"set_modal", "", nil},
	{"unset_modal", "", nil},
}
@(private)
xdg_dialog_v1_interface := Interface{"xdg_dialog_v1", 1, len(xdg_dialog_requests), raw_data(xdg_dialog_requests[:]), 0, nil}

@(private)
text_input_mgr_types := [?]^Interface{&zwp_text_input_v3_interface, &wl_seat_interface}
@(private)
text_input_mgr_requests := [?]Message{
	{"destroy", "", nil},
	{"get_text_input", "no", raw_data(text_input_mgr_types[:])},
}
@(private)
zwp_text_input_manager_v3_interface := Interface{"zwp_text_input_manager_v3", 1, len(text_input_mgr_requests), raw_data(text_input_mgr_requests[:]), 0, nil}

@(private)
text_input_surface_types := [?]^Interface{&wl_surface_interface}
@(private)
text_input_v3_requests := [?]Message{
	{"destroy", "", nil},
	{"enable", "", nil},
	{"disable", "", nil},
	{"set_surrounding_text", "sii", nil},
	{"set_text_change_cause", "u", nil},
	{"set_content_type", "uu", nil},
	{"set_cursor_rectangle", "iiii", nil},
	{"commit", "", nil},
}
@(private)
text_input_v3_events := [?]Message{
	{"enter", "o", raw_data(text_input_surface_types[:])},
	{"leave", "o", raw_data(text_input_surface_types[:])},
	{"preedit_string", "?sii", nil},
	{"commit_string", "?s", nil},
	{"delete_surrounding_text", "uu", nil},
	{"done", "u", nil},
}
@(private)
zwp_text_input_v3_interface := Interface{"zwp_text_input_v3", 1, len(text_input_v3_requests), raw_data(text_input_v3_requests[:]), len(text_input_v3_events), raw_data(text_input_v3_events[:])}

@(private)
psel_create_source_types := [?]^Interface{&zwp_primary_selection_source_v1_interface}
@(private)
psel_get_device_types := [?]^Interface{&zwp_primary_selection_device_v1_interface, &wl_seat_interface}
@(private)
psel_mgr_requests := [?]Message{
	{"create_source", "n", raw_data(psel_create_source_types[:])},
	{"get_device", "no", raw_data(psel_get_device_types[:])},
	{"destroy", "", nil},
}
@(private)
zwp_primary_selection_device_manager_v1_interface := Interface{"zwp_primary_selection_device_manager_v1", 1, len(psel_mgr_requests), raw_data(psel_mgr_requests[:]), 0, nil}

@(private)
psel_set_sel_types := [?]^Interface{&zwp_primary_selection_source_v1_interface, nil}
@(private)
psel_dev_requests := [?]Message{
	{"set_selection", "?ou", raw_data(psel_set_sel_types[:])},
	{"destroy", "", nil},
}
@(private)
psel_offer_types := [?]^Interface{&zwp_primary_selection_offer_v1_interface}
@(private)
psel_dev_events := [?]Message{
	{"data_offer", "n", raw_data(psel_offer_types[:])},
	{"selection", "?o", raw_data(psel_offer_types[:])},
}
@(private)
zwp_primary_selection_device_v1_interface := Interface{"zwp_primary_selection_device_v1", 1, len(psel_dev_requests), raw_data(psel_dev_requests[:]), len(psel_dev_events), raw_data(psel_dev_events[:])}

@(private)
psel_offer_requests := [?]Message{{"receive", "sh", nil}, {"destroy", "", nil}}
@(private)
psel_offer_events := [?]Message{{"offer", "s", nil}}
@(private)
zwp_primary_selection_offer_v1_interface := Interface{"zwp_primary_selection_offer_v1", 1, len(psel_offer_requests), raw_data(psel_offer_requests[:]), len(psel_offer_events), raw_data(psel_offer_events[:])}

@(private)
psel_source_requests := [?]Message{{"offer", "s", nil}, {"destroy", "", nil}}
@(private)
psel_source_events := [?]Message{{"send", "sh", nil}, {"cancelled", "", nil}}
@(private)
zwp_primary_selection_source_v1_interface := Interface{"zwp_primary_selection_source_v1", 1, len(psel_source_requests), raw_data(psel_source_requests[:]), len(psel_source_events), raw_data(psel_source_events[:])}

// Cursor_Kind -> wp_cursor_shape_device_v1::shape (verified from cursor-shape-v1.xml).
cursor_kind_to_wp_shape :: proc(kind: Cursor_Kind) -> u32 {
	switch kind {
	case .Default:                    return 1
	case .Context_Menu:               return 2
	case .Help:                       return 3
	case .Pointer:                    return 4
	case .Progress:                   return 5
	case .Wait:                       return 6
	case .Cell:                       return 7
	case .Crosshair:                  return 8
	case .Text:                       return 9
	case .Vertical_Text:              return 10
	case .Alias:                      return 11
	case .Copy:                       return 12
	case .Move:                       return 13
	case .No_Drop:                    return 14
	case .Not_Allowed:                return 15
	case .Grab:                       return 16
	case .Grabbing:                   return 17
	case .Resize_East:                return 18
	case .Resize_North:               return 19
	case .Resize_Northeast:           return 20
	case .Resize_Northwest:           return 21
	case .Resize_South:               return 22
	case .Resize_Southeast:           return 23
	case .Resize_Southwest:           return 24
	case .Resize_West:                return 25
	case .Resize_Horizontal:          return 26
	case .Resize_Vertical:            return 27
	case .Resize_Northeast_Southwest: return 28
	case .Resize_Northwest_Southeast: return 29
	case .Resize_Column:              return 30
	case .Resize_Row:                 return 31
	case .All_Scroll:                 return 32
	case .Zoom_In:                    return 33
	case .Zoom_Out:                   return 34
	}
	return 1
}

// XKB keysym -> Sati Key.
xkb_keysym_to_key :: proc(sym: u32) -> Key {
	if sym >= 'a' && sym <= 'z' {return Key(int(Key.A) + int(sym - 'a'))}
	if sym >= 'A' && sym <= 'Z' {return Key(int(Key.A) + int(sym - 'A'))}
	if sym >= '0' && sym <= '9' {return Key(int(Key.Num_0) + int(sym - '0'))}
	switch sym {
	case 0x0020: return .Space
	case 0x002d: return .Minus
	case 0x003d: return .Equal
	case 0x005b: return .Left_Bracket
	case 0x005d: return .Right_Bracket
	case 0x005c: return .Backslash
	case 0x003b: return .Semicolon
	case 0x0027: return .Apostrophe
	case 0x0060: return .Grave
	case 0x002c: return .Comma
	case 0x002e: return .Period
	case 0x002f: return .Slash
	case 0xff08: return .Backspace
	case 0xff09, 0xfe20: return .Tab
	case 0xff0d: return .Enter
	case 0xff8d: return .Keypad_Enter
	case 0xff1b: return .Escape
	case 0xffff: return .Delete
	case 0xff63: return .Insert
	case 0xff50: return .Home
	case 0xff51: return .Left
	case 0xff52: return .Up
	case 0xff53: return .Right
	case 0xff54: return .Down
	case 0xff55: return .Page_Up
	case 0xff56: return .Page_Down
	case 0xff57: return .End
	case 0xff67: return .Menu
	case 0xffbe: return .F1;  case 0xffbf: return .F2;  case 0xffc0: return .F3;  case 0xffc1: return .F4
	case 0xffc2: return .F5;  case 0xffc3: return .F6;  case 0xffc4: return .F7;  case 0xffc5: return .F8
	case 0xffc6: return .F9;  case 0xffc7: return .F10; case 0xffc8: return .F11; case 0xffc9: return .F12
	case 0xffe1: return .Left_Shift
	case 0xffe2: return .Right_Shift
	case 0xffe3: return .Left_Ctrl
	case 0xffe4: return .Right_Ctrl
	case 0xffe9: return .Left_Alt
	case 0xffea: return .Right_Alt
	case 0xffeb: return .Left_Super
	case 0xffec: return .Right_Super
	}
	return .None
}

@(private)
linux_btn_to_mouse_button :: proc(btn: u32) -> (Mouse_Button, bool) {
	switch btn {
	case 0x110: return .Left, true
	case 0x111: return .Right, true
	case 0x112: return .Middle, true
	case 0x113: return .X1, true
	case 0x114: return .X2, true
	}
	return .Left, false
}

@(private)
resize_edge_to_xdg :: proc(edge: Resize_Edge) -> u32 {
	switch edge {
	case .Top:          return 1
	case .Bottom:       return 2
	case .Left:         return 4
	case .Top_Left:     return 5
	case .Bottom_Left:  return 6
	case .Right:        return 8
	case .Top_Right:    return 9
	case .Bottom_Right: return 10
	}
	return 0
}

// -----------------------------------------------------------------------------
// Native Wayland Multi-Window Backend State
// -----------------------------------------------------------------------------

@(private)
WL_Offer :: struct {
	proxy:      Proxy,
	is_primary: bool,
	allocator:  mem.Allocator,
	mimes:      [dynamic]string,
}

@(private)
WL_Source :: struct {
	proxy:      Proxy,
	is_primary: bool,
	allocator:  mem.Allocator,
	entries:    map[string][]u8,
	backend:    ^Wayland_Backend,
}

@(private)
WL_Window :: struct {
	handle:      Window_Handle,
	backend:     ^Wayland_Backend,
	role:        Window_Role,
	transparent: bool,
	surface:     Proxy,
	xdg_surface: Proxy,
	toplevel:    Proxy,
	popup:       Proxy,
	decoration:  Proxy,
	dialog:      Proxy,
	width:       i32,
	height:      i32,
	pending_w:   i32,
	pending_h:   i32,
	scale:       i32,
	configured:  bool,
	focused:     bool,
	slots:        [BUFFER_COUNT]Buffer,
	slot_dirty:  [BUFFER_COUNT]SHM_Damage_Rect,
	next_slot:   int,
	pending_slot: int,
	shm_w:       i32,
	shm_h:       i32,
}

@(private)
WL_Pointer_Frame :: struct {
	has_motion:     bool,
	x, y:           f32,
	time_ms:        u32,
	has_axis:       bool,
	axis_x, axis_y: f32,
	v120_x, v120_y: i32,
	axis_stop:      bool,
}

Wayland_Backend :: struct {
	allocator: mem.Allocator,
	display:   Proxy,
	registry:  Proxy,
	compositor: Proxy,
	shm:       Proxy,
	shell:     Proxy,
	decoration_manager: Proxy,
	wm_dialog: Proxy,
	cursor_shape_manager: Proxy,
	text_input_manager: Proxy,
	data_device_manager: Proxy,
	primary_selection_manager: Proxy,

	seat:           Proxy,
	pointer:        Proxy,
	keyboard:       Proxy,
	cursor_shape:   Proxy,
	text_input:     Proxy,
	data_device:    Proxy,
	primary_device: Proxy,

	wake_pipe: [2]posix.FD,

	// Windows
	windows:     [dynamic]^WL_Window,
	next_handle: u64,

	// Active event sink during poll_events / wait_events
	active_sink: Event_Sink,

	// Pointer state
	pointer_focus:        Window_Handle,
	pointer_enter_serial: u32,
	last_input_serial:    u32,
	pointer_x, pointer_y: f32,
	pointer_left_down:    bool,
	pointer_frame:        WL_Pointer_Frame,
	last_cursor:          Cursor_Kind,
	has_last_cursor:      bool,

	// Keyboard + XKB state
	keyboard_focus: Window_Handle,
	xkb_ctx:        rawptr,
	xkb_keymap:     rawptr,
	xkb_state:      rawptr,
	modifiers:      Modifiers,
	repeat_rate:    i32,
	repeat_delay:   i32,

	// Clipboard / Primary / DND offers & sources
	offers:             [dynamic]^WL_Offer,
	clipboard_offer:    ^WL_Offer,
	primary_offer:      ^WL_Offer,
	dnd_offer:          ^WL_Offer,
	dnd_window:         Window_Handle,
	dnd_serial:         u32,
	dnd_x, dnd_y:       f32,
	clipboard_source:   ^WL_Source,
	primary_source:     ^WL_Source,

	// IME (zwp_text_input_v3) double-buffered state
	ime_focus:            Window_Handle,
	ime_enabled:          bool,
	ime_pending_preedit:  string,
	ime_pending_c_begin:  i32,
	ime_pending_c_end:    i32,
	ime_pending_commit:   string,
	ime_pending_del_bef:  u32,
	ime_pending_del_aft:  u32,
	ime_has_preedit:      bool,
	ime_has_commit:       bool,
	ime_has_delete:       bool,
}

wayland_backend_init :: proc(allocator := context.allocator) -> (^Wayland_Backend, bool) {
	display := wl_display_connect(nil)
	if display == nil {return nil, false}

	wb, err := new(Wayland_Backend, allocator)
	if err != nil {
		wl_display_disconnect(display)
		return nil, false
	}
	wb.allocator = allocator
	wb.display = display
	wb.next_handle = 1
	wb.windows.allocator = allocator
	wb.offers.allocator = allocator
	wb.wake_pipe = {-1, -1}
	wb.xkb_ctx = xkb_context_new(0)

	if posix.pipe(&wb.wake_pipe) == .OK {
		_ = posix.fcntl(wb.wake_pipe[0], .SETFL, posix.O_NONBLOCK)
		_ = posix.fcntl(wb.wake_pipe[1], .SETFL, posix.O_NONBLOCK)
	}

	wb.registry = create_proxy(display, u32(1), &wl_registry_interface, {})
	if wb.registry == nil {
		wayland_backend_destroy(wb)
		return nil, false
	}
	_ = wl_proxy_add_listener(wb.registry, &wb_registry_listener, wb)
	_ = wl_display_roundtrip(display)
	// Second roundtrip for wl_seat.capabilities -> pointer/keyboard/cursor_shape/data_device.
	_ = wl_display_roundtrip(display)

	if wb.compositor == nil || wb.shm == nil || wb.shell == nil {
		wayland_backend_destroy(wb)
		return nil, false
	}
	return wb, true
}

wayland_backend :: proc(wb: ^Wayland_Backend) -> Backend {
	return {
		data                = wb,
		capabilities        = wb_capabilities,
		metrics             = wb_metrics,
		poll_events         = wb_poll_events,
		wait_events         = wb_wait_events,
		wake_up             = wb_wake_up,
		create_window       = wb_create_window,
		destroy_window      = wb_destroy_window,
		window_geometry     = wb_window_geometry,
		is_window_focused   = wb_is_window_focused,
		set_visible         = wb_set_visible,
		set_title           = wb_set_title,
		set_size_hints      = wb_set_size_hints,
		set_modal           = wb_set_modal,
		start_system_move   = wb_start_system_move,
		start_system_resize = wb_start_system_resize,
		apply_output        = wb_apply_output,
		clipboard_get_text  = wb_clipboard_get_text,
		clipboard_set_text  = wb_clipboard_set_text,
		clipboard_has_text  = wb_clipboard_has_text,
		clipboard_get       = wb_clipboard_get,
		clipboard_set       = wb_clipboard_set,
		create_presenter    = wb_create_presenter,
		shutdown            = wb_shutdown_proc,
	}
}

@(private)
wb_shutdown_proc :: proc(data: rawptr) {
	wayland_backend_destroy(cast(^Wayland_Backend)data)
}

wayland_backend_destroy :: proc(wb: ^Wayland_Backend) {
	if wb == nil {return}
	for len(wb.windows) > 0 {
		w := wb.windows[len(wb.windows) - 1]
		wb_destroy_window(wb, w.handle)
	}
	delete(wb.windows)

	for offer in wb.offers {
		wb_free_offer(offer)
	}
	delete(wb.offers)
	wb_free_source(wb.clipboard_source)
	wb_free_source(wb.primary_source)
	if wb.ime_pending_preedit != "" {delete(wb.ime_pending_preedit, wb.allocator)}
	if wb.ime_pending_commit != "" {delete(wb.ime_pending_commit, wb.allocator)}

	if wb.xkb_state != nil {xkb_state_unref(wb.xkb_state)}
	if wb.xkb_keymap != nil {xkb_keymap_unref(wb.xkb_keymap)}
	if wb.xkb_ctx != nil {xkb_context_unref(wb.xkb_ctx)}

	destroy_proxy(wb.cursor_shape, Cursor_Shape_Device_Request.Destroy)
	destroy_proxy(wb.text_input, Text_Input_V3_Request.Destroy)
	destroy_proxy(wb.primary_device, Primary_Selection_Device_Request.Destroy)
	if wb.data_device != nil {wl_proxy_destroy(wb.data_device)}
	if wb.pointer != nil {wl_proxy_destroy(wb.pointer)}
	if wb.keyboard != nil {wl_proxy_destroy(wb.keyboard)}
	if wb.seat != nil {wl_proxy_destroy(wb.seat)}

	destroy_proxy(wb.cursor_shape_manager, Cursor_Shape_Manager_Request.Destroy)
	destroy_proxy(wb.wm_dialog, Wm_Dialog_Request.Destroy)
	destroy_proxy(wb.text_input_manager, Text_Input_Manager_V3_Request.Destroy)
	destroy_proxy(wb.primary_selection_manager, Primary_Selection_Manager_Request.Destroy)
	destroy_proxy(wb.decoration_manager, Decoration_Manager_Request.Destroy)
	destroy_proxy(wb.shell, Shell_Request.Destroy)
	if wb.data_device_manager != nil {wl_proxy_destroy(wb.data_device_manager)}
	if wb.shm != nil {wl_proxy_destroy(wb.shm)}
	if wb.compositor != nil {wl_proxy_destroy(wb.compositor)}
	if wb.registry != nil {wl_proxy_destroy(wb.registry)}
	if wb.display != nil {wl_display_disconnect(wb.display)}
	if wb.wake_pipe[0] >= 0 {_ = posix.close(wb.wake_pipe[0])}
	if wb.wake_pipe[1] >= 0 {_ = posix.close(wb.wake_pipe[1])}
	free(wb, wb.allocator)
}

@(private)
wb_emit :: proc(wb: ^Wayland_Backend, ev: Event) {
	if wb != nil && wb.active_sink.push != nil {
		wb.active_sink.push(wb.active_sink.data, ev)
	}
}

@(private)
wb_find_window :: proc(wb: ^Wayland_Backend, handle: Window_Handle) -> ^WL_Window {
	if wb == nil || handle == INVALID_WINDOW {return nil}
	for w in wb.windows {
		if w.handle == handle {return w}
	}
	return nil
}

@(private)
wb_find_window_by_surface :: proc(wb: ^Wayland_Backend, surface: Proxy) -> ^WL_Window {
	if wb == nil || surface == nil {return nil}
	for w in wb.windows {
		if w.surface == surface {return w}
	}
	return nil
}

// -----------------------------------------------------------------------------
// Registry & Seat Listeners
// -----------------------------------------------------------------------------

@(private)
wb_registry_global :: proc "c" (data: rawptr, registry: Proxy, name: u32, iface: cstring, version: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	switch iface {
	case "wl_compositor":
		wb.compositor = bind(registry, name, &wl_compositor_interface, min(version, 4))
	case "wl_shm":
		wb.shm = bind(registry, name, &wl_shm_interface, 1)
	case "xdg_wm_base":
		wb.shell = bind(registry, name, &shell_interface, 1)
		_ = wl_proxy_add_listener(wb.shell, &wb_shell_listener, wb)
	case "zxdg_decoration_manager_v1":
		wb.decoration_manager = bind(registry, name, &decoration_manager_interface, 1)
	case "xdg_wm_dialog_v1":
		wb.wm_dialog = bind(registry, name, &xdg_wm_dialog_v1_interface, 1)
	case "wp_cursor_shape_manager_v1":
		wb.cursor_shape_manager = bind(registry, name, &wp_cursor_shape_manager_v1_interface, 1)
	case "zwp_text_input_manager_v3":
		wb.text_input_manager = bind(registry, name, &zwp_text_input_manager_v3_interface, 1)
	case "wl_data_device_manager":
		wb.data_device_manager = bind(registry, name, &wl_data_device_manager_interface, min(version, 3))
	case "zwp_primary_selection_device_manager_v1":
		wb.primary_selection_manager = bind(registry, name, &zwp_primary_selection_device_manager_v1_interface, 1)
	case "wl_seat":
		if wb.seat == nil {
			wb.seat = bind(registry, name, &wl_seat_interface, min(version, 8))
			_ = wl_proxy_add_listener(wb.seat, &wb_seat_listener, wb)
		}
	}
	// Attach per-seat companion devices as soon as both seat and manager are bound.
	if wb.seat != nil {
		if wb.data_device == nil && wb.data_device_manager != nil {
			wb.data_device = create_proxy(wb.data_device_manager, Data_Device_Manager_Request.Get_Data_Device, &wl_data_device_interface, {}, {o = wb.seat})
			if wb.data_device != nil {_ = wl_proxy_add_listener(wb.data_device, &wb_data_device_listener, wb)}
		}
		if wb.primary_device == nil && wb.primary_selection_manager != nil {
			wb.primary_device = create_proxy(wb.primary_selection_manager, Primary_Selection_Manager_Request.Get_Device, &zwp_primary_selection_device_v1_interface, {}, {o = wb.seat})
			if wb.primary_device != nil {_ = wl_proxy_add_listener(wb.primary_device, &wb_primary_device_listener, wb)}
		}
		if wb.text_input == nil && wb.text_input_manager != nil {
			wb.text_input = create_proxy(wb.text_input_manager, Text_Input_Manager_V3_Request.Get_Text_Input, &zwp_text_input_v3_interface, {}, {o = wb.seat})
			if wb.text_input != nil {_ = wl_proxy_add_listener(wb.text_input, &wb_text_input_listener, wb)}
		}
		if wb.cursor_shape == nil && wb.pointer != nil && wb.cursor_shape_manager != nil {
			wb.cursor_shape = create_proxy(wb.cursor_shape_manager, Cursor_Shape_Manager_Request.Get_Pointer, &wp_cursor_shape_device_v1_interface, {}, {o = wb.pointer})
		}
	}
}

@(private)
wb_registry_remove :: proc "c" (_: rawptr, _: Proxy, _: u32) {}

@(private)
wb_registry_listener := struct {
	global:        proc "c" (rawptr, Proxy, u32, cstring, u32),
	global_remove: proc "c" (rawptr, Proxy, u32),
}{wb_registry_global, wb_registry_remove}

@(private)
wb_shell_ping :: proc "c" (_: rawptr, shell: Proxy, serial: u32) {
	send(shell, Shell_Request.Pong, {u = serial})
}

@(private)
wb_shell_listener := struct {ping: proc "c" (rawptr, Proxy, u32)}{wb_shell_ping}

@(private)
wb_seat_capabilities :: proc "c" (data: rawptr, seat: Proxy, caps: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	has_pointer := (caps & 1) != 0
	has_keyboard := (caps & 2) != 0

	if has_pointer && wb.pointer == nil {
		wb.pointer = create_proxy(seat, Seat_Request.Get_Pointer, &wl_pointer_interface, {})
		if wb.pointer != nil {
			_ = wl_proxy_add_listener(wb.pointer, &wb_pointer_listener, wb)
			if wb.cursor_shape == nil && wb.cursor_shape_manager != nil {
				wb.cursor_shape = create_proxy(wb.cursor_shape_manager, Cursor_Shape_Manager_Request.Get_Pointer, &wp_cursor_shape_device_v1_interface, {}, {o = wb.pointer})
			}
		}
	} else if !has_pointer && wb.pointer != nil {
		destroy_proxy(wb.cursor_shape, Cursor_Shape_Device_Request.Destroy)
		wb.cursor_shape = nil
		wl_proxy_destroy(wb.pointer)
		wb.pointer = nil
	}

	if has_keyboard && wb.keyboard == nil {
		wb.keyboard = create_proxy(seat, Seat_Request.Get_Keyboard, &wl_keyboard_interface, {})
		if wb.keyboard != nil {_ = wl_proxy_add_listener(wb.keyboard, &wb_keyboard_listener, wb)}
	} else if !has_keyboard && wb.keyboard != nil {
		wl_proxy_destroy(wb.keyboard)
		wb.keyboard = nil
	}
}

@(private)
wb_seat_name :: proc "c" (_: rawptr, _: Proxy, _: cstring) {}

@(private)
wb_seat_listener := struct {
	capabilities: proc "c" (rawptr, Proxy, u32),
	name:         proc "c" (rawptr, Proxy, cstring),
}{wb_seat_capabilities, wb_seat_name}

// -----------------------------------------------------------------------------
// Pointer Listener (batched per wl_pointer.frame)
// -----------------------------------------------------------------------------

@(private)
wl_fixed_to_f32 :: #force_inline proc "contextless" (f: i32) -> f32 {
	return f32(f) / 256.0
}

@(private)
wb_pointer_enter :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy, sx, sy: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb.pointer_enter_serial = serial
	wb.last_input_serial = serial
	wb.pointer_focus = w != nil ? w.handle : INVALID_WINDOW
	wb.pointer_x = wl_fixed_to_f32(sx)
	wb.pointer_y = wl_fixed_to_f32(sy)
	wb.has_last_cursor = false
	if w != nil {
		wb_emit(wb, Event{window = w.handle, payload = Event_Pointer_Enter{x = wb.pointer_x, y = wb.pointer_y, kind = .Mouse}})
	}
}

@(private)
wb_pointer_leave :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb.pointer_enter_serial = 0
	if w != nil && wb.pointer_focus == w.handle {
		wb.pointer_focus = INVALID_WINDOW
		wb_emit(wb, Event{window = w.handle, payload = Event_Pointer_Leave{kind = .Mouse}})
	}
}

@(private)
wb_pointer_motion :: proc "c" (data: rawptr, _: Proxy, time_ms: u32, sx, sy: i32) {
	wb := cast(^Wayland_Backend)data
	wb.pointer_frame.has_motion = true
	wb.pointer_frame.x = wl_fixed_to_f32(sx)
	wb.pointer_frame.y = wl_fixed_to_f32(sy)
	wb.pointer_frame.time_ms = time_ms
}

@(private)
wb_pointer_button :: proc "c" (data: rawptr, _: Proxy, serial, time_ms, button, state: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb.last_input_serial = serial
	if wb.pointer_focus == INVALID_WINDOW {return}
	btn, ok := linux_btn_to_mouse_button(button)
	if !ok {return}
	pressed := state != 0
	if btn == .Left {wb.pointer_left_down = pressed}
	wb_emit(wb, Event{
		window       = wb.pointer_focus,
		timestamp_ns = u64(time_ms) * 1_000_000,
		payload      = Event_Pointer_Button{
			x = wb.pointer_x, y = wb.pointer_y,
			button = btn, mods = wb.modifiers, pressed = pressed, clicks = 1, kind = .Mouse,
		},
	})
}

@(private)
wb_pointer_axis :: proc "c" (data: rawptr, _: Proxy, time_ms, axis: u32, value: i32) {
	wb := cast(^Wayland_Backend)data
	wb.pointer_frame.has_axis = true
	wb.pointer_frame.time_ms = time_ms
	v := wl_fixed_to_f32(value)
	if axis == 0 {wb.pointer_frame.axis_y += v} else {wb.pointer_frame.axis_x += v}
}

@(private)
wb_pointer_frame :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	pf := wb.pointer_frame
	wb.pointer_frame = {}
	if wb.pointer_focus == INVALID_WINDOW {return}
	if pf.has_motion {
		wb.pointer_x, wb.pointer_y = pf.x, pf.y
		wb_emit(wb, Event{
			window       = wb.pointer_focus,
			timestamp_ns = u64(pf.time_ms) * 1_000_000,
			payload      = Event_Pointer_Move{x = pf.x, y = pf.y, kind = .Mouse, left_down = wb.pointer_left_down},
		})
	}
	if pf.has_axis || pf.v120_x != 0 || pf.v120_y != 0 {
		dx := pf.v120_x != 0 ? -f32(pf.v120_x) / 120.0 : -pf.axis_x / 15.0
		dy := pf.v120_y != 0 ? -f32(pf.v120_y) / 120.0 : -pf.axis_y / 15.0
		wb_emit(wb, Event{
			window       = wb.pointer_focus,
			timestamp_ns = u64(pf.time_ms) * 1_000_000,
			payload      = Event_Pointer_Wheel{
				x = wb.pointer_x, y = wb.pointer_y,
				dx = dx, dy = dy, pixel_dx = -pf.axis_x, pixel_dy = -pf.axis_y,
				mods = wb.modifiers, phase = pf.axis_stop ? .End : .None,
			},
		})
	}
}

@(private)
wb_pointer_axis_source :: proc "c" (_: rawptr, _: Proxy, _: u32) {}
@(private)
wb_pointer_axis_stop :: proc "c" (data: rawptr, _: Proxy, _: u32, _: u32) {
	(cast(^Wayland_Backend)data).pointer_frame.axis_stop = true
}
@(private)
wb_pointer_axis_discrete :: proc "c" (data: rawptr, _: Proxy, axis: u32, discrete: i32) {
	wb := cast(^Wayland_Backend)data
	if axis == 0 {wb.pointer_frame.v120_y += discrete * 120} else {wb.pointer_frame.v120_x += discrete * 120}
}
@(private)
wb_pointer_axis_value120 :: proc "c" (data: rawptr, _: Proxy, axis: u32, v120: i32) {
	wb := cast(^Wayland_Backend)data
	if axis == 0 {wb.pointer_frame.v120_y += v120} else {wb.pointer_frame.v120_x += v120}
}
@(private)
wb_pointer_axis_rel_dir :: proc "c" (_: rawptr, _: Proxy, _: u32, _: u32) {}

@(private)
wb_pointer_listener := struct {
	enter:                   proc "c" (rawptr, Proxy, u32, Proxy, i32, i32),
	leave:                   proc "c" (rawptr, Proxy, u32, Proxy),
	motion:                  proc "c" (rawptr, Proxy, u32, i32, i32),
	button:                  proc "c" (rawptr, Proxy, u32, u32, u32, u32),
	axis:                    proc "c" (rawptr, Proxy, u32, u32, i32),
	frame:                   proc "c" (rawptr, Proxy),
	axis_source:             proc "c" (rawptr, Proxy, u32),
	axis_stop:               proc "c" (rawptr, Proxy, u32, u32),
	axis_discrete:           proc "c" (rawptr, Proxy, u32, i32),
	axis_value120:           proc "c" (rawptr, Proxy, u32, i32),
	axis_relative_direction: proc "c" (rawptr, Proxy, u32, u32),
}{
	wb_pointer_enter, wb_pointer_leave, wb_pointer_motion, wb_pointer_button,
	wb_pointer_axis, wb_pointer_frame, wb_pointer_axis_source, wb_pointer_axis_stop,
	wb_pointer_axis_discrete, wb_pointer_axis_value120, wb_pointer_axis_rel_dir,
}

// -----------------------------------------------------------------------------
// Keyboard Listener (libxkbcommon)
// -----------------------------------------------------------------------------

@(private)
wb_keyboard_keymap :: proc "c" (data: rawptr, _: Proxy, format: u32, fd: posix.FD, size: u32) {
	context = runtime.default_context()
	defer _ = posix.close(fd)
	wb := cast(^Wayland_Backend)data
	if format != 1 || size == 0 || wb.xkb_ctx == nil {return}
	mapped := posix.mmap(nil, uint(size), {.READ}, {.PRIVATE}, fd, 0)
	if mapped == posix.MAP_FAILED {return}
	defer _ = posix.munmap(mapped, uint(size))

	bytes := (cast([^]u8)mapped)[:size]
	length := uint(size)
	for i in 0..<int(size) {
		if bytes[i] == 0 {
			length = uint(i)
			break
		}
	}
	km := xkb_keymap_new_from_buffer(wb.xkb_ctx, cstring(mapped), c.size_t(length), XKB_KEYMAP_FORMAT_TEXT_V1, 0)
	if km == nil {return}
	st := xkb_state_new(km)
	if st == nil {
		xkb_keymap_unref(km)
		return
	}
	if wb.xkb_state != nil {xkb_state_unref(wb.xkb_state)}
	if wb.xkb_keymap != nil {xkb_keymap_unref(wb.xkb_keymap)}
	wb.xkb_keymap = km
	wb.xkb_state = st
}

@(private)
wb_keyboard_enter :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy, _: rawptr) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb.keyboard_focus = w != nil ? w.handle : INVALID_WINDOW
	if w != nil {
		w.focused = true
		wb_emit(wb, Event{window = w.handle, payload = Event_Window_Focus{focused = true}})
	}
}

@(private)
wb_keyboard_leave :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	if w != nil {
		w.focused = false
		if wb.keyboard_focus == w.handle {wb.keyboard_focus = INVALID_WINDOW}
		wb_emit(wb, Event{window = w.handle, payload = Event_Window_Focus{focused = false}})
	}
}

@(private)
wb_keyboard_key :: proc "c" (data: rawptr, _: Proxy, serial, time_ms, key_code, state: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb.last_input_serial = serial
	if wb.keyboard_focus == INVALID_WINDOW || wb.xkb_state == nil {return}
	xkb_code := key_code + 8
	sym := xkb_state_key_get_one_sym(wb.xkb_state, xkb_code)
	k := xkb_keysym_to_key(sym)
	pressed := state != 0
	is_repeat := state == 2

	ev_key := Event_Key{
		key      = k,
		scancode = Scancode(key_code),
		mods     = wb.modifiers,
		pressed  = pressed,
		repeat   = is_repeat,
	}
	utf8_len: int
	if pressed {
		n := xkb_state_key_get_utf8(wb.xkb_state, xkb_code, &ev_key.text[0], len(ev_key.text))
		if n > 0 && n <= len(ev_key.text) {
			utf8_len = int(n)
			ev_key.text_len = u8(n)
		}
	}
	if k != .None {
		wb_emit(wb, Event{
			window       = wb.keyboard_focus,
			timestamp_ns = u64(time_ms) * 1_000_000,
			payload      = ev_key,
		})
	}
	if pressed && utf8_len > 0 && (wb.modifiers & {.Ctrl, .Alt, .Super}) == {} {
		first := ev_key.text[0]
		if first >= 0x20 && first != 0x7f {
			wb_emit(wb, Event{
				window       = wb.keyboard_focus,
				timestamp_ns = u64(time_ms) * 1_000_000,
				payload      = Event_Text_Commit{text = string(ev_key.text[:utf8_len])},
			})
		}
	}
}

@(private)
wb_keyboard_modifiers :: proc "c" (data: rawptr, _: Proxy, _: u32, depressed, latched, locked, group: u32) {
	wb := cast(^Wayland_Backend)data
	if wb.xkb_state == nil {return}
	_ = xkb_state_update_mask(wb.xkb_state, depressed, latched, locked, 0, 0, group)
	mods: Modifiers
	if xkb_state_mod_name_is_active(wb.xkb_state, "Shift", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Shift}}
	if xkb_state_mod_name_is_active(wb.xkb_state, "Control", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Ctrl}}
	if xkb_state_mod_name_is_active(wb.xkb_state, "Mod1", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Alt}}
	if xkb_state_mod_name_is_active(wb.xkb_state, "Mod4", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Super}}
	wb.modifiers = mods
}

@(private)
wb_keyboard_repeat_info :: proc "c" (data: rawptr, _: Proxy, rate, delay: i32) {
	wb := cast(^Wayland_Backend)data
	wb.repeat_rate = rate
	wb.repeat_delay = delay
}

@(private)
wb_keyboard_listener := struct {
	keymap:      proc "c" (rawptr, Proxy, u32, posix.FD, u32),
	enter:       proc "c" (rawptr, Proxy, u32, Proxy, rawptr),
	leave:       proc "c" (rawptr, Proxy, u32, Proxy),
	key:         proc "c" (rawptr, Proxy, u32, u32, u32, u32),
	modifiers:   proc "c" (rawptr, Proxy, u32, u32, u32, u32, u32),
	repeat_info: proc "c" (rawptr, Proxy, i32, i32),
}{wb_keyboard_keymap, wb_keyboard_enter, wb_keyboard_leave, wb_keyboard_key, wb_keyboard_modifiers, wb_keyboard_repeat_info}

// -----------------------------------------------------------------------------
// Clipboard, Primary Selection & Incoming DND (wl_data_device + primary_selection)
// -----------------------------------------------------------------------------

@(private)
wb_free_offer :: proc(offer: ^WL_Offer) {
	if offer == nil {return}
	for m in offer.mimes {delete(m, offer.allocator)}
	delete(offer.mimes)
	if offer.proxy != nil {
		if offer.is_primary {destroy_proxy(offer.proxy, Primary_Selection_Offer_Request.Destroy)}
		else {destroy_proxy(offer.proxy, Data_Offer_Request.Destroy)}
	}
	free(offer, offer.allocator)
}

@(private)
wb_remove_offer :: proc(wb: ^Wayland_Backend, target: ^WL_Offer) {
	if wb == nil || target == nil {return}
	for offer, i in wb.offers {
		if offer == target {
			unordered_remove(&wb.offers, i)
			break
		}
	}
	wb_free_offer(target)
}

@(private)
wb_find_offer :: proc(wb: ^Wayland_Backend, proxy: Proxy) -> ^WL_Offer {
	if wb == nil || proxy == nil {return nil}
	for offer in wb.offers {
		if offer.proxy == proxy {return offer}
	}
	return nil
}

@(private)
wb_free_source :: proc(src: ^WL_Source) {
	if src == nil {return}
	for k, v in src.entries {
		delete(k, src.allocator)
		delete(v, src.allocator)
	}
	delete(src.entries)
	if src.proxy != nil {
		if src.is_primary {destroy_proxy(src.proxy, Primary_Selection_Source_Request.Destroy)}
		else {destroy_proxy(src.proxy, Data_Source_Request.Destroy)}
	}
	free(src, src.allocator)
}

@(private)
wb_offer_mime :: proc "c" (data: rawptr, _: Proxy, mime: cstring) {
	context = runtime.default_context()
	offer := cast(^WL_Offer)data
	if offer == nil || mime == nil {return}
	if cloned, err := strings.clone(string(mime), offer.allocator); err == nil {
		append(&offer.mimes, cloned)
	}
}

@(private)
wb_offer_source_actions :: proc "c" (_: rawptr, _: Proxy, _: u32) {}
@(private)
wb_offer_action :: proc "c" (_: rawptr, _: Proxy, _: u32) {}

@(private)
wb_data_offer_listener := struct {
	offer:          proc "c" (rawptr, Proxy, cstring),
	source_actions: proc "c" (rawptr, Proxy, u32),
	action:         proc "c" (rawptr, Proxy, u32),
}{wb_offer_mime, wb_offer_source_actions, wb_offer_action}

@(private)
wb_primary_offer_listener := struct {
	offer: proc "c" (rawptr, Proxy, cstring),
}{wb_offer_mime}

@(private)
wb_data_device_offer :: proc "c" (data: rawptr, _: Proxy, offer_proxy: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	offer, err := new(WL_Offer, wb.allocator)
	if err != nil {return}
	offer.proxy = offer_proxy
	offer.allocator = wb.allocator
	offer.mimes.allocator = wb.allocator
	append(&wb.offers, offer)
	_ = wl_proxy_add_listener(offer_proxy, &wb_data_offer_listener, offer)
}

@(private)
wb_data_device_enter :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy, sx, sy: i32, offer_proxy: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb.dnd_window = w != nil ? w.handle : INVALID_WINDOW
	wb.dnd_serial = serial
	wb.dnd_x, wb.dnd_y = wl_fixed_to_f32(sx), wl_fixed_to_f32(sy)
	if wb.dnd_offer != nil && wb.dnd_offer.proxy != offer_proxy {
		wb_remove_offer(wb, wb.dnd_offer)
	}
	wb.dnd_offer = wb_find_offer(wb, offer_proxy)
	if wb.dnd_offer != nil && len(wb.dnd_offer.mimes) > 0 {
		if cm, err := strings.clone_to_cstring(wb.dnd_offer.mimes[0], context.temp_allocator); err == nil {
			send(wb.dnd_offer.proxy, Data_Offer_Request.Accept, {u = serial}, {s = cm})
		}
		if wl_proxy_get_version(wb.dnd_offer.proxy) >= 3 {
			send(wb.dnd_offer.proxy, Data_Offer_Request.Set_Actions, {u = 1 | 2}, {u = 1})
		}
	}
	if wb.dnd_window != INVALID_WINDOW {
		mimes := wb.dnd_offer != nil ? wb.dnd_offer.mimes[:] : nil
		wb_emit(wb, Event{window = wb.dnd_window, payload = Event_Drop_Enter{x = wb.dnd_x, y = wb.dnd_y, mime_types = mimes}})
	}
}

@(private)
wb_data_device_leave :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.dnd_window != INVALID_WINDOW {
		wb_emit(wb, Event{window = wb.dnd_window, payload = Event_Drop_Leave{}})
	}
	wb.dnd_window = INVALID_WINDOW
	if wb.dnd_offer != nil {
		wb_remove_offer(wb, wb.dnd_offer)
		wb.dnd_offer = nil
	}
}

@(private)
wb_data_device_motion :: proc "c" (data: rawptr, _: Proxy, time_ms: u32, sx, sy: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb.dnd_x, wb.dnd_y = wl_fixed_to_f32(sx), wl_fixed_to_f32(sy)
	if wb.dnd_window != INVALID_WINDOW {
		wb_emit(wb, Event{window = wb.dnd_window, timestamp_ns = u64(time_ms) * 1_000_000, payload = Event_Drop_Motion{x = wb.dnd_x, y = wb.dnd_y}})
	}
}

@(private)
wb_data_device_drop :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.dnd_window != INVALID_WINDOW && wb.dnd_offer != nil && len(wb.dnd_offer.mimes) > 0 {
		mime := wb.dnd_offer.mimes[0]
		if payload, ok := wb_read_offer(wb, wb.dnd_offer, mime, context.temp_allocator); ok {
			wb_emit(wb, Event{
				window  = wb.dnd_window,
				payload = Event_Drop_Perform{x = wb.dnd_x, y = wb.dnd_y, mime_type = mime, data = payload},
			})
		}
		if wl_proxy_get_version(wb.dnd_offer.proxy) >= 3 {
			send(wb.dnd_offer.proxy, Data_Offer_Request.Finish)
		}
	}
}

@(private)
wb_data_device_selection :: proc "c" (data: rawptr, _: Proxy, offer_proxy: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.clipboard_offer != nil && wb.clipboard_offer.proxy != offer_proxy {
		wb_remove_offer(wb, wb.clipboard_offer)
	}
	wb.clipboard_offer = wb_find_offer(wb, offer_proxy)
}

@(private)
wb_data_device_listener := struct {
	data_offer: proc "c" (rawptr, Proxy, Proxy),
	enter:      proc "c" (rawptr, Proxy, u32, Proxy, i32, i32, Proxy),
	leave:      proc "c" (rawptr, Proxy),
	motion:     proc "c" (rawptr, Proxy, u32, i32, i32),
	drop:       proc "c" (rawptr, Proxy),
	selection:  proc "c" (rawptr, Proxy, Proxy),
}{wb_data_device_offer, wb_data_device_enter, wb_data_device_leave, wb_data_device_motion, wb_data_device_drop, wb_data_device_selection}

@(private)
wb_primary_device_offer :: proc "c" (data: rawptr, _: Proxy, offer_proxy: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	offer, err := new(WL_Offer, wb.allocator)
	if err != nil {return}
	offer.proxy = offer_proxy
	offer.is_primary = true
	offer.allocator = wb.allocator
	offer.mimes.allocator = wb.allocator
	append(&wb.offers, offer)
	_ = wl_proxy_add_listener(offer_proxy, &wb_primary_offer_listener, offer)
}

@(private)
wb_primary_device_selection :: proc "c" (data: rawptr, _: Proxy, offer_proxy: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.primary_offer != nil && wb.primary_offer.proxy != offer_proxy {
		wb_remove_offer(wb, wb.primary_offer)
	}
	wb.primary_offer = wb_find_offer(wb, offer_proxy)
}

@(private)
wb_primary_device_listener := struct {
	data_offer: proc "c" (rawptr, Proxy, Proxy),
	selection:  proc "c" (rawptr, Proxy, Proxy),
}{wb_primary_device_offer, wb_primary_device_selection}

@(private)
wb_source_target :: proc "c" (_: rawptr, _: Proxy, _: cstring) {}
@(private)
wb_source_send :: proc "c" (data: rawptr, _: Proxy, mime: cstring, fd: posix.FD) {
	context = runtime.default_context()
	defer _ = posix.close(fd)
	src := cast(^WL_Source)data
	if src == nil || mime == nil {return}
	bytes, ok := src.entries[string(mime)]
	if !ok || len(bytes) == 0 {return}
	written := 0
	for written < len(bytes) {
		remaining := len(bytes) - written
		n := posix.write(fd, raw_data(bytes[written:]), c.size_t(remaining))
		if n <= 0 {break}
		written += int(n)
	}
}
@(private)
wb_source_cancelled :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	src := cast(^WL_Source)data
	if src == nil || src.backend == nil {return}
	if src.is_primary && src.backend.primary_source == src {src.backend.primary_source = nil}
	if !src.is_primary && src.backend.clipboard_source == src {src.backend.clipboard_source = nil}
	wb_free_source(src)
}
@(private)
wb_source_noop :: proc "c" (_: rawptr, _: Proxy) {}
@(private)
wb_source_action :: proc "c" (_: rawptr, _: Proxy, _: u32) {}

@(private)
wb_data_source_listener := struct {
	target:             proc "c" (rawptr, Proxy, cstring),
	send:               proc "c" (rawptr, Proxy, cstring, posix.FD),
	cancelled:          proc "c" (rawptr, Proxy),
	dnd_drop_performed: proc "c" (rawptr, Proxy),
	dnd_finished:       proc "c" (rawptr, Proxy),
	action:             proc "c" (rawptr, Proxy, u32),
}{wb_source_target, wb_source_send, wb_source_cancelled, wb_source_noop, wb_source_noop, wb_source_action}

@(private)
wb_primary_source_listener := struct {
	send:      proc "c" (rawptr, Proxy, cstring, posix.FD),
	cancelled: proc "c" (rawptr, Proxy),
}{wb_source_send, wb_source_cancelled}

@(private)
wb_read_offer :: proc(wb: ^Wayland_Backend, offer: ^WL_Offer, mime: string, allocator: mem.Allocator) -> ([]u8, bool) {
	if wb == nil || offer == nil || offer.proxy == nil || mime == "" {return nil, false}
	c_mime, err := strings.clone_to_cstring(mime, context.temp_allocator)
	if err != nil {return nil, false}
	fds: [2]posix.FD
	if posix.pipe(&fds) != .OK {return nil, false}
	if offer.is_primary {
		send(offer.proxy, Primary_Selection_Offer_Request.Receive, {s = c_mime}, {fd = c.int(fds[1])})
	} else {
		send(offer.proxy, Data_Offer_Request.Receive, {s = c_mime}, {fd = c.int(fds[1])})
	}
	_ = wl_display_flush(wb.display)
	_ = posix.close(fds[1])
	defer _ = posix.close(fds[0])

	out := make([dynamic]u8, 0, 256, allocator)
	buf: [4096]u8
	for {
		pfd := posix.pollfd{fd = fds[0], events = {.IN}}
		rc := posix.poll(&pfd, 1, 1000)
		if rc <= 0 {break}
		n := posix.read(fds[0], &buf[0], len(buf))
		if n <= 0 {break}
		append(&out, ..buf[:n])
	}
	return out[:], true
}

// -----------------------------------------------------------------------------
// IME Listener (zwp_text_input_v3)
// -----------------------------------------------------------------------------

@(private)
wb_ime_enter :: proc "c" (data: rawptr, _: Proxy, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb.ime_focus = w != nil ? w.handle : INVALID_WINDOW
}

@(private)
wb_ime_leave :: proc "c" (data: rawptr, _: Proxy, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	if w != nil && wb.ime_focus == w.handle {
		wb.ime_focus = INVALID_WINDOW
		if wb.ime_enabled && wb.text_input != nil {
			send(wb.text_input, Text_Input_V3_Request.Disable)
			send(wb.text_input, Text_Input_V3_Request.Commit)
			wb.ime_enabled = false
		}
	}
}

@(private)
wb_ime_preedit :: proc "c" (data: rawptr, _: Proxy, text: cstring, c_begin, c_end: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.ime_pending_preedit != "" {delete(wb.ime_pending_preedit, wb.allocator); wb.ime_pending_preedit = ""}
	if text != nil {
		if cloned, err := strings.clone(string(text), wb.allocator); err == nil {wb.ime_pending_preedit = cloned}
	}
	wb.ime_pending_c_begin = c_begin
	wb.ime_pending_c_end = c_end
	wb.ime_has_preedit = true
}

@(private)
wb_ime_commit :: proc "c" (data: rawptr, _: Proxy, text: cstring) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.ime_pending_commit != "" {delete(wb.ime_pending_commit, wb.allocator); wb.ime_pending_commit = ""}
	if text != nil {
		if cloned, err := strings.clone(string(text), wb.allocator); err == nil {wb.ime_pending_commit = cloned}
	}
	wb.ime_has_commit = true
}

@(private)
wb_ime_delete :: proc "c" (data: rawptr, _: Proxy, before_bytes, after_bytes: u32) {
	wb := cast(^Wayland_Backend)data
	wb.ime_pending_del_bef = before_bytes
	wb.ime_pending_del_aft = after_bytes
	wb.ime_has_delete = true
}

@(private)
wb_ime_done :: proc "c" (data: rawptr, _: Proxy, _: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb.ime_focus != INVALID_WINDOW {
		if wb.ime_has_delete {
			wb_emit(wb, Event{window = wb.ime_focus, payload = Event_Text_Delete{before_bytes = wb.ime_pending_del_bef, after_bytes = wb.ime_pending_del_aft}})
		}
		if wb.ime_has_commit && wb.ime_pending_commit != "" {
			wb_emit(wb, Event{window = wb.ime_focus, payload = Event_Text_Commit{text = wb.ime_pending_commit}})
		}
		if wb.ime_has_preedit {
			wb_emit(wb, Event{window = wb.ime_focus, payload = Event_Text_Preedit{text = wb.ime_pending_preedit, cursor_begin = wb.ime_pending_c_begin, cursor_end = wb.ime_pending_c_end}})
		}
	}
	if wb.ime_pending_preedit != "" {delete(wb.ime_pending_preedit, wb.allocator); wb.ime_pending_preedit = ""}
	if wb.ime_pending_commit != "" {delete(wb.ime_pending_commit, wb.allocator); wb.ime_pending_commit = ""}
	wb.ime_has_preedit, wb.ime_has_commit, wb.ime_has_delete = false, false, false
}

@(private)
wb_text_input_listener := struct {
	enter:                   proc "c" (rawptr, Proxy, Proxy),
	leave:                   proc "c" (rawptr, Proxy, Proxy),
	preedit_string:          proc "c" (rawptr, Proxy, cstring, i32, i32),
	commit_string:           proc "c" (rawptr, Proxy, cstring),
	delete_surrounding_text: proc "c" (rawptr, Proxy, u32, u32),
	done:                    proc "c" (rawptr, Proxy, u32),
}{wb_ime_enter, wb_ime_leave, wb_ime_preedit, wb_ime_commit, wb_ime_delete, wb_ime_done}

// -----------------------------------------------------------------------------
// Window & Shell Surface Listeners + Backend Vtable Implementation
// -----------------------------------------------------------------------------

@(private)
wb_xdg_surface_configure :: proc "c" (data: rawptr, xdg_surf: Proxy, serial: u32) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	send(xdg_surf, Xdg_Surface_Request.Ack_Configure, {u = serial})
	resized := false
	if w.pending_w > 0 && w.pending_h > 0 && (w.pending_w != w.width || w.pending_h != w.height) {
		w.width, w.height = w.pending_w, w.pending_h
		resized = true
	}
	w.configured = true
	if resized {
		wb_emit(w.backend, Event{
			window  = w.handle,
			payload = Event_Window_Resize{geometry = {w.width, w.height, w.width * w.scale, w.height * w.scale, f32(w.scale)}},
		})
	}
	wb_emit(w.backend, Event{window = w.handle, payload = Event_Window_Expose{}})
}

@(private)
wb_xdg_surface_listener := struct {configure: proc "c" (rawptr, Proxy, u32)}{wb_xdg_surface_configure}

@(private)
wb_toplevel_configure :: proc "c" (data: rawptr, _: Proxy, width, height: i32, _: rawptr) {
	w := cast(^WL_Window)data
	if width > 0 && height > 0 {w.pending_w, w.pending_h = width, height}
}

@(private)
wb_toplevel_close :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	wb_emit(w.backend, Event{window = w.handle, payload = Event_Window_Close{}})
}

@(private)
wb_toplevel_listener := struct {
	configure: proc "c" (rawptr, Proxy, i32, i32, rawptr),
	close:     proc "c" (rawptr, Proxy),
}{wb_toplevel_configure, wb_toplevel_close}

@(private)
wb_popup_configure :: proc "c" (data: rawptr, _: Proxy, _, _, width, height: i32) {
	w := cast(^WL_Window)data
	if width > 0 && height > 0 {w.pending_w, w.pending_h = width, height}
}

@(private)
wb_popup_done :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	wb_emit(w.backend, Event{window = w.handle, payload = Event_Window_Close{}})
}

@(private)
wb_popup_listener := struct {
	configure:  proc "c" (rawptr, Proxy, i32, i32, i32, i32),
	popup_done: proc "c" (rawptr, Proxy),
}{wb_popup_configure, wb_popup_done}

@(private)
wb_decoration_configure :: proc "c" (_: rawptr, _: Proxy, _: u32) {}
@(private)
wb_decoration_listener := struct {configure: proc "c" (rawptr, Proxy, u32)}{wb_decoration_configure}

@(private)
wb_capabilities :: proc(data: rawptr) -> Capabilities {
	wb := cast(^Wayland_Backend)data
	caps := Capabilities{.Clipboard_MIME, .Popup_Windows}
	if wb != nil && wb.primary_device != nil {caps += {.Primary_Selection}}
	return caps
}

@(private)
wb_metrics :: proc(_: rawptr) -> Metrics {
	return {ui_scale = 1.0, font_scale = 1.0}
}

@(private)
wb_poll_events :: proc(data: rawptr, sink: Event_Sink) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	prev := wb.active_sink
	wb.active_sink = sink
	defer wb.active_sink = prev

	_ = wl_display_dispatch_pending(wb.display)
	_ = wl_display_flush(wb.display)
	if wl_display_prepare_read(wb.display) == 0 {
		pfd := posix.pollfd{fd = wl_display_get_fd(wb.display), events = {.IN}}
		if posix.poll(&pfd, 1, 0) > 0 && .IN in pfd.revents {
			_ = wl_display_read_events(wb.display)
		} else {
			wl_display_cancel_read(wb.display)
		}
		_ = wl_display_dispatch_pending(wb.display)
	}
}

@(private)
wb_wait_events :: proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return false}
	prev := wb.active_sink
	wb.active_sink = sink
	defer wb.active_sink = prev

	for wl_display_prepare_read(wb.display) != 0 {
		if wl_display_dispatch_pending(wb.display) < 0 {return false}
	}
	_ = wl_display_flush(wb.display)

	fds := [2]posix.pollfd{
		{fd = wl_display_get_fd(wb.display), events = {.IN}},
		{fd = wb.wake_pipe[0], events = {.IN}},
	}
	nfds: posix.nfds_t = wb.wake_pipe[0] >= 0 ? 2 : 1
	rc := posix.poll(&fds[0], nfds, c.int(timeout_ms))
	if rc > 0 && .IN in fds[0].revents {
		_ = wl_display_read_events(wb.display)
	} else {
		wl_display_cancel_read(wb.display)
	}
	if rc > 0 && nfds == 2 && .IN in fds[1].revents {
		drain: [64]u8
		for posix.read(wb.wake_pipe[0], &drain[0], len(drain)) > 0 {}
	}
	_ = wl_display_dispatch_pending(wb.display)
	return rc > 0
}

@(private)
wb_wake_up :: proc(data: rawptr) {
	wb := cast(^Wayland_Backend)data
	if wb == nil || wb.wake_pipe[1] < 0 {return}
	b := u8(1)
	_ = posix.write(wb.wake_pipe[1], &b, 1)
}

@(private)
wb_create_window :: proc(data: rawptr, desc: Window_Desc) -> (Window_Handle, bool) {
	wb := cast(^Wayland_Backend)data
	if wb == nil || wb.compositor == nil || wb.shell == nil {return INVALID_WINDOW, false}

	w, err := new(WL_Window, wb.allocator)
	if err != nil {return INVALID_WINDOW, false}
	w.handle = Window_Handle(wb.next_handle)
	wb.next_handle += 1
	w.backend = wb
	w.role = desc.role
	w.transparent = .Transparent in desc.flags
	w.width = desc.width > 0 ? desc.width : 640
	w.height = desc.height > 0 ? desc.height : 480
	w.scale = 1
	w.pending_slot = -1

	w.surface = create_proxy(wb.compositor, u32(0), &wl_surface_interface, {})
	if w.surface == nil {free(w, wb.allocator); return INVALID_WINDOW, false}
	w.xdg_surface = create_proxy(wb.shell, Shell_Request.Get_Surface, &xdg_surface_interface, {}, {o = w.surface})
	if w.xdg_surface == nil {
		destroy_proxy(w.surface, Surface_Request.Destroy)
		free(w, wb.allocator)
		return INVALID_WINDOW, false
	}
	_ = wl_proxy_add_listener(w.xdg_surface, &wb_xdg_surface_listener, w)

	parent_win := wb_find_window(wb, desc.parent)
	if (desc.role == .Popup || desc.role == .Tooltip) && parent_win != nil && parent_win.xdg_surface != nil {
		pos := create_proxy(wb.shell, Shell_Request.Create_Positioner, &xdg_positioner_interface, {})
		if pos != nil {
			send(pos, Positioner_Request.Set_Size, {i = w.width}, {i = w.height})
			aw := desc.popup_anchor[2] > 0 ? desc.popup_anchor[2] : 1
			ah := desc.popup_anchor[3] > 0 ? desc.popup_anchor[3] : 1
			send(pos, Positioner_Request.Set_Anchor_Rect, {i = desc.popup_anchor[0]}, {i = desc.popup_anchor[1]}, {i = aw}, {i = ah})
			send(pos, Positioner_Request.Set_Anchor, {u = 7})   // bottom_left
			send(pos, Positioner_Request.Set_Gravity, {u = 8})  // bottom_right
			send(pos, Positioner_Request.Set_Constraint_Adjustment, {u = 1 | 2 | 4 | 8})
			w.popup = create_proxy(w.xdg_surface, Xdg_Surface_Request.Get_Popup, &xdg_popup_interface, {}, {o = parent_win.xdg_surface}, {o = pos})
			destroy_proxy(pos, Positioner_Request.Destroy)
			if w.popup != nil {
				_ = wl_proxy_add_listener(w.popup, &wb_popup_listener, w)
				if desc.role == .Popup && wb.seat != nil && wb.last_input_serial != 0 {
					send(w.popup, Popup_Request.Grab, {o = wb.seat}, {u = wb.last_input_serial})
				}
			}
		}
	} else {
		w.toplevel = create_proxy(w.xdg_surface, Xdg_Surface_Request.Get_Toplevel, &xdg_toplevel_interface, {})
		if w.toplevel != nil {
			_ = wl_proxy_add_listener(w.toplevel, &wb_toplevel_listener, w)
			if desc.title != "" {
				if ct, cerr := strings.clone_to_cstring(desc.title, context.temp_allocator); cerr == nil {
					send(w.toplevel, Toplevel_Request.Set_Title, {s = ct})
				}
			}
			if desc.app_id != "" {
				if ca, cerr := strings.clone_to_cstring(desc.app_id, context.temp_allocator); cerr == nil {
					send(w.toplevel, Toplevel_Request.Set_App_Id, {s = ca})
				}
			}
			if desc.min_w > 0 || desc.min_h > 0 {send(w.toplevel, Toplevel_Request.Set_Min_Size, {i = desc.min_w}, {i = desc.min_h})}
			if desc.max_w > 0 || desc.max_h > 0 {send(w.toplevel, Toplevel_Request.Set_Max_Size, {i = desc.max_w}, {i = desc.max_h})}
			if parent_win != nil && parent_win.toplevel != nil {
				send(w.toplevel, Toplevel_Request.Set_Parent, {o = parent_win.toplevel})
			}
			if wb.decoration_manager != nil && .Borderless not_in desc.flags {
				w.decoration = create_proxy(wb.decoration_manager, Decoration_Manager_Request.Get_Toplevel_Decoration, &decoration_interface, {}, {o = w.toplevel})
				if w.decoration != nil {
					_ = wl_proxy_add_listener(w.decoration, &wb_decoration_listener, w)
					send(w.decoration, Decoration_Request.Set_Mode, {u = 2}) // server-side
				}
			}
			if .Modal in desc.flags && wb.wm_dialog != nil {
				w.dialog = create_proxy(wb.wm_dialog, Wm_Dialog_Request.Get_Xdg_Dialog, &xdg_dialog_v1_interface, {}, {o = w.toplevel})
				if w.dialog != nil {send(w.dialog, Xdg_Dialog_Request.Set_Modal)}
			}
		}
	}

	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(wb.display)
	append(&wb.windows, w)
	return w.handle, true
}

@(private)
wb_destroy_window :: proc(data: rawptr, handle: Window_Handle) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	idx := -1
	for w, i in wb.windows {
		if w.handle == handle {idx = i; break}
	}
	if idx < 0 {return}
	w := wb.windows[idx]
	unordered_remove(&wb.windows, idx)

	for &slot in w.slots {release_storage(&slot)}
	destroy_proxy(w.dialog, Xdg_Dialog_Request.Destroy)
	destroy_proxy(w.decoration, Decoration_Request.Destroy)
	destroy_proxy(w.popup, Popup_Request.Destroy)
	destroy_proxy(w.toplevel, Toplevel_Request.Destroy)
	destroy_proxy(w.xdg_surface, Xdg_Surface_Request.Destroy)
	destroy_proxy(w.surface, Surface_Request.Destroy)
	_ = wl_display_flush(wb.display)
	free(w, wb.allocator)
}

@(private)
wb_window_geometry :: proc(data: rawptr, handle: Window_Handle) -> Window_Geometry {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	if w == nil {return {}}
	return {w.width, w.height, w.width * w.scale, w.height * w.scale, f32(w.scale)}
}

@(private)
wb_is_window_focused :: proc(data: rawptr, handle: Window_Handle) -> bool {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	return w != nil && w.focused
}

@(private)
wb_set_visible :: proc(data: rawptr, handle: Window_Handle, visible: bool) {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	if w == nil {return}
	if !visible {
		send(w.surface, Surface_Request.Attach, {o = nil}, {i = 0}, {i = 0})
		send(w.surface, Surface_Request.Commit)
		_ = wl_display_flush(w.backend.display)
	}
}

@(private)
wb_set_title :: proc(data: rawptr, handle: Window_Handle, title: string) {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	if w == nil || w.toplevel == nil {return}
	if ct, err := strings.clone_to_cstring(title, context.temp_allocator); err == nil {
		send(w.toplevel, Toplevel_Request.Set_Title, {s = ct})
		_ = wl_display_flush(w.backend.display)
	}
}

@(private)
wb_set_size_hints :: proc(data: rawptr, handle: Window_Handle, min_w, min_h, max_w, max_h: i32) -> bool {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	if w == nil || w.toplevel == nil {return false}
	if min_w > 0 || min_h > 0 {send(w.toplevel, Toplevel_Request.Set_Min_Size, {i = min_w}, {i = min_h})}
	if max_w > 0 || max_h > 0 {send(w.toplevel, Toplevel_Request.Set_Max_Size, {i = max_w}, {i = max_h})}
	_ = wl_display_flush(w.backend.display)
	return true
}

@(private)
wb_set_modal :: proc(data: rawptr, handle: Window_Handle, parent: Window_Handle, modal: bool) -> bool {
	wb := cast(^Wayland_Backend)data
	w := wb_find_window(wb, handle)
	if w == nil || w.toplevel == nil {return false}
	if parent != INVALID_WINDOW {
		if pw := wb_find_window(wb, parent); pw != nil && pw.toplevel != nil {
			send(w.toplevel, Toplevel_Request.Set_Parent, {o = pw.toplevel})
		}
	}
	if wb.wm_dialog != nil {
		if w.dialog == nil && modal {
			w.dialog = create_proxy(wb.wm_dialog, Wm_Dialog_Request.Get_Xdg_Dialog, &xdg_dialog_v1_interface, {}, {o = w.toplevel})
		}
		if w.dialog != nil {
			send(w.dialog, modal ? Xdg_Dialog_Request.Set_Modal : Xdg_Dialog_Request.Unset_Modal)
		}
	}
	_ = wl_display_flush(wb.display)
	return true
}

@(private)
wb_start_system_move :: proc(data: rawptr, handle: Window_Handle) -> bool {
	wb := cast(^Wayland_Backend)data
	w := wb_find_window(wb, handle)
	if w == nil || w.toplevel == nil || wb.seat == nil || wb.last_input_serial == 0 {return false}
	send(w.toplevel, Toplevel_Request.Move, {o = wb.seat}, {u = wb.last_input_serial})
	_ = wl_display_flush(wb.display)
	return true
}

@(private)
wb_start_system_resize :: proc(data: rawptr, handle: Window_Handle, edge: Resize_Edge) -> bool {
	wb := cast(^Wayland_Backend)data
	w := wb_find_window(wb, handle)
	if w == nil || w.toplevel == nil || wb.seat == nil || wb.last_input_serial == 0 {return false}
	send(w.toplevel, Toplevel_Request.Resize, {o = wb.seat}, {u = wb.last_input_serial}, {u = resize_edge_to_xdg(edge)})
	_ = wl_display_flush(wb.display)
	return true
}

@(private)
wb_apply_output :: proc(data: rawptr, handle: Window_Handle, out: ^Output) {
	wb := cast(^Wayland_Backend)data
	if wb == nil || out == nil {return}
	if wb.cursor_shape != nil && wb.pointer_enter_serial != 0 && wb.pointer_focus == handle {
		if !wb.has_last_cursor || wb.last_cursor != out.cursor {
			send(wb.cursor_shape, Cursor_Shape_Device_Request.Set_Shape, {u = wb.pointer_enter_serial}, {u = cursor_kind_to_wp_shape(out.cursor)})
			wb.last_cursor = out.cursor
			wb.has_last_cursor = true
		}
	}
	if wb.text_input != nil && wb.ime_focus == handle {
		ti := out.text_input
		if ti.active && !wb.ime_enabled {
			send(wb.text_input, Text_Input_V3_Request.Enable)
			wb.ime_enabled = true
		} else if !ti.active && wb.ime_enabled {
			send(wb.text_input, Text_Input_V3_Request.Disable)
			wb.ime_enabled = false
		}
		if wb.ime_enabled {
			send(wb.text_input, Text_Input_V3_Request.Set_Cursor_Rectangle, {i = i32(ti.x)}, {i = i32(ti.y)}, {i = max(1, i32(ti.w))}, {i = max(1, i32(ti.h))})
		}
		send(wb.text_input, Text_Input_V3_Request.Commit)
	}
	_ = wl_display_flush(wb.display)
}

@(private)
wb_clipboard_get :: proc(data: rawptr, kind: Clipboard_Kind, mime: string, alloc: mem.Allocator) -> ([]u8, bool) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return nil, false}
	src := kind == .Primary ? wb.primary_source : wb.clipboard_source
	if src != nil {
		if bytes, ok := src.entries[mime]; ok {
			out, err := make([]u8, len(bytes), alloc)
			if err != nil {return nil, false}
			copy(out, bytes)
			return out, true
		}
	}
	offer := kind == .Primary ? wb.primary_offer : wb.clipboard_offer
	return wb_read_offer(wb, offer, mime, alloc)
}

@(private)
wb_clipboard_set :: proc(data: rawptr, kind: Clipboard_Kind, mimes: []string, provide: Clipboard_Provide_Proc, user_data: rawptr) -> bool {
	wb := cast(^Wayland_Backend)data
	if wb == nil || provide == nil || len(mimes) == 0 {return false}
	is_primary := kind == .Primary
	if is_primary && (wb.primary_selection_manager == nil || wb.primary_device == nil) {return false}
	if !is_primary && (wb.data_device_manager == nil || wb.data_device == nil) {return false}

	src, err := new(WL_Source, wb.allocator)
	if err != nil {return false}
	src.allocator = wb.allocator
	src.is_primary = is_primary
	src.backend = wb
	src.entries = make(map[string][]u8, wb.allocator)

	if is_primary {
		src.proxy = create_proxy(wb.primary_selection_manager, Primary_Selection_Manager_Request.Create_Source, &zwp_primary_selection_source_v1_interface, {})
	} else {
		src.proxy = create_proxy(wb.data_device_manager, Data_Device_Manager_Request.Create_Data_Source, &wl_data_source_interface, {})
	}
	if src.proxy == nil {wb_free_source(src); return false}

	for m in mimes {
		bytes, ok := provide(m, user_data, wb.allocator)
		if !ok {continue}
		k, kerr := strings.clone(m, wb.allocator)
		if kerr != nil {delete(bytes, wb.allocator); continue}
		src.entries[k] = bytes
		if cm, cerr := strings.clone_to_cstring(m, context.temp_allocator); cerr == nil {
			if is_primary {send(src.proxy, Primary_Selection_Source_Request.Offer, {s = cm})}
			else {send(src.proxy, Data_Source_Request.Offer, {s = cm})}
		}
	}
	if len(src.entries) == 0 {wb_free_source(src); return false}

	if is_primary {
		_ = wl_proxy_add_listener(src.proxy, &wb_primary_source_listener, src)
		wb_free_source(wb.primary_source)
		wb.primary_source = src
		send(wb.primary_device, Primary_Selection_Device_Request.Set_Selection, {o = src.proxy}, {u = wb.last_input_serial})
	} else {
		_ = wl_proxy_add_listener(src.proxy, &wb_data_source_listener, src)
		wb_free_source(wb.clipboard_source)
		wb.clipboard_source = src
		send(wb.data_device, Data_Device_Request.Set_Selection, {o = src.proxy}, {u = wb.last_input_serial})
	}
	_ = wl_display_flush(wb.display)
	return true
}

@(private)
wb_clipboard_get_text :: proc(data: rawptr, kind: Clipboard_Kind, alloc: mem.Allocator) -> (string, bool) {
	if bytes, ok := wb_clipboard_get(data, kind, "text/plain;charset=utf-8", alloc); ok {return string(bytes), true}
	if bytes, ok := wb_clipboard_get(data, kind, "text/plain", alloc); ok {return string(bytes), true}
	return "", false
}

@(private)
wb_clipboard_set_text :: proc(data: rawptr, kind: Clipboard_Kind, text: string) -> bool {
	mimes := [?]string{"text/plain;charset=utf-8", "text/plain"}
	t := text
	provide :: proc(_: string, ud: rawptr, alloc: mem.Allocator) -> ([]u8, bool) {
		s := (cast(^string)ud)^
		out, err := make([]u8, len(s), alloc)
		if err != nil {return nil, false}
		copy(out, s)
		return out, true
	}
	return wb_clipboard_set(data, kind, mimes[:], provide, &t)
}

@(private)
wb_clipboard_has_text :: proc(data: rawptr, kind: Clipboard_Kind) -> bool {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return false}
	if (kind == .Primary ? wb.primary_source : wb.clipboard_source) != nil {return true}
	offer := kind == .Primary ? wb.primary_offer : wb.clipboard_offer
	if offer == nil {return false}
	for m in offer.mimes {
		if m == "text/plain;charset=utf-8" || m == "text/plain" {return true}
	}
	return false
}

// Per-window SHM Surface_Presenter for native Wayland windows.
@(private)
wb_create_presenter :: proc(data: rawptr, handle: Window_Handle) -> (Surface_Presenter, bool) {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	if w == nil {return {}, false}
	return {
		data           = w,
		acquire_target = wb_presenter_acquire,
		present_target = wb_presenter_present,
		commit_noop    = wb_presenter_commit_noop,
	}, true
}

@(private)
wb_presenter_acquire :: proc(data: rawptr, width, height: int) -> (Pixel_Buffer, Damage_Rect, bool, bool) {
	w := cast(^WL_Window)data
	if w == nil || width <= 0 || height <= 0 {return {}, {}, true, false}
	_ = wl_display_dispatch_pending(w.backend.display)
	iw, ih := i32(width), i32(height)
	size_changed := w.shm_w != iw || w.shm_h != ih
	if size_changed {
		w.shm_w, w.shm_h = iw, ih
		for i in 0..<BUFFER_COUNT {w.slot_dirty[i] = {0, 0, iw, ih}}
	}
	chosen := -1
	for offset in 0..<BUFFER_COUNT {
		idx := (w.next_slot + offset) % BUFFER_COUNT
		if !w.slots[idx].busy {chosen = idx; break}
	}
	if chosen < 0 {return {}, {}, true, false}
	old_w, old_h := w.slots[chosen].width, w.slots[chosen].height
	if !prepare_buffer(&w.slots[chosen], w.backend.shm, iw, ih, w.transparent) {return {}, {}, true, false}
	needs_full := size_changed || old_w != iw || old_h != ih
	dirty := needs_full ? Damage_Rect{0, 0, width, height} : Damage_Rect{int(w.slot_dirty[chosen].left), int(w.slot_dirty[chosen].top), int(w.slot_dirty[chosen].right), int(w.slot_dirty[chosen].bottom)}
	w.pending_slot = chosen
	return {pixels = w.slots[chosen].pixels[:width * height], width = width, height = height, stride = width}, dirty, needs_full, true
}

@(private)
wb_presenter_present :: proc(data: rawptr, buf: Pixel_Buffer, damage: Damage_Rect, _: bool) -> Presenter_Result {
	w := cast(^WL_Window)data
	if w == nil || w.pending_slot < 0 {return .Failed}
	slot_idx := w.pending_slot
	w.pending_slot = -1
	slot := &w.slots[slot_idx]
	dmg := SHM_Damage_Rect{i32(damage.left), i32(damage.top), i32(damage.right), i32(damage.bottom)}
	if dmg.left >= dmg.right || dmg.top >= dmg.bottom {dmg = {0, 0, i32(buf.width), i32(buf.height)}}
	for i in 0..<BUFFER_COUNT {
		if i == slot_idx {w.slot_dirty[i] = {}}
		else {w.slot_dirty[i] = union_damage(w.slot_dirty[i], dmg)}
	}
	slot.busy = true
	w.next_slot = (slot_idx + 1) % BUFFER_COUNT
	if wl_proxy_get_version(w.surface) >= 3 {send(w.surface, Surface_Request.Set_Buffer_Scale, {i = w.scale})}
	send(w.surface, Surface_Request.Attach, {o = slot.handle}, {i = 0}, {i = 0})
	if wl_proxy_get_version(w.surface) >= 4 {
		send(w.surface, Surface_Request.Damage_Buffer, {i = dmg.left}, {i = dmg.top}, {i = dmg.right - dmg.left}, {i = dmg.bottom - dmg.top})
	}
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
	return .Presented
}

@(private)
wb_presenter_commit_noop :: proc(data: rawptr) {
	w := cast(^WL_Window)data
	if w == nil {return}
	if wl_proxy_get_version(w.surface) >= 4 {
		send(w.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = 1}, {i = 1})
	}
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
}
