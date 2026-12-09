package sati

import "core:mem"
import "core:sync"

Menu_Presentation :: enum u8 {
	Auto,
	Native,
	Toolkit,
}

Menu_Entry_Kind :: enum u8 {
	Item,
	Checkbox,
	Radio,
	Submenu,
	Separator,
}

Menu_Entry :: struct {
	id:       u32,
	kind:     Menu_Entry_Kind,
	label:    string,
	shortcut: string,
	checked:  bool,
	disabled: bool,
	children: []Menu_Entry,
}

Menu_Bar_Spec :: struct {
	menus: []Menu_Entry,
}

Tray_ID :: distinct u64
Tray_Handle :: distinct u64

@(private)
Popup_Menu_Request :: struct {
	items:    []Menu_Entry,
	position: [2]f32,
	clicked:  u32,
}

@(private)
Tray_Slot :: struct {
	tray_id:         Tray_ID,
	last_hash:       u64,
	has_hash:        bool,
	pending_actions: [dynamic]u32,
}

@(private)
Menu_Manager :: struct {
	allocator:                mem.Allocator,
	mutex:                    sync.Mutex,
	last_menu_bar_hash:       u64,
	has_menu_bar_hash:        bool,
	pending_menu_bar_actions: [dynamic]u32,
	trays:                    map[Tray_Handle]Tray_Slot,
	next_tray_handle:         u64,
}

@(private)
FNV64_OFFSET_BASIS :: u64(14695981039346656037)
@(private)
FNV64_PRIME :: u64(1099511628211)

@(private)
fnv64_bytes :: proc(h: u64, data: []u8) -> u64 {
	hash := h
	for b in data {
		hash ~= u64(b)
		hash *= FNV64_PRIME
	}
	return hash
}

@(private)
fnv64_u32 :: proc(h: u64, v: u32) -> u64 {
	b := [4]u8{u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)}
	return fnv64_bytes(h, b[:])
}

@(private)
fnv64_str :: proc(h: u64, s: string) -> u64 {
	hash := fnv64_u32(h, u32(len(s)))
	return fnv64_bytes(hash, transmute([]u8)s)
}

@(private)
hash_menu_entries_step :: proc(h: u64, entries: []Menu_Entry) -> u64 {
	hash := fnv64_u32(h, u32(len(entries)))
	for entry in entries {
		hash = fnv64_u32(hash, entry.id)
		hash = fnv64_u32(hash, u32(entry.kind))
		hash = fnv64_str(hash, entry.label)
		hash = fnv64_str(hash, entry.shortcut)
		flags := u32(entry.checked ? 1 : 0) | (entry.disabled ? u32(2) : u32(0))
		hash = fnv64_u32(hash, flags)
		hash = hash_menu_entries_step(hash, entry.children)
	}
	return hash
}

hash_menu_entries :: proc(entries: []Menu_Entry) -> u64 {
	return hash_menu_entries_step(FNV64_OFFSET_BASIS, entries)
}

hash_menu_bar_spec :: proc(spec: Menu_Bar_Spec) -> u64 {
	return hash_menu_entries(spec.menus)
}

hash_tray_spec :: proc(tooltip: string, entries: []Menu_Entry) -> u64 {
	hash := fnv64_str(FNV64_OFFSET_BASIS, tooltip)
	return hash_menu_entries_step(hash, entries)
}

@(private)
menu_manager_init :: proc(mm: ^Menu_Manager, allocator: mem.Allocator) {
	mm.allocator = allocator
	mm.pending_menu_bar_actions.allocator = allocator
	mm.trays = make(map[Tray_Handle]Tray_Slot, allocator)
	mm.next_tray_handle = 0
}

@(private)
menu_manager_destroy :: proc(mm: ^Menu_Manager, state: ^State) {
	if mm == nil {return}
	{
		sync.mutex_guard(&mm.mutex)
		delete(mm.pending_menu_bar_actions)
		mm.pending_menu_bar_actions = nil
		for _, &slot in mm.trays {
			if state != nil && state.platform.tray_destroy != nil && slot.tray_id != 0 {
				state.platform.tray_destroy(state, slot.tray_id)
			}
			delete(slot.pending_actions)
		}
		delete(mm.trays)
		mm.trays = nil
	}
}

@(private)
menu_push_bar_action :: proc(state: ^State, id: u32) {
	if state == nil || id == 0 {return}
	{
		sync.mutex_guard(&state.menus.mutex)
		_, _ = append(&state.menus.pending_menu_bar_actions, id)
	}
	request_frame(state.ctx)
}

