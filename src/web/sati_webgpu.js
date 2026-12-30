// Sati WebGPU Compute Renderer (Zero-Dependency ES Module)
// Uses powerPreference: "low-power" (iGPU) by default, matching Sati's desktop DEFAULT_WINDOW.gpu = .Integrated.

const ATLAS_SIZE = 2048;

const COMPUTE_WGSL = /* wgsl */ `
const CMD_RECT     : u32 = 0u;
const CMD_BORDER   : u32 = 1u;
const CMD_SHADOW   : u32 = 2u;
const CMD_GLYPH    : u32 = 3u;
const CMD_LINE     : u32 = 4u;
const CMD_CIRCLE   : u32 = 5u;
const CMD_RING     : u32 = 6u;
const CMD_TRIANGLE : u32 = 7u;
const CMD_DIAMOND  : u32 = 8u;

const FLAG_GRADIENT : u32 = 1u << 0u;
const FLAG_INSET    : u32 = 1u << 2u;

const PI : f32 = 3.14159265358979323846;

struct GPUCommand {
	bbox : vec4<f32>, // x0, y0, x1, y1 (physical pixels)
	meta : vec4<u32>, // kind, flags, clip_off, aux_off
	p0   : vec4<f32>, // solid RGBA (or grad_off in x when FLAG_GRADIENT), or extra params
	p1   : vec4<f32>, // corner radii (tl, tr, br, bl) or uv rect or extra params
};

struct Params {
	dims        : vec4<u32>, // width, height, cmd_count, 0
	clear_color : vec4<f32>, // straight sRGB RGBA
};

@group(0) @binding(0) var<uniform> params : Params;
@group(0) @binding(1) var<storage, read> cmds : array<GPUCommand>;
@group(0) @binding(2) var<storage, read> aux  : array<vec4<f32>>;
@group(0) @binding(3) var glyph_atlas : texture_2d<f32>;
@group(0) @binding(4) var out_tex : texture_storage_2d<rgba8unorm, write>;

fn sd_rounded_box(p : vec2<f32>, b : vec2<f32>, r : vec4<f32>) -> f32 {
	// r = (tl, tr, br, bl)
	let rx = select(r.xw, r.yz, p.x > 0.0);
	let rad = select(rx.x, rx.y, p.y > 0.0);
	let q = abs(p) - b + vec2<f32>(rad);
	return min(max(q.x, q.y), 0.0) + length(max(q, vec2<f32>(0.0))) - rad;
}

fn eval_gradient(grad_off : u32, pos : vec2<f32>) -> vec4<f32> {
	// aux[grad_off + 0] = (kind, count, angle_rad, 0)
	// aux[grad_off + 1] = (bx, by, bw, bh)
	// aux[grad_off + 2..5] = stop colors (r, g, b, a)
	// aux[grad_off + 6]    = stop offsets (o0, o1, o2, o3)
	let header = aux[grad_off];
	let gb     = aux[grad_off + 1u];
	let kind   = u32(header.x + 0.5);
	let count  = max(u32(header.y + 0.5), 1u);
	let angle  = header.z;

	let bw = max(gb.z, 1.0);
	let bh = max(gb.w, 1.0);
	let uv = (pos - gb.xy) / vec2<f32>(bw, bh);

	var t : f32 = 0.0;
	if (kind == 1u) {
		// Linear gradient (CSS/Sati angle: 0deg = bottom-to-top, 90deg = left-to-right)
		let dx = sin(angle);
		let dy = -cos(angle);
		let half_span = abs(dx) * 0.5 + abs(dy) * 0.5;
		let rel = uv - vec2<f32>(0.5, 0.5);
		t = clamp(dot(rel, vec2<f32>(dx, dy)) / max(2.0 * half_span, 0.0001) + 0.5, 0.0, 1.0);
	} else if (kind == 2u) {
		// Radial gradient
		let center = vec2<f32>(header.w, 0.5);
		let d = uv - vec2<f32>(0.5, 0.5);
		t = clamp(length(d) * 2.0, 0.0, 1.0);
		_ = center;
	} else if (kind == 3u) {
		// Sweep (conic) gradient
		let d = uv - vec2<f32>(0.5, 0.5);
		var a = atan2(d.y, d.x) - angle;
		a = a - floor(a / (2.0 * PI)) * (2.0 * PI);
		t = clamp(a / (2.0 * PI), 0.0, 1.0);
	}

	let offs = aux[grad_off + 6u];
	let o_arr = array<f32, 4>(offs.x, offs.y, offs.z, offs.w);
	let c0 = aux[grad_off + 2u];
	if (count == 1u || t <= o_arr[0]) { return c0; }

	var prev_c = c0;
	var prev_o = o_arr[0];
	for (var i : u32 = 1u; i < min(count, 4u); i = i + 1u) {
		let cur_c = aux[grad_off + 2u + i];
		let cur_o = o_arr[i];
		if (t <= cur_o) {
			let f = clamp((t - prev_o) / max(cur_o - prev_o, 0.0001), 0.0, 1.0);
			return mix(prev_c, cur_c, f);
		}
		prev_c = cur_c;
		prev_o = cur_o;
	}
	return prev_c;
}

fn eval_fill(cmd : GPUCommand, pos : vec2<f32>) -> vec4<f32> {
	if ((cmd.meta.y & FLAG_GRADIENT) != 0u) {
		return eval_gradient(u32(cmd.p0.x + 0.5), pos);
	}
	return cmd.p0;
}

fn blend_over(dst : vec4<f32>, src_straight : vec4<f32>, cov : f32) -> vec4<f32> {
	let a = clamp(src_straight.a * cov, 0.0, 1.0);
	if (a <= 0.0) { return dst; }
	let src_pm = vec4<f32>(src_straight.rgb * a, a);
	return src_pm + dst * (1.0 - a);
}

fn sd_segment(p : vec2<f32>, a : vec2<f32>, b : vec2<f32>) -> f32 {
	let pa = p - a;
	let ba = b - a;
	let h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h);
}

@compute @workgroup_size(16, 16, 1)
fn main(@builtin(global_invocation_id) gid : vec3<u32>) {
	let w = params.dims.x;
	let h = params.dims.y;
	if (gid.x >= w || gid.y >= h) { return; }

	let pos = vec2<f32>(f32(gid.x) + 0.5, f32(gid.y) + 0.5);
	let cc = params.clear_color;
	var color = vec4<f32>(cc.rgb * cc.a, cc.a);

	let n = params.dims.z;
	for (var i : u32 = 0u; i < n; i = i + 1u) {
		let cmd = cmds[i];
		if (pos.x < cmd.bbox.x || pos.x > cmd.bbox.z || pos.y < cmd.bbox.y || pos.y > cmd.bbox.w) {
			continue;
		}
		// Clip rect check (clip_off != 0xFFFFFFFF)
		if (cmd.meta.z != 0xFFFFFFFFu) {
			let clip = aux[cmd.meta.z];
			if (pos.x < clip.x || pos.x > clip.z || pos.y < clip.y || pos.y > clip.w) {
				continue;
			}
		}

		let kind = cmd.meta.x;
		if (kind == CMD_RECT) {
			let center = 0.5 * (cmd.bbox.xy + cmd.bbox.zw);
			let half_s = 0.5 * (cmd.bbox.zw - cmd.bbox.xy);
			let d = sd_rounded_box(pos - center, half_s, cmd.p1);
			let cov = clamp(0.5 - d, 0.0, 1.0);
			if (cov > 0.0) {
				color = blend_over(color, eval_fill(cmd, pos), cov);
			}
		} else if (kind == CMD_BORDER) {
			let center = 0.5 * (cmd.bbox.xy + cmd.bbox.zw);
			let half_s = 0.5 * (cmd.bbox.zw - cmd.bbox.xy);
			let d_out = sd_rounded_box(pos - center, half_s, cmd.p1);
			let bw = aux[cmd.meta.w]; // left, top, right, bottom
			let in_min = cmd.bbox.xy + bw.xy;
			let in_max = cmd.bbox.zw - bw.zw;
			let in_center = 0.5 * (in_min + in_max);
			let in_half = max(0.5 * (in_max - in_min), vec2<f32>(0.0));
			let avg_w = 0.25 * (bw.x + bw.y + bw.z + bw.w);
			let in_r = max(cmd.p1 - vec4<f32>(avg_w), vec4<f32>(0.0));
			let d_in = sd_rounded_box(pos - in_center, in_half, in_r);
			let d = max(d_out, -d_in);
			let cov = clamp(0.5 - d, 0.0, 1.0);
			if (cov > 0.0) {
				color = blend_over(color, eval_fill(cmd, pos), cov);
			}
		} else if (kind == CMD_SHADOW) {
			let box_rect = aux[cmd.meta.w];
			let sh_param = aux[cmd.meta.w + 1u]; // blur, spread, 0, 0
			let blur = max(sh_param.x, 1.0);
			let center = 0.5 * (box_rect.xy + box_rect.zw);
			let half_s = 0.5 * (box_rect.zw - box_rect.xy);
			let d = sd_rounded_box(pos - center, half_s, cmd.p1);
			let cov = 1.0 - smoothstep(-blur * 0.5, blur * 0.75, d);
			if (cov > 0.0) {
				color = blend_over(color, eval_fill(cmd, pos), cov);
			}
		} else if (kind == CMD_GLYPH) {
			// cmd.p1 = (u0, v0, u1, v1) in atlas texels
			let t = (pos - cmd.bbox.xy) / max(cmd.bbox.zw - cmd.bbox.xy, vec2<f32>(1.0));
			let texel = vec2<i32>(mix(cmd.p1.xy, cmd.p1.zw, clamp(t, vec2<f32>(0.0), vec2<f32>(1.0))));
			let alpha = textureLoad(glyph_atlas, texel, 0).r;
			if (alpha > 0.0) {
				color = blend_over(color, eval_fill(cmd, pos), alpha);
			}
		} else if (kind == CMD_LINE) {
			let d = sd_segment(pos, cmd.p1.xy, cmd.p1.zw) - aux[cmd.meta.w].x * 0.5;
			let cov = clamp(0.5 - d, 0.0, 1.0);
			if (cov > 0.0) { color = blend_over(color, eval_fill(cmd, pos), cov); }
		} else if (kind == CMD_CIRCLE) {
			let d = length(pos - cmd.p1.xy) - cmd.p1.z;
			let cov = clamp(0.5 - d, 0.0, 1.0);
			if (cov > 0.0) { color = blend_over(color, eval_fill(cmd, pos), cov); }
		} else if (kind == CMD_RING) {
			let d = abs(length(pos - cmd.p1.xy) - cmd.p1.z) - cmd.p1.w * 0.5;
			let cov = clamp(0.5 - d, 0.0, 1.0);
			if (cov > 0.0) { color = blend_over(color, eval_fill(cmd, pos), cov); }
		} else if (kind == CMD_DIAMOND) {
			let c = 0.5 * (cmd.bbox.xy + cmd.bbox.zw);
			let hs = max(0.5 * (cmd.bbox.zw - cmd.bbox.xy), vec2<f32>(1.0));
			let q = abs(pos - c) / hs;
			let d = (q.x + q.y - 1.0) * min(hs.x, hs.y) * 0.7071;
			let cov = clamp(0.5 - d, 0.0, 1.0);
			if (cov > 0.0) { color = blend_over(color, eval_fill(cmd, pos), cov); }
		}
	}

	textureStore(out_tex, vec2<i32>(gid.xy), color);
}
`;

