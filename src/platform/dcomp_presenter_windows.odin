#+build windows
package platform

import "core:dynlib"
import "core:mem"
import win32 "core:sys/windows"
import "vendor:directx/d3d11"
import "vendor:directx/dxgi"

// Zero-swapchain Windows 11 DirectComposition GPU presenter.
// Mirrors Linux Wayland's DMABUF_Presenter 1-to-1:
//   - No IDXGISwapChain / VkSwapchainKHR.
//   - Ring of ID3D11Texture2D (SHARED_NTHANDLE) imported into Vulkan via VK_KHR_external_memory_win32.
//   - Wrapped in IDCompositionTexture (IDCompositionDevice4::CreateCompositionTexture).
//   - Cropped on resize via IDCompositionTexture::SetSourceRect (exact analog of wp_viewport).
//   - Partial damage via IDCompositionDynamicTexture::SetTexture(tex, rects, count) (Win11 24H2+).
//   - Explicit GPU-to-compositor sync via ID3D11Fence (acquire) + IDCompositionTexture::GetAvailableFence (release).

Win32_GPU_Buffer :: distinct u64

Win32_DComp_Slot_Info :: struct {
	handle:    Win32_GPU_Buffer,
	nt_handle: rawptr,
	width:     u32,
	height:    u32,
}

Win32_DComp_Presenter :: struct {
	data:                  rawptr,
	ready:                 proc(data: rawptr) -> bool,
	create_shared_buffer:  proc(data: rawptr, width, height: u32) -> (Win32_DComp_Slot_Info, bool),
	destroy_shared_buffer: proc(data: rawptr, buf: Win32_GPU_Buffer),
	buffer_busy:           proc(data: rawptr, buf: Win32_GPU_Buffer) -> bool,
	wait_any_buffer:       proc(data: rawptr, timeout_ms: u32) -> bool,
	create_acquire_fence:  proc(data: rawptr) -> (fence_nt_handle: rawptr, ok: bool),
	present_buffer:        proc(data: rawptr, buf: Win32_GPU_Buffer, active_w, active_h: u32, damage: []Damage_Rect, acq_fence_val: u64, reveal_window: bool) -> Presenter_Result,
	destroy:               proc(data: rawptr),
}

// -----------------------------------------------------------------------------
// Verified COM vtables & IIDs from Windows SDK 10.0.26100.0 (dcomp.h, d3d11_3.h, d3d11_4.h)
// -----------------------------------------------------------------------------

@(private)
D2D_RECT_U :: struct {
	left, top, right, bottom: u32,
}

@(private)
D2D_RECT_L :: struct {
	left, top, right, bottom: i32,
}

@(private)
D3D11_FENCE_FLAG_SHARED :: u32(0x2)

@(private)
DXGI_ALPHA_MODE_PREMULTIPLIED :: u32(1)
@(private)
DXGI_ALPHA_MODE_IGNORE :: u32(3)
@(private)
DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709 :: u32(0)

@(private)
IID_IDCompositionDesktopDevice := win32.GUID{0x5F4633FE, 0x1E08, 0x4CB8, {0x8C, 0x75, 0xCE, 0x24, 0x33, 0x3F, 0x56, 0x02}}
@(private)
IID_IDCompositionDevice4 := win32.GUID{0x85FC5CCA, 0x2DA6, 0x494C, {0x86, 0xB6, 0x4A, 0x77, 0x5C, 0x04, 0x9B, 0x8A}}
@(private)
IID_IDCompositionDevice5 := win32.GUID{0x2C6BEBFE, 0xA603, 0x472F, {0xAF, 0x34, 0xD2, 0x44, 0x33, 0x56, 0xE6, 0x1B}}
@(private)
IID_ID3D11Fence := win32.GUID{0xAFFDE9D1, 0x1DF7, 0x4BB7, {0x8A, 0x34, 0x0F, 0x46, 0x25, 0x1D, 0xAB, 0x80}}
@(private)
IID_ID3D11Device5 := win32.GUID{0x8FFDE202, 0xA0E7, 0x45DF, {0x9E, 0x01, 0xE8, 0x37, 0x80, 0x1B, 0x5E, 0xA0}}
@(private)
IID_ID3D11DeviceContext4 := win32.GUID{0x917600DA, 0xF58C, 0x4C33, {0x98, 0xD8, 0x3E, 0x15, 0xB3, 0x90, 0xFA, 0x24}}

