#+build windows
package platform

import "base:runtime"
import "core:math"
import "core:mem"
import "core:strings"
import win32 "core:sys/windows"

// Full OLE IDropTarget implementation for native Windows drag-and-drop:
// - Live DragEnter / DragOver / DragLeave hover feedback
// - CF_HDROP (file drops) + CF_UNICODETEXT (text drops)

foreign import ole32_dnd "system:Ole32.lib"
foreign import shell32_dnd "system:Shell32.lib"

@(default_calling_convention = "system")
foreign ole32_dnd {
	OleInitialize    :: proc(pvReserved: rawptr) -> win32.HRESULT ---
	OleUninitialize  :: proc() ---
	RegisterDragDrop :: proc(hwnd: win32.HWND, pDropTarget: rawptr) -> win32.HRESULT ---
	RevokeDragDrop   :: proc(hwnd: win32.HWND) -> win32.HRESULT ---
	ReleaseStgMedium :: proc(pmedium: ^OLE_STGMEDIUM) ---
	DoDragDrop       :: proc(pDataObj: rawptr, pDropSource: rawptr, dwOKEffects: win32.DWORD, pdwEffect: ^win32.DWORD) -> win32.HRESULT ---
}

@(default_calling_convention = "system")
foreign shell32_dnd {
	SHCreateDataObject :: proc(folder: rawptr, count: u32, children: rawptr, inner: rawptr,
	                          iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT ---
}

@(private)
DROPEFFECT_NONE :: win32.DWORD(0)
@(private)
DROPEFFECT_COPY :: win32.DWORD(1)
@(private)
DROPEFFECT_MOVE :: win32.DWORD(2)
@(private)
DRAGDROP_S_DROP              :: win32.HRESULT(0x00040100)
@(private)
DRAGDROP_S_CANCEL            :: win32.HRESULT(0x00040101)
@(private)
DRAGDROP_S_USEDEFAULTCURSORS :: win32.HRESULT(0x00040102)
@(private)
DVASPECT_CONTENT :: win32.DWORD(1)
@(private)
TYMED_HGLOBAL :: win32.DWORD(1)

@(private)
OLE_FORMATETC :: struct {
	cfFormat: win32.WORD,
	ptd:      rawptr,
	dwAspect: win32.DWORD,
	lindex:   win32.LONG,
	tymed:    win32.DWORD,
}

@(private)
OLE_STGMEDIUM :: struct {
	tymed:          win32.DWORD,
	hGlobal:        win32.HANDLE,
	pUnkForRelease: rawptr,
}

@(private)
OLE_IDataObject :: struct {
	vtbl: [^]rawptr,
}

@(private)
ole_data_query :: proc(obj: ^OLE_IDataObject, fmt: ^OLE_FORMATETC) -> bool {
	if obj == nil || obj.vtbl == nil {return false}
	// IDataObject::QueryGetData is vtable slot 5 (0:QI, 1:AddRef, 2:Release, 3:GetData, 4:GetDataHere, 5:QueryGetData).
	qgd := cast(proc "system" (^OLE_IDataObject, ^OLE_FORMATETC) -> win32.HRESULT)(obj.vtbl[5])
	return qgd(obj, fmt) == 0
}

@(private)
ole_data_get :: proc(obj: ^OLE_IDataObject, fmt: ^OLE_FORMATETC, med: ^OLE_STGMEDIUM) -> bool {
	if obj == nil || obj.vtbl == nil {return false}
	// IDataObject::GetData is vtable slot 3.
	gd := cast(proc "system" (^OLE_IDataObject, ^OLE_FORMATETC, ^OLE_STGMEDIUM) -> win32.HRESULT)(obj.vtbl[3])
	return gd(obj, fmt, med) == 0
}

@(private)
IID_IUnknown_OLE := win32.GUID{0x00000000, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}
@(private)
IID_IDropTarget_OLE := win32.GUID{0x00000122, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}

@(private)
OLE_Drop_Target_Vtbl :: struct {
	QueryInterface: proc "system" (this: ^Win32_Drop_Target, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT,
	AddRef:         proc "system" (this: ^Win32_Drop_Target) -> u32,
	Release:        proc "system" (this: ^Win32_Drop_Target) -> u32,
	DragEnter:      proc "system" (this: ^Win32_Drop_Target, data_obj: ^OLE_IDataObject, key_state: win32.DWORD, pt: win32.POINT, effect: ^win32.DWORD) -> win32.HRESULT,
	DragOver:       proc "system" (this: ^Win32_Drop_Target, key_state: win32.DWORD, pt: win32.POINT, effect: ^win32.DWORD) -> win32.HRESULT,
	DragLeave:      proc "system" (this: ^Win32_Drop_Target) -> win32.HRESULT,
	Drop:           proc "system" (this: ^Win32_Drop_Target, data_obj: ^OLE_IDataObject, key_state: win32.DWORD, pt: win32.POINT, effect: ^win32.DWORD) -> win32.HRESULT,
}

Win32_Drop_Target :: struct {
	vtbl:       ^OLE_Drop_Target_Vtbl,
	window:     ^Win32_Window,
	ref_count:  u32,
	has_files:  bool,
	has_text:   bool,
	allocator:  mem.Allocator,
	hovered:    bool,
	helper_entered: bool,
	helper:     ^OLE_IDataObject,
}

@(private)
win32_drop_screen_to_logical :: proc(w: ^Win32_Window, pt: win32.POINT) -> (x, y: f32) {
	p := pt
	win32.ScreenToClient(w.hwnd, &p)
	scale := w.geom.scale > 0 ? w.geom.scale : 1.0
	return f32(p.x) / scale, f32(p.y) / scale
}

@(private)
win32_dt_qi :: proc "system" (this: ^Win32_Drop_Target, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT {
	if out == nil {return win32.HRESULT(transmute(i32)u32(win32.E_POINTER))}
	if iid^ == IID_IUnknown_OLE || iid^ == IID_IDropTarget_OLE {
		this.ref_count += 1
		out^ = this
		return 0
	}
	out^ = nil
	return win32.HRESULT(transmute(i32)u32(win32.E_NOINTERFACE))
}

@(private)
win32_dt_addref :: proc "system" (this: ^Win32_Drop_Target) -> u32 {
	this.ref_count += 1
	return this.ref_count
}

@(private)
win32_dt_release :: proc "system" (this: ^Win32_Drop_Target) -> u32 {
	this.ref_count -= 1
	refs := this.ref_count
	if refs == 0 {
		context = runtime.default_context()
		com_release_raw(this.helper)
		free(this, this.allocator)
	}
	return refs
}

@(private)
win32_dt_drag_enter :: proc "system" (this: ^Win32_Drop_Target, data_obj: ^OLE_IDataObject, key_state: win32.DWORD, pt: win32.POINT, effect: ^win32.DWORD) -> win32.HRESULT {
	_ = key_state
	context = runtime.default_context()
	w := this.window
	if effect == nil {return 0}
	this.has_files = false
	this.has_text = false
	if win32_drop_accepts_copy(this, effect) {
		fmt_hdrop := OLE_FORMATETC{cfFormat = win32.WORD(win32.CF_HDROP), dwAspect = DVASPECT_CONTENT, lindex = -1, tymed = TYMED_HGLOBAL}
		fmt_text := OLE_FORMATETC{cfFormat = win32.WORD(win32.CF_UNICODETEXT), dwAspect = DVASPECT_CONTENT, lindex = -1, tymed = TYMED_HGLOBAL}
		this.has_files = ole_data_query(data_obj, &fmt_hdrop)
		this.has_text = ole_data_query(data_obj, &fmt_text)
	}
	this.hovered = this.has_files || this.has_text
	effect^ = this.hovered ? DROPEFFECT_COPY : DROPEFFECT_NONE

	// Shell drag visuals also belong on the source HWND, where data delivery is disabled.
	if helper := this.helper; helper != nil && w != nil && data_obj != nil {
		enter := cast(proc "system" (^OLE_IDataObject, win32.HWND, ^OLE_IDataObject, ^win32.POINT, win32.DWORD) -> win32.HRESULT)helper.vtbl[3]
		point := pt
		this.helper_entered = win32.SUCCEEDED(enter(helper, w.hwnd, data_obj, &point, effect^))
	}
	if !this.hovered {return 0}

	x, y := win32_drop_screen_to_logical(w, pt)
	now := win32_now_ns()
	win32_emit(w.backend, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_Begin{x = x, y = y}})
	return 0
}

@(private)
win32_dt_drag_over :: proc "system" (this: ^Win32_Drop_Target, key_state: win32.DWORD, pt: win32.POINT, effect: ^win32.DWORD) -> win32.HRESULT {
	_ = key_state
	context = runtime.default_context()
	w := this.window
	if effect == nil {return 0}
	accepts := win32_drop_accepts_copy(this, effect) && this.hovered
	effect^ = accepts ? DROPEFFECT_COPY : DROPEFFECT_NONE
	if this.helper_entered {
		helper := this.helper
		over := cast(proc "system" (^OLE_IDataObject, ^win32.POINT, win32.DWORD) -> win32.HRESULT)helper.vtbl[5]
		point := pt
		_ = over(helper, &point, effect^)
	}
	if !accepts {return 0}

	x, y := win32_drop_screen_to_logical(w, pt)
	win32_emit(w.backend, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Drop_Motion{x = x, y = y}})
	return 0
}

@(private)
win32_dt_drag_leave :: proc "system" (this: ^Win32_Drop_Target) -> win32.HRESULT {
	context = runtime.default_context()
	w := this.window
	if this.helper_entered {
		this.helper_entered = false
		helper := this.helper
		leave := cast(proc "system" (^OLE_IDataObject) -> win32.HRESULT)helper.vtbl[4]
		_ = leave(helper)
	}
	if this.hovered {
		this.hovered = false
		win32_emit(w.backend, Event{window = w.handle, timestamp_ns = win32_now_ns(), payload = Event_Drop_Leave{}})
	}
	this.has_files = false
	this.has_text = false
	return 0
}

@(private)
win32_dt_drop :: proc "system" (this: ^Win32_Drop_Target, data_obj: ^OLE_IDataObject, key_state: win32.DWORD, pt: win32.POINT, effect: ^win32.DWORD) -> win32.HRESULT {
	_ = key_state
	context = runtime.default_context()
	w := this.window
	if !win32_drop_accepts_copy(this, effect) || !this.hovered {
		if effect != nil {effect^ = DROPEFFECT_NONE}
		return win32_dt_drag_leave(this)
	}
	x, y := win32_drop_screen_to_logical(w, pt)
	now := win32_now_ns()
	delivered := false

	fmt_hdrop := OLE_FORMATETC{cfFormat = win32.WORD(win32.CF_HDROP), dwAspect = DVASPECT_CONTENT, lindex = -1, tymed = TYMED_HGLOBAL}
	medium: OLE_STGMEDIUM
	if this.has_files && ole_data_get(data_obj, &fmt_hdrop, &medium) {
		defer ReleaseStgMedium(&medium)
		if medium.tymed == TYMED_HGLOBAL {
			delivered = win32_emit_dropped_files(w, win32.HDROP(medium.hGlobal), x, y, now)
		}
	}
	if !delivered && this.has_text {
		fmt_text := OLE_FORMATETC{cfFormat = win32.WORD(win32.CF_UNICODETEXT), dwAspect = DVASPECT_CONTENT, lindex = -1, tymed = TYMED_HGLOBAL}
		text_medium: OLE_STGMEDIUM
		if ole_data_get(data_obj, &fmt_text, &text_medium) {
			defer ReleaseStgMedium(&text_medium)
			if text_medium.tymed == TYMED_HGLOBAL {
				if text, ok := win32_read_drop_text(win32.HGLOBAL(text_medium.hGlobal)); ok {
					win32_emit(w.backend, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_Text{x = x, y = y, text = text}})
					delivered = true
				}
			}
		}
	}

	if !delivered {
		effect^ = DROPEFFECT_NONE
		return win32_dt_drag_leave(this)
	}
	effect^ = DROPEFFECT_COPY
	if this.helper_entered {
		this.helper_entered = false
		helper := this.helper
		drop := cast(proc "system" (^OLE_IDataObject, ^OLE_IDataObject, ^win32.POINT, win32.DWORD) -> win32.HRESULT)helper.vtbl[6]
		point := pt
		_ = drop(helper, data_obj, &point, effect^)
	}
	this.hovered = false
	this.has_files = false
	this.has_text = false
	win32_emit(w.backend, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_Complete{x = x, y = y}})
	return 0
}

