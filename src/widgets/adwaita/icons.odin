package adwaita

import "core:fmt"
import "core:os"
import "core:strings"
import sati "../.."

// Real GNOME Adwaita Symbolic SVG Icon Loader & Tinting Cache.
// Searches /usr/share/icons/Adwaita/symbolic/<category>/<name>.svg, rasterizes via
// sati.rasterize_svg_document, applies GTK4-style alpha-preserving symbolic tinting,
// and caches handles in a fixed-size table with zero heap leaks.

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

@(private)
SYMBOLIC_DIRS := [?]string{
	"/usr/share/icons/Adwaita/symbolic/actions",
	"/usr/share/icons/Adwaita/symbolic/categories",
	"/usr/share/icons/Adwaita/symbolic/status",
	"/usr/share/icons/Adwaita/symbolic/places",
	"/usr/share/icons/Adwaita/symbolic/devices",
	"/usr/share/icons/Adwaita/symbolic/emblems",
	"/usr/share/icons/Adwaita/symbolic/ui",
	"/usr/share/icons/Adwaita/symbolic/legacy",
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

	// Locate SVG file on disk.
	svg_bytes: []u8
	found := false
	for dir in SYMBOLIC_DIRS {
		path := fmt.tprintf("%s/%s.svg", dir, name)
		if data, err := os.read_entire_file(path, context.temp_allocator); err == nil && len(data) > 0 {
			svg_bytes = data
			found = true
			break
		}
	}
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

	// Store in ring cache.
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

// Render an Adwaita symbolic SVG icon if `icon` ends with "-symbolic" and exists on disk;
// otherwise falls back cleanly to text glyph rendering.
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
		// Never dump raw "-symbolic" icon name strings into layout; draw a clean subtle ring fallback.
		if sati.box({width = sati.fixed(size), height = sati.fixed(size)}, id, ctx) {
			sati.draw_ring({size * 0.5, size * 0.5}, max(size * 0.32, 3), color, 1.5, layer = .Foreground, ctx = ctx)
		}
		return
	}
	text(icon, size >= 24 ? .Title_1 : .Body, color, ctx = ctx)
}
