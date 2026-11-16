package main

import CLAY "../clay"
import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import SDL "vendor:sdl3"
import SDL_TTF "vendor:sdl3/ttf"

WINDOW_WIDTH  :: 900
WINDOW_HEIGHT :: 600

window : ^SDL.Window

t0, t1 : u64

FONT_ID    :: 0
FONT_PATH  :: "assets/NotoSans-Regular.ttf"
FONT_SIZE  :: 20
FONT_COLOR :: CLAY.Color{255, 255, 255, 255}

PHOTO_PATH :: "assets/Graves.png"

// Long enough to wrap several times inside the demo's card, and split across
// two literals so that no source line breaks the 100-column rule.
PARAGRAPH_TEXT :: "Clay measures this paragraph once, then breaks it at word boundaries " +
                  "to fit the card, so the renderer only draws whole lines."

// Device pixels per layout unit. Layout, element sizes and font sizes are all
// written in layout units, so the interface keeps its physical size when the
// display density changes. Only the renderer converts on output; Clay always
// sees the window's logical size.
pixel_density : f32 = 1

MouseState :: struct {
	pos      : CLAY.Vector2,
	wheel    : CLAY.Vector2,
	down     : bool,
	double   : bool,
	pressed  : bool,
	released : bool,
}

UIState :: struct {
	mouse : MouseState,
}
UI : UIState

// Diagnostics ----------------------------------------------------------------
//
// A message is only actionable when it says three things: what was attempted,
// what the layer underneath reported, and what to change. Cargo's error format
// is the model. Every message goes through these procs so the shape cannot
// drift per call site, and so an SDL error string is never printed apart from
// the operation that produced it.
//
//   error: SDL_GPU: failed to create the graphics pipeline
//     cause: Vulkan: ...
//     help: the instance attributes disagree with shaders/quad.vert; run ./build.sh

