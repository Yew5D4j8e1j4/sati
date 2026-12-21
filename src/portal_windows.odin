#+build windows
package sati

import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:thread"
import win32 "core:sys/windows"
import plat "platform"

// Native Windows platform services:
// - IFileOpenDialog / IFileSaveDialog (STA worker thread)
// - MessageBoxW (worker thread)
// - ChooseColorW (worker thread)
// - Shell_NotifyIconW (system tray)
// Reuses Sati's existing dialog_complete_* + request_frame contract.

@(private)
Win_File_Dialog_Job :: struct {
	state:            ^State,
	handle:           Dialog_Handle,
	kind:             File_Dialog_Kind,
	title:            string,
	default_location: string,
	accept_label:     string,
	allow_many:       bool,
	filters:          [dynamic]File_Filter,
}

@(private)
win32_show_file_dialog :: proc(state: ^State, req: File_Dialog_Request) -> bool {
	if state == nil {return false}
	job := new(Win_File_Dialog_Job)
	job.state = state
	job.handle = req.handle
	job.kind = req.kind
	job.title = strings.clone(req.config.title)
	job.default_location = strings.clone(req.config.default_location)
	job.accept_label = strings.clone(req.config.accept_label)
	job.allow_many = req.config.allow_many
	for f in req.config.filters {
		append(&job.filters, File_Filter{
			name    = strings.clone(f.name),
			pattern = strings.clone(f.pattern),
		})
	}
	t := thread.create_and_start_with_data(job, win32_file_dialog_worker, self_cleanup = true)
	if t == nil {
		win32_file_dialog_job_free(job)
		return false
	}
	return true
}

