package sati

import "core:math"

FRAME_DT_MAX :: f32(0.05)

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

Animated_F32 :: struct {
	current, target: f32,
}

animate_f32 :: proc(id: ID, target: f32, speed: f32 = 14, ctx: ^Context = nil) -> f32 {
	anim, created := element_state(Animated_F32, id, ctx = ctx)
	if anim == nil {return target}
	if created {
		anim.current = target
		anim.target = target
		return target
	}
	anim.target = target
	if abs(anim.current - target) <= 0.0005 {
		anim.current = target
		return target
	}
	dt := get_frame_dt(ctx)
	if dt > 0 {
		alpha := 1 - math.exp(-max(speed, 0.001) * dt)
		anim.current += (target - anim.current) * alpha
	}
	if abs(anim.current - target) <= 0.0005 {
		anim.current = target
	} else {
		request_frame(ctx)
	}
	return anim.current
}