log_error :: proc(operation: string, cause: string, help: string) {
	fmt.eprintln("error:", operation)
	if len(cause) > 0 {
		fmt.eprintln("  cause:", cause)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

log_warning :: proc(operation: string, detail: string, help: string) {
	fmt.eprintln("warning:", operation)
	if len(detail) > 0 {
		fmt.eprintln("  note:", detail)
	}
	if len(help) > 0 {
		fmt.eprintln("  help:", help)
	}
}

// Used when a warning needs one line per offending item, which fmt cannot do
// through a single string argument.
log_note :: proc(values: ..any) {
	fmt.eprint("  note: ")
	fmt.eprintln(..values)
}

// SDL reports failures through a thread-local string instead of a return value,
// so the cause is read here rather than at every call site.
sdl_error :: proc() -> string {
	return string(SDL.GetError())
}

clay_error :: proc "c" (error : CLAY.ErrorData) {
	context = runtime.default_context()
	message := string(error.errorText.chars[:int(error.errorText.length)])
	log_warning(
		fmt.tprintf("Clay: %v", error.errorType),
		message,
		"Clay keeps the frame; the element named above is laid out with a fallback",
	)
}

// Rasterised text needs a whole number of device pixels per em, because a font
// has no useful meaning at a fractional pixel size. Measuring and drawing both
// go through this proc, so a string's measured width and its drawn width use the
// same rounded size instead of drifting apart by a fraction per glyph.
font_pixel_size :: proc(font_size: u16) -> u16 {
	assert(font_size > 0, "font_pixel_size: font size must be positive")
	assert(pixel_density > 0, "font_pixel_size: pixel density must be positive")
	return max(u16(math.round(f32(font_size) * pixel_density)), 1)
}

// The font's live pixel size. SDL_ttf flushes its own glyph cache on every
// SetFontSize, so the size is set only when it changes, and every caller goes
// through here so the remembered size is always the real one. A caller that set
// the size directly would leave it stale, and the GPU atlas would rasterise
// glyphs at the wrong size and keep them under the right key.
sized_font       : ^SDL_TTF.Font
sized_pixel_size : u16

font_ensure_pixel_size :: proc(font: ^SDL_TTF.Font, pixel_size: u16) -> bool {
	if sized_font == font && sized_pixel_size == pixel_size {
		return true
	}
	if !SDL_TTF.SetFontSize(font, f32(pixel_size)) {
		// After a failure the size the font was left at is unknown.
		sized_font = nil
		return false
	}
	sized_font = font
	sized_pixel_size = pixel_size
	return true
}

measure_text :: proc "c" (
	text      : CLAY.StringSlice,
	config    : ^CLAY.TextElementConfig,
	user_data : rawptr,
) -> CLAY.Dimensions {
	context = runtime.default_context()
	font := cast(^SDL_TTF.Font)user_data
	assert(config.fontId == FONT_ID, "Clay: unsupported font ID")
	assert(config.fontSize > 0, "Clay: font size must be greater than zero")
	assert(pixel_density > 0, "Clay: pixel density must be positive")

	// Measure at the size the glyphs are actually rasterised at, then convert
	// the result back to layout units. Measuring at the layout size instead
	// would let hinting round every advance differently from the raster and
	// drift a long line away from the width Clay reserved for it.
	pixel_size := font_pixel_size(config.fontSize)
	if !font_ensure_pixel_size(font, pixel_size) {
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

log_memory :: proc(stage : string) {
	when ODIN_OS == .Linux {
		data, err := os.read_entire_file("/proc/self/status", context.allocator)
		if err != nil {
			log_warning(
				"sati: cannot read /proc/self/status",
				fmt.tprintf("%v", err),
				"no memory figures are logged for this stage",
			)
			return
		}
		defer delete(data)
		lines := strings.split(string(data), "\n")
		defer delete(lines)
		fmt.eprintln("Memory —", stage)
		for line in lines {
			if strings.has_prefix(line, "VmRSS:") ||
			   strings.has_prefix(line, "RssAnon:") ||
			   strings.has_prefix(line, "RssFile:") ||
			   strings.has_prefix(line, "RssShmem:") {
				fmt.eprintln("  ", line)
			}
		}
	}
}

// The largest rectangle with the photograph's aspect ratio that fits inside the
// box. Whichever axis runs out first decides the scale, so a portrait touches
// the box's height and a landscape its width, and neither is squashed.
tile_size :: proc(photo: rawptr, box_width: f32, box_height: f32) -> (width: f32, height: f32) {
	source_width, source_height := gpu_image_size(photo)
	if source_width <= 0 || source_height <= 0 {
		return box_width, box_height
	}
	scale := min(box_width / source_width, box_height / source_height)
	return source_width * scale, source_height * scale
}

// Box decoration -------------------------------------------------------------
//
// Clay has no gradient, shadow or border list, so all three travel the way every
// renderer extension does: through the element's custom command. The wrapper
// below keeps the ordinary Clay syntax and adds fields, so each one is declared
// next to the background and radius it belongs to rather than instead of them:
//
//   if box(CLAY.ID("card"))({
//       layout = { ... },
//       backgroundColor = surface,
//       gradient = linear_gradient(surface, deep, 90),
//       borders  = borders({width = border_width_all(1), color = accent}),
//       shadows  = shadows({color = {0, 0, 0, 120}, blur = 18}),
//   }) { ... }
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

// The close is deferred on `box` itself, exactly like Clay's UI_WithId, so the
// element stays open for the caller's block. Two entry points cover the two ways
// Clay names an element: by a stable id, or by generating one from the call site.
@(deferred_none = close_box)
box_with_id :: proc(id: CLAY.ElementId) -> proc(Box_Config) -> bool {
	CLAY.OpenElementWithId(id)
	return configure_box
}

@(deferred_none = close_box)
box_auto_id :: proc() -> proc(Box_Config) -> bool {
	CLAY.OpenElement()
	return configure_box
}

box :: proc {
	box_with_id,
	box_auto_id,
}

close_box :: proc() {
	CLAY.CloseElement()
}

configure_box :: proc(cfg: Box_Config) -> bool {
	element := cfg.element
	// The layout names a texture; the renderer needs the rectangle of it to
	// draw. Only this call knows what the box asked for, so the handle is
	// wrapped here for every image box, decorated or not.
	if element.image.imageData != nil {
		element.image.imageData = image_ref(cfg)
	}

	gradient_set := cfg.gradient.kind != .None
	if !gradient_set && cfg.borders.count == 0 && cfg.shadows.count == 0 {
		return CLAY.ConfigureOpenElement(element)
	}

	// The style outlives this call but not the frame: the renderer reads it
	// while walking the command list, and main frees the temp allocator after
	// the frame is presented.
	style := new(Box_Style, context.temp_allocator)
	style^ = {
		magic    = BOX_STYLE_MAGIC,
		fill     = cfg.element.backgroundColor,
		gradient = cfg.gradient,
		shadows  = cfg.shadows,
		borders  = cfg.borders,
	}
	element.custom = {customData = style}
	// The custom command is emitted before Clay's rectangle and border, so the
	// box draws both itself to keep them in CSS order. Clearing them here is
	// what stops Clay drawing a second copy over the children.
	element.backgroundColor = {0, 0, 0, 0}
	element.border = {width = {left = 0, top = 0, right = 0, bottom = 0}}
	return CLAY.ConfigureOpenElement(element)
}

// Pairs the texture handle with the crop its box asked for, so the renderer
// receives both as one value. A zoom below 1 would mean showing more than the
// box has room for, so it is clamped to the cover fit itself.
image_ref :: proc(cfg: Box_Config) -> rawptr {
	if cfg.element.image.imageData == nil {
		return nil
	}
	ref := new(Image_Ref, context.temp_allocator)
	ref^ = {
		magic = IMAGE_REF_MAGIC,
		image = cfg.element.image.imageData,
		fit   = cfg.image_fit,
		focus = cfg.image_focus,
		zoom  = max(cfg.image_zoom, 1),
	}
	return rawptr(ref)
}

GEMINI_BG_MAIN    :: CLAY.Color{19, 19, 20, 255}
GEMINI_BG_SURFACE :: CLAY.Color{30, 31, 32, 255}
GEMINI_BG_PILL    :: CLAY.Color{40, 42, 44, 255}
GEMINI_TEXT_MAIN  :: CLAY.Color{227, 227, 227, 255}
GEMINI_TEXT_MUTED :: CLAY.Color{142, 145, 143, 255}
GEMINI_BLUE       :: CLAY.Color{78, 130, 238, 255}
GEMINI_PURPLE     :: CLAY.Color{197, 109, 245, 255}
GEMINI_BORDER     :: CLAY.Color{60, 64, 67, 255}

gemini_sidebar :: proc() {
	body_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MAIN, fontId = FONT_ID, fontSize = 14,
	}
	muted_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MUTED, fontId = FONT_ID, fontSize = 13,
	}

	if box(CLAY.ID("sidebar"))({
		layout = {
			sizing = {width = CLAY.SizingFixed(200), height = CLAY.SizingGrow()},
			padding = CLAY.PaddingAll(12), childGap = 16,
			layoutDirection = .TopToBottom,
		},
		backgroundColor = GEMINI_BG_SURFACE,
	}) {
		if box()({
			layout = {
				sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFixed(36)},
				padding = {left = 14, right = 14}, childAlignment = {y = .Center},
			},
			backgroundColor = GEMINI_BG_PILL, cornerRadius = CLAY.CornerRadiusAll(18),
		}) {
			CLAY.Text("+ New chat", body_cfg)
		}
		if box()({
			layout = {
				sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
				childGap = 10, layoutDirection = .TopToBottom,
			},
		}) {
			CLAY.Text("Recent", muted_cfg)
			CLAY.Text("Odin GPU renderer", body_cfg)
			CLAY.Text("Gemini UI recreation", body_cfg)
			CLAY.Text("Clay layout rules", body_cfg)
		}
		CLAY.Text("Settings", muted_cfg)
	}
}

gemini_hero :: proc() {
	title_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MAIN, fontId = FONT_ID, fontSize = 28,
	}
	sub_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MUTED, fontId = FONT_ID, fontSize = 20,
	}
	card_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MUTED, fontId = FONT_ID, fontSize = 12,
	}
	outline := borders({width = border_width_all(1), color = GEMINI_BORDER})

	if box()({
		layout = {
			sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
			childAlignment = {x = .Center, y = .Center}, childGap = 14,
			layoutDirection = .TopToBottom,
		},
	}) {
		CLAY.Text("Hello, mom", title_cfg)
		CLAY.Text("How can I help you today?", sub_cfg)
		if box()({
			layout = {
				sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFit()},
				childGap = 12, layoutDirection = .LeftToRight,
			},
		}) {
			prompts := [3]string{
				"Explain code path",
				"Design Clay layout",
				"Compare shaders",
			}
			for prompt in prompts {
				if box()({
					layout = {
						sizing = {width = CLAY.SizingFixed(140), height = CLAY.SizingFixed(72)},
						padding = CLAY.PaddingAll(12),
					},
					backgroundColor = GEMINI_BG_SURFACE,
					cornerRadius = CLAY.CornerRadiusAll(14),
					borders = outline,
				}) {
					CLAY.Text(prompt, card_cfg)
				}
			}
		}
	}
}