@(private)
ID3D11Fence :: struct {
	vtbl: ^ID3D11Fence_Vtbl,
}

@(private)
ID3D11Fence_Vtbl :: struct {
	QueryInterface:          proc "system" (this: ^ID3D11Fence, riid: ^win32.GUID, ppv: ^rawptr) -> win32.HRESULT,
	AddRef:                  proc "system" (this: ^ID3D11Fence) -> u32,
	Release:                 proc "system" (this: ^ID3D11Fence) -> u32,
	GetDevice:               proc "system" (this: ^ID3D11Fence, ppDevice: ^rawptr),
	GetPrivateData:          proc "system" (this: ^ID3D11Fence, guid: ^win32.GUID, pSize: ^u32, pData: rawptr) -> win32.HRESULT,
	SetPrivateData:          proc "system" (this: ^ID3D11Fence, guid: ^win32.GUID, size: u32, pData: rawptr) -> win32.HRESULT,
	SetPrivateDataInterface: proc "system" (this: ^ID3D11Fence, guid: ^win32.GUID, pData: rawptr) -> win32.HRESULT,
	CreateSharedHandle:      proc "system" (this: ^ID3D11Fence, pAttr: rawptr, dwAccess: u32, lpName: win32.LPCWSTR, pHandle: ^win32.HANDLE) -> win32.HRESULT,
	GetCompletedValue:       proc "system" (this: ^ID3D11Fence) -> u64,
	SetEventOnCompletion:    proc "system" (this: ^ID3D11Fence, value: u64, hEvent: win32.HANDLE) -> win32.HRESULT,
}

@(private)
ID3D11Device5_Raw :: struct {
	vtbl: [^]rawptr, // slot 2 = Release, slot 67 = OpenSharedFence, slot 68 = CreateFence
}

@(private)
ID3D11DeviceContext4_Raw :: struct {
	vtbl: [^]rawptr, // slot 2 = Release, slot 147 = Signal, slot 148 = Wait
}

@(private)
IDCompositionTarget :: struct {
	vtbl: ^IDCompositionTarget_Vtbl,
}

@(private)
IDCompositionTarget_Vtbl :: struct {
	QueryInterface: proc "system" (this: ^IDCompositionTarget, riid: ^win32.GUID, ppv: ^rawptr) -> win32.HRESULT,
	AddRef:         proc "system" (this: ^IDCompositionTarget) -> u32,
	Release:        proc "system" (this: ^IDCompositionTarget) -> u32,
	SetRoot:        proc "system" (this: ^IDCompositionTarget, visual: rawptr) -> win32.HRESULT,
}

@(private)
IDCompositionVisual_Raw :: struct {
	vtbl: [^]rawptr, // slot 2 = Release, slot 15 = SetContent(this, IUnknown*)
}

@(private)
IDCompositionTexture :: struct {
	vtbl: ^IDCompositionTexture_Vtbl,
}

@(private)
IDCompositionTexture_Vtbl :: struct {
	QueryInterface:    proc "system" (this: ^IDCompositionTexture, riid: ^win32.GUID, ppv: ^rawptr) -> win32.HRESULT,
	AddRef:            proc "system" (this: ^IDCompositionTexture) -> u32,
	Release:           proc "system" (this: ^IDCompositionTexture) -> u32,
	SetSourceRect:     proc "system" (this: ^IDCompositionTexture, sourceRect: ^D2D_RECT_U) -> win32.HRESULT,
	SetColorSpace:     proc "system" (this: ^IDCompositionTexture, colorSpace: u32) -> win32.HRESULT,
	SetAlphaMode:      proc "system" (this: ^IDCompositionTexture, alphaMode: u32) -> win32.HRESULT,
	GetAvailableFence: proc "system" (this: ^IDCompositionTexture, fenceValue: ^u64, iid: ^win32.GUID, availableFence: ^rawptr) -> win32.HRESULT,
}

// Note: In MSVC C++ ABI, overloaded virtual methods in the same interface are emitted in
// reverse declaration order. In dcomp.h:
//   SetTexture(IDCompositionTexture*)
//   SetTexture(IDCompositionTexture*, const D2D_RECT_L*, size_t)
// Therefore slot 3 is the 3-arg dirty-rect overload and slot 4 is the 1-arg full-texture overload.
@(private)
IDCompositionDynamicTexture :: struct {
	vtbl: ^IDCompositionDynamicTexture_Vtbl,
}

