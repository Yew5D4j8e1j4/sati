#+build linux
package sati

import "base:runtime"
import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:sys/linux"
import "core:thread"
import plat "platform"

when ODIN_PLATFORM_SUBTARGET != .Android {

@(private)
DBUS_BUS_SESSION :: c.int(0)
@(private)
DBUS_TYPE_INVALID :: c.int(0)
@(private)
DBUS_TYPE_BYTE :: c.int('y')
@(private)
DBUS_TYPE_BOOLEAN :: c.int('b')
@(private)
DBUS_TYPE_INT32 :: c.int('i')
@(private)
DBUS_TYPE_UINT32 :: c.int('u')
@(private)
DBUS_TYPE_DOUBLE :: c.int('d')
@(private)
DBUS_TYPE_STRING :: c.int('s')
@(private)
DBUS_TYPE_OBJECT_PATH :: c.int('o')
@(private)
DBUS_TYPE_ARRAY :: c.int('a')
@(private)
DBUS_TYPE_VARIANT :: c.int('v')
@(private)
DBUS_TYPE_STRUCT :: c.int('r')
@(private)
DBUS_TYPE_DICT_ENTRY :: c.int('e')

@(private)
DBus_Error :: struct {
	name:     cstring,
	message:  cstring,
	flags:    u32,
	_pad:     u32,
	padding1: rawptr,
}

@(private)
DBus_Message_Iter :: struct {
	_opaque: [16]rawptr,
}

@(private)
DBus_API :: struct {
	lib:                            dynlib.Library,
	loaded:                         bool,
	error_init:                     proc "c" (err: ^DBus_Error),
	error_free:                     proc "c" (err: ^DBus_Error),
	error_is_set:                   proc "c" (err: ^DBus_Error) -> u32,
	bus_get_private:                proc "c" (bus_type: c.int, err: ^DBus_Error) -> rawptr,
	bus_get_unique_name:            proc "c" (conn: rawptr) -> cstring,
	bus_request_name:               proc "c" (conn: rawptr, name: cstring, flags: u32, err: ^DBus_Error) -> c.int,
	bus_add_match:                  proc "c" (conn: rawptr, rule: cstring, err: ^DBus_Error),
	connection_close:               proc "c" (conn: rawptr),
	connection_unref:               proc "c" (conn: rawptr),
	connection_get_unix_fd:         proc "c" (conn: rawptr, fd: ^c.int) -> u32,
	connection_send:                proc "c" (conn: rawptr, msg: rawptr, serial: ^u32) -> u32,
	connection_send_with_reply_and_block: proc "c" (conn: rawptr, msg: rawptr, timeout_ms: c.int, err: ^DBus_Error) -> rawptr,
	connection_read_write:          proc "c" (conn: rawptr, timeout_ms: c.int) -> u32,
	connection_pop_message:         proc "c" (conn: rawptr) -> rawptr,
	connection_flush:               proc "c" (conn: rawptr),
	message_new_method_call:        proc "c" (dest, path, iface, method: cstring) -> rawptr,
	message_new_method_return:      proc "c" (call: rawptr) -> rawptr,
	message_new_error:              proc "c" (call: rawptr, name, message: cstring) -> rawptr,
	message_get_no_reply:           proc "c" (call: rawptr) -> u32,
	message_new_signal:             proc "c" (path, iface, name: cstring) -> rawptr,
	message_unref:                  proc "c" (msg: rawptr),
	message_is_signal:              proc "c" (msg: rawptr, iface, name: cstring) -> u32,
	message_is_method_call:         proc "c" (msg: rawptr, iface, method: cstring) -> u32,
	message_get_path:               proc "c" (msg: rawptr) -> cstring,
	message_iter_init:              proc "c" (msg: rawptr, iter: ^DBus_Message_Iter) -> u32,
	message_iter_init_append:       proc "c" (msg: rawptr, iter: ^DBus_Message_Iter),
	message_iter_get_arg_type:      proc "c" (iter: ^DBus_Message_Iter) -> c.int,
	message_iter_next:              proc "c" (iter: ^DBus_Message_Iter) -> u32,
	message_iter_recurse:           proc "c" (iter: ^DBus_Message_Iter, sub: ^DBus_Message_Iter),
	message_iter_get_basic:         proc "c" (iter: ^DBus_Message_Iter, value: rawptr),
	message_iter_append_basic:      proc "c" (iter: ^DBus_Message_Iter, type: c.int, value: rawptr) -> u32,
	message_iter_append_fixed_array: proc "c" (iter: ^DBus_Message_Iter, type: c.int, value: rawptr, count: c.int) -> u32,
	message_iter_open_container:    proc "c" (iter: ^DBus_Message_Iter, type: c.int, sig: cstring, sub: ^DBus_Message_Iter) -> u32,
	message_iter_close_container:   proc "c" (iter: ^DBus_Message_Iter, sub: ^DBus_Message_Iter) -> u32,
}

@(private)
portal_dbus_load :: proc(api: ^DBus_API) -> bool {
	lib, ok := dynlib.load_library("libdbus-1.so.3")
	if !ok {return false}
	api.lib = lib
	load_sym :: proc(lib: dynlib.Library, name: string, dst: ^$T) -> bool {
		p, found := dynlib.symbol_address(lib, name)
		if !found || p == nil {return false}
		dst^ = cast(T)p
		return true
	}
	ok_all := true
	ok_all = ok_all && load_sym(lib, "dbus_error_init", &api.error_init)
	ok_all = ok_all && load_sym(lib, "dbus_error_free", &api.error_free)
	ok_all = ok_all && load_sym(lib, "dbus_error_is_set", &api.error_is_set)
	ok_all = ok_all && load_sym(lib, "dbus_bus_get_private", &api.bus_get_private)
	ok_all = ok_all && load_sym(lib, "dbus_bus_get_unique_name", &api.bus_get_unique_name)
	ok_all = ok_all && load_sym(lib, "dbus_bus_request_name", &api.bus_request_name)
	ok_all = ok_all && load_sym(lib, "dbus_bus_add_match", &api.bus_add_match)
	ok_all = ok_all && load_sym(lib, "dbus_connection_close", &api.connection_close)
	ok_all = ok_all && load_sym(lib, "dbus_connection_unref", &api.connection_unref)
	ok_all = ok_all && load_sym(lib, "dbus_connection_get_unix_fd", &api.connection_get_unix_fd)
	ok_all = ok_all && load_sym(lib, "dbus_connection_send", &api.connection_send)
	ok_all = ok_all && load_sym(lib, "dbus_connection_send_with_reply_and_block", &api.connection_send_with_reply_and_block)
	ok_all = ok_all && load_sym(lib, "dbus_connection_read_write", &api.connection_read_write)
	ok_all = ok_all && load_sym(lib, "dbus_connection_pop_message", &api.connection_pop_message)
	ok_all = ok_all && load_sym(lib, "dbus_connection_flush", &api.connection_flush)
	ok_all = ok_all && load_sym(lib, "dbus_message_new_method_call", &api.message_new_method_call)
	ok_all = ok_all && load_sym(lib, "dbus_message_new_method_return", &api.message_new_method_return)
	ok_all = ok_all && load_sym(lib, "dbus_message_new_error", &api.message_new_error)
	ok_all = ok_all && load_sym(lib, "dbus_message_get_no_reply", &api.message_get_no_reply)
	ok_all = ok_all && load_sym(lib, "dbus_message_new_signal", &api.message_new_signal)
	ok_all = ok_all && load_sym(lib, "dbus_message_unref", &api.message_unref)
	ok_all = ok_all && load_sym(lib, "dbus_message_is_signal", &api.message_is_signal)
	ok_all = ok_all && load_sym(lib, "dbus_message_is_method_call", &api.message_is_method_call)
	ok_all = ok_all && load_sym(lib, "dbus_message_get_path", &api.message_get_path)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_init", &api.message_iter_init)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_init_append", &api.message_iter_init_append)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_get_arg_type", &api.message_iter_get_arg_type)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_next", &api.message_iter_next)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_recurse", &api.message_iter_recurse)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_get_basic", &api.message_iter_get_basic)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_append_basic", &api.message_iter_append_basic)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_append_fixed_array", &api.message_iter_append_fixed_array)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_open_container", &api.message_iter_open_container)
	ok_all = ok_all && load_sym(lib, "dbus_message_iter_close_container", &api.message_iter_close_container)
	if !ok_all {
		dynlib.unload_library(lib)
		api^ = {}
		return false
	}
	api.loaded = true
	return true
}