@(private)
menu_push_tray_action :: proc(state: ^State, tray_id: Tray_ID, id: u32) {
	if state == nil || tray_id == 0 || id == 0 {return}
	{
		sync.mutex_guard(&state.menus.mutex)
		for _, &slot in state.menus.trays {
			if slot.tray_id == tray_id {
				_, _ = append(&slot.pending_actions, id)
				break
			}
		}
	}
	request_frame(state.ctx)
}

set_menu_bar :: proc(spec: Menu_Bar_Spec, ctx: ^Context = nil) -> (triggered_id: u32, triggered: bool) {
	state := get_context_state(ctx)
	if state == nil {return 0, false}
	mm := &state.menus
	spec_hash := hash_menu_bar_spec(spec)
	if !mm.has_menu_bar_hash || mm.last_menu_bar_hash != spec_hash {
		mm.has_menu_bar_hash = true
		mm.last_menu_bar_hash = spec_hash
		if state.platform.sync_menu_bar != nil {
			spec_copy := spec
			state.platform.sync_menu_bar(state, &spec_copy, spec_hash)
		}
	}

	sync.mutex_guard(&mm.mutex)
	if len(mm.pending_menu_bar_actions) > 0 {
		triggered_id = mm.pending_menu_bar_actions[0]
		ordered_remove(&mm.pending_menu_bar_actions, 0)
		return triggered_id, true
	}
	return 0, false
}

show_native_context_menu :: proc(
	items: []Menu_Entry,
	position: [2]f32,
	id: ID = {},
	presentation: Menu_Presentation = .Auto,
	ctx: ^Context = nil,
) -> (clicked_id: u32, clicked: bool) {
	state := get_context_state(ctx)
	if state == nil || len(items) == 0 {return 0, false}
	caps := get_platform_capabilities(ctx)
	use_native := presentation == .Native || (presentation == .Auto && .Native_Context_Menu in caps)
	if use_native && state.platform.show_popup_menu != nil {
		req := Popup_Menu_Request{items = items, position = position}
		if state.platform.show_popup_menu(state, &req) && req.clicked != 0 {
			return req.clicked, true
		}
		return 0, false
	}
	return 0, false
}

create_tray :: proc(tooltip: string, icon: Image_Handle = INVALID_IMAGE_HANDLE, ctx: ^Context = nil) -> Tray_Handle {
	state := get_context_state(ctx)
	if state == nil || state.platform.tray_create == nil {return 0}
	tray_id := state.platform.tray_create(state, icon, tooltip)
	if tray_id == 0 {return 0}
	mm := &state.menus
	sync.mutex_guard(&mm.mutex)
	mm.next_tray_handle += 1
	handle := Tray_Handle(mm.next_tray_handle)
	slot := Tray_Slot{tray_id = tray_id}
	slot.pending_actions.allocator = mm.allocator
	mm.trays[handle] = slot
	return handle
}

sync_tray_menu :: proc(tray: Tray_Handle, entries: []Menu_Entry, tooltip: string = "", ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || tray == 0 {return}
	mm := &state.menus
	tray_id: Tray_ID
	need_sync := false
	spec_hash := hash_tray_spec(tooltip, entries)
	{
		sync.mutex_guard(&mm.mutex)
		if slot, ok := &mm.trays[tray]; ok {
			tray_id = slot.tray_id
			if !slot.has_hash || slot.last_hash != spec_hash {
				slot.has_hash = true
				slot.last_hash = spec_hash
				need_sync = true
			}
		}
	}
	if need_sync && tray_id != 0 && state.platform.tray_sync != nil {
		_ = state.platform.tray_sync(state, tray_id, tooltip, entries, spec_hash)
	}
}

poll_tray_action :: proc(tray: Tray_Handle, ctx: ^Context = nil) -> (id: u32, ok: bool) {
	state := get_context_state(ctx)
	if state == nil || tray == 0 {return 0, false}
	mm := &state.menus
	sync.mutex_guard(&mm.mutex)
	if slot, found := &mm.trays[tray]; found && len(slot.pending_actions) > 0 {
		id = slot.pending_actions[0]
		ordered_remove(&slot.pending_actions, 0)
		return id, true
	}
	return 0, false
}

destroy_tray :: proc(tray: Tray_Handle, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || tray == 0 {return}
	mm := &state.menus
	tray_id: Tray_ID
	{
		sync.mutex_guard(&mm.mutex)
		if slot, found := &mm.trays[tray]; found {
			tray_id = slot.tray_id
			delete(slot.pending_actions)
			delete_key(&mm.trays, tray)
		}
	}
	if tray_id != 0 && state.platform.tray_destroy != nil {
		state.platform.tray_destroy(state, tray_id)
	}
}