// The top row of the main column: the model picker on the left, the account
// avatar on the right, and a growing spacer between them.
gemini_header :: proc(photo: rawptr) {
	body_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MAIN, fontId = FONT_ID, fontSize = 14,
	}
	outline := borders({width = border_width_all(1), color = GEMINI_BORDER})

	if box()({
		layout = {
			sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingFit()},
			childAlignment = {y = .Center}, layoutDirection = .LeftToRight,
		},
	}) {
		if box()({
			layout = {
				sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFixed(32)},
				padding = {left = 12, right = 12}, childAlignment = {y = .Center},
			},
			backgroundColor = GEMINI_BG_SURFACE,
			cornerRadius = CLAY.CornerRadiusAll(16),
			borders = outline,
		}) {
			CLAY.Text("Gemini 2.0 Flash", body_cfg)
		}
		if box()({layout = {sizing = {width = CLAY.SizingGrow()}}}) {}
		if box()({
			layout = {sizing = {width = CLAY.SizingFixed(32), height = CLAY.SizingFixed(32)}},
			cornerRadius = CLAY.CornerRadiusAll(16),
			image = {imageData = photo},
			// The photograph is a 3:4 bust, so a square box would squash it and
			// show the whole figure at 32px. Cover crops instead, and the zoom
			// tightens the crop onto the head.
			image_fit = .Cover,
			image_focus = {0.5, 0.05},
			image_zoom = 0,
			borders = outline,
		}) {}
	}
}

