package material

import "core:math"
import sati "../src"

// Material Design 3 HCT (Hue, Chroma, Tone) color space and dynamic tonal palette engine.
// Implements Google's CAM16 + CIE L* (D65) viewing conditions so a single seed color generates
// perceptually uniform light and dark M3 color schemes.

HCT :: struct {
	hue:    f64, // CAM16 hue in [0, 360)
	chroma: f64, // CAM16 chroma >= 0
	tone:   f64, // CIE L* lightness in [0, 100]
}

Tonal_Palette :: struct {
	hue:    f64,
	chroma: f64,
}

Scheme_Variant :: enum u8 {
	Tonal_Spot, // M3 default dynamic scheme
	Neutral,
	Vibrant,
	Monochrome,
	Fidelity,
}

// D65 white point (CIE 1931 2-degree standard observer, Y = 100).
@(private)
WHITE_POINT_D65 :: [3]f64{95.047, 100.0, 108.883}

// Standard sRGB <-> XYZ (D65) matrices (Y in 0..100).
@(private)
SRGB_TO_XYZ :: [3][3]f64{
	{0.41233895, 0.35762064, 0.18051042},
	{0.2126,     0.7152,     0.0722},
	{0.01932141, 0.11916382, 0.95034478},
}

@(private)
XYZ_TO_SRGB :: [3][3]f64{
	{ 3.2413774792388685, -1.5376652402851851, -0.49885366846268053},
	{-0.9691452513005321,  1.8758853451067872,  0.04156585616912061},
	{ 0.05562093689691305, -0.20395524564742123, 1.0571799111220335},
}

// CAM16 M16 chromatic adaptation matrix and its inverse.
@(private)
XYZ_TO_CAM16RGB :: [3][3]f64{
	{ 0.401288, 0.650173, -0.051461},
	{-0.250268, 1.204414,  0.045854},
	{-0.002079, 0.048952,  0.953127},
}

@(private)
CAM16RGB_TO_XYZ :: [3][3]f64{
	{ 1.86206786, -1.01125463,  0.14918677},
	{ 0.38752654,  0.62144744, -0.00897398},
	{-0.01584150, -0.03412294,  1.04996444},
}

// Precomputed CAM16 default viewing conditions (D65, adapting Y = 11.725677948856951, bg L* = 50, surround = 2.0).
@(private)
CAM16_Viewing :: struct {
	aw:    f64,
	nbb:   f64,
	ncb:   f64,
	c:     f64,
	nc:    f64,
	n:     f64,
	rgb_d: [3]f64,
	fl:    f64,
	fl_rt: f64,
	z:     f64,
}

