#+private
package sati

import "core:fmt"
import "core:mem"
import SDL "vendor:sdl3"

ATLAS_PAGE_SIZE_PX :: 1024

ATLAS_PAGE_CAPACITY :: 4

ATLAS_GAP_PX :: 1

GLYPH_CAPACITY :: 512
GLYPH_HASH_CAPACITY :: 1024 

#assert(ATLAS_PAGE_CAPACITY > 0)
#assert(GLYPH_CAPACITY >= ATLAS_PAGE_CAPACITY)
#assert(GLYPH_HASH_CAPACITY >= GLYPH_CAPACITY * 2)

Glyph :: struct {

	font             : Font,
	font_glyph_index : u32,
	pixel_size       : u16,
	x                : u16,
	y                : u16,
	width            : u16,
	height           : u16,
	page_index       : u8,
}

Atlas_Page :: struct {

	pixels          : []u8,
	cursor_x_px     : int,
	cursor_y_px     : int,
	shelf_height_px : int,
	used_height_px  : int,
	dirty           : bool,
	glyph_count     : int,
	frame_last_used : u32,
	texture         : ^SDL.GPUTexture,
}

Glyph_Atlas :: struct {
	pages            : [ATLAS_PAGE_CAPACITY]Atlas_Page,
	glyphs           : [GLYPH_CAPACITY]Glyph,

	glyph_hash_slots : [GLYPH_HASH_CAPACITY]int,
	glyph_count      : int,
	frame_index      : u32,
	sampler          : ^SDL.GPUSampler,
	transfer_buffer  : ^SDL.GPUTransferBuffer,
}

gpu_append_text :: proc(renderer: ^Renderer, command: ^Paint_Command,
	data: Paint_Text, clip: Clip_Rect, scale: f32, instance_count: ^int, fonts: ^Fonts) {
	for placed in data.run.glyphs {
		key := placed.key
		glyph_index := atlas_lookup_glyph(renderer, key.font, key.index, key.pixel_size)
		if glyph_index < 0 { glyph_index = atlas_add_glyph(renderer, fonts, key) }
		if glyph_index < 0 { return }
		glyph := renderer.atlas.glyphs[glyph_index]
		if instance_count^ == QUAD_INSTANCE_CAPACITY {
			renderer.gpu.instance_overflow = true
			gpu_report_overflow(renderer)
			return
		}
		page := &renderer.atlas.pages[glyph.page_index]
		if renderer.gpu.device != nil && !atlas_page_ensure_texture(renderer, glyph.page_index) { return }
		if renderer.gpu.device == nil { continue }
		slot := gpu_sampler_slot(renderer, page.texture, renderer.atlas.sampler, u32(instance_count^))
		bounds := placed.bounds
		bounds.x += command.bounds.x
		bounds.y += command.bounds.y
		source := placed.source
		if !gpu_append_instance(renderer, {
			bounds = device_pixel_rect(bounds, scale),
			color0 = color_to_fcolor(data.color.solid), clip = clip, kind = KIND_GLYPH,
			gradient_index = data.color.gradient,
			rounded_clip_index = command.rounded_clip_index,
			overlay_index = command.overlay_index,
			texture_slot = u32(slot), overlay = command.overlay,
			uv_rect = {
				(f32(glyph.x) + source.x) / ATLAS_PAGE_SIZE_PX,
				(f32(glyph.y) + source.y) / ATLAS_PAGE_SIZE_PX,
				(f32(glyph.x) + source.x + source.width) / ATLAS_PAGE_SIZE_PX,
				(f32(glyph.y) + source.y + source.height) / ATLAS_PAGE_SIZE_PX,
			},
		}, instance_count) { return }
	}
}

gpu_report_atlas_full :: proc(renderer: ^Renderer) {
	if .Atlas_Full in renderer.warnings {
		return
	}
	renderer.warnings += {.Atlas_Full}
	log_warning(
		"SDL_GPU: every glyph atlas page is full and none is free to reuse",
		"later glyphs are not rasterised, so some text is missing",
		"raise ATLAS_PAGE_CAPACITY or ATLAS_PAGE_SIZE_PX; eviction cannot touch a page used this frame",
	)
}

