package sati
// all tests go in here
import CLAY "../clay"
import "core:mem"
import "core:sync"
import "core:testing"
import SDL "vendor:sdl3"

// Clay's current context is process-global.
@(private)
test_clay_mutex: sync.Mutex

test_element_center :: proc(state: ^State, element_id: u32) -> [2]f32 {
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	data := CLAY.GetElementData({id = element_id})
	return {data.boundingBox.x + data.boundingBox.width / 2,
	        data.boundingBox.y + data.boundingBox.height / 2}
}

@(test)
color_union_reaches_box_and_button_paint :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	fill := gradient_linear({255, 0, 0, 255}, {0, 0, 255, 255}, 90)
	config := button_config_default
	config.color = fill
	config.motion = INSTANT
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 200, height = 200, layout_direction = .TopToBottom}, ui = &ui)
		{box({width = 80, height = 30, color = {32, 64, 96, 255}}, ui = &ui)}
		{box({width = 80, height = 30, color = fill}, ui = &ui)}
		{button(config, ui = &ui)}
	}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.layout.clay)
	defer CLAY.SetCurrentContext(previous)
	commands := CLAY.EndLayout(0)
	state.in_frame = false
	ui_hits_resolve(state)
	frame := new(Paint_Frame)
	defer mem.free(frame)
	if !testing.expect(t, ui_paint_build(state, &commands, frame, {0, 0, 200, 200},
		state.layout.hit_scene.clips[:state.layout.hit_scene.clip_count])) {return}
	if !testing.expect(t, frame.command_count == 3) {return}
	rect, is_rect := frame.commands[0].data.(Paint_Rect)
	testing.expect(t, is_rect && rect.fill == Solid_Color{32, 64, 96, 255})
	for i in 1 ..< 3 {
		gradient, is_gradient := frame.commands[i].data.(Paint_Gradient)
		testing.expect(t, is_gradient && gradient == fill)
	}
}

@(test)
text_rejects_gradient_color :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: text color does not support gradients")
	_ = clay_text_config({color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
}

@(test)
overlay_rejects_gradient_color :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: overlay_color does not support gradients")
	_ = clay_element({overlay_color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
}

@(test)
border_rejects_gradient_color :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: border color does not support gradients")
	_ = resolve_borders(Border{color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
}

@(test)
shadow_rejects_gradient_color :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: shadow color does not support gradients")
	_ = resolve_shadows(Shadow{color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)})
}

@(test)
gradient_stops_reject_nested_gradients :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: gradient stops must be solid colors")
	nested := gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)
	_ = gradient_linear_stops(90, {color = nested, offset = 0}, {color = {255, 255, 255, 255}, offset = 1})
}

@(test)
animation_rejects_gradient_color :: proc(t: ^testing.T) {
	testing.expect_assert(t, "Sati: animate does not support gradient colors")
	target: Color = gradient_linear({0, 0, 0, 255}, {255, 255, 255, 255}, 90)
	_ = animate(target)
}

@(test)
text_defaults_and_gradient_overloads :: proc(t: ^testing.T) {
	defaults := clay_text_config({})
	testing.expect(t, defaults.fontSize == 18)
	testing.expect(t, defaults.textColor == Solid_Color{255, 255, 255, 255})
	large := clay_text_config({font_size = 24})
	testing.expect(t, large.fontSize == 24 && large.textColor == defaults.textColor)
	transparent := clay_text_config({color = Solid_Color{0, 0, 0, 0}})
	testing.expect(t, transparent.textColor == Solid_Color{})

	a := Solid_Color{255, 0, 0, 255}
	b := Solid_Color{0, 0, 255, 255}
	colors := gradient_linear(a, b, 90)
	stops := gradient_linear(90, {color = a, offset = 0}, {color = b, offset = 1})
	testing.expect(t, colors == stops)
	testing.expect(t, stops == gradient_linear_stops(90, {color = a, offset = 0}, {color = b, offset = 1}))
}

