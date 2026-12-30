package sati

import "base:runtime"
import "core:c"
import "core:encoding/endian"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:unicode/utf8"
import plat "platform"

_ :: runtime.default_context

Platform_Capability :: plat.Capability
Platform_Capabilities :: plat.Capabilities

Platform_Metrics :: struct {
	safe_area:        Insets,
	keyboard_inset:   f32,
	keyboard_visible: bool,
	system_theme:     Theme_Mode,
	ui_scale:         f32,
	font_scale:       f32,
	reduced_motion:   bool,
	is_tablet:        bool,
}

Haptic_Kind :: plat.Haptic_Kind
Clipboard_Provide_Proc :: plat.Clipboard_Provide_Proc
External_Drag_Action :: plat.External_Drag_Action
External_Drag_Actions :: plat.External_Drag_Actions
External_Drag_Offer :: plat.External_Drag_Offer
External_Drag_Provide_Proc :: plat.External_Drag_Provide_Proc
External_Drag_Status :: plat.External_Drag_Status
External_Drag_Result :: plat.External_Drag_Result

External_Drag_Request :: struct {
	// Convenience single-offer fields (used when offers is empty).
	mime_type:         string,
	payload:           []u8,
	// Multi-MIME offers (e.g. text/uri-list + text/plain;charset=utf-8 + custom types).
	// When an offer has empty payload, provide_cb supplies it. Windows snapshots offers at drag start.
	offers:            []External_Drag_Offer,
	provide_cb:        External_Drag_Provide_Proc,
	provide_user_data: rawptr,
	// Allowed Wayland DnD actions (defaults to {.Copy} when empty).
	actions:           External_Drag_Actions,
	// Drag surface visuals: raw RGBA8 pixels + logical scale, or an element ID to capture at end_frame.
	icon_rgba:         []u8,
	icon_w:            i32,
	icon_h:            i32,
	icon_scale:        f32,
	hotspot:           [2]i32,
	icon_element:      ID,
}

Platform_Services :: struct {
	data:                    rawptr,
	capabilities:            proc(data: rawptr) -> Platform_Capabilities,
	metrics:                 proc(data: rawptr) -> Platform_Metrics,
	apply_output:            proc(state: ^State),
	drain_async:             proc(state: ^State) -> (woke: bool),
	has_pending_async:       proc(data: rawptr) -> bool,
	set_clipboard_text:      proc(data: rawptr, text: string) -> bool,
	get_clipboard_text:      proc(data: rawptr, allocator: mem.Allocator) -> (string, bool),
	has_clipboard_text:      proc(data: rawptr) -> bool,
	set_primary_selection:   proc(data: rawptr, text: string) -> bool,
	get_primary_selection:   proc(data: rawptr, allocator: mem.Allocator) -> (string, bool),
	has_primary_selection:   proc(data: rawptr) -> bool,
	set_clipboard_data:      proc(data: rawptr, mime_types: []string, payload_cb: Clipboard_Provide_Proc, user_data: rawptr) -> bool,
	get_clipboard_data:      proc(data: rawptr, mime_type: string, allocator: mem.Allocator) -> ([]u8, bool),
	show_file_dialog:        proc(state: ^State, req: File_Dialog_Request) -> bool,
	show_alert:              proc(state: ^State, req: Alert_Request) -> bool,
	show_color_picker:       proc(state: ^State, req: Color_Dialog_Request) -> bool,
	file_read_all:           proc(data: rawptr, path_or_uri: string, allocator: mem.Allocator) -> ([]u8, bool),
	file_write_all:          proc(data: rawptr, path_or_uri: string, bytes: []u8) -> bool,
	sync_menu_bar:           proc(state: ^State, spec: ^Menu_Bar_Spec, spec_hash: u64),
	show_popup_menu:         proc(state: ^State, req: ^Popup_Menu_Request) -> bool,
	tray_create:             proc(state: ^State, icon: Image_Handle, tooltip: string) -> Tray_ID,
	tray_sync:               proc(state: ^State, tray: Tray_ID, tooltip: string, entries: []Menu_Entry, spec_hash: u64) -> bool,
	tray_destroy:            proc(state: ^State, tray: Tray_ID),
	text_bridge_sync:        proc(state: ^State, snap: ^Text_Bridge_Snapshot),
	text_bridge_edit_menu:   proc(state: ^State, show: bool, anchor: Bounds),
	trigger_haptic:          proc(data: rawptr, kind: Haptic_Kind) -> bool,
	open_url:                proc(data: rawptr, url: string) -> bool,
	show_window_system_menu: proc(state: ^State, pos: [2]f32) -> bool,
	send_system_back:        proc(state: ^State),
	set_back_intercept:      proc(state: ^State, intercept: bool),
	start_external_drag:     proc(state: ^State, req: External_Drag_Request) -> bool,
	set_external_drop_enabled: proc(state: ^State, enabled: bool) -> bool,
	shutdown:                proc(data: rawptr),
}

@(private)
Headless_Platform_State :: struct {
	allocator:               mem.Allocator,
	capabilities:            Platform_Capabilities,
	metrics:                 Platform_Metrics,
	clipboard:               string,
	primary_selection:       string,
	mime_clipboard:          map[string][]u8,
	mock_files:              map[string][]u8,
	haptics_triggered:       [dynamic]Haptic_Kind,
	last_opened_url:         string,
	system_back_sent_count:  int,
	back_intercept:          bool,
	system_menu_shown_count: int,
	last_system_menu_pos:    [2]f32,
	menu_bar_sync_count:     int,
	last_menu_bar_hash:      u64,
	tray_sync_count:         int,
	next_tray_id:            u64,
	last_file_dialog_handle:   Dialog_Handle,
	last_alert_handle:         Dialog_Handle,
	text_bridge_sync_count:    int,
	last_text_bridge_revision: u64,
	last_text_bridge_active:   bool,
	last_text_bridge_text:     string,
	edit_menu_visible:           bool,
	edit_menu_anchor:            Bounds,
	external_drag_count:         int,
	last_external_drag_mime:     string,
	last_external_drag_payload:  []u8,
	last_external_drag_offers:   [dynamic]External_Drag_Offer,
	last_external_drag_actions:  External_Drag_Actions,
	last_external_drag_icon_px:  [2]i32,
	last_external_drag_scale:    f32,
}

@(private)
headless_platform_init :: proc(mock: ^Headless_Platform_State, allocator: mem.Allocator) -> Platform_Services {
	mock^ = {
		allocator = allocator,
		metrics   = {
			system_theme = .Dark,
			ui_scale     = 1,
			font_scale   = 1,
		},
	}
	mock.haptics_triggered.allocator = allocator
	mock.mime_clipboard = make(map[string][]u8, allocator)
	mock.mock_files = make(map[string][]u8, allocator)
	return {
		data                    = mock,
		capabilities            = headless_platform_capabilities,
		metrics                 = headless_platform_metrics,
		apply_output            = headless_platform_apply_output,
		drain_async             = headless_platform_drain_async,
		has_pending_async       = headless_platform_has_pending_async,
		set_clipboard_text      = headless_platform_set_clipboard_text,
		get_clipboard_text      = headless_platform_get_clipboard_text,
		has_clipboard_text      = headless_platform_has_clipboard_text,
		set_primary_selection   = headless_platform_set_primary_selection,
		get_primary_selection   = headless_platform_get_primary_selection,
		has_primary_selection   = headless_platform_has_primary_selection,
		set_clipboard_data      = headless_platform_set_clipboard_data,
		get_clipboard_data      = headless_platform_get_clipboard_data,
		show_file_dialog        = headless_platform_show_file_dialog,
		show_alert              = headless_platform_show_alert,
		show_color_picker       = headless_platform_show_color_picker,
		file_read_all           = headless_platform_file_read_all,
		file_write_all          = headless_platform_file_write_all,
		sync_menu_bar           = headless_platform_sync_menu_bar,
		show_popup_menu         = headless_platform_show_popup_menu,
		tray_create             = headless_platform_tray_create,
		tray_sync               = headless_platform_tray_sync,
		tray_destroy            = headless_platform_tray_destroy,
		text_bridge_sync        = headless_platform_text_bridge_sync,
		text_bridge_edit_menu   = headless_platform_text_bridge_edit_menu,
		trigger_haptic          = headless_platform_trigger_haptic,
		open_url                = headless_platform_open_url,
		show_window_system_menu = headless_platform_show_window_system_menu,
		send_system_back        = headless_platform_send_system_back,
		set_back_intercept      = headless_platform_set_back_intercept,
		start_external_drag     = headless_platform_start_external_drag,
		shutdown                = headless_platform_shutdown,
	}
}

@(private)
headless_platform_capabilities :: proc(data: rawptr) -> Platform_Capabilities {
	mock := cast(^Headless_Platform_State)data
	return mock != nil ? mock.capabilities : {}
}

@(private)
headless_platform_metrics :: proc(data: rawptr) -> Platform_Metrics {
	mock := cast(^Headless_Platform_State)data
	return mock != nil ? mock.metrics : {system_theme = .Dark, ui_scale = 1, font_scale = 1}
}

@(private)
headless_platform_apply_output :: proc(state: ^State) {}

@(private)
headless_platform_drain_async :: proc(state: ^State) -> (woke: bool) {
	return false
}

@(private)
headless_platform_has_pending_async :: proc(data: rawptr) -> bool {
	return false
}

@(private)
headless_platform_set_clipboard_text :: proc(data: rawptr, text: string) -> bool {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return false}
	if mock.clipboard != "" {
		delete(mock.clipboard, mock.allocator)
		mock.clipboard = ""
	}
	if text == "" {return true}
	cloned, err := strings.clone(text, mock.allocator)
	if err != nil {return false}
	mock.clipboard = cloned
	return true
}

@(private)
headless_platform_get_clipboard_text :: proc(data: rawptr, allocator: mem.Allocator) -> (string, bool) {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return "", false}
	if mock.clipboard == "" {return "", true}
	cloned, err := strings.clone(mock.clipboard, allocator)
	return cloned, err == nil
}

@(private)
headless_platform_has_clipboard_text :: proc(data: rawptr) -> bool {
	mock := cast(^Headless_Platform_State)data
	return mock != nil && len(mock.clipboard) > 0
}

@(private)
headless_platform_set_primary_selection :: proc(data: rawptr, text: string) -> bool {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return false}
	if mock.primary_selection != "" {
		delete(mock.primary_selection, mock.allocator)
		mock.primary_selection = ""
	}
	if text == "" {return true}
	cloned, err := strings.clone(text, mock.allocator)
	if err != nil {return false}
	mock.primary_selection = cloned
	return true
}

@(private)
headless_platform_get_primary_selection :: proc(data: rawptr, allocator: mem.Allocator) -> (string, bool) {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return "", false}
	if mock.primary_selection == "" {return "", true}
	cloned, err := strings.clone(mock.primary_selection, allocator)
	return cloned, err == nil
}

@(private)
headless_platform_has_primary_selection :: proc(data: rawptr) -> bool {
	mock := cast(^Headless_Platform_State)data
	return mock != nil && len(mock.primary_selection) > 0
}

@(private)
headless_platform_set_clipboard_data :: proc(
	data: rawptr,
	mime_types: []string,
	payload_cb: Clipboard_Provide_Proc,
	user_data: rawptr,
) -> bool {
	mock := cast(^Headless_Platform_State)data
	if mock == nil || payload_cb == nil || len(mime_types) == 0 {return false}
	for k, v in mock.mime_clipboard {
		delete(k, mock.allocator)
		delete(v, mock.allocator)
	}
	clear(&mock.mime_clipboard)
	for mt in mime_types {
		if mt == "" {continue}
		bytes, ok := payload_cb(mt, user_data, mock.allocator)
		if !ok {continue}
		key, err := strings.clone(mt, mock.allocator)
		if err != nil {
			delete(bytes, mock.allocator)
			return false
		}
		mock.mime_clipboard[key] = bytes
		if mt == "text/plain;charset=utf-8" || mt == "text/plain" {
			delete(mock.clipboard, mock.allocator)
			mock.clipboard, _ = strings.clone(string(bytes), mock.allocator)
		}
	}
	return true
}

@(private)
headless_platform_get_clipboard_data :: proc(data: rawptr, mime_type: string, allocator: mem.Allocator) -> ([]u8, bool) {
	mock := cast(^Headless_Platform_State)data
	if mock == nil || mime_type == "" {return nil, false}
	bytes, ok := mock.mime_clipboard[mime_type]
	if !ok {return nil, false}
	if len(bytes) == 0 {return nil, true}
	out, err := make([]u8, len(bytes), allocator)
	if err != nil {return nil, false}
	copy(out, bytes)
	return out, true
}

@(private)
headless_platform_show_file_dialog :: proc(state: ^State, req: File_Dialog_Request) -> bool {
	if state == nil {return false}
	state.headless_platform.last_file_dialog_handle = req.handle
	return true
}

@(private)
headless_platform_show_alert :: proc(state: ^State, req: Alert_Request) -> bool {
	if state == nil {return false}
	state.headless_platform.last_alert_handle = req.handle
	return true
}

@(private)
headless_platform_show_color_picker :: proc(state: ^State, req: Color_Dialog_Request) -> bool {
	return state != nil
}

@(private)
headless_platform_file_read_all :: proc(data: rawptr, path_or_uri: string, allocator: mem.Allocator) -> ([]u8, bool) {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return nil, false}
	bytes, ok := mock.mock_files[path_or_uri]
	if !ok {return nil, false}
	if len(bytes) == 0 {return nil, true}
	out, err := make([]u8, len(bytes), allocator)
	if err != nil {return nil, false}
	copy(out, bytes)
	return out, true
}

@(private)
headless_platform_file_write_all :: proc(data: rawptr, path_or_uri: string, bytes: []u8) -> bool {
	mock := cast(^Headless_Platform_State)data
	if mock == nil || path_or_uri == "" {return false}
	if existing, ok := mock.mock_files[path_or_uri]; ok {
		delete(existing, mock.allocator)
		delete_key(&mock.mock_files, path_or_uri)
	}
	key, err := strings.clone(path_or_uri, mock.allocator)
	if err != nil {return false}
	buf, berr := make([]u8, len(bytes), mock.allocator)
	if berr != nil {
		delete(key, mock.allocator)
		return false
	}
	copy(buf, bytes)
	mock.mock_files[key] = buf
	return true
}

@(private)
headless_platform_sync_menu_bar :: proc(state: ^State, spec: ^Menu_Bar_Spec, spec_hash: u64) {
	if state == nil {return}
	state.headless_platform.menu_bar_sync_count += 1
	state.headless_platform.last_menu_bar_hash = spec_hash
}

@(private)
headless_platform_show_popup_menu :: proc(state: ^State, req: ^Popup_Menu_Request) -> bool {
	return false
}

@(private)
headless_platform_tray_create :: proc(state: ^State, icon: Image_Handle, tooltip: string) -> Tray_ID {
	if state == nil {return 0}
	state.headless_platform.next_tray_id += 1
	return Tray_ID(state.headless_platform.next_tray_id)
}

@(private)
headless_platform_tray_sync :: proc(state: ^State, tray: Tray_ID, tooltip: string, entries: []Menu_Entry, spec_hash: u64) -> bool {
	if state == nil {return false}
	state.headless_platform.tray_sync_count += 1
	return true
}

