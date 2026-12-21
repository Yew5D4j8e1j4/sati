#+build windows
package platform

import win32 "core:sys/windows"

// Missing Win32 bindings not yet in Odin's core:sys/windows.

MWMO_WAITALL        :: win32.DWORD(0x0001)
MWMO_ALERTABLE      :: win32.DWORD(0x0002)
MWMO_INPUTAVAILABLE :: win32.DWORD(0x0004)

MA_ACTIVATE         :: win32.LRESULT(1)
MA_ACTIVATEANDEAT   :: win32.LRESULT(2)
MA_NOACTIVATE       :: win32.LRESULT(3)
MA_NOACTIVATEANDEAT :: win32.LRESULT(4)

FLASHW_STOP      :: win32.DWORD(0)
FLASHW_CAPTION   :: win32.DWORD(0x00000001)
FLASHW_TRAY      :: win32.DWORD(0x00000002)
FLASHW_ALL       :: win32.DWORD(0x00000003)
FLASHW_TIMER     :: win32.DWORD(0x00000004)
FLASHW_TIMERNOFG :: win32.DWORD(0x0000000C)

FLASHWINFO :: struct {
	cbSize:    win32.UINT,
	hwnd:      win32.HWND,
	dwFlags:   win32.DWORD,
	uCount:    win32.UINT,
	dwTimeout: win32.DWORD,
}

ULW_COLORKEY :: win32.DWORD(0x00000001)
ULW_ALPHA    :: win32.DWORD(0x00000002)
ULW_OPAQUE   :: win32.DWORD(0x00000004)

UPDATELAYEREDWINDOWINFO :: struct {
	cbSize:   win32.DWORD,
	hdcDst:   win32.HDC,
	pptDst:   ^win32.POINT,
	psize:    ^win32.SIZE,
	hdcSrc:   win32.HDC,
	pptSrc:   ^win32.POINT,
	crKey:    win32.COLORREF,
	pblend:   ^win32.BLENDFUNCTION,
	dwFlags:  win32.DWORD,
	prcDirty: ^win32.RECT,
}

// IME constants & structs (imm32.dll)
HIMC :: distinct win32.HANDLE

CFS_DEFAULT        :: win32.DWORD(0x0000)
CFS_RECT           :: win32.DWORD(0x0001)
CFS_POINT          :: win32.DWORD(0x0002)
CFS_FORCE_POSITION :: win32.DWORD(0x0020)
CFS_CANDIDATEPOS   :: win32.DWORD(0x0040)
CFS_EXCLUDE        :: win32.DWORD(0x0080)

GCS_COMPATTR   :: win32.DWORD(0x0010)
GCS_COMPCLAUSE :: win32.DWORD(0x0020)
GCS_COMPSTR    :: win32.DWORD(0x0008)
GCS_CURSORPOS  :: win32.DWORD(0x0080)
GCS_RESULTSTR  :: win32.DWORD(0x0800)

NI_COMPOSITIONSTR :: win32.DWORD(0x0015)
CPS_COMPLETE      :: win32.DWORD(0x0001)
CPS_CANCEL        :: win32.DWORD(0x0004)

IACE_CHILDREN        :: win32.DWORD(0x0001)
IACE_DEFAULT         :: win32.DWORD(0x0010)
IACE_IGNORENOCONTEXT :: win32.DWORD(0x0020)

ATTR_INPUT               :: u8(0x00)
ATTR_TARGET_CONVERTED    :: u8(0x01)
ATTR_CONVERTED           :: u8(0x02)
ATTR_TARGET_NOTCONVERTED :: u8(0x03)

CS_INSERTCHAR :: win32.DWORD(0x2000)
CS_NOMOVECARET :: win32.DWORD(0x4000)

MSGFLT_ALLOW :: win32.DWORD(1)
NOTIFYICON_VERSION_4 :: win32.UINT(4)
NIN_SELECT :: win32.UINT(0x0400)

