package sati

import "base:runtime"
import "core:c"
import "core:encoding/endian"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:unicode/utf8"
import SDL "../vendor/sdl3"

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
	{
		sync.mutex_guard(&mm.mutex)
		delete(mm.pending_menu_bar_actions)
		mm.pending_menu_bar_actions = nil
		for _, &slot in mm.trays {
			if state != nil && state.platform.tray_destroy != nil && slot.tray_id != 0 {
				state.platform.tray_destroy(state, slot.tray_id)
			}
			delete(slot.pending_actions)
		}
		delete(mm.trays)
		mm.trays = nil
	}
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
	{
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
	h = fnv64_u32(h, transmute(u32)snap.sel_start_u16)
	h = fnv64_u32(h, transmute(u32)snap.sel_end_u16)
	h = fnv64_u32(h, transmute(u32)snap.comp_start_u16)
	h = fnv64_u32(h, transmute(u32)snap.comp_end_u16)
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

	{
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

// SDL backend

@(private)
SDL_Tray_Entry_Data :: struct {
	state:   ^State,
	tray_id: Tray_ID,
	cmd_id:  u32,
}

@(private)
SDL_Tray_Record :: struct {
	tray:       ^SDL.Tray,
	menu:       ^SDL.TrayMenu,
	entry_data: [dynamic]^SDL_Tray_Entry_Data,
}

@(private)
SDL_Platform_State :: struct {
	state:                 ^State,
	capabilities:          Platform_Capabilities,
	event_watch_installed: bool,
	lifecycle_mutex:       sync.Mutex,
	pending_will_bg:       bool,
	pending_did_bg:        bool,
	pending_will_fg:       bool,
	pending_did_fg:        bool,
	pending_low_memory:    bool,
	pending_terminating:   bool,
	trays:                 map[Tray_ID]SDL_Tray_Record,
	next_tray_id:          u64,
}

@(private)
sdl_platform_init :: proc(state: ^State) {
	if state == nil {return}
	plat := &state.sdl_platform
	plat.state = state
	plat.trays = make(map[Tray_ID]SDL_Tray_Record, state.allocator)
	plat.capabilities = {}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		_ = SDL.SetHint("SDL_ENABLE_SCREEN_KEYBOARD", "0")
		plat.capabilities = android_platform_capabilities()
		android_platform_init(state)
	} else when ODIN_OS == .Linux {
		plat.capabilities = linux_platform_capabilities()
	} else when ODIN_OS == .Windows {
		plat.capabilities = {.Native_File_Dialog, .Native_Folder_Dialog, .System_Tray, .Clipboard_MIME}
	}
	state.platform = sdl_platform_services(plat)
	sdl_refresh_metrics(state)
	if SDL.AddEventWatch(sdl_lifecycle_event_watch, state) {
		plat.event_watch_installed = true
	}
}

@(private)
sdl_platform_services :: proc(plat: ^SDL_Platform_State) -> Platform_Services {
	services := Platform_Services{
		data                    = plat,
		capabilities            = sdl_platform_capabilities,
		metrics                 = sdl_platform_metrics,
		apply_output            = platform_apply_output,
		drain_async             = sdl_platform_drain_async,
		has_pending_async       = sdl_platform_has_pending_async,
		set_clipboard_text      = sdl_platform_set_clipboard_text,
		get_clipboard_text      = sdl_platform_get_clipboard_text,
		has_clipboard_text      = sdl_platform_has_clipboard_text,
		set_clipboard_data      = sdl_platform_set_clipboard_data,
		get_clipboard_data      = sdl_platform_get_clipboard_data,
		show_file_dialog        = sdl_platform_show_file_dialog,
		show_alert              = sdl_platform_show_alert,
		show_color_picker       = sdl_platform_show_color_picker,
		file_read_all           = sdl_platform_file_read_all,
		file_write_all          = sdl_platform_file_write_all,
		tray_create             = sdl_platform_tray_create,
		tray_sync               = sdl_platform_tray_sync,
		tray_destroy            = sdl_platform_tray_destroy,
		trigger_haptic          = sdl_platform_trigger_haptic,
		open_url                = sdl_platform_open_url,
		show_window_system_menu = sdl_platform_show_window_system_menu,
		send_system_back        = sdl_platform_send_system_back,
		set_back_intercept      = sdl_platform_set_back_intercept,
		shutdown                = sdl_platform_shutdown,
	}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		services.text_bridge_sync = android_text_bridge_sync
		services.text_bridge_edit_menu = android_text_bridge_edit_menu
		services.trigger_haptic = android_trigger_haptic
		services.set_back_intercept = android_set_back_intercept
		services.show_alert = android_show_alert
		services.show_popup_menu = android_show_popup_menu
	}
	when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
		services.set_primary_selection = linux_set_primary_selection
		services.get_primary_selection = linux_get_primary_selection
		services.has_primary_selection = linux_has_primary_selection
	}
	return services
}

@(private)
sdl_platform_capabilities :: proc(data: rawptr) -> Platform_Capabilities {
	plat := cast(^SDL_Platform_State)data
	return plat != nil ? plat.capabilities : {}
}

@(private)
sdl_platform_metrics :: proc(data: rawptr) -> Platform_Metrics {
	plat := cast(^SDL_Platform_State)data
	if plat == nil || plat.state == nil {
		return {system_theme = .Dark, ui_scale = 1, font_scale = 1}
	}
	return plat.state.metrics
}

@(private)
sdl_platform_has_pending_async :: proc(data: rawptr) -> bool {
	plat := cast(^SDL_Platform_State)data
	if plat == nil {return false}
	sync.mutex_guard(&plat.lifecycle_mutex)
	return plat.pending_will_bg || plat.pending_did_bg || plat.pending_will_fg ||
		plat.pending_did_fg || plat.pending_low_memory || plat.pending_terminating
}

@(private)
sdl_platform_drain_async :: proc(state: ^State) -> (woke: bool) {
	if state == nil {return false}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		woke = android_sync_text_preferences(state)
	}
	plat := &state.sdl_platform
	will_bg, did_bg, will_fg, did_fg, low_mem, term: bool
	{
		sync.mutex_guard(&plat.lifecycle_mutex)
		will_bg = plat.pending_will_bg
		did_bg = plat.pending_did_bg
		will_fg = plat.pending_will_fg
		did_fg = plat.pending_did_fg
		low_mem = plat.pending_low_memory
		term = plat.pending_terminating
		plat.pending_will_bg = false
		plat.pending_did_bg = false
		plat.pending_will_fg = false
		plat.pending_did_fg = false
		plat.pending_low_memory = false
		plat.pending_terminating = false
	}
	if term {
		state.close_requested = true
		woke = true
	}
	if low_mem {
		platform_handle_low_memory(state)
		woke = true
	}
	if will_bg && !did_fg {
		state.app_backgrounded = true
		woke = true
	}
	if did_bg && !did_fg {
		platform_lifecycle_suspend(state)
		woke = true
	}
	if will_fg || did_fg {
		platform_lifecycle_resume(state)
		woke = true
	}
	return woke
}

