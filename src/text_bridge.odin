package sati

import "core:encoding/endian"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:unicode/utf8"

utf8_byte_to_utf16_unit :: proc(s: string, byte_offset: int) -> int {
	limit := clamp(byte_offset, 0, len(s))
	for limit > 0 && limit < len(s) && (s[limit] & 0xC0) == 0x80 {
		limit -= 1
	}
	units := 0
	i := 0
	for i < limit {
		r, w := utf8.decode_rune_in_string(s[i:])
		if w <= 0 {
			i += 1
			units += 1
			continue
		}
		if i + w > limit {break}
		units += r >= 0x10000 ? 2 : 1
		i += w
	}
	return units
}

utf16_unit_to_utf8_byte :: proc(s: string, u16_offset: int, snap_forward := false) -> int {
	if u16_offset <= 0 || len(s) == 0 {return 0}
	units := 0
	i := 0
	for i < len(s) {
		r, w := utf8.decode_rune_in_string(s[i:])
		if w <= 0 {w = 1}
		step := r >= 0x10000 ? 2 : 1
		if units + step > u16_offset {
			if units == u16_offset {return i}
			return snap_forward ? i + w : i
		}
		units += step
		i += w
		if units == u16_offset {return i}
	}
	return len(s)
}

utf16_len :: proc(s: string) -> int {
	return utf8_byte_to_utf16_unit(s, len(s))
}

utf16_advance_codepoints :: proc(s: string, byte_offset: int, delta_codepoints: int) -> int {
	pos := clamp(byte_offset, 0, len(s))
	for pos > 0 && pos < len(s) && (s[pos] & 0xC0) == 0x80 {
		pos -= 1
	}
	if delta_codepoints > 0 {
		rem := delta_codepoints
		for rem > 0 && pos < len(s) {
			_, w := utf8.decode_rune_in_string(s[pos:])
			if w <= 0 {w = 1}
			pos += w
			rem -= 1
		}
	} else if delta_codepoints < 0 {
		rem := -delta_codepoints
		for rem > 0 && pos > 0 {
			pos -= 1
			for pos > 0 && (s[pos] & 0xC0) == 0x80 {
				pos -= 1
			}
			rem -= 1
		}
	}
	return pos
}

utf16_advance_units :: proc(s: string, byte_offset: int, delta_u16: int) -> int {
	cur_u16 := utf8_byte_to_utf16_unit(s, byte_offset)
	target_u16 := max(cur_u16 + delta_u16, 0)
	return utf16_unit_to_utf8_byte(s, target_u16, snap_forward = delta_u16 > 0)
}

Text_Handle_Kind :: enum u8 {
	Caret,
	Start,
	End,
}

Text_Command_Kind :: enum u8 {
	Commit_Text,
	Set_Composition,
	Finish_Composition,
	Replace_Range_UTF16,
	Delete_Surrounding_UTF16,
	Set_Selection_UTF16,
	Set_Composing_Region_UTF16,
	Drag_Handle,
	Cut,
	Copy,
	Paste,
	Select_All,
	Undo,
	Redo,
	Submit,
	Dismiss_Edit_Menu,
	Key_Left,
	Key_Right,
	Key_Up,
	Key_Down,
	Key_Home,
	Key_End,
	Backspace,
	Delete_Forward,
	Paste_Plain,
}

Text_Command :: struct {
	kind:              Text_Command_Kind,
	target_owner:      Element_ID,
	expected_revision: u64,
	seq:               u64,
	text:              string,
	start_u16:         i32,
	end_u16:           i32,
	cursor_pos_u16:    i32,
	has_cursor_pos:    bool,
	in_codepoints:     bool,
	handle_kind:       Text_Handle_Kind,
	pos_dp:            [2]f32,
	drag_done:         bool,
}

