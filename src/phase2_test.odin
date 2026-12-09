package sati

import "core:encoding/endian"
import "core:testing"
import "core:unicode/utf8"
import "core:encoding/json"
import "core:strings"

@(test)
utf8_utf16_roundtrip_and_surrogate_pair_safety :: proc(t: ^testing.T) {
	// "A" (1u16, 1b) + "中" (1u16, 3b) + "e\u0301" (2u16, 3b) + "ש" (1u16, 2b) + "😀" (2u16, 4b) + "Z" (1u16, 1b)
	sample := "A中e\u0301ש😀Z"
	testing.expect_value(t, utf16_len(sample), 8)

	// Walk every rune boundary and verify exact roundtrip.
	i := 0
	for i <= len(sample) {
		u16_off := utf8_byte_to_utf16_unit(sample, i)
		back := utf16_unit_to_utf8_byte(sample, u16_off)
		testing.expect_value(t, back, i)
		if i == len(sample) {break}
		_, w := utf8.decode_rune_in_string(sample[i:])
		i += w
	}

	// Emoji "😀" starts at byte 9 (UTF-16 unit 5) and ends at byte 13 (UTF-16 unit 7).
	// Targeting UTF-16 unit 6 (middle of surrogate pair) must never slice mid-UTF-8!
	emoji_start := 9
	emoji_end := 13
	testing.expect_value(t, utf8_byte_to_utf16_unit(sample, emoji_start), 5)
	testing.expect_value(t, utf16_unit_to_utf8_byte(sample, 6, snap_forward = false), emoji_start)
	testing.expect_value(t, utf16_unit_to_utf8_byte(sample, 6, snap_forward = true), emoji_end)

	// Multi-codepoint ZWJ family emoji "👨‍👩‍👧‍👦"
	family := "a👨‍👩‍👧‍👦b"
	testing.expect_value(t, utf8_byte_to_utf16_unit(family, len(family) - 1), utf16_len(family) - 1)
	testing.expect_value(t, utf16_unit_to_utf8_byte(family, 2, snap_forward = false), 1)
}

@(test)
rich_clipboard_utf8_span_payload :: proc(t: ^testing.T) {
	value := "A😀&B"
	spans := [?]Rich_Span{{0, 1, .Italic}, {1, 5, .Bold}, {6, 7, .Underline}, {6, 7, .Strike}}
	encoded, marshal_err := json.marshal(Rich_Clipboard{text = value, spans = spans[:]}, allocator = context.temp_allocator)
	testing.expect(t, marshal_err == nil)
	testing.expect(t, strings.contains(string(encoded), `"mark":0`))
	testing.expect(t, strings.contains(string(encoded), `"mark":1`))
	testing.expect(t, strings.contains(string(encoded), `"mark":2`))
	testing.expect(t, strings.contains(string(encoded), `"mark":3`))
	payload := `{"text":"A😀&B","spans":[{"start":1,"end":5,"mark":0},{"start":6,"end":7,"mark":2}]}`
	clip: Rich_Clipboard
	err := json.unmarshal(transmute([]u8)payload, &clip, allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	testing.expect_value(t, clip.text, value)
	testing.expect_value(t, len(clip.spans), 2)
	if len(clip.spans) == 2 {
		testing.expect_value(t, clip.spans[0].start, 1)
		testing.expect_value(t, clip.spans[0].end, 5)
		testing.expect(t, clip.spans[0].mark == .Bold)
		testing.expect(t, clip.spans[1].mark == .Underline)
	}
}

@(test)
text_command_pipeline_parity_and_undo :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hi 😀!"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = true, ctx = &ctx)

	// 1. Replace "😀" (UTF-16 [3, 5)) with "🚀"
	text_bridge_push_command(state, {
		kind              = .Replace_Range_UTF16,
		expected_revision = state.text_bridge.revision,
		text              = "🚀",
		start_u16         = 3,
		end_u16           = 5,
	})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.changed)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!")

	// 2. Composition + Finish_Composition
	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, start_u16 = 6, end_u16 = 6})
	text_bridge_push_command(state, {kind = .Set_Composition, text = "ok", start_u16 = 0, end_u16 = 2})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.composing)
	if !testing.expect(t, end_frame(&ctx)) {return}

	text_bridge_push_command(state, {kind = .Finish_Composition})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.changed && !res.composing)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!ok")

	// 3. Delete_Surrounding_UTF16 (1 codepoint before caret at end -> deletes 'k')
	text_bridge_push_command(state, {kind = .Delete_Surrounding_UTF16, start_u16 = 1, end_u16 = 0, in_codepoints = true})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!o")

	// 4. Undo & Redo
	text_bridge_push_command(state, {kind = .Undo})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!ok")

	text_bridge_push_command(state, {kind = .Redo})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 🚀!o")

	// 5. Select_All + Copy + Paste + Submit
	text_bridge_push_command(state, {kind = .Select_All})
	text_bridge_push_command(state, {kind = .Copy})
	text_bridge_push_command(state, {kind = .Submit})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.submitted)
	if !testing.expect(t, end_frame(&ctx)) {return}
	clip, ok := get_clipboard_text(context.temp_allocator, &ctx)
	testing.expect(t, ok)
	testing.expect_value(t, clip, "hi 🚀!o")
}

