package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import sati "../../src"
import kde "../../src/widgets/kde"

Color_Dialog :: struct {
	open, swatch: bool,
	color: kde.KDE_Color_Selection,
	fields: [6]sati.Number_Input_State,
	html: [dynamic]u8,
	custom: [16]Maybe([3]int),
	custom_next: int,
	screen_available: bool,
	screen_process: os.Process,
	screen_reply: ^os.File,
}

color_hex :: proc(color: kde.KDE_Color_Selection) -> string {
	return fmt.tprintf("#%02x%02x%02x", color.rgb[0], color.rgb[1], color.rgb[2])
}

color_sync_hex :: proc(dialog: ^Color_Dialog) {
	clear(&dialog.html)
	append(&dialog.html, color_hex(dialog.color))
}

color_dialog_open :: proc(dialog: ^Color_Dialog, initial: sati.RGBA, swatch: bool) {
	dialog.open, dialog.swatch = true, swatch
	dialog.custom_next = 0
	kde.kde_color_set_initial(&dialog.color, initial)
	color_sync_hex(dialog)
	if g.trace_input {fmt.printf("color initial=%s\n", string(dialog.html[:]))}
}

color_parse_hex :: proc(value: string) -> (rgb: [3]int, ok: bool) {
	digits := value
	if len(digits) > 0 && digits[0] == '#' {digits = digits[1:]}
	if len(digits) != 3 && len(digits) != 6 {return}
	for char, i in digits {
		digit: int
		switch {
		case '0' <= char && char <= '9': digit = int(char-'0')
		case 'a' <= char && char <= 'f': digit = int(char-'a')+10
		case 'A' <= char && char <= 'F': digit = int(char-'A')+10
		case: return
		}
		if len(digits) == 3 {
			rgb[i] = digit * 17
		} else {
			rgb[i/2] = rgb[i/2]*16 + digit
		}
	}
	return rgb, true
}

color_wells :: proc(dialog: ^Color_Dialog, rows: int, custom: bool, ctx: ^sati.Context) {
	for row in 0..<rows {
		if sati.box({width = sati.fixed(224), height = sati.fixed(24), layout_direction = .LeftToRight},
		            sati.id("row", u64(row)), ctx) {
			for col in 0..<8 {
				index := col*rows+row
				rgb := [3]int{index/3%4*85, index/12*85, index%3*255/2}
				
				if custom {
					rgb = {255,255,255}
					if saved, ok := dialog.custom[index].([3]int); ok {rgb = saved}
				}
				opened := sati.open_box({}, sati.id("well", u64(col)), ctx)
				if !opened {continue}
				response := sati.interact({}, {}, ctx)
				if sati.configure_box({width = sati.fixed(28), height = sati.fixed(24), padding = sati.insets(3)}, ctx) {
					fill := kde.kde_srgb(u32(rgb[0]<<16 | rgb[1]<<8 | rgb[2]))
					if sati.box({width = sati.grow(), height = sati.grow(), color = fill}, ctx = ctx) {}
				}
				sati.close_box(ctx)
				if response.activated {
					kde.kde_color_set_rgb(&dialog.color, rgb)
					color_sync_hex(dialog)
					if custom {dialog.custom_next = index}
				}
			}
		}
	}
}

color_channel :: proc(dialog: ^Color_Dialog, channel: int, name: string, ctx: ^sati.Context) {
	if !sati.open_box({width = sati.fixed(107), height = sati.fixed(32), alignment = {x = .End, y = .Center},
	                   layout_direction = .LeftToRight, child_gap = 5}, sati.id("channel", u64(channel)), ctx) {return}
	defer sati.close_box(ctx)
	label(name, ctx)
	cfg := sati.DEFAULT_NUMBER_INPUT
	cfg.width, cfg.padding = sati.fixed(60), {left = 6, top = 5}
	cfg.font, cfg.font_size = style_for(ctx).font, style_for(ctx).font_size
	cfg.integer = true
	cfg.min_value, cfg.max_value = f64(0), channel == 0 ? f64(359) : f64(255)
	cfg.color, cfg.corner_radius = style_for(ctx).palette.view, sati.corners(4)
	cfg.border = {width = sati.insets(1), color = style_for(ctx).palette.outline}
	readings := channel < 3 ? &dialog.color.hsv : &dialog.color.rgb
	value := f64(readings[channel%3])
	if sati.number_input(&value, &dialog.fields[channel], cfg, "value", ctx).changed {
		readings[channel%3] = int(value)
		if channel < 3 {
			kde.kde_color_set_hsv(&dialog.color, readings^)
		} else {
			kde.kde_color_set_rgb(&dialog.color, readings^)
		}
		color_sync_hex(dialog)
	}
}

