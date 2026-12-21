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

// Linearly animate a boolean (0 -> 1 or 1 -> 0) over an exact duration in milliseconds.
// Respects reduced_motion and schedules frames automatically while transitioning.
animate_bool :: proc(id: ID, active: bool, duration_ms: f32 = 100, ctx: ^Context = nil) -> f32 {
	target := f32(active ? 1 : 0)
	anim, created := element_state(Animated_Duration, id, ctx = ctx)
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
	spring, created := element_state(Spring_F32, id, ctx = ctx)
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
	anim, created := element_state(Animated_F32, id, ctx = ctx)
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
