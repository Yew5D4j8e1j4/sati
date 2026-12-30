#+build linux
package platform

import "base:runtime"
import "core:c"
import "core:encoding/entity"
import "core:mem"
import "core:strings"
import "core:time"
import "core:unicode/utf8"
import "core:sys/posix"
import "core:sys/linux"

when ODIN_PLATFORM_SUBTARGET != .Android {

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
	wl_touch_interface: Interface
	wl_data_device_manager_interface: Interface
	wl_data_device_interface: Interface
	wl_data_offer_interface: Interface
	wl_data_source_interface: Interface
}

@(private)
Surface_Request :: enum u32 {
	Destroy = 0, Attach = 1, Damage = 2, Commit = 6, Set_Buffer_Scale = 8, Damage_Buffer = 9, Offset = 10,
}

// Version 1 of the stable xdg-shell and optional xdg-decoration protocols.
// The wire opcodes below follow the XML order; unused constructors are never sent.
@(private)
Shell_Request :: enum u32 {Destroy, Create_Positioner, Get_Surface, Pong}
@(private)
Xdg_Surface_Request :: enum u32 {Destroy, Get_Toplevel, Get_Popup, Set_Geometry, Ack_Configure}
@(private)
Toplevel_Request :: enum u32 {Destroy, Set_Parent, Set_Title, Set_App_Id, Show_Menu, Move, Resize, Set_Max_Size, Set_Min_Size, Set_Maximized, Unset_Maximized, Set_Fullscreen, Unset_Fullscreen, Set_Minimized}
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
shell_interface := Interface{"xdg_wm_base", 6, len(shell_requests), raw_data(shell_requests[:]), len(shell_events), raw_data(shell_events[:])}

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
xdg_surface_interface := Interface{"xdg_surface", 6, len(xdg_surface_requests), raw_data(xdg_surface_requests[:]), len(xdg_surface_events), raw_data(xdg_surface_events[:])}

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
	{"set_maximized", "", nil},
	{"unset_maximized", "", nil},
	{"set_fullscreen", "?o", nil},
	{"unset_fullscreen", "", nil},
	{"set_minimized", "", nil},
}
@(private)
toplevel_events := [?]Message{
	{"configure", "iia", nil},
	{"close", "", nil},
	{"configure_bounds", "4ii", nil},
	{"wm_capabilities", "5a", nil},
}
@(private)
xdg_toplevel_interface := Interface{"xdg_toplevel", 6, len(toplevel_requests), raw_data(toplevel_requests[:]), len(toplevel_events), raw_data(toplevel_events[:])}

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

@(private)
BUFFER_COUNT :: 5
@(private)
MAX_BUFFER_BYTES :: 256 * 1024 * 1024
@(private)
POOL_GRANULARITY :: 1024 * 1024
@(private)
MAX_POOL_HEADROOM :: 4 * POOL_GRANULARITY

@(private)
Buffer :: struct {
	handle, pool:  Proxy,
	pixels:        []u32,
	width, height: i32,
	stride:        int,
	busy:          bool,
	last_commit:   u64,
}

@(private)
shm_stride :: proc(width: int) -> int {
	// Align row bytes to 256 for linear DMA-BUF import.
	return (width + 63) & ~int(63)
}

@(private)
available_buffer :: proc(buffers: []Buffer, width, height: i32) -> int {
	exact, reusable, empty := -1, -1, -1
	count := shm_stride(int(width)) * int(height)
	for &buffer, i in buffers {
		if buffer.busy {continue}
		if buffer.handle != nil && buffer.width == width && buffer.height == height {
			if exact < 0 || buffer.last_commit > buffers[exact].last_commit {exact = i}
		} else if len(buffer.pixels) >= count {
			if reusable < 0 || len(buffer.pixels) < len(buffers[reusable].pixels) {reusable = i}
		} else if empty < 0 || len(buffer.pixels) < len(buffers[empty].pixels) {
			empty = i
		}
	}
	if exact >= 0 {return exact}
	if reusable >= 0 {return reusable}
	return empty
}

