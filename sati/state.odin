package sati

import CLAY "../clay"
import "core:mem"
import SDL "vendor:sdl3"

// One allocation at init keeps the public context small and all internal addresses
// stable. No Sati-owned input, layout, font cache, or GPU state is process-global.
@(private)
State :: struct {
	owner:                     ^Context,
	allocator:                 mem.Allocator,
	memory:                    []u8,
	clay_memory:               []u8,
	clay:                      ^CLAY.Context,
	scratch:                   mem.Arena,
	in_frame:                  bool,
	layout_failed:             bool,
	headless:                  bool,
	platform_window:           ^SDL.Window,
	sdl_acquired:              bool,
	ttf_initialized:           bool,
	fonts:                     [MAX_FONTS]Font_Entry,
	font_count:                u32,
	font_default:              Font,
	next_font_handle:          u16,
	pixel_density:             f32,
	delta_seconds:             f32,
	input:                     Input,
	focus:                     Focus,
	pointer_gesture:           Pointer_Gesture,
	buttons:                   Buttons,
	scrollbar_drag:            Scrollbar_Drag,
	ui_clips:                  [UI_CLIP_CAPACITY]UI_Clip,
	ui_clip_count:             u32,
	ui_clip_current:           u32,
	ui_box_clips:              [UI_BOX_DEPTH_MAX]u32,
	ui_box_depth:              u32,
	gpu:                       GPURenderer,
	atlas:                     GlyphAtlas,
	image_pool:                [GPU_IMAGE_CAPACITY]GpuImage,
	image_count:               int,
	srgb_byte_to_linear:       [256]u16,
	linear_to_srgb_byte:       [LINEAR_FRACTION_MAX + 1]u8,
	gpu_clips:                 [UI_CLIP_CAPACITY]Gpu_Clip,
	gpu_clip_active:           u32,
	gpu_recovery_not_before:   u64,
	warnings:                  bit_set[Warning],
}

@(private)
Warning :: enum {
	Input_Overflow,
	Text_Overflow,
	Focus_Overflow,
	Device_Lost,
	Instance_Overflow,
	Clip_Depth,
	Clip_Unmatched,
	Overlay_Depth,
	Overlay_Unmatched,
	Custom_Command,
	Atlas_Full,
	Missing_Glyph,
	Unknown_Font,
	Unknown_Image,
}
