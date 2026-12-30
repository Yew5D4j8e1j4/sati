package sati

import "core:math"

FRAME_DT_MAX :: 0.05

get_frame_dt :: proc(ctx: ^Context = nil) -> f32 {
	state := get_context_state(ctx)
	return state != nil ? state.frame_dt : 0
}

get_frame_time :: proc(ctx: ^Context = nil) -> f64 {
	state := get_context_state(ctx)
	return state != nil ? f64(state.frame_time_ns) / 1e9 : 0
}

@(private)
seconds_to_ns :: proc(seconds: f32) -> u64 {
	if seconds <= 0 || math.is_nan(seconds) || math.is_inf(seconds) {return 0}
	return u64(math.round(f64(seconds) * 1_000_000)) * 1_000
}

advance_time :: proc(dt_seconds: f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || !state.headless {return}
	if math.is_nan(dt_seconds) || math.is_inf(dt_seconds) {return}
	if dt_seconds > 0 {
		state.headless_time_ns += seconds_to_ns(dt_seconds)
	}
	request_frame(ctx)
}

schedule_frame_in :: proc(delay_seconds: f32, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil || math.is_nan(delay_seconds) || math.is_inf(delay_seconds) {return}
	if delay_seconds <= 0 {
		request_frame(ctx)
		return
	}
	request_frame_at(state, state.frame_time_ns + seconds_to_ns(delay_seconds))
}

@(private)
Animated_F32 :: struct {
	current, target: f32,
}

@(private)
Animated_Duration :: struct {
	value: f32,
}

@(private)
animation_state :: proc($T: typeid, id: ID, ctx: ^Context) -> (value: ^T, created: bool) {
	if val, cr := element_state(T, id, ctx = ctx); val != nil {
		return val, cr
	}
	// Allow standalone named animation IDs (e.g. animate_spring_f32("my_spring", ...))
	// even when no UI box with that exact name was declared in the current scope.
	state := get_context_state(ctx)
	if state == nil {return nil, false}
	parent_id: u64 = 0
	if state.is_frame_open && state.layout.open < len(state.layout.building.elements) {
		parent_id = state.layout.building.elements[state.layout.open].id
	}
	synth: Element_ID
	switch k in id {
	case string:
		if len(k) == 0 {return nil, false}
		synth = {scoped_hash(parent_id, .Named, Element_Key{name = k})}
	case Element_Key:
		if len(k.name) == 0 && k.index == 0 {return nil, false}
		synth = {scoped_hash(parent_id, .Named, k)}
	case Scoped_Element_Key:
		synth = {scoped_hash(k.parent.id, .Named, k.key)}
	case Element_ID:
		synth = k
	}
	if synth.id == 0 {return nil, false}
	return element_state_by_id(T, synth, state)
}

// Linearly animate a boolean (0 -> 1 or 1 -> 0) over an exact duration in milliseconds.
// Respects reduced_motion and schedules frames automatically while transitioning.
animate_bool :: proc(id: ID, active: bool, duration_ms: f32 = 100, ctx: ^Context = nil) -> f32 {
	target := f32(active ? 1 : 0)
	anim, created := animation_state(Animated_Duration, id, ctx)
	if anim == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion || duration_ms <= 0 || math.is_nan(duration_ms) {
		anim.value = target
		return target
	}
	if anim.value == target {return target}
	dt := get_frame_dt(ctx)
	if dt > 0 {
		step := (dt * 1000) / max(duration_ms, 0.001)
		if target > anim.value {
			anim.value = min(anim.value + step, target)
		} else {
			anim.value = max(anim.value - step, target)
		}
	}
	if anim.value != target {
		request_frame(ctx)
	}
	return anim.value
}

Spring_Config :: struct {
	duration: f32,
	bounce:   f32,
	// Effects never overshoot, including when retargeted with existing velocity.
	effect:   bool,
}

DEFAULT_SPRING :: Spring_Config{duration = 0.40}

