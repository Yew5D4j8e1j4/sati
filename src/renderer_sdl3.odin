package main

import CLAY "../clay"
import "core:fmt"
import SDL "vendor:sdl3"
import SDL_TTF "vendor:sdl3/ttf"
//import SDL_IMG "vendor:sdl3/image"

RenderData :: struct {
	renderer    : ^SDL.Renderer,
	text_engine : ^SDL_TTF.TextEngine,
	fonts       : []^SDL_TTF.Font,
}
render_data : RenderData

render_clay_commands :: proc(render_commands : ^CLAY.ClayArray(CLAY.RenderCommand)) {
	for i := 0; i < int(render_commands.length); i += 1 {
		CMD := CLAY.RenderCommandArray_Get(render_commands, i32(i))
		#partial switch CMD.commandType {
		case .Rectangle:
			box := CMD.boundingBox
			rect := SDL.FRect {
				x = box.x,
				y = box.y,
				w = box.width,
				h = box.height,
			}

			color := CMD.renderData.rectangle.backgroundColor
			SDL.SetRenderDrawColor(renderer, u8(color[0]), u8(color[1]), u8(color[2]), u8(color[3]))
			SDL.RenderFillRect(renderer, &rect)

		case .Text:
			if !SDL_TTF.SetFontSize(render_data.fonts[0], f32(CMD.renderData.text.fontSize)) {
				fmt.eprintln("Failed to set render font size:", SDL.GetError())
				continue
			}
			text_font   := CMD.renderData.text.fontId
			text_chars  := CMD.renderData.text.stringContents.chars
			text_length := uint(CMD.renderData.text.stringContents.length)
			text 		:= SDL_TTF.CreateText(
				engine   = render_data.text_engine,
				font	 = render_data.fonts[text_font],
				text 	 = text_chars,
				length 	 = text_length,
			)
			if text == nil {
				fmt.eprintln("Failed to create text:", SDL.GetError())
				continue
			}
			defer SDL_TTF.DestroyText(text)

			if !SDL_TTF.DrawRendererText(text, CMD.boundingBox.x, CMD.boundingBox.y) {
				fmt.eprintln("Failed to draw text:", SDL.GetError())
			}
		}
	}
}
