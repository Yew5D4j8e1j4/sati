#+feature using-stmt
package sati

// The decoration layer: measuring text, and the box wrapper that carries
// gradients, border rings, shadows and image crops. Nothing here knows about
// SDL beyond SDL_ttf, and nothing here lays out a screen.

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import SDL_TTF "vendor:sdl3/ttf"

// Rasterised text needs a whole number of device pixels per em, because a font
// has no useful meaning at a fractional pixel size. Measuring and drawing both
// go through this proc, so a string's measured width and its drawn width use the
// same rounded size instead of drifting apart by a fraction per glyph.
@(private)
font_pixel_size :: proc(using ui: ^State, font_size: u16) -> u16 {
	assert(font_size > 0, "font_pixel_size: font size must be positive")
	assert(pixel_density > 0, "font_pixel_size: pixel density must be positive")
	return max(u16(math.round(f32(font_size) * pixel_density)), 1)
}

// The font's live pixel size. SDL_ttf flushes its own glyph cache on every
// SetFontSize, so a size is applied only when it changes. Both measuring and
// drawing go through font_ensure_pixel_size, which remembers the real size per
// face; the GPU atlas is keyed by size and never flushed, so a glyph rasterised
// at the wrong size would stay wrong.

@(private)
measure_text :: proc "c" (
	text      : CLAY.StringSlice,
	config    : ^CLAY.TextElementConfig,
	user_data : rawptr,
) -> CLAY.Dimensions {
	context = runtime.default_context()
	ui := cast(^State)user_data
	using ui
	// Measurement resolves the id through the same registry the renderer uses.
	// An unknown id measures as zero instead of falling back, so layout and
	// drawing agree on what is missing.
	entry, _ := font_resolve(ui, config.fontId)
	if entry == nil {
		gpu_report_unknown_font(ui, config.fontId)
		return {}
	}
	font := entry.font
	assert(config.fontSize > 0, "Clay: font size must be greater than zero")
	assert(pixel_density > 0, "Clay: pixel density must be positive")

	// Measure at the size the glyphs are actually rasterised at, then convert
	// the result back to layout units. Measuring at the layout size instead
	// would let hinting round every advance differently from the raster and
	// drift a long line away from the width Clay reserved for it.
	pixel_size := font_pixel_size(ui, config.fontSize)
	if !font_ensure_pixel_size(entry, pixel_size) {
		log_error(
			"SDL_ttf: failed to set the font size while measuring text",
			sdl_error(),
			"Clay receives a zero measurement, so this text is placed at zero height",
		)
		return {}
	}
	height := f32(SDL_TTF.GetFontHeight(font)) / pixel_density
	if text.length == 0 {
		return {0, height}
	}
	width, measured_height : c.int
	if !SDL_TTF.GetStringSize(font, text.chars, c.size_t(text.length), &width, &measured_height) {
		log_error(
			"SDL_ttf: failed to measure a text run",
			sdl_error(),
			"Clay receives zero width and height, so this text overlaps its neighbours",
		)
		return {}
	}
	character_count := 0
	for _ in string(text.chars[:int(text.length)]) {
		character_count += 1
	}
	spacing := f32(max(character_count - 1, 0)) * f32(config.letterSpacing)
	return {f32(width) / pixel_density + spacing, height}
}

// Box decoration -------------------------------------------------------------
//
// Clay has no gradient, shadow or border list, so all three travel the way every
// renderer extension does: through the element's custom command. The wrapper
// below keeps the ordinary Clay syntax and adds fields, so each one is declared
// next to the background and radius it belongs to rather than instead of them:
//
//   {
//       sati.box({
//       layout = { ... },
//       backgroundColor = surface,
//       gradient = linear_gradient(surface, deep, 90),
//       borders  = borders({width = border_width_all(1), color = accent}),
//       shadows  = shadows({color = {0, 0, 0, 120}, blur = 18}),
//       }, CLAY.ID("card"))
//       // Children go here; the box closes at the end of this block.
//   }
//
// A decorated box stops using Clay's rectangle and border and paints the whole
// box itself, in the order CSS specifies: outset shadows, then the fill or the
// gradient, then inset shadows, then border rings, then the children. Clay skips
// a rectangle with no alpha and a border with no width, so nothing is drawn
// twice. A box with no decoration keeps that native path and costs nothing. The
// fill stays useful on a decorated box: it is what a box shows under its inset
// shadows when no gradient replaces it. A box that carries an `image` must not
// set a fill or a gradient, because Clay paints the image before the custom
// command and either one would cover it; rings and inset shadows are fine, since
// they belong on the image's edge and inside it.
//
// All values are in layout units. The backend scales them, because a blur is a
// distance in pixels and must grow with the display density like every other
// distance.