@(private)
win32_file_dialog_job_free :: proc(job: ^Win_File_Dialog_Job) {
	if job == nil {return}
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
win32_file_dialog_worker :: proc(raw: rawptr) {
	job := cast(^Win_File_Dialog_Job)raw
	defer win32_file_dialog_job_free(job)
	defer free_all(context.temp_allocator)

	hr_init := win32.CoInitializeEx(nil, .APARTMENTTHREADED)
	defer if hr_init >= 0 {win32.CoUninitialize()}

	is_save := job.kind == .Save_File
	clsid := is_save ? win32.CLSID_FileSaveDialog : win32.CLSID_FileOpenDialog
	iid := is_save ? win32.IID_IFileSaveDialog : win32.IID_IFileOpenDialog

	dlg_raw: rawptr
	hr := win32.CoCreateInstance(clsid, nil, win32.CLSCTX_INPROC_SERVER, iid, &dlg_raw)
	if hr < 0 || dlg_raw == nil {
		dialog_complete_file(job.state, job.handle, .Failed, nil, -1, fmt.tprintf("CoCreateInstance(FileDialog) failed: init=0x%08x hr=0x%08x clsid=%p iid=%p", u32(hr_init), u32(hr), clsid, iid))
		return
	}
	dlg := cast(^win32.IFileDialog)dlg_raw
	defer dlg->Release()

	opts: win32.FILEOPENDIALOGOPTIONS
	if dlg->GetOptions(&opts) >= 0 {
		opts |= win32.FOS_FORCEFILESYSTEM | win32.FOS_NOCHANGEDIR
		if job.kind == .Open_Folder {opts |= win32.FOS_PICKFOLDERS}
		if job.kind == .Open_File && job.allow_many {opts |= win32.FOS_ALLOWMULTISELECT}
		_ = dlg->SetOptions(opts)
	}
	if len(job.title) > 0 {
		_ = dlg->SetTitle(win32.utf8_to_wstring(job.title, context.temp_allocator))
	}
	if len(job.accept_label) > 0 {
		_ = dlg->SetOkButtonLabel(win32.utf8_to_wstring(job.accept_label, context.temp_allocator))
	}
	if len(job.default_location) > 0 {
		folder_item: ^win32.IShellItem
		wloc := win32.utf8_to_wstring(job.default_location, context.temp_allocator)
		if win32.SHCreateItemFromParsingName(wloc, nil, win32.IID_IShellItem, cast(^rawptr)&folder_item) >= 0 && folder_item != nil {
			_ = dlg->SetFolder(folder_item)
			folder_item->Release()
		}
	}
	if job.kind != .Open_Folder && len(job.filters) > 0 {
		specs := make([]win32.COMDLG_FILTERSPEC, len(job.filters), context.temp_allocator)
		for f, i in job.filters {
			specs[i] = {
				pszName = win32.utf8_to_wstring(f.name, context.temp_allocator),
				pszSpec = win32.utf8_to_wstring(len(f.pattern) > 0 ? f.pattern : "*.*", context.temp_allocator),
			}
		}
		_ = dlg->SetFileTypes(win32.UINT(len(specs)), raw_data(specs))
		// QTBUG-31381: set default extension on Save dialogs from first filter so Windows updates extension.
		if is_save {
			pat := job.filters[0].pattern
			if dot := strings.index_byte(pat, '.'); dot >= 0 && dot + 1 < len(pat) {
				ext := pat[dot + 1:]
				if semi := strings.index_byte(ext, ';'); semi >= 0 {ext = ext[:semi]}
				if len(ext) > 0 && ext != "*" {
					_ = dlg->SetDefaultExtension(win32.utf8_to_wstring(ext, context.temp_allocator))
				}
			}
		}
	}

	// Pass nil owner from worker thread to avoid cross-thread Win32 parenting deadlocks.
	hr_show := dlg->Show(nil)
	if hr_show < 0 {
		// HRESULT_FROM_WIN32(ERROR_CANCELLED) == 0x800704C7
		if u32(hr_show) == 0x800704C7 {
			dialog_complete_file(job.state, job.handle, .Cancelled, nil)
		} else {
			dialog_complete_file(job.state, job.handle, .Failed, nil, -1, "file dialog failed")
		}
		return
	}

	paths := make([dynamic]string, 0, 4, context.temp_allocator)
	selected_filter := -1
	if ft_idx: win32.UINT; dlg->GetFileTypeIndex(&ft_idx) >= 0 && ft_idx > 0 {
		selected_filter = int(ft_idx) - 1
	}

	if !is_save && job.allow_many && job.kind == .Open_File {
		open_dlg := cast(^win32.IFileOpenDialog)dlg_raw
		arr: ^win32.IShellItemArray
		if open_dlg->GetResults(&arr) >= 0 && arr != nil {
			defer arr->Release()
			count: win32.DWORD
			if arr->GetCount(&count) >= 0 {
				for i in 0 ..< count {
					item: ^win32.IShellItem
					if arr->GetItemAt(i, &item) >= 0 && item != nil {
						wpath: win32.LPWSTR
						if item->GetDisplayName(.FILESYSPATH, &wpath) >= 0 && wpath != nil {
							if s, err := win32.wstring_to_utf8_alloc(win32.wstring(wpath), -1, context.temp_allocator); err == nil {
								append(&paths, s)
							}
							win32.CoTaskMemFree(wpath)
						}
						item->Release()
					}
				}
			}
		}
	} else {
		item: ^win32.IShellItem
		if dlg->GetResult(&item) >= 0 && item != nil {
			defer item->Release()
			wpath: win32.LPWSTR
			if item->GetDisplayName(.FILESYSPATH, &wpath) >= 0 && wpath != nil {
				if s, err := win32.wstring_to_utf8_alloc(win32.wstring(wpath), -1, context.temp_allocator); err == nil {
					append(&paths, s)
				}
				win32.CoTaskMemFree(wpath)
			}
		}
	}

	if len(paths) > 0 {
		dialog_complete_file(job.state, job.handle, .Accepted, paths[:], selected_filter)
	} else {
		dialog_complete_file(job.state, job.handle, .Cancelled, nil)
	}
}

// -----------------------------------------------------------------------------
// Native Alert (MessageBoxW on worker thread)
// -----------------------------------------------------------------------------

@(private)
Win_Alert_Job :: struct {
	state:      ^State,
	owner_hwnd: win32.HWND,
	handle:     Dialog_Handle,
	title:      string,
	message:    string,
	severity:   Alert_Severity,
	num_btns:   int,
}

@(private)
win32_show_alert :: proc(state: ^State, req: Alert_Request) -> bool {
	if state == nil {return false}
	job := new(Win_Alert_Job)
	job.state = state
	job.owner_hwnd = win32.HWND(uintptr(state.native_window))
	job.handle = req.handle
	job.title = strings.clone(req.config.title)
	job.message = strings.clone(req.config.message)
	job.severity = req.config.severity
	job.num_btns = len(req.config.buttons)
	t := thread.create_and_start_with_data(job, win32_alert_worker, self_cleanup = true)
	if t == nil {
		delete(job.title)
		delete(job.message)
		free(job)
		return false
	}
	return true
}

@(private)
win32_alert_worker :: proc(raw: rawptr) {
	job := cast(^Win_Alert_Job)raw
	defer {
		delete(job.title)
		delete(job.message)
		free(job)
		free_all(context.temp_allocator)
	}

	flags: win32.UINT
	switch job.num_btns {
	case 0, 1: flags |= win32.MB_OK
	case 2:    flags |= win32.MB_OKCANCEL
	case:      flags |= win32.MB_YESNOCANCEL
	}
	#partial switch job.severity {
	case .Info:    flags |= win32.MB_ICONINFORMATION
	case .Warning: flags |= win32.MB_ICONWARNING
	case .Error:   flags |= win32.MB_ICONERROR
	}

	res := win32.MessageBoxW(
		nil,
		win32.utf8_to_wstring(job.message, context.temp_allocator),
		win32.utf8_to_wstring(len(job.title) > 0 ? job.title : "Sati", context.temp_allocator),
		flags,
	)
	switch res {
	case win32.IDOK, win32.IDYES:
		dialog_complete_alert(job.state, job.handle, .Accepted, 0)
	case win32.IDNO:
		dialog_complete_alert(job.state, job.handle, .Accepted, 1)
	case:
		dialog_complete_alert(job.state, job.handle, .Cancelled, -1)
	}
}

