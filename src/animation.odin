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

Step_Jump :: enum u8 {
	End,   // CSS jump-end / steps(n, end)
	Start, // CSS jump-start / steps(n, start)
	Both,  // CSS jump-both
	None,  // CSS jump-none
}

Step_Curve :: struct {
	steps: int,
	jump:  Step_Jump,
}

Custom_Curve_Proc :: #type proc(t: f32) -> f32

Curve :: union {
	Easing,
	Cubic_Bezier,
	Step_Curve,
	Custom_Curve_Proc,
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

// Evaluate a CSS steps(n, jump) curve at normalized progress t in [0, 1].
eval_step_curve :: proc(sc: Step_Curve, t: f32) -> f32 {
	n := max(sc.steps, 1)
	ct := clamp(t, 0, 1)
	if ct <= 0 {return sc.jump == .Start || sc.jump == .Both ? 1.0 / f32(sc.jump == .Both ? n + 1 : n) : 0}
	if ct >= 1 {return 1}
	idx := int(math.floor(ct * f32(n)))
	switch sc.jump {
	case .End:
		return clamp(f32(idx) / f32(n), 0, 1)
	case .Start:
		return clamp(f32(idx + 1) / f32(n), 0, 1)
	case .Both:
		return clamp(f32(idx + 1) / f32(n + 1), 0, 1)
	case .None:
		if n <= 1 {return ct >= 0.5 ? 1 : 0}
		return clamp(f32(min(idx, n - 1)) / f32(n - 1), 0, 1)
	}
	return ct
}

// Evaluate any Curve (built-in Easing, custom Cubic_Bezier, Step_Curve, or Custom_Curve_Proc).
eval_curve :: proc(curve: Curve, t: f32) -> f32 {
	ct := clamp(t, 0, 1)
	switch c in curve {
	case Easing:
		return eval_easing(c, ct)
	case Cubic_Bezier:
		return eval_cubic_bezier(c, ct)
	case Step_Curve:
		return eval_step_curve(c, ct)
	case Custom_Curve_Proc:
		if c != nil {return c(ct)}
		return ct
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

// Animate a scalar toward target over duration_ms using any Curve (Easing, Cubic_Bezier, Step_Curve, or Custom_Curve_Proc).
// Optional delay_ms supports staggered entrances. Retargeting smoothly starts from the current in-flight value.
animate_eased :: proc(
	id: ID,
	target: f32,
	duration_ms: f32 = 220,
	easing: Curve = Easing.Standard,
	ctx: ^Context = nil,
	delay_ms: f32 = 0,
) -> f32 {
	anim, created := animation_state(Animated_Eased, id, ctx)
	if anim == nil {return target}
	delay := max(delay_ms, 0)
	if created || get_platform_metrics(ctx).reduced_motion || duration_ms <= 0 || !is_finite_f32(target) {
		anim^ = {start_val = target, target_val = target, current_val = target, elapsed_ms = delay + duration_ms}
		return target
	}
	if anim.target_val != target {
		anim.start_val = anim.current_val
		anim.target_val = target
		anim.elapsed_ms = 0
	}
	total_ms := delay + duration_ms
	if anim.elapsed_ms < total_ms {
		anim.elapsed_ms = min(anim.elapsed_ms + get_frame_dt(ctx) * 1000, total_ms)
		if anim.elapsed_ms <= delay {
			anim.current_val = anim.start_val
			request_frame(ctx)
		} else {
			frac := (anim.elapsed_ms - delay) / max(duration_ms, 0.001)
			e := eval_curve(easing, frac)
			anim.current_val = anim.start_val + (anim.target_val - anim.start_val) * e
			if anim.elapsed_ms < total_ms {
				request_frame(ctx)
			} else {
				anim.current_val = anim.target_val
			}
		}
	}
	return anim.current_val
}

Keyframe :: struct {
	time:   f32,   // normalized 0..1 along the timeline
	value:  f32,
	easing: Curve, // Easing, Cubic_Bezier, Step_Curve, or Custom_Curve_Proc (nil defaults to Linear)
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
	delay_sec: f32 = 0,
	speed: f32 = 1,
	paused: bool = false,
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

	delay := max(delay_sec, 0)
	spd := speed > 0 ? speed : 1
	if active && !paused {
		st.elapsed += get_frame_dt(ctx) * spd
		switch mode {
		case .Once:
			if st.elapsed < delay + duration_sec {
				request_frame(ctx)
			} else {
				st.elapsed = delay + duration_sec
			}
		case .Loop, .Ping_Pong:
			request_frame(ctx)
		}
	}

	if st.elapsed <= delay {
		return keyframes[0].value
	}
	raw_t := (st.elapsed - delay) / max(duration_sec, 0.001)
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
			e := eval_curve(a.easing, seg_t)
			return a.value + (b.value - a.value) * e
		}
	}
	return last.value
}

// ============================================================================
// Perceptual Oklab Color Interpolation, Curve/Spring Vec2 & Color, Velocity & Decay, Timeline
// ============================================================================

@(private = "file")
srgb_to_lin :: proc(c: f32) -> f32 {
	x := clamp(c, 0, 1)
	return x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4)
}