// The lists are fixed-size so a frame allocates nothing and a typo cannot walk
// off the end. Four is enough for layered glows and rings; extra entries are
// dropped by the same clamp the constructors apply.
MAX_SHADOWS :: 4
MAX_BORDERS :: 4

// Index zero means no clip. 127 containers fit in a 6 KiB GPU uniform block;
// nesting is bounded separately so shader work cannot grow with the whole screen.
UI_CLIP_CAPACITY :: 128
UI_BOX_DEPTH_MAX :: 256
UI_CLIP_DEPTH_MAX :: 16

UI_Clip :: struct {
	id:     CLAY.ElementId,
	parent: u32,
	depth:  u32,
	config: CLAY.ClipElementConfig,
	radius: CLAY.CornerRadius,
	bar:    Scrollbar_Style,
}


@(private)
ui_begin_frame :: proc(using ui: ^State) {
	assert(ui_box_depth == 0, "ui: a box was not closed")
	assert(ui_clip_current == 0)
	ui_clip_count = 1
}

// Point testing shares the renderer's circle-at-each-corner geometry, preventing
// an invisible child in a rounded corner from taking focus or a click.
@(private)
ui_clip_contains :: proc(using ui: ^State, index: u32, pos: CLAY.Vector2) -> bool {
	assert(index < ui_clip_count)
	current := index
	for step: u32 = 0; current != 0 && step < UI_CLIP_DEPTH_MAX; step += 1 {
		clip := &ui_clips[current]
		data := CLAY.GetElementData(clip.id)
		if !data.found {
			return false
		}
		if !ui_clip_point_inside(data.boundingBox, clip.config, clip.radius, pos) {
			return false
		}
		current = clip.parent
	}
	assert(current == 0, "ui: corrupt clip ancestry")
	return true
}

@(private)
ui_clip_point_inside :: proc(
	box: CLAY.BoundingBox,
	config: CLAY.ClipElementConfig,
	radius: CLAY.CornerRadius,
	pos: CLAY.Vector2,
) -> bool {
	x := pos.x - box.x
	y := pos.y - box.y
	if config.horizontal && (x < 0 || x >= box.width) {
		return false
	}
	if config.vertical && (y < 0 || y >= box.height) {
		return false
	}
	if !config.horizontal || !config.vertical {
		return true
	}
	right := x >= box.width / 2
	bottom := y >= box.height / 2
	r := bottom ? radius.bottomLeft : radius.topLeft
	if right {
		r = bottom ? radius.bottomRight : radius.topRight
	}
	r = clamp(r, 0, min(box.width, box.height) / 2)
	dx := max(r - (right ? box.width - x : x), 0)
	dy := max(r - (bottom ? box.height - y : y), 0)
	return dx * dx + dy * dy <= r * r
}

Shadow :: struct {
	color:  CLAY.Color,
	offset: [2]f32, // displacement, +y down
	blur:   f32, // CSS-style blur radius: sigma is half of it
	spread: f32, // grows the shadow box before the blur is applied
	// An inset shadow paints inside the box instead of behind it, and its
	// spread pulls the hole at the centre in rather than growing the box.
	inset:  bool,
}

Shadow_List :: struct {
	items: [MAX_SHADOWS]Shadow,
	count: int,
}

shadows :: proc(items: ..Shadow) -> Shadow_List {
	out: Shadow_List
	out.count = min(len(items), MAX_SHADOWS)
	for i in 0 ..< out.count {
		out.items[i] = items[i]
	}
	return out
}

