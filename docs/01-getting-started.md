# 1. Getting started

## Build and run

You need [Odin](https://odin-lang.org/) and [Nushell](https://www.nushell.sh/). The repository includes compiled SPIR-V shaders and bundles SDL3, SDL3_ttf, and SDL3_image for Linux and Windows x86-64. See the [SDL bundle README](../vendor/sdl3/README.md) for runtime dependencies and system linkage notes.

For mobile builds, see [Android demo](android.md).

Run commands from the repository root (`build.nu` switches into its own directory automatically):

| Command | Result |
| --- | --- |
| `nu build.nu` | Builds `./demo` (`demo.exe` on Windows) linking the bundled static SDL libraries. |
| `nu build.nu run` | Builds and launches the 4-tab Sati Phoenix demo. |
| `nu build.nu --shared-sdl` | Links against system-installed SDL libraries (`-define:SATI_SYSTEM_SDL=true`). |
| `nu build.nu --shaders` | Recompiles `shaders/*.{vert,frag}` with `glslc`, then builds the demo. |
| `odin check examples/demo -no-entry-point` | Type-checks the demo without linking. |
| `odin test src/layout -linker:lld` | Runs the standalone layout engine unit tests. |
| `odin test src -linker:lld` | Runs the full headless widget, input, IME, DnD, and paint test suite. |

## Your first window

Save this complete example as `examples/hello/main.odin`, then run `odin run examples/hello -linker:lld` from the repository root:

```odin
package main

import "core:fmt"
import sati "../../src"

main :: proc() {
	options := sati.DEFAULT_WINDOW
	options.fps = sati.Frame_Mode.OnDemand
	if err := sati.init("Counter", 480, 320, options); err != .None {
		fmt.println(err)
		return
	}
	defer sati.deinit()

	count := 0
	for sati.next_frame() {
		if !sati.begin_frame() {continue}
		{
			palette := sati.get_palette()
			sati.box({
				width            = sati.grow(),
				height           = sati.grow(),
				padding          = sati.insets(24),
				child_gap        = 12,
				layout_direction = .TopToBottom,
				color            = palette.color_background,
			}, "counter")
			if sati.button("Add one", id = "counter.add") {
				count += 1
			}
			sati.text(fmt.tprintf("Count: %d", count), {color = palette.color_text})
		}
		_ = sati.end_frame()
		free_all(context.temp_allocator)
	}
}
```

How this loop works:

- **Application-owned state:** `count` lives outside the loop. Each frame declares the current UI from `count` and mutates `count` when `sati.button` reports `true`. Because `button` resolves input from the previously presented frame during declaration, `sati.text` below it shows the updated count on the very same frame.
- **Built-in font:** Sati embeds Inter Regular and initializes it automatically for native windows, so `sati.text` renders without calling `load_font` first.
- **Auto-reveal on first presented frame:** With `sati.DEFAULT_WINDOW`, Sati creates the window hidden until the first frame is successfully drawn, avoiding an unpainted startup flash. If you pass `.HIDDEN` or `.MINIMIZED` in `options.window_flags`, call `sati.show_window()` when ready.
- **Lexical scopes:** `sati.box` uses Odin's `@(deferred_in_out)`, so the closing brace `}` before `sati.end_frame()` closes `"counter"`. Temporary strings from `fmt.tprintf` remain valid through `end_frame()`, after which `free_all(context.temp_allocator)` resets them.

## Callback loop with `sati.run()`

For applications that prefer Sati to own the event loop (especially with multiple windows), pass a UI procedure to `sati.init` and call `sati.run()` on the main thread — see the [demo entry point](../examples/demo/main.odin) and [Frames, resources, and troubleshooting](07-integration.md).

Next chapter · [State, identity, and layout](02-state-and-layout.md).