gpu_create_atlas :: proc(renderer: ^Renderer) -> bool {
	renderer.atlas.sampler = SDL.CreateGPUSampler(renderer.gpu.device, {
		min_filter     = .NEAREST,
		mag_filter     = .NEAREST,
		mipmap_mode    = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		max_lod        = 0,
	})
	if renderer.atlas.sampler == nil {
		log_error(
			"SDL_GPU: failed to create the glyph atlas sampler",
			sdl_error(),
			"NEAREST with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}

	// The fixed shader sampler array needs a valid binding even in shape-only batches.
	// A one-texel placeholder avoids allocating a glyph page before any text is drawn.
	renderer.gpu.fallback_texture = SDL.CreateGPUTexture(renderer.gpu.device, {
		type = .D2, format = .R8_UNORM, usage = {.SAMPLER},
		width = 1, height = 1, layer_count_or_depth = 1,
		num_levels = 1, sample_count = ._1,
	})
	return renderer.gpu.fallback_texture != nil
}

atlas_page_ensure_pixels :: proc(renderer: ^Renderer, page_index: u8) -> bool {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY))
	page := &renderer.atlas.pages[page_index]
	if len(page.pixels) > 0 {
		return true
	}
	pixels, error := mem.alloc_bytes(
		ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX, alignment = 16, allocator = renderer.allocator,
	)
	if error != nil || pixels == nil {
		log_error(
			"SDL_GPU: could not allocate a glyph atlas page",
			"text that needs this page is not drawn",
			fmt.tprintf("ATLAS_PAGE_SIZE_PX reserves %d bytes; check available memory",
				ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX),
		)
		return false
	}
	mem.zero(raw_data(pixels), len(pixels))
	page.pixels = pixels
	return true
}

atlas_page_ensure_texture :: proc(renderer: ^Renderer, page_index: u8) -> bool {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY))
	page := &renderer.atlas.pages[page_index]
	if page.texture != nil {
		return true
	}
	if renderer.gpu.device == nil {
		return false
	}
	if renderer.atlas.transfer_buffer == nil {
		renderer.atlas.transfer_buffer = SDL.CreateGPUTransferBuffer(renderer.gpu.device, {
			usage = .UPLOAD, size = u32(ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX),
		})
		if renderer.atlas.transfer_buffer == nil { return false }
	}
	texture := SDL.CreateGPUTexture(renderer.gpu.device, {
		type                 = .D2,
		format               = .R8_UNORM,
		usage                = {.SAMPLER},
		width                = ATLAS_PAGE_SIZE_PX,
		height               = ATLAS_PAGE_SIZE_PX,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to create glyph atlas page %d", page_index),
			sdl_error(),
			fmt.tprintf("ATLAS_PAGE_CAPACITY is %d, so it can ask for %d MiB of R8",
				ATLAS_PAGE_CAPACITY,
				ATLAS_PAGE_CAPACITY * ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX / (1024 * 1024)),
		)
		return false
	}
	page.texture = texture
	return true
}

atlas_has_pending_upload :: proc(renderer: ^Renderer) -> bool {
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		if renderer.atlas.pages[page_index].dirty {
			return true
		}
	}
	return false
}

atlas_upload :: proc(renderer: ^Renderer, copy_pass: ^SDL.GPUCopyPass) {
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &renderer.atlas.pages[page_index]
		if !page.dirty {
			continue
		}
		assert(page.used_height_px > 0, "atlas_upload: dirty page with no glyphs")
		assert(len(page.pixels) == ATLAS_PAGE_SIZE_PX * ATLAS_PAGE_SIZE_PX,
			"atlas_upload: dirty page without pixel storage")
		if !atlas_page_ensure_texture(renderer, u8(page_index)) {
			gpu_mark_device_lost(renderer,
				"SDL_GPU: failed to create a glyph atlas page",
				"the device is rebuilt before the next frame",
			)
			return
		}

		upload_height_px := u32(page.used_height_px)
		upload_size_bytes := u32(ATLAS_PAGE_SIZE_PX) * upload_height_px

		mapped := SDL.MapGPUTransferBuffer(renderer.gpu.device, renderer.atlas.transfer_buffer, true)
		assert(mapped != nil, "atlas_upload: failed to map transfer buffer")
		mem.copy(mapped, raw_data(page.pixels), int(upload_size_bytes))
		SDL.UnmapGPUTransferBuffer(renderer.gpu.device, renderer.atlas.transfer_buffer)

		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = renderer.atlas.transfer_buffer,
				offset          = 0,
				pixels_per_row  = u32(ATLAS_PAGE_SIZE_PX),
				rows_per_layer  = upload_height_px,
			},
			{texture = page.texture, w = u32(ATLAS_PAGE_SIZE_PX), h = upload_height_px, d = 1},
			true,
		)
		page.dirty = false
	}
}