// -----------------------------------------------------------------------------
// Native Color Picker (ChooseColorW on worker thread)
// -----------------------------------------------------------------------------

@(private)
Win_Color_Job :: struct {
	state:      ^State,
	owner_hwnd: win32.HWND,
	handle:     Dialog_Handle,
	initial:    RGBA,
}

@(private)
win32_show_color_picker :: proc(state: ^State, req: Color_Dialog_Request) -> bool {
	if state == nil {return false}
	job := new(Win_Color_Job)
	job.state = state
	job.owner_hwnd = win32.HWND(uintptr(state.native_window))
	job.handle = req.handle
	job.initial = req.initial
	t := thread.create_and_start_with_data(job, win32_color_worker, self_cleanup = true)
	if t == nil {
		free(job)
		return false
	}
	return true
}

@(private)
win32_color_worker :: proc(raw: rawptr) {
	job := cast(^Win_Color_Job)raw
	defer free(job)

	custom_colors: [16]win32.COLORREF
	r := u32(clamp(math.round(job.initial.r * 255.0), 0, 255))
	g := u32(clamp(math.round(job.initial.g * 255.0), 0, 255))
	b := u32(clamp(math.round(job.initial.b * 255.0), 0, 255))

	cc := win32.CHOOSECOLORW{
		lStructSize  = size_of(win32.CHOOSECOLORW),
		hwndOwner    = nil,
		rgbResult    = win32.COLORREF(r | (g << 8) | (b << 16)),
		lpCustColors = &custom_colors[0],
		Flags        = win32.CC_RGBINIT | win32.CC_FULLOPEN,
	}
	if win32.ChooseColorW(&cc) {
		out := RGBA{
			f32(cc.rgbResult & 0xFF) / 255.0,
			f32((cc.rgbResult >> 8) & 0xFF) / 255.0,
			f32((cc.rgbResult >> 16) & 0xFF) / 255.0,
			1.0,
		}
		dialog_complete_color(job.state, job.handle, .Accepted, out)
	} else {
		dialog_complete_color(job.state, job.handle, .Cancelled, job.initial)
	}
}