@(private)
prepare_buffer :: proc(buffer: ^Buffer, shm: Proxy, width, height: i32, transparent: bool) -> bool {
	if width <= 0 || height <= 0 || width > MAX_BUFFER_BYTES / size_of(u32) {return false}
	stride := shm_stride(int(width))
	if stride > MAX_BUFFER_BYTES / size_of(u32) / int(height) {return false}
	if buffer.handle != nil && buffer.width == width && buffer.height == height {return true}
	needed := stride * int(height) * size_of(u32)
	if needed > len(buffer.pixels) * size_of(u32) {
		// Reserve for growth without changing the visible buffer dimensions.
		size := needed + min(needed / 2, MAX_POOL_HEADROOM)
		size = min((size + POOL_GRANULARITY - 1) / POOL_GRANULARITY * POOL_GRANULARITY, MAX_BUFFER_BYTES)
		memfd, fd_error := linux.memfd_create("sati-wayland-shm", {.CLOEXEC, .ALLOW_SEALING})
		if fd_error != .NONE {return false}
		fd := posix.FD(memfd)
		defer posix.close(fd)
		if posix.ftruncate(fd, posix.off_t(size)) != .OK {return false}
		if linux.fcntl(memfd, linux.F_ADD_SEALS, {.SHRINK, .SEAL}) != .NONE {return false}
		mapped := posix.mmap(nil, c.size_t(size), {.READ, .WRITE}, {.SHARED}, fd, 0)
		if mapped == posix.MAP_FAILED || mapped == nil {return false}
		pool := create_proxy(shm, 0, &wl_shm_pool_interface, {}, {fd = c.int(fd)}, {i = i32(size)})
		if pool == nil {
			_ = posix.munmap(mapped, c.size_t(size))
			return false
		}
		release_storage(buffer)
		buffer.pool = pool
		buffer.pixels = ([^]u32)(mapped)[:size / size_of(u32)]
	}
	destroy_proxy(buffer.handle, 0)
	// ARGB8888 = 0, XRGB8888 = 1; both are mandatory wl_shm formats.
	format: u32 = transparent ? 0 : 1
	buffer.handle = create_proxy(buffer.pool, 0, &wl_buffer_interface, {}, {i = 0}, {i = width}, {i = height}, {i = i32(stride * size_of(u32))}, {u = format})
	if buffer.handle == nil {return false}
	if wl_proxy_add_listener(buffer.handle, &buffer_listener, buffer) != 0 {
		destroy_proxy(buffer.handle, 0)
		buffer.handle = nil
		return false
	}
	buffer.width, buffer.height, buffer.stride = width, height, stride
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
	stride:                        int, // pixels per row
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
	slot := available_buffer(window.buffers[:], i32(width), i32(height))
	if slot < 0 {return .Busy}
	buffer := &window.buffers[slot]
	if !prepare_buffer(buffer, window.shm, i32(width), i32(height), window.transparent) {return .Failed}

	frame := Frame{
		pixels         = buffer.pixels[:buffer.stride * int(height)],
		stride         = buffer.stride,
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
		ver := min(version, u32(wl_surface_interface.version), 6)
		if ver >= 4 && window.compositor == nil {
			window.compositor = bind(registry, name, &wl_compositor_interface, ver)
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

MAX_SHM_DAMAGE_RECTS :: 32

SHM_Damage_Region :: struct {
	rects: [MAX_SHM_DAMAGE_RECTS]Damage_Rect,
	count: int,
}

@(private)
shm_region_set_full :: proc(reg: ^SHM_Damage_Region, width, height: int) {
	reg.rects[0] = {0, 0, width, height}
	reg.count = width > 0 && height > 0 ? 1 : 0
}

@(private)
shm_region_add_rects :: proc(reg: ^SHM_Damage_Region, rects: []Damage_Rect, width, height: int) {
	if width <= 0 || height <= 0 {return}
	if len(rects) == 0 {
		shm_region_set_full(reg, width, height)
		return
	}
	// Maintain a strictly disjoint set of rectangles so front-buffer repair
	// never copies any pixel more than once.
	pending: [MAX_SHM_DAMAGE_RECTS]Damage_Rect
	for r in rects {
		l := clamp(r.left, 0, width)
		t := clamp(r.top, 0, height)
		ri := clamp(r.right, l, width)
		b := clamp(r.bottom, t, height)
		if l >= ri || t >= b {continue}

		// Subtract all existing rects in reg from {l, t, ri, b} so only non-overlapping pieces are added.
		pcount := 1
		pending[0] = {l, t, ri, b}
		overflow := false
		for i in 0..<reg.count {
			e := reg.rects[i]
			pi := 0
			for pi < pcount {
				p := pending[pi]
				if p.right <= e.left || p.left >= e.right || p.bottom <= e.top || p.top >= e.bottom {
					pi += 1
					continue
				}
				pcount -= 1
				pending[pi] = pending[pcount]
				// Append up to 4 non-overlapping remainder strips.
				strips: [4]Damage_Rect
				sc := 0
				if p.top < e.top       {strips[sc] = {p.left, p.top, p.right, e.top}; sc += 1}
				if p.bottom > e.bottom {strips[sc] = {p.left, e.bottom, p.right, p.bottom}; sc += 1}
				mt, mb := max(p.top, e.top), min(p.bottom, e.bottom)
				if p.left < e.left     {strips[sc] = {p.left, mt, e.left, mb}; sc += 1}
				if p.right > e.right   {strips[sc] = {e.right, mt, p.right, mb}; sc += 1}
				if pcount + sc > MAX_SHM_DAMAGE_RECTS {
					overflow = true
					break
				}
				for k in 0..<sc {
					pending[pcount] = strips[k]
					pcount += 1
				}
			}
			if overflow {break}
		}
		if overflow || reg.count + pcount > MAX_SHM_DAMAGE_RECTS {
			u := Damage_Rect{l, t, ri, b}
			for i in 0..<reg.count {
				e := reg.rects[i]
				u.left = min(u.left, e.left)
				u.top = min(u.top, e.top)
				u.right = max(u.right, e.right)
				u.bottom = max(u.bottom, e.bottom)
			}
			reg.rects[0] = u
			reg.count = 1
		} else {
			for k in 0..<pcount {
				reg.rects[reg.count] = pending[k]
				reg.count += 1
			}
		}
	}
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
	slot_dirty:   [BUFFER_COUNT]SHM_Damage_Region,
	front_slot:   int,
	shm_w, shm_h: i32,
}

attach_external :: proc(display, surface: rawptr, transparent := false, allocator := context.allocator) -> (^External_Surface, bool) {
	if display == nil || surface == nil {return nil, false}
	ext, err := new(External_Surface, allocator)
	if err != nil {return nil, false}
	ext.allocator = allocator
	ext.display = Proxy(display)
	ext.surface = Proxy(surface)
	ext.transparent = transparent
	ext.front_slot = -1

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

external_acquire :: proc(ext: ^External_Surface, width, height: i32) -> (pixels: []u32, front: Pixel_Buffer, slot: int, stride: int, slot_dirty: []Damage_Rect, full_paint: bool, ok: bool) {
	if ext == nil || width <= 0 || height <= 0 {return nil, {}, -1, 0, nil, true, false}
	if i64(width) > MAX_BUFFER_BYTES / 4 / i64(height) {return nil, {}, -1, 0, nil, true, false}
	_ = wl_display_dispatch_pending(ext.display)

	if ext.shm_w != width || ext.shm_h != height {
		ext.shm_w, ext.shm_h = width, height
		ext.front_slot = -1
		for i in 0..<BUFFER_COUNT {
			ext.slot_valid[i] = false
			shm_region_set_full(&ext.slot_dirty[i], int(width), int(height))
		}
	}

	count := shm_stride(int(width)) * int(height)
	chosen := available_buffer(ext.buffers[:], width, height)
	if chosen < 0 {return nil, {}, -1, 0, nil, true, false}

	buf := &ext.buffers[chosen]
	same_size := buf.handle != nil && buf.width == width && buf.height == height
	if !prepare_buffer(buf, ext.shm, width, height, ext.transparent) {return nil, {}, -1, 0, nil, true, false}
	if !same_size {
		ext.slot_valid[chosen] = false
		shm_region_set_full(&ext.slot_dirty[chosen], int(width), int(height))
	}
	has_front := ext.front_slot >= 0 && ext.front_slot != chosen &&
		ext.buffers[ext.front_slot].handle != nil &&
		ext.buffers[ext.front_slot].width == width &&
		ext.buffers[ext.front_slot].height == height
	if has_front {
		fb := &ext.buffers[ext.front_slot]
		front = {pixels = fb.pixels[:fb.stride * int(height)], width = int(width), height = int(height), stride = fb.stride}
		return buf.pixels[:count], front, chosen, buf.stride, ext.slot_dirty[chosen].rects[:ext.slot_dirty[chosen].count], false, true
	}
	if ext.front_slot == chosen && ext.slot_valid[chosen] {
		return buf.pixels[:count], {}, chosen, buf.stride, nil, false, true
	}
	return buf.pixels[:count], {}, chosen, buf.stride, nil, true, true
}

external_commit :: proc(ext: ^External_Surface, slot: int, width, height: i32, damage: []Damage_Rect = nil) -> bool {
	if ext == nil || slot < 0 || slot >= BUFFER_COUNT {return false}
	buf := &ext.buffers[slot]
	if buf.handle == nil {return false}

	send(ext.surface, Surface_Request.Attach, {o = buf.handle}, {i = 0}, {i = 0})
	sent_any := false
	for r in damage {
		l := clamp(i32(r.left), 0, width)
		t := clamp(i32(r.top), 0, height)
		ri := clamp(i32(r.right), l, width)
		b := clamp(i32(r.bottom), t, height)
		if l < ri && t < b {
			send(ext.surface, Surface_Request.Damage_Buffer, {i = l}, {i = t}, {i = ri - l}, {i = b - t})
			sent_any = true
		}
	}
	if !sent_any {
		send(ext.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = width}, {i = height})
	}
	send(ext.surface, Surface_Request.Commit)
	ext.commit_count += 1
	buf.last_commit = ext.commit_count
	buf.busy = true

	ext.slot_valid[slot] = true
	ext.slot_dirty[slot].count = 0
	ext.front_slot = slot
	for j in 0..<BUFFER_COUNT {
		if j == slot || !ext.slot_valid[j] {continue}
		shm_region_add_rects(&ext.slot_dirty[j], damage, int(width), int(height))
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
Touch_Request :: enum u32 {Release = 0}

@(private)
Fractional_Scale_Manager_Request :: enum u32 {Destroy = 0, Get_Fractional_Scale = 1}
@(private)
Fractional_Scale_Request :: enum u32 {Destroy = 0}
@(private)
Viewporter_Request :: enum u32 {Destroy = 0, Get_Viewport = 1}
@(private)
Viewport_Request :: enum u32 {Destroy = 0, Set_Source = 1, Set_Destination = 2}
@(private)
Xdg_Exporter_Request :: enum u32 {Destroy = 0, Export_Toplevel = 1}
@(private)
Xdg_Exported_Request :: enum u32 {Destroy = 0}
@(private)
Xdg_Activation_Request :: enum u32 {Destroy = 0, Get_Activation_Token = 1, Activate = 2}
@(private)
Xdg_Activation_Token_Request :: enum u32 {Set_Serial = 0, Set_App_Id = 1, Set_Surface = 2, Commit = 3, Destroy = 4}
@(private)
Linux_Dmabuf_Request :: enum u32 {Destroy = 0, Create_Params = 1}
@(private)
Linux_Buffer_Params_Request :: enum u32 {Destroy = 0, Add = 1, Create = 2, Create_Immed = 3}
@(private)
Syncobj_Manager_Request :: enum u32 {Destroy = 0, Get_Surface = 1, Import_Timeline = 2}
@(private)
Syncobj_Timeline_Request :: enum u32 {Destroy = 0}
@(private)
Syncobj_Surface_Request :: enum u32 {Destroy = 0, Set_Acquire_Point = 1, Set_Release_Point = 2}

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
fractional_scale_get_types := [?]^Interface{&wp_fractional_scale_v1_interface, &wl_surface_interface}
@(private)
fractional_scale_manager_requests := [?]Message{
	{"destroy", "", nil},
	{"get_fractional_scale", "no", raw_data(fractional_scale_get_types[:])},
}
@(private)
wp_fractional_scale_manager_v1_interface := Interface{"wp_fractional_scale_manager_v1", 1, len(fractional_scale_manager_requests), raw_data(fractional_scale_manager_requests[:]), 0, nil}

@(private)
fractional_scale_requests := [?]Message{
	{"destroy", "", nil},
}
@(private)
fractional_scale_events := [?]Message{
	{"preferred_scale", "u", nil},
}
@(private)
wp_fractional_scale_v1_interface := Interface{"wp_fractional_scale_v1", 1, len(fractional_scale_requests), raw_data(fractional_scale_requests[:]), len(fractional_scale_events), raw_data(fractional_scale_events[:])}

@(private)
viewporter_get_types := [?]^Interface{&wp_viewport_interface, &wl_surface_interface}
@(private)
viewporter_requests := [?]Message{
	{"destroy", "", nil},
	{"get_viewport", "no", raw_data(viewporter_get_types[:])},
}
@(private)
wp_viewporter_interface := Interface{"wp_viewporter", 1, len(viewporter_requests), raw_data(viewporter_requests[:]), 0, nil}

@(private)
viewport_requests := [?]Message{
	{"destroy", "", nil},
	{"set_source", "ffff", nil},
	{"set_destination", "ii", nil},
}
@(private)
wp_viewport_interface := Interface{"wp_viewport", 1, len(viewport_requests), raw_data(viewport_requests[:]), 0, nil}

@(private)
xdg_exporter_types := [?]^Interface{&zxdg_exported_v2_interface, &wl_surface_interface}
@(private)
xdg_exporter_requests := [?]Message{
	{"destroy", "", nil},
	{"export_toplevel", "no", raw_data(xdg_exporter_types[:])},
}
@(private)
zxdg_exporter_v2_interface := Interface{"zxdg_exporter_v2", 1, len(xdg_exporter_requests), raw_data(xdg_exporter_requests[:]), 0, nil}

@(private)
xdg_exported_requests := [?]Message{
	{"destroy", "", nil},
}
@(private)
xdg_exported_events := [?]Message{
	{"handle", "s", nil},
}
@(private)
zxdg_exported_v2_interface := Interface{"zxdg_exported_v2", 1, len(xdg_exported_requests), raw_data(xdg_exported_requests[:]), len(xdg_exported_events), raw_data(xdg_exported_events[:])}

@(private)
xdg_activation_get_token_types := [?]^Interface{&xdg_activation_token_v1_interface}
@(private)
xdg_activation_activate_types := [?]^Interface{nil, &wl_surface_interface}
@(private)
xdg_activation_requests := [?]Message{
	{"destroy", "", nil},
	{"get_activation_token", "n", raw_data(xdg_activation_get_token_types[:])},
	{"activate", "so", raw_data(xdg_activation_activate_types[:])},
}
@(private)
xdg_activation_v1_interface := Interface{"xdg_activation_v1", 1, len(xdg_activation_requests), raw_data(xdg_activation_requests[:]), 0, nil}

@(private)
xdg_activation_token_serial_types := [?]^Interface{nil, &wl_seat_interface}
@(private)
xdg_activation_token_surface_types := [?]^Interface{&wl_surface_interface}
@(private)
xdg_activation_token_requests := [?]Message{
	{"set_serial", "uo", raw_data(xdg_activation_token_serial_types[:])},
	{"set_app_id", "s", nil},
	{"set_surface", "o", raw_data(xdg_activation_token_surface_types[:])},
	{"commit", "", nil},
	{"destroy", "", nil},
}
@(private)
xdg_activation_token_events := [?]Message{
	{"done", "s", nil},
}
@(private)
xdg_activation_token_v1_interface := Interface{"xdg_activation_token_v1", 1, len(xdg_activation_token_requests), raw_data(xdg_activation_token_requests[:]), len(xdg_activation_token_events), raw_data(xdg_activation_token_events[:])}

@(private)
linux_dmabuf_create_params_types := [?]^Interface{&zwp_linux_buffer_params_v1_interface}
@(private)
linux_dmabuf_requests := [?]Message{
	{"destroy", "", nil},
	{"create_params", "n", raw_data(linux_dmabuf_create_params_types[:])},
}
@(private)
linux_dmabuf_events := [?]Message{
	{"format", "u", nil},
	{"modifier", "uuu", nil},
}
@(private)
zwp_linux_dmabuf_v1_interface := Interface{"zwp_linux_dmabuf_v1", 3, len(linux_dmabuf_requests), raw_data(linux_dmabuf_requests[:]), len(linux_dmabuf_events), raw_data(linux_dmabuf_events[:])}

@(private)
linux_buffer_params_created_types := [?]^Interface{&wl_buffer_interface}
@(private)
linux_buffer_params_create_immed_types := [?]^Interface{&wl_buffer_interface, nil, nil, nil, nil}
@(private)
linux_buffer_params_requests := [?]Message{
	{"destroy", "", nil},
	{"add", "huuuuu", nil},
	{"create", "iiuu", nil},
	{"create_immed", "niiuu", raw_data(linux_buffer_params_create_immed_types[:])},
}
@(private)
linux_buffer_params_events := [?]Message{
	{"created", "n", raw_data(linux_buffer_params_created_types[:])},
	{"failed", "", nil},
}
@(private)
zwp_linux_buffer_params_v1_interface := Interface{"zwp_linux_buffer_params_v1", 3, len(linux_buffer_params_requests), raw_data(linux_buffer_params_requests[:]), len(linux_buffer_params_events), raw_data(linux_buffer_params_events[:])}

@(private)
syncobj_manager_get_surface_types := [?]^Interface{&wp_linux_drm_syncobj_surface_v1_interface, &wl_surface_interface}
@(private)
syncobj_manager_import_timeline_types := [?]^Interface{&wp_linux_drm_syncobj_timeline_v1_interface, nil}
@(private)
syncobj_manager_requests := [?]Message{
	{"destroy", "", nil},
	{"get_surface", "no", raw_data(syncobj_manager_get_surface_types[:])},
	{"import_timeline", "nh", raw_data(syncobj_manager_import_timeline_types[:])},
}
@(private)
wp_linux_drm_syncobj_manager_v1_interface := Interface{"wp_linux_drm_syncobj_manager_v1", 1, len(syncobj_manager_requests), raw_data(syncobj_manager_requests[:]), 0, nil}

@(private)
syncobj_timeline_requests := [?]Message{
	{"destroy", "", nil},
}
@(private)
wp_linux_drm_syncobj_timeline_v1_interface := Interface{"wp_linux_drm_syncobj_timeline_v1", 1, len(syncobj_timeline_requests), raw_data(syncobj_timeline_requests[:]), 0, nil}

@(private)
syncobj_surface_point_types := [?]^Interface{&wp_linux_drm_syncobj_timeline_v1_interface, nil, nil}
@(private)
syncobj_surface_requests := [?]Message{
	{"destroy", "", nil},
	{"set_acquire_point", "ouu", raw_data(syncobj_surface_point_types[:])},
	{"set_release_point", "ouu", raw_data(syncobj_surface_point_types[:])},
}
@(private)
wp_linux_drm_syncobj_surface_v1_interface := Interface{"wp_linux_drm_syncobj_surface_v1", 1, len(syncobj_surface_requests), raw_data(syncobj_surface_requests[:]), 0, nil}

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

// Relative Pointer (zwp_relative_pointer_unstable_v1)
@(private)
Rel_Ptr_Mgr_Request :: enum u32 {Destroy = 0, Get_Relative_Pointer = 1}
@(private)
Rel_Ptr_Request :: enum u32 {Destroy = 0}
@(private)
rel_ptr_mgr_types := [?]^Interface{&zwp_relative_pointer_v1_interface, &wl_pointer_interface}
@(private)
rel_ptr_mgr_requests := [?]Message{
	{"destroy", "", nil},
	{"get_relative_pointer", "no", raw_data(rel_ptr_mgr_types[:])},
}
@(private)
zwp_relative_pointer_manager_v1_interface := Interface{"zwp_relative_pointer_manager_v1", 1, len(rel_ptr_mgr_requests), raw_data(rel_ptr_mgr_requests[:]), 0, nil}
@(private)
rel_ptr_requests := [?]Message{{"destroy", "", nil}}
@(private)
rel_ptr_events := [?]Message{{"relative_motion", "uuffff", nil}}
@(private)
zwp_relative_pointer_v1_interface := Interface{"zwp_relative_pointer_v1", 1, len(rel_ptr_requests), raw_data(rel_ptr_requests[:]), len(rel_ptr_events), raw_data(rel_ptr_events[:])}

// Pointer Constraints (zwp_pointer_constraints_unstable_v1)
@(private)
Ptr_Constraints_Request :: enum u32 {Destroy = 0, Lock_Pointer = 1, Confine_Pointer = 2}
@(private)
Locked_Ptr_Request :: enum u32 {Destroy = 0, Set_Cursor_Position_Hint = 1, Set_Region = 2}
@(private)
lock_ptr_types := [?]^Interface{&zwp_locked_pointer_v1_interface, &wl_surface_interface, &wl_pointer_interface, nil, nil}
@(private)
ptr_constraints_requests := [?]Message{
	{"destroy", "", nil},
	{"lock_pointer", "noo?ou", raw_data(lock_ptr_types[:])},
	{"confine_pointer", "noo?ou", raw_data(lock_ptr_types[:])},
}
@(private)
zwp_pointer_constraints_v1_interface := Interface{"zwp_pointer_constraints_v1", 1, len(ptr_constraints_requests), raw_data(ptr_constraints_requests[:]), 0, nil}
@(private)
locked_ptr_requests := [?]Message{
	{"destroy", "", nil},
	{"set_cursor_position_hint", "ff", nil},
	{"set_region", "?o", nil},
}
@(private)
locked_ptr_events := [?]Message{
	{"locked", "", nil},
	{"unlocked", "", nil},
}
@(private)
zwp_locked_pointer_v1_interface := Interface{"zwp_locked_pointer_v1", 1, len(locked_ptr_requests), raw_data(locked_ptr_requests[:]), len(locked_ptr_events), raw_data(locked_ptr_events[:])}

// Tablet / Pen Stylus (zwp_tablet_v2)
@(private)
Tablet_Mgr_Request :: enum u32 {Get_Tablet_Seat = 0, Destroy = 1}
@(private)
Tablet_Seat_Request :: enum u32 {Destroy = 0}
@(private)
Tablet_Tool_Request :: enum u32 {Set_Cursor = 0, Destroy = 1}
@(private)
tablet_mgr_types := [?]^Interface{&zwp_tablet_seat_v2_interface, &wl_seat_interface}
@(private)
tablet_mgr_requests := [?]Message{
	{"get_tablet_seat", "no", raw_data(tablet_mgr_types[:])},
	{"destroy", "", nil},
}
@(private)
zwp_tablet_manager_v2_interface := Interface{"zwp_tablet_manager_v2", 1, len(tablet_mgr_requests), raw_data(tablet_mgr_requests[:]), 0, nil}
@(private)
tablet_added_types := [?]^Interface{&zwp_tablet_v2_interface}
@(private)
tool_added_types := [?]^Interface{&zwp_tablet_tool_v2_interface}
@(private)
pad_added_types := [?]^Interface{&zwp_tablet_pad_v2_interface}
@(private)
tablet_seat_requests := [?]Message{{"destroy", "", nil}}
@(private)
tablet_seat_events := [?]Message{
	{"tablet_added", "n", raw_data(tablet_added_types[:])},
	{"tool_added", "n", raw_data(tool_added_types[:])},
	{"pad_added", "n", raw_data(pad_added_types[:])},
}
@(private)
zwp_tablet_seat_v2_interface := Interface{"zwp_tablet_seat_v2", 1, len(tablet_seat_requests), raw_data(tablet_seat_requests[:]), len(tablet_seat_events), raw_data(tablet_seat_events[:])}
@(private)
tablet_v2_requests := [?]Message{{"destroy", "", nil}}
@(private)
tablet_v2_events := [?]Message{
	{"name", "s", nil},
	{"id", "uu", nil},
	{"path", "s", nil},
	{"done", "", nil},
	{"removed", "", nil},
}
@(private)
zwp_tablet_v2_interface := Interface{"zwp_tablet_v2", 1, len(tablet_v2_requests), raw_data(tablet_v2_requests[:]), len(tablet_v2_events), raw_data(tablet_v2_events[:])}
@(private)
tablet_tool_prox_types := [?]^Interface{nil, &zwp_tablet_v2_interface, &wl_surface_interface}
@(private)
tablet_tool_cursor_types := [?]^Interface{nil, &wl_surface_interface, nil, nil}
@(private)
tablet_tool_requests := [?]Message{
	{"set_cursor", "u?oii", raw_data(tablet_tool_cursor_types[:])},
	{"destroy", "", nil},
}
@(private)
tablet_tool_events := [?]Message{
	{"type", "u", nil},
	{"hardware_serial", "uu", nil},
	{"hardware_id_wacom", "uu", nil},
	{"capability", "u", nil},
	{"done", "", nil},
	{"removed", "", nil},
	{"proximity_in", "uoo", raw_data(tablet_tool_prox_types[:])},
	{"proximity_out", "", nil},
	{"down", "u", nil},
	{"up", "", nil},
	{"motion", "ff", nil},
	{"pressure", "u", nil},
	{"distance", "u", nil},
	{"tilt", "ff", nil},
	{"rotation", "f", nil},
	{"slider", "i", nil},
	{"wheel", "fi", nil},
	{"button", "uuu", nil},
	{"frame", "u", nil},
}
@(private)
zwp_tablet_tool_v2_interface := Interface{"zwp_tablet_tool_v2", 1, len(tablet_tool_requests), raw_data(tablet_tool_requests[:]), len(tablet_tool_events), raw_data(tablet_tool_events[:])}
@(private)
tablet_pad_requests := [?]Message{{"destroy", "", nil}}
@(private)
zwp_tablet_pad_v2_interface := Interface{"zwp_tablet_pad_v2", 1, len(tablet_pad_requests), raw_data(tablet_pad_requests[:]), 0, nil}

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
	case .None:                       return 0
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
	case 0xffbe: return .F1
	case 0xffbf: return .F2
	case 0xffc0: return .F3
	case 0xffc1: return .F4
	case 0xffc2: return .F5
	case 0xffc3: return .F6
	case 0xffc4: return .F7
	case 0xffc5: return .F8
	case 0xffc6: return .F9
	case 0xffc7: return .F10
	case 0xffc8: return .F11
	case 0xffc9: return .F12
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
	source_actions, action: u32,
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
WL_DMABUF_Slot :: struct {
	id:     DMABUF_Buffer,
	handle: Proxy,
	width:  i32,
	height: i32,
	busy:   bool,
}

@(private)
WL_Window :: struct {
	handle:      Window_Handle,
	backend:     ^Wayland_Backend,
	role:        Window_Role,
	transparent: bool,
	drop_enabled: bool,
	modal_parent: Window_Handle,
	resizable:   bool,
	hit_test:    Window_Hit_Test,
	hit_user:    rawptr,
	surface:     Proxy,
	xdg_surface: Proxy,
	toplevel:    Proxy,
	popup:       Proxy,
	decoration:           Proxy,
	dialog:               Proxy,
	fractional_scale:     Proxy,
	viewport:             Proxy,
	exported:             Proxy,
	exported_handle:      string,
	dmabuf_slots:         [dynamic]^WL_DMABUF_Slot,
	next_dmabuf_id:       u64,
	syncobj_surface:      Proxy,
	syncobj_timelines:    [dynamic]WL_Syncobj_Timeline,
	next_timeline_id:     u64,
	width:                i32,
	height:               i32,
	pending_w:            i32,
	pending_h:            i32,
	pending_bounds_w:     i32,
	pending_bounds_h:     i32,
	suspended:            bool,
	activated:            bool,
	maximized:            bool,
	fullscreen:           bool,
	scale:                i32,
	fractional_scale_120: u32,
	configured:  bool,
	visible:     bool,
	configure_serial: u32,
	ack_pending: bool,
	focused:     bool,
	slots:        [BUFFER_COUNT]Buffer,
	slot_valid:   [BUFFER_COUNT]bool,
	slot_dirty:   [BUFFER_COUNT]SHM_Damage_Region,
	commit_count: u64,
	pending_slot: int,
	front_slot:   int,
	shm_w:        i32,
	shm_h:        i32,
}

@(private)
WL_Pointer_Frame :: struct {
	has_motion:      bool,
	x, y:            f32,
	time_ms:         u32,
	has_axis:        bool,
	axis_x, axis_y:  f32,
	v120_x, v120_y:  i32,
	axis_stop:       bool,
	axis_source:     u32,
	has_axis_source: bool,
	rel_dir_x:       u32,
	rel_dir_y:       u32,
	motion_time_ms:  u32,
}

@(private)
WL_Click :: struct {
	window: Window_Handle,
	button: Mouse_Button,
	x, y: f32,
	time_ms: u32,
}

@(private)
WB_DOUBLE_CLICK_INTERVAL_MS :: 400

@(private)
WB_DOUBLE_CLICK_DISTANCE :: 5

@(private)
WL_Touch_Point :: struct {
	active:         bool,
	id:             i32,
	window:         Window_Handle,
	x, y:           f32,
	serial:         u32,
	motion_dirty:   bool,
	motion_time_ms: u32,
}

@(private)
WL_Drop_Transfer :: struct {
	fd: posix.FD,
	offer: ^WL_Offer,
	window: Window_Handle,
	x, y: f32,
	mime: string,
	bytes: [dynamic]u8,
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
	fractional_scale_manager: Proxy,
	viewporter: Proxy,
	xdg_exporter: Proxy,
	xdg_activation: Proxy,
	linux_dmabuf: Proxy,
	syncobj_manager: Proxy,
	dmabuf_modifiers: map[u32][dynamic]u64,
	text_input_manager: Proxy,
	data_device_manager: Proxy,
	primary_selection_manager: Proxy,
	rel_ptr_manager: Proxy,
	ptr_constraints: Proxy,
	tablet_manager: Proxy,
	xdg_output_manager: Proxy,
	xdg_output_manager_version: u32,
	screens: [dynamic]^WL_Screen,

	seat:           Proxy,
	pointer:        Proxy,
	keyboard:       Proxy,
	touch:          Proxy,
	cursor_shape:   Proxy,
	text_input:     Proxy,
	data_device:    Proxy,
	primary_device: Proxy,
	rel_pointer:    Proxy,
	locked_pointer: Proxy,
	pointer_locked: bool,
	locked_window:  Window_Handle,
	tablet_seat:    Proxy,
	tablet_tools:   [dynamic]Proxy,
	pen_window:     Window_Handle,
	pen_x, pen_y:   f32,
	pen_pressure:   f32,
	pen_tilt_x:     f32,
	pen_tilt_y:     f32,
	pen_down:       bool,
	pen_dirty:      bool,
	pen_down_edge:  bool,
	pen_up_edge:    bool,
	pen_prox_out:   bool,

	touch_points: [16]WL_Touch_Point,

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
	pointer_primary_grab: bool,
	pointer_grab_serial:  u32,
	pointer_buttons:      int,
	previous_click:       WL_Click,
	pointer_frame:        WL_Pointer_Frame,
	last_cursor:          Cursor_Kind,
	has_last_cursor:      bool,
	cursor_surface:       Proxy,
	cursor_buf:           Buffer,
	last_custom_pixels:   rawptr,

	// Keyboard + XKB state
	keyboard_focus: Window_Handle,
	xkb_ctx:        rawptr,
	xkb_keymap:     rawptr,
	xkb_state:      rawptr,
	modifiers:      Modifiers,
	repeat_rate:    i32,
	repeat_delay:   i32,
	repeat_deadline: time.Tick,
	repeat_event:   Event_Key,
	repeat_time_ns: u64,

	// Clipboard / Primary / DND offers & sources
	offers:             [dynamic]^WL_Offer,
	clipboard_offer:    ^WL_Offer,
	primary_offer:      ^WL_Offer,
	dnd_offer:          ^WL_Offer,
	dnd_window:         Window_Handle,
	dnd_serial:         u32,
	dnd_mime:           string,
	dnd_transfer:       WL_Drop_Transfer,
	dnd_cancel_window:  Window_Handle,
	outbound_drag_window: Window_Handle,
	cancel_outbound_drag: proc(data: rawptr) -> bool,
	cancel_outbound_drag_data: rawptr,
	dnd_x, dnd_y:       f32,
	clipboard_source:   ^WL_Source,
	primary_source:     ^WL_Source,

	// IME (zwp_text_input_v3) double-buffered state
	ime_focus:            Window_Handle,
	ime_enabled:          bool,
	ime_owner:            u64,
	ime_serial, ime_enable_serial: u32,
	ime_awaiting_state:   bool,
	ime_surrounding:      [4001]u8,
	ime_surrounding_len:  int,
	ime_has_surrounding:  bool,
	ime_cursor, ime_anchor: i32,
	ime_rect:             [4]i32,
	ime_hint, ime_purpose: u32,
	ime_preedit_active:   bool,
	ime_pending_preedit:  string,
	ime_pending_c_begin:  i32,
	ime_pending_c_end:    i32,
	ime_pending_commit:   string,
	ime_pending_del_bef:  u32,
	ime_pending_del_aft:  u32,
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
	wb.dmabuf_modifiers = make(map[u32][dynamic]u64, allocator)
	wb.wake_pipe = {-1, -1}
	wb.xkb_ctx = xkb_context_new(0)

	if posix.pipe(&wb.wake_pipe) != .OK ||
	   posix.fcntl(wb.wake_pipe[0], .SETFL, posix.O_NONBLOCK) < 0 ||
	   posix.fcntl(wb.wake_pipe[1], .SETFL, posix.O_NONBLOCK) < 0 {
		wayland_backend_destroy(wb)
		return nil, false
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
		set_window_state    = wb_set_window_state,
		set_window_hit_test = wb_set_window_hit_test,
		set_pointer_lock    = wb_set_pointer_lock,
		start_system_move   = wb_start_system_move,
		start_system_resize = wb_start_system_resize,
		apply_output        = wb_apply_output,
		clipboard_get_text  = wb_clipboard_get_text,
		clipboard_set_text  = wb_clipboard_set_text,
		clipboard_has_text  = wb_clipboard_has_text,
		clipboard_get       = wb_clipboard_get,
		clipboard_set       = wb_clipboard_set,
		create_presenter        = wb_create_presenter,
		create_dmabuf_presenter = wb_create_dmabuf_presenter,
		shutdown                = wb_shutdown_proc,
	}
}

wayland_backend_native_handles :: proc(data: rawptr, handle: Window_Handle) -> (display: rawptr, surface: rawptr) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return nil, nil}
	w := wb_find_window(wb, handle)
	return rawptr(wb.display), w != nil ? rawptr(w.surface) : nil
}

wayland_backend_exported_handle :: proc(data: rawptr, handle: Window_Handle) -> string {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return ""}
	w := wb_find_window(wb, handle)
	return w != nil ? w.exported_handle : ""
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
	for s in wb.screens {
		wl_screen_destroy(s)
	}
	delete(wb.screens)
	wb_end_drop_transfer(wb, false)

	for offer in wb.offers {
		wb_free_offer(offer)
	}
	delete(wb.offers)
	wb_free_source(wb.clipboard_source)
	wb_free_source(wb.primary_source)
	wb_ime_clear_pending(wb)

	if wb.xkb_state != nil {xkb_state_unref(wb.xkb_state)}
	if wb.xkb_keymap != nil {xkb_keymap_unref(wb.xkb_keymap)}
	if wb.xkb_ctx != nil {xkb_context_unref(wb.xkb_ctx)}

	release_storage(&wb.cursor_buf)
	destroy_proxy(wb.locked_pointer, Locked_Ptr_Request.Destroy)
	destroy_proxy(wb.rel_pointer, Rel_Ptr_Request.Destroy)
	for tt in wb.tablet_tools {destroy_proxy(tt, Tablet_Tool_Request.Destroy)}
	delete(wb.tablet_tools)
	destroy_proxy(wb.tablet_seat, Tablet_Seat_Request.Destroy)
	destroy_proxy(wb.tablet_manager, Tablet_Mgr_Request.Destroy)
	destroy_proxy(wb.ptr_constraints, Ptr_Constraints_Request.Destroy)
	destroy_proxy(wb.rel_ptr_manager, Rel_Ptr_Mgr_Request.Destroy)
	destroy_proxy(wb.cursor_surface, Surface_Request.Destroy)
	destroy_proxy(wb.cursor_shape, Cursor_Shape_Device_Request.Destroy)
	destroy_proxy(wb.text_input, Text_Input_V3_Request.Destroy)
	destroy_proxy(wb.primary_device, Primary_Selection_Device_Request.Destroy)
	if wb.data_device != nil {wl_proxy_destroy(wb.data_device)}
	if wb.pointer != nil {
		if wl_proxy_get_version(wb.pointer) >= 3 {
			destroy_proxy(wb.pointer, Pointer_Request.Release)
		} else {
			wl_proxy_destroy(wb.pointer)
		}
	}
	if wb.keyboard != nil {
		if wl_proxy_get_version(wb.keyboard) >= 3 {
			destroy_proxy(wb.keyboard, Keyboard_Request.Release)
		} else {
			wl_proxy_destroy(wb.keyboard)
		}
	}
	if wb.touch != nil {
		if wl_proxy_get_version(wb.touch) >= 3 {
			destroy_proxy(wb.touch, Touch_Request.Release)
		} else {
			wl_proxy_destroy(wb.touch)
		}
	}
	if wb.seat != nil {
		if wl_proxy_get_version(wb.seat) >= 5 {
			destroy_proxy(wb.seat, Seat_Request.Release)
		} else {
			wl_proxy_destroy(wb.seat)
		}
	}

	destroy_proxy(wb.xdg_output_manager, Xdg_Output_Manager_Request.Destroy)

	destroy_proxy(wb.fractional_scale_manager, Fractional_Scale_Manager_Request.Destroy)
	destroy_proxy(wb.viewporter, Viewporter_Request.Destroy)
	destroy_proxy(wb.xdg_exporter, Xdg_Exporter_Request.Destroy)
	destroy_proxy(wb.xdg_activation, Xdg_Activation_Request.Destroy)
	destroy_proxy(wb.linux_dmabuf, Linux_Dmabuf_Request.Destroy)
	destroy_proxy(wb.syncobj_manager, Syncobj_Manager_Request.Destroy)
	for _, &mods in wb.dmabuf_modifiers {delete(mods)}
	delete(wb.dmabuf_modifiers)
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
		wb.compositor = bind(registry, name, &wl_compositor_interface, min(version, u32(wl_surface_interface.version), 6))
	case "wl_shm":
		wb.shm = bind(registry, name, &wl_shm_interface, 1)
	case "xdg_wm_base":
		wb.shell = bind(registry, name, &shell_interface, min(version, 6))
		_ = wl_proxy_add_listener(wb.shell, &wb_shell_listener, wb)
	case "zxdg_decoration_manager_v1":
		wb.decoration_manager = bind(registry, name, &decoration_manager_interface, 1)
	case "xdg_wm_dialog_v1":
		wb.wm_dialog = bind(registry, name, &xdg_wm_dialog_v1_interface, 1)
	case "wp_cursor_shape_manager_v1":
		wb.cursor_shape_manager = bind(registry, name, &wp_cursor_shape_manager_v1_interface, 1)
	case "wp_fractional_scale_manager_v1":
		wb.fractional_scale_manager = bind(registry, name, &wp_fractional_scale_manager_v1_interface, 1)
	case "wp_viewporter":
		wb.viewporter = bind(registry, name, &wp_viewporter_interface, 1)
	case "zxdg_exporter_v2":
		wb.xdg_exporter = bind(registry, name, &zxdg_exporter_v2_interface, 1)
	case "xdg_activation_v1":
		wb.xdg_activation = bind(registry, name, &xdg_activation_v1_interface, 1)
	case "zwp_linux_dmabuf_v1":
		if version >= 2 {
			wb.linux_dmabuf = bind(registry, name, &zwp_linux_dmabuf_v1_interface, min(version, 3))
			if wb.linux_dmabuf != nil {_ = wl_proxy_add_listener(wb.linux_dmabuf, &wb_dmabuf_listener, wb)}
		}
	case "wp_linux_drm_syncobj_manager_v1":
		wb.syncobj_manager = bind(registry, name, &wp_linux_drm_syncobj_manager_v1_interface, 1)
	case "zwp_text_input_manager_v3":
		wb.text_input_manager = bind(registry, name, &zwp_text_input_manager_v3_interface, 1)
	case "wl_data_device_manager":
		wb.data_device_manager = bind(registry, name, &wl_data_device_manager_interface, min(version, 3))
	case "zwp_primary_selection_device_manager_v1":
		wb.primary_selection_manager = bind(registry, name, &zwp_primary_selection_device_manager_v1_interface, 1)
	case "zwp_relative_pointer_manager_v1":
		wb.rel_ptr_manager = bind(registry, name, &zwp_relative_pointer_manager_v1_interface, 1)
	case "zwp_pointer_constraints_v1":
		wb.ptr_constraints = bind(registry, name, &zwp_pointer_constraints_v1_interface, 1)
	case "zwp_tablet_manager_v2":
		wb.tablet_manager = bind(registry, name, &zwp_tablet_manager_v2_interface, 1)
	case "wl_output":
		_ = wl_screen_create(wb, name, version)
	case "zxdg_output_manager_v1":
		if wb.xdg_output_manager == nil {
			wb.xdg_output_manager_version = min(version, 3)
			wb.xdg_output_manager = bind(registry, name, &zxdg_output_manager_v1_interface, wb.xdg_output_manager_version)
			if wb.xdg_output_manager != nil {
				for s in wb.screens {
					wl_screen_init_xdg_output(s, wb.xdg_output_manager)
				}
			}
		}
	case "wl_seat":
		if wb.seat == nil {
			wb.seat = bind(registry, name, &wl_seat_interface, min(version, 10))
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
		if wb.tablet_seat == nil && wb.tablet_manager != nil {
			wb.tablet_seat = create_proxy(wb.tablet_manager, Tablet_Mgr_Request.Get_Tablet_Seat, &zwp_tablet_seat_v2_interface, {}, {o = wb.seat})
			if wb.tablet_seat != nil {_ = wl_proxy_add_listener(wb.tablet_seat, &wb_tablet_seat_listener, wb)}
		}
	}
}

@(private)
wb_registry_remove :: proc "c" (data: rawptr, _: Proxy, name: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	for s, i in wb.screens {
		if s.output_id == name {
			ordered_remove(&wb.screens, i)
			wl_screen_destroy(s)
			return
		}
	}
}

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
	has_touch := (caps & 4) != 0

	if has_pointer && wb.pointer == nil {
		wb.pointer = create_proxy(seat, Seat_Request.Get_Pointer, &wl_pointer_interface, {})
		if wb.pointer != nil {
			_ = wl_proxy_add_listener(wb.pointer, &wb_pointer_listener, wb)
			if wb.cursor_shape == nil && wb.cursor_shape_manager != nil {
				wb.cursor_shape = create_proxy(wb.cursor_shape_manager, Cursor_Shape_Manager_Request.Get_Pointer, &wp_cursor_shape_device_v1_interface, {}, {o = wb.pointer})
			}
		}
	} else if !has_pointer && wb.pointer != nil {
		release_storage(&wb.cursor_buf)
		destroy_proxy(wb.cursor_surface, Surface_Request.Destroy)
		wb.cursor_surface = nil
		wb.last_custom_pixels = nil
		destroy_proxy(wb.cursor_shape, Cursor_Shape_Device_Request.Destroy)
		wb.cursor_shape = nil
		if wl_proxy_get_version(wb.pointer) >= 3 {
			destroy_proxy(wb.pointer, Pointer_Request.Release)
		} else {
			wl_proxy_destroy(wb.pointer)
		}
		wb.pointer = nil
		wb.pointer_focus = INVALID_WINDOW
		wb.pointer_left_down = false
		wb.pointer_primary_grab = false
		wb.pointer_buttons = 0
		wb.previous_click = {}
	}

	if has_keyboard && wb.keyboard == nil {
		wb.keyboard = create_proxy(seat, Seat_Request.Get_Keyboard, &wl_keyboard_interface, {})
		if wb.keyboard != nil {_ = wl_proxy_add_listener(wb.keyboard, &wb_keyboard_listener, wb)}
	} else if !has_keyboard && wb.keyboard != nil {
		if wl_proxy_get_version(wb.keyboard) >= 3 {
			destroy_proxy(wb.keyboard, Keyboard_Request.Release)
		} else {
			wl_proxy_destroy(wb.keyboard)
		}
		wb.keyboard = nil
		wb.repeat_deadline = {}
		if w := wb_find_window(wb, wb.keyboard_focus); w != nil {
			w.focused = false
			wb_emit(wb, Event{window = w.handle, payload = Event_Window_Focus{focused = false}})
		}
		wb.keyboard_focus = INVALID_WINDOW
	}

	if has_touch && wb.touch == nil {
		wb.touch = create_proxy(seat, Seat_Request.Get_Touch, &wl_touch_interface, {})
		if wb.touch != nil {_ = wl_proxy_add_listener(wb.touch, &wb_touch_listener, wb)}
	} else if !has_touch && wb.touch != nil {
		if wl_proxy_get_version(wb.touch) >= 3 {
			destroy_proxy(wb.touch, Touch_Request.Release)
		} else {
			wl_proxy_destroy(wb.touch)
		}
		wb.touch = nil
		wb.touch_points = {}
	}
}

// -----------------------------------------------------------------------------
// Touch Listener (wl_touch)
// -----------------------------------------------------------------------------

@(private)
wb_touch_down :: proc "c" (data: rawptr, _: Proxy, serial, time_ms: u32, surface: Proxy, id, sx, sy: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	if w == nil {return}
	wb.last_input_serial = serial
	x, y := wl_fixed_to_f32(sx), wl_fixed_to_f32(sy)
	if wb_begin_window_gesture(w, {x, y}, serial) {return}
	slot := -1
	for i in 0 ..< len(wb.touch_points) {
		if wb.touch_points[i].active && wb.touch_points[i].id == id {slot = i; break}
		if !wb.touch_points[i].active && slot < 0 {slot = i}
	}
	if slot >= 0 {
		wb.touch_points[slot] = {active = true, id = id, window = w.handle, x = x, y = y, serial = serial}
	}
	wb_emit(wb, Event{
		window       = w.handle,
		timestamp_ns = u64(time.tick_now()._nsec),
		payload      = Event_Touch{id = u64(id), phase = .Down, x = x, y = y},
	})
}

@(private)
wb_flush_touch_motions :: proc(wb: ^Wayland_Backend) {
	for &tp in wb.touch_points {
		if !tp.active || !tp.motion_dirty {continue}
		tp.motion_dirty = false
		wb_emit(wb, Event{
			window       = tp.window,
			timestamp_ns = tp.motion_time_ms != 0 ? u64(tp.motion_time_ms) * 1_000_000 : u64(time.tick_now()._nsec),
			payload      = Event_Touch{id = u64(tp.id), phase = .Move, x = tp.x, y = tp.y},
		})
	}
}

@(private)
wb_touch_up :: proc "c" (data: rawptr, _: Proxy, serial, time_ms: u32, id: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb.last_input_serial = serial
	wb_flush_touch_motions(wb)
	for &tp in wb.touch_points {
		if !tp.active || tp.id != id {continue}
		win, x, y := tp.window, tp.x, tp.y
		tp = {}
		wb_emit(wb, Event{
			window       = win,
			timestamp_ns = time_ms != 0 ? u64(time_ms) * 1_000_000 : u64(time.tick_now()._nsec),
			payload      = Event_Touch{id = u64(id), phase = .Up, x = x, y = y},
		})
		return
	}
}

@(private)
wb_touch_motion :: proc "c" (data: rawptr, _: Proxy, time_ms: u32, id, sx, sy: i32) {
	wb := cast(^Wayland_Backend)data
	x, y := wl_fixed_to_f32(sx), wl_fixed_to_f32(sy)
	for &tp in wb.touch_points {
		if !tp.active || tp.id != id {continue}
		tp.x, tp.y = x, y
		tp.motion_dirty = true
		tp.motion_time_ms = time_ms
		return
	}
}

@(private)
wb_touch_frame :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb_flush_touch_motions(wb)
}