Spring_F32 :: struct {
	value:    f32,
	velocity: f32,
}

// Advance an analytical spring. Duration sets the natural period; zero bounce
// is critical damping, positive bounce is underdamped and negative overdamped.
// Change the target freely: the spatial spring retains its current velocity.
step_spring :: proc(spring: ^Spring_F32, target: f32, dt: f32, config := DEFAULT_SPRING) -> (settled: bool) {
	if spring == nil || !is_finite_f32(target) {return true}
	if !is_finite_f32(config.duration) || config.duration <= 0 ||
	   !is_finite_f32(spring.value) || !is_finite_f32(spring.velocity) {
		spring^ = {value = target}
		return true
	}
	if !is_finite_f32(dt) || dt <= 0 {return spring.value == target && spring.velocity == 0}

	omega := 2 * math.PI / f64(max(config.duration, 0.001))
	bounce := is_finite_f32(config.bounce) && !config.effect ? clamp(config.bounce, -0.95, 0.95) : 0
	damping := 1 - f64(bounce)
	x := f64(spring.value) - f64(target)
	v := f64(spring.velocity)
	if config.effect {
		// The critically damped solution is monotone for these velocities.
		v = clamp(v, min(0, -omega*x), max(0, -omega*x))
	}
	t := f64(dt)
	gamma := damping * omega
	if abs(damping - 1) < 1e-4 {
		b := v + omega*x
		e := math.exp_f64(-omega*t)
		x, v = (x + b*t)*e, (v - omega*b*t)*e
	} else if damping < 1 {
		w := omega * math.sqrt(1 - damping*damping)
		c, s := math.cos(w*t), math.sin(w*t)
		e := math.exp_f64(-gamma*t)
		x, v = e*(x*c + (v + gamma*x)/w*s), e*(v*c - (gamma*v + omega*omega*x)/w*s)
	} else {
		w := omega * math.sqrt(damping*damping - 1)
		r1, r2 := -gamma+w, -gamma-w
		a := (v-r2*x)/(r1-r2)
		slow, fast := a*math.exp_f64(r1*t), (x-a)*math.exp_f64(r2*t)
		x, v = slow+fast, r1*slow+r2*fast
	}
	if abs(x) <= 0.0005 && abs(v) <= 0.0005 || !is_finite_f32(f32(x + f64(target))) || !is_finite_f32(f32(v)) {
		spring^ = {value = target}
		return true
	}
	spring^ = {value = f32(x + f64(target)), velocity = f32(v)}
	return false
}

animate_spring_f32 :: proc(id: ID, target: f32, config := DEFAULT_SPRING, ctx: ^Context = nil) -> f32 {
	spring, created := animation_state(Spring_F32, id, ctx)
	if spring == nil {return target}
	if !is_finite_f32(target) {return spring.value}
	if created || get_platform_metrics(ctx).reduced_motion {
		spring^ = {value = target}
	} else if !step_spring(spring, target, get_frame_dt(ctx), config) {
		request_frame(ctx)
	}
	return spring.value
}

animate_f32 :: proc(id: ID, target: f32, half_life_ms: f32 = 50, ctx: ^Context = nil) -> f32 {
	anim, created := animation_state(Animated_F32, id, ctx)
	if anim == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion || half_life_ms <= 0 || math.is_nan(half_life_ms) {
		anim.current = target
		anim.target = target
		return target
	}
	anim.target = target
	if math.is_inf(half_life_ms) {
		return anim.current
	}
	if abs(anim.current - target) <= 0.0005 {
		anim.current = target
		return target
	}
	dt := get_frame_dt(ctx)
	if dt > 0 {
		dt_ms := dt * 1000
		alpha := 1 - math.exp(-math.LN2 * dt_ms / max(half_life_ms, 0.001))
		anim.current += (target - anim.current) * alpha
	}
	if abs(anim.current - target) <= 0.0005 {
		anim.current = target
	} else {
		request_frame(ctx)
	}
	return anim.current
}

