package sati

import "core:mem"

@(private)
ELEMENT_STATE_ARENA_INITIAL_BYTES :: 4 * 1024

@(private)
Element_State_Key :: struct {
	id:   Element_ID,
	type: typeid,
}

@(private)
Element_State_Buffer :: struct {
	arena:   Frame_Scratch,
	entries: map[Element_State_Key]rawptr,
}

// Double-buffered linear arena store for per-element POD state.
// Live entries touched in `curr` survive publish; untouched `prev` entries are reclaimed
// in O(1) when the buffers swap and the recycled arena resets.
@(private)
Element_State_Store :: struct {
	prev: Element_State_Buffer,
	curr: Element_State_Buffer,
}

@(private)
element_state_buffer_init :: proc(buf: ^Element_State_Buffer, allocator: mem.Allocator) {
	buf.arena.blocks.allocator = allocator
	buf.arena.initial_bytes = ELEMENT_STATE_ARENA_INITIAL_BYTES
	buf.entries = make(map[Element_State_Key]rawptr, allocator)
}

@(private)
element_state_buffer_destroy :: proc(buf: ^Element_State_Buffer) {
	scratch_destroy(&buf.arena)
	delete(buf.entries)
	buf^ = {}
}

@(private)
element_state_buffer_reset :: proc(buf: ^Element_State_Buffer) {
	clear(&buf.entries)
	scratch_reset(&buf.arena)
}

@(private)
element_state_store_init :: proc(store: ^Element_State_Store, allocator: mem.Allocator) {
	element_state_buffer_init(&store.prev, allocator)
	element_state_buffer_init(&store.curr, allocator)
}

@(private)
element_state_store_destroy :: proc(store: ^Element_State_Store) {
	element_state_buffer_destroy(&store.prev)
	element_state_buffer_destroy(&store.curr)
	store^ = {}
}

@(private)
element_state_store_publish :: proc(store: ^Element_State_Store) {
	store.prev, store.curr = store.curr, store.prev
	element_state_buffer_reset(&store.curr)
}

@(private)
element_state_store_discard :: proc(store: ^Element_State_Store) {
	element_state_buffer_reset(&store.curr)
}

// Returns or allocates per-element state keyed by resolved Element_ID and type.
// `T` must be relocatable plain-old-data with no owned heap pointers (buffers swap without destructors),
// and the returned pointer is valid for the current frame.
element_state :: proc(
	$T: typeid,
	id: ID = {},
	ctx: ^Context = nil,
) -> (value: ^T, created: bool) {
	state := get_context_state(ctx)
	if state == nil {return nil, false}
	element := resolve_element_id(state, id)
	if element.id == 0 {return nil, false}
	key := Element_State_Key{id = element, type = T}
	store := &state.element_states
	if existing, found := store.curr.entries[key]; found {
		return cast(^T)existing, false
	}
	prev_ptr, had_prev := store.prev.entries[key]
	dst: rawptr
	if size_of(T) > 0 {
		alloc := scratch_allocator(&store.curr.arena)
		bytes: []byte
		err: mem.Allocator_Error
		if had_prev {
			bytes, err = mem.alloc_bytes_non_zeroed(size_of(T), alignment = align_of(T), allocator = alloc)
		} else {
			bytes, err = mem.alloc_bytes(size_of(T), alignment = align_of(T), allocator = alloc)
		}
		if err != nil || len(bytes) != size_of(T) {return nil, false}
		dst = raw_data(bytes)
		if had_prev && prev_ptr != nil {mem.copy(dst, prev_ptr, size_of(T))}
	}
	_, slot, _, insert_err := map_entry(&store.curr.entries, key)
	if insert_err != nil {return nil, false}
	slot^ = dst
	return cast(^T)dst, !had_prev
}

element_state_remove :: proc($T: typeid, id: ID = {}, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	element := resolve_element_id(state, id)
	if element.id == 0 {return}
	key := Element_State_Key{id = element, type = T}
	store := &state.element_states
	delete_key(&store.curr.entries, key)
	delete_key(&store.prev.entries, key)
}
