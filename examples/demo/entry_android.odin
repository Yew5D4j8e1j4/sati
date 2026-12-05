#+build linux
package main

import "base:runtime"
import "core:c"
import SDL "../../vendor/sdl3"

when ODIN_PLATFORM_SUBTARGET == .Android {
	// SDLActivity calls this on the SDL thread after its Java and native setup.
	@(export)
	SDL_main :: proc "c" (_: c.int, _: [^]cstring) -> c.int {
		context = runtime.default_context()
		if !run_demo() {
			SDL.LogError(0, "Sati demo failed: %s", SDL.GetError())
			return 1
		}
		return 0
	}
}
