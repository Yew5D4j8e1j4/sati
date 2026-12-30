#+build !js
package platform

import "core:os"
import "core:strings"
import "core:testing"

@(test)
event_queue_push_drain_preserves_order :: proc(t: ^testing.T) {
	q: Event_Queue
	queue_init(&q)
	defer queue_destroy(&q)

	sink := queue_sink(&q)
	sink.push(sink.data, Event{
		window       = Window_Handle(1),
		timestamp_ns = 100,
		payload      = Event_Window_Resize{geometry = {1010, 690, 1010, 690, 1.0}},
	})
	sink.push(sink.data, Event{
		window       = Window_Handle(1),
		timestamp_ns = 200,
		payload      = Event_Pointer_Button{x = 42, y = 18, button = .Left, pressed = true, clicks = 1},
	})
	sink.push(sink.data, Event{
		window       = Window_Handle(1),
		timestamp_ns = 300,
		payload      = Event_Key{key = .K, mods = {.Ctrl}, pressed = true},
	})

	testing.expect_value(t, queue_len(&q), 3)

	drained: [dynamic]Event
	defer delete(drained)
	n := queue_drain(&q, &drained)
	testing.expect_value(t, n, 3)
	testing.expect_value(t, queue_len(&q), 0)
	testing.expect_value(t, drained[0].timestamp_ns, u64(100))
	testing.expect_value(t, drained[1].timestamp_ns, u64(200))
	testing.expect_value(t, drained[2].timestamp_ns, u64(300))

	_, ok0 := drained[0].payload.(Event_Window_Resize)
	btn, ok1 := drained[1].payload.(Event_Pointer_Button)
	key, ok2 := drained[2].payload.(Event_Key)
	testing.expect(t, ok0 && ok1 && ok2)
	testing.expect_value(t, btn.button, Mouse_Button.Left)
	testing.expect_value(t, key.key, Key.K)
	testing.expect(t, is_modifier_key(.Left_Ctrl))
	testing.expect(t, !is_modifier_key(.K))
	testing.expect_value(t, key_name(.K), "K")
}

@(test)
embedded_host_backend_works_without_window_procs :: proc(t: ^testing.T) {
	Mock_Host :: struct {
		last_cursor: Cursor_Kind,
		woke:        bool,
	}
	host: Mock_Host
	backend := Backend{
		data = &host,
		capabilities = proc(data: rawptr) -> Capabilities {return {}},
		apply_output = proc(data: rawptr, handle: Window_Handle, out: ^Output) {
			h := cast(^Mock_Host)data
			h.last_cursor = out.cursor
		},
		wake_up = proc(data: rawptr) {
			h := cast(^Mock_Host)data
			h.woke = true
		},
	}

	testing.expect(t, backend.create_window == nil)
	testing.expect(t, .Popup_Windows not_in backend.capabilities(backend.data))
	out := Output{cursor = .Text}
	backend.apply_output(backend.data, INVALID_WINDOW, &out)
	backend.wake_up(backend.data)
	testing.expect_value(t, host.last_cursor, Cursor_Kind.Text)
	testing.expect(t, host.woke)
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(test)
	wayland_mouse_clicks_use_time_distance_button_and_surface :: proc(t: ^testing.T) {
		wb := Wayland_Backend{pointer_focus = 1, pointer_x = 22, pointer_y = 30}
		testing.expect_value(t, wb_pointer_click(&wb, .Left, 100), u8(1))
		wb.pointer_y += WB_DOUBLE_CLICK_DISTANCE
		testing.expect_value(t, wb_pointer_click(&wb, .Left, 101), u8(2))
		testing.expect_value(t, wb_pointer_click(&wb, .Left, 102), u8(1))
		testing.expect_value(t, wb_pointer_click(&wb, .Left, 102 + WB_DOUBLE_CLICK_INTERVAL_MS), u8(1))
		wb.pointer_x += WB_DOUBLE_CLICK_DISTANCE + 1
		testing.expect_value(t, wb_pointer_click(&wb, .Left, 503), u8(1))
		testing.expect_value(t, wb_pointer_click(&wb, .Right, 504), u8(1))
		wb.pointer_focus = 2
		testing.expect_value(t, wb_pointer_click(&wb, .Right, max(u32)), u8(1))
		testing.expect_value(t, wb_pointer_click(&wb, .Right, 0), u8(2))
	}

	@(test)
	wayland_drag_requires_the_live_primary_grab_on_the_origin :: proc(t: ^testing.T) {
		wb := Wayland_Backend{pointer_focus = 1}
		wb_pointer_button(&wb, nil, 10, 100, 0x110, 1)
		wb_pointer_button(&wb, nil, 11, 101, 0x111, 1)
		serial, ok := wayland_drag_serial(&wb, 1)
		testing.expect(t, ok)
		testing.expect_value(t, serial, u32(10))
		_, ok = wayland_drag_serial(&wb, 2)
		testing.expect(t, !ok)
		wb.outbound_drag_window = 1
		_, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, !ok)
		wb.outbound_drag_window = INVALID_WINDOW
		wb_pointer_button(&wb, nil, 12, 102, 0x110, 0)
		_, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, !ok)
		wb_pointer_button(&wb, nil, 13, 103, 0x110, 1)
		_, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, !ok)
		wb_pointer_button(&wb, nil, 14, 104, 0x111, 0)
		wb_pointer_button(&wb, nil, 15, 105, 0x110, 0)
		_, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, !ok)

		wb.touch_points[0] = {active = true, window = 1, serial = 16}
		serial, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, ok)
		testing.expect_value(t, serial, u32(16))
		_, ok = wayland_drag_serial(&wb, 2)
		testing.expect(t, !ok)
		wb.touch_points[1] = {active = true, window = 1, serial = 17}
		_, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, !ok)
		wb_touch_cancel(&wb, nil)
		_, ok = wayland_drag_serial(&wb, 1)
		testing.expect(t, !ok)
	}

	@(test)
	wayland_escape_routes_to_the_active_drag_source :: proc(t: ^testing.T) {
		cancelled := 0
		wb := Wayland_Backend{
			keyboard_focus = 2,
			outbound_drag_window = 1,
			cancel_outbound_drag_data = &cancelled,
			cancel_outbound_drag = proc(data: rawptr) -> bool {
				(cast(^int)data)^ += 1
				return true
			},
		}
		q: Event_Queue
		queue_init(&q)
		defer queue_destroy(&q)
		wb.active_sink = queue_sink(&q)

		key := Event_Key{key = .Escape, pressed = true}
		wb_emit_key(&wb, &key, 1)
		testing.expect_value(t, cancelled, 0)
		testing.expect_value(t, queue_len(&q), 1)

		wb.keyboard_focus = 1
		wb_emit_key(&wb, &key, 2)
		testing.expect_value(t, cancelled, 1)
		testing.expect_value(t, queue_len(&q), 1)

		key = {key = .K, pressed = true}
		wb_emit_key(&wb, &key, 3)
		testing.expect_value(t, queue_len(&q), 2)
	}

	@(test)
	wayland_drop_delivery_validates_and_normalizes_offers :: proc(t: ^testing.T) {
		Delivery :: struct {
			files: [dynamic]string,
			text: string,
			text_count: int,
		}
		delivery: Delivery
		defer {
			for path in delivery.files {delete(path)}
			delete(delivery.files)
			delete(delivery.text)
		}

		wb := Wayland_Backend{allocator = context.allocator}
		window := WL_Window{handle = 1, visible = true, drop_enabled = true}
		windows := [?]^WL_Window{&window}
		append(&wb.windows, ..windows[:])
		defer delete(wb.windows)
		wb.active_sink = {
			data = &delivery,
			push = proc(data: rawptr, event: Event) {
				d := cast(^Delivery)data
				#partial switch p in event.payload {
				case Event_Drop_File: append(&d.files, strings.clone(p.path))
				case Event_Drop_Text:
					d.text = strings.clone(p.text)
					d.text_count += 1
				}
			},
		}

		deliver :: proc(wb: ^Wayland_Backend, mime, data: string) -> bool {
			bytes: [dynamic]u8
			append(&bytes, ..transmute([]u8)data)
			defer delete(bytes)
			return wb_deliver_drop(wb, {window = 1, mime = mime, bytes = bytes})
		}
		testing.expect(t, deliver(&wb, "text/uri-list", "# comment\r\nfile:///tmp/first%20file\r\nfile://localhost/tmp/second%23file\nfile://remote/tmp/file\nhttps://example.com\nfile:///tmp/bad%00file\nfile:///tmp/bad%2\nfile:///tmp/file?query"))
		testing.expect_value(t, len(delivery.files), 2)
		if len(delivery.files) == 2 {
			testing.expect_value(t, delivery.files[0], "/tmp/first file")
			testing.expect_value(t, delivery.files[1], "/tmp/second#file")
		}
		testing.expect(t, deliver(&wb, "text/plain;charset=utf-8", "café\r\nsecond line"))
		testing.expect_value(t, delivery.text, "café\nsecond line")
		testing.expect(t, !deliver(&wb, "text/plain", "invalid \xff"))
		testing.expect(t, !deliver(&wb, "text/plain", "embedded\x00nul"))
		testing.expect(t, !deliver(&wb, "text/uri-list", "https://example.com"))
		testing.expect(t, !deliver(&wb, "application/octet-stream", "arbitrary bytes"))
		testing.expect_value(t, delivery.text_count, 1)
		testing.expect_value(t, len(delivery.files), 2)

		window.drop_enabled = false
		testing.expect(t, !deliver(&wb, "text/plain", "disabled"))
		window.drop_enabled = true
		modal := WL_Window{handle = 2, modal_parent = 1}
		append(&wb.windows, &modal)
		testing.expect(t, !deliver(&wb, "text/plain", "blocked by modal"))
		testing.expect_value(t, delivery.text_count, 1)
	}
	@(test)
	wayland_ime_surrounding_text_is_utf8_and_bounded :: proc(t: ^testing.T) {
		text := "Aé候😀Z"
		selected, cursor, anchor := wb_ime_surrounding_text(text, 6, 3)
		testing.expect_value(t, selected, text)
		testing.expect_value(t, cursor, i32(6))
		testing.expect_value(t, anchor, i32(3))

		bytes: [6000]u8
		for i in 0 ..< len(bytes) / 3 {copy(bytes[i * 3:][:3], "候")}
		text = string(bytes[:])
		selected, cursor, anchor = wb_ime_surrounding_text(text, 5997, 0)
		testing.expect(t, len(selected) <= 4000 && len(selected) >= 3996)
		testing.expect_value(t, len(selected) % 3, 0)
		testing.expect_value(t, int(cursor) % 3, 0)
		testing.expect_value(t, int(anchor) % 3, 0)
		testing.expect(t, cursor > anchor && int(cursor) <= len(selected))
	}

	@(test)
	wayland_keysym_and_cursor_shape_mapping :: proc(t: ^testing.T) {
		testing.expect_value(t, xkb_keysym_to_key('k'), Key.K)
		testing.expect_value(t, xkb_keysym_to_key('K'), Key.K)
		testing.expect_value(t, xkb_keysym_to_key(0xff0d), Key.Enter)
		testing.expect_value(t, xkb_keysym_to_key(0xff1b), Key.Escape)
		testing.expect_value(t, xkb_keysym_to_key(0xffe3), Key.Left_Ctrl)
		testing.expect_value(t, cursor_kind_to_wp_shape(.Default), u32(1))
		testing.expect_value(t, cursor_kind_to_wp_shape(.Pointer), u32(4))
		testing.expect_value(t, cursor_kind_to_wp_shape(.Text), u32(9))
		testing.expect_value(t, cursor_kind_to_wp_shape(.Resize_Horizontal), u32(26))
		testing.expect_value(t, cursor_kind_to_wp_shape(.None), u32(0))
	}

	@(test)
	wayland_native_backend_live_smoke_test :: proc(t: ^testing.T) {
		if os.get_env("WAYLAND_DISPLAY", context.temp_allocator) == "" {return}

		wb, ok := wayland_backend_init()
		testing.expect(t, ok)
		if !ok {return}
		defer wayland_backend_destroy(wb)

		b := wayland_backend(wb)
		testing.expect(t, wb.seat != nil)
		testing.expect(t, wb.data_device != nil)
		testing.expect(t, wb.cursor_shape_manager != nil)
		testing.expect(t, wb.fractional_scale_manager != nil)
		testing.expect(t, wb.viewporter != nil)
		testing.expect(t, wb.xdg_exporter != nil)
		testing.expect(t, wb.xdg_activation != nil)
		testing.expect(t, wb.linux_dmabuf != nil)
		testing.expect(t, wb.text_input != nil)

		// Create a real toplevel window + modal dialog child
		win_h, win_ok := b.create_window(b.data, {
			title = "Sati Native Wayland Test",
			app_id = "org.sati.native-test",
			width = 321,
			height = 200,
			role = .Toplevel,
			flags = {.Resizable},
		})
		testing.expect(t, win_ok && win_h != INVALID_WINDOW)
		if !win_ok {return}
		defer b.destroy_window(b.data, win_h)

		dlg_h, dlg_ok := b.create_window(b.data, {
			title = "Modal Dialog",
			width = 200,
			height = 120,
			role = .Dialog,
			flags = {.Modal, .Resizable},
			parent = win_h,
		})
		testing.expect(t, dlg_ok && dlg_h != INVALID_WINDOW)
		if dlg_ok {defer b.destroy_window(b.data, dlg_h)}
		if dlg_ok && wb.wm_dialog != nil {
			testing.expect(t, wb_find_window(wb, dlg_h).dialog != nil)
		}

		// Wake up pipe + wait_events must return promptly without blocking
		q: Event_Queue
		queue_init(&q)
		defer queue_destroy(&q)
		b.wake_up(b.data)
		_ = b.wait_events(b.data, 100, queue_sink(&q))

		// A window must receive its initial configure before it can attach.
		pres, pres_ok := b.create_presenter(b.data, win_h)
		testing.expect(t, pres_ok)
		if !pres_ok {return}
		for _ in 0..<10 {
			if pres.ready(pres.data) {break}
			_ = b.wait_events(b.data, 100, queue_sink(&q))
		}
		testing.expect(t, pres.ready(pres.data))
		testing.expect(t, wayland_backend_exported_handle(wb, win_h) != "")
		g := b.window_geometry(b.data, win_h)
		// No event dispatch inside acquire: each commit keeps its slot busy
		// until the event loop processes a compositor release.
		for i in 0..<BUFFER_COUNT {
			buf, front, slot_dirty, full, acq_ok := pres.acquire_target(pres.data, int(g.pixel_w), int(g.pixel_h))
			testing.expect(t, acq_ok)
			if i == 0 {
				testing.expect(t, full && len(front.pixels) == 0)
			} else {
				testing.expect(t, !full && len(front.pixels) == buf.stride * int(g.pixel_h) && len(slot_dirty) > 0)
			}
			if !acq_ok {return}
			testing.expect_value(t, buf.stride, (int(g.pixel_w) + 63) & ~int(63))
			testing.expect_value(t, len(buf.pixels), buf.stride * int(g.pixel_h))
			for &px in buf.pixels {px = 0xffeff0f1}
			dmg := [1]Damage_Rect{{0, 0, buf.width, buf.height}}
			res := pres.present_target(pres.data, buf, dmg[:], true)
			testing.expect_value(t, res, Presenter_Result.Presented)
		}
		testing.expect(t, !pres.ready(pres.data))
		for _ in 0..<10 {
			if pres.ready(pres.data) {break}
			_ = b.wait_events(b.data, 100, queue_sink(&q))
		}
		testing.expect(t, pres.ready(pres.data))

		// Exercise cursor + IME output application
		out := Output{
			cursor = .Pointer,
			text_input = {active = true, x = 10, y = 10, w = 120, h = 24},
		}
		b.apply_output(b.data, win_h, &out)
		b.poll_events(b.data, queue_sink(&q))
	}

	@(test)
	wayland_fractional_scale_rounding_and_touch_state :: proc(t: ^testing.T) {
		// Verify halfway-away-from-zero pixel rounding per fractional-scale-v1 spec.
		w := WL_Window{width = 101, height = 51, scale = 1, viewport = Proxy(uintptr(1)), fractional_scale_120 = 180} // 1.5x
		g15 := wb_window_geom(&w)
		testing.expect_value(t, g15.pixel_w, i32(152)) // 101 * 1.5 = 151.5 -> 152
		testing.expect_value(t, g15.pixel_h, i32(77))  // 51 * 1.5 = 76.5 -> 77
		testing.expect_value(t, g15.scale, f32(1.5))

		w.fractional_scale_120 = 150 // 1.25x
		g125 := wb_window_geom(&w)
		testing.expect_value(t, g125.pixel_w, i32(126)) // 101 * 1.25 = 126.25 -> 126
		testing.expect_value(t, g125.pixel_h, i32(64))  // 51 * 1.25 = 63.75 -> 64

		// Verify wl_touch down -> motion -> up -> cancel dispatch.
		wb: Wayland_Backend
		wb.windows.allocator = context.allocator
		defer delete(wb.windows)
		tw := WL_Window{handle = Window_Handle(7), surface = Proxy(uintptr(0x1000))}
		append(&wb.windows, &tw)

		q: Event_Queue
		queue_init(&q)
		defer queue_destroy(&q)
		wb.active_sink = queue_sink(&q)

		wb_touch_down(&wb, nil, 10, 100, tw.surface, 3, 25600, 51200) // (100.0, 200.0)
		wb_touch_motion(&wb, nil, 116, 3, 28160, 53760)              // (110.0, 210.0)
		wb_touch_up(&wb, nil, 11, 132, 3)
		wb_touch_down(&wb, nil, 12, 140, tw.surface, 4, 12800, 12800)
		wb_touch_cancel(&wb, nil)

		got: [dynamic]Event
		defer delete(got)
		n := queue_drain(&q, &got)
		if !testing.expect_value(t, n, 5) {return}
		t0, ok0 := got[0].payload.(Event_Touch)
		t1, ok1 := got[1].payload.(Event_Touch)
		t2, ok2 := got[2].payload.(Event_Touch)
		t4, ok4 := got[4].payload.(Event_Touch)
		testing.expect(t, ok0 && ok1 && ok2 && ok4)
		testing.expect_value(t, t0.phase, Touch_Phase.Down)
		testing.expect_value(t, t0.x, f32(100))
		testing.expect_value(t, t0.y, f32(200))
		testing.expect_value(t, t1.phase, Touch_Phase.Move)
		testing.expect_value(t, t1.x, f32(110))
		testing.expect_value(t, t2.phase, Touch_Phase.Up)
		testing.expect_value(t, t2.x, f32(110))
		testing.expect_value(t, t4.phase, Touch_Phase.Cancel)
	}
}

@(test)
test_popup_placement_and_wayland_anchor_gravity :: proc(t: ^testing.T) {
	// Verify official xdg-shell.xml enum mappings (5=top_left, 6=bottom_left, 7=top_right, 8=bottom_right).
	a, g := popup_wayland_anchor_gravity(.Below_Start)
	testing.expect(t, a == 6 && g == 8, "Below_Start must use bottom_left(6) anchor + bottom_right(8) gravity")
	a, g = popup_wayland_anchor_gravity(.Above_End)
	testing.expect(t, a == 7 && g == 5, "Above_End must use top_right(7) anchor + top_left(5) gravity")
	a, g = popup_wayland_anchor_gravity(.Right_Start)
	testing.expect(t, a == 7 && g == 8, "Right_Start must use top_right(7) anchor + bottom_right(8) gravity")

	// Verify flip + slide inside work area {0, 0, 1920, 1080}.
	work := [4]i32{0, 0, 1920, 1080}
	// Normal Below_Start fits below anchor.
	p1 := popup_place_in_work_area({100, 200, 80, 32}, {200, 150}, .Below_Start, work)
	testing.expect(t, p1 == {100, 232}, "Below_Start should place popup directly below anchor")
	// Near bottom edge -> flips above anchor!
	p2 := popup_place_in_work_area({100, 980, 80, 32}, {200, 150}, .Below_Start, work)
	testing.expect(t, p2 == {100, 830}, "Below_Start near bottom edge should flip above anchor")
	// Right_Start near right edge -> flips to left of anchor!
	p3 := popup_place_in_work_area({1800, 300, 80, 32}, {200, 150}, .Right_Start, work)
	testing.expect(t, p3 == {1600, 300}, "Right_Start near right edge should flip to left of anchor")
}
