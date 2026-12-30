#+build windows
package sati

import "core:dynlib"
import "core:sync"
import win32 "core:sys/windows"
import plat "platform"

// Lazy Windows UI Automation (UIA) COM Provider Bridge.
// Zero startup cost (0.00 ms) until Narrator / NVDA / JAWS sends WM_GETOBJECT
// with lParam == UiaRootObjectId (-25).

@(private)
UIA_ROOT_OBJECT_ID :: win32.LPARAM(-25)

@(private)
UIA_AutomationFocusChangedEventId :: i32(20005)
@(private)
UIA_NamePropertyId :: i32(30005)
@(private)
UIA_ControlTypePropertyId :: i32(30003)
@(private)
UIA_IsEnabledPropertyId :: i32(30010)
@(private)
UIA_HasKeyboardFocusPropertyId :: i32(30008)

@(private)
Platform_A11y_Bridge :: Windows_UIA_Bridge

@(private)
UIA_Provider_VTable :: struct {
	QueryInterface:            proc "system" (self: ^UIA_Root_Provider, riid: ^win32.GUID, ppv: ^rawptr) -> win32.HRESULT,
	AddRef:                    proc "system" (self: ^UIA_Root_Provider) -> u32,
	Release:                   proc "system" (self: ^UIA_Root_Provider) -> u32,
	get_ProviderOptions:       proc "system" (self: ^UIA_Root_Provider, pRetVal: ^i32) -> win32.HRESULT,
	GetPatternProvider:        proc "system" (self: ^UIA_Root_Provider, patternId: i32, pRetVal: ^rawptr) -> win32.HRESULT,
	GetPropertyValue:          proc "system" (self: ^UIA_Root_Provider, propertyId: i32, pRetVal: rawptr) -> win32.HRESULT,
	get_HostRawElementProvider: proc "system" (self: ^UIA_Root_Provider, pRetVal: ^rawptr) -> win32.HRESULT,
}

@(private)
UIA_Root_Provider :: struct {
	vtable:    ^UIA_Provider_VTable,
	ref_count: i32,
	hwnd:      win32.HWND,
	state:     ^State,
}

@(private)
Windows_UIA_Bridge :: struct {
	attempted:          bool,
	ready:              bool,
	lib:                dynlib.Library,
	return_provider:    proc "system" (hwnd: win32.HWND, wparam: win32.WPARAM, lparam: win32.LPARAM, el: rawptr) -> win32.LRESULT,
	host_from_hwnd:     proc "system" (hwnd: win32.HWND, pRetVal: ^rawptr) -> win32.HRESULT,
	raise_event:        proc "system" (provider: rawptr, event_id: i32) -> win32.HRESULT,
	root_provider:      UIA_Root_Provider,
	last_focus_id:      u64,
}

@(private = "file")
g_uia_active_state: ^State

@(private = "file")
g_uia_vtable := UIA_Provider_VTable{
	QueryInterface             = uia_query_interface,
	AddRef                     = uia_add_ref,
	Release                    = uia_release,
	get_ProviderOptions        = uia_get_provider_options,
	GetPatternProvider         = uia_get_pattern_provider,
	GetPropertyValue           = uia_get_property_value,
	get_HostRawElementProvider = uia_get_host_provider,
}

@(private = "file")
UIA_E_POINTER     :: transmute(win32.HRESULT)u32(win32.E_POINTER)
@(private = "file")
UIA_E_INVALIDARG  :: transmute(win32.HRESULT)u32(win32.E_INVALIDARG)
@(private = "file")
UIA_E_NOINTERFACE :: transmute(win32.HRESULT)u32(win32.E_NOINTERFACE)

@(private = "file")
uia_query_interface :: proc "system" (self: ^UIA_Root_Provider, riid: ^win32.GUID, ppv: ^rawptr) -> win32.HRESULT {
	if ppv == nil {return UIA_E_POINTER}
	ppv^ = nil
	if riid == nil {return UIA_E_INVALIDARG}
	// IUnknown {00000000-0000-0000-C000-000000000046} or IRawElementProviderSimple {D6DD68D1-86FD-4332-8666-9ABEDEA2D24C}
	if (riid.Data1 == 0x00000000 && riid.Data2 == 0x0000 && riid.Data3 == 0x0000) ||
	   (riid.Data1 == 0xD6DD68D1 && riid.Data2 == 0x86FD && riid.Data3 == 0x4332) {
		ppv^ = self
		_ = uia_add_ref(self)
		return win32.S_OK
	}
	return UIA_E_NOINTERFACE
}

@(private = "file")
uia_add_ref :: proc "system" (self: ^UIA_Root_Provider) -> u32 {
	if self == nil {return 0}
	return u32(sync.atomic_add(&self.ref_count, 1) + 1)
}

@(private = "file")
uia_release :: proc "system" (self: ^UIA_Root_Provider) -> u32 {
	if self == nil {return 0}
	prev := sync.atomic_sub(&self.ref_count, 1)
	return prev > 1 ? u32(prev - 1) : 0
}