@(private = "file")
lin_to_srgb :: proc(c: f32) -> f32 {
	x := clamp(c, 0, 1)
	return x <= 0.0031308 ? x * 12.92 : 1.055 * math.pow(x, 1.0 / 2.4) - 0.055
}

@(private = "file")
srgb_to_oklab :: proc(c: RGBA) -> [3]f32 {
	r := srgb_to_lin(c[0])
	g := srgb_to_lin(c[1])
	b := srgb_to_lin(c[2])
	l := math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
	m := math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
	s := math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
	return {
		0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
	}
}

@(private = "file")
oklab_to_srgb :: proc(lab: [3]f32, a: f32) -> RGBA {
	l_ := lab[0] + 0.3963377774 * lab[1] + 0.2158037573 * lab[2]
	m_ := lab[0] - 0.1055613458 * lab[1] - 0.0638541728 * lab[2]
	s_ := lab[0] - 0.0894841775 * lab[1] - 1.2914855480 * lab[2]
	l := l_ * l_ * l_
	m := m_ * m_ * m_
	s := s_ * s_ * s_
	r := +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
	g := -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
	b := -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
	return {lin_to_srgb(r), lin_to_srgb(g), lin_to_srgb(b), clamp(a, 0, 1)}
}

// Perceptually uniform Oklab color interpolation (avoids muddy gray midpoints between hues).
lerp_color_oklab :: proc(a, b: RGBA, t: f32) -> RGBA {
	ct := clamp(t, 0, 1)
	la := srgb_to_oklab(a)
	lb := srgb_to_oklab(b)
	lab := [3]f32{
		la[0] + (lb[0] - la[0]) * ct,
		la[1] + (lb[1] - la[1]) * ct,
		la[2] + (lb[2] - la[2]) * ct,
	}
	return oklab_to_srgb(lab, a[3] + (b[3] - a[3]) * ct)
}

@(private)
Animated_Eased_Vec2 :: struct {
	start_val, target_val, current_val: [2]f32,
	elapsed_ms:                         f32,
}

animate_eased_vec2 :: proc(
	id: ID,
	target: [2]f32,
	duration_ms: f32 = 220,
	easing: Curve = Easing.Standard,
	ctx: ^Context = nil,
	delay_ms: f32 = 0,
) -> [2]f32 {
	anim, created := animation_state(Animated_Eased_Vec2, id, ctx)
	if anim == nil {return target}
	delay := max(delay_ms, 0)
	if created || get_platform_metrics(ctx).reduced_motion || duration_ms <= 0 {
		anim^ = {start_val = target, target_val = target, current_val = target, elapsed_ms = delay + duration_ms}
		return target
	}
	if anim.target_val != target {
		anim.start_val = anim.current_val
		anim.target_val = target
		anim.elapsed_ms = 0
	}
	total_ms := delay + duration_ms
	if anim.elapsed_ms < total_ms {
		anim.elapsed_ms = min(anim.elapsed_ms + get_frame_dt(ctx) * 1000, total_ms)
		if anim.elapsed_ms <= delay {
			anim.current_val = anim.start_val
			request_frame(ctx)
		} else {
			e := eval_curve(easing, (anim.elapsed_ms - delay) / max(duration_ms, 0.001))
			anim.current_val = anim.start_val + (anim.target_val - anim.start_val) * e
			if anim.elapsed_ms < total_ms {
				request_frame(ctx)
			} else {
				anim.current_val = anim.target_val
			}
		}
	}
	return anim.current_val
}

@(private)
Animated_Eased_Color :: struct {
	start_val, target_val, current_val: RGBA,
	elapsed_ms:                         f32,
}

