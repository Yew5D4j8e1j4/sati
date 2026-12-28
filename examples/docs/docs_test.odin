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
		dark          = true,
		w_cl_alpha    = 0.65,
	}
	defer delete(g_app.search_buf)
	defer delete(g_app.api_filter)

	ctx: sati.Context
	testing.expect_value(t, sati.init_headless(1360, 860, ctx = &ctx), sati.Error.None)
	defer sati.deinit(&ctx)
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark, &ctx)

	// Render every Guide page
	for i in 0 ..< len(data.guide) {
		navigate_to(&g_app, .Guide, i)
		testing.expect(t, sati.begin_frame(&ctx))
		draw_ui(&ctx)
		testing.expect(t, sati.end_frame(&ctx), "guide frame should publish cleanly")
	}

	// Render every Verbose chapter (exercises all 4 interactive widgets)
	for i in 0 ..< len(data.verbose) {
		navigate_to(&g_app, .Verbose, i)
		testing.expect(t, sati.begin_frame(&ctx))
		draw_ui(&ctx)
		testing.expect(t, sati.end_frame(&ctx), "verbose frame should publish cleanly")
	}

	// Render every API category + light theme + global search overlay
	g_app.dark = false
	sync_docs_theme(make_doc_palette(g_app.dark), g_app.dark, &ctx)
	for i in 0 ..< len(data.api_categories) {
		navigate_to(&g_app, .API, i)
		testing.expect(t, sati.begin_frame(&ctx))
		draw_ui(&ctx)
		testing.expect(t, sati.end_frame(&ctx), "api frame should publish cleanly")
	}

	// Exercise global search overlay
	append(&g_app.search_buf, "backdrop_blur")
	testing.expect(t, sati.begin_frame(&ctx))
	draw_ui(&ctx)
	testing.expect(t, sati.end_frame(&ctx), "search overlay frame should publish cleanly")
}
