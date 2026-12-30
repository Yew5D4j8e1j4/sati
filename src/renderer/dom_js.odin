#+build js
package renderer

// ============================================================================
// HTML + CSS Keyed DOM Renderer Backend (JS/WASM)
// ============================================================================

foreign import sati_web_dom "sati_web"

@(private)
foreign sati_web_dom {
	@(link_name = "dom_set_active")
	js_dom_set_active :: proc "contextless" (enabled: i32) ---
	@(link_name = "dom_begin_frame")
	js_dom_begin_frame :: proc "contextless" (w, h, cr, cg, cb, ca: f32) ---
	@(link_name = "dom_rect")
	js_dom_rect :: proc "contextless" (
		x, y, w, h: f32,
		tl, tr, br, bl: f32,
		r, g, b, a: f32,
		grad_kind, grad_count: i32,
		angle_deg: f32,
		stops_ptr: rawptr,
	) ---
	@(link_name = "dom_border")
	js_dom_border :: proc "contextless" (
		x, y, w, h: f32,
		tl, tr, br, bl: f32,
		blw, btw, brw, bbw: f32,
		r, g, b, a: f32,
	) ---
	@(link_name = "dom_shadow")
	js_dom_shadow :: proc "contextless" (
		x, y, w, h: f32,
		tl, tr, br, bl: f32,
		ox, oy, blur, spread: f32,
		inset: i32,
		r, g, b, a: f32,
	) ---
	@(link_name = "dom_text")
	js_dom_text :: proc "contextless" (
		x, y, w, h: f32,
		font_size: f32,
		r, g, b, a: f32,
		text_ptr: rawptr, text_len: i32,
	) ---
	@(link_name = "dom_line")
	js_dom_line :: proc "contextless" (x0, y0, x1, y1, thickness, r, g, b, a: f32) ---
	@(link_name = "dom_polyline")
	js_dom_polyline :: proc "contextless" (pts_ptr: rawptr, count: i32, thickness, r, g, b, a: f32) ---
	@(link_name = "dom_circle")
	js_dom_circle :: proc "contextless" (cx, cy, rad, r, g, b, a: f32) ---
	@(link_name = "dom_end_frame")
	js_dom_end_frame :: proc "contextless" () ---
}

DOM_Backend_Surface :: struct {
	initialized: bool,
}

dom_surface_init :: proc(s: ^DOM_Backend_Surface) -> bool {
	if s == nil {return false}
	s.initialized = true
	js_dom_set_active(1)
	return true
}

dom_surface_destroy :: proc(s: ^DOM_Backend_Surface) {
	if s == nil {return}
	if s.initialized {
		js_dom_set_active(0)
	}
	s.initialized = false
}

dom_surface_render :: proc(s: ^DOM_Backend_Surface, frame: ^Paint_Frame) -> Render_Result {
	if s == nil || !s.initialized || frame == nil {return .Failed}
	cc := frame.clear_color
	js_dom_begin_frame(frame.viewport.x, frame.viewport.y, cc[0], cc[1], cc[2], cc[3])

	for cmd in frame.commands {
		b := cmd.bounds
		cr := cmd.radii

		#partial switch d in cmd.data {
		case Paint_Rect:
			ins := d.inset
			x := b.x + ins
			y := b.y + ins
			w := max(b.width - ins * 2, 0)
			h := max(b.height - ins * 2, 0)
			if d.fill.gradient > 0 && int(d.fill.gradient) <= len(frame.gradients) {
				g := frame.gradients[d.fill.gradient - 1]
				gk: i32 = 0
				switch g.value.kind {
				case .None:   gk = 0
				case .Linear: gk = 1
				case .Radial: gk = 2
				case .Sweep:  gk = 3
				}
				stops: [GRADIENT_STOP_MAX * 5]f32
				cnt := min(int(g.value.count), GRADIENT_STOP_MAX)
				for i in 0 ..< cnt {
					st := g.value.stops[i]
					o := i * 5
					stops[o + 0] = st.color[0]
					stops[o + 1] = st.color[1]
					stops[o + 2] = st.color[2]
					stops[o + 3] = st.color[3]
					stops[o + 4] = st.offset
				}
				js_dom_rect(
					x, y, w, h,
					cr.top_left, cr.top_right, cr.bottom_right, cr.bottom_left,
					0, 0, 0, 0,
					gk, i32(cnt), g.value.angle_degrees, raw_data(&stops),
				)
			} else {
				c := d.fill.solid
				js_dom_rect(
					x, y, w, h,
					cr.top_left, cr.top_right, cr.bottom_right, cr.bottom_left,
					c[0], c[1], c[2], c[3],
					0, 0, 0, nil,
				)
			}

		case Paint_Border:
			ins := d.inset
			c := d.color.solid
			js_dom_border(
				b.x + ins, b.y + ins, max(b.width - ins * 2, 0), max(b.height - ins * 2, 0),
				cr.top_left, cr.top_right, cr.bottom_right, cr.bottom_left,
				d.width.left, d.width.top, d.width.right, d.width.bottom,
				c[0], c[1], c[2], c[3],
			)

		case Paint_Shadow:
			c := d.color.solid
			js_dom_shadow(
				b.x, b.y, b.width, b.height,
				cr.top_left, cr.top_right, cr.bottom_right, cr.bottom_left,
				d.offset.x, d.offset.y, d.blur, d.spread,
				d.inset ? 1 : 0,
				c[0], c[1], c[2], c[3],
			)

		case Paint_Text:
			if len(d.text) > 0 {
				c := d.color.solid
				fs := d.font_size > 0 ? f32(d.font_size) : f32(16)
				js_dom_text(
					b.x, b.y, b.width, b.height,
					fs,
					c[0], c[1], c[2], c[3],
					raw_data(d.text), i32(len(d.text)),
				)
			}

		case Paint_Line:
			c := d.color.solid
			js_dom_line(d.a.x, d.a.y, d.b.x, d.b.y, max(d.thickness, 1), c[0], c[1], c[2], c[3])

		case Paint_Polyline:
			start := int(d.start)
			end := min(len(frame.polyline_points), start + int(d.count))
			if end - start >= 2 {
				c := d.color.solid
				pts := frame.polyline_points[start:end]
				js_dom_polyline(raw_data(pts), i32(len(pts)), max(d.thickness, 1), c[0], c[1], c[2], c[3])
			}

		case Paint_Circle:
			c := d.color.solid
			js_dom_circle(d.center.x, d.center.y, d.radius, c[0], c[1], c[2], c[3])
		}
	}

	js_dom_end_frame()
	return .Presented
}
