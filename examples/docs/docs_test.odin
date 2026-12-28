package main

import "core:mem/virtual"
import "core:testing"
import sati "../../src"

@(test)
docs_app_renders_all_pillars_headless :: proc(t: ^testing.T) {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)

	data, total_syms, ok := load_docs_data(virtual.arena_allocator(&arena))
	testing.expect(t, ok, "embedded docs_data.json should parse")
	testing.expect_value(t, len(data.guide), 7)
	testing.expect_value(t, len(data.verbose), 14)
	testing.expect_value(t, len(data.api_categories), 19)
	testing.expect_value(t, total_syms, 2887)

	g_app = Docs_App{
		data          = data,
		total_symbols = total_syms,
		dark          = false,
		w_cl_alpha    = 0.65,
	}
	append(&g_app.w_cl_fg_hex, "#0969da")
	append(&g_app.w_cl_bg_hex, "#0d1117")
	defer delete(g_app.search_buf)
	defer delete(g_app.api_filter)
	defer delete(g_app.w_cl_fg_hex)
	defer delete(g_app.w_cl_bg_hex)
	defer destroy_open_symbols(&g_app)

	testing.expect_value(t, sati.init_headless(1360, 860), sati.Error.None)
	defer sati.deinit()
	init_docs_fonts(&g_app)
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark)

	// Render every Guide page (Light)
	for i in 0 ..< len(data.guide) {
		navigate_to(&g_app, .Guide, i)
		testing.expect(t, sati.begin_frame())
		draw_ui(nil)
		testing.expect(t, sati.end_frame(), "guide frame should publish cleanly")
	}

	// Render every Verbose chapter (Dark, exercises all 4 interactive widgets)
	g_app.dark = true
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark)
	for i in 0 ..< len(data.verbose) {
		navigate_to(&g_app, .Verbose, i)
		testing.expect(t, sati.begin_frame())
		draw_ui(nil)
		testing.expect(t, sati.end_frame(), "verbose frame should publish cleanly")
	}

	// Render API Overview grid + every API category
	g_app.dark = false
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark)
	navigate_to(&g_app, .API, -1)
	testing.expect(t, sati.begin_frame())
	draw_ui(nil)
	testing.expect(t, sati.end_frame(), "api overview frame should publish cleanly")

	for i in 0 ..< len(data.api_categories) {
		navigate_to(&g_app, .API, i)
		testing.expect(t, sati.begin_frame())
		draw_ui(nil)
		testing.expect(t, sati.end_frame(), "api category frame should publish cleanly")
	}

	// Exercise centered search modal
	g_app.search_open = true
	append(&g_app.search_buf, "backdrop_blur")
	testing.expect(t, sati.begin_frame())
	draw_ui(nil)
	testing.expect(t, sati.end_frame(), "search modal frame should publish cleanly")
}