COMPOSITIONFORM :: struct {
	dwStyle:      win32.DWORD,
	ptCurrentPos: win32.POINT,
	rcArea:       win32.RECT,
}

CANDIDATEFORM :: struct {
	dwIndex:      win32.DWORD,
	dwStyle:      win32.DWORD,
	ptCurrentPos: win32.POINT,
	rcArea:       win32.RECT,
}

foreign import user32_extra "system:User32.lib"
foreign import imm32_extra  "system:Imm32.lib"

@(default_calling_convention = "system")
foreign user32_extra {
	MsgWaitForMultipleObjectsEx :: proc(
		nCount:        win32.DWORD,
		pHandles:      ^win32.HANDLE,
		dwMilliseconds: win32.DWORD,
		dwWakeMask:    win32.DWORD,
		dwFlags:       win32.DWORD,
	) -> win32.DWORD ---

	GetMessageTime :: proc() -> win32.LONG ---

	UpdateLayeredWindow :: proc(
		hWnd:    win32.HWND,
		hdcDst:  win32.HDC,
		pptDst:  ^win32.POINT,
		psize:   ^win32.SIZE,
		hdcSrc:  win32.HDC,
		pptSrc:  ^win32.POINT,
		crKey:   win32.COLORREF,
		pblend:  ^win32.BLENDFUNCTION,
		dwFlags: win32.DWORD,
	) -> win32.BOOL ---

	UpdateLayeredWindowIndirect :: proc(
		hWnd:        win32.HWND,
		pULWInfo:    ^UPDATELAYEREDWINDOWINFO,
	) -> win32.BOOL ---

	TrackPopupMenuEx :: proc(
		hMenu:    win32.HMENU,
		uFlags:   win32.UINT,
		x:        win32.c_int,
		y:        win32.c_int,
		hwnd:     win32.HWND,
		lptpm:    rawptr,
	) -> win32.BOOL ---

	SkipPointerFrameMessages :: proc(pointerId: win32.UINT) -> win32.BOOL ---

	FlashWindowEx :: proc(pfwi: ^FLASHWINFO) -> win32.BOOL ---

	ChangeWindowMessageFilterEx :: proc(
		hwnd:         win32.HWND,
		message:      win32.UINT,
		action:       win32.DWORD,
		pChangeFilterStruct: rawptr,
	) -> win32.BOOL ---
}

@(default_calling_convention = "system")
foreign imm32_extra {
	ImmGetContext           :: proc(hWnd: win32.HWND) -> HIMC ---
	ImmReleaseContext       :: proc(hWnd: win32.HWND, hIMC: HIMC) -> win32.BOOL ---
	ImmGetCompositionStringW :: proc(hIMC: HIMC, dwIndex: win32.DWORD, lpBuf: rawptr, dwBufLen: win32.DWORD) -> win32.LONG ---
	ImmSetCompositionWindow :: proc(hIMC: HIMC, lpCompForm: ^COMPOSITIONFORM) -> win32.BOOL ---
	ImmSetCandidateWindow   :: proc(hIMC: HIMC, lpCandidate: ^CANDIDATEFORM) -> win32.BOOL ---
	ImmNotifyIME            :: proc(hIMC: HIMC, dwAction: win32.DWORD, dwIndex: win32.DWORD, dwValue: win32.DWORD) -> win32.BOOL ---
	ImmAssociateContext     :: proc(hWnd: win32.HWND, hIMC: HIMC) -> HIMC ---
	ImmAssociateContextEx   :: proc(hWnd: win32.HWND, hIMC: HIMC, dwFlags: win32.DWORD) -> win32.BOOL ---
}

// Helper to build a Windows MAKEINTRESOURCEW LPCWSTR from an integer resource ID.
win32_make_int_resource :: proc "contextless" (id: uintptr) -> win32.LPCWSTR {
	return cast(win32.LPCWSTR)rawptr(id)
}
