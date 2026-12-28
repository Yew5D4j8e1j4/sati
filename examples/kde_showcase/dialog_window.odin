package main

import "core:fmt"
import sati "../../src"
import kde "../../src/widgets/kde"

Dialog_Kind :: enum {None, Title, Question, Color, Font}

Dialog_Window :: struct {
	ctx: sati.Context,
	kind: Dialog_Kind,
	font: kde.KDE_Style,
	icons: [Icon]sati.Image_Handle,
}

dialog_window: Dialog_Window

style_for :: proc(ctx: ^sati.Context) -> kde.KDE_Style {
	return ctx == &dialog_window.ctx ? dialog_window.font : g.style
}

icon_for :: proc(icon: Icon, ctx: ^sati.Context) -> sati.Image_Handle {
	return ctx == &dialog_window.ctx ? dialog_window.icons[icon] : g.icons[icon]
}

requested_dialog :: proc() -> Dialog_Kind {
	if g.input_dialog {return .Title}
	if g.question {return .Question}
	if g.color_dialog.open {return .Color}
	if g.font_dialog.open {return .Font}
	return .None
}

dismiss_dialog :: proc(kind: Dialog_Kind) {
	switch kind {
	case .None:
	case .Title: g.input_dialog = false
	case .Question:
		if g.question {set_dialog_result("Draft discarded")}
		g.question = false
	case .Color:
		g.color_dialog.open = false
		color_screen_cancel(&g.color_dialog)
	case .Font:
		g.font_dialog.open = false
		g.font_dialog.preview = sati.DEFAULT_FONT
		g.font_dialog.preview_path, g.font_dialog.preview_index = "", 0
	}
}

sync_dialog_window :: proc(owner: ^sati.Context, assets, font_path, bold_path: string) {
	w := &dialog_window
	if w.kind != .None {
		if sati.get_window_id(&w.ctx) != 0 {
			if requested_dialog() != .None {return}
			sati.close_window(&w.ctx)
		}
		dismiss_dialog(w.kind)
		if g.trace_input {fmt.printf("dialog closed=%v\n", w.kind)}
		w^ = {}
		sati.request_frame(owner)
		return
	}

	kind := requested_dialog()
	if kind == .None {return}
	kde.kde_shortcut_blur(&g.shortcut)
	titles := #partial [Dialog_Kind]cstring{.Title = "Enter title", .Question = "Keep draft?",
	                             .Color = "Choose color", .Font = "Choose font"}
	sizes := #partial [Dialog_Kind][2]i32{.Title = {200, 116}, .Question = {254, 124},
	                            .Color = {546, 450}, .Font = {500, 360}}
	size := sizes[kind]
	opts := sati.DEFAULT_WINDOW
	opts.window_flags -= {.TRANSPARENT}
	opts.gpu = showcase_gpu
	opts.fps = .LowLatency
	opts.allowed_frames_in_flight = 3
	opts.modal_parent = owner
	if err := sati.init(titles[kind], size.x, size.y, opts, build_ui = draw_dialog_window, ctx = &w.ctx); err != .None {
		fmt.eprintln("Could not open dialog:", titles[kind], err)
		dismiss_dialog(kind)
		return
	}
	w.kind = kind
	switch kind {
	case .Title:
		_ = sati.set_window_min_size(194, i32(size.y), &w.ctx)
	case .Question:
		_ = sati.set_window_min_size(200, 100, &w.ctx)
	case .Color:
		_ = sati.set_window_min_size(420, 360, &w.ctx)
	case .Font:
		_ = sati.set_window_min_size(353, 351, &w.ctx)
	case .None:
	}
	style_ok: bool
	w.font, style_ok = load_showcase_style(font_path, bold_path, &w.ctx)
	needed: bit_set[Icon] = {.Ok, .Cancel}
	if kind == .Color {needed += {.Color_Plane}}
	if kind == .Question {needed += {.Question_Large}}
	for icon in needed {
		w.icons[icon] = load_showcase_icon(assets, icon, &w.ctx)
		style_ok = style_ok && w.icons[icon] != sati.INVALID_IMAGE_HANDLE
	}
	if !style_ok {
		fmt.eprintln("Could not load dialog resources:", titles[kind])
		dismiss_dialog(kind)
		sati.close_window(&w.ctx)
		w^ = {}
		return
	}
	if g.trace_input {fmt.printf("dialog opened=%v\n", kind)}
}

draw_dialog_window :: proc(ctx: ^sati.Context) {
	style := style_for(ctx)
	kind := dialog_window.kind
	if !sati.open_box({width = sati.grow(), height = sati.grow(), layout_direction = .TopToBottom,
	                   padding = sati.insets(10), child_gap = kind == .Font ? 10 : 6, color = style.palette.window},
	                   "dialog-client", ctx) {return}
	defer sati.close_box(ctx)
	root := sati.get_element_id({}, ctx)
	scope := sati.begin_focus_scope(root, ctx)
	defer sati.end_focus_scope(scope, ctx)

	switch kind {
	case .None:
	case .Title: draw_title_dialog(ctx)
	case .Question: draw_question_dialog(ctx)
	case .Color: draw_color_dialog(ctx)
	case .Font: draw_font_dialog(ctx)
	}
	if sati.key_pressed(.Escape, root, ctx = ctx) {dismiss_dialog(kind)}
}

dialog_button :: proc(label: string, id: sati.ID, icon: Icon, ctx: ^sati.Context, primary := false) -> bool {
	active := sati.is_window_focused(ctx)
	no_focus := sati.get_focus(ctx).id == 0
	return kde.kde_button(label, style_for(ctx), {
		width = sati.fixed(84), icon = icon_for(icon, ctx), default_button = primary && active,
	}, id, ctx) || (primary && no_focus && sati.shortcut_pressed(.Enter, {}, ctx))
}