@(private)
IDCompositionDynamicTexture_Vtbl :: struct {
	QueryInterface:  proc "system" (this: ^IDCompositionDynamicTexture, riid: ^win32.GUID, ppv: ^rawptr) -> win32.HRESULT,
	AddRef:          proc "system" (this: ^IDCompositionDynamicTexture) -> u32,
	Release:         proc "system" (this: ^IDCompositionDynamicTexture) -> u32,
	SetTextureDirty: proc "system" (this: ^IDCompositionDynamicTexture, pTexture: ^IDCompositionTexture, pRects: [^]D2D_RECT_L, rectCount: uint) -> win32.HRESULT,
	SetTextureFull:  proc "system" (this: ^IDCompositionDynamicTexture, pTexture: ^IDCompositionTexture) -> win32.HRESULT,
}

@(private)
IDCompositionDesktopDevice_Raw :: struct {
	vtbl: [^]rawptr, // slot 0=QI, 2=Release, 3=Commit, 6=CreateVisual, 24=CreateTargetForHwnd
}

@(private)
IDCompositionDevice4_Raw :: struct {
	vtbl: [^]rawptr, // slot 2=Release, 37=CheckCompositionTextureSupport, 38=CreateCompositionTexture
}

@(private)
IDCompositionDevice5_Raw :: struct {
	vtbl: [^]rawptr, // slot 2=Release, 39=CreateDynamicTexture
}

@(private)
DCompositionCreateDevice3_Proc :: #type proc "system" (
	renderingDevice: rawptr,
	iid: ^win32.GUID,
	dcompositionDevice: ^rawptr,
) -> win32.HRESULT

@(private)
dcomp_lib_cached: dynlib.Library
@(private)
dcomp_create_device3_fn: DCompositionCreateDevice3_Proc

@(private)
dcomp_ensure_loaded :: proc() -> bool {
	if dcomp_create_device3_fn != nil {return true}
	if dcomp_lib_cached == nil {
		lib, ok := dynlib.load_library("dcomp.dll")
		if !ok {return false}
		dcomp_lib_cached = lib
	}
	sym, ok := dynlib.symbol_address(dcomp_lib_cached, "DCompositionCreateDevice3")
	if !ok || sym == nil {return false}
	dcomp_create_device3_fn = cast(DCompositionCreateDevice3_Proc)sym
	return true
}

@(private)
com_release_raw :: proc(obj: rawptr) {
	if obj == nil {return}
	vtbl := (cast(^[^]rawptr)obj)^
	fn := cast(proc "system" (rawptr) -> u32)vtbl[2]
	fn(obj)
}

@(private)
Win32_DComp_Buffer_Entry :: struct {
	id:         Win32_GPU_Buffer,
	d3d_tex:    ^d3d11.ITexture2D,
	comp_tex:   ^IDCompositionTexture,
	width:      u32,
	height:     u32,
	wait_event: win32.HANDLE,
}

@(private)
Win32_Shared_DComp :: struct {
	next: ^Win32_Shared_DComp,
	luid: [8]u8,
	refs: int,
	d3d_dev:      ^d3d11.IDevice,
	d3d_ctx:      ^d3d11.IDeviceContext,
	d3d_dev5:     ^ID3D11Device5_Raw,
	d3d_ctx4:     ^ID3D11DeviceContext4_Raw,
	dcomp_desk:   ^IDCompositionDesktopDevice_Raw,
	dcomp_dev4:   ^IDCompositionDevice4_Raw,
	dcomp_dev5:   ^IDCompositionDevice5_Raw,
}