@(private)
portal_dbus_unload :: proc(api: ^DBus_API) {
	if api != nil && api.loaded {
		dynlib.unload_library(api.lib)
		api^ = {}
	}
}

@(private)
dbus_append_dict_string :: proc(api: ^DBus_API, dict: ^DBus_Message_Iter, key: cstring, val: cstring) {
	entry, var: DBus_Message_Iter
	k, v := key, val
	_ = api.message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, nil, &entry)
	_ = api.message_iter_append_basic(&entry, DBUS_TYPE_STRING, &k)
	_ = api.message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "s", &var)
	_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
	_ = api.message_iter_close_container(&entry, &var)
	_ = api.message_iter_close_container(dict, &entry)
}

@(private)
dbus_append_dict_bool :: proc(api: ^DBus_API, dict: ^DBus_Message_Iter, key: cstring, val: bool) {
	entry, var: DBus_Message_Iter
	k := key
	b: u32 = val ? 1 : 0
	_ = api.message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, nil, &entry)
	_ = api.message_iter_append_basic(&entry, DBUS_TYPE_STRING, &k)
	_ = api.message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "b", &var)
	_ = api.message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b)
	_ = api.message_iter_close_container(&entry, &var)
	_ = api.message_iter_close_container(dict, &entry)
}

@(private)
dbus_append_dict_bytes :: proc(api: ^DBus_API, dict: ^DBus_Message_Iter, key: cstring, bytes: []u8) {
	entry, var, arr: DBus_Message_Iter
	k := key
	_ = api.message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, nil, &entry)
	_ = api.message_iter_append_basic(&entry, DBUS_TYPE_STRING, &k)
	_ = api.message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "ay", &var)
	_ = api.message_iter_open_container(&var, DBUS_TYPE_ARRAY, "y", &arr)
	for b in bytes {
		bv := b
		_ = api.message_iter_append_basic(&arr, DBUS_TYPE_BYTE, &bv)
	}
	zero := u8(0)
	_ = api.message_iter_append_basic(&arr, DBUS_TYPE_BYTE, &zero)
	_ = api.message_iter_close_container(&var, &arr)
	_ = api.message_iter_close_container(&entry, &var)
	_ = api.message_iter_close_container(dict, &entry)
}

// Query org.freedesktop.portal.Settings for org.freedesktop.appearance / color-scheme
// on an already-open D-Bus connection (called on the theme watcher background thread).
// Mapping matches Qt QXdgDesktopPortalThemePrivate::colorSchemeFromXdgPref:
// 1 = Prefer dark, 2 = Prefer light, 0 = No preference.
@(private)
portal_read_color_scheme_on_conn :: proc(api: ^DBus_API, conn: rawptr) -> (u32, bool) {
	call_read :: proc(api: ^DBus_API, conn: rawptr, method: cstring) -> (u32, bool) {
		msg := api.message_new_method_call(
			"org.freedesktop.portal.Desktop",
			"/org/freedesktop/portal/desktop",
			"org.freedesktop.portal.Settings",
			method,
		)
		if msg == nil {return 0, false}
		defer api.message_unref(msg)

		iter: DBus_Message_Iter
		api.message_iter_init_append(msg, &iter)
		ns: cstring = "org.freedesktop.appearance"
		key: cstring = "color-scheme"
		_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &ns)
		_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &key)

		rerr: DBus_Error
		api.error_init(&rerr)
		defer api.error_free(&rerr)
		reply := api.connection_send_with_reply_and_block(conn, msg, 500, &rerr)
		if reply == nil || api.error_is_set(&rerr) != 0 {
			if reply != nil {api.message_unref(reply)}
			return 0, false
		}
		defer api.message_unref(reply)

		riter: DBus_Message_Iter
		if api.message_iter_init(reply, &riter) == 0 {return 0, false}
		// Unwrap 1 or 2 variant layers (ReadOne returns v(u), Read returns v(v(u))).
		cur := riter
		for _ in 0 ..< 3 {
			t := api.message_iter_get_arg_type(&cur)
			if t == DBUS_TYPE_UINT32 {
				val: u32
				api.message_iter_get_basic(&cur, &val)
				return val, true
			}
			if t == DBUS_TYPE_VARIANT {
				sub: DBus_Message_Iter
				api.message_iter_recurse(&cur, &sub)
				cur = sub
				continue
			}
			break
		}
		return 0, false
	}

	if pref, ok := call_read(api, conn, "ReadOne"); ok {return pref, true}
	return call_read(api, conn, "Read")
}

@(private)
portal_read_color_scheme :: proc() -> (Theme_Mode, bool) {
	api: DBus_API
	if !portal_dbus_load(&api) {return .Dark, false}
	defer portal_dbus_unload(&api)
	err: DBus_Error
	api.error_init(&err)
	defer api.error_free(&err)
	conn := api.bus_get_private(DBUS_BUS_SESSION, &err)
	if conn == nil || api.error_is_set(&err) != 0 {
		if conn != nil {api.connection_close(conn); api.connection_unref(conn)}
		return .Dark, false
	}
	defer {api.connection_close(conn); api.connection_unref(conn)}
	pref, ok := portal_read_color_scheme_on_conn(&api, conn)
	if !ok {return .Dark, false}
	switch pref {
	case 1: return .Dark, true
	case 2: return .Light, true
	case:   return .Dark, false
	}
}

// Open URL via org.freedesktop.portal.OpenURI.OpenURI.
@(private)
portal_open_uri :: proc(data: rawptr, url: string) -> bool {
	if url == "" {return false}
	api: DBus_API
	if !portal_dbus_load(&api) {return false}
	defer portal_dbus_unload(&api)

	err: DBus_Error
	api.error_init(&err)
	defer api.error_free(&err)

	conn := api.bus_get_private(DBUS_BUS_SESSION, &err)
	if conn == nil || api.error_is_set(&err) != 0 {
		if conn != nil {api.connection_close(conn); api.connection_unref(conn)}
		return false
	}
	defer {
		api.connection_close(conn)
		api.connection_unref(conn)
	}

	msg := api.message_new_method_call(
		"org.freedesktop.portal.Desktop",
		"/org/freedesktop/portal/desktop",
		"org.freedesktop.portal.OpenURI",
		"OpenURI",
	)
	if msg == nil {return false}
	defer api.message_unref(msg)

	c_url, uerr := strings.clone_to_cstring(url, context.temp_allocator)
	if uerr != nil {return false}
	defer delete(c_url, context.temp_allocator)

	parent: cstring = ""
	if state := cast(^State)data; state != nil && state.native_window != plat.INVALID_WINDOW {
		if h := plat.wayland_backend_exported_handle(state.platform_backend.data, state.native_window); h != "" {
			parent = fmt.ctprintf("wayland:%s", h)
		}
	}

	iter, dict: DBus_Message_Iter
	api.message_iter_init_append(msg, &iter)
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &parent)
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &c_url)
	_ = api.message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &dict)
	_ = api.message_iter_close_container(&iter, &dict)

	reply := api.connection_send_with_reply_and_block(conn, msg, 2000, &err)
	if reply == nil || api.error_is_set(&err) != 0 {
		if reply != nil {api.message_unref(reply)}
		return false
	}
	api.message_unref(reply)
	return true
}

