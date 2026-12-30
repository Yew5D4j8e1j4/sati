#+build linux, windows
package renderer

import "core:math"
import "core:mem"
import "core:slice"
import vk "vendor:vulkan"

@(private)
VK_FRect :: struct {
	x, y, w, h: f32,
}

@(private)
is_finite_f32 :: #force_inline proc(v: f32) -> bool {
	return !math.is_nan(v) && !math.is_inf(v)
}

@(private)
is_finite_vec2 :: #force_inline proc(v: [2]f32) -> bool {
	return is_finite_f32(v.x) && is_finite_f32(v.y)
}

@(private)
TILE_SIZE               :: u32(16)
@(private)
COARSE_SIZE             :: u32(128)
@(private)
TILE_CMD_CAP            :: u32(256)
@(private)
ALPHA_BARRIER_MAX_DEPTH :: 4
@(private)
SAMPLER_SLOT_CAPACITY   :: 16
@(private)
GPU_STORAGE_BUFFER_BYTES_MAX :: 128 * 1024 * 1024
@(private)
GPU_POLYLINE_POINTS_MAX      :: min(GPU_STORAGE_BUFFER_BYTES_MAX / size_of([2]f32), 1 << 24)

@(private)
CMD_RECT                :: u32(0)
@(private)
CMD_BORDER              :: u32(1)
@(private)
CMD_SHADOW              :: u32(2)
@(private)
CMD_GLYPH               :: u32(3)
@(private)
CMD_COLOR_GLYPH         :: u32(4)
@(private)
CMD_IMAGE               :: u32(5)
@(private)
CMD_LAYER               :: u32(6)
@(private)
CMD_LINE                :: u32(7)
@(private)
CMD_POLYLINE            :: u32(8)
@(private)
CMD_TRIANGLE            :: u32(9)
@(private)
CMD_ARC                 :: u32(10)
@(private)
CMD_CIRCLE              :: u32(11)
@(private)
CMD_RING                :: u32(12)
@(private)
CMD_DIAMOND             :: u32(13)
@(private)
CMD_SHAPE_GROUP_BEGIN   :: u32(14)
@(private)
CMD_SHAPE_GROUP_END     :: u32(15)
@(private)
CMD_ALPHA_BARRIER_BEGIN :: u32(16)
@(private)
CMD_ALPHA_BARRIER_END   :: u32(17)

@(private)
CMD_FLAG_GRADIENT       :: u32(1) << 0
@(private)
CMD_FLAG_HAS_AUX        :: u32(1) << 1
@(private)
CMD_FLAG_INSET          :: u32(1) << 2
@(private)
CMD_FLAG_ROUND_CAP      :: u32(1) << 3
@(private)
CMD_FLAG_FULL_CIRCLE    :: u32(1) << 3
@(private)
CMD_FLAG_IN_SHAPE_GROUP :: u32(1) << 4
@(private)
CMD_FLAG_TRANSFORMED    :: u32(1) << 5
@(private)
CMD_FLAG_COLOR_FILTER   :: u32(1) << 6
@(private)
CMD_FLAG_MASK_GRADIENT  :: u32(1) << 7

@(private)
GPU_Command :: struct {
	bbox: [4]f32,
	meta: [4]u32,
	p0:   [4]f32,
	p1:   [4]f32,
}

@(private)
GPU_Bin_Params :: struct {
	dims:          [4]u32,
	counts:        [4]u32,
	flags:         [4]u32,
	clear_color:   [4]f32,
	origin:        [4]f32,
	table_offsets: [4]u32,
	skip_rect:     [4]u32,
}

@(private)
GPU_Backdrop_Blur_Op :: struct {
	active: bool,
	region: [4]i32, // clipped pixel bounds [x0, y0, x1, y1]
	shape:  [4]f32, // rounded-rect pixel bounds [x, y, w, h]
	radii:  [4]f32, // corner radii [tl, tr, br, bl] in pixels
	sigma:  f32,
}

@(private)
GPU_Backdrop_Blur_Params :: struct {
	region:     [4]i32,
	clamp_rect: [4]i32,
	shape:      [4]f32,
	radii:      [4]f32,
	cfg:        [4]f32,
}

@(private)
GPU_Runtime_Shader_Op :: struct {
	active:   bool,
	handle:   Shader_Handle,
	region:   [4]i32,
	shape:    [4]f32,
	radii:    [4]f32,
	uniforms: [16]f32,
}

@(private)
GPU_Runtime_Shader_Params :: struct {
	region:   [4]i32,
	shape:    [4]f32,
	radii:    [4]f32,
	uniforms: [16]f32,
}

GPU_Painter_Chunk :: struct {
	cmd_start:      u32,
	cmd_count:      u32,
	textures:       [SAMPLER_SLOT_CAPACITY]vk.ImageView,
	samplers:       [SAMPLER_SLOT_CAPACITY]vk.Sampler,
	texture_count:  u32,
	backdrop_blur:  GPU_Backdrop_Blur_Op,
	runtime_shader: GPU_Runtime_Shader_Op,
	blend_mode:     Blend_Mode,
}

@(private)
GPU_Clip :: struct {
	bounds: [4]f32,
	radii:  [4]f32,
	meta:   [4]u32,
}

@(private)
gpu_tile_counts :: proc(width_px, height_px: u32) -> (fine_x, fine_y, coarse_x, coarse_y: u32) {
	fine_x = max((width_px + TILE_SIZE - 1) / TILE_SIZE, 1)
	fine_y = max((height_px + TILE_SIZE - 1) / TILE_SIZE, 1)
	coarse_x = max((width_px + COARSE_SIZE - 1) / COARSE_SIZE, 1)
	coarse_y = max((height_px + COARSE_SIZE - 1) / COARSE_SIZE, 1)
	return
}

@(private)
pack_aux_tables :: proc(renderer: ^VK_Painter, overlays: []Paint_Overlay_Node) -> bool {
	poly_vec4s := (len(renderer.polyline_points) + 1) / 2
	total_vec4s := u64(len(renderer.aux)) +
	               u64(len(renderer.gradients)) * 6 +
	               u64(len(overlays)) * 2 +
	               u64(len(renderer.clips)) * 3 +
	               u64(poly_vec4s)
	if total_vec4s > u64(GPU_STORAGE_BUFFER_BYTES_MAX / size_of([4]f32)) {
		
		return false
	}
	clear(&renderer.aux_upload)
	if _, err := append(&renderer.aux_upload, ..renderer.aux[:]); err != nil {return false}

	grad_off := u32(len(renderer.aux_upload))
	for g in renderer.gradients {
		if _, err := append(&renderer.aux_upload, g.colors[0], g.colors[1], g.colors[2], g.colors[3], g.offsets, g.axis); err != nil {return false}
	}

	overlay_off := u32(len(renderer.aux_upload))
	for node in overlays {
		links := [4]f32{transmute(f32)node.parent, transmute(f32)node.gradient, 0, 0}
		if _, err := append(&renderer.aux_upload, links, node.tint); err != nil {return false}
	}

	clip_off := u32(len(renderer.aux_upload))
	for c in renderer.clips {
		meta := [4]f32{transmute(f32)c.meta[0], 0, 0, 0}
		if _, err := append(&renderer.aux_upload, c.bounds, c.radii, meta); err != nil {return false}
	}

	poly_off := u32(len(renderer.aux_upload))
	for idx := 0; idx < len(renderer.polyline_points); idx += 2 {
		p0 := renderer.polyline_points[idx]
		p1 := idx + 1 < len(renderer.polyline_points) ? renderer.polyline_points[idx + 1] : [2]f32{}
		if _, err := append(&renderer.aux_upload, [4]f32{p0.x, p0.y, p1.x, p1.y}); err != nil {return false}
	}

	renderer.table_offsets = {grad_off, overlay_off, clip_off, poly_off}
	return true
}

