#+build windows
package platform

import "core:mem"
import win32 "core:sys/windows"

// GDI DIB Surface_Presenter for native Win32 windows.
// Matches Qt's QWindowsBackingStore (qwindowsbackingstore.cpp):
// - Single 32-bit top-down premultiplied 0xAARRGGBB DIB section per window.
// - BitBlt / UpdateLayeredWindowIndirect are synchronous in GDI, so the DIB
//   remains intact across frames (no stale-rect repair copies needed).
// - Opaque windows blit damage rects directly via BitBlt(SRCCOPY).
// - Transparent/layered windows use UpdateLayeredWindowIndirect(ULW_ALPHA).

Win32_DIB_Presenter :: struct {
	window:                ^Win32_Window,
	mem_dc:                win32.HDC,
	bitmap:                win32.HBITMAP,
	old_bitmap:            win32.HGDIOBJ,
	bits:                  [^]u32,
	width:                 int,
	height:                int,
	has_presented:         bool,
	// Diagnostics for Phase 2 live-resize verification.
	present_count:         u64,
	last_presented_w:      int,
	last_presented_h:      int,
	stale_size_presents:   u64,
}

@(private)
win32_dib_free :: proc(p: ^Win32_DIB_Presenter) {
	if p == nil {return}
	if p.mem_dc != nil {
		if p.old_bitmap != nil {
			win32.SelectObject(p.mem_dc, p.old_bitmap)
			p.old_bitmap = nil
		}
		win32.DeleteDC(p.mem_dc)
		p.mem_dc = nil
	}
	if p.bitmap != nil {
		win32.DeleteObject(win32.HGDIOBJ(p.bitmap))
		p.bitmap = nil
	}
	p.bits = nil
	p.width = 0
	p.height = 0
}

@(private)
win32_dib_ensure :: proc(p: ^Win32_DIB_Presenter, width, height: int) -> (recreated: bool, ok: bool) {
	if p == nil || width <= 0 || height <= 0 {return false, false}
	if p.bitmap != nil && p.width == width && p.height == height {
		return false, true
	}
	win32_dib_free(p)

	screen_dc := win32.GetDC(nil)
	if screen_dc == nil {return false, false}
	defer win32.ReleaseDC(nil, screen_dc)

	mem_dc := win32.CreateCompatibleDC(screen_dc)
	if mem_dc == nil {return false, false}

	bmi: win32.BITMAPINFO
	bmi.bmiHeader.biSize = size_of(win32.BITMAPINFOHEADER)
	bmi.bmiHeader.biWidth = win32.LONG(width)
	bmi.bmiHeader.biHeight = -win32.LONG(height) // top-down
	bmi.bmiHeader.biPlanes = 1
	bmi.bmiHeader.biBitCount = 32
	bmi.bmiHeader.biCompression = win32.BI_RGB

	raw_bits: win32.PVOID
	bmp := win32.CreateDIBSection(mem_dc, &bmi, win32.DIB_RGB_COLORS, &raw_bits, nil, 0)
	if bmp == nil || raw_bits == nil {
		win32.DeleteDC(mem_dc)
		return false, false
	}

	old := win32.SelectObject(mem_dc, win32.HGDIOBJ(bmp))
	p.mem_dc = mem_dc
	p.bitmap = bmp
	p.old_bitmap = old
	p.bits = cast([^]u32)raw_bits
	p.width = width
	p.height = height
	mem.zero(raw_bits, width * height * size_of(u32))
	return true, true
}