@(private)
Portal_Dialog_Owner :: struct {
	mutex: sync.Mutex,
	state: ^State,
	refs: int,
	cancel: [2]linux.Fd,
}

@(private)
portal_dialog_owner_acquire :: proc(state: ^State) -> ^Portal_Dialog_Owner {
	owner := cast(^Portal_Dialog_Owner)state.portal_dialog_owner
	if owner == nil {
		allocator := runtime.default_context().allocator
		owner = new(Portal_Dialog_Owner, allocator)
		if owner == nil {return nil}
		if linux.pipe2(&owner.cancel, {.CLOEXEC}) != .NONE {
			free(owner, allocator)
			return nil
		}
		owner.state = state
		owner.refs = 1
		state.portal_dialog_owner = owner
	}
	sync.atomic_add(&owner.refs, 1)
	return owner
}

@(private)
portal_dialog_owner_release :: proc(owner: ^Portal_Dialog_Owner) {
	if sync.atomic_sub(&owner.refs, 1) == 1 {
		_ = linux.close(owner.cancel[0])
		free(owner, runtime.default_context().allocator)
	}
}

@(private)
portal_dialogs_shutdown :: proc(state: ^State) {
	owner := cast(^Portal_Dialog_Owner)state.portal_dialog_owner
	if owner == nil {return}
	state.portal_dialog_owner = nil
	sync.mutex_lock(&owner.mutex)
	owner.state = nil
	// HUP wakes every outstanding request without consuming a shared signal.
	_ = linux.close(owner.cancel[1])
	sync.mutex_unlock(&owner.mutex)
	portal_dialog_owner_release(owner)
}

@(private)
portal_complete_file :: proc(owner: ^Portal_Dialog_Owner, handle: Dialog_Handle,
	status: Dialog_Status, paths: []string, selected_filter := -1, message := "") {
	sync.mutex_guard(&owner.mutex)
	if owner.state != nil {dialog_complete_file(owner.state, handle, status, paths, selected_filter, message)}
}

@(private)
portal_complete_color :: proc(owner: ^Portal_Dialog_Owner, handle: Dialog_Handle,
	status: Dialog_Status, color: RGBA) {
	sync.mutex_guard(&owner.mutex)
	if owner.state != nil {dialog_complete_color(owner.state, handle, status, color)}
}

@(private)
portal_read_response :: proc(owner: ^Portal_Dialog_Owner, api: ^DBus_API, conn: rawptr, path: string) -> rawptr {
	dbus_fd: c.int
	if api.connection_get_unix_fd(conn, &dbus_fd) == 0 {return nil}
	fds := [2]posix.pollfd{
		{fd = posix.FD(dbus_fd), events = {.IN}},
		{fd = posix.FD(owner.cancel[0]), events = {.IN}},
	}
	for {
		for incoming := api.connection_pop_message(conn); incoming != nil; incoming = api.connection_pop_message(conn) {
			if api.message_is_signal(incoming, "org.freedesktop.portal.Request", "Response") != 0 {
				if incoming_path := api.message_get_path(incoming); incoming_path != nil && string(incoming_path) == path {
					return incoming
				}
			}
			api.message_unref(incoming)
		}
		if posix.poll(&fds[0], len(fds), -1) < 0 {
			if posix.errno() == .EINTR {continue}
			return nil
		}
		if fds[1].revents != {} {
			if close_request := api.message_new_method_call("org.freedesktop.portal.Desktop",
				fmt.ctprintf("%s", path), "org.freedesktop.portal.Request", "Close"); close_request != nil {
				_ = api.connection_send(conn, close_request, nil)
				api.message_unref(close_request)
				api.connection_flush(conn)
			}
			return nil
		}
		if api.connection_read_write(conn, 0) == 0 {return nil}
	}
}

@(private)
Portal_File_Job :: struct {
	owner:            ^Portal_Dialog_Owner,
	handle:           Dialog_Handle,
	kind:             File_Dialog_Kind,
	parent_window:    string,
	title:            string,
	default_location: string,
	accept_label:     string,
	filters:          []File_Filter,
	allow_many:       bool,
}

@(private)
portal_token_counter: u64

@(private)
portal_decode_file_uri :: proc(uri: string, allocator: mem.Allocator) -> string {
	s := uri
	if strings.has_prefix(s, "file://") {
		s = s[7:]
	}
	b := strings.builder_make(0, len(s), allocator)
	for i := 0; i < len(s); {
		if s[i] == '%' && i + 2 < len(s) {
			hex_val :: proc(ch: u8) -> (u8, bool) {
				switch ch {
				case '0'..='9': return ch - '0', true
				case 'a'..='f': return ch - 'a' + 10, true
				case 'A'..='F': return ch - 'A' + 10, true
				}
				return 0, false
			}
			hi, ok1 := hex_val(s[i + 1])
			lo, ok2 := hex_val(s[i + 2])
			if ok1 && ok2 {
				strings.write_byte(&b, (hi << 4) | lo)
				i += 3
				continue
			}
		}
		strings.write_byte(&b, s[i])
		i += 1
	}
	return strings.to_string(b)
}

@(private)
portal_file_job_free :: proc(job: ^Portal_File_Job) {
	if job == nil {return}
	portal_dialog_owner_release(job.owner)
	delete(job.parent_window)
	delete(job.title)
	delete(job.default_location)
	delete(job.accept_label)
	for f in job.filters {
		delete(f.name)
		delete(f.pattern)
	}
	delete(job.filters)
	free(job)
}

@(private)
portal_show_file_dialog :: proc(state: ^State, req: File_Dialog_Request) -> bool {
	if state == nil {return false}
	context.allocator = runtime.default_context().allocator
	job := new(Portal_File_Job)
	if job == nil {return false}
	job.owner = portal_dialog_owner_acquire(state)
	if job.owner == nil {
		free(job)
		return false
	}
	job.handle = req.handle
	job.kind = req.kind
	job.allow_many = req.config.allow_many
	if state.native_window != plat.INVALID_WINDOW {
		if h := plat.wayland_backend_exported_handle(state.platform_backend.data, state.native_window); h != "" {
			job.parent_window = fmt.aprintf("wayland:%s", h)
		}
	}
	if req.config.title != "" {job.title = strings.clone(req.config.title)}
	if req.config.default_location != "" {job.default_location = strings.clone(req.config.default_location)}
	if req.config.accept_label != "" {job.accept_label = strings.clone(req.config.accept_label)}
	if len(req.config.filters) > 0 {
		job.filters = make([]File_Filter, len(req.config.filters))
		for f, i in req.config.filters {
			job.filters[i] = {
				name    = f.name != "" ? strings.clone(f.name) : "",
				pattern = f.pattern != "" ? strings.clone(f.pattern) : "",
			}
		}
	}
	t := thread.create_and_start_with_data(job, portal_file_dialog_worker, self_cleanup = true)
	if t == nil {
		portal_file_job_free(job)
		return false
	}
	return true
}