// Gradients -------------------------------------------------------------------
//
// One direction and two stops, which covers almost every UI gradient. The two
// stops live on the element, so a gradient replaces the background colour rather
// than layering over it: setting both paints only the gradient.

Gradient_Kind :: enum {
	None,
	Linear,
}

Gradient :: struct {
	kind:          Gradient_Kind,
	start:         CLAY.Color,
	end:           CLAY.Color,
	angle_degrees: f32, // 0 = left to right, 90 = top to bottom (+y is down)
}

linear_gradient :: proc(start, end: CLAY.Color, angle_degrees: f32) -> Gradient {
	return {
		kind          = .Linear,
		start         = start,
		end           = end,
		angle_degrees = angle_degrees,
	}
}

// Borders ---------------------------------------------------------------------
//
// A border is a list of rings, not one band: each entry is drawn inset from the
// box edge by its own distance, so a 1px outline outside and a 4px accent band
// inside are two entries. Rings paint in list order, so a list written from the
// outside in ends with the innermost ring on top.

Border_Width :: struct {
	left, top, right, bottom: f32,
}

border_width_all :: proc(width: f32) -> Border_Width {
	return {left = width, top = width, right = width, bottom = width}
}

Border :: struct {
	// Distance from the box edge to the ring's outer edge: positive pulls the
	// ring inside the box, negative pushes it outside.
	inset: f32,
	width: Border_Width,
	color: CLAY.Color,
}

Border_List :: struct {
	items: [MAX_BORDERS]Border,
	count: int,
}

borders :: proc(items: ..Border) -> Border_List {
	out: Border_List
	out.count = min(len(items), MAX_BORDERS)
	for i in 0 ..< out.count {
		out.items[i] = items[i]
	}
	return out
}

// Images ---------------------------------------------------------------------
//
// A photograph is uploaded once, at its own pixel size, and drawn at whatever
// size the layout gives its box. Those two are rarely the same shape, and
// stretching a 3:4 portrait into a 1:1 circle flattens it and leaves the face
// only a fraction of the pixels. Fit says what to do with the mismatch, focus
// picks which part of the photograph the crop keeps, and zoom tightens the crop
// onto it, which is how a 32px avatar shows a face instead of a whole figure.

Image_Fit :: enum u8 {
	Stretch, // the whole texture, distorted to the box: Clay's own behaviour
	Cover,   // the box filled at the source's aspect ratio, the overflow cropped
}

IMAGE_REF_MAGIC :: 0x494d_4752 // "IMGR"

// What Clay carries in imageData. The texture handle stays opaque, and this adds
// the two things a handle cannot say: which part of the texture to draw. It
// lives on the temp allocator for one frame, like the box style, because the
// crop is derived from the layout of that frame.
Image_Ref :: struct {
	magic: u32,
	image: rawptr,
	fit:   Image_Fit,
	focus: CLAY.Vector2, // 0..1 across the source, along each axis that is cropped
	zoom:  f32,          // 1 keeps the whole cover crop, 2 halves it on each axis
}

// One Clay element that may carry gradients, borders or shadows. `using element`
// keeps every ordinary field under its usual name, so a box is a UI_WithId call
// with a few extra lines. With nothing set the wrapper configures the element
// exactly as UI_WithId would, and no custom command is emitted at all.
Box_Config :: struct {
	using element: CLAY.ElementDeclaration,
	gradient:      Gradient,
	borders:       Border_List,
	shadows:       Shadow_List,
	scrollbar:     Scrollbar_Style,
	// Read only when the box carries an image; the three fields together are the
	// `object-fit`, `object-position` and `transform: scale` of the box.
	image_fit:   Image_Fit,
	image_focus: CLAY.Vector2,
	image_zoom:  f32,
}

// What the renderer finds behind the custom command. The fill has to travel with
// the style because Clay's copy is cleared: the custom command runs before Clay's
// rectangle, so the box paints its own fill to keep it under the inset shadows
// and rings. The magic word rejects custom commands that belong to some other
// feature.
BOX_STYLE_MAGIC :: 0x424f_5853 // "BOXS"