// -----------------------------------------------------------------------------
// Native Popup / Context Menus (HMENU + TrackPopupMenuEx)
// -----------------------------------------------------------------------------

@(private)
win32_build_hmenu :: proc(entries: []Menu_Entry) -> win32.HMENU {
	hmenu := win32.CreatePopupMenu()
	if hmenu == nil {return nil}
	for entry in entries {
		switch entry.kind {
		case .Separator:
			_ = win32.AppendMenuW(hmenu, win32.MF_SEPARATOR, 0, nil)
		case .Submenu:
			sub := win32_build_hmenu(entry.children)
			if sub == nil {continue}
			flags := win32.UINT(win32.MF_POPUP)
			if entry.disabled {flags |= win32.MF_GRAYED}
			lbl := win32.utf8_to_wstring(entry.label, context.temp_allocator)
			_ = win32.AppendMenuW(hmenu, flags, uintptr(sub), lbl)
		case .Item, .Checkbox, .Radio:
			flags := win32.UINT(win32.MF_STRING)
			if entry.disabled {flags |= win32.MF_GRAYED}
			if entry.checked {flags |= win32.MF_CHECKED}
			text := entry.label
			if len(entry.shortcut) > 0 {
				text = strings.concatenate({entry.label, "\t", entry.shortcut}, context.temp_allocator)
			}
			lbl := win32.utf8_to_wstring(text, context.temp_allocator)
			_ = win32.AppendMenuW(hmenu, flags, uintptr(entry.id), lbl)
		}
	}
	return hmenu
}

@(private)
win32_show_popup_menu :: proc(state: ^State, req: ^Popup_Menu_Request) -> bool {
	if state == nil || req == nil || len(req.items) == 0 || state.native_window == 0 {return false}
	hwnd := win32.HWND(uintptr(state.native_window))
	hmenu := win32_build_hmenu(req.items)
	if hmenu == nil {return false}
	defer win32.DestroyMenu(hmenu)

	geom := state.platform_backend.window_geometry(state.platform_backend.data, state.native_window)
	scale := geom.scale > 0 ? geom.scale : 1.0
	pt := win32.POINT{
		win32.LONG(math.round(req.position.x * scale)),
		win32.LONG(math.round(req.position.y * scale)),
	}
	win32.ClientToScreen(hwnd, &pt)
	win32.SetForegroundWindow(hwnd)
	cmd := plat.TrackPopupMenuEx(hmenu, win32.TPM_RETURNCMD | win32.TPM_RIGHTBUTTON, win32.c_int(pt.x), win32.c_int(pt.y), hwnd, nil)
	if cmd != false {
		req.clicked = u32(transmute(i32)cmd)
	}
	return true
}

// -----------------------------------------------------------------------------
// Native System Tray (Shell_NotifyIconW + HMENU + custom HICON)
// -----------------------------------------------------------------------------

@(private)
Win32_Tray_Entry :: struct {
	state:       ^State,
	tray_id:     Tray_ID,
	hwnd:        win32.HWND,
	custom_icon: win32.HICON,
	tooltip:     string,
	entries:     [dynamic]Menu_Entry,
}

@(private)
win32_tray_mutex: sync.Mutex
@(private)
win32_next_tray_id: u32 = 1
@(private)
win32_trays: [dynamic]Win32_Tray_Entry

