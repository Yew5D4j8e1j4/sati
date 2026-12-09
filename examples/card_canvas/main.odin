package main

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import sdl "../../vendor/sdl3"

// Cell identity is always integral; only the sub-cell camera offset is floating point.
Camera :: struct {
	center_x, center_y: f64,
	fraction_x, fraction_y: f64,
	cell_pixels: f64,
	target_log_pixels: f64,
}

Wave :: struct {
	x, y: f64,
	born: f64,
	hue: f32,
	speed: f32,
	active: bool,
}

normalize :: proc(c: ^Camera) {
	dx := math.floor(c.fraction_x)
	dy := math.floor(c.fraction_y)
	c.center_x += dx
	c.center_y += dy
	c.fraction_x -= dx
	c.fraction_y -= dy
}

world_at :: proc(cam: Camera, x, y, width, height: f64) -> [2]f64 {
	return {cam.center_x + cam.fraction_x + (x-width*0.5)/cam.cell_pixels,
	        cam.center_y + cam.fraction_y + (y-height*0.5)/cam.cell_pixels}
}

target_zoom :: proc(cam: ^Camera, width, height, wheel: f64) {
	if width <= 0 || height <= 0 { return }
	if width <= 0 || height <= 0 { return }
	min_pixels := math.sqrt(width*height/500_000.0)
	cam.target_log_pixels = clamp(cam.target_log_pixels + wheel*0.12, math.ln(min_pixels), math.ln(4096.0))
}

smooth_zoom :: proc(cam: ^Camera, x, y, width, height, dt: f64) {
	if width <= 0 || height <= 0 { return }
	before := world_at(cam^, x, y, width, height)
	min_pixels := math.sqrt(width*height/500_000.0)
	cam.target_log_pixels = clamp(cam.target_log_pixels, math.ln(min_pixels), math.ln(4096.0))
	alpha := 1.0 - math.exp_f64(-12.0 * min(dt, 0.1))
	cam.cell_pixels = math.exp_f64(math.ln(cam.cell_pixels) + (cam.target_log_pixels-math.ln(cam.cell_pixels))*alpha)
	after := world_at(cam^, x, y, width, height)
	cam.fraction_x += before[0]-after[0]
	cam.fraction_y += before[1]-after[1]
	normalize(cam)
}

Origin_Uniform :: [4]i32
View_Uniform :: [4]f32
Camera_Uniform :: [4]f32
Wave_Uniform :: [12][4]f32
Scale_Uniform :: [3][4]f32
Uniforms :: struct {
	view: View_Uniform,
	origin: Origin_Uniform,
	camera: Camera_Uniform,
	waves: Wave_Uniform,
	scales: Scale_Uniform,
}
#assert(size_of(Uniforms) == 288)

