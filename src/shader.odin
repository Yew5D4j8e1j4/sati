package sati

import "core:mem"
import render "renderer"

// Box-level Runtime_Shader handle (AGSL / SkSL / Vulkan Compute Shader parity).
// Attach via `rich_box({shader = h, shader_uniforms = {...}})` to run a custom
// SPIR-V compute shader directly on the GPU render target (or a CPU fallback proc
// when running on the CPU renderer or in headless tests).
Shader_Handle       :: render.Shader_Handle
INVALID_SHADER_HANDLE :: render.INVALID_SHADER_HANDLE
Shader_CPU_Fallback :: render.Shader_CPU_Fallback

@(private)
Shader_Entry :: struct {
	alive:        bool,
	revision:     u32,
	spirv:        []u32,
	cpu_fallback: Shader_CPU_Fallback,
}

@(private)
Shader_Store :: struct {
	allocator: mem.Allocator,
	entries:   [dynamic]Shader_Entry,
	freelist:  [dynamic]u32,
	next_rev:  u32,
}

@(private)
shader_store_init :: proc(store: ^Shader_Store, allocator: mem.Allocator) {
	store.allocator = allocator
	store.entries.allocator = allocator
	store.freelist.allocator = allocator
	store.next_rev = 1
}

@(private)
shader_store_destroy :: proc(store: ^Shader_Store) {
	if store == nil {return}
	for entry in store.entries {
		if len(entry.spirv) > 0 {
			delete(entry.spirv, store.allocator)
		}
	}
	delete(store.entries)
	delete(store.freelist)
	store^ = {}
}

// Register a custom box-level compute shader (SPIR-V words for Vulkan GPU, and/or
// an optional CPU fallback proc for headless/software rendering).
//
// Vulkan SPIR-V contract (set 0):
//   layout(set = 0, binding = 0, rgba8) uniform image2D target_image;
//   layout(set = 0, binding = 1) uniform Params {
//       ivec4 region;       // clipped device-pixel rect [x0, y0, x1, y1]
//       vec4  shape;        // box device-pixel rect [x, y, w, h]
//       vec4  radii;        // corner radii [tl, tr, br, bl] in device px
//       vec4  uniforms[4];  // 16 user floats from Rich_Box_Config.shader_uniforms
//   } params;
create_compute_shader :: proc(
	spirv: []u32,
	cpu_fallback: Shader_CPU_Fallback = nil,
	ctx: ^Context = nil,
) -> Shader_Handle {
	state := get_context_state(ctx)
	if state == nil {return INVALID_SHADER_HANDLE}
	if len(spirv) == 0 && cpu_fallback == nil {return INVALID_SHADER_HANDLE}

	store := &state.shaders
	spirv_copy: []u32
	if len(spirv) > 0 {
		copied, err := make([]u32, len(spirv), store.allocator)
		if err != nil {return INVALID_SHADER_HANDLE}
		copy(copied, spirv)
		spirv_copy = copied
	}

	rev := store.next_rev
	store.next_rev += 1
	if store.next_rev == 0 {store.next_rev = 1}

	entry := Shader_Entry{
		alive        = true,
		revision     = rev,
		spirv        = spirv_copy,
		cpu_fallback = cpu_fallback,
	}

	if len(store.freelist) > 0 {
		idx := pop(&store.freelist)
		store.entries[idx] = entry
		return Shader_Handle(idx + 1)
	}

	if _, err := append(&store.entries, entry); err != nil {
		if len(spirv_copy) > 0 {delete(spirv_copy, store.allocator)}
		return INVALID_SHADER_HANDLE
	}
	return Shader_Handle(len(store.entries))
}

destroy_shader :: proc(handle: Shader_Handle, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || handle == INVALID_SHADER_HANDLE {return}
	store := &state.shaders
	idx := int(handle) - 1
	if idx < 0 || idx >= len(store.entries) {return}
	entry := &store.entries[idx]
	if !entry.alive {return}
	if len(entry.spirv) > 0 {
		delete(entry.spirv, store.allocator)
	}
	entry^ = {}
	_ = append(&store.freelist, u32(idx))
}

@(private)
shader_resolver :: proc(store: ^Shader_Store) -> render.Shader_Resolver {
	return render.Shader_Resolver{
		data    = store,
		resolve = shader_store_resolve,
	}
}

@(private)
shader_store_resolve :: proc(data: rawptr, handle: render.Shader_Handle) -> (render.Shader_Desc, bool) {
	store := cast(^Shader_Store)data
	if store == nil || handle == render.INVALID_SHADER_HANDLE {return {}, false}
	idx := int(handle) - 1
	if idx < 0 || idx >= len(store.entries) {return {}, false}
	entry := &store.entries[idx]
	if !entry.alive {return {}, false}
	return render.Shader_Desc{
		spirv        = entry.spirv,
		revision     = entry.revision,
		cpu_fallback = entry.cpu_fallback,
	}, true
}