@(private)
portal_file_dialog_worker :: proc(raw: rawptr) {
	context = runtime.default_context()
	job := cast(^Portal_File_Job)raw
	defer portal_file_job_free(job)

	api: DBus_API
	if !portal_dbus_load(&api) {
		portal_complete_file(job.owner, job.handle, .Failed, nil, -1, "libdbus-1.so.3 unavailable")
		return
	}
	defer portal_dbus_unload(&api)

	err: DBus_Error
	api.error_init(&err)
	defer api.error_free(&err)

	conn := api.bus_get_private(DBUS_BUS_SESSION, &err)
	if conn == nil || api.error_is_set(&err) != 0 {
		if conn != nil {api.connection_close(conn); api.connection_unref(conn)}
		portal_complete_file(job.owner, job.handle, .Failed, nil, -1, "failed to connect to session D-Bus")
		return
	}
	defer {
		api.connection_close(conn)
		api.connection_unref(conn)
	}

	unique := api.bus_get_unique_name(conn)
	if unique == nil {
		portal_complete_file(job.owner, job.handle, .Failed, nil, -1, "missing D-Bus unique name")
		return
	}
	sender_sanitized, _ := strings.replace_all(strings.trim_prefix(string(unique), ":"), ".", "_", context.temp_allocator)
	tok_num := sync.atomic_add(&portal_token_counter, 1) + 1
	token_str := fmt.tprintf("sati_%d_%d", os.get_pid(), tok_num)
	expected_path := fmt.tprintf("/org/freedesktop/portal/desktop/request/%s/%s", sender_sanitized, token_str)
	match_rule := fmt.ctprintf("type='signal',interface='org.freedesktop.portal.Request',member='Response',path='%s'", expected_path)

	api.bus_add_match(conn, match_rule, &err)
	if api.error_is_set(&err) != 0 {
		portal_complete_file(job.owner, job.handle, .Failed, nil, -1, "failed to subscribe to portal response")
		return
	}
	api.connection_flush(conn)

	method: cstring = job.kind == .Save_File ? "SaveFile" : "OpenFile"
	msg := api.message_new_method_call(
		"org.freedesktop.portal.Desktop",
		"/org/freedesktop/portal/desktop",
		"org.freedesktop.portal.FileChooser",
		method,
	)
	if msg == nil {
		portal_complete_file(job.owner, job.handle, .Failed, nil, -1, "out of memory")
		return
	}
	defer api.message_unref(msg)

	c_title: cstring = "Select File"
	if job.kind == .Save_File {c_title = "Save File"}
	if job.kind == .Open_Folder {c_title = "Select Folder"}
	if job.title != "" {
		if ct, cerr := strings.clone_to_cstring(job.title, context.temp_allocator); cerr == nil {c_title = ct}
	}
	c_token, _ := strings.clone_to_cstring(token_str, context.temp_allocator)

	iter, dict: DBus_Message_Iter
	api.message_iter_init_append(msg, &iter)
	parent: cstring = ""
	if job.parent_window != "" {
		if cp, cerr := strings.clone_to_cstring(job.parent_window, context.temp_allocator); cerr == nil {parent = cp}
	}
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &parent)
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &c_title)
	_ = api.message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &dict)

	dbus_append_dict_string(&api, &dict, "handle_token", c_token)
	dbus_append_dict_bool(&api, &dict, "modal", true)
	if job.kind == .Open_File {
		dbus_append_dict_bool(&api, &dict, "multiple", job.allow_many)
	}
	if job.kind == .Open_Folder {
		dbus_append_dict_bool(&api, &dict, "directory", true)
	}
	if job.accept_label != "" {
		if ca, cerr := strings.clone_to_cstring(job.accept_label, context.temp_allocator); cerr == nil {
			dbus_append_dict_string(&api, &dict, "accept_label", ca)
		}
	}
	if job.default_location != "" {
		if job.kind == .Save_File {
			dir := filepath.dir(job.default_location)
			base := filepath.base(job.default_location)
			if dir != "" && dir != "." {
				dbus_append_dict_bytes(&api, &dict, "current_folder", transmute([]u8)dir)
			}
			if base != "" {
				if cb, cerr := strings.clone_to_cstring(base, context.temp_allocator); cerr == nil {
					dbus_append_dict_string(&api, &dict, "current_name", cb)
				}
			}
		} else {
			dbus_append_dict_bytes(&api, &dict, "current_folder", transmute([]u8)job.default_location)
		}
	}
	if len(job.filters) > 0 && job.kind != .Open_Folder {
		f_entry, f_var, f_arr: DBus_Message_Iter
		fk: cstring = "filters"
		_ = api.message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, nil, &f_entry)
		_ = api.message_iter_append_basic(&f_entry, DBUS_TYPE_STRING, &fk)
		_ = api.message_iter_open_container(&f_entry, DBUS_TYPE_VARIANT, "a(sa(us))", &f_var)
		_ = api.message_iter_open_container(&f_var, DBUS_TYPE_ARRAY, "(sa(us))", &f_arr)
		for f in job.filters {
			f_struct, pats_arr: DBus_Message_Iter
			fname, _ := strings.clone_to_cstring(f.name != "" ? f.name : f.pattern, context.temp_allocator)
			_ = api.message_iter_open_container(&f_arr, DBUS_TYPE_STRUCT, nil, &f_struct)
			_ = api.message_iter_append_basic(&f_struct, DBUS_TYPE_STRING, &fname)
			_ = api.message_iter_open_container(&f_struct, DBUS_TYPE_ARRAY, "(us)", &pats_arr)
			// Split semicolon-separated patterns like "png;jpg" into "*.png", "*.jpg"
			parts := strings.split(f.pattern, ";", context.temp_allocator)
			for p in parts {
				trimmed := strings.trim_space(p)
				if trimmed == "" {continue}
				glob := strings.contains(trimmed, "*") ? trimmed : fmt.tprintf("*.%s", strings.trim_prefix(trimmed, "."))
				c_glob, _ := strings.clone_to_cstring(glob, context.temp_allocator)
				p_struct: DBus_Message_Iter
				glob_type: u32 = 0 // 0 = glob pattern
				_ = api.message_iter_open_container(&pats_arr, DBUS_TYPE_STRUCT, nil, &p_struct)
				_ = api.message_iter_append_basic(&p_struct, DBUS_TYPE_UINT32, &glob_type)
				_ = api.message_iter_append_basic(&p_struct, DBUS_TYPE_STRING, &c_glob)
				_ = api.message_iter_close_container(&pats_arr, &p_struct)
			}
			_ = api.message_iter_close_container(&f_struct, &pats_arr)
			_ = api.message_iter_close_container(&f_arr, &f_struct)
		}
		_ = api.message_iter_close_container(&f_var, &f_arr)
		_ = api.message_iter_close_container(&f_entry, &f_var)
		_ = api.message_iter_close_container(&dict, &f_entry)
	}
	_ = api.message_iter_close_container(&iter, &dict)

	reply := api.connection_send_with_reply_and_block(conn, msg, 5000, &err)
	if reply == nil || api.error_is_set(&err) != 0 {
		if reply != nil {api.message_unref(reply)}
		portal_complete_file(job.owner, job.handle, .Failed, nil, -1, "xdg-desktop-portal FileChooser call failed")
		return
	}
	actual_path := expected_path
	riter: DBus_Message_Iter
	if api.message_iter_init(reply, &riter) != 0 && api.message_iter_get_arg_type(&riter) == DBUS_TYPE_OBJECT_PATH {
		rp: cstring
		api.message_iter_get_basic(&riter, &rp)
		if rp != nil {actual_path = strings.clone(string(rp), context.temp_allocator)}
	}
	api.message_unref(reply)

	incoming := portal_read_response(job.owner, &api, conn, actual_path)
	if incoming == nil {
		portal_complete_file(job.owner, job.handle, .Cancelled, nil)
		return
	}
	defer api.message_unref(incoming)

	siter: DBus_Message_Iter
	if api.message_iter_init(incoming, &siter) == 0 {
		portal_complete_file(job.owner, job.handle, .Cancelled, nil)
		return
	}
	response_code: u32 = 1
	if api.message_iter_get_arg_type(&siter) == DBUS_TYPE_UINT32 {
		api.message_iter_get_basic(&siter, &response_code)
	}
	if response_code != 0 {
		portal_complete_file(job.owner, job.handle, .Cancelled, nil)
		return
	}
	paths := make([dynamic]string, 0, 4, context.temp_allocator)
	if api.message_iter_next(&siter) != 0 && api.message_iter_get_arg_type(&siter) == DBUS_TYPE_ARRAY {
		res_arr: DBus_Message_Iter
		api.message_iter_recurse(&siter, &res_arr)
		for api.message_iter_get_arg_type(&res_arr) == DBUS_TYPE_DICT_ENTRY {
			de: DBus_Message_Iter
			api.message_iter_recurse(&res_arr, &de)
			if api.message_iter_get_arg_type(&de) == DBUS_TYPE_STRING {
				dk: cstring
				api.message_iter_get_basic(&de, &dk)
				if dk != nil && string(dk) == "uris" && api.message_iter_next(&de) != 0 &&
				   api.message_iter_get_arg_type(&de) == DBUS_TYPE_VARIANT {
					dv: DBus_Message_Iter
					api.message_iter_recurse(&de, &dv)
					if api.message_iter_get_arg_type(&dv) == DBUS_TYPE_ARRAY {
						ua: DBus_Message_Iter
						api.message_iter_recurse(&dv, &ua)
						for api.message_iter_get_arg_type(&ua) == DBUS_TYPE_STRING {
							u: cstring
							api.message_iter_get_basic(&ua, &u)
							if u != nil {
								append(&paths, portal_decode_file_uri(string(u), context.temp_allocator))
							}
							_ = api.message_iter_next(&ua)
						}
					}
				}
			}
			_ = api.message_iter_next(&res_arr)
		}
	}
	if len(paths) == 0 {
		portal_complete_file(job.owner, job.handle, .Cancelled, nil)
	} else {
		portal_complete_file(job.owner, job.handle, .Accepted, paths[:])
	}
	return
}