@(private)
win32_clone_menu_entries :: proc(src: []Menu_Entry, alloc: mem.Allocator) -> [dynamic]Menu_Entry {
	out := make([dynamic]Menu_Entry, 0, len(src), alloc)
	for e in src {
		ce := e
		ce.label = strings.clone(e.label, alloc)
		ce.shortcut = strings.clone(e.shortcut, alloc)
		if len(e.children) > 0 {
			kids := win32_clone_menu_entries(e.children, alloc)
			ce.children = kids[:]
		} else {
			ce.children = nil
		}
		append(&out, ce)
	}
	return out
}

@(private)
win32_free_menu_entries :: proc(entries: []Menu_Entry, alloc: mem.Allocator) {
	for e in entries {
		delete(e.label, alloc)
		delete(e.shortcut, alloc)
		if len(e.children) > 0 {
			win32_free_menu_entries(e.children, alloc)
			delete(e.children, alloc)
		}
	}
}

@(private)
win32_create_hicon_from_image :: proc(state: ^State, handle: Image_Handle) -> win32.HICON {
	if state == nil || handle == INVALID_IMAGE_HANDLE {return nil}
	entry := image_entry(&state.images, handle)
	if entry == nil || entry.status != .Ready || entry.width <= 0 || entry.height <= 0 || len(entry.cpu_pixels) < int(entry.width * entry.height * 4) {
		return nil
	}
	w := int(entry.width)
	h := int(entry.height)

	screen_dc := win32.GetDC(nil)
	if screen_dc == nil {return nil}
	defer win32.ReleaseDC(nil, screen_dc)

	bmi: win32.BITMAPINFO
	bmi.bmiHeader.biSize = size_of(win32.BITMAPINFOHEADER)
	bmi.bmiHeader.biWidth = win32.LONG(w)
	bmi.bmiHeader.biHeight = -win32.LONG(h)
	bmi.bmiHeader.biPlanes = 1
	bmi.bmiHeader.biBitCount = 32
	bmi.bmiHeader.biCompression = win32.BI_RGB

	raw_bits: win32.PVOID
	color_bmp := win32.CreateDIBSection(screen_dc, &bmi, win32.DIB_RGB_COLORS, &raw_bits, nil, 0)
	if color_bmp == nil || raw_bits == nil {return nil}
	defer win32.DeleteObject(win32.HGDIOBJ(color_bmp))

	dst := cast([^]u8)raw_bits
	for i in 0 ..< w * h {
		// RGBA -> BGRA
		dst[i * 4 + 0] = entry.cpu_pixels[i * 4 + 2]
		dst[i * 4 + 1] = entry.cpu_pixels[i * 4 + 1]
		dst[i * 4 + 2] = entry.cpu_pixels[i * 4 + 0]
		dst[i * 4 + 3] = entry.cpu_pixels[i * 4 + 3]
	}

	mask_bmp := win32.CreateBitmap(win32.c_int(w), win32.c_int(h), 1, 1, nil)
	if mask_bmp == nil {return nil}
	defer win32.DeleteObject(win32.HGDIOBJ(mask_bmp))

	ii := win32.ICONINFO{
		fIcon    = true,
		hbmMask  = mask_bmp,
		hbmColor = color_bmp,
	}
	return win32.CreateIconIndirect(&ii)
}

@(private)
win32_handle_tray_recreate :: proc(hwnd: win32.HWND) {
	sync.mutex_guard(&win32_tray_mutex)
	for &tr in win32_trays {
		if tr.hwnd != hwnd {continue}
		nid: win32.NOTIFYICONDATAW
		nid.cbSize = size_of(win32.NOTIFYICONDATAW)
		nid.hWnd = tr.hwnd
		nid.uID = u32(tr.tray_id)
		nid.uFlags = win32.NIF_TIP | win32.NIF_ICON | win32.NIF_MESSAGE
		nid.uCallbackMessage = plat.WIN32_TRAY_CALLBACK_MSG
		nid.hIcon = tr.custom_icon != nil ? tr.custom_icon : win32.LoadIconW(nil, transmute(win32.LPCWSTR)uintptr(32512))
		if len(tr.tooltip) > 0 {
			wbuf := win32.utf8_to_utf16(tr.tooltip, context.temp_allocator)
			n := min(len(wbuf), len(nid.szTip) - 1)
			copy(nid.szTip[:n], wbuf[:n])
			nid.szTip[n] = 0
		}
		if win32.Shell_NotifyIconW(win32.NIM_ADD, &nid) {
			nid.uVersion = plat.NOTIFYICON_VERSION_4
			_ = win32.Shell_NotifyIconW(win32.NIM_SETVERSION, &nid)
		}
	}
}