// -----------------------------------------------------------------------------
// Easing Curves, Cubic-Bezier, Multi-Stop Keyframes, Vec2 & Color Animation
// -----------------------------------------------------------------------------

Easing :: enum u8 {
	Linear,
	Ease_In,               // CSS ease-in (0.42, 0, 1, 1)
	Ease_Out,              // CSS ease-out (0, 0, 0.58, 1)
	Ease_In_Out,           // CSS ease-in-out (0.42, 0, 0.58, 1)
	Standard,              // M3 Standard (0.2, 0, 0, 1)
	Emphasized_Decelerate, // M3 Emphasized Decelerate (0.05, 0.7, 0.1, 1)
	Emphasized_Accelerate, // M3 Emphasized Accelerate (0.3, 0, 0.8, 0.15)
	Back_Out,              // Slight overshoot settle
	Bounce_Out,            // Classic bounce settle
}

Cubic_Bezier :: struct {
	x1, y1, x2, y2: f32,
}

@(private)
bezier_sample :: proc(a1, a2, t: f32) -> f32 {
	// ((1 - 3*a2 + 3*a1)*t + (3*a2 - 6*a1))*t + 3*a1) * t
	c3 := 1 - 3 * a2 + 3 * a1
	c2 := 3 * a2 - 6 * a1
	c1 := 3 * a1
	return ((c3 * t + c2) * t + c1) * t
}

@(private)
bezier_slope :: proc(a1, a2, t: f32) -> f32 {
	c3 := 1 - 3 * a2 + 3 * a1
	c2 := 3 * a2 - 6 * a1
	c1 := 3 * a1
	return (3 * c3 * t + 2 * c2) * t + c1
}

// Evaluate a CSS / Material cubic-bezier(x1, y1, x2, y2) curve at normalized progress t in [0, 1].
eval_cubic_bezier :: proc(b: Cubic_Bezier, t: f32) -> f32 {
	if t <= 0 {return 0}
	if t >= 1 {return 1}
	// Newton-Raphson for x(u) = t, falling back to bisection when slope is flat.
	u := t
	for _ in 0 ..< 6 {
		dx := bezier_sample(b.x1, b.x2, u) - t
		if abs(dx) < 1e-5 {break}
		sl := bezier_slope(b.x1, b.x2, u)
		if abs(sl) < 1e-5 {break}
		u = clamp(u - dx / sl, 0, 1)
	}
	if abs(bezier_sample(b.x1, b.x2, u) - t) > 1e-4 {
		lo: f32 = 0
		hi: f32 = 1
		u = t
		for _ in 0 ..< 14 {
			x := bezier_sample(b.x1, b.x2, u)
			if abs(x - t) < 1e-5 {break}
			if x < t {lo = u} else {hi = u}
			u = (lo + hi) * 0.5
		}
	}
	return bezier_sample(b.y1, b.y2, u)
}

// Evaluate a built-in Easing curve at normalized progress t in [0, 1].
eval_easing :: proc(easing: Easing, t: f32) -> f32 {
	ct := clamp(t, 0, 1)
	switch easing {
	case .Linear:
		return ct
	case .Ease_In:
		return eval_cubic_bezier({0.42, 0, 1, 1}, ct)
	case .Ease_Out:
		return eval_cubic_bezier({0, 0, 0.58, 1}, ct)
	case .Ease_In_Out:
		return eval_cubic_bezier({0.42, 0, 0.58, 1}, ct)
	case .Standard:
		return eval_cubic_bezier({0.2, 0, 0, 1}, ct)
	case .Emphasized_Decelerate:
		return eval_cubic_bezier({0.05, 0.7, 0.1, 1}, ct)
	case .Emphasized_Accelerate:
		return eval_cubic_bezier({0.3, 0, 0.8, 0.15}, ct)
	case .Back_Out:
		c1 :: f32(1.70158)
		c3 :: c1 + 1
		u := ct - 1
		return 1 + c3 * u * u * u + c1 * u * u
	case .Bounce_Out:
		n1 :: f32(7.5625)
		d1 :: f32(2.75)
		if ct < 1 / d1 {
			return n1 * ct * ct
		} else if ct < 2 / d1 {
			u := ct - 1.5 / d1
			return n1 * u * u + 0.75
		} else if ct < 2.5 / d1 {
			u := ct - 2.25 / d1
			return n1 * u * u + 0.9375
		}
		u := ct - 2.625 / d1
		return n1 * u * u + 0.984375
	}
	return ct
}