Text_Bridge_Snapshot :: struct {
	revision:            u64,
	ack_seq:             u64,
	owner:               Element_ID,
	active:              bool,
	editable:            bool,
	password:            bool,
	multiline:           bool,
	input_kind:          Text_Input_Kind,
	capitalization:      Text_Capitalization,
	autocorrect:         bool,
	return_key:          Text_Return_Key,
	text_utf8:           string,
	sel_start_u16:       i32,
	sel_end_u16:         i32,
	comp_start_u16:      i32,
	comp_end_u16:        i32,
	can_cut:             bool,
	can_copy:            bool,
	can_paste:           bool,
	can_select_all:      bool,
	field_bounds_px:     [4]f32,
	caret_rect_px:       [4]f32,
	sel_start_handle_px: [4]f32,
	sel_end_handle_px:   [4]f32,
	sel_union_rect_px:   [4]f32,
	show_handles:        bool,
	show_edit_menu:      bool,
}

@(private)
Text_Bridge_State :: struct {
	allocator:            mem.Allocator,
	mutex:                sync.Mutex,
	revision:             u64,
	last_applied_seq:     u64,
	snapshot:             Text_Bridge_Snapshot,
	content_hash:         u64,
	visual_hash:          u64,
	pending_snapshot:     Text_Bridge_Snapshot,
	has_pending_snapshot: bool,
	queue:                [dynamic]Text_Command,
	frame_commands:       [dynamic]Text_Command,
	show_handles:                bool,
	show_edit_menu:              bool,
	ime_show_seq:                u32,
	last_published_ime_show_seq: u32,
}

@(private)
text_bridge_init :: proc(tb: ^Text_Bridge_State, allocator: mem.Allocator) {
	tb^ = {allocator = allocator}
	tb.queue.allocator = allocator
	tb.frame_commands.allocator = allocator
	tb.snapshot.comp_start_u16 = -1
	tb.snapshot.comp_end_u16 = -1
}

@(private)
text_bridge_free_snapshot :: proc(snap: ^Text_Bridge_Snapshot, allocator: mem.Allocator) {
	if snap.text_utf8 != "" {
		delete(snap.text_utf8, allocator)
		snap.text_utf8 = ""
	}
}

@(private)
text_bridge_clear_frame_commands :: proc(tb: ^Text_Bridge_State) {
	for &cmd in tb.frame_commands {
		if cmd.text != "" {
			delete(cmd.text, tb.allocator)
			cmd.text = ""
		}
	}
	clear(&tb.frame_commands)
}

@(private)
text_bridge_destroy :: proc(tb: ^Text_Bridge_State) {
	if tb == nil {return}
	sync.mutex_guard(&tb.mutex)
	for &cmd in tb.queue {
		if cmd.text != "" {
			delete(cmd.text, tb.allocator)
			cmd.text = ""
		}
	}
	delete(tb.queue)
	tb.queue = nil
	text_bridge_clear_frame_commands(tb)
	delete(tb.frame_commands)
	tb.frame_commands = nil
	text_bridge_free_snapshot(&tb.snapshot, tb.allocator)
	text_bridge_free_snapshot(&tb.pending_snapshot, tb.allocator)
}

@(private)
text_bridge_has_pending_commands :: proc(tb: ^Text_Bridge_State) -> bool {
	if tb == nil {return false}
	sync.mutex_guard(&tb.mutex)
	return len(tb.queue) > 0
}

@(private)
text_bridge_push_command :: proc(state: ^State, cmd: Text_Command) {
	if state == nil {return}
	tb := &state.text_bridge
	copy_cmd := cmd
	if cmd.text != "" {
		cloned, err := strings.clone(cmd.text, tb.allocator)
		if err != nil {return}
		copy_cmd.text = cloned
	}
	{
		sync.mutex_guard(&tb.mutex)
		if _, err := append(&tb.queue, copy_cmd); err != nil {
			if copy_cmd.text != "" {delete(copy_cmd.text, tb.allocator)}
			return
		}
	}
	request_frame(state.ctx)
}

@(private)
text_bridge_drain_commands :: proc(state: ^State) {
	if state == nil {return}
	tb := &state.text_bridge
	text_bridge_clear_frame_commands(tb)
	sync.mutex_guard(&tb.mutex)
	for cmd in tb.queue {
		_, _ = append(&tb.frame_commands, cmd)
	}
	clear(&tb.queue)
}