@(private)
sdl_platform_set_clipboard_text :: proc(data: rawptr, text: string) -> bool {
	if !SDL.IsMainThread() {return false}
	cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
	if err != nil {return false}
	defer delete(cstr, context.temp_allocator)
	return SDL.SetClipboardText(cstr)
}

@(private)
sdl_platform_get_clipboard_text :: proc(data: rawptr, allocator: mem.Allocator) -> (string, bool) {
	if !SDL.IsMainThread() {return "", false}
	raw := SDL.GetClipboardText()
	if raw == nil {return "", false}
	defer SDL.free(raw)
	text := string(cstring(raw))
	if text == "" {return "", true}
	cloned, err := strings.clone(text, allocator)
	return cloned, err == nil
}

@(private)
sdl_platform_has_clipboard_text :: proc(data: rawptr) -> bool {
	if !SDL.IsMainThread() {return false}
	return SDL.HasClipboardText()
}

@(private)
sdl_platform_trigger_haptic :: proc(data: rawptr, kind: Haptic_Kind) -> bool {
	return false
}

@(private)
sdl_platform_open_url :: proc(data: rawptr, url: string) -> bool {
	if url == "" {return false}
	cstr, err := strings.clone_to_cstring(url, context.temp_allocator)
	if err != nil {return false}
	defer delete(cstr, context.temp_allocator)
	return SDL.OpenURL(cstr)
}

@(private)
sdl_platform_show_window_system_menu :: proc(state: ^State, pos: [2]f32) -> bool {
	if state == nil || state.platform_window == nil || !SDL.IsMainThread() {return false}
	scale := platform_ui_scale(state.platform_window)
	return SDL.ShowWindowSystemMenu(state.platform_window, c.int(math.round(pos.x * scale)), c.int(math.round(pos.y * scale)))
}

@(private)
sdl_platform_send_system_back :: proc(state: ^State) {
	when ODIN_PLATFORM_SUBTARGET == .Android {
		SDL.SendAndroidBackButton()
	}
}

@(private)
sdl_platform_set_back_intercept :: proc(state: ^State, intercept: bool) {}

@(private)
sdl_platform_shutdown :: proc(data: rawptr) {
	plat := cast(^SDL_Platform_State)data
	if plat == nil {return}
	for _, &rec in plat.trays {
		for ed in rec.entry_data {
			free(ed, plat.state.allocator)
		}
		delete(rec.entry_data)
		if rec.tray != nil {SDL.DestroyTray(rec.tray)}
	}
	delete(plat.trays)
	plat.trays = nil
	if plat.event_watch_installed && plat.state != nil {
		SDL.RemoveEventWatch(sdl_lifecycle_event_watch, plat.state)
		plat.event_watch_installed = false
	}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		android_platform_shutdown(plat.state)
	}
}

@(private)
SDL_Clipboard_Job :: struct {
	allocator: mem.Allocator,
	entries:   map[string][]u8,
}

@(private)
sdl_clipboard_data_cb :: proc "c" (userdata: rawptr, mime_type: cstring, size: ^uint) -> rawptr {
	context = runtime.default_context()
	job := cast(^SDL_Clipboard_Job)userdata
	if job == nil || mime_type == nil || size == nil {return nil}
	buf, ok := job.entries[string(mime_type)]
	if !ok {
		size^ = 0
		return nil
	}
	size^ = uint(len(buf))
	return len(buf) > 0 ? raw_data(buf) : nil
}

@(private)
sdl_clipboard_cleanup_cb :: proc "c" (userdata: rawptr) {
	context = runtime.default_context()
	job := cast(^SDL_Clipboard_Job)userdata
	if job == nil {return}
	alloc := job.allocator
	for k, v in job.entries {
		delete(k, alloc)
		delete(v, alloc)
	}
	delete(job.entries)
	free(job, alloc)
}

@(private)
sdl_platform_set_clipboard_data :: proc(
	data: rawptr,
	mime_types: []string,
	payload_cb: Clipboard_Provide_Proc,
	user_data: rawptr,
) -> bool {
	plat := cast(^SDL_Platform_State)data
	if plat == nil || plat.state == nil || !SDL.IsMainThread() || payload_cb == nil || len(mime_types) == 0 {
		return false
	}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		plain: []u8
		rich: []u8
		defer {
			if plain != nil {delete(plain, plat.state.allocator)}
			if rich != nil {delete(rich, plat.state.allocator)}
		}
		for mime in mime_types {
			if mime != "text/plain;charset=utf-8" && mime != "text/plain" && mime != RICH_MIME {continue}
			bytes, ok := payload_cb(mime, user_data, plat.state.allocator)
			if !ok {continue}
			if mime == RICH_MIME {rich = bytes} else if plain == nil {plain = bytes} else {delete(bytes, plat.state.allocator)}
		}
		if plain != nil && rich != nil {
			return android_set_rich_clipboard(string(rich))
		}
		return false
	}
	alloc := plat.state.allocator
	job, jerr := new(SDL_Clipboard_Job, alloc)
	if jerr != nil {return false}
	job.allocator = alloc
	job.entries = make(map[string][]u8, alloc)
	c_mimes := make([dynamic]cstring, 0, len(mime_types), context.temp_allocator)
	for mt in mime_types {
		if mt == "" {continue}
		bytes, ok := payload_cb(mt, user_data, alloc)
		if !ok {continue}
		k, kerr := strings.clone(mt, alloc)
		if kerr != nil {
			delete(bytes, alloc)
			continue
		}
		job.entries[k] = bytes
		cm, cerr := strings.clone_to_cstring(mt, context.temp_allocator)
		if cerr == nil {append(&c_mimes, cm)}
	}
	if len(c_mimes) == 0 {
		sdl_clipboard_cleanup_cb(job)
		return false
	}
	ok := SDL.SetClipboardData(sdl_clipboard_data_cb, sdl_clipboard_cleanup_cb, job, raw_data(c_mimes), uint(len(c_mimes)))
	if !ok {
		sdl_clipboard_cleanup_cb(job)
	}
	return ok
}