@(test)
decoration_shorthand_preserves_layers :: proc(t: ^testing.T) {
	config := Box_Config {
		border = Border{width = all(2), color = {255, 255, 255, 255}},
		shadow = Shadow{blur = 12, color = {0, 0, 0, 128}},
	}
	border_layers := resolve_borders(config.border)
	shadow_layers := resolve_shadows(config.shadow)
	testing.expect(t, border_layers.count == 1 && shadow_layers.count == 1)
	testing.expect(t, resolve_edges(border_layers.items[0].width) == all(Border_Width, 2))
	testing.expect(t, shadow_layers.items[0].blur == 12)
	multiple := Box_Config{
		border = borders(border_layers.items[0], {width = all(3)}),
		shadow = shadows(shadow_layers.items[0], {inset = true}),
	}
	testing.expect(t, resolve_borders(multiple.border).count == 2)
	testing.expect(t, resolve_shadows(multiple.shadow).count == 2)
	testing.expect(t, resolve_borders(Box_Config{}.border).count == 0)
	testing.expect(t, resolve_shadows(Box_Config{}.shadow).count == 0)

	style := Box_Style{
		magic = BOX_STYLE_MAGIC,
		borders = border_layers,
		shadows = shadow_layers,
	}
	frame := new(Paint_Frame)
	defer mem.free(frame)
	build := Paint_Build{frame = frame, viewport = {0, 0, 100, 100}}
	command := CLAY.RenderCommand{
		boundingBox = {0, 0, 100, 100},
		renderData = {custom = {customData = &style}},
	}
	if !testing.expect(t, ui_paint_box(&build, command)) {return}
	if !testing.expect(t, frame.command_count == 2) {return}
	shadow, is_shadow := frame.commands[0].data.(Paint_Shadow)
	border, is_border := frame.commands[1].data.(Paint_Border)
	testing.expect(t, is_shadow && shadow.blur == 12 && shadow.color == Solid_Color{0, 0, 0, 128})
	testing.expect(t, is_border && border.width == Paint_Width{2, 2, 2, 2} &&
		border.color == Solid_Color{255, 255, 255, 255})
}

@(test)
numeric_layout_sizes :: proc(t: ^testing.T) {
	same := proc(a, b: CLAY.Sizing) -> bool {
		a_axes := [2]CLAY.SizingAxis{a.width, a.height}
		b_axes := [2]CLAY.SizingAxis{b.width, b.height}
		for axis, i in a_axes {
			other := b_axes[i]
			if axis.type != other.type {return false}
			if axis.type == .Percent {
				if axis.constraints.sizePercent != other.constraints.sizePercent {return false}
			} else if axis.constraints.sizeMinMax != other.constraints.sizeMinMax {
				return false
			}
		}
		return true
	}
	testing.expect(t, same(clay_sizing(Sizing{}), CLAY.Sizing{CLAY.SizingFit(), CLAY.SizingFit()}))
	width: int = 120
	height: f32 = 44.5
	numeric := clay_element({width = width, height = height})
	testing.expect(t, same(numeric.layout.sizing, CLAY.Sizing{CLAY.SizingFixed(120), CLAY.SizingFixed(44.5)}))
	testing.expect(t, same(clay_sizing({width = -1, height = -1.0}),
		CLAY.Sizing{CLAY.SizingGrow(), CLAY.SizingGrow()}))
	testing.expect(t, same(clay_sizing({width = -5, height = -0.5}),
		CLAY.Sizing{CLAY.SizingGrow(), CLAY.SizingGrow()}))
	testing.expect(t, same(clay_sizing({width = 0, height = 0.0}),
		CLAY.Sizing{CLAY.SizingFixed(0), CLAY.SizingFixed(0)}))
	testing.expect(t, same(clay_sizing({width = grow(20, 200), height = percent(0.5)}),
		CLAY.Sizing{CLAY.SizingGrow({20, 200}), CLAY.SizingPercent(0.5)}))
	testing.expect(t, same(clay_sizing({width = fit(10, 100), height = fixed(32)}),
		CLAY.Sizing{CLAY.SizingFit({10, 100}), CLAY.SizingFixed(32)}))
}

