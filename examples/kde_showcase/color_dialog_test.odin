package main

import "core:testing"

@(test)
color_html_formats :: proc(t: ^testing.T) {
	for entry in ([?]struct {input: string, rgb: [3]int}{
		{"#abc", {170, 187, 204}},
		{"aBc", {170, 187, 204}},
		{"#949699", {148, 150, 153}},
		{"00ff80", {0, 255, 128}},
	}) {
		rgb, valid := color_parse_hex(entry.input)
		testing.expect(t, valid && rgb == entry.rgb, entry.input)
	}
	for input in ([?]string{"", "#", "#ab", "abcd", "abcdef0", "#zzz"}) {
		_, valid := color_parse_hex(input)
		testing.expect(t, !valid, input)
	}
}