@(private)
hash_mix_u32 :: proc(h, k: u32) -> u32 {
	v := k * 0xcc9e2d51
	v = (v << 15) | (v >> 17)
	v *= 0x1b873593
	r := h ~ v
	r = (r << 13) | (r >> 19)
	return r * 5 + 0xe6546b64
}

@(private)
hash_words :: proc(seed: u32, words: []u32) -> u32 {
	h := seed
	for w in words {
		h = hash_mix_u32(h, w)
	}
	return h
}

@(private)
pack_half2 :: proc(a, b: f32) -> f32 {
	lo := u32(transmute(u16)f16(a))
	hi := u32(transmute(u16)f16(b))
	return transmute(f32)(lo | (hi << 16))
}

@(private)
clip_pixel_bbox :: proc(rect: VK_FRect, clip: Clip_Rect) -> ([4]f32, bool) {
	if !is_finite_frect(rect) || !is_finite_clip(clip) || !(rect.w > 0 && rect.h > 0) {
		return {}, false
	}
	x0 := max(rect.x, clip.left)
	y0 := max(rect.y, clip.top)
	x1 := min(rect.x + rect.w, clip.right)
	y1 := min(rect.y + rect.h, clip.bottom)
	if !(x1 > x0 && y1 > y0) {
		return {}, false
	}
	return {x0, y0, x1, y1}, true
}

@(private)
bbox_union :: proc(a, b: [4]f32) -> [4]f32 {
	return {min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])}
}

@(private)
gpu_cmd_meta :: proc(kind, flags, tex_slot, csg_op: u32) -> u32 {
	return (kind & 0xFF) | ((flags & 0xFF) << 8) | ((tex_slot & 0xFF) << 16) | ((csg_op & 0xFF) << 24)
}

@(private)
gpu_command_dep_hash :: proc(
	renderer: ^VK_Painter,
	clip_index, overlay_index, grad_idx, aux_start, aux_count, tex_revision: u32,
	poly_start: u32 = 0,
	poly_count: u32 = 0,
) -> u32 {
	h := u32(0x811c9dc5)
	if clip_index > 0 && int(clip_index) <= len(renderer.clip_hashes) {
		h = hash_mix_u32(h, renderer.clip_hashes[clip_index - 1])
	}
	if overlay_index > 0 && int(overlay_index) <= len(renderer.overlay_hashes) {
		h = hash_mix_u32(h, renderer.overlay_hashes[overlay_index - 1])
	}
	if grad_idx > 0 && int(grad_idx) < len(renderer.gradient_hashes) {
		h = hash_mix_u32(h, renderer.gradient_hashes[grad_idx])
	}
	if aux_count > 0 && int(aux_start + aux_count) <= len(renderer.aux) {
		words := slice.reinterpret([]u32, mem.slice_to_bytes(renderer.aux[aux_start : aux_start + aux_count]))
		h = hash_words(h, words)
	}
	if poly_count > 0 && int(poly_start + poly_count) <= len(renderer.polyline_points) {
		words := slice.reinterpret([]u32, mem.slice_to_bytes(renderer.polyline_points[poly_start : poly_start + poly_count]))
		h = hash_words(h, words)
	}
	if tex_revision != 0 {
		h = hash_mix_u32(h, tex_revision)
	}
	return h
}

@(private)
gpu_push_aux :: proc(renderer: ^VK_Painter, values: ..[4]f32) -> (u32, bool) {
	if u64(len(renderer.aux)) + u64(len(values)) > u64(GPU_STORAGE_BUFFER_BYTES_MAX / size_of([4]f32)) {
		
		return 0, false
	}
	offset := u32(len(renderer.aux))
	for v in values {
		if _, err := append(&renderer.aux, v); err != nil {
			
			return 0, false
		}
	}
	return offset, true
}

@(private)
gpu_begin_chunk :: proc(renderer: ^VK_Painter) -> bool {
	if _, err := append(&renderer.chunks, GPU_Painter_Chunk{cmd_start = u32(len(renderer.commands))}); err != nil {
		
		return false
	}
	return true
}

@(private)
gpu_chunk_sampler_slot :: proc(
	renderer: ^VK_Painter,
	texture: vk.ImageView,
	sampler: vk.Sampler,
) -> (u32, bool) {
	if texture == 0 || sampler == 0 {
		return 0, false
	}
	chunk := &renderer.chunks[len(renderer.chunks) - 1]
	for slot in 0 ..< chunk.texture_count {
		if chunk.textures[slot] == texture && chunk.samplers[slot] == sampler {return slot, true}
	}
	if chunk.texture_count == SAMPLER_SLOT_CAPACITY {
		if !gpu_begin_chunk(renderer) {return 0, false}
		chunk = &renderer.chunks[len(renderer.chunks) - 1]
	}
	chunk.textures[chunk.texture_count] = texture
	chunk.samplers[chunk.texture_count] = sampler
	chunk.texture_count += 1
	return chunk.texture_count - 1, true
}

@(private)
gpu_append_command :: proc(renderer: ^VK_Painter, cmd: GPU_Command) -> bool {
	if u64(len(renderer.commands)) >= u64(GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Command)) {
		
		return false
	}
	if _, err := append(&renderer.commands, cmd); err != nil {
		
		return false
	}
	renderer.chunks[len(renderer.chunks) - 1].cmd_count += 1
	return true
}

@(private)
Collect_Barrier_Frame :: struct {
	begin_cmd_idx: int,
	opacity:       f32,
	clip_index:    u32,
	overlay_index: u32,
}