@(private)
text_bridge_command_is_stale :: proc(cmd: Text_Command, current_rev: u64) -> bool {
	if cmd.expected_revision == 0 || cmd.expected_revision == current_rev {return false}
	#partial switch cmd.kind {
	case .Cut, .Copy, .Paste, .Paste_Plain, .Select_All, .Undo, .Redo, .Submit, .Dismiss_Edit_Menu:
		return false
	}
	return true
}

@(private)
text_bridge_mask_password :: proc(text: string, allocator: mem.Allocator) -> string {
	if text == "" {return ""}
	count := utf8.rune_count_in_string(text)
	if count <= 0 {return ""}
	bullet :: "•"
	out, err := make([]u8, count * len(bullet), allocator)
	if err != nil {return ""}
	pos := 0
	for _ in 0 ..< count {
		copy(out[pos:], bullet)
		pos += len(bullet)
	}
	return string(out)
}

@(private)
text_bridge_stage_snapshot :: proc(state: ^State, snap: Text_Bridge_Snapshot) {
	if state == nil {return}
	tb := &state.text_bridge
	text_bridge_free_snapshot(&tb.pending_snapshot, tb.allocator)
	next := snap
	next.text_utf8 = ""
	if snap.active && snap.text_utf8 != "" {
		if snap.password {
			next.text_utf8 = text_bridge_mask_password(snap.text_utf8, tb.allocator)
			next.can_cut = false
			next.can_copy = false
		} else {
			next.text_utf8, _ = strings.clone(snap.text_utf8, tb.allocator)
		}
	}
	if snap.password {
		next.can_cut = false
		next.can_copy = false
	}
	tb.pending_snapshot = next
	tb.has_pending_snapshot = true
}

@(private)
text_bridge_hash_content :: proc(snap: ^Text_Bridge_Snapshot) -> u64 {
	h := FNV64_OFFSET_BASIS
	h = fnv64_u32(h, u32(snap.owner.id))
	h = fnv64_u32(h, u32(snap.owner.id >> 32))
	flags := (u32(snap.active) << 0) |
		(u32(snap.editable) << 1) |
		(u32(snap.password) << 2) |
		(u32(snap.multiline) << 3) |
		(u32(snap.autocorrect) << 4)
	h = fnv64_u32(h, flags)
	h = fnv64_u32(h, u32(snap.input_kind) | (u32(snap.capitalization) << 8) | (u32(snap.return_key) << 16))
	h = fnv64_u32(h, transmute(u32)snap.sel_start_u16)
	h = fnv64_u32(h, transmute(u32)snap.sel_end_u16)
	h = fnv64_u32(h, transmute(u32)snap.comp_start_u16)
	h = fnv64_u32(h, transmute(u32)snap.comp_end_u16)
	h = fnv64_str(h, snap.text_utf8)
	return h
}

@(private)
text_bridge_hash_snapshot :: proc(snap: ^Text_Bridge_Snapshot) -> u64 {
	h := text_bridge_hash_content(snap)
	h = fnv64_u32(h, u32(snap.ack_seq))
	h = fnv64_u32(h, u32(snap.ack_seq >> 32))
	flags := (u32(snap.can_cut) << 5) |
		(u32(snap.can_copy) << 6) |
		(u32(snap.can_paste) << 7) |
		(u32(snap.can_select_all) << 8) |
		(u32(snap.show_handles) << 9) |
		(u32(snap.show_edit_menu) << 10)
	h = fnv64_u32(h, flags)
	for v in snap.field_bounds_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.caret_rect_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.sel_start_handle_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.sel_end_handle_px {h = fnv64_u32(h, transmute(u32)v)}
	for v in snap.sel_union_rect_px {h = fnv64_u32(h, transmute(u32)v)}
	return h
}

