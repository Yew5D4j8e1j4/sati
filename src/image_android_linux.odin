#+build linux:android
package sati

import "core:mem"
import core_img "core:image"
import _ "core:image/png"
import _ "core:image/bmp"
import _ "core:image/qoi"
import _ "core:image/tga"

@(private)
android_image_decode :: proc(path: cstring, linear_premultiply := true) -> Decoded_Image {
	img_obj, err := core_img.load_from_file(string(path), {.alpha_add_if_missing})
	if err != nil || img_obj == nil || img_obj.width <= 0 || img_obj.height <= 0 {
		if img_obj != nil {core_img.destroy(img_obj)}
		log_error("Image: failed to decode file", "core:image decode error", string(path))
		return {}
	}
	defer core_img.destroy(img_obj)
	byte_count := img_obj.width * img_obj.height * IMAGE_BYTES_PER_PIXEL
	raw, alloc_err := mem.alloc(byte_count)
	if alloc_err != nil || raw == nil {
		log_error("Image: out of memory decoding file", "allocation failed", string(path))
		return {}
	}
	dst := ([^]u8)(raw)[:byte_count]
	src := img_obj.pixels[:]
	copy(dst, src[:min(len(src), byte_count)])
	img := Decoded_Image{pixels = ([^]u8)(raw), width = img_obj.width, height = img_obj.height}
	if linear_premultiply {
		image_premultiply_rgba(img)
	}
	return img
}