@(private)
gpu_collect_command_list :: proc(
	renderer: ^VK_Painter,
	frame: ^Paint_Frame,
	commands: []Render_Command,
	viewport: Clip_Rect,
	scale: f32,
	rasterizer: Glyph_Rasterizer,
	images: Image_Resolver,
) -> bool {
	barrier_stack: [16]Collect_Barrier_Frame
	barrier_depth := 0

	in_shape_group := false
	group_begin_idx := 0
	group_bbox: [4]f32
	group_member_count: u32 = 0
	group_clip_index: u32 = 0
	group_overlay_index: u32 = 0

	for i := 0; i < len(commands); i += 1 {
		command := &commands[i]
		if !is_finite_clip(command.clip) {continue}
		clip := Clip_Rect{
			max(viewport.left, math.round(command.clip.left * scale)),
			max(viewport.top, math.round(command.clip.top * scale)),
			min(viewport.right, math.round(command.clip.right * scale)),
			min(viewport.bottom, math.round(command.clip.bottom * scale)),
		}
		if clip_rect_empty(clip) {continue}

		#partial switch data in command.data {
		case Paint_Alpha_Barrier_Begin:
			if barrier_depth < len(barrier_stack) {
				barrier_stack[barrier_depth] = {
					begin_cmd_idx = len(renderer.commands),
					opacity       = clamp(data.opacity, 0, 1),
					clip_index    = command.clip_index,
					overlay_index = command.overlay_index,
				}
				barrier_depth += 1
				if !gpu_append_command(renderer, GPU_Command{
					meta = {gpu_cmd_meta(CMD_ALPHA_BARRIER_BEGIN, 0, 0, 0), 0, 0, 0},
					p0   = {clamp(data.opacity, 0, 1), 0, 0, 0},
				}) {return false}
			}
			continue

		case Paint_Alpha_Barrier_End:
			if barrier_depth > 0 {
				barrier_depth -= 1
				b := barrier_stack[barrier_depth]
				chunk := &renderer.chunks[len(renderer.chunks) - 1]
				if len(renderer.commands) <= b.begin_cmd_idx + 1 {
					removed := u32(len(renderer.commands) - b.begin_cmd_idx)
					resize(&renderer.commands, b.begin_cmd_idx)
					if chunk.cmd_count >= removed {
						chunk.cmd_count -= removed
					} else {
						chunk.cmd_count = 0
					}
					continue
				}
				first := renderer.commands[b.begin_cmd_idx + 1]
				ub := first.bbox
				for ci in b.begin_cmd_idx + 2 ..< len(renderer.commands) {
					ub = bbox_union(ub, renderer.commands[ci].bbox)
				}
				renderer.commands[b.begin_cmd_idx].bbox = ub
				if !gpu_append_command(renderer, GPU_Command{
					bbox = ub,
					meta = {gpu_cmd_meta(CMD_ALPHA_BARRIER_END, 0, 0, 0), 0, 0, 0},
					p0   = {b.opacity, 0, 0, 0},
				}) {return false}
			}
			continue

		case Paint_Shape_Group_Begin:
			rect := device_pixel_rect(command.bounds, scale)
			bb, visible := clip_pixel_bbox(rect, clip)
			if !visible {
				// Skip entire shape group until matching End.
				for i + 1 < len(commands) {
					i += 1
					if _, is_end := commands[i].data.(Paint_Shape_Group_End); is_end {break}
				}
				continue
			}
			in_shape_group = true
			group_begin_idx = len(renderer.commands)
			group_bbox = bb
			group_member_count = 0
			group_clip_index = command.clip_index
			group_overlay_index = command.overlay_index
			if !gpu_append_command(renderer, GPU_Command{
				bbox = bb,
				meta = {gpu_cmd_meta(CMD_SHAPE_GROUP_BEGIN, 0, 0, 0), 0, 0, 0},
			}) {return false}
			continue

		case Paint_Shape_Group_End:
			if !in_shape_group {continue}
			in_shape_group = false
			chunk := &renderer.chunks[len(renderer.chunks) - 1]
			if group_member_count == 0 {
				removed := u32(len(renderer.commands) - group_begin_idx)
				resize(&renderer.commands, group_begin_idx)
				if chunk.cmd_count >= removed {
					chunk.cmd_count -= removed
				} else {
					chunk.cmd_count = 0
				}
				continue
			}
			renderer.commands[group_begin_idx].p0[0] = transmute(f32)group_member_count
			style := data.style
			outline_w := sanitize_non_neg_scaled(style.outline_width, scale)
			outline_off := is_finite_f32(style.outline_offset) ? style.outline_offset * scale : 0
			outer_glow_r := sanitize_non_neg_scaled(style.outer_glow_radius, scale)
			inner_glow_r := sanitize_non_neg_scaled(style.inner_glow_radius, scale)
			sh_off_x := is_finite_f32(style.shadow_offset.x) ? style.shadow_offset.x * scale : 0
			sh_off_y := is_finite_f32(style.shadow_offset.y) ? style.shadow_offset.y * scale : 0
			sh_blur := sanitize_non_neg_scaled(style.shadow_blur, scale)
			sh_spread := is_finite_f32(style.shadow_spread) ? style.shadow_spread * scale : 0

			style_off, aux_ok := gpu_push_aux(renderer,
				style.fill.solid,
				style.outline_color.solid,
				style.outer_glow_color,
				style.inner_glow_color,
				style.shadow_color,
				{outline_w, outline_off, outer_glow_r, inner_glow_r},
				{sh_off_x, sh_off_y, sh_blur, sh_spread},
				{transmute(f32)style.fill.gradient, transmute(f32)style.outline_color.gradient, 0, 0},
			)
			if !aux_ok {return false}
			dep := gpu_command_dep_hash(renderer, group_clip_index, group_overlay_index, style.fill.gradient, style_off, 8, 0)
			if style.outline_color.gradient > 0 && int(style.outline_color.gradient) < len(renderer.gradient_hashes) {
				dep = hash_mix_u32(dep, renderer.gradient_hashes[style.outline_color.gradient])
			}
			if !gpu_append_command(renderer, GPU_Command{
				bbox = group_bbox,
				meta = {
					gpu_cmd_meta(CMD_SHAPE_GROUP_END, CMD_FLAG_HAS_AUX, 0, 0),
					(group_clip_index & 0xFFFF) | ((group_overlay_index & 0xFFFF) << 16),
					style_off,
					dep,
				},
				p0   = {transmute(f32)group_member_count, 0, 0, 0},
			}) {return false}
			continue
		}

		if in_shape_group {
			ok, emitted := gpu_collect_group_member(renderer, command, group_bbox, scale)
			if !ok {return false}
			if emitted {group_member_count += 1}
			continue
		}

		if !gpu_collect_primitive(renderer, frame, command, clip, scale, rasterizer, images) {return false}
	}
	return true
}

