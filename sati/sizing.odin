package sati

import CLAY "../clay"


Sizing_Kind :: enum u8 {
	Fit,
	Grow,
	Percent,
	Fixed,
}

// min/max are only used by .Fit and .Grow; max == 0 means no upper bound.
Sizing_Axis :: struct {
	kind:  Sizing_Kind,
	value: f32,
	min:   f32,
	max:   f32,
}

Sizing :: struct {
	width:  Sizing_Axis,
	height: Sizing_Axis,
}


SizingFit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	assert(min >= 0, "Sati: fit minimum cannot be negative")
	assert(max >= 0, "Sati: fit maximum cannot be negative")
	assert(max == 0 || min <= max, "Sati: fit minimum cannot exceed its maximum")
	return {kind = .Fit, min = min, max = max}
}

SizingGrow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	assert(min >= 0, "Sati: grow minimum cannot be negative")
	assert(max >= 0, "Sati: grow maximum cannot be negative")
	assert(max == 0 || min <= max, "Sati: grow minimum cannot exceed its maximum")
	return {kind = .Grow, min = min, max = max}
}

SizingFixed :: proc(size: f32) -> Sizing_Axis {
	assert(size >= 0, "Sati: fixed size cannot be negative")
	return {kind = .Fixed, value = size}
}

SizingPercent :: proc(fraction: f32) -> Sizing_Axis {
	assert(fraction >= 0 && fraction <= 1, "Sati: percent must be a 0..1 fraction")
	return {kind = .Percent, value = fraction}
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return SizingFit(min, max)
}

grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis {
	return SizingGrow(min, max)
}

fixed :: proc(size: f32) -> Sizing_Axis {
	return SizingFixed(size)
}

percent :: proc(fraction: f32) -> Sizing_Axis {
	return SizingPercent(fraction)
}

sizing :: proc(width: Sizing_Axis, height: Sizing_Axis) -> Sizing {
	return {width = width, height = height}
}

@(private)
clay_sizing_axis :: proc(axis: Sizing_Axis) -> CLAY.SizingAxis {
	switch axis.kind {
	case .Fit:
		return CLAY.SizingFit({axis.min, axis.max})
	case .Grow:
		return CLAY.SizingGrow({axis.min, axis.max})
	case .Fixed:
		return CLAY.SizingFixed(axis.value)
	case .Percent:
		return CLAY.SizingPercent(axis.value)
	}
	assert(false, "Sati: unknown sizing kind")
	return {}
}

@(private)
clay_sizing :: proc(value: Sizing) -> CLAY.Sizing {
	return {
		width  = clay_sizing_axis(value.width),
		height = clay_sizing_axis(value.height),
	}
}