@(private)
headless_platform_tray_destroy :: proc(state: ^State, tray: Tray_ID) {}

@(private)
headless_platform_text_bridge_sync :: proc(state: ^State, snap: ^Text_Bridge_Snapshot) {
	if state == nil || snap == nil {return}
	mock := &state.headless_platform
	mock.text_bridge_sync_count += 1
	mock.last_text_bridge_revision = snap.revision
	mock.last_text_bridge_active = snap.active
	if mock.last_text_bridge_text != "" {
		delete(mock.last_text_bridge_text, mock.allocator)
		mock.last_text_bridge_text = ""
	}
	if snap.text_utf8 != "" {
		mock.last_text_bridge_text, _ = strings.clone(snap.text_utf8, mock.allocator)
	}
}

@(private)
headless_platform_text_bridge_edit_menu :: proc(state: ^State, show: bool, anchor: Bounds) {
	if state == nil {return}
	state.headless_platform.edit_menu_visible = show
	state.headless_platform.edit_menu_anchor = anchor
}

@(private)
headless_platform_trigger_haptic :: proc(data: rawptr, kind: Haptic_Kind) -> bool {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return false}
	_, err := append(&mock.haptics_triggered, kind)
	return err == nil
}

@(private)
headless_platform_open_url :: proc(data: rawptr, url: string) -> bool {
	mock := cast(^Headless_Platform_State)data
	if mock == nil || url == "" {return false}
	if mock.last_opened_url != "" {
		delete(mock.last_opened_url, mock.allocator)
		mock.last_opened_url = ""
	}
	if mock.last_text_bridge_text != "" {
		delete(mock.last_text_bridge_text, mock.allocator)
		mock.last_text_bridge_text = ""
	}
	cloned, err := strings.clone(url, mock.allocator)
	if err != nil {return false}
	mock.last_opened_url = cloned
	return true
}

@(private)
headless_platform_show_window_system_menu :: proc(state: ^State, pos: [2]f32) -> bool {
	if state == nil {return false}
	mock := &state.headless_platform
	mock.system_menu_shown_count += 1
	mock.last_system_menu_pos = pos
	return true
}

@(private)
headless_platform_send_system_back :: proc(state: ^State) {
	if state == nil {return}
	state.headless_platform.system_back_sent_count += 1
}

@(private)
headless_platform_set_back_intercept :: proc(state: ^State, intercept: bool) {
	if state == nil {return}
	state.headless_platform.back_intercept = intercept
}

@(private)
headless_clear_external_drag_offers :: proc(mock: ^Headless_Platform_State) {
	for offer in mock.last_external_drag_offers {
		if offer.mime_type != "" {delete(offer.mime_type, mock.allocator)}
		if offer.payload != nil {delete(offer.payload, mock.allocator)}
	}
	clear(&mock.last_external_drag_offers)
}

@(private)
headless_platform_start_external_drag :: proc(state: ^State, req: External_Drag_Request) -> bool {
	if state == nil {return false}
	has_offers := len(req.offers) > 0 || req.mime_type != "" || req.provide_cb != nil
	if !has_offers {return false}
	mock := &state.headless_platform
	if mock.last_external_drag_mime != "" {
		delete(mock.last_external_drag_mime, mock.allocator)
		mock.last_external_drag_mime = ""
	}
	if mock.last_external_drag_payload != nil {
		delete(mock.last_external_drag_payload, mock.allocator)
		mock.last_external_drag_payload = nil
	}
	headless_clear_external_drag_offers(mock)
	mock.last_external_drag_offers.allocator = mock.allocator

	mock.external_drag_count += 1
	if len(req.offers) > 0 {
		for o in req.offers {
			if o.mime_type == "" {continue}
			copied_payload: []u8
			if len(o.payload) > 0 {
				copied_payload = make([]u8, len(o.payload), mock.allocator)
				copy(copied_payload, o.payload)
			}
			append(&mock.last_external_drag_offers, External_Drag_Offer{
				mime_type = strings.clone(o.mime_type, mock.allocator),
				payload   = copied_payload,
			})
		}
		if len(mock.last_external_drag_offers) > 0 {
			first := mock.last_external_drag_offers[0]
			mock.last_external_drag_mime = strings.clone(first.mime_type, mock.allocator)
			if len(first.payload) > 0 {
				copied := make([]u8, len(first.payload), mock.allocator)
				copy(copied, first.payload)
				mock.last_external_drag_payload = copied
			}
		}
	} else if req.mime_type != "" {
		mock.last_external_drag_mime = strings.clone(req.mime_type, mock.allocator)
		if len(req.payload) > 0 {
			copied := make([]u8, len(req.payload), mock.allocator)
			copy(copied, req.payload)
			mock.last_external_drag_payload = copied
		}
		copied_offer: []u8
		if len(req.payload) > 0 {
			copied_offer = make([]u8, len(req.payload), mock.allocator)
			copy(copied_offer, req.payload)
		}
		append(&mock.last_external_drag_offers, External_Drag_Offer{
			mime_type = strings.clone(req.mime_type, mock.allocator),
			payload   = copied_offer,
		})
	}
	mock.last_external_drag_actions = req.actions != {} ? req.actions : {.Copy}
	mock.last_external_drag_icon_px = {req.icon_w, req.icon_h}
	mock.last_external_drag_scale = req.icon_scale > 0 ? req.icon_scale : 1
	set_external_drag_state(state, .Active, .None, "")
	return true
}

start_external_drag :: proc(req: External_Drag_Request, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	has_offers := len(req.offers) > 0 || req.mime_type != "" || req.provide_cb != nil
	if state == nil || !has_offers || state.platform.start_external_drag == nil {return false}
	if !state.headless && (state.external_drag_state.status == .Active || state.external_drag_state.status == .Dropped) {
		return false
	}

	// An icon requested during the build uses the candidate's geometry once layout is complete.
	capture_icon := req.icon_element != nil && len(req.icon_rgba) == 0
	if state.is_frame_open && (capture_icon || ODIN_OS == .Windows && !state.headless) {
		elem: Element_ID
		if capture_icon {
			elem = resolve_element_id(state, req.icon_element)
			if elem.id == 0 {return false}
		}
		clear_pending_external_drag(state)
		p := &state.pending_external_drag
		p.active = true
		p.elem_id = elem.id
		if len(req.icon_rgba) > 0 {
			p.icon_rgba = make([]u8, len(req.icon_rgba), state.allocator)
			copy(p.icon_rgba, req.icon_rgba)
			p.icon_size = {req.icon_w, req.icon_h}
			p.icon_scale = req.icon_scale
		}
		p.offers.allocator = state.allocator
		if len(req.offers) > 0 {
			for o in req.offers {
				if o.mime_type == "" {continue}
				copied: []u8
				if len(o.payload) > 0 {
					copied = make([]u8, len(o.payload), state.allocator)
					copy(copied, o.payload)
				}
				append(&p.offers, External_Drag_Offer{
					mime_type = strings.clone(o.mime_type, state.allocator),
					payload   = copied,
				})
			}
		} else if req.mime_type != "" {
			copied: []u8
			if len(req.payload) > 0 {
				copied = make([]u8, len(req.payload), state.allocator)
				copy(copied, req.payload)
			}
			append(&p.offers, External_Drag_Offer{
				mime_type = strings.clone(req.mime_type, state.allocator),
				payload   = copied,
			})
		}
		p.provide_cb = req.provide_cb
		p.provide_user_data = req.provide_user_data
		p.actions = req.actions != {} ? req.actions : {.Copy}
		p.hotspot = req.hotspot
		dnd_clear(&state.dnd)
		request_frame(ctx)
		return true
	}

	if !state.platform.start_external_drag(state, req) {return false}
	dnd_clear(&state.dnd)
	if !state.headless {
		release_stuck_pointer(state)
	}
	request_frame(ctx)
	return true
}

set_external_drop_enabled :: proc(enabled: bool, ctx: ^Context = nil) -> bool {
	state := window_state(ctx)
	return state != nil && state.platform.set_external_drop_enabled != nil && state.platform.set_external_drop_enabled(state, enabled)
}

get_external_drag_state :: proc(ctx: ^Context = nil) -> External_Drag_Result {
	state := get_context_state(ctx)
	if state == nil {return {}}
	return state.external_drag_state
}

poll_external_drag_result :: proc(ctx: ^Context = nil) -> (External_Drag_Result, bool) {
	state := get_context_state(ctx)
	if state == nil || !state.external_drag_result_ready {return {}, false}
	state.external_drag_result_ready = false
	return state.external_drag_state, true
}

@(private)
headless_platform_shutdown :: proc(data: rawptr) {
	mock := cast(^Headless_Platform_State)data
	if mock == nil {return}
	if mock.clipboard != "" {
		delete(mock.clipboard, mock.allocator)
		mock.clipboard = ""
	}
	if mock.primary_selection != "" {
		delete(mock.primary_selection, mock.allocator)
		mock.primary_selection = ""
	}
	for k, v in mock.mime_clipboard {
		delete(k, mock.allocator)
		delete(v, mock.allocator)
	}
	delete(mock.mime_clipboard)
	mock.mime_clipboard = nil
	for k, v in mock.mock_files {
		delete(k, mock.allocator)
		delete(v, mock.allocator)
	}
	delete(mock.mock_files)
	mock.mock_files = nil
	if mock.last_opened_url != "" {
		delete(mock.last_opened_url, mock.allocator)
		mock.last_opened_url = ""
	}
	if mock.last_text_bridge_text != "" {
		delete(mock.last_text_bridge_text, mock.allocator)
		mock.last_text_bridge_text = ""
	}
	if mock.last_external_drag_mime != "" {
		delete(mock.last_external_drag_mime, mock.allocator)
		mock.last_external_drag_mime = ""
	}
	if mock.last_external_drag_payload != nil {
		delete(mock.last_external_drag_payload, mock.allocator)
		mock.last_external_drag_payload = nil
	}
	headless_clear_external_drag_offers(mock)
	delete(mock.last_external_drag_offers)
	mock.last_external_drag_offers = nil
	delete(mock.haptics_triggered)
	mock.haptics_triggered = nil
}

@(private)
set_headless_platform_metrics :: proc(metrics: Platform_Metrics, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	changed := state.metrics != metrics || state.headless_platform.metrics != metrics
	state.headless_platform.metrics = metrics
	state.metrics = metrics
	if changed {request_frame(ctx)}
}

@(private)
set_headless_platform_capabilities :: proc(caps: Platform_Capabilities, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	state.headless_platform.capabilities = caps
}

get_platform_metrics :: proc(ctx: ^Context = nil) -> Platform_Metrics {
	state := get_context_state(ctx)
	if state == nil {return {system_theme = .Dark, ui_scale = 1, font_scale = 1}}
	if state.platform.metrics != nil {
		return state.platform.metrics(state.platform.data)
	}
	return state.metrics
}

// Converts an app's text size to the logical size used by layout and shaping.
// Android supplies its nonlinear curve; other platforms use their font scale.
scaled_text_size :: proc(size: u16, ctx: ^Context = nil) -> u16 {
	if size == 0 {return 0}
	state := get_context_state(ctx)
	if state == nil {return size}
	scale := get_platform_metrics(ctx).font_scale
	target := f32(size)
	if is_finite_f32(scale) && scale > 0 {target *= scale}
	if state.text_size_curve[100] > 0 {
		if size <= 100 {
			target = state.text_size_curve[size]
		} else {
			target = f32(size) * state.text_size_curve[100] / 100
		}
	}
	return u16(clamp(target + 0.5, 1, f32(max(u16))))
}

get_safe_area_insets :: proc(ctx: ^Context = nil) -> Insets {
	return get_platform_metrics(ctx).safe_area
}

get_keyboard_inset :: proc(ctx: ^Context = nil) -> f32 {
	return get_platform_metrics(ctx).keyboard_inset
}

is_keyboard_visible :: proc(ctx: ^Context = nil) -> bool {
	return get_platform_metrics(ctx).keyboard_visible
}

get_platform_capabilities :: proc(ctx: ^Context = nil) -> Platform_Capabilities {
	state := get_context_state(ctx)
	if state == nil || state.platform.capabilities == nil {return {}}
	return state.platform.capabilities(state.platform.data)
}

trigger_haptic :: proc(kind: Haptic_Kind, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil {return false}
	if state.platform.trigger_haptic != nil {
		return state.platform.trigger_haptic(state.platform.data, kind)
	}
	// Desktop gamepad rumble fallback when no native OS haptic actuator is present.
	if state.gamepad_enabled {
		low, high: f32
		ms: u32
		switch kind {
		case .Tap:              low, high, ms = 0.0, 0.25, 20
		case .Selection_Tick:   low, high, ms = 0.0, 0.18, 15
		case .Text_Handle_Move: low, high, ms = 0.0, 0.15, 12
		case .Long_Press:       low, high, ms = 0.35, 0.35, 40
		case .Confirm:          low, high, ms = 0.20, 0.45, 35
		case .Reject:           low, high, ms = 0.55, 0.25, 50
		}
		return set_gamepad_rumble(0, low, high, ms, ctx)
	}
	return false
}

open_url :: proc(url: string, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.open_url == nil {return false}
	return state.platform.open_url(state.platform.data, url)
}

show_window_system_menu :: proc(position: [2]f32, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.show_window_system_menu == nil {return false}
	return state.platform.show_window_system_menu(state, position)
}

set_clipboard_text :: proc(text: string, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.set_clipboard_text == nil {return false}
	return state.platform.set_clipboard_text(state.platform.data, text)
}

get_clipboard_text :: proc(allocator := context.allocator, ctx: ^Context = nil) -> (string, bool) {
	state := get_context_state(ctx)
	if state == nil || state.platform.get_clipboard_text == nil {return "", false}
	return state.platform.get_clipboard_text(state.platform.data, allocator)
}

has_clipboard_text :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.has_clipboard_text == nil {return false}
	return state.platform.has_clipboard_text(state.platform.data)
}

set_primary_selection :: proc(text: string, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.set_primary_selection == nil {return false}
	return state.platform.set_primary_selection(state.platform.data, text)
}

get_primary_selection :: proc(allocator := context.allocator, ctx: ^Context = nil) -> (string, bool) {
	state := get_context_state(ctx)
	if state == nil || state.platform.get_primary_selection == nil {return "", false}
	return state.platform.get_primary_selection(state.platform.data, allocator)
}

has_primary_selection :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.has_primary_selection == nil {return false}
	return state.platform.has_primary_selection(state.platform.data)
}

set_clipboard_data :: proc(
	mime_types: []string,
	payload_cb: Clipboard_Provide_Proc,
	user_data: rawptr = nil,
	ctx: ^Context = nil,
) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.set_clipboard_data == nil {return false}
	return state.platform.set_clipboard_data(state.platform.data, mime_types, payload_cb, user_data)
}

get_clipboard_data :: proc(
	mime_type: string,
	allocator := context.allocator,
	ctx: ^Context = nil,
) -> ([]u8, bool) {
	state := get_context_state(ctx)
	if state == nil || state.platform.get_clipboard_data == nil {return nil, false}
	return state.platform.get_clipboard_data(state.platform.data, mime_type, allocator)
}