@(private)
win32_drop_accepts_copy :: proc(target: ^Win32_Drop_Target, effect: ^win32.DWORD) -> bool {
	if effect == nil {return false}
	w := target.window
	ok := w != nil && w.drop_enabled && w.backend != nil && w.backend.outbound_drag != w.hwnd &&
	      bool(win32.IsWindowEnabled(w.hwnd)) && effect^ & DROPEFFECT_COPY != 0
	if !ok {effect^ = DROPEFFECT_NONE}
	return ok
}

@(private)
win32_read_drop_text :: proc(handle: win32.HGLOBAL) -> (string, bool) {
	if handle == nil {return "", false}
	size := win32.GlobalSize(handle) / size_of(u16)
	if size == 0 || size > win32.SIZE_T(max(i32)) {return "", false}
	ptr := cast([^]u16)win32.GlobalLock(handle)
	if ptr == nil {return "", false}
	defer win32.GlobalUnlock(handle)
	units := ptr[:int(size)]
	for unit, i in units {
		if unit == 0 {
			text, err := win32.utf16_to_utf8_alloc(units[:i], context.temp_allocator)
			if i == 0 {return "", true}
			if err != nil {return "", false}
			normalized, _ := strings.replace_all(text, "\r\n", "\n", context.temp_allocator)
			return normalized, true
		}
	}
	return "", false
}

