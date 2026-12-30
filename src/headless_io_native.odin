#+build !js
package sati

import "core:fmt"
import "core:os"

// Dump the last rendered headless framebuffer to a binary PPM (P6) image file for visual inspection.
headless_save_ppm :: proc(path: string, ctx: ^Context = nil) -> bool {
	pix, w, h, ok := headless_pixels(ctx)
	if !ok || w == 0 || h == 0 {return false}
	hdr := fmt.tprintf("P6\n%d %d\n255\n", w, h)
	rgb := make([]u8, len(hdr) + int(w) * int(h) * 3, context.temp_allocator)
	copy(rgb[:len(hdr)], transmute([]u8)hdr)
	dst := len(hdr)
	for i := 0; i < int(w) * int(h); i += 1 {
		rgb[dst + 0] = pix[i * 4 + 0]
		rgb[dst + 1] = pix[i * 4 + 1]
		rgb[dst + 2] = pix[i * 4 + 2]
		dst += 3
	}
	return os.write_entire_file(path, rgb) == nil
}