back_pressed :: proc(ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || !state.is_frame_open || state.layout.layout_failed {return false}
	for &event in state.interaction.input.events {
		if event.kind == .Navigation_Back && !event.consumed && event.target.id == 0 {
			event.consumed = true
			return true
		}
	}
	return false
}

set_back_navigation_handled :: proc(handled: bool, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	state.app_handles_back = handled
}

// Dialogs, menus, tray, and platform file access

Dialog_Handle :: distinct u64

Dialog_Status :: enum u8 {
	Invalid,
	Pending,
	Accepted,
	Cancelled,
	Failed,
}

File_Filter :: struct {
	name:    string,
	pattern: string,
}

File_Dialog_Kind :: enum u8 {
	Open_File,
	Save_File,
	Open_Folder,
}

File_Dialog_Config :: struct {
	title:            string,
	default_location: string,
	accept_label:     string,
	cancel_label:     string,
	filters:          []File_Filter,
	allow_many:       bool,
}

File_Dialog_Result :: struct {
	status:          Dialog_Status,
	paths:           []string,
	selected_filter: int,
	error_message:   string,
}

Alert_Severity :: enum u8 {
	Info,
	Warning,
	Error,
}

Alert_Config :: struct {
	title:          string,
	message:        string,
	severity:       Alert_Severity,
	buttons:        []string,
	default_button: int,
	cancel_button:  int,
	use_native:     bool,
}

Color_Dialog_Result :: struct {
	status: Dialog_Status,
	color:  RGBA,
}

@(private)
File_Dialog_Request :: struct {
	handle: Dialog_Handle,
	kind:   File_Dialog_Kind,
	config: File_Dialog_Config,
}

@(private)
Alert_Request :: struct {
	handle: Dialog_Handle,
	config: Alert_Config,
}

@(private)
Color_Dialog_Request :: struct {
	handle:  Dialog_Handle,
	initial: RGBA,
}

@(private)
Dialog_Slot :: struct {
	handle:          Dialog_Handle,
	status:          Dialog_Status,
	paths:           []string,
	selected_filter: int,
	error_message:   string,
	button_index:    int,
	color:           RGBA,
}

@(private)
Dialog_Manager :: struct {
	allocator:   mem.Allocator,
	mutex:       sync.Mutex,
	slots:       [dynamic]Dialog_Slot,
	next_handle: u64,
}

@(private)
dialog_manager_init :: proc(dm: ^Dialog_Manager, allocator: mem.Allocator) {
	dm.allocator = allocator
	dm.slots.allocator = allocator
	dm.next_handle = 0
}

@(private)
dialog_slot_free :: proc(slot: ^Dialog_Slot, allocator: mem.Allocator) {
	for p in slot.paths {
		if p != "" {delete(p, allocator)}
	}
	delete(slot.paths, allocator)
	slot.paths = nil
	if slot.error_message != "" {
		delete(slot.error_message, allocator)
		slot.error_message = ""
	}
}

@(private)
dialog_manager_destroy :: proc(dm: ^Dialog_Manager) {
	if dm == nil {return}
	sync.mutex_guard(&dm.mutex)
	for &slot in dm.slots {
		dialog_slot_free(&slot, dm.allocator)
	}
	delete(dm.slots)
	dm.slots = nil
}

@(private)
dialog_alloc_slot :: proc(dm: ^Dialog_Manager) -> Dialog_Handle {
	sync.mutex_guard(&dm.mutex)
	dm.next_handle += 1
	handle := Dialog_Handle(dm.next_handle)
	_, err := append(&dm.slots, Dialog_Slot{
		handle          = handle,
		status          = .Pending,
		selected_filter = -1,
		button_index    = -1,
	})
	if err != nil {return 0}
	return handle
}

@(private)
dialog_complete_file :: proc(
	state: ^State,
	handle: Dialog_Handle,
	status: Dialog_Status,
	paths: []string,
	selected_filter: int = -1,
	error_message: string = "",
) {
	if state == nil || handle == 0 {return}
	dm := &state.dialogs
	{
		sync.mutex_guard(&dm.mutex)
		for &slot in dm.slots {
			if slot.handle != handle {continue}
			dialog_slot_free(&slot, dm.allocator)
			slot.status = status
			slot.selected_filter = selected_filter
			if len(paths) > 0 {
				cloned_paths, err := make([]string, len(paths), dm.allocator)
				if err == nil {
					for p, i in paths {
						if p != "" {
							cloned_paths[i], _ = strings.clone(p, dm.allocator)
						}
					}
					slot.paths = cloned_paths
				}
			}
			if error_message != "" {
				slot.error_message, _ = strings.clone(error_message, dm.allocator)
			}
			break
		}
	}
	request_frame(state.ctx)
}

@(private)
dialog_complete_alert :: proc(state: ^State, handle: Dialog_Handle, status: Dialog_Status, button_index: int) {
	if state == nil || handle == 0 {return}
	dm := &state.dialogs
	{
		sync.mutex_guard(&dm.mutex)
		for &slot in dm.slots {
			if slot.handle != handle {continue}
			slot.status = status
			slot.button_index = button_index
			break
		}
	}
	request_frame(state.ctx)
}

@(private)
dialog_complete_color :: proc(state: ^State, handle: Dialog_Handle, status: Dialog_Status, color: RGBA) {
	if state == nil || handle == 0 {return}
	dm := &state.dialogs
	{
		sync.mutex_guard(&dm.mutex)
		for &slot in dm.slots {
			if slot.handle != handle {continue}
			slot.status = status
			slot.color = color
			break
		}
	}
	request_frame(state.ctx)
}

@(private)
start_file_dialog :: proc(kind: File_Dialog_Kind, config: File_Dialog_Config, ctx: ^Context) -> Dialog_Handle {
	state := get_context_state(ctx)
	if state == nil || state.platform.show_file_dialog == nil {return 0}
	handle := dialog_alloc_slot(&state.dialogs)
	if handle == 0 {return 0}
	if !state.platform.show_file_dialog(state, {handle = handle, kind = kind, config = config}) {
		dialog_complete_file(state, handle, .Failed, nil, -1, "file dialog unavailable")
	}
	return handle
}

open_file_dialog :: proc(config: File_Dialog_Config = {}, ctx: ^Context = nil) -> Dialog_Handle {
	return start_file_dialog(.Open_File, config, ctx)
}

save_file_dialog :: proc(config: File_Dialog_Config = {}, ctx: ^Context = nil) -> Dialog_Handle {
	return start_file_dialog(.Save_File, config, ctx)
}

open_folder_dialog :: proc(config: File_Dialog_Config = {}, ctx: ^Context = nil) -> Dialog_Handle {
	return start_file_dialog(.Open_Folder, config, ctx)
}

poll_file_dialog :: proc(
	handle: Dialog_Handle,
	allocator := context.allocator,
	ctx: ^Context = nil,
) -> (result: File_Dialog_Result, finished: bool) {
	state := get_context_state(ctx)
	if state == nil || handle == 0 {return {status = .Invalid, selected_filter = -1}, false}
	dm := &state.dialogs
	sync.mutex_guard(&dm.mutex)
	for &slot, idx in dm.slots {
		if slot.handle != handle {continue}
		if slot.status == .Pending {
			return {status = .Pending, selected_filter = -1}, false
		}
		result.status = slot.status
		result.selected_filter = slot.selected_filter
		if len(slot.paths) > 0 {
			out_paths, err := make([]string, len(slot.paths), allocator)
			if err == nil {
				for p, i in slot.paths {
					if p != "" {
						out_paths[i], _ = strings.clone(p, allocator)
					}
				}
				result.paths = out_paths
			}
		}
		if slot.error_message != "" {
			result.error_message, _ = strings.clone(slot.error_message, allocator)
		}
		dialog_slot_free(&slot, dm.allocator)
		ordered_remove(&dm.slots, idx)
		return result, true
	}
	return {status = .Invalid, selected_filter = -1}, false
}

destroy_file_dialog_result :: proc(result: ^File_Dialog_Result, allocator := context.allocator) {
	if result == nil {return}
	for p in result.paths {
		if p != "" {delete(p, allocator)}
	}
	delete(result.paths, allocator)
	result.paths = nil
	if result.error_message != "" {
		delete(result.error_message, allocator)
		result.error_message = ""
	}
	result.status = .Invalid
}

show_alert :: proc(config: Alert_Config, ctx: ^Context = nil) -> Dialog_Handle {
	state := get_context_state(ctx)
	if state == nil || state.platform.show_alert == nil {return 0}
	handle := dialog_alloc_slot(&state.dialogs)
	if handle == 0 {return 0}
	if !state.platform.show_alert(state, {handle = handle, config = config}) {
		dialog_complete_alert(state, handle, .Failed, -1)
	}
	return handle
}

poll_alert :: proc(handle: Dialog_Handle, ctx: ^Context = nil) -> (button_index: int, status: Dialog_Status, finished: bool) {
	state := get_context_state(ctx)
	if state == nil || handle == 0 {return -1, .Invalid, false}
	dm := &state.dialogs
	sync.mutex_guard(&dm.mutex)
	for &slot, idx in dm.slots {
		if slot.handle != handle {continue}
		if slot.status == .Pending {
			return -1, .Pending, false
		}
		button_index = slot.button_index
		status = slot.status
		dialog_slot_free(&slot, dm.allocator)
		ordered_remove(&dm.slots, idx)
		return button_index, status, true
	}
	return -1, .Invalid, false
}

open_color_picker :: proc(initial: RGBA, ctx: ^Context = nil) -> Dialog_Handle {
	state := get_context_state(ctx)
	if state == nil || state.platform.show_color_picker == nil {return 0}
	handle := dialog_alloc_slot(&state.dialogs)
	if handle == 0 {return 0}
	if !state.platform.show_color_picker(state, {handle = handle, initial = initial}) {
		dialog_complete_color(state, handle, .Failed, initial)
	}
	return handle
}

poll_color_picker :: proc(handle: Dialog_Handle, ctx: ^Context = nil) -> (result: Color_Dialog_Result, finished: bool) {
	state := get_context_state(ctx)
	if state == nil || handle == 0 {return {status = .Invalid}, false}
	dm := &state.dialogs
	sync.mutex_guard(&dm.mutex)
	for &slot, idx in dm.slots {
		if slot.handle != handle {continue}
		if slot.status == .Pending {
			return {status = .Pending}, false
		}
		result = {status = slot.status, color = slot.color}
		dialog_slot_free(&slot, dm.allocator)
		ordered_remove(&dm.slots, idx)
		return result, true
	}
	return {status = .Invalid}, false
}

platform_file_read_all :: proc(
	path_or_uri: string,
	allocator := context.allocator,
	ctx: ^Context = nil,
) -> ([]u8, bool) {
	state := get_context_state(ctx)
	if state == nil || state.platform.file_read_all == nil || path_or_uri == "" {return nil, false}
	return state.platform.file_read_all(state.platform.data, path_or_uri, allocator)
}

platform_file_write_all :: proc(
	path_or_uri: string,
	data: []u8,
	ctx: ^Context = nil,
) -> bool {
	state := get_context_state(ctx)
	if state == nil || state.platform.file_write_all == nil || path_or_uri == "" {return false}
	return state.platform.file_write_all(state.platform.data, path_or_uri, data)
}

Menu_Presentation :: enum u8 {
	Auto,
	Native,
	Toolkit,
}

Menu_Entry_Kind :: enum u8 {
	Item,
	Checkbox,
	Radio,
	Submenu,
	Separator,
}

Menu_Entry :: struct {
	id:       u32,
	kind:     Menu_Entry_Kind,
	label:    string,
	shortcut: string,
	checked:  bool,
	disabled: bool,
	children: []Menu_Entry,
}

Menu_Bar_Spec :: struct {
	menus: []Menu_Entry,
}

Tray_ID :: distinct u64
Tray_Handle :: distinct u64

@(private)
Popup_Menu_Request :: struct {
	items:    []Menu_Entry,
	position: [2]f32,
	clicked:  u32,
}

@(private)
Tray_Slot :: struct {
	tray_id:         Tray_ID,
	last_hash:       u64,
	has_hash:        bool,
	pending_actions: [dynamic]u32,
}

@(private)
Menu_Manager :: struct {
	allocator:                mem.Allocator,
	mutex:                    sync.Mutex,
	last_menu_bar_hash:       u64,
	has_menu_bar_hash:        bool,
	pending_menu_bar_actions: [dynamic]u32,
	trays:                    map[Tray_Handle]Tray_Slot,
	next_tray_handle:         u64,
}

@(private)
FNV64_OFFSET_BASIS :: 14695981039346656037
@(private)
FNV64_PRIME :: 1099511628211

@(private)
fnv64_bytes :: proc(h: u64, data: []u8) -> u64 {
	hash := h
	for b in data {
		hash ~= u64(b)
		hash *= FNV64_PRIME
	}
	return hash
}

@(private)
fnv64_u32 :: proc(h: u64, v: u32) -> u64 {
	b := [4]u8{u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)}
	return fnv64_bytes(h, b[:])
}

@(private)
fnv64_str :: proc(h: u64, s: string) -> u64 {
	hash := fnv64_u32(h, u32(len(s)))
	return fnv64_bytes(hash, transmute([]u8)s)
}

@(private)
hash_menu_entries_step :: proc(h: u64, entries: []Menu_Entry) -> u64 {
	hash := fnv64_u32(h, u32(len(entries)))
	for entry in entries {
		hash = fnv64_u32(hash, entry.id)
		hash = fnv64_u32(hash, u32(entry.kind))
		hash = fnv64_str(hash, entry.label)
		hash = fnv64_str(hash, entry.shortcut)
		flags := u32(entry.checked ? 1 : 0) | (entry.disabled ? u32(2) : u32(0))
		hash = fnv64_u32(hash, flags)
		hash = hash_menu_entries_step(hash, entry.children)
	}
	return hash
}

hash_menu_entries :: proc(entries: []Menu_Entry) -> u64 {
	return hash_menu_entries_step(FNV64_OFFSET_BASIS, entries)
}

hash_menu_bar_spec :: proc(spec: Menu_Bar_Spec) -> u64 {
	return hash_menu_entries(spec.menus)
}

hash_tray_spec :: proc(tooltip: string, entries: []Menu_Entry) -> u64 {
	hash := fnv64_str(FNV64_OFFSET_BASIS, tooltip)
	return hash_menu_entries_step(hash, entries)
}

@(private)
menu_manager_init :: proc(mm: ^Menu_Manager, allocator: mem.Allocator) {
	mm.allocator = allocator
	mm.pending_menu_bar_actions.allocator = allocator
	mm.trays = make(map[Tray_Handle]Tray_Slot, allocator)
	mm.next_tray_handle = 0
}

@(private)
menu_manager_destroy :: proc(mm: ^Menu_Manager, state: ^State) {
	if mm == nil {return}
	sync.mutex_lock(&mm.mutex)
	delete(mm.pending_menu_bar_actions)
	mm.pending_menu_bar_actions = nil
	trays := mm.trays
	mm.trays = nil
	sync.mutex_unlock(&mm.mutex)
	for _, &slot in trays {
		if state != nil && state.platform.tray_destroy != nil && slot.tray_id != 0 {
			state.platform.tray_destroy(state, slot.tray_id)
		}
		delete(slot.pending_actions)
	}
	delete(trays)
}

