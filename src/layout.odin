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
			if sati.interact(ctx = ctx).activated {counter += 1}
			if sati.button("Increment counter", id = "increment", ctx = ctx) {counter += 1}
			if sati.button(clip_demo_enabled ? "Clip: ON" : "Clip: OFF", id = "toggle_clip", ctx = ctx) {
				clip_demo_enabled = !clip_demo_enabled
			}
			if sati.button("Close", id = "close", ctx = ctx) {sati.close_window(ctx)}
		}

		{
			sati.box({
				width         = sati.fixed(140),
				height        = sati.fixed(40),
				padding       = sati.insets(4),
				clip          = {horizontal = clip_demo_enabled},
				color         = sati.RGBA{0.10, 0.14, 0.22, 0.72},
				corner_radius = sati.corners(8),
			}, "clip_box", ctx)
			if sati.button("Overflowing button (+10)", {
				width     = sati.fixed(220),
				height    = sati.fixed(32),
				padding   = sati.insets(8),
				alignment = {y = .Center},
			}, "overflow_btn", ctx) {
				counter += 10
			}
		}

		{
			sati.box({
				width = sati.grow(), height = sati.fixed(64),
				padding = sati.insets(12), child_gap = 12, alignment = {y = .Center},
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
