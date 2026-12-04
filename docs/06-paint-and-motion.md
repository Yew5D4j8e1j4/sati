# 6. Painting, typography, and motion

## Start with the palette

Use `get_palette()` for the current context's Gruvbox palette. Choose colors according to their role so the same UI works in light and dark mode. Use a surface color for panel fills, a text color for labels, and the selected and focus colors for interaction states. Switch the mode with `set_theme(sati.Theme_Mode.Light)` or `set_theme(sati.Theme_Mode.Dark)`.

```odin
package main

import sati "../sati"

draw_panel :: proc() {
    theme := sati.get_palette()
    gradient := sati.linear_gradient(120,
        {color = theme.color_surface, offset = 0},
        {color = theme.color_sidebar, offset = 1},
    )
    sati.box({
        width = sati.grow(), padding = sati.insets(16), corner_radius = sati.corners(8),
        color = gradient,
        border = sati.Border{width = sati.insets(1), color = theme.color_line},
        child_gap = 8, layout_direction = .TopToBottom,
    }, "preview.panel")
    sati.label("North ridge", {font_size = 20, color = theme.color_text_bright})
    sati.label("Contact sheet", {font_size = 13, color = theme.color_text_secondary})
}
```

A box can have multiple border or shadow layers. Use clipping when children must stay inside its viewport. Use `canvas` to submit rectangles, circles, lines, paths, or triangles in local coordinates. The canvas uses a box for layout. Its primitives do not register hit targets, so use `interact` if the canvas should respond to input.

## Text and images have separate resource lifetimes

Load a primary font before drawing text. Add ordered fallbacks for scripts, symbols, or emoji your main font lacks. Set a specific face per label or input with its `font` field. Use `rich_text` for mixed styling. Style spans use ordered, non-overlapping UTF-8 byte ranges and must respect text boundaries. The [resource reference](api/rendering.md#fonts-and-text) covers font data lifetime.

Images load asynchronously. Draw a placeholder while the handle reports `.Loading`, show the image when ready, and provide a fallback for failure. Use `.Contain` for aspect-preserving letterboxing, `.Cover` for a filled crop, and `.Stretch` for an exact destination size. `image_zoom` and `focus` adjust a cover crop. The Graphics tab in [Sati Studio](../src/layout.odin) lets you compare these modes with the same source.

## Animate a target value

Submit the target every frame the element is present. The application owns the target and Sati stores the intermediate motion. A tween follows an easing curve over a fixed duration. A spring can overshoot.

```odin
package main

import sati "../sati"

draw_marker :: proc(selected: bool) {
    theme := sati.get_palette()
    sati.box({}, "marker")
    phase := sati.animate(selected, sati.spring(0.35, bounce = 0.2), from = 0)
    width := 20 + 60 * clamp(phase, 0, 1)
    {
        sati.box({width = width, height = 8, color = theme.color_accent, corner_radius = sati.corners(4)})
    }
}
```

Call site, element identity, and salt distinguish tracks. Give repeated items stable IDs and use a salt when one call site needs more than one track per element. Sample the motion before drawing the values that depend on it. On-demand rendering schedules frames while sampled motion is active.

Next chapter · [Frames, resources, and troubleshooting](07-integration.md).
