package adwaita

import "core:strings"
import sati "../.."

// Cross-Platform GNOME Adwaita Symbolic Icon Renderer & Tinting Cache.
// - On desktop Linux: loads real /usr/share/icons/Adwaita/symbolic/<cat>/<name>.svg
//   via sati.rasterize_svg_document with GTK4-style alpha-preserving symbolic tinting.
// - On Windows / Android / WASM (or if an icon isn't installed): draws crisp built-in
//   vector SDF equivalents for standard GNOME symbolic icons with zero filesystem deps.

@(private)
ICON_CACHE_CAP :: 96

@(private)
Icon_Cache_Entry :: struct {
	used:   bool,
	ctx:    ^sati.Context,
	hash:   u64,
	handle: sati.Image_Handle,
}

@(private)
icon_cache: [ICON_CACHE_CAP]Icon_Cache_Entry
@(private)
icon_cache_cursor: int

when ODIN_OS != .Linux {
	@(private)
	read_symbolic_svg_file :: proc(_: string, _ := context.temp_allocator) -> ([]u8, bool) {
		return nil, false
	}
}

@(private)
fnv1a_icon :: proc(name: string, size_px: i32, tint_u32: u32) -> u64 {
	h := u64(14695981039346656037)
	for b in transmute([]u8)name {
		h ~= u64(b)
		h *= 1099511628211
	}
	h ~= u64(size_px)
	h *= 1099511628211
	h ~= u64(tint_u32)
	h *= 1099511628211
	return h
}

@(private)
rgba_to_u32 :: proc(c: sati.RGBA) -> u32 {
	r := u32(clamp(c.r, 0, 1) * 255 + 0.5)
	g := u32(clamp(c.g, 0, 1) * 255 + 0.5)
	b := u32(clamp(c.b, 0, 1) * 255 + 0.5)
	a := u32(clamp(c.a, 0, 1) * 255 + 0.5)
	return (r << 24) | (g << 16) | (b << 8) | a
}

// Destroy all cached symbolic icon handles for ctx (called automatically by clear_theme).
clear_icon_cache :: proc(ctx: ^sati.Context = nil) {
	for &e in icon_cache {
		if e.used && e.ctx == ctx {
			if e.handle != sati.INVALID_IMAGE_HANDLE {
				sati.destroy_image(e.handle, ctx)
			}
			e = {}
		}
	}
}

// Load (or fetch from cache) a tinted Adwaita symbolic SVG icon by name (e.g. "open-menu-symbolic").
load_symbolic_icon :: proc(
	name: string,
	size_px: i32,
	tint: sati.RGBA,
	ctx: ^sati.Context = nil,
) -> sati.Image_Handle {
	if len(name) == 0 || size_px <= 0 {return sati.INVALID_IMAGE_HANDLE}
	tint_u32 := rgba_to_u32(tint)
	key := fnv1a_icon(name, size_px, tint_u32)

	for e in icon_cache {
		if e.used && e.ctx == ctx && e.hash == key {
			return e.handle
		}
	}

	svg_bytes, found := read_symbolic_svg_file(name, context.temp_allocator)
	if !found {
		return sati.INVALID_IMAGE_HANDLE
	}

	pixels := sati.rasterize_svg_document(string(svg_bytes), size_px, size_px, context.temp_allocator)
	if len(pixels) == 0 {
		return sati.INVALID_IMAGE_HANDLE
	}

	// GTK4-style alpha-preserving symbolic tinting: replace RGB with tint.rgb, scale alpha by tint.a.
	tr := u8(clamp(tint.r, 0, 1) * 255 + 0.5)
	tg := u8(clamp(tint.g, 0, 1) * 255 + 0.5)
	tb := u8(clamp(tint.b, 0, 1) * 255 + 0.5)
	ta := clamp(tint.a, 0, 1)
	for i := 0; i + 3 < len(pixels); i += 4 {
		a := pixels[i + 3]
		if a > 0 {
			pixels[i + 0] = tr
			pixels[i + 1] = tg
			pixels[i + 2] = tb
			pixels[i + 3] = u8(f32(a) * ta + 0.5)
		}
	}

	handle := sati.load_image_rgba(pixels, size_px, size_px, false, ctx)
	if handle == sati.INVALID_IMAGE_HANDLE {return handle}

	slot_idx := -1
	for e, i in icon_cache {
		if !e.used {
			slot_idx = i
			break
		}
	}
	if slot_idx < 0 {
		slot_idx = icon_cache_cursor % ICON_CACHE_CAP
		icon_cache_cursor += 1
		if icon_cache[slot_idx].used && icon_cache[slot_idx].handle != sati.INVALID_IMAGE_HANDLE {
			sati.destroy_image(icon_cache[slot_idx].handle, icon_cache[slot_idx].ctx)
		}
	}
	icon_cache[slot_idx] = {used = true, ctx = ctx, hash = key, handle = handle}
	return handle
}

