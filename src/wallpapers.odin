package main

import "core:fmt"
import sati "../sati"

wallpapers := [?]cstring{
	"assets/wallpapers/wallhaven-6d68wl.jpg",
	"assets/wallpapers/wallhaven-g77jge.jpg",
	"assets/wallpapers/wallhaven-1q82mg.jpg",
}

Wallpaper_Viewer :: struct {
	index:   int,
	mipmaps: bool,
	zoom:    f32,
	focus:   [2]f32,
}
view := Wallpaper_Viewer{zoom = 1.5, focus = {0.5, 0.5}}

draw_wallpaper_viewer :: proc() {
	sati.box({layout_direction = .TopToBottom, child_gap = 8})
	{
		sati.box({layout_direction = .LeftToRight, child_gap = 6})
		control := sati.button_config_default
		control.width = sati.fixed(116)
		control.height = sati.fixed(32)
		if sati.button("Next image", control) {
			view.index = (view.index + 1) % len(wallpapers)
			view.focus = {0.5, 0.5}
		}
		label := view.mipmaps ? "Mips: on" : "Mips: off"
		if sati.button(label, control) {
			view.mipmaps = !view.mipmaps
		}
		control.width = sati.fixed(72)
		if sati.button("-", control) { view.zoom = max(1, view.zoom / 1.25) }
		if sati.button("+", control) { view.zoom = min(16, view.zoom * 1.25) }
		if sati.button("Fit", control) {
			view.zoom = 1
			view.focus = {0.5, 0.5}
		}
	}

	path := wallpapers[view.index]
	style := sati.Text_Config{color = FONT_COLOR, font_size = 16}
	image := sati.load_image(path, mipmaps = view.mipmaps)
	switch sati.image_status(image) {
	case .Invalid, .Failed:
		sati.text(fmt.tprintf("Couldn't load %s", path), style)
		return
	case .Loading:
		sati.text("Loading wallpaper…", style)
		{sati.box({width = 560, height = 240, color = {22, 24, 44, 255}, corner_radius = 8})}
		return
	case .Ready:
	}
	width, height := sati.image_size(image)
	fit := min(560 / width, 240 / height)
	size := [2]f32{width, height} * fit
	id :: "wallpaper.preview"
	sati.focusable(id)
	delta := sati.pointer_drag_delta(id)
	if view.zoom > 1 {
		// The viewport matches the image's aspect ratio. At this zoom its
		// hidden extent on each axis is size * (zoom - 1) layout units.
		pan := delta / (size * (view.zoom - 1))
		view.focus = {clamp(view.focus.x - pan.x, 0, 1), clamp(view.focus.y - pan.y, 0, 1)}
	}
	sati.text(fmt.tprintf("%s   %.2fx   |   Drag to pan", path, view.zoom), style)
	{
		sati.box({
			width = sati.fixed(size.x), height = sati.fixed(size.y),
			image = image, image_fit = .Cover, image_zoom = view.zoom, image_focus = view.focus,
		}, id)
	}
}