@(private)
gpu_collect_commands :: proc(
	renderer: ^VK_Painter, frame: ^Paint_Frame, viewport: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer, images: Image_Resolver,
) -> bool {
	if len(frame.gradients) >= GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Gradient) ||
	   len(frame.overlay_nodes) > GPU_STORAGE_BUFFER_BYTES_MAX / (2 * size_of([4]f32)) ||
	   len(frame.clip_nodes) > GPU_STORAGE_BUFFER_BYTES_MAX / size_of(GPU_Clip) ||
	   len(frame.polyline_points) > GPU_POLYLINE_POINTS_MAX {
		return false
	}
	clear(&renderer.commands)
	clear(&renderer.aux)
	clear(&renderer.chunks)
	clear(&renderer.polyline_points)
	clear(&renderer.layer_plans)
	renderer.main_chunk_start = 0

	if !gpu_prepare_gradients(renderer, frame.gradients[:], scale) ||
	   !gpu_prepare_clips(renderer, frame.clip_nodes[:], scale) ||
	   !gpu_prepare_overlays(renderer, frame.overlay_nodes[:]) {return false}

	for pass in frame.layer_passes {
		if u64(pass.command_start) + u64(pass.command_count) > u64(len(frame.layer_commands)) {
			return false
		}
		w_px := max(u32(math.ceil(max(pass.size.x, 1) * scale)), 1)
		h_px := max(u32(math.ceil(max(pass.size.y, 1) * scale)), 1)
		if _, ok := vk_ensure_layer_image(renderer, pass.key, w_px, h_px); !ok {return false}
		origin_px := [2]f32{math.round(pass.origin.x * scale), math.round(pass.origin.y * scale)}
		layer_clip := Clip_Rect{origin_px.x, origin_px.y, origin_px.x + f32(w_px), origin_px.y + f32(h_px)}
		chunk_start := len(renderer.chunks)
		if !gpu_begin_chunk(renderer) {return false}
		cmds := frame.layer_commands[pass.command_start : pass.command_start + pass.command_count]
		if !gpu_collect_command_list(renderer, frame, cmds, layer_clip, scale, rasterizer, images) {return false}
		if pass.clip_path_count > 0 {
			if !gpu_begin_chunk(renderer) {return false}
			renderer.chunks[len(renderer.chunks) - 1].blend_mode = .Destination_In
			mask_data := Paint_Path{
				start     = pass.clip_path_start,
				count     = pass.clip_path_count,
				color     = {solid = {1, 1, 1, 1}},
				fill_rule = pass.clip_path_rule,
			}
			mask_cmd := Render_Command{
				bounds = {pass.origin.x, pass.origin.y, pass.size.x, pass.size.y},
				data   = mask_data,
			}
			if !vk_append_path(renderer, frame, &mask_cmd, mask_data, layer_clip, scale) {return false}
		}
		if pass.blur > 0.1 && len(renderer.chunks) > chunk_start {
			last_chunk := &renderer.chunks[len(renderer.chunks) - 1]
			last_chunk.backdrop_blur = GPU_Backdrop_Blur_Op{
				active = true,
				region = {i32(origin_px.x), i32(origin_px.y), i32(origin_px.x) + i32(w_px), i32(origin_px.y) + i32(h_px)},
				shape  = {origin_px.x, origin_px.y, f32(w_px), f32(h_px)},
				radii  = {0, 0, 0, 0},
				sigma  = max(pass.blur * scale, f32(0.25)),
			}
		}
		chunk_count := len(renderer.chunks) - chunk_start
		if _, err := append(&renderer.layer_plans, VK_Layer_Pass_Plan{
			key         = pass.key,
			size_px     = {w_px, h_px},
			origin_px   = origin_px,
			clear_color = pass.clear_color,
			chunk_start = chunk_start,
			chunk_count = chunk_count,
		}); err != nil {return false}
	}

	renderer.main_chunk_start = len(renderer.chunks)
	if !gpu_begin_chunk(renderer) {return false}
	origin_px := [2]f32{math.round(frame.origin.x * scale), math.round(frame.origin.y * scale)}
	main_vp := Clip_Rect{origin_px.x, origin_px.y, origin_px.x + viewport.right, origin_px.y + viewport.bottom}
	return gpu_collect_command_list(renderer, frame, frame.commands[:], main_vp, scale, rasterizer, images)
}

@(private)
gpu_collect_group_member :: proc(
	renderer: ^VK_Painter,
	command: ^Render_Command,
	group_bbox: [4]f32,
	scale: f32,
) -> (ok: bool, emitted: bool) {
	#partial switch data in command.data {
	case Paint_Rect:
		if !is_finite_bounds(command.bounds) {return true, false}
		rect := subpixel_pixel_rect(command.bounds, scale)
		if !is_finite_frect(rect) || !(rect.w > 0 && rect.h > 0) {return true, false}
		r := quad_radii(command.radii, scale)
		max_r := min(rect.w, rect.h) * 0.5
		r = {min(r[0], max_r), min(r[1], max_r), min(r[2], max_r), min(r[3], max_r)}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_RECT, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {rect.x, rect.y, rect.w, rect.h},
			p1   = {pack_half2(r[0], r[1]), pack_half2(r[2], r[3]), 0, sk},
		}), true

	case Paint_Circle:
		if !is_finite_vec2(data.center) || !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.stroke_width) {return true, false}
		c := data.center * scale
		r := data.radius * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_f32(r) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_CIRCLE, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {c.x, c.y, r, sw},
			p1   = {0, 0, 0, sk},
		}), true

	case Paint_Ring:
		if !is_finite_vec2(data.center) || !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.thickness) || !(data.thickness > 0) {return true, false}
		c := data.center * scale
		r := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r) || !is_finite_f32(ht) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_RING, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {c.x, c.y, r, ht},
			p1   = {0, 0, 0, sk},
		}), true

	case Paint_Diamond:
		if !is_finite_vec2(data.center) || !is_finite_vec2(data.half_size) ||
		   !(data.half_size.x > 0 && data.half_size.y > 0) ||
		   !is_finite_f32(data.corner_radius) || !is_finite_f32(data.stroke_width) {return true, false}
		c := data.center * scale
		hs := data.half_size * scale
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_vec2(hs) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_DIAMOND, CMD_FLAG_IN_SHAPE_GROUP, 0, u32(data.op)), 0, 0, 0},
			p0   = {c.x, c.y, hs.x, hs.y},
			p1   = {cr, sw, 0, sk},
		}), true

	case Paint_Line:
		if !is_finite_vec2(data.a) || !is_finite_vec2(data.b) || !is_finite_f32(data.thickness) || !(data.thickness > 0) {
			return true, false
		}
		p0 := data.a * scale
		p1 := data.b * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_f32(ht) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		flags := CMD_FLAG_IN_SHAPE_GROUP | (data.round_cap ? CMD_FLAG_ROUND_CAP : 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_LINE, flags, 0, u32(data.op)), 0, 0, 0},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {ht, 0, 0, sk},
		}), true

	case Paint_Triangle:
		if !is_finite_vec2(data.p0) || !is_finite_vec2(data.p1) || !is_finite_vec2(data.p2) ||
		   !is_finite_f32(data.stroke_width) || !is_finite_f32(data.corner_radius) {return true, false}
		p0 := data.p0 * scale
		p1 := data.p1 * scale
		p2 := data.p2 * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_vec2(p2) {return true, false}
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		flags := CMD_FLAG_IN_SHAPE_GROUP
		aux_off: u32 = 0
		if sk > 0 {
			aux_ok: bool
			aux_off, aux_ok = gpu_push_aux(renderer, {sk, 0, 0, 0})
			if !aux_ok {return false, false}
			flags |= CMD_FLAG_HAS_AUX
		}
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_TRIANGLE, flags, 0, u32(data.op)), 0, aux_off, 0},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {p2.x, p2.y, sw, cr},
		}), true

	case Paint_Arc:
		if !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.start_angle) || !is_finite_f32(data.sweep_angle) ||
		   !is_finite_vec2(data.center) {return true, false}
		sweep := min(abs(data.sweep_angle), 2 * math.PI)
		if !(sweep > 1e-4) {return true, false}
		mid := data.start_angle + data.sweep_angle * 0.5
		c := data.center * scale
		r_px := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r_px) || !is_finite_f32(ht) {return true, false}
		half_ap := sweep * 0.5
		full_circle := sweep >= 2 * math.PI - 1e-4
		sk := sanitize_non_neg_scaled(data.smooth_radius, scale)
		flags := CMD_FLAG_IN_SHAPE_GROUP | (full_circle ? CMD_FLAG_FULL_CIRCLE : 0)
		aux_off: u32 = 0
		if sk > 0 {
			aux_ok: bool
			aux_off, aux_ok = gpu_push_aux(renderer, {sk, 0, 0, 0})
			if !aux_ok {return false, false}
			flags |= CMD_FLAG_HAS_AUX
		}
		return gpu_append_command(renderer, GPU_Command{
			bbox = group_bbox,
			meta = {gpu_cmd_meta(CMD_ARC, flags, 0, u32(data.op)), 0, aux_off, 0},
			p0   = {math.cos_f32(mid), math.sin_f32(mid), c.x, c.y},
			p1   = {math.sin_f32(half_ap), math.cos_f32(half_ap), r_px, ht},
		}), true
	}
	return true, false
}

