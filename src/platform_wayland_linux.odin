#+build linux
package sati

import "base:runtime"
import "core:math"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:sys/posix"
import plat "platform"

when ODIN_PLATFORM_SUBTARGET != .Android {

@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY :: u32(1)
@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE :: u32(2)
@(private)
WL_DATA_DEVICE_MANAGER_DND_ACTION_ASK :: u32(4)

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
Wayland_DnD_State :: struct {
	allocator:               mem.Allocator,
	state:                   ^State,
	active_source:           rawptr,
	active_started:          bool,
	active_icon:             plat.Wayland_Drag_Icon,
	active_offers:           [dynamic]External_Drag_Offer,
	active_provide_cb:       External_Drag_Provide_Proc,
	active_provide_user_data: rawptr,
	active_accepted_mime:    string,
	active_action:           External_Drag_Action,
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
wayland_dnd_ignore_sigpipe :: proc() {
	_ = posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
}

@(private)
wayland_dnd_init :: proc(state: ^State) {
	if state == nil || state.headless {return}
	wayland_dnd_ignore_sigpipe()
	dnd := new(Wayland_DnD_State, state.allocator)
	if dnd == nil {return}
	dnd.allocator = state.allocator
	dnd.state = state
	state.wayland_dnd = dnd
}

@(private)
wayland_dnd_cleanup_active :: proc(dnd: ^Wayland_DnD_State) {
	plat.wayland_destroy_drag_source(dnd.state.platform_backend.data, dnd.active_source, &dnd.active_icon, dnd.active_started)
	dnd.active_source = nil
	dnd.active_started = false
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
wayland_dnd_shutdown :: proc(state: ^State) {
	if state == nil || state.wayland_dnd == nil {return}
	dnd := cast(^Wayland_DnD_State)state.wayland_dnd
	state.wayland_dnd = nil
	wayland_dnd_cleanup_active(dnd)
	free(dnd, dnd.allocator)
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
	if state == nil || state.native_window == plat.INVALID_WINDOW {return false}
	has_offers := len(req.offers) > 0 || req.mime_type != "" || req.provide_cb != nil
	if !has_offers {return false}
	dnd := cast(^Wayland_DnD_State)state.wayland_dnd
	if dnd == nil || dnd.active_source != nil {return false}
	backend := state.platform_backend.data
	if _, grabbed := plat.wayland_drag_serial(backend, state.native_window); !grabbed {return false}
	source := plat.wayland_create_drag_source(backend, &wl_data_source_listener, dnd)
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

	// Qt presents the UTF-8 spelling as text/plain to widgets; advertise that
	// spelling first so Qt's accept request also names an actual offered MIME.
	if has_utf8_text && !has_plain_text {plat.wayland_offer_drag_mime(source, "text/plain")}
	for o in dnd.active_offers {
		mime_c := strings.clone_to_cstring(o.mime_type, context.temp_allocator)
		if mime_c != nil {plat.wayland_offer_drag_mime(source, mime_c)}
	}

	scale := req.icon_scale
	if math.is_nan(scale) || math.is_inf(scale) || scale < 1 {scale = 1}
	size := [2]i32{req.icon_w, req.icon_h}
	logical_size := [2]i32{max(i32(math.round(f32(size.x) / scale)), 1), max(i32(math.round(f32(size.y) / scale)), 1)}
	dnd.active_started = plat.wayland_begin_drag(backend, state.native_window, source, wl_actions_mask(req.actions),
		&dnd.active_icon, req.icon_rgba, size, logical_size, req.hotspot, wayland_cancel_external_drag, dnd)
	if !dnd.active_started {
		wayland_dnd_cleanup_active(dnd)
		return false
	}
	set_external_drag_state(state, .Active, .None, "")
	return true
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
wl_on_source_send :: proc "c" (data: rawptr, source: rawptr, mime_c: cstring, fd: i32) {
	context = runtime.default_context()
	dnd := cast(^Wayland_DnD_State)data
	pfd := posix.FD(fd)
	defer posix.close(pfd)
	if dnd == nil || dnd.active_source != source {return}

	mime := mime_c != nil ? string(mime_c) : ""
	payload, _ := wl_find_offer_payload(dnd, mime)
	if len(payload) == 0 {return}

	// Match QtWayland QWaylandDataSource::data_source_send: ignore SIGPIPE and clear O_NONBLOCK
	// so large payloads (>64KB pipe buffer) write completely without truncating on EAGAIN.
	wayland_dnd_ignore_sigpipe()
	_ = posix.fcntl(pfd, .SETFL, posix.O_WRONLY)

	written := 0
	for written < len(payload) {
		rem := len(payload) - written
		n := posix.write(pfd, raw_data(payload[written:]), uint(rem))
		if n < 0 {
			if posix.errno() == .EINTR {continue}
			break
		}
		if n == 0 {break}
		written += int(n)
	}
}

@(private)
wayland_cancel_external_drag :: proc(data: rawptr) -> bool {
	dnd := cast(^Wayland_DnD_State)data
	if dnd.state.external_drag_state.status != .Active {return false}
	wl_on_source_cancelled(dnd, dnd.active_source)
	return true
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

} // when ODIN_PLATFORM_SUBTARGET != .Android
