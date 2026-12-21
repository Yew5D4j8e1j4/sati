#+build linux
package main

import "core:fmt"
import "core:os"
import shm "../../src/platform"
import raster "../../src/renderer"

main :: proc() {
	if !run() {os.exit(1)}
}

run :: proc() -> bool {
	window, err := shm.open({title = "Sati Wayland SHM", app_id = "org.sati.wayland-shm", width = 640, height = 400})
	if err != .None {
		fmt.eprintln("Could not open Wayland window:", err)
		return false
	}
	defer shm.close(window)
	scratch := raster.init_scratch()
	defer raster.destroy_scratch(&scratch)

	for {
		switch shm.present(window, paint, &scratch) {
		case .Failed:
			fmt.eprintln("Could not present the Wayland frame")
			return false
		case .Closed:
			return true
		case .Presented:
			continue
		case .Idle, .Busy:
			if !shm.dispatch(window) {
				fmt.eprintln("Wayland event dispatch failed")
				return false
			}
		}
	}
}

paint :: proc(frame: shm.Frame, data: rawptr) {
	width, height := int(frame.width), int(frame.height)
	target := raster.Target{frame.pixels, width, height, frame.stride}
	clip := raster.target_clip(target)
	// Clear the entire borrowed buffer, even if a shape cannot be drawn.
	for &pixel in frame.pixels {pixel = 0xff18212b}
	margin := f64(frame.scale) * 16
	right, bottom := f64(width) - margin, f64(height) - margin
	if right <= margin || bottom <= margin {return}
	_ = raster.fill_rect(target, {margin, margin, right - margin, bottom - margin}, {color = 0xff285c77}, clip)

	x, y := f64(width) * 0.5, f64(height) * 0.5
	radius := min(right - margin, bottom - margin) * 0.25
	handle := radius * 0.5522847498307936
	path := [?]raster.Path_Element{
		raster.Move_To{{x + radius, y}},
		raster.Cubic_To{{x + radius, y + handle}, {x + handle, y + radius}, {x, y + radius}},
		raster.Cubic_To{{x - handle, y + radius}, {x - radius, y + handle}, {x - radius, y}},
		raster.Cubic_To{{x - radius, y - handle}, {x - handle, y - radius}, {x, y - radius}},
		raster.Cubic_To{{x + handle, y - radius}, {x + radius, y - handle}, {x + radius, y}},
		raster.Close_Path{},
	}
	_ = raster.fill_path(target, cast(^raster.Scratch)data, path[:], {color = 0xfff1f4f7}, .Winding, clip)
}
