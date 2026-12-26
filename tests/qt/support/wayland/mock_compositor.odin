// Copyright (C) 2026 Sati contributors.
// SPDX-License-Identifier: GPL-3.0-only
// Deterministic in-process Wayland wire-protocol mock compositor for
// testing Sati's production Wayland client against Qt's wayland/ suites.

package mock_wayland

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:thread"
import "core:time"

Object_Kind :: enum u8 {
	None,
	Display,
	Registry,
	Compositor,
	Shm,
	Shm_Pool,
	Buffer,
	Surface,
	Region,
	Seat,
	Pointer,
	Keyboard,
	Touch,
	Xdg_Wm_Base,
	Xdg_Surface,
	Xdg_Toplevel,
	Fractional_Scale_Mgr,
	Fractional_Scale,
	Viewporter,
	Viewport,
	Decoration_Mgr,
	Toplevel_Decoration,
	Cursor_Shape_Mgr,
	Cursor_Shape_Device,
	Data_Device_Mgr,
	Data_Device,
	Data_Source,
	Primary_Sel_Mgr,
	Primary_Sel_Device,
	Text_Input_Mgr,
	Text_Input,
	Output,
	Xdg_Output_Mgr,
	Xdg_Output,
}

Buffer_Info :: struct {
	id:     u32,
	width:  i32,
	height: i32,
	stride: i32,
	format: u32,
}

Surface_State :: struct {
	id:                u32,
	destroyed:         bool,
	pending_buffer:    u32,
	has_pending_buf:   bool,
	committed_buffer:  u32,
	committed_width:   i32,
	committed_height:  i32,
	commit_count:      int,
	buffer_commits:    int,
	frame_callbacks:   [dynamic]u32,
}

Cursor_Set_Call :: struct {
	serial:  u32,
	surface: u32,
	hot_x:   i32,
	hot_y:   i32,
}

Cursor_Shape_Call :: struct {
	serial: u32,
	shape:  u32,
}

Config :: struct {
	seat_capabilities:    u32, // 1=pointer, 2=keyboard, 4=touch
	seat_version:         u32,
	auto_configure:       bool,
	auto_frame_callback:  bool,
	enable_scaling:       bool,
	enable_decoration:    bool,
	enable_cursor_shape:  bool,
	enable_data_device:   bool,
	enable_primary_sel:   bool,
	enable_text_input:    bool,
	enable_output:        bool,
	enable_xdg_output:    bool,
}

DEFAULT_CONFIG :: Config{
	seat_capabilities   = 1 | 2 | 4,
	seat_version        = 8,
	auto_configure      = true,
	auto_frame_callback = true,
	enable_scaling      = true,
	enable_decoration   = true,
	enable_cursor_shape = true,
	enable_data_device  = true,
	enable_primary_sel  = true,
	enable_text_input   = true,
	enable_output       = true,
	enable_xdg_output   = true,
}

Compositor :: struct {
	allocator:       mem.Allocator,
	cfg:             Config,
	socket_path:     string,
	socket_name:     string,
	prev_wl_display: string,
	had_wl_display:  bool,
	listen_fd:       posix.FD,
	client_fd:       posix.FD,
	stop_flag:       bool,
	worker:          ^thread.Thread,

	mu:              sync.Mutex,
	serial:          u32,
	objects:         map[u32]Object_Kind,
	buffers:         map[u32]Buffer_Info,
	surfaces:        map[u32]^Surface_State,
	xdg_to_surface:  map[u32]u32,
	top_to_xdg:      map[u32]u32,

	// Recorded protocol observations
	seat_binds:        int,
	seat_bound_ver:    u32,
	seat_id:           u32,
	pointer_binds:     int,
	pointer_id:        u32,
	keyboard_binds:    int,
	keyboard_id:       u32,
	touch_binds:       int,
	touch_id:          u32,
	wm_base_id:        u32,
	last_surface_id:   u32,
	last_xdg_surf_id:  u32,
	last_toplevel_id:  u32,
	acked_serials:        [dynamic]u32,
	pong_serials:         [dynamic]u32,
	cursor_sets:          [dynamic]Cursor_Set_Call,
	cursor_shape_calls:   [dynamic]Cursor_Shape_Call,
	fractional_scale_id:  u32,
	viewport_id:          u32,
	viewport_dest_w:      i32,
	viewport_dest_h:      i32,
	decoration_id:        u32,
	decoration_req_mode:  u32,
	decoration_unset:     bool,
	cursor_shape_dev_id:  u32,
	data_device_id:       u32,
	data_source_count:    int,
	selection_set_count:  int,
	primary_device_id:    u32,
	text_input_id:        u32,
	registry_id:          u32,
	output_id:            u32,
	output_bound_ver:     u32,
	output_released:      bool,
	xdg_output_mgr_ver:   u32,
	xdg_output_id:        u32,
	auto_configured:      map[u32]bool,
	recv_buf:             [dynamic]u8,
}

