#+build linux
package platform

import "core:c"
import "core:mem"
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
	wl_display_dispatch :: proc "c" (display: Proxy) -> c.int ---
	wl_display_dispatch_pending :: proc "c" (display: Proxy) -> c.int ---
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
shell_surface_types := [?]^Interface{&xdg_surface_interface, &wl_surface_interface}
@(private)
xdg_toplevel_types := [?]^Interface{&xdg_toplevel_interface}
@(private)
decoration_types := [?]^Interface{&decoration_interface, &xdg_toplevel_interface}

@(private)
shell_requests := [?]Message{
	{"destroy", "", nil},
	{"create_positioner", "n", nil},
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
	{"get_popup", "n?oo", nil},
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