@(test)
text_bridge_stale_revision_rejection :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("abc"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = true, ctx = &ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	rev1 := state.text_bridge.revision
	testing.expect(t, rev1 > 0)

	// Mutate text so revision advances (move caret to end first since visible focus selects all).
	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, expected_revision = rev1, start_u16 = 3, end_u16 = 3})
	text_bridge_push_command(state, {kind = .Commit_Text, expected_revision = rev1, text = "d"})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "abcd")
	testing.expect(t, state.text_bridge.revision > rev1)

	// Stale Replace_Range_UTF16 with old rev1 must be ignored.
	text_bridge_push_command(state, {kind = .Replace_Range_UTF16, expected_revision = rev1, text = "X", start_u16 = 0, end_u16 = 1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, !res.changed)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "abcd")

	// Direct Select_All + Copy with stale revision still executes.
	text_bridge_push_command(state, {kind = .Select_All, expected_revision = rev1})
	text_bridge_push_command(state, {kind = .Copy, expected_revision = rev1})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	clip, _ := get_clipboard_text(context.temp_allocator, &ctx)
	testing.expect_value(t, clip, "abcd")
}

@(test)
text_bridge_password_masking_and_snapshot_pack :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("secret"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.password = true

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "pw", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("pw", visible = true, ctx = &ctx)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "pw", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	sync_count := state.headless_platform.text_bridge_sync_count
	testing.expect(t, sync_count >= 1)
	snap := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, snap.active && snap.password)
	testing.expect(t, !snap.can_cut && !snap.can_copy)
	testing.expect_value(t, snap.text_utf8, "••••••")

	packed, pok := text_bridge_pack_snapshot(&snap, context.temp_allocator)
	testing.expect(t, pok)
	testing.expect_value(t, len(packed), 132 + len("••••••"))
	got_rev, _ := endian.get_u64(packed[0:8], .Little)
	testing.expect_value(t, got_rev, snap.revision)

	// Unchanged frame skips duplicate text_bridge_sync.
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "pw", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, state.headless_platform.text_bridge_sync_count, sync_count)
}

@(test)
text_input_password_kind_masks_and_disables_export :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)
	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("secret"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.input_kind = .Password
	cfg.autocorrect = true
	doc: Rich_Text
	cfg.rich = &doc
	append(&doc.spans, Rich_Span{0, len(buf), .Bold})
	defer rich_text_destroy(&doc)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "kind-password", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("kind-password", visible = true, ctx = &ctx)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "kind-password", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	snap := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, snap.password)
	testing.expect(t, !snap.can_copy && !snap.can_cut)
	testing.expect(t, snap.text_utf8 == "••••••")
	testing.expect(t, !snap.autocorrect)
	testing.expect(t, state.text_edit.rich == nil && state.text_edit.rich_buffer == nil)
}