@(private)
next_sock_seq: u32

start :: proc(cfg: Config = DEFAULT_CONFIG, allocator := context.allocator) -> (^Compositor, bool) {
	c := new(Compositor, allocator)
	c.allocator = allocator
	c.cfg = cfg
	c.listen_fd = -1
	c.client_fd = -1
	c.objects = make(map[u32]Object_Kind, 64, allocator)
	c.buffers = make(map[u32]Buffer_Info, 32, allocator)
	c.surfaces = make(map[u32]^Surface_State, 16, allocator)
	c.xdg_to_surface = make(map[u32]u32, 16, allocator)
	c.top_to_xdg = make(map[u32]u32, 16, allocator)
	c.acked_serials = make([dynamic]u32, 0, 16, allocator)
	c.pong_serials = make([dynamic]u32, 0, 16, allocator)
	c.cursor_sets = make([dynamic]Cursor_Set_Call, 0, 16, allocator)
	c.cursor_shape_calls = make([dynamic]Cursor_Shape_Call, 0, 16, allocator)
	c.auto_configured = make(map[u32]bool, 16, allocator)
	c.recv_buf = make([dynamic]u8, 0, 4096, allocator)
	c.objects[1] = .Display

	runtime_dir, has_rt := os.lookup_env("XDG_RUNTIME_DIR", allocator)
	defer if has_rt {delete(runtime_dir, allocator)}
	if !has_rt || len(runtime_dir) == 0 {
		runtime_dir = "/tmp"
	}

	seq := sync.atomic_add(&next_sock_seq, 1)
	pid := posix.getpid()
	c.socket_name = fmt.aprintf("sati-qt-mock-wl-%d-%d", pid, seq, allocator = allocator)
	c.socket_path = fmt.aprintf("%s/%s", runtime_dir, c.socket_name, allocator = allocator)

	c_path := strings.clone_to_cstring(c.socket_path, allocator)
	defer delete(c_path, allocator)
	_ = posix.unlink(c_path)

	fd := posix.socket(.UNIX, .STREAM, posix.Protocol(0))
	if fd < 0 {
		destroy(c)
		return nil, false
	}
	c.listen_fd = fd

	addr: posix.sockaddr_un
	addr.sun_family = .UNIX
	if len(c.socket_path) >= len(addr.sun_path) {
		destroy(c)
		return nil, false
	}
	mem.copy(&addr.sun_path[0], raw_data(c.socket_path), len(c.socket_path))

	if posix.bind(fd, cast(^posix.sockaddr)&addr, size_of(addr)) != .OK {
		destroy(c)
		return nil, false
	}
	if posix.listen(fd, 4) != .OK {
		destroy(c)
		return nil, false
	}

	if prev, ok := os.lookup_env("WAYLAND_DISPLAY", allocator); ok {
		c.prev_wl_display = prev
		c.had_wl_display = true
	}
	c_name := strings.clone_to_cstring(c.socket_name, allocator)
	defer delete(c_name, allocator)
	_ = posix.setenv("WAYLAND_DISPLAY", c_name, true)

	c.worker = thread.create_and_start_with_poly_data(c, server_thread_proc, context)
	return c, true
}

destroy :: proc(c: ^Compositor) {
	if c == nil {return}
	sync.mutex_lock(&c.mu)
	c.stop_flag = true
	cfd := c.client_fd
	lfd := c.listen_fd
	sync.mutex_unlock(&c.mu)

	if cfd >= 0 {_ = posix.shutdown(cfd, .RDWR)}
	if lfd >= 0 {_ = posix.shutdown(lfd, .RDWR)}
	if c.worker != nil {
		thread.join(c.worker)
		thread.destroy(c.worker)
		c.worker = nil
	}
	if c.client_fd >= 0 {_ = posix.close(c.client_fd); c.client_fd = -1}
	if c.listen_fd >= 0 {_ = posix.close(c.listen_fd); c.listen_fd = -1}

	if len(c.socket_path) > 0 {
		c_path := strings.clone_to_cstring(c.socket_path, c.allocator)
		_ = posix.unlink(c_path)
		delete(c_path, c.allocator)
	}
	if c.had_wl_display {
		c_prev := strings.clone_to_cstring(c.prev_wl_display, c.allocator)
		_ = posix.setenv("WAYLAND_DISPLAY", c_prev, true)
		delete(c_prev, c.allocator)
		delete(c.prev_wl_display, c.allocator)
	} else {
		_ = posix.unsetenv("WAYLAND_DISPLAY")
	}

	for _, s in c.surfaces {
		delete(s.frame_callbacks)
		free(s, c.allocator)
	}
	delete(c.surfaces)
	delete(c.objects)
	delete(c.buffers)
	delete(c.xdg_to_surface)
	delete(c.top_to_xdg)
	delete(c.acked_serials)
	delete(c.pong_serials)
	delete(c.cursor_sets)
	delete(c.cursor_shape_calls)
	delete(c.auto_configured)
	delete(c.recv_buf)
	delete(c.socket_path, c.allocator)
	delete(c.socket_name, c.allocator)
	free(c, c.allocator)
}