@(private)
sdl_platform_get_clipboard_data :: proc(_: rawptr, mime_type: string, allocator: mem.Allocator) -> ([]u8, bool) {
	if !SDL.IsMainThread() || mime_type == "" {return nil, false}
	when ODIN_PLATFORM_SUBTARGET == .Android {
		if mime_type == RICH_MIME {return android_get_styled_clipboard_payload(allocator)}
	}
	c_mime, err := strings.clone_to_cstring(mime_type, context.temp_allocator)
	if err != nil {return nil, false}
	defer delete(c_mime, context.temp_allocator)
	sz: uint
	raw := SDL.GetClipboardData(c_mime, &sz)
	if raw == nil {return nil, false}
	defer SDL.free(raw)
	if sz == 0 {return nil, true}
	out, oerr := make([]u8, int(sz), allocator)
	if oerr != nil {return nil, false}
	mem.copy(raw_data(out), raw, int(sz))
	return out, true
}

@(private)
SDL_File_Dialog_Job :: struct {
	state:         ^State,
	allocator:     mem.Allocator,
	handle:        Dialog_Handle,
	c_title:       cstring,
	c_location:    cstring,
	c_accept:      cstring,
	c_cancel:      cstring,
	c_filters:     []SDL.DialogFileFilter,
	c_filter_strs: [dynamic]cstring,
}

@(private)
sdl_file_dialog_job_free :: proc(job: ^SDL_File_Dialog_Job) {
	if job == nil {return}
	alloc := job.allocator
	if job.c_title != nil {delete(job.c_title, alloc)}
	if job.c_location != nil {delete(job.c_location, alloc)}
	if job.c_accept != nil {delete(job.c_accept, alloc)}
	if job.c_cancel != nil {delete(job.c_cancel, alloc)}
	for s in job.c_filter_strs {
		if s != nil {delete(s, alloc)}
	}
	delete(job.c_filter_strs)
	delete(job.c_filters, alloc)
	free(job, alloc)
}

@(private)
sdl_file_dialog_callback :: proc "c" (userdata: rawptr, filelist: [^]cstring, filter: c.int) {
	context = runtime.default_context()
	job := cast(^SDL_File_Dialog_Job)userdata
	if job == nil {return}
	defer sdl_file_dialog_job_free(job)
	if filelist == nil {
		dialog_complete_file(job.state, job.handle, .Failed, nil, int(filter), sdl_error())
		return
	}
	paths := make([dynamic]string, 0, 4, context.temp_allocator)
	for i := 0; filelist[i] != nil; i += 1 {
		append(&paths, string(filelist[i]))
	}
	status: Dialog_Status = len(paths) > 0 ? .Accepted : .Cancelled
	dialog_complete_file(job.state, job.handle, status, paths[:], int(filter))
}

@(private)
sdl_platform_show_file_dialog :: proc(state: ^State, req: File_Dialog_Request) -> bool {
	if state == nil || state.platform_window == nil {return false}
	alloc := state.allocator
	job, err := new(SDL_File_Dialog_Job, alloc)
	if err != nil {return false}
	job.state = state
	job.allocator = alloc
	job.handle = req.handle
	job.c_filter_strs.allocator = alloc

	props := SDL.CreateProperties()
	if props == 0 {
		sdl_file_dialog_job_free(job)
		return false
	}
	defer SDL.DestroyProperties(props)

	_ = SDL.SetPointerProperty(props, SDL.PROP_FILE_DIALOG_WINDOW_POINTER, state.platform_window)
	if req.config.title != "" {
		job.c_title, _ = strings.clone_to_cstring(req.config.title, alloc)
		_ = SDL.SetStringProperty(props, SDL.PROP_FILE_DIALOG_TITLE_STRING, job.c_title)
	}
	if req.config.default_location != "" {
		job.c_location, _ = strings.clone_to_cstring(req.config.default_location, alloc)
		_ = SDL.SetStringProperty(props, SDL.PROP_FILE_DIALOG_LOCATION_STRING, job.c_location)
	}
	if req.config.accept_label != "" {
		job.c_accept, _ = strings.clone_to_cstring(req.config.accept_label, alloc)
		_ = SDL.SetStringProperty(props, SDL.PROP_FILE_DIALOG_ACCEPT_STRING, job.c_accept)
	}
	if req.config.cancel_label != "" {
		job.c_cancel, _ = strings.clone_to_cstring(req.config.cancel_label, alloc)
		_ = SDL.SetStringProperty(props, SDL.PROP_FILE_DIALOG_CANCEL_STRING, job.c_cancel)
	}
	if req.config.allow_many {
		_ = SDL.SetBooleanProperty(props, SDL.PROP_FILE_DIALOG_MANY_BOOLEAN, true)
	}
	if len(req.config.filters) > 0 && req.kind != .Open_Folder {
		job.c_filters, _ = make([]SDL.DialogFileFilter, len(req.config.filters), alloc)
		for f, i in req.config.filters {
			cname, _ := strings.clone_to_cstring(f.name, alloc)
			cpat, _ := strings.clone_to_cstring(f.pattern, alloc)
			append(&job.c_filter_strs, cname, cpat)
			job.c_filters[i] = {name = cname, pattern = cpat}
		}
		_ = SDL.SetPointerProperty(props, SDL.PROP_FILE_DIALOG_FILTERS_POINTER, raw_data(job.c_filters))
		_ = SDL.SetNumberProperty(props, SDL.PROP_FILE_DIALOG_NFILTERS_NUMBER, i64(len(job.c_filters)))
	}

	sdl_kind: SDL.FileDialogType = .OPENFILE
	switch req.kind {
	case .Open_File:   sdl_kind = .OPENFILE
	case .Save_File:   sdl_kind = .SAVEFILE
	case .Open_Folder: sdl_kind = .OPENFOLDER
	}
	SDL.ShowFileDialogWithProperties(sdl_kind, sdl_file_dialog_callback, job, props)
	return true
}

@(private)
sdl_platform_show_alert :: proc(_: ^State, _: Alert_Request) -> bool {
	return false
}

@(private)
sdl_platform_show_color_picker :: proc(_: ^State, _: Color_Dialog_Request) -> bool {
	return false
}

@(private)
sdl_platform_file_read_all :: proc(_: rawptr, path_or_uri: string, allocator: mem.Allocator) -> ([]u8, bool) {
	cpath, err := strings.clone_to_cstring(path_or_uri, context.temp_allocator)
	if err != nil {return nil, false}
	defer delete(cpath, context.temp_allocator)
	sz: uint
	raw := SDL.LoadFile(cpath, &sz)
	if raw == nil {return nil, false}
	defer SDL.free(raw)
	if sz == 0 {return nil, true}
	out, oerr := make([]u8, int(sz), allocator)
	if oerr != nil {return nil, false}
	mem.copy(raw_data(out), raw, int(sz))
	return out, true
}

