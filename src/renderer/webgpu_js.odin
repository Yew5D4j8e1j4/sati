#+build js
package renderer

import "core:math"
import "core:mem"

// ============================================================================
// WebGPU Compute Renderer Backend (JS/WASM, iGPU low-power by default)
// ============================================================================

foreign import sati_webgpu "sati_web"

@(private)
foreign sati_webgpu {
	@(link_name = "wgpu_is_ready")
	js_wgpu_is_ready :: proc "contextless" () -> i32 ---
	@(link_name = "wgpu_upload_glyph")
	js_wgpu_upload_glyph :: proc "contextless" (x, y, w, h: i32, pixels_ptr: rawptr) ---
	@(link_name = "wgpu_present_frame")
	js_wgpu_present_frame :: proc "contextless" (
		cmds_ptr: rawptr, cmd_count: i32,
		aux_ptr: rawptr, aux_count: i32,
		w, h: i32,
		cr, cg, cb, ca: f32,
	) -> i32 ---
}

@(private = "file")
WGPU_CMD_RECT     :: u32(0)
@(private = "file")
WGPU_CMD_BORDER   :: u32(1)
@(private = "file")
WGPU_CMD_SHADOW   :: u32(2)
@(private = "file")
WGPU_CMD_GLYPH    :: u32(3)
@(private = "file")
WGPU_CMD_LINE     :: u32(4)
@(private = "file")
WGPU_CMD_CIRCLE   :: u32(5)
@(private = "file")
WGPU_CMD_RING     :: u32(6)
@(private = "file")
WGPU_CMD_DIAMOND  :: u32(8)

@(private = "file")
WGPU_FLAG_GRADIENT :: u32(1 << 0)

@(private = "file")
WGPU_ATLAS_SIZE :: i32(2048)

WGPU_Command :: struct {
	bbox: [4]f32,
	meta: [4]u32, // kind, flags, clip_off, aux_off
	p0:   [4]f32,
	p1:   [4]f32,
}

WGPU_Glyph_Slot :: struct {
	x, y, w, h: i32,
	valid:      bool,
}

WGPU_Backend_Surface :: struct {
	allocator:    mem.Allocator,
	cmds:         [dynamic]WGPU_Command,
	aux:          [dynamic][4]f32,
	glyphs:       map[Glyph_Key]WGPU_Glyph_Slot,
	glyph_scratch:[dynamic]u8,
	atlas_x:      i32,
	atlas_y:      i32,
	atlas_row_h:  i32,
	initialized:  bool,
}

wgpu_is_available :: proc() -> bool {
	return js_wgpu_is_ready() != 0
}

wgpu_surface_init :: proc(s: ^WGPU_Backend_Surface, allocator: mem.Allocator) -> bool {
	if s == nil || !wgpu_is_available() {return false}
	s^ = {
		allocator   = allocator,
		initialized = true,
	}
	s.cmds = make([dynamic]WGPU_Command, 0, 512, allocator)
	s.aux = make([dynamic][4]f32, 0, 512, allocator)
	s.glyphs = make(map[Glyph_Key]WGPU_Glyph_Slot, 256, allocator)
	s.glyph_scratch = make([dynamic]u8, 0, 4096, allocator)
	return true
}

wgpu_surface_destroy :: proc(s: ^WGPU_Backend_Surface) {
	if s == nil {return}
	delete(s.cmds)
	delete(s.aux)
	delete(s.glyphs)
	delete(s.glyph_scratch)
	s^ = {}
}

@(private = "file")
wgpu_pack_fill :: proc(s: ^WGPU_Backend_Surface, frame: ^Paint_Frame, color: Paint_Color, scale: f32) -> (p0: [4]f32, flags: u32) {
	if color.gradient > 0 && int(color.gradient) <= len(frame.gradients) {
		g := frame.gradients[color.gradient - 1]
		off := u32(len(s.aux))
		kind_f: f32 = 0
		switch g.value.kind {
		case .None:   kind_f = 0
		case .Linear: kind_f = 1
		case .Radial: kind_f = 2
		case .Sweep:  kind_f = 3
		}
		angle_rad := g.value.angle_degrees * (math.PI / 180.0)
		append(&s.aux, [4]f32{kind_f, f32(g.value.count), angle_rad, 0})
		append(&s.aux, [4]f32{g.bounds.x * scale, g.bounds.y * scale, g.bounds.width * scale, g.bounds.height * scale})
		offs: [4]f32
		for i in 0 ..< GRADIENT_STOP_MAX {
			st := g.value.stops[i]
			append(&s.aux, st.color)
			offs[i] = st.offset
		}
		append(&s.aux, offs)
		return [4]f32{f32(off), 0, 0, 0}, WGPU_FLAG_GRADIENT
	}
	return color.solid, 0
}

