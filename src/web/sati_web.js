// Sati Web/WASM Runtime Host (Zero-Dependency ES Module)
// Bridges HTML5 Canvas2D (dirty-rect putImageData), OffscreenCanvas typography + FontFace,
// Pointer/Mouse/Multi-Touch/Wheel/Pinch/Keyboard/IME, Gamepad API, Clipboard, Haptics, and ARIA.

import { createSatiWebGPU } from "./sati_webgpu.js";
import { createSatiDOMRenderer } from "./sati_dom.js";

export function createSatiWebHost(canvas, options = {}) {
	let ctx2d = null;
	let canvas2d = null;
	let wasm = null;
	let memory = null;
	let rafPending = false;
	let imageData = null;
	let imgW = 0;
	let imgH = 0;
	let lastClipboard = "";

	function memBuf() {
		const m = memory || options.getMemory?.();
		return m ? m.buffer : null;
	}

	const wgpu = createSatiWebGPU(canvas, memBuf);
	const dom = createSatiDOMRenderer(canvas, memBuf);

	function ensureCtx2D() {
		if (ctx2d) return ctx2d;
		if (wgpu.isReady()) {
			canvas2d = document.createElement("canvas");
			Object.assign(canvas2d.style, {
				position: "fixed", inset: "0", width: "100vw", height: "100vh",
				display: "block", pointerEvents: "none",
			});
			document.body.appendChild(canvas2d);
			ctx2d = canvas2d.getContext("2d", { alpha: !!options.transparent, desynchronized: true });
		} else {
			canvas2d = canvas;
			ctx2d = canvas.getContext("2d", { alpha: !!options.transparent, desynchronized: true });
		}
		return ctx2d;
	}

	// Offscreen canvas for browser glyph measurement & rasterization.
	const glyphCanvas = document.createElement("canvas");
	glyphCanvas.width = 128;
	glyphCanvas.height = 128;
	const glyphCtx = glyphCanvas.getContext("2d", { willReadFrequently: true });
	const fontFamilies = new Map();
	const DEFAULT_FONT_STACK = 'system-ui, -apple-system, "Segoe UI", Roboto, "Noto Sans", sans-serif';

	// Hidden DOM input for mobile keyboard / IME composition.
	const imeInput = document.createElement("input");
	imeInput.type = "text";
	imeInput.autocomplete = "off";
	imeInput.autocapitalize = "off";
	imeInput.spellcheck = false;
	Object.assign(imeInput.style, {
		position: "fixed", opacity: "0", pointerEvents: "none",
		left: "-9999px", top: "0px", width: "1px", height: "1px",
	});
	document.body.appendChild(imeInput);

	// Visually-hidden ARIA live region for Semantics_Tree screen-reader announcements.
	const ariaLive = document.createElement("div");
	ariaLive.setAttribute("role", "status");
	ariaLive.setAttribute("aria-live", "polite");
	ariaLive.setAttribute("aria-atomic", "true");
	Object.assign(ariaLive.style, {
		position: "fixed", width: "1px", height: "1px", overflow: "hidden",
		clip: "rect(0 0 0 0)", whiteSpace: "nowrap",
	});
	document.body.appendChild(ariaLive);

	const decoder = new TextDecoder("utf-8");
	const encoder = new TextEncoder();

	function readStr(ptr, len) {
		const buf = memBuf();
		if (!buf || !ptr || len <= 0) return "";
		return decoder.decode(new Uint8Array(buf, ptr, len));
	}

	function scheduleRAF() {
		if (rafPending || !wasm) return;
		rafPending = true;
		requestAnimationFrame((nowMs) => {
			rafPending = false;
			if (wasm && wasm.sati_web_on_frame) wasm.sati_web_on_frame(nowMs);
		});
	}

	function fontCss(fontId, pixelSize) {
		const fam = fontFamilies.get(fontId) || DEFAULT_FONT_STACK;
		return `${pixelSize}px ${fam}`;
	}

	function mapMods(e) {
		let m = 0;
		if (e.shiftKey) m |= 1;
		if (e.ctrlKey)  m |= 2;
		if (e.altKey)   m |= 4;
		if (e.metaKey)  m |= 8;
		return m;
	}

	function mapKey(code) {
		// Matches Sati Key enum ordering for common keys.
		const table = {
			Backspace: 8, Tab: 9, Enter: 13, Escape: 27, Space: 32,
			ArrowLeft: 1, ArrowRight: 2, ArrowUp: 3, ArrowDown: 4,
			Home: 5, End: 6, PageUp: 7, PageDown: 10, Delete: 127,
		};
		if (code in table) return table[code];
		if (code.startsWith("Key") && code.length === 4) return code.charCodeAt(3);
		if (code.startsWith("Digit") && code.length === 6) return code.charCodeAt(5);
		return 0;
	}

	const CURSORS = [
		"default", "pointer", "text", "crosshair", "move",
		"ew-resize", "ns-resize", "nwse-resize", "nesw-resize",
		"not-allowed", "wait", "progress",
	];

	const imports = {
		sati_web: {
			canvas_init(w, h, titlePtr, titleLen) {
				const title = readStr(titlePtr, titleLen);
				if (title) document.title = title;
				const rect = canvas.getBoundingClientRect();
				const dpr = window.devicePixelRatio || 1;
				const lw = rect.width > 0 ? Math.round(rect.width) : w;
				const lh = rect.height > 0 ? Math.round(rect.height) : h;
				canvas.width = Math.max(1, Math.round(lw * dpr));
				canvas.height = Math.max(1, Math.round(lh * dpr));
			},
			canvas_present_rgba(rgbaPtr, w, h, dx, dy, dw, dh) {
				const c2d = ensureCtx2D();
				if (!c2d) return;
				if (canvas2d && canvas2d !== canvas) canvas2d.style.display = "block";
				if (canvas2d.width !== w || canvas2d.height !== h) {
					canvas2d.width = w;
					canvas2d.height = h;
				}
				if (!imageData || imgW !== w || imgH !== h) {
					imageData = c2d.createImageData(w, h);
					imgW = w; imgH = h;
				}
				const src = new Uint8ClampedArray(memBuf(), rgbaPtr, w * h * 4);
				imageData.data.set(src);
				c2d.putImageData(imageData, 0, 0, dx, dy, dw, dh);
			},
			request_frame() { scheduleRAF(); },
			schedule_frame_in(ms) { setTimeout(scheduleRAF, Math.max(0, ms)); },
			set_cursor(id) { canvas.style.cursor = CURSORS[id] || "default"; },
			set_pointer_lock(locked) {
				try {
					if (locked) canvas.requestPointerLock?.();
					else document.exitPointerLock?.();
					return 1;
				} catch { return 0; }
			},
			clipboard_write(ptr, len) {
				lastClipboard = readStr(ptr, len);
				navigator.clipboard?.writeText(lastClipboard).catch(() => {});
			},
			clipboard_read(outPtr, cap) {
				if (!lastClipboard || cap <= 0) return 0;
				const bytes = encoder.encode(lastClipboard);
				const n = Math.min(bytes.length, cap);
				new Uint8Array(memBuf(), outPtr, n).set(bytes.subarray(0, n));
				return n;
			},
			open_url(ptr, len) {
				const url = readStr(ptr, len);
				if (!url) return 0;
				window.open(url, "_blank", "noopener,noreferrer");
				return 1;
			},
			trigger_haptic(ms) {
				if (navigator.vibrate) { navigator.vibrate(ms); return 1; }
				return 0;
			},
			ime_sync(visible, x, y, w, h) {
				if (visible) {
					const rect = canvas.getBoundingClientRect();
					imeInput.style.left = `${rect.left + x}px`;
					imeInput.style.top = `${rect.top + y}px`;
					imeInput.style.width = `${Math.max(1, w)}px`;
					imeInput.style.height = `${Math.max(1, h)}px`;
					if (document.activeElement !== imeInput) imeInput.focus({ preventScroll: true });
				} else if (document.activeElement === imeInput) {
					imeInput.blur();
				}
			},
			get_metrics(outI32Ptr, outF32Ptr) {
				const rect = canvas.getBoundingClientRect();
				const i32 = new Int32Array(memBuf(), outI32Ptr, 4);
				const f32 = new Float32Array(memBuf(), outF32Ptr, 2);
				i32[0] = Math.max(1, Math.round(rect.width || canvas.clientWidth || 800));
				i32[1] = Math.max(1, Math.round(rect.height || canvas.clientHeight || 600));
				i32[2] = window.matchMedia?.("(prefers-color-scheme: dark)").matches ? 1 : 0;
				i32[3] = ("ontouchstart" in window || navigator.maxTouchPoints > 0) ? 1 : 0;
				f32[0] = window.devicePixelRatio || 1;
			},
			font_register_data(fontId, dataPtr, dataLen) {
				try {
					const bytes = new Uint8Array(memBuf(), dataPtr, dataLen).slice();
					const name = `sati_font_${fontId}`;
					const face = new FontFace(name, bytes);
					face.load().then((loaded) => {
						document.fonts.add(loaded);
						fontFamilies.set(fontId, `"${name}", ${DEFAULT_FONT_STACK}`);
						scheduleRAF();
					}).catch(() => {});
					return 1;
				} catch { return 0; }
			},
			font_measure_glyph(fontId, cp, pixelSize, outMetricsPtr) {
				const ch = String.fromCodePoint(cp);
				glyphCtx.font = fontCss(fontId, pixelSize);
				const m = glyphCtx.measureText(ch);
				const left = Math.ceil(m.actualBoundingBoxLeft || 0);
				const right = Math.ceil(m.actualBoundingBoxRight || m.width || pixelSize * 0.6);
				const asc = Math.ceil(m.actualBoundingBoxAscent || pixelSize * 0.8);
				const desc = Math.ceil(m.actualBoundingBoxDescent || pixelSize * 0.2);
				const out = new Float32Array(memBuf(), outMetricsPtr, 5);
				out[0] = m.width || pixelSize * 0.55;
				out[1] = -left;
				out[2] = asc;
				out[3] = Math.max(1, left + right + 2);
				out[4] = Math.max(1, asc + desc + 2);
			},
			font_rasterize_glyph(fontId, cp, pixelSize, outBufPtr, bufCap, outMetaPtr) {
				const ch = String.fromCodePoint(cp);
				glyphCtx.font = fontCss(fontId, pixelSize);
				const m = glyphCtx.measureText(ch);
				const left = Math.ceil(m.actualBoundingBoxLeft || 0);
				const right = Math.ceil(m.actualBoundingBoxRight || m.width || pixelSize * 0.6);
				const asc = Math.ceil(m.actualBoundingBoxAscent || pixelSize * 0.8);
				const desc = Math.ceil(m.actualBoundingBoxDescent || pixelSize * 0.2);
				const w = Math.max(1, left + right + 2);
				const h = Math.max(1, asc + desc + 2);
				if (w * h > bufCap) return 0;
				if (glyphCanvas.width < w || glyphCanvas.height < h) {
					glyphCanvas.width = Math.max(glyphCanvas.width, w);
					glyphCanvas.height = Math.max(glyphCanvas.height, h);
				}
				glyphCtx.clearRect(0, 0, w, h);
				glyphCtx.font = fontCss(fontId, pixelSize);
				glyphCtx.fillStyle = "#ffffff";
				glyphCtx.textBaseline = "alphabetic";
				glyphCtx.fillText(ch, left + 1, asc + 1);
				const img = glyphCtx.getImageData(0, 0, w, h).data;
				const dst = new Uint8Array(memBuf(), outBufPtr, w * h);
				for (let i = 0; i < w * h; i++) dst[i] = img[i * 4 + 3];
				const meta = new Int32Array(memBuf(), outMetaPtr, 3);
				meta[0] = w; meta[1] = h; meta[2] = 0;
				return w * h;
			},
			gamepad_poll(index, outAxesPtr, outBtnsPtr) {
				const pads = navigator.getGamepads ? navigator.getGamepads() : [];
				const gp = pads[index];
				if (!gp || !gp.connected) return 0;
				const axes = new Float32Array(memBuf(), outAxesPtr, 6);
				axes[0] = gp.axes[0] || 0;
				axes[1] = gp.axes[1] || 0;
				axes[2] = gp.axes[2] || 0;
				axes[3] = gp.axes[3] || 0;
				axes[4] = gp.buttons[6]?.value || 0;
				axes[5] = gp.buttons[7]?.value || 0;
				let mask = 0;
				for (let b = 0; b < Math.min(16, gp.buttons.length); b++) {
					if (gp.buttons[b]?.pressed) mask |= (1 << b);
				}
				new Uint32Array(memBuf(), outBtnsPtr, 1)[0] = mask;
				return 1;
			},
			gamepad_rumble(index, low, high, ms) {
				const pads = navigator.getGamepads ? navigator.getGamepads() : [];
				const gp = pads[index];
				if (!gp?.vibrationActuator?.playEffect) return 0;
				gp.vibrationActuator.playEffect("dual-rumble", {
					duration: ms, strongMagnitude: low, weakMagnitude: high,
				}).catch(() => {});
				return 1;
			},
			a11y_announce(role, labelPtr, labelLen) {
				const lbl = readStr(labelPtr, labelLen);
				if (lbl) ariaLive.textContent = lbl;
			},
			...wgpu.imports,
			...dom.imports,
			wgpu_present_frame(cmdsPtr, cmdCount, auxPtr, auxCount, w, h, cr, cg, cb, ca) {
				if (canvas2d && canvas2d !== canvas) canvas2d.style.display = "none";
				return wgpu.imports.wgpu_present_frame(cmdsPtr, cmdCount, auxPtr, auxCount, w, h, cr, cg, cb, ca);
			},
			dom_set_active(enabled) {
				if (canvas2d && canvas2d !== canvas) canvas2d.style.display = enabled ? "none" : "block";
				dom.imports.dom_set_active(enabled);
			},
		},
	};

	function attach(exports) {
		wasm = exports;
		memory = exports.memory;

		const localCoords = (e) => {
			const r = canvas.getBoundingClientRect();
			return [e.clientX - r.left, e.clientY - r.top];
		};
		const ptrKind = (e) => (e.pointerType === "touch" ? 1 : e.pointerType === "pen" ? 2 : 0);

		canvas.addEventListener("pointermove", (e) => {
			if (document.pointerLockElement === canvas) {
				wasm.sati_web_on_pointer_relative?.(e.movementX, e.movementY);
				return;
			}
			const [x, y] = localCoords(e);
			wasm.sati_web_on_pointer_move?.(x, y, ptrKind(e), e.pressure || 0, e.tiltX || 0, e.tiltY || 0, (e.buttons & 1) ? 1 : 0);
		});
		canvas.addEventListener("pointerdown", (e) => {
			const [x, y] = localCoords(e);
			canvas.setPointerCapture?.(e.pointerId);
			wasm.sati_web_on_pointer_button?.(x, y, e.button, 1, e.detail || 1, mapMods(e), ptrKind(e));
		});
		canvas.addEventListener("pointerup", (e) => {
			const [x, y] = localCoords(e);
			wasm.sati_web_on_pointer_button?.(x, y, e.button, 0, e.detail || 1, mapMods(e), ptrKind(e));
		});
		canvas.addEventListener("contextmenu", (e) => e.preventDefault());
		canvas.addEventListener("wheel", (e) => {
			e.preventDefault();
			const [x, y] = localCoords(e);
			if (e.ctrlKey) {
				const scale = Math.exp(-e.deltaY * 0.01);
				wasm.sati_web_on_pinch?.(x, y, scale);
			} else {
				wasm.sati_web_on_wheel?.(x, y, -e.deltaX / 100, -e.deltaY / 100, mapMods(e));
			}
		}, { passive: false });

		const sendTouch = (phase, e) => {
			e.preventDefault();
			const r = canvas.getBoundingClientRect();
			for (const t of e.changedTouches) {
				wasm.sati_web_on_touch?.(phase, t.identifier, t.clientX - r.left, t.clientY - r.top);
			}
		};
		canvas.addEventListener("touchstart", (e) => sendTouch(0, e), { passive: false });
		canvas.addEventListener("touchmove", (e) => sendTouch(1, e), { passive: false });
		canvas.addEventListener("touchend", (e) => sendTouch(2, e), { passive: false });
		canvas.addEventListener("touchcancel", (e) => sendTouch(3, e), { passive: false });

		window.addEventListener("keydown", (e) => {
			const k = mapKey(e.code);
			if (k) wasm.sati_web_on_key?.(k, 1, e.repeat ? 1 : 0, mapMods(e));
			if (e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey && document.activeElement !== imeInput) {
				const bytes = encoder.encode(e.key);
				const ptr = wasm.sati_web_alloc(bytes.length);
				if (ptr) {
					new Uint8Array(memBuf(), ptr, bytes.length).set(bytes);
					wasm.sati_web_on_text?.(ptr, bytes.length);
					wasm.sati_web_free(ptr);
				}
			}
		});
		window.addEventListener("keyup", (e) => {
			const k = mapKey(e.code);
			if (k) wasm.sati_web_on_key?.(k, 0, 0, mapMods(e));
		});
		imeInput.addEventListener("input", () => {
			if (!imeInput.value) return;
			const bytes = encoder.encode(imeInput.value);
			imeInput.value = "";
			const ptr = wasm.sati_web_alloc(bytes.length);
			if (ptr) {
				new Uint8Array(memBuf(), ptr, bytes.length).set(bytes);
				wasm.sati_web_on_text?.(ptr, bytes.length);
				wasm.sati_web_free(ptr);
			}
		});
		window.addEventListener("focus", () => wasm.sati_web_on_focus?.(1));
		window.addEventListener("blur", () => wasm.sati_web_on_focus?.(0));
		window.matchMedia?.("(prefers-color-scheme: dark)").addEventListener("change", (e) => {
			wasm.sati_web_on_theme?.(e.matches ? 1 : 0);
		});

		const ro = new ResizeObserver(() => {
			const r = canvas.getBoundingClientRect();
			if (r.width > 0 && r.height > 0) {
				wasm.sati_web_on_resize?.(Math.round(r.width), Math.round(r.height), window.devicePixelRatio || 1);
			}
		});
		ro.observe(canvas);
	}

	return {
		imports,
		attach,
		scheduleRAF,
		initWebGPU: (powerPreference = "low-power") => wgpu.init(powerPreference),
		isWebGPUReady: () => wgpu.isReady(),
	};
}
