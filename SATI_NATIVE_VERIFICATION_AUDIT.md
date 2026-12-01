# Sati native verification audit

Recording: `sati-verification-small.mp4`, extracted from the supplied 7z. 1920×1080, RGB H.264 4:4:4, 30 fps, 14,475 frames, 482.5 seconds. Runtime log reports HEAD `2e9c3fe`; the shipped demo has the Images tab. The recording is a lossy re-encode of the original 60 fps capture. No native execution was performed for this audit. Review: decoded the recording into a two-second overview sequence, inspected section contact sheets and selected full-resolution frames, compared corresponding image rectangles, checked supplied Odin sources and archived shaders/font, and inspected the version-matched SDL and SDL_ttf implementations. This is sampled evidence, not proof of every transition or interaction. `sati-verification-evidence.png` contains annotated crops of the actual compressed recording.

## Findings ranked by consequence

| ID | Severity | Finding | Evidence | Decision |
|---|---|---|---|---|
| V1 | Critical | Shader descriptor layout mismatch | Vulkan VUID 07991 at startup | Use separate sampler bindings, retain batching |
| V2 | High | Invalid zero-width/height mip blits | Vulkan VUIDs 12518 and 12519, SDL 3.4.20 source | Generate full valid mip chain |
| V3 | High | Straight-alpha filtering contaminates colors | 01:57, 02:12, 02:25, RGB measurements | Premultiply in linear light before filtering |
| V4 | High for multilingual users | Forced whole-line RTL reverses Latin text | 06:49, source and SDL_ttf | Proper Unicode bidi itemization and shaping |
| V5 | Medium | Unqualified keycap loses numeral | 06:49; archived OpenMoji GSUB and local HarfBuzz probe | Shape equivalent fully qualified keycap without altering model bytes |

### V1 — Descriptor layout

Log lines 26–32 show SPIR-V `textures` at set 2 binding 0 with array length 16, while SDL creates descriptorCount=1 per binding. `renderer(1).odin:466–480,517–525` binds 16 slots and declares 16 samplers. Archived `quad.frag:24,120–141` declares a single sampler array and statically indexes it. SDL 3.4.20 Vulkan source at lines 3605–3610 creates separate bindings. Correct the fragment shader: individual sampler2D variables at set 2 bindings 0..15; statically select by slot. Leave storage tables at 16,17,18, num_samplers=16 and ordered batch behavior unchanged. Rebuild the actual SPIR-V loaded by `#load`. Check derivative/LOD correctness, particularly with differently scaled adjacent textured quads; use explicit gradients if required, computed in uniform control flow before divergent branches. Do not reduce sampler count, force descriptor indexing, bypass SDL, or suppress validation.

Reference: https://wiki.libsdl.org/SDL3/SDL_CreateGPUShader and https://github.com/libsdl-org/SDL/blob/release-3.4.20/src/gpu/vulkan/SDL_gpu_vulkan.c#L3605-L3610

### V2 — Rectangular mip chains

Log lines 35–48 report zero destination X or Y extents. `image(1).odin:483–495` correctly clamps mip dimensions to >=1; `:807–809` calls SDL's GenerateMipmapsForGPUTexture. SDL 3.4.20 Vulkan source at lines 8471–8479 computes extents using unclamped right shifts. The inspected main branch also does this. Example 1024×512 requires final 1×1, while SDL's last destination becomes 1×0. The texture level count is correct; the dependency blit is wrong. The earlier SAMPLER/COLOR_TARGET fix remains necessary. Prefer a verified corrected SDL dependency or explicit SDL GPU blits between distinct adjacent mip subresources using actual clamped dimensions, linear filter, full target, no cycling, outside passes. Inspect cross-backend restrictions; if same-texture explicit blits aren't supported, use a correct full-chain upload or another portable validated route. Do not truncate mip chains, pad all textures to square, or simply ignore validation. Check both axes, 1×N/N×1 and odd non-power-of-two sizes; inspect deepest levels. No claim that the workaround has run yet.

