#+build windows
package platform

import "core:slice"
import win32 "core:sys/windows"
import "core:testing"

@(test)
win32_drop_text_validates_medium_bounds :: proc(t: ^testing.T) {
	text_to_send := win32_unicode_transfer_text("a\n😀\r\nb")
	win_units := [?]u16{'a', '\r', '\n', 0xd83d, 0xde00, '\r', '\n', 'b'}
	testing.expect(t, slice.equal(text_to_send, win_units[:]))
	data := [?]u16{'a', '\r', '\n', 0xd83d, 0xde00, 0, 'x'}
	handle := win32.HGLOBAL(win32.GlobalAlloc(win32.GMEM_MOVEABLE, size_of(data)))
	if !testing.expect(t, handle != nil) {return}
	defer win32.GlobalFree(rawptr(handle))
	ptr := cast(^[len(data)]u16)win32.GlobalLock(handle)
	if !testing.expect(t, ptr != nil) {return}
	ptr^ = data
	win32.GlobalUnlock(handle)

	text, ok := win32_read_drop_text(handle)
	testing.expect(t, ok)
	testing.expect_value(t, text, "a\n😀")

	ptr = cast(^[len(data)]u16)win32.GlobalLock(handle)
	if !testing.expect(t, ptr != nil) {return}
	units := (cast([^]u16)ptr)[:int(win32.GlobalSize(handle))/size_of(u16)]
	for &unit in units {unit = 'x'}
	win32.GlobalUnlock(handle)
	_, ok = win32_read_drop_text(handle)
	testing.expect(t, !ok, "unterminated text must be rejected within the HGLOBAL")
}

@(test)
win32_drop_copy_policy_and_owned_events :: proc(t: ^testing.T) {
	b, ok := win32_backend_init(context.allocator)
	if !testing.expect(t, ok) {return}
	defer win32_shutdown(b)
	handle, created := win32_create_window(b, {width = 120, height = 80, flags = {.Hidden}})
	if !testing.expect(t, created) {return}
	w := win32_find_window(b, handle)
	if !testing.expect(t, w.drop_target != nil, "OLE must register a target in a desktop session") {return}

	effect := DROPEFFECT_MOVE
	testing.expect(t, !win32_drop_accepts_copy(w.drop_target, &effect))
	testing.expect_value(t, effect, DROPEFFECT_NONE)
	effect = DROPEFFECT_MOVE | DROPEFFECT_COPY
	testing.expect(t, win32_drop_accepts_copy(w.drop_target, &effect))
	b.outbound_drag = w.hwnd
	testing.expect(t, !win32_drop_accepts_copy(w.drop_target, &effect), "source window must reject its own desktop drag")
	b.outbound_drag = nil
	testing.expect(t, win32_set_external_drop_enabled(b, handle, false))
	effect = DROPEFFECT_COPY
	testing.expect(t, !win32_drop_accepts_copy(w.drop_target, &effect))

	text := [?]u8{'o', 'w', 'n', 'e', 'd'}
	win32_emit(b, {window = handle, payload = Event_Drop_Text{text = string(text[:])}})
	text[0] = 'X'
	called := false
	sink := Event_Sink{data = &called, push = proc(data: rawptr, ev: Event) {
		if payload, ok := ev.payload.(Event_Drop_Text); ok {
			(cast(^bool)data)^ = payload.text == "owned"
		}
	}}
	win32_flush_deferred(b, sink)
	testing.expect(t, called, "a deferred drop must own its payload until dispatch")
}