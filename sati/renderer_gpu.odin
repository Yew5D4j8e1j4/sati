#+private
#+feature using-stmt
package sati

// Extraction bridge: legacy field names are promoted from the explicit state
// parameter. Renderer repair can replace these routines without a global shim.
import CLAY "../clay"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import SDL "vendor:sdl3"
import SDL_IMG "vendor:sdl3/image"
import SDL_TTF "vendor:sdl3/ttf"

// The drawing backend. Coverage is computed per pixel from a signed distance
// field, so the geometry is a single quad per rectangle: four vertices,
// whatever the corner radius. The shader owns the anti-aliasing, and the same
// quad also carries gradients, shadows and border rings.
//
// Recompile shaders explicitly with ./build.sh --shaders.
//
// Clips and overlay tints travel with each instance, because a draw has one
// scissor and one set of bound textures for all of it.
//
// Text is drawn from a coverage atlas built at run time by SDL_ttf: each glyph
// is rasterised on first use, packed into one R8 page, and appended to the same
// instance buffer as the rectangles. A page is only overwritten when every
// glyph on it missed the current frame, so a frame never samples a reused
// texel (see atlas_add_glyph).
//
// Images keep a texture each, because the assets are photographs and an atlas
// would cost more memory than it saves. The fragment shader reaches all of them
// through one fixed sampler array and the instance carries the index. When the
// array fills, the next image starts a new draw without reordering Clay's list.
//
// Colour is linear from end to end: Clay's sRGB bytes are decoded on the CPU,
// images are sampled from sRGB textures, blending happens in an sRGB render
// target, and a final full-screen pass encodes the result for a UNORM
// swapchain, which SDL_GPU cannot request as sRGB.

// A half-open rectangle in device pixels: right and bottom are exclusive, so two
// clips that share an edge tile exactly rather than overlapping by a pixel. Clay
// reports scissors in layout units; gpu_collect_instances converts them once,
// which is what left and top are by the time an instance carries them.
ClipRect :: struct {
	left   : f32,
	top    : f32,
	right  : f32, // exclusive
	bottom : f32, // exclusive
}

// std140: three 16-byte vectors per node. Parent indices preserve every rounded
// ancestor; intersecting bounding rectangles alone would lose their corner arcs.
Gpu_Clip :: struct {
	bounds: SDL.FRect,
	radii:  [4]f32,
	link:   [4]u32,
}
#assert(size_of(Gpu_Clip) == 48)
#assert(UI_CLIP_CAPACITY * size_of(Gpu_Clip) <= 16384)


// One instance is one quad: a rounded rectangle, a glyph or a photograph. The
// vertex shader synthesises the quad from gl_VertexIndex, so this struct is
// bound as an instanced vertex buffer and every field is repeated for all four
// vertices of the instance.
//
// Field order and types must match the `layout(location = ...)` declarations in
// shaders/quad.vert. The pipeline derives each attribute offset from this
// struct, and the assertions below pin the total size, so a field that moves in
// one place and not the other fails to build rather than renders wrongly.
QuadInstance :: struct {
	bounds       : SDL.FRect,  // x, y, width, height in whole pixels
	radii        : [4]f32,     // top-left, top-right, bottom-right, bottom-left
	fill         : SDL.FColor, // straight (not premultiplied) alpha, 0..1
	border_color : SDL.FColor, // straight (not premultiplied) alpha, 0..1
	border_width : [4]f32,     // left, top, right, bottom in pixels
	uv_rect      : [4]f32,     // atlas cell, image rect, gradient direction or inset hole
	// The innermost enclosing clip, in absolute pixels, or the viewport when
	// nothing clips. Clay hands out scissors as commands inside the list, but a
	// draw has one scissor for all of it, so the clip
	// travels with the instance and the fragment shader discards outside it.
	clip         : ClipRect,
	kind         : u32,        // KIND_RECT, KIND_GLYPH, KIND_IMAGE, KIND_SHADOW or KIND_GRADIENT
	texture_slot : u32,        // index into the shader's sampler array
	// The active overlay tint, collapsed to the affine form rgb * scale + add.
	// Clay nests overlays around an element and its children, and two mixes do
	// not compose into one mix, but they do compose into this pair:
	// mix(mix(c, a, t1), b, t2) = c * (1-t1)(1-t2) + additive. Storing the pair
	// keeps the instance one vec4 and the shader one multiply-add.
	overlay      : [4]f32,     // add.r, add.g, add.b, scale
	// Shader input that is meaningless for most kinds. A shadow uses it as
	// sigma, then the width and height of the shape before the quad was dilated
	// to give the blur room: the shader needs the shape's centre and size, which
	// the dilated bounds no longer carry. The fourth slot is the inset flag,
	// because an inset shadow reads the same two numbers as a hole instead.
	effect       : [4]f32,     // shadow: sigma, shape width, shape height, inset
	rounded_clip : u32,        // index into the fragment uniform clip table
}

// The fragment shader branches on this. A rectangle, a glyph, an image, a shadow
// and a gradient differ only in where their colour and coverage come from, so all
// five share a pipeline and a draw.
KIND_RECT     :: 0
KIND_GLYPH    :: 1
KIND_IMAGE    :: 2
KIND_SHADOW   :: 3
KIND_GRADIENT :: 4

// The identity overlay: add zero, scale one. Every instance that is not inside
// an OVERLAY_COLOR_START carries this.
OVERLAY_NONE :: [4]f32{0, 0, 0, 1}

// Clay brackets an overlay element and all of its children, and an overlay
// element may contain another, so starts and ends nest like clips.
OVERLAY_STACK_DEPTH :: 16

// The shader declares a fixed sampler array, so the number of distinct
// textures in one draw is bounded. A batch holds whichever atlas pages and
// images the frame touched, in first-use order; when the array fills, the next
// new texture starts a new draw rather than reordering Clay's list.
SAMPLER_SLOT_CAPACITY :: 16

// Pool capacity is independent of the shader's per-draw binding limit. Handles
// remain stable because the pool never moves, even when the frame changes batch.
GPU_IMAGE_CAPACITY :: 128
#assert(GPU_IMAGE_CAPACITY > 0)

// A reloadable image remembers where it came from so that a lost device can be
// rebuilt without the layout handing its handles back. One byte per character
// plus the terminating zero.
IMAGE_PATH_MAX :: 256

QUAD_VERTEX_COUNT   :: 4
QUAD_INSTANCE_BYTES :: 156
QUAD_VECTOR_BYTES   :: 16

#assert(size_of(QuadInstance) == QUAD_INSTANCE_BYTES)
#assert(size_of(SDL.FRect) == QUAD_VECTOR_BYTES)
#assert(size_of(SDL.FColor) == QUAD_VECTOR_BYTES)
#assert(size_of(ClipRect) == QUAD_VECTOR_BYTES)
#assert(offset_of(QuadInstance, uv_rect) == 80)
#assert(offset_of(QuadInstance, clip) == 96)
#assert(offset_of(QuadInstance, effect) == 136)
#assert(offset_of(QuadInstance, kind) == 112)
#assert(offset_of(QuadInstance, texture_slot) == 116)
#assert(offset_of(QuadInstance, overlay) == 120)
#assert(offset_of(QuadInstance, rounded_clip) == 152)

GPU_INSTANCE_BUFFER_SLOT    :: 0
GPU_VIEWPORT_UNIFORM_SLOT   :: 0
// Fragment samplers are set 2, and the array's first binding is slot 0. The
// name says fragment rather than atlas because pages and photographs now share
// the same array.
GPU_TEXTURE_SAMPLER_SLOT    :: 0
// Fixed at startup like everything else here. A frame that needs more
// instances than this is a layout bug, not a reason to allocate mid-frame.
QUAD_INSTANCE_CAPACITY   :: 2048
QUAD_VERTEX_BUFFER_BYTES :: u32(QUAD_INSTANCE_CAPACITY * QUAD_INSTANCE_BYTES)

// A batch is split only when a new texture arrives and all sixteen slots are
// taken, so every completed batch holds at least sixteen instances. Ceiling
// division bounds the batch metadata even in the worst case, where every
// instance references a different texture.
GPU_BATCH_CAPACITY :: (QUAD_INSTANCE_CAPACITY + SAMPLER_SLOT_CAPACITY - 1) /
                     SAMPLER_SLOT_CAPACITY
#assert(GPU_BATCH_CAPACITY * SAMPLER_SLOT_CAPACITY >= QUAD_INSTANCE_CAPACITY)

GpuBatch :: struct {
	first_instance : u32,
	instance_count : u32,
	textures       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUTexture,
	// Glyph pages need NEAREST and photographs need LINEAR, so a slot carries
	// its sampler rather than the draw assuming one for all sixteen.
	samplers       : [SAMPLER_SLOT_CAPACITY]^SDL.GPUSampler,
	texture_count  : u32,
}

// Glyph atlas. One R8 page holds the coverage of every glyph drawn so far;
// colour comes from the text command, so a glyph is rasterised once and reused
// for every foreground colour and every position.
ATLAS_SIZE :: 1024

// Four pages, 4 MiB of CPU pixels and 4 MiB of texture. A page is only
// overwritten when all of its glyphs missed the current frame, so eviction
// cannot change a texel under a quad that was already appended.
ATLAS_PAGE_CAPACITY :: 4

// One texel of gap between glyphs. With NEAREST sampling and pixel-aligned
// quads the gap is never read; it exists so that a rounding mistake bleeds the
// neighbouring glyph's empty edge rather than its body.
ATLAS_GAP_PX :: 1

// Total glyph cache entries across all pages. Eviction frees entries, so this
// is a ceiling on resident glyphs, not on the text a program may draw.
GLYPH_CAPACITY :: 512
GLYPH_HASH_CAPACITY :: 1024 // Power of two; <= 50% load factor.

// TTF_RenderGlyph_Blended produces ARGB8888. On a little-endian host the bytes
// in memory are B, G, R, A, so coverage is the fourth one.
ARGB8888_ALPHA_BYTE_OFFSET :: 3
ARGB8888_BYTES_PER_PIXEL   :: 4

#assert(ARGB8888_ALPHA_BYTE_OFFSET < ARGB8888_BYTES_PER_PIXEL)
#assert(ATLAS_PAGE_CAPACITY > 0)
#assert(GLYPH_CAPACITY >= ATLAS_PAGE_CAPACITY)
#assert(GLYPH_HASH_CAPACITY >= GLYPH_CAPACITY * 2)

Glyph :: struct {
	// The registry handle, not a font pointer: handles are never reused, so a
	// face destroyed and replaced at the same address cannot serve stale glyphs.
	font           : Font,
	char           : u32,
	pixel_size     : u16,
	x              : u16, // page rectangle, in texels
	y              : u16,
	width          : u16,
	height         : u16,
	page           : u8,
	// The frame that last drew this glyph. A page may only be reused when
	// every glyph on it is older than the frame being built.
	last_used_frame: u32,
	// Offset from the pen origin to the bitmap's top-left, in pixels, with +y
	// down. SDL_ttf reports metrics as y-up from the baseline, so the vertical
	// offset is the negated top of the ink, not its base.
	offset_x       : f32,
	offset_y       : f32,
	advance        : f32,
}

AtlasPage :: struct {
	// The CPU copy is the source of truth: glyphs are packed here and uploaded
	// when something was added. It is never read by the GPU directly.
	pixels          : [ATLAS_SIZE * ATLAS_SIZE]u8,
	cursor_x        : int,
	cursor_y        : int,
	shelf_height    : int,
	used_height     : int,
	dirty           : bool,
	glyph_count     : int,
	last_used_frame : u32,
	texture         : ^SDL.GPUTexture,
}

GlyphAtlas :: struct {
	pages       : [ATLAS_PAGE_CAPACITY]AtlasPage,
	glyphs      : [GLYPH_CAPACITY]Glyph,
	// Open addressing: zero is empty, otherwise glyph index + 1.
	glyph_hash  : [GLYPH_HASH_CAPACITY]int,
	glyph_count : int,
	frame       : u32,
	sampler     : ^SDL.GPUSampler,
	transfer    : ^SDL.GPUTransferBuffer,
}


// Images ---------------------------------------------------------------------
//
// One GPU texture per image. Clay hands back the raw pointer it was given, so
// the address of an entry here is the handle the layout stores; neither the
// layout nor Clay needs to know which backend turns it into pixels.
GpuImage :: struct {
	texture     : ^SDL.GPUTexture,
	width       : u32,
	height      : u32,
	// The file the texture came from, so device recovery can rebuild it while
	// the layout keeps holding the address of this entry. Zero means no file.
	path        : [IMAGE_PATH_MAX]u8,
	path_length : int,
}


// RGBA32 and R8G8B8A8_UNORM both store four bytes per pixel, in that order.
IMAGE_BYTES_PER_PIXEL :: 4

// Red, green and blue are sRGB-encoded; the fourth byte is alpha, which is
// plain coverage and therefore already linear.
IMAGE_ALPHA_CHANNEL :: IMAGE_BYTES_PER_PIXEL - 1

// A linear-light value held as a 16-bit fraction: 0 is black, 65535 is white.
// 16 bits is a finer grid than the 256 byte codes it encodes to, so the
// re-encode lands within one code of the exact sRGB function.
LINEAR_FRACTION_MAX :: 65535


// Every image texture is sRGB, so a sample decodes to linear automatically and
// the mip chain is filtered in the same space the render target blends in.
IMAGE_TEXTURE_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

// The scene is drawn here, not into the swapchain, because SDL_GPU cannot
// request an sRGB swapchain. Blending into this attachment happens in linear
// light; the present pass encodes the result for the UNORM swapchain.
SCENE_COLOR_FORMAT :: SDL.GPUTextureFormat.R8G8B8A8_UNORM_SRGB

// Embedded at compile time, so the binary does not depend on the working
// directory or on the shaders being shipped beside it.
quad_vertex_spirv    :: #load("../shaders/quad.vert.spv")
quad_fragment_spirv  :: #load("../shaders/quad.frag.spv")
present_vertex_spirv :: #load("../shaders/present.vert.spv")
present_fragment_spirv :: #load("../shaders/present.frag.spv")

// The three vertices of a full-screen triangle. Two form the quad, the third
// covers the second triangle without an index buffer, and the shader derives
// positions from gl_VertexIndex, so there is no vertex buffer at all.
PRESENT_VERTEX_COUNT :: 3