@(private)
menu_push_bar_action :: proc(state: ^State, id: u32) {
	if state == nil || id == 0 {return}
	{
		sync.mutex_guard(&state.menus.mutex)
		_, _ = append(&state.menus.pending_menu_bar_actions, id)
	}
	request_frame(state.ctx)
}

@(private)
menu_push_tray_action :: proc(state: ^State, tray_id: Tray_ID, id: u32) {
	if state == nil || tray_id == 0 || id == 0 {return}
	{
		sync.mutex_guard(&state.menus.mutex)
		for _, &slot in state.menus.trays {
			if slot.tray_id == tray_id {
				_, _ = append(&slot.pending_actions, id)
				break
			}
		}
	}
	request_frame(state.ctx)
}

set_menu_bar :: proc(spec: Menu_Bar_Spec, ctx: ^Context = nil) -> (triggered_id: u32, triggered: bool) {
	state := get_context_state(ctx)
	if state == nil {return 0, false}
	mm := &state.menus
	spec_hash := hash_menu_bar_spec(spec)
	if !mm.has_menu_bar_hash || mm.last_menu_bar_hash != spec_hash {
		mm.has_menu_bar_hash = true
		mm.last_menu_bar_hash = spec_hash
		if state.platform.sync_menu_bar != nil {
			spec_copy := spec
			state.platform.sync_menu_bar(state, &spec_copy, spec_hash)
		}
	}

	sync.mutex_guard(&mm.mutex)
	if len(mm.pending_menu_bar_actions) > 0 {
		triggered_id = mm.pending_menu_bar_actions[0]
		ordered_remove(&mm.pending_menu_bar_actions, 0)
		return triggered_id, true
	}
	return 0, false
}

show_native_context_menu :: proc(
	items: []Menu_Entry,
	position: [2]f32,
	id: ID = {},
	presentation: Menu_Presentation = .Auto,
	ctx: ^Context = nil,
) -> (clicked_id: u32, clicked: bool) {
	state := get_context_state(ctx)
	if state == nil || len(items) == 0 {return 0, false}
	caps := get_platform_capabilities(ctx)
	use_native := presentation == .Native || (presentation == .Auto && .Native_Context_Menu in caps)
	if use_native && state.platform.show_popup_menu != nil {
		req := Popup_Menu_Request{items = items, position = position}
		if state.platform.show_popup_menu(state, &req) && req.clicked != 0 {
			return req.clicked, true
		}
		return 0, false
	}
	return 0, false
}

create_tray :: proc(tooltip: string, icon: Image_Handle = INVALID_IMAGE_HANDLE, ctx: ^Context = nil) -> Tray_Handle {
	state := get_context_state(ctx)
	if state == nil || state.platform.tray_create == nil {return 0}
	tray_id := state.platform.tray_create(state, icon, tooltip)
	if tray_id == 0 {return 0}
	mm := &state.menus
	sync.mutex_guard(&mm.mutex)
	mm.next_tray_handle += 1
	handle := Tray_Handle(mm.next_tray_handle)
	slot := Tray_Slot{tray_id = tray_id}
	slot.pending_actions.allocator = mm.allocator
	mm.trays[handle] = slot
	return handle
}

sync_tray_menu :: proc(tray: Tray_Handle, entries: []Menu_Entry, tooltip: string = "", ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || tray == 0 {return}
	mm := &state.menus
	tray_id: Tray_ID
	need_sync := false
	spec_hash := hash_tray_spec(tooltip, entries)
	{
		sync.mutex_guard(&mm.mutex)
		if slot, ok := &mm.trays[tray]; ok {
			tray_id = slot.tray_id
			if !slot.has_hash || slot.last_hash != spec_hash {
				slot.has_hash = true
				slot.last_hash = spec_hash
				need_sync = true
			}
		}
	}
	if need_sync && tray_id != 0 && state.platform.tray_sync != nil {
		_ = state.platform.tray_sync(state, tray_id, tooltip, entries, spec_hash)
	}
}

poll_tray_action :: proc(tray: Tray_Handle, ctx: ^Context = nil) -> (id: u32, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || tray == 0 {return 0, false}
	mm := &state.menus
	sync.mutex_guard(&mm.mutex)
	if slot, found := &mm.trays[tray]; found && len(slot.pending_actions) > 0 {
		id = slot.pending_actions[0]
		ordered_remove(&slot.pending_actions, 0)
		return id, true
	}
	return 0, false
}

destroy_tray :: proc(tray: Tray_Handle, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || tray == 0 {return}
	mm := &state.menus
	tray_id: Tray_ID
	{
		sync.mutex_guard(&mm.mutex)
		if slot, found := &mm.trays[tray]; found {
			tray_id = slot.tray_id
			delete(slot.pending_actions)
			delete_key(&mm.trays, tray)
		}
	}
	if tray_id != 0 && state.platform.tray_destroy != nil {
		state.platform.tray_destroy(state, tray_id)
	}
}

// Platform text input synchronization

utf8_byte_to_utf16_unit :: proc(s: string, byte_offset: int) -> int {
	limit := clamp(byte_offset, 0, len(s))
	for limit > 0 && limit < len(s) && (s[limit] & 0xC0) == 0x80 {
		limit -= 1
	}
	units := 0
	i := 0
	for i < limit {
		r, w := utf8.decode_rune_in_string(s[i:])
		if w <= 0 {
			i += 1
			units += 1
			continue
		}
		if i + w > limit {break}
		units += r >= 0x10000 ? 2 : 1
		i += w
	}
	return units
}

utf16_unit_to_utf8_byte :: proc(s: string, u16_offset: int, snap_forward := false) -> int {
	if u16_offset <= 0 || len(s) == 0 {return 0}
	units := 0
	i := 0
	for i < len(s) {
		r, w := utf8.decode_rune_in_string(s[i:])
		if w <= 0 {w = 1}
		step := r >= 0x10000 ? 2 : 1
		if units + step > u16_offset {
			if units == u16_offset {return i}
			return snap_forward ? i + w : i
		}
		units += step
		i += w
		if units == u16_offset {return i}
	}
	return len(s)
}

utf16_len :: proc(s: string) -> int {
	return utf8_byte_to_utf16_unit(s, len(s))
}

utf16_advance_codepoints :: proc(s: string, byte_offset: int, delta_codepoints: int) -> int {
	pos := clamp(byte_offset, 0, len(s))
	for pos > 0 && pos < len(s) && (s[pos] & 0xC0) == 0x80 {
		pos -= 1
	}
	if delta_codepoints > 0 {
		rem := delta_codepoints
		for rem > 0 && pos < len(s) {
			_, w := utf8.decode_rune_in_string(s[pos:])
			if w <= 0 {w = 1}
			pos += w
			rem -= 1
		}
	} else if delta_codepoints < 0 {
		rem := -delta_codepoints
		for rem > 0 && pos > 0 {
			pos -= 1
			for pos > 0 && (s[pos] & 0xC0) == 0x80 {
				pos -= 1
			}
			rem -= 1
		}
	}
	return pos
}

utf16_advance_units :: proc(s: string, byte_offset: int, delta_u16: int) -> int {
	cur_u16 := utf8_byte_to_utf16_unit(s, byte_offset)
	target_u16 := max(cur_u16 + delta_u16, 0)
	return utf16_unit_to_utf8_byte(s, target_u16, snap_forward = delta_u16 > 0)
}

Text_Handle_Kind :: enum u8 {
	Caret,
	Start,
	End,
}

Text_Command_Kind :: enum u8 {
	Commit_Text,
	Set_Composition,
	Finish_Composition,
	Replace_Range_UTF16,
	Delete_Surrounding_UTF16,
	Set_Selection_UTF16,
	Set_Composing_Region_UTF16,
	Drag_Handle,
	Cut,
	Copy,
	Paste,
	Select_All,
	Undo,
	Redo,
	Submit,
	Dismiss_Edit_Menu,
	Key_Left,
	Key_Right,
	Key_Up,
	Key_Down,
	Key_Home,
	Key_End,
	Backspace,
	Delete_Forward,
	Paste_Plain,
}

Text_Command :: struct {
	kind:              Text_Command_Kind,
	target_owner:      Element_ID,
	expected_revision: u64,
	seq:               u64,
	text:              string,
	start_u16:         i32,
	end_u16:           i32,
	cursor_pos_u16:    i32,
	has_cursor_pos:    bool,
	in_codepoints:     bool,
	handle_kind:       Text_Handle_Kind,
	pos_dp:            [2]f32,
	drag_done:         bool,
}

Text_Bridge_Snapshot :: struct {
	revision:            u64,
	ack_seq:             u64,
	owner:               Element_ID,
	active:              bool,
	editable:            bool,
	password:            bool,
	multiline:           bool,
	input_kind:          Text_Input_Kind,
	capitalization:      Text_Capitalization,
	autocorrect:         bool,
	return_key:          Text_Return_Key,
	text_utf8:           string,
	sel_start_u16:       i32,
	sel_end_u16:         i32,
	comp_start_u16:      i32,
	comp_end_u16:        i32,
	can_cut:             bool,
	can_copy:            bool,
	can_paste:           bool,
	can_select_all:      bool,
	field_bounds_px:     [4]f32,
	caret_rect_px:       [4]f32,
	sel_start_handle_px: [4]f32,
	sel_end_handle_px:   [4]f32,
	sel_union_rect_px:   [4]f32,
	show_handles:        bool,
	show_edit_menu:      bool,
	long_press_dragging: bool,
}

@(private)
Text_Bridge_State :: struct {
	allocator:            mem.Allocator,
	mutex:                sync.Mutex,
	revision:             u64,
	last_applied_seq:     u64,
	snapshot:             Text_Bridge_Snapshot,
	content_hash:         u64,
	visual_hash:          u64,
	pending_snapshot:     Text_Bridge_Snapshot,
	has_pending_snapshot: bool,
	queue:                [dynamic]Text_Command,
	frame_commands:       [dynamic]Text_Command,
	show_handles:                bool,
	show_edit_menu:              bool,
	ime_show_seq:                u32,
	last_published_ime_show_seq: u32,
}

@(private)
text_bridge_init :: proc(tb: ^Text_Bridge_State, allocator: mem.Allocator) {
	tb^ = {allocator = allocator}
	tb.queue.allocator = allocator
	tb.frame_commands.allocator = allocator
	tb.snapshot.comp_start_u16 = -1
	tb.snapshot.comp_end_u16 = -1
}

@(private)
text_bridge_free_snapshot :: proc(snap: ^Text_Bridge_Snapshot, allocator: mem.Allocator) {
	if snap.text_utf8 != "" {
		delete(snap.text_utf8, allocator)
		snap.text_utf8 = ""
	}
}

@(private)
text_bridge_clear_frame_commands :: proc(tb: ^Text_Bridge_State) {
	for &cmd in tb.frame_commands {
		if cmd.text != "" {
			delete(cmd.text, tb.allocator)
			cmd.text = ""
		}
	}
	clear(&tb.frame_commands)
}

@(private)
text_bridge_destroy :: proc(tb: ^Text_Bridge_State) {
	if tb == nil {return}
	sync.mutex_guard(&tb.mutex)
	for &cmd in tb.queue {
		if cmd.text != "" {
			delete(cmd.text, tb.allocator)
			cmd.text = ""
		}
	}
	delete(tb.queue)
	tb.queue = nil
	text_bridge_clear_frame_commands(tb)
	delete(tb.frame_commands)
	tb.frame_commands = nil
	text_bridge_free_snapshot(&tb.snapshot, tb.allocator)
	text_bridge_free_snapshot(&tb.pending_snapshot, tb.allocator)
}

@(private)
text_bridge_has_pending_commands :: proc(tb: ^Text_Bridge_State) -> bool {
	if tb == nil {return false}
	sync.mutex_guard(&tb.mutex)
	return len(tb.queue) > 0
}

@(private)
text_bridge_push_command :: proc(state: ^State, cmd: Text_Command) {
	if state == nil {return}
	tb := &state.text_bridge
	copy_cmd := cmd
	if cmd.text != "" {
		cloned, err := strings.clone(cmd.text, tb.allocator)
		if err != nil {return}
		copy_cmd.text = cloned
	}
	if true {
		sync.mutex_guard(&tb.mutex)
		if _, err := append(&tb.queue, copy_cmd); err != nil {
			if copy_cmd.text != "" {delete(copy_cmd.text, tb.allocator)}
			return
		}
	}
	request_frame(state.ctx)
}

@(private)
text_bridge_drain_commands :: proc(state: ^State) {
	if state == nil {return}
	tb := &state.text_bridge
	text_bridge_clear_frame_commands(tb)
	sync.mutex_guard(&tb.mutex)
	for cmd in tb.queue {
		_, _ = append(&tb.frame_commands, cmd)
	}
	clear(&tb.queue)
}

@(private)
text_bridge_command_is_stale :: proc(cmd: Text_Command, current_rev: u64) -> bool {
	if cmd.expected_revision == 0 || cmd.expected_revision == current_rev {return false}
	#partial switch cmd.kind {
	case .Cut, .Copy, .Paste, .Paste_Plain, .Select_All, .Undo, .Redo, .Submit, .Dismiss_Edit_Menu:
		return false
	}
	return true
}

@(private)
text_bridge_mask_password :: proc(text: string, allocator: mem.Allocator) -> string {
	if text == "" {return ""}
	count := utf8.rune_count_in_string(text)
	if count <= 0 {return ""}
	bullet :: "•"
	out, err := make([]u8, count * len(bullet), allocator)
	if err != nil {return ""}
	pos := 0
	for _ in 0 ..< count {
		copy(out[pos:], bullet)
		pos += len(bullet)
	}
	return string(out)
}

@(private)
text_bridge_stage_snapshot :: proc(state: ^State, snap: Text_Bridge_Snapshot) {
	if state == nil {return}
	tb := &state.text_bridge
	text_bridge_free_snapshot(&tb.pending_snapshot, tb.allocator)
	next := snap
	next.text_utf8 = ""
	if snap.active && snap.text_utf8 != "" {
		if snap.password {
			next.text_utf8 = text_bridge_mask_password(snap.text_utf8, tb.allocator)
			next.can_cut = false
			next.can_copy = false
		} else {
			next.text_utf8, _ = strings.clone(snap.text_utf8, tb.allocator)
		}
	}
	if snap.password {
		next.can_cut = false
		next.can_copy = false
	}
	tb.pending_snapshot = next
	tb.has_pending_snapshot = true
}

@(private)
text_bridge_hash_content :: proc(snap: ^Text_Bridge_Snapshot) -> u64 {
	h: u64 = FNV64_OFFSET_BASIS
	h = fnv64_u32(h, u32(snap.owner.id))
	h = fnv64_u32(h, u32(snap.owner.id >> 32))
	flags := (u32(snap.active) << 0) |
		(u32(snap.editable) << 1) |
		(u32(snap.password) << 2) |
		(u32(snap.multiline) << 3) |
		(u32(snap.autocorrect) << 4)
	h = fnv64_u32(h, flags)
	h = fnv64_u32(h, u32(snap.input_kind) | (u32(snap.capitalization) << 8) | (u32(snap.return_key) << 16))
	h = fnv64_u32(h, u32(snap.sel_start_u16))
	h = fnv64_u32(h, u32(snap.sel_end_u16))
	h = fnv64_u32(h, u32(snap.comp_start_u16))
	h = fnv64_u32(h, u32(snap.comp_end_u16))
	h = fnv64_str(h, snap.text_utf8)
	return h
}