@(private = "file")
draw_vector_symbolic_fallback :: proc(name: string, s: f32, color: sati.RGBA, ctx: ^sati.Context) {
	sw := max(s * 0.11, 1.4)
	c := s * 0.5
	switch name {
	case "go-previous-symbolic", "pan-start-symbolic":
		pts := [3][2]f32{{s * 0.64, s * 0.22}, {s * 0.34, c}, {s * 0.64, s * 0.78}}
		sati.draw_polyline(pts[:], color, sw, ctx = ctx)
	case "go-next-symbolic", "pan-end-symbolic":
		pts := [3][2]f32{{s * 0.36, s * 0.22}, {s * 0.66, c}, {s * 0.36, s * 0.78}}
		sati.draw_polyline(pts[:], color, sw, ctx = ctx)
	case "pan-down-symbolic", "go-down-symbolic":
		pts := [3][2]f32{{s * 0.22, s * 0.36}, {c, s * 0.66}, {s * 0.78, s * 0.36}}
		sati.draw_polyline(pts[:], color, sw, ctx = ctx)
	case "pan-up-symbolic", "go-up-symbolic":
		pts := [3][2]f32{{s * 0.22, s * 0.64}, {c, s * 0.34}, {s * 0.78, s * 0.64}}
		sati.draw_polyline(pts[:], color, sw, ctx = ctx)
	case "window-close-symbolic", "edit-clear-symbolic":
		sati.draw_line({s * 0.25, s * 0.25}, {s * 0.75, s * 0.75}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.75, s * 0.25}, {s * 0.25, s * 0.75}, color, sw, ctx = ctx)
	case "list-add-symbolic", "tab-new-symbolic":
		sati.draw_line({c, s * 0.22}, {c, s * 0.78}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.22, c}, {s * 0.78, c}, color, sw, ctx = ctx)
	case "list-remove-symbolic":
		sati.draw_line({s * 0.22, c}, {s * 0.78, c}, color, sw, ctx = ctx)
	case "open-menu-symbolic":
		sati.draw_line({s * 0.2, s * 0.28}, {s * 0.8, s * 0.28}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.2, c},        {s * 0.8, c},        color, sw, ctx = ctx)
		sati.draw_line({s * 0.2, s * 0.72}, {s * 0.8, s * 0.72}, color, sw, ctx = ctx)
	case "system-search-symbolic", "edit-find-symbolic":
		sati.draw_ring({s * 0.44, s * 0.44}, s * 0.24, color, sw, ctx = ctx)
		sati.draw_line({s * 0.62, s * 0.62}, {s * 0.82, s * 0.82}, color, sw, ctx = ctx)
	case "emblem-ok-symbolic", "object-select-symbolic":
		pts := [3][2]f32{{s * 0.20, s * 0.52}, {s * 0.42, s * 0.74}, {s * 0.80, s * 0.28}}
		sati.draw_polyline(pts[:], color, sw, ctx = ctx)
	case "sidebar-show-symbolic", "dock-left-symbolic":
		sati.draw_line({s * 0.18, s * 0.22}, {s * 0.82, s * 0.22}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.18, s * 0.78}, {s * 0.82, s * 0.78}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.18, s * 0.22}, {s * 0.18, s * 0.78}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.82, s * 0.22}, {s * 0.82, s * 0.78}, color, sw, ctx = ctx)
		sati.draw_line({s * 0.42, s * 0.22}, {s * 0.42, s * 0.78}, color, sw, ctx = ctx)
	case "help-about-symbolic", "dialog-information-symbolic":
		sati.draw_ring({c, c}, s * 0.36, color, sw, ctx = ctx)
		sati.draw_circle({c, s * 0.34}, max(sw * 0.65, 1.2), color, ctx = ctx)
		sati.draw_line({c, s * 0.48}, {c, s * 0.70}, color, sw, ctx = ctx)
	case "view-grid-symbolic":
		r := max(s * 0.11, 1.8)
		sati.draw_circle({s * 0.32, s * 0.32}, r, color, ctx = ctx)
		sati.draw_circle({s * 0.68, s * 0.32}, r, color, ctx = ctx)
		sati.draw_circle({s * 0.32, s * 0.68}, r, color, ctx = ctx)
		sati.draw_circle({s * 0.68, s * 0.68}, r, color, ctx = ctx)
	case:
		sati.draw_ring({c, c}, max(s * 0.32, 3), color, sw, ctx = ctx)
	}
}

// Render an Adwaita symbolic SVG icon if `icon` ends with "-symbolic" and exists on disk;
// falls back cleanly to crisp built-in vector SDF glyphs on Windows/Android/WASM.
draw_icon :: proc(
	icon: string,
	size: f32,
	color: sati.RGBA,
	id: sati.ID = "ico",
	ctx: ^sati.Context = nil,
) {
	if len(icon) == 0 {return}
	if strings.has_suffix(icon, "-symbolic") {
		h := load_symbolic_icon(icon, i32(size * 2), color, ctx)
		if h != sati.INVALID_IMAGE_HANDLE {
			if sati.rich_box({
				width  = sati.fixed(size),
				height = sati.fixed(size),
				image  = h,
			}, id, ctx) {}
			return
		}
		if sati.box({width = sati.fixed(size), height = sati.fixed(size)}, id, ctx) {
			draw_vector_symbolic_fallback(icon, size, color, ctx)
		}
		return
	}
	text(icon, size >= 24 ? .Title_1 : .Body, color, ctx = ctx)
}