@(private)
server_thread_proc :: proc(c: ^Compositor) {
	for {
		sync.mutex_lock(&c.mu)
		stopping := c.stop_flag
		lfd := c.listen_fd
		sync.mutex_unlock(&c.mu)
		if stopping || lfd < 0 {return}

		pfd := posix.pollfd{fd = lfd, events = {.IN}}
		if posix.poll(&pfd, 1, 20) <= 0 {continue}
		cfd := posix.accept(lfd, nil, nil)
		if cfd < 0 {continue}

		sync.mutex_lock(&c.mu)
		c.client_fd = cfd
		clear(&c.recv_buf)
		sync.mutex_unlock(&c.mu)

		serve_client(c, cfd)

		sync.mutex_lock(&c.mu)
		_ = posix.close(cfd)
		c.client_fd = -1
		sync.mutex_unlock(&c.mu)
	}
}

@(private)
serve_client :: proc(c: ^Compositor, cfd: posix.FD) {
	buf: [4096]u8
	cmsg_buf: [256]u8
	for {
		sync.mutex_lock(&c.mu)
		stopping := c.stop_flag
		sync.mutex_unlock(&c.mu)
		if stopping {return}

		pfd := posix.pollfd{fd = cfd, events = {.IN}}
		pr := posix.poll(&pfd, 1, 10)
		if pr == 0 {continue}
		if pr < 0 {return}

		iov := posix.iovec{iov_base = &buf[0], iov_len = len(buf)}
		msg := posix.msghdr{
			msg_iov        = &iov,
			msg_iovlen     = 1,
			msg_control    = &cmsg_buf[0],
			msg_controllen = len(cmsg_buf),
		}
		n := posix.recvmsg(cfd, &msg, {})
		if n <= 0 {return}

		// Close any received SCM_RIGHTS fds immediately so we never leak descriptors.
		CMsg_Hdr :: struct {
			len:   uint,
			level: i32,
			type:  i32,
		}
		if uint(msg.msg_controllen) >= size_of(CMsg_Hdr) {
			offset: uint = 0
			for offset + size_of(CMsg_Hdr) <= uint(msg.msg_controllen) {
				hdr := cast(^CMsg_Hdr)(&cmsg_buf[offset])
				if hdr.len < size_of(CMsg_Hdr) {break}
				if hdr.level == i32(posix.SOL_SOCKET) && hdr.type == 1 { // SCM_RIGHTS
					data_off := offset + ((size_of(CMsg_Hdr) + size_of(uint) - 1) &~ (size_of(uint) - 1))
					data_end := offset + hdr.len
					for p := data_off; p + size_of(posix.FD) <= data_end; p += size_of(posix.FD) {
						rfd := (cast(^posix.FD)(&cmsg_buf[p]))^
						if rfd >= 0 {_ = posix.close(rfd)}
					}
				}
				step := (hdr.len + size_of(uint) - 1) &~ (size_of(uint) - 1)
				if step == 0 {break}
				offset += step
			}
		}

		sync.mutex_lock(&c.mu)
		append(&c.recv_buf, ..buf[:n])
		process_messages_locked(c)
		sync.mutex_unlock(&c.mu)
	}
}

@(private)
read_u32 :: proc(b: []u8, off: int) -> u32 {
	return u32(b[off]) | (u32(b[off+1]) << 8) | (u32(b[off+2]) << 16) | (u32(b[off+3]) << 24)
}

@(private)
read_i32 :: proc(b: []u8, off: int) -> i32 {
	return i32(read_u32(b, off))
}

@(private)
read_str :: proc(b: []u8, off: int) -> (s: string, next_off: int) {
	if off + 4 > len(b) {return "", len(b)}
	slen := int(read_u32(b, off))
	padded := (slen + 3) &~ 3
	if off + 4 + padded > len(b) {return "", len(b)}
	n := slen > 0 ? slen - 1 : 0
	return string(b[off+4 : off+4+n]), off + 4 + padded
}

@(private)
write_u32 :: proc(out: ^[dynamic]u8, v: u32) {
	append(out, u8(v & 0xff), u8((v >> 8) & 0xff), u8((v >> 16) & 0xff), u8((v >> 24) & 0xff))
}

@(private)
write_str :: proc(out: ^[dynamic]u8, s: string) {
	slen := u32(len(s) + 1)
	write_u32(out, slen)
	append(out, ..transmute([]u8)s)
	append(out, 0)
	for (len(out) & 3) != 0 {append(out, 0)}
}