GPURenderer :: struct {
	window             : ^SDL.Window,
	device             : ^SDL.GPUDevice,
	swapchain_format   : SDL.GPUTextureFormat,
	pipeline           : ^SDL.GPUGraphicsPipeline,
	present_pipeline   : ^SDL.GPUGraphicsPipeline,
	present_sampler    : ^SDL.GPUSampler,
	vertex_buffer      : ^SDL.GPUBuffer,
	transfer_buffer    : ^SDL.GPUTransferBuffer,
	image_sampler      : ^SDL.GPUSampler,
	// The offscreen target follows the swapchain size, so it is recreated when
	// the window is resized. Between resizes it is one texture and one pass.
	offscreen_texture  : ^SDL.GPUTexture,
	offscreen_width    : u32,
	offscreen_height   : u32,
	instances          : [QUAD_INSTANCE_CAPACITY]QuadInstance,
	batches            : [GPU_BATCH_CAPACITY]GpuBatch,
	batch_count        : u32,
	// Set when the driver reports a failure that only a new device can fix.
	// gpu_render rebuilds everything on the next frame and does not draw
	// anything this one.
	device_lost        : bool,
}


// A rebuild that fails is retried on a timer, not every frame: creating a
// device is expensive and logs on failure. Between attempts there is nothing to
// present and no vsync to pace the loop, so gpu_render sleeps a frame instead.
GPU_RECOVERY_RETRY_MS :: 1000
GPU_RECOVERY_IDLE_MS  :: 16

// The sRGB transfer function, decoded. Both the table below and a float clear
// colour go through this, so there is one definition of the curve.
srgb_to_linear_f32 :: proc(encoded: f32) -> f32 {
	if encoded <= 0.04045 {
		return encoded / 12.92
	}
	return math.pow((encoded + 0.055) / 1.055, 2.4)
}

// Fills the sRGB lookup tables once. The transfer function is the IEC 61966-2-1
// pair, whose linear toe and power curve meet at 0.04045 encoded, 0.0031308
// linear:
//
//     linear  = encoded <= 0.04045   ? encoded / 12.92
//                                    : ((encoded + 0.055) / 1.055)^2.4
//     encoded = linear  <= 0.0031308 ? linear * 12.92
//                                    : 1.055 * linear^(1/2.4) - 0.055
//
// Decoding a channel has only 256 possible inputs, so that table is exact.
// Encoding a 16-bit linear fraction is also a table because the mip filter
// walks millions of texels per level and a pow on each would dominate startup.
// The 65536-entry grid is finer than the byte-per-channel output, so the result
// can differ from the exact function by at most one code.
gpu_build_color_tables :: proc(using ui: ^State) {
	for code in 0 ..= 255 {
		linear := srgb_to_linear_f32(f32(code) / 255.0)
		srgb_byte_to_linear[code] = u16(math.round(linear * LINEAR_FRACTION_MAX))
	}

	for fraction in 0 ..= LINEAR_FRACTION_MAX {
		linear := f32(fraction) / LINEAR_FRACTION_MAX
		encoded := f32(0)
		if linear <= 0.0031308 {
			encoded = linear * 12.92
		} else {
			encoded = 1.055 * math.pow(linear, 1.0 / 2.4) - 0.055
		}
		linear_to_srgb_byte[fraction] = u8(clamp(math.round(encoded * 255.0), 0, 255))
	}

	// Both ends of the range are pinned: a decode that never reaches 65535
	// would store white as grey, and an encode that never reaches 255 would
	// do the same on the way back out.
	assert(srgb_byte_to_linear[0] == 0, "sRGB table: code 0 must decode to black")
	assert(
		srgb_byte_to_linear[255] == LINEAR_FRACTION_MAX,
		"sRGB table: code 255 must decode to white",
	)
	assert(linear_to_srgb_byte[0] == 0, "sRGB table: black must encode to code 0")
	assert(
		linear_to_srgb_byte[LINEAR_FRACTION_MAX] == 255,
		"sRGB table: white must encode to code 255",
	)
}

// Creates the device and claims the window. The same sequence serves the first
// initialisation and a rebuild after the device is lost, so a recovery cannot
// drift from the path that is known to work.
gpu_create_device :: proc(using ui: ^State, window: ^SDL.Window) -> bool {
	assert(window != nil, "gpu_create_device: window must not be nil")

	// SPIR-V is the only shader format available to the Vulkan backend. Asking
	// for it directly means a driver without Vulkan fails here, with a message,
	// instead of failing inside CreateGPUShader.
	shader_formats : SDL.GPUShaderFormat = {.SPIRV}
	if !SDL.GPUSupportsShaderFormats(shader_formats, nil) {
		log_error(
			"SDL_GPU: no driver can run SPIR-V shaders",
			sdl_error(),
			"the Vulkan backend needs Vulkan 1.0 and a working ICD",
		)
		return false
	}

	gpu.device = SDL.CreateGPUDevice(shader_formats, ODIN_DEBUG, nil)
	if gpu.device == nil {
		log_error(
			"SDL_GPU: failed to create the GPU device",
			sdl_error(),
			"a driver was chosen but the device failed; SDL_GPU_DRIVER=vulkan may change it",
		)
		return false
	}

	if !SDL.ClaimWindowForGPUDevice(gpu.device, window) {
		log_error(
			"SDL_GPU: failed to claim the window for the device",
			sdl_error(),
			"SDL_GPU cannot claim SDL_WINDOW_TRANSPARENT; leave that flag out of window_flags",
		)
		SDL.DestroyGPUDevice(gpu.device)
		gpu.device = nil
		return false
	}
	return true
}

gpu_init :: proc(using ui: ^State, window: ^SDL.Window) -> bool {
	assert(window != nil, "gpu_init: window must not be nil")
	gpu.window = window

	if !gpu_create_device(ui, window) {
		return false
	}

	// The mip builder decodes and re-encodes sRGB, which needs the tables built
	// before the first image is loaded.
	gpu_build_color_tables(ui)

	// The swapchain format is needed by the present pipeline, and the scene
	// pipeline targets the offscreen sRGB texture instead of the swapchain.
	gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(gpu.device, window)
	gpu.device_lost = false

	if !gpu_create_pipeline(ui) || !gpu_create_present_pipeline(ui) ||
	   !gpu_create_buffers(ui) || !gpu_create_atlas(ui) || !gpu_create_image_sampler(ui) {
		gpu_shutdown(ui)
		return false
	}

	fmt.eprintln(
		"SDL_GPU:", SDL.GetGPUDeviceDriver(gpu.device),
		"| device:", SDL.GetStringProperty(
			SDL.GetGPUDeviceProperties(gpu.device), SDL.PROP_GPU_DEVICE_NAME_STRING, "unknown",
		),
		"| swapchain:", gpu.swapchain_format,
		"| blending: linear, scene target R8G8B8A8_UNORM_SRGB",
	)
	return true
}

// A lost device cannot be repaired in place: every GPU object belongs to it.
// Everything that is not GPU state (the layout, glyph rectangles, atlas pixels,
// image paths) survives, so the frame after a rebuild draws the same UI.
gpu_recover_device :: proc(using ui: ^State) -> bool {
	assert(gpu.device_lost, "gpu_recover_device: called without a lost device")
	window := gpu.window
	gpu_release_device(ui, false)
	gpu.window = window
	// gpu_release_device clears the whole struct, the lost flag included. A failed
	// rebuild has to leave the flag set, or the next frame sees a nil device that
	// is not marked lost and nothing ever retries.
	gpu.device_lost = true

	if !gpu_create_device(ui, window) {
		return false
	}
	gpu.swapchain_format = SDL.GetGPUSwapchainTextureFormat(gpu.device, window)
	if !gpu_create_pipeline(ui) || !gpu_create_present_pipeline(ui) ||
	   !gpu_create_buffers(ui) || !gpu_create_atlas(ui) || !gpu_create_image_sampler(ui) {
		gpu_release_device(ui, false)
		gpu.device_lost = true
		return false
	}

	// The CPU copies survived, so the pages only need to be sent again.
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if atlas.pages[page].used_height > 0 {
			atlas.pages[page].dirty = true
		}
	}
	gpu_reload_images(ui)

	gpu.device_lost = false
	log_note("SDL_GPU: device rebuilt,", image_count, "image(s) reloaded")
	return true
}

// Releases the device and every resource owned by it. The window handle and
// the image pool survive: the pool's addresses are the handles the layout
// holds, and its paths are what let recovery rebuild the textures. Called with
// wait_for_idle = false after a lost device, where waiting may never return.
gpu_release_device :: proc(using ui: ^State, wait_for_idle: bool) {
	if gpu.device == nil {
		return
	}

	// Idle first: the buffers may still be read by a command buffer in flight.
	if wait_for_idle {
		if !SDL.WaitForGPUIdle(gpu.device) {
			log_warning(
				"SDL_GPU: the device did not go idle before shutdown",
				sdl_error(),
				"resources are released anyway; the driver may report in-flight use",
			)
		}
	}

	if gpu.vertex_buffer != nil {
		SDL.ReleaseGPUBuffer(gpu.device, gpu.vertex_buffer)
	}
	if gpu.transfer_buffer != nil {
		SDL.ReleaseGPUTransferBuffer(gpu.device, gpu.transfer_buffer)
	}
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if atlas.pages[page].texture != nil {
			SDL.ReleaseGPUTexture(gpu.device, atlas.pages[page].texture)
		}
	}
	if atlas.sampler != nil {
		SDL.ReleaseGPUSampler(gpu.device, atlas.sampler)
	}
	if atlas.transfer != nil {
		SDL.ReleaseGPUTransferBuffer(gpu.device, atlas.transfer)
	}
	for i in 0 ..< GPU_IMAGE_CAPACITY {
		if image_pool[i].texture != nil {
			SDL.ReleaseGPUTexture(gpu.device, image_pool[i].texture)
			image_pool[i].texture = nil
		}
	}
	if gpu.image_sampler != nil {
		SDL.ReleaseGPUSampler(gpu.device, gpu.image_sampler)
	}
	if gpu.present_sampler != nil {
		SDL.ReleaseGPUSampler(gpu.device, gpu.present_sampler)
	}
	if gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(gpu.device, gpu.offscreen_texture)
	}
	if gpu.pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(gpu.device, gpu.pipeline)
	}
	if gpu.present_pipeline != nil {
		SDL.ReleaseGPUGraphicsPipeline(gpu.device, gpu.present_pipeline)
	}
	if gpu.window != nil {
		SDL.ReleaseWindowFromGPUDevice(gpu.device, gpu.window)
	}
	SDL.DestroyGPUDevice(gpu.device)

	window := gpu.window
	gpu = {}
	gpu.window = window
	// The glyph rectangles and page pixels are CPU state and stay valid.
	atlas.sampler = nil
	atlas.transfer = nil
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		atlas.pages[page].texture = nil
	}
}

gpu_shutdown :: proc(using ui: ^State) {
	gpu_release_device(ui, true)
	gpu = {}
	atlas = {}
	image_count = 0
}

gpu_create_pipeline :: proc(using ui: ^State) -> bool {
	vertex_shader := SDL.CreateGPUShader(gpu.device, {
		code_size           = uint(len(quad_vertex_spirv)),
		code                = raw_data(quad_vertex_spirv),
		entrypoint          = "main",
		format              = {.SPIRV},
		stage               = .VERTEX,
		num_uniform_buffers = 1, // set 1, binding 0: the viewport size
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the vertex shader",
			sdl_error(),
			"shaders/quad.vert.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(gpu.device, {
		code_size    = uint(len(quad_fragment_spirv)),
		code         = raw_data(quad_fragment_spirv),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = SAMPLER_SLOT_CAPACITY, // set 2, binding 0: one array of pages and images
		num_uniform_buffers = 1, // set 3, binding 0: the clip ancestry table
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the fragment shader",
			sdl_error(),
			"shaders/quad.frag.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(gpu.device, fragment_shader)

	// One instanced buffer, nine vec4 attributes and two uints. The vertex
	// shader never reads a per-vertex attribute, which is why there is no second
	// buffer and no index buffer.
	instance_buffer_description := SDL.GPUVertexBufferDescription{
		slot               = GPU_INSTANCE_BUFFER_SLOT,
		pitch              = u32(size_of(QuadInstance)),
		input_rate         = .INSTANCE,
		instance_step_rate = 0,
	}
	vertex_attributes := [12]SDL.GPUVertexAttribute{
		gpu_instance_attribute(0, .FLOAT4, offset_of(QuadInstance, bounds)),
		gpu_instance_attribute(1, .FLOAT4, offset_of(QuadInstance, radii)),
		gpu_instance_attribute(2, .FLOAT4, offset_of(QuadInstance, fill)),
		gpu_instance_attribute(3, .FLOAT4, offset_of(QuadInstance, border_color)),
		gpu_instance_attribute(4, .FLOAT4, offset_of(QuadInstance, border_width)),
		gpu_instance_attribute(5, .FLOAT4, offset_of(QuadInstance, uv_rect)),
		gpu_instance_attribute(6, .FLOAT4, offset_of(QuadInstance, clip)),
		gpu_instance_attribute(7, .UINT, offset_of(QuadInstance, kind)),
		gpu_instance_attribute(8, .UINT, offset_of(QuadInstance, texture_slot)),
		gpu_instance_attribute(9, .FLOAT4, offset_of(QuadInstance, overlay)),
		gpu_instance_attribute(10, .FLOAT4, offset_of(QuadInstance, effect)),
		gpu_instance_attribute(11, .UINT, offset_of(QuadInstance, rounded_clip)),
	}

	// Premultiplied alpha. The fragment shader writes colour already multiplied
	// by coverage, so the blend must not multiply by alpha a second time.
	blend_state := SDL.GPUColorTargetBlendState{
		src_color_blendfactor = .ONE,
		dst_color_blendfactor = .ONE_MINUS_SRC_ALPHA,
		color_blend_op        = .ADD,
		src_alpha_blendfactor = .ONE,
		dst_alpha_blendfactor = .ONE_MINUS_SRC_ALPHA,
		alpha_blend_op        = .ADD,
		enable_blend          = true,
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = SCENE_COLOR_FORMAT,
		blend_state = blend_state,
	}

	gpu.pipeline = SDL.CreateGPUGraphicsPipeline(gpu.device, {
		vertex_shader   = vertex_shader,
		fragment_shader = fragment_shader,
		vertex_input_state = {
			vertex_buffer_descriptions = &instance_buffer_description,
			num_vertex_buffers         = 1,
			vertex_attributes          = &vertex_attributes[0],
			num_vertex_attributes      = u32(len(vertex_attributes)),
		},
		// A strip, not a list: the four corners of one instance form two
		// triangles without an index buffer.
		primitive_type = .TRIANGLESTRIP,
		rasterizer_state = {
			fill_mode         = .FILL,
			cull_mode         = .NONE,
			front_face        = .CLOCKWISE,
			enable_depth_clip = true,
		},
		multisample_state = {sample_count = ._1},
		target_info = {
			color_target_descriptions = &color_target,
			num_color_targets         = 1,
		},
	})
	if gpu.pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the graphics pipeline",
			sdl_error(),
			"the instance attributes or resource counts disagree with shaders/quad.*",
		)
		return false
	}
	return true
}