@(test)
numeric_sizes_reach_layout :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	if !testing.expect(t, frame_begin(&ui)) {return}
	{
		box({width = 200, height = 100, layout_direction = .LeftToRight}, ui = &ui)
		{box({width = 50.5, height = -1}, id = "numeric-fixed", ui = &ui)}
		{box({width = -1, height = -1}, id = "numeric-grow", ui = &ui)}
	}
	if !testing.expect(t, frame_end(&ui)) {return}
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(get_state(&ui).layout.clay)
	defer CLAY.SetCurrentContext(previous)
	fixed_data := CLAY.GetElementData(id("numeric-fixed"))
	grow_data := CLAY.GetElementData(id("numeric-grow"))
	testing.expect(t, fixed_data.found && fixed_data.boundingBox.width == 50.5 && fixed_data.boundingBox.height == 100)
	testing.expect(t, grow_data.found && grow_data.boundingBox.width == 149.5 && grow_data.boundingBox.height == 100)
}

@(test)
scalar_border_widths :: proc(t: ^testing.T) {
	pixels: int = 2
	fraction: f32 = 1.5
	layers := borders(
		{width = 3},
		{width = pixels},
		{width = fraction},
		{width = {left = 1, top = 2, right = 3, bottom = 4}},
		{width = all(5)},
	)
	testing.expect(t, resolve_edges(layers.items[0].width) == all(Border_Width, 3))
	testing.expect(t, resolve_edges(layers.items[1].width) == all(Border_Width, 2))
	testing.expect(t, resolve_edges(layers.items[2].width) == all(Border_Width, 1.5))
	testing.expect(t, resolve_edges(layers.items[3].width) == Border_Width{1, 2, 3, 4})
	testing.expect(t, resolve_edges(layers.items[4].width) == all(Border_Width, 5))
}

@(test)
uniform_edges :: proc(t: ^testing.T) {
	element := clay_element({
		padding = 12,
		corner_radius = 4.5,
		border = {width = all(2)},
	})
	testing.expect(t, element.layout.padding == Padding{12, 12, 12, 12})
	testing.expect(t, element.cornerRadius == Corner_Radius{4.5, 4.5, 4.5, 4.5})
	testing.expect(t, element.border.width == Clay_Border_Width{})
	testing.expect(t, resolve_edges(resolve_borders(Box_Config{border = {width = all(2)}}.border).items[0].width) ==
		Border_Width{2, 2, 2, 2})

	rings := borders(
		{width = all(1.5)},
		{width = Border_Width{left = 2, bottom = 3}},
	)
	testing.expect(t, resolve_edges(rings.items[0].width) == Border_Width{1.5, 1.5, 1.5, 1.5})
	testing.expect(t, resolve_edges(rings.items[1].width) == Border_Width{left = 2, bottom = 3})
	testing.expect(t, all(Padding, 12) == element.layout.padding)
}

@(test)
animation_overloads_share_one_api_without_sharing_tracks :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)

	track := id("animation-overloads")
	motion := Motion{duration = 0.5, ease = .Linear}
	testing.expect(t, motion == tween(0.5, .Linear))
	testing.expect(t, Motion{duration = 0.5} == spring(0.5))

	for i in 0 ..< 3 {
		if !testing.expect(t, frame_begin(&ui)) {return}
		get_state(&ui).anims.dt = 0.25
		progress := f32(i) * 0.5
		on := animate(true, motion, id = track, from = 0, ui = &ui)
		off := animate(false, motion, id = track, ui = &ui)
		scalar := animate(4, motion, id = track, from = 0, ui = &ui)
		vector := animate([1]f32{8}, motion, id = track, from = [1]f32{2}, ui = &ui)
		color: Color = Solid_Color{8, 4, 2, 1}
		animated_color := animate(color, motion, id = track, from = Color(Solid_Color{}), ui = &ui)
		testing.expect(t, solid_color(animated_color, "expected solid") == Solid_Color{8, 4, 2, 1} * progress)
		testing.expect(t, on == progress && off == 0)
		testing.expect(t, scalar == 4 * progress && vector[0] == 2 + 6 * progress)
		if !testing.expect(t, frame_end(&ui)) {return}
	}
}