const BLIT_WGSL = /* wgsl */ `
@group(0) @binding(0) var src_tex : texture_2d<f32>;

@vertex
fn vs_main(@builtin(vertex_index) vid : u32) -> @builtin(position) vec4<f32> {
	var pos = array<vec2<f32>, 3>(
		vec2<f32>(-1.0, -3.0),
		vec2<f32>( 3.0,  1.0),
		vec2<f32>(-1.0,  1.0),
	);
	return vec4<f32>(pos[vid], 0.0, 1.0);
}

@fragment
fn fs_main(@builtin(position) frag_coord : vec4<f32>) -> @location(0) vec4<f32> {
	return textureLoad(src_tex, vec2<i32>(frag_coord.xy), 0);
}
`;

export function createSatiWebGPU(canvas, memBufFn) {
	let ready = false;
	let device = null;
	let ctx = null;
	let format = "bgra8unorm";
	let computePipeline = null;
	let blitPipeline = null;
	let paramsBuf = null;
	let cmdBuf = null;
	let cmdCap = 0;
	let auxBuf = null;
	let auxCap = 0;
	let atlasTex = null;
	let outTex = null;
	let outW = 0;
	let outH = 0;

	async function init(powerPreference = "low-power") {
		if (!navigator.gpu) return false;
		try {
			const adapter = await navigator.gpu.requestAdapter({ powerPreference });
			if (!adapter) return false;
			device = await adapter.requestDevice();
			ctx = canvas.getContext("webgpu");
			if (!ctx) return false;
			format = navigator.gpu.getPreferredCanvasFormat();
			ctx.configure({ device, format, alphaMode: "premultiplied" });

			const computeMod = device.createShaderModule({ code: COMPUTE_WGSL });
			computePipeline = device.createComputePipeline({
				layout: "auto",
				compute: { module: computeMod, entryPoint: "main" },
			});
			const blitMod = device.createShaderModule({ code: BLIT_WGSL });
			blitPipeline = device.createRenderPipeline({
				layout: "auto",
				vertex: { module: blitMod, entryPoint: "vs_main" },
				fragment: { module: blitMod, entryPoint: "fs_main", targets: [{ format }] },
			});

			paramsBuf = device.createBuffer({
				size: 32,
				usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST,
			});
			atlasTex = device.createTexture({
				size: [ATLAS_SIZE, ATLAS_SIZE, 1],
				format: "r8unorm",
				usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST,
			});
			ready = true;
			return true;
		} catch (e) {
			console.warn("[Sati WebGPU] Unavailable, falling back to Canvas2D:", e);
			ready = false;
			return false;
		}
	}

	function ensureBuffers(cmdBytes, auxBytes, w, h) {
		const needCmd = Math.max(64, cmdBytes);
		if (!cmdBuf || needCmd > cmdCap) {
			cmdBuf?.destroy();
			cmdCap = Math.max(needCmd, cmdCap * 2, 4096);
			cmdBuf = device.createBuffer({ size: cmdCap, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
		}
		const needAux = Math.max(16, auxBytes);
		if (!auxBuf || needAux > auxCap) {
			auxBuf?.destroy();
			auxCap = Math.max(needAux, auxCap * 2, 4096);
			auxBuf = device.createBuffer({ size: auxCap, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
		}
		if (!outTex || outW !== w || outH !== h) {
			outTex?.destroy();
			outW = w;
			outH = h;
			outTex = device.createTexture({
				size: [w, h, 1],
				format: "rgba8unorm",
				usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.TEXTURE_BINDING,
			});
		}
	}

	const imports = {
		wgpu_is_ready() { return ready ? 1 : 0; },
		wgpu_upload_glyph(x, y, w, h, pixelsPtr) {
			if (!ready || !atlasTex || w <= 0 || h <= 0) return;
			const buf = memBufFn();
			if (!buf) return;
			const bytes = new Uint8Array(buf, pixelsPtr, w * h);
			device.queue.writeTexture(
				{ texture: atlasTex, origin: [x, y, 0] },
				bytes,
				{ bytesPerRow: w, rowsPerImage: h },
				[w, h, 1],
			);
		},
		wgpu_present_frame(cmdsPtr, cmdCount, auxPtr, auxCount, w, h, cr, cg, cb, ca) {
			if (!ready || w <= 0 || h <= 0) return 0;
			const buf = memBufFn();
			if (!buf) return 0;
			if (canvas.width !== w || canvas.height !== h) {
				canvas.width = w;
				canvas.height = h;
			}
			const cmdBytes = cmdCount * 64;
			const auxBytes = auxCount * 16;
			ensureBuffers(cmdBytes, auxBytes, w, h);

			const pData = new ArrayBuffer(32);
			new Uint32Array(pData, 0, 4).set([w, h, cmdCount, 0]);
			new Float32Array(pData, 16, 4).set([cr, cg, cb, ca]);
			device.queue.writeBuffer(paramsBuf, 0, pData);
			if (cmdBytes > 0) device.queue.writeBuffer(cmdBuf, 0, new Uint8Array(buf, cmdsPtr, cmdBytes));
			if (auxBytes > 0) device.queue.writeBuffer(auxBuf, 0, new Uint8Array(buf, auxPtr, auxBytes));

			const computeBG = device.createBindGroup({
				layout: computePipeline.getBindGroupLayout(0),
				entries: [
					{ binding: 0, resource: { buffer: paramsBuf } },
					{ binding: 1, resource: { buffer: cmdBuf } },
					{ binding: 2, resource: { buffer: auxBuf } },
					{ binding: 3, resource: atlasTex.createView() },
					{ binding: 4, resource: outTex.createView() },
				],
			});
			const blitBG = device.createBindGroup({
				layout: blitPipeline.getBindGroupLayout(0),
				entries: [{ binding: 0, resource: outTex.createView() }],
			});

			const enc = device.createCommandEncoder();
			const cpass = enc.beginComputePass();
			cpass.setPipeline(computePipeline);
			cpass.setBindGroup(0, computeBG);
			cpass.dispatchWorkgroups(Math.ceil(w / 16), Math.ceil(h / 16), 1);
			cpass.end();

			const view = ctx.getCurrentTexture().createView();
			const rpass = enc.beginRenderPass({
				colorAttachments: [{ view, loadOp: "clear", storeOp: "store", clearValue: { r: 0, g: 0, b: 0, a: 0 } }],
			});
			rpass.setPipeline(blitPipeline);
			rpass.setBindGroup(0, blitBG);
			rpass.draw(3);
			rpass.end();

			device.queue.submit([enc.finish()]);
			return 1;
		},
	};

	return { init, isReady: () => ready, imports };
}