@(private)
dcomp_shared_acquire :: proc(b: ^Win32_Backend, adapter_luid: [8]u8) -> ^Win32_Shared_DComp {
	for shared := b.dcomp_devices; shared != nil; shared = shared.next {
		if shared.luid == adapter_luid {
			shared.refs += 1
			return shared
		}
	}

	// Find DXGI adapter matching Vulkan's physical device LUID so shared textures stay on the exact same GPU.
	dxgi_factory: ^dxgi.IFactory1
	if win32.FAILED(dxgi.CreateDXGIFactory1(dxgi.IFactory1_UUID, cast(^rawptr)&dxgi_factory)) || dxgi_factory == nil {
		return nil
	}
	defer dxgi_factory->Release()

	matched_adapter: ^dxgi.IAdapter1
	{
		luid := adapter_luid
		want_lo := (cast(^u32)&luid[0])^
		want_hi := (cast(^i32)&luid[4])^
		for idx: u32 = 0; ; idx += 1 {
			ad: ^dxgi.IAdapter1
			if dxgi_factory->EnumAdapters1(idx, &ad) != 0 || ad == nil {break}
			desc: dxgi.ADAPTER_DESC1
			if ad->GetDesc1(&desc) == 0 && desc.AdapterLuid.LowPart == want_lo && desc.AdapterLuid.HighPart == want_hi {
				matched_adapter = ad
				break
			}
			ad->Release()
		}
	}
	defer if matched_adapter != nil {matched_adapter->Release()}

	if matched_adapter == nil {return nil}
	feat_levels := [2]d3d11.FEATURE_LEVEL{._11_1, ._11_0}
	shared := new(Win32_Shared_DComp, b.allocator)
	if shared == nil {return nil}
	shared.luid = adapter_luid
	shared.refs = 1
	ok := false
	defer if !ok {dcomp_shared_release(b, shared)}

	hr := d3d11.CreateDevice(
		matched_adapter,
		.UNKNOWN,
		nil,
		{.BGRA_SUPPORT},
		raw_data(feat_levels[:]),
		u32(len(feat_levels)),
		d3d11.SDK_VERSION,
		&shared.d3d_dev,
		nil,
		&shared.d3d_ctx,
	)
	if win32.FAILED(hr) || shared.d3d_dev == nil || shared.d3d_ctx == nil {return nil}

	// Optional ID3D11Device5 + ID3D11DeviceContext4 for GPU-GPU acquire fence sync.
	_ = shared.d3d_dev->QueryInterface(&IID_ID3D11Device5, cast(^rawptr)&shared.d3d_dev5)
	_ = shared.d3d_ctx->QueryInterface(&IID_ID3D11DeviceContext4, cast(^rawptr)&shared.d3d_ctx4)

	// Create IDCompositionDesktopDevice backed by our D3D11 device.
	dxgi_dev: ^dxgi.IDevice
	if win32.FAILED(shared.d3d_dev->QueryInterface(dxgi.IDevice_UUID, cast(^rawptr)&dxgi_dev)) || dxgi_dev == nil {
		return nil
	}
	defer dxgi_dev->Release()

	if win32.FAILED(dcomp_create_device3_fn(dxgi_dev, &IID_IDCompositionDesktopDevice, cast(^rawptr)&shared.dcomp_desk)) || shared.dcomp_desk == nil {
		return nil
	}

	// Query IDCompositionDevice4 (Win11 22H2+ — required for zero-swapchain IDCompositionTexture).
	qi_fn := cast(proc "system" (rawptr, ^win32.GUID, ^rawptr) -> win32.HRESULT)shared.dcomp_desk.vtbl[0]
	if win32.FAILED(qi_fn(shared.dcomp_desk, &IID_IDCompositionDevice4, cast(^rawptr)&shared.dcomp_dev4)) || shared.dcomp_dev4 == nil {
		return nil
	}

	// Verify composition textures are supported on this D3D11 device.
	check_fn := cast(proc "system" (rawptr, rawptr, ^win32.BOOL) -> win32.HRESULT)shared.dcomp_dev4.vtbl[37]
	supported: win32.BOOL = false
	if win32.FAILED(check_fn(shared.dcomp_dev4, shared.d3d_dev, &supported)) || !supported {
		return nil
	}

	// Device5 enables partial damage through each window's dynamic texture.
	_ = qi_fn(shared.dcomp_desk, &IID_IDCompositionDevice5, cast(^rawptr)&shared.dcomp_dev5)
	shared.next = b.dcomp_devices
	b.dcomp_devices = shared
	ok = true
	return shared
}

@(private)
dcomp_shared_release :: proc(b: ^Win32_Backend, shared: ^Win32_Shared_DComp) {
	shared.refs -= 1
	if shared.refs != 0 {return}
	for link := &b.dcomp_devices; link^ != nil; link = &link^.next {
		if link^ == shared {
			link^ = shared.next
			break
		}
	}
	if shared.dcomp_dev5 != nil {com_release_raw(shared.dcomp_dev5)}
	if shared.dcomp_dev4 != nil {com_release_raw(shared.dcomp_dev4)}
	if shared.dcomp_desk != nil {com_release_raw(shared.dcomp_desk)}
	if shared.d3d_ctx4 != nil {com_release_raw(shared.d3d_ctx4)}
	if shared.d3d_dev5 != nil {com_release_raw(shared.d3d_dev5)}
	if shared.d3d_ctx != nil {shared.d3d_ctx->Release()}
	if shared.d3d_dev != nil {shared.d3d_dev->Release()}
	free(shared, b.allocator)
}

