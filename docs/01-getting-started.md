# 1. Getting started

## Build and run

You need [Odin](https://odin-lang.org/), [Nushell](https://www.nushell.sh/), and the SDL3, SDL3_ttf, and SDL3_image libraries the Odin bindings link against. The repository includes Clay libraries and compiled SPIR-V shaders.

Run these commands from the repository root so the demo can find its assets.

| Command | Result |
| --- | --- |
| `./build.nu` | Builds the demo executable at `./demo`. |
| `./build.nu run` | Builds and launches Sati Studio. |
| `./build.nu --shaders` | Recompiles GLSL with `glslc`, then builds the demo. |
| `odin check src -vet -vet-packages:main,sati,clay` | Checks the demo and vets the named packages. |

## Your first window

Save this complete example as `hello/main.odin` next to the repository's `sati/` directory. From the repository root, run `odin run hello`.

```odin
package main

import "core:fmt"
import sati "../sati"

main :: proc() {
    if error := sati.init({title = "Counter", width = 480, height = 320, fps = -1}); error != .None {
        fmt.println(error)
        return
    }
    defer sati.deinit()

    if _, error := sati.load_font({path = "assets/Inter-Regular.ttf"}); error != .None {
        fmt.println(error)
        return
    }

    count := 0
    for sati.next_frame() {
        if !sati.begin_frame() {continue}
        {
            sati.box({
                width = sati.grow(),
                height = sati.grow(),
                padding = 24,
                child_gap = 12,
                layout_direction = .TopToBottom,
                color = sati.get_palette().color_background,
            }, "counter")
            if sati.button("Add one", {variant = .Primary}, "counter.add") {
                count += 1
            }
            sati.label(fmt.tprintf("Count: %d", count))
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