@(private)
Animated_Eased :: struct {
	start_val:   f32,
	target_val:  f32,
	current_val: f32,
	elapsed_ms:  f32,
}

// Animate a scalar toward target over duration_ms using the chosen Easing curve.
// Retargeting smoothly starts from the current in-flight value.
animate_eased :: proc(
	id: ID,
	target: f32,
	duration_ms: f32 = 220,
	easing: Easing = .Standard,
	ctx: ^Context = nil,
) -> f32 {
	anim, created := animation_state(Animated_Eased, id, ctx)
	if anim == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion || duration_ms <= 0 || !is_finite_f32(target) {
		anim^ = {start_val = target, target_val = target, current_val = target, elapsed_ms = duration_ms}
		return target
	}
	if anim.target_val != target {
		anim.start_val = anim.current_val
		anim.target_val = target
		anim.elapsed_ms = 0
	}
	if anim.elapsed_ms < duration_ms {
		anim.elapsed_ms = min(anim.elapsed_ms + get_frame_dt(ctx) * 1000, duration_ms)
		frac := anim.elapsed_ms / max(duration_ms, 0.001)
		e := eval_easing(easing, frac)
		anim.current_val = anim.start_val + (anim.target_val - anim.start_val) * e
		if anim.elapsed_ms < duration_ms {
			request_frame(ctx)
		} else {
			anim.current_val = anim.target_val
		}
	}
	return anim.current_val
}

Keyframe :: struct {
	time:   f32,    // normalized 0..1 along the timeline
	value:  f32,
	easing: Easing, // easing used for the segment starting at this keyframe
}

Keyframe_Mode :: enum u8 {
	Once,
	Loop,
	Ping_Pong,
}

@(private)
Keyframe_State :: struct {
	elapsed: f32,
	was_act: bool,
}

// Evaluate a multi-stop keyframe timeline. Keyframes must be ordered by ascending `time` in [0, 1].
// When `active` transitions from false -> true in `.Once` mode, the timeline restarts from 0.
animate_keyframes :: proc(
	id: ID,
	keyframes: []Keyframe,
	duration_sec: f32,
	mode: Keyframe_Mode = .Once,
	active: bool = true,
	ctx: ^Context = nil,
) -> f32 {
	if len(keyframes) == 0 {return 0}
	if len(keyframes) == 1 {return keyframes[0].value}
	st, created := animation_state(Keyframe_State, id, ctx)
	if st == nil {return keyframes[0].value}
	if created {
		st.elapsed = 0
		st.was_act = active
	}
	if get_platform_metrics(ctx).reduced_motion || duration_sec <= 0 {
		return active ? keyframes[len(keyframes) - 1].value : keyframes[0].value
	}
	if active && !st.was_act && mode == .Once {
		st.elapsed = 0
	}
	st.was_act = active

	if active {
		st.elapsed += get_frame_dt(ctx)
		switch mode {
		case .Once:
			if st.elapsed < duration_sec {
				request_frame(ctx)
			} else {
				st.elapsed = duration_sec
			}
		case .Loop, .Ping_Pong:
			request_frame(ctx)
		}
	}

	raw_t := st.elapsed / max(duration_sec, 0.001)
	norm_t: f32
	switch mode {
	case .Once:
		norm_t = clamp(raw_t, 0, 1)
	case .Loop:
		norm_t = raw_t - math.floor(raw_t)
	case .Ping_Pong:
		cyc := raw_t - math.floor(raw_t * 0.5) * 2
		norm_t = cyc <= 1 ? cyc : 2 - cyc
	}

	if norm_t <= keyframes[0].time {return keyframes[0].value}
	last := keyframes[len(keyframes) - 1]
	if norm_t >= last.time {return last.value}

	for i in 0 ..< len(keyframes) - 1 {
		a := keyframes[i]
		b := keyframes[i + 1]
		if norm_t >= a.time && norm_t <= b.time {
			span := max(b.time - a.time, 1e-6)
			seg_t := (norm_t - a.time) / span
			e := eval_easing(a.easing, seg_t)
			return a.value + (b.value - a.value) * e
		}
	}
	return last.value
}