@(private)
win32_emit_dropped_files :: proc(w: ^Win32_Window, hdrop: win32.HDROP, x, y: f32, now: u64) -> bool {
	if hdrop == nil {return false}
	delivered := false
	count := win32.DragQueryFileW(hdrop, 0xffffffff, nil, 0)
	for i in 0 ..< count {
		chars := win32.DragQueryFileW(hdrop, i, nil, 0)
		if chars == 0 {continue}
		buf := make([]u16, int(chars) + 1, context.temp_allocator)
		n := win32.DragQueryFileW(hdrop, i, raw_data(buf), chars+1)
		if n == 0 {continue}
		if path, err := win32.utf16_to_utf8_alloc(buf[:n], context.temp_allocator); err == nil {
			win32_emit(w.backend, Event{window = w.handle, timestamp_ns = now, payload = Event_Drop_File{x = x, y = y, path = path}})
			delivered = true
		}
	}
	return delivered
}

win32_set_external_drop_enabled :: proc(data: rawptr, handle: Window_Handle, enabled: bool) -> bool {
	w := win32_find_window(cast(^Win32_Backend)data, handle)
	if w == nil {return false}
	if w.drop_enabled != enabled {
		w.drop_enabled = enabled
		if w.drop_target == nil {win32.DragAcceptFiles(w.hwnd, win32.BOOL(enabled))}
		if target := w.drop_target; target != nil && !enabled && target.hovered {
			_ = win32_dt_drag_leave(target)
		}
	}
	return true
}