// The prompt capsule and the disclaimer under it, centred as one block.
gemini_input :: proc() {
	muted_cfg : CLAY.TextElementConfig = {
		textColor = GEMINI_TEXT_MUTED, fontId = FONT_ID, fontSize = 12,
	}
	outline := borders({width = border_width_all(1), color = GEMINI_BORDER})

	if box()({
		layout = {
			sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingFit()},
			childAlignment = {x = .Center}, childGap = 6,
			layoutDirection = .TopToBottom,
		},
	}) {
		if box(CLAY.ID("input_capsule"))({
			layout = {
				sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingFixed(50)},
				padding = {left = 20, right = 14}, childAlignment = {y = .Center},
				layoutDirection = .LeftToRight,
			},
			backgroundColor = GEMINI_BG_SURFACE,
			cornerRadius = CLAY.CornerRadiusAll(25),
			borders = outline,
			shadows = shadows({color = {0, 0, 0, 80}, offset = {0, 4}, blur = 14}),
		}) {
			CLAY.Text("Ask Gemini", muted_cfg)
			if box()({layout = {sizing = {width = CLAY.SizingGrow()}}}) {}
			if box()({
				layout = {sizing = {width = CLAY.SizingFixed(28), height = CLAY.SizingFixed(28)}},
				cornerRadius = CLAY.CornerRadiusAll(14),
				gradient = linear_gradient(GEMINI_BLUE, GEMINI_PURPLE, 45),
			}) {}
		}
		CLAY.Text("Gemini can make mistakes, so double-check it", muted_cfg)
	}
}

layout_gemini :: proc(photo: rawptr) {
	if box(CLAY.ID("root"))({
		layout = {
			sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
			layoutDirection = .LeftToRight,
		},
		backgroundColor = GEMINI_BG_MAIN,
	}) {
		gemini_sidebar()
		if box(CLAY.ID("main_content"))({
			layout = {
				sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
				padding = {left = 28, right = 28, top = 14, bottom = 14},
				childGap = 16, layoutDirection = .TopToBottom,
			},
		}) {
			gemini_header(photo)
			gemini_hero()
			gemini_input()
		}
	}
}