@(test)
automatic_ids_route_to_the_right_element :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	element_ids: [3]u32

	for frame in 0 ..< 3 {
		if frame > 0 {
			center := test_element_center(state, element_ids[frame])
			input_push(&state.interaction, {kind = .Pointer_Down, position = center, click_count = 1})
			input_push(&state.interaction, {kind = .Pointer_Up, position = center})
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		testing.expect(t, !pointer_hovered(ui = &ui) && !pointer_clicked(ui = &ui))
		testing.expect(t, interaction(ui = &ui) == Interaction_State{})
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			first := button("Same label", ui = &ui)
			second := button("Same label", ui = &ui)
			testing.expect(t, !first && second == (frame == 1))
			{
				box({width = fixed(80), height = fixed(44)}, ui = &ui)
				focusable(ui = &ui)
				testing.expect(t, pointer_pressed(ui = &ui) == (frame == 2))
				testing.expect(t, pointer_clicked(ui = &ui) == (frame == 2))
				snapshot := interaction(ui = &ui)
				testing.expect(t, snapshot.pressed == pointer_pressed(ui = &ui))
				testing.expect(t, snapshot.clicked == pointer_clicked(ui = &ui))
				testing.expect(t, snapshot.held == pointer_held(ui = &ui))
				testing.expect(t, snapshot.hovered == pointer_hovered(ui = &ui))
				testing.expect(t, snapshot.focused == keyboard_focused(ui = &ui))
				testing.expect(t, snapshot.drag_delta == pointer_drag_delta(ui = &ui))
				text("Default text", ui = &ui)
			}
			for i in 0 ..< 2 {
				box({}, ui = &ui)
				// Same animation call site, separate anonymous elements.
				testing.expect(t, animate(f32(i), ui = &ui) == f32(i))
			}
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		scene := &state.layout.hit_scene
		if !testing.expect(t, scene.entry_count == 3) {return}
		for entry, i in scene.entries[:scene.entry_count] {
			if frame == 0 {
				element_ids[i] = entry.id.id
			} else {
				testing.expect(t, entry.id.id == element_ids[i])
			}
		}
		testing.expect(t, element_ids[0] != element_ids[1] && element_ids[1] != element_ids[2])
	}
}

@(test)
string_ids_match_prebuilt_ids :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) {return}
	defer deinit(&ui)
	state := get_state(&ui)
	draft := id("save-draft")
	indexed := id("save", 7)
	motion := tween(0.5, .Linear)

	for frame in 0 ..< 2 {
		if frame == 1 {
			center := test_element_center(state, draft.id)
			input_push(&state.interaction, {kind = .Pointer_Down, position = center, click_count = 1})
			input_push(&state.interaction, {kind = .Pointer_Up, position = center})
		}
		if !testing.expect(t, frame_begin(&ui)) {return}
		state.anims.dt = 0.25
		arg: ID = "save-draft"
		if frame == 1 {arg = draft}
		testing.expect(t, animate(true, motion, id = arg, from = 0, ui = &ui) == f32(frame) * 0.5)
		{
			box({layout_direction = .TopToBottom}, ui = &ui)
			clicked := button(frame == 0 ? "Save" : "Saving…", id = "save-draft", ui = &ui)
			testing.expect(t, clicked == (frame == 1))
			testing.expect(t, !button("Save", id = indexed, ui = &ui))
			testing.expect(t, pointer_clicked("save-draft", ui = &ui) == clicked)
			testing.expect(t, pointer_clicked(draft, ui = &ui) == clicked)
			testing.expect(t, interaction("save-draft", ui = &ui).clicked == clicked)
		}
		if !testing.expect(t, frame_end(&ui)) {return}
		scene := &state.layout.hit_scene
		if !testing.expect(t, scene.entry_count == 2) {return}
		testing.expect(t, scene.entries[0].id.id == draft.id && scene.entries[1].id.id == indexed.id)
	}
}

@(test)
animation_delay_and_idle :: proc(t: ^testing.T) {
	table: Anim_Table
	key := Anim_Key{id = 1, count = 1}
	goal := [4]f32{8, 0, 0, 0}
	motion := tween(0.5, .Linear, delay = 0.125)

	anim_begin_frame(&table, 1)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
	testing.expect(t, table.active) // An entrance must schedule its next frame.

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 2)
	testing.expect(t, table.active)

	anim_begin_frame(&table, 0.375)
	testing.expect(t, anim_update(&table, key, goal, motion, {}) == goal)
	testing.expect(t, !table.active)

	anim_begin_frame(&table, 1)
	testing.expect(t, anim_update(&table, key, goal, motion, {}) == goal)
	testing.expect(t, !table.active)
}