@(private)
wb_touch_cancel :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb_flush_touch_motions(wb)
	for &tp in wb.touch_points {
		if !tp.active {continue}
		win, id, x, y := tp.window, tp.id, tp.x, tp.y
		tp = {}
		wb_emit(wb, Event{
			window  = win,
			payload = Event_Touch{id = u64(id), phase = .Cancel, x = x, y = y},
		})
	}
}

@(private)
wb_touch_shape :: proc "c" (_: rawptr, _: Proxy, _: i32, _: i32, _: i32) {}

@(private)
wb_touch_orientation :: proc "c" (_: rawptr, _: Proxy, _: i32, _: i32) {}

@(private)
wb_touch_listener := struct {
	down:        proc "c" (rawptr, Proxy, u32, u32, Proxy, i32, i32, i32),
	up:          proc "c" (rawptr, Proxy, u32, u32, i32),
	motion:      proc "c" (rawptr, Proxy, u32, i32, i32, i32),
	frame:       proc "c" (rawptr, Proxy),
	cancel:      proc "c" (rawptr, Proxy),
	shape:       proc "c" (rawptr, Proxy, i32, i32, i32),
	orientation: proc "c" (rawptr, Proxy, i32, i32),
}{wb_touch_down, wb_touch_up, wb_touch_motion, wb_touch_frame, wb_touch_cancel, wb_touch_shape, wb_touch_orientation}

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
		// Mirror QWaylandInputDevice::Pointer::pointer_enter -> updateCursor() immediately using enter_serial.
		if wb.cursor_shape != nil {
			send(wb.cursor_shape, Cursor_Shape_Device_Request.Set_Shape, {u = serial}, {u = cursor_kind_to_wp_shape(.Default)})
			wb.last_cursor = .Default
			wb.has_last_cursor = true
		}
		wb_emit(wb, Event{window = w.handle, payload = Event_Pointer_Enter{x = wb.pointer_x, y = wb.pointer_y, kind = .Mouse}})
	}
}

