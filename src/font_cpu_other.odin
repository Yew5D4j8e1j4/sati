#+build !linux
#+build !windows
#+build !js
package sati

import "core:mem"
import render "renderer"

Text_Backend :: struct {
	data:            rawptr,
	shape_run:       proc(data: rawptr, fonts: ^Fonts, entry: ^Font_Entry, pixel_size: u16, density, spacing: f32,
	                      value: string, allocator: mem.Allocator, positions: bool, editable: ^Text_Run_Buffer,
	                      right_to_left: bool) -> (Text_Run, bool),
	rasterize_glyph: proc(data: rawptr, key: render.Glyph_Key, pixels: ^[dynamic]u8) -> (render.Glyph_Bitmap, bool),
	evict_font:      proc(data: rawptr, font: Font),
	shutdown:        proc(data: rawptr),
}

@(private)
CPU_Font_Cache :: struct {}

@(private)
cpu_font_cache_evict :: proc(state: ^Fonts, font: Font) {}

@(private)
cpu_font_cache_shutdown :: proc(state: ^Fonts) {}

@(private)
cpu_glyph_rasterizer :: proc(fonts: ^Fonts) -> render.Glyph_Rasterizer {
	return {fonts, rasterize_renderer_glyph}
}
