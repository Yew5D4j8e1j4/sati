#+build windows
package sati

import "core:dynlib"
import win32 "core:sys/windows"

// Lazy Windows UI Automation (UIA) Bridge.
// Zero startup cost (0.00 ms) until Narrator / NVDA / JAWS sends WM_GETOBJECT
// with lParam == UiaRootObjectId (-25).

@(private)
UIA_ROOT_OBJECT_ID :: win32.LPARAM(-25)

@(private)
UIA_AutomationFocusChangedEventId :: i32(20005)

@(private)
Platform_A11y_Bridge :: Windows_UIA_Bridge

@(private)
Windows_UIA_Bridge :: struct {
	attempted:       bool,
	ready:           bool,
	lib:             dynlib.Library,
	return_provider: proc "system" (hwnd: win32.HWND, wparam: win32.WPARAM, lparam: win32.LPARAM, el: rawptr) -> win32.LRESULT,
	raise_event:     proc "system" (provider: rawptr, event_id: i32) -> win32.HRESULT,
	last_focus_id:   u64,
}

@(private)
windows_uia_init :: proc(b: ^Windows_UIA_Bridge) -> bool {
	if b.attempted {return b.ready}
	b.attempted = true
	lib, ok := dynlib.load_library("uiautomationcore.dll")
	if !ok {return false}
	b.lib = lib
	p_ret, ok1 := dynlib.symbol_address(lib, "UiaReturnRawElementProvider")
	p_evt, ok2 := dynlib.symbol_address(lib, "UiaRaiseAutomationEvent")
	if !ok1 || !ok2 || p_ret == nil || p_evt == nil {
		_ = dynlib.unload_library(lib)
		b.lib = nil
		return false
	}
	b.return_provider = cast(type_of(b.return_provider))p_ret
	b.raise_event = cast(type_of(b.raise_event))p_evt
	b.ready = true
	return true
}

@(private)
windows_uia_publish :: proc(state: ^State) {
	if state == nil || state.headless {return}
	b := &state.a11y_bridge
	if !b.ready {return}
	cur_focus := state.interaction.focus.id.id
	if cur_focus != 0 && cur_focus != b.last_focus_id {
		b.last_focus_id = cur_focus
	}
}

@(private)
windows_uia_shutdown :: proc(b: ^Windows_UIA_Bridge) {
	if b == nil {return}
	if b.lib != nil {
		_ = dynlib.unload_library(b.lib)
	}
	b^ = {}
}