@(private)
cam16_default_viewing :: proc() -> CAM16_Viewing {
	adapting_lum := (200.0 / math.PI) * y_from_lstar(50.0) / 100.0
	bg_lstar := 50.0
	surround := 2.0
	f := 0.8 + surround / 10.0
	c := 0.69 // lerp(0.59, 0.69, (f - 0.9) * 10) for f = 1.0
	nc := f

	xyz := WHITE_POINT_D65
	r_w := xyz[0] * XYZ_TO_CAM16RGB[0][0] + xyz[1] * XYZ_TO_CAM16RGB[0][1] + xyz[2] * XYZ_TO_CAM16RGB[0][2]
	g_w := xyz[0] * XYZ_TO_CAM16RGB[1][0] + xyz[1] * XYZ_TO_CAM16RGB[1][1] + xyz[2] * XYZ_TO_CAM16RGB[1][2]
	b_w := xyz[0] * XYZ_TO_CAM16RGB[2][0] + xyz[1] * XYZ_TO_CAM16RGB[2][1] + xyz[2] * XYZ_TO_CAM16RGB[2][2]

	d := f * (1.0 - (1.0 / 3.6) * math.exp((-adapting_lum - 42.0) / 92.0))
	d = clamp(d, 0.0, 1.0)
	rgb_d := [3]f64{
		d * (100.0 / r_w) + 1.0 - d,
		d * (100.0 / g_w) + 1.0 - d,
		d * (100.0 / b_w) + 1.0 - d,
	}

	k := 1.0 / (5.0 * adapting_lum + 1.0)
	k4 := k * k * k * k
	k4_f := 1.0 - k4
	fl := k4 * adapting_lum + 0.1 * k4_f * k4_f * math.pow(5.0 * adapting_lum, 1.0 / 3.0)
	n := y_from_lstar(bg_lstar) / WHITE_POINT_D65[1]
	z := 1.48 + math.sqrt(n)
	nbb := 0.725 / math.pow(n, 0.2)
	ncb := nbb

	rgb_a_factors := [3]f64{
		math.pow(fl * rgb_d[0] * r_w / 100.0, 0.42),
		math.pow(fl * rgb_d[1] * g_w / 100.0, 0.42),
		math.pow(fl * rgb_d[2] * b_w / 100.0, 0.42),
	}
	rgb_a := [3]f64{
		(400.0 * rgb_a_factors[0]) / (rgb_a_factors[0] + 27.13),
		(400.0 * rgb_a_factors[1]) / (rgb_a_factors[1] + 27.13),
		(400.0 * rgb_a_factors[2]) / (rgb_a_factors[2] + 27.13),
	}
	aw := (2.0 * rgb_a[0] + rgb_a[1] + 0.05 * rgb_a[2]) * nbb
	return CAM16_Viewing{
		aw    = aw,
		nbb   = nbb,
		ncb   = ncb,
		c     = c,
		nc    = nc,
		n     = n,
		rgb_d = rgb_d,
		fl    = fl,
		fl_rt = math.pow(fl, 0.25),
		z     = z,
	}
}

@(private)
sanitize_degrees :: proc(deg: f64) -> f64 {
	d := math.mod(deg, 360.0)
	if d < 0 {d += 360.0}
	return d
}

@(private)
srgb_channel_to_linear :: proc(v: f64) -> f64 {
	c := clamp(v, 0.0, 1.0)
	if c <= 0.040449936 {
		return c / 12.92 * 100.0
	}
	return math.pow((c + 0.055) / 1.055, 2.4) * 100.0
}

@(private)
linear_channel_to_srgb :: proc(v: f64) -> f64 {
	c := clamp(v / 100.0, 0.0, 1.0)
	if c <= 0.0031308 {
		return c * 12.92
	}
	return 1.055 * math.pow(c, 1.0 / 2.4) - 0.055
}

@(private)
lab_f :: proc(t: f64) -> f64 {
	e :: 216.0 / 24389.0
	kappa :: 24389.0 / 27.0
	if t > e {
		return math.pow(t, 1.0 / 3.0)
	}
	return (kappa * t + 16.0) / 116.0
}

@(private)
lab_inv_f :: proc(ft: f64) -> f64 {
	e :: 216.0 / 24389.0
	kappa :: 24389.0 / 27.0
	ft3 := ft * ft * ft
	if ft3 > e {return ft3}
	return (116.0 * ft - 16.0) / kappa
}

y_from_lstar :: proc(lstar: f64) -> f64 {
	return 100.0 * lab_inv_f((lstar + 16.0) / 116.0)
}

lstar_from_y :: proc(y: f64) -> f64 {
	return 116.0 * lab_f(y / 100.0) - 16.0
}

@(private)
mat3_mul :: proc(m: [3][3]f64, v: [3]f64) -> [3]f64 {
	return {
		m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
		m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
		m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
	}
}