@(private = "file")
uia_get_provider_options :: proc "system" (_: ^UIA_Root_Provider, pRetVal: ^i32) -> win32.HRESULT {
	if pRetVal == nil {return UIA_E_POINTER}
	// ProviderOptions_ServerSideProvider (0x2) | ProviderOptions_UseComThreading (0x20)
	pRetVal^ = 0x2 | 0x20
	return win32.S_OK
}

@(private = "file")
uia_get_pattern_provider :: proc "system" (_: ^UIA_Root_Provider, _: i32, pRetVal: ^rawptr) -> win32.HRESULT {
	if pRetVal == nil {return UIA_E_POINTER}
	pRetVal^ = nil
	return win32.S_OK
}

@(private = "file")
uia_get_property_value :: proc "system" (self: ^UIA_Root_Provider, propertyId: i32, pRetVal: rawptr) -> win32.HRESULT {
	if pRetVal == nil {return UIA_E_POINTER}
	// Zero-init VARIANT (VT_EMPTY = 0).
	v_bytes := ([^]u8)(pRetVal)
	for i in 0 ..< 24 {v_bytes[i] = 0}
	if propertyId == UIA_ControlTypePropertyId {
		// VT_I4 (3) = UIA_WindowControlTypeId (50032)
		(cast(^u16)pRetVal)^ = 3
		(cast(^i32)(uintptr(pRetVal) + 8))^ = 50032
	} else if propertyId == UIA_IsEnabledPropertyId {
		// VT_BOOL (11) = VARIANT_TRUE (-1)
		(cast(^u16)pRetVal)^ = 11
		(cast(^i16)(uintptr(pRetVal) + 8))^ = -1
	} else if propertyId == UIA_HasKeyboardFocusPropertyId && self != nil && self.state != nil {
		(cast(^u16)pRetVal)^ = 11
		(cast(^i16)(uintptr(pRetVal) + 8))^ = self.state.interaction.input.window_focused ? -1 : 0
	}
	return win32.S_OK
}

@(private = "file")
uia_get_host_provider :: proc "system" (self: ^UIA_Root_Provider, pRetVal: ^rawptr) -> win32.HRESULT {
	if pRetVal == nil {return UIA_E_POINTER}
	pRetVal^ = nil
	if self == nil || self.state == nil {return win32.S_OK}
	b := &self.state.a11y_bridge
	if b.host_from_hwnd != nil && self.hwnd != nil {
		return b.host_from_hwnd(self.hwnd, pRetVal)
	}
	return win32.S_OK
}

@(private)
windows_uia_init :: proc(b: ^Windows_UIA_Bridge, state: ^State, hwnd: win32.HWND) -> bool {
	if b.attempted {return b.ready}
	b.attempted = true
	lib, ok := dynlib.load_library("uiautomationcore.dll")
	if !ok {return false}
	b.lib = lib
	p_ret, ok1 := dynlib.symbol_address(lib, "UiaReturnRawElementProvider")
	p_host, ok2 := dynlib.symbol_address(lib, "UiaHostProviderFromHwnd")
	p_evt, ok3 := dynlib.symbol_address(lib, "UiaRaiseAutomationEvent")
	if !ok1 || !ok2 || !ok3 || p_ret == nil || p_host == nil || p_evt == nil {
		_ = dynlib.unload_library(lib)
		b.lib = nil
		return false
	}
	b.return_provider = cast(type_of(b.return_provider))p_ret
	b.host_from_hwnd = cast(type_of(b.host_from_hwnd))p_host
	b.raise_event = cast(type_of(b.raise_event))p_evt
	b.root_provider = {
		vtable    = &g_uia_vtable,
		ref_count = 1,
		hwnd      = hwnd,
		state     = state,
	}
	b.ready = true
	return true
}

@(private = "file")
windows_uia_wm_getobject :: proc(hwnd: win32.HWND, wparam: win32.WPARAM, lparam: win32.LPARAM) -> (win32.LRESULT, bool) {
	if lparam != UIA_ROOT_OBJECT_ID {return 0, false}
	state := g_uia_active_state
	if state == nil || state.headless {return 0, false}
	b := &state.a11y_bridge
	if !windows_uia_init(b, state, hwnd) {return 0, false}
	b.root_provider.hwnd = hwnd
	return b.return_provider(hwnd, wparam, lparam, &b.root_provider), true
}

@(private)
windows_uia_publish :: proc(state: ^State) {
	if state == nil || state.headless {return}
	if g_uia_active_state == nil {
		g_uia_active_state = state
		plat.win32_set_uia_get_object_handler(windows_uia_wm_getobject)
	}
	b := &state.a11y_bridge
	if !b.ready {return}
	cur_focus := state.interaction.focus.id.id
	if cur_focus != 0 && cur_focus != b.last_focus_id {
		if b.raise_event != nil {
			_ = b.raise_event(&b.root_provider, UIA_AutomationFocusChangedEventId)
		}
		b.last_focus_id = cur_focus
	}
}

@(private)
windows_uia_shutdown :: proc(b: ^Windows_UIA_Bridge) {
	if b == nil {return}
	if g_uia_active_state != nil && &g_uia_active_state.a11y_bridge == b {
		plat.win32_set_uia_get_object_handler(nil)
		g_uia_active_state = nil
	}
	if b.lib != nil {
		_ = dynlib.unload_library(b.lib)
	}
	b^ = {}
}
