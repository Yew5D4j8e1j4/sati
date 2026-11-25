package main

import "core:fmt"
import sati "../sati"

Anim_Demo :: struct {
	tab:       int,
	switch_on: bool,
}

anim_demo: Anim_Demo

TAB_WIDTH :: 104

TAB_LABELS := [?]string{"Spring", "Retarget", "Settle"}
TAB_ACCENTS := [?]sati.Color{{168, 92, 255, 255}, {64, 196, 160, 255}, {255, 140, 96, 255}}
CARD_NOTES := [?]string {
	"Duration plus bounce. No stiffness or mass to tune.",
	"Hover in and out mid-flight. Velocity carries over.",
	"Snaps to rest, then the table goes idle.",
}

SWITCH_OFF :: sati.Color{70, 68, 110, 255}
SWITCH_ON :: sati.Color{80, 200, 150, 255}

mix :: proc(a, b: sati.Color, t: f32) -> sati.Color {
	return a + (b - a) * clamp(t, 0, 1)
}

with_alpha :: proc(color: sati.Color, alpha: f32) -> sati.Color {
	return {color.r, color.g, color.b, color.a * clamp(alpha, 0, 1)}
}

// Every effect here is one `sati.animate(id, target, motion)` call. Same function for
// springs, tweens, colors, sizes, enter animations and staggering; the Motion decides how.
draw_animation_demo :: proc() {
	accent := sati.animate(
		sati.id("demo.accent"),
		TAB_ACCENTS[anim_demo.tab],
		sati.spring(0.5),
	)

	sati.box({
		width = sati.fixed(560),
		padding = sati.padding_all(20),
		child_gap = 18,
		layout_direction = .TopToBottom,
		corner_radius = sati.corner_radius_all(16),
		gradient = sati.gradient_linear({36, 32, 70, 255}, {20, 22, 44, 255}, 90),
		borders = sati.borders({width = sati.border_width_all(1), color = {255, 255, 255, 40}}),
		shadows = sati.shadows({color = {0, 0, 0, 150}, offset = {0, 10}, blur = 28}),
	})

	draw_demo_tabs(accent)
	draw_demo_cards(accent)
	draw_demo_switch_row(accent)
}

draw_demo_tabs :: proc(accent: sati.Color) {
	sati.box({layout_direction = .TopToBottom, child_gap = 4})

	{
		sati.box({layout_direction = .LeftToRight})
		for label, index in TAB_LABELS {
			id := sati.id("demo.tab", u32(index))
			config := sati.button_config_default
			config.width = sati.fixed(TAB_WIDTH)
			config.height = sati.fixed(36)
			config.corner_radius = sati.corner_radius_all(8)
			config.color = {255, 255, 255, 0}
			config.color_hovered = {255, 255, 255, 22}
			config.color_pressed = {255, 255, 255, 40}
			config.color_focused = {255, 255, 255, 34}
			config.motion = sati.spring(0.2)

			text_target := sati.Color{255, 255, 255, 140}
			if anim_demo.tab == index {text_target = {255, 255, 255, 255}}
			label_style := sati.Text_Config {
				color     = sati.animate(id, text_target, sati.spring(0.25)),
				font_size = 16,
			}
			if sati.button(id, label, config, label_style = label_style) {
				anim_demo.tab = index
			}
		}
	}

	// Sliding underline with a little overshoot: a spacer whose width is animated, then the bar.
	{
		sati.box({layout_direction = .LeftToRight})
		x := sati.animate(
			sati.id("demo.tab.bar"),
			f32(anim_demo.tab * TAB_WIDTH),
			sati.spring(0.45, bounce = 0.25),
		)
		{sati.box({width = sati.fixed(max(x, 0)), height = sati.fixed(3)})}
		{
			sati.box({
				width = sati.fixed(TAB_WIDTH),
				height = sati.fixed(3),
				corner_radius = sati.corner_radius_all(2),
				gradient = sati.gradient_linear(accent, mix(accent, {255, 255, 255, 255}, 0.45), 0),
			})
		}
	}
}