@(private)
Animated_Vec2 :: struct {
	current: [2]f32,
}

animate_vec2 :: proc(id: ID, target: [2]f32, half_life_ms: f32 = 50, ctx: ^Context = nil) -> [2]f32 {
	anim, created := animation_state(Animated_Vec2, id, ctx)
	if anim == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion || half_life_ms <= 0 {
		anim.current = target
		return target
	}
	dx := target.x - anim.current.x
	dy := target.y - anim.current.y
	if abs(dx) <= 0.0005 && abs(dy) <= 0.0005 {
		anim.current = target
		return target
	}
	dt := get_frame_dt(ctx)
	if dt > 0 {
		alpha := 1 - math.exp(-math.LN2 * (dt * 1000) / max(half_life_ms, 0.001))
		anim.current.x += dx * alpha
		anim.current.y += dy * alpha
	}
	if abs(target.x - anim.current.x) <= 0.0005 && abs(target.y - anim.current.y) <= 0.0005 {
		anim.current = target
	} else {
		request_frame(ctx)
	}
	return anim.current
}

@(private)
Animated_Color :: struct {
	current: RGBA,
}

animate_color :: proc(id: ID, target: RGBA, half_life_ms: f32 = 50, ctx: ^Context = nil) -> RGBA {
	anim, created := animation_state(Animated_Color, id, ctx)
	if anim == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion || half_life_ms <= 0 {
		anim.current = target
		return target
	}
	dr := target.r - anim.current.r
	dg := target.g - anim.current.g
	db := target.b - anim.current.b
	da := target.a - anim.current.a
	if abs(dr) <= 0.0005 && abs(dg) <= 0.0005 && abs(db) <= 0.0005 && abs(da) <= 0.0005 {
		anim.current = target
		return target
	}
	dt := get_frame_dt(ctx)
	if dt > 0 {
		alpha := 1 - math.exp(-math.LN2 * (dt * 1000) / max(half_life_ms, 0.001))
		anim.current.r += dr * alpha
		anim.current.g += dg * alpha
		anim.current.b += db * alpha
		anim.current.a += da * alpha
	}
	if abs(target.r - anim.current.r) <= 0.0005 && abs(target.g - anim.current.g) <= 0.0005 &&
	   abs(target.b - anim.current.b) <= 0.0005 && abs(target.a - anim.current.a) <= 0.0005 {
		anim.current = target
	} else {
		request_frame(ctx)
	}
	return anim.current
}


// -----------------------------------------------------------------------------
// IMGUI Animated Transitions (AnimatedVisibility, animateContentSize, SharedElement)
// -----------------------------------------------------------------------------

@(private)
Animated_Visibility_State :: struct {
	spring:      Spring_F32,
	initialized: bool,
}