animate_eased_color :: proc(
	id: ID,
	target: RGBA,
	duration_ms: f32 = 220,
	easing: Curve = Easing.Standard,
	oklab := true,
	ctx: ^Context = nil,
	delay_ms: f32 = 0,
) -> RGBA {
	anim, created := animation_state(Animated_Eased_Color, id, ctx)
	if anim == nil {return target}
	delay := max(delay_ms, 0)
	if created || get_platform_metrics(ctx).reduced_motion || duration_ms <= 0 {
		anim^ = {start_val = target, target_val = target, current_val = target, elapsed_ms = delay + duration_ms}
		return target
	}
	if anim.target_val != target {
		anim.start_val = anim.current_val
		anim.target_val = target
		anim.elapsed_ms = 0
	}
	total_ms := delay + duration_ms
	if anim.elapsed_ms < total_ms {
		anim.elapsed_ms = min(anim.elapsed_ms + get_frame_dt(ctx) * 1000, total_ms)
		if anim.elapsed_ms <= delay {
			anim.current_val = anim.start_val
			request_frame(ctx)
		} else {
			e := eval_curve(easing, (anim.elapsed_ms - delay) / max(duration_ms, 0.001))
			if oklab {
				anim.current_val = lerp_color_oklab(anim.start_val, anim.target_val, e)
			} else {
				anim.current_val = anim.start_val + (anim.target_val - anim.start_val) * e
			}
			if anim.elapsed_ms < total_ms {
				request_frame(ctx)
			} else {
				anim.current_val = anim.target_val
			}
		}
	}
	return anim.current_val
}

@(private)
Spring_Vec2 :: struct {
	x, y: Spring_F32,
}

animate_spring_vec2 :: proc(id: ID, target: [2]f32, config := DEFAULT_SPRING, ctx: ^Context = nil) -> [2]f32 {
	sp, created := animation_state(Spring_Vec2, id, ctx)
	if sp == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion {
		sp.x = {value = target.x}
		sp.y = {value = target.y}
		return target
	}
	dt := get_frame_dt(ctx)
	sx := step_spring(&sp.x, target.x, dt, config)
	sy := step_spring(&sp.y, target.y, dt, config)
	if !sx || !sy {request_frame(ctx)}
	return {sp.x.value, sp.y.value}
}

@(private)
Spring_Color :: struct {
	c: [4]Spring_F32,
}

animate_spring_color :: proc(id: ID, target: RGBA, config := DEFAULT_SPRING, oklab := true, ctx: ^Context = nil) -> RGBA {
	sp, created := animation_state(Spring_Color, id, ctx)
	if sp == nil {return target}
	t_vec: [4]f32
	if oklab {
		lab := srgb_to_oklab(target)
		t_vec = {lab[0], lab[1], lab[2], target[3]}
	} else {
		t_vec = target
	}
	if created || get_platform_metrics(ctx).reduced_motion {
		for i in 0 ..< 4 {sp.c[i] = {value = t_vec[i]}}
		return target
	}
	dt := get_frame_dt(ctx)
	settled := true
	for i in 0 ..< 4 {
		if !step_spring(&sp.c[i], t_vec[i], dt, config) {settled = false}
	}
	if !settled {request_frame(ctx)}
	if oklab {
		return oklab_to_srgb({sp.c[0].value, sp.c[1].value, sp.c[2].value}, sp.c[3].value)
	}
	return {clamp(sp.c[0].value, 0, 1), clamp(sp.c[1].value, 0, 1), clamp(sp.c[2].value, 0, 1), clamp(sp.c[3].value, 0, 1)}
}

// Spring animation with one-shot velocity injection (e.g. pass resp.release_velocity on drag release).
animate_spring_f32_velocity :: proc(
	id: ID,
	target: f32,
	inject_velocity: f32,
	trigger: bool,
	config := DEFAULT_SPRING,
	ctx: ^Context = nil,
) -> f32 {
	sp, created := animation_state(Spring_F32, id, ctx)
	if sp == nil {return target}
	if created || get_platform_metrics(ctx).reduced_motion {
		sp^ = {value = target}
		return target
	}
	if trigger && is_finite_f32(inject_velocity) {
		sp.velocity = inject_velocity
	}
	if !step_spring(sp, target, get_frame_dt(ctx), config) {
		request_frame(ctx)
	}
	return sp.value
}

@(private)
Decay_State :: struct {
	value:    f32,
	velocity: f32,
	active:   bool,
}