// -----------------------------------------------------------------------------
// Live org.freedesktop.portal.Settings.SettingChanged watcher (event-driven poll)
// -----------------------------------------------------------------------------

@(private)
Portal_Theme_Watcher :: struct {
	state:         ^State,
	stop_pipe:     [2]posix.FD,
	worker:        ^thread.Thread,
	pending_theme: u32, // 0 = none, 1 = Dark, 2 = Light
}

@(private)
portal_theme_watcher_start :: proc(state: ^State) {
	if state == nil || state.headless || state.portal_theme_watcher != nil {return}
	w := new(Portal_Theme_Watcher, state.allocator)
	if w == nil {return}
	w.state = state
	w.stop_pipe = {-1, -1}
	if posix.pipe(&w.stop_pipe) != .OK {
		free(w, state.allocator)
		return
	}
	w.worker = thread.create_and_start_with_data(w, portal_theme_watcher_loop)
	if w.worker == nil {
		_ = posix.close(w.stop_pipe[0])
		_ = posix.close(w.stop_pipe[1])
		free(w, state.allocator)
		return
	}
	state.portal_theme_watcher = w
}

@(private)
portal_theme_watcher_stop :: proc(state: ^State) {
	if state == nil || state.portal_theme_watcher == nil {return}
	w := cast(^Portal_Theme_Watcher)state.portal_theme_watcher
	state.portal_theme_watcher = nil
	if w.stop_pipe[1] >= 0 {
		b := u8(1)
		_ = posix.write(w.stop_pipe[1], &b, 1)
	}
	if w.worker != nil {
		thread.join(w.worker)
		thread.destroy(w.worker)
	}
	if w.stop_pipe[0] >= 0 {_ = posix.close(w.stop_pipe[0])}
	if w.stop_pipe[1] >= 0 {_ = posix.close(w.stop_pipe[1])}
	free(w, state.allocator)
}

@(private)
portal_theme_watcher_drain :: proc(state: ^State) -> bool {
	if state == nil || state.portal_theme_watcher == nil {return false}
	w := cast(^Portal_Theme_Watcher)state.portal_theme_watcher
	pref := sync.atomic_exchange(&w.pending_theme, 0)
	if pref == 1 {
		state.metrics.system_theme = .Dark
		return true
	}
	if pref == 2 {
		state.metrics.system_theme = .Light
		return true
	}
	return false
}

@(private)
portal_theme_watcher_loop :: proc(raw: rawptr) {
	context = runtime.default_context()
	w := cast(^Portal_Theme_Watcher)raw

	api: DBus_API
	if !portal_dbus_load(&api) {return}
	defer portal_dbus_unload(&api)

	err: DBus_Error
	api.error_init(&err)
	defer api.error_free(&err)

	conn := api.bus_get_private(DBUS_BUS_SESSION, &err)
	if conn == nil || api.error_is_set(&err) != 0 {
		if conn != nil {api.connection_close(conn); api.connection_unref(conn)}
		return
	}
	defer {
		api.connection_close(conn)
		api.connection_unref(conn)
	}

	api.bus_add_match(conn, "type='signal',interface='org.freedesktop.portal.Settings',member='SettingChanged'", &err)
	if api.error_is_set(&err) != 0 {return}
	api.connection_flush(conn)

	// Query initial color-scheme asynchronously on the watcher thread so window startup never blocks on D-Bus.
	if pref, ok := portal_read_color_scheme_on_conn(&api, conn); ok && (pref == 1 || pref == 2) {
		sync.atomic_store(&w.pending_theme, pref)
		request_frame(w.state.ctx)
	}

	dbus_fd: c.int = -1
	if api.connection_get_unix_fd(conn, &dbus_fd) == 0 || dbus_fd < 0 {return}

	fds := [2]posix.pollfd{
		{fd = posix.FD(dbus_fd), events = {.IN}},
		{fd = w.stop_pipe[0], events = {.IN}},
	}
	for {
		n := posix.poll(raw_data(fds[:]), 2, -1)
		if n < 0 {
			if posix.errno() == .EINTR {continue}
			break
		}
		if .IN in fds[1].revents || .HUP in fds[1].revents || .ERR in fds[1].revents {
			break
		}
		if .IN in fds[0].revents {
			if api.connection_read_write(conn, 0) == 0 {break}
			for {
				msg := api.connection_pop_message(conn)
				if msg == nil {break}
				defer api.message_unref(msg)
				if api.message_is_signal(msg, "org.freedesktop.portal.Settings", "SettingChanged") == 0 {continue}
				iter: DBus_Message_Iter
				if api.message_iter_init(msg, &iter) == 0 {continue}
				if api.message_iter_get_arg_type(&iter) != DBUS_TYPE_STRING {continue}
				ns: cstring
				api.message_iter_get_basic(&iter, &ns)
				if ns == nil || string(ns) != "org.freedesktop.appearance" {continue}
				if api.message_iter_next(&iter) == 0 || api.message_iter_get_arg_type(&iter) != DBUS_TYPE_STRING {continue}
				key: cstring
				api.message_iter_get_basic(&iter, &key)
				if key == nil || string(key) != "color-scheme" {continue}
				if api.message_iter_next(&iter) == 0 || api.message_iter_get_arg_type(&iter) != DBUS_TYPE_VARIANT {continue}
				sub: DBus_Message_Iter
				api.message_iter_recurse(&iter, &sub)
				if api.message_iter_get_arg_type(&sub) == DBUS_TYPE_UINT32 {
					val: u32
					api.message_iter_get_basic(&sub, &val)
					if val == 1 || val == 2 {
						sync.atomic_store(&w.pending_theme, val)
						request_frame(w.state.ctx)
					}
				}
			}
		}
		if .HUP in fds[0].revents || .ERR in fds[0].revents {break}
	}
}