@(private)
win32_handle_tray_msg :: proc(hwnd: win32.HWND, tray_id: u32, mouse_msg: win32.UINT) {
	if mouse_msg == win32.WM_LBUTTONUP || mouse_msg == plat.NIN_SELECT {
		// Bring window to foreground on left-click tray icon.
		win32.ShowWindow(hwnd, win32.SW_RESTORE)
		win32.SetForegroundWindow(hwnd)
		return
	}
	if mouse_msg != win32.WM_RBUTTONUP && mouse_msg != win32.WM_CONTEXTMENU {return}
	target_state: ^State
	hmenu: win32.HMENU
	{
		sync.mutex_guard(&win32_tray_mutex)
		for &tr in win32_trays {
			if tr.hwnd == hwnd && u32(tr.tray_id) == tray_id {
				target_state = tr.state
				if len(tr.entries) > 0 {
					hmenu = win32_build_hmenu(tr.entries[:])
				}
				break
			}
		}
	}
	if hmenu == nil || target_state == nil {return}
	defer win32.DestroyMenu(hmenu)

	pt: win32.POINT
	win32.GetCursorPos(&pt)
	win32.SetForegroundWindow(hwnd)
	cmd := plat.TrackPopupMenuEx(hmenu, win32.TPM_RETURNCMD | win32.TPM_RIGHTBUTTON, win32.c_int(pt.x), win32.c_int(pt.y), hwnd, nil)
	if cmd != false {
		action_id := u32(transmute(i32)cmd)
		if action_id != 0 {
			mm := &target_state.menus
			{
				sync.mutex_guard(&mm.mutex)
				for _, &slot in mm.trays {
					if u32(slot.tray_id) == tray_id {
						append(&slot.pending_actions, action_id)
						break
					}
				}
			}
			request_frame(target_state.ctx)
		}
	}
}

@(private)
win32_tray_create :: proc(state: ^State, icon: Image_Handle, tooltip: string) -> Tray_ID {
	if state == nil || state.native_window == 0 {return 0}
	plat.win32_tray_msg_handler = win32_handle_tray_msg
	plat.win32_tray_recreate_handler = win32_handle_tray_recreate

	custom_hicon := win32_create_hicon_from_image(state, icon)
	sync.mutex_guard(&win32_tray_mutex)
	id := win32_next_tray_id
	win32_next_tray_id += 1

	hwnd := win32.HWND(uintptr(state.native_window))
	nid: win32.NOTIFYICONDATAW
	nid.cbSize = size_of(win32.NOTIFYICONDATAW)
	nid.hWnd = hwnd
	nid.uID = id
	nid.uFlags = win32.NIF_TIP | win32.NIF_ICON | win32.NIF_MESSAGE
	nid.uCallbackMessage = plat.WIN32_TRAY_CALLBACK_MSG
	nid.hIcon = custom_hicon != nil ? custom_hicon : win32.LoadIconW(nil, transmute(win32.LPCWSTR)uintptr(32512))
	if len(tooltip) > 0 {
		wbuf := win32.utf8_to_utf16(tooltip, context.temp_allocator)
		n := min(len(wbuf), len(nid.szTip) - 1)
		copy(nid.szTip[:n], wbuf[:n])
		nid.szTip[n] = 0
	}
	if !win32.Shell_NotifyIconW(win32.NIM_ADD, &nid) {
		if custom_hicon != nil {win32.DestroyIcon(custom_hicon)}
		return 0
	}
	nid.uVersion = plat.NOTIFYICON_VERSION_4
	_ = win32.Shell_NotifyIconW(win32.NIM_SETVERSION, &nid)
	append(&win32_trays, Win32_Tray_Entry{
		state       = state,
		tray_id     = Tray_ID(id),
		hwnd        = hwnd,
		custom_icon = custom_hicon,
		tooltip     = strings.clone(tooltip, context.allocator),
	})
	return Tray_ID(id)
}