@(private)
text_bridge_hash_snapshot :: proc(snap: ^Text_Bridge_Snapshot) -> u64 {
	h := text_bridge_hash_content(snap)
	h = fnv64_u32(h, u32(snap.ack_seq))
	h = fnv64_u32(h, u32(snap.ack_seq >> 32))
	flags := (u32(snap.can_cut) << 5) |
		(u32(snap.can_copy) << 6) |
		(u32(snap.can_paste) << 7) |
		(u32(snap.can_select_all) << 8) |
		(u32(snap.show_handles) << 9) |
		(u32(snap.show_edit_menu) << 10)
	h = fnv64_u32(h, flags)
	for v in snap.field_bounds_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.caret_rect_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.sel_start_handle_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.sel_end_handle_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.sel_union_rect_px {h = fnv64_u32(h, transmute(u32)v)}
	return h
}

@(private)
text_bridge_publish :: proc(state: ^State) {
	if state == nil {return}
	tb := &state.text_bridge
	if !tb.has_pending_snapshot {
		if !tb.snapshot.active && tb.last_applied_seq == tb.snapshot.ack_seq {return}
		tb.pending_snapshot = {comp_start_u16 = -1, comp_end_u16 = -1}
		tb.show_handles = false
		tb.show_edit_menu = false
	}
	tb.has_pending_snapshot = false
	tb.pending_snapshot.ack_seq = tb.last_applied_seq

	ch := text_bridge_hash_content(&tb.pending_snapshot)
	vh := text_bridge_hash_snapshot(&tb.pending_snapshot)
	ime_bumped := tb.ime_show_seq != tb.last_published_ime_show_seq
	if vh == tb.visual_hash && tb.revision > 0 && !ime_bumped {
		text_bridge_free_snapshot(&tb.pending_snapshot, tb.allocator)
		return
	}

	if true {
		sync.mutex_guard(&tb.mutex)
		if ch != tb.content_hash || tb.revision == 0 {
			tb.revision += 1
		}
		tb.pending_snapshot.revision = tb.revision
		text_bridge_free_snapshot(&tb.snapshot, tb.allocator)
		tb.snapshot = tb.pending_snapshot
		tb.pending_snapshot = {}
		tb.content_hash = ch
		tb.visual_hash = vh
		tb.last_published_ime_show_seq = tb.ime_show_seq
	}

	if state.platform.text_bridge_sync != nil {
		state.platform.text_bridge_sync(state, &tb.snapshot)
	}
}

@(private)
text_bridge_read_snapshot :: proc(state: ^State, allocator: mem.Allocator) -> Text_Bridge_Snapshot {
	if state == nil {return {comp_start_u16 = -1, comp_end_u16 = -1}}
	tb := &state.text_bridge
	sync.mutex_guard(&tb.mutex)
	out := tb.snapshot
	if out.text_utf8 != "" {
		out.text_utf8, _ = strings.clone(out.text_utf8, allocator)
	}
	return out
}

@(private)
text_bridge_pack_snapshot :: proc(snap: ^Text_Bridge_Snapshot, allocator: mem.Allocator) -> ([]u8, bool) {
	if snap == nil {return nil, false}
	HEADER_BYTES :: 132
	total := HEADER_BYTES + len(snap.text_utf8)
	buf, err := make([]u8, total, allocator)
	if err != nil {return nil, false}

	endian.put_u64(buf[0:8], .Little, snap.revision)
	endian.put_u64(buf[8:16], .Little, snap.owner.id)

	flags1: u8
	if snap.active {flags1 |= 1 << 0}
	if snap.editable {flags1 |= 1 << 1}
	if snap.password {flags1 |= 1 << 2}
	if snap.multiline {flags1 |= 1 << 3}
	if snap.autocorrect {flags1 |= 1 << 4}
	if snap.can_cut {flags1 |= 1 << 5}
	if snap.can_copy {flags1 |= 1 << 6}
	if snap.can_paste {flags1 |= 1 << 7}
	buf[16] = flags1

	flags2: u8
	if snap.can_select_all {flags2 |= 1 << 0}
	if snap.show_handles {flags2 |= 1 << 1}
	if snap.show_edit_menu {flags2 |= 1 << 2}
	if snap.long_press_dragging {flags2 |= 1 << 3}
	buf[17] = flags2

	buf[18] = u8(snap.input_kind)
	buf[19] = u8(snap.capitalization)
	buf[20] = u8(snap.return_key)

	endian.put_i32(buf[24:28], .Little, snap.sel_start_u16)
	endian.put_i32(buf[28:32], .Little, snap.sel_end_u16)
	endian.put_i32(buf[32:36], .Little, snap.comp_start_u16)
	endian.put_i32(buf[36:40], .Little, snap.comp_end_u16)

	off := 40
	rects := [5][4]f32{
		snap.field_bounds_px,
		snap.caret_rect_px,
		snap.sel_start_handle_px,
		snap.sel_end_handle_px,
		snap.sel_union_rect_px,
	}
	for r in rects {
		for v in r {
			endian.put_f32(buf[off:off+4], .Little, v)
			off += 4
		}
	}
	endian.put_u64(buf[120:128], .Little, snap.ack_seq)
	endian.put_u32(buf[128:132], .Little, u32(len(snap.text_utf8)))
	if len(snap.text_utf8) > 0 {
		copy(buf[132:], snap.text_utf8)
	}
	return buf, true
}

// Cursors & input state

@(private)
Custom_Cursor_Stored_Frame :: struct {
	rgba:        []u8,
	width:       u32,
	height:      u32,
	duration_ms: u32,
}

@(private)
Custom_Cursor_Slot :: struct {
	frames:     []Custom_Cursor_Stored_Frame,
	hot_x:      i32,
	hot_y:      i32,
	generation: u16,
	alive:      bool,
}

@(private)
Platform_Cursors :: struct {
	custom:         [dynamic]Custom_Cursor_Slot,
	applied:        Cursor_Kind,
	applied_custom: Custom_Cursor,
	has_applied:    bool,
}

@(private)
Platform_Text_Input :: struct {
	active:         bool,
	cursor:         c.int,
	owner:          Element_ID,
	input_kind:     Text_Input_Kind,
	capitalization: Text_Capitalization,
	autocorrect:    Maybe(bool),
	multiline:      bool,
	return_key:     Text_Return_Key,
}

@(private)
custom_cursor_slot :: proc(cursors: ^Platform_Cursors, id: Custom_Cursor) -> (^Custom_Cursor_Slot, bool) {
	if cursors == nil || id == 0 {return nil, false}
	idx := int(u32(id) & 0xFFFF)
	gen := u16(u32(id) >> 16)
	if idx == 0 || idx > len(cursors.custom) {return nil, false}
	slot := &cursors.custom[idx - 1]
	if !slot.alive || slot.generation != gen {return nil, false}
	return slot, true
}

@(private)
custom_cursor_slot_free :: proc(slot: ^Custom_Cursor_Slot, allocator: mem.Allocator) {
	if slot == nil {return}
	for f in slot.frames {delete(f.rgba, allocator)}
	delete(slot.frames, allocator)
	slot.frames = nil
	slot.alive = false
}

@(private)
custom_cursor_alloc :: proc(cursors: ^Platform_Cursors, frames: []Custom_Cursor_Stored_Frame, hot_x, hot_y: i32) -> (Custom_Cursor, bool) {
	if cursors == nil {return 0, false}
	for &slot, i in cursors.custom {
		if !slot.alive {
			slot.generation += 1
			if slot.generation == 0 {slot.generation = 1}
			slot.frames = frames
			slot.hot_x = hot_x
			slot.hot_y = hot_y
			slot.alive = true
			return Custom_Cursor((u32(slot.generation) << 16) | u32(i + 1)), true
		}
	}
	if len(cursors.custom) >= 0xFFFF {return 0, false}
	_, err := append(&cursors.custom, Custom_Cursor_Slot{frames = frames, hot_x = hot_x, hot_y = hot_y, generation = 1, alive = true})
	if err != nil {return 0, false}
	idx := len(cursors.custom)
	return Custom_Cursor((u32(1) << 16) | u32(idx)), true
}

create_color_cursor :: proc(
	rgba: []u8,
	width, height: u32,
	hot_x, hot_y: i32,
	ctx: ^Context = nil,
) -> (Custom_Cursor, bool) {
	state := get_context_state(ctx)
	if state == nil || width == 0 || height == 0 {return 0, false}
	byte_len := int(width * height * 4)
	if u64(width) * u64(height) * 4 > u64(len(rgba)) {return 0, false}
	if hot_x < 0 || hot_y < 0 || hot_x >= i32(width) || hot_y >= i32(height) {return 0, false}
	frames, ferr := make([]Custom_Cursor_Stored_Frame, 1, state.allocator)
	if ferr != nil {return 0, false}
	pix, perr := make([]u8, byte_len, state.allocator)
	if perr != nil {delete(frames, state.allocator); return 0, false}
	copy(pix, rgba[:byte_len])
	frames[0] = {rgba = pix, width = width, height = height, duration_ms = 0}
	id, ok := custom_cursor_alloc(&state.cursors, frames, hot_x, hot_y)
	if !ok {
		delete(pix, state.allocator)
		delete(frames, state.allocator)
	}
	return id, ok
}

create_animated_cursor :: proc(
	frames: []Custom_Cursor_Frame,
	hot_x, hot_y: i32,
	ctx: ^Context = nil,
) -> (Custom_Cursor, bool) {
	state := get_context_state(ctx)
	if state == nil || len(frames) == 0 || hot_x < 0 || hot_y < 0 {return 0, false}
	for f in frames {
		if f.width == 0 || f.height == 0 {return 0, false}
		if u64(f.width) * u64(f.height) * 4 > u64(len(f.rgba)) {return 0, false}
		if hot_x >= i32(f.width) || hot_y >= i32(f.height) {return 0, false}
	}
	stored, ferr := make([]Custom_Cursor_Stored_Frame, len(frames), state.allocator)
	if ferr != nil {return 0, false}
	for f, i in frames {
		byte_len := int(f.width * f.height * 4)
		pix, perr := make([]u8, byte_len, state.allocator)
		if perr != nil {
			for j in 0 ..< i {delete(stored[j].rgba, state.allocator)}
			delete(stored, state.allocator)
			return 0, false
		}
		copy(pix, f.rgba[:byte_len])
		stored[i] = {rgba = pix, width = f.width, height = f.height, duration_ms = f.duration_ms}
	}
	id, ok := custom_cursor_alloc(&state.cursors, stored, hot_x, hot_y)
	if !ok {
		for sf in stored {delete(sf.rgba, state.allocator)}
		delete(stored, state.allocator)
	}
	return id, ok
}

destroy_custom_cursor :: proc(cursor: Custom_Cursor, ctx: ^Context = nil) -> bool {
	state := get_context_state(ctx)
	if state == nil || cursor == 0 {return false}
	slot, ok := custom_cursor_slot(&state.cursors, cursor)
	if !ok {return false}
	if state.platform_output.custom_cursor == cursor {
		state.platform_output.custom_cursor = 0
	}
	if state.cursors.applied_custom == cursor {
		state.cursors.applied_custom = 0
		state.cursors.has_applied = false
	}
	custom_cursor_slot_free(slot, state.allocator)
	return true
}

@(private)
platform_cursors_destroy :: proc(cursors: ^Platform_Cursors) {
	alloc := cursors.custom.allocator
	for &slot in cursors.custom {
		custom_cursor_slot_free(&slot, alloc)
	}
	delete(cursors.custom)
	cursors.applied = .Default
	cursors.applied_custom = 0
	cursors.has_applied = false
}

@(private)
release_stuck_pointer :: proc(state: ^State) {
	if state == nil {return}
	pointer := &state.interaction.input.pointer
	gesture := &state.interaction.pointer_gesture
	had_capture := pointer.down || pointer.middle_down || gesture.captured_target_id.id != 0 ||
		gesture.button_press_targets[.Middle].id != 0
	pointer.down = false
	pointer.middle_down = false
	gesture^ = {}
	state.hit_test_engaged = false
	if had_capture {
		input_discard_pointer(&state.interaction)
		if !state.headless && state.platform_backend.capture_pointer != nil {
			_ = state.platform_backend.capture_pointer(state.platform_backend.data, false)
		}
		request_frame(state.ctx)
	}
}

push_event :: proc(ev: plat.Event, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	if state.is_frame_open || state.is_frame_prepared {
		plat.queue_push(&state.event_queue, ev)
		return
	}
	handle_platform_event(ev, ctx)
}

@(private)
route_platform_event :: proc(ev: plat.Event) {
	#partial switch _ in ev.payload {
	case plat.Event_App_Quit, plat.Event_Screen_Keyboard:
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested {handle_platform_event(ev, state.ctx)}
		}
		return
	case plat.Event_Metrics_Changed:
		if ev.window == plat.INVALID_WINDOW {
			for state := native_windows; state != nil; state = state.next_native_window {
				if !state.close_requested {handle_platform_event(ev, state.ctx)}
			}
			return
		}
	}
	if ev.window == plat.INVALID_WINDOW {return}
	for state := native_windows; state != nil; state = state.next_native_window {
		if window_handle(state) == ev.window {
			if !state.close_requested {handle_platform_event(ev, state.ctx)}
			return
		}
	}
}