@(private)
win32_drop_target_vtbl := OLE_Drop_Target_Vtbl{
	QueryInterface = win32_dt_qi,
	AddRef         = win32_dt_addref,
	Release        = win32_dt_release,
	DragEnter      = win32_dt_drag_enter,
	DragOver       = win32_dt_drag_over,
	DragLeave      = win32_dt_drag_leave,
	Drop           = win32_dt_drop,
}

@(private)
win32_drop_target_register :: proc(w: ^Win32_Window) {
	if w == nil || w.hwnd == nil || w.drop_target != nil || !w.backend.ole_inited {return}
	allocator := w.backend.allocator
	target, err := new(Win32_Drop_Target, allocator)
	if err != nil {return}
	target^ = {vtbl = &win32_drop_target_vtbl, window = w, ref_count = 1, allocator = allocator}
	if win32.FAILED(RegisterDragDrop(w.hwnd, target)) {
		_ = win32_dt_release(target)
		return
	}
	w.drop_target = target
	_ = win32.CoCreateInstance(&CLSID_DragDropHelper, nil, 1, &IID_IDropTargetHelper, cast(^rawptr)&target.helper)
}

@(private)
win32_drop_target_revoke :: proc(w: ^Win32_Window) {
	if w == nil || w.hwnd == nil || w.drop_target == nil {return}
	target := w.drop_target
	w.drop_target = nil
	if target.hovered || target.helper_entered {_ = win32_dt_drag_leave(target)}
	target.window = nil
	_ = RevokeDragDrop(w.hwnd)
	_ = win32_dt_release(target)
}

