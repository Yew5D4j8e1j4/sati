package main

import CLAY "../clay"
import "core:fmt"
import "core:math"
import SDL "vendor:sdl3"
import SDL_TTF "vendor:sdl3/ttf"
//import SDL_IMG "vendor:sdl3/image"

RenderData :: struct {
	renderer    : ^SDL.Renderer,
	text_engine : ^SDL_TTF.TextEngine,
	fonts       : []^SDL_TTF.Font,
}
render_data : RenderData

/* Global for convenience. Even in 4K this is enough for smooth curves (low radius or rect size coupled with
 * no AA or low resolution might make it appear as jagged curves) */
NUM_CIRCLE_SEGMENTS :: 16

CORNERS_COUNT          :: 4
SEGMENT_VERTICES_COUNT :: 2
EDGE_VERTICES_COUNT    :: 2
TRIANGLE_INDICES_COUNT :: 3
QUAD_INDICES_COUNT     :: 6

CORNER_TOP_LEFT     :: 0
CORNER_TOP_RIGHT    :: 1
CORNER_BOTTOM_RIGHT :: 2
CORNER_BOTTOM_LEFT  :: 3

CORNER_RADIUS_SHORT_SIDE_SCALE :: 0.5
RECT_SEGMENTS_PER_RADIUS_PX    :: 0.5

ARC_SEGMENTS_PER_RADIUS_PX :: 1.5
ARC_RING_STEP_PX : f32 : 0.4 //arbitrary value to avoid overlapping lines. Changing THICKNESS_STEP or numCircleSegments might cause artifacts.
ARC_RADIUS_MIN_PX          :: 1.0

BORDER_OFFSET_PX :: 1.0

TURN_QUARTER_DEGREES       :: 90.0
TURN_HALF_DEGREES          :: 180.0
TURN_THREE_QUARTER_DEGREES :: 270.0
TURN_FULL_DEGREES          :: 360.0

#assert(QUAD_INDICES_COUNT == TRIANGLE_INDICES_COUNT * 2)
#assert(EDGE_VERTICES_COUNT == SEGMENT_VERTICES_COUNT)
#assert(ARC_RING_STEP_PX > 0)
#assert(ARC_RING_STEP_PX < 0.5)