main :: proc() {
	benchmark := false
	for arg in os.args[1:] do if arg == "--benchmark" { benchmark = true }
	if !sdl.Init(sdl.INIT_VIDEO) { panic(string(cstring(sdl.GetError()))) }
	defer sdl.Quit()
	flags := sdl.WindowFlags{.RESIZABLE, .HIGH_PIXEL_DENSITY}
	window := sdl.CreateWindow("Sati — Card Canvas", 1280, 800, flags)
	if window == nil { panic(string(cstring(sdl.GetError()))) }
	defer sdl.DestroyWindow(window)
	device := sdl.CreateGPUDevice(sdl.GPUShaderFormat{.SPIRV}, false, nil)
	if device == nil { panic(string(cstring(sdl.GetError()))) }
	defer sdl.DestroyGPUDevice(device)
	if !sdl.ClaimWindowForGPUDevice(device, window) { panic(string(cstring(sdl.GetError()))) }
	defer sdl.ReleaseWindowFromGPUDevice(device, window)
	_ = sdl.SetGPUAllowedFramesInFlight(device, 1)
	mode := sdl.GPUPresentMode.VSYNC
	if benchmark && sdl.WindowSupportsGPUPresentMode(device, window, .IMMEDIATE) {
		mode = .IMMEDIATE
	} else if benchmark && sdl.WindowSupportsGPUPresentMode(device, window, .MAILBOX) {
		mode = .MAILBOX
	}
	if !sdl.SetGPUSwapchainParameters(device, window, .SDR, mode) { panic(string(cstring(sdl.GetError()))) }
	format := sdl.GetGPUSwapchainTextureFormat(device, window)
	vertex_bytes := #load("../../src/shaders/present.vert.spv")
	fragment_bytes := #load("cards.frag.spv")
	vertex := sdl.CreateGPUShader(device, {code_size=len(vertex_bytes), code=raw_data(vertex_bytes), entrypoint="main", format={.SPIRV}, stage=.VERTEX})
	fragment := sdl.CreateGPUShader(device, {code_size=len(fragment_bytes), code=raw_data(fragment_bytes), entrypoint="main", format={.SPIRV}, stage=.FRAGMENT, num_uniform_buffers=1})
	if vertex == nil || fragment == nil { panic(string(cstring(sdl.GetError()))) }
	defer sdl.ReleaseGPUShader(device, vertex)
	defer sdl.ReleaseGPUShader(device, fragment)
	target := sdl.GPUColorTargetDescription{format=format}
	pipeline := sdl.CreateGPUGraphicsPipeline(device, {vertex_shader=vertex, fragment_shader=fragment,
		primitive_type=.TRIANGLELIST, rasterizer_state={fill_mode=.FILL, cull_mode=.NONE, front_face=.COUNTER_CLOCKWISE, enable_depth_clip=true},
		multisample_state={sample_count=._1}, target_info={color_target_descriptions=&target, num_color_targets=1}})
	if pipeline == nil { panic(string(cstring(sdl.GetError()))) }
	defer sdl.ReleaseGPUGraphicsPipeline(device, pipeline)

	pixel_w, pixel_h: c.int
	sdl.GetWindowSizeInPixels(window, &pixel_w, &pixel_h)
	if pixel_w <= 0 || pixel_h <= 0 {
		fmt.println("SDL returned a zero-sized initial framebuffer")
		return
	}
	initial_pixels := math.sqrt(f64(pixel_w)*f64(pixel_h)/10)
	cam := Camera{cell_pixels=initial_pixels, target_log_pixels=math.ln(initial_pixels)}
	waves: [12]Wave
	wave_next: int
	waves[0] = {cam.center_x, cam.center_y, 0, 0.18, f32(max(2.0, f64(pixel_h)*0.5/cam.cell_pixels)), true}
	wave_next = 1
	start := sdl.GetPerformanceCounter()
	last := start
	mouse_down := false
	previous_x, previous_y: f64 = -1, -1
	benchmark_frames: [6][120]f64
	benchmark_counts: [6]u64
	benchmark_warmup: [6]u64
	benchmark_scales: [6]f64
	benchmark_previous_completed: u64
	for i in 0..<6 { benchmark_scales[i] = initial_pixels * math.exp_f64(-f64(i)*math.ln(initial_pixels/math.sqrt(f64(pixel_w)*f64(pixel_h)/500_000.0))/5) }
	benchmark_scale := 0
	random_state: u32 = 0x51a71
	wave_clock: f64
	zoom_x, zoom_y := f64(pixel_w)*0.5, f64(pixel_h)*0.5
	random01 :: proc(state: ^u32) -> f64 {
		state^ = state^ * 1664525 + 1013904223
		return f64(state^)/4294967295.0
	}
	logical_to_pixel :: proc(window: ^sdl.Window, x, y: f64) -> [2]f64 {
		ww, wh, pw, ph: c.int
		sdl.GetWindowSize(window, &ww, &wh)
		sdl.GetWindowSizeInPixels(window, &pw, &ph)
		return {x*f64(pw)/f64(max(ww,1)), y*f64(ph)/f64(max(wh,1))}
	}
	spawn_wave :: proc(waves: ^[12]Wave, next: ^int, x, y, born: f64, hue, speed: f32) {
		waves[next^] = {x, y, born, hue, speed, true}
		next^ = (next^+1)%12
	}
	running := true
	for running {
		e: sdl.Event
		for sdl.PollEvent(&e) {
			if e.type == .QUIT || e.type == .WINDOW_CLOSE_REQUESTED { running=false }
			if e.type == .MOUSE_WHEEL {
				wheel := f64(e.wheel.y)
				if e.wheel.direction == .FLIPPED { wheel = -wheel }
				pw, ph: c.int
				sdl.GetWindowSizeInPixels(window, &pw, &ph)
				pos := logical_to_pixel(window, f64(e.wheel.mouse_x), f64(e.wheel.mouse_y))
				zoom_x, zoom_y = pos[0], pos[1]
				target_zoom(&cam, f64(pw), f64(ph), wheel)
			}
			if e.type == .MOUSE_BUTTON_DOWN {
				if e.button.button == sdl.BUTTON_LEFT {
					mouse_down = true
					_ = sdl.CaptureMouse(true)
				}
				pw, ph: c.int
				sdl.GetWindowSizeInPixels(window, &pw, &ph)
				xy := logical_to_pixel(window, f64(e.button.x), f64(e.button.y))
				previous_x, previous_y = xy[0], xy[1]
				pos := world_at(cam, xy.x, xy.y, f64(pw), f64(ph))
				spawn_wave(&waves, &wave_next, pos[0], pos[1], f64(sdl.GetPerformanceCounter()-start)/f64(sdl.GetPerformanceFrequency()), f32(random01(&random_state)), f32(max(2.0, f64(ph)*0.5/cam.cell_pixels)))
			}
			if e.type == .MOUSE_BUTTON_UP && e.button.button == sdl.BUTTON_LEFT {
				mouse_down = false
				previous_x, previous_y = -1, -1
				_ = sdl.CaptureMouse(false)
			}
			if e.type == .WINDOW_FOCUS_LOST {
				mouse_down = false
				previous_x, previous_y = -1, -1
				_ = sdl.CaptureMouse(false)
			}
			if e.type == .MOUSE_MOTION {
				xy := logical_to_pixel(window, f64(e.motion.x), f64(e.motion.y))
				mx, my := xy.x, xy.y
				zoom_x, zoom_y = mx, my
				if mouse_down && previous_x >= 0 {
					cam.fraction_x -= (mx-previous_x)/cam.cell_pixels
					cam.fraction_y -= (my-previous_y)/cam.cell_pixels
					normalize(&cam)
				}
				previous_x, previous_y = mx, my
			}
		}
		if !running { break }
		now := sdl.GetPerformanceCounter()
		pw, ph: c.int
		sdl.GetWindowSizeInPixels(window, &pw, &ph)
		if pw <= 0 || ph <= 0 {
			if benchmark { fmt.println("benchmark aborted: zero-sized viewport"); running=false; break }
			_ = sdl.WaitEventTimeout(nil, 100)
			continue
		}
		if benchmark {
			if benchmark_warmup[benchmark_scale] >= 30 && benchmark_counts[benchmark_scale] >= 120 {
				benchmark_scale += 1
				if benchmark_scale == 6 { running = false; continue }
			}
			cam.cell_pixels = benchmark_scales[benchmark_scale]
			cam.target_log_pixels = math.ln(benchmark_scales[benchmark_scale])
			if benchmark_warmup[benchmark_scale] == 0 && benchmark_counts[benchmark_scale] == 0 {
				for i in 0..<4 {
					dx := f64((i%2)*2-1) * 0.18*f64(pw)/cam.cell_pixels
					dy := f64((i/2)*2-1) * 0.18*f64(ph)/cam.cell_pixels
					age := f64(i+1)*0.45
					spawn_wave(&waves, &wave_next, cam.center_x+cam.fraction_x+dx, cam.center_y+cam.fraction_y+dy, f64(now-start)/f64(sdl.GetPerformanceFrequency())-age, f32(i)/4, f32(max(2.0, f64(ph)*0.5/cam.cell_pixels)))
				}
			}
		}
		dt := f64(now-last)/f64(sdl.GetPerformanceFrequency())
		last=now
		smooth_zoom(&cam, zoom_x, zoom_y, f64(pw), f64(ph), dt)
		elapsed := f64(now-start)/f64(sdl.GetPerformanceFrequency())
		for i in 0..<12 { if waves[i].active && elapsed-waves[i].born > 12 { waves[i].active=false } }
		wave_clock += dt
		if wave_clock >= 2.0 {
			wave_clock -= 2.0
			pos := world_at(cam, random01(&random_state)*f64(pw), random01(&random_state)*f64(ph), f64(pw), f64(ph))
			spawn_wave(&waves, &wave_next, pos[0], pos[1], elapsed, f32(random01(&random_state)), f32(max(2.0, f64(ph)*0.5/cam.cell_pixels)))
		}
		command := sdl.AcquireGPUCommandBuffer(device)
		if command == nil {
			fmt.println("GPU command buffer acquisition failed:", cstring(sdl.GetError()))
			running = false
			break
		}
		texture: ^sdl.GPUTexture
		w,h: u32
		if !sdl.WaitAndAcquireGPUSwapchainTexture(command, window, &texture, &w, &h) {
			_ = sdl.CancelGPUCommandBuffer(command)
			fmt.println("swapchain acquisition failed:", cstring(sdl.GetError()))
			running = false
			break
		}
		if texture == nil {
			_ = sdl.CancelGPUCommandBuffer(command)
			// A minimized window can have no drawable even after a successful acquire.
			_ = sdl.WaitEventTimeout(nil, 50)
			continue
		}
		wave_data: Wave_Uniform
		speed_data: Scale_Uniform
		for i in 0..<12 {
			wave_data[i] = {0, 0, -1, 0}
			if waves[i].active {
				wave_data[i] = {f32(waves[i].x-cam.center_x-cam.fraction_x), f32(waves[i].y-cam.center_y-cam.fraction_y), f32(elapsed-waves[i].born), waves[i].hue}
				speed_data[i/4][i%4] = waves[i].speed
			}
		}
		u := Uniforms{
			view={f32(w), f32(h), f32(cam.cell_pixels), f32(elapsed)},
			origin={i32(i64(cam.center_x) & 0xffffffff), i32(i64(cam.center_y) & 0xffffffff), 0, 0},
			camera={f32(cam.fraction_x), f32(cam.fraction_y), 0, 0},
			waves=wave_data, scales=speed_data,
		}
		sdl.PushGPUFragmentUniformData(command, 0, &u, size_of(u))
		target_info := sdl.GPUColorTargetInfo{texture=texture, load_op=.CLEAR, store_op=.STORE}
		pass := sdl.BeginGPURenderPass(command, &target_info, 1, nil)
		sdl.BindGPUGraphicsPipeline(pass, pipeline)
		sdl.DrawGPUPrimitives(pass, 3, 1, 0, 0)
		sdl.EndGPURenderPass(pass)
		if !sdl.SubmitGPUCommandBuffer(command) {
			fmt.println("GPU command submission failed:", cstring(sdl.GetError()))
			running = false
			break
		}
		if benchmark {
			_ = sdl.WaitForGPUIdle(device)
			done := sdl.GetPerformanceCounter()
			if benchmark_warmup[benchmark_scale] < 30 {
				benchmark_warmup[benchmark_scale] += 1
			} else if benchmark_counts[benchmark_scale] < 120 {
				if benchmark_previous_completed != 0 {
					benchmark_frames[benchmark_scale][benchmark_counts[benchmark_scale]] = f64(done-benchmark_previous_completed)/f64(sdl.GetPerformanceFrequency())*1000
					benchmark_counts[benchmark_scale] += 1
				}
			}
			benchmark_previous_completed = done
		}
	}
	if benchmark {
		if !sdl.WaitForGPUIdle(device) { fmt.println("GPU idle wait failed:", cstring(sdl.GetError())) }
		pixel_w, pixel_h: c.int
		sdl.GetWindowSizeInPixels(window, &pixel_w, &pixel_h)
		props := sdl.GetGPUDeviceProperties(device)
		gpu_name := sdl.GetStringProperty(props, sdl.PROP_GPU_DEVICE_NAME_STRING, "unknown GPU")
		fmt.println("benchmark viewport:", pixel_w, "x", pixel_h, "format:", format, "mode:", mode, "GPU:", gpu_name, "driver:", sdl.GetGPUDeviceDriver(device), "(GPU completion + present backpressure; not display Hz)")
		for scale in 0..<6 {
			if benchmark_counts[scale] != 120 {
				fmt.println("cell px:", benchmark_scales[scale], "incomplete:", benchmark_counts[scale], "of 120 measured frames")
				continue
			}
			values := benchmark_frames[scale][:]
			for i in 0..<len(values) { for j in i+1..<len(values) { if values[j] < values[i] { values[i], values[j] = values[j], values[i] } } }
			fmt.println("cell px:", benchmark_scales[scale], "visible cards:", u64(f64(pixel_w)*f64(pixel_h)/(benchmark_scales[scale]*benchmark_scales[scale])), "frames:", benchmark_counts[scale], "ms p50/p95/p99:", values[59], values[113], values[118])
		}
	}
}