@(private)
send_msg_locked :: proc(c: ^Compositor, obj_id: u32, opcode: u16, payload: []u8) {
	if c.client_fd < 0 {return}
	total := u32(8 + len(payload))
	hdr: [8]u8
	hdr[0] = u8(obj_id & 0xff)
	hdr[1] = u8((obj_id >> 8) & 0xff)
	hdr[2] = u8((obj_id >> 16) & 0xff)
	hdr[3] = u8((obj_id >> 24) & 0xff)
	sz_op := (total << 16) | u32(opcode)
	hdr[4] = u8(sz_op & 0xff)
	hdr[5] = u8((sz_op >> 8) & 0xff)
	hdr[6] = u8((sz_op >> 16) & 0xff)
	hdr[7] = u8((sz_op >> 24) & 0xff)
	_ = posix.send(c.client_fd, &hdr[0], 8, {})
	if len(payload) > 0 {
		_ = posix.send(c.client_fd, raw_data(payload), len(payload), {})
	}
}

@(private)
send_global_locked :: proc(c: ^Compositor, reg_id: u32, name: u32, iface: string, ver: u32) {
	p := make([dynamic]u8, 0, 64, context.temp_allocator)
	write_u32(&p, name)
	write_str(&p, iface)
	write_u32(&p, ver)
	send_msg_locked(c, reg_id, 0, p[:]) // wl_registry.global
}

@(private)
send_delete_id_locked :: proc(c: ^Compositor, id: u32) {
	p: [4]u8 = {u8(id & 0xff), u8((id >> 8) & 0xff), u8((id >> 16) & 0xff), u8((id >> 24) & 0xff)}
	send_msg_locked(c, 1, 1, p[:]) // wl_display.delete_id
}

@(private)
send_callback_done_locked :: proc(c: ^Compositor, cb_id: u32, data: u32) {
	p: [4]u8 = {u8(data & 0xff), u8((data >> 8) & 0xff), u8((data >> 16) & 0xff), u8((data >> 24) & 0xff)}
	send_msg_locked(c, cb_id, 0, p[:]) // wl_callback.done
	send_delete_id_locked(c, cb_id)
}

@(private)
send_toplevel_configure_locked :: proc(c: ^Compositor, top_id: u32, w, h: i32, states: []u32) {
	p := make([dynamic]u8, 0, 32, context.temp_allocator)
	write_u32(&p, u32(w))
	write_u32(&p, u32(h))
	write_u32(&p, u32(len(states) * 4))
	for s in states {write_u32(&p, s)}
	send_msg_locked(c, top_id, 0, p[:]) // xdg_toplevel.configure
}

@(private)
send_xdg_surface_configure_locked :: proc(c: ^Compositor, xdg_id: u32, serial: u32) {
	p: [4]u8 = {u8(serial & 0xff), u8((serial >> 8) & 0xff), u8((serial >> 16) & 0xff), u8((serial >> 24) & 0xff)}
	send_msg_locked(c, xdg_id, 0, p[:]) // xdg_surface.configure
}

@(private)
process_messages_locked :: proc(c: ^Compositor) {
	pos := 0
	for pos + 8 <= len(c.recv_buf) {
		obj_id := read_u32(c.recv_buf[:], pos)
		sz_op := read_u32(c.recv_buf[:], pos + 4)
		msg_size := int(sz_op >> 16)
		opcode := u16(sz_op & 0xffff)
		if msg_size < 8 || pos + msg_size > len(c.recv_buf) {break}
		payload := c.recv_buf[pos+8 : pos+msg_size]
		handle_request_locked(c, obj_id, opcode, payload)
		pos += msg_size
	}
	if pos > 0 {
		remaining := len(c.recv_buf) - pos
		if remaining > 0 {
			mem.copy(&c.recv_buf[0], &c.recv_buf[pos], remaining)
		}
		resize(&c.recv_buf, remaining)
	}
}

