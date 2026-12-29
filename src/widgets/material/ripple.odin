package material

import "core:math"
import sati "../.."

// Material Design 3 State Layer + Ink Ripple helper.
// Uses sati.element_state to persist ripple origin/progress per element with zero allocations
// and draws inside a floating child that inherits the open element's rounded clip.

@(private)
RIPPLE_EXPAND_SEC :: f32(0.28)
@(private)
RIPPLE_FADE_SEC :: f32(0.18)

@(private)
Ripple_State :: struct {
	active:       bool,
	releasing:    bool,
	origin_local: [2]f32,
	radius_t:     f32, // 0 -> 1 expansion
	alpha_t:      f32, // 1 -> 0 fade-out after release
}

// Compute the M3 state-layer overlay color for hover / focus / press / drag.
state_layer_color :: proc(content_color: sati.RGBA, resp: sati.Response, disabled: bool = false) -> sati.Color {
	if disabled {return nil}
	alpha: f32 = 0
	if resp.dragging {
		alpha = STATE_DRAG_ALPHA
	} else if resp.held || resp.pressed || resp.captured {
		alpha = STATE_PRESS_ALPHA
	} else if resp.focused {
		alpha = STATE_FOCUS_ALPHA
	} else if resp.hovered {
		alpha = STATE_HOVER_ALPHA
	}
	if alpha <= 0 {return nil}
	return with_alpha(content_color, alpha)
}

// Update and draw an M3 state-layer tint + ink ripple on the currently open clipped box.
// Call inside an open box that has `clip = {horizontal = true, vertical = true}`.
draw_state_layer :: proc(
	el: sati.Element_ID,
	resp: sati.Response,
	content_color: sati.RGBA,
	disabled: bool = false,
	ctx: ^sati.Context = nil,
) {
	if disabled || el.id == 0 {return}
	rs, _ := sati.element_state(Ripple_State, el, ctx)
	bounds, has_bounds := sati.previous_bounds(el, ctx)
	reduced := sati.get_platform_metrics(ctx).reduced_motion

	if rs != nil {
		if resp.pressed {
			rs.active = true
			rs.releasing = false
			rs.radius_t = reduced ? 1 : 0.12
			rs.alpha_t = 1
			if has_bounds {
				rs.origin_local = {
					clamp(resp.press_origin.x - bounds.x, 0, bounds.width),
					clamp(resp.press_origin.y - bounds.y, 0, bounds.height),
				}
			} else {
				rs.origin_local = {0, 0}
			}
			sati.request_frame(ctx)
		}

		if rs.active && !resp.held && !resp.pressed {
			rs.releasing = true
		}

		if rs.active {
			dt := sati.get_frame_dt(ctx)
			if reduced {
				rs.radius_t = 1
				if rs.releasing {
					rs.alpha_t = 0
					rs.active = false
				}
			} else {
				if rs.radius_t < 1 {
					rs.radius_t = min(rs.radius_t + dt / RIPPLE_EXPAND_SEC, 1)
				}
				if rs.releasing && rs.radius_t >= 0.45 {
					rs.alpha_t = max(rs.alpha_t - dt / RIPPLE_FADE_SEC, 0)
					if rs.alpha_t <= 0 {
						rs.active = false
						rs.releasing = false
					}
				}
			}
			if rs.active {
				sati.request_frame(ctx)
			}
		}
	}

	tint := state_layer_color(content_color, resp, disabled)
	has_ripple := rs != nil && rs.active && rs.alpha_t > 0.001
	if tint == nil && !has_ripple {return}
	if !has_bounds || bounds.width <= 0 || bounds.height <= 0 {return}

	if sati.rich_box({
		width    = sati.fixed(bounds.width),
		height   = sati.fixed(bounds.height),
		color    = tint,
		floating = {anchor = .Parent, inherit_clip = true},
	}, "__m3_state", ctx) {
		if has_ripple {
			dx := max(rs.origin_local.x, bounds.width - rs.origin_local.x)
			dy := max(rs.origin_local.y, bounds.height - rs.origin_local.y)
			max_r := math.hypot(dx, dy) + 2
			inv := 1 - rs.radius_t
			eased := 1 - inv * inv * inv
			r := max_r * eased
			alpha := STATE_PRESS_ALPHA * rs.alpha_t
			if r > 0 && alpha > 0.001 {
				sati.draw_circle(rs.origin_local, r, with_alpha(content_color, alpha), layer = .Foreground, ctx = ctx)
			}
		}
	}
}