Box_Style :: struct {
	magic:    u32,
	fill:     CLAY.Color,
	gradient: Gradient,
	shadows:  Shadow_List,
	borders:  Border_List,
}

// Declare as a statement inside a block. Odin passes the returned context to
// box_end at that block's exit, including early returns.
@(deferred_out = box_end)
box_auto_id :: proc(config: Box_Config, ui: ^Context = nil) -> ^Context {
	return box_begin(ui, config, {})
}

@(deferred_out = box_end)
box_with_id :: proc(config: Box_Config, id: CLAY.ElementId,
	ui: ^Context = nil) -> ^Context {
	return box_begin(ui, config, id)
}

box :: proc {
	box_auto_id,
	box_with_id,
}

@(private)
box_begin :: proc(ui: ^Context, config: Box_Config, id: CLAY.ElementId) -> ^Context {
	state := get_state(ui)
	assert(state.in_frame)
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	if id.id == 0 {
		CLAY.OpenElement()
	} else {
		CLAY.OpenElementWithId(id)
	}
	element := config.element

	assert(state.ui_box_depth < UI_BOX_DEPTH_MAX, "ui: box nesting limit exceeded")
	state.ui_box_clips[state.ui_box_depth] = state.ui_clip_current
	state.ui_box_depth += 1
	if element.clip.horizontal || element.clip.vertical {
		assert(state.ui_clip_count < UI_CLIP_CAPACITY, "ui: clip container limit exceeded")
		parent := state.ui_clip_current
		depth := state.ui_clips[parent].depth + 1
		assert(depth <= UI_CLIP_DEPTH_MAX, "ui: clip nesting limit exceeded")
		state.ui_clip_current = state.ui_clip_count
		state.ui_clip_count += 1
		state.ui_clips[state.ui_clip_current] = {
			id = {id = CLAY.GetOpenElementId()}, parent = parent, depth = depth,
			config = element.clip,
			bar = config.scrollbar,
		}
		// Rounding is a two-axis mask. A one-axis clip deliberately permits overflow
		// along its other axis, so it keeps Clay's rectangular semantics.
		if element.clip.horizontal && element.clip.vertical {
			state.ui_clips[state.ui_clip_current].radius = element.cornerRadius
		}
	} else {
		assert(config.scrollbar.width == 0, "ui: a scrollbar requires a clip container")
	}
	if element.image.imageData != nil {
		ref := new(Image_Ref, mem.arena_allocator(&state.scratch))
		assert(ref != nil, "Sati frame scratch exhausted")
		ref^ = {
			magic = IMAGE_REF_MAGIC,
			image = element.image.imageData,
			fit = config.image_fit,
			focus = config.image_focus,
			zoom = max(config.image_zoom, 1),
		}
		element.image.imageData = ref
	}

	if config.gradient.kind != .None || config.borders.count > 0 || config.shadows.count > 0 {
		// The renderer reads this style before the next frame resets scratch.
		style := new(Box_Style, mem.arena_allocator(&state.scratch))
		assert(style != nil, "Sati frame scratch exhausted")
		style^ = {
			magic = BOX_STYLE_MAGIC,
			fill = element.backgroundColor,
			gradient = config.gradient,
			shadows = config.shadows,
			borders = config.borders,
		}
		element.custom = {customData = style}
		// The custom command paints the fill and border itself; suppress duplicates.
		element.backgroundColor = {0, 0, 0, 0}
		element.border = {width = {left = 0, top = 0, right = 0, bottom = 0}}
	}
	_ = CLAY.ConfigureOpenElement(element)
	return state.owner
}

@(private)
box_end :: proc(ui: ^Context) {
	state := get_state(ui)
	assert(state.in_frame)
	assert(state.ui_box_depth > 0, "ui: closing a box that was never opened")
	previous := CLAY.GetCurrentContext()
	CLAY.SetCurrentContext(state.clay)
	defer CLAY.SetCurrentContext(previous)
	state.ui_box_depth -= 1
	state.ui_clip_current = state.ui_box_clips[state.ui_box_depth]
	CLAY.CloseElement()
}
