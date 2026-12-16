package platform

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