layout_demo :: proc(photo: rawptr) {
	surface   : CLAY.Color = {48, 46, 84, 255}
	accent    : CLAY.Color = {255, 230, 255, 255}
	muted     : CLAY.Color = {168, 166, 200, 255}
	deep      : CLAY.Color = {104, 40, 148, 255}
	page_pad  : u16 = 24
	block_gap : u16 = 20
	shape_px  : f32 = 88
	title : CLAY.TextElementConfig = {textColor = FONT_COLOR, fontId = FONT_ID, fontSize = 28}
	paragraph : CLAY.TextElementConfig = {
		textColor = muted, fontId = FONT_ID, fontSize = 15,
		lineHeight = 24, wrapMode = .Words,
	}
	photo_width, photo_height := tile_size(photo, 120, 160)
	// One box, four decorations: an outside ring and a drop shadow on a filled
	// square, a gradient circle, a per-corner box with two rings, a rimmed photo.
	tile := Box_Config{
		layout = {sizing = {
			width = CLAY.SizingFixed(shape_px), height = CLAY.SizingFixed(shape_px),
		}},
	}
	tiles := [4]Box_Config{tile, tile, tile, tile}
	tiles[0].backgroundColor = accent
	tiles[0].borders = borders({inset = -3, width = border_width_all(2), color = accent})
	tiles[0].shadows = shadows({color = {0, 0, 0, 160}, offset = {0, 6}, blur = 16})
	tiles[1].cornerRadius = CLAY.CornerRadiusAll(shape_px / 2)
	tiles[1].gradient = linear_gradient(accent, deep, 45)
	tiles[2].backgroundColor = surface
	tiles[2].cornerRadius = {topLeft = shape_px / 2, bottomRight = shape_px / 2}
	tiles[2].borders = borders(
		{inset = 0, width = border_width_all(1), color = accent},
		{inset = 8, width = border_width_all(2), color = muted},
	)
	tiles[3].layout.sizing.width = CLAY.SizingFixed(photo_width)
	tiles[3].layout.sizing.height = CLAY.SizingFixed(photo_height)
	tiles[3].cornerRadius = CLAY.CornerRadiusAll(12)
	tiles[3].image = {imageData = photo}
	tiles[3].borders = borders({inset = 0, width = border_width_all(2), color = accent})
	if box(CLAY.ID("root"))({
		layout = {
			sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()},
			padding = CLAY.PaddingAll(page_pad), childGap = block_gap,
			layoutDirection = .TopToBottom,
		},
		gradient = linear_gradient({0, 30, 55, 255}, {24, 66, 100, 255}, 90),
	}) {
		CLAY.Text("Clay, one draw call", title)
		if box()({
			layout = {sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFit()},
				childGap = 12, childAlignment = {y = .Center}, layoutDirection = .LeftToRight},
		}) {
			for tile_config in tiles {
				if box()(tile_config) {}
			}
		}
		// The tint sits on the container, so the text inside is tinted with it:
		// an overlay is inherited by a whole subtree, not applied to one element.
		if box(CLAY.ID("card"))({
			layout = {sizing = {width = CLAY.SizingFixed(340)}, padding = CLAY.PaddingAll(14)},
			backgroundColor = surface, cornerRadius = CLAY.CornerRadiusAll(12),
			//overlayColor = {255, 150, 10, 40},
			borders = borders({inset = 0, width = border_width_all(1), color = accent}),
			shadows = shadows({color = {0, 0, 0, 160}, blur = 20, spread = 2, inset = false}),
		}) {
			CLAY.Text(PARAGRAPH_TEXT, paragraph)
		}
	}
}


// Layout is in window coordinates. Clay sees the window's logical size; the
// renderer receives those points and converts to device pixels while it builds
// instances.
window_layout_size :: proc() -> (width: f32, height: f32, ok: bool) {
	window_width, window_height : c.int
	ok = SDL.GetWindowSize(window, &window_width, &window_height)
	return f32(window_width), f32(window_height), ok
}