// -----------------------------------------------------------------------------
// Outbound OLE drag and drop (IDropSource and Shell-owned IDataObject)
// -----------------------------------------------------------------------------

@(private)
IID_IDropSource_OLE := win32.GUID{0x00000121, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}
@(private)
IID_IDataObject_OLE := win32.GUID{0x0000010e, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}

@(private)
OLE_Drop_Source_Vtbl :: struct {
	QueryInterface:    proc "system" (this: ^OLE_Drop_Source, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT,
	AddRef:            proc "system" (this: ^OLE_Drop_Source) -> u32,
	Release:           proc "system" (this: ^OLE_Drop_Source) -> u32,
	QueryContinueDrag: proc "system" (this: ^OLE_Drop_Source, esc: win32.BOOL, key_state: win32.DWORD) -> win32.HRESULT,
	GiveFeedback:      proc "system" (this: ^OLE_Drop_Source, effect: win32.DWORD) -> win32.HRESULT,
}

@(private)
OLE_Drop_Source :: struct {
	vtbl:      ^OLE_Drop_Source_Vtbl,
	ref_count: u32,
}

@(private)
ole_ds_qi :: proc "system" (this: ^OLE_Drop_Source, iid: ^win32.GUID, out: ^rawptr) -> win32.HRESULT {
	if out == nil {return win32.HRESULT(transmute(i32)u32(win32.E_POINTER))}
	if iid^ == IID_IUnknown_OLE || iid^ == IID_IDropSource_OLE {
		this.ref_count += 1
		out^ = this
		return 0
	}
	out^ = nil
	return win32.HRESULT(transmute(i32)u32(win32.E_NOINTERFACE))
}

@(private)
ole_ds_addref :: proc "system" (this: ^OLE_Drop_Source) -> u32 {
	this.ref_count += 1
	return this.ref_count
}

@(private)
ole_ds_release :: proc "system" (this: ^OLE_Drop_Source) -> u32 {
	if this.ref_count > 0 {this.ref_count -= 1}
	return this.ref_count
}

@(private)
ole_ds_query_continue :: proc "system" (_: ^OLE_Drop_Source, esc: win32.BOOL, key_state: win32.DWORD) -> win32.HRESULT {
	if esc != false {return DRAGDROP_S_CANCEL}
	if (key_state & win32.MK_LBUTTON) == 0 {return DRAGDROP_S_DROP}
	return 0
}

@(private)
ole_ds_give_feedback :: proc "system" (_: ^OLE_Drop_Source, _: win32.DWORD) -> win32.HRESULT {
	return DRAGDROP_S_USEDEFAULTCURSORS
}

@(private)
ole_drop_source_vtbl := OLE_Drop_Source_Vtbl{
	QueryInterface    = ole_ds_qi,
	AddRef            = ole_ds_addref,
	Release           = ole_ds_release,
	QueryContinueDrag = ole_ds_query_continue,
	GiveFeedback      = ole_ds_give_feedback,
}


@(private)
CLSID_DragDropHelper := win32.GUID{0x4657278a, 0x411b, 0x11d2, {0x83, 0x9a, 0, 0xc0, 0x4f, 0xd9, 0x18, 0xd0}}
@(private)
IID_IDropTargetHelper := win32.GUID{0x4657278b, 0x411b, 0x11d2, {0x83, 0x9a, 0, 0xc0, 0x4f, 0xd9, 0x18, 0xd0}}
@(private)
IID_IDragSourceHelper := win32.GUID{0xde5bf786, 0x477a, 0x11d2, {0x83, 0x9d, 0, 0xc0, 0x4f, 0xd9, 0x18, 0xd0}}

@(private)
OLE_Drag_Image :: struct {
	size: win32.SIZE,
	offset: win32.POINT,
	bitmap: win32.HBITMAP,
	color_key: win32.COLORREF,
}

@(private)
win32_set_drag_image :: proc(obj: ^OLE_IDataObject, rgba: []u8, w, h: i32, scale: f32, hotspot: [2]i32) {
	if w <= 0 || h <= 0 || int(w) > len(rgba) / 4 / int(h) || len(rgba) != int(w)*int(h)*4 {return}
	helper: ^OLE_IDataObject
	if win32.FAILED(win32.CoCreateInstance(&CLSID_DragDropHelper, nil, 1, &IID_IDragSourceHelper, cast(^rawptr)&helper)) {
		return
	}
	defer com_release_raw(helper)

	info := win32.BITMAPINFO{bmiHeader = {
		biSize = size_of(win32.BITMAPINFOHEADER),
		biWidth = w, biHeight = -h, biPlanes = 1, biBitCount = 32, biCompression = win32.BI_RGB,
	}}
	bits: rawptr
	bitmap := win32.CreateDIBSection(nil, &info, win32.DIB_RGB_COLORS, &bits, nil, 0)
	if bitmap == nil {return}
	owned_by_shell := false
	defer if !owned_by_shell {win32.DeleteObject(win32.HGDIOBJ(bitmap))}
	if bits == nil {return}
	pixels := cast([^][4]u8)bits
	source := cast([^][4]u8)raw_data(rgba)
	for i in 0 ..< len(rgba)/4 {
		r, g, b, a := u32(source[i][0]), u32(source[i][1]), u32(source[i][2]), u32(source[i][3])
		pixels[i] = {u8((b*a+127)/255), u8((g*a+127)/255), u8((r*a+127)/255), u8(a)}
	}
	density := scale if scale > 0 && scale <= 16 else 1
	image := OLE_Drag_Image{
		size = {w, h},
		offset = {
			i32(math.round(clamp(f32(hotspot.x) * density, 0, f32(w-1)))),
			i32(math.round(clamp(f32(hotspot.y) * density, 0, f32(h-1)))),
		},
		bitmap = bitmap,
		color_key = 0xffffffff,
	}
	init_bitmap := cast(proc "system" (^OLE_IDataObject, ^OLE_Drag_Image, ^OLE_IDataObject) -> win32.HRESULT)helper.vtbl[3]
	owned_by_shell = win32.SUCCEEDED(init_bitmap(helper, &image, obj))
}

@(private)
ole_set_drag_data :: proc(obj: ^OLE_IDataObject, cf: win32.WORD, bytes: []u8) -> bool {
	if len(bytes) == 0 {return false}
	handle := win32.GlobalAlloc(win32.GMEM_MOVEABLE, win32.SIZE_T(len(bytes)))
	if handle == nil {return false}
	transferred := false
	defer if !transferred {win32.GlobalFree(handle)}
	dst := cast([^]u8)win32.GlobalLock(win32.HGLOBAL(handle))
	if dst == nil {return false}
	copy(dst[:len(bytes)], bytes)
	win32.GlobalUnlock(win32.HGLOBAL(handle))
	fmt := OLE_FORMATETC{cfFormat = cf, dwAspect = DVASPECT_CONTENT, lindex = -1, tymed = TYMED_HGLOBAL}
	medium := OLE_STGMEDIUM{tymed = TYMED_HGLOBAL, hGlobal = win32.HANDLE(handle)}
	set_data := cast(proc "system" (^OLE_IDataObject, ^OLE_FORMATETC, ^OLE_STGMEDIUM, win32.BOOL) -> win32.HRESULT)obj.vtbl[7]
	transferred = win32.SUCCEEDED(set_data(obj, &fmt, &medium, true))
	return transferred
}

win32_do_drag_drop :: proc(
	backend_data: rawptr, window: Window_Handle, offers: []External_Drag_Offer, actions: External_Drag_Actions,
	icon_rgba: []u8, icon_size: [2]i32, icon_scale: f32, hotspot: [2]i32,
) -> (result: External_Drag_Result) {
	result.status = .Cancelled
	b := cast(^Win32_Backend)backend_data
	w := win32_find_window(b, window)
	if w == nil || !b.ole_inited || b.outbound_drag != nil {
		return
	}

	button: win32.INT = win32.VK_RBUTTON if win32.GetSystemMetrics(win32.SM_SWAPBUTTON) != 0 else win32.VK_LBUTTON
	if win32.GetAsyncKeyState(button) >= 0 {return}

	ok_effects: win32.DWORD
	if .Copy in actions || actions == {} {ok_effects |= DROPEFFECT_COPY}
	if .Move in actions {ok_effects |= DROPEFFECT_MOVE}
	if ok_effects == 0 {return}

	obj: ^OLE_IDataObject
	if win32.FAILED(SHCreateDataObject(nil, 0, nil, nil, &IID_IDataObject_OLE, cast(^rawptr)&obj)) || obj == nil {return}
	defer com_release_raw(obj)
	wrote_any := false
	wrote_text := false
	for offer in offers {
		cf, is_text := win32_clipboard_format_for_mime(offer.mime_type)
		if cf == 0 || is_text && wrote_text {continue}
		bytes := offer.payload
		if is_text {
			units := win32_unicode_transfer_text(string(bytes))
			if len(units) == 0 {continue}
			bytes = (cast([^]u8)raw_data(units))[:(len(units)+1)*size_of(u16)]
		}
		if ole_set_drag_data(obj, win32.WORD(cf), bytes) {
			wrote_any = true
			wrote_text = wrote_text || is_text
		}
	}
	if !wrote_any {return}

	win32_set_drag_image(obj, icon_rgba, icon_size.x, icon_size.y, icon_scale, hotspot)
	// The mouse may have been released while preparing the data or the image.
	if win32.GetAsyncKeyState(button) >= 0 {return}
	b.outbound_drag = w.hwnd
	defer b.outbound_drag = nil
	if win32.GetCapture() == w.hwnd {win32.ReleaseCapture()}
	src := OLE_Drop_Source{vtbl = &ole_drop_source_vtbl, ref_count = 1}
	effect: win32.DWORD
	if DoDragDrop(obj, &src, ok_effects, &effect) == DRAGDROP_S_DROP {
		switch effect & ok_effects {
		case DROPEFFECT_COPY: return {status = .Finished, action = .Copy}
		case DROPEFFECT_MOVE: return {status = .Finished, action = .Move}
		}
	}
	return
}