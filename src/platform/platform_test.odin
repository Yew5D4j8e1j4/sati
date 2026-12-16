package platform

import "core:os"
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
		testing.expect(t, wb.wm_dialog != nil)
		testing.expect(t, wb.text_input != nil)

		// Create a real toplevel window + modal dialog child
		win_h, win_ok := b.create_window(b.data, {
			title = "Sati Native Wayland Test",
			app_id = "org.sati.native-test",
			width = 320,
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

		// Wake up pipe + wait_events must return promptly without blocking
		q: Event_Queue
		queue_init(&q)
		defer queue_destroy(&q)
		b.wake_up(b.data)
		_ = b.wait_events(b.data, 100, queue_sink(&q))

		// Acquire & present a real SHM buffer through Surface_Presenter
		pres, pres_ok := b.create_presenter(b.data, win_h)
		testing.expect(t, pres_ok)
		if pres_ok {
			buf, _, _, acq_ok := pres.acquire_target(pres.data, 320, 200)
			testing.expect(t, acq_ok && len(buf.pixels) == 320 * 200)
			if acq_ok {
				for &px in buf.pixels {px = 0xffeff0f1}
				res := pres.present_target(pres.data, buf, {0, 0, 320, 200}, true)
				testing.expect_value(t, res, Presenter_Result.Presented)
			}
		}

		// Exercise cursor + IME output application
		out := Output{
			cursor = .Pointer,
			text_input = {active = true, x = 10, y = 10, w = 120, h = 24},
		}
		b.apply_output(b.data, win_h, &out)
		b.poll_events(b.data, queue_sink(&q))
	}
}