@(test)
animation_retarget_and_duplicate_sample :: proc(t: ^testing.T) {
	table: Anim_Table
	key := Anim_Key{id = 2, count = 1}
	a := [4]f32{8, 0, 0, 0}
	b := [4]f32{16, 0, 0, 0}
	motion := tween(0.5, .Linear)

	anim_begin_frame(&table, 1)
	testing.expect(t, anim_update(&table, key, a, INSTANT, {}) == a)
	testing.expect(t, !table.active)

	anim_begin_frame(&table, 4) // Idle time before a new request doesn't age that request.
	testing.expect(t, anim_update(&table, key, b, motion, {}) == a)
	testing.expect(t, anim_update(&table, key, a, INSTANT, {}) == a)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, a, motion, {})[0] == 12)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, a, motion, {})[0] == 10)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, a, motion, {}) == a)
	testing.expect(t, !table.active)
}

@(test)
animation_tracks_are_independent_and_reenter :: proc(t: ^testing.T) {
	table: Anim_Table
	key := Anim_Key{id = 3, count = 1}
	other := key
	other.salt = ANIM_CAPACITY // Same hash bucket, different track.
	goal := [4]f32{8, 0, 0, 0}
	motion := tween(0.5, .Linear)

	anim_begin_frame(&table, 0)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
	testing.expect(t, anim_update(&table, other, goal, INSTANT, {}) == goal)

	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 4)
	anim_begin_frame(&table, 0.25) // Neither track is declared this frame.
	testing.expect(t, !table.active)
	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
}

@(test)
animation_probe_overflow_preserves_existing_tracks :: proc(t: ^testing.T) {
	table := Anim_Table{overflowed = true} // Suppress the expected overflow warning.
	key := Anim_Key{id = 4, count = 1}
	goal := [4]f32{8, 0, 0, 0}
	motion := tween(0.5, .Linear)

	anim_begin_frame(&table, 0)
	for i in 0 ..< ANIM_PROBE_MAX {
		key.salt = u32(i * ANIM_CAPACITY)
		testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 0)
	}
	key.salt = ANIM_PROBE_MAX * ANIM_CAPACITY
	testing.expect(t, anim_update(&table, key, goal, motion, {}) == goal)
	key.salt = 0
	anim_begin_frame(&table, 0.25)
	testing.expect(t, anim_update(&table, key, goal, motion, {})[0] == 4)
}

@(test)
animation_springs_keep_velocity_and_stay_finite :: proc(t: ^testing.T) {
	damping_ratios := [?]f64{0.7, 1, 2}
	for damping in damping_ratios {
		d, v: f32 = -10, 12
		split_d, split_v := d, v
		spring_advance(&d, &v, 20, damping, 0.125)
		spring_advance(&split_d, &split_v, 20, damping, 0.0625)
		spring_advance(&split_d, &split_v, 20, damping, 0.0625)
		testing.expect(t, abs(d - split_d) < 0.0001 && abs(v - split_v) < 0.0001)
	}
	d, v: f32 = -1, 1
	spring_advance(&d, &v, 6000, 10, 0.1)
	testing.expect(t, abs(d) < 0.005 && abs(v) < 0.005)

	slot := Anim_Slot{key = {count = 1}, value = {2, 0, 0, 0}, velocity = {12, 0, 0, 0}}
	anim_retarget(&slot, {}, spring(0.5))
	testing.expect(t, slot.velocity[0] == 12)
	anim_step(&slot, 0.001)
	testing.expect(t, slot.value[0] > 2) // It keeps moving briefly before turning around.
}

