package main

import sati "../sati"
import "core:fmt"

render_frame :: proc(ctx: ^sati.Context) {
	{
		sati.box({
			width = sati.grow(), height = sati.grow(),
			padding = sati.insets(24), child_gap = 16,
			layout_direction = .TopToBottom,
			color = sati.RGBA{.04, .06, .1, 0},
		}, "root", ctx)

		sati.text(
			"A compact transparent window with a wrapped label. Resize it to see the words reflow naturally.",
			{font_size = 20, wrap_mode = .Words, color = sati.RGBA{0.92, 0.94, 1, 1}},
			ctx,
		)

		{
			sati.box({
				width         = sati.grow(), 
				height        = sati.fixed(52),
				padding       = sati.insets(8), 
				child_gap     = 8,
				alignment     = {y = .Center},
				color         = {0.12, 0.16, 0.24, 0.85},
				corner_radius = sati.corners(10),
			}, "row", ctx)
			if sati.interact().activated {counter += 1}
			if sati.button("Increment counter", id = "increment") {counter += 1}
			if sati.button("Close", id = "close") {sati.close_window(ctx)}
		}

		{
			sati.box({
				width = sati.grow(), height = sati.fixed(64),
				padding = sati.insets(12),
				color = sati.RGBA{0.16, 0.24, 0.34, 0.75},
				corner_radius = sati.corners(12),
				border = {{width = sati.insets(1), color = sati.RGBA{0.5, 0.68, 0.9, 0.8}}},
				shadow = {{color = sati.RGBA{0, 0, 0, 0.35}, offset = {0, 3}, blur = 8}},
			}, "decoration", ctx)
			sati.text("Decoration and count", {font_size = 16, color = sati.RGBA{0.82, 0.88, 1, 1}}, ctx)
			sati.text(fmt.tprintf("Count: %d", counter), {font_size = 24, color = sati.RGBA{1, 1, 1, 1}}, ctx)
		}
	}
}