@(private)
sdl_platform_file_write_all :: proc(_: rawptr, path_or_uri: string, bytes: []u8) -> bool {
	cpath, err := strings.clone_to_cstring(path_or_uri, context.temp_allocator)
	if err != nil {return false}
	defer delete(cpath, context.temp_allocator)
	io := SDL.IOFromFile(cpath, "wb")
	if io == nil {return false}
	defer _ = SDL.CloseIO(io)
	if len(bytes) == 0 {return true}
	written := SDL.WriteIO(io, raw_data(bytes), uint(len(bytes)))
	return written == uint(len(bytes))
}

@(private)
sdl_tray_entry_callback :: proc "c" (userdata: rawptr, _: ^SDL.TrayEntry) {
	context = runtime.default_context()
	ed := cast(^SDL_Tray_Entry_Data)userdata
	if ed == nil || ed.state == nil {return}
	menu_push_tray_action(ed.state, ed.tray_id, ed.cmd_id)
}

@(private)
sdl_tray_populate_menu :: proc(state: ^State, tray_id: Tray_ID, rec: ^SDL_Tray_Record, menu: ^SDL.TrayMenu, entries: []Menu_Entry) {
	for entry in entries {
		if entry.kind == .Separator {
			_ = SDL.InsertTrayEntryAt(menu, -1, nil, {.BUTTON, .DISABLED})
			continue
		}
		flags: SDL.TrayEntryFlags
		switch entry.kind {
		case .Item, .Radio: flags = {.BUTTON}
		case .Checkbox:     flags = {.CHECKBOX}
		case .Submenu:      flags = {.SUBMENU}
		case .Separator:    flags = {.BUTTON, .DISABLED}
		}
		if entry.disabled {flags += {.DISABLED}}
		if entry.checked && entry.kind == .Checkbox {flags += {.CHECKED}}
		c_label, err := strings.clone_to_cstring(entry.label, context.temp_allocator)
		if err != nil {continue}
		defer delete(c_label, context.temp_allocator)
		tentry := SDL.InsertTrayEntryAt(menu, -1, c_label, flags)
		if tentry == nil {continue}
		if entry.kind == .Submenu {
			sub := SDL.CreateTraySubmenu(tentry)
			if sub != nil {
				sdl_tray_populate_menu(state, tray_id, rec, sub, entry.children)
			}
		} else if entry.id != 0 {
			ed, ed_err := new(SDL_Tray_Entry_Data, state.allocator)
			if ed_err == nil {
				ed^ = {state = state, tray_id = tray_id, cmd_id = entry.id}
				append(&rec.entry_data, ed)
				SDL.SetTrayEntryCallback(tentry, sdl_tray_entry_callback, ed)
			}
		}
	}
}

@(private)
sdl_platform_tray_create :: proc(state: ^State, icon: Image_Handle, tooltip: string) -> Tray_ID {
	if state == nil || !SDL.IsMainThread() {return 0}
	c_tip: cstring
	if tooltip != "" {
		c_tip, _ = strings.clone_to_cstring(tooltip, context.temp_allocator)
	}
	defer if c_tip != nil {delete(c_tip, context.temp_allocator)}
	tray := SDL.CreateTray(nil, c_tip)
	if tray == nil {return 0}
	menu := SDL.CreateTrayMenu(tray)
	if menu == nil {
		SDL.DestroyTray(tray)
		return 0
	}
	plat := &state.sdl_platform
	plat.next_tray_id += 1
	id := Tray_ID(plat.next_tray_id)
	rec := SDL_Tray_Record{tray = tray, menu = menu}
	rec.entry_data.allocator = state.allocator
	plat.trays[id] = rec
	return id
}

@(private)
sdl_platform_tray_sync :: proc(state: ^State, tray_id: Tray_ID, tooltip: string, entries: []Menu_Entry, _: u64) -> bool {
	if state == nil || !SDL.IsMainThread() {return false}
	plat := &state.sdl_platform
	rec, ok := &plat.trays[tray_id]
	if !ok || rec.tray == nil || rec.menu == nil {return false}
	if tooltip != "" {
		c_tip, err := strings.clone_to_cstring(tooltip, context.temp_allocator)
		if err == nil {
			SDL.SetTrayTooltip(rec.tray, c_tip)
			delete(c_tip, context.temp_allocator)
		}
	}
	count: c.int
	existing := SDL.GetTrayEntries(rec.menu, &count)
	for i := int(count) - 1; i >= 0; i -= 1 {
		if existing[i] != nil {SDL.RemoveTrayEntry(existing[i])}
	}
	for ed in rec.entry_data {
		free(ed, state.allocator)
	}
	clear(&rec.entry_data)
	sdl_tray_populate_menu(state, tray_id, rec, rec.menu, entries)
	return true
}

@(private)
sdl_platform_tray_destroy :: proc(state: ^State, tray_id: Tray_ID) {
	if state == nil || !SDL.IsMainThread() {return}
	plat := &state.sdl_platform
	if rec, ok := &plat.trays[tray_id]; ok {
		for ed in rec.entry_data {
			free(ed, state.allocator)
		}
		delete(rec.entry_data)
		if rec.tray != nil {SDL.DestroyTray(rec.tray)}
		delete_key(&plat.trays, tray_id)
	}
}

@(private)
sdl_refresh_metrics :: proc(state: ^State) {
	if state == nil || state.platform_window == nil {return}
	ui_scale := platform_ui_scale(state.platform_window)
	if !(ui_scale > 0) || math.is_inf(ui_scale) {ui_scale = 1}
	sys_theme: Theme_Mode = SDL.GetSystemTheme() == .LIGHT ? .Light : .Dark
	safe_insets: Insets
	safe: SDL.Rect
	w, h: c.int
	if SDL.GetWindowSize(state.platform_window, &w, &h) && SDL.GetWindowSafeArea(state.platform_window, &safe) {
		safe_insets = {
			left   = f32(max(0, safe.x)) / ui_scale,
			top    = f32(max(0, safe.y)) / ui_scale,
			right  = f32(max(0, w - safe.x - safe.w)) / ui_scale,
			bottom = f32(max(0, h - safe.y - safe.h)) / ui_scale,
		}
	}
	state.metrics.safe_area = safe_insets
	state.metrics.system_theme = sys_theme
	state.metrics.ui_scale = ui_scale
	if state.metrics.font_scale <= 0 {state.metrics.font_scale = 1}
}