@(private)
wb_pointer_leave :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb_pointer_frame(wb, nil)
	wb.pointer_enter_serial = 0
	if w != nil && wb.pointer_focus == w.handle {
		wb.pointer_focus = INVALID_WINDOW
		wb.pointer_left_down = false
		wb.pointer_primary_grab = false
		wb.pointer_buttons = 0
		wb.previous_click = {}
		wb_emit(wb, Event{window = w.handle, payload = Event_Pointer_Leave{kind = .Mouse}})
	}
}

@(private)
wb_pointer_motion :: proc "c" (data: rawptr, _: Proxy, time_ms: u32, sx, sy: i32) {
	wb := cast(^Wayland_Backend)data
	wb.pointer_frame.has_motion = true
	wb.pointer_frame.x = wl_fixed_to_f32(sx)
	wb.pointer_frame.y = wl_fixed_to_f32(sy)
	wb.pointer_frame.motion_time_ms = time_ms
	previous := &wb.previous_click
	if abs(previous.x - wb.pointer_frame.x) > WB_DOUBLE_CLICK_DISTANCE ||
	   abs(previous.y - wb.pointer_frame.y) > WB_DOUBLE_CLICK_DISTANCE {
		previous.window = INVALID_WINDOW
	}
}

@(private)
wb_pointer_button :: proc "c" (data: rawptr, _: Proxy, serial, time_ms, button, state: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb.last_input_serial = serial
	if wb.pointer_focus == INVALID_WINDOW {return}
	btn, ok := linux_btn_to_mouse_button(button)
	primary := ok && btn == .Left
	pressed := state != 0
	if pressed {
		if wb.pointer_buttons == 0 {
			wb.pointer_primary_grab = primary
			wb.pointer_grab_serial = serial
		}
		wb.pointer_buttons += 1
	} else {
		wb.pointer_buttons = max(wb.pointer_buttons - 1, 0)
		if primary {wb.pointer_primary_grab = false}
	}
	if !ok {return}
	wb_flush_pointer_motion(wb)
	if primary && pressed && wb.pointer_buttons == 1 && wb.modifiers == {} {
		if w := wb_find_window(wb, wb.pointer_focus); wb_begin_window_gesture(w, {wb.pointer_x, wb.pointer_y}, serial) {
			wb.pointer_primary_grab = false
			wb.previous_click = {}
			return
		}
	}
	clicks := u8(1)
	if pressed {clicks = wb_pointer_click(wb, btn, time_ms)}
	if btn == .Left {wb.pointer_left_down = pressed}
	wb_emit(wb, Event{
		window       = wb.pointer_focus,
		timestamp_ns = u64(time_ms) * 1_000_000,
		payload      = Event_Pointer_Button{
			x = wb.pointer_x, y = wb.pointer_y,
			button = btn, mods = wb.modifiers, pressed = pressed, clicks = clicks, kind = .Mouse,
		},
	})
}

@(private)
wb_pointer_click :: proc(wb: ^Wayland_Backend, button: Mouse_Button, time_ms: u32) -> u8 {
	previous := wb.previous_click
	elapsed := time_ms - previous.time_ms // wl_pointer timestamps wrap at 32 bits.
	if previous.window == wb.pointer_focus && previous.button == button &&
	   0 < elapsed && elapsed < WB_DOUBLE_CLICK_INTERVAL_MS &&
	   abs(previous.x - wb.pointer_x) <= WB_DOUBLE_CLICK_DISTANCE &&
	   abs(previous.y - wb.pointer_y) <= WB_DOUBLE_CLICK_DISTANCE {
		wb.previous_click = {}
		return 2
	}
	wb.previous_click = {wb.pointer_focus, button, wb.pointer_x, wb.pointer_y, time_ms}
	return 1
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
	wb_flush_pointer_motion(wb)
	pf := wb.pointer_frame
	wb.pointer_frame = {}
	if wb.pointer_focus == INVALID_WINDOW {return}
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
wb_flush_pointer_motion :: proc(wb: ^Wayland_Backend) {
	pf := &wb.pointer_frame
	if !pf.has_motion {return}
	pf.has_motion = false
	wb.pointer_x, wb.pointer_y = pf.x, pf.y
	if wb.pointer_focus == INVALID_WINDOW {return}
	wb_emit(wb, Event{
		window       = wb.pointer_focus,
		timestamp_ns = u64(pf.motion_time_ms) * 1_000_000,
		payload      = Event_Pointer_Move{x = pf.x, y = pf.y, kind = .Mouse, left_down = wb.pointer_left_down},
	})
}

@(private)
wb_pointer_axis_source :: proc "c" (data: rawptr, _: Proxy, source: u32) {
	wb := cast(^Wayland_Backend)data
	wb.pointer_frame.axis_source = source
	wb.pointer_frame.has_axis_source = true
}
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
wb_pointer_axis_rel_dir :: proc "c" (data: rawptr, _: Proxy, axis: u32, direction: u32) {
	wb := cast(^Wayland_Backend)data
	if axis == 0 {wb.pointer_frame.rel_dir_y = direction} else {wb.pointer_frame.rel_dir_x = direction}
}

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
	wb.repeat_deadline = {}
	wb.xkb_keymap = km
	wb.xkb_state = st
}

@(private)
wb_keyboard_enter :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy, _: rawptr) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	wb.repeat_deadline = {}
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
		if wb.keyboard_focus == w.handle {
			wb.keyboard_focus = INVALID_WINDOW
			wb.repeat_deadline = {}
		}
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
	repeatable := xkb_keymap_key_repeats(wb.xkb_keymap, xkb_code) != 0
	if is_repeat && (wb.repeat_rate > 0 || !repeatable) {return}

	ev_key := Event_Key{
		key      = k,
		scancode = Scancode(key_code),
		mods     = wb.modifiers,
		pressed  = pressed,
		repeat   = is_repeat,
	}
	if pressed {
		n := xkb_state_key_get_utf8(wb.xkb_state, xkb_code, &ev_key.text[0], len(ev_key.text))
		if n > 0 && n < len(ev_key.text) {ev_key.text_len = u8(n)}
	}
	event_time_ns := u64(time_ms) * 1_000_000
	wb_emit_key(wb, &ev_key, event_time_ns)
	if state == 1 && repeatable && wb.repeat_rate > 0 {
		wb.repeat_event = ev_key
		wb.repeat_event.repeat = true
		delay := time.Duration(wb.repeat_delay) * time.Millisecond
		wb.repeat_deadline = time.tick_add(time.tick_now(), delay)
		wb.repeat_time_ns = event_time_ns + u64(delay)
	} else if !pressed && wb.repeat_event.scancode == ev_key.scancode {
		wb.repeat_deadline = {}
	}
}

@(private)
wb_emit_key :: proc(wb: ^Wayland_Backend, key: ^Event_Key, timestamp_ns: u64) {
	if key.key == .Escape && key.pressed && !key.repeat && wb.outbound_drag_window == wb.keyboard_focus &&
	   wb.cancel_outbound_drag != nil && wb.cancel_outbound_drag(wb.cancel_outbound_drag_data) {return}
	if key.key != .None || key.scancode != 0 {
		wb_emit(wb, Event{window = wb.keyboard_focus, timestamp_ns = timestamp_ns, payload = key^})
	}
	if key.pressed && key.text_len > 0 && key.mods & {.Ctrl, .Alt, .Super} == {} &&
	   key.text[0] >= 0x20 && key.text[0] != 0x7f {
		wb_emit(wb, Event{
			window       = wb.keyboard_focus,
			timestamp_ns = timestamp_ns,
			payload      = Event_Text_Commit{text = string(key.text[:key.text_len])},
		})
	}
}

@(private)
wb_dispatch_key_repeat :: proc(wb: ^Wayland_Backend) -> bool {
	if wb.repeat_deadline == {} {return false}
	now := time.tick_now()
	late := time.tick_diff(wb.repeat_deadline, now)
	if late < 0 {return false}
	// Deliver one repeat when the loop was delayed, as Qt's repeating timer does.
	wb.repeat_event.mods = wb.modifiers
	wb_emit_key(wb, &wb.repeat_event, wb.repeat_time_ns + u64(late))
	interval := time.Second / time.Duration(wb.repeat_rate)
	wb.repeat_deadline = time.tick_add(now, interval)
	wb.repeat_time_ns += u64(late + interval)
	return true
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
	if xkb_state_mod_name_is_active(wb.xkb_state, "Lock", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Caps_Lock}}
	if xkb_state_mod_name_is_active(wb.xkb_state, "Mod2", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Num_Lock}}
	if xkb_state_mod_name_is_active(wb.xkb_state, "Mod5", XKB_STATE_MODS_EFFECTIVE) > 0 {mods += {.Alt_Graph}}
	wb.modifiers = mods
}

@(private)
wb_keyboard_repeat_info :: proc "c" (data: rawptr, _: Proxy, rate, delay: i32) {
	wb := cast(^Wayland_Backend)data
	wb.repeat_rate = max(rate, 0)
	wb.repeat_delay = max(delay, 0)
	if rate <= 0 {wb.repeat_deadline = {}}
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
wb_offer_source_actions :: proc "c" (data: rawptr, _: Proxy, actions: u32) {
	(cast(^WL_Offer)data).source_actions = actions
}
@(private)
wb_offer_action :: proc "c" (data: rawptr, _: Proxy, action: u32) {
	(cast(^WL_Offer)data).action = action
}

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
WB_DND_COPY :: u32(1)

@(private)
wb_drop_mime :: proc(mimes: []string) -> cstring {
	for supported in ([?]cstring{"text/uri-list", "text/plain;charset=utf-8", "text/plain"}) {
		for mime in mimes {
			if mime == string(supported) {return supported}
		}
	}
	return nil
}

wayland_set_external_drop_enabled :: proc(data: rawptr, handle: Window_Handle, enabled: bool) -> bool {
	wb := cast(^Wayland_Backend)data
	w := wb_find_window(wb, handle)
	if w == nil || wb.data_device == nil {return false}
	w.drop_enabled = enabled
	if enabled {return true}
	if wb.dnd_window == handle {
		send(wb.dnd_offer.proxy, Data_Offer_Request.Accept, {u = wb.dnd_serial}, {s = nil})
		wb.dnd_window = INVALID_WINDOW
		wb.dnd_mime = ""
		wb.dnd_cancel_window = handle
	}
	if wb.dnd_transfer.window == handle {
		wb.dnd_transfer.window = INVALID_WINDOW
		wb_end_drop_transfer(wb, false)
		wb.dnd_cancel_window = handle
	}
	return true
}

wayland_drag_serial :: proc(data: rawptr, handle: Window_Handle) -> (u32, bool) {
	wb := cast(^Wayland_Backend)data
	if wb == nil || handle == INVALID_WINDOW || wb.outbound_drag_window != INVALID_WINDOW {return 0, false}
	if wb.pointer_focus == handle && wb.pointer_left_down && wb.pointer_primary_grab {
		return wb.pointer_grab_serial, true
	}
	count := 0
	serial: u32
	for point in wb.touch_points {
		if !point.active {continue}
		if point.window != handle {return 0, false}
		count += 1
		serial = point.serial
	}
	return serial, count == 1
}

wayland_create_drag_source :: proc(data, listener, listener_data: rawptr) -> rawptr {
	wb := cast(^Wayland_Backend)data
	// Source versions before 3 have no successful completion notification.
	if wb == nil || wb.data_device == nil || wl_proxy_get_version(wb.data_device) < 3 {return nil}
	source := create_proxy(wb.data_device_manager, Data_Device_Manager_Request.Create_Data_Source, &wl_data_source_interface, {})
	if source == nil {return nil}
	if wl_proxy_add_listener(source, listener, listener_data) != 0 {
		destroy_proxy(source, Data_Source_Request.Destroy)
		return nil
	}
	return rawptr(source)
}

wayland_offer_drag_mime :: proc(source: rawptr, mime: cstring) {
	send(Proxy(source), Data_Source_Request.Offer, {s = mime})
}

Wayland_Drag_Icon :: struct {
	surface, viewport: Proxy,
	buffer: Buffer,
}

wayland_begin_drag :: proc(
	data: rawptr, handle: Window_Handle, source: rawptr, actions: u32,
	icon: ^Wayland_Drag_Icon, rgba: []u8, size, logical_size, hotspot: [2]i32,
	cancel: proc(data: rawptr) -> bool, cancel_data: rawptr,
) -> bool {
	wb := cast(^Wayland_Backend)data
	serial, grabbed := wayland_drag_serial(wb, handle)
	w := wb_find_window(wb, handle)
	if !grabbed || w == nil || wb.data_device == nil || source == nil {return false}

	if size.x > 0 && size.y > 0 && logical_size.x > 0 && logical_size.y > 0 && i64(size.x)*i64(size.y) <= i64(len(rgba)/4) &&
	   prepare_buffer(&icon.buffer, wb.shm, size.x, size.y, true) {
		icon.surface = create_proxy(wb.compositor, 0, &wl_surface_interface, {})
	}
	send(Proxy(source), Data_Source_Request.Set_Actions, {u = actions})
	send(wb.data_device, Data_Device_Request.Start_Drag, {o = Proxy(source)}, {o = w.surface}, {o = icon.surface}, {u = serial})
	wb.outbound_drag_window = handle
	wb.cancel_outbound_drag = cancel
	wb.cancel_outbound_drag_data = cancel_data
	wb.pointer_primary_grab = false
	wb.pointer_left_down = false
	wb.pointer_buttons = 0

	if icon.surface != nil {
		buf := &icon.buffer
		for y in 0..<int(buf.height) {
			for x in 0..<int(buf.width) {
				i := (y * int(buf.width) + x) * 4
				a := u32(rgba[i+3])
				r := (u32(rgba[i]) * a + 127) / 255
				g := (u32(rgba[i+1]) * a + 127) / 255
				b := (u32(rgba[i+2]) * a + 127) / 255
				buf.pixels[y*buf.stride + x] = a<<24 | r<<16 | g<<8 | b
			}
		}
		if wb.viewporter != nil && logical_size != size {
			icon.viewport = create_proxy(wb.viewporter, Viewporter_Request.Get_Viewport, &wp_viewport_interface, {}, {o = icon.surface})
		}
		if icon.viewport != nil {
			send(icon.viewport, Viewport_Request.Set_Destination, {i = logical_size.x}, {i = logical_size.y})
		} else if wl_proxy_get_version(icon.surface) >= 3 && size.x % logical_size.x == 0 && size.y % logical_size.y == 0 &&
		          size.x / logical_size.x == size.y / logical_size.y {
			send(icon.surface, Surface_Request.Set_Buffer_Scale, {i = size.x / logical_size.x})
		}
		if wl_proxy_get_version(icon.surface) >= 5 {
			send(icon.surface, Surface_Request.Attach, {o = buf.handle}, {i = 0}, {i = 0})
			send(icon.surface, Surface_Request.Offset, {i = -hotspot.x}, {i = -hotspot.y})
		} else {
			send(icon.surface, Surface_Request.Attach, {o = buf.handle}, {i = -hotspot.x}, {i = -hotspot.y})
		}
		send(icon.surface, Surface_Request.Damage, {i = 0}, {i = 0}, {i = max(size.x, logical_size.x)}, {i = max(size.y, logical_size.y)})
		send(icon.surface, Surface_Request.Commit)
	}
	_ = wl_display_flush(wb.display)
	return true
}

wayland_destroy_drag_source :: proc(data, source: rawptr, icon: ^Wayland_Drag_Icon, started: bool) {
	wb := cast(^Wayland_Backend)data
	if wb == nil || source == nil {return}
	destroy_proxy(Proxy(source), Data_Source_Request.Destroy)
	destroy_proxy(icon.viewport, Viewport_Request.Destroy)
	destroy_proxy(icon.surface, Surface_Request.Destroy)
	release_storage(&icon.buffer)
	icon^ = {}
	if started {
		wb.outbound_drag_window = INVALID_WINDOW
		wb.cancel_outbound_drag = nil
		wb.cancel_outbound_drag_data = nil
	}
	_ = wl_display_flush(wb.display)
}

@(private)
wb_drag_leave :: proc(wb: ^Wayland_Backend) {
	if wb.dnd_window != INVALID_WINDOW {
		wb_emit(wb, Event{window = wb.dnd_window, payload = Event_Drop_Leave{}})
	}
	wb_remove_offer(wb, wb.dnd_offer)
	wb.dnd_offer = nil
	wb.dnd_window = INVALID_WINDOW
	wb.dnd_mime = ""
}

@(private)
wb_data_device_enter :: proc "c" (data: rawptr, _: Proxy, serial: u32, surface: Proxy, sx, sy: i32, offer_proxy: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	wb_drag_leave(wb)
	offer := wb_find_offer(wb, offer_proxy)
	if offer == nil {return}
	wb.dnd_offer = offer
	wb.dnd_serial = serial

	w := wb_find_window_by_surface(wb, surface)
	modern := wl_proxy_get_version(offer.proxy) >= 3
	mime: cstring
	if wb_accepts_drop(wb, w) && wb.outbound_drag_window == INVALID_WINDOW && wb.dnd_transfer.offer == nil &&
	   (!modern || offer.source_actions & WB_DND_COPY != 0) {
		mime = wb_drop_mime(offer.mimes[:])
	}
	send(offer.proxy, Data_Offer_Request.Accept, {u = serial}, {s = mime})
	if modern && mime != nil {
		send(offer.proxy, Data_Offer_Request.Set_Actions, {u = WB_DND_COPY}, {u = WB_DND_COPY})
	}
	if mime == nil {return}

	wb.dnd_window = w.handle
	wb.dnd_mime = string(mime)
	wb.dnd_x, wb.dnd_y = wl_fixed_to_f32(sx), wl_fixed_to_f32(sy)
	wb_emit(wb, Event{window = w.handle, payload = Event_Drop_Begin{x = wb.dnd_x, y = wb.dnd_y}})
}

@(private)
wb_data_device_leave :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	wb_drag_leave(cast(^Wayland_Backend)data)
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
	offer := wb.dnd_offer
	if offer == nil || !wb_accepts_drop(wb, wb_find_window(wb, wb.dnd_window)) || wb.dnd_transfer.offer != nil ||
	   (wl_proxy_get_version(offer.proxy) >= 3 && offer.action != WB_DND_COPY) {
		wb_drag_leave(wb)
		return
	}
	mime := strings.clone_to_cstring(wb.dnd_mime, context.temp_allocator)
	fds: [2]linux.Fd
	if mime == nil || linux.pipe2(&fds, {.CLOEXEC}) != .NONE {
		wb_drag_leave(wb)
		return
	}
	defer _ = linux.close(fds[1])
	if posix.fcntl(posix.FD(fds[0]), .SETFL, posix.O_NONBLOCK) < 0 {
		_ = linux.close(fds[0])
		wb_drag_leave(wb)
		return
	}

	wb.dnd_transfer = {
		fd = posix.FD(fds[0]), offer = offer, window = wb.dnd_window,
		x = wb.dnd_x, y = wb.dnd_y, mime = wb.dnd_mime,
	}
	wb.dnd_transfer.bytes.allocator = wb.allocator
	// A compositor can send leave immediately after drop. The transfer owns the
	// offer until the writer closes its pipe and the destination can finish.
	wb.dnd_offer = nil
	wb.dnd_window = INVALID_WINDOW
	wb.dnd_mime = ""
	send(offer.proxy, Data_Offer_Request.Receive, {s = mime}, {fd = c.int(fds[1])})
}