@(test)
text_input_desktop_edit_context_menu :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 300, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("copy me"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	// Right-click opens built-in Edit context menu at {20, 15}.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {20, 15}, button = .Right})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {20, 15}, button = .Right})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// "Select All" is index 7: y = 15 + 4(pad) + 5*(26+2) + 2*(5+2) + 13 = 186.
	input_push(&state.interaction, {kind = .Pointer_Down, position = {40, 186}, button = .Left})
	input_push(&state.interaction, {kind = .Pointer_Up, position = {40, 186}, button = .Left})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, res.selection, Text_Selection{0, len("copy me")})
}

@(test)
text_bridge_composing_snapshot_and_key_commands :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hi"))

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	// 1. Set_Composition: snapshot must expose composing text & caret at comp_end.
	text_bridge_push_command(state, {
		kind           = .Set_Composition,
		seq            = 1,
		text           = " 😀",
		cursor_pos_u16 = 1,
		has_cursor_pos = true,
	})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	testing.expect(t, res.composing)
	if !testing.expect(t, end_frame(&ctx)) {return}

	snap := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect_value(t, snap.ack_seq, u64(1))
	testing.expect_value(t, snap.text_utf8, "hi 😀")
	testing.expect_value(t, snap.comp_start_u16, i32(2))
	testing.expect_value(t, snap.comp_end_u16, i32(5))
	testing.expect_value(t, snap.sel_start_u16, i32(5))
	testing.expect_value(t, snap.sel_end_u16, i32(5))

	// 2. Geometry-only change (show_handles) must not bump revision.
	rev_before := snap.revision
	state.text_bridge.show_handles = true
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, state.text_bridge.revision, rev_before)

	// 3. Key_Left (commits composition) + Shift+Key_Left (selects "😀") + Backspace (deletes selection).
	text_bridge_push_command(state, {kind = .Key_Left, seq = 2, start_u16 = 0})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi 😀")

	text_bridge_push_command(state, {kind = .Key_Right, seq = 3, start_u16 = 0})
	text_bridge_push_command(state, {kind = .Key_Left, seq = 4, start_u16 = 1}) // shift
	text_bridge_push_command(state, {kind = .Backspace, seq = 5})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "hi ")

	// 4. Inline Paste payload replaces selection.
	text_bridge_push_command(state, {kind = .Select_All, seq = 6})
	text_bridge_push_command(state, {kind = .Paste, seq = 7, text = "pasted full line"})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, DEFAULT_TEXT_INPUT, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect_value(t, string(buf[:]), "pasted full line")
	testing.expect_value(t, state.text_bridge.last_applied_seq, u64(7))
}

@(test)
text_input_selection_drag_edge_autoscroll :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	// 1. Single-line horizontal auto-scroll right & left.
	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.box.width = fixed(120)
	cfg.box.height = fixed(30)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	// Start at scroll.x = 0, drag End handle past right edge (x = 140).
	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, start_u16 = 0, end_u16 = 2})
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .End, pos_dp = {140, 15}, drag_done = false})
	for _ in 0 ..< 5 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "ti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	snap_right := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, snap_right.sel_end_u16 > 10)

	// Drag Start handle past left edge (x = -20) to scroll back left.
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {-20, 15}, drag_done = false})
	for _ in 0 ..< 10 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&buf, cfg, "ti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	snap_left := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect_value(t, snap_left.sel_start_u16, i32(0))
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {10, 15}, drag_done = true})

	// 2. Multiline vertical auto-scroll down & up.
	mbuf: [dynamic]u8
	defer delete(mbuf)
	append(&mbuf, ..transmute([]u8)string("line1\nline2\nline3\nline4\nline5\nline6\nline7\nline8\nline9\nline10"))
	mcfg := DEFAULT_TEXT_INPUT
	mcfg.box.width = fixed(180)
	mcfg.box.height = fixed(50)
	mcfg.multiline = true

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&mbuf, mcfg, "mti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("mti", visible = false, ctx = &ctx)

	text_bridge_push_command(state, {kind = .Set_Selection_UTF16, start_u16 = 0, end_u16 = 3})
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .End, pos_dp = {40, 90}, drag_done = false})
	for _ in 0 ..< 10 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&mbuf, mcfg, "mti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	msnap_down := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect(t, msnap_down.sel_end_u16 > 25)

	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {0, -20}, drag_done = false})
	for _ in 0 ..< 15 {
		state.headless_time_ns += 16_000_000
		if !testing.expect(t, begin_frame(&ctx)) {return}
		_ = text_input(&mbuf, mcfg, "mti", &ctx)
		if !testing.expect(t, end_frame(&ctx)) {return}
	}
	msnap_up := text_bridge_read_snapshot(state, context.temp_allocator)
	testing.expect_value(t, msnap_up.sel_start_u16, i32(0))
	text_bridge_push_command(state, {kind = .Drag_Handle, handle_kind = .Start, pos_dp = {40, 10}, drag_done = true})
}