@(private)
gpu_collect_primitive :: proc(
	renderer: ^VK_Painter, frame: ^Paint_Frame, command: ^Render_Command, clip: Clip_Rect, scale: f32, rasterizer: Glyph_Rasterizer, images: Image_Resolver,
) -> bool {
	element_bounds := device_pixel_rect(command.bounds, scale)
	meta_y := (command.clip_index & 0xFFFF) | ((command.overlay_index & 0xFFFF) << 16)

	switch data in command.data {
	case Paint_Rect:
		if !is_finite_bounds(command.bounds) || !paint_color_visible(data.fill) {return true}
		r := quad_radii(command.radii, scale)
		// Match Qt (QPainter::drawRoundedRect vs non-AA fillRect) and Sati's CPU renderer:
		// sharp axis-aligned rects snap corners to integer pixels to prevent seams between adjacent boxes,
		// while rounded rects preserve exact subpixel floats so moving pills/handles never jitter ±1px in width.
		rect := has_rounded_corners(r) ? subpixel_pixel_rect(command.bounds, scale) : element_bounds
		if data.inset > 0 && is_finite_f32(data.inset) {
			inset_px := data.inset * scale
			if rect.w > 2 * inset_px && rect.h > 2 * inset_px {
				rect.x += inset_px
				rect.y += inset_px
				rect.w -= 2 * inset_px
				rect.h -= 2 * inset_px
				r = {max(r[0] - inset_px, 0), max(r[1] - inset_px, 0), max(r[2] - inset_px, 0), max(r[3] - inset_px, 0)}
			}
		}
		if !is_finite_frect(rect) || !(rect.w > 0 && rect.h > 0) {return true}
		max_r := min(rect.w, rect.h) * 0.5
		r = {min(r[0], max_r), min(r[1], max_r), min(r[2], max_r), min(r[3], max_r)}
		aa_pad := f32(1.0) if has_rounded_corners(r) else f32(0.0)
		padded := VK_FRect{rect.x - aa_pad, rect.y - aa_pad, rect.w + 2 * aa_pad, rect.h + 2 * aa_pad}
		bbox, visible := clip_pixel_bbox(padded, clip)
		if !visible {return true}
		flags := data.fill.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.fill.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_RECT, flags, 0, 0), meta_y, data.fill.gradient, dep},
			p0   = {rect.x, rect.y, rect.w, rect.h},
			p1   = {
				pack_half2(r[0], r[1]),
				pack_half2(r[2], r[3]),
				pack_half2(data.fill.solid.r, data.fill.solid.g),
				pack_half2(data.fill.solid.b, data.fill.solid.a),
			},
		})

	case Paint_Text:
		return vk_append_text(renderer, command, data, clip, scale, rasterizer)

	case Paint_Image:
		return vk_append_image(renderer, command, data, clip, scale, images)

	case Paint_Layer_Draw:
		return vk_append_layer(renderer, command, data, clip, scale)

	case Paint_Shadow:
		if !paint_color_visible(data.color) || !is_finite_frect(element_bounds) ||
		   !(element_bounds.w > 0 && element_bounds.h > 0) ||
		   !is_finite_f32(data.spread) || !is_finite_f32(data.blur) || !is_finite_vec2(data.offset) {
			return true
		}
		spread := data.spread * scale
		sigma := max(data.blur * scale * 0.5, 0)
		if !is_finite_f32(spread) || !is_finite_f32(sigma) {return true}
		radii := quad_radii(command.radii, scale)
		if data.inset {
			hole := VK_FRect{
				x = element_bounds.x + data.offset.x * scale + spread,
				y = element_bounds.y + data.offset.y * scale + spread,
				w = element_bounds.w - 2 * spread,
				h = element_bounds.h - 2 * spread,
			}
			if !is_finite_frect(hole) {return true}
			if !(hole.w > 0 && hole.h > 0) {
				max_r := min(element_bounds.w, element_bounds.h) * 0.5
				r := [4]f32{min(radii[0], max_r), min(radii[1], max_r), min(radii[2], max_r), min(radii[3], max_r)}
				aa_pad := f32(1.0) if has_rounded_corners(r) else f32(0.0)
				padded := VK_FRect{element_bounds.x - aa_pad, element_bounds.y - aa_pad, element_bounds.w + 2 * aa_pad, element_bounds.h + 2 * aa_pad}
				bbox, visible := clip_pixel_bbox(padded, clip)
				if !visible {return true}
				flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
				dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
				return gpu_append_command(renderer, GPU_Command{
					bbox = bbox,
					meta = {gpu_cmd_meta(CMD_RECT, flags, 0, 0), meta_y, data.color.gradient, dep},
					p0   = {element_bounds.x, element_bounds.y, element_bounds.w, element_bounds.h},
					p1   = {
						pack_half2(r[0], r[1]),
						pack_half2(r[2], r[3]),
						pack_half2(data.color.solid.r, data.color.solid.g),
						pack_half2(data.color.solid.b, data.color.solid.a),
					},
				})
			}
			aa_pad := f32(1.0) if has_rounded_corners(radii) else f32(0.0)
			padded := VK_FRect{element_bounds.x - aa_pad, element_bounds.y - aa_pad, element_bounds.w + 2 * aa_pad, element_bounds.h + 2 * aa_pad}
			bbox, visible := clip_pixel_bbox(padded, clip)
			if !visible {return true}
			hole_radii := [4]f32{max(radii[0] - spread, 0), max(radii[1] - spread, 0), max(radii[2] - spread, 0), max(radii[3] - spread, 0)}
			outer_cx := element_bounds.x + element_bounds.w * 0.5
			outer_cy := element_bounds.y + element_bounds.h * 0.5
			off, aux_ok := gpu_push_aux(renderer, hole_radii, {outer_cx, outer_cy, element_bounds.w, element_bounds.h}, radii)
			if !aux_ok {return false}
			flags := CMD_FLAG_HAS_AUX | CMD_FLAG_INSET | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
			dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 3, 0)
			return gpu_append_command(renderer, GPU_Command{
				bbox = bbox,
				meta = {gpu_cmd_meta(CMD_SHADOW, flags, 0, 0), meta_y, off, dep},
				p0   = {hole.x + hole.w * 0.5, hole.y + hole.h * 0.5, hole.w, hole.h},
				p1   = {
					sigma,
					transmute(f32)data.color.gradient,
					pack_half2(data.color.solid.r, data.color.solid.g),
					pack_half2(data.color.solid.b, data.color.solid.a),
				},
			})
		}

		blur_pad := 3 * sigma + 1
		shape_left := element_bounds.x + data.offset.x * scale - spread
		shape_top := element_bounds.y + data.offset.y * scale - spread
		shape_w := element_bounds.w + 2 * spread
		shape_h := element_bounds.h + 2 * spread
		if !is_finite_f32(shape_w) || !is_finite_f32(shape_h) || !(shape_w > 0 && shape_h > 0) {return true}
		bounds := VK_FRect{shape_left - blur_pad, shape_top - blur_pad, shape_w + 2 * blur_pad, shape_h + 2 * blur_pad}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		shape_radii := [4]f32{max(radii[0] + spread, 0), max(radii[1] + spread, 0), max(radii[2] + spread, 0), max(radii[3] + spread, 0)}
		off, aux_ok := gpu_push_aux(renderer, shape_radii)
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 1, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_SHADOW, flags, 0, 0), meta_y, off, dep},
			p0   = {shape_left + shape_w * 0.5, shape_top + shape_h * 0.5, shape_w, shape_h},
			p1   = {
				sigma,
				transmute(f32)data.color.gradient,
				pack_half2(data.color.solid.r, data.color.solid.g),
				pack_half2(data.color.solid.b, data.color.solid.a),
			},
		})

	case Paint_Border:
		if !paint_color_visible(data.color) || !is_finite_frect(element_bounds) || !is_finite_f32(data.inset) {return true}
		inset := data.inset * scale
		outer := VK_FRect{
			x = element_bounds.x + inset,
			y = element_bounds.y + inset,
			w = element_bounds.w - 2 * inset,
			h = element_bounds.h - 2 * inset,
		}
		if !is_finite_frect(outer) || !(outer.w > 0 && outer.h > 0) {return true}
		radii := quad_radii(command.radii, scale)
		r := [4]f32{max(radii[0] - inset, 0), max(radii[1] - inset, 0), max(radii[2] - inset, 0), max(radii[3] - inset, 0)}
		max_r := min(outer.w, outer.h) * 0.5
		r = {min(r[0], max_r), min(r[1], max_r), min(r[2], max_r), min(r[3], max_r)}
		aa_pad := f32(1.0) if has_rounded_corners(r) else f32(0.0)
		padded := VK_FRect{outer.x - aa_pad, outer.y - aa_pad, outer.w + 2 * aa_pad, outer.h + 2 * aa_pad}
		bbox, visible := clip_pixel_bbox(padded, clip)
		if !visible {return true}
		bw := [4]f32{
			sanitize_non_neg_scaled(data.width.left, scale),
			sanitize_non_neg_scaled(data.width.top, scale),
			sanitize_non_neg_scaled(data.width.right, scale),
			sanitize_non_neg_scaled(data.width.bottom, scale),
		}
		off, aux_ok := gpu_push_aux(renderer, data.color.solid, {transmute(f32)data.color.gradient, 0, 0, 0})
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 2, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_BORDER, flags, 0, 0), meta_y, off, dep},
			p0   = {outer.x, outer.y, outer.w, outer.h},
			p1   = {pack_half2(r[0], r[1]), pack_half2(r[2], r[3]), pack_half2(bw[0], bw[1]), pack_half2(bw[2], bw[3])},
		})

	case Paint_Line:
		if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   !is_finite_vec2(data.a) || !is_finite_vec2(data.b) {return true}
		p0 := data.a * scale
		p1 := data.b * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_f32(ht) {return true}
		pts := [2][2]f32{p0, p1}
		bounds := sdf_bounds(pts[:], math.ceil(ht) + 2)
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := (data.round_cap ? CMD_FLAG_ROUND_CAP : 0) | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_LINE, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {ht, 0, pack_half2(data.color.solid.r, data.color.solid.g), pack_half2(data.color.solid.b, data.color.solid.a)},
		})

	case Paint_Polyline:
		if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   data.count < 2 || u64(data.start) + u64(data.count) > u64(len(frame.polyline_points)) {return true}
		ht := max(data.thickness * scale * 0.5, 0.25)
		pad := math.ceil(ht) + 2
		if !is_finite_f32(ht) || !is_finite_f32(pad) {return true}
		pts := frame.polyline_points[int(data.start) : int(u64(data.start) + u64(data.count))]
		first := pts[0] * scale
		if !is_finite_vec2(first) {return true}
		min_pt, max_pt := first, first
		for pt in pts[1:] {
			sp := pt * scale
			if !is_finite_vec2(sp) {return true}
			min_pt.x = min(min_pt.x, sp.x)
			min_pt.y = min(min_pt.y, sp.y)
			max_pt.x = max(max_pt.x, sp.x)
			max_pt.y = max(max_pt.y, sp.y)
		}
		bounds := VK_FRect{math.floor(min_pt.x - pad), math.floor(min_pt.y - pad), math.ceil(max_pt.x + pad) - math.floor(min_pt.x - pad), math.ceil(max_pt.y + pad) - math.floor(min_pt.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		if u64(len(renderer.polyline_points)) + u64(len(pts)) > u64(GPU_POLYLINE_POINTS_MAX) {
			
			return false
		}
		start := u32(len(renderer.polyline_points))
		for pt in pts {
			if _, err := append(&renderer.polyline_points, pt * scale); err != nil {
				
				return false
			}
		}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0, start, u32(len(pts)))
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_POLYLINE, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {transmute(f32)start, transmute(f32)u32(len(pts)), ht, 0},
			p1   = data.color.solid,
		})

	case Paint_Triangle:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.p0) ||
		   !is_finite_vec2(data.p1) || !is_finite_vec2(data.p2) ||
		   !is_finite_f32(data.stroke_width) || !is_finite_f32(data.corner_radius) {return true}
		p0, p1, p2 := data.p0 * scale, data.p1 * scale, data.p2 * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		if !is_finite_vec2(p0) || !is_finite_vec2(p1) || !is_finite_vec2(p2) {return true}
		pts := [3][2]f32{p0, p1, p2}
		bounds := sdf_bounds(pts[:], math.ceil(sw * 0.5 + cr) + 2)
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		off, aux_ok := gpu_push_aux(renderer, data.color.solid, {transmute(f32)data.color.gradient, 0, 0, 0})
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 2, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_TRIANGLE, flags, 0, 0), meta_y, off, dep},
			p0   = {p0.x, p0.y, p1.x, p1.y},
			p1   = {p2.x, p2.y, sw, cr},
		})

	case Paint_Arc:
		if !paint_color_visible(data.color) || !is_finite_f32(data.thickness) || !(data.thickness > 0) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.start_angle) || !is_finite_f32(data.sweep_angle) ||
		   !is_finite_vec2(data.center) {return true}
		sweep := min(abs(data.sweep_angle), 2 * math.PI)
		if !(sweep > 1e-4) {return true}
		mid := data.start_angle + data.sweep_angle * 0.5
		c := data.center * scale
		r_px := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r_px) || !is_finite_f32(ht) {return true}
		pad := math.ceil(r_px + ht) + 2
		bounds := VK_FRect{math.floor(c.x - pad), math.floor(c.y - pad), math.ceil(c.x + pad) - math.floor(c.x - pad), math.ceil(c.y + pad) - math.floor(c.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		half_ap := sweep * 0.5
		full_circle := sweep >= 2 * math.PI - 1e-4
		off, aux_ok := gpu_push_aux(renderer, data.color.solid, {transmute(f32)data.color.gradient, 0, 0, 0})
		if !aux_ok {return false}
		flags := CMD_FLAG_HAS_AUX | (full_circle ? CMD_FLAG_FULL_CIRCLE : 0) | (data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0)
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, off, 2, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_ARC, flags, 0, 0), meta_y, off, dep},
			p0   = {math.cos_f32(mid), math.sin_f32(mid), c.x, c.y},
			p1   = {math.sin_f32(half_ap), math.cos_f32(half_ap), r_px, ht},
		})

	case Paint_Circle:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.center) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) || !is_finite_f32(data.stroke_width) {return true}
		c := data.center * scale
		r := data.radius * scale
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_f32(r) {return true}
		pad := math.ceil(r + sw * 0.5) + 2
		bounds := VK_FRect{math.floor(c.x - pad), math.floor(c.y - pad), math.ceil(c.x + pad) - math.floor(c.x - pad), math.ceil(c.y + pad) - math.floor(c.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_CIRCLE, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {c.x, c.y, r, sw},
			p1   = data.color.solid,
		})

	case Paint_Ring:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.center) ||
		   !is_finite_f32(data.radius) || !(data.radius > 0) ||
		   !is_finite_f32(data.thickness) || !(data.thickness > 0) {return true}
		c := data.center * scale
		r := data.radius * scale
		ht := max(data.thickness * scale * 0.5, 0.25)
		if !is_finite_vec2(c) || !is_finite_f32(r) || !is_finite_f32(ht) {return true}
		pad := math.ceil(r + ht) + 2
		bounds := VK_FRect{math.floor(c.x - pad), math.floor(c.y - pad), math.ceil(c.x + pad) - math.floor(c.x - pad), math.ceil(c.y + pad) - math.floor(c.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_RING, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {c.x, c.y, r, ht},
			p1   = data.color.solid,
		})

	case Paint_Diamond:
		if !paint_color_visible(data.color) || !is_finite_vec2(data.center) || !is_finite_vec2(data.half_size) ||
		   !(data.half_size.x > 0 && data.half_size.y > 0) ||
		   !is_finite_f32(data.corner_radius) || !is_finite_f32(data.stroke_width) {return true}
		c := data.center * scale
		hs := data.half_size * scale
		cr := sanitize_non_neg_scaled(data.corner_radius, scale)
		sw := sanitize_non_neg_scaled(data.stroke_width, scale)
		if !is_finite_vec2(c) || !is_finite_vec2(hs) {return true}
		pad := math.ceil(sw * 0.5) + 2
		bounds := VK_FRect{math.floor(c.x - hs.x - pad), math.floor(c.y - hs.y - pad), math.ceil(c.x + hs.x + pad) - math.floor(c.x - hs.x - pad), math.ceil(c.y + hs.y + pad) - math.floor(c.y - hs.y - pad)}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		flags := data.color.gradient != 0 ? CMD_FLAG_GRADIENT : 0
		dep := gpu_command_dep_hash(renderer, command.clip_index, command.overlay_index, data.color.gradient, 0, 0, 0)
		return gpu_append_command(renderer, GPU_Command{
			bbox = bbox,
			meta = {gpu_cmd_meta(CMD_DIAMOND, flags, 0, 0), meta_y, data.color.gradient, dep},
			p0   = {c.x, c.y, hs.x, hs.y},
			p1   = {cr, sw, pack_half2(data.color.solid.r, data.color.solid.g), pack_half2(data.color.solid.b, data.color.solid.a)},
		})

	case Paint_Path:
		return vk_append_path(renderer, frame, command, data, clip, scale)

	case Paint_Backdrop_Blur:
		if !is_finite_f32(data.radius) || !(data.radius > 0.1) {return true}
		bounds := VK_FRect{command.bounds.x * scale, command.bounds.y * scale, command.bounds.width * scale, command.bounds.height * scale}
		if gpu_rect_culled(bounds, clip) {return true}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		sigma := max(data.radius * scale, f32(0.25))
		if len(renderer.chunks) == 0 {
			if !gpu_begin_chunk(renderer) {return false}
		}
		chunk := &renderer.chunks[len(renderer.chunks) - 1]
		chunk.backdrop_blur = GPU_Backdrop_Blur_Op{
			active = true,
			region = {i32(bbox[0]), i32(bbox[1]), i32(bbox[2]), i32(bbox[3])},
			shape  = {bounds.x, bounds.y, bounds.w, bounds.h},
			radii  = {0, 0, 0, 0},
			sigma  = sigma,
		}
		return gpu_begin_chunk(renderer)

	case Paint_Shader:
		if data.handle == INVALID_SHADER_HANDLE {return true}
		bounds := VK_FRect{command.bounds.x * scale, command.bounds.y * scale, command.bounds.width * scale, command.bounds.height * scale}
		if gpu_rect_culled(bounds, clip) {return true}
		bbox, visible := clip_pixel_bbox(bounds, clip)
		if !visible {return true}
		if len(renderer.chunks) == 0 {
			if !gpu_begin_chunk(renderer) {return false}
		}
		chunk := &renderer.chunks[len(renderer.chunks) - 1]
		chunk.runtime_shader = GPU_Runtime_Shader_Op{
			active   = true,
			handle   = data.handle,
			region   = {i32(bbox[0]), i32(bbox[1]), i32(bbox[2]), i32(bbox[3])},
			shape    = {bounds.x, bounds.y, bounds.w, bounds.h},
			radii    = {
				sanitize_non_neg_scaled(command.radii.top_left, scale),
				sanitize_non_neg_scaled(command.radii.top_right, scale),
				sanitize_non_neg_scaled(command.radii.bottom_right, scale),
				sanitize_non_neg_scaled(command.radii.bottom_left, scale),
			},
			uniforms = data.uniforms,
		}
		return gpu_begin_chunk(renderer)

	case Paint_Alpha_Barrier_End:
		if is_finite_f32(data.blur) && data.blur > 0.1 {
			bounds := VK_FRect{command.bounds.x * scale, command.bounds.y * scale, command.bounds.width * scale, command.bounds.height * scale}
			if !gpu_rect_culled(bounds, clip) {
				if bbox, visible := clip_pixel_bbox(bounds, clip); visible {
					sigma := max(data.blur * scale, f32(0.25))
					if len(renderer.chunks) == 0 {
						if !gpu_begin_chunk(renderer) {return false}
					}
					chunk := &renderer.chunks[len(renderer.chunks) - 1]
					chunk.backdrop_blur = GPU_Backdrop_Blur_Op{
						active = true,
						region = {i32(bbox[0]), i32(bbox[1]), i32(bbox[2]), i32(bbox[3])},
						shape  = {bounds.x, bounds.y, bounds.w, bounds.h},
						radii  = {0, 0, 0, 0},
						sigma  = sigma,
					}
					return gpu_begin_chunk(renderer)
				}
			}
		}
		return true

	case Paint_Shape_Group_Begin, Paint_Shape_Group_End, Paint_Alpha_Barrier_Begin:
		return true
	}
	return true
}