@(private)
wb_accepts_drop :: proc(wb: ^Wayland_Backend, w: ^WL_Window) -> bool {
	if w == nil || !w.drop_enabled || !w.visible {return false}
	for child in wb.windows {
		if child.modal_parent == w.handle {return false}
	}
	return true
}

@(private)
wb_deliver_drop :: proc(wb: ^Wayland_Backend, transfer: WL_Drop_Transfer) -> bool {
	if wb.active_sink.push == nil || !wb_accepts_drop(wb, wb_find_window(wb, transfer.window)) {return false}
	text := string(transfer.bytes[:])
	x, y := transfer.x, transfer.y
	delivered := false
	switch transfer.mime {
	case "text/uri-list":
		for uri in strings.split_lines_iterator(&text) {
			encoded: string
			if strings.has_prefix(uri, "file:///") {
				encoded = uri[len("file://"):]
			} else if strings.has_prefix(uri, "file://localhost/") {
				encoded = uri[len("file://localhost"):]
			} else {
				continue
			}
			if strings.contains_any(encoded, "?#") {continue}
			path, allocated, err := entity.percent_decode(encoded, wb.allocator)
			if err != nil {continue}
			defer if allocated {delete(path, wb.allocator)}
			if strings.contains(path, "\x00") {continue}
			wb_emit(wb, Event{window = transfer.window, payload = Event_Drop_File{x = x, y = y, path = path}})
			delivered = true
		}
	case "text/plain;charset=utf-8", "text/plain":
		if utf8.valid_string(text) && !strings.contains(text, "\x00") {
			normalized, allocated := strings.replace_all(text, "\r\n", "\n", wb.allocator)
			if normalized == "" && text != "" {return false}
			defer if allocated {delete(normalized, wb.allocator)}
			wb_emit(wb, Event{window = transfer.window, payload = Event_Drop_Text{x = x, y = y, text = normalized}})
			delivered = true
		}
	}
	return delivered
}

@(private)
wb_end_drop_transfer :: proc(wb: ^Wayland_Backend, received: bool) {
	transfer := wb.dnd_transfer
	if transfer.offer == nil {return}
	wb.dnd_transfer = {}
	_ = posix.close(transfer.fd)
	if received && wb_deliver_drop(wb, transfer) {
		wb_emit(wb, Event{window = transfer.window, payload = Event_Drop_Complete{x = transfer.x, y = transfer.y}})
		if wl_proxy_get_version(transfer.offer.proxy) >= 3 {
			send(transfer.offer.proxy, Data_Offer_Request.Finish)
		}
	} else if transfer.window != INVALID_WINDOW {
		wb_emit(wb, Event{window = transfer.window, payload = Event_Drop_Leave{}})
	}
	delete(transfer.bytes)
	wb_remove_offer(wb, transfer.offer)
}
@(private)
wb_read_drop_transfer :: proc(wb: ^Wayland_Backend) {
	// Keep input dispatch responsive while a source streams the selection.
	MAX_DROP_BYTES :: 16 * 1024 * 1024
	transfer := &wb.dnd_transfer
	buf: [64 * 1024]u8
	n := posix.read(transfer.fd, &buf[0], len(buf))
	if n < 0 {
		if posix.errno() != .EAGAIN && posix.errno() != .EINTR {wb_end_drop_transfer(wb, false)}
		return
	}
	if n == 0 {
		wb_end_drop_transfer(wb, true)
		return
	}
	if n > MAX_DROP_BYTES - len(transfer.bytes) {
		wb_end_drop_transfer(wb, false)
		return
	}
	if _, err := append(&transfer.bytes, ..buf[:n]); err != nil {wb_end_drop_transfer(wb, false)}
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
	wb_ime_reset(wb)
	if w != nil {wb_emit(wb, Event{window = w.handle, payload = Event_Window_Expose{}})}
}

@(private)
wb_ime_leave :: proc "c" (data: rawptr, _: Proxy, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	w := wb_find_window_by_surface(wb, surface)
	if surface != nil && (w == nil || wb.ime_focus != w.handle) {return}
	if wb.ime_preedit_active {
		wb_emit(wb, Event{window = wb.ime_focus, payload = Event_Text_Preedit{owner = wb.ime_owner}})
	}
	wb_ime_reset(wb)
	wb.ime_focus = INVALID_WINDOW
}

@(private)
wb_ime_clear_pending :: proc(wb: ^Wayland_Backend) {
	delete(wb.ime_pending_preedit, wb.allocator)
	delete(wb.ime_pending_commit, wb.allocator)
	wb.ime_pending_preedit, wb.ime_pending_commit = "", ""
	wb.ime_pending_c_begin, wb.ime_pending_c_end = 0, 0
	wb.ime_pending_del_bef, wb.ime_pending_del_aft = 0, 0
}

@(private)
wb_ime_reset :: proc(wb: ^Wayland_Backend) {
	wb_ime_clear_pending(wb)
	wb.ime_enabled = false
	wb.ime_awaiting_state = false
	wb.ime_preedit_active = false
	wb.ime_owner = 0
	wb.ime_has_surrounding = false
	wb.ime_surrounding_len = 0
}

@(private)
wb_ime_commit_state :: proc(wb: ^Wayland_Backend) {
	send(wb.text_input, Text_Input_V3_Request.Commit)
	wb.ime_serial += 1
}

@(private)
wb_ime_preedit :: proc "c" (data: rawptr, _: Proxy, text: cstring, c_begin, c_end: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if !wb.ime_enabled {return}
	if wb.ime_pending_preedit != "" {delete(wb.ime_pending_preedit, wb.allocator); wb.ime_pending_preedit = ""}
	if text != nil {
		if cloned, err := strings.clone(string(text), wb.allocator); err == nil {wb.ime_pending_preedit = cloned}
	}
	wb.ime_pending_c_begin = c_begin
	wb.ime_pending_c_end = c_end
}

@(private)
wb_ime_commit :: proc "c" (data: rawptr, _: Proxy, text: cstring) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if !wb.ime_enabled {return}
	if wb.ime_pending_commit != "" {delete(wb.ime_pending_commit, wb.allocator); wb.ime_pending_commit = ""}
	if text != nil {
		if cloned, err := strings.clone(string(text), wb.allocator); err == nil {wb.ime_pending_commit = cloned}
	}
}

@(private)
wb_ime_delete :: proc "c" (data: rawptr, _: Proxy, before_bytes, after_bytes: u32) {
	wb := cast(^Wayland_Backend)data
	if !wb.ime_enabled {return}
	wb.ime_pending_del_bef = before_bytes
	wb.ime_pending_del_aft = after_bytes
}

@(private)
wb_ime_done :: proc "c" (data: rawptr, _: Proxy, serial: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	defer wb_ime_clear_pending(wb)
	if !wb.ime_enabled || i32(serial - wb.ime_enable_serial) < 0 {return}
	if wb.ime_awaiting_state && serial == wb.ime_serial {
		wb_emit(wb, Event{window = wb.ime_focus, payload = Event_Window_Expose{}})
	}
	wb.ime_awaiting_state = serial != wb.ime_serial

	commit := Event_Text_Commit{
		text = wb.ime_pending_commit, owner = wb.ime_owner,
		delete_before = wb.ime_pending_del_bef, delete_after = wb.ime_pending_del_aft,
	}
	if !wb.ime_has_surrounding {commit.delete_before, commit.delete_after = 0, 0}
	if (commit.delete_before != 0 || commit.delete_after != 0) && wb.ime_cursor != wb.ime_anchor {
		// Qt ignores stale delete batches arriving after selection of a word.
		return
	}
	if commit.text != "" || commit.delete_before != 0 || commit.delete_after != 0 {
		wb_emit(wb, Event{window = wb.ime_focus, payload = commit})
	}
	preedit := wb.ime_pending_preedit
	if preedit != "" || wb.ime_preedit_active {
		wb_emit(wb, Event{window = wb.ime_focus, payload = Event_Text_Preedit{
			text = preedit, cursor_begin = wb.ime_pending_c_begin, cursor_end = wb.ime_pending_c_end,
			owner = wb.ime_owner,
		}})
	}
	wb.ime_preedit_active = preedit != ""
}

@(private)
wb_ime_content_type :: proc(ti: Text_Input_State) -> (hint, purpose: u32) {
	if ti.multiline {hint |= 0x200}
	if ti.input_kind == .Password {return hint | 0x40 | 0x80, 8}
	if enabled, set := ti.autocorrect.(bool); set && enabled {hint |= 0x01 | 0x02}
	switch ti.capitalization {
	case .Default, .None:
	case .Sentences: hint |= 0x04
	case .Words: hint |= 0x20
	case .Characters: hint |= 0x10
	}
	switch ti.input_kind {
	case .Number: purpose = 3
	case .URL: purpose = 5
	case .Email: purpose = 6
	case .Name: purpose = 7
	case .Text, .Username, .Search, .Password:
	}
	return
}

@(private)
wb_ime_surrounding_text :: proc(text: string, requested_cursor, requested_anchor: int) -> (string, i32, i32) {
	LIMIT :: 4000
	// Keep both selection endpoints where possible, and trim only at UTF-8 boundaries.
	cursor := clamp(requested_cursor, 0, len(text))
	for cursor > 0 && cursor < len(text) && text[cursor] & 0xc0 == 0x80 {cursor -= 1}
	anchor := clamp(requested_anchor, max(cursor - LIMIT, 0), min(cursor + LIMIT, len(text)))
	for anchor != cursor && anchor < len(text) && text[anchor] & 0xc0 == 0x80 {
		anchor += anchor < cursor ? 1 : -1
	}
	lo, hi := min(cursor, anchor), max(cursor, anchor)
	start := clamp(lo - (LIMIT - (hi - lo)) / 2, max(hi - LIMIT, 0), max(len(text) - LIMIT, 0))
	for start < lo && text[start] & 0xc0 == 0x80 {start += 1}
	end := min(start + LIMIT, len(text))
	for end < len(text) && text[end] & 0xc0 == 0x80 {end -= 1}
	return text[start:end], i32(cursor - start), i32(anchor - start)
}

@(private)
wb_apply_text_input :: proc(wb: ^Wayland_Backend, ti: Text_Input_State) {
	has_surrounding := ti.active && ti.has_surrounding && ti.input_kind != .Password
	text: string
	cursor, anchor: i32
	if has_surrounding {
		text, cursor, anchor = wb_ime_surrounding_text(ti.surrounding, ti.cursor, ti.anchor)
		has_surrounding = utf8.valid_string(text) && !strings.contains(text, "\x00")
	}
	if wb.ime_enabled && (!ti.active || ti.owner != wb.ime_owner || ti.clear_composition ||
	                      (wb.ime_has_surrounding && !has_surrounding)) {
		send(wb.text_input, Text_Input_V3_Request.Disable)
		wb_ime_commit_state(wb)
		wb_ime_reset(wb)
	}
	if !ti.active || wb.ime_awaiting_state {return}

	enable := !wb.ime_enabled
	changed := enable
	if enable {
		send(wb.text_input, Text_Input_V3_Request.Enable)
		wb.ime_enabled = true
		wb.ime_owner = ti.owner
		wb.ime_enable_serial = wb.ime_serial + 1
	}
	hint, purpose := wb_ime_content_type(ti)
	if enable || hint != wb.ime_hint || purpose != wb.ime_purpose {
		send(wb.text_input, Text_Input_V3_Request.Set_Content_Type, {u = hint}, {u = purpose})
		wb.ime_hint, wb.ime_purpose = hint, purpose
		changed = true
	}
	if has_surrounding {
		if !wb.ime_has_surrounding || cursor != wb.ime_cursor || anchor != wb.ime_anchor ||
		   text != string(wb.ime_surrounding[:wb.ime_surrounding_len]) {
			copy(wb.ime_surrounding[:], text)
			wb.ime_surrounding[len(text)] = 0
			wb.ime_surrounding_len = len(text)
			wb.ime_has_surrounding = true
			wb.ime_cursor, wb.ime_anchor = cursor, anchor
			send(wb.text_input, Text_Input_V3_Request.Set_Text_Change_Cause, {u = ti.ime_changed_text ? 0 : 1})
			send(wb.text_input, Text_Input_V3_Request.Set_Surrounding_Text, {s = cstring(&wb.ime_surrounding[0])}, {i = cursor}, {i = anchor})
			changed = true
		}
	}
	rect := [4]i32{i32(ti.x + ti.cursor_x), i32(ti.y), 1, max(1, i32(ti.h))}
	if enable || rect != wb.ime_rect {
		send(wb.text_input, Text_Input_V3_Request.Set_Cursor_Rectangle, {i = rect[0]}, {i = rect[1]}, {i = rect[2]}, {i = rect[3]})
		wb.ime_rect = rect
		changed = true
	}
	if changed {wb_ime_commit_state(wb)}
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
wb_xdg_surface_configure :: proc "c" (data: rawptr, _: Proxy, serial: u32) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	if !w.visible {return}
	w.configure_serial, w.ack_pending = serial, true
	target_w := w.pending_w > 0 ? w.pending_w : w.width
	target_h := w.pending_h > 0 ? w.pending_h : w.height
	if w.pending_w == 0 && w.pending_bounds_w > 0 {target_w = min(target_w, w.pending_bounds_w)}
	if w.pending_h == 0 && w.pending_bounds_h > 0 {target_h = min(target_h, w.pending_bounds_h)}
	resized := false
	if target_w > 0 && target_h > 0 && (target_w != w.width || target_h != w.height) {
		w.width, w.height = target_w, target_h
		resized = true
	}
	w.configured = true
	if resized {
		wb_emit(w.backend, Event{
			window  = w.handle,
			payload = Event_Window_Resize{geometry = wb_window_geom(w)},
		})
	}
	wb_emit(w.backend, Event{window = w.handle, payload = Event_Window_Expose{}})
}

@(private)
wb_surface_listener := struct {
	enter, leave: proc "c" (rawptr, Proxy, Proxy),
	preferred_scale: proc "c" (rawptr, Proxy, i32),
	preferred_transform: proc "c" (rawptr, Proxy, u32),
}{output_changed, output_changed, wb_preferred_scale, preferred_transform}