@(private)
handle_platform_event :: proc(ev: plat.Event, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || state.is_frame_open || state.is_frame_prepared {
		log_error(
			"Sati: cannot feed event",
			"missing event or context, or a frame is prepared or open",
			"feed events between frames",
		)
		return
	}

	// Global events ignore window matching; targeted events must match this window when non-headless.
	is_global := false
	#partial switch _ in ev.payload {
	case plat.Event_App_Quit, plat.Event_Screen_Keyboard:
		is_global = true
	case plat.Event_Metrics_Changed:
		is_global = ev.window == plat.INVALID_WINDOW
	}
	if !state.headless && !is_global && ev.window != window_handle(state) {return}

	// Wake event
	if _, is_wake := ev.payload.(plat.Event_Wake); is_wake {
		state.redraw_frames = max(state.redraw_frames, 1)
		return
	}

	// Window-level events always schedule a redraw.
	#partial switch _ in ev.payload {
	case plat.Event_Window_Expose, plat.Event_Window_Resize:
		if state.native_window != plat.INVALID_WINDOW {
			state.redraw_frames = max(state.redraw_frames, 1)
		} else if !state.headless {
			request_frame(ctx)
		}
	case plat.Event_Window_Focus, plat.Event_Window_Close, plat.Event_Window_Moved, plat.Event_Window_Hit_Test,
	     plat.Event_Window_Minimized, plat.Event_Pointer_Enter, plat.Event_Pointer_Leave:
		if !state.headless {request_frame(ctx)}
	}

	// Modal child blocks user input to parent windows.
	#partial switch _ in ev.payload {
	case plat.Event_Key, plat.Event_Navigation_Back, plat.Event_Text_Commit, plat.Event_Text_Preedit,
	     plat.Event_Pointer_Move, plat.Event_Pointer_Relative, plat.Event_Pointer_Button, plat.Event_Pointer_Wheel,
	     plat.Event_Touch, plat.Event_Pinch,
	     plat.Event_Drop_Begin, plat.Event_Drop_Motion, plat.Event_Drop_File, plat.Event_Drop_Text,
	     plat.Event_Drop_Complete, plat.Event_Drop_Leave:
		for child := native_windows; child != state && child != nil; child = child.next_native_window {
			if child.modal_parent == state {return}
		}
	}

	#partial switch p in ev.payload {
	case plat.Event_App_Quit, plat.Event_Window_Close:
		state.close_requested = true

	case plat.Event_Window_Expose:
		if state.using_cpu_backend {
			state.cpu_surface.expose_commit_pending = true
		} else {
			state.gpu_expose_pending = true
		}

	case plat.Event_Window_Moved:
		if state.hit_test_engaged {release_stuck_pointer(state)}

	case plat.Event_Window_Hit_Test:
		release_stuck_pointer(state)
		state.hit_test_engaged = true

	case plat.Event_Window_Minimized:
		release_stuck_pointer(state)
		input_push(&state.interaction, {kind = .Window_Focus, focused = false})

	case plat.Event_Window_Focus:
		if !p.focused {release_stuck_pointer(state)}
		input_push(&state.interaction, {kind = .Window_Focus, focused = p.focused})

	case plat.Event_Window_Resize:
		if !state.headless {
			if state.hit_test_engaged {release_stuck_pointer(state)}
		}

	case plat.Event_Metrics_Changed:
		if !state.headless {
			request_frame(ctx)
		}

	case plat.Event_Screen_Keyboard:
		state.metrics.keyboard_visible = p.visible
		if !p.visible {state.metrics.keyboard_inset = 0}
		request_frame(ctx)

	case plat.Event_Pointer_Enter:
		state.interaction.input.pointer.position = {p.x, p.y}

	case plat.Event_Pointer_Leave:
		pointer := &state.interaction.input.pointer
		if state.hit_test_engaged {release_stuck_pointer(state)}
		if !pointer.down && !pointer.middle_down {pointer.position = {-1, -1}}

	case plat.Event_Pointer_Move:
		if state.hit_test_engaged && !p.left_down {
			release_stuck_pointer(state)
		}
		state.interaction.input.pointer.position = {p.x, p.y}
		state.pointer_pressure = p.pressure
		state.pointer_tilt = {p.tilt_x, p.tilt_y}
		input_push(&state.interaction, {
			kind         = .Pointer_Move,
			position     = {p.x, p.y},
			pointer_kind = p.kind,
			timestamp_ns = ev.timestamp_ns,
		})

	case plat.Event_Pointer_Relative:
		state.pointer_delta += {p.dx, p.dy}
		request_frame(ctx)

	case plat.Event_Pointer_Button:
		state.hit_test_engaged = false
		state.interaction.input.pointer.position = {p.x, p.y}
		kind: Input_Event_Kind = p.pressed ? .Pointer_Down : .Pointer_Up
		if p.button == .Left || p.button == .Middle {
			pointer := &state.interaction.input.pointer
			if p.button == .Left {pointer.down = p.pressed}
			else {pointer.middle_down = p.pressed}
			if !state.headless && state.platform_backend.capture_pointer != nil {
				_ = state.platform_backend.capture_pointer(state.platform_backend.data, pointer.down || pointer.middle_down)
			}
		}
		input_push(&state.interaction, {
			kind         = kind,
			position     = {p.x, p.y},
			button       = p.button,
			pointer_kind = p.kind,
			modifiers    = p.mods,
			click_count  = p.clicks,
			timestamp_ns = ev.timestamp_ns,
		})

	case plat.Event_Pointer_Wheel:
		if p.dx != 0 || p.dy != 0 {
			input_push(&state.interaction, {
				kind        = .Wheel,
				wheel_delta = {p.dx, p.dy},
				modifiers   = p.mods,
				position    = {p.x, p.y},
			})
		}

	case plat.Event_Touch:
		pos := [2]f32{p.x, p.y}
		if p.normalized {
			vp := state.layout.viewport
			if !(vp.x > 0 && vp.y > 0) && !state.headless {
				vp, _, _ = window_layout_metrics(state)
			}
			pos = {p.x * vp.x, p.y * vp.y}
		}
		kind: Input_Event_Kind = .Touch_Move
		switch p.phase {
		case .Down:   kind = .Touch_Down
		case .Move:   kind = .Touch_Move
		case .Up:     kind = .Touch_Up
		case .Cancel: kind = .Touch_Cancel
		}
		input_push(&state.interaction, {
			kind         = kind,
			position     = pos,
			pointer_kind = .Touch,
			pointer_id   = p.id,
			timestamp_ns = ev.timestamp_ns,
		})

	case plat.Event_Pinch:
		input_push(&state.interaction, {
			kind         = .Pinch,
			position     = state.interaction.input.pointer.position,
			pointer_kind = .Touch,
			pinch_scale  = p.scale,
			timestamp_ns = ev.timestamp_ns,
		})

	case plat.Event_Navigation_Back:
		input_push(&state.interaction, {kind = .Navigation_Back, timestamp_ns = ev.timestamp_ns})

	case plat.Event_Key:
		if p.key == .None && p.scancode == 0 {return}
		input_push(&state.interaction, {
			kind         = p.pressed ? .Key_Down : .Key_Up,
			key          = p.key,
			scancode     = p.scancode,
			modifiers    = p.mods,
			repeat       = p.repeat,
			timestamp_ns = ev.timestamp_ns,
		})

	case plat.Event_Text_Commit:
		input_push_text(&state.interaction, p.text, {p.owner}, p.delete_before, p.delete_after, ev.timestamp_ns)

	case plat.Event_Text_Preedit:
		start, length := i32(-1), i32(-1)
		if p.cursor_begin >= 0 && p.cursor_end >= 0 {
			begin := text_snap_utf8(p.text, int(min(p.cursor_begin, p.cursor_end)))
			end := text_snap_utf8(p.text, int(max(p.cursor_begin, p.cursor_end)))
			start = i32(utf8.rune_count(p.text[:begin]))
			length = i32(utf8.rune_count(p.text[begin:end]))
		}
		input_push_text_edit(&state.interaction, p.text, start, length, {p.owner})

	case plat.Event_Drop_Begin:
		input_push_external_drop(&state.interaction, .Begin, {p.x, p.y}, "")
	case plat.Event_Drop_Motion:
		input_push_external_drop(&state.interaction, .Position, {p.x, p.y}, "")
	case plat.Event_Drop_File:
		input_push_external_drop(&state.interaction, .File, {p.x, p.y}, p.path)
	case plat.Event_Drop_Text:
		input_push_external_drop(&state.interaction, .Text, {p.x, p.y}, p.text)
	case plat.Event_Drop_Leave:
		input_push_external_drop(&state.interaction, .Leave, {})
	case plat.Event_Drop_Complete:
		input_push_external_drop(&state.interaction, .Complete, {p.x, p.y}, "")
	}
}

Popup_Placement :: plat.Popup_Placement

// Desktop native OS popup windows (Wayland xdg_popup + xdg_positioner, Win32 WS_POPUP).
when (ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android) || ODIN_OS == .Windows {
	open_popup_window :: proc(
		parent: ^Context,
		offset: [2]i32,
		size: [2]i32,
		build_ui: proc(ctx: ^Context),
		tooltip := false,
		ctx: ^Context = nil,
	) -> Error {
		return open_anchored_popup_window(
			parent,
			Bounds{f32(offset.x), f32(offset.y - 1), 1, 1},
			size,
			build_ui,
			.Below_Start,
			tooltip,
			ctx,
		)
	}

	// Opens a real OS-level popup surface (xdg_popup on Wayland, WS_POPUP on Windows)
	// anchored to a parent widget's Bounds with automatic flip/slide positioning so menus,
	// dropdowns, and tooltips can extend cleanly outside the parent window's bounds.
	open_anchored_popup_window :: proc(
		parent: ^Context,
		anchor: Bounds,
		size: [2]i32,
		build_ui: proc(ctx: ^Context),
		placement: Popup_Placement = .Below_Start,
		tooltip := false,
		ctx: ^Context = nil,
	) -> Error {
		parent_state := window_state(parent)
		if parent_state == nil || build_ui == nil {return .Invalid_Options}
		if size.x <= 0 || size.y <= 0 {return .Invalid_Options}
		opts := DEFAULT_WINDOW
		opts.window_flags = {.HIGH_PIXEL_DENSITY, .TRANSPARENT}
		if tooltip {
			opts.window_flags += {.TOOLTIP}
		} else {
			opts.window_flags += {.POPUP_MENU}
		}
		anchor_rect := [4]i32{
			i32(math.round(anchor.x)),
			i32(math.round(anchor.y)),
			max(i32(math.round(anchor.width)), i32(1)),
			max(i32(math.round(anchor.height)), i32(1)),
		}
		return init_context(
			nil,
			size.x,
			size.y,
			false,
			{},
			opts,
			build_ui,
			ctx,
			popup_anchor = anchor_rect,
			popup_placement = placement,
			native_popup_parent = parent_state.native_window != plat.INVALID_WINDOW ? parent_state : nil,
		)
	}
}