Reference: https://github.com/libsdl-org/SDL/blob/release-3.4.20/src/gpu/vulkan/SDL_gpu_vulkan.c#L8468-L8498 and https://wiki.libsdl.org/SDL3/SDL_BlitGPUTexture

### V3 — Premultiplied filtering

At 50% and 25% yellow spokes on dark background become pale and dark lettering develops bright speckled outlines. Source PNG has deliberately contrasting invisible RGB in alpha-zero texels. `image(1).odin:276–284` converts to straight RGBA32; row/gutter upload copies pixels; image textures are sRGB. Archived `quad.frag:340–343` multiplies sampled RGB by sampled alpha after filtering. `renderer(1).odin:558–565` already blends premultiplied output (ONE, ONE_MINUS_SRC_ALPHA). The defect is premultiplication order, not blend-factor choice. Convert ordinary decoded images to linear-light premultiplied RGB encoded back to sRGB exactly once, before uploading either standalone textures or atlas gutters/mips. SDL_PremultiplySurfaceAlpha(surface,true) implements this for a correctly tagged sRGB surface, with floating intermediate and conversion back. Verify actual bindings and source color space. Its temporary floating buffer costs memory; if significant, implement a bounded in-place conversion (e.g. a small lookup table or direct math), not an extra permanent image copy. Handle conversion failures; ensure device recovery redecodes/reconverts once. Shader returns sampled premultiplied texel times geometric coverage, preserving opacity/tints/clipping and existing blend. Do not touch already-premultiplied color glyphs or monochrome glyph coverage.

Reference: https://wiki.libsdl.org/SDL3/SDL_PremultiplySurfaceAlpha and https://github.com/libsdl-org/SDL/blob/release-3.4.20/src/video/SDL_surface.c#L2387-L2502

### V4 — Bidi and text layout

06:49 (409 s) shows explicit RTL field with Arabic, Arabic-Indic digits, and `eciffo cba` where the Latin words should retain LTR order. `fonts(1).odin:445` forces entire run to RTL via SetTextDirection. SDL_ttf 3.2.2's CollectGlyphsFromFont assigns one direction/script to the HarfBuzz buffer (lines 3076–3099). HarfBuzz shapes runs; it does not perform the Unicode Bidirectional Algorithm. A proper fix must resolve UAX #9 paragraph embedding levels, itemize directional and script runs, shape them in correct order/context, and reconstruct logical UTF-8 offsets and visual geometry. Do not reverse strings or special-case ASCII, or simply change RTL to LTR. Consider an established bidi implementation already available in the toolchain; document any added dependency before adding it. Preserve wrapping, fallback, font sizing, cached measurement and painting agreement, ligatures, combining marks, emoji, logical deletion, visual hit testing, selection including legitimate disjoint spans, and dual-position caret boundaries. IME remains deferred. Do not claim full RTL support until native tests establish it.

References: https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c#L3076-L3099 ; https://harfbuzz.github.io/what-harfbuzz-doesnt-do.html ; https://www.unicode.org/reports/tr9/

### V5 — Keycap

At 409 s qualified `1️⃣` contains its digit, unqualified `2⃣` is nearly empty blue square, qualified `*️⃣` has its star. `font_graphemes_resolve` already recognizes an unqualified keycap as Emoji but passes original bytes to `font_grapheme_shape`. The archived OpenMoji-Color.ttf GSUB ligatures require FE0F. Independently shaped via installed libharfbuzz: `2 + 20E3` -> `two`, `uni20E3` (same cluster), `2 + FE0F + 20E3` -> `glyph00044` (one cluster). Similarly `1` -> `one` + `uni20E3` versus `glyph00043`; `*` -> `asterisk` + `uni20E3` versus `glyph00040`. This reproduces the likely cause, not an SDL_ttf native test of the current font revision. Verify live font. For recognized unqualified digit/#/* keycap graphemes, try the fully qualified equivalent for shaping, preserve original byte offsets, widths, grapheme deletion, clipboard and undo. Do not append FE0F to ordinary characters or alter caller-owned text. Multi-glyph fallbacks remain legitimate generally; do not accept a color combining mark merely because it is color if it obscures the base. Use generic sequence rule rather than special casing digit 2.

