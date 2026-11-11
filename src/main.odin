package main

import "core:fmt"
import CLAY "../clay"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"
import SDL_TTF "vendor:sdl3/ttf"

WINDOW_WIDTH :: 800
WINDOW_HEIGHT :: 600

window  : ^SDL.Window
renderer: ^SDL.Renderer

t0,t1 : u64

main :: proc() {

	if  !SDL.Init({.VIDEO,}) {
		fmt.eprintfln("Failed to initialize Video", SDL.GetError())
	}
	defer SDL.Quit()
	
	window = SDL.CreateWindow("MOM", WINDOW_WIDTH, WINDOW_HEIGHT, {.RESIZABLE,.HIGH_PIXEL_DENSITY,.TRANSPARENT})
	if window == nil {
		fmt.eprintln("Failed to create window", SDL.GetError())
		return
	}
	defer SDL.DestroyWindow(window)

	renderer = SDL.CreateRenderer(window, nil)
	if renderer == nil {
		fmt.eprintln("Failed to create renderer", SDL.GetError())
		return
	}
	defer SDL.DestroyRenderer(renderer)

	_ = SDL.SetRenderVSync(renderer, 0)
	fmt.eprintln("SDL renderer:", SDL.GetRendererName(renderer), "| video:", SDL.GetCurrentVideoDriver())
	if p := SDL.GL_GetProcAddress("glGetString"); p != nil {
		f := cast(proc "c" (u32) -> cstring)p
		fmt.eprintln("GL vendor:", f(0x1F00), "| renderer:", f(0x1F01), "| version:", f(0x1F02))
	}

	event : SDL.Event
	
	t0 = SDL.GetTicksNS()
	running := true
	for running {
		t1 = SDL.GetTicksNS()
		dt := f32(t1 - t0) / 1_000_000_000.0
		t0 = t1
		fps := dt > 0 ? 1.0 / dt : 0
		
		for SDL.PollEvent(&event) {
			if event.type == .QUIT {running = false
			}
			if event.type == .KEY_UP && event.key.scancode == .ESCAPE {
				running = false
			}
		}

		@(static) last_fps_update: u64
		@(static) displayed_fps: f32
		if last_fps_update == 0 || t1 - last_fps_update >= 250_000_000 {
			displayed_fps = fps
			last_fps_update = t1
		}
		SDL.SetRenderDrawColor(renderer, 55, 55, 25, 255)
		SDL.RenderDebugText(renderer, 50, 50, fmt.ctprintf("FPS: %f", displayed_fps))
		
		SDL.SetRenderDrawColor(renderer, 255, 255, 255, 255)
		SDL.RenderPresent(renderer)
		SDL.RenderClear(renderer)
		
		free_all(context.temp_allocator)
	}
}