@(test)
text_input_long_press_drag_and_cancel :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("alpha beta gamma delta"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.box.width = fixed(260)

	// Frame 1: establish element bounds.
	state.headless_time_ns = 1_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}

	// Touch down on "beta" and wait past LONG_PRESS_NS.
	touch_handle_down(state, 1, {56, 15}, state.headless_time_ns)
	state.headless_time_ns += LONG_PRESS_NS + 1_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	res := text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, res.focused)
	testing.expect(t, state.text_edit.long_press_dragging)
	testing.expect(t, !state.text_bridge.show_edit_menu)
	anchor_min, anchor_max, _ := text_selection_bounds(state.text_edit.drag_anchor)
	testing.expect(t, anchor_min > 0 && anchor_max > anchor_min)

	// Drag forward without lifting: selection extends past anchor word.
	state.headless_time_ns += 16_000_000
	touch_handle_move(state, 1, {160, 15}, state.headless_time_ns)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	fwd_min, fwd_max, _ := text_selection_bounds(state.text_edit.selection)
	testing.expect_value(t, fwd_min, anchor_min)
	testing.expect(t, fwd_max > anchor_max)
	testing.expect(t, !state.text_bridge.show_edit_menu)

	// Drag backward across the anchor word: selection includes "alpha" and keeps "beta".
	state.headless_time_ns += 16_000_000
	touch_handle_move(state, 1, {12, 15}, state.headless_time_ns)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	bwd_min, bwd_max, _ := text_selection_bounds(state.text_edit.selection)
	testing.expect_value(t, bwd_min, 0)
	testing.expect_value(t, bwd_max, anchor_max)

	// Release: ends drag, shows handles and floating edit menu.
	state.headless_time_ns += 16_000_000
	touch_handle_up(state, 1, {12, 15}, state.headless_time_ns)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !state.text_edit.long_press_dragging)
	testing.expect(t, state.text_bridge.show_handles)
	testing.expect(t, state.text_bridge.show_edit_menu)

	// System cancel mid-drag stops active drag and preserves selection.
	state.headless_time_ns += 500_000_000
	touch_handle_down(state, 2, {56, 15}, state.headless_time_ns)
	state.headless_time_ns += LONG_PRESS_NS + 1_000_000
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, state.text_edit.long_press_dragging)

	touch_handle_cancel(state, 2)
	testing.expect(t, !state.text_edit.long_press_dragging)
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	cancel_min, cancel_max, _ := text_selection_bounds(state.text_edit.selection)
	testing.expect(t, cancel_max > cancel_min)
}

@(test)
text_input_focus_loss_clears_composition :: proc(t: ^testing.T) {
	ctx: Context
	if !testing.expect(t, init_headless(320, 200, ctx = &ctx) == .None) {return}
	defer deinit(&ctx)
	state := get_context_state(&ctx)

	buf: [dynamic]u8
	defer delete(buf)
	append(&buf, ..transmute([]u8)string("hello"))
	cfg := DEFAULT_TEXT_INPUT
	cfg.box.width = fixed(200)

	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	set_focus("ti", visible = false, ctx = &ctx)

	text_bridge_push_command(state, {kind = .Set_Composing_Region_UTF16, start_u16 = 0, end_u16 = 5})
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, state.text_edit.composition.active)

	state.interaction.focus = {}
	if !testing.expect(t, begin_frame(&ctx)) {return}
	_ = text_input(&buf, cfg, "ti", &ctx)
	if !testing.expect(t, end_frame(&ctx)) {return}
	testing.expect(t, !state.text_edit.composition.active)
}