Reference: https://www.unicode.org/reports/tr51/

## Image comparison data

Independent comparisons from compressed recording: per-pixel average absolute RGB code-value differences (0..255) over corresponding rectangles, not direct GPU readback or perceptual scores. Compression and integer crop boundaries contribute small discrepancies. Source dimensions 480×320. At 50%, frame 117 s, x=24/276/528; y=75/324/573/822, w=240 h=160. Light alpha at 124 s y=896. At 25%, frame 132 s, x=24/186/348; y=325/494/663/832/1001, w=120 h=80 (last bottom pixel outside screen; array slicing excludes it). At 10%, 145 s, x=24/186/348; y=325/446/567/688/809, w=48 h=32.

| Sample | Zoom | Mip vs reference | No mip vs reference | Mip vs no mip |
|---|---:|---:|---:|---:|
| Pattern | 50% | 1.263 | 1.168 | 1.125 |
| Text | 50% | 0.738 | 0.719 | 0.715 |
| Painting | 50% | 1.879 | 1.877 | 1.826 |
| Alpha dark | 50% | 1.997 | 1.946 | 0.813 |
| Alpha light | 50% | 0.827 | 0.837 | 0.507 |
| Pattern | 25% | 1.036 | 17.510 | 17.477 |
| Text | 25% | 1.358 | 6.606 | 6.595 |
| Painting | 25% | 2.233 | 10.607 | 10.632 |
| Alpha dark | 25% | 4.581 | 5.112 | 5.477 |
| Alpha light | 25% | 1.888 | 2.447 | 2.567 |
| Pattern | 10% | 1.505 | 38.183 | 38.453 |
| Text | 10% | 7.811 | 12.567 | 17.507 |
| Painting | 10% | 8.497 | 21.405 | 25.597 |
| Alpha dark | 10% | 14.166 | 13.642 | 20.573 |
| Alpha light | 10% | 5.584 | 5.830 | 8.539 |

Spoke mask: within source rectangle x=230..415 y=14..195 rescaled to output, choose reference pixels with R>50 and R-B>10. At 25%, 685 pixels: mip RGB mean 142.16,123.81,96.49 versus reference 142.80,112.25,37.54. At 50%, 1891 pixels: mip 168.08,137.36,73.99 vs ref 168.20,131.04,42.20. At 10%, 208 pixels: mip 105.90,98.86,92.70 vs ref 108.91,85.45,33.23. This is much larger than compression noise.

75% exact frame at 447.6 s: generated an independent fractional-area reference from the supplied pattern asset (linear sRGB decode, fractional box pixel-overlap weights, sRGB encode). Mip vs reference MAE 10.94; no-mip 7.35. Mips reduce top-left checker variation (R std 13.78 vs 24.20) but are not identical to area resampling at fractional zoom. 150% at 463.6 s: mip/reference 1.99, no-mip/reference 2.01 using linear-light bilinear CPU reference. 200% at 479.4 s: 1.51/1.52 in the common visible crop. Mips and no mips are effectively similar in magnification. These findings do not support claiming perfect filtering at every scale, or introducing a new reconstruction filter before fixing actual defects. A 30 fps lossy video and selected static comparisons cannot establish absence of all temporal shimmering. Fixed 10% painting/text show expected detail loss and somewhat more softness vs area. Area reference is not a universal optimal reconstruction filter; no quality judgment from MAE alone.

## Interaction review and limits