main :: proc() {
	log_memory("before SDL initialization")

	if !SDL.Init({.VIDEO}) {
		log_error(
			"SDL: failed to initialize the video subsystem",
			sdl_error(),
			"no display server is reachable; check WAYLAND_DISPLAY or DISPLAY",
		)
		return
	}
	defer SDL.Quit()
	log_memory("after SDL initialization")

	window_flags : SDL.WindowFlags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}
	window = SDL.CreateWindow(
		"MOM",
		WINDOW_WIDTH,
		WINDOW_HEIGHT,
		window_flags,
	)
	if window == nil {
		log_error(
			"SDL: failed to create the window",
			sdl_error(),
			"the driver rejected the size or flags; see WINDOW_WIDTH, WINDOW_HEIGHT, window_flags",
		)
		return
	}
	defer SDL.DestroyWindow(window)
	log_memory("after window creation")

	if !gpu_init(window) {
		return
	}
	defer gpu_shutdown()

	if !SDL_TTF.Init() {
		log_error(
			"SDL_ttf: failed to initialize",
			sdl_error(),
			"SDL_ttf needs FreeType at run time; check the sdl3_ttf package",
		)
		return
	}
	defer SDL_TTF.Quit()
	log_memory("after SDL_ttf initialization")

	font_noto_sans := SDL_TTF.OpenFont(FONT_PATH, FONT_SIZE)
	if font_noto_sans == nil {
		log_error(
			fmt.tprintf("SDL_ttf: failed to open %s", FONT_PATH),
			sdl_error(),
			"the path is relative to the working directory; run from the project root",
		)
		return
	}
	defer SDL_TTF.CloseFont(font_noto_sans)
	log_memory("after font loading")

	photo := gpu_load_image(PHOTO_PATH)
	defer gpu_destroy_image(photo)
	log_memory("after image loading")

	clay_memory := make([]u8, int(CLAY.MinMemorySize()))
	defer delete(clay_memory)
	fmt.eprintln("Clay: arena", len(clay_memory) / (1024 * 1024), "MiB\n")
	log_memory("after Clay arena allocation")

	clay_arena := CLAY.CreateArenaWithCapacityAndMemory(
		c.size_t(len(clay_memory)),
		raw_data(clay_memory),
	)
	layout_width, layout_height, measured := window_layout_size()
	if !measured {
		log_error(
			"SDL: failed to read the window size",
			sdl_error(),
			"Clay needs a size at initialization; without one every element lays out at zero",
		)
		return
	}

	clay_context := CLAY.Initialize(
		clay_arena,
		{layout_width, layout_height},
		{handler = clay_error},
	)
	if clay_context == nil {
		log_error(
			"Clay: failed to initialize",
			"",
			"the arena must hold Clay.MinMemorySize() bytes and an error handler must be set",
		)
		return
	}
	CLAY.SetMeasureTextFunction(measure_text, font_noto_sans)
	log_memory("after Clay initialization")

	event : SDL.Event
	t0 = SDL.GetTicksNS()

	fonts := [1]^SDL_TTF.Font{font_noto_sans}

	running := true
	for running {
		t1 = SDL.GetTicksNS()
		dt := f32(t1 - t0) / 1_000_000_000
		t0 = t1
		fps := dt > 0 ? 1.0 / dt : 0

		// Read once per frame because moving the window to a display with a
		// different scale changes it. Layout stays in points; only the renderer
		// sees device pixels.
		pixel_density = SDL.GetWindowPixelDensity(window)
		if pixel_density <= 0 {
			pixel_density = 1
		}

		for SDL.PollEvent(&event) {
			if event.type == .QUIT {
				running = false
			}
			if event.type == .KEY_UP && event.key.scancode == .ESCAPE {
				running = false
			}

			#partial switch event.type {
			case .MOUSE_MOTION:
				UI.mouse.pos.x = event.motion.x
				UI.mouse.pos.y = event.motion.y

			case .MOUSE_BUTTON_DOWN:
				if event.button.button == SDL.BUTTON_LEFT {
					UI.mouse.pressed = true
					UI.mouse.down    = true

					if event.button.clicks == 1 {
						UI.mouse.double = false
					} else if event.button.clicks == 2 {
						UI.mouse.double = true
					} else {
						UI.mouse.double = false
					}
				}

			case .MOUSE_BUTTON_UP:
				if event.button.button == SDL.BUTTON_LEFT {
					UI.mouse.released = true
					UI.mouse.down     = false
				}

			case .MOUSE_WHEEL:
				direction : f32 = event.wheel.direction == .FLIPPED ? -1 : 1
				UI.mouse.wheel += CLAY.Vector2{event.wheel.x, event.wheel.y} * direction
			}
		}

		if width, height, measured := window_layout_size(); measured {
			CLAY.SetLayoutDimensions({width, height})
		}

		CLAY.SetPointerState({UI.mouse.pos.x, UI.mouse.pos.y}, UI.mouse.down)
		CLAY.UpdateScrollContainers(true, UI.mouse.wheel, dt)
		// The wheel is a delta for this frame, not an offset: Clay adds it to
		// the scroll position, so leaving it set would re-apply the same tick
		// every frame and the grid would drift to its clamp on its own.
		UI.mouse.wheel = {}
		CLAY.BeginLayout()

		layout_gemini(photo)
		//layout_demo(photo)

		render_commands := CLAY.EndLayout(dt)

		gpu_render(&render_commands, fonts[:], {0, 0, 0, 1}, pixel_density)

		@(static) logged_first_frame : bool
		if !logged_first_frame {
			log_memory("after first rendered frame")
			logged_first_frame = true
		}

		free_all(context.temp_allocator)
	} // Frame End
}
