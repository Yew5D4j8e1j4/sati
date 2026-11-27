package sati

// Limits are per context. A zero field uses its default. Extra border and
// shadow layers are ignored; exceeding a gradient limit rejects the paint frame.
Limits :: struct {
	borders:         int, // layers per box, 1..BORDER_COUNT_MAX
	shadows:         int, // layers per box, 1..SHADOW_COUNT_MAX
	gradient_stops:  int, // stops per gradient, 2..GRADIENT_STOP_MAX
	gradient_paints: int, // distinct gradient paints per frame, 1..GRADIENT_PAINT_COUNT_MAX
}

LIMITS_DEFAULT :: Limits{borders = 8, shadows = 8, gradient_stops = 4, gradient_paints = 512}
GRADIENT_PAINT_COUNT_MAX :: 4096

// Set the limits before init. Pass {} to restore the defaults.
set_limits :: proc(limits: Limits, ui: ^Context = nil) -> Error {
	target := ui != nil ? ui : &default_ui
	if target.internal != nil {return .Invalid_Options}
	resolved, ok := resolve_limits(limits)
	if !ok {return .Invalid_Options}
	target.configured_limits = resolved
	return .None
}

@(private)
resolve_limits :: proc(limits: Limits) -> (Limits, bool) {
	result := limits
	if result.borders == 0 {result.borders = LIMITS_DEFAULT.borders}
	if result.shadows == 0 {result.shadows = LIMITS_DEFAULT.shadows}
	if result.gradient_stops == 0 {result.gradient_stops = LIMITS_DEFAULT.gradient_stops}
	if result.gradient_paints == 0 {result.gradient_paints = LIMITS_DEFAULT.gradient_paints}
	return result,
		1 <= result.borders && result.borders <= BORDER_COUNT_MAX &&
		1 <= result.shadows && result.shadows <= SHADOW_COUNT_MAX &&
		2 <= result.gradient_stops && result.gradient_stops <= GRADIENT_STOP_MAX &&
		1 <= result.gradient_paints && result.gradient_paints <= GRADIENT_PAINT_COUNT_MAX
}
