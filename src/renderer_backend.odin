#+private
package sati

import render "renderer"
import SDL "../vendor/sdl3"

sdl_gpu_render_backend :: proc(renderer: ^render.Renderer) -> Render_Backend {
	return {
		data             = renderer,
		render           = sdl_gpu_backend_render,
		set_present_mode = sdl_gpu_backend_set_present_mode,
		ensure_ready     = sdl_gpu_backend_ensure_ready,
		device_lost      = sdl_gpu_backend_device_lost,
		suspend_surface  = sdl_gpu_backend_suspend_surface,
		resume_surface   = sdl_gpu_backend_resume_surface,
		trim_memory      = sdl_gpu_backend_trim_memory,
		shutdown         = sdl_gpu_backend_shutdown,
	}
}

sdl_gpu_backend_render :: proc(
	data: rawptr,
	paint_frame: ^render.Paint_Frame,
	fonts: ^Fonts,
	reveal_window: bool,
) -> Render_Result {
	renderer := cast(^render.Renderer)data
	if renderer == nil {return .Failed}
	return render.gpu_render(renderer, paint_frame, {fonts, rasterize_renderer_glyph}, reveal_window)
}

sdl_gpu_backend_set_present_mode :: proc(data: rawptr, frame_mode: Frame_Mode, capped: bool) -> bool {
	renderer := cast(^render.Renderer)data
	if renderer == nil || !render.gpu_available(renderer) {return false}
	mode := SDL.GPUPresentMode.VSYNC
	if frame_mode == .Uncapped || capped {
		if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .IMMEDIATE) {
			mode = .IMMEDIATE
		} else if !capped {
			log_warning("Sati: uncapped presentation unavailable", "IMMEDIATE is unsupported", "keeping the current mode")
			return false
		}
	} else if frame_mode == .Adaptive {
		if SDL.WindowSupportsGPUPresentMode(renderer.gpu.device, renderer.gpu.window, .MAILBOX) {
			mode = .MAILBOX
		} else {
			log_warning("Sati: mailbox presentation unavailable", "MAILBOX is unsupported", "using VSYNC")
		}
	}
	return render.gpu_present_mode_set(renderer, mode)
}

sdl_gpu_backend_ensure_ready :: proc(data: rawptr) -> (ready: bool, recovered: bool) {
	renderer := cast(^render.Renderer)data
	if renderer == nil {return false, false}
	was_lost := renderer.gpu.device_lost
	if !render.ensure_gpu_device(renderer) {return false, false}
	return true, was_lost
}

sdl_gpu_backend_device_lost :: proc(data: rawptr) -> (lost: bool, retry_not_before_ns: u64) {
	renderer := cast(^render.Renderer)data
	if renderer == nil || !renderer.gpu.device_lost {return false, 0}
	return true, renderer.gpu_recovery_not_before_ms * 1_000_000
}

sdl_gpu_backend_suspend_surface :: proc(data: rawptr) {
	renderer := cast(^render.Renderer)data
	render.gpu_suspend_surface(renderer)
}

sdl_gpu_backend_resume_surface :: proc(data: rawptr) -> bool {
	renderer := cast(^render.Renderer)data
	return render.gpu_resume_surface(renderer)
}

sdl_gpu_backend_trim_memory :: proc(data: rawptr, fonts: ^Fonts) {
	renderer := cast(^render.Renderer)data
	trim_renderer_memory(renderer, fonts)
}

sdl_gpu_backend_shutdown :: proc(data: rawptr) {
	renderer := cast(^render.Renderer)data
	if renderer != nil {render.gpu_shutdown(renderer)}
}


rasterize_renderer_glyph :: proc(data: rawptr, key: Glyph_Key, pixels: ^[dynamic]u8) -> (Glyph_Bitmap, bool) {
	return font_rasterize(cast(^Fonts)data, key, pixels)
}

trim_renderer_memory :: proc(gpu: ^render.Renderer, fonts: ^Fonts) {
	render.gpu_trim_memory(gpu)
	if fonts != nil {font_runs_prune(fonts, release_all = true)}
}