// The present pass is deliberately trivial: one full-screen triangle, one
// texture, no blending, no vertex buffer. Its job is only to encode linear
// colour for a swapchain that cannot be asked for an sRGB format.
gpu_create_present_pipeline :: proc(using ui: ^State) -> bool {
	vertex_shader := SDL.CreateGPUShader(gpu.device, {
		code_size  = uint(len(present_vertex_spirv)),
		code       = raw_data(present_vertex_spirv),
		entrypoint = "main",
		format     = {.SPIRV},
		stage      = .VERTEX,
	})
	if vertex_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present vertex shader",
			sdl_error(),
			"shaders/present.vert.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(gpu.device, vertex_shader)

	fragment_shader := SDL.CreateGPUShader(gpu.device, {
		code_size    = uint(len(present_fragment_spirv)),
		code         = raw_data(present_fragment_spirv),
		entrypoint   = "main",
		format       = {.SPIRV},
		stage        = .FRAGMENT,
		num_samplers = 1, // set 2, binding 0: the scene texture
	})
	if fragment_shader == nil {
		log_error(
			"SDL_GPU: failed to create the present fragment shader",
			sdl_error(),
			"shaders/present.frag.spv is stale or not SPIR-V; run ./build.sh",
		)
		return false
	}
	defer SDL.ReleaseGPUShader(gpu.device, fragment_shader)

	gpu.present_sampler = SDL.CreateGPUSampler(gpu.device, {
		min_filter     = .NEAREST,
		mag_filter     = .NEAREST,
		mipmap_mode    = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		max_lod        = 0,
	})
	if gpu.present_sampler == nil {
		log_error(
			"SDL_GPU: failed to create the present sampler",
			sdl_error(),
			"the scene texture and the swapchain are the same size, so NEAREST is exact",
		)
		return false
	}

	color_target := SDL.GPUColorTargetDescription{
		format      = gpu.swapchain_format,
		blend_state = {}, // the present pass overwrites every pixel
	}

	gpu.present_pipeline = SDL.CreateGPUGraphicsPipeline(gpu.device, {
		vertex_shader   = vertex_shader,
		fragment_shader = fragment_shader,
		primitive_type  = .TRIANGLELIST,
		rasterizer_state = {
			fill_mode         = .FILL,
			cull_mode         = .NONE,
			front_face        = .CLOCKWISE,
			enable_depth_clip = true,
		},
		multisample_state = {sample_count = ._1},
		target_info = {
			color_target_descriptions = &color_target,
			num_color_targets         = 1,
		},
	})
	if gpu.present_pipeline == nil {
		log_error(
			"SDL_GPU: failed to create the present pipeline",
			sdl_error(),
			"the swapchain format may not be renderable with this sampler count",
		)
		return false
	}
	return true
}

gpu_instance_attribute :: proc(
	location: u32,
	format: SDL.GPUVertexElementFormat,
	offset: uintptr,
) -> SDL.GPUVertexAttribute {
	return {
		location    = location,
		buffer_slot = GPU_INSTANCE_BUFFER_SLOT,
		format      = format,
		offset      = u32(offset),
	}
}

gpu_create_buffers :: proc(using ui: ^State) -> bool {
	gpu.vertex_buffer = SDL.CreateGPUBuffer(gpu.device, {
		usage = {.VERTEX},
		size  = QUAD_VERTEX_BUFFER_BYTES,
	})
	if gpu.vertex_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance vertex buffer",
			sdl_error(),
			fmt.tprintf("QUAD_INSTANCE_CAPACITY reserves %v bytes", QUAD_VERTEX_BUFFER_BYTES),
		)
		return false
	}

	gpu.transfer_buffer = SDL.CreateGPUTransferBuffer(gpu.device, {
		usage = .UPLOAD,
		size  = QUAD_VERTEX_BUFFER_BYTES,
	})
	if gpu.transfer_buffer == nil {
		log_error(
			"SDL_GPU: failed to create the instance upload buffer",
			sdl_error(),
			fmt.tprintf("QUAD_INSTANCE_CAPACITY reserves %v bytes", QUAD_VERTEX_BUFFER_BYTES),
		)
		return false
	}
	return true
}

// Draws one frame: translate the Clay command list into instances, upload any
// glyph that was rasterised for the first time, then clear and draw in a single
// render pass. Everything the CPU does per frame is one memcpy of at most
// QUAD_VERTEX_BUFFER_BYTES, plus the atlas rows when new glyphs appeared.
gpu_render :: proc(
	using ui: ^State,
	render_commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	clear_color: SDL.FColor,
	scale: f32,
) {
	assert(scale > 0, "gpu_render: scale must be positive")

	// A device that failed on an earlier frame is rebuilt before anything is
	// recorded, so a driver reset costs one blank frame, not the session. A
	// rebuild that fails keeps the device lost and is retried on a timer.
	if gpu.device_lost {
		if SDL.GetTicks() < gpu_recovery_not_before {
			SDL.Delay(GPU_RECOVERY_IDLE_MS)
			return
		}
		if !gpu_recover_device(ui) {
			gpu_recovery_not_before = SDL.GetTicks() + GPU_RECOVERY_RETRY_MS
			log_warning(
				"SDL_GPU: the device could not be rebuilt",
				"nothing is drawn until a rebuild succeeds",
				fmt.tprintf("it is retried every %d ms; the errors above say what failed",
					GPU_RECOVERY_RETRY_MS),
			)
			return
		}
	}
	assert(gpu.device != nil, "gpu_render: gpu_init must succeed first")

	// Every glyph look-up stamps this frame on the glyph and its page. It is
	// what lets atlas_add_glyph decide that a page is safe to overwrite.
	atlas.frame += 1

	// Collection is deferred until the swapchain size is known: every instance
	// carries the clip it falls inside, and the outermost clip is the
	// swapchain. Layout is in points, so collection also converts to device
	// pixels with `scale`.
	command_buffer := SDL.AcquireGPUCommandBuffer(gpu.device)
	if command_buffer == nil {
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to acquire a command buffer",
			"the device is lost; it is rebuilt before the next frame",
		)
		return
	}

	swapchain_texture : ^SDL.GPUTexture
	width, height : u32
	if !SDL.AcquireGPUSwapchainTexture(
		command_buffer,
		gpu.window,
		&swapchain_texture,
		&width,
		&height,
	) {
		_ = SDL.SubmitGPUCommandBuffer(command_buffer)
		// A minimised window has no swapchain, and that is not a lost device.
		if .MINIMIZED in SDL.GetWindowFlags(gpu.window) {
			return
		}
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to acquire the swapchain texture",
			"the window or the device is unusable; the device is rebuilt next frame",
		)
		return
	}

	// A minimised window has no drawable texture. The command buffer still has
	// to be submitted rather than dropped.
	if swapchain_texture == nil {
		_ = SDL.SubmitGPUCommandBuffer(command_buffer)
		return
	}

	gpu.batch_count = 0
	gpu_begin_batch(ui, 0)
	viewport := ClipRect{left = 0, top = 0, right = f32(width), bottom = f32(height)}
	instance_count := gpu_collect_instances(ui, render_commands, viewport, scale)
	gpu_render_target(ui, command_buffer, swapchain_texture, width, height,
		instance_count, clear_color)

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to submit the command buffer",
			"the device is in an error state; it is rebuilt before the next frame",
		)
	}
}

gpu_render_target :: proc(
	using ui: ^State,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
	width, height: u32,
	instance_count: int,
	clear_color: SDL.FColor,
) {
	assert(command_buffer != nil, "gpu_render_target: command buffer must not be nil")
	assert(swapchain_texture != nil, "gpu_render_target: target must not be nil")

	gpu_upload_frame(ui, command_buffer, instance_count)
	if !gpu_ensure_offscreen(ui, width, height) {
		gpu_mark_device_lost(ui,
			"SDL_GPU: failed to create the offscreen scene target",
			"linear blending needs an sRGB attachment; the frame is dropped",
		)
		return
	}

	if instance_count > 0 {
		// The vertex shader divides by the viewport, so it has to be told the
		// target size, which may differ from the window size on a scalable
		// display.
		viewport_size := [2]f32{f32(width), f32(height)}
		SDL.PushGPUVertexUniformData(
			command_buffer,
			GPU_VIEWPORT_UNIFORM_SLOT,
			&viewport_size,
			u32(size_of(viewport_size)),
		)
		SDL.PushGPUFragmentUniformData(command_buffer, 0, &gpu_clips, u32(size_of(gpu_clips)))
	}

	gpu_draw_scene(ui, command_buffer, instance_count, clear_color)
	gpu_present_scene(ui, command_buffer, swapchain_texture)
}

// One copy pass for both uploads. They touch different resources, but a copy
// pass is not re-entrant, so the pass has to be shared.
gpu_upload_frame :: proc(using ui: ^State, command_buffer: ^SDL.GPUCommandBuffer,
	instance_count: int) {
	if instance_count == 0 && !atlas_has_pending_upload(ui) {
		return
	}
	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	atlas_upload(ui, copy_pass)
	if instance_count > 0 {
		assert(instance_count > 0, "gpu_upload_frame: nothing to upload")
		assert(instance_count <= QUAD_INSTANCE_CAPACITY, "gpu_upload_frame: capacity exceeded")

		size := u32(instance_count * QUAD_INSTANCE_BYTES)

		mapped := SDL.MapGPUTransferBuffer(gpu.device, gpu.transfer_buffer, true)
		assert(mapped != nil, "gpu_upload_frame: failed to map transfer buffer")
		mem.copy(mapped, raw_data(gpu.instances[:]), int(size))
		SDL.UnmapGPUTransferBuffer(gpu.device, gpu.transfer_buffer)

		// cycle = true: the driver cycles the buffer instead of waiting for the
		// previous frame to finish reading it.
		SDL.UploadToGPUBuffer(
			copy_pass,
			{transfer_buffer = gpu.transfer_buffer, offset = 0},
			{buffer = gpu.vertex_buffer, offset = 0, size = size},
			true,
		)
	}
	SDL.EndGPUCopyPass(copy_pass)
}