atlas_glyph_hash :: proc(font: Font, font_glyph_index: u32, pixel_size: u16) -> int {
    hash_value := u64(font)
    hash_value ~= u64(font_glyph_index) * 0x9e3779b185ebca87
    hash_value ~= u64(pixel_size) * 0xc2b2ae3d27d4eb4f
    hash_value ~= hash_value >> 33
    hash_value *= 0xff51afd7ed558ccd
    hash_value ~= hash_value >> 33
    return int(hash_value & u64(GLYPH_HASH_CAPACITY - 1))
}

atlas_index_glyph :: proc(renderer: ^Renderer, glyph_index: int) {
    glyph := &renderer.atlas.glyphs[glyph_index]
    hash_slot := atlas_glyph_hash(glyph.font, glyph.font_glyph_index, glyph.pixel_size)
    for renderer.atlas.glyph_hash_slots[hash_slot] != 0 {
        hash_slot = (hash_slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    renderer.atlas.glyph_hash_slots[hash_slot] = glyph_index + 1
}

atlas_lookup_glyph :: proc(renderer: ^Renderer, font: Font,
	font_glyph_index: u32, pixel_size: u16) -> int {
    hash_slot := atlas_glyph_hash(font, font_glyph_index, pixel_size)
    for renderer.atlas.glyph_hash_slots[hash_slot] != 0 {
        glyph_index := renderer.atlas.glyph_hash_slots[hash_slot] - 1
        glyph := &renderer.atlas.glyphs[glyph_index]
        if glyph.font == font && glyph.font_glyph_index == font_glyph_index && glyph.pixel_size == pixel_size {
            if glyph.width > 0 {
                renderer.atlas.pages[glyph.page_index].frame_last_used = renderer.atlas.frame_index
            }
            return glyph_index
        }
        hash_slot = (hash_slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    return -1
}

atlas_commit_glyph :: proc(renderer: ^Renderer, glyph: Glyph) -> int {
	assert(renderer.atlas.glyph_count < GLYPH_CAPACITY, "atlas_commit_glyph: capacity exceeded")
	glyph_index := renderer.atlas.glyph_count
	renderer.atlas.glyphs[glyph_index] = glyph
	if glyph.width > 0 {
		renderer.atlas.pages[glyph.page_index].glyph_count += 1

		renderer.atlas.pages[glyph.page_index].frame_last_used = renderer.atlas.frame_index
	}
	renderer.atlas.glyph_count += 1
	atlas_index_glyph(renderer, glyph_index)
	return glyph_index
}

atlas_page_fits :: proc(page: ^Atlas_Page, width: int, height: int) -> bool {
	assert(width > 0, "atlas_page_fits: width must be positive")
	assert(height > 0, "atlas_page_fits: height must be positive")

	x := page.cursor_x_px
	y := page.cursor_y_px
	shelf_height_px := page.shelf_height_px
	if x + width + ATLAS_GAP_PX > ATLAS_PAGE_SIZE_PX {
		x = 0
		y += shelf_height_px + ATLAS_GAP_PX
	}
	return y + height + ATLAS_GAP_PX <= ATLAS_PAGE_SIZE_PX
}

atlas_select_page :: proc(renderer: ^Renderer, width: int, height: int) -> (^Atlas_Page, u8) {
	assert(width > 0, "atlas_select_page: width must be positive")
	assert(height > 0, "atlas_select_page: height must be positive")
	// No shelf or eviction can make a glyph larger than an empty page fit.
	if max(width, height) > ATLAS_PAGE_SIZE_PX - ATLAS_GAP_PX {
		return nil, 0
	}

	for _ in 0 ..= ATLAS_PAGE_CAPACITY {
		for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
			page := &renderer.atlas.pages[page_index]
			if atlas_page_fits(page, width, height) {
				if !atlas_page_ensure_pixels(renderer, u8(page_index)) {
					return nil, 0
				}
				if renderer.gpu.device != nil && !atlas_page_ensure_texture(renderer, u8(page_index)) {
					return nil, 0
				}
				return page, u8(page_index)
			}
		}
		if !atlas_evict_page(renderer) {
			break
		}
	}
	return nil, 0
}

atlas_evict_page :: proc(renderer: ^Renderer) -> bool {
	oldest_page_index := -1
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &renderer.atlas.pages[page_index]
		if page.glyph_count == 0 || page.frame_last_used == renderer.atlas.frame_index {
			continue
		}
		if oldest_page_index < 0 || page.frame_last_used < renderer.atlas.pages[oldest_page_index].frame_last_used {
			oldest_page_index = page_index
		}
	}
	if oldest_page_index < 0 {
		return false
	}

	released_glyph_count := atlas_remove_page_glyphs(renderer, u8(oldest_page_index))
	page := &renderer.atlas.pages[oldest_page_index]

	if len(page.pixels) > 0 {
		mem.zero(raw_data(page.pixels), len(page.pixels))
	}
	page.cursor_x_px = 0
	page.cursor_y_px = 0
	page.shelf_height_px = 0
	page.used_height_px = 0
	page.glyph_count = 0

	log_note(
		"SDL_GPU: evicted glyph atlas page", oldest_page_index, "releasing", released_glyph_count, "glyph(s)",
	)
	return true
}

atlas_remove_page_glyphs :: proc(renderer: ^Renderer, page_index: u8) -> int {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY), "atlas_remove_page_glyphs: no such page")
	removed_glyph_count := 0
	write_index := 0
	for read_index in 0 ..< renderer.atlas.glyph_count {
		glyph := renderer.atlas.glyphs[read_index]
		if glyph.width > 0 && glyph.page_index == page_index {
			removed_glyph_count += 1
			continue
		}
		renderer.atlas.glyphs[write_index] = glyph
		write_index += 1
	}
	renderer.atlas.glyph_count = write_index
	renderer.atlas.glyph_hash_slots = {}
	for glyph_index in 0 ..< renderer.atlas.glyph_count {
	    atlas_index_glyph(renderer, glyph_index)
	}
	return removed_glyph_count
}

