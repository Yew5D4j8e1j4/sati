package main

import sati "../sati"
import "core:fmt"
import "core:math"

window_opacity: f32 = 0.85
stepped_value:  f32 = 50
dark_theme         := true
show_scroll_bar    := true
show_popover       := false
show_modal         := false
counter: int

render_frame :: proc(ctx: ^sati.Context) {
	if sati.shortcut_pressed(.R, {.Ctrl}, ctx) {
		counter = 0
	}
	palette := sati.get_palette(ctx)
	bg := palette.color_background
	bg.a = window_opacity

	{
		sati.box({
			width            = sati.grow(),
			height           = sati.grow(),
			padding          = sati.insets(20),
			child_gap        = 12,
			layout_direction = .TopToBottom,
			color            = bg,
		}, "root", ctx)

		{
			sati.box({
				width            = sati.grow(),
				layout_direction = .LeftToRight,
				child_gap        = 12,
				alignment        = {x = .Space_Between, y = .Center},
			}, "header", ctx)
			sati.text(
				"Sati Phoenix Milestone 4 — Platform I/O, retained state, timers/motion, weighted grow, SDF shapes, and tooltips.",
				{font_size = 15, wrap_mode = .Words, color = palette.color_text},
				ctx,
			)
			{
				sati.box({width = sati.fixed(36), height = sati.fixed(36)}, "gauge", ctx)
				smooth := sati.animate_f32("gauge", stepped_value / 100, 12, ctx)
				sati.draw_arc({18, 18}, 14, 0, 2 * math.PI, palette.color_line, 3, .Local, ctx)
				if smooth > 0 {
					sati.draw_arc({18, 18}, 14, -math.PI * 0.5, smooth * 2 * math.PI, palette.color_accent, 3, .Local, ctx)
				}
			}
		}

		popover_anchor: sati.Element_ID
		{
			sati.box({
				width            = sati.grow(),
				padding          = sati.insets(12),
				child_gap        = 10,
				layout_direction = .TopToBottom,
				color            = palette.color_surface,
				border           = {{width = sati.insets(1), color = palette.color_border}},
			}, "controls", ctx)

			sati.text(fmt.tprintf("Window opacity: %d%%", int(window_opacity * 100 + 0.5)), {font_size = 12, color = palette.color_text_secondary}, ctx)
			sati.slider(&window_opacity, 0, 1, 0, id = "opacity_slider", ctx = ctx)

			sati.text(fmt.tprintf("Stepped value (step 10): %d", int(stepped_value + 0.5)), {font_size = 12, color = palette.color_text_secondary}, ctx)
			sati.slider(&stepped_value, 0, 100, 10, id = "step_slider", ctx = ctx)

			{
				sati.box({width = sati.grow(), height = sati.fixed(6), layout_direction = .LeftToRight, child_gap = 6}, "weight_ratio", ctx)
				{sati.box({width = sati.grow(weight = 1), height = sati.grow(), color = palette.color_primary, border = {{width = sati.insets(1), color = palette.color_accent_border}}}, "w1", ctx)}
				{sati.box({width = sati.grow(weight = 2), height = sati.grow(), color = palette.color_recessed, border = {{width = sati.insets(1), color = palette.color_border}}}, "w2", ctx)}
			}

			{
				sati.box({
					width            = sati.grow(),
					layout_direction = .LeftToRight,
					child_gap        = 20,
					alignment        = {y = .Center},
				}, "toggles", ctx)
				if sati.toggle("Dark theme", &dark_theme, id = "theme_toggle", ctx = ctx) {
					sati.set_theme(dark_theme ? .Dark : .Light, ctx = ctx)
				}
				sati.checkbox("Show scrollbar", &show_scroll_bar, id = "scrollbar_toggle", ctx = ctx)
			}

			{
				sati.box({
					width            = sati.grow(),
					layout_direction = .LeftToRight,
					child_gap        = 8,
					alignment        = {y = .Center},
				}, "actions", ctx)
				if sati.button(fmt.tprintf("Increment (%d)", counter), id = "increment", ctx = ctx) {
					counter += 1
				}
				if sati.get_response("increment", ctx).secondary_clicked {
					counter -= 1
				}
				if sati.button("Popover", id = "popover_btn", ctx = ctx) {
					show_popover = !show_popover
				}
				sati.tooltip("popover_btn", "Quick actions (Ctrl+R resets counter, right-click Increment to -1)", ctx = ctx)
				popover_anchor = sati.get_element_id("popover_btn", ctx)
				if sati.button("Modal", id = "modal_btn", ctx = ctx) {
					show_modal = true
				}
				if sati.button("Close", id = "close", ctx = ctx) {
					sati.close_window(ctx)
				}
			}
		}

		{
			sati.scroll_pane({
				width             = sati.grow(),
				height            = sati.grow(),
				padding           = sati.insets(8),
				child_gap         = 4,
				layout_direction  = .TopToBottom,
				color             = palette.color_recessed,
				border            = {{width = sati.insets(1), color = palette.color_border}},
				scroll            = {vertical = true},
				scroll_bar        = show_scroll_bar,
				scroll_bar_config = sati.DEFAULT_SCROLLBAR,
			}, "items", ctx)

			for i in 1 ..= 30 {
				item_cfg := sati.DEFAULT_BUTTON
				item_cfg.width = sati.grow()
				item_cfg.height = sati.fixed(30)
				item_cfg.alignment = {x = .Start, y = .Center}
				if sati.button(fmt.tprintf("Item %02d  (click to add +%d)", i, i), item_cfg, sati.id("item", u64(i)), ctx) {
					counter += i
				}
			}
		}

		if show_popover && popover_anchor.id != 0 {
			sati.popover(&show_popover, popover_anchor, id = "demo_popover", ctx = ctx)
			sati.text("Quick actions", {font_size = 13, color = palette.color_text_bright}, ctx)
			if sati.button("Reset counter", id = "pop_reset", ctx = ctx) {
				counter = 0
				show_popover = false
			}
			if sati.button("Opaque (100%)", id = "pop_opaque", ctx = ctx) {
				window_opacity = 1
				show_popover = false
			}
		}

		if show_modal {
			sati.modal(&show_modal, id = "demo_modal", ctx = ctx)
			sati.text("Confirm Action", {font_size = 16, color = palette.color_text_bright}, ctx)
			sati.text(
				"Tab stays trapped inside this modal. Press Escape or click outside to close.",
				{font_size = 13, wrap_mode = .Words, color = palette.color_text_secondary},
				ctx,
			)
			{
				sati.box({
					width            = sati.grow(),
					layout_direction = .LeftToRight,
					child_gap        = 8,
					alignment        = {x = .End},
				}, "modal_actions", ctx)
				if sati.button("Cancel", id = "modal_cancel", ctx = ctx) {show_modal = false}
				if sati.button("Add +10", id = "modal_ok", ctx = ctx) {
					counter += 10
					show_modal = false
				}
			}
		}
	}
}