@(private)
sdl_lifecycle_event_watch :: proc "c" (userdata: rawptr, event: ^SDL.Event) -> bool {
	context = runtime.default_context()
	state := cast(^State)userdata
	if state == nil || event == nil {return true}
	plat := &state.sdl_platform
	on_main := SDL.IsMainThread() && !state.is_frame_open
	#partial switch event.type {
	case .TERMINATING:
		if on_main {
			state.close_requested = true
		} else {
			sync.mutex_guard(&plat.lifecycle_mutex)
			plat.pending_terminating = true
			request_frame(state.ctx)
		}
	case .LOW_MEMORY:
		if on_main {
			platform_handle_low_memory(state)
		} else {
			sync.mutex_guard(&plat.lifecycle_mutex)
			plat.pending_low_memory = true
			request_frame(state.ctx)
		}
	case .WILL_ENTER_BACKGROUND:
		if on_main {
			state.app_backgrounded = true
		} else {
			sync.mutex_guard(&plat.lifecycle_mutex)
			plat.pending_will_bg = true
			request_frame(state.ctx)
		}
	case .DID_ENTER_BACKGROUND:
		if on_main {
			platform_lifecycle_suspend(state)
		} else {
			sync.mutex_guard(&plat.lifecycle_mutex)
			plat.pending_did_bg = true
			request_frame(state.ctx)
		}
	case .WILL_ENTER_FOREGROUND:
		if on_main {
			platform_lifecycle_resume(state)
		} else {
			sync.mutex_guard(&plat.lifecycle_mutex)
			plat.pending_will_fg = true
			request_frame(state.ctx)
		}
	case .DID_ENTER_FOREGROUND:
		if on_main {
			platform_lifecycle_resume(state)
		} else {
			sync.mutex_guard(&plat.lifecycle_mutex)
			plat.pending_did_fg = true
			request_frame(state.ctx)
		}
	}
	return true
}

@(private)
platform_ui_scale :: proc(window: ^SDL.Window) -> f32 {
	when ODIN_PLATFORM_SUBTARGET == .Android {
		// Android reports window and pointer coordinates in pixels. Use density-independent UI units.
		if window != nil {
			scale := SDL.GetDisplayContentScale(SDL.GetDisplayForWindow(window))
			if scale > 0 && !math.is_inf(scale) {return scale}
		}
	}
	return 1
}

@(private)
platform_layout_metrics :: proc(window: ^SDL.Window) -> (size: [2]f32, pixel_density: f32, ok: bool) {
	width, height: c.int
	if !SDL.GetWindowSize(window, &width, &height) {return {}, 0, false}
	ui_scale := platform_ui_scale(window)
	pixel_density = SDL.GetWindowPixelDensity(window)
	if !(pixel_density > 0) || math.is_inf(pixel_density) {pixel_density = 1}
	return [2]f32{f32(width), f32(height)} / ui_scale, pixel_density * ui_scale, true
}

@(private)
Platform_Cursors :: struct {
	handles:     [Cursor_Kind]^SDL.Cursor,
	applied:     Cursor_Kind,
	has_applied: bool,
}

@(private)
Platform_Text_Input :: struct {
	active:         bool,
	area:           SDL.Rect,
	cursor:         c.int,
	owner:          Element_ID,
	input_kind:     Text_Input_Kind,
	capitalization: Text_Capitalization,
	autocorrect:    Maybe(bool),
	multiline:      bool,
	return_key:     Text_Return_Key,
}
@(private)
platform_cursors_destroy :: proc(cursors: ^Platform_Cursors) {
	for &handle in cursors.handles {
		if handle != nil {
			SDL.DestroyCursor(handle)
			handle = nil
		}
	}
	cursors.applied = .Default
	cursors.has_applied = false
}

@(private)
sdl_system_cursor :: proc(cursor: Cursor_Kind) -> SDL.SystemCursor {
	switch cursor {
	case .Default:                      return .DEFAULT
	case .Pointer:                      return .POINTER
	case .Text:                         return .TEXT
	case .Resize_Horizontal:            return .EW_RESIZE
	case .Resize_Vertical:              return .NS_RESIZE
	case .Grab:                         return .GRAB
	case .Grabbing:                     return .GRABBING
	case .Not_Allowed:                  return .NOT_ALLOWED
	case .Wait:                         return .WAIT
	case .Crosshair:                    return .CROSSHAIR
	case .Progress:                     return .PROGRESS
	case .Resize_Northwest_Southeast:   return .NWSE_RESIZE
	case .Resize_Northeast_Southwest:   return .NESW_RESIZE
	case .Move:                         return .MOVE
	case .Resize_Northwest:             return .NW_RESIZE
	case .Resize_North:                 return .N_RESIZE
	case .Resize_Northeast:             return .NE_RESIZE
	case .Resize_East:                  return .E_RESIZE
	case .Resize_Southeast:             return .SE_RESIZE
	case .Resize_South:                 return .S_RESIZE
	case .Resize_Southwest:             return .SW_RESIZE
	case .Resize_West:                  return .W_RESIZE
	case .Context_Menu:                 return .CONTEXT_MENU
	case .Help:                         return .HELP
	case .Cell:                         return .CELL
	case .Vertical_Text:                return .VERTICAL_TEXT
	case .Alias:                        return .ALIAS
	case .Copy:                         return .COPY
	case .No_Drop:                      return .NO_DROP
	case .Resize_Column:                return .COL_RESIZE
	case .Resize_Row:                   return .ROW_RESIZE
	case .All_Scroll:                   return .ALL_SCROLL
	case .Zoom_In:                      return .ZOOM_IN
	case .Zoom_Out:                     return .ZOOM_OUT
	}
	return .DEFAULT
}
@(private)
platform_apply_output :: proc(state: ^State) {
	if state == nil || state.headless || state.platform_window == nil {return}
	desired := state.platform_output.cursor
	if !state.cursors.has_applied || state.cursors.applied != desired {
		handle := state.cursors.handles[desired]
		if handle == nil {
			handle = SDL.CreateSystemCursor(sdl_system_cursor(desired))
			if handle == nil && desired != .Default {
				handle = SDL.CreateSystemCursor(.DEFAULT)
			}
			if handle != nil {state.cursors.handles[desired] = handle}
		}
		if handle != nil && SDL.SetCursor(handle) {
			state.cursors.applied = desired
			state.cursors.has_applied = true
		}
	}

	when ODIN_PLATFORM_SUBTARGET != .Android {
		desired_input := state.platform_output.text_input
		if desired_input.active {
			props_changed := state.text_input_platform.active && (
				desired_input.owner != state.text_input_platform.owner ||
				desired_input.input_kind != state.text_input_platform.input_kind ||
				desired_input.capitalization != state.text_input_platform.capitalization ||
				desired_input.autocorrect != state.text_input_platform.autocorrect ||
				desired_input.multiline != state.text_input_platform.multiline ||
				desired_input.return_key != state.text_input_platform.return_key)
			if props_changed {
				_ = SDL.ClearComposition(state.platform_window)
				_ = SDL.StopTextInput(state.platform_window)
				state.text_input_platform.active = false
			}
			if !state.text_input_platform.active {
				props := SDL.CreateProperties()
				if props != 0 {
					defer SDL.DestroyProperties(props)
					sdl_type: SDL.TextInputType = .TEXT
					switch desired_input.input_kind {
					case .Text:     sdl_type = .TEXT
					case .Name:     sdl_type = .TEXT_NAME
					case .Email:    sdl_type = .TEXT_EMAIL
					case .Username: sdl_type = .TEXT_USERNAME
					case .Password: sdl_type = .TEXT_PASSWORD_HIDDEN
					case .Number:   sdl_type = .NUMBER
					case .Search:   sdl_type = .TEXT
					case .URL:      sdl_type = .TEXT
					}
					sdl_cap: SDL.Capitalization = .NONE
					switch desired_input.capitalization {
					case .Default, .None: sdl_cap = .NONE
					case .Sentences:      sdl_cap = .SENTENCES
					case .Words:          sdl_cap = .WORDS
					case .Characters:     sdl_cap = .LETTERS
					}
					_ = SDL.SetNumberProperty(props, SDL.PROP_TEXTINPUT_TYPE_NUMBER, i64(sdl_type))
					_ = SDL.SetNumberProperty(props, SDL.PROP_TEXTINPUT_CAPITALIZATION_NUMBER, i64(sdl_cap))
					_ = SDL.SetBooleanProperty(props, SDL.PROP_TEXTINPUT_MULTILINE_BOOLEAN, desired_input.multiline)
					if auto, has_auto := desired_input.autocorrect.?; has_auto {
						_ = SDL.SetBooleanProperty(props, SDL.PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN, auto)
					}
					if SDL.StartTextInputWithProperties(state.platform_window, props) {
						state.text_input_platform.active = true
					}
				} else if SDL.StartTextInput(state.platform_window) {
					state.text_input_platform.active = true
				}
			}
			if state.text_input_platform.active {
				state.text_input_platform.owner = desired_input.owner
				state.text_input_platform.input_kind = desired_input.input_kind
				state.text_input_platform.capitalization = desired_input.capitalization
				state.text_input_platform.autocorrect = desired_input.autocorrect
				state.text_input_platform.multiline = desired_input.multiline
				state.text_input_platform.return_key = desired_input.return_key
				scale := platform_ui_scale(state.platform_window)
				rect := SDL.Rect{
					x = c.int(math.floor(desired_input.bounds.x * scale)),
					y = c.int(math.floor(desired_input.bounds.y * scale)),
					w = max(c.int(math.ceil(desired_input.bounds.width * scale)), 1),
					h = max(c.int(math.ceil(desired_input.bounds.height * scale)), 1),
				}
				cursor := c.int(math.round(desired_input.cursor_x * scale))
				if rect != state.text_input_platform.area || cursor != state.text_input_platform.cursor {
					_ = SDL.SetTextInputArea(state.platform_window, &rect, cursor)
					state.text_input_platform.area = rect
					state.text_input_platform.cursor = cursor
				}
			}
		} else if state.text_input_platform.active {
			_ = SDL.StopTextInput(state.platform_window)
			state.text_input_platform = {}
		}
	}

	want_hit_test := state.layout.completed.has_window_hit_regions
	if want_hit_test != state.hit_test_installed {
		if SDL.SetWindowHitTest(
			state.platform_window,
			want_hit_test ? sdl_window_hit_test : nil,
			want_hit_test ? state : nil,
		) {
			state.hit_test_installed = want_hit_test
		}
	}
}