@(private)
Win32_DComp_State :: struct {
	allocator:    mem.Allocator,
	win:          ^Win32_Window,
	hwnd:         win32.HWND,
	transparent:  bool,
	shared:       ^Win32_Shared_DComp,
	backend:      ^Win32_Backend,
	acq_fence:    ^ID3D11Fence,
	target:       ^IDCompositionTarget,
	visual:       ^IDCompositionVisual_Raw,
	dyn_tex:      ^IDCompositionDynamicTexture,
	buffers:      [dynamic]Win32_DComp_Buffer_Entry,
	next_id:      u64,
	dirty_scratch: [dynamic]D2D_RECT_L,
}

// Create a zero-swapchain Windows 11 DirectComposition GPU presenter bound to `hwnd`
// on the DXGI adapter matching `adapter_luid` (if `has_luid` is true).
win32_create_dcomp_presenter :: proc(
	backend_data: rawptr,
	handle: Window_Handle,
	adapter_luid: [8]u8,
	has_luid: bool,
	transparent: bool,
	allocator := context.allocator,
) -> (Win32_DComp_Presenter, bool) {
	b := cast(^Win32_Backend)backend_data
	w := win32_find_window(b, handle)
	if w == nil || w.hwnd == nil {return {}, false}
	if !dcomp_ensure_loaded() {return {}, false}

	if !has_luid {return {}, false}
	shared := dcomp_shared_acquire(b, adapter_luid)
	if shared == nil {return {}, false}
	st := new(Win32_DComp_State, allocator)
	if st == nil {
		dcomp_shared_release(b, shared)
		return {}, false
	}
	st^ = {allocator = allocator, win = w, hwnd = w.hwnd, transparent = transparent, shared = shared, backend = b}
	st.buffers.allocator = allocator
	st.dirty_scratch.allocator = allocator
	ok := false
	defer if !ok {dcomp_presenter_destroy(st)}

	// Optional IDCompositionDevice5 (Win11 24H2+ — enables partial damage rects via IDCompositionDynamicTexture).
	if st.shared.dcomp_dev5 != nil {
		create_dyn_fn := cast(proc "system" (rawptr, ^^IDCompositionDynamicTexture) -> win32.HRESULT)st.shared.dcomp_dev5.vtbl[39]
		_ = create_dyn_fn(st.shared.dcomp_dev5, &st.dyn_tex)
	}

	// Bind DComp visual tree to HWND with topmost=TRUE so it composites in front of
	// the HWND's GDI redirection bitmap (allowing seamless live CPU <-> GPU hot-swaps).
	create_target_fn := cast(proc "system" (rawptr, win32.HWND, win32.BOOL, ^^IDCompositionTarget) -> win32.HRESULT)st.shared.dcomp_desk.vtbl[24]
	if win32.FAILED(create_target_fn(st.shared.dcomp_desk, w.hwnd, true, &st.target)) || st.target == nil {
		return {}, false
	}

	create_visual_fn := cast(proc "system" (rawptr, ^^IDCompositionVisual_Raw) -> win32.HRESULT)st.shared.dcomp_desk.vtbl[6]
	if win32.FAILED(create_visual_fn(st.shared.dcomp_desk, &st.visual)) || st.visual == nil {
		return {}, false
	}

	if st.dyn_tex != nil {
		set_content_fn := cast(proc "system" (rawptr, rawptr) -> win32.HRESULT)st.visual.vtbl[15]
		if win32.FAILED(set_content_fn(st.visual, st.dyn_tex)) {
			// Fall back to binding IDCompositionTexture directly to visual.
			st.dyn_tex.vtbl.Release(st.dyn_tex)
			st.dyn_tex = nil
		}
	}

	if win32.FAILED(st.target.vtbl.SetRoot(st.target, st.visual)) {
		return {}, false
	}
	commit_fn := cast(proc "system" (rawptr) -> win32.HRESULT)st.shared.dcomp_desk.vtbl[3]
	if win32.FAILED(commit_fn(st.shared.dcomp_desk)) {return {}, false}

	ok = true
	return Win32_DComp_Presenter{
		data                  = st,
		ready                 = dcomp_presenter_ready,
		create_shared_buffer  = dcomp_presenter_create_shared_buffer,
		destroy_shared_buffer = dcomp_presenter_destroy_shared_buffer,
		buffer_busy           = dcomp_presenter_buffer_busy,
		wait_any_buffer       = dcomp_presenter_wait_any_buffer,
		create_acquire_fence  = dcomp_presenter_create_acquire_fence,
		present_buffer        = dcomp_presenter_present_buffer,
		destroy               = dcomp_presenter_destroy,
	}, true
}