// Exponential friction fling decay: v(t) = v0 * exp(-friction * t).
// Trigger on drag release with (current_pos, resp.release_velocity.x, trigger = resp.released).
animate_decay :: proc(
	id: ID,
	initial_pos: f32,
	initial_velocity: f32,
	trigger: bool,
	friction: f32 = 4.5,
	min_val: Maybe(f32) = nil,
	max_val: Maybe(f32) = nil,
	ctx: ^Context = nil,
) -> (value: f32, active: bool) {
	st, created := animation_state(Decay_State, id, ctx)
	if st == nil {return initial_pos, false}
	if created {
		st^ = {value = initial_pos, velocity = 0, active = false}
	}
	if trigger {
		st.value = initial_pos
		if get_platform_metrics(ctx).reduced_motion || !is_finite_f32(initial_velocity) || abs(initial_velocity) < 1.0 {
			st.velocity = 0
			st.active = false
		} else {
			st.velocity = initial_velocity
			st.active = true
		}
	}
	if st.active {
		dt := get_frame_dt(ctx)
		k := max(friction, 0.1)
		factor := math.exp(-k * dt)
		// Exact integral of v0 * exp(-k*t) over [0, dt].
		st.value += st.velocity * (1 - factor) / k
		st.velocity *= factor
		if lo, has_lo := min_val.?; has_lo && st.value <= lo {
			st.value = lo
			st.velocity = 0
			st.active = false
		}
		if hi, has_hi := max_val.?; has_hi && st.value >= hi {
			st.value = hi
			st.velocity = 0
			st.active = false
		}
		if abs(st.velocity) < 4.0 {
			st.velocity = 0
			st.active = false
		} else {
			request_frame(ctx)
		}
	}
	return st.value, st.active
}

// --- Master Timeline / Choreography Controller ---

Timeline_Config :: struct {
	duration_sec: f32,
	mode:         Keyframe_Mode,
	speed:        f32, // default 1.0
	delay_sec:    f32,
}

Timeline_State :: struct {
	progress: f32, // normalized 0..1
	elapsed:  f32,
	playing:  bool,
	reversed: bool,
	finished: bool,
}

timeline_step :: proc(
	id: ID,
	config: Timeline_Config,
	playing := true,
	reversed := false,
	scrub: Maybe(f32) = nil,
	restart := false,
	ctx: ^Context = nil,
) -> Timeline_State {
	st, created := animation_state(Timeline_State, id, ctx)
	if st == nil {return {}}
	dur := max(config.duration_sec, 0.001)
	delay := max(config.delay_sec, 0)
	spd := config.speed > 0 ? config.speed : 1

	if created || restart {
		st^ = {
			progress = reversed ? 1 : 0,
			elapsed  = reversed ? delay + dur : 0,
			playing  = playing,
			reversed = reversed,
			finished = false,
		}
	}
	st.playing = playing
	st.reversed = reversed

	if s, has_scrub := scrub.?; has_scrub {
		st.progress = clamp(s, 0, 1)
		st.elapsed = delay + st.progress * dur
		st.finished = false
		return st^
	}

	if get_platform_metrics(ctx).reduced_motion {
		st.progress = reversed ? 0 : 1
		st.finished = true
		return st^
	}

	if playing {
		dt := get_frame_dt(ctx) * spd
		if reversed {
			st.elapsed -= dt
		} else {
			st.elapsed += dt
		}
		switch config.mode {
		case .Once:
			if !reversed {
				if st.elapsed >= delay + dur {
					st.elapsed = delay + dur
					st.progress = 1
					st.finished = true
				} else {
					st.progress = st.elapsed <= delay ? 0 : clamp((st.elapsed - delay) / dur, 0, 1)
					st.finished = false
					request_frame(ctx)
				}
			} else {
				if st.elapsed <= delay {
					st.elapsed = delay
					st.progress = 0
					st.finished = true
				} else {
					st.progress = clamp((st.elapsed - delay) / dur, 0, 1)
					st.finished = false
					request_frame(ctx)
				}
			}
		case .Loop:
			raw := max(st.elapsed - delay, 0) / dur
			st.progress = raw - math.floor(raw)
			st.finished = false
			request_frame(ctx)
		case .Ping_Pong:
			raw := max(st.elapsed - delay, 0) / dur
			cyc := raw - math.floor(raw * 0.5) * 2
			st.progress = cyc <= 1 ? cyc : 2 - cyc
			st.finished = false
			request_frame(ctx)
		}
	}
	return st^
}

// Map a sub-range [start, end] of a master Timeline_State (0..1) through any Curve.
timeline_segment :: proc(tl: Timeline_State, start, end: f32, curve: Curve = Easing.Standard) -> f32 {
	if end <= start {return tl.progress >= start ? 1 : 0}
	local_t := clamp((tl.progress - start) / (end - start), 0, 1)
	return eval_curve(curve, local_t)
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
		// Periodically prune stale shared_elements (unused for > 600 frames) without ever dropping active keys.
		if len(state.shared_elements) >= 256 && !(key_hash in state.shared_elements) {
			stale := make([dynamic]u64, 0, 32, context.temp_allocator)
			for k, v in state.shared_elements {
				if state.frame_sequence > v.last_frame + 600 {
					append(&stale, k)
				}
			}
			for k in stale {delete_key(&state.shared_elements, k)}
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