@(private)
sdl_window_hit_test :: proc "c" (_: ^SDL.Window, area: ^SDL.Point, data: rawptr) -> SDL.HitTestResult {
	context = runtime.default_context()
	state := cast(^State)data
	if state == nil || area == nil {return .NORMAL}
	switch hit_test_window_region(state, {f32(area.x), f32(area.y)}) {
	case .Normal:              return .NORMAL
	case .Draggable:           return .DRAGGABLE
	case .Resize_Top_Left:     return .RESIZE_TOPLEFT
	case .Resize_Top:          return .RESIZE_TOP
	case .Resize_Top_Right:    return .RESIZE_TOPRIGHT
	case .Resize_Right:        return .RESIZE_RIGHT
	case .Resize_Bottom_Right: return .RESIZE_BOTTOMRIGHT
	case .Resize_Bottom:       return .RESIZE_BOTTOM
	case .Resize_Bottom_Left:  return .RESIZE_BOTTOMLEFT
	case .Resize_Left:         return .RESIZE_LEFT
	}
	return .NORMAL
}

@(private)
sdl_scancode_to_key :: proc(scancode: SDL.Scancode) -> Key {
	#partial switch scancode {
	case .A:            return .A
	case .B:            return .B
	case .C:            return .C
	case .D:            return .D
	case .E:            return .E
	case .F:            return .F
	case .G:            return .G
	case .H:            return .H
	case .I:            return .I
	case .J:            return .J
	case .K:            return .K
	case .L:            return .L
	case .M:            return .M
	case .N:            return .N
	case .O:            return .O
	case .P:            return .P
	case .Q:            return .Q
	case .R:            return .R
	case .S:            return .S
	case .T:            return .T
	case .U:            return .U
	case .V:            return .V
	case .W:            return .W
	case .X:            return .X
	case .Y:            return .Y
	case .Z:            return .Z
	case ._0:           return .Num_0
	case ._1:           return .Num_1
	case ._2:           return .Num_2
	case ._3:           return .Num_3
	case ._4:           return .Num_4
	case ._5:           return .Num_5
	case ._6:           return .Num_6
	case ._7:           return .Num_7
	case ._8:           return .Num_8
	case ._9:           return .Num_9
	case .F1:           return .F1
	case .F2:           return .F2
	case .F3:           return .F3
	case .F4:           return .F4
	case .F5:           return .F5
	case .F6:           return .F6
	case .F7:           return .F7
	case .F8:           return .F8
	case .F9:           return .F9
	case .F10:          return .F10
	case .F11:          return .F11
	case .F12:          return .F12
	case .RETURN:       return .Enter
	case .KP_ENTER:     return .Keypad_Enter
	case .ESCAPE:       return .Escape
	case .BACKSPACE:    return .Backspace
	case .TAB:          return .Tab
	case .SPACE:        return .Space
	case .DELETE:       return .Delete
	case .INSERT:       return .Insert
	case .LEFT:         return .Left
	case .RIGHT:        return .Right
	case .UP:           return .Up
	case .DOWN:         return .Down
	case .HOME:         return .Home
	case .END:          return .End
	case .PAGEUP:       return .Page_Up
	case .PAGEDOWN:     return .Page_Down
	case .MINUS:        return .Minus
	case .EQUALS:       return .Equal
	case .LEFTBRACKET:  return .Left_Bracket
	case .RIGHTBRACKET: return .Right_Bracket
	case .BACKSLASH:    return .Backslash
	case .SEMICOLON:    return .Semicolon
	case .APOSTROPHE:   return .Apostrophe
	case .GRAVE:        return .Grave
	case .COMMA:        return .Comma
	case .PERIOD:       return .Period
	case .SLASH:        return .Slash
	}
	return .None
}