@(private)
handle_request_locked :: proc(c: ^Compositor, obj_id: u32, opcode: u16, payload: []u8) {
	kind := c.objects[obj_id]
	switch kind {
	case .Display:
		switch opcode {
		case 0: // sync(callback)
			if len(payload) >= 4 {
				cb := read_u32(payload, 0)
				send_callback_done_locked(c, cb, 0)
			}
		case 1: // get_registry(registry)
			if len(payload) >= 4 {
				reg := read_u32(payload, 0)
				c.objects[reg] = .Registry
				c.registry_id = reg
				send_global_locked(c, reg, 1, "wl_compositor", 6)
				send_global_locked(c, reg, 2, "wl_shm", 1)
				send_global_locked(c, reg, 3, "xdg_wm_base", 6)
				if c.cfg.seat_version > 0 {
					send_global_locked(c, reg, 4, "wl_seat", c.cfg.seat_version)
				}
				if c.cfg.enable_scaling {
					send_global_locked(c, reg, 5, "wp_fractional_scale_manager_v1", 1)
					send_global_locked(c, reg, 6, "wp_viewporter", 1)
				}
				if c.cfg.enable_decoration {
					send_global_locked(c, reg, 7, "zxdg_decoration_manager_v1", 1)
				}
				if c.cfg.enable_cursor_shape {
					send_global_locked(c, reg, 8, "wp_cursor_shape_manager_v1", 1)
				}
				if c.cfg.enable_data_device {
					send_global_locked(c, reg, 9, "wl_data_device_manager", 3)
				}
				if c.cfg.enable_primary_sel {
					send_global_locked(c, reg, 10, "zwp_primary_selection_device_manager_v1", 1)
				}
				if c.cfg.enable_text_input {
					send_global_locked(c, reg, 11, "zwp_text_input_manager_v3", 1)
				}
				if c.cfg.enable_output {
					send_global_locked(c, reg, 12, "wl_output", 4)
				}
				if c.cfg.enable_xdg_output {
					send_global_locked(c, reg, 13, "zxdg_output_manager_v1", 3)
				}
			}
		}

	case .Registry:
		if opcode == 0 && len(payload) >= 12 { // bind(name, iface, ver, id)
			_ = read_u32(payload, 0)
			iface, off := read_str(payload, 4)
			if off + 8 <= len(payload) {
				ver := read_u32(payload, off)
				new_id := read_u32(payload, off + 4)
				switch iface {
				case "wl_compositor":
					c.objects[new_id] = .Compositor
				case "wl_shm":
					c.objects[new_id] = .Shm
					// Mandatory formats: ARGB8888 (0) and XRGB8888 (1).
					p0: [4]u8 = {0, 0, 0, 0}
					p1: [4]u8 = {1, 0, 0, 0}
					send_msg_locked(c, new_id, 0, p0[:])
					send_msg_locked(c, new_id, 0, p1[:])
				case "xdg_wm_base":
					c.objects[new_id] = .Xdg_Wm_Base
					c.wm_base_id = new_id
				case "wl_seat":
					c.objects[new_id] = .Seat
					c.seat_binds += 1
					c.seat_bound_ver = ver
					c.seat_id = new_id
					caps := c.cfg.seat_capabilities
					pc: [4]u8 = {u8(caps & 0xff), u8((caps >> 8) & 0xff), u8((caps >> 16) & 0xff), u8((caps >> 24) & 0xff)}
					send_msg_locked(c, new_id, 0, pc[:]) // capabilities
					pn := make([dynamic]u8, 0, 16, context.temp_allocator)
					write_str(&pn, "seat0")
					send_msg_locked(c, new_id, 1, pn[:]) // name
				case "wp_fractional_scale_manager_v1":
					c.objects[new_id] = .Fractional_Scale_Mgr
				case "wp_viewporter":
					c.objects[new_id] = .Viewporter
				case "zxdg_decoration_manager_v1":
					c.objects[new_id] = .Decoration_Mgr
				case "wp_cursor_shape_manager_v1":
					c.objects[new_id] = .Cursor_Shape_Mgr
				case "wl_data_device_manager":
					c.objects[new_id] = .Data_Device_Mgr
				case "zwp_primary_selection_device_manager_v1":
					c.objects[new_id] = .Primary_Sel_Mgr
				case "zwp_text_input_manager_v3":
					c.objects[new_id] = .Text_Input_Mgr
				case "wl_output":
					c.objects[new_id] = .Output
					c.output_id = new_id
					c.output_bound_ver = ver
					// Send mode (1920x1080@60Hz current=1), scale(1), done().
					pm := make([dynamic]u8, 0, 16, context.temp_allocator)
					write_u32(&pm, 1); write_u32(&pm, 1920); write_u32(&pm, 1080); write_u32(&pm, 60000)
					send_msg_locked(c, new_id, 1, pm[:]) // mode
					ps: [4]u8 = {1, 0, 0, 0}
					send_msg_locked(c, new_id, 3, ps[:]) // scale
					send_msg_locked(c, new_id, 2, nil)   // done
				case "zxdg_output_manager_v1":
					c.objects[new_id] = .Xdg_Output_Mgr
					c.xdg_output_mgr_ver = ver
				}
			}
		}

	case .Compositor:
		switch opcode {
		case 0: // create_surface
			if len(payload) >= 4 {
				sid := read_u32(payload, 0)
				c.objects[sid] = .Surface
				st := new(Surface_State, c.allocator)
				st.id = sid
				st.frame_callbacks = make([dynamic]u32, 0, 4, c.allocator)
				c.surfaces[sid] = st
				c.last_surface_id = sid
			}
		case 1: // create_region
			if len(payload) >= 4 {
				c.objects[read_u32(payload, 0)] = .Region
			}
		}

	case .Shm:
		if opcode == 0 && len(payload) >= 8 { // create_pool(id, size)
			pid := read_u32(payload, 0)
			c.objects[pid] = .Shm_Pool
		}

	case .Shm_Pool:
		switch opcode {
		case 0: // create_buffer(id, offset, width, height, stride, format)
			if len(payload) >= 24 {
				bid := read_u32(payload, 0)
				c.objects[bid] = .Buffer
				c.buffers[bid] = Buffer_Info{
					id     = bid,
					width  = read_i32(payload, 8),
					height = read_i32(payload, 12),
					stride = read_i32(payload, 16),
					format = read_u32(payload, 20),
				}
			}
		case 1: // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Buffer:
		if opcode == 0 { // destroy
			delete_key(&c.buffers, obj_id)
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Surface:
		st := c.surfaces[obj_id]
		switch opcode {
		case 0: // destroy
			if st != nil {st.destroyed = true}
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 1: // attach(buffer, x, y)
			if st != nil && len(payload) >= 12 {
				st.pending_buffer = read_u32(payload, 0)
				st.has_pending_buf = true
			}
		case 3: // frame(callback)
			if st != nil && len(payload) >= 4 {
				append(&st.frame_callbacks, read_u32(payload, 0))
			}
		case 6: // commit
			if st != nil {
				st.commit_count += 1
				if st.has_pending_buf {
					st.committed_buffer = st.pending_buffer
					st.has_pending_buf = false
					if b, ok := c.buffers[st.committed_buffer]; ok {
						st.committed_width = b.width
						st.committed_height = b.height
						st.buffer_commits += 1
						// Immediately release buffer so client shm ring doesn't stall.
						send_msg_locked(c, b.id, 0, nil)
					}
				}
				if c.cfg.auto_frame_callback && len(st.frame_callbacks) > 0 {
					for cb in st.frame_callbacks {
						send_callback_done_locked(c, cb, 0)
					}
					clear(&st.frame_callbacks)
				}
				// Auto-configure on initial empty commit if enabled.
				if c.cfg.auto_configure {
					for xdg_id, sid in c.xdg_to_surface {
						if sid == obj_id && !c.auto_configured[xdg_id] {
							c.auto_configured[xdg_id] = true
							for top_id, xid in c.top_to_xdg {
								if xid == xdg_id {
									send_toplevel_configure_locked(c, top_id, 0, 0, nil)
									break
								}
							}
							c.serial += 1
							send_xdg_surface_configure_locked(c, xdg_id, c.serial)
						}
					}
				}
			}
		}

	case .Seat:
		switch opcode {
		case 0: // get_pointer
			if len(payload) >= 4 {
				pid := read_u32(payload, 0)
				c.objects[pid] = .Pointer
				c.pointer_binds += 1
				c.pointer_id = pid
			}
		case 1: // get_keyboard
			if len(payload) >= 4 {
				kid := read_u32(payload, 0)
				c.objects[kid] = .Keyboard
				c.keyboard_binds += 1
				c.keyboard_id = kid
			}
		case 2: // get_touch
			if len(payload) >= 4 {
				tid := read_u32(payload, 0)
				c.objects[tid] = .Touch
				c.touch_binds += 1
				c.touch_id = tid
			}
		case 3: // release
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Pointer:
		switch opcode {
		case 0: // set_cursor(serial, surface, hot_x, hot_y)
			if len(payload) >= 16 {
				append(&c.cursor_sets, Cursor_Set_Call{
					serial  = read_u32(payload, 0),
					surface = read_u32(payload, 4),
					hot_x   = read_i32(payload, 8),
					hot_y   = read_i32(payload, 12),
				})
			}
		case 1: // release
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Keyboard, .Touch:
		if opcode == 0 { // release
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Xdg_Wm_Base:
		switch opcode {
		case 0: // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 2: // get_xdg_surface(id, surface)
			if len(payload) >= 8 {
				xid := read_u32(payload, 0)
				sid := read_u32(payload, 4)
				c.objects[xid] = .Xdg_Surface
				c.xdg_to_surface[xid] = sid
				c.last_xdg_surf_id = xid
			}
		case 3: // pong(serial)
			if len(payload) >= 4 {
				append(&c.pong_serials, read_u32(payload, 0))
			}
		}

	case .Xdg_Surface:
		switch opcode {
		case 0: // destroy
			delete_key(&c.xdg_to_surface, obj_id)
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 1: // get_toplevel(id)
			if len(payload) >= 4 {
				tid := read_u32(payload, 0)
				c.objects[tid] = .Xdg_Toplevel
				c.top_to_xdg[tid] = obj_id
				c.last_toplevel_id = tid
			}
		case 4: // ack_configure(serial)
			if len(payload) >= 4 {
				append(&c.acked_serials, read_u32(payload, 0))
			}
		}

	case .Xdg_Toplevel:
		if opcode == 0 { // destroy
			delete_key(&c.top_to_xdg, obj_id)
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Fractional_Scale_Mgr:
		if opcode == 1 && len(payload) >= 8 { // get_fractional_scale(id, surface)
			fid := read_u32(payload, 0)
			c.objects[fid] = .Fractional_Scale
			c.fractional_scale_id = fid
		}

	case .Fractional_Scale:
		if opcode == 0 {
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Viewporter:
		if opcode == 1 && len(payload) >= 8 { // get_viewport(id, surface)
			vid := read_u32(payload, 0)
			c.objects[vid] = .Viewport
			c.viewport_id = vid
		}

	case .Viewport:
		switch opcode {
		case 0: // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 2: // set_destination(w, h)
			if len(payload) >= 8 {
				c.viewport_dest_w = read_i32(payload, 0)
				c.viewport_dest_h = read_i32(payload, 4)
			}
		}

	case .Decoration_Mgr:
		if opcode == 1 && len(payload) >= 8 { // get_toplevel_decoration(id, toplevel)
			did := read_u32(payload, 0)
			c.objects[did] = .Toplevel_Decoration
			c.decoration_id = did
			// Send server-side decoration mode (2) by default.
			p: [4]u8 = {2, 0, 0, 0}
			send_msg_locked(c, did, 0, p[:]) // configure(server_side=2)
		}

	case .Toplevel_Decoration:
		switch opcode {
		case 0: // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 1: // set_mode(mode)
			if len(payload) >= 4 {
				c.decoration_req_mode = read_u32(payload, 0)
				c.decoration_unset = false
			}
		case 2: // unset_mode
			c.decoration_unset = true
			c.decoration_req_mode = 0
		}

	case .Cursor_Shape_Mgr:
		if opcode == 1 && len(payload) >= 8 { // get_pointer(id, pointer)
			cid := read_u32(payload, 0)
			c.objects[cid] = .Cursor_Shape_Device
			c.cursor_shape_dev_id = cid
		}

	case .Cursor_Shape_Device:
		switch opcode {
		case 0: // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 1: // set_shape(serial, shape)
			if len(payload) >= 8 {
				append(&c.cursor_shape_calls, Cursor_Shape_Call{
					serial = read_u32(payload, 0),
					shape  = read_u32(payload, 4),
				})
			}
		}

	case .Data_Device_Mgr:
		switch opcode {
		case 0: // create_data_source(id)
			if len(payload) >= 4 {
				dsid := read_u32(payload, 0)
				c.objects[dsid] = .Data_Source
				c.data_source_count += 1
			}
		case 1: // get_data_device(id, seat)
			if len(payload) >= 8 {
				ddid := read_u32(payload, 0)
				c.objects[ddid] = .Data_Device
				c.data_device_id = ddid
			}
		}

	case .Data_Device:
		switch opcode {
		case 1: // set_selection(source, serial)
			c.selection_set_count += 1
		case 2: // release
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Data_Source:
		if opcode == 1 { // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Primary_Sel_Mgr:
		if opcode == 1 && len(payload) >= 8 { // get_device(id, seat)
			pdid := read_u32(payload, 0)
			c.objects[pdid] = .Primary_Sel_Device
			c.primary_device_id = pdid
		}

	case .Primary_Sel_Device:
		if opcode == 1 { // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Text_Input_Mgr:
		if opcode == 1 && len(payload) >= 8 { // get_text_input(id, seat)
			tid := read_u32(payload, 0)
			c.objects[tid] = .Text_Input
			c.text_input_id = tid
		}

	case .Text_Input:
		if opcode == 0 { // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Output:
		if opcode == 0 { // release
			c.output_released = true
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Xdg_Output_Mgr:
		switch opcode {
		case 0: // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		case 1: // get_xdg_output(id, output)
			if len(payload) >= 8 {
				xoid := read_u32(payload, 0)
				c.objects[xoid] = .Xdg_Output
				c.xdg_output_id = xoid
				ppos: [8]u8 = {0, 0, 0, 0, 0, 0, 0, 0}
				send_msg_locked(c, xoid, 0, ppos[:]) // logical_position(0, 0)
				psz := make([dynamic]u8, 0, 8, context.temp_allocator)
				write_u32(&psz, 1920); write_u32(&psz, 1080)
				send_msg_locked(c, xoid, 1, psz[:]) // logical_size(1920, 1080)
				pn := make([dynamic]u8, 0, 16, context.temp_allocator)
				write_str(&pn, "MOCK-1")
				send_msg_locked(c, xoid, 3, pn[:]) // name
			}
		}

	case .Xdg_Output:
		if opcode == 0 { // destroy
			delete_key(&c.objects, obj_id)
			send_delete_id_locked(c, obj_id)
		}

	case .Region, .None:
	}
}

// --- Public compositor-side control helpers for tests ---

next_serial :: proc(c: ^Compositor) -> u32 {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	c.serial += 1
	return c.serial
}

send_ping :: proc(c: ^Compositor, serial: u32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.wm_base_id == 0 {return false}
	p: [4]u8 = {u8(serial & 0xff), u8((serial >> 8) & 0xff), u8((serial >> 16) & 0xff), u8((serial >> 24) & 0xff)}
	send_msg_locked(c, c.wm_base_id, 0, p[:]) // xdg_wm_base.ping
	return true
}

send_toplevel_configure :: proc(c: ^Compositor, w, h: i32, states: []u32 = nil) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.last_toplevel_id == 0 {return false}
	send_toplevel_configure_locked(c, c.last_toplevel_id, w, h, states)
	return true
}

send_xdg_surface_configure :: proc(c: ^Compositor, serial: u32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.last_xdg_surf_id == 0 {return false}
	send_xdg_surface_configure_locked(c, c.last_xdg_surf_id, serial)
	return true
}

send_complete_configure :: proc(c: ^Compositor, w, h: i32, states: []u32 = nil) -> (serial: u32, ok: bool) {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.last_toplevel_id == 0 || c.last_xdg_surf_id == 0 {return 0, false}
	send_toplevel_configure_locked(c, c.last_toplevel_id, w, h, states)
	c.serial += 1
	serial = c.serial
	send_xdg_surface_configure_locked(c, c.last_xdg_surf_id, serial)
	return serial, true
}

send_frame_callbacks :: proc(c: ^Compositor) -> int {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	st := c.surfaces[c.last_surface_id]
	if st == nil {return 0}
	n := len(st.frame_callbacks)
	for cb in st.frame_callbacks {
		send_callback_done_locked(c, cb, 0)
	}
	clear(&st.frame_callbacks)
	return n
}

send_pointer_enter :: proc(c: ^Compositor, sx, sy: f32) -> (serial: u32, ok: bool) {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.pointer_id == 0 || c.last_surface_id == 0 {return 0, false}
	c.serial += 1
	serial = c.serial
	p := make([dynamic]u8, 0, 16, context.temp_allocator)
	write_u32(&p, serial)
	write_u32(&p, c.last_surface_id)
	write_u32(&p, u32(i32(sx * 256)))
	write_u32(&p, u32(i32(sy * 256)))
	send_msg_locked(c, c.pointer_id, 0, p[:]) // wl_pointer.enter
	send_msg_locked(c, c.pointer_id, 5, nil)  // wl_pointer.frame
	return serial, true
}

send_preferred_scale :: proc(c: ^Compositor, scale_120: u32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.fractional_scale_id == 0 {return false}
	p: [4]u8 = {u8(scale_120 & 0xff), u8((scale_120 >> 8) & 0xff), u8((scale_120 >> 16) & 0xff), u8((scale_120 >> 24) & 0xff)}
	send_msg_locked(c, c.fractional_scale_id, 0, p[:]) // preferred_scale
	return true
}

send_touch_down :: proc(c: ^Compositor, touch_id: i32, x, y: f32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.touch_id == 0 || c.last_surface_id == 0 {return false}
	c.serial += 1
	p := make([dynamic]u8, 0, 24, context.temp_allocator)
	write_u32(&p, c.serial)
	write_u32(&p, 1) // time
	write_u32(&p, c.last_surface_id)
	write_u32(&p, u32(touch_id))
	write_u32(&p, u32(i32(x * 256)))
	write_u32(&p, u32(i32(y * 256)))
	send_msg_locked(c, c.touch_id, 0, p[:]) // wl_touch.down
	send_msg_locked(c, c.touch_id, 3, nil)  // wl_touch.frame
	return true
}

send_touch_up :: proc(c: ^Compositor, touch_id: i32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.touch_id == 0 {return false}
	c.serial += 1
	p := make([dynamic]u8, 0, 12, context.temp_allocator)
	write_u32(&p, c.serial)
	write_u32(&p, 2) // time
	write_u32(&p, u32(touch_id))
	send_msg_locked(c, c.touch_id, 1, p[:]) // wl_touch.up
	send_msg_locked(c, c.touch_id, 3, nil)  // wl_touch.frame
	return true
}

send_touch_cancel :: proc(c: ^Compositor) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.touch_id == 0 {return false}
	send_msg_locked(c, c.touch_id, 4, nil) // wl_touch.cancel
	return true
}

send_global_remove :: proc(c: ^Compositor, name: u32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.registry_id == 0 {return false}
	p: [4]u8 = {u8(name & 0xff), u8((name >> 8) & 0xff), u8((name >> 16) & 0xff), u8((name >> 24) & 0xff)}
	send_msg_locked(c, c.registry_id, 1, p[:]) // wl_registry.global_remove
	return true
}

send_configure_bounds :: proc(c: ^Compositor, w, h: i32) -> bool {
	sync.mutex_lock(&c.mu)
	defer sync.mutex_unlock(&c.mu)
	if c.last_toplevel_id == 0 {return false}
	p := make([dynamic]u8, 0, 8, context.temp_allocator)
	write_u32(&p, u32(w))
	write_u32(&p, u32(h))
	send_msg_locked(c, c.last_toplevel_id, 2, p[:]) // xdg_toplevel.configure_bounds
	return true
}

wait_until :: proc(timeout_ms: int, pred: proc(rawptr) -> bool, data: rawptr) -> bool {
	deadline := time.tick_add(time.tick_now(), time.Duration(timeout_ms) * time.Millisecond)
	for {
		if pred(data) {return true}
		if time.tick_since(deadline) >= 0 {return false}
		time.sleep(2 * time.Millisecond)
	}
}