@(private)
is_finite_frect :: proc(rect: VK_FRect) -> bool {
	return is_finite_f32(rect.x) && is_finite_f32(rect.y) &&
		is_finite_f32(rect.w) && is_finite_f32(rect.h) &&
		is_finite_f32(rect.x + rect.w) && is_finite_f32(rect.y + rect.h)
}

@(private)
gpu_rect_culled :: proc(bounds: VK_FRect, clip: Clip_Rect) -> bool {
	return !is_finite_frect(bounds) || !is_finite_clip(clip) ||
		!(bounds.w > 0 && bounds.h > 0) ||
		!(bounds.x < clip.right && bounds.x + bounds.w > clip.left &&
		  bounds.y < clip.bottom && bounds.y + bounds.h > clip.top)
}

@(private)
sanitize_non_neg_scaled :: proc(value, scale: f32) -> f32 {
	scaled := value * scale
	return is_finite_f32(scaled) && scaled > 0 ? scaled : 0
}

@(private)
sdf_bounds :: proc(points: [][2]f32, pad: f32) -> VK_FRect {
	if len(points) == 0 {return {}}
	min_x, min_y := points[0].x, points[0].y
	max_x, max_y := points[0].x, points[0].y
	for p in points[1:] {
		min_x = min(min_x, p.x)
		min_y = min(min_y, p.y)
		max_x = max(max_x, p.x)
		max_y = max(max_y, p.y)
	}
	left   := math.floor(min_x - pad)
	top    := math.floor(min_y - pad)
	right  := math.ceil(max_x + pad)
	bottom := math.ceil(max_y + pad)
	return {x = left, y = top, w = right - left, h = bottom - top}
}

