package sati

import "core:mem"

// Scoped dependency injection (Jetpack Compose CompositionLocal parity in idiomatic Odin IMGUI).
// Usage:
//     spacing := My_Spacing{gap = 12}
//     if sati.provide_local(&spacing) {
//         // Any nested child proc can read it without threading parameters:
//         s := sati.use_local(My_Spacing)
//     }

LOCAL_STACK_DEPTH :: 16

@(private)
Local_Stack :: struct {
	items: [LOCAL_STACK_DEPTH]rawptr,
	depth: u8,
}

@(private)
Local_Store :: struct {
	stacks: map[typeid]Local_Stack,
}

@(private)
local_store_init :: proc(store: ^Local_Store, allocator: mem.Allocator) {
	if store == nil {return}
	store.stacks = make(map[typeid]Local_Stack, 16, allocator)
}

@(private)
local_store_destroy :: proc(store: ^Local_Store) {
	if store == nil {return}
	delete(store.stacks)
	store^ = {}
}

@(private)
local_store_reset_frame :: proc(store: ^Local_Store) {
	if store == nil {return}
	for _, &st in store.stacks {
		st.depth = 0
	}
}

@(deferred_in_out = provide_local_end)
provide_local :: proc(value: ^$T, ctx: ^Context = nil) -> bool {
	if value == nil {return false}
	state := get_context_state(ctx)
	if state == nil {return false}
	tid := typeid_of(T)
	if _, slot, _, err := map_entry(&state.locals.stacks, tid); err == nil && slot != nil {
		if int(slot.depth) >= LOCAL_STACK_DEPTH {return false}
		slot.items[slot.depth] = rawptr(value)
		slot.depth += 1
		return true
	}
	return false
}

@(private)
provide_local_end :: proc(_: ^$T, ctx: ^Context, opened: bool) {
	if !opened {return}
	state := get_context_state(ctx)
	if state == nil {return}
	if slot := &state.locals.stacks[typeid_of(T)]; slot != nil && slot.depth > 0 {
		slot.depth -= 1
		slot.items[slot.depth] = nil
	}
}

use_local_ptr :: proc($T: typeid, ctx: ^Context = nil) -> ^T {
	state := get_context_state(ctx)
	if state == nil {return nil}
	if slot := &state.locals.stacks[typeid_of(T)]; slot != nil && slot.depth > 0 {
		return cast(^T)slot.items[slot.depth - 1]
	}
	return nil
}

use_local :: proc($T: typeid, default_val: Maybe(T) = nil, ctx: ^Context = nil) -> T {
	if ptr := use_local_ptr(T, ctx); ptr != nil {
		return ptr^
	}
	if v, ok := default_val.?; ok {
		return v
	}
	return {}
}
