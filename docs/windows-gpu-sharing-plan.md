# Windows GPU Architecture Plan: Zero-Wake iGPU Selection & Shared Multi-Window Device/Pipelines

Derived from a full line-by-line audit of:
- **Qt 6** (`qtbase/src/gui/painting/qbackingstorerhisupport.cpp`, `src/gui/vulkan/qvulkandefaultinstance.cpp`, `src/plugins/platforms/windows/qwindowsvulkaninstance.cpp`, `src/gui/rhi/qrhivulkan.cpp`, `src/gui/rhi/qrhid3d11.cpp`, `src/gui/rhi/qrhid3dhelpers.cpp`)
- **Rune** (`rune-dev/crates/rune/src/gpu/pick.rs`, `src/render.rs`, `src/window/create.rs`, `src/window/win.rs`, `src/native_surface/windows.rs`, `src/platform/win32/dcomp_handover.rs`)
- **Zed** (`zed/crates/gpui_wgpu/src/wgpu_context.rs`, `src/wgpu_renderer.rs`)

---

## 1. Problems Being Solved (Measured on Real Hardware)

Measured with `-o:speed` on AMD Radeon(TM) Graphics (iGPU) + NVIDIA GeForce RTX 4050 Laptop GPU (dGPU):

| Symptom | Measured Cost | Root Cause |
|---|---|---|
| `igpu` cold startup stalls ~1.75 s | `1,749 ms` | `vulkan-1.dll` enumerates all display-class ICDs from the Windows registry, loading `nv-vk64.json` (`nvoglv64.dll`) and waking the sleeping RTX 4050 out of PCIe D3cold even when `.Integrated` is requested. |
| Opening a dialog window on iGPU or dGPU is slow | `~80–150 ms` per dialog | Every window calls `vk_painter_init` → `vk_device_init` + compiles all 3 SPIR-V compute shaders + calls `D3D11CreateDevice` + `DCompositionCreateDevice3` from scratch. |
| Closing a dialog stalls the parent window | `vkDeviceWaitIdle` | Per-window `vk_painter_destroy` tears down an entire `VkDevice` instead of releasing only that window's slots/buffers. |

---

## 2. How Qt 6, Rune, and Zed Solve These

### A. Avoiding Waking a Sleeping dGPU
- **Why Qt/Zed don't wake dGPU by default on Windows**: Qt's default RHI backend on Windows is D3D11 (`qbackingstorerhisupport.cpp:276`), which calls `CreateDXGIFactory1` → `EnumAdapters1` → takes adapter 0 (the OS default iGPU) without creating a device on the dGPU (`qrhid3d11.cpp:282-292`).
- **Rune (`gpu/pick.rs:146-223`)**: Never touches the unchosen GPU; pre-filters via `IDXGIFactory1::EnumAdapters1` + `EnumDisplayDevicesW` (primary display PCI VEN/DEV) and only calls device creation on the single chosen adapter.
- **Sati Vulkan on Windows**: Without an override, the loader discovers registered ICD manifests, including those under `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\000*\VulkanDriverName` (on this machine: `nv-vk64.json` AND `amd-vulkan64.json`) unless `VK_DRIVER_FILES` is set before `vkCreateInstance`.
- **Implemented policy**: For explicit `.Integrated`, use installed AMD/Intel PCI display-driver manifests from the display-class registry key. Scope `VK_DRIVER_FILES` and `VK_LOADER_LAYERS_DISABLE=~implicit~` to instance creation and first enumeration, restoring the prior environment afterward. The ICD filter alone is insufficient: the loader trace showed `VK_LAYER_NV_optimus` and `VK_LAYER_NV_present` loading `nvoglv64.dll` even when the AMD manifest was the only selected ICD.
- Respect explicit `VK_DRIVER_FILES` or `VK_ICD_FILENAMES` overrides. Open only a Vulkan physical device reported as integrated. If automatic restricted discovery is unavailable (including on an old loader or in an elevated process), use the existing CPU fallback. An unrestricted Vulkan retry could wake the dGPU. The registry policy covers the measured AMD/NVIDIA configuration; it does not establish a power guarantee for same-vendor hybrid systems or user-forced layers.

