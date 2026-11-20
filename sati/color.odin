package sati

import "core:math"

// Paint colors use sRGB 0..255. Overlay coefficients and GPU blending use linear light.
srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 { return encoded / 12.92 }
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}