@(private)
text_bridge_publish :: proc(state: ^State) {
	if state == nil {return}
	tb := &state.text_bridge
	if !tb.has_pending_snapshot {
		if !tb.snapshot.active && tb.last_applied_seq == tb.snapshot.ack_seq {return}
		tb.pending_snapshot = {comp_start_u16 = -1, comp_end_u16 = -1}
		tb.show_handles = false
		tb.show_edit_menu = false
	}
	tb.has_pending_snapshot = false
	tb.pending_snapshot.ack_seq = tb.last_applied_seq

	ch := text_bridge_hash_content(&tb.pending_snapshot)
	vh := text_bridge_hash_snapshot(&tb.pending_snapshot)
	ime_bumped := tb.ime_show_seq != tb.last_published_ime_show_seq
	if vh == tb.visual_hash && tb.revision > 0 && !ime_bumped {
		text_bridge_free_snapshot(&tb.pending_snapshot, tb.allocator)
		return
	}

	{
		sync.mutex_guard(&tb.mutex)
		if ch != tb.content_hash || tb.revision == 0 {
			tb.revision += 1
		}
		tb.pending_snapshot.revision = tb.revision
		text_bridge_free_snapshot(&tb.snapshot, tb.allocator)
		tb.snapshot = tb.pending_snapshot
		tb.pending_snapshot = {}
		tb.content_hash = ch
		tb.visual_hash = vh
		tb.last_published_ime_show_seq = tb.ime_show_seq
	}

	if state.platform.text_bridge_sync != nil {
		state.platform.text_bridge_sync(state, &tb.snapshot)
	}
}

@(private)
text_bridge_read_snapshot :: proc(state: ^State, allocator: mem.Allocator) -> Text_Bridge_Snapshot {
	if state == nil {return {comp_start_u16 = -1, comp_end_u16 = -1}}
	tb := &state.text_bridge
	sync.mutex_guard(&tb.mutex)
	out := tb.snapshot
	if out.text_utf8 != "" {
		out.text_utf8, _ = strings.clone(out.text_utf8, allocator)
	}
	return out
}

@(private)
text_bridge_pack_snapshot :: proc(snap: ^Text_Bridge_Snapshot, allocator: mem.Allocator) -> ([]u8, bool) {
	if snap == nil {return nil, false}
	HEADER_BYTES :: 132
	total := HEADER_BYTES + len(snap.text_utf8)
	buf, err := make([]u8, total, allocator)
	if err != nil {return nil, false}

	endian.put_u64(buf[0:8], .Little, snap.revision)
	endian.put_u64(buf[8:16], .Little, snap.owner.id)

	flags1: u8
	if snap.active {flags1 |= 1 << 0}
	if snap.editable {flags1 |= 1 << 1}
	if snap.password {flags1 |= 1 << 2}
	if snap.multiline {flags1 |= 1 << 3}
	if snap.autocorrect {flags1 |= 1 << 4}
	if snap.can_cut {flags1 |= 1 << 5}
	if snap.can_copy {flags1 |= 1 << 6}
	if snap.can_paste {flags1 |= 1 << 7}
	buf[16] = flags1

	flags2: u8
	if snap.can_select_all {flags2 |= 1 << 0}
	if snap.show_handles {flags2 |= 1 << 1}
	if snap.show_edit_menu {flags2 |= 1 << 2}
	buf[17] = flags2

	buf[18] = u8(snap.input_kind)
	buf[19] = u8(snap.capitalization)
	buf[20] = u8(snap.return_key)

	endian.put_i32(buf[24:28], .Little, snap.sel_start_u16)
	endian.put_i32(buf[28:32], .Little, snap.sel_end_u16)
	endian.put_i32(buf[32:36], .Little, snap.comp_start_u16)
	endian.put_i32(buf[36:40], .Little, snap.comp_end_u16)

	off := 40
	rects := [5][4]f32{
		snap.field_bounds_px,
		snap.caret_rect_px,
		snap.sel_start_handle_px,
		snap.sel_end_handle_px,
		snap.sel_union_rect_px,
	}
	for r in rects {
		for v in r {
			endian.put_f32(buf[off:off+4], .Little, v)
			off += 4
		}
	}
	endian.put_u64(buf[120:128], .Little, snap.ack_seq)
	endian.put_u32(buf[128:132], .Little, u32(len(snap.text_utf8)))
	if len(snap.text_utf8) > 0 {
		copy(buf[132:], snap.text_utf8)
	}
	return buf, true
}