// Jetpack Compose AnimatedVisibility parity for IMGUI:
// Drives a spring 0 -> 1 when `visible` is true and 1 -> 0 when `visible` turns false,
// keeping `should_render == true` while the exit animation is still in flight (progress > 0.002).
animated_visibility :: proc(
	id: ID,
	visible: bool,
	config: Spring_Config = DEFAULT_SPRING,
	ctx: ^Context = nil,
) -> (should_render: bool, progress: f32) {
	state := get_context_state(ctx)
	if state == nil {return visible, visible ? 1 : 0}
	s, created := animation_state(Animated_Visibility_State, id, ctx)
	if s == nil {return visible, visible ? 1 : 0}
	target: f32 = visible ? 1 : 0
	if created || !s.initialized {
		s.spring = {value = target, velocity = 0}
		s.initialized = true
		return visible, target
	}
	if state.metrics.reduced_motion {
		s.spring = {value = target, velocity = 0}
		return visible, target
	}
	dt := clamp(state.frame_dt, f32(0), f32(0.05))
	settled := step_spring(&s.spring, target, dt, config)
	if !settled {
		request_frame(ctx)
	}
	p := clamp(s.spring.value, f32(0), f32(1))
	return visible || p > 0.002, p
}

@(private)
Content_Size_Anim_State :: struct {
	spring_w:    Spring_F32,
	spring_h:    Spring_F32,
	target_w:    f32,
	target_h:    f32,
	initialized: bool,
}

// Jetpack Compose Modifier.animateContentSize() parity for IMGUI:
// Smoothly springs a container's dimensions from its previous completed size whenever its
// target size changes. Pass explicit dimensions, or 0 on either axis to auto-track
// `previous_bounds(id)` (returning `fit()` on frame 0 so layout measures natural size).
animate_content_size :: proc(
	id: ID,
	target_size: [2]f32 = {},
	config: Spring_Config = DEFAULT_SPRING,
	ctx: ^Context = nil,
) -> (w: Axis_Sizing, h: Axis_Sizing, animating: bool) {
	state := get_context_state(ctx)
	if state == nil {
		return target_size.x > 0 ? fixed(target_size.x) : fit(),
			target_size.y > 0 ? fixed(target_size.y) : fit(), false
	}
	auto_x := target_size.x <= 0
	auto_y := target_size.y <= 0
	pb, has_pb := previous_bounds(id, ctx)
	if (auto_x || auto_y) && !has_pb {
		return auto_x ? fit() : fixed(target_size.x),
			auto_y ? fit() : fixed(target_size.y), false
	}
	s, created := animation_state(Content_Size_Anim_State, id, ctx)
	if s == nil {
		return auto_x ? fit() : fixed(target_size.x),
			auto_y ? fit() : fixed(target_size.y), false
	}
	tw := auto_x ? pb.width : max(target_size.x, 0)
	th := auto_y ? pb.height : max(target_size.y, 0)
	if created || !s.initialized {
		s.spring_w = {value = tw}
		s.spring_h = {value = th}
		s.target_w = tw
		s.target_h = th
		s.initialized = true
		return auto_x ? fit() : fixed(tw), auto_y ? fit() : fixed(th), false
	}
	if state.metrics.reduced_motion {
		s.spring_w = {value = tw}
		s.spring_h = {value = th}
		return auto_x ? fit() : fixed(tw), auto_y ? fit() : fixed(th), false
	}
	dt := clamp(state.frame_dt, f32(0), f32(0.05))
	sw := step_spring(&s.spring_w, tw, dt, config)
	sh := step_spring(&s.spring_h, th, dt, config)
	s.target_w = tw
	s.target_h = th
	if !sw || !sh {
		request_frame(ctx)
		animating = true
	}
	w_out := auto_x && sw ? fit() : fixed(max(s.spring_w.value, 0))
	h_out := auto_y && sh ? fit() : fixed(max(s.spring_h.value, 0))
	return w_out, h_out, animating
}

@(private)
Shared_Element_Record :: struct {
	bounds:     Bounds,
	owner_id:   u64,
	last_frame: u64,
}

@(private)
Shared_Element_Anim :: struct {
	dx, dy:     Spring_F32,
	sx, sy:     Spring_F32,
	last_owner: u64,
	active:     bool,
}

