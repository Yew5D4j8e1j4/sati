#+build linux
package main

import "base:runtime"
import "core:fmt"
import "core:os"
import sati "../../src"

when ODIN_PLATFORM_SUBTARGET == .Android {

@(private)
g_android_ctx: sati.Context
@(private)
g_android_initialized: bool

@(export, link_name = "Java_org_sati_SatiActivity_nativeInit")
android_kde_showcase_init :: proc "c" () -> u8 {
	context = runtime.default_context()
	if g_android_initialized {return 1}

	assets := os.get_env("SATI_ASSETS_DIR", context.temp_allocator)
	if assets == "" {assets = "assets"}

	font := ""
	bold_font := ""
	for cand in ([?]string{"/system/fonts/RobotoStatic-Regular.ttf", "/system/fonts/Roboto-Regular.ttf"}) {
		if os.is_file(cand) {font = cand; break}
	}
	for cand in ([?]string{"/system/fonts/RobotoStatic-Bold.ttf", "/system/fonts/Roboto-Bold.ttf"}) {
		if os.is_file(cand) {bold_font = cand; break}
	}

	bench_init()

	opts := sati.DEFAULT_WINDOW
	opts.window_flags -= {.TRANSPARENT}
	opts.gpu = .Integrated
	opts.app_id = "org.sati.kde-showcase"
	opts.fps = .LowLatency
	opts.allowed_frames_in_flight = 3

	if err := sati.init("Sati KDE Widget Showcase", 412, 915, opts, draw, &g_android_ctx); err != .None {
		fmt.eprintln("Could not start Sati:", err)
		return 0
	}
	if !initialize(assets, font, bold_font, &g_android_ctx) {
		fmt.eprintln("Could not initialize KDE showcase with assets:", assets)
		sati.deinit(&g_android_ctx)
		return 0
	}
	g_android_initialized = true
	return 1
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeStepFrame")
android_kde_showcase_step :: proc "c" (_frame_time_ns: i64) -> u8 {
	context = runtime.default_context()
	if !g_android_initialized {return 0}
	return sati.step_frame() ? 1 : 0
}

@(export, link_name = "Java_org_sati_SatiActivity_nativeShutdown")
android_kde_showcase_shutdown :: proc "c" () {
	context = runtime.default_context()
	if !g_android_initialized {return}
	g_android_initialized = false
	sati.deinit(&g_android_ctx)
	sati.deinit(&dialog_window.ctx)
	bench_destroy()
	destroy_drag_demo()
}

} // when ODIN_PLATFORM_SUBTARGET == .Android