### B. Sharing GPU Device, Pipelines, D3D11 Bridge, and DComp Device Across All Windows
- **Qt 6 (`qbackingstorerhisupport.cpp:154-194`, `qvulkandefaultinstance.cpp:34-82`, `qrhivulkan.cpp:461-491, 3795-3810`, `qrhid3d11.cpp:5356-5364`)**:
  - One shared `QVulkanInstance` + one shared `QRhi` (`VkDevice` + `VkPipelineCache` + pipelines) + one shared `IDCompositionDevice` across all windows.
  - Per-window state is only `{ surface/target, visual, swapchain/ring buffers }`.
  - Destroyed per-window before `HWND` teardown (`QBackingStoreRhiSupportWindowWatcher::eventFilter`, `qbackingstorerhisupport.cpp:196-212`).
- **Rune (`window/create.rs:129-144`, `window/cpu_frame.rs:226-233`) & Zed (`wgpu_renderer.rs:296-359`)**:
  - Process-wide shared `Gpu` / `WgpuContext` (`instance + adapter + device + queue`).
  - Dialogs/secondary windows upgrade the shared device and only allocate a per-window surface/visual in **< 5 ms**.

---

## 3. Target Architecture for Sati (Per-Process vs Per-Window)

| Layer | Shared Per-Process (ref-counted, keyed by `VK_GPU_Preference`) | Per-Window (lightweight, `< 5 ms` create/destroy) |
|---|---|---|
| **Vulkan Core** (`VK_Shared_Context`) | `VkInstance`, `VkPhysicalDevice`, `VkDevice`, `VkQueue`, `VkPipelineCache`, 3 compute pipelines (`bc_pipe`, `bf_pipe`, `pt_pipe`), descriptor set layouts, pipeline layouts, `sampler`, 1×1 `dummy_img` | `VkCommandPool` (per-window or reset per slot), per-slot `VkCommandBuffer` + `VkFence` + `VK_Frame_Resources`, `output_image`, compute SSBOs (`coarse_buf`, `tile_list_buf`, etc.), glyph atlas & image cache, 5-slot ring (`VK_DMABUF_Slot`), damage tracking |
| **Windows D3D11 + DComp** (`Win32_Shared_DComp`) | `ID3D11Device`, `ID3D11DeviceContext`, `ID3D11Device5`, `ID3D11DeviceContext4`, `IDCompositionDesktopDevice`, `IDCompositionDevice4`, `IDCompositionDevice5` (matched by `deviceLUID`) | `IDCompositionTarget` (`CreateTargetForHwnd(hwnd, true)`), `IDCompositionVisual`, `IDCompositionDynamicTexture`, per-window shared `ID3D11Fence` (acquire), 5-slot `ID3D11Texture2D` + `IDCompositionTexture` ring |

### Exact Lifecycle & Safety Rules
1. **Shared `VK_Shared_Context` pool** (`src/renderer/vk_shared.odin`):
   - Cached per `VK_GPU_Preference` (`.Default`, `.Integrated`, `.Discrete`), ref-counted (`ref_count: int`).
   - First window on a preference calls `vk_shared_acquire(pref)`: runs `vk_device_init`, creates `VkPipelineCache` (loaded from/saved to `%LOCALAPPDATA%\Sati\vk_pipeline_cache_<vendor>_<device>_<driver>.bin` with a driver-versioned filename and Vulkan header validation for `vendorID`, `deviceID`, and `pipelineCacheUUID`), compiles the 3 compute pipelines once, creates `sampler` + `dummy_img`.
   - Second window (dialog) on the same preference calls `vk_shared_acquire(pref)`: increments `ref_count` and returns immediately without creating a device or compiling pipelines.
   - Per-window `vk_painter_destroy(p)` (Windows binds Vulkan loader trampolines so different ICDs can remain active concurrently):
     - Waits ONLY on this window's in-flight slot fences + `offscreen_fence` (never `vkDeviceWaitIdle` while other windows are alive!).
     - Destroys only this window's slots, command pool, buffers, images, atlas, and `win32_acq_sem`.
     - Calls `vk_shared_release(p.shared)`: when `ref_count == 0`, calls `vkDeviceWaitIdle`, saves `VkPipelineCache`, destroys pipelines/layouts/sampler/dummy_img and `vk_device_destroy`.
