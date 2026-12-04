# 6. Painting and typography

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
        border = {{width = sati.insets(1), color = theme.color_line}},
        child_gap = 8, layout_direction = .TopToBottom,
    }, "preview.panel")
    sati.text("North ridge", {font_size = 20, color = theme.color_text_bright})
    sati.text("Contact sheet", {font_size = 13, color = theme.color_text_secondary})
}
```

A box accepts slices of borders and shadows. Use clipping when children must stay inside its rectangular viewport. Corner radii still round the box decoration.

## Text and images have separate resource lifetimes

Load a primary font before drawing text. Add ordered fallbacks for scripts, symbols, or emoji your main font lacks. Set a specific face with the `font` field. The [resource reference](api/rendering.md#fonts-and-text) covers font data lifetime.

Images load asynchronously. Draw a placeholder while the handle reports `.Loading`, show the image when ready, and provide a fallback for failure. Use `.Contain` for aspect-preserving letterboxing, `.Cover` for a filled crop, and `.Stretch` for an exact destination size. `image_zoom` and `focus` adjust a cover crop. The Graphics tab in [Sati Studio](../src/layout.odin) lets you compare these modes with the same source.

Next chapter · [Frames, resources, and troubleshooting](07-integration.md).
