package sati

// Final, logical-coordinate geometry shared by painting and hit testing.
CLIP_CAPACITY :: 128
CLIP_DEPTH_MAX :: 16

Bounds :: struct {
	x, y, width, height: f32,
}

Clip_Axes :: struct {
	horizontal, vertical: bool,
}

Clip_Geometry :: struct {
	bounds: Bounds,
	radii: [4]f32,
	parent: u32,
	axes: Clip_Axes,
}

clip_contains_point :: proc(clip: Clip_Geometry, pos: [2]f32) -> bool {
	box := clip.bounds
	x, y := pos.x - box.x, pos.y - box.y
	if clip.axes.horizontal && (x < 0 || x >= box.width) { return false }
	if clip.axes.vertical && (y < 0 || y >= box.height) { return false }
	if !clip.axes.horizontal || !clip.axes.vertical { return true }
	right, bottom := x >= box.width / 2, y >= box.height / 2
	r := bottom ? clip.radii[3] : clip.radii[0]
	if right { r = bottom ? clip.radii[2] : clip.radii[1] }
	r = clamp(r, 0, min(box.width, box.height) / 2)
	dx := max(r - (right ? box.width - x : x), 0)
	dy := max(r - (bottom ? box.height - y : y), 0)
	return dx * dx + dy * dy <= r * r
}