@(private)
wb_preferred_scale :: proc "c" (data: rawptr, _: Proxy, scale: i32) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	if scale <= 0 || scale == w.scale {return}
	w.scale = scale
	// When wp_fractional_scale_v1 + wp_viewport are active, preferred_scale_120 is authoritative.
	if w.fractional_scale != nil && w.viewport != nil && w.fractional_scale_120 > 0 {return}
	wb_emit(w.backend, Event{
		window = w.handle,
		payload = Event_Window_Resize{geometry = wb_window_geom(w)},
	})
}

@(private)
wb_fractional_preferred_scale :: proc "c" (data: rawptr, _: Proxy, scale_120: u32) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	if scale_120 == 0 || scale_120 == w.fractional_scale_120 {return}
	w.fractional_scale_120 = scale_120
	wb_emit(w.backend, Event{
		window  = w.handle,
		payload = Event_Window_Resize{geometry = wb_window_geom(w)},
	})
}

@(private)
wb_fractional_scale_listener := struct {
	preferred_scale: proc "c" (rawptr, Proxy, u32),
}{wb_fractional_preferred_scale}

@(private)
wb_exported_handle :: proc "c" (data: rawptr, _: Proxy, handle: cstring) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	if w == nil || handle == nil {return}
	if w.exported_handle != "" {
		delete(w.exported_handle, w.backend.allocator)
		w.exported_handle = ""
	}
	if cloned, err := strings.clone(string(handle), w.backend.allocator); err == nil {
		w.exported_handle = cloned
	}
}

@(private)
wb_exported_listener := struct {
	handle: proc "c" (rawptr, Proxy, cstring),
}{wb_exported_handle}

@(private)
wb_xdg_surface_listener := struct {configure: proc "c" (rawptr, Proxy, u32)}{wb_xdg_surface_configure}

@(private)
WL_Array :: struct {
	size:  uint,
	alloc: uint,
	data:  rawptr,
}

@(private)
wb_toplevel_configure :: proc "c" (data: rawptr, _: Proxy, width, height: i32, states_ptr: rawptr) {
	w := cast(^WL_Window)data
	w.pending_w = width
	w.pending_h = height
	w.activated = false
	w.maximized = false
	w.fullscreen = false
	w.suspended = false
	if states_ptr != nil {
		arr := cast(^WL_Array)states_ptr
		count := arr.size / size_of(u32)
		if count > 0 && arr.data != nil {
			states := (cast([^]u32)arr.data)[:count]
			for st in states {
				switch st {
				case 1: w.maximized = true   // XDG_TOPLEVEL_STATE_MAXIMIZED
				case 2: w.fullscreen = true  // XDG_TOPLEVEL_STATE_FULLSCREEN
				case 4: w.activated = true   // XDG_TOPLEVEL_STATE_ACTIVATED
				case 9: w.suspended = true   // XDG_TOPLEVEL_STATE_SUSPENDED
				}
			}
		}
	}
}

@(private)
wb_toplevel_close :: proc "c" (data: rawptr, _: Proxy) {
	context = runtime.default_context()
	w := cast(^WL_Window)data
	wb_emit(w.backend, Event{window = w.handle, payload = Event_Window_Close{}})
}

@(private)
wb_toplevel_configure_bounds :: proc "c" (data: rawptr, _: Proxy, width, height: i32) {
	w := cast(^WL_Window)data
	w.pending_bounds_w = width
	w.pending_bounds_h = height
}

@(private)
wb_toplevel_wm_capabilities :: proc "c" (_: rawptr, _: Proxy, _: rawptr) {}

@(private)
wb_toplevel_listener := struct {
	configure:        proc "c" (rawptr, Proxy, i32, i32, rawptr),
	close:            proc "c" (rawptr, Proxy),
	configure_bounds: proc "c" (rawptr, Proxy, i32, i32),
	wm_capabilities:  proc "c" (rawptr, Proxy, rawptr),
}{wb_toplevel_configure, wb_toplevel_close, wb_toplevel_configure_bounds, wb_toplevel_wm_capabilities}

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
	caps := Capabilities{.Native_File_Dialog, .Native_Folder_Dialog, .Native_Color_Picker, .System_Tray, .Clipboard_MIME, .Popup_Windows}
	if wb != nil && wb.primary_device != nil {caps += {.Primary_Selection}}
	if wb != nil && wb.touch != nil {caps += {.Touch_Screen}}
	return caps
}

@(private)
wb_metrics :: proc(_: rawptr) -> Metrics {
	return {ui_scale = 1.0, font_scale = 1.0}
}

@(private)
wb_poll_events :: proc(data: rawptr, sink: Event_Sink) {
	_ = wb_wait_events(data, 0, sink)
}

@(private)
wb_wait_events :: proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return false}
	prev := wb.active_sink
	wb.active_sink = sink
	defer wb.active_sink = prev

	drop_cancelled := wb.dnd_cancel_window != INVALID_WINDOW
	if drop_cancelled {
		wb_emit(wb, Event{window = wb.dnd_cancel_window, payload = Event_Drop_Leave{}})
		wb.dnd_cancel_window = INVALID_WINDOW
	}
	dispatched := wl_display_dispatch_pending(wb.display)
	if dispatched < 0 {return wb_connection_lost(wb)}
	if wl_display_prepare_read(wb.display) != 0 {
		// A callback may have enqueued more events while dispatching.
		if wl_display_dispatch_pending(wb.display) < 0 {return wb_connection_lost(wb)}
		return true
	}
	fds := [3]posix.pollfd{
		{fd = wl_display_get_fd(wb.display), events = {.IN}},
		{fd = wb.wake_pipe[0], events = {.IN}},
		{fd = -1, events = {.IN}},
	}
	if wb.dnd_transfer.offer != nil {fds[2].fd = wb.dnd_transfer.fd}
	if wl_display_flush(wb.display) < 0 {
		if posix.errno() != .EAGAIN {
			wl_display_cancel_read(wb.display)
			return wb_connection_lost(wb)
		}
		fds[0].events += {.OUT}
	}

	timeout := dispatched > 0 || drop_cancelled ? i32(0) : timeout_ms
	if wb.repeat_deadline != {} {
		remaining := max(time.tick_diff(time.tick_now(), wb.repeat_deadline), 0)
		repeat_ms := i32((remaining + time.Millisecond - 1) / time.Millisecond)
		timeout = timeout < 0 ? repeat_ms : min(timeout, repeat_ms)
	}
	rc := posix.poll(&fds[0], len(fds), c.int(timeout))
	if rc > 0 && .IN in fds[0].revents {
		if wl_display_read_events(wb.display) < 0 {return wb_connection_lost(wb)}
	} else {
		wl_display_cancel_read(wb.display)
	}
	if rc < 0 && posix.errno() != .EINTR {return wb_connection_lost(wb)}
	if fds[0].revents & {.ERR, .HUP, .NVAL} != {} {return wb_connection_lost(wb)}
	if .IN in fds[1].revents {
		drain: [64]u8
		for posix.read(wb.wake_pipe[0], &drain[0], len(drain)) > 0 {}
	}
	if fds[2].revents & {.IN, .HUP, .ERR, .NVAL} != {} {wb_read_drop_transfer(wb)}
	if wl_display_dispatch_pending(wb.display) < 0 {return wb_connection_lost(wb)}
	repeated := wb_dispatch_key_repeat(wb)
	return dispatched > 0 || rc > 0 || repeated || drop_cancelled
}

@(private)
wb_connection_lost :: proc(wb: ^Wayland_Backend) -> bool {
	wb_end_drop_transfer(wb, false)
	for w in wb.windows {
		wb_emit(wb, Event{window = w.handle, payload = Event_Window_Close{}})
	}
	return true
}

@(private)
wb_wake_up :: proc(data: rawptr) {
	wb := cast(^Wayland_Backend)data
	if wb == nil || wb.wake_pipe[1] < 0 {return}
	b := u8(1)
	_ = posix.write(wb.wake_pipe[1], &b, 1)
}