// Jetpack Compose SharedTransitionLayout / sharedElement hero transition parity for IMGUI:
// Call with a stable `shared_key` (e.g. "album_art_42") on the element's `id`.
// When the same `shared_key` appears on a new element or moves to a new screen/tab,
// returns a live spring Transform_2D (translate + scale) morphing from the previous rect
// to the new rect.
shared_element_transform :: proc(
	shared_key: string,
	id: ID,
	config: Spring_Config = DEFAULT_SPRING,
	ctx: ^Context = nil,
) -> Transform_2D {
	state := get_context_state(ctx)
	if state == nil || len(shared_key) == 0 {return {}}
	elem := resolve_element_id(state, id)
	if elem.id == 0 {return {}}
	key_hash := hash_string_64(shared_key)

	cur_bounds, has_cur := previous_bounds(elem, ctx)
	rec, has_rec := &state.shared_elements[key_hash]
	anim, _ := animation_state(Shared_Element_Anim, elem, ctx)

	if has_cur && cur_bounds.width > 0 && cur_bounds.height > 0 {
		if has_rec && rec.owner_id != elem.id && rec.bounds.width > 0 && rec.bounds.height > 0 && anim != nil && anim.last_owner != elem.id {
			// Hero handoff from previous screen/element to this new element!
			old_cx := rec.bounds.x + rec.bounds.width * 0.5
			old_cy := rec.bounds.y + rec.bounds.height * 0.5
			new_cx := cur_bounds.x + cur_bounds.width * 0.5
			new_cy := cur_bounds.y + cur_bounds.height * 0.5
			anim.dx = {value = old_cx - new_cx}
			anim.dy = {value = old_cy - new_cy}
			anim.sx = {value = clamp(rec.bounds.width / cur_bounds.width, 0.1, 10.0)}
			anim.sy = {value = clamp(rec.bounds.height / cur_bounds.height, 0.1, 10.0)}
			anim.last_owner = elem.id
			anim.active = !state.metrics.reduced_motion
			if anim.active {request_frame(ctx)}
		}
		// Prune stale shared_elements so dynamic keys cannot grow state.shared_elements unboundedly.
		SHARED_ELEMENTS_MAX :: 256
		if len(state.shared_elements) >= SHARED_ELEMENTS_MAX && !(key_hash in state.shared_elements) {
			stale := make([dynamic]u64, 0, 32, context.temp_allocator)
			for k, v in state.shared_elements {
				if state.frame_sequence > v.last_frame + 600 {
					append(&stale, k)
				}
			}
			for k in stale {delete_key(&state.shared_elements, k)}
			if len(state.shared_elements) >= SHARED_ELEMENTS_MAX {
				clear(&state.shared_elements)
			}
		}
		state.shared_elements[key_hash] = Shared_Element_Record{
			bounds     = cur_bounds,
			owner_id   = elem.id,
			last_frame = state.frame_sequence,
		}
	}

	if anim == nil || !anim.active {return {}}
	dt := clamp(state.frame_dt, f32(0), f32(0.05))
	s1 := step_spring(&anim.dx, 0, dt, config)
	s2 := step_spring(&anim.dy, 0, dt, config)
	s3 := step_spring(&anim.sx, 1, dt, config)
	s4 := step_spring(&anim.sy, 1, dt, config)
	if s1 && s2 && s3 && s4 {
		anim.active = false
		return {}
	}
	request_frame(ctx)
	return Transform_2D{
		translate = {anim.dx.value, anim.dy.value},
		scale     = {anim.sx.value, anim.sy.value},
		origin    = {0.5, 0.5},
	}
}

@(private = "file")
hash_string_64 :: proc(s: string) -> u64 {
	h := u64(14695981039346656037)
	for b in transmute([]u8)s {
		h = (h ~ u64(b)) * 1099511628211
	}
	return h
}