atlas_reserve_rect :: proc(page: ^Atlas_Page, width: int, height: int) -> (x: int, y: int) {
	assert(width > 0, "atlas_reserve_rect: width must be positive")
	assert(height > 0, "atlas_reserve_rect: height must be positive")

	if page.cursor_x_px + width + ATLAS_GAP_PX > ATLAS_PAGE_SIZE_PX {
		page.cursor_x_px = 0
		page.cursor_y_px += page.shelf_height_px + ATLAS_GAP_PX
		page.shelf_height_px = 0
	}
	assert(page.cursor_y_px + height + ATLAS_GAP_PX <= ATLAS_PAGE_SIZE_PX,
		"atlas_reserve_rect: page was selected without room")

	x = page.cursor_x_px
	y = page.cursor_y_px
	page.cursor_x_px = x + width + ATLAS_GAP_PX
	page.shelf_height_px = max(page.shelf_height_px, height)
	page.used_height_px = max(page.used_height_px, y + height)
	page.dirty = true
	return x, y
}

atlas_add_glyph :: proc(renderer: ^Renderer, fonts: ^Fonts, key: Glyph_Key) -> int {
	if fonts == nil { return -1 }
	for renderer.atlas.glyph_count == GLYPH_CAPACITY {
		if atlas_evict_page(renderer) { continue }
		gpu_report_atlas_full(renderer)
		return -1
	}
	bitmap, ok := font_rasterize(fonts, key, renderer.allocator)
	if !ok { return -1 }
	defer delete(bitmap.pixels, renderer.allocator)
	if bitmap.width == 0 || bitmap.height == 0 { return -1 }
	page, page_index := atlas_select_page(renderer, bitmap.width, bitmap.height)
	if page == nil { gpu_report_atlas_full(renderer); return -1 }
	x, y := atlas_reserve_rect(page, bitmap.width, bitmap.height)
	for row_index in 0 ..< bitmap.height {
		copy(page.pixels[(y + row_index) * ATLAS_PAGE_SIZE_PX + x:],
			bitmap.pixels[row_index * bitmap.width:(row_index + 1) * bitmap.width])
	}
	return atlas_commit_glyph(renderer, {
		font = key.font, font_glyph_index = key.index, pixel_size = key.pixel_size,
		x = u16(x), y = u16(y), width = u16(bitmap.width), height = u16(bitmap.height),
		page_index = page_index,
	})
}