draw_demo_cards :: proc(accent: sati.Color) {
	sati.box({layout_direction = .LeftToRight, child_gap = 14})

	for note, index in CARD_NOTES {
		// Hover is tested on the fixed-size slot, not the card, so lifting the card
		// can't move it out from under the pointer and make it flicker.
		slot := sati.id("demo.card", u32(index))
		sati.focusable(slot)
		hover: f32 = 0
		if sati.pointer_hovered(slot) {hover = 1}
		lift := sati.animate(slot, hover, sati.spring(0.25))

		// Enter animation: starts at 0, staggered by index. The tab is the salt, so
		// switching tabs makes the cards re-enter.
		appear := sati.animate(
			slot,
			f32(1),
			sati.spring(0.55, bounce = 0.15, delay = f32(index) * 0.07),
			from = f32(0),
			salt = u32(anim_demo.tab),
		)

		sati.box({
				width = sati.fixed(160),
				height = sati.fixed(150),
				layout_direction = .TopToBottom,
			}, slot)

		{sati.box({height = sati.fixed(max(14 + (1 - appear) * 40 - 12 * lift, 0))})}
		{
			glow := with_alpha(accent, 0.47 * lift * appear)
			sati.box({
				width = sati.grow(),
				height = sati.grow(),
				padding = sati.padding_all(14),
				child_gap = 8,
				layout_direction = .TopToBottom,
				corner_radius = sati.corner_radius_all(14),
				gradient = sati.gradient_linear(
					with_alpha(mix({44, 40, 84, 255}, accent, 0.25 + 0.55 * lift), appear),
					with_alpha({26, 26, 52, 255}, appear),
					135 + 50 * lift,
				),
				borders = sati.borders({
					width = sati.border_width_all(1),
					color = {255, 255, 255, (30 + 110 * lift) * appear},
				}),
				shadows = sati.shadows(
					{
						color = {0, 0, 0, 120 * appear},
						offset = {0, 4 + 12 * lift},
						blur = 12 + 16 * lift,
					},
					{color = glow, offset = {0, 0}, blur = 26, spread = 1},
				),
			})

			{
				sati.box({
					width = sati.fixed(10),
					height = sati.fixed(10),
					corner_radius = sati.corner_radius_all(5),
					background_color = with_alpha(mix(accent, {255, 255, 255, 255}, 0.3 * lift), appear),
				})
			}
			sati.text(
				TAB_LABELS[index],
				{color = with_alpha(FONT_COLOR, appear), font = sati.FONT_DEFAULT, font_size = 18},
			)
			sati.text(
				note,
				{
					color = {255, 255, 255, 170 * appear},
					font = sati.FONT_DEFAULT,
					font_size = 13,
					line_height = 18,
					wrap_mode = .Words,
				},
			)
		}
	}
}

draw_demo_switch_row :: proc(accent: sati.Color) {
	sati.box({layout_direction = .LeftToRight, child_gap = 14, child_alignment = {y = .Center}})

	track := sati.id("demo.switch")
	sati.focusable(track)
	if sati.pointer_clicked(track) {anim_demo.switch_on = !anim_demo.switch_on}

	on_target: f32 = 0
	if anim_demo.switch_on {on_target = 1}
	on := sati.animate(track, on_target, sati.spring(0.3, bounce = 0.15))

	// The knob squashes wider while pressed. Same id as above: call sites keep them apart.
	knob_target: f32 = 24
	if sati.pointer_held(track) {knob_target = 30}
	knob := sati.animate(track, knob_target, sati.spring(0.18))

	{
		sati.box({
				width = sati.fixed(56),
				height = sati.fixed(30),
				padding = sati.padding_all(3),
				child_alignment = {y = .Center},
				layout_direction = .LeftToRight,
				corner_radius = sati.corner_radius_all(15),
				background_color = mix(SWITCH_OFF, accent, on),
				borders = sati.borders({width = sati.border_width_all(1), color = {255, 255, 255, 40}}),
			}, track)

		{sati.box({width = sati.fixed(max(on * (50 - knob), 0)), height = sati.fixed(24)})}
		{
			sati.box({
				width = sati.fixed(knob),
				height = sati.fixed(24),
				corner_radius = sati.corner_radius_all(12),
				background_color = {255, 255, 255, 255},
				shadows = sati.shadows({color = {0, 0, 0, 110}, offset = {0, 2}, blur = 6}),
			})
		}
	}

	sati.text("Fill", {color = FONT_COLOR, font = sati.FONT_DEFAULT, font_size = 16})

	// A tween on purpose: exactly 0.6s with an easing curve, restarts from the current value.
	progress := sati.animate(
		sati.id("demo.progress"),
		on_target,
		sati.tween(0.6, .In_Out_Cubic),
	)
	{
		sati.box({
			width = sati.fixed(260),
			height = sati.fixed(10),
			corner_radius = sati.corner_radius_all(5),
			background_color = {255, 255, 255, 26},
		})
		{
			sati.box({
				width = sati.fixed(max(260 * progress, 0)),
				height = sati.fixed(10),
				corner_radius = sati.corner_radius_all(5),
				gradient = sati.gradient_linear(accent, mix(accent, {255, 255, 255, 255}, 0.5), 0),
			})
		}
	}

	sati.text(
		fmt.tprintf("%d%%", int(progress * 100 + 0.5)),
		{color = {255, 255, 255, 200}, font = sati.FONT_DEFAULT, font_size = 14},
	)
}
