package sati

import "core:mem"
import "core:strings"
import "core:sync"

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