| Time | Area | Evidence / disposition |
|---|---|---|
| 00:40–00:55 | Startup | All eight gallery pages shown. Three original image examples rendered. Exact async loading transition not isolated. GPU validation failed. |
| 00:56–01:07 | Window/DPI | Very small and maximized window shown; focus change and scale 1.25 logged and restored. Minimize not confirmed by Niri. |
| 01:07–03:43 | Images | Fixed and live zoom, dark/light alpha, pattern, text and illustration. No gross atlas contamination or aspect-ratio defect isolated. V1–V3 remain. |
| 03:44–04:12 | Buttons/controls | Recorded selection states, result changes, disabled button, checkbox/radio/switch, horizontal and vertical sliders and splitter. Disabled check/radio/switch not present; sampled frames cannot prove all press transitions. |
| 04:12–04:26 | Navigation | Document, section and segment changes, arrows, focus reveal; no stuck wheel visible after pointer exit in samples. Accordion and guaranteed long-label ellipsis absent. |
| 04:27–04:48 | Overlays | Popup visible over lower rows, tooltip, constrained window popup flips upward, dismissal actions. No independent stacked modal fixture; full focus restoration unproven. |
| 04:49–05:17 | Rows | Tree expansion, list and table selection, sort, keyboard reveal. At 05:11 and 05:17 both table bars shown with shifted header and cells aligned. Narrow width visibly clips content but no header/body mismatch in samples. Touch, all boundary handoffs, rounded hit rejection, and 100k interactive fixtures not verified. |
| 05:18–07:04 | Inputs | Editing, clipboard including trailing spaces, read-only copying, disabled field, placeholder, selection, undo/redo and numeric/search actions recorded. 05:26–06:28 stationary delay is external clipboard tool holding diagnostic pipe, not established Sati stall. V4/V5 fail; multiline absent; IME deferred. |
| 07:04–08:02 | Revisit and resources | Repeated page switches and exact 75/150/200% specimens. Log RSS 150424 -> 150908 kB (~0.47 MiB), peak 166300 kB unchanged in short sequence; no evidence of large ongoing leak, not proof of reclamation. Exit 0, no SDL asserts. |

## Next milestone: fix only demonstrated issues

1. V1 and V2 separately: correct shader bindings and valid complete mip chains. Build, vet, rebuild shaders, run native GPU validation; no errors. Prove correct sampling for 16 distinct slots and split on 17th, preserving storage table bindings and ordered batches. Test asymmetric/odd/1D-size images including smallest mips. Keep mipmaps default. Don't hide any error.
2. V3: linear-light premultiplied images before any filtering. Preserve atlas, asynchronous loading, recovery, and opaque image appearance. Reuse existing gallery, compare dark and light alpha samples at 100/50/25/10/150/200%, especially reference spoke color. Inspect one-pixel edges and transparent hidden RGB invariance. Compare numeric readback or native crop if practical.
3. V5: unqualified keycap shaping fix, preserve source bytes, test all digit/#/* qualified and unqualified sequences and plain symbols. Keep explicit FE0E/FE0F, fallback and emoji behavior.
4. V4: bidi itemization, separate more substantial milestone. Use real Unicode algorithm; maintain measurement/paint/edit geometry and public model semantics. Verify mixed English/Arabic/Hebrew/digits/punctuation in both base directions. No backend switch or unapproved dependency. If scope requires dependency, report before committing it.
5. Previous pending cache retention work is separate: generation-based run eviction without 4 MiB admission cap; proactive Clay stale measurement reclamation with dynamic arena growth. Not a demonstrated ordinary interaction problem in this recording. Defer extreme churn tuning and 120-frame font instance retention changes. UI-9 follows correctness fixes.

Only targeted verification after each fix; no another long video. Keep native SDL assertions and validation enabled. Report actual outcomes, log VUID counts, short numerical comparisons, and explicit unverified cases. A few cropped native PNGs or compact contact sheet may accompany plain text logs if visual evidence is necessary. No new permanent tests/comments/assertions, production abstractions or unrelated cleanup; preserve owner changes and existing AGENTS.md constraints. No IME setup, no speculative renderer rewrite.