@(private)
win32_dib_blit_to_dc :: proc(p: ^Win32_DIB_Presenter, dst_dc: win32.HDC, damage: []Damage_Rect) -> bool {
	if p == nil || p.mem_dc == nil || dst_dc == nil || p.width <= 0 || p.height <= 0 {return false}
	if len(damage) == 0 {
		return bool(win32.BitBlt(dst_dc, 0, 0, win32.c_int(p.width), win32.c_int(p.height), p.mem_dc, 0, 0, win32.SRCCOPY))
	}
	ok := true
	for r in damage {
		x0 := clamp(r.left, 0, p.width)
		y0 := clamp(r.top, 0, p.height)
		x1 := clamp(r.right, 0, p.width)
		y1 := clamp(r.bottom, 0, p.height)
		rw := x1 - x0
		rh := y1 - y0
		if rw <= 0 || rh <= 0 {continue}
		if !win32.BitBlt(dst_dc, win32.c_int(x0), win32.c_int(y0), win32.c_int(rw), win32.c_int(rh),
			p.mem_dc, win32.c_int(x0), win32.c_int(y0), win32.SRCCOPY) {
			ok = false
		}
	}
	return ok
}

@(private)
win32_dib_present_layered :: proc(p: ^Win32_DIB_Presenter, damage: []Damage_Rect) -> bool {
	if p == nil || p.window == nil || p.mem_dc == nil {return false}
	hwnd := p.window.hwnd
	wr: win32.RECT
	if !win32.GetWindowRect(hwnd, &wr) {return false}
	pt_dst := win32.POINT{wr.left, wr.top}
	pt_src := win32.POINT{0, 0}
	sz := win32.SIZE{win32.LONG(p.width), win32.LONG(p.height)}
	blend := win32.BLENDFUNCTION{
		BlendOp             = win32.AC_SRC_OVER,
		BlendFlags          = 0,
		SourceConstantAlpha = 255,
		AlphaFormat         = win32.AC_SRC_ALPHA,
	}

	dirty := win32.RECT{0, 0, win32.LONG(p.width), win32.LONG(p.height)}
	if len(damage) > 0 {
		d_left := p.width
		d_top := p.height
		d_right := 0
		d_bottom := 0
		for r in damage {
			if r.left < d_left {d_left = r.left}
			if r.top < d_top {d_top = r.top}
			if r.right > d_right {d_right = r.right}
			if r.bottom > d_bottom {d_bottom = r.bottom}
		}
		dirty = {
			left   = win32.LONG(clamp(d_left, 0, p.width)),
			top    = win32.LONG(clamp(d_top, 0, p.height)),
			right  = win32.LONG(clamp(d_right, 0, p.width)),
			bottom = win32.LONG(clamp(d_bottom, 0, p.height)),
		}
	}

	info := UPDATELAYEREDWINDOWINFO{
		cbSize   = size_of(UPDATELAYEREDWINDOWINFO),
		hdcDst   = nil,
		pptDst   = &pt_dst,
		psize    = &sz,
		hdcSrc   = p.mem_dc,
		pptSrc   = &pt_src,
		crKey    = 0,
		pblend   = &blend,
		dwFlags  = ULW_ALPHA,
		prcDirty = &dirty,
	}
	if UpdateLayeredWindowIndirect(hwnd, &info) {return true}
	return bool(UpdateLayeredWindow(hwnd, nil, &pt_dst, &sz, p.mem_dc, &pt_src, 0, &blend, ULW_ALPHA))
}

@(private)
win32_create_presenter :: proc(data: rawptr, handle: Window_Handle) -> (Surface_Presenter, bool) {
	b := cast(^Win32_Backend)data
	if b == nil {return {}, false}
	w := win32_find_window(b, handle)
	if w == nil {return {}, false}

	p := new(Win32_DIB_Presenter, b.allocator)
	p.window = w
	w.presenter = p
	return Surface_Presenter{
		data           = p,
		ready          = win32_presenter_ready,
		acquire_target = win32_presenter_acquire,
		present_target = win32_presenter_present,
		commit_noop    = win32_presenter_commit_noop,
		destroy        = win32_presenter_destroy,
	}, true
}

@(private)
win32_presenter_ready :: proc(data: rawptr) -> bool {
	p := cast(^Win32_DIB_Presenter)data
	return p != nil && p.window != nil && p.window.hwnd != nil
}