@(private = "file")
wgpu_glyph_slot :: proc(s: ^WGPU_Backend_Surface, key: Glyph_Key, rasterizer: Glyph_Rasterizer) -> (WGPU_Glyph_Slot, bool) {
	if existing, ok := s.glyphs[key]; ok {
		return existing, existing.valid
	}
	if rasterizer.rasterize == nil {return {}, false}
	clear(&s.glyph_scratch)
	bmp, ok := rasterizer.rasterize(rasterizer.data, key, &s.glyph_scratch)
	if !ok || bmp.width <= 0 || bmp.height <= 0 || len(bmp.pixels) < bmp.width * bmp.height {
		s.glyphs[key] = {valid = false}
		return {}, false
	}
	gw := i32(bmp.width)
	gh := i32(bmp.height)
	if s.atlas_x + gw + 1 > WGPU_ATLAS_SIZE {
		s.atlas_x = 0
		s.atlas_y += s.atlas_row_h + 1
		s.atlas_row_h = 0
	}
	if s.atlas_y + gh + 1 > WGPU_ATLAS_SIZE {
		// Atlas full: reset cleanly.
		clear(&s.glyphs)
		s.atlas_x = 0
		s.atlas_y = 0
		s.atlas_row_h = 0
	}
	slot := WGPU_Glyph_Slot{x = s.atlas_x, y = s.atlas_y, w = gw, h = gh, valid = true}
	s.atlas_x += gw + 1
	s.atlas_row_h = max(s.atlas_row_h, gh)
	js_wgpu_upload_glyph(slot.x, slot.y, slot.w, slot.h, raw_data(bmp.pixels))
	s.glyphs[key] = slot
	return slot, true
}