//all rendering is performed by a single SDL call, avoiding multiple RenderRect + plumbing choice for circles.
SDL_CLAY_RenderFillRectRounded :: proc(renderer_data: ^RenderData, rect: SDL.FRect, corner_radius: f32, clay_color: CLAY.Color) {
	color := SDL.FColor{clay_color.r / 255, clay_color.g / 255, clay_color.b / 255, clay_color.a / 255}

	min_radius := min(rect.w, rect.h) * CORNER_RADIUS_SHORT_SIDE_SCALE
	clamped_radius := min(corner_radius, min_radius)

	num_circle_segments := max(NUM_CIRCLE_SEGMENTS, int(clamped_radius * RECT_SEGMENTS_PER_RADIUS_PX))

	total_vertices :=
		CORNERS_COUNT +
		CORNERS_COUNT * (num_circle_segments * SEGMENT_VERTICES_COUNT) +
		EDGE_VERTICES_COUNT * CORNERS_COUNT
	total_indices :=
		QUAD_INDICES_COUNT +
		CORNERS_COUNT * (num_circle_segments * TRIANGLE_INDICES_COUNT) +
		QUAD_INDICES_COUNT * CORNERS_COUNT

	vertices := make([dynamic]SDL.Vertex, 0, total_vertices)
	defer delete(vertices)
	indices := make([dynamic]i32, 0, total_indices)
	defer delete(indices)

	//define center rectangle
	append(&vertices, SDL.Vertex{{rect.x + clamped_radius, rect.y + clamped_radius}, color, {0, 0}}) //0 center TL
	append(&vertices, SDL.Vertex{{rect.x + rect.w - clamped_radius, rect.y + clamped_radius}, color, {1, 0}}) //1 center TR
	append(&vertices, SDL.Vertex{{rect.x + rect.w - clamped_radius, rect.y + rect.h - clamped_radius}, color, {1, 1}}) //2 center BR
	append(&vertices, SDL.Vertex{{rect.x + clamped_radius, rect.y + rect.h - clamped_radius}, color, {0, 1}}) //3 center BL

	append(&indices, 0, 1, 3, 1, 2, 3)

	//define rounded corners as triangle fans
	step := (math.PI / 2) / f32(num_circle_segments)
	for i in 0 ..< num_circle_segments {
		angle1 := f32(i) * step
		angle2 := (f32(i) + 1.0) * step

		for j in 0 ..< CORNERS_COUNT { // Iterate over four corners
			cx, cy, sign_x, sign_y: f32

			switch j {
			case CORNER_TOP_LEFT:
				cx, cy, sign_x, sign_y = rect.x + clamped_radius, rect.y + clamped_radius, -1, -1 // Top-left
			case CORNER_TOP_RIGHT:
				cx, cy, sign_x, sign_y = rect.x + rect.w - clamped_radius, rect.y + clamped_radius, 1, -1 // Top-right
			case CORNER_BOTTOM_RIGHT:
				cx, cy, sign_x, sign_y = rect.x + rect.w - clamped_radius, rect.y + rect.h - clamped_radius, 1, 1 // Bottom-right
			case CORNER_BOTTOM_LEFT:
				cx, cy, sign_x, sign_y = rect.x + clamped_radius, rect.y + rect.h - clamped_radius, -1, 1 // Bottom-left
			case:
				return
			}

			append(&vertices, SDL.Vertex{{cx + math.cos(angle1) * clamped_radius * sign_x, cy + math.sin(angle1) * clamped_radius * sign_y}, color, {0, 0}})
			append(&vertices, SDL.Vertex{{cx + math.cos(angle2) * clamped_radius * sign_x, cy + math.sin(angle2) * clamped_radius * sign_y}, color, {0, 0}})

			append(&indices, i32(j), i32(len(vertices) - 2), i32(len(vertices) - 1)) // Connect to corresponding central rectangle vertex
		}
	}

	//Define edge rectangles
	// Top edge
	append(&vertices, SDL.Vertex{{rect.x + clamped_radius, rect.y}, color, {0, 0}}) //TL
	append(&vertices, SDL.Vertex{{rect.x + rect.w - clamped_radius, rect.y}, color, {1, 0}}) //TR

	append(&indices,
		0,
		i32(len(vertices) - 2), //TL
		i32(len(vertices) - 1), //TR
		1,
		0,
		i32(len(vertices) - 1), //TR
	)
	// Right edge
	append(&vertices, SDL.Vertex{{rect.x + rect.w, rect.y + clamped_radius}, color, {1, 0}}) //RT
	append(&vertices, SDL.Vertex{{rect.x + rect.w, rect.y + rect.h - clamped_radius}, color, {1, 1}}) //RB

	append(&indices,
		1,
		i32(len(vertices) - 2), //RT
		i32(len(vertices) - 1), //RB
		2,
		1,
		i32(len(vertices) - 1), //RB
	)
	// Bottom edge
	append(&vertices, SDL.Vertex{{rect.x + rect.w - clamped_radius, rect.y + rect.h}, color, {1, 1}}) //BR
	append(&vertices, SDL.Vertex{{rect.x + clamped_radius, rect.y + rect.h}, color, {0, 1}}) //BL

	append(&indices,
		2,
		i32(len(vertices) - 2), //BR
		i32(len(vertices) - 1), //BL
		3,
		2,
		i32(len(vertices) - 1), //BL
	)
	// Left edge
	append(&vertices, SDL.Vertex{{rect.x, rect.y + rect.h - clamped_radius}, color, {0, 1}}) //LB
	append(&vertices, SDL.Vertex{{rect.x, rect.y + clamped_radius}, color, {0, 0}}) //LT

	append(&indices,
		3,
		i32(len(vertices) - 2), //LB
		i32(len(vertices) - 1), //LT
		0,
		3,
		i32(len(vertices) - 1), //LT
	)

	// Render everything
	SDL.RenderGeometry(renderer_data.renderer, nil, raw_data(vertices), i32(len(vertices)), raw_data(indices), i32(len(indices)))
}

SDL_CLAY_RenderArc :: proc(renderer_data: ^RenderData, center: SDL.FPoint, radius: f32, start_angle: f32, end_angle: f32, thickness: f32, color: CLAY.Color) {
	SDL.SetRenderDrawColor(renderer_data.renderer, u8(color.r), u8(color.g), u8(color.b), u8(color.a))

	rad_start := start_angle * (math.PI / 180.0)
	rad_end := end_angle * (math.PI / 180.0)

	num_circle_segments := max(NUM_CIRCLE_SEGMENTS, int(radius * ARC_SEGMENTS_PER_RADIUS_PX)) //increase circle segments for larger circles, 1.5 is arbitrary.

	angle_step := (rad_end - rad_start) / f32(num_circle_segments)

	points := make([]SDL.FPoint, num_circle_segments + 1)
	defer delete(points)

	for t := ARC_RING_STEP_PX; t < thickness - ARC_RING_STEP_PX; t += ARC_RING_STEP_PX {
		clamped_radius := max(radius - t, ARC_RADIUS_MIN_PX)

		for i in 0 ..= num_circle_segments {
			angle := rad_start + f32(i) * angle_step
			points[i] = {
				math.round(center.x + math.cos(angle) * clamped_radius),
				math.round(center.y + math.sin(angle) * clamped_radius),
			}
		}
		SDL.RenderLines(renderer_data.renderer, raw_data(points), i32(num_circle_segments + 1))
	}
}