@(private)
dcomp_presenter_ready :: proc(data: rawptr) -> bool {
	st := cast(^Win32_DComp_State)data
	return st != nil && st.shared.dcomp_dev4 != nil && st.target != nil && st.visual != nil
}

@(private)
dcomp_presenter_create_acquire_fence :: proc(data: rawptr) -> (rawptr, bool) {
	st := cast(^Win32_DComp_State)data
	if st == nil || st.shared.d3d_dev5 == nil || st.shared.d3d_ctx4 == nil {return nil, false}
	if st.acq_fence == nil {
		create_fence_fn := cast(proc "system" (rawptr, u64, u32, ^win32.GUID, ^rawptr) -> win32.HRESULT)st.shared.d3d_dev5.vtbl[68]
		if win32.FAILED(create_fence_fn(st.shared.d3d_dev5, 0, D3D11_FENCE_FLAG_SHARED, &IID_ID3D11Fence, cast(^rawptr)&st.acq_fence)) || st.acq_fence == nil {
			return nil, false
		}
	}
	h: win32.HANDLE
	GENERIC_ALL :: u32(0x10000000)
	if win32.FAILED(st.acq_fence.vtbl.CreateSharedHandle(st.acq_fence, nil, GENERIC_ALL, nil, &h)) || h == nil {
		return nil, false
	}
	return rawptr(h), true
}

@(private)
dcomp_presenter_create_shared_buffer :: proc(data: rawptr, width, height: u32) -> (Win32_DComp_Slot_Info, bool) {
	st := cast(^Win32_DComp_State)data
	if st == nil || st.shared.d3d_dev == nil || st.shared.dcomp_dev4 == nil || width == 0 || height == 0 {
		return {}, false
	}

	desc := d3d11.TEXTURE2D_DESC{
		Width      = width,
		Height     = height,
		MipLevels  = 1,
		ArraySize  = 1,
		Format     = .B8G8R8A8_UNORM,
		SampleDesc = {Count = 1, Quality = 0},
		Usage      = .DEFAULT,
		BindFlags  = {.SHADER_RESOURCE, .RENDER_TARGET},
		MiscFlags  = {.SHARED, .SHARED_NTHANDLE},
	}
	d3d_tex: ^d3d11.ITexture2D
	if win32.FAILED(st.shared.d3d_dev->CreateTexture2D(&desc, nil, &d3d_tex)) || d3d_tex == nil {
		return {}, false
	}

	res1: ^dxgi.IResource1
	if win32.FAILED(d3d_tex->QueryInterface(dxgi.IResource1_UUID, cast(^rawptr)&res1)) || res1 == nil {
		d3d_tex->Release()
		return {}, false
	}
	nt_handle: win32.HANDLE
	hr_h := res1->CreateSharedHandle(nil, {.READ, .WRITE}, nil, &nt_handle)
	res1->Release()
	if win32.FAILED(hr_h) || nt_handle == nil {
		d3d_tex->Release()
		return {}, false
	}

	create_comp_fn := cast(proc "system" (rawptr, rawptr, ^^IDCompositionTexture) -> win32.HRESULT)st.shared.dcomp_dev4.vtbl[38]
	comp_tex: ^IDCompositionTexture
	if win32.FAILED(create_comp_fn(st.shared.dcomp_dev4, d3d_tex, &comp_tex)) || comp_tex == nil {
		win32.CloseHandle(nt_handle)
		d3d_tex->Release()
		return {}, false
	}

	_ = comp_tex.vtbl.SetAlphaMode(comp_tex, st.transparent ? DXGI_ALPHA_MODE_PREMULTIPLIED : DXGI_ALPHA_MODE_IGNORE)
	_ = comp_tex.vtbl.SetColorSpace(comp_tex, DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709)

	st.next_id += 1
	id := Win32_GPU_Buffer(st.next_id)
	ev := win32.CreateEventW(nil, true, false, nil)
	append(&st.buffers, Win32_DComp_Buffer_Entry{
		id         = id,
		d3d_tex    = d3d_tex,
		comp_tex   = comp_tex,
		width      = width,
		height     = height,
		wait_event = ev,
	})
	return Win32_DComp_Slot_Info{
		handle    = id,
		nt_handle = rawptr(nt_handle),
		width     = width,
		height    = height,
	}, true
}