2. **Shared `Win32_Shared_DComp` pool** (`src/platform/dcomp_presenter_windows.odin`):
   - Cached on the Win32 backend per adapter `LUID`, with reference counts. A missing LUID match cannot fall back to a different DXGI adapter.
   - First window on an adapter creates `ID3D11Device` + `IDCompositionDesktopDevice` + checks `IDCompositionDevice4` / `IDCompositionDevice5`.
   - Second window (dialog) on the same adapter increments `ref_count` and only creates `IDCompositionTarget`, `IDCompositionVisual`, and `IDCompositionDynamicTexture`.
   - Per-window `dcomp_presenter_destroy`: calls `target->SetRoot(nil)` + `Commit()`, releases per-window textures/visual/target/fence, and decrements `shared.ref_count` (releasing `ID3D11Device` + `IDCompositionDesktopDevice` when `ref_count == 0` — zero leaks).
3. **Zero coupling to `kde_showcase`**:
   - Everything lives cleanly in `src/renderer/` and `src/platform/`. Any multi-window Sati app reuses the same device and pipelines across windows for each GPU preference.

---

## 4. Implementation & Verification Phases

1. **Phase 1 — Windows Zero-Wake iGPU ICD Filter** (`src/renderer/vk_icd_windows.odin` + `src/renderer/vk_core.odin`):
   - Read `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\*\VulkanDriverName` and filter ICDs and implicit layers when `pref == .Integrated`.
   - **Verify**: Measure `kde_showcase_igpu.exe` cold start (target `< 300 ms` when the dGPU is idle in D3 and the pipeline cache is populated; measure an empty cache separately).
2. **Phase 2 — Shared `VK_Shared_Context` + `VkPipelineCache`** (`src/renderer/vk_painter.odin`, `src/renderer/vk_core.odin`):
   - Share `VK_Device`, `VkPipelineCache`, compute pipelines, layouts, `sampler`, and `dummy_img` across all windows on the same `VK_GPU_Preference` with strict ref-counting and per-window command pools.
3. **Phase 3 — Shared `Win32_Shared_DComp`** (`src/platform/dcomp_presenter_windows.odin`):
   - Share `ID3D11Device` + `IDCompositionDesktopDevice` / `Device4` / `Device5` per adapter LUID with ref-counting; keep only `Target`, `Visual`, `DynamicTexture`, and ring buffers per window.
4. **Phase 4 — Verification & Benchmarks**:
   - Leak-checked unit test in `src/test_windows.odin`: open main window + dialog window on both iGPU and dGPU, measure `win1_init` and `win2_dialog_init` (target `< 10 ms` for dialog init!), close dialog while parent renders, close parent, verify 0 memory leaks.
   - Rebuild `kde_showcase_cpu.exe`, `kde_showcase_igpu.exe`, `kde_showcase_dgpu.exe` (`-o:speed -subsystem:windows`) and verify live dialog opening on all three!

## 5. Windows verification

Release builds (`-o:speed -subsystem:windows`), AMD Radeon iGPU and RTX 4050 Laptop GPU:

| Check | Result |
|---|---|
| Integrated, populated pipeline cache, RTX initially in D3 | **197 ms** process-to-visible. The process loaded `vulkan-1.dll` and `amdvlk64.dll` but no `nvoglv64.dll`. The RTX reported D3 before startup, at first visibility, during each dialog, and after close. |
| Discrete control | **853 ms** process-to-visible. `nvoglv64.dll` loaded; the same PnP `CM_POWER_DATA` query reported D3 before launch and D0 at first visibility. These are sampled OS power states, not a continuous PCIe trace. |
| Integrated, empty Sati pipeline cache | **2,450 ms** process-to-visible. Compute pipeline creation took **2,192 ms**; with the cache populated the same stage took **2 ms**. The RTX still reported D3 and no NVIDIA Vulkan module loaded. The startup target is not met on an empty cache. |
| Parent and dialog on both GPU preferences | **4.0 ms iGPU / 3.5 ms dGPU** for dialog HWND and renderer initialization. The memory-tracked test verified shared contexts, distinct command pools, parent rendering after dialog and other-device teardown, RGBA readback, and an empty DComp device pool after the last window. |
| Live CPU, iGPU, dGPU showcases | Opened and closed the title, question, color, and font dialogs on each build; all three processes exited with code 0. GPU click-to-visible took **35–50 ms** end-to-end, including work outside renderer initialization. |

Focused regression command: `odin test src -o:speed -define:ODIN_TEST_NAMES=sati.win32_vulkan_dcomp_igpu_and_dgpu`. Linux renderer and platform packages passed cross-target type checks; Linux runtime was not exercised.