// -----------------------------------------------------------------------------
// Native color picker via org.freedesktop.portal.Screenshot.PickColor
// -----------------------------------------------------------------------------

@(private)
Portal_Color_Job :: struct {
	owner:         ^Portal_Dialog_Owner,
	handle:        Dialog_Handle,
	parent_window: string,
}

@(private)
portal_show_color_picker :: proc(state: ^State, req: Color_Dialog_Request) -> bool {
	if state == nil {return false}
	context.allocator = runtime.default_context().allocator
	job := new(Portal_Color_Job)
	if job == nil {return false}
	job.owner = portal_dialog_owner_acquire(state)
	if job.owner == nil {
		free(job)
		return false
	}
	job.handle = req.handle
	if state.native_window != plat.INVALID_WINDOW {
		if h := plat.wayland_backend_exported_handle(state.platform_backend.data, state.native_window); h != "" {
			job.parent_window = fmt.aprintf("wayland:%s", h)
		}
	}
	t := thread.create_and_start_with_data(job, portal_color_picker_worker, self_cleanup = true)
	if t == nil {
		portal_dialog_owner_release(job.owner)
		delete(job.parent_window)
		free(job)
		return false
	}
	return true
}

@(private)
portal_color_picker_worker :: proc(raw: rawptr) {
	context = runtime.default_context()
	job := cast(^Portal_Color_Job)raw
	defer {
		portal_dialog_owner_release(job.owner)
		delete(job.parent_window)
		free(job)
	}

	api: DBus_API
	if !portal_dbus_load(&api) {
		portal_complete_color(job.owner, job.handle, .Failed, {})
		return
	}
	defer portal_dbus_unload(&api)

	err: DBus_Error
	api.error_init(&err)
	defer api.error_free(&err)

	conn := api.bus_get_private(DBUS_BUS_SESSION, &err)
	if conn == nil || api.error_is_set(&err) != 0 {
		if conn != nil {api.connection_close(conn); api.connection_unref(conn)}
		portal_complete_color(job.owner, job.handle, .Failed, {})
		return
	}
	defer {
		api.connection_close(conn)
		api.connection_unref(conn)
	}

	unique := api.bus_get_unique_name(conn)
	if unique == nil {
		portal_complete_color(job.owner, job.handle, .Failed, {})
		return
	}
	sender_sanitized, _ := strings.replace_all(strings.trim_prefix(string(unique), ":"), ".", "_", context.temp_allocator)
	tok_num := sync.atomic_add(&portal_token_counter, 1) + 1
	token_str := fmt.tprintf("sati_color_%d_%d", os.get_pid(), tok_num)
	expected_path := fmt.tprintf("/org/freedesktop/portal/desktop/request/%s/%s", sender_sanitized, token_str)
	match_rule := fmt.ctprintf("type='signal',interface='org.freedesktop.portal.Request',member='Response',path='%s'", expected_path)

	api.bus_add_match(conn, match_rule, &err)
	if api.error_is_set(&err) != 0 {
		portal_complete_color(job.owner, job.handle, .Failed, {})
		return
	}
	api.connection_flush(conn)

	msg := api.message_new_method_call(
		"org.freedesktop.portal.Desktop",
		"/org/freedesktop/portal/desktop",
		"org.freedesktop.portal.Screenshot",
		"PickColor",
	)
	if msg == nil {
		portal_complete_color(job.owner, job.handle, .Failed, {})
		return
	}
	defer api.message_unref(msg)

	c_token, _ := strings.clone_to_cstring(token_str, context.temp_allocator)
	parent: cstring = ""
	if job.parent_window != "" {
		if cp, cerr := strings.clone_to_cstring(job.parent_window, context.temp_allocator); cerr == nil {parent = cp}
	}

	iter, dict: DBus_Message_Iter
	api.message_iter_init_append(msg, &iter)
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_STRING, &parent)
	_ = api.message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &dict)
	dbus_append_dict_string(&api, &dict, "handle_token", c_token)
	_ = api.message_iter_close_container(&iter, &dict)

	reply := api.connection_send_with_reply_and_block(conn, msg, 5000, &err)
	if reply == nil || api.error_is_set(&err) != 0 {
		if reply != nil {api.message_unref(reply)}
		portal_complete_color(job.owner, job.handle, .Failed, {})
		return
	}
	actual_path := expected_path
	riter: DBus_Message_Iter
	if api.message_iter_init(reply, &riter) != 0 && api.message_iter_get_arg_type(&riter) == DBUS_TYPE_OBJECT_PATH {
		rp: cstring
		api.message_iter_get_basic(&riter, &rp)
		if rp != nil {actual_path = strings.clone(string(rp), context.temp_allocator)}
	}
	api.message_unref(reply)

	incoming := portal_read_response(job.owner, &api, conn, actual_path)
	if incoming == nil {
		portal_complete_color(job.owner, job.handle, .Cancelled, {})
		return
	}
	defer api.message_unref(incoming)

	siter: DBus_Message_Iter
	if api.message_iter_init(incoming, &siter) == 0 {
		portal_complete_color(job.owner, job.handle, .Cancelled, {})
		return
	}
	response_code: u32 = 1
	if api.message_iter_get_arg_type(&siter) == DBUS_TYPE_UINT32 {
		api.message_iter_get_basic(&siter, &response_code)
	}
	if response_code != 0 {
		portal_complete_color(job.owner, job.handle, .Cancelled, {})
		return
	}
	if api.message_iter_next(&siter) != 0 && api.message_iter_get_arg_type(&siter) == DBUS_TYPE_ARRAY {
		res_arr: DBus_Message_Iter
		api.message_iter_recurse(&siter, &res_arr)
		for api.message_iter_get_arg_type(&res_arr) == DBUS_TYPE_DICT_ENTRY {
			de: DBus_Message_Iter
			api.message_iter_recurse(&res_arr, &de)
			if api.message_iter_get_arg_type(&de) == DBUS_TYPE_STRING {
				dk: cstring
				api.message_iter_get_basic(&de, &dk)
				if dk != nil && string(dk) == "color" && api.message_iter_next(&de) != 0 &&
				   api.message_iter_get_arg_type(&de) == DBUS_TYPE_VARIANT {
					dv: DBus_Message_Iter
					api.message_iter_recurse(&de, &dv)
					if api.message_iter_get_arg_type(&dv) == DBUS_TYPE_STRUCT {
						cs: DBus_Message_Iter
						api.message_iter_recurse(&dv, &cs)
						r, g, b: f64
						if api.message_iter_get_arg_type(&cs) == DBUS_TYPE_DOUBLE {
							api.message_iter_get_basic(&cs, &r)
							if api.message_iter_next(&cs) != 0 && api.message_iter_get_arg_type(&cs) == DBUS_TYPE_DOUBLE {
								api.message_iter_get_basic(&cs, &g)
								if api.message_iter_next(&cs) != 0 && api.message_iter_get_arg_type(&cs) == DBUS_TYPE_DOUBLE {
									api.message_iter_get_basic(&cs, &b)
									portal_complete_color(job.owner, job.handle, .Accepted, RGBA{f32(r), f32(g), f32(b), 1})
									return
								}
							}
						}
					}
				}
			}
			_ = api.message_iter_next(&res_arr)
		}
	}
	portal_complete_color(job.owner, job.handle, .Cancelled, {})
	return
}

// -----------------------------------------------------------------------------
// KDE StatusNotifierItem system tray over D-Bus (event-driven poll)
// -----------------------------------------------------------------------------