wgpu_surface_render :: proc(
	s: ^WGPU_Backend_Surface,
	frame: ^Paint_Frame,
	rasterizer: Glyph_Rasterizer,
) -> Render_Result {
	if s == nil || !s.initialized || frame == nil {return .Failed}
	scale := frame.pixel_density > 0 ? frame.pixel_density : f32(1)
	w := max(i32(math.round(frame.viewport.x * scale)), 1)
	h := max(i32(math.round(frame.viewport.y * scale)), 1)

	clear(&s.cmds)
	clear(&s.aux)

	for cmd in frame.commands {
		clip_off: u32 = 0xFFFFFFFF
		if cmd.clip.right > cmd.clip.left && cmd.clip.bottom > cmd.clip.top {
			clip_off = u32(len(s.aux))
			append(&s.aux, [4]f32{cmd.clip.left * scale, cmd.clip.top * scale, cmd.clip.right * scale, cmd.clip.bottom * scale})
		}
		x0 := cmd.bounds.x * scale
		y0 := cmd.bounds.y * scale
		x1 := (cmd.bounds.x + cmd.bounds.width) * scale
		y1 := (cmd.bounds.y + cmd.bounds.height) * scale
		cr := [4]f32{
			cmd.radii.top_left * scale,
			cmd.radii.top_right * scale,
			cmd.radii.bottom_right * scale,
			cmd.radii.bottom_left * scale,
		}

		#partial switch d in cmd.data {
		case Paint_Rect:
			p0, flags := wgpu_pack_fill(s, frame, d.fill, scale)
			ins := d.inset * scale
			append(&s.cmds, WGPU_Command{
				bbox = {x0 + ins, y0 + ins, x1 - ins, y1 - ins},
				meta = {WGPU_CMD_RECT, flags, clip_off, 0},
				p0   = p0,
				p1   = cr,
			})

		case Paint_Border:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			aux_off := u32(len(s.aux))
			append(&s.aux, [4]f32{d.width.left * scale, d.width.top * scale, d.width.right * scale, d.width.bottom * scale})
			ins := d.inset * scale
			append(&s.cmds, WGPU_Command{
				bbox = {x0 + ins, y0 + ins, x1 - ins, y1 - ins},
				meta = {WGPU_CMD_BORDER, flags, clip_off, aux_off},
				p0   = p0,
				p1   = cr,
			})

		case Paint_Shadow:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			blur := max(d.blur * scale, 1)
			spread := d.spread * scale
			ox := d.offset.x * scale
			oy := d.offset.y * scale
			bx0 := x0 + ox - spread
			by0 := y0 + oy - spread
			bx1 := x1 + ox + spread
			by1 := y1 + oy + spread
			aux_off := u32(len(s.aux))
			append(&s.aux, [4]f32{bx0, by0, bx1, by1})
			append(&s.aux, [4]f32{blur, spread, 0, 0})
			pad := blur * 1.5
			append(&s.cmds, WGPU_Command{
				bbox = {bx0 - pad, by0 - pad, bx1 + pad, by1 + pad},
				meta = {WGPU_CMD_SHADOW, flags, clip_off, aux_off},
				p0   = p0,
				p1   = cr,
			})

		case Paint_Text:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			for g in d.glyphs {
				slot, ok := wgpu_glyph_slot(s, g.key, rasterizer)
				if !ok {continue}
				gx0 := (cmd.bounds.x + g.bounds.x) * scale
				gy0 := (cmd.bounds.y + g.bounds.y) * scale
				gx1 := gx0 + f32(slot.w)
				gy1 := gy0 + f32(slot.h)
				g_p0 := p0
				g_flags := flags
				if ink, has_ink := g.ink.?; has_ink {
					g_p0 = ink
					g_flags = 0
				}
				append(&s.cmds, WGPU_Command{
					bbox = {gx0, gy0, gx1, gy1},
					meta = {WGPU_CMD_GLYPH, g_flags, clip_off, 0},
					p0   = g_p0,
					p1   = {f32(slot.x), f32(slot.y), f32(slot.x + slot.w), f32(slot.y + slot.h)},
				})
			}

		case Paint_Line:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			ax := d.a.x * scale; ay := d.a.y * scale
			bx := d.b.x * scale; by := d.b.y * scale
			lw := max(d.thickness * scale, 1)
			aux_off := u32(len(s.aux))
			append(&s.aux, [4]f32{lw, 0, 0, 0})
			append(&s.cmds, WGPU_Command{
				bbox = {min(ax, bx) - lw, min(ay, by) - lw, max(ax, bx) + lw, max(ay, by) + lw},
				meta = {WGPU_CMD_LINE, flags, clip_off, aux_off},
				p0   = p0,
				p1   = {ax, ay, bx, by},
			})

		case Paint_Circle:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			cx := d.center.x * scale; cy := d.center.y * scale; r := d.radius * scale
			append(&s.cmds, WGPU_Command{
				bbox = {cx - r - 1, cy - r - 1, cx + r + 1, cy + r + 1},
				meta = {WGPU_CMD_CIRCLE, flags, clip_off, 0},
				p0   = p0,
				p1   = {cx, cy, r, 0},
			})

		case Paint_Ring:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			cx := d.center.x * scale; cy := d.center.y * scale
			r := d.radius * scale; th := max(d.thickness * scale, 1)
			append(&s.cmds, WGPU_Command{
				bbox = {cx - r - th, cy - r - th, cx + r + th, cy + r + th},
				meta = {WGPU_CMD_RING, flags, clip_off, 0},
				p0   = p0,
				p1   = {cx, cy, r, th},
			})

		case Paint_Diamond:
			p0, flags := wgpu_pack_fill(s, frame, d.color, scale)
			append(&s.cmds, WGPU_Command{
				bbox = {x0, y0, x1, y1},
				meta = {WGPU_CMD_DIAMOND, flags, clip_off, 0},
				p0   = p0,
				p1   = {},
			})
		}
	}

	c_ptr := len(s.cmds) > 0 ? raw_data(s.cmds) : nil
	a_ptr := len(s.aux) > 0 ? raw_data(s.aux) : nil
	cc := frame.clear_color
	ok := js_wgpu_present_frame(c_ptr, i32(len(s.cmds)), a_ptr, i32(len(s.aux)), w, h, cc[0], cc[1], cc[2], cc[3]) != 0
	return ok ? .Presented : .Failed
}