current_clipping_rectangle : SDL.Rect

render_clay_commands :: proc(render_commands: ^CLAY.ClayArray(CLAY.RenderCommand)) {
	for i := 0; i < int(render_commands.length); i += 1 {
		command := CLAY.RenderCommandArray_Get(render_commands, i32(i))
		bounding_box := command.boundingBox
		bounding_rect := SDL.FRect{
			x = f32(i32(bounding_box.x)),
			y = f32(i32(bounding_box.y)),
			w = f32(i32(bounding_box.width)),
			h = f32(i32(bounding_box.height)),
		}

		#partial switch command.commandType {
		case .Rectangle:
			rectangle_data := command.renderData.rectangle
			SDL.SetRenderDrawBlendMode(render_data.renderer, SDL.BLENDMODE_BLEND)
			SDL.SetRenderDrawColor(
				render_data.renderer,
				u8(rectangle_data.backgroundColor.r),
				u8(rectangle_data.backgroundColor.g),
				u8(rectangle_data.backgroundColor.b),
				u8(rectangle_data.backgroundColor.a),
			)

			if rectangle_data.cornerRadius.topLeft > 0 {
				SDL_CLAY_RenderFillRectRounded(
					&render_data,
					bounding_rect,
					rectangle_data.cornerRadius.topLeft,
					rectangle_data.backgroundColor,
				)
			} else {
				SDL.RenderFillRect(render_data.renderer, &bounding_rect)
			}

		case .Text:
			text_data := command.renderData.text
			font := render_data.fonts[text_data.fontId]
			if !SDL_TTF.SetFontSize(font, f32(text_data.fontSize)) {
				log_error(
					"SDL_Renderer: failed to set the font size",
					sdl_error(),
					fmt.tprintf("Clay asked for %v px; this run is skipped", text_data.fontSize),
				)
				continue
			}
			text := SDL_TTF.CreateText(
				engine = render_data.text_engine,
				font   = font,
				text   = text_data.stringContents.chars,
				length = uint(text_data.stringContents.length),
			)
			if text == nil {
				log_error(
					"SDL_Renderer: failed to create a text object",
					sdl_error(),
					"this run is skipped; the engine may be out of memory or the font unusable",
				)
				continue
			}
			SDL_TTF.SetTextColor(
				text,
				u8(text_data.textColor.r),
				u8(text_data.textColor.g),
				u8(text_data.textColor.b),
				u8(text_data.textColor.a),
			)
			if !SDL_TTF.DrawRendererText(text, bounding_rect.x, bounding_rect.y) {
				log_error(
					"SDL_Renderer: failed to draw a text object",
					sdl_error(),
					"this run is skipped; the renderer may have lost its target",
				)
			}
			SDL_TTF.DestroyText(text)

		case .Border:
			border_data := command.renderData.border

			min_radius := min(bounding_rect.w, bounding_rect.h) / 2.0
			clamped_radii := CLAY.CornerRadius{
				topLeft     = min(border_data.cornerRadius.topLeft, min_radius),
				topRight    = min(border_data.cornerRadius.topRight, min_radius),
				bottomLeft  = min(border_data.cornerRadius.bottomLeft, min_radius),
				bottomRight = min(border_data.cornerRadius.bottomRight, min_radius),
			}
			//edges
			SDL.SetRenderDrawColor(
				render_data.renderer,
				u8(border_data.color.r),
				u8(border_data.color.g),
				u8(border_data.color.b),
				u8(border_data.color.a),
			)
			if border_data.width.left > 0 {
				starting_y := bounding_rect.y + clamped_radii.topLeft
				length := bounding_rect.h - clamped_radii.topLeft - clamped_radii.bottomLeft
				line := SDL.FRect{
					bounding_rect.x - BORDER_OFFSET_PX,
					starting_y,
					f32(border_data.width.left),
					length,
				}
				SDL.RenderFillRect(render_data.renderer, &line)
			}
			if border_data.width.right > 0 {
				starting_x := bounding_rect.x + bounding_rect.w - f32(border_data.width.right) +
					BORDER_OFFSET_PX
				starting_y := bounding_rect.y + clamped_radii.topRight
				length := bounding_rect.h - clamped_radii.topRight - clamped_radii.bottomRight
				line := SDL.FRect{starting_x, starting_y, f32(border_data.width.right), length}
				SDL.RenderFillRect(render_data.renderer, &line)
			}
			if border_data.width.top > 0 {
				starting_x := bounding_rect.x + clamped_radii.topLeft
				length := bounding_rect.w - clamped_radii.topLeft - clamped_radii.topRight
				line := SDL.FRect{
					starting_x,
					bounding_rect.y - BORDER_OFFSET_PX,
					length,
					f32(border_data.width.top),
				}
				SDL.RenderFillRect(render_data.renderer, &line)
			}
			if border_data.width.bottom > 0 {
				starting_x := bounding_rect.x + clamped_radii.bottomLeft
				starting_y := bounding_rect.y + bounding_rect.h - f32(border_data.width.bottom) +
					BORDER_OFFSET_PX
				length := bounding_rect.w - clamped_radii.bottomLeft - clamped_radii.bottomRight
				line := SDL.FRect{starting_x, starting_y, length, f32(border_data.width.bottom)}
				SDL.SetRenderDrawColor(
				render_data.renderer,
				u8(border_data.color.r),
				u8(border_data.color.g),
				u8(border_data.color.b),
				u8(border_data.color.a),
			)
				SDL.RenderFillRect(render_data.renderer, &line)
			}
			//corners
			if border_data.cornerRadius.topLeft > 0 {
				center_x := bounding_rect.x + clamped_radii.topLeft - BORDER_OFFSET_PX
				center_y := bounding_rect.y + clamped_radii.topLeft - BORDER_OFFSET_PX
				SDL_CLAY_RenderArc(&render_data, SDL.FPoint{center_x, center_y}, clamped_radii.topLeft,
					TURN_HALF_DEGREES, TURN_THREE_QUARTER_DEGREES,
					f32(border_data.width.top), border_data.color)
			}
			if border_data.cornerRadius.topRight > 0 {
				center_x := bounding_rect.x + bounding_rect.w - clamped_radii.topRight
				center_y := bounding_rect.y + clamped_radii.topRight - BORDER_OFFSET_PX
				SDL_CLAY_RenderArc(&render_data, SDL.FPoint{center_x, center_y}, clamped_radii.topRight,
					TURN_THREE_QUARTER_DEGREES, TURN_FULL_DEGREES,
					f32(border_data.width.top), border_data.color)
			}
			if border_data.cornerRadius.bottomLeft > 0 {
				center_x := bounding_rect.x + clamped_radii.bottomLeft - BORDER_OFFSET_PX
				center_y := bounding_rect.y + bounding_rect.h - clamped_radii.bottomLeft
				SDL_CLAY_RenderArc(&render_data, SDL.FPoint{center_x, center_y}, clamped_radii.bottomLeft,
					TURN_QUARTER_DEGREES, TURN_HALF_DEGREES,
					f32(border_data.width.bottom), border_data.color)
			}
			if border_data.cornerRadius.bottomRight > 0 {
				center_x := bounding_rect.x + bounding_rect.w - clamped_radii.bottomRight
				center_y := bounding_rect.y + bounding_rect.h - clamped_radii.bottomRight
				SDL_CLAY_RenderArc(&render_data, SDL.FPoint{center_x, center_y}, clamped_radii.bottomRight,
					0.0, TURN_QUARTER_DEGREES,
					f32(border_data.width.bottom), border_data.color)
			}

		case .ScissorStart:
			current_clipping_rectangle = SDL.Rect{
				x = i32(bounding_box.x),
				y = i32(bounding_box.y),
				w = i32(bounding_box.width),
				h = i32(bounding_box.height),
			}
			SDL.SetRenderClipRect(render_data.renderer, &current_clipping_rectangle)

		case .ScissorEnd:
			SDL.SetRenderClipRect(render_data.renderer, nil)

		case .Image:
			texture := (^SDL.Texture)(command.renderData.image.imageData)
			dest := SDL.FRect{bounding_rect.x, bounding_rect.y, bounding_rect.w, bounding_rect.h}
			SDL.RenderTexture(render_data.renderer, texture, nil, &dest)

		case:
			log_warning(
				fmt.tprintf("SDL_Renderer: no handler for render command %v", command.commandType),
				"the command is skipped",
				"Clay emitted a command this backend does not implement",
			)
		}
	}
}