@(private)
SNI_Tray_Item :: struct {
	id:        Tray_ID,
	state:     ^State,
	mutex:     sync.Mutex,
	tooltip:   string,
	dirty_tip: bool,
	dirty_menu: bool,
	menu: [dynamic]SNI_Menu_Node,
	menu_hash: u64,
	has_menu_hash: bool,
	menu_revision: u32,
	last_menu_id: i32,
	icon_size: [2]i32,
	icon_argb: []u8,
	stop_pipe: [2]posix.FD,
	worker:    ^thread.Thread,
}

@(private)
sni_tray_counter: u64

@(private)
portal_tray_create :: proc(state: ^State, icon: Image_Handle, tooltip: string) -> Tray_ID {
	if state == nil || state.headless {return 0}
	item := new(SNI_Tray_Item, state.allocator)
	if item == nil {return 0}
	item.id = Tray_ID(sync.atomic_add(&sni_tray_counter, 1) + 1)
	item.state = state
	item.stop_pipe = {-1, -1}
	item.menu_revision = 1
	if tooltip != "" {
		item.tooltip, _ = strings.clone(tooltip, state.allocator)
	}
	pipe: [2]linux.Fd
	if linux.pipe2(&pipe, {.CLOEXEC, .NONBLOCK}) != .NONE {
		delete(item.tooltip, state.allocator)
		free(item, state.allocator)
		return 0
	}
	item.stop_pipe = {posix.FD(pipe[0]), posix.FD(pipe[1])}
	if image, ready := image_resolve_cpu(&state.images, icon); ready {
		total := i64(image.width) * i64(image.height) * 4
		if total > 0 && total <= i64(max(c.int)) {
			item.icon_argb = make([]u8, int(total), state.allocator)
			if item.icon_argb != nil {
				item.icon_size = {i32(image.width), i32(image.height)}
				for y in 0 ..< image.height {
					for x in 0 ..< image.width {
						src := y * image.row_pitch_bytes + x * 4
						dst := (y * image.width + x) * 4
						item.icon_argb[dst + 0] = image.pixels[src + 3]
						item.icon_argb[dst + 1] = image.pixels[src + 0]
						item.icon_argb[dst + 2] = image.pixels[src + 1]
						item.icon_argb[dst + 3] = image.pixels[src + 2]
					}
				}
			}
		}
	}
	item.worker = thread.create_and_start_with_data(item, sni_tray_worker)
	if item.worker == nil {
		sni_tray_item_shutdown(item, state.allocator)
		return 0
	}
	if state.portal_trays.allocator.procedure == nil {
		state.portal_trays.allocator = state.allocator
	}
	append(&state.portal_trays, rawptr(item))
	return item.id
}

@(private)
portal_tray_sync :: proc(state: ^State, tray: Tray_ID, tooltip: string, entries: []Menu_Entry, _: u64) -> bool {
	if state == nil || tray == 0 {return false}
	for raw in state.portal_trays {
		item := cast(^SNI_Tray_Item)raw
		if item == nil || item.id != tray {continue}
		{
			sync.mutex_guard(&item.mutex)
			hash := hash_menu_entries(entries)
			if !item.has_menu_hash || item.menu_hash != hash {
				menu: [dynamic]SNI_Menu_Node
				menu.allocator = state.allocator
				if _, err := append(&menu, SNI_Menu_Node{kind = .Submenu}); err != nil {return false}
				last_id := item.last_menu_id
				claimed, err := make([]bool, len(item.menu), context.temp_allocator)
				if err != nil || !sni_menu_append(&menu, 0, entries, &last_id, false, state.allocator, item.menu[:], 0, claimed) {
					sni_menu_free(menu, state.allocator)
					return false
				}
				sni_menu_free(item.menu, state.allocator)
				item.menu = menu
				item.last_menu_id = last_id
				item.menu_hash = hash
				item.has_menu_hash = true
				item.menu_revision += 1
				item.dirty_menu = true
			}
			if item.tooltip != tooltip {
				delete(item.tooltip, state.allocator)
				item.tooltip, _ = strings.clone(tooltip, state.allocator)
				item.dirty_tip = true
			}
		}
		b := u8(1)
		// A full pipe already has a wake pending; the dirty fields coalesce updates.
		_ = posix.write(item.stop_pipe[1], &b, 1)
		return true
	}
	return false
}

@(private)
portal_tray_destroy :: proc(state: ^State, tray: Tray_ID) {
	if state == nil || tray == 0 {return}
	for raw, i in state.portal_trays {
		item := cast(^SNI_Tray_Item)raw
		if item == nil || item.id != tray {continue}
		unordered_remove(&state.portal_trays, i)
		sni_tray_item_shutdown(item, state.allocator)
		return
	}
}

@(private)
portal_trays_shutdown :: proc(state: ^State) {
	if state == nil {return}
	for raw in state.portal_trays {
		sni_tray_item_shutdown(cast(^SNI_Tray_Item)raw, state.allocator)
	}
	delete(state.portal_trays)
	state.portal_trays = {}
}

@(private)
sni_tray_item_shutdown :: proc(item: ^SNI_Tray_Item, alloc: mem.Allocator) {
	if item == nil {return}
	if item.stop_pipe[1] >= 0 {_ = posix.close(item.stop_pipe[1])}
	if item.worker != nil {
		thread.join(item.worker)
		thread.destroy(item.worker)
	}
	if item.stop_pipe[0] >= 0 {_ = posix.close(item.stop_pipe[0])}
	sni_menu_free(item.menu, alloc)
	delete(item.tooltip, alloc)
	delete(item.icon_argb, alloc)
	free(item, alloc)
}

@(private)
sni_append_prop_value :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter, prop, id_str, title: cstring, item: ^SNI_Tray_Item) -> bool {
	var: DBus_Message_Iter
	switch string(prop) {
	case "Category":
		v: cstring = "ApplicationStatus"
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "s", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
		_ = api.message_iter_close_container(iter, &var)
	case "Id":
		v := id_str
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "s", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
		_ = api.message_iter_close_container(iter, &var)
	case "Title":
		v := title
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "s", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
		_ = api.message_iter_close_container(iter, &var)
	case "Status":
		v: cstring = "Active"
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "s", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
		_ = api.message_iter_close_container(iter, &var)
	case "IconName":
		v: cstring = len(item.icon_argb) == 0 ? "application-x-executable" : ""
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "s", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
		_ = api.message_iter_close_container(iter, &var)
	case "IconPixmap":
		pixmaps: DBus_Message_Iter
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "a(iiay)", &var)
		_ = api.message_iter_open_container(&var, DBUS_TYPE_ARRAY, "(iiay)", &pixmaps)
		if len(item.icon_argb) != 0 {
			pixmap, bytes: DBus_Message_Iter
			_ = api.message_iter_open_container(&pixmaps, DBUS_TYPE_STRUCT, nil, &pixmap)
			_ = api.message_iter_append_basic(&pixmap, DBUS_TYPE_INT32, &item.icon_size[0])
			_ = api.message_iter_append_basic(&pixmap, DBUS_TYPE_INT32, &item.icon_size[1])
			_ = api.message_iter_open_container(&pixmap, DBUS_TYPE_ARRAY, "y", &bytes)
			pixels := raw_data(item.icon_argb)
			_ = api.message_iter_append_fixed_array(&bytes, DBUS_TYPE_BYTE, &pixels, c.int(len(item.icon_argb)))
			_ = api.message_iter_close_container(&pixmap, &bytes)
			_ = api.message_iter_close_container(&pixmaps, &pixmap)
		}
		_ = api.message_iter_close_container(&var, &pixmaps)
		_ = api.message_iter_close_container(iter, &var)
	case "ItemIsMenu":
		b: u32 = 0
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "b", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b)
		_ = api.message_iter_close_container(iter, &var)
	case "Menu":
		p: cstring = SNI_MENU_PATH
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "o", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_OBJECT_PATH, &p)
		_ = api.message_iter_close_container(iter, &var)
	case "ToolTip":
		ts, px_arr: DBus_Message_Iter
		empty: cstring = ""
		t := title
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "(sa(iiay)ss)", &var)
		_ = api.message_iter_open_container(&var, DBUS_TYPE_STRUCT, nil, &ts)
		_ = api.message_iter_append_basic(&ts, DBUS_TYPE_STRING, &empty)
		_ = api.message_iter_open_container(&ts, DBUS_TYPE_ARRAY, "(iiay)", &px_arr)
		_ = api.message_iter_close_container(&ts, &px_arr)
		_ = api.message_iter_append_basic(&ts, DBUS_TYPE_STRING, &t)
		_ = api.message_iter_append_basic(&ts, DBUS_TYPE_STRING, &empty)
		_ = api.message_iter_close_container(&var, &ts)
		_ = api.message_iter_close_container(iter, &var)
	case:
		return false
	}
	return true
}