draw_color_dialog :: proc(ctx: ^sati.Context) {
	dialog := &g.color_dialog
	color_screen_poll(dialog, ctx)
	if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight,
	             child_gap = 12}, "color-controls", ctx) {
		if sati.box({width = sati.fixed(224), layout_direction = .TopToBottom, child_gap = 5}, "swatches", ctx) {
			label("Basic colors", ctx)
			if sati.box({layout_direction = .TopToBottom}, "basic", ctx) {color_wells(dialog, 6, false, ctx)}
			if button("Pick Screen Color", "pick-screen", ctx, 222,
			          disabled = !dialog.screen_available || dialog.screen_reply != nil) {
				color_screen_start(dialog)
				sati.request_frame(ctx)
			}
			if sati.box({height = sati.fixed(53)}, ctx = ctx) {}
			label("Custom colors", ctx)
			if sati.box({layout_direction = .TopToBottom}, "custom", ctx) {color_wells(dialog, 2, true, ctx)}
			if button("Add to Custom Colors", "add-color", ctx, 222) {
				dialog.custom[dialog.custom_next] = dialog.color.rgb
				dialog.custom_next = (dialog.custom_next+1)%len(dialog.custom)
				sati.request_frame(ctx)
			}
		}
		if sati.box({width = sati.grow(), layout_direction = .TopToBottom, padding = {top = 5},
		             child_gap = 17}, "color-editor", ctx) {
			if kde.kde_color_plane(&dialog.color, icon_for(.Color_Plane, ctx), style_for(ctx), ctx) {color_sync_hex(dialog)}
			if sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 5}, "components", ctx) {
				if sati.box({width = sati.fixed(59), height = sati.fixed(151), color = kde.kde_color_rgba(dialog.color),
				             border = {width = sati.insets(1), color = style_for(ctx).palette.outline}}, "preview", ctx) {}
				if sati.box({width = sati.grow(), layout_direction = .TopToBottom, child_gap = 6}, "fields", ctx) {
					hsv_names := [3]string{"Hue:", "Sat:", "Val:"}
					rgb_names := [3]string{"Red:", "Green:", "Blue:"}
					for i in 0..<3 {
						if sati.box({layout_direction = .LeftToRight, child_gap = 5}, sati.id("channels", u64(i)), ctx) {
							color_channel(dialog, i, hsv_names[i], ctx)
							color_channel(dialog, i+3, rgb_names[i], ctx)
						}
					}
					if sati.box({layout_direction = .LeftToRight, alignment = {y = .Center},
					             padding = {top = 6}, child_gap = 5}, "hex-row", ctx) {
						label("HTML:", ctx)
						input := kde.kde_field(&dialog.html, style_for(ctx), {width = sati.fixed(135), max_bytes = 7}, "html", ctx)
						if input.changed {
							if rgb, ok := color_parse_hex(string(dialog.html[:])); ok {
								kde.kde_color_set_rgb(&dialog.color, rgb)
								sati.request_frame(ctx)
							}
						}
					}
				}
			}
		}
	}
	if sati.box({width = sati.grow(), layout_direction = .LeftToRight, child_gap = 6,
	             alignment = {x = .End}}, "color-actions", ctx) {
		if dialog_button("OK", "accept-color", .Ok, ctx, primary = true) {
			if dialog.swatch {
				g.kde_color = kde.kde_color_rgba(dialog.color)
				if g.trace_input {fmt.printf("color button=%s\n", color_hex(dialog.color))}
			} else {
				set_dialog_result(color_hex(dialog.color))
			}
			dialog.open = false
		}
		if dialog_button("Cancel", "cancel-color", .Cancel, ctx) {dialog.open = false}
	}
}

// KWin owns the pointer grab and returns one opaque QRgb after a click.
color_screen_start :: proc(dialog: ^Color_Dialog) {
	reply, writer, pipe_error := os.pipe()
	if pipe_error != nil {return}
	defer os.close(writer)
	process, err := os.process_start({
		command = {"/usr/bin/busctl", "--user", "--timeout=30s", "call",
		           "org.kde.KWin", "/ColorPicker", "org.kde.kwin.ColorPicker", "pick"},
		stdout = writer,
	})
	if err != nil {
		os.close(reply)
		return
	}
	dialog.screen_process, dialog.screen_reply = process, reply
}

color_screen_poll :: proc(dialog: ^Color_Dialog, ctx: ^sati.Context) {
	if dialog.screen_reply == nil {return}
	state, err := os.process_wait(dialog.screen_process, 0)
	if err == .Timeout {
		sati.schedule_frame_in(.1, ctx)
		return
	}
	defer {
		os.close(dialog.screen_reply)
		dialog.screen_reply = nil
	}
	if err != nil || state.exit_code != 0 || !dialog.open {return}
	buffer: [64]byte
	length, _ := os.read(dialog.screen_reply, buffer[:])
	reply := strings.trim_space(string(buffer[:length]))
	if !strings.has_prefix(reply, "(u) ") {return}
	pixel, ok := strconv.parse_u64(reply[4:], 10)
	if !ok || pixel > u64(max(u32)) {return}
	kde.kde_color_set_rgb(&dialog.color, {int((pixel>>16)&255), int((pixel>>8)&255), int(pixel&255)})
	color_sync_hex(dialog)
	if g.trace_input {fmt.printf("screen color=%s\n", color_hex(dialog.color))}
}

color_screen_cancel :: proc(dialog: ^Color_Dialog) {
	if dialog.screen_reply == nil {return}
	_ = os.process_kill(dialog.screen_process)
	_, _ = os.process_wait(dialog.screen_process)
	os.close(dialog.screen_reply)
	dialog.screen_reply = nil
}