@(private)
sdl_keymod_to_modifiers :: proc(mod: SDL.Keymod) -> Modifiers {
	result: Modifiers
	if (mod & SDL.KMOD_SHIFT) != SDL.KMOD_NONE {result += {.Shift}}
	if (mod & SDL.KMOD_CTRL)  != SDL.KMOD_NONE {result += {.Ctrl}}
	if (mod & SDL.KMOD_ALT)   != SDL.KMOD_NONE {result += {.Alt}}
	if (mod & SDL.KMOD_GUI)   != SDL.KMOD_NONE {result += {.Super}}
	return result
}

@(private)
sdl_button_to_mouse_button :: proc(button: u8) -> (Mouse_Button, bool) {
	switch button {
	case SDL.BUTTON_LEFT:   return .Left, true
	case SDL.BUTTON_MIDDLE: return .Middle, true
	case SDL.BUTTON_RIGHT:  return .Right, true
	case SDL.BUTTON_X1:     return .X1, true
	case SDL.BUTTON_X2:     return .X2, true
	}
	return .Left, false
}

@(private)
route_window_event :: proc(event: ^SDL.Event) {
	if frame_wake_event != 0 &&
	   u32(event.type) == frame_wake_event &&
	   event.user.data1 == &frame_wake_event {
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested && state.window_id == event.user.windowID {
				handle_event(event, state.ctx)
				return
			}
		}
		return
	}
	#partial switch event.type {
	case .QUIT, .SYSTEM_THEME_CHANGED, .DISPLAY_CONTENT_SCALE_CHANGED, .SCREEN_KEYBOARD_SHOWN, .SCREEN_KEYBOARD_HIDDEN:
		for state := native_windows; state != nil; state = state.next_native_window {
			if !state.close_requested {handle_event(event, state.ctx)}
		}
		return
	}
	window := SDL.GetWindowFromEvent(event^)
	if window == nil {return}
	for state := native_windows; state != nil; state = state.next_native_window {
		if state.platform_window == window {
			if !state.close_requested {handle_event(event, state.ctx)}
			return
		}
	}
}