@(private)
has_rounded_corners :: proc(r: [4]f32) -> bool {
	return r[0] > 0 || r[1] > 0 || r[2] > 0 || r[3] > 0
}

@(private)
device_pixel_rect :: proc(bounding_box: Bounds, scale: f32) -> VK_FRect {
	left := math.round(bounding_box.x * scale)
	top := math.round(bounding_box.y * scale)
	right := math.round((bounding_box.x + bounding_box.width) * scale)
	bottom := math.round((bounding_box.y + bounding_box.height) * scale)
	return {x = left, y = top, w = right - left, h = bottom - top}
}

@(private)
subpixel_pixel_rect :: proc(bounding_box: Bounds, scale: f32) -> VK_FRect {
	return {
		x = bounding_box.x * scale,
		y = bounding_box.y * scale,
		w = bounding_box.width * scale,
		h = bounding_box.height * scale,
	}
}

@(private)
quad_radii :: proc(radii: Corner_Radius, scale: f32) -> [4]f32 {
	return {
		sanitize_non_neg_scaled(radii.top_left, scale),
		sanitize_non_neg_scaled(radii.top_right, scale),
		sanitize_non_neg_scaled(radii.bottom_right, scale),
		sanitize_non_neg_scaled(radii.bottom_left, scale),
	}
}

