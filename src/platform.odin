package sati

import "core:mem"
import "core:strings"

Platform_Capability :: enum u8 {
	Native_File_Dialog,
	Native_Folder_Dialog,
	Native_Alert,
	Native_Color_Picker,
	Native_Menu_Bar,
	Native_Context_Menu,
	Native_Edit_Menu,
	Native_Selection_Handles,
	System_Tray,
	Primary_Selection,
	Clipboard_MIME,
	Touch_Screen,
	Haptics,
	Popup_Windows,
	Accessibility,
}

Platform_Capabilities :: bit_set[Platform_Capability; u32]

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

Haptic_Kind :: enum u8 {
	Tap,
	Long_Press,
	Text_Handle_Move,
	Selection_Tick,
	Confirm,
	Reject,
}

Clipboard_Provide_Proc :: #type proc(mime_type: string, user_data: rawptr, allocator: mem.Allocator) -> ([]u8, bool)

@(private)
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
	edit_menu_visible:         bool,
	edit_menu_anchor:          Bounds,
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
	if state == nil || state.platform.trigger_haptic == nil {return false}
	return state.platform.trigger_haptic(state.platform.data, kind)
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