@(test)
nested_focus_clips_survive_until_next_frame :: proc(t: ^testing.T) {
	sync.mutex_lock(&test_clay_mutex)
	defer sync.mutex_unlock(&test_clay_mutex)
	ui: Context
	if !testing.expect(t, init({headless = true}, &ui) == .None) { return }
	defer deinit(&ui)
	if !testing.expect(t, frame_begin(&ui)) { return }
	{
		box({width = fixed(180), height = fixed(80), clip = {horizontal = true, vertical = true},
		     corner_radius = all(16)}, id("outer"), &ui)
		{
			box({width = grow(), height = grow()}, ui = &ui)
			{
				box({width = grow(), height = grow(), clip = {vertical = true}}, id("inner"), &ui)
				{button(id = id("nested"), ui = &ui)}
			}
		}
		{button(id = id("outer_sibling"), ui = &ui)}
	}
	{button(id = id("unclipped"), ui = &ui)}
	if !testing.expect(t, frame_end(&ui)) { return }

	state := get_state(&ui)

	// Gradient stops are clamped, sorted, and copied as neutral paint colours.
	two_stop := gradient_linear({1, 2, 3, 4}, {5, 6, 7, 8}, 90)
	testing.expect(t, two_stop.kind == .Linear && two_stop.count == 2)
	testing.expect(t, two_stop.stops[0].offset == 0 && two_stop.stops[1].offset == 1)

	gradient := gradient_linear_stops(
		45,
		{color = {104, 40, 148, 255}, offset = 1.5},
		{color = {255, 196, 64, 255}, offset = -0.5},
		{color = {255, 80, 80, 255}, offset = 0.5},
		{color = {64, 200, 120, 255}, offset = 0.5},
	)
	testing.expect(t, gradient.kind == .Linear && gradient.count == 4)
	testing.expect(t, gradient.stops[0].offset == 0)
	testing.expect(t, gradient.stops[1].offset == 0.5)
	testing.expect(t, gradient.stops[2].offset == 0.5)
	testing.expect(t, gradient.stops[3].offset == 1)
	testing.expect(t, gradient.stops[0].color == Solid_Color{255, 196, 64, 255})
	testing.expect(t, gradient.stops[1].color == Solid_Color{255, 80, 80, 255})
	testing.expect(t, gradient.stops[2].color == Solid_Color{64, 200, 120, 255})
	testing.expect(t, gradient.stops[3].color == Solid_Color{104, 40, 148, 255})

	instance := quad_instance_from_gradient(
		{x = 10, y = 20, w = 100, h = 50},
		{8, 8, 8, 8},
		gradient,
		{0, 0, 100, 100},
		1,
		{1, 1, 1, 0},
	)
	testing.expect(t, instance.kind == KIND_GRADIENT)
	testing.expect(t, instance.color0 == color_to_fcolor(gradient.stops[0].color))
	testing.expect(t, instance.color1 == color_to_fcolor(gradient.stops[1].color))
	testing.expect(t, instance.color2 == color_to_fcolor(gradient.stops[2].color))
	testing.expect(t, instance.color3 == color_to_fcolor(gradient.stops[3].color))
	testing.expect(t, instance.uv_rect.z == 4)
	testing.expect(t, instance.effect == [4]f32{0, 0.5, 0.5, 1})

	// Image handles are 1-based indices, and a cleared slot no longer resolves.
	h1 := images_acquire(&state.images, "handle-a.png", false)
	h2 := images_acquire(&state.images, "handle-b.png", false)
	testing.expect(t, h1 == 1 && h2 == 2)
	with_mips := images_acquire(&state.images, "handle-a.png", true)
	testing.expect(t, with_mips != INVALID_IMAGE_HANDLE && with_mips != h1 && with_mips != h2)
	testing.expect(t, images_acquire(&state.images, "handle-a.png", false) == h1)
	testing.expect(t, images_acquire(&state.images, "handle-a.png", true) == with_mips)
	testing.expect(t, image_entry(&state.images, h1) != nil)
	destroy_image(h1, &ui)
	testing.expect(t, image_entry(&state.images, h1) == nil)
	testing.expect(t, image_entry(&state.images, with_mips) != nil)
	testing.expect(t, image_entry(&state.images, h2) != nil)
	testing.expect(t, image_from_rawptr(image_to_rawptr(h2)) == h2)
	testing.expect(t, gpu_image_slot(&state.renderer, INVALID_IMAGE_HANDLE) == nil)

	testing.expect(t, gpu_mip_level_count(1, 1) == 1)
	testing.expect(t, gpu_mip_level_count(2, 1) == 2)
	testing.expect(t, gpu_mip_level_count(3, 3) == 2)
	testing.expect(t, gpu_mip_level_count(4096, 4096) == 13)

	scene := &state.layout.hit_scene
	if !testing.expect(t, scene.entry_count == 3 && scene.clip_count == 3) { return }
	testing.expect(t, scene.clips[2].parent_index == 1)
	testing.expect(t, scene.entries[0] == Hit_Entry{{id("nested").id}, 2})
	testing.expect(t, scene.entries[1] == Hit_Entry{{id("outer_sibling").id}, 1})
	testing.expect(t, scene.entries[2] == Hit_Entry{{id("unclipped").id}, 0})

	// Keyboard routing happens before the now-empty declaration list replaces the old one.
	input_push(&state.interaction, {kind = .Key_Down, scancode = .TAB})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, state.interaction.focus.id.id == id("nested").id)
	testing.expect(t, frame_end(&ui))
	testing.expect(t, scene.entry_count == 0 && scene.clip_count == 1)

	// Keyboard focus is queryable and is cleared by pointer focus.
	nested := id("nested")
	testing.expect(t, state.interaction.focus.visible)
	testing.expect(t, keyboard_focused(nested, &ui))
	if !testing.expect(t, frame_begin(&ui)) { return }
	{ button(id = nested, ui = &ui) }
	if !testing.expect(t, frame_end(&ui)) { return }

	center := test_element_center(state, nested.id)
	input_push(&state.interaction, {
		kind = .Pointer_Down, position = center, click_count = 1,
	})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, state.interaction.focus.id.id == nested.id)
	testing.expect(t, !state.interaction.focus.visible)
	testing.expect(t, !keyboard_focused(nested, &ui))
	{ button(id = nested, ui = &ui) }
	testing.expect(t, frame_end(&ui))

	// Dragging beyond the click slop keeps delivering motion to the press owner,
	// including release outside its bounds, but never later unpressed motion.
	input_push(&state.interaction, {kind = .Pointer_Move, position = center + [2]f32{9, 0}})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, pointer_drag_delta(nested, &ui) == [2]f32{9, 0})
	{ button(id = nested, ui = &ui) }
	if !testing.expect(t, frame_end(&ui)) { return }
	input_push(&state.interaction, {kind = .Pointer_Up, position = center + [2]f32{200, 4}})
	input_push(&state.interaction, {kind = .Pointer_Move, position = center})
	if !testing.expect(t, frame_begin(&ui)) { return }
	testing.expect(t, pointer_drag_delta(nested, &ui) == [2]f32{191, 4})
	testing.expect(t, !pointer_clicked(nested, ui = &ui))
	if !testing.expect(t, frame_end(&ui)) { return }

	// Key releases are not routed, so they must not consume queue slots.
	for _ in 0 ..< INPUT_EVENT_COUNT_MAX {
		event: SDL.Event
		event.key = {
			type = .KEY_UP,
			scancode = .A,
			mod = SDL.KMOD_NONE,
			down = false,
		}
		feed_event(&event, &ui)
	}
	left: SDL.Event
	left.button = {
		type = .MOUSE_BUTTON_DOWN,
		button = SDL.BUTTON_LEFT,
		clicks = 1,
		x = 10,
		y = 10,
		down = true,
	}
	feed_event(&left, &ui)
	testing.expect(t, state.interaction.input.event_count == 1)
	testing.expect(t, .Input_Overflow not_in state.interaction.warnings)

	if !testing.expect(t, frame_begin(&ui)) { return }
	if !testing.expect(t, frame_end(&ui)) { return }

	// Non-left pointer presses are not routed, so they must not consume queue slots.
	for _ in 0 ..< INPUT_EVENT_COUNT_MAX {
		event: SDL.Event
		event.button = {
			type = .MOUSE_BUTTON_DOWN,
			button = SDL.BUTTON_RIGHT,
			clicks = 1,
			x = 10,
			y = 10,
			down = true,
		}
		feed_event(&event, &ui)
	}
	left.button.type = .MOUSE_BUTTON_DOWN
	feed_event(&left, &ui)
	testing.expect(t, state.interaction.input.event_count == 1)
	testing.expect(t, .Input_Overflow not_in state.interaction.warnings)
}