@(private)
sni_tray_worker :: proc(raw: rawptr) {
	context = runtime.default_context()
	item := cast(^SNI_Tray_Item)raw

	api: DBus_API
	if !portal_dbus_load(&api) {return}
	defer portal_dbus_unload(&api)

	err: DBus_Error
	api.error_init(&err)
	defer api.error_free(&err)

	conn := api.bus_get_private(DBUS_BUS_SESSION, &err)
	if conn == nil || api.error_is_set(&err) != 0 {
		if conn != nil {api.connection_close(conn); api.connection_unref(conn)}
		return
	}
	defer {
		api.connection_close(conn)
		api.connection_unref(conn)
	}

	service_name := fmt.ctprintf("org.kde.StatusNotifierItem-%d-%d", os.get_pid(), u64(item.id))
	id_str := fmt.ctprintf("sati-%d-%d", os.get_pid(), u64(item.id))
	_ = api.bus_request_name(conn, service_name, 0, &err)
	if api.error_is_set(&err) != 0 {return}

	// Register with org.kde.StatusNotifierWatcher
	if reg := api.message_new_method_call(
		"org.kde.StatusNotifierWatcher",
		"/StatusNotifierWatcher",
		"org.kde.StatusNotifierWatcher",
		"RegisterStatusNotifierItem",
	); reg != nil {
		defer api.message_unref(reg)
		riter: DBus_Message_Iter
		api.message_iter_init_append(reg, &riter)
		sn := service_name
		_ = api.message_iter_append_basic(&riter, DBUS_TYPE_STRING, &sn)
		rerr: DBus_Error
		api.error_init(&rerr)
		defer api.error_free(&rerr)
		if rep := api.connection_send_with_reply_and_block(conn, reg, 2000, &rerr); rep != nil {
			api.message_unref(rep)
		}
	}

	dbus_fd: c.int = -1
	if api.connection_get_unix_fd(conn, &dbus_fd) == 0 || dbus_fd < 0 {return}

	fds := [2]posix.pollfd{
		{fd = posix.FD(dbus_fd), events = {.IN}},
		{fd = item.stop_pipe[0], events = {.IN}},
	}
	for {
		n := posix.poll(raw_data(fds[:]), 2, -1)
		if n < 0 {
			if posix.errno() == .EINTR {continue}
			break
		}
		if fds[1].revents & {.HUP, .ERR, .NVAL} != {} {break}
		if .IN in fds[1].revents {
			drain: [64]u8
			for posix.read(item.stop_pipe[0], &drain[0], len(drain)) > 0 {}
			sync.mutex_lock(&item.mutex)
			tip := item.dirty_tip
			if item.dirty_menu {
				sni_menu_layout_updated(&api, conn, item.menu_revision, 0)
				for node in item.menu {
					if node.id != 0 && node.kind == .Submenu {
						sni_menu_layout_updated(&api, conn, item.menu_revision, node.id)
					}
				}
			}
			item.dirty_tip, item.dirty_menu = false, false
			sync.mutex_unlock(&item.mutex)
			if tip {
				if sig := api.message_new_signal("/StatusNotifierItem", "org.kde.StatusNotifierItem", "NewToolTip"); sig != nil {
					_ = api.connection_send(conn, sig, nil)
					api.message_unref(sig)
				}
			}
			api.connection_flush(conn)
		}
		if .IN in fds[0].revents {
			if api.connection_read_write(conn, 0) == 0 {break}
			for {
				msg := api.connection_pop_message(conn)
				if msg == nil {break}
				defer api.message_unref(msg)
				temp := runtime.default_temp_allocator_temp_begin()
				defer runtime.default_temp_allocator_temp_end(temp)
				path := api.message_get_path(msg)
				if path != nil && string(path) == SNI_MENU_PATH {
					reply := api.message_new_method_return(msg)
					if reply != nil {
						if !sni_menu_reply(&api, msg, reply, item) {
							api.message_unref(reply)
							reply = api.message_new_error(msg, "org.freedesktop.DBus.Error.InvalidArgs", "Unknown menu request or item")
						}
						if reply != nil {
							if api.message_get_no_reply(msg) == 0 {_ = api.connection_send(conn, reply, nil)}
							api.message_unref(reply)
						}
					}
					api.connection_flush(conn)
					continue
				}
				if path == nil || string(path) != "/StatusNotifierItem" {continue}

				sync.mutex_lock(&item.mutex)
				cur_title := strings.clone_to_cstring(item.tooltip, context.temp_allocator) or_else "Sati"
				sync.mutex_unlock(&item.mutex)

				if api.message_is_method_call(msg, "org.freedesktop.DBus.Properties", "Get") != 0 {
					iter: DBus_Message_Iter
					if api.message_iter_init(msg, &iter) != 0 &&
					   api.message_iter_next(&iter) != 0 &&
					   api.message_iter_get_arg_type(&iter) == DBUS_TYPE_STRING {
						prop: cstring
						api.message_iter_get_basic(&iter, &prop)
						if rep := api.message_new_method_return(msg); rep != nil {
							riter: DBus_Message_Iter
							api.message_iter_init_append(rep, &riter)
							if prop != nil && sni_append_prop_value(&api, &riter, prop, id_str, cur_title, item) {
								_ = api.connection_send(conn, rep, nil)
							}
							api.message_unref(rep)
						}
					}
				} else if api.message_is_method_call(msg, "org.freedesktop.DBus.Properties", "GetAll") != 0 {
					if rep := api.message_new_method_return(msg); rep != nil {
						riter, dict: DBus_Message_Iter
						api.message_iter_init_append(rep, &riter)
						_ = api.message_iter_open_container(&riter, DBUS_TYPE_ARRAY, "{sv}", &dict)
						props := [?]cstring{"Category", "Id", "Title", "Status", "IconName", "IconPixmap", "ItemIsMenu", "Menu", "ToolTip"}
						for p in props {
							de: DBus_Message_Iter
							k := p
							_ = api.message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, nil, &de)
							_ = api.message_iter_append_basic(&de, DBUS_TYPE_STRING, &k)
							_ = sni_append_prop_value(&api, &de, p, id_str, cur_title, item)
							_ = api.message_iter_close_container(&dict, &de)
						}
						_ = api.message_iter_close_container(&riter, &dict)
						_ = api.connection_send(conn, rep, nil)
						api.message_unref(rep)
					}
				} else if api.message_is_method_call(msg, "org.kde.StatusNotifierItem", "Activate") != 0 {
					request_frame(item.state.ctx)
					if rep := api.message_new_method_return(msg); rep != nil {
						_ = api.connection_send(conn, rep, nil)
						api.message_unref(rep)
					}
				}
				api.connection_flush(conn)
			}
		}
		if .HUP in fds[0].revents || .ERR in fds[0].revents {break}
	}
}

}