GPU_Gradient :: struct {
	colors: [GRADIENT_STOP_MAX][4]f32,
	offsets: [4]f32,
	axis: [4]f32,
}

@(private)
gpu_gradient :: proc(paint: Paint_Gradient, scale: f32) -> GPU_Gradient {
	gradient := paint.value
	bounds := is_finite_bounds(paint.bounds) ? device_pixel_rect(paint.bounds, scale) : VK_FRect{}
	if !is_finite_frect(bounds) {bounds = {}}
	result: GPU_Gradient
	if gradient.kind == .Sweep {
		cx := bounds.x + bounds.w * 0.5
		cy := bounds.y + bounds.h * 0.5
		angle_deg := is_finite_f32(gradient.angle_degrees) ? gradient.angle_degrees : 0
		start_rad := angle_deg * math.RAD_PER_DEG
		result.axis = {cx, cy, start_rad, -(f32(gradient.count) + 16.0)}
	} else if gradient.kind == .Radial {
		cx := bounds.x + bounds.w * 0.5
		cy := bounds.y + bounds.h * 0.5
		radius := max(max(bounds.w, bounds.h) * 0.5, f32(1))
		result.axis = {cx, cy, 1.0 / radius, -f32(gradient.count)}
	} else {
		angle_deg := is_finite_f32(gradient.angle_degrees) ? gradient.angle_degrees : 0
		angle := angle_deg * math.RAD_PER_DEG
		direction := [2]f32{math.cos_f32(angle), math.sin_f32(angle)}
		extent := max(abs(direction.x) * bounds.w + abs(direction.y) * bounds.h, 1)
		axis := direction / extent
		result.axis = {
			axis.x, axis.y, 0.5 - (bounds.x + bounds.w * 0.5) * axis.x -
			(bounds.y + bounds.h * 0.5) * axis.y, f32(gradient.count),
		}
	}
	for i in 0 ..< GRADIENT_STOP_MAX {
		stop := gradient.stops[min(i, int(gradient.count) - 1)]
		result.colors[i] = color_premultiply(stop.color)
		result.offsets[i] = stop.offset
	}
	return result
}

@(private)
gpu_prepare_clips :: proc(renderer: ^VK_Painter, nodes: []Paint_Clip_Node, scale: f32) -> bool {
	if resize(&renderer.clips, len(nodes)) != nil ||
	   resize(&renderer.clip_hashes, len(nodes)) != nil {
		
		return false
	}
	for node, index in nodes {
		rect := device_pixel_rect(node.bounds, scale)
		clip := GPU_Clip{
			bounds = {rect.x, rect.y, rect.w, rect.h},
			radii  = quad_radii(node.radii, scale),
			meta   = {node.parent, 0, 0, 0},
		}
		renderer.clips[index] = clip
		h := hash_words(0x517cc1b7, slice.reinterpret([]u32, mem.ptr_to_bytes(&clip)))
		if node.parent > 0 && int(node.parent) <= index {
			h = hash_mix_u32(h, renderer.clip_hashes[node.parent - 1])
		}
		renderer.clip_hashes[index] = h
	}
	return true
}

@(private)
gpu_prepare_gradients :: proc(renderer: ^VK_Painter, gradients: []Paint_Gradient, scale: f32) -> bool {
	if non_zero_resize(&renderer.gradients, len(gradients) + 1) != nil ||
	   non_zero_resize(&renderer.gradient_hashes, len(gradients) + 1) != nil {
		
		return false
	}
	renderer.gradients[0] = {}
	renderer.gradient_hashes[0] = 0
	for gradient, index in gradients {
		g := gpu_gradient(gradient, scale)
		renderer.gradients[index + 1] = g
		renderer.gradient_hashes[index + 1] = hash_words(0x9e3779b9, slice.reinterpret([]u32, mem.ptr_to_bytes(&g)))
	}
	return true
}

@(private)
gpu_prepare_overlays :: proc(renderer: ^VK_Painter, overlays: []Paint_Overlay_Node) -> bool {
	if resize(&renderer.overlay_hashes, len(overlays)) != nil {
		
		return false
	}
	for node, index in overlays {
		h := hash_mix_u32(0x243f6a88, node.parent)
		if node.gradient > 0 && int(node.gradient) < len(renderer.gradient_hashes) {
			h = hash_mix_u32(h, renderer.gradient_hashes[node.gradient])
		}
		tint_words := transmute([4]u32)node.tint
		h = hash_words(h, tint_words[:])
		if node.parent > 0 && int(node.parent) <= index {
			h = hash_mix_u32(h, renderer.overlay_hashes[node.parent - 1])
		}
		renderer.overlay_hashes[index] = h
	}
	return true
}

ATLAS_PAGE_SIZE_PX :: 1024
