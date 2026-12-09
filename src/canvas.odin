package sati

import "core:math"

// Canvas_Camera maps integer card coordinates into a logical screen rectangle.
// The integer origin retains precision for large worlds; fractions remain in
// [0, 1) and cell_pixels is the current logical pixel size of one card.
Canvas_Camera :: struct {
	center_x, center_y: i64,
	fraction_x, fraction_y: f64,
	cell_pixels: f64,
	target_log_pixels: f64,
}

canvas_camera_normalize :: proc(camera: ^Canvas_Camera) {
	if camera == nil {return}
	dx, dy := math.floor(camera.fraction_x), math.floor(camera.fraction_y)
	camera.center_x += i64(dx)
	camera.center_y += i64(dy)
	camera.fraction_x -= dx
	camera.fraction_y -= dy
}

// canvas_screen_to_world is the shared logical screen-to-card transform used
// for drawing coordinates and identifying a card under the pointer.
canvas_screen_to_world :: proc(camera: Canvas_Camera, screen: [2]f64, viewport: Bounds) -> [2]f64 {
	if !(camera.cell_pixels > 0) || math.is_inf(camera.cell_pixels) ||
	   !(viewport.width > 0) || !(viewport.height > 0) {return {0, 0}}
	return {
		f64(camera.center_x) + camera.fraction_x + (screen.x-f64(viewport.x+viewport.width*0.5))/camera.cell_pixels,
		f64(camera.center_y) + camera.fraction_y + (screen.y-f64(viewport.y+viewport.height*0.5))/camera.cell_pixels,
	}
}

canvas_world_to_screen :: proc(camera: Canvas_Camera, world: [2]f64, viewport: Bounds) -> [2]f64 {
	return {
		f64(viewport.x+viewport.width*0.5) + (world.x-f64(camera.center_x)-camera.fraction_x)*camera.cell_pixels,
		f64(viewport.y+viewport.height*0.5) + (world.y-f64(camera.center_y)-camera.fraction_y)*camera.cell_pixels,
	}
}

// Zoom targets a pointer-anchored scale. Call canvas_camera_update each frame
// to ease toward it while preserving the world coordinate under the pointer.
canvas_camera_zoom :: proc(camera: ^Canvas_Camera, wheel: f64, min_pixels, max_pixels: f64) {
	if camera == nil || !(min_pixels > 0) || !(max_pixels >= min_pixels) {return}
	current := camera.target_log_pixels
	if math.is_inf(current) || math.is_nan(current) {current = math.ln(camera.cell_pixels)}
	camera.target_log_pixels = clamp(current + wheel*0.12, math.ln(min_pixels), math.ln(max_pixels))
}

canvas_camera_update :: proc(camera: ^Canvas_Camera, pointer: [2]f64, viewport: Bounds, dt: f64) {
	if camera == nil || !(camera.cell_pixels > 0) || !(viewport.width > 0) || !(viewport.height > 0) {return}
	before := canvas_screen_to_world(camera^, pointer, viewport)
	alpha := 1.0 - math.exp_f64(-12.0 * clamp(dt, 0.0, 0.1))
	log_size := math.ln(camera.cell_pixels) + (camera.target_log_pixels-math.ln(camera.cell_pixels))*alpha
	camera.cell_pixels = math.exp_f64(log_size)
	after := canvas_screen_to_world(camera^, pointer, viewport)
	camera.fraction_x += before.x-after.x
	camera.fraction_y += before.y-after.y
	canvas_camera_normalize(camera)
}

canvas_camera_pan :: proc(camera: ^Canvas_Camera, delta_screen: [2]f64) {
	if camera == nil || !(camera.cell_pixels > 0) {return}
	camera.fraction_x -= delta_screen.x/camera.cell_pixels
	camera.fraction_y -= delta_screen.y/camera.cell_pixels
	canvas_camera_normalize(camera)
}

// canvas_card_at returns the integral card identity at a logical screen point.
canvas_card_at :: proc(camera: Canvas_Camera, screen: [2]f64, viewport: Bounds) -> [2]i64 {
	world := canvas_screen_to_world(camera, screen, viewport)
	return {i64(math.floor(world.x)), i64(math.floor(world.y))}
}