@(private)
win32_presenter_acquire :: proc(
	data: rawptr,
	width, height: int,
) -> (buf: Pixel_Buffer, front: Pixel_Buffer, slot_dirty: []Damage_Rect, full_paint: bool, ok: bool) {
	p := cast(^Win32_DIB_Presenter)data
	if p == nil || p.window == nil || width <= 0 || height <= 0 {return}
	recreated, ensured := win32_dib_ensure(p, width, height)
	if !ensured {return}
	buf = Pixel_Buffer{
		pixels = p.bits[:width * height],
		width  = width,
		height = height,
		stride = width,
	}
	full_paint = recreated || !p.has_presented
	return buf, {}, nil, full_paint, true
}

@(private)
win32_presenter_present :: proc(
	data: rawptr,
	buf: Pixel_Buffer,
	damage: []Damage_Rect,
	reveal_window: bool,
) -> Presenter_Result {
	p := cast(^Win32_DIB_Presenter)data
	if p == nil || p.window == nil || p.window.hwnd == nil || p.mem_dc == nil {return .Failed}
	w := p.window
	hwnd := w.hwnd

	// Track resize-sync diagnostics against current client pixel size.
	cur_w := int(w.geom.pixel_w)
	cur_h := int(w.geom.pixel_h)
	if cur_w > 0 && cur_h > 0 && (buf.width != cur_w || buf.height != cur_h) {
		p.stale_size_presents += 1
	}

	if w.transparent {
		_ = win32_dib_present_layered(p, damage)
		if reveal_window && !w.visible {
			w.visible = true
			cmd: win32.c_int = (w.role == .Tooltip || w.role == .Popup) ? win32.SW_SHOWNOACTIVATE : win32.SW_SHOW
			win32.ShowWindow(hwnd, cmd)
		}
	} else {
		if reveal_window && !w.visible {
			w.visible = true
			cmd: win32.c_int = (w.role == .Tooltip || w.role == .Popup) ? win32.SW_SHOWNOACTIVATE : win32.SW_SHOW
			win32.ShowWindow(hwnd, cmd)
		}
		if w.paint_dc != nil {
			// Inside WM_PAINT's BeginPaint/EndPaint pair: blit directly to paint_dc.
			_ = win32_dib_blit_to_dc(p, w.paint_dc, nil)
		} else {
			dc := win32.GetDC(hwnd)
			if dc != nil {
				_ = win32_dib_blit_to_dc(p, dc, damage)
				win32.ReleaseDC(hwnd, dc)
			}
			// Clear any pending invalidation region we just painted.
			win32.ValidateRect(hwnd, nil)
		}
	}

	p.has_presented = true
	p.present_count += 1
	p.last_presented_w = buf.width
	p.last_presented_h = buf.height
	return .Presented
}

@(private)
win32_presenter_commit_noop :: proc(data: rawptr) {
	p := cast(^Win32_DIB_Presenter)data
	if p == nil || p.window == nil || p.window.hwnd == nil || p.mem_dc == nil || !p.has_presented {return}
	w := p.window
	if w.transparent {
		_ = win32_dib_present_layered(p, nil)
		return
	}
	if w.paint_dc != nil {
		_ = win32_dib_blit_to_dc(p, w.paint_dc, nil)
	} else {
		dc := win32.GetDC(w.hwnd)
		if dc != nil {
			_ = win32_dib_blit_to_dc(p, dc, nil)
			win32.ReleaseDC(w.hwnd, dc)
		}
		win32.ValidateRect(w.hwnd, nil)
	}
}

@(private)
win32_presenter_destroy :: proc(data: rawptr) {
	p := cast(^Win32_DIB_Presenter)data
	if p == nil {return}
	alloc := context.allocator
	if p.window != nil {
		if p.window.backend != nil {alloc = p.window.backend.allocator}
		if p.window.presenter == p {p.window.presenter = nil}
	}
	win32_dib_free(p)
	free(p, alloc)
}
