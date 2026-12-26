package qsplitter

import "core:testing"
import sati "sati:."
import "sati:platform"

Splitter_Fixture :: struct {
	ui: sati.Context,
	mode: sati.Splitter_Resize_Mode,
	value: f32,
	changes: int,
}

open_splitter_test :: proc(app: ^Splitter_Fixture, t: ^testing.T) -> bool {
	if !testing.expect_value(t, sati.init_headless(408, 100, ctx = &app.ui), sati.Error.None) {
		return false
	}
	app.value = 200
	if splitter_frame(app, t) {return true}
	sati.deinit(&app.ui)
	return false
}

splitter_frame :: proc(app: ^Splitter_Fixture, t: ^testing.T) -> bool {
	if !testing.expect(t, sati.begin_frame(&app.ui), "begin splitter frame") {return false}
	if sati.box({width = sati.grow(), height = sati.grow(), layout_direction = .LeftToRight}, "row", &app.ui) {
		{sati.box({width = sati.fixed(app.value), height = sati.grow()}, "left", &app.ui)}
		config := sati.DEFAULT_SPLITTER
		config.thickness = 8
		config.resize_mode = app.mode
		config.resize_target = "left"
		app.changes += int(sati.splitter(&app.value, .Horizontal, 0, 400, config, "divider", &app.ui))
		{sati.box({width = sati.grow(), height = sati.grow()}, "right", &app.ui)}
	}
	return testing.expect(t, sati.end_frame(&app.ui), "publish splitter frame")
}

splitter_event :: proc(app: ^Splitter_Fixture, payload: platform.Event_Payload, t: ^testing.T) -> bool {
	sati.push_event({payload = payload}, &app.ui)
	return splitter_frame(app, t)
}

expect_splitter :: proc(app: ^Splitter_Fixture, position: f32, changes: int, t: ^testing.T) {
	testing.expect_value(t, app.value, position)
	testing.expect_value(t, app.changes, changes)
	expected := [3][4]f32{
		{0, 0, position, 100},
		{position, 0, 8, 100},
		{position + 8, 0, 400 - position, 100},
	}
	names := [3]string{"left", "divider", "right"}
	for name, i in names {
		bounds, ok := sati.previous_bounds(sati.child_id("row", name, ctx = &app.ui), &app.ui)
		if testing.expect(t, ok, name) {
			testing.expect_value(t, [4]f32{bounds.x, bounds.y, bounds.width, bounds.height}, expected[i])
		}
	}
}

divider_center :: proc(app: ^Splitter_Fixture, t: ^testing.T) -> (x, y: f32, ok: bool) {
	bounds, found := sati.previous_bounds(sati.child_id("row", "divider", ctx = &app.ui), &app.ui)
	ok = testing.expect(t, found && bounds.width > 0 && bounds.height > 0, "divider has nonempty hit geometry")
	return bounds.x + bounds.width / 2, bounds.y + bounds.height / 2, ok
}
