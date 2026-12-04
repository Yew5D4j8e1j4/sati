# 1. Getting started

## Build and run

You need [Odin](https://odin-lang.org/) and [Nushell](https://www.nushell.sh/). The repository includes compiled SPIR-V shaders and bundles SDL3, SDL3_ttf, and SDL3_image for Linux and Windows x86-64. See the [SDL bundle](../sati/vendor/sdl3/README.md) for runtime dependencies and other platforms.

Run these commands from the repository root so the demo can find its assets. On Windows, invoke the script as `nu build.nu` (or `nu build.nu run` to launch the demo).

| Command | Result |
| --- | --- |
| `./build.nu` | Builds `./demo` on Linux or `demo.exe` on Windows x86-64, with SDL linked in. |
| `./build.nu run` | Builds and launches Sati Studio. |
| `./build.nu --shared-sdl` | Links against installed SDL libraries instead of the static bundle. |
| `./build.nu --shaders` | Recompiles GLSL with `glslc`, then builds the demo. |
| `odin check src -vet -vet-packages:main,sati,layout` | Checks the demo and vets the named packages. |
| `odin test sati -vet` | Runs the headless layout, paint-order, and input regression tests. |

## Your first window

Save this complete example as `hello/main.odin` next to the repository's `sati/` directory. From the repository root, run `odin run hello`.

```odin
package main

import "core:fmt"
import sati "../sati"

main :: proc() {
    options := sati.WINDOW_DEFAULT
    options.fps = sati.Frame_Mode.OnDemand
    if error := sati.init("Counter", 480, 320, options); error != .None {
        fmt.println(error)
        return
    }
    defer sati.deinit()

    _, _ = sati.load_font("assets/Inter-Regular.ttf")
    if !sati.show_window() {return}

    count := 0
    for sati.next_frame() {
        if !sati.begin_frame() {continue}
        {
            sati.box({
                width = sati.grow(),
                height = sati.grow(),
                padding = sati.insets(24),
                child_gap = 12,
                layout_direction = .TopToBottom,
                color = sati.get_palette().color_background,
            }, "counter")
            if sati.button("Add one", id = "counter.add") {
                count += 1
            }
            sati.text(fmt.tprintf("Count: %d", count))
        }
        _ = sati.end_frame()
        free_all(context.temp_allocator)
    }
}
```

`count` lives outside the loop. In every frame you describe the button and the current label. Sati reports the button activation when you declare the button, so the label below it can show the new count in the same frame.

The braces inside the loop close the root box before `end_frame`. Box cleanup is deferred to the end of its lexical scope. The temporary string from `fmt.tprintf` stays valid through `end_frame`, then the application resets its temporary allocator.

`next_frame` pumps events, waits for scheduled work, and returns true when a frame is ready. It drives the event loop for one native context. The example uses `fps = -1` to wait for work between frames. See [frame scheduling](07-integration.md#frame-scheduling) for continuous rendering and host-owned event pumps.

Next chapter · [State, identity, and layout](02-state-and-layout.md).