// Convert an sRGB sati.RGBA into HCT (Hue, Chroma, Tone).
hct_from_rgba :: proc(color: sati.RGBA) -> HCT {
	lin := [3]f64{
		srgb_channel_to_linear(f64(color.r)),
		srgb_channel_to_linear(f64(color.g)),
		srgb_channel_to_linear(f64(color.b)),
	}
	xyz := mat3_mul(SRGB_TO_XYZ, lin)
	tone := clamp(lstar_from_y(xyz[1]), 0.0, 100.0)

	vc := cam16_default_viewing()
	rgb_t := mat3_mul(XYZ_TO_CAM16RGB, xyz)
	rgb_d := [3]f64{vc.rgb_d[0] * rgb_t[0], vc.rgb_d[1] * rgb_t[1], vc.rgb_d[2] * rgb_t[2]}

	af := [3]f64{
		math.pow(vc.fl * abs(rgb_d[0]) / 100.0, 0.42),
		math.pow(vc.fl * abs(rgb_d[1]) / 100.0, 0.42),
		math.pow(vc.fl * abs(rgb_d[2]) / 100.0, 0.42),
	}
	rgb_a := [3]f64{
		math.copy_sign(400.0 * af[0] / (af[0] + 27.13), rgb_d[0]),
		math.copy_sign(400.0 * af[1] / (af[1] + 27.13), rgb_d[1]),
		math.copy_sign(400.0 * af[2] / (af[2] + 27.13), rgb_d[2]),
	}

	a := (11.0 * rgb_a[0] - 12.0 * rgb_a[1] + rgb_a[2]) / 11.0
	b := (rgb_a[0] + rgb_a[1] - 2.0 * rgb_a[2]) / 9.0
	u := (20.0 * rgb_a[0] + 20.0 * rgb_a[1] + 21.0 * rgb_a[2]) / 20.0
	p2 := (40.0 * rgb_a[0] + 20.0 * rgb_a[1] + rgb_a[2]) / 20.0

	atan_deg := math.atan2(b, a) * (180.0 / math.PI)
	hue := sanitize_degrees(atan_deg)
	hue_rad := hue * (math.PI / 180.0)

	ac := p2 * vc.nbb
	j := 100.0 * math.pow(max(ac / vc.aw, 0.0), vc.c * vc.z)
	hue_prime := hue < 20.14 ? hue + 360.0 : hue
	e_hue := 0.25 * (math.cos(hue_prime * (math.PI / 180.0) + 2.0) + 3.8)
	p1 := (50000.0 / 13.0) * e_hue * vc.nc * vc.ncb
	t := (p1 * math.hypot(a, b)) / (u + 0.305)
	alpha := math.pow(max(t, 0.0), 0.9) * math.pow(1.64 - math.pow(0.29, vc.n), 0.73)
	chroma := alpha * math.sqrt(j / 100.0)
	_ = hue_rad
	return HCT{hue = hue, chroma = chroma, tone = tone}
}

// Inverse CAM16 (J, C, h) -> linear sRGB [0..100] and XYZ luminance Y.
@(private)
cam16_jch_to_linear_srgb :: proc(j, c, hue: f64, vc: CAM16_Viewing) -> (lin: [3]f64, y: f64) {
	if j <= 0.0 {return {0, 0, 0}, 0}
	alpha := c / math.sqrt(j / 100.0)
	t := math.pow(alpha / math.pow(1.64 - math.pow(0.29, vc.n), 0.73), 1.0 / 0.9)
	h_rad := hue * (math.PI / 180.0)

	e_hue := 0.25 * (math.cos(h_rad + 2.0) + 3.8)
	ac := vc.aw * math.pow(j / 100.0, 1.0 / (vc.c * vc.z))
	p1 := e_hue * (50000.0 / 13.0) * vc.nc * vc.ncb
	p2 := ac / vc.nbb

	h_sin := math.sin(h_rad)
	h_cos := math.cos(h_rad)
	gamma := (23.0 * (p2 + 0.305) * t) / (23.0 * p1 + 11.0 * t * h_cos + 108.0 * t * h_sin)
	a := gamma * h_cos
	b := gamma * h_sin

	r_a := (460.0 * p2 + 451.0 * a + 288.0 * b) / 1403.0
	g_a := (460.0 * p2 - 891.0 * a - 261.0 * b) / 1403.0
	b_a := (460.0 * p2 - 220.0 * a - 6300.0 * b) / 1403.0

	inv_adapt :: proc(val: f64, fl: f64, d: f64) -> f64 {
		base := max(0.0, (27.13 * abs(val)) / max(400.0 - abs(val), 1e-9))
		return math.copy_sign(100.0 / fl * math.pow(base, 1.0 / 0.42), val) / d
	}

	rgb_c := [3]f64{
		inv_adapt(r_a, vc.fl, vc.rgb_d[0]),
		inv_adapt(g_a, vc.fl, vc.rgb_d[1]),
		inv_adapt(b_a, vc.fl, vc.rgb_d[2]),
	}
	xyz := mat3_mul(CAM16RGB_TO_XYZ, rgb_c)
	return mat3_mul(XYZ_TO_SRGB, xyz), xyz[1]
}

