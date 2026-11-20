package sati

import "core:mem"
import "core:fmt"
import SDL "vendor:sdl3"

@(private)
State :: struct {
	owner:                     ^Context,
	allocator:                 mem.Allocator,
	memory:                    []u8,
	scratch:                   mem.Arena,
	in_frame:                  bool,
	headless:                  bool,
	platform_window:           ^SDL.Window,
	sdl_acquired:              bool,
	fonts:                     Fonts,
	layout:                    Layout,
	delta_seconds:             f32,
	last_frame_ticks_ns:      u64,
	interaction:               Interaction,
	renderer:                  Renderer,
	images:                    Images,
}

@(private)
log_error :: proc(operation, cause, help: string) {
	fmt.eprintln("error:", operation)
	if len(cause) > 0 {
		fmt.eprintln("  cause:", cause)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

@(private)
log_warning :: proc(operation, detail, help: string) {
	fmt.eprintln("warning:", operation)
	if len(detail) > 0 {
		fmt.eprintln("  note:", detail)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

@(private)
log_note :: proc(values: ..any) {
	fmt.eprint("  note: ")
	fmt.eprintln(..values)
}

@(private)
sdl_error :: proc() -> string {
	return string(SDL.GetError())
}