// Android services

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET == .Android {
	@(private)
	jint :: i32
	@(private)
	jlong :: i64
	@(private)
	jfloat :: f32
	@(private)
	jboolean :: u8
	@(private)
	jbyte :: i8
	@(private)
	jsize :: jint
	@(private)
	jobject :: distinct rawptr
	@(private)
	jclass :: distinct jobject
	@(private)
	jstring :: distinct jobject
	@(private)
	jbyteArray :: distinct jobject
	@(private)
	jobjectArray :: distinct jobject
	@(private)
	jmethodID :: distinct rawptr
	@(private)
	jvalue :: struct #raw_union {
		z: jboolean,
		b: jbyte,
		c: u16,
		s: i16,
		i: jint,
		j: jlong,
		f: jfloat,
		d: f64,
		l: jobject,
	}
	#assert(size_of(jvalue) == 8)

	@(private)
	JNIEnv :: ^JNINativeInterface
	@(private)
	JavaVM :: ^JNIInvokeInterface

	@(private)
	JNIInvokeInterface :: struct {
		reserved0:                  rawptr,
		reserved1:                  rawptr,
		reserved2:                  rawptr,
		DestroyJavaVM:              proc "c" (vm: ^JavaVM) -> jint,
		AttachCurrentThread:        proc "c" (vm: ^JavaVM, penv: ^^JNIEnv, args: rawptr) -> jint,
		DetachCurrentThread:        proc "c" (vm: ^JavaVM) -> jint,
		GetEnv:                     proc "c" (vm: ^JavaVM, penv: ^rawptr, version: jint) -> jint,
		AttachCurrentThreadAsDaemon: proc "c" (vm: ^JavaVM, penv: ^^JNIEnv, args: rawptr) -> jint,
	}

	@(private)
	JNINativeInterface :: struct {
		table: [232]rawptr,
	}

	@(private) JNI_VERSION_1_6 :: 0x00010006
	@(private) JNI_OK :: 0
	@(private) JNI_EDETACHED :: -2

	@(private)
	jni_find_class :: proc "c" (env: ^JNIEnv, name: cstring) -> jclass {
		fn := cast(proc "c" (^JNIEnv, cstring) -> jclass)env^.table[6]
		return fn(env, name)
	}
	@(private)
	jni_exception_check :: proc "c" (env: ^JNIEnv) -> bool {
		fn := cast(proc "c" (^JNIEnv) -> jboolean)env^.table[228]
		return fn(env) != 0
	}
	@(private)
	jni_exception_clear :: proc "c" (env: ^JNIEnv) {
		fn := cast(proc "c" (^JNIEnv))env^.table[17]
		fn(env)
	}
	@(private)
	jni_new_global_ref :: proc "c" (env: ^JNIEnv, obj: jobject) -> jobject {
		fn := cast(proc "c" (^JNIEnv, jobject) -> jobject)env^.table[21]
		return fn(env, obj)
	}
	@(private)
	jni_delete_global_ref :: proc "c" (env: ^JNIEnv, obj: jobject) {
		fn := cast(proc "c" (^JNIEnv, jobject))env^.table[22]
		fn(env, obj)
	}
	@(private)
	jni_delete_local_ref :: proc "c" (env: ^JNIEnv, obj: jobject) {
		fn := cast(proc "c" (^JNIEnv, jobject))env^.table[23]
		fn(env, obj)
	}
	@(private)
	jni_get_object_class :: proc "c" (env: ^JNIEnv, obj: jobject) -> jclass {
		fn := cast(proc "c" (^JNIEnv, jobject) -> jclass)env^.table[31]
		return fn(env, obj)
	}
	@(private)
	jni_get_method_id :: proc "c" (env: ^JNIEnv, cls: jclass, name, sig: cstring) -> jmethodID {
		fn := cast(proc "c" (^JNIEnv, jclass, cstring, cstring) -> jmethodID)env^.table[33]
		return fn(env, cls, name, sig)
	}
	@(private)
	jni_call_object_method_a :: proc "c" (env: ^JNIEnv, obj: jobject, mid: jmethodID, args: [^]jvalue) -> jobject {
		fn := cast(proc "c" (^JNIEnv, jobject, jmethodID, [^]jvalue) -> jobject)env^.table[36]
		return fn(env, obj, mid, args)
	}
	@(private)
	jni_call_boolean_method_a :: proc "c" (env: ^JNIEnv, obj: jobject, mid: jmethodID, args: [^]jvalue) -> jboolean {
		fn := cast(proc "c" (^JNIEnv, jobject, jmethodID, [^]jvalue) -> jboolean)env^.table[39]
		return fn(env, obj, mid, args)
	}
	@(private)
	jni_call_void_method_a :: proc "c" (env: ^JNIEnv, obj: jobject, mid: jmethodID, args: [^]jvalue) {
		fn := cast(proc "c" (^JNIEnv, jobject, jmethodID, [^]jvalue))env^.table[63]
		fn(env, obj, mid, args)
	}
	@(private)
	jni_new_string_utf :: proc "c" (env: ^JNIEnv, utf: cstring) -> jstring {
		fn := cast(proc "c" (^JNIEnv, cstring) -> jstring)env^.table[167]
		return fn(env, utf)
	}
	@(private)
	jni_get_string_utf_chars :: proc "c" (env: ^JNIEnv, str: jstring, is_copy: ^jboolean = nil) -> cstring {
		fn := cast(proc "c" (^JNIEnv, jstring, ^jboolean) -> cstring)env^.table[169]
		return fn(env, str, is_copy)
	}
	@(private)
	jni_release_string_utf_chars :: proc "c" (env: ^JNIEnv, str: jstring, chars: cstring) {
		fn := cast(proc "c" (^JNIEnv, jstring, cstring))env^.table[170]
		fn(env, str, chars)
	}
	@(private)
	jni_get_array_length :: proc "c" (env: ^JNIEnv, arr: jobject) -> jsize {
		fn := cast(proc "c" (^JNIEnv, jobject) -> jsize)env^.table[171]
		return fn(env, arr)
	}
	@(private)
	jni_new_object_array :: proc "c" (env: ^JNIEnv, len: jsize, cls: jclass, init: jobject) -> jobjectArray {
		fn := cast(proc "c" (^JNIEnv, jsize, jclass, jobject) -> jobjectArray)env^.table[172]
		return fn(env, len, cls, init)
	}
	@(private)
	jni_set_object_array_element :: proc "c" (env: ^JNIEnv, arr: jobjectArray, idx: jsize, val: jobject) {
		fn := cast(proc "c" (^JNIEnv, jobjectArray, jsize, jobject))env^.table[174]
		fn(env, arr, idx, val)
	}
	@(private)
	jni_new_byte_array :: proc "c" (env: ^JNIEnv, len: jsize) -> jbyteArray {
		fn := cast(proc "c" (^JNIEnv, jsize) -> jbyteArray)env^.table[176]
		return fn(env, len)
	}
	@(private)
	jni_get_byte_array_region :: proc "c" (env: ^JNIEnv, arr: jbyteArray, start, len: jsize, buf: [^]jbyte) {
		fn := cast(proc "c" (^JNIEnv, jbyteArray, jsize, jsize, [^]jbyte))env^.table[200]
		fn(env, arr, start, len, buf)
	}
	@(private)
	jni_set_byte_array_region :: proc "c" (env: ^JNIEnv, arr: jbyteArray, start, len: jsize, buf: [^]jbyte) {
		fn := cast(proc "c" (^JNIEnv, jbyteArray, jsize, jsize, [^]jbyte))env^.table[208]
		fn(env, arr, start, len, buf)
	}
	@(private)
	jni_get_java_vm :: proc "c" (env: ^JNIEnv, vm: ^^JavaVM) -> jint {
		fn := cast(proc "c" (^JNIEnv, ^^JavaVM) -> jint)env^.table[219]
		return fn(env, vm)
	}

	@(private)
	g_android_mutex: sync.Mutex
	@(private)
	g_android_vm: ^JavaVM
	@(private)
	g_android_activity: jobject
	@(private)
	g_android_string_class: jclass
	@(private)
	g_android_state: ^State
	@(private)
	g_mid_sync_text_bridge: jmethodID
	@(private)
	g_mid_set_back_intercept: jmethodID
	@(private)
	g_mid_perform_haptic: jmethodID
	@(private)
	g_mid_show_alert_async: jmethodID
	@(private)
	g_mid_show_popup_menu_async: jmethodID
	@(private)
	g_mid_rasterize_emoji: jmethodID
	@(private)
	g_mid_set_rich_clipboard: jmethodID
	@(private)
	g_mid_get_styled_clipboard_payload: jmethodID
	@(private)
	g_mid_text_preferences: jmethodID
	@(private)
	g_mid_open_url: jmethodID
	@(private)
	g_mid_show_file_dialog: jmethodID
	@(private)
	g_mid_set_pointer_icon: jmethodID
	@(private)
	g_mid_set_refresh_rate: jmethodID
	@(private)
	g_mid_shape_text: jmethodID
	@(private)
	g_mid_rasterize_glyph: jmethodID
	@(private)
	g_text_preferences_pending: bool
	@(private)
	g_android_insets_valid: bool
	@(private)
	g_android_insets_px: [5]jint

	@(private)
	android_with_env :: proc() -> (env: ^JNIEnv, attached: bool, ok: bool) {
		if g_android_vm == nil {return nil, false, false}
		raw_env: rawptr
		res := g_android_vm^.GetEnv(g_android_vm, &raw_env, JNI_VERSION_1_6)
		if res == JNI_OK {
			return cast(^JNIEnv)raw_env, false, true
		}
		if res == JNI_EDETACHED {
			if g_android_vm^.AttachCurrentThread(g_android_vm, &env, nil) == JNI_OK {
				return env, true, true
			}
		}
		return nil, false, false
	}

	@(private)
	android_platform_capabilities :: proc() -> Platform_Capabilities {
		return {
			.Native_File_Dialog,
			.Native_Folder_Dialog,
			.Native_Alert,
			.Native_Edit_Menu,
			.Native_Selection_Handles,
			.Touch_Screen,
			.Haptics,
			.Accessibility,
		}
	}

	@(private)
	android_platform_init :: proc(state: ^State) {
		sync.mutex_guard(&g_android_mutex)
		g_android_state = state
		vm_raw, act_raw := plat.android_get_java_vm_and_activity()
		if vm_raw == nil || act_raw == nil {return}
		g_android_vm = cast(^JavaVM)vm_raw
		env, attached, ok := android_with_env()
		if !ok || env == nil {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		act := jobject(act_raw)
		if g_android_activity != nil {
			jni_delete_global_ref(env, g_android_activity)
		}
		g_android_activity = jni_new_global_ref(env, act)
		cls := jni_get_object_class(env, act)
		if cls != nil {
			defer jni_delete_local_ref(env, jobject(cls))
			g_mid_sync_text_bridge = jni_get_method_id(env, cls, "syncTextBridge", "(JZI)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_sync_text_bridge = nil}
			android_accessibility_init_java(env, cls)
			g_mid_set_back_intercept = jni_get_method_id(env, cls, "setBackIntercept", "(Z)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_set_back_intercept = nil}
			g_mid_perform_haptic = jni_get_method_id(env, cls, "performHaptic", "(I)Z")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_perform_haptic = nil}
			g_mid_show_alert_async = jni_get_method_id(env, cls, "showAlertAsync", "(JLjava/lang/String;Ljava/lang/String;I[Ljava/lang/String;II)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_show_alert_async = nil}
			g_mid_show_popup_menu_async = jni_get_method_id(env, cls, "showPopupMenuAsync", "(JII[Ljava/lang/String;[Z)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_show_popup_menu_async = nil}
			g_mid_rasterize_emoji = jni_get_method_id(env, cls, "rasterizeSystemEmoji", "([BI)[B")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_rasterize_emoji = nil}
			g_mid_set_rich_clipboard = jni_get_method_id(env, cls, "setRichClipboardPayload", "([B)Z")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_set_rich_clipboard = nil}
			g_mid_get_styled_clipboard_payload = jni_get_method_id(env, cls, "getStyledClipboardPayload", "()[B")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_get_styled_clipboard_payload = nil}
			g_mid_text_preferences = jni_get_method_id(env, cls, "getTextPreferences", "()[F")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_text_preferences = nil}
			g_mid_open_url = jni_get_method_id(env, cls, "openUrl", "(Ljava/lang/String;)Z")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_open_url = nil}
			g_mid_show_file_dialog = jni_get_method_id(env, cls, "showFileDialogAsync", "(JIZLjava/lang/String;)Z")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_show_file_dialog = nil}
			g_mid_set_pointer_icon = jni_get_method_id(env, cls, "setPointerIconKind", "(I)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_set_pointer_icon = nil}
			g_mid_set_refresh_rate = jni_get_method_id(env, cls, "setPreferredRefreshRate", "(F)V")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_set_refresh_rate = nil}
			g_mid_shape_text = jni_get_method_id(env, cls, "measureAndShapeText", "(Ljava/lang/String;F[BZ)[B")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_shape_text = nil}
			g_mid_rasterize_glyph = jni_get_method_id(env, cls, "rasterizeGlyph", "(Ljava/lang/String;FII)[B")
			if jni_exception_check(env) {jni_exception_clear(env); g_mid_rasterize_glyph = nil}
			g_text_preferences_pending = true
		}
		str_cls := jni_find_class(env, "java/lang/String")
		if str_cls != nil {
			g_android_string_class = cast(jclass)jni_new_global_ref(env, jobject(str_cls))
			jni_delete_local_ref(env, jobject(str_cls))
		}
		if g_android_insets_valid && state != nil {
			scale := state.metrics.ui_scale > 0 ? state.metrics.ui_scale : 1
			state.metrics.safe_area = {
				left   = f32(max(g_android_insets_px[0], 0)) / scale,
				top    = f32(max(g_android_insets_px[1], 0)) / scale,
				right  = f32(max(g_android_insets_px[2], 0)) / scale,
				bottom = f32(max(g_android_insets_px[3], 0)) / scale,
			}
			state.metrics.keyboard_inset = f32(max(g_android_insets_px[4], 0)) / scale
			state.metrics.keyboard_visible = g_android_insets_px[4] > 0
		}
	}

	@(private)
	android_platform_shutdown :: proc(state: ^State) {
		sync.mutex_guard(&g_android_mutex)
		if g_android_state == state {g_android_state = nil}
		env, attached, ok := android_with_env()
		if ok {
			if g_android_activity != nil {
				jni_delete_global_ref(env, g_android_activity)
				g_android_activity = nil
			}
			if g_android_string_class != nil {
				jni_delete_global_ref(env, jobject(g_android_string_class))
				g_android_string_class = nil
			}
			if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		}
		g_mid_sync_text_bridge = nil
		android_accessibility_shutdown()
		g_mid_set_back_intercept = nil
		g_mid_perform_haptic = nil
		g_mid_show_alert_async = nil
		g_mid_show_popup_menu_async = nil
		g_mid_rasterize_emoji = nil
		g_mid_set_rich_clipboard = nil
		g_mid_get_styled_clipboard_payload = nil
		g_mid_text_preferences = nil
		g_mid_open_url = nil
		g_mid_show_file_dialog = nil
		g_mid_set_pointer_icon = nil
		g_mid_set_refresh_rate = nil
		g_mid_shape_text = nil
		g_mid_rasterize_glyph = nil
		g_text_preferences_pending = false
	}

	@(private)
	android_sync_text_preferences :: proc(state: ^State) -> bool {
		sync.mutex_guard(&g_android_mutex)
		if state != g_android_state || !g_text_preferences_pending {return false}
		g_text_preferences_pending = false
		if g_android_activity == nil || g_mid_text_preferences == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		result := jni_call_object_method_a(env, g_android_activity, g_mid_text_preferences, nil)
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		if result == nil {return false}
		defer jni_delete_local_ref(env, result)
		values: [102]jfloat
		if jni_get_array_length(env, result) != len(values) {return false}
		get_float_region := cast(proc "c" (^JNIEnv, jobject, jsize, jsize, [^]jfloat))env^.table[205]
		get_float_region(env, result, 0, len(values), raw_data(values[:]))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		if !(values[0] > 0) || !is_finite_f32(values[0]) {return false}
		for size in values[2:] {
			if !(size > 0) || !is_finite_f32(size) {return false}
		}
		state.metrics.font_scale = values[0]
		state.metrics.reduced_motion = values[1] != 0
		copy(state.text_size_curve[1:], values[2:])
		return true
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnTextPreferencesChanged :: proc "c" (_: ^JNIEnv, _: jclass) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		g_text_preferences_pending = true
		if g_android_state != nil {request_frame(g_android_state.ctx)}
	}

	android_set_rich_clipboard :: proc(payload: string) -> bool {
		if g_android_activity == nil || g_mid_set_rich_clipboard == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		payload_arr := jni_new_byte_array(env, jsize(len(payload)))
		if payload_arr == nil {
			if jni_exception_check(env) {jni_exception_clear(env)}
			return false
		}
		defer jni_delete_local_ref(env, jobject(payload_arr))
		if len(payload) > 0 {jni_set_byte_array_region(env, payload_arr, 0, jsize(len(payload)), cast([^]jbyte)raw_data(payload))}
		args := [1]jvalue{{l = jobject(payload_arr)}}
		result := jni_call_boolean_method_a(env, g_android_activity, g_mid_set_rich_clipboard, &args[0])
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return result != 0
	}

	android_get_styled_clipboard_payload :: proc(allocator: mem.Allocator) -> ([]u8, bool) {
		if g_android_activity == nil || g_mid_get_styled_clipboard_payload == nil {return nil, false}
		env, attached, ok := android_with_env()
		if !ok {return nil, false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		obj := jni_call_object_method_a(env, g_android_activity, g_mid_get_styled_clipboard_payload, nil)
		if jni_exception_check(env) {jni_exception_clear(env); return nil, false}
		if obj == nil {return nil, false}
		defer jni_delete_local_ref(env, obj)
		n := int(jni_get_array_length(env, obj))
		if n <= 0 || n > 1024 * 1024 {return nil, false}
		out, err := make([]u8, n, allocator)
		if err != nil {return nil, false}
		jni_get_byte_array_region(env, cast(jbyteArray)obj, 0, jsize(n), cast([^]jbyte)raw_data(out))
		if jni_exception_check(env) {jni_exception_clear(env); delete(out, allocator); return nil, false}
		return out, true
	}

	@(private)
	android_text_bridge_sync :: proc(state: ^State, snap: ^Text_Bridge_Snapshot) {
		if state == nil || snap == nil || g_android_activity == nil || g_mid_sync_text_bridge == nil {return}
		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [3]jvalue{
			{j = jlong(snap.revision)},
			{z = snap.active ? 1 : 0},
			{i = jint(state.text_bridge.ime_show_seq)},
		}
		jni_call_void_method_a(env, g_android_activity, g_mid_sync_text_bridge, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_text_bridge_edit_menu :: proc(_: ^State, _: bool, _: Bounds) {}

	@(private)
	android_set_back_intercept :: proc(_: ^State, intercept: bool) {
		if g_android_activity == nil || g_mid_set_back_intercept == nil {return}
		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [1]jvalue{{z = intercept ? 1 : 0}}
		jni_call_void_method_a(env, g_android_activity, g_mid_set_back_intercept, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_trigger_haptic :: proc(_: rawptr, kind: Haptic_Kind) -> bool {
		if g_android_activity == nil || g_mid_perform_haptic == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [1]jvalue{{i = jint(kind)}}
		res := jni_call_boolean_method_a(env, g_android_activity, g_mid_perform_haptic, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return res != 0
	}

	@(private)
	android_show_alert :: proc(_: ^State, req: Alert_Request) -> bool {
		if g_android_activity == nil || g_mid_show_alert_async == nil || g_android_string_class == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		c_title, _ := strings.clone_to_cstring(req.config.title, context.temp_allocator)
		c_msg, _ := strings.clone_to_cstring(req.config.message, context.temp_allocator)
		j_title := jni_new_string_utf(env, c_title != nil ? c_title : "")
		j_msg := jni_new_string_utf(env, c_msg != nil ? c_msg : "")
		defer {
			if j_title != nil {jni_delete_local_ref(env, jobject(j_title))}
			if j_msg != nil {jni_delete_local_ref(env, jobject(j_msg))}
		}

		btn_count := len(req.config.buttons)
		j_btns := jni_new_object_array(env, jsize(btn_count), g_android_string_class, nil)
		if j_btns == nil {return false}
		defer jni_delete_local_ref(env, jobject(j_btns))
		for b, i in req.config.buttons {
			cb, _ := strings.clone_to_cstring(b, context.temp_allocator)
			jb := jni_new_string_utf(env, cb != nil ? cb : "")
			jni_set_object_array_element(env, j_btns, jsize(i), jobject(jb))
			if jb != nil {jni_delete_local_ref(env, jobject(jb))}
		}

		args := [7]jvalue{
			{j = jlong(req.handle)},
			{l = jobject(j_title)},
			{l = jobject(j_msg)},
			{i = jint(req.config.severity)},
			{l = jobject(j_btns)},
			{i = jint(req.config.default_button)},
			{i = jint(req.config.cancel_button)},
		}
		jni_call_void_method_a(env, g_android_activity, g_mid_show_alert_async, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return true
	}

	@(private)
	android_show_popup_menu :: proc(_: ^State, _: ^Popup_Menu_Request) -> bool {
		return false
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnInsetsChanged :: proc "c" (
		_: ^JNIEnv, _: jclass, l, t, r, b, ime_bottom_px: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		g_android_insets_px = {l, t, r, b, ime_bottom_px}
		g_android_insets_valid = true
		state := g_android_state
		if state == nil {return}
		scale := state.metrics.ui_scale > 0 ? state.metrics.ui_scale : 1
		state.metrics.safe_area = {
			left   = f32(max(l, 0)) / scale,
			top    = f32(max(t, 0)) / scale,
			right  = f32(max(r, 0)) / scale,
			bottom = f32(max(b, 0)) / scale,
		}
		ime_dp := f32(max(ime_bottom_px, 0)) / scale
		state.metrics.keyboard_inset = ime_dp
		state.metrics.keyboard_visible = ime_bottom_px > 0
		request_frame(state.ctx)
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnAlertResult :: proc "c" (
		_: ^JNIEnv, _: jclass, handle: jlong, btn_index: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		status: Dialog_Status = btn_index >= 0 ? .Accepted : .Cancelled
		dialog_complete_alert(state, Dialog_Handle(handle), status, int(btn_index))
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnPopupMenuResult :: proc "c" (
		_: ^JNIEnv, _: jclass, handle: jlong, index: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		_ = handle; _ = index
		request_frame(state.ctx)
	}

	@(export)
	Java_org_sati_SatiActivity_nativeWakeFrame :: proc "c" (_: ^JNIEnv, _: jclass) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		if g_android_state != nil {request_frame(g_android_state.ctx)}
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnAccessibilityAction :: proc "c" (
		env: ^JNIEnv, _: jclass, target_id: jlong, action: jint, a, b: jint, text_array: jbyteArray,
	) -> jboolean {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		if target_id == 0 {return 0}
		if g_android_state == nil {return 0}
		text: string
		if text_array != nil {
			length := int(jni_get_array_length(env, jobject(text_array)))
			if length < 0 || length > 1024 * 1024 {return 0}
			if length > 0 {
				bytes, err := make([]u8, length, context.temp_allocator)
				if err != nil {return 0}
				jni_get_byte_array_region(env, text_array, 0, jsize(length), cast([^]jbyte)raw_data(bytes))
				if jni_exception_check(env) {jni_exception_clear(env); return 0}
				text = string(bytes)
			}
		}
		ok := android_accessibility_queue_action(Element_ID{u64(target_id)}, u8(action), a, b, text)
		return ok ? 1 : 0
	}

	@(export)
	Java_org_sati_SatiTextBridge_nativeGetTextSnapshot :: proc "c" (env: ^JNIEnv, _: jclass) -> jbyteArray {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil || env == nil {return nil}
		snap := text_bridge_read_snapshot(state, state.allocator)
		defer text_bridge_free_snapshot(&snap, state.allocator)
		packed, ok := text_bridge_pack_snapshot(&snap, state.allocator)
		if !ok {return nil}
		defer delete(packed, state.allocator)
		arr := jni_new_byte_array(env, jsize(len(packed)))
		if arr == nil {return nil}
		if len(packed) > 0 {
			jni_set_byte_array_region(env, arr, 0, jsize(len(packed)), cast([^]jbyte)raw_data(packed))
		}
		return arr
	}

	@(export)
	Java_org_sati_SatiTextBridge_nativePushTextCommand :: proc "c" (
		env: ^JNIEnv, _: jclass,
		kind: jint, owner, expected_rev, seq: jlong,
		text_utf8: jbyteArray, start_u16, end_u16, flags: jint,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		in_cp := (flags & 1) != 0
		has_cursor := (flags & 2) != 0
		cmd := Text_Command{
			kind              = Text_Command_Kind(kind),
			target_owner      = {u64(owner)},
			expected_revision = u64(expected_rev),
			seq               = u64(seq),
			start_u16         = i32(start_u16),
			end_u16           = i32(end_u16),
			cursor_pos_u16    = i32(end_u16),
			has_cursor_pos    = has_cursor,
			in_codepoints     = in_cp,
		}
		if env != nil && text_utf8 != nil {
			n := int(jni_get_array_length(env, jobject(text_utf8)))
			if n > 0 {
				buf, err := make([]u8, n, state.allocator)
				if err == nil {
					defer delete(buf, state.allocator)
					jni_get_byte_array_region(env, text_utf8, 0, jsize(n), cast([^]jbyte)raw_data(buf))
					if jni_exception_check(env) {
						jni_exception_clear(env)
					} else {
						cmd.text = string(buf)
						text_bridge_push_command(state, cmd)
						return
					}
				}
			}
		}
		text_bridge_push_command(state, cmd)
	}

	@(export)
	Java_org_sati_SatiSelectionOverlay_nativeTextHandleDrag :: proc "c" (
		_: ^JNIEnv, _: jclass, owner: jlong, which: jint, x_px, y_px: jfloat, done: jboolean,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil {return}
		scale := state.layout.pixel_density > 0 ? state.layout.pixel_density : 1
		text_bridge_push_command(state, {
			kind         = .Drag_Handle,
			target_owner = {u64(owner)},
			handle_kind  = Text_Handle_Kind(which),
			pos_dp       = {f32(x_px) / scale, f32(y_px) / scale},
			drag_done    = done != 0,
		})
	}

	@(private)
	android_rasterize_system_emoji :: proc(utf8_text: string, pixel_size: i32, allocator := context.temp_allocator) -> (pixels: []u8, width, height: i32, ok: bool) {
		if len(utf8_text) == 0 || pixel_size <= 0 || g_android_activity == nil || g_mid_rasterize_emoji == nil {
			return nil, 0, 0, false
		}
		env, attached, env_ok := android_with_env()
		if !env_ok {return nil, 0, 0, false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		size := min(pixel_size, 512)
		in_arr := jni_new_byte_array(env, jsize(len(utf8_text)))
		if in_arr == nil {
			if jni_exception_check(env) {jni_exception_clear(env)}
			return nil, 0, 0, false
		}
		defer jni_delete_local_ref(env, jobject(in_arr))
		jni_set_byte_array_region(env, in_arr, 0, jsize(len(utf8_text)), cast([^]jbyte)raw_data(utf8_text))

		args := [2]jvalue{{l = jobject(in_arr)}, {i = jint(size)}}
		out_obj := jni_call_object_method_a(env, g_android_activity, g_mid_rasterize_emoji, &args[0])
		if jni_exception_check(env) {
			jni_exception_clear(env)
			if out_obj != nil {jni_delete_local_ref(env, out_obj)}
			return nil, 0, 0, false
		}
		if out_obj == nil {return nil, 0, 0, false}
		defer jni_delete_local_ref(env, out_obj)

		out_arr := cast(jbyteArray)out_obj
		out_len := int(jni_get_array_length(env, out_obj))
		expected := int(size) * int(size) * 4
		if out_len != expected {return nil, 0, 0, false}

		buf, alloc_err := make([]u8, out_len, allocator)
		if alloc_err != nil {return nil, 0, 0, false}
		jni_get_byte_array_region(env, out_arr, 0, jsize(out_len), cast([^]jbyte)raw_data(buf))
		return buf, size, size, true
	}

	@(private)
	android_open_url :: proc(_: rawptr, url: string) -> bool {
		if len(url) == 0 || g_android_activity == nil || g_mid_open_url == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		c_url, err := strings.clone_to_cstring(url, context.temp_allocator)
		if err != nil {return false}
		j_url := jni_new_string_utf(env, c_url)
		if j_url == nil {
			if jni_exception_check(env) {jni_exception_clear(env)}
			return false
		}
		defer jni_delete_local_ref(env, jobject(j_url))
		args := [1]jvalue{{l = jobject(j_url)}}
		res := jni_call_boolean_method_a(env, g_android_activity, g_mid_open_url, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return res != 0
	}

	@(private)
	android_show_file_dialog :: proc(_: ^State, req: File_Dialog_Request) -> bool {
		if g_android_activity == nil || g_mid_show_file_dialog == nil {return false}
		env, attached, ok := android_with_env()
		if !ok {return false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		j_name: jstring = nil
		if len(req.config.default_location) > 0 {
			if c_name, err := strings.clone_to_cstring(req.config.default_location, context.temp_allocator); err == nil {
				j_name = jni_new_string_utf(env, c_name)
				if jni_exception_check(env) {jni_exception_clear(env); j_name = nil}
			}
		}
		defer if j_name != nil {jni_delete_local_ref(env, jobject(j_name))}
		args := [4]jvalue{
			{j = jlong(req.handle)},
			{i = jint(req.kind)},
			{z = req.config.allow_many ? 1 : 0},
			{l = jobject(j_name)},
		}
		res := jni_call_boolean_method_a(env, g_android_activity, g_mid_show_file_dialog, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env); return false}
		return res != 0
	}

	@(export)
	Java_org_sati_SatiActivity_nativeOnFileDialogResult :: proc "c" (
		env: ^JNIEnv, _: jclass, handle: jlong, uris: jobjectArray,
	) {
		context = runtime.default_context()
		sync.mutex_guard(&g_android_mutex)
		state := g_android_state
		if state == nil || handle == 0 {return}
		if env == nil || uris == nil {
			dialog_complete_file(state, Dialog_Handle(handle), .Cancelled, nil)
			return
		}
		count := int(jni_get_array_length(env, jobject(uris)))
		if count <= 0 {
			dialog_complete_file(state, Dialog_Handle(handle), .Cancelled, nil)
			return
		}
		get_obj_elem := cast(proc "c" (^JNIEnv, jobjectArray, jsize) -> jobject)env^.table[173]
		paths := make([dynamic]string, 0, count, context.temp_allocator)
		for i in 0 ..< count {
			jstr := cast(jstring)get_obj_elem(env, uris, jsize(i))
			if jni_exception_check(env) {jni_exception_clear(env); continue}
			if jstr == nil {continue}
			chars := jni_get_string_utf_chars(env, jstr)
			if chars != nil {
				if cloned, err := strings.clone(string(chars), context.temp_allocator); err == nil && len(cloned) > 0 {
					append(&paths, cloned)
				}
				jni_release_string_utf_chars(env, jstr, chars)
			}
			jni_delete_local_ref(env, jobject(jstr))
		}
		status: Dialog_Status = len(paths) > 0 ? .Accepted : .Cancelled
		dialog_complete_file(state, Dialog_Handle(handle), status, paths[:])
	}

	@(private)
	android_set_pointer_icon :: proc(kind: Cursor_Kind) {
		if g_android_activity == nil || g_mid_set_pointer_icon == nil {return}
		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [1]jvalue{{i = jint(kind)}}
		jni_call_void_method_a(env, g_android_activity, g_mid_set_pointer_icon, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_set_preferred_refresh_rate :: proc(hz: f32) {
		if g_android_activity == nil || g_mid_set_refresh_rate == nil {return}
		env, attached, ok := android_with_env()
		if !ok {return}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}
		args := [1]jvalue{{f = jfloat(hz)}}
		jni_call_void_method_a(env, g_android_activity, g_mid_set_refresh_rate, raw_data(&args))
		if jni_exception_check(env) {jni_exception_clear(env)}
	}

	@(private)
	android_shape_text_jni :: proc(font_path: cstring, pixel_size: f32, text: string, right_to_left: bool, allocator := context.temp_allocator) -> ([]u8, bool) {
		if len(text) == 0 || pixel_size <= 0 || g_android_activity == nil || g_mid_shape_text == nil {return nil, false}
		env, attached, ok := android_with_env()
		if !ok {return nil, false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		j_path: jstring = nil
		if font_path != nil {
			j_path = jni_new_string_utf(env, font_path)
			if jni_exception_check(env) {jni_exception_clear(env); return nil, false}
		}
		defer if j_path != nil {jni_delete_local_ref(env, jobject(j_path))}

		in_arr := jni_new_byte_array(env, jsize(len(text)))
		if in_arr == nil {
			if jni_exception_check(env) {jni_exception_clear(env)}
			return nil, false
		}
		defer jni_delete_local_ref(env, jobject(in_arr))
		jni_set_byte_array_region(env, in_arr, 0, jsize(len(text)), cast([^]jbyte)raw_data(text))

		args := [4]jvalue{
			{l = jobject(j_path)},
			{f = jfloat(pixel_size)},
			{l = jobject(in_arr)},
			{z = right_to_left ? 1 : 0},
		}
		out_obj := jni_call_object_method_a(env, g_android_activity, g_mid_shape_text, raw_data(&args))
		if jni_exception_check(env) {
			jni_exception_clear(env)
			if out_obj != nil {jni_delete_local_ref(env, out_obj)}
			return nil, false
		}
		if out_obj == nil {return nil, false}
		defer jni_delete_local_ref(env, out_obj)

		out_len := int(jni_get_array_length(env, out_obj))
		if out_len < 12 {return nil, false}
		buf, alloc_err := make([]u8, out_len, allocator)
		if alloc_err != nil {return nil, false}
		jni_get_byte_array_region(env, cast(jbyteArray)out_obj, 0, jsize(out_len), cast([^]jbyte)raw_data(buf))
		if jni_exception_check(env) {jni_exception_clear(env); delete(buf, allocator); return nil, false}
		return buf, true
	}

	@(private)
	android_rasterize_glyph_jni :: proc(font_path: cstring, pixel_size: f32, codepoint: u32, style_flags: i32, allocator := context.temp_allocator) -> ([]u8, bool) {
		if pixel_size <= 0 || codepoint == 0 || g_android_activity == nil || g_mid_rasterize_glyph == nil {return nil, false}
		env, attached, ok := android_with_env()
		if !ok {return nil, false}
		defer if attached {g_android_vm^.DetachCurrentThread(g_android_vm)}

		j_path: jstring = nil
		if font_path != nil {
			j_path = jni_new_string_utf(env, font_path)
			if jni_exception_check(env) {jni_exception_clear(env); return nil, false}
		}
		defer if j_path != nil {jni_delete_local_ref(env, jobject(j_path))}

		args := [4]jvalue{
			{l = jobject(j_path)},
			{f = jfloat(pixel_size)},
			{i = jint(codepoint)},
			{i = jint(style_flags)},
		}
		out_obj := jni_call_object_method_a(env, g_android_activity, g_mid_rasterize_glyph, raw_data(&args))
		if jni_exception_check(env) {
			jni_exception_clear(env)
			if out_obj != nil {jni_delete_local_ref(env, out_obj)}
			return nil, false
		}
		if out_obj == nil {return nil, false}
		defer jni_delete_local_ref(env, out_obj)

		out_len := int(jni_get_array_length(env, out_obj))
		if out_len < 12 {return nil, false}
		buf, alloc_err := make([]u8, out_len, allocator)
		if alloc_err != nil {return nil, false}
		jni_get_byte_array_region(env, cast(jbyteArray)out_obj, 0, jsize(out_len), cast([^]jbyte)raw_data(buf))
		if jni_exception_check(env) {jni_exception_clear(env); delete(buf, allocator); return nil, false}
		return buf, true
	}
}