// The scene pass blends in linear light because the attachment is sRGB: a
// shader writes a linear value and the hardware encodes it on store, so two
// overlapping translucent layers average the way light does, not the way
// gamma-encoded bytes do.
gpu_draw_scene :: proc(
	using ui: ^State,
	command_buffer: ^SDL.GPUCommandBuffer,
	instance_count: int,
	clear_color: SDL.FColor,
) {
	assert(gpu.offscreen_texture != nil, "gpu_draw_scene: no offscreen target")
	color_target := SDL.GPUColorTargetInfo{
		texture     = gpu.offscreen_texture,
		clear_color = fcolor_to_linear(clear_color),
		load_op     = .CLEAR,
		store_op    = .STORE,
		// cycle = false: the present pass samples what this pass stored.
		cycle       = false,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	assert(render_pass != nil, "gpu_draw_scene: BeginGPURenderPass returned nil")

	if instance_count > 0 {
		SDL.BindGPUGraphicsPipeline(render_pass, gpu.pipeline)
		for index in 0 ..< gpu.batch_count {
			gpu_draw_batch(ui, render_pass, &gpu.batches[index])
		}
	}
	SDL.EndGPURenderPass(render_pass)
}

// Samples the linear scene texture and writes an sRGB-encoded pixel to the
// UNORM swapchain. The target and the swapchain are the same size, so NEAREST
// is exact and no filtering can soften an edge that was just drawn.
gpu_present_scene :: proc(
	using ui: ^State,
	command_buffer: ^SDL.GPUCommandBuffer,
	swapchain_texture: ^SDL.GPUTexture,
) {
	assert(gpu.offscreen_texture != nil, "gpu_present_scene: no offscreen texture")
	color_target := SDL.GPUColorTargetInfo{
		texture     = swapchain_texture,
		clear_color = {0, 0, 0, 1},
		load_op     = .CLEAR,
		store_op    = .STORE,
		cycle       = true,
	}
	render_pass := SDL.BeginGPURenderPass(command_buffer, &color_target, 1, nil)
	assert(render_pass != nil, "gpu_present_scene: BeginGPURenderPass returned nil")

	SDL.BindGPUGraphicsPipeline(render_pass, gpu.present_pipeline)
	binding := SDL.GPUTextureSamplerBinding{
		texture = gpu.offscreen_texture,
		sampler = gpu.present_sampler,
	}
	SDL.BindGPUFragmentSamplers(render_pass, 0, &binding, 1)
	SDL.DrawGPUPrimitives(render_pass, PRESENT_VERTEX_COUNT, 1, 0, 0)
	SDL.EndGPURenderPass(render_pass)
}

// The offscreen target has to match the swapchain pixel for pixel, so it is
// recreated when the window changes size. Static allocation is the rule at
// startup; a resized drawable is the one resource whose size the app cannot
// choose in advance.
gpu_ensure_offscreen :: proc(using ui: ^State, width, height: u32) -> bool {
	assert(width > 0, "gpu_ensure_offscreen: width must be positive")
	assert(height > 0, "gpu_ensure_offscreen: height must be positive")
	if gpu.offscreen_texture != nil && gpu.offscreen_width == width &&
	   gpu.offscreen_height == height {
		return true
	}

	if gpu.offscreen_texture != nil {
		SDL.ReleaseGPUTexture(gpu.device, gpu.offscreen_texture)
		gpu.offscreen_texture = nil
	}
	gpu.offscreen_width = 0
	gpu.offscreen_height = 0

	texture := SDL.CreateGPUTexture(gpu.device, {
		type                 = .D2,
		format               = SCENE_COLOR_FORMAT,
		usage                = {.COLOR_TARGET, .SAMPLER},
		width                = width,
		height               = height,
		layer_count_or_depth = 1,
		num_levels           = 1,
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to allocate a %dx%d scene texture", width, height),
			sdl_error(),
			"R8G8B8A8_UNORM_SRGB as a render target and sampler is core Vulkan support",
		)
		return false
	}
	gpu.offscreen_texture = texture
	gpu.offscreen_width = width
	gpu.offscreen_height = height
	return true
}

// Records one log line when a device is lost, and sets the flag that makes the
// next frame rebuild it. Repeated failures on the same lost device stay quiet.
gpu_mark_device_lost :: proc(using ui: ^State, operation: string, help: string) {
	assert(len(operation) > 0, "gpu_mark_device_lost: operation must not be empty")
	gpu.device_lost = true
	cause := sdl_error()
	if .Device_Lost in warnings {
		return
	}
	warnings += {.Device_Lost}
	log_error(operation, cause, help)
}

gpu_draw_batch :: proc(using ui: ^State, render_pass: ^SDL.GPURenderPass, batch: ^GpuBatch) {
	assert(batch.instance_count > 0, "gpu_draw_batch: empty batch")
	// A batch of only rectangles and borders claims no texture: those kinds read
	// none, and the loop below fills every unclaimed slot with page zero anyway.
	assert(batch.texture_count <= SAMPLER_SLOT_CAPACITY, "gpu_draw_batch: too many textures")
	assert(batch.first_instance + batch.instance_count <= QUAD_INSTANCE_CAPACITY)

	// Offset the binding, not the shader's vertex index: every draw still
	// synthesises the same four corners and reads its own range of instances.
	vertex_binding := SDL.GPUBufferBinding{
		buffer = gpu.vertex_buffer,
		offset = batch.first_instance * QUAD_INSTANCE_BYTES,
	}
	SDL.BindGPUVertexBuffers(render_pass, GPU_INSTANCE_BUFFER_SLOT, &vertex_binding, 1)

	// The pipeline declares all sixteen slots, so unused bindings repeat the
	// first glyph page rather than passing null textures to the driver. Each
	// used slot carries the sampler its texture needs: NEAREST for coverage,
	// LINEAR with mips for a photograph.
	sampler_bindings: [SAMPLER_SLOT_CAPACITY]SDL.GPUTextureSamplerBinding
	for slot in 0 ..< SAMPLER_SLOT_CAPACITY {
		sampler_bindings[slot] = {
			texture = atlas.pages[0].texture,
			sampler = atlas.sampler,
		}
	}
	for slot in 0 ..< batch.texture_count {
		sampler_bindings[slot] = {
			texture = batch.textures[slot],
			sampler = batch.samplers[slot],
		}
	}
	SDL.BindGPUFragmentSamplers(
		render_pass, GPU_TEXTURE_SAMPLER_SLOT, &sampler_bindings[0], SAMPLER_SLOT_CAPACITY,
	)
	SDL.DrawGPUPrimitives(render_pass, QUAD_VERTEX_COUNT, batch.instance_count, 0, 0)
}

// Walks the Clay command list and turns everything this backend can draw into
// instances. Commands are appended in order, so draw order is preserved: text
// lands between the rectangles that surround it, which is why one buffer can
// serve both.
// Clay brackets clipped subtrees with SCISSOR_START and SCISSOR_END, and those
// brackets nest: Clay opens one around every floating element attached to a
// clip (clay.h emits it before that root's children), and a clip element inside
// it opens its own. Each entry holds the intersection of everything above it,
// so a pop is one decrement and never has to be recomputed.
CLIP_STACK_DEPTH :: 16
#assert(CLIP_STACK_DEPTH == UI_CLIP_DEPTH_MAX)

gpu_prepare_clips :: proc(using ui: ^State, viewport: ClipRect, scale: f32) {
	assert(ui_clip_count <= UI_CLIP_CAPACITY)
	assert(scale > 0)
	for index: u32 = 1; index < ui_clip_count; index += 1 {
		clip := &ui_clips[index]
		data := CLAY.GetElementData(clip.id)
		// A culled or removed container must not expose its children.
		command := CLAY.RenderCommand{
			boundingBox = data.boundingBox,
			renderData = {clip = {
				horizontal = clip.config.horizontal, vertical = clip.config.vertical,
			}},
		}
		rect := clip_rect_from_command(command, viewport, scale)
		gpu_clips[index] = {
			bounds = {rect.left, rect.top, max(rect.right - rect.left, 0),
			          max(rect.bottom - rect.top, 0)},
			radii = quad_radii(clip.radius, scale),
			link = {clip.parent, 0, 0, 0},
		}
		if !data.found {
			gpu_clips[index].bounds = {}
		}
	}
}

gpu_clip_for_command :: proc(using ui: ^State, command: CLAY.RenderCommand) -> u32 {
	for index: u32 = 1; index < ui_clip_count; index += 1 {
		if ui_clips[index].id.id == command.id {
			return index
		}
	}
	// Floating-root scissors have a derived id and no userData. Recover the
	// attached container from the box Clay copied into that synthetic command.
	if !command.renderData.clip.horizontal && !command.renderData.clip.vertical {
		for index: u32 = 1; index < ui_clip_count; index += 1 {
			data := CLAY.GetElementData(ui_clips[index].id)
			if data.found && data.boundingBox == command.boundingBox {
				return index
			}
		}
	}
	return 0
}

Gpu_Clip_Stack :: struct {
	rectangles: [CLIP_STACK_DEPTH]ClipRect,
	rounded:    [CLIP_STACK_DEPTH]u32,
	bars:       [CLIP_STACK_DEPTH]u32,
	depth:      u32,
}

gpu_collect_clip_start :: proc(
	using ui: ^State,
	stack: ^Gpu_Clip_Stack, command: ^CLAY.RenderCommand, viewport: ClipRect, scale: f32,
) -> bool {
	if stack.depth == CLIP_STACK_DEPTH {
		if .Clip_Depth not_in warnings {
			warnings += {.Clip_Depth}
			log_warning(
				fmt.tprintf("SDL_GPU: clips nested deeper than CLIP_STACK_DEPTH (%d)", CLIP_STACK_DEPTH),
				"the rest of the frame is dropped rather than drawing content without its clip",
				"raise CLIP_STACK_DEPTH; the stack is a fixed local array, not an allocation",
			)
		}
		return false
	}
	next := clip_rect_from_command(command^, viewport, scale)
	if stack.depth > 0 {
		// Intersecting is monotone, so the top of the stack is always the whole active
		// clip and the shader never has to walk the stack itself.
		outer := stack.rectangles[stack.depth - 1]
		next = {
			left   = max(outer.left, next.left),
			top    = max(outer.top, next.top),
			right  = min(outer.right, next.right),
			bottom = min(outer.bottom, next.bottom),
		}
	}
	stack.rectangles[stack.depth] = next
	stack.rounded[stack.depth] = gpu_clip_active
	index := gpu_clip_for_command(ui, command^)
	stack.bars[stack.depth] = 0
	if index != 0 {
		gpu_clip_active = index
		if ui_clips[index].id.id == command.id {
			stack.bars[stack.depth] = index
		}
	}
	stack.depth += 1
	return true
}

gpu_collect_clip_end :: proc(
	using ui: ^State,
	stack: ^Gpu_Clip_Stack, clip: ClipRect, scale: f32, overlay: [4]f32, count: ^int,
) {
	// Clay emits one end per start, so an end with nothing open means the command
	// list was cut short. Ignoring it keeps the frame's remaining clips intact.
	if stack.depth == 0 {
		if .Clip_Unmatched not_in warnings {
			warnings += {.Clip_Unmatched}
			log_warning(
				"SDL_GPU: a SCISSOR_END arrived with no clip open",
				"it is ignored and the rest of the frame keeps the clip it had",
				"Clay emits one end per start, so the command list is inconsistent",
			)
		}
		return
	}
	gpu_append_scrollbars(ui, stack.bars[stack.depth - 1], clip, scale, overlay, count)
	stack.depth -= 1
	gpu_clip_active = stack.rounded[stack.depth]
}

Gpu_Overlay_Stack :: struct {
	items: [OVERLAY_STACK_DEPTH][4]f32,
	depth: u32,
	value: [4]f32,
}

gpu_collect_overlay :: proc(using ui: ^State, stack: ^Gpu_Overlay_Stack,
	command: ^CLAY.RenderCommand) {
	if command.commandType == .OverlayColorStart {
		// Overlay starts nest like clips. Running out of stack means an outer tint is
		// dropped, which is visible as a missing highlight rather than wrong geometry.
		if stack.depth == OVERLAY_STACK_DEPTH {
			if .Overlay_Depth not_in warnings {
				warnings += {.Overlay_Depth}
				log_warning(
					fmt.tprintf("SDL_GPU: overlay tints nested deeper than OVERLAY_STACK_DEPTH (%d)",
						OVERLAY_STACK_DEPTH),
					"the innermost tint is not applied, so that subtree keeps the outer one",
					"raise OVERLAY_STACK_DEPTH; the stack is a fixed local array, not an allocation",
				)
			}
			return
		}
		stack.items[stack.depth] = stack.value
		stack.depth += 1
		// Composes a new tint inside the active one. Clay documents the effect as
		// mix(colour, tint.rgb, tint.a) over an element and all its children, so with
		// the active transform rgb * scale + add, the new one is
		//
		//     (rgb * scale + add) * (1 - tint.a) + tint.rgb * tint.a
		//
		// which is still one scale and one add. That is why a single vec4 per instance
		// can represent any nesting depth exactly, instead of one tint per level.
		tint := clay_color_to_fcolor(ui, command.renderData.overlayColor.color)
		keep := 1.0 - tint.a
		stack.value = {
			stack.value[0] * keep + tint.r * tint.a,
			stack.value[1] * keep + tint.g * tint.a,
			stack.value[2] * keep + tint.b * tint.a,
			stack.value[3] * keep,
		}
	} else {
		if stack.depth == 0 {
			if .Overlay_Unmatched not_in warnings {
				warnings += {.Overlay_Unmatched}
				log_warning(
					"SDL_GPU: an OVERLAY_COLOR_END arrived with no tint open",
					"it is ignored and the rest of the frame keeps the overlay it had",
					"Clay emits one end per start, so the command list is inconsistent",
				)
			}
			return
		}
		stack.depth -= 1
		stack.value = stack.items[stack.depth]
	}
}

gpu_collect_instances :: proc(
	using ui: ^State,
	render_commands: ^CLAY.ClayArray(CLAY.RenderCommand),
	viewport: ClipRect,
	scale: f32,
) -> int {
	assert(scale > 0, "gpu_collect_instances: scale must be positive")
	instance_count := 0
	clips: Gpu_Clip_Stack
	gpu_clip_active = 0
	gpu_prepare_clips(ui, viewport, scale)
	// Overlay tints nest exactly like clips: the top of the stack is the affine
	// transform every new instance carries, and a pop restores the outer one.
	overlays := Gpu_Overlay_Stack{value = OVERLAY_NONE}

	for i in 0 ..< int(render_commands.length) {
		if instance_count == QUAD_INSTANCE_CAPACITY {
			gpu_report_overflow(ui)
			break
		}

		command := CLAY.RenderCommandArray_Get(render_commands, i32(i))
		clip := viewport
		if clips.depth > 0 {
			clip = clips.rectangles[clips.depth - 1]
		}
		overlay := overlays.value

		switch command.commandType {
		case .None:
			// Clay leaves placeholder commands in the list during transitions;
			// there is nothing to draw.

		case .Rectangle:
			data := command.renderData.rectangle
			_ = gpu_append_instance(ui, {
				bounds       = device_pixel_rect(command.boundingBox, scale),
				radii        = quad_radii(data.cornerRadius, scale),
				fill         = clay_color_to_fcolor(ui, data.backgroundColor),
				border_color = {0, 0, 0, 0},
				border_width = {0, 0, 0, 0},
				clip         = clip,
				kind         = KIND_RECT,
				overlay      = overlay,
			}, &instance_count)

		case .Border:
			data := command.renderData.border
			width := data.width

			// Clay emits border commands with every width zero during transitions; an
			// invisible border should not cost an instance.
			if width.left == 0 && width.right == 0 && width.top == 0 && width.bottom == 0 {
				continue
			}

			// The fill is transparent: the border band is the only painted part, and
			// the shader mixes it out with inner_coverage.
			_ = gpu_append_instance(ui, {
				bounds       = device_pixel_rect(command.boundingBox, scale),
				radii        = quad_radii(data.cornerRadius, scale),
				fill         = {0, 0, 0, 0},
				border_color = clay_color_to_fcolor(ui, data.color),
				border_width = {
					f32(width.left) * scale,
					f32(width.top) * scale,
					f32(width.right) * scale,
					f32(width.bottom) * scale,
				},
				clip         = clip,
				kind         = KIND_RECT,
				overlay      = overlay,
			}, &instance_count)

		case .Text:
			gpu_append_text(ui, command^, clip, scale, overlay, &instance_count)

		case .Image:
			gpu_append_image(ui, command^, clip, scale, overlay, &instance_count)

		case .ScissorStart:
			if !gpu_collect_clip_start(ui, &clips, command, viewport, scale) {
				return instance_count
			}

		case .ScissorEnd:
			gpu_collect_clip_end(ui, &clips, clip, scale, overlay, &instance_count)

		case .OverlayColorStart, .OverlayColorEnd:
			gpu_collect_overlay(ui, &overlays, command)

		case .Custom:
			gpu_append_box(ui, command^, clip, scale, overlay, &instance_count)
		}
	}

	return instance_count
}

gpu_append_scrollbars :: proc(
	using ui: ^State,
	index: u32, clip: ClipRect, scale: f32, overlay: [4]f32, count: ^int,
) {
	if index == 0 {
		return
	}
	bar := ui_clips[index].bar
	for axis: u32 = 0; axis < 2; axis += 1 {
		layout := scrollbar_layout(ui, index, axis)
		if layout.visible {
			gpu_append_scrollbar_quad(ui, layout.track, bar.track, clip, scale, overlay, count)
			gpu_append_scrollbar_quad(ui, layout.thumb, bar.thumb, clip, scale, overlay, count)
		}
	}
}

gpu_append_scrollbar_quad :: proc(
	using ui: ^State,
	box: CLAY.BoundingBox, color: CLAY.Color, clip: ClipRect,
	scale: f32, overlay: [4]f32, count: ^int,
) {
	assert(box.width > 0 && box.height > 0)
	assert(scale > 0)
	radius := min(box.width, box.height) / 2
	_ = gpu_append_instance(ui, {
		bounds = device_pixel_rect(box, scale),
		radii = quad_radii(CLAY.CornerRadiusAll(radius), scale),
		fill = clay_color_to_fcolor(ui, color), clip = clip, kind = KIND_RECT, overlay = overlay,
	}, count)
}

// Clay clips per axis: a container that only scrolls vertically reports
// vertical = true, and its children are expected to keep spilling out sideways
// if they like. The disabled axis is therefore bounded by the viewport rather
// than left unbounded, so that every instance still has a finite rectangle.
clip_rect_from_command :: proc(
	command: CLAY.RenderCommand,
	viewport: ClipRect,
	scale: f32,
) -> ClipRect {
	// Snapped exactly the way device_pixel_rect snaps drawn geometry. A clip that
	// rounded differently from the content it clips would introduce a seam of
	// its own making.
	box := device_pixel_rect(command.boundingBox, scale)
	rect := ClipRect{
		left   = box.x,
		top    = box.y,
		right  = box.x + box.w,
		bottom = box.y + box.h,
	}

	data := command.renderData.clip
	// Clay's synthetic clip around a floating root omits the axis flags.
	if !data.horizontal && !data.vertical {
		data.horizontal = true
		data.vertical = true
	}
	// Its bounding box still belongs to the attached scroll container.
	if !data.horizontal && !data.vertical {
		return rect
	}
	if !data.horizontal {
		rect.left = viewport.left
		rect.right = viewport.right
	}
	if !data.vertical {
		rect.top = viewport.top
		rect.bottom = viewport.bottom
	}
	return rect
}

gpu_append_instance :: proc(using ui: ^State, instance: QuadInstance, instance_count: ^int) -> bool {
	if instance_count^ == QUAD_INSTANCE_CAPACITY {
		gpu_report_overflow(ui)
		return false
	}
	assert(gpu.batch_count > 0, "gpu_append_instance: no active batch")
	batch := &gpu.batches[gpu.batch_count - 1]
	assert(batch.first_instance + batch.instance_count == u32(instance_count^))
	gpu.instances[instance_count^] = instance
	gpu.instances[instance_count^].rounded_clip = gpu_clip_active
	batch.instance_count += 1
	instance_count^ += 1
	return true
}

// Clay emits a custom command before the element's own rectangle and children,
// which is exactly the paint order a box shadow wants: behind the fill, in
// front of whatever sibling was drawn before this element. The custom data is
// the style the `box` wrapper in main.odin built for this frame.
// A decorated box paints in the order CSS specifies: shadows outside, the fill,
// shadows inside, rings. All of it comes from one custom command, which Clay
// places before the element's children, so nothing here can cover text.
gpu_append_box :: proc(
	using ui: ^State,
	command: CLAY.RenderCommand,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
	instance_count: ^int,
) {
	style := cast(^Box_Style)command.renderData.custom.customData
	if style == nil || style.magic != BOX_STYLE_MAGIC {
		if .Custom_Command not_in warnings {
			warnings += {.Custom_Command}
			log_warning(
				"SDL_GPU: a custom render command has an unknown style",
				"the command is skipped, so any decoration it carried is not drawn",
				"custom commands are shared; BOX_STYLE_MAGIC identifies the box style",
			)
		}
		return
	}

	element := device_pixel_rect(command.boundingBox, scale)
	radius  := command.renderData.custom.cornerRadius
	// The two shadow passes differ only in which half of the list they draw:
	// false is an outset shadow, true is an inset one.
	if !gpu_append_box_shadows(
		ui, style, element, radius, false, clip, scale, overlay, instance_count,
	) {
		return
	}
	// The fill goes over the outset shadows and under everything else. A gradient
	// takes the place of the fill rather than layering over it, so a box that sets
	// both paints only the gradient.
	if style.gradient.kind == .Linear {
		instance := quad_instance_from_gradient(
			ui, element, radius, style.gradient, clip, scale, overlay,
		)
		if !gpu_append_instance(ui, instance, instance_count) {
			return
		}
	} else if !(style.fill.a <= 0 || element.w <= 0 || element.h <= 0) {
		if !gpu_append_instance(ui, {
			bounds  = element,
			radii   = quad_radii(radius, scale),
			fill    = clay_color_to_fcolor(ui, style.fill),
			clip    = clip,
			kind    = KIND_RECT,
			overlay = overlay,
		}, instance_count) {
			return
		}
	}
	if !gpu_append_box_shadows(
		ui, style, element, radius, true, clip, scale, overlay, instance_count,
	) {
		return
	}
	// Rings are drawn in list order, so the last entry written is on top: a list
	// written from the outside in ends with the innermost ring over the others.
	for i in 0 ..< style.borders.count {
		instance, visible := quad_instance_from_ring(
			ui, element, radius, style.borders.items[i], clip, scale, overlay,
		)
		if visible {
			if !gpu_append_instance(ui, instance, instance_count) {
				return
			}
		}
	}
}

// One pass over the shadow list, drawing only the outset or only the inset kind.
// CSS paints the first shadow of a list on top, so the list is walked backwards,
// which puts the first entry last in the command order.
gpu_append_box_shadows :: proc(
	using ui: ^State,
	style: ^Box_Style,
	element: SDL.FRect,
	radius: CLAY.CornerRadius,
	inset: bool,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
	instance_count: ^int,
) -> bool {
	for i := style.shadows.count - 1; i >= 0; i -= 1 {
		shadow := style.shadows.items[i]
		if shadow.inset != inset {
			continue
		}
		instance: QuadInstance
		visible: bool
		if inset {
			instance, visible = quad_instance_from_inset_shadow(
				ui, element, radius, shadow, clip, scale, overlay,
			)
		} else {
			instance, visible = quad_instance_from_shadow(
				ui, element, radius, shadow, clip, scale, overlay,
			)
		}
		if visible {
			if !gpu_append_instance(ui, instance, instance_count) {
				return false
			}
		}
	}
	return true
}

// Lays out one line of text and appends one instance per visible glyph. Clay
// already splits a paragraph into one command per wrapped line, each carrying
// only that line's characters and the line's box, so wrapping and lineHeight
// are honoured simply by drawing the command where it is placed. Kerning is
// applied between pairs because SDL_ttf applies it when measuring, and a line
// drawn without it would be narrower than the width Clay reserved.
//
// All positions here are in device pixels: the font is set to the scaled pixel
// size and the box was scaled on the way in, so a glyph's atlas bitmap is
// drawn at exactly its own size.
gpu_append_text :: proc(
	using ui: ^State,
	command: CLAY.RenderCommand,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
	instance_count: ^int,
) {
	data := command.renderData.text
	entry, font_handle := font_resolve(ui, data.fontId)
	if entry == nil {
		gpu_report_unknown_font(ui, data.fontId)
		return
	}
	font := entry.font
	pixel_size := font_pixel_size(ui, data.fontSize)

	// SetFontSize flushes SDL_ttf's own glyph cache, so the size is set only
	// when it changes. measure_text sets it too, which is why both go through
	// font_ensure_pixel_size: the atlas is keyed by size and never flushed, so a
	// glyph rasterised at the wrong size would stay wrong.
	if !font_ensure_pixel_size(entry, pixel_size) {
		log_error(
			"SDL_GPU: failed to set the font size",
			sdl_error(),
			fmt.tprintf("Clay asked for %v px, which SDL_ttf rejected", pixel_size),
		)
		return
	}

	bounds := device_pixel_rect(command.boundingBox, scale)
	baseline := bounds.y + f32(SDL_TTF.GetFontAscent(font))
	pen_x := bounds.x
	colour := clay_color_to_fcolor(ui, data.textColor)

	text := string(data.stringContents.chars[:int(data.stringContents.length)])
	previous_char := u32(0)
	has_previous := false
	for character in text {
		index := atlas_lookup_glyph(ui, font_handle, u32(character), pixel_size)
		if index < 0 {
			index = atlas_add_glyph(ui, font_handle, font, u32(character), pixel_size)
		}
		if index < 0 {
			break
		}
		glyph := atlas.glyphs[index]

		// Kerning is the adjustment between the previous glyph and this one.
		// Both characters are in the current line; Clay never hands a line
		// break to the renderer. The value is already in device pixels because
		// the font was set to the device pixel size.
		if has_previous {
			kerning: c.int
			if SDL_TTF.GetGlyphKerning(font, previous_char, u32(character), &kerning) {
				pen_x += f32(kerning)
			}
		}
		has_previous = true
		previous_char = u32(character)

		if glyph.width > 0 && glyph.height > 0 {
			page := &atlas.pages[glyph.page]
			slot := gpu_sampler_slot(ui, page.texture, atlas.sampler, u32(instance_count^))
			instance := QuadInstance{
				bounds = {
					x = math.round(pen_x + glyph.offset_x),
					y = math.round(baseline + glyph.offset_y),
					w = f32(glyph.width),
					h = f32(glyph.height),
				},
				fill         = colour,
				clip         = clip,
				kind         = KIND_GLYPH,
				texture_slot = u32(slot),
				overlay      = overlay,
				uv_rect = {
					f32(glyph.x) / ATLAS_SIZE,
					f32(glyph.y) / ATLAS_SIZE,
					f32(glyph.x + glyph.width) / ATLAS_SIZE,
					f32(glyph.y + glyph.height) / ATLAS_SIZE,
				},
			}
			if !gpu_append_instance(ui, instance, instance_count) {
				return
			}
		}

		// The pen moves by the advance even for characters with no bitmap, such
		// as spaces. Letter spacing is a layout unit, so it scales with the rest.
		pen_x += glyph.advance + f32(data.letterSpacing) * scale
	}
}

// A shadow is a rectangle instance with two differences: the quad is dilated so
// the blur has room to fade, and the fragment shader is told the shape inside
// that dilation. Drawing it in the same list as everything else keeps one draw
// and lets the normal paint order decide which sibling covers which shadow.
quad_instance_from_shadow :: proc(
	using ui: ^State,
	element: SDL.FRect,
	corner_radius: CLAY.CornerRadius,
	shadow: Shadow,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> (QuadInstance, bool) {
	if shadow.color.a <= 0 || element.w <= 0 || element.h <= 0 {
		return {}, false
	}

	// The shadow box is the element box grown by `spread` and moved by the
	// offset. Sigma is half the visual blur radius, as in GPUI and Rune: three
	// sigma is where a Gaussian has effectively faded out, and the extra pixel
	// keeps the antialiased distance field sharp when there is no blur at all.
	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	grow   := 3 * sigma + 1

	shape_left   := element.x + shadow.offset.x * scale - spread
	shape_top    := element.y + shadow.offset.y * scale - spread
	shape_width  := element.w + 2 * spread
	shape_height := element.h + 2 * spread
	if shape_width <= 0 || shape_height <= 0 {
		return {}, false
	}

	// A spread grows the box the way CSS does, and the corner radius has to
	// follow it or the shadow squares off as it grows.
	radii := quad_radii(corner_radius, scale)
	return {
		bounds = {
			x = shape_left - grow,
			y = shape_top - grow,
			w = shape_width + 2 * grow,
			h = shape_height + 2 * grow,
		},
		radii        = {
			max(radii[0] + spread, 0), max(radii[1] + spread, 0),
			max(radii[2] + spread, 0), max(radii[3] + spread, 0),
		},
		fill         = clay_color_to_fcolor(ui, shadow.color),
		border_color = {0, 0, 0, 0},
		border_width = {0, 0, 0, 0},
		uv_rect      = {0, 0, 0, 0},
		clip         = clip,
		kind         = KIND_SHADOW,
		texture_slot = 0,
		overlay      = overlay,
		effect       = {sigma, shape_width, shape_height, 0},
	}, true
}

// A gradient is a rectangle whose colour is mixed per pixel between two stops.
// The direction is baked into the instance in device pixels: `uv_rect` carries
// the unit direction divided by the box's extent along it, which makes
// `dot(point - centre, uv_rect.xy)` run from -0.5 to 0.5 across the box whatever
// its size or aspect ratio. The shader adds a half to get the 0..1 parameter.
quad_instance_from_gradient :: proc(
	using ui: ^State,
	element: SDL.FRect,
	corner_radius: CLAY.CornerRadius,
	gradient: Gradient,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> QuadInstance {
	radians := gradient.angle_degrees * math.RAD_PER_DEG
	direction := [2]f32{math.cos_f32(radians), math.sin_f32(radians)}
	// The projection of a box onto an axis is |dx| * width + |dy| * height, so
	// the two stops land on the box's edges even for a corner-to-corner run. A
	// box with no extent is invisible, and the one guards against a divide by
	// zero reaching the shader as an infinity.
	extent := max(abs(direction.x) * element.w + abs(direction.y) * element.h, 1)
	return {
		bounds       = element,
		radii        = quad_radii(corner_radius, scale),
		fill         = clay_color_to_fcolor(ui, gradient.start),
		border_color = clay_color_to_fcolor(ui, gradient.end),
		uv_rect      = {direction.x / extent, direction.y / extent, 0, 0},
		clip         = clip,
		kind         = KIND_GRADIENT,
		overlay      = overlay,
	}
}

// A ring is the ordinary rectangle shape with a transparent fill: the fragment
// shader already draws the band between the outer edge and the inner edge, which
// is exactly a border, so a list of rings needs no new shader code at all.
quad_instance_from_ring :: proc(
	using ui: ^State,
	element: SDL.FRect,
	corner_radius: CLAY.CornerRadius,
	border: Border,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> (QuadInstance, bool) {
	inset := border.inset * scale
	outer := SDL.FRect{
		x = element.x + inset,
		y = element.y + inset,
		w = element.w - 2 * inset,
		h = element.h - 2 * inset,
	}
	if border.color.a <= 0 || outer.w <= 0 || outer.h <= 0 {
		return {}, false
	}

	// Moving the ring's outer edge in by `inset` moves its corner arcs with it:
	// a radius is measured from the edge, so the same curve is just translated.
	radii := quad_radii(corner_radius, scale)
	radii = {
		max(radii[0] - inset, 0), max(radii[1] - inset, 0),
		max(radii[2] - inset, 0), max(radii[3] - inset, 0),
	}
	return {
		bounds       = outer,
		radii        = radii,
		fill         = {0, 0, 0, 0},
		border_color = clay_color_to_fcolor(ui, border.color),
		border_width = {
			border.width.left * scale,
			border.width.top * scale,
			border.width.right * scale,
			border.width.bottom * scale,
		},
		clip         = clip,
		kind         = KIND_RECT,
		overlay      = overlay,
	}, true
}

// An inset shadow is the mirror of an outset one: the same blurred rounded
// rectangle, but the shape it blurs is a hole, and the shadow is what is left
// inside the element once the hole is taken away. The geometry is GPUI's: the
// hole is the element box moved by the offset and pulled in by the spread.
quad_instance_from_inset_shadow :: proc(
	using ui: ^State,
	element: SDL.FRect,
	corner_radius: CLAY.CornerRadius,
	shadow: Shadow,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
) -> (QuadInstance, bool) {
	if shadow.color.a <= 0 || element.w <= 0 || element.h <= 0 {
		return {}, false
	}

	spread := shadow.spread * scale
	sigma  := max(shadow.blur * scale * 0.5, 0)
	hole := SDL.FRect{
		x = element.x + shadow.offset.x * scale + spread,
		y = element.y + shadow.offset.y * scale + spread,
		w = element.w - 2 * spread,
		h = element.h - 2 * spread,
	}
	if hole.w <= 0 || hole.h <= 0 {
		// The hole covers the element, so nothing is shadowed. A spread that
		// large is a mistake, and drawing the whole box is the loud version.
		return {}, false
	}

	// An inset quad is the element itself, not a dilated box: the fade happens
	// between the hole and the element's edge, which is already inside it. The
	// shader reads the hole's corner radii from the border widths, which an inset
	// shadow does not otherwise use.
	radii := quad_radii(corner_radius, scale)
	return {
		bounds       = element,
		radii        = radii,
		border_width = {
			max(radii[0] - spread, 0), max(radii[1] - spread, 0),
			max(radii[2] - spread, 0), max(radii[3] - spread, 0),
		},
		uv_rect      = {hole.x - element.x, hole.y - element.y, hole.w, hole.h},
		fill         = clay_color_to_fcolor(ui, shadow.color),
		clip         = clip,
		kind         = KIND_SHADOW,
		overlay      = overlay,
		effect       = {sigma, hole.w, hole.h, 1},
	}, true
}

// Clay lays out in fractional layout units. Snapping to whole device pixels
// happens after the scaling, so a straight edge gets exactly one pixel of
// coverage ramp instead of smearing across the two or three pixels that a
// whole layout unit covers on a dense display.
device_pixel_rect :: proc(bounding_box: CLAY.BoundingBox, scale: f32) -> SDL.FRect {
	assert(scale > 0, "device_pixel_rect: scale must be positive")
	// Each edge is rounded once and the size is the difference. Rounding x and
	// width separately lets two neighbours disagree about their shared edge by a
	// pixel, which shows as a seam or an overlap. With one rounding per edge, the
	// right edge of one box and the left edge of the next are the same number.
	left   := math.round(bounding_box.x * scale)
	top    := math.round(bounding_box.y * scale)
	right  := math.round((bounding_box.x + bounding_box.width) * scale)
	bottom := math.round((bounding_box.y + bounding_box.height) * scale)
	return {x = left, y = top, w = right - left, h = bottom - top}
}

// Clay stores corner radii as top-left, top-right, bottom-left, bottom-right;
// the shader wants them in clockwise order. The reordering is the whole reason
// this is a function rather than a cast.
quad_radii :: proc(corner_radius: CLAY.CornerRadius, scale: f32) -> [4]f32 {
	assert(scale > 0, "quad_radii: scale must be positive")
	return {
		corner_radius.topLeft * scale,
		corner_radius.topRight * scale,
		corner_radius.bottomRight * scale,
		corner_radius.bottomLeft * scale,
	}
}

// Clay's colours are 0..255 sRGB, straight alpha, but the channels are floats
// carrying byte values; the shader wants 0..1 linear light, straight alpha, and
// premultiplies itself. Decoding here, once per colour rather than once per
// pixel, is what lets the sRGB render target blend correctly.
clay_color_to_fcolor :: proc(using ui: ^State, color: CLAY.Color) -> SDL.FColor {
	return {
		srgb_linear_channel(ui, color.r),
		srgb_linear_channel(ui, color.g),
		srgb_linear_channel(ui, color.b),
		color.a / 255,
	}
}

// The table has 256 entries, so the float has to become a code first. Clamping
// rather than asserting keeps a colour written as 300 visible and saves a
// crash in a debug build for what is only a drawing mistake.
srgb_linear_channel :: proc(using ui: ^State, encoded: f32) -> f32 {
	code := u8(clamp(encoded, 0, 255))
	return f32(srgb_byte_to_linear[code]) / LINEAR_FRACTION_MAX
}

// A clear colour arrives in the same sRGB encoding as a Clay colour, but the
// render target stores linear values and encodes them on write. Converting
// here keeps a non-black clear from being brighter than the UI over it.
fcolor_to_linear :: proc(color: SDL.FColor) -> SDL.FColor {
	return {
		srgb_to_linear_f32(color.r),
		srgb_to_linear_f32(color.g),
		srgb_to_linear_f32(color.b),
		color.a,
	}
}

gpu_report_overflow :: proc(using ui: ^State) {
	if .Instance_Overflow in warnings {
		return
	}
	warnings += {.Instance_Overflow}
	log_warning(
		"SDL_GPU: the frame needs more instances than QUAD_INSTANCE_CAPACITY allows",
		"the surplus is dropped, so the tail of the frame is not drawn",
		"raise QUAD_INSTANCE_CAPACITY; the vertex buffer size is derived from it",
	)
}

gpu_report_atlas_full :: proc(using ui: ^State) {
	if .Atlas_Full in warnings {
		return
	}
	warnings += {.Atlas_Full}
	log_warning(
		"SDL_GPU: every glyph atlas page is full and none is free to reuse",
		"later glyphs are not rasterised, so some text is missing",
		"raise ATLAS_PAGE_CAPACITY or ATLAS_SIZE; eviction cannot touch a page used this frame",
	)
}

// A character SDL_ttf cannot rasterise looks exactly like a bug in this
// backend, so it is named rather than dropped silently.
gpu_report_missing_glyph :: proc(using ui: ^State, char: u32) {
	if .Missing_Glyph in warnings {
		return
	}
	warnings += {.Missing_Glyph}
	log_warning(
		fmt.tprintf("SDL_ttf: no bitmap for U+%04X", char),
		"the character is not drawn; its advance is still applied",
		"check that the loaded font covers this script",
	)
}

// Clay names a font by the id it was given, so an id that does not resolve
// means text was laid out for a face that is not loaded on this context.
gpu_report_unknown_font :: proc(using ui: ^State, font_id: u16) {
	if .Unknown_Font in warnings {
		return
	}
	warnings += {.Unknown_Font}
	log_warning(
		fmt.tprintf("SDL_GPU: Clay asked for font %d, which is not loaded", font_id),
		"the text is not drawn",
		"load the font with sati.load_font before measuring, or fix the font id",
	)
}

// Glyph atlas ----------------------------------------------------------------

gpu_create_atlas :: proc(using ui: ^State) -> bool {
	// Every page is allocated at startup. A page that is never filled costs
	// texture memory but no CPU work, and having a fixed set means eviction
	// never has to allocate mid-frame.
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		texture := SDL.CreateGPUTexture(gpu.device, {
			type                 = .D2,
			format               = .R8_UNORM,
			usage                = {.SAMPLER},
			width                = ATLAS_SIZE,
			height               = ATLAS_SIZE,
			layer_count_or_depth = 1,
			num_levels           = 1,
			sample_count         = ._1,
		})
		if texture == nil {
			log_error(
				fmt.tprintf("SDL_GPU: failed to create glyph atlas page %d", page),
				sdl_error(),
				fmt.tprintf("ATLAS_PAGE_CAPACITY is %d, so it asks for %d MiB of R8",
					ATLAS_PAGE_CAPACITY,
					ATLAS_PAGE_CAPACITY * ATLAS_SIZE * ATLAS_SIZE / (1024 * 1024)),
			)
			return false
		}
		atlas.pages[page].texture = texture
	}

	// NEAREST rather than LINEAR: glyph quads are snapped to whole pixels and
	// their atlas rectangles are whole texels, so filtering could only blur
	// them into their neighbours.
	atlas.sampler = SDL.CreateGPUSampler(gpu.device, {
		min_filter     = .NEAREST,
		mag_filter     = .NEAREST,
		mipmap_mode    = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		max_lod        = 0,
	})
	if atlas.sampler == nil {
		log_error(
			"SDL_GPU: failed to create the glyph atlas sampler",
			sdl_error(),
			"NEAREST with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}

	atlas.transfer = SDL.CreateGPUTransferBuffer(gpu.device, {
		usage = .UPLOAD,
		size  = u32(ATLAS_SIZE * ATLAS_SIZE),
	})
	if atlas.transfer == nil {
		log_error(
			"SDL_GPU: failed to create the glyph atlas upload buffer",
			sdl_error(),
			fmt.tprintf("ATLAS_SIZE reserves %d bytes", ATLAS_SIZE * ATLAS_SIZE),
		)
		return false
	}
	return true
}

atlas_has_pending_upload :: proc(using ui: ^State) -> bool {
	for page in 0 ..< ATLAS_PAGE_CAPACITY {
		if atlas.pages[page].dirty {
			return true
		}
	}
	return false
}

// Uploads the rows written so far on every dirty page. The shelf packer fills
// from the top down, so everything above the cursor is current and nothing
// below it needs sending; after the first few frames this is usually nothing.
//
// cycle = true is required because one transfer buffer is reused for several
// uploads in the same copy pass. Without it the last map would overwrite the
// bytes an earlier upload is still going to read.
atlas_upload :: proc(using ui: ^State, copy_pass: ^SDL.GPUCopyPass) {
	for page_index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &atlas.pages[page_index]
		if !page.dirty {
			continue
		}
		assert(page.used_height > 0, "atlas_upload: dirty page with no glyphs")
		assert(page.texture != nil, "atlas_upload: dirty page without a texture")

		height := u32(page.used_height)
		size := u32(ATLAS_SIZE) * height

		mapped := SDL.MapGPUTransferBuffer(gpu.device, atlas.transfer, true)
		assert(mapped != nil, "atlas_upload: failed to map transfer buffer")
		mem.copy(mapped, raw_data(page.pixels[:]), int(size))
		SDL.UnmapGPUTransferBuffer(gpu.device, atlas.transfer)

		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = atlas.transfer,
				offset          = 0,
				pixels_per_row  = u32(ATLAS_SIZE),
				rows_per_layer  = height,
			},
			{texture = page.texture, w = u32(ATLAS_SIZE), h = height, d = 1},
			true,
		)
		page.dirty = false
	}
}

// Fixed-size open-addressed index: no heap allocations or deletion tombstones.
// The hash is rebuilt when page eviction compacts the glyph array. Faces are
// named by their never-reused registry handle, so a destroyed face cannot be
// confused with the next one even if SDL_ttf reuses its address.
atlas_glyph_hash :: proc(font: Font, char: u32, pixel_size: u16) -> int {
    h := u64(font)
    h ~= u64(char) * 0x9e3779b185ebca87
    h ~= u64(pixel_size) * 0xc2b2ae3d27d4eb4f
    h ~= h >> 33
    h *= 0xff51afd7ed558ccd
    h ~= h >> 33
    return int(h & u64(GLYPH_HASH_CAPACITY - 1))
}

atlas_index_glyph :: proc(using ui: ^State, index: int) {
    glyph := &atlas.glyphs[index]
    slot := atlas_glyph_hash(glyph.font, glyph.char, glyph.pixel_size)
    for atlas.glyph_hash[slot] != 0 {
        slot = (slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    atlas.glyph_hash[slot] = index + 1
}

atlas_lookup_glyph :: proc(using ui: ^State, font: Font,
	char: u32, pixel_size: u16) -> int {
    slot := atlas_glyph_hash(font, char, pixel_size)
    for atlas.glyph_hash[slot] != 0 {
        i := atlas.glyph_hash[slot] - 1
        glyph := &atlas.glyphs[i]
        if glyph.font == font && glyph.char == char && glyph.pixel_size == pixel_size {
            glyph.last_used_frame = atlas.frame
            // Inkless glyphs never sample a page and must not pin it.
            if glyph.width > 0 {
                atlas.pages[glyph.page].last_used_frame = atlas.frame
            }
            return i
        }
        slot = (slot + 1) & (GLYPH_HASH_CAPACITY - 1)
    }
    return -1
}

// Commits a rectangle that has already been written into a page. Inkless
// glyphs are committed with a zero-size rectangle so their advance is cached,
// but they never count against a page.
atlas_commit_glyph :: proc(using ui: ^State, glyph: Glyph) -> int {
	assert(atlas.glyph_count < GLYPH_CAPACITY, "atlas_commit_glyph: capacity exceeded")
	index := atlas.glyph_count
	atlas.glyphs[index] = glyph
	atlas.glyphs[index].last_used_frame = atlas.frame
	if glyph.width > 0 {
		atlas.pages[glyph.page].glyph_count += 1
		// A page that just received a glyph is in use this frame, even though
		// no instance has looked it up yet. Without this stamp a page filled
		// earlier in the frame would look stale to atlas_evict_page and could be
		// overwritten under a quad that was already appended.
		atlas.pages[glyph.page].last_used_frame = atlas.frame
	}
	atlas.glyph_count += 1
	atlas_index_glyph(ui, index)
	return index
}

// Whether a glyph of this size fits in the page's current shelf, or in a new
// shelf below it. Read-only: selection tries every page before anything is
// written, so a full page cannot leave a half-advanced cursor behind.
atlas_page_fits :: proc(page: ^AtlasPage, width: int, height: int) -> bool {
	assert(width > 0, "atlas_page_fits: width must be positive")
	assert(height > 0, "atlas_page_fits: height must be positive")

	x := page.cursor_x
	y := page.cursor_y
	shelf := page.shelf_height
	if x + width + ATLAS_GAP_PX > ATLAS_SIZE {
		x = 0
		y += shelf + ATLAS_GAP_PX
	}
	return y + height + ATLAS_GAP_PX <= ATLAS_SIZE
}

// Finds a page for the glyph, evicting the least recently used page that no
// instance has touched this frame if none has room. Bounded by one eviction
// attempt per page: if every page is in use, the glyph waits for another frame.
atlas_select_page :: proc(using ui: ^State, width: int, height: int) -> (^AtlasPage, u8) {
	assert(width > 0, "atlas_select_page: width must be positive")
	assert(height > 0, "atlas_select_page: height must be positive")

	for attempt in 0 ..= ATLAS_PAGE_CAPACITY {
		for index in 0 ..< ATLAS_PAGE_CAPACITY {
			page := &atlas.pages[index]
			if atlas_page_fits(page, width, height) {
				return page, u8(index)
			}
		}
		if !atlas_evict_page(ui) {
			break
		}
	}
	return nil, 0
}

// Overwrites the page whose glyphs are all older than the current frame. That
// test is the safety property: an instance appended earlier in this frame may
// still sample any page touched this frame, and assignment happens after
// collection, so reusing such a page would change pixels under a live quad.
atlas_evict_page :: proc(using ui: ^State) -> bool {
	oldest := -1
	for index in 0 ..< ATLAS_PAGE_CAPACITY {
		page := &atlas.pages[index]
		if page.last_used_frame == atlas.frame {
			continue
		}
		if oldest < 0 || page.last_used_frame < atlas.pages[oldest].last_used_frame {
			oldest = index
		}
	}
	if oldest < 0 {
		return false
	}

	released := atlas_remove_page_glyphs(ui, u8(oldest))
	page := &atlas.pages[oldest]
	// Zeroed as well as reset: a stale texel must not be able to show through
	// if a future copy misses a row. The page is not marked dirty: nothing on it
	// needs uploading until atlas_reserve_rect places a glyph, and an empty page
	// with no glyphs would have no rows to send.
	mem.zero(&page.pixels, size_of(page.pixels))
	page.cursor_x = 0
	page.cursor_y = 0
	page.shelf_height = 0
	page.used_height = 0
	page.glyph_count = 0
	// Eviction is routine, not a fault: a page whose glyphs all missed the current
	// frame is overwritten so new text can be drawn. It is logged because the next
	// frame will rasterise those glyphs again.
	log_note(
		"SDL_GPU: evicted glyph atlas page", oldest, "releasing", released, "glyph(s)",
	)
	return true
}

// Removes the ink glyphs stored on one page by compacting the cache. Order is
// otherwise preserved, and the index a caller holds is only used in the same
// expression that created it, so compaction cannot invalidate live work.
atlas_remove_page_glyphs :: proc(using ui: ^State, page_index: u8) -> int {
	assert(page_index < u8(ATLAS_PAGE_CAPACITY), "atlas_remove_page_glyphs: no such page")
	removed := 0
	write := 0
	for read in 0 ..< atlas.glyph_count {
		glyph := atlas.glyphs[read]
		if glyph.width > 0 && glyph.page == page_index {
			removed += 1
			continue
		}
		atlas.glyphs[write] = glyph
		write += 1
	}
	atlas.glyph_count = write
	atlas.glyph_hash = {}
	for i in 0 ..< atlas.glyph_count {
	    atlas_index_glyph(ui, i)
	}
	return removed
}

// Advances the shelf cursor and returns the origin of the glyph's rectangle.
atlas_reserve_rect :: proc(page: ^AtlasPage, width: int, height: int) -> (x: int, y: int) {
	assert(width > 0, "atlas_reserve_rect: width must be positive")
	assert(height > 0, "atlas_reserve_rect: height must be positive")

	if page.cursor_x + width + ATLAS_GAP_PX > ATLAS_SIZE {
		page.cursor_x = 0
		page.cursor_y += page.shelf_height + ATLAS_GAP_PX
		page.shelf_height = 0
	}
	assert(page.cursor_y + height + ATLAS_GAP_PX <= ATLAS_SIZE,
		"atlas_reserve_rect: page was selected without room")

	x = page.cursor_x
	y = page.cursor_y
	page.cursor_x = x + width + ATLAS_GAP_PX
	page.shelf_height = max(page.shelf_height, height)
	page.used_height = max(page.used_height, y + height)
	page.dirty = true
	return x, y
}

// Copies the alpha channel of one rasterised glyph into its page rectangle.
atlas_store_glyph :: proc(
	surface: ^SDL.Surface,
	page: ^AtlasPage,
	origin_x: int,
	origin_y: int,
) -> bool {
	assert(surface != nil, "atlas_store_glyph: surface must not be nil")
	assert(page != nil, "atlas_store_glyph: page must not be nil")
	if !SDL.LockSurface(surface) {
		log_error(
			"SDL_GPU: failed to lock the rasterised glyph surface",
			sdl_error(),
			"this glyph is skipped; the rest of the line is still drawn",
		)
		return false
	}
	defer SDL.UnlockSurface(surface)

	pixels := cast([^]u8)surface.pixels
	pitch := int(surface.pitch)
	for row in 0 ..< int(surface.h) {
		for column in 0 ..< int(surface.w) {
			source := row * pitch + column * ARGB8888_BYTES_PER_PIXEL
			alpha := pixels[source + ARGB8888_ALPHA_BYTE_OFFSET]
			page.pixels[(origin_y + row) * ATLAS_SIZE + (origin_x + column)] = alpha
		}
	}
	return true
}

// Rasterises one character at the font's current size and packs its coverage
// into the atlas. Metrics are read whether or not there is a bitmap, because a
// space still has an advance.
atlas_add_glyph :: proc(using ui: ^State, handle: Font, font: ^SDL_TTF.Font,
	char: u32, pixel_size: u16) -> int {
	// A full cache frees whole pages rather than one glyph, because pages are
	// the unit of reuse. If none can be freed the caller gets a warning, not a
	// silently mangled line.
	for atlas.glyph_count == GLYPH_CAPACITY {
		if !atlas_evict_page(ui) {
			gpu_report_atlas_full(ui)
			return -1
		}
	}

	min_x, max_x, min_y, max_y, advance : c.int
	if !SDL_TTF.GetGlyphMetrics(font, char, &min_x, &max_x, &min_y, &max_y, &advance) {
		gpu_report_missing_glyph(ui, char)
		return -1
	}

	// SDL_ttf reports min_y and max_y as y-up distances from the baseline, so
	// the top of the ink is -max_y in screen coordinates. A descender makes
	// min_y negative, which is why the height is max_y - min_y rather than
	// max_y.
	placement := Glyph {
		font       = handle,
		char       = char,
		pixel_size = pixel_size,
		offset_x   = f32(min_x),
		offset_y   = -f32(max_y),
		advance    = f32(advance),
	}

	// Characters such as space have an advance but no ink at all.
	if max_x == min_x || max_y == min_y {
		return atlas_commit_glyph(ui, placement)
	}

	// TTF_IMAGE_ALPHA returns the ink rectangle only, whose size matches
	// (max_x - min_x) by (max_y - min_y). The surface is ARGB8888 with white
	// RGB; coverage is the alpha channel, which is all the atlas keeps, so one
	// glyph serves every colour.
	image_type := SDL_TTF.ImageType.ALPHA
	surface := SDL_TTF.GetGlyphImage(font, char, &image_type)
	if surface == nil {
		gpu_report_missing_glyph(ui, char)
		return atlas_commit_glyph(ui, placement)
	}
	defer SDL.DestroySurface(surface)

	width := int(surface.w)
	height := int(surface.h)
	assert(width == int(max_x - min_x), "atlas_add_glyph: ink width disagrees with metrics")
	assert(height == int(max_y - min_y), "atlas_add_glyph: ink height disagrees with metrics")

	page, page_index := atlas_select_page(ui, width, height)
	if page == nil {
		gpu_report_atlas_full(ui)
		return -1
	}
	x, y := atlas_reserve_rect(page, width, height)
	if !atlas_store_glyph(surface, page, x, y) {
		return -1
	}

	placement.x = u16(x)
	placement.y = u16(y)
	placement.width = u16(width)
	placement.height = u16(height)
	placement.page = page_index
	return atlas_commit_glyph(ui, placement)
}

// Creates the sampler every image uses. LINEAR with a LINEAR mip chain: a
// photograph is resampled to whatever size the layout chose, and with only one
// level a 1600-wide photo drawn at 130 pixels reads four texels out of every
// twenty-five, which is the noise that shimmers when it moves.
gpu_create_image_sampler :: proc(using ui: ^State) -> bool {
	gpu.image_sampler = SDL.CreateGPUSampler(gpu.device, {
		min_filter     = .LINEAR,
		mag_filter     = .LINEAR,
		mipmap_mode    = .LINEAR,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
		max_anisotropy = 1,
		min_lod        = 0,
		// Effectively unbounded: the chain length is what actually limits the
		// level, and a sampler is shared by images of different sizes.
		max_lod        = 1000,
	})
	if gpu.image_sampler == nil {
		log_error(
			"SDL_GPU: failed to create the image sampler",
			sdl_error(),
			"LINEAR with CLAMP_TO_EDGE is core everywhere; the device is likely lost",
		)
		return false
	}
	return true
}

// Resolves the handle Clay carries back to the pool entry that created it. The
// pointer is not trusted: a stale handle, or one that outlived its loader,
// would otherwise be read as a GPU texture handle.
gpu_image_entry :: proc(using ui: ^State, image: rawptr) -> ^GpuImage {
	if image == nil {
		return nil
	}
	address := uintptr(image)
	for i in 0 ..< image_count {
		if uintptr(&image_pool[i]) == address {
			return &image_pool[i]
		}
	}
	return nil
}

// Decodes one file and uploads it as a mipmapped sRGB texture. Split from the
// pool bookkeeping so that device recovery can rebuild a texture from exactly
// the arguments the first load used, without the layout handing anything back.
gpu_create_image_texture :: proc(
	using ui: ^State,
	path: cstring,
) -> (texture: ^SDL.GPUTexture, width, height: u32, ok: bool) {
	assert(path != nil, "gpu_create_image_texture: path must not be nil")
	assert(gpu.device != nil, "gpu_create_image_texture: no device")

	loaded := SDL_IMG.Load(path)
	if loaded == nil {
		log_error(
			fmt.tprintf("SDL_image: failed to load %s", path),
			sdl_error(),
			"the path is relative to the working directory; run from the project root",
		)
		return nil, 0, 0, false
	}
	defer SDL.DestroySurface(loaded)

	// RGBA32 reads bytes in memory as red, green, blue, alpha, which is what
	// the texture format expects on a little-endian host. Converting here keeps
	// the upload free of per-format branches.
	rgba := SDL.ConvertSurface(loaded, .RGBA32)
	if rgba == nil {
		log_error(
			fmt.tprintf("SDL: failed to convert %s to RGBA32", path),
			sdl_error(),
			"PNG and JPEG both convert; the surface may be corrupt",
		)
		return nil, 0, 0, false
	}
	defer SDL.DestroySurface(rgba)

	width = u32(rgba.w)
	height = u32(rgba.h)
	texture = SDL.CreateGPUTexture(gpu.device, {
		type                 = .D2,
		format               = IMAGE_TEXTURE_FORMAT,
		usage                = {.SAMPLER},
		width                = width,
		height               = height,
		layer_count_or_depth = 1,
		num_levels           = gpu_mip_level_count(width, height),
		sample_count         = ._1,
	})
	if texture == nil {
		log_error(
			fmt.tprintf("SDL_GPU: failed to allocate a %vx%v texture", width, height),
			sdl_error(),
			fmt.tprintf("%s needs %v bytes; check the driver's memory budget",
				path, width * height * IMAGE_BYTES_PER_PIXEL),
		)
		return nil, 0, 0, false
	}

	if !gpu_upload_image(ui, rgba, texture) {
		SDL.ReleaseGPUTexture(gpu.device, texture)
		return nil, 0, 0, false
	}
	return texture, width, height, true
}

// Records where an image came from. The pool entry outlives the texture, so the
// path is what lets recovery rebuild one without the layout knowing it happened.
gpu_store_image_path :: proc(entry: ^GpuImage, path: cstring) -> bool {
	assert(entry != nil, "gpu_store_image_path: entry must not be nil")
	assert(path != nil, "gpu_store_image_path: path must not be nil")
	source := string(path)
	// The terminator is part of the budget, so the buffer is always a C string.
	if len(source) + 1 > IMAGE_PATH_MAX {
		log_error(
			fmt.tprintf("SDL_GPU: the path to %s is too long to remember", source),
			fmt.tprintf("IMAGE_PATH_MAX holds %d bytes including the terminator", IMAGE_PATH_MAX),
			"raise IMAGE_PATH_MAX; it is a fixed buffer so recovery never allocates",
		)
		return false
	}
	entry.path = {}
	mem.copy(&entry.path[0], raw_data(source), len(source))
	entry.path_length = len(source)
	return true
}

// Rebuilds every pooled texture from the file it was loaded from. This runs
// once after a device is replaced: the handles are addresses into the pool, so
// the layout keeps using the same pointers and never learns about the reset.
gpu_reload_images :: proc(using ui: ^State) {
	assert(gpu.device != nil, "gpu_reload_images: no device")
	for i in 0 ..< image_count {
		entry := &image_pool[i]
		// A live texture was never released, and an entry without a path was
		// not loaded by this backend, so neither can be rebuilt.
		if entry.texture != nil || entry.path_length == 0 {
			continue
		}
		texture, width, height, ok := gpu_create_image_texture(
			ui, cstring(raw_data(entry.path[:])),
		)
		if !ok {
			log_warning(
				fmt.tprintf("SDL_GPU: could not reload %s after the device was rebuilt",
					cstring(raw_data(entry.path[:]))),
				"that element draws nothing until the program is restarted",
				"the file may have moved or changed since it was first loaded",
			)
			continue
		}
		entry.texture = texture
		entry.width = width
		entry.height = height
	}
}

// Copies a converted surface into a tightly packed destination. Rows are copied
// one at a time because a surface may pad each row to an alignment, while the
// GPU upload is told pixels_per_row = width and therefore expects no padding.
gpu_copy_surface_rows :: proc(surface: ^SDL.Surface, destination: [^]u8) -> bool {
	assert(surface != nil, "gpu_copy_surface_rows: surface must not be nil")
	assert(destination != nil, "gpu_copy_surface_rows: destination must not be nil")

	height := int(surface.h)
	row_bytes := int(surface.w) * IMAGE_BYTES_PER_PIXEL

	if !SDL.LockSurface(surface) {
		log_error(
			"SDL_GPU: failed to lock the converted image surface",
			sdl_error(),
			"the surface is not writable; ConvertSurface should return a fresh one",
		)
		return false
	}
	defer SDL.UnlockSurface(surface)

	source := cast([^]u8)surface.pixels
	pitch := int(surface.pitch)
	for row in 0 ..< height {
		mem.copy(destination[row * row_bytes:], source[row * pitch:], row_bytes)
	}
	return true
}

// Number of levels in a full mip chain: halve both axes until both are one.
gpu_mip_level_count :: proc(width: u32, height: u32) -> u32 {
	assert(width > 0, "gpu_mip_level_count: width must be positive")
	assert(height > 0, "gpu_mip_level_count: height must be positive")

	level_count := u32(1)
	level_width := width
	level_height := height
	for level_width > 1 || level_height > 1 {
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
		level_count += 1
	}
	return level_count
}

// Halves one level into the next with a 2x2 box filter, which is the whole
// definition of a mip chain: each texel below is the average of the four it
// covers above.
//
// The average is taken in linear light, not on the stored bytes. Those bytes are
// sRGB-encoded, so a plain byte average weights a dark texel more heavily than
// a bright one and pulls every mid-tone towards black; decoding first is what
// makes a downscaled photograph keep the brightness of the original. RGB uses
// the tables above; alpha is linear already and averages directly.
//
// Odd dimensions clamp the second sample rather than reading past the row, so an
// odd-sized image still halves cleanly.
gpu_downsample_level :: proc(
	using ui: ^State,
	source: [^]u8,
	source_width: u32,
	source_height: u32,
	destination: [^]u8,
) -> (width: u32, height: u32) {
	assert(source != nil, "gpu_downsample_level: source must not be nil")
	assert(destination != nil, "gpu_downsample_level: destination must not be nil")
	assert(source_width > 0, "gpu_downsample_level: source width must be positive")
	assert(source_height > 0, "gpu_downsample_level: source height must be positive")
	assert(source_width > 1 || source_height > 1, "gpu_downsample_level: no mip below 1x1")

	width = max(source_width / 2, 1)
	height = max(source_height / 2, 1)

	for y in 0 ..< height {
		row_below := min(y * 2 + 1, source_height - 1)
		for x in 0 ..< width {
			column_right := min(x * 2 + 1, source_width - 1)

			texels := [4][^]u8{
				source[(y * 2 * source_width + x * 2) * IMAGE_BYTES_PER_PIXEL:],
				source[(y * 2 * source_width + column_right) * IMAGE_BYTES_PER_PIXEL:],
				source[(row_below * source_width + x * 2) * IMAGE_BYTES_PER_PIXEL:],
				source[(row_below * source_width + column_right) * IMAGE_BYTES_PER_PIXEL:],
			}

			// One sum per sRGB channel. The alpha byte is summed separately so
			// it never passes through the transfer tables.
			linear_sum := [IMAGE_ALPHA_CHANNEL]u32{}
			alpha_sum := u32(0)
			for texel in texels {
				for channel in 0 ..< IMAGE_ALPHA_CHANNEL {
					linear_sum[channel] += u32(srgb_byte_to_linear[texel[channel]])
				}
				alpha_sum += u32(texel[IMAGE_ALPHA_CHANNEL])
			}

			target := destination[(y * width + x) * IMAGE_BYTES_PER_PIXEL:]
			for channel in 0 ..< IMAGE_ALPHA_CHANNEL {
				target[channel] = linear_to_srgb_byte[linear_sum[channel] / u32(len(texels))]
			}
			target[IMAGE_ALPHA_CHANNEL] = u8(alpha_sum / u32(len(texels)))
		}
	}
	return width, height
}

// Copies one converted surface into its texture and waits for the copy to
// finish, because the transfer buffer is released on return. That wait happens
// once per image at startup rather than once per frame.
//
// The whole mip chain is built here, in the staging buffer, before anything is
// uploaded: level 0 comes from the surface and every level below it is a box
// filter of the one above. Without a chain, a 1600-wide photo drawn at 130
// pixels samples four texels out of every twenty-five and discards the rest,
// which is the noise that shimmers when it moves.
gpu_upload_image :: proc(using ui: ^State, surface: ^SDL.Surface,
	texture: ^SDL.GPUTexture) -> bool {
	assert(surface != nil, "gpu_upload_image: surface must not be nil")
	assert(texture != nil, "gpu_upload_image: texture must not be nil")

	width := u32(surface.w)
	height := u32(surface.h)
	level_count := gpu_mip_level_count(width, height)

	// Every level is a quarter of the one above, so the chain is just under four
	// thirds of level 0. Summed rather than scaled by 4/3 so that odd dimensions
	// cannot run the staging buffer short by a texel.
	size := u32(0)
	level_width := width
	level_height := height
	for level in 0 ..< level_count {
		size += level_width * level_height * IMAGE_BYTES_PER_PIXEL
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
	}

	transfer := SDL.CreateGPUTransferBuffer(gpu.device, {usage = .UPLOAD, size = size})
	if transfer == nil {
		log_error(
			"SDL_GPU: failed to create the image upload buffer",
			sdl_error(),
			fmt.tprintf("one %dx%d image plus its mips needs %v bytes", width, height, size),
		)
		return false
	}
	defer SDL.ReleaseGPUTransferBuffer(gpu.device, transfer)

	mapped := SDL.MapGPUTransferBuffer(gpu.device, transfer, true)
	if mapped == nil {
		log_error(
			"SDL_GPU: failed to map the image upload buffer",
			sdl_error(),
			"the device may be lost; this image is not drawn",
		)
		return false
	}

	if !gpu_copy_surface_rows(surface, cast([^]u8)mapped) {
		SDL.UnmapGPUTransferBuffer(gpu.device, transfer)
		return false
	}

	// Level n is read to produce level n+1, and the ranges never overlap, so the
	// chain is built in place inside the staging buffer.
	pixels := cast([^]u8)mapped
	source_offset := u32(0)
	source_width := width
	source_height := height
	destination_offset := width * height * IMAGE_BYTES_PER_PIXEL
	for level in 1 ..< level_count {
		next_width, next_height := gpu_downsample_level(
			ui, pixels[source_offset:],
			source_width,
			source_height,
			pixels[destination_offset:],
		)
		source_offset = destination_offset
		source_width = next_width
		source_height = next_height
		destination_offset += next_width * next_height * IMAGE_BYTES_PER_PIXEL
	}

	// SDL requires the buffer to be unmapped before upload commands are encoded,
	// so this cannot wait for a defer: that would run after the copy pass.
	SDL.UnmapGPUTransferBuffer(gpu.device, transfer)
	return gpu_submit_image_copy(ui, transfer, texture, width, height, level_count)
}

// Runs the copy pass and waits for it, because the caller releases the staged
// buffer when this returns. One startup wait per image keeps the code free of
// a fence the frame loop would have to respect.
gpu_submit_image_copy :: proc(
	using ui: ^State,
	transfer: ^SDL.GPUTransferBuffer,
	texture: ^SDL.GPUTexture,
	width: u32,
	height: u32,
	level_count: u32,
) -> bool {
	assert(transfer != nil, "gpu_submit_image_copy: transfer must not be nil")
	assert(texture != nil, "gpu_submit_image_copy: texture must not be nil")
	assert(level_count > 0, "gpu_submit_image_copy: a texture has at least one level")

	command_buffer := SDL.AcquireGPUCommandBuffer(gpu.device)
	if command_buffer == nil {
		log_error(
			"SDL_GPU: failed to acquire a command buffer for the image upload",
			sdl_error(),
			"the device may be lost; this image is not drawn",
		)
		return false
	}

	copy_pass := SDL.BeginGPUCopyPass(command_buffer)
	offset := u32(0)
	level_width := width
	level_height := height
	for level in 0 ..< level_count {
		SDL.UploadToGPUTexture(
			copy_pass,
			{
				transfer_buffer = transfer,
				offset          = offset,
				pixels_per_row  = level_width,
				rows_per_layer  = level_height,
			},
			{
				texture   = texture,
				mip_level = level,
				w         = level_width,
				h         = level_height,
				d         = 1,
			},
			// cycle is false: the texture was never bound, so there is nothing
			// to preserve. With true, SDL cycles the allocation per level and
			// the levels copied before it are lost: the image then samples as
			// zero and draws fully transparent.
			false,
		)
		offset += level_width * level_height * IMAGE_BYTES_PER_PIXEL
		level_width = max(level_width / 2, 1)
		level_height = max(level_height / 2, 1)
	}
	SDL.EndGPUCopyPass(copy_pass)

	if !SDL.SubmitGPUCommandBuffer(command_buffer) {
		log_error(
			"SDL_GPU: failed to submit the image upload",
			sdl_error(),
			"the device is in an error state; this image is not drawn",
		)
		return false
	}
	if !SDL.WaitForGPUIdle(gpu.device) {
		log_warning(
			"SDL_GPU: the device did not go idle after an image upload",
			sdl_error(),
			"the upload buffer is released anyway; the driver may report in-flight use",
		)
	}
	return true
}

// One instance per image command. The quad covers the element's bounding box
// and the shader masks the texel with the same rounded box it uses for fills,
// so a picture takes Clay's corner radii and a border or overlay drawn after it
// composites on top in Clay's order.
gpu_append_image :: proc(
	using ui: ^State,
	command: CLAY.RenderCommand,
	clip: ClipRect,
	scale: f32,
	overlay: [4]f32,
	instance_count: ^int,
) {
	data := command.renderData.image
	ref := cast(^Image_Ref)data.imageData
	if ref == nil || ref.magic != IMAGE_REF_MAGIC {
		gpu_report_unknown_image(ui)
		return
	}
	entry := gpu_image_entry(ui, ref.image)
	if entry == nil || entry.texture == nil {
		gpu_report_unknown_image(ui)
		return
	}

	slot := gpu_sampler_slot(ui, entry.texture, gpu.image_sampler, u32(instance_count^))

	_ = gpu_append_instance(ui, {
		bounds       = device_pixel_rect(command.boundingBox, scale),
		radii        = quad_radii(data.cornerRadius, scale),
		fill         = {0, 0, 0, 0}, // unused: the texel supplies the colour
		border_color = {0, 0, 0, 0},
		border_width = {0, 0, 0, 0},
		uv_rect      = image_uv_rect(ref, entry, command.boundingBox),
		clip         = clip,
		kind         = KIND_IMAGE,
		texture_slot = u32(slot),
		overlay      = overlay,
	}, instance_count)
}

// The part of the texture a box shows, as (u0, v0, u1, v1): the vertex shader
// interpolates the two corners. Stretch is the whole texture, which is what
// Clay draws on its own. Cover keeps the source's aspect ratio, so the axis
// with less room decides the scale and a portrait in a square box shows a square
// slice of it instead of being squashed.
//
// Focus slides that slice along the overshoot only, as a fraction of it, and
// zoom shrinks the slice about the same point. The slice is clamped inside the
// texture, because a focus at the edge or a wide box could otherwise ask for
// texels that do not exist and CLAMP_TO_EDGE would smear the last row.
image_uv_rect :: proc(ref: ^Image_Ref, entry: ^GpuImage, box: CLAY.BoundingBox) -> [4]f32 {
	assert(ref != nil, "image_uv_rect: ref must not be nil")
	assert(entry != nil, "image_uv_rect: entry must not be nil")
	assert(entry.width > 0, "image_uv_rect: image width must be positive")
	assert(entry.height > 0, "image_uv_rect: image height must be positive")

	if ref.fit != .Cover || box.width <= 0 || box.height <= 0 {
		return {0, 0, 1, 1}
	}

	source_width  := f32(entry.width)
	source_height := f32(entry.height)
	// Cover is the larger of the two scales: it is the one that leaves no gap.
	scale := max(box.width / source_width, box.height / source_height)
	zoom  := max(ref.zoom, 1)
	width  := min(box.width / (scale * zoom), source_width)
	height := min(box.height / (scale * zoom), source_height)
	// Only the overshoot can move, so a source and a box of the same shape has
	// nowhere to slide and focus changes nothing.
	left := clamp(ref.focus.x, 0, 1) * (source_width - width)
	top  := clamp(ref.focus.y, 0, 1) * (source_height - height)
	return {
		left / source_width,
		top / source_height,
		(left + width) / source_width,
		(top + height) / source_height,
	}
}

// Every batch owns a contiguous instance range and its own texture table. The
// split happens before an instance that needs a new texture is appended,
// preserving every intervening glyph, border and rectangle in Clay's order.
gpu_begin_batch :: proc(using ui: ^State, first_instance: u32) {
	assert(gpu.batch_count < GPU_BATCH_CAPACITY, "gpu_begin_batch: capacity exceeded")
	assert(first_instance < QUAD_INSTANCE_CAPACITY, "gpu_begin_batch: no instance space left")
	if gpu.batch_count > 0 {
		previous := &gpu.batches[gpu.batch_count - 1]
		// A new batch only starts once the previous one has used every slot,
		// and each filled slot needed at least one instance to claim it.
		assert(previous.texture_count == SAMPLER_SLOT_CAPACITY)
		assert(previous.instance_count >= SAMPLER_SLOT_CAPACITY)
		assert(previous.first_instance + previous.instance_count == first_instance)
	}
	gpu.batch_count += 1
	batch := &gpu.batches[gpu.batch_count - 1]
	batch^ = {first_instance = first_instance}
}

// Existing textures reuse their slot. A seventeenth distinct texture starts a
// new batch, where slot zero can mean a different page or photograph without
// changing the quads already recorded in the previous batch.
gpu_sampler_slot :: proc(
	using ui: ^State,
	texture: ^SDL.GPUTexture,
	sampler: ^SDL.GPUSampler,
	instance_count: u32,
) -> int {
	assert(texture != nil, "gpu_sampler_slot: texture must not be nil")
	assert(sampler != nil, "gpu_sampler_slot: sampler must not be nil")
	assert(gpu.batch_count > 0, "gpu_sampler_slot: no active batch")
	batch := &gpu.batches[gpu.batch_count - 1]

	for slot in 0 ..< batch.texture_count {
		if batch.textures[slot] == texture {
			// A texture always arrives with the same sampler, because the one
			// that suits it is a property of what it holds, not of the draw.
			assert(batch.samplers[slot] == sampler,
				"gpu_sampler_slot: one texture bound with two samplers")
			return int(slot)
		}
	}
	if batch.texture_count == SAMPLER_SLOT_CAPACITY {
		gpu_begin_batch(ui, instance_count)
		batch = &gpu.batches[gpu.batch_count - 1]
	}
	batch.textures[batch.texture_count] = texture
	batch.samplers[batch.texture_count] = sampler
	batch.texture_count += 1
	return int(batch.texture_count - 1)
}


gpu_report_unknown_image :: proc(using ui: ^State) {
	if .Unknown_Image in warnings {
		return
	}
	warnings += {.Unknown_Image}
	log_warning(
		"SDL_GPU: an image command carries a handle this backend did not create",
		"the image is not drawn",
		"load images with img",
	)
}