@(private)
dcomp_find_buffer :: proc(st: ^Win32_DComp_State, id: Win32_GPU_Buffer) -> (^Win32_DComp_Buffer_Entry, int) {
	if st == nil || id == 0 {return nil, -1}
	for &e, idx in st.buffers {
		if e.id == id {return &e, idx}
	}
	return nil, -1
}

@(private)
dcomp_presenter_destroy_shared_buffer :: proc(data: rawptr, buf: Win32_GPU_Buffer) {
	st := cast(^Win32_DComp_State)data
	entry, idx := dcomp_find_buffer(st, buf)
	if entry == nil {return}
	if entry.comp_tex != nil {entry.comp_tex.vtbl.Release(entry.comp_tex)}
	if entry.d3d_tex != nil {entry.d3d_tex->Release()}
	if entry.wait_event != nil {win32.CloseHandle(entry.wait_event)}
	unordered_remove(&st.buffers, idx)
}

@(private)
dcomp_presenter_buffer_busy :: proc(data: rawptr, buf: Win32_GPU_Buffer) -> bool {
	st := cast(^Win32_DComp_State)data
	entry, _ := dcomp_find_buffer(st, buf)
	if entry == nil || entry.comp_tex == nil {return false}
	avail_val: u64 = 0
	avail_fence: ^ID3D11Fence = nil
	hr := entry.comp_tex.vtbl.GetAvailableFence(entry.comp_tex, &avail_val, &IID_ID3D11Fence, cast(^rawptr)&avail_fence)
	if win32.FAILED(hr) || avail_fence == nil {
		return false
	}
	defer avail_fence.vtbl.Release(avail_fence)
	return avail_fence.vtbl.GetCompletedValue(avail_fence) < avail_val
}

@(private)
dcomp_presenter_wait_any_buffer :: proc(data: rawptr, timeout_ms: u32) -> bool {
	st := cast(^Win32_DComp_State)data
	if st == nil || len(st.buffers) == 0 {return false}
	events: [8]win32.HANDLE
	fences: [8]^ID3D11Fence
	n := 0
	defer {
		for i in 0 ..< n {
			if fences[i] != nil {fences[i].vtbl.Release(fences[i])}
		}
	}
	for &e in st.buffers {
		if n >= len(events) {break}
		if e.comp_tex == nil || e.wait_event == nil {continue}
		avail_val: u64 = 0
		avail_fence: ^ID3D11Fence = nil
		hr := e.comp_tex.vtbl.GetAvailableFence(e.comp_tex, &avail_val, &IID_ID3D11Fence, cast(^rawptr)&avail_fence)
		if win32.FAILED(hr) || avail_fence == nil {return true}
		if avail_fence.vtbl.GetCompletedValue(avail_fence) >= avail_val {
			avail_fence.vtbl.Release(avail_fence)
			return true
		}
		win32.ResetEvent(e.wait_event)
		if win32.SUCCEEDED(avail_fence.vtbl.SetEventOnCompletion(avail_fence, avail_val, e.wait_event)) {
			events[n] = e.wait_event
			fences[n] = avail_fence
			n += 1
		} else {
			avail_fence.vtbl.Release(avail_fence)
		}
	}
	if n == 0 {return false}
	res := win32.WaitForMultipleObjects(u32(n), &events[0], false, timeout_ms)
	return res >= win32.WAIT_OBJECT_0 && res < win32.WAIT_OBJECT_0 + u32(n)
}