@(private)
wb_create_window :: proc(data: rawptr, requested: Window_Desc) -> (Window_Handle, bool) {
	desc := requested
	wb := cast(^Wayland_Backend)data
	if wb == nil || wb.compositor == nil || wb.shell == nil {return INVALID_WINDOW, false}

	w, err := new(WL_Window, wb.allocator)
	if err != nil {return INVALID_WINDOW, false}
	w.handle = Window_Handle(wb.next_handle)
	wb.next_handle += 1
	w.backend = wb
	w.drop_enabled = true
	w.resizable = .Resizable in desc.flags
	w.role = desc.role
	w.transparent = .Transparent in desc.flags
	w.width = desc.width > 0 ? desc.width : 640
	w.height = desc.height > 0 ? desc.height : 480
	w.scale = 1
	w.pending_slot = -1
	w.front_slot = -1
	w.visible = .Hidden not_in desc.flags
	if .Resizable not_in desc.flags && desc.role == .Toplevel {
		desc.min_w, desc.min_h = w.width, w.height
		desc.max_w, desc.max_h = w.width, w.height
	}

	w.surface = create_proxy(wb.compositor, u32(0), &wl_surface_interface, {})
	if w.surface == nil {free(w, wb.allocator); return INVALID_WINDOW, false}
	w.xdg_surface = create_proxy(wb.shell, Shell_Request.Get_Surface, &xdg_surface_interface, {}, {o = w.surface})
	if w.xdg_surface == nil {
		destroy_proxy(w.surface, Surface_Request.Destroy)
		free(w, wb.allocator)
		return INVALID_WINDOW, false
	}
	_ = wl_proxy_add_listener(w.xdg_surface, &wb_xdg_surface_listener, w)
	_ = wl_proxy_add_listener(w.surface, &wb_surface_listener, w)
	if wb.viewporter != nil {
		w.viewport = create_proxy(wb.viewporter, Viewporter_Request.Get_Viewport, &wp_viewport_interface, {}, {o = w.surface})
		if w.viewport != nil && wb.fractional_scale_manager != nil {
			w.fractional_scale = create_proxy(wb.fractional_scale_manager, Fractional_Scale_Manager_Request.Get_Fractional_Scale, &wp_fractional_scale_v1_interface, {}, {o = w.surface})
			if w.fractional_scale != nil {
				_ = wl_proxy_add_listener(w.fractional_scale, &wb_fractional_scale_listener, w)
			}
		}
	}

	parent_win := wb_find_window(wb, desc.parent)
	if (desc.role == .Popup || desc.role == .Tooltip) && parent_win != nil && parent_win.xdg_surface != nil {
		pos := create_proxy(wb.shell, Shell_Request.Create_Positioner, &xdg_positioner_interface, {})
		if pos != nil {
			send(pos, Positioner_Request.Set_Size, {i = w.width}, {i = w.height})
			aw := desc.popup_anchor[2] > 0 ? desc.popup_anchor[2] : 1
			ah := desc.popup_anchor[3] > 0 ? desc.popup_anchor[3] : 1
			send(pos, Positioner_Request.Set_Anchor_Rect, {i = desc.popup_anchor[0]}, {i = desc.popup_anchor[1]}, {i = aw}, {i = ah})
			anchor_val, gravity_val := popup_wayland_anchor_gravity(desc.popup_placement)
			send(pos, Positioner_Request.Set_Anchor, {u = anchor_val})
			send(pos, Positioner_Request.Set_Gravity, {u = gravity_val})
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
			if .Modal in desc.flags {w.modal_parent = desc.parent}
			if .Modal in desc.flags && wb.wm_dialog != nil {
				w.dialog = create_proxy(wb.wm_dialog, Wm_Dialog_Request.Get_Xdg_Dialog, &xdg_dialog_v1_interface, {}, {o = w.toplevel})
				if w.dialog != nil {send(w.dialog, Xdg_Dialog_Request.Set_Modal)}
			}
			if wb.xdg_exporter != nil {
				w.exported = create_proxy(wb.xdg_exporter, Xdg_Exporter_Request.Export_Toplevel, &zxdg_exported_v2_interface, {}, {o = w.surface})
				if w.exported != nil {_ = wl_proxy_add_listener(w.exported, &wb_exported_listener, w)}
			}
		}
	}

	if w.visible {send(w.surface, Surface_Request.Commit)}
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
	_ = wayland_set_external_drop_enabled(wb, handle, false)
	if wb.dnd_cancel_window == handle {wb.dnd_cancel_window = INVALID_WINDOW}
	unordered_remove(&wb.windows, idx)
	if wb.pointer_focus == handle {
		wb.pointer_focus = INVALID_WINDOW
		wb.pointer_frame = {}
		wb.pointer_left_down = false
		wb.pointer_primary_grab = false
		wb.pointer_buttons = 0
	}
	if wb.previous_click.window == handle {wb.previous_click = {}}
	if wb.keyboard_focus == handle {
		wb.keyboard_focus = INVALID_WINDOW
		wb.repeat_deadline = {}
	}
	if wb.ime_focus == handle {
		wb.ime_focus = INVALID_WINDOW
		wb_ime_reset(wb)
	}
	for &tp in wb.touch_points {
		if tp.active && tp.window == handle {tp = {}}
	}

	for &slot in w.slots {release_storage(&slot)}
	for ds in w.dmabuf_slots {
		destroy_proxy(ds.handle, u32(0))
		free(ds, wb.allocator)
	}
	delete(w.dmabuf_slots)
	for tl in w.syncobj_timelines {
		destroy_proxy(tl.handle, Syncobj_Timeline_Request.Destroy)
	}
	delete(w.syncobj_timelines)
	destroy_proxy(w.syncobj_surface, Syncobj_Surface_Request.Destroy)
	if w.exported_handle != "" {delete(w.exported_handle, wb.allocator)}
	destroy_proxy(w.exported, Xdg_Exported_Request.Destroy)
	destroy_proxy(w.fractional_scale, Fractional_Scale_Request.Destroy)
	destroy_proxy(w.viewport, Viewport_Request.Destroy)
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
wb_window_geom :: proc(w: ^WL_Window) -> Window_Geometry {
	if w == nil {return {}}
	if w.viewport != nil && w.fractional_scale_120 > 0 {
		// fractional-scale-v1 spec: buffer size rounds halfway away from zero.
		pw := i32((i64(w.width) * i64(w.fractional_scale_120) + 60) / 120)
		ph := i32((i64(w.height) * i64(w.fractional_scale_120) + 60) / 120)
		return {w.width, w.height, max(pw, 1), max(ph, 1), f32(w.fractional_scale_120) / 120.0}
	}
	sc := max(w.scale, 1)
	return {w.width, w.height, w.width * sc, w.height * sc, f32(sc)}
}

@(private)
wb_window_geometry :: proc(data: rawptr, handle: Window_Handle) -> Window_Geometry {
	return wb_window_geom(wb_find_window(cast(^Wayland_Backend)data, handle))
}

@(private)
wb_is_window_focused :: proc(data: rawptr, handle: Window_Handle) -> bool {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	return w != nil && w.focused
}

@(private)
wb_set_visible :: proc(data: rawptr, handle: Window_Handle, visible: bool) {
	w := wb_find_window(cast(^Wayland_Backend)data, handle)
	if w == nil || w.visible == visible {return}
	w.visible = visible
	w.configured, w.ack_pending = false, false
	if !visible {send(w.surface, Surface_Request.Attach, {o = nil}, {i = 0}, {i = 0})}
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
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
	w.modal_parent = modal ? parent : INVALID_WINDOW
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
WB_Activation_Req :: struct {
	wb:      ^Wayland_Backend,
	surface: Proxy,
}

@(private)
wb_activation_done :: proc "c" (data: rawptr, token_proxy: Proxy, token: cstring) {
	context = runtime.default_context()
	req := cast(^WB_Activation_Req)data
	if req != nil {
		if req.wb != nil && req.wb.xdg_activation != nil && token != nil {
			send(req.wb.xdg_activation, Xdg_Activation_Request.Activate, {s = token}, {o = req.surface})
			_ = wl_display_flush(req.wb.display)
		}
		free(req, req.wb.allocator)
	}
	destroy_proxy(token_proxy, Xdg_Activation_Token_Request.Destroy)
}

@(private)
wb_activation_token_listener := struct {
	done: proc "c" (rawptr, Proxy, cstring),
}{wb_activation_done}

@(private)
wb_set_window_state :: proc(data: rawptr, handle: Window_Handle, action: Window_State_Action) -> bool {
	wb := cast(^Wayland_Backend)data
	w := wb_find_window(wb, handle)
	if w == nil || w.toplevel == nil {return false}
	switch action {
	case .Maximize:
		send(w.toplevel, Toplevel_Request.Set_Maximized)
	case .Restore:
		send(w.toplevel, Toplevel_Request.Unset_Maximized)
		send(w.toplevel, Toplevel_Request.Unset_Fullscreen)
	case .Minimize:
		send(w.toplevel, Toplevel_Request.Set_Minimized)
	case .Raise:
		if wb.xdg_activation == nil {return false}
		tok := create_proxy(wb.xdg_activation, Xdg_Activation_Request.Get_Activation_Token, &xdg_activation_token_v1_interface, {})
		if tok == nil {return false}
		req, err := new(WB_Activation_Req, wb.allocator)
		if err != nil {destroy_proxy(tok, Xdg_Activation_Token_Request.Destroy); return false}
		req^ = {wb = wb, surface = w.surface}
		_ = wl_proxy_add_listener(tok, &wb_activation_token_listener, req)
		if wb.seat != nil && wb.last_input_serial != 0 {
			send(tok, Xdg_Activation_Token_Request.Set_Serial, {u = wb.last_input_serial}, {o = wb.seat})
		}
		send(tok, Xdg_Activation_Token_Request.Set_Surface, {o = w.surface})
		send(tok, Xdg_Activation_Token_Request.Commit)
	}
	_ = wl_display_flush(wb.display)
	return true
}

@(private)
wb_set_window_hit_test :: proc(data: rawptr, handle: Window_Handle, user: rawptr, hit_test: Window_Hit_Test) {
	if w := wb_find_window(cast(^Wayland_Backend)data, handle); w != nil {
		w.hit_test, w.hit_user = hit_test, user
	}
}

@(private)
wb_begin_window_gesture :: proc(w: ^WL_Window, position: [2]f32, serial: u32) -> bool {
	if w == nil || w.toplevel == nil || w.hit_test == nil || w.backend.seat == nil {return false}
	for child in w.backend.windows {
		if child.modal_parent == w.handle {return false}
	}
	wb := w.backend
	region := w.hit_test(w.hit_user, position)
	if region == .Draggable {
		send(w.toplevel, Toplevel_Request.Move, {o = wb.seat}, {u = serial})
		return true
	}
	if edge, resize := window_hit_resize_edge(region); resize && w.resizable {
		send(w.toplevel, Toplevel_Request.Resize, {o = wb.seat}, {u = serial}, {u = resize_edge_to_xdg(edge)})
		return true
	}
	return false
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
	flushed := false
	if wb.pointer != nil && wb.pointer_enter_serial != 0 && wb.pointer_focus == handle {
		if out.custom_cursor.active && out.custom_cursor.width > 0 && out.custom_cursor.height > 0 &&
		   len(out.custom_cursor.pixels) >= int(out.custom_cursor.width * out.custom_cursor.height * 4) {
			cc := out.custom_cursor
			pix_ptr := raw_data(cc.pixels)
			if wb.last_custom_pixels != pix_ptr || wb.has_last_cursor {
				if wb.cursor_surface == nil && wb.compositor != nil {
					wb.cursor_surface = create_proxy(wb.compositor, u32(0), &wl_surface_interface, {})
				}
				if wb.cursor_surface != nil && prepare_buffer(&wb.cursor_buf, wb.shm, i32(cc.width), i32(cc.height), true) {
					w_i, h_i := int(cc.width), int(cc.height)
					for y in 0 ..< h_i {
						dst := wb.cursor_buf.pixels[y * wb.cursor_buf.stride:]
						for x in 0 ..< w_i {
							off := (y * w_i + x) * 4
							r, g, b, a := u32(cc.pixels[off]), u32(cc.pixels[off + 1]), u32(cc.pixels[off + 2]), u32(cc.pixels[off + 3])
							if a < 255 {
								r = (r * a + 127) / 255
								g = (g * a + 127) / 255
								b = (b * a + 127) / 255
							}
							dst[x] = (a << 24) | (r << 16) | (g << 8) | b
						}
					}
					send(wb.cursor_surface, Surface_Request.Attach, {o = wb.cursor_buf.handle}, {i = 0}, {i = 0})
					send(wb.cursor_surface, Surface_Request.Damage, {i = 0}, {i = 0}, {i = i32(cc.width)}, {i = i32(cc.height)})
					send(wb.cursor_surface, Surface_Request.Commit)
					send(wb.pointer, Pointer_Request.Set_Cursor, {u = wb.pointer_enter_serial}, {o = wb.cursor_surface}, {i = cc.hot_x}, {i = cc.hot_y})
					wb.last_custom_pixels = pix_ptr
					wb.has_last_cursor = false
					flushed = true
				}
			}
		} else if out.cursor == .None {
			if !wb.has_last_cursor || wb.last_cursor != .None || wb.last_custom_pixels != nil {
				send(wb.pointer, Pointer_Request.Set_Cursor, {u = wb.pointer_enter_serial}, {o = nil}, {i = 0}, {i = 0})
				wb.last_cursor = .None
				wb.has_last_cursor = true
				wb.last_custom_pixels = nil
				flushed = true
			}
		} else if wb.cursor_shape != nil {
			if !wb.has_last_cursor || wb.last_cursor != out.cursor || wb.last_custom_pixels != nil {
				send(wb.cursor_shape, Cursor_Shape_Device_Request.Set_Shape, {u = wb.pointer_enter_serial}, {u = cursor_kind_to_wp_shape(out.cursor)})
				wb.last_cursor = out.cursor
				wb.has_last_cursor = true
				wb.last_custom_pixels = nil
				flushed = true
			}
		}
	}
	if wb.text_input != nil && wb.ime_focus == handle {
		wb_apply_text_input(wb, out.text_input)
		flushed = true
	}
	if flushed {_ = wl_display_flush(wb.display)}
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
	// Detach explicit syncobj surface if switching live from Vulkan DMA-BUF back to CPU SHM,
	// since wp_linux_drm_syncobj_surface_v1 rejects SHM buffers with unsupported_buffer.
	if w.syncobj_surface != nil {
		destroy_proxy(w.syncobj_surface, Syncobj_Surface_Request.Destroy)
		w.syncobj_surface = nil
		_ = wl_display_flush(w.backend.display)
	}
	return {
		data           = w,
		ready          = wb_presenter_ready,
		acquire_target = wb_presenter_acquire,
		present_target = wb_presenter_present,
		commit_noop    = wb_presenter_commit_noop,
	}, true
}

@(private)
wb_presenter_ready :: proc(data: rawptr) -> bool {
	w := cast(^WL_Window)data
	if !w.visible || !w.configured {return false}
	for &slot in w.slots {
		if !slot.busy {return true}
	}
	return false
}

@(private)
wb_ack_configure :: proc(w: ^WL_Window) {
	if !w.ack_pending {return}
	send(w.xdg_surface, Xdg_Surface_Request.Ack_Configure, {u = w.configure_serial})
	w.ack_pending = false
}

@(private)
wb_presenter_acquire :: proc(data: rawptr, width, height: int) -> (Pixel_Buffer, Pixel_Buffer, []Damage_Rect, bool, bool) {
	w := cast(^WL_Window)data
	if w == nil || !wb_presenter_ready(w) || width <= 0 || height <= 0 || width > MAX_BUFFER_BYTES / size_of(u32) / height {
		return {}, {}, nil, true, false
	}
	iw, ih := i32(width), i32(height)
	size_changed := w.shm_w != iw || w.shm_h != ih
	if size_changed {
		w.shm_w, w.shm_h = iw, ih
		w.front_slot = -1
		for i in 0..<BUFFER_COUNT {
			w.slot_valid[i] = false
			shm_region_set_full(&w.slot_dirty[i], width, height)
		}
	}
	chosen := available_buffer(w.slots[:], iw, ih)
	if chosen < 0 {return {}, {}, nil, true, false}
	old_w, old_h := w.slots[chosen].width, w.slots[chosen].height
	if !prepare_buffer(&w.slots[chosen], w.backend.shm, iw, ih, w.transparent) {return {}, {}, nil, true, false}
	if size_changed || old_w != iw || old_h != ih {
		w.slot_valid[chosen] = false
		shm_region_set_full(&w.slot_dirty[chosen], width, height)
	}
	w.pending_slot = chosen
	back := Pixel_Buffer{pixels = w.slots[chosen].pixels[:w.slots[chosen].stride * height], width = width, height = height, stride = w.slots[chosen].stride}
	has_front := w.front_slot >= 0 && w.front_slot != chosen &&
		w.slots[w.front_slot].handle != nil &&
		w.slots[w.front_slot].width == iw &&
		w.slots[w.front_slot].height == ih
	if has_front {
		fb := &w.slots[w.front_slot]
		front := Pixel_Buffer{pixels = fb.pixels[:fb.stride * height], width = width, height = height, stride = fb.stride}
		return back, front, w.slot_dirty[chosen].rects[:w.slot_dirty[chosen].count], false, true
	}
	if w.front_slot == chosen && w.slot_valid[chosen] {
		return back, {}, nil, false, true
	}
	return back, {}, nil, true, true
}

@(private)
wb_presenter_present :: proc(data: rawptr, buf: Pixel_Buffer, damage: []Damage_Rect, _: bool) -> Presenter_Result {
	w := cast(^WL_Window)data
	if w == nil || w.pending_slot < 0 {return .Failed}
	slot_idx := w.pending_slot
	w.pending_slot = -1
	slot := &w.slots[slot_idx]
	w.slot_valid[slot_idx] = true
	w.slot_dirty[slot_idx].count = 0
	w.front_slot = slot_idx
	for i in 0..<BUFFER_COUNT {
		if i == slot_idx || !w.slot_valid[i] {continue}
		shm_region_add_rects(&w.slot_dirty[i], damage, buf.width, buf.height)
	}
	slot.busy = true
	wb_ack_configure(w)
	w.commit_count += 1
	slot.last_commit = w.commit_count
	if w.viewport != nil && w.fractional_scale_120 > 0 {
		if wl_proxy_get_version(w.surface) >= 3 {send(w.surface, Surface_Request.Set_Buffer_Scale, {i = 1})}
		send(w.viewport, Viewport_Request.Set_Destination, {i = w.width}, {i = w.height})
	} else {
		if wl_proxy_get_version(w.surface) >= 3 {send(w.surface, Surface_Request.Set_Buffer_Scale, {i = w.scale})}
	}
	send(w.surface, Surface_Request.Attach, {o = slot.handle}, {i = 0}, {i = 0})
	if wl_proxy_get_version(w.surface) >= 4 {
		sent_any := false
		for r in damage {
			l := clamp(i32(r.left), 0, i32(buf.width))
			t := clamp(i32(r.top), 0, i32(buf.height))
			ri := clamp(i32(r.right), l, i32(buf.width))
			b := clamp(i32(r.bottom), t, i32(buf.height))
			if l < ri && t < b {
				send(w.surface, Surface_Request.Damage_Buffer, {i = l}, {i = t}, {i = ri - l}, {i = b - t})
				sent_any = true
			}
		}
		if !sent_any {
			send(w.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = i32(buf.width)}, {i = i32(buf.height)})
		}
	} else {
		send(w.surface, Surface_Request.Damage, {i = 0}, {i = 0}, {i = w.width}, {i = w.height})
	}
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
	return .Presented
}

@(private)
wb_presenter_commit_noop :: proc(data: rawptr) {
	w := cast(^WL_Window)data
	if w == nil || !w.visible || !w.configured {return}
	wb_ack_configure(w)
	if wl_proxy_get_version(w.surface) >= 4 {
		send(w.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = 1}, {i = 1})
	}
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
}

// -----------------------------------------------------------------------------
// Zero-swapchain DMA-BUF Presenter (zwp_linux_dmabuf_v1 + wp_viewport)
// -----------------------------------------------------------------------------

@(private)
wb_dmabuf_format :: proc "c" (_: rawptr, _: Proxy, _: u32) {}

@(private)
wb_dmabuf_modifier :: proc "c" (data: rawptr, _: Proxy, format, mod_hi, mod_lo: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	mod := (u64(mod_hi) << 32) | u64(mod_lo)
	mods := &wb.dmabuf_modifiers[format]
	if mods == nil {
		arr: [dynamic]u64
		arr.allocator = wb.allocator
		append(&arr, mod)
		wb.dmabuf_modifiers[format] = arr
		return
	}
	for existing in mods^ {
		if existing == mod {return}
	}
	append(mods, mod)
}

@(private)
wb_dmabuf_listener := struct {
	format:   proc "c" (rawptr, Proxy, u32),
	modifier: proc "c" (rawptr, Proxy, u32, u32, u32),
}{wb_dmabuf_format, wb_dmabuf_modifier}

@(private)
wb_dmabuf_buffer_release :: proc "c" (data: rawptr, _: Proxy) {
	slot := cast(^WL_DMABUF_Slot)data
	if slot != nil {slot.busy = false}
}

@(private)
wb_dmabuf_buffer_listener := struct {
	release: proc "c" (rawptr, Proxy),
}{wb_dmabuf_buffer_release}

@(private)
WL_Syncobj_Timeline :: struct {
	id:     Sync_Timeline,
	handle: Proxy,
}

@(private)
wb_create_dmabuf_presenter :: proc(data: rawptr, handle: Window_Handle) -> (DMABUF_Presenter, bool) {
	wb := cast(^Wayland_Backend)data
	w := wb_find_window(wb, handle)
	if wb == nil || w == nil || wb.linux_dmabuf == nil {return {}, false}
	if w.dmabuf_slots.allocator.procedure == nil {
		w.dmabuf_slots.allocator = wb.allocator
	}
	if w.syncobj_timelines.allocator.procedure == nil {
		w.syncobj_timelines.allocator = wb.allocator
	}
	return {
		data                   = w,
		ready                  = wb_dmabuf_ready,
		wake                   = proc(data: rawptr) {wb_wake_up((cast(^WL_Window)data).backend)},
		modifiers_for_format   = wb_dmabuf_modifiers_for_format,
		import_buffer          = wb_dmabuf_import,
		destroy_buffer         = wb_dmabuf_destroy,
		buffer_busy            = wb_dmabuf_busy,
		supports_explicit_sync = wb_dmabuf_supports_explicit_sync,
		import_timeline        = wb_dmabuf_import_timeline,
		destroy_timeline       = wb_dmabuf_destroy_timeline,
		present_buffer         = wb_dmabuf_present,
		commit_noop            = wb_dmabuf_commit_noop,
	}, true
}

@(private)
wb_dmabuf_ready :: proc(data: rawptr) -> bool {
	w := cast(^WL_Window)data
	return w != nil && w.visible && w.configured
}

@(private)
wb_dmabuf_modifiers_for_format :: proc(data: rawptr, drm_format: u32) -> []u64 {
	w := cast(^WL_Window)data
	if w == nil || w.backend == nil {return nil}
	if mods, ok := &w.backend.dmabuf_modifiers[drm_format]; ok {
		return mods^[:]
	}
	return nil
}

@(private)
wb_dmabuf_commit_noop :: proc(data: rawptr) {
	w := cast(^WL_Window)data
	if w == nil || !w.visible || !w.configured || !w.ack_pending {return}
	wb_ack_configure(w)
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
}

@(private)
wb_dmabuf_find :: proc(w: ^WL_Window, id: DMABUF_Buffer) -> (^WL_DMABUF_Slot, int) {
	if w == nil || id == 0 {return nil, -1}
	for s, i in w.dmabuf_slots {
		if s.id == id {return s, i}
	}
	return nil, -1
}

@(private)
wb_dmabuf_import :: proc(data: rawptr, desc: DMABUF_Buffer_Desc) -> (DMABUF_Buffer, bool) {
	w := cast(^WL_Window)data
	if w == nil || w.backend == nil || w.backend.linux_dmabuf == nil {return 0, false}
	if desc.width <= 0 || desc.height <= 0 || desc.plane_count <= 0 || desc.plane_count > 4 {return 0, false}
	params := create_proxy(w.backend.linux_dmabuf, Linux_Dmabuf_Request.Create_Params, &zwp_linux_buffer_params_v1_interface, {})
	if params == nil {return 0, false}
	mod_hi := u32(desc.modifier >> 32)
	mod_lo := u32(desc.modifier & 0xffffffff)
	for i in 0 ..< desc.plane_count {
		p := desc.planes[i]
		send(params, Linux_Buffer_Params_Request.Add,
			{fd = c.int(p.fd)}, {u = u32(i)}, {u = p.offset}, {u = p.stride}, {u = mod_hi}, {u = mod_lo})
	}
	buf := create_proxy(params, Linux_Buffer_Params_Request.Create_Immed, &wl_buffer_interface, {},
		{i = desc.width}, {i = desc.height}, {u = desc.drm_format}, {u = 0})
	destroy_proxy(params, Linux_Buffer_Params_Request.Destroy)
	if buf == nil {return 0, false}

	slot, err := new(WL_DMABUF_Slot, w.backend.allocator)
	if err != nil {
		destroy_proxy(buf, u32(0))
		return 0, false
	}
	w.next_dmabuf_id += 1
	slot^ = {
		id     = DMABUF_Buffer(w.next_dmabuf_id),
		handle = buf,
		width  = desc.width,
		height = desc.height,
	}
	_ = wl_proxy_add_listener(buf, &wb_dmabuf_buffer_listener, slot)
	append(&w.dmabuf_slots, slot)
	_ = wl_display_flush(w.backend.display)
	return slot.id, true
}

@(private)
wb_dmabuf_destroy :: proc(data: rawptr, id: DMABUF_Buffer) {
	w := cast(^WL_Window)data
	slot, idx := wb_dmabuf_find(w, id)
	if slot == nil {return}
	unordered_remove(&w.dmabuf_slots, idx)
	destroy_proxy(slot.handle, u32(0))
	free(slot, w.backend.allocator)
	_ = wl_display_flush(w.backend.display)
}

@(private)
wb_dmabuf_busy :: proc(data: rawptr, id: DMABUF_Buffer) -> bool {
	slot, _ := wb_dmabuf_find(cast(^WL_Window)data, id)
	return slot == nil || slot.busy
}

@(private)
wb_dmabuf_supports_explicit_sync :: proc(data: rawptr) -> bool {
	w := cast(^WL_Window)data
	return w != nil && w.backend != nil && w.backend.syncobj_manager != nil
}

@(private)
wb_dmabuf_find_timeline :: proc(w: ^WL_Window, id: Sync_Timeline) -> (Proxy, int) {
	if w == nil || id == 0 {return nil, -1}
	for tl, i in w.syncobj_timelines {
		if tl.id == id {return tl.handle, i}
	}
	return nil, -1
}

