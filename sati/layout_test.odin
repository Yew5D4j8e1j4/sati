package sati

import "core:testing"

@(test)
uniform_edges :: proc(t: ^testing.T) {
	element := clay_element({padding = all(8), corner_radius = all(2.5), border = {width = all(3)}})
	testing.expect(t, element.layout.padding == padding_all(8))
	testing.expect(t, element.cornerRadius == corner_radius_all(2.5))
	testing.expect(t, element.border.width == Clay_Border_Width{3, 3, 3, 3, 3})
	border := Border{width = all(1.5)}
	testing.expect(t, resolve_edges(border.width) == border_width_all(1.5))
}

@(test)
proportional_image_sizing :: proc(t: ^testing.T) {
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) { return }
	defer deinit(&ui)
	images := &get_state(&ui).images
	image := images_acquire(images, "test-image")
	image.width, image.height = 400, 100
	testing.expect(t, image_sizing(image, 120, 160, ui = &ui) == sizing(fixed(120), fixed(30)))
	testing.expect(t, image_sizing(image, 120, 160, height_min = 40, ui = &ui) == sizing(fixed(160), fixed(40)))
	image.width, image.height = 50, 200
	testing.expect(t, image_sizing(image, 120, 160, width_min = 80, ui = &ui) == sizing(fixed(80), fixed(320)))
	testing.expect(t, image_sizing(nil, 120, 160, ui = &ui) == sizing(fixed(120), fixed(160)))
}

@(test)
direct_sizing_axes :: proc(t: ^testing.T) {
	box := Box_Config{width = grow(20, 100), height = percent(0.5)}
	testing.expect(t, box.sizing == sizing(grow(20, 100), percent(0.5)))
	box.sizing = sizing(fit(max = 80), fixed(0))
	testing.expect(t, box.width == fit(max = 80))
	testing.expect(t, box.height == fixed(0))
}

@(test)
explicit_edges :: proc(t: ^testing.T) {
	padding := Padding{left = 2, bottom = 4}
	element := clay_element({padding = padding})
	testing.expect(t, element.layout.padding == padding)
	testing.expect(t, element.cornerRadius == Corner_Radius{})
	testing.expect(t, element.border.width == Clay_Border_Width{})
}