@(private)
dcomp_presenter_present_buffer :: proc(
	data: rawptr,
	buf: Win32_GPU_Buffer,
	active_w, active_h: u32,
	damage: []Damage_Rect,
	acq_fence_val: u64,
	reveal_window: bool,
) -> Presenter_Result {
	st := cast(^Win32_DComp_State)data
	entry, _ := dcomp_find_buffer(st, buf)
	if st == nil || entry == nil || entry.comp_tex == nil || active_w == 0 || active_h == 0 {
		return .Failed
	}

	// GPU-to-GPU explicit wait: tell D3D11's command queue to wait on Vulkan's timeline signal
	// before DWM samples this texture (zero CPU stall!).
	if acq_fence_val > 0 && st.shared.d3d_ctx4 != nil && st.acq_fence != nil {
		wait_fn := cast(proc "system" (rawptr, ^ID3D11Fence, u64) -> win32.HRESULT)st.shared.d3d_ctx4.vtbl[148]
		_ = wait_fn(st.shared.d3d_ctx4, st.acq_fence, acq_fence_val)
		st.shared.d3d_ctx->Flush()
	}

	// Exact analog of Wayland wp_viewport.set_source(0, 0, active_w, active_h).
	src_rect := D2D_RECT_U{
		left   = 0,
		top    = 0,
		right  = min(active_w, entry.width),
		bottom = min(active_h, entry.height),
	}
	if win32.FAILED(entry.comp_tex.vtbl.SetSourceRect(entry.comp_tex, &src_rect)) {
		return .Failed
	}

	if st.dyn_tex != nil {
		if len(damage) > 0 {
			clear(&st.dirty_scratch)
			for r in damage {
				l := i32(clamp(r.left, 0, int(src_rect.right)))
				t := i32(clamp(r.top, 0, int(src_rect.bottom)))
				ri := i32(clamp(r.right, int(l), int(src_rect.right)))
				bt := i32(clamp(r.bottom, int(t), int(src_rect.bottom)))
				if l < ri && t < bt {
					append(&st.dirty_scratch, D2D_RECT_L{left = l, top = t, right = ri, bottom = bt})
				}
			}
			if len(st.dirty_scratch) > 0 {
				if win32.FAILED(st.dyn_tex.vtbl.SetTextureDirty(st.dyn_tex, entry.comp_tex, raw_data(st.dirty_scratch), uint(len(st.dirty_scratch)))) {
					_ = st.dyn_tex.vtbl.SetTextureFull(st.dyn_tex, entry.comp_tex)
				}
			} else {
				_ = st.dyn_tex.vtbl.SetTextureFull(st.dyn_tex, entry.comp_tex)
			}
		} else {
			if win32.FAILED(st.dyn_tex.vtbl.SetTextureFull(st.dyn_tex, entry.comp_tex)) {
				return .Failed
			}
		}
	} else {
		set_content_fn := cast(proc "system" (rawptr, rawptr) -> win32.HRESULT)st.visual.vtbl[15]
		if win32.FAILED(set_content_fn(st.visual, entry.comp_tex)) {
			return .Failed
		}
	}

	commit_fn := cast(proc "system" (rawptr) -> win32.HRESULT)st.shared.dcomp_desk.vtbl[3]
	if win32.FAILED(commit_fn(st.shared.dcomp_desk)) {
		return .Failed
	}
	if reveal_window && st.win != nil && !st.win.visible {
		st.win.visible = true
		cmd: win32.c_int = (st.win.role == .Tooltip || st.win.role == .Popup) ? win32.SW_SHOWNOACTIVATE : win32.SW_SHOW
		win32.ShowWindow(st.hwnd, cmd)
	}
	return .Presented
}

@(private)
dcomp_presenter_destroy :: proc(data: rawptr) {
	st := cast(^Win32_DComp_State)data
	if st == nil {return}
	// Detach visual tree from HWND & commit so GDI DIB rendering becomes visible again immediately
	// when hot-swapping from Vulkan back to CPU.
	if st.target != nil {
		_ = st.target.vtbl.SetRoot(st.target, nil)
		if st.shared.dcomp_desk != nil {
			commit_fn := cast(proc "system" (rawptr) -> win32.HRESULT)st.shared.dcomp_desk.vtbl[3]
			_ = commit_fn(st.shared.dcomp_desk)
		}
	}
	for &e in st.buffers {
		if e.comp_tex != nil {e.comp_tex.vtbl.Release(e.comp_tex)}
		if e.d3d_tex != nil {e.d3d_tex->Release()}
		if e.wait_event != nil {win32.CloseHandle(e.wait_event)}
	}
	delete(st.buffers)
	delete(st.dirty_scratch)
	if st.dyn_tex != nil {st.dyn_tex.vtbl.Release(st.dyn_tex)}
	if st.visual != nil {com_release_raw(st.visual)}
	if st.target != nil {st.target.vtbl.Release(st.target)}
	if st.acq_fence != nil {st.acq_fence.vtbl.Release(st.acq_fence)}
	dcomp_shared_release(st.backend, st.shared)
	alloc := st.allocator
	free(st, alloc)
}
