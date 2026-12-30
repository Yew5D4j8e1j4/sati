// Sati HTML + CSS DOM Renderer (Zero-Dependency ES Module)
// Keyed DOM element pool driven directly by Sati's solved Paint_Frame coordinates.
// Provides native browser LCD subpixel text, CSS gradients/shadows/borders, and Ctrl+F findability.

export function createSatiDOMRenderer(canvas, memBufFn) {
	const root = document.createElement("div");
	root.id = "sati-dom-root";
	Object.assign(root.style, {
		position: "fixed",
		inset: "0",
		overflow: "hidden",
		display: "none",
		userSelect: "none",
		pointerEvents: "none", // Canvas underneath receives pointer/touch/wheel events seamlessly
		fontFamily: 'system-ui, -apple-system, "Segoe UI", Roboto, "Noto Sans", sans-serif',
	});
	document.body.appendChild(root);

	const decoder = new TextDecoder("utf-8");
	const pool = [];
	const svgNS = "http://www.w3.org/2000/svg";
	const svgOverlay = document.createElementNS(svgNS, "svg");
	Object.assign(svgOverlay.style, {
		position: "absolute", left: "0", top: "0", width: "100%", height: "100%",
		pointerEvents: "none", zIndex: "1", overflow: "visible",
	});
	root.appendChild(svgOverlay);
	let svgParts = [];
	let active = false;
	let cursor = 0;

	function readStr(ptr, len) {
		const buf = memBufFn();
		if (!buf || !ptr || len <= 0) return "";
		return decoder.decode(new Uint8Array(buf, ptr, len));
	}

	function rgbaCss(r, g, b, a) {
		return `rgba(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)},${a.toFixed(3)})`;
	}

	function gradCss(kind, count, angleDeg, stopsPtr) {
		const buf = memBufFn();
		if (!buf || !stopsPtr || count <= 0) return "transparent";
		// Each stop is 5 floats: r, g, b, a, offset
		const f = new Float32Array(buf, stopsPtr, count * 5);
		const parts = [];
		for (let i = 0; i < count; i++) {
			const o = i * 5;
			parts.push(`${rgbaCss(f[o], f[o + 1], f[o + 2], f[o + 3])} ${(f[o + 4] * 100).toFixed(1)}%`);
		}
		if (kind === 1) return `linear-gradient(${angleDeg.toFixed(1)}deg, ${parts.join(", ")})`;
		if (kind === 2) return `radial-gradient(circle at 50% 50%, ${parts.join(", ")})`;
		if (kind === 3) return `conic-gradient(from ${(angleDeg + 90).toFixed(1)}deg at 50% 50%, ${parts.join(", ")})`;
		return parts[0] || "transparent";
	}

	function nextNode() {
		let entry = pool[cursor];
		if (!entry) {
			const el = document.createElement("div");
			el.style.position = "absolute";
			el.style.boxSizing = "border-box";
			el.style.left = "0";
			el.style.top = "0";
			el.style.margin = "0";
			el.style.padding = "0";
			el.style.pointerEvents = "none";
			root.appendChild(el);
			entry = { el, sig: "", text: "" };
			pool.push(entry);
		}
		cursor++;
		return entry;
	}

	function applyStyle(entry, cssText, textContent = "") {
		if (entry.sig !== cssText) {
			entry.el.style.cssText = cssText;
			entry.sig = cssText;
		}
		if (entry.text !== textContent) {
			entry.el.textContent = textContent;
			entry.text = textContent;
		}
	}

	const imports = {
		dom_set_active(enabled) {
			active = enabled !== 0;
			root.style.display = active ? "block" : "none";
			if (active) {
				// Keep canvas transparent & interactive for pointer/wheel/touch capture.
				canvas.style.opacity = "0";
			} else {
				canvas.style.opacity = "1";
			}
		},
		dom_begin_frame(w, h, cr, cg, cb, ca) {
			cursor = 0;
			svgParts.length = 0;
			root.style.width = `${w}px`;
			root.style.height = `${h}px`;
			root.style.background = rgbaCss(cr, cg, cb, ca);
		},
		dom_rect(x, y, w, h, tl, tr, br, bl, r, g, b, a, gradKind, gradCount, angleDeg, stopsPtr) {
			const bg = gradKind > 0 ? gradCss(gradKind, gradCount, angleDeg, stopsPtr) : rgbaCss(r, g, b, a);
			const entry = nextNode();
			const css =
				`position:absolute;box-sizing:border-box;pointer-events:none;` +
				`transform:translate3d(${x.toFixed(2)}px,${y.toFixed(2)}px,0);` +
				`width:${w.toFixed(2)}px;height:${h.toFixed(2)}px;` +
				`border-radius:${tl.toFixed(1)}px ${tr.toFixed(1)}px ${br.toFixed(1)}px ${bl.toFixed(1)}px;` +
				`background:${bg};`;
			applyStyle(entry, css, "");
		},
		dom_border(x, y, w, h, tl, tr, br, bl, blw, btw, brw, bbw, r, g, b, a) {
			const col = rgbaCss(r, g, b, a);
			const entry = nextNode();
			const css =
				`position:absolute;box-sizing:border-box;pointer-events:none;` +
				`transform:translate3d(${x.toFixed(2)}px,${y.toFixed(2)}px,0);` +
				`width:${w.toFixed(2)}px;height:${h.toFixed(2)}px;` +
				`border-radius:${tl.toFixed(1)}px ${tr.toFixed(1)}px ${br.toFixed(1)}px ${bl.toFixed(1)}px;` +
				`border-style:solid;border-color:${col};` +
				`border-width:${btw.toFixed(1)}px ${brw.toFixed(1)}px ${bbw.toFixed(1)}px ${blw.toFixed(1)}px;` +
				`background:transparent;`;
			applyStyle(entry, css, "");
		},
		dom_shadow(x, y, w, h, tl, tr, br, bl, ox, oy, blur, spread, inset, r, g, b, a) {
			const col = rgbaCss(r, g, b, a);
			const entry = nextNode();
			const css =
				`position:absolute;box-sizing:border-box;pointer-events:none;` +
				`transform:translate3d(${x.toFixed(2)}px,${y.toFixed(2)}px,0);` +
				`width:${w.toFixed(2)}px;height:${h.toFixed(2)}px;` +
				`border-radius:${tl.toFixed(1)}px ${tr.toFixed(1)}px ${br.toFixed(1)}px ${bl.toFixed(1)}px;` +
				`box-shadow:${inset ? "inset " : ""}${ox.toFixed(1)}px ${oy.toFixed(1)}px ${blur.toFixed(1)}px ${spread.toFixed(1)}px ${col};` +
				`background:transparent;`;
			applyStyle(entry, css, "");
		},
		dom_text(x, y, w, h, fontSize, r, g, b, a, textPtr, textLen) {
			const str = readStr(textPtr, textLen);
			if (!str) return;
			const entry = nextNode();
			const css =
				`position:absolute;pointer-events:none;white-space:pre;line-height:${h.toFixed(2)}px;` +
				`transform:translate3d(${x.toFixed(2)}px,${y.toFixed(2)}px,0);` +
				`font-size:${fontSize}px;color:${rgbaCss(r, g, b, a)};`;
			applyStyle(entry, css, str);
		},
		dom_polyline(ptsPtr, count, thickness, r, g, b, a) {
			const buf = memBufFn();
			if (!buf || !ptsPtr || count < 2) return;
			const f = new Float32Array(buf, ptsPtr, count * 2);
			let pts = "";
			for (let i = 0; i < count; i++) {
				if (i > 0) pts += " ";
				pts += `${f[i * 2].toFixed(1)},${f[i * 2 + 1].toFixed(1)}`;
			}
			svgParts.push(`<polyline fill="none" stroke="${rgbaCss(r, g, b, a)}" stroke-width="${thickness.toFixed(1)}" stroke-linecap="round" stroke-linejoin="round" points="${pts}"/>`);
		},
		dom_line(x0, y0, x1, y1, thickness, r, g, b, a) {
			svgParts.push(`<line x1="${x0.toFixed(1)}" y1="${y0.toFixed(1)}" x2="${x1.toFixed(1)}" y2="${y1.toFixed(1)}" stroke="${rgbaCss(r, g, b, a)}" stroke-width="${thickness.toFixed(1)}" stroke-linecap="round"/>`);
		},
		dom_circle(cx, cy, rad, r, g, b, a) {
			svgParts.push(`<circle cx="${cx.toFixed(1)}" cy="${cy.toFixed(1)}" r="${rad.toFixed(1)}" fill="${rgbaCss(r, g, b, a)}"/>`);
		},
		dom_end_frame() {
			for (let i = cursor; i < pool.length; i++) {
				if (pool[i].sig !== "display:none;") {
					pool[i].el.style.cssText = "display:none;";
					pool[i].sig = "display:none;";
				}
			}
			const nextSvg = svgParts.join("");
			if (svgOverlay._prev !== nextSvg) {
				svgOverlay.innerHTML = nextSvg;
				svgOverlay._prev = nextSvg;
			}
		},
	};

	return { isActive: () => active, imports };
}
