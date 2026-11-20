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
explicit_edges :: proc(t: ^testing.T) {
	padding := Padding{left = 2, bottom = 4}
	element := clay_element({padding = padding})
	testing.expect(t, element.layout.padding == padding)
	testing.expect(t, element.cornerRadius == Corner_Radius{})
	testing.expect(t, element.border.width == Clay_Border_Width{})
}