@(private)
win32_tray_sync :: proc(state: ^State, tray: Tray_ID, tooltip: string, entries: []Menu_Entry, spec_hash: u64) -> bool {
	_ = spec_hash
	if state == nil || state.native_window == 0 || tray == 0 {return false}
	{
		sync.mutex_guard(&win32_tray_mutex)
		for &tr in win32_trays {
			if tr.tray_id == tray {
				win32_free_menu_entries(tr.entries[:], context.allocator)
				delete(tr.entries)
				tr.entries = win32_clone_menu_entries(entries, context.allocator)
				break
			}
		}
	}
	nid: win32.NOTIFYICONDATAW
	nid.cbSize = size_of(win32.NOTIFYICONDATAW)
	nid.hWnd = win32.HWND(uintptr(state.native_window))
	nid.uID = u32(tray)
	nid.uFlags = win32.NIF_TIP
	if len(tooltip) > 0 {
		wbuf := win32.utf8_to_utf16(tooltip, context.temp_allocator)
		n := min(len(wbuf), len(nid.szTip) - 1)
		copy(nid.szTip[:n], wbuf[:n])
		nid.szTip[n] = 0
	}
	return bool(win32.Shell_NotifyIconW(win32.NIM_MODIFY, &nid))
}

@(private)
win32_trays_shutdown :: proc(state: ^State) {
	if state == nil {return}
	sync.mutex_guard(&win32_tray_mutex)
	for i := len(win32_trays) - 1; i >= 0; i -= 1 {
		if win32_trays[i].state == state {
			nid: win32.NOTIFYICONDATAW
			nid.cbSize = size_of(win32.NOTIFYICONDATAW)
			nid.hWnd = win32_trays[i].hwnd
			nid.uID = u32(win32_trays[i].tray_id)
			_ = win32.Shell_NotifyIconW(win32.NIM_DELETE, &nid)
			win32_free_menu_entries(win32_trays[i].entries[:], context.allocator)
			delete(win32_trays[i].entries)
			delete(win32_trays[i].tooltip)
			if win32_trays[i].custom_icon != nil {
				win32.DestroyIcon(win32_trays[i].custom_icon)
			}
			unordered_remove(&win32_trays, i)
		}
	}
}

@(private)
win32_tray_destroy :: proc(state: ^State, tray: Tray_ID) {
	if state == nil || state.native_window == 0 || tray == 0 {return}
	nid: win32.NOTIFYICONDATAW
	nid.cbSize = size_of(win32.NOTIFYICONDATAW)
	nid.hWnd = win32.HWND(uintptr(state.native_window))
	nid.uID = u32(tray)
	_ = win32.Shell_NotifyIconW(win32.NIM_DELETE, &nid)

	sync.mutex_guard(&win32_tray_mutex)
	for i := 0; i < len(win32_trays); i += 1 {
		if win32_trays[i].tray_id == tray {
			win32_free_menu_entries(win32_trays[i].entries[:], context.allocator)
			delete(win32_trays[i].entries)
			delete(win32_trays[i].tooltip)
			if win32_trays[i].custom_icon != nil {
				win32.DestroyIcon(win32_trays[i].custom_icon)
			}
			unordered_remove(&win32_trays, i)
			break
		}
	}
}
