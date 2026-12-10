package sati

import "base:runtime"
import "core:c"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import SDL "../vendor/sdl3"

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
	case .Default:           return .DEFAULT
	case .Pointer:           return .POINTER
	case .Text:              return .TEXT
	case .Resize_Horizontal: return .EW_RESIZE
	case .Resize_Vertical:   return .NS_RESIZE
	// SDL 3.4.20 lacks SDL_SYSTEM_CURSOR_GRAB/GRABBING (added in SDL 3.6.0);
	// fall back to DEFAULT rather than the misleading 4-way MOVE cursor.
	case .Grab, .Grabbing:   return .DEFAULT
	case .Not_Allowed:       return .NOT_ALLOWED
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