@(private)
linear_in_srgb_gamut :: proc(lin: [3]f64) -> bool {
	eps :: 1e-4
	return lin[0] >= -eps && lin[0] <= 100.0 + eps &&
	       lin[1] >= -eps && lin[1] <= 100.0 + eps &&
	       lin[2] >= -eps && lin[2] <= 100.0 + eps
}

// Find linear sRGB at exact luminance target_y for (hue, chroma).
@(private)
solve_j_for_tone :: proc(hue, chroma, target_y: f64, vc: CAM16_Viewing) -> (lin: [3]f64, in_gamut: bool) {
	lo := 0.0
	hi := 100.0
	for _ in 0 ..< 28 {
		mid := 0.5 * (lo + hi)
		cand, y := cam16_jch_to_linear_srgb(mid, chroma, hue, vc)
		if y < target_y {
			lo = mid
		} else {
			hi = mid
		}
		lin = cand
	}
	return lin, linear_in_srgb_gamut(lin)
}

// Convert HCT (Hue, Chroma, Tone) to sRGB sati.RGBA, gamut-mapping chroma cleanly when out of sRGB gamut.
hct_to_rgba :: proc(hue, chroma, tone: f64, alpha: f32 = 1) -> sati.RGBA {
	t := clamp(tone, 0.0, 100.0)
	if t <= 0.0001 {return {0, 0, 0, alpha}}
	if t >= 99.9999 {return {1, 1, 1, alpha}}

	target_y := y_from_lstar(t)
	if chroma < 0.0001 {
		g := f32(linear_channel_to_srgb(target_y))
		return {g, g, g, alpha}
	}

	h := sanitize_degrees(hue)
	vc := cam16_default_viewing()

	lin, ok := solve_j_for_tone(h, chroma, target_y, vc)
	if !ok {
		lo := 0.0
		hi := chroma
		best_lin := [3]f64{target_y, target_y, target_y}
		for _ in 0 ..< 22 {
			mid := 0.5 * (lo + hi)
			cand, cand_ok := solve_j_for_tone(h, mid, target_y, vc)
			if cand_ok {
				lo = mid
				best_lin = cand
			} else {
				hi = mid
			}
		}
		lin = best_lin
	}

	return {
		f32(linear_channel_to_srgb(lin[0])),
		f32(linear_channel_to_srgb(lin[1])),
		f32(linear_channel_to_srgb(lin[2])),
		alpha,
	}
}

// Sample a Tonal_Palette at the given M3 tone (0..100).
tonal_palette_tone :: proc(palette: Tonal_Palette, tone: f64) -> sati.RGBA {
	return hct_to_rgba(palette.hue, palette.chroma, tone)
}

// Convenience helper: parse 0xRRGGBB hex literal into sRGB sati.RGBA.
hex_rgb :: proc(hex: u32, alpha: f32 = 1) -> sati.RGBA {
	return {
		f32((hex >> 16) & 0xFF) / 255.0,
		f32((hex >> 8) & 0xFF) / 255.0,
		f32(hex & 0xFF) / 255.0,
		alpha,
	}
}

// Return color with a modified alpha channel.
with_alpha :: proc(c: sati.RGBA, a: f32) -> sati.RGBA {
	return {c.r, c.g, c.b, clamp(a, 0, 1)}
}

// Alpha-composite fg over bg in sRGB (matching Sati's sRGB renderer).
blend_over :: proc(bg, fg: sati.RGBA) -> sati.RGBA {
	a := clamp(fg.a, 0, 1)
	inv := 1 - a
	return {
		fg.r * a + bg.r * inv,
		fg.g * a + bg.g * inv,
		fg.b * a + bg.b * inv,
		clamp(a + bg.a * inv, 0, 1),
	}
}
