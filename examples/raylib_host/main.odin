package main

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:strings"
import rl "vendor:raylib"
import sati "../../src"
import plat "../../src/platform"

// Embedded Raylib Host Adapter (~130 lines):
// Raylib owns the OS window, OpenGL context, and main loop.
// Sati runs headless/embedded, receives normalized platform.Events via sati.push_event(),
// renders its UI via the CPU rasterizer into a Raylib Texture2D, and composites on top.
Raylib_Host :: struct {
	allocator: mem.Allocator,
	pixels:    [dynamic]u32,
	rgba_buf:  [dynamic]u8,
	tex:       rl.Texture2D,
	tex_w:     i32,
	tex_h:     i32,
	last_mx:   f32,
	last_my:   f32,
}

raylib_host_init :: proc(allocator := context.allocator) -> Raylib_Host {
	h: Raylib_Host
	h.allocator = allocator
	h.pixels.allocator = allocator
	h.rgba_buf.allocator = allocator
	return h
}

raylib_host_destroy :: proc(h: ^Raylib_Host) {
	if h == nil {return}
	if h.tex.id != 0 {rl.UnloadTexture(h.tex)}
	delete(h.pixels)
	delete(h.rgba_buf)
	h^ = {}
}

raylib_host_backend :: proc(h: ^Raylib_Host) -> plat.Backend {
	return {
		data = h,
		capabilities = proc(_: rawptr) -> plat.Capabilities {return {}},
		apply_output = proc(_: rawptr, _: plat.Window_Handle, out: ^plat.Output) {
			if out == nil {return}
			cursor := rl.MouseCursor.DEFAULT
			#partial switch out.cursor {
			case .Pointer:           cursor = .POINTING_HAND
			case .Text:              cursor = .IBEAM
			case .Resize_Horizontal: cursor = .RESIZE_EW
			case .Resize_Vertical:   cursor = .RESIZE_NS
			case .Not_Allowed:       cursor = .NOT_ALLOWED
			case .Crosshair:         cursor = .CROSSHAIR
			}
			rl.SetMouseCursor(cursor)
		},
		clipboard_get_text = proc(_: rawptr, _: plat.Clipboard_Kind, alloc: mem.Allocator) -> (string, bool) {
			raw := rl.GetClipboardText()
			if raw == nil {return "", false}
			cloned, err := strings.clone(string(raw), alloc)
			return cloned, err == nil
		},
		clipboard_set_text = proc(_: rawptr, _: plat.Clipboard_Kind, text: string) -> bool {
			cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
			if err != nil {return false}
			rl.SetClipboardText(cstr)
			return true
		},
	}
}

raylib_host_pump_events :: proc(h: ^Raylib_Host, ctx: ^sati.Context) {
	pos := rl.GetMousePosition()
	if pos.x != h.last_mx || pos.y != h.last_my {
		h.last_mx, h.last_my = pos.x, pos.y
		sati.push_event({payload = plat.Event_Pointer_Move{x = pos.x, y = pos.y, kind = .Mouse, left_down = rl.IsMouseButtonDown(.LEFT)}}, ctx)
	}

	buttons := [?][2]int{{int(rl.MouseButton.LEFT), int(plat.Mouse_Button.Left)}, {int(rl.MouseButton.RIGHT), int(plat.Mouse_Button.Right)}, {int(rl.MouseButton.MIDDLE), int(plat.Mouse_Button.Middle)}}
	for pair in buttons {
		rb := rl.MouseButton(pair[0])
		sb := plat.Mouse_Button(pair[1])
		if rl.IsMouseButtonPressed(rb) {
			sati.push_event({payload = plat.Event_Pointer_Button{x = pos.x, y = pos.y, button = sb, pressed = true, clicks = 1}}, ctx)
		}
		if rl.IsMouseButtonReleased(rb) {
			sati.push_event({payload = plat.Event_Pointer_Button{x = pos.x, y = pos.y, button = sb, pressed = false, clicks = 1}}, ctx)
		}
	}

	wheel := rl.GetMouseWheelMoveV()
	if wheel.x != 0 || wheel.y != 0 {
		sati.push_event({payload = plat.Event_Pointer_Wheel{x = pos.x, y = pos.y, dx = wheel.x, dy = wheel.y}}, ctx)
	}

	for ch := rl.GetCharPressed(); ch > 0; ch = rl.GetCharPressed() {
		if ch < 0x80 {
			s := fmt.tprintf("%c", rune(ch))
			sati.push_event({payload = plat.Event_Text_Commit{text = s}}, ctx)
		}
	}
}

raylib_host_upload_rgba :: proc(h: ^Raylib_Host, w, h_px: i32, rgba: []u8) {
	if w <= 0 || h_px <= 0 || len(rgba) < int(w * h_px * 4) {return}
	if h.tex.id == 0 || h.tex_w != w || h.tex_h != h_px {
		if h.tex.id != 0 {rl.UnloadTexture(h.tex)}
		img := rl.Image{
			data    = raw_data(rgba),
			width   = w,
			height  = h_px,
			mipmaps = 1,
			format  = .UNCOMPRESSED_R8G8B8A8,
		}
		h.tex = rl.LoadTextureFromImage(img)
		h.tex_w, h.tex_h = w, h_px
	} else {
		rl.UpdateTexture(h.tex, raw_data(rgba))
	}
}

main :: proc() {
	rl.SetConfigFlags({.WINDOW_RESIZABLE})
	rl.InitWindow(960, 600, "Sati Embedded in Raylib")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)

	host := raylib_host_init()
	defer raylib_host_destroy(&host)

	ctx: sati.Context
	if err := sati.init_headless(960, 600, ctx = &ctx); err != .None {
		fmt.eprintln("Failed to initialize headless Sati context:", err)
		return
	}
	defer sati.deinit(&ctx)

	count := 0
	for !rl.WindowShouldClose() {
		temp := runtime.default_temp_allocator_temp_begin()
		defer runtime.default_temp_allocator_temp_end(temp)

		w := rl.GetScreenWidth()
		h := rl.GetScreenHeight()
		sati.set_benchmark_viewport({f32(w), f32(h)}, &ctx)
		raylib_host_pump_events(&host, &ctx)

		if sati.begin_frame(&ctx) {
			if sati.open_box({width = sati.fixed(280), height = sati.fit(), padding = sati.insets(16), child_gap = 12,
			                  layout_direction = .TopToBottom, color = sati.color_from_srgb({0.95, 0.96, 0.97, 0.92}),
			                  corner_radius = sati.corners(8)}, "hud-panel", &ctx) {
				sati.text("Sati HUD inside Raylib", ctx = &ctx)
				if sati.button(fmt.tprintf("Clicks: %d", count), id = "btn", ctx = &ctx) {
					count += 1
				}
				sati.close_box(&ctx)
			}
			if pw, ph, ok := sati.end_frame_to_pixels(&host.rgba_buf, &ctx); ok {
				raylib_host_upload_rgba(&host, i32(pw), i32(ph), host.rgba_buf[:])
			}
		}

		rl.BeginDrawing()
		rl.ClearBackground(rl.Color{24, 33, 43, 255})
		rl.DrawCircle(w / 2, h / 2, 120, rl.Color{40, 92, 119, 255})
		if host.tex.id != 0 {
			rl.DrawTexture(host.tex, 0, 0, rl.WHITE)
		}
		rl.EndDrawing()
	}
}