handle_event :: proc(event: ^SDL.Event, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil ||
	   state.is_frame_open ||
	   state.is_frame_prepared ||
	   event == nil ||
	   !state.headless && !SDL.IsMainThread() {
		log_error(
			"Sati: cannot feed event",
			"missing event or context, or a frame is prepared or open",
			"feed events between frames",
		)
		return
	}
	if !state.headless &&
	   frame_wake_event != 0 &&
	   u32(event.type) == frame_wake_event &&
	   event.user.data1 == &frame_wake_event {
		if event.user.windowID == state.window_id {state.redraw_frames = max(state.redraw_frames, 1)}
		return
	}
	if !state.headless &&
	   event.type >= .WINDOW_FIRST &&
	   event.type <= .WINDOW_LAST &&
	   event.window.windowID == state.window_id {
		request_frame(ctx)
		pointer := &state.interaction.input.pointer
		if event.type == .WINDOW_MOUSE_LEAVE && !pointer.down {
			pointer.position = {-1, -1}
		} else if event.type == .WINDOW_MOUSE_ENTER && SDL.GetMouseFocus() == state.platform_window {
			_ = SDL.GetMouseState(&pointer.position.x, &pointer.position.y)
			pointer.position /= platform_ui_scale(state.platform_window)
		} else if event.type == .WINDOW_MINIMIZED && pointer.down {
			pointer.down = false
			_ = SDL.CaptureMouse(false)
		}
	}
	if !state.headless && event.type != .QUIT {
		window_id: SDL.WindowID
		global_event := false
		#partial switch event.type {
		case .SYSTEM_THEME_CHANGED, .DISPLAY_CONTENT_SCALE_CHANGED, .SCREEN_KEYBOARD_SHOWN, .SCREEN_KEYBOARD_HIDDEN:
			global_event = true
		case .KEY_DOWN, .KEY_UP:
			window_id = event.key.windowID
		case .TEXT_INPUT:
			window_id = event.text.windowID
		case .TEXT_EDITING:
			window_id = event.edit.windowID
		case .MOUSE_MOTION:
			window_id = event.motion.windowID
		case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
			window_id = event.button.windowID
		case .MOUSE_WHEEL:
			window_id = event.wheel.windowID
		case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
			window_id = event.tfinger.windowID
		case .PINCH_BEGIN, .PINCH_UPDATE, .PINCH_END:
			window_id = event.pinch.windowID
		case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
			window_id = event.drop.windowID
		case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_MINIMIZED, .WINDOW_CLOSE_REQUESTED,
		     .WINDOW_SAFE_AREA_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED, .WINDOW_RESIZED:
			window_id = event.window.windowID
		case:
			return
		}
		if !global_event && window_id != state.window_id {return}
	}
	#partial switch event.type {
	case .QUIT, .WINDOW_CLOSE_REQUESTED:
		state.close_requested = true

	case .SYSTEM_THEME_CHANGED, .WINDOW_SAFE_AREA_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED, .DISPLAY_CONTENT_SCALE_CHANGED, .WINDOW_RESIZED:
		if !state.headless {
			sdl_refresh_metrics(state)
			request_frame(ctx)
		}

	case .SCREEN_KEYBOARD_SHOWN:
		state.metrics.keyboard_visible = true
		request_frame(ctx)

	case .SCREEN_KEYBOARD_HIDDEN:
		state.metrics.keyboard_visible = false
		state.metrics.keyboard_inset = 0
		request_frame(ctx)

	case .KEY_DOWN:
		if event.key.scancode == .AC_BACK {
			input_push(&state.interaction, {kind = .Navigation_Back})
			return
		}
		key := sdl_scancode_to_key(event.key.scancode)
		if key == .None {return}
		input_push(&state.interaction, {
			kind      = .Key_Down,
			key       = key,
			modifiers = sdl_keymod_to_modifiers(event.key.mod),
			repeat    = event.key.repeat,
		})

	case .KEY_UP:
		key := sdl_scancode_to_key(event.key.scancode)
		if activation_key(key) != .None {
			input_push(&state.interaction, {kind = .Key_Up, key = key})
		}

	case .TEXT_INPUT:
		if event.text.text != nil {
			input_push_text(&state.interaction, string(event.text.text))
		}

	case .TEXT_EDITING:
		preedit := event.edit.text != nil ? string(event.edit.text) : ""
		input_push_text_edit(&state.interaction, preedit, event.edit.start, event.edit.length)

	case .MOUSE_MOTION:
		if event.motion.which == SDL.TOUCH_MOUSEID {return}
		state.interaction.input.pointer.position = [2]f32{event.motion.x, event.motion.y} / platform_ui_scale(state.platform_window)
		input_push(&state.interaction, {
			kind     = .Pointer_Move,
			position = state.interaction.input.pointer.position,
			timestamp_ns = event.motion.timestamp,
		})

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		if event.button.which == SDL.TOUCH_MOUSEID {return}
		btn, valid := sdl_button_to_mouse_button(event.button.button)
		if !valid {return}
		state.interaction.input.pointer.position = [2]f32{event.button.x, event.button.y} / platform_ui_scale(state.platform_window)
		kind: Input_Event_Kind = event.type == .MOUSE_BUTTON_DOWN ? .Pointer_Down : .Pointer_Up
		if btn == .Left {
			state.interaction.input.pointer.down = kind == .Pointer_Down
			if !state.headless {
				_ = SDL.CaptureMouse(kind == .Pointer_Down)
			}
		}
		input_push(&state.interaction, {
			kind        = kind,
			position    = state.interaction.input.pointer.position,
			button      = btn,
			modifiers   = sdl_keymod_to_modifiers(SDL.GetModState()),
			click_count = event.button.clicks,
			timestamp_ns = event.button.timestamp,
		})

	case .MOUSE_WHEEL:
		if event.wheel.which == SDL.TOUCH_MOUSEID {return}
		direction: f32 = event.wheel.direction == .FLIPPED ? -1 : 1
		delta := [2]f32{event.wheel.x, event.wheel.y} * direction
		if delta != {} {
			input_push(&state.interaction, {
				kind        = .Wheel,
				wheel_delta = delta,
				modifiers   = sdl_keymod_to_modifiers(SDL.GetModState()),
				position    = [2]f32{event.wheel.mouse_x, event.wheel.mouse_y} / platform_ui_scale(state.platform_window),
			})
		}

	case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		vp := state.layout.viewport
		if !(vp.x > 0 && vp.y > 0) && !state.headless && state.platform_window != nil {
			vp, _, _ = platform_layout_metrics(state.platform_window)
		}
		pos := [2]f32{event.tfinger.x * vp.x, event.tfinger.y * vp.y}
		kind: Input_Event_Kind = .Touch_Move
		#partial switch event.type {
		case .FINGER_DOWN:     kind = .Touch_Down
		case .FINGER_MOTION:   kind = .Touch_Move
		case .FINGER_UP:       kind = .Touch_Up
		case .FINGER_CANCELED: kind = .Touch_Cancel
		}
		input_push(&state.interaction, {
			kind         = kind,
			position     = pos,
			pointer_kind = .Touch,
			pointer_id   = u64(event.tfinger.fingerID),
			timestamp_ns = event.tfinger.timestamp,
		})

	case .PINCH_UPDATE:
		input_push(&state.interaction, {
			kind         = .Pinch,
			position     = state.interaction.input.pointer.position,
			pointer_kind = .Touch,
			pinch_scale  = event.pinch.scale,
			timestamp_ns = event.pinch.timestamp,
		})

	case .WINDOW_FOCUS_GAINED, .WINDOW_FOCUS_LOST, .WINDOW_MINIMIZED:
		if event.type == .WINDOW_FOCUS_LOST || event.type == .WINDOW_MINIMIZED {
			state.interaction.input.pointer.down = false
			if !state.headless {
				_ = SDL.CaptureMouse(false)
			}
		}
		input_push(&state.interaction, {
			kind    = .Window_Focus,
			focused = event.type == .WINDOW_FOCUS_GAINED,
		})

	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		kind: External_Drop_Kind
		#partial switch event.type {
		case .DROP_BEGIN:    kind = .Begin
		case .DROP_POSITION: kind = .Position
		case .DROP_FILE:     kind = .File
		case .DROP_TEXT:     kind = .Text
		case .DROP_COMPLETE: kind = .Complete
		}
		data := event.drop.data != nil ? string(event.drop.data) : ""
		position := [2]f32{event.drop.x, event.drop.y} / platform_ui_scale(state.platform_window)
		input_push_external_drop(&state.interaction, kind, position, data)
	}
}

// Linux services

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(private)
	linux_platform_capabilities :: proc() -> Platform_Capabilities {
		return {
			.Native_File_Dialog,
			.Native_Folder_Dialog,
			.System_Tray,
			.Primary_Selection,
			.Clipboard_MIME,
			.Popup_Windows,
		}
	}

	@(private)
	linux_set_primary_selection :: proc(_: rawptr, text: string) -> bool {
		if !SDL.IsMainThread() {return false}
		cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
		if err != nil {return false}
		defer delete(cstr, context.temp_allocator)
		return SDL.SetPrimarySelectionText(cstr)
	}

	@(private)
	linux_get_primary_selection :: proc(_: rawptr, allocator: mem.Allocator) -> (string, bool) {
		if !SDL.IsMainThread() {return "", false}
		raw := SDL.GetPrimarySelectionText()
		if raw == nil {return "", false}
		defer SDL.free(raw)
		text := string(cstring(raw))
		if text == "" {return "", true}
		cloned, err := strings.clone(text, allocator)
		return cloned, err == nil
	}

	@(private)
	linux_has_primary_selection :: proc(_: rawptr) -> bool {
		if !SDL.IsMainThread() {return false}
		return SDL.HasPrimarySelectionText()
	}

	open_popup_window :: proc(
		parent: ^Context,
		offset: [2]i32,
		size: [2]i32,
		build_ui: proc(ctx: ^Context),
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
		return init_context(
			nil,
			size.x,
			size.y,
			false,
			{},
			opts,
			build_ui,
			ctx,
			parent_window = parent_state.platform_window,
			popup_offset = offset,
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
		fn := cast(proc "c" (^JNIEnv) -> jboolean)env^.table[15]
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
	g_text_preferences_pending: bool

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
		env := cast(^JNIEnv)SDL.GetAndroidJNIEnv()
		act := cast(jobject)SDL.GetAndroidActivity()
		if env == nil || act == nil {return}
		defer jni_delete_local_ref(env, act)

		_ = jni_get_java_vm(env, &g_android_vm)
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
			g_text_preferences_pending = true
		}
		str_cls := jni_find_class(env, "java/lang/String")
		if str_cls != nil {
			g_android_string_class = cast(jclass)jni_new_global_ref(env, jobject(str_cls))
			jni_delete_local_ref(env, jobject(str_cls))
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
}