@(private)
wb_dmabuf_import_timeline :: proc(data: rawptr, fd: i32) -> (Sync_Timeline, bool) {
	w := cast(^WL_Window)data
	if w == nil || w.backend == nil || w.backend.syncobj_manager == nil || fd < 0 {return 0, false}
	tl := create_proxy(w.backend.syncobj_manager, Syncobj_Manager_Request.Import_Timeline, &wp_linux_drm_syncobj_timeline_v1_interface, {}, {fd = c.int(fd)})
	if tl == nil {return 0, false}
	w.next_timeline_id += 1
	id := Sync_Timeline(w.next_timeline_id)
	append(&w.syncobj_timelines, WL_Syncobj_Timeline{id = id, handle = tl})
	_ = wl_display_flush(w.backend.display)
	return id, true
}

@(private)
wb_dmabuf_destroy_timeline :: proc(data: rawptr, id: Sync_Timeline) {
	w := cast(^WL_Window)data
	tl, idx := wb_dmabuf_find_timeline(w, id)
	if tl == nil {return}
	unordered_remove(&w.syncobj_timelines, idx)
	destroy_proxy(tl, Syncobj_Timeline_Request.Destroy)
	_ = wl_display_flush(w.backend.display)
}

@(private)
wb_dmabuf_present :: proc(data: rawptr, id: DMABUF_Buffer, active_w, active_h: i32, damage: []Damage_Rect, sync: Sync_Points = {}) -> Presenter_Result {
	w := cast(^WL_Window)data
	slot, _ := wb_dmabuf_find(w, id)
	if w == nil || slot == nil || !w.visible || !w.configured {return .Failed}
	if active_w <= 0 || active_h <= 0 || active_w > slot.width || active_h > slot.height {return .Failed}

	slot.busy = true
	wb_ack_configure(w)
	w.commit_count += 1
	if sync.acquire_timeline != 0 && sync.release_timeline != 0 && w.backend.syncobj_manager != nil {
		if w.syncobj_surface == nil {
			w.syncobj_surface = create_proxy(w.backend.syncobj_manager, Syncobj_Manager_Request.Get_Surface, &wp_linux_drm_syncobj_surface_v1_interface, {}, {o = w.surface})
		}
		acq_tl, _ := wb_dmabuf_find_timeline(w, sync.acquire_timeline)
		rel_tl, _ := wb_dmabuf_find_timeline(w, sync.release_timeline)
		if w.syncobj_surface != nil && acq_tl != nil && rel_tl != nil {
			send(w.syncobj_surface, Syncobj_Surface_Request.Set_Acquire_Point,
				{o = acq_tl}, {u = u32(sync.acquire_point >> 32)}, {u = u32(sync.acquire_point & 0xffffffff)})
			send(w.syncobj_surface, Syncobj_Surface_Request.Set_Release_Point,
				{o = rel_tl}, {u = u32(sync.release_point >> 32)}, {u = u32(sync.release_point & 0xffffffff)})
		}
	} else if w.syncobj_surface != nil {
		// Detach explicit syncobj surface when switching live from an explicit-sync GPU (e.g. RADV iGPU)
		// to an implicit-sync GPU (e.g. NVIDIA proprietary dGPU), otherwise KWin rejects the commit.
		destroy_proxy(w.syncobj_surface, Syncobj_Surface_Request.Destroy)
		w.syncobj_surface = nil
	}
	if w.viewport != nil {
		if wl_proxy_get_version(w.surface) >= 3 {send(w.surface, Surface_Request.Set_Buffer_Scale, {i = 1})}
		if active_w < slot.width || active_h < slot.height {
			send(w.viewport, Viewport_Request.Set_Source, {i = 0}, {i = 0}, {i = active_w << 8}, {i = active_h << 8})
		} else {
			send(w.viewport, Viewport_Request.Set_Source, {i = -256}, {i = -256}, {i = -256}, {i = -256})
		}
		send(w.viewport, Viewport_Request.Set_Destination, {i = w.width}, {i = w.height})
	} else if wl_proxy_get_version(w.surface) >= 3 {
		send(w.surface, Surface_Request.Set_Buffer_Scale, {i = w.scale})
	}
	send(w.surface, Surface_Request.Attach, {o = slot.handle}, {i = 0}, {i = 0})
	if wl_proxy_get_version(w.surface) >= 4 {
		sent_any := false
		for r in damage {
			l := clamp(i32(r.left), 0, active_w)
			t := clamp(i32(r.top), 0, active_h)
			ri := clamp(i32(r.right), l, active_w)
			b := clamp(i32(r.bottom), t, active_h)
			if l < ri && t < b {
				send(w.surface, Surface_Request.Damage_Buffer, {i = l}, {i = t}, {i = ri - l}, {i = b - t})
				sent_any = true
			}
		}
		if !sent_any {
			send(w.surface, Surface_Request.Damage_Buffer, {i = 0}, {i = 0}, {i = active_w}, {i = active_h})
		}
	} else {
		send(w.surface, Surface_Request.Damage, {i = 0}, {i = 0}, {i = w.width}, {i = w.height})
	}
	send(w.surface, Surface_Request.Commit)
	_ = wl_display_flush(w.backend.display)
	return .Presented
}


// -----------------------------------------------------------------------------
// Relative Pointer + Pointer Lock (zwp_relative_pointer_v1 + zwp_pointer_constraints_v1)
// -----------------------------------------------------------------------------

@(private)
wb_rel_pointer_motion :: proc "c" (data: rawptr, _: Proxy, utime_hi, utime_lo: u32, dx, dy, dx_unaccel, dy_unaccel: i32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	win := wb.locked_window != INVALID_WINDOW ? wb.locked_window : wb.pointer_focus
	if win == INVALID_WINDOW {return}
	ts_us := (u64(utime_hi) << 32) | u64(utime_lo)
	wb_emit(wb, Event{
		window       = win,
		timestamp_ns = ts_us * 1000,
		payload      = Event_Pointer_Relative{
			dx         = wl_fixed_to_f32(dx),
			dy         = wl_fixed_to_f32(dy),
			dx_unaccel = wl_fixed_to_f32(dx_unaccel),
			dy_unaccel = wl_fixed_to_f32(dy_unaccel),
		},
	})
}

@(private)
wb_rel_pointer_listener := struct {
	relative_motion: proc "c" (rawptr, Proxy, u32, u32, i32, i32, i32, i32),
}{wb_rel_pointer_motion}

@(private)
wb_locked_ptr_locked :: proc "c" (data: rawptr, _: Proxy) {
	wb := cast(^Wayland_Backend)data
	if wb != nil {wb.pointer_locked = true}
}

@(private)
wb_locked_ptr_unlocked :: proc "c" (data: rawptr, _: Proxy) {
	wb := cast(^Wayland_Backend)data
	if wb != nil {wb.pointer_locked = false}
}

@(private)
wb_locked_pointer_listener := struct {
	locked:   proc "c" (rawptr, Proxy),
	unlocked: proc "c" (rawptr, Proxy),
}{wb_locked_ptr_locked, wb_locked_ptr_unlocked}

@(private)
wb_set_pointer_lock :: proc(data: rawptr, handle: Window_Handle, locked: bool) -> bool {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return false}
	if !locked {
		if wb.locked_pointer != nil {
			destroy_proxy(wb.locked_pointer, Locked_Ptr_Request.Destroy)
			wb.locked_pointer = nil
		}
		if wb.rel_pointer != nil {
			destroy_proxy(wb.rel_pointer, Rel_Ptr_Request.Destroy)
			wb.rel_pointer = nil
		}
		wb.pointer_locked = false
		wb.locked_window = INVALID_WINDOW
		if wb.display != nil {_ = wl_display_flush(wb.display)}
		return true
	}
	if wb.ptr_constraints == nil || wb.pointer == nil {return false}
	w := wb_find_window(wb, handle)
	if w == nil || w.surface == nil {return false}
	if wb.locked_pointer != nil {
		destroy_proxy(wb.locked_pointer, Locked_Ptr_Request.Destroy)
		wb.locked_pointer = nil
	}
	// lifetime = 2 (persistent)
	wb.locked_pointer = create_proxy(
		wb.ptr_constraints, Ptr_Constraints_Request.Lock_Pointer, &zwp_locked_pointer_v1_interface,
		{}, {o = w.surface}, {o = wb.pointer}, {o = nil}, {u = 2},
	)
	if wb.locked_pointer == nil {return false}
	_ = wl_proxy_add_listener(wb.locked_pointer, &wb_locked_pointer_listener, wb)
	if wb.rel_ptr_manager != nil && wb.rel_pointer == nil {
		wb.rel_pointer = create_proxy(
			wb.rel_ptr_manager, Rel_Ptr_Mgr_Request.Get_Relative_Pointer, &zwp_relative_pointer_v1_interface,
			{}, {o = wb.pointer},
		)
		if wb.rel_pointer != nil {
			_ = wl_proxy_add_listener(wb.rel_pointer, &wb_rel_pointer_listener, wb)
		}
	}
	wb.locked_window = handle
	wb.pointer_locked = true
	if wb.display != nil {_ = wl_display_flush(wb.display)}
	return true
}

// -----------------------------------------------------------------------------
// Tablet / Pen Stylus (zwp_tablet_v2)
// -----------------------------------------------------------------------------

@(private)
wb_tablet_tool_noop_u :: proc "c" (_: rawptr, _: Proxy, _: u32) {}
@(private)
wb_tablet_tool_noop_uu :: proc "c" (_: rawptr, _: Proxy, _: u32, _: u32) {}
@(private)
wb_tablet_tool_noop_f :: proc "c" (_: rawptr, _: Proxy, _: i32) {}
@(private)
wb_tablet_tool_noop_fi :: proc "c" (_: rawptr, _: Proxy, _: i32, _: i32) {}
@(private)
wb_tablet_tool_noop :: proc "c" (_: rawptr, _: Proxy) {}

@(private)
wb_tablet_tool_removed :: proc "c" (data: rawptr, tool: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	for tt, i in wb.tablet_tools {
		if tt == tool {
			ordered_remove(&wb.tablet_tools, i)
			break
		}
	}
	destroy_proxy(tool, Tablet_Tool_Request.Destroy)
}

@(private)
wb_tablet_tool_proximity_in :: proc "c" (data: rawptr, _: Proxy, serial: u32, _: Proxy, surface: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	wb.last_input_serial = serial
	if w := wb_find_window_by_surface(wb, surface); w != nil {
		wb.pen_window = w.handle
		wb_emit(wb, Event{window = w.handle, payload = Event_Pointer_Enter{x = wb.pen_x, y = wb.pen_y, kind = .Pen}})
	}
}

@(private)
wb_tablet_tool_proximity_out :: proc "c" (data: rawptr, _: Proxy) {
	wb := cast(^Wayland_Backend)data
	if wb != nil {wb.pen_prox_out = true}
}

@(private)
wb_tablet_tool_down :: proc "c" (data: rawptr, _: Proxy, serial: u32) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	wb.last_input_serial = serial
	wb.pen_down = true
	wb.pen_down_edge = true
}

@(private)
wb_tablet_tool_up :: proc "c" (data: rawptr, _: Proxy) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	wb.pen_down = false
	wb.pen_up_edge = true
}

@(private)
wb_tablet_tool_motion :: proc "c" (data: rawptr, _: Proxy, sx, sy: i32) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	wb.pen_x = wl_fixed_to_f32(sx)
	wb.pen_y = wl_fixed_to_f32(sy)
	wb.pen_dirty = true
}

@(private)
wb_tablet_tool_pressure :: proc "c" (data: rawptr, _: Proxy, pressure: u32) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	wb.pen_pressure = clamp(f32(pressure) / 65535.0, 0, 1)
	wb.pen_dirty = true
}

@(private)
wb_tablet_tool_tilt :: proc "c" (data: rawptr, _: Proxy, tx, ty: i32) {
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	wb.pen_tilt_x = wl_fixed_to_f32(tx)
	wb.pen_tilt_y = wl_fixed_to_f32(ty)
	wb.pen_dirty = true
}

@(private)
wb_tablet_tool_button :: proc "c" (data: rawptr, _: Proxy, serial, button, state: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil || wb.pen_window == INVALID_WINDOW {return}
	wb.last_input_serial = serial
	// BTN_STYLUS (0x14b) -> Right, BTN_STYLUS2 (0x14c) -> Middle
	btn: Mouse_Button = button == 0x14c ? .Middle : .Right
	wb_emit(wb, Event{
		window  = wb.pen_window,
		payload = Event_Pointer_Button{
			x = wb.pen_x, y = wb.pen_y,
			button = btn, mods = wb.modifiers,
			pressed = state != 0, clicks = 1, kind = .Pen,
		},
	})
}

@(private)
wb_tablet_tool_frame :: proc "c" (data: rawptr, _: Proxy, time_ms: u32) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil {return}
	win := wb.pen_window
	ts := u64(time_ms) * 1_000_000
	if win != INVALID_WINDOW {
		if wb.pen_dirty {
			wb.pen_dirty = false
			wb_emit(wb, Event{
				window       = win,
				timestamp_ns = ts,
				payload      = Event_Pointer_Move{
					x = wb.pen_x, y = wb.pen_y, kind = .Pen,
					left_down = wb.pen_down,
					pressure  = wb.pen_pressure,
					tilt_x    = wb.pen_tilt_x,
					tilt_y    = wb.pen_tilt_y,
				},
			})
		}
		if wb.pen_down_edge {
			wb.pen_down_edge = false
			wb_emit(wb, Event{
				window       = win,
				timestamp_ns = ts,
				payload      = Event_Pointer_Button{
					x = wb.pen_x, y = wb.pen_y, button = .Left,
					mods = wb.modifiers, pressed = true, clicks = 1, kind = .Pen,
				},
			})
		}
		if wb.pen_up_edge {
			wb.pen_up_edge = false
			wb_emit(wb, Event{
				window       = win,
				timestamp_ns = ts,
				payload      = Event_Pointer_Button{
					x = wb.pen_x, y = wb.pen_y, button = .Left,
					mods = wb.modifiers, pressed = false, clicks = 1, kind = .Pen,
				},
			})
		}
		if wb.pen_prox_out {
			wb.pen_prox_out = false
			wb.pen_window = INVALID_WINDOW
			wb.pen_pressure = 0
			wb.pen_down = false
			wb_emit(wb, Event{window = win, timestamp_ns = ts, payload = Event_Pointer_Leave{kind = .Pen}})
		}
	} else {
		wb.pen_dirty = false
		wb.pen_down_edge = false
		wb.pen_up_edge = false
		wb.pen_prox_out = false
	}
}

@(private)
wb_tablet_tool_listener := struct {
	type:              proc "c" (rawptr, Proxy, u32),
	hardware_serial:   proc "c" (rawptr, Proxy, u32, u32),
	hardware_id_wacom: proc "c" (rawptr, Proxy, u32, u32),
	capability:        proc "c" (rawptr, Proxy, u32),
	done:              proc "c" (rawptr, Proxy),
	removed:           proc "c" (rawptr, Proxy),
	proximity_in:      proc "c" (rawptr, Proxy, u32, Proxy, Proxy),
	proximity_out:     proc "c" (rawptr, Proxy),
	down:              proc "c" (rawptr, Proxy, u32),
	up:                proc "c" (rawptr, Proxy),
	motion:            proc "c" (rawptr, Proxy, i32, i32),
	pressure:          proc "c" (rawptr, Proxy, u32),
	distance:          proc "c" (rawptr, Proxy, u32),
	tilt:              proc "c" (rawptr, Proxy, i32, i32),
	rotation:          proc "c" (rawptr, Proxy, i32),
	slider:            proc "c" (rawptr, Proxy, i32),
	wheel:             proc "c" (rawptr, Proxy, i32, i32),
	button:            proc "c" (rawptr, Proxy, u32, u32, u32),
	frame:             proc "c" (rawptr, Proxy, u32),
}{
	wb_tablet_tool_noop_u,
	wb_tablet_tool_noop_uu,
	wb_tablet_tool_noop_uu,
	wb_tablet_tool_noop_u,
	wb_tablet_tool_noop,
	wb_tablet_tool_removed,
	wb_tablet_tool_proximity_in,
	wb_tablet_tool_proximity_out,
	wb_tablet_tool_down,
	wb_tablet_tool_up,
	wb_tablet_tool_motion,
	wb_tablet_tool_pressure,
	wb_tablet_tool_noop_u,
	wb_tablet_tool_tilt,
	wb_tablet_tool_noop_f,
	wb_tablet_tool_noop_f,
	wb_tablet_tool_noop_fi,
	wb_tablet_tool_button,
	wb_tablet_tool_frame,
}

@(private)
wb_tablet_seat_tablet_added :: proc "c" (_: rawptr, _: Proxy, tablet: Proxy) {
	context = runtime.default_context()
	if tablet != nil {destroy_proxy(tablet, u32(0))}
}

@(private)
wb_tablet_seat_tool_added :: proc "c" (data: rawptr, _: Proxy, tool: Proxy) {
	context = runtime.default_context()
	wb := cast(^Wayland_Backend)data
	if wb == nil || tool == nil {return}
	_ = wl_proxy_add_listener(tool, &wb_tablet_tool_listener, wb)
	append(&wb.tablet_tools, tool)
}

@(private)
wb_tablet_seat_pad_added :: proc "c" (_: rawptr, _: Proxy, pad: Proxy) {
	context = runtime.default_context()
	if pad != nil {destroy_proxy(pad, u32(0))}
}

@(private)
wb_tablet_seat_listener := struct {
	tablet_added: proc "c" (rawptr, Proxy, Proxy),
	tool_added:   proc "c" (rawptr, Proxy, Proxy),
	pad_added:    proc "c" (rawptr, Proxy, Proxy),
}{wb_tablet_seat_tablet_added, wb_tablet_seat_tool_added, wb_tablet_seat_pad_added}

} // when ODIN_PLATFORM_SUBTARGET != .Android
