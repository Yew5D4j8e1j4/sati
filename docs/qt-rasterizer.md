# How Qt's rasterizer draws a widget

This maps `QRasterPaintEngine` in Qt 6.12.1 (`~/Projects/lib/qtbase/src/gui`)
from a `QPainter` call down to the bytes written into the window buffer. It is
the companion to `qt-widgets-implementation.md`, which explains the event,
buffer and scheduling path around it, and `kde-showcase-latency.md`, which
measures it. Line references are from the cloned qtbase tree.

The short version: Qt has no GPU pipeline here. It converts a drawing command
into horizontal spans of pixels with a coverage value, and a per-format blend
function writes those spans into a 32-bit premultiplied image. Everything else
is fixed-point geometry and table lookups.

## 1. Where it sits

```
QPainter::fillRect / drawPath / drawText / drawImage
  QPainterPrivate -> QPaintEngineEx        (paintengineex.cpp)
    QRasterPaintEngine                     (qpaintengine_raster.cpp)
      QSpanData                            (what to paint: color/gradient/image)
      QOutlineMapper -> QT_FT_Outline      (what shape: path in 26.6 fixed point)
      QScanConverter or qgrayraster        (outline -> spans)
      QCosmeticStroker / QStroker          (pens -> spans or outlines)
      ProcessSpans callback                (blend_color_*, qBlendTexture, ...)
        QClipData clipping + Operator      (clip spans, composition, arithmetic)
          QRasterBuffer                    (raw bytes of the QImage being painted)
```

`QPaintEngineEx::draw(path)` fills and then strokes the same
`QVectorPath` (`qpaintengineex.cpp:586-595`), and
`QPaintEngineEx::drawPath` just converts a `QPainterPath` into a
`QVectorPath` (`:830-834`). Most other entry points are direct: `drawRects`
has its own fast path, `drawLines` selects a stroker, `drawImage` selects a
blit.

## 2. The paint target

`QRasterBuffer` is a thin view over one `QImage`
(`qpaintengine_raster.cpp:391-407,3765-3783`): base pointer, width, height,
bytes per line, pixel format, colour space. It holds no pixels of its own and
does no allocation per primitive.

On Wayland the widget window is painted directly into the current SHM back
buffer's `QImage` (`QWaylandShmBackingStore::paintDevice` ->
`contentSurface`, `qwaylandshmbackingstore.cpp:198-200,495-498`), then
`flush` makes that buffer the front buffer (`:301-343`). A QWidget window
without alpha is `QImage::Format_RGB32`; with alpha it is
`Format_ARGB32_Premultiplied` (`:396-399`; the raster-surface fallback uses
the same rule, `qrasterbackingstore.cpp:29-35`). Both are 32-bit, stored as
B,G,R,A bytes on little-endian, and blending always treats the colour channels
as premultiplied by alpha.

There is no vertical retrace, no fence and no dirty-list of primitives: a
command writes pixels immediately when it is called.

## 3. State, materials, and the span contract

`QRasterPaintEngineState` (`qpaintengine_raster_p.h:40-87`) carries two
`QSpanData` objects, one for the pen and one for the brush, plus a small flag
word. A `QSpanData` (`qdrawhelper_p.h:304-343`) says *what colour* to
produce:

* `type`: `Solid`, `LinearGradient`, `RadialGradient`, `ConicalGradient`,
  or `Texture`;
* the inverse transform for gradients/textures, clip pointer, opacity;
* function pointers picked by `QSpanData::adjustSpanMethods`
  (`qpaintengine_raster.cpp:4611-4667`): `unclipped_blend` (one of
  `blend_color_argb`, `blend_color_generic`, `qBlendTexture`,
  `qBlendGradient`), `blend` (the clipped wrapper), `fillRect` (row
  fill for solid opaque rectangles), and `bitmapBlit`, `alphamapBlit`,
  `alphaRGBBlit` (glyph bitmaps).

The flags that change which algorithm runs are set in `updatePen`,
`updateBrush`, `updateRasterState` and `updateMatrix`:

| Flag | Meaning | Where |
| --- | --- | --- |
| `antialiased` | `QPainter::Antialiasing` hint | `:805` |
| `tx_noshear` | matrix is none/translate/scale only (`txscale` holds scale) | `:483` |
| `fast_pen` | 1-pixel cosmetic or `width*scale <= 1` pen | `:663-667` |
| `non_complex_pen` | flat/square caps and `tx_noshear` | `:668` |
| `fast_text` | solid pen, opaque, SourceOver/Source, `intOpacity == 256` | `:739-745` |
| `fast_images` | no `SmoothPixmapTransform` and matrix at most shear | `:3689` |

Everything the geometry stage produces is a **span**
(`QT_FT_Span`, from FreeType's raster API): `x`, `y`, `len`,
`coverage` in 0..255. A call to a `ProcessSpans` function delivers a batch of
spans plus the `QSpanData` pointer; spans need not be sorted by anything
except that each one names its own y. The blend stage clips, blends and
stores them. Spans are emitted in batches of 256 by `QSpanBuffer`
(`qrasterizer.cpp`), or in 512-row batches in the rectangle and clipping
loops (`qpaintengine_raster.cpp:1369-1441`, `:4090-4110`).

## 4. Geometry, path by path

### 4.1 Axis-aligned non-antialiased rectangles

`fillRect` with no AA and a none/translate/scale matrix does not touch an
outline. `toNormalizedFillRect` rounds `x`, `y`, `right`,
`bottom` with `qRound` and builds an integer `QRect`
(`qpaintengine_raster.cpp:1621-1633`) — the right and bottom edges are
rounded as coordinates, not as width/height, so adjacent rects meet without a
seam. `fillRect_normalized` (`:1369-1441`) clips against the clip box or
device rect and then:

* if the paint is solid, opaque, and `Source` or `SourceOver`, calls
  `data->fillRect` — the per-format row-fill (for ARGB32/RGB32 this is a
  `qt_memfill` per scanline);
* otherwise emits rows of full-coverage spans (`len = width`,
  `coverage = 255`) in batches of 512 and calls the blend function.

`drawRects` uses the same path for each rect (`:1443-1485`).

### 4.2 Antialiased rectangles, and transformed rectangles

With AA enabled and no shear, a rectangle is not converted to a path. The
engine takes the midpoint of the left edge and the midpoint of the right edge
and calls `QRasterizer::rasterizeLine(a, b, height / width)`, which
rasterizes the rectangle as one horizontal thick line with exact area
coverage (`:1663-1674`, `:1727-1738`). The same trick is used for
non-AA rectangles under `TxScale` if the outline path is taken
(`:1504-1527`). The documented intent in the source is that this is the fast
analytical path for x/y-aligned quadrilaterals.

A rotated or sheared rectangle becomes a `QPainterPath` and goes through
`fillPath` (`:1741`), which uses the outline rasterizer below.

### 4.3 Paths: outline mapping

`QOutlineMapper` (`qoutlinemapper.cpp`) turns a `QVectorPath`/`QPainterPath`
into a `QT_FT_Outline`: an array of points in 26.6 fixed point (1/64 px)
with per-point tags and contour ends. The painter transformation is applied
during the mapping. Cubic segments are flattened into line segments with
adaptive subdivision at a tolerance of 0.25 device pixels divided by the
matrix scale (`qoutlinemapper_p.h:80`); curves entirely outside the clipped
area collapse to a line. Coordinate range is bounded to about 2^23 in 8-bit
fraction (F24.8) or 2^15 in F16.16 depending on word size
(`qoutlinemapper_p.h:37-40`), which is where the "raster coordinate limit"
checks in the engine come from.

### 4.4 Rasterizing outlines: two different scan converters

The same outline is rasterized by one of two engines depending on the AA flag
(`QRasterPaintEnginePrivate::rasterize`, `qpaintengine_raster.cpp:3580-3670`):

* **Non-antialiased — `QRasterizer` / `QScanConverter`**
  (`qrasterizer.cpp:102-534,1104-1147`). Fixed-point 16.16 x coordinates,
  edges are clipped to the clip rect, sorted by top y, kept in an active edge
  list, insertion-sorted by x at each scanline; fill rule is winding or
  odd-even by sign/bit mask (`m_fillRuleMask = ~0` or `1`); spans get
  `coverage = 255`. Only horizontal/vertical edge spans exist; pixels are
  exactly in or out.
* **Antialiased — FreeType's gray rasterizer, `qgrayraster.c`**
  (1973 lines, derived from `ftgrays`). Analytic area coverage: each edge
  contributes its exact pixel area to an accumulation buffer, cells are
  swept into a coverage value 0..255, and spans are emitted through
  `QT_FT_RASTER_FLAG_DIRECT` callbacks. Qt keeps one `QT_FT_Raster` instance
  per paint engine (`qpaintengine_raster.cpp:318-323`) and gives it an
  8 KB stack cell pool (`MINIMUM_POOL_SIZE`, `qgrayraster_p.h:59`,
  `qpaintengine_raster.cpp:3607-3612`); if the pool overflows it reallocates
  on the heap and re-renders the remainder (`:3640-3664`). The 256 levels
  are computed from edge geometry; a pixel's coverage is not a supersample
  average.

`QRasterizer::rasterizeLine` (`qrasterizer.cpp:706-...`) does per-scanline
intersection of a thick line for the rectangle fast path; it uses the same
coverage accumulation as the gray rasterizer, but in Qt's own 16.16 code.

Non-antialiased ellipses take a third path: an integer midpoint ellipse
emitter, `drawEllipse_midpoint_i` (`qpaintengine_raster.cpp:170-...`,
`:3290-3318`), which writes full-coverage spans directly, with separate
pen and brush span functions. Antialiased or sheared ellipses fall back to
`QPaintEngineEx::drawEllipse` -> a path -> outline rasterizer.

Polygons are similar: `drawPolygon` fills via the outline mapper and
`rasterize`, and outlines with the same stroker choice as paths
(`:1890-1993`).

### 4.5 Pens

There are three pen implementations, chosen in `stroke`
(`qpaintengine_raster.cpp:1549-1615`) and `updatePen`:

1. **`fast_pen` -> `QCosmeticStroker`** (`qcosmeticstroker.cpp`): 1-pixel
   lines and 1-pixel cosmetic pens. Integer Bresenham-style line walk with
   per-pixel coverage for AA, dashed variant included; for opaque pens it
   calls a special `drawPixelARGB32Opaque` that writes the pixel directly.
   Paths, rects, polygons, points and text all use it (via `drawPath` or
   `drawLines`).
2. **`non_complex_pen` + `LinesHint` -> `QRasterizer::rasterizeLine`** per
   segment (`:1570-1612`): handles solid or dashed lines with flat/square
   caps when no shear is involved.
3. **Everything else -> `QPaintEngineEx::stroke` -> `QStroker`**
   (`qpaintengineex.cpp:350-...`, `qstroker.cpp`, 1253 lines): converts
   the pen to its outline polygon (joins, caps, miter limit, dash pattern
   through `QDashStroker`) and fills that outline with the outline
   rasterizer. `QPaintEngineEx::stroke` normally streams vertices through
   `begin`, `moveTo`, `lineTo`, `cubicTo` and `end`. The
   `QStrokerOps::strokePath` convenience method is used for the projective
   cosmetic-pen branch, so counting that symbol alone misses the usual
   general-stroke work.

## 5. Clipping

Clipping is span-based, not a per-pixel branch in the blenders.
`QClipData` (`qpaintengine_raster_p.h:311-390`,
`qpaintengine_raster.cpp:3785-4040`) stores, for every scanline, an array
of covered x-ranges, plus a bounding box. It has three shapes:

* **rect clip** — one span per row, flagged `hasRectClip`; the fast path
  uses the bounding box directly and clips spans in `qt_intersect_spans`
  before blending (`qt_span_fill_clipRect`, `:4154-4166`);
* **region clip** — one or more spans per row, built from `QRegion`
  rectangles once at `initialize()`;
* **path clip** — the clip path is itself run through `QOutlineMapper` and
  the active rasterizer with a span callback that writes intersection spans
  into a new `QClipData` (`QRasterPaintEngine::clip(QVectorPath)`,
  `:1120-1195`, `qt_span_clip` `:4171-...`). AA coverage from the clip
  spans multiplies the primitive's span coverage in `qt_intersect_spans`.

`QSpanData::adjustSpanMethods` (`:4611-4667`) picks the blend wrapper from
the clip: no clip -> `unclipped_blend`, rect clip ->
`qt_span_fill_clipRect`, anything else -> `qt_span_fill_clipped`. The
blend functions therefore never see coordinates outside the clip.

## 6. Blending the spans

`getOperator` (`qdrawhelper.cpp:3792-3890`) maps the `QPainter`
composition mode to an `Operator` (`qdrawhelper_p.h:193-221`): a
`funcSolid` / `func` pair for solid and source-fetched spans, plus
`destFetch` / `destStore` for the target format. One rewrite is
important: `SourceOver` with an opaque source is promoted to `Source`
(`qdrawhelper.cpp`, in `getOperator`), which removes the destination read
entirely.

The solid span functions:

* **`blend_color_argb`** (`qdrawhelper.cpp:4047-4082`): for the common
  32-bit formats. Gets the target scanline pointer directly
  (`rasterBuffer->scanLine(y) + x`) and calls `op.funcSolid(target, len,
  color, coverage)`. For `CompositionMode_Source` it inlines
  `qt_memfill` when coverage is 255; otherwise it scales the colour by
  coverage with `BYTE_MUL` and blends. Large span batches go to the GUI
  thread pool.
* **`blend_color_generic`** (`:4013-4045`): for other formats; fetches
  destination pixels into a stack buffer, runs `funcSolid`, stores them.
  Chunk size `BufferSize = 2048` pixels (`qdrawhelper_p.h:1036`). Opaque
  source fills with `destStore` write one pixel and replicate it
  (`spanfill_from_first`).
* **`qBlendTexture`** (`:5126-5265`): picks `processTextureSpans*` for
  the target format and blend type; texture spans fetch source pixels with
  the brush transform and alpha, then composite. Fast paths exist for
  unscaled opaque ARGB and for solid/alpha blending; the generic path splits
  work into 2048-pixel chunks.
* **`qBlendGradient`** (`:5267-...`): vertical linear gradients on
  ARGB32/RGB32 use `blend_vertical_gradient_argb`; other gradients use
  `blend_src_generic`, which evaluates `qt_fetch_linear_gradient` /
  `qt_fetch_radial_gradient` / `qt_fetch_conical_gradient` per pixel row
  and composites. Gradient colours are premultiplied in fixed-point tables.

The arithmetic is all integer on premultiplied 32-bit pixels
(`qcompositionfunctions.cpp`). `SourceOver` for a solid is
`dest = src + BYTE_MUL(dest, invAlpha)` with rounding
(`comp_func_solid_SourceOver_template`, `:698-712`); the general
source-over template checks opaque/transparent source pixels individually
(`:715-747`). The coverage value is folded into the source alpha before
that, so AA and clip coverage use the same operators. x86 builds select
SSE2/SSSE3/SSE4/AVX2 implementations of the composition tables
(`qdrawhelper_sse2.cpp`, `qdrawhelper_sse4.cpp`, `qdrawhelper_ssse3.cpp`,
`qdrawhelper_avx2.cpp`); the scalar table is `qt_functionForMode*_C`.

For fills estimated at 131,072 pixels or more (solid) or 32,768 pixels or
more (gradient/texture), `QT_THREAD_PARALLEL_FILLS`
(`qdrawhelper.cpp:3989-4011`) splits the span batch across the GUI thread
pool in 64-span segments. Small widget repaints stay below the threshold;
this is a large-image path, not part of a normal 1010x690 widget paint's
per-call cost.

## 7. Text

`QPainter::drawText` shapes text in the widget layer and arrives at
`QRasterPaintEngine::drawTextItem` / `drawStaticTextItem`
(`qpaintengine_raster.cpp:3085-3145`). `drawTextItem` calls
`drawCachedGlyphs` when `shouldDrawCachedGlyphs` accepts the transform
(this includes scale transforms, since glyphs are cached in device space);
otherwise it falls back to drawing the glyph outlines as paths through the
same outline rasterizer (`:3134-3140`).

`drawCachedGlyphs` (`:2767-2900`) has two modes:

* **Font engine has internal caching** — FreeType's engine returns a glyph
  bitmap directly with `fontEngine->glyphData(glyph, subpixelPosition,
  format, matrix)`; Qt rasterizes nothing itself for those glyphs. It passes
  the A8, Mono or A32 bitmap to `alphaPenBlt` with the glyph's offsets
  (`:2780-2823`). This is what the installed 6.12.1 build does: the runtime
  probe counted 44 `drawCachedGlyphs` calls, 341 `alphaPenBlt` calls and
  zero glyph-cache atlas fills.
* **No internal caching** — a `QImageTextureGlyphCache` atlas is used
  (`qtextureglyphcache.cpp`). `populate` lays glyphs into strips of
  `QT_DEFAULT_TEXTURE_GLYPH_CACHE_WIDTH = 256` pixels
  (`qtextureglyphcache_p.h:28`), doubling width when a row fills; glyphs
  with subpixel positioning get up to 12 quantized subpixel versions
  (`calculateSubPixelPositionCount`, `:22-58`); each cell is rendered with
  `fontEngine->alphaMapForGlyph` into an image, then copied into the atlas
  by `fillInPendingGlyphs` / `fillTexture` (`:207-...`,
  `QImageTextureGlyphCache::fillTexture`). The glyph bitmap is then drawn
  with the same `alphaPenBlt`.

`alphaPenBlt` (`:2540-2765`) is the glyph blitter. Fast path
(`fast_text`): a solid, opaque pen in `SourceOver`/`Source` calls the
format's `alphamapBlit` (A8), `bitmapBlit` (1-bit) or `alphaRGBBlit`
(A32) per glyph rectangle; otherwise it walks the glyph bitmap row by row
and emits spans through the normal pen blend. Subpixel glyph positions are
`QFixedPoint` values rounded to integer pixels at blit time, horizontal
subpixel information having already been baked into the chosen glyph
version; gamma correction is a flag on the blit
(`expectsGammaCorrectedBlending`).

The rasterizer therefore produces *shape* masks; *text* masks come from the
font engine (FreeType's smooth rasterizer in this build, or the path
rasterizer for the base `QFontEngine::alphaMapForGlyph` fallback). Exact
text parity depends on the font engine, font file, hinting/autohinter
settings and subpixel-position quantization, not only on the shape
rasterizer.

## 8. Images and pixmaps

`drawImage` / `drawPixmap` (`qpaintengine_raster.cpp:1995-2540`) try, in
order: a direct blit through `qBlendFunctions[dest][src]` (for
`ARGB32_Premultiplied` -> `ARGB32_Premultiplied`/`RGB32` this is
`qt_blend_rgb32_on_rgb32`, with SIMD versions in
`qdrawhelper_sse2.cpp` / `qdrawhelper_avx2.cpp`), a scaled blit through
`qScaleFunctions` for non-smooth scaling, the 2x high-DPI fast path, or
the generic texture-span path: the image is wrapped in a `QSpanData`
texture, its inverse matrix set, and the primitive is filled as a rectangle
(rectangle fast path when non-AA and axis-aligned, otherwise
`rasterizeLine` or an outline). Smooth transforms, perspective, tiling and
generic compositing modes all end up in `qBlendTexture`.

So image drawing either copies rows with an optimized blender or goes
through the same span machinery as everything else; there is no separate
compositor.

## 9. The exact-pixel contract

For a Sati software backend to reproduce Qt's output bit for bit, these are
the pieces that define the result, roughly in order of how easy they are to
get subtly wrong:

1. **Target format and arithmetic.** 32-bit premultiplied, B,G,R,A byte order
   on little-endian; integer blending with Qt's rounding in `BYTE_MUL` and
   `qcompositionfunctions.cpp`, including the coverage multiply for
   antialiased spans and the `SourceOver` -> `Source` promotion for opaque
   sources.
2. **Geometry rounding.** Non-AA rect edges round x/y/right/bottom to
   integers via `qRound`; non-AA scan conversion uses exact 16.16 edge
   geometry and full coverage; rotated/scaled coordinates go through the
   matrix in `qreal` then 26.6.
3. **Curve flattening.** Adaptive subdivision at 0.25 / scale device pixels
   (`QOutlineMapper::curveTo`); the flattening is part of the outline, not
   a post-process.
4. **AA coverage.** FreeType's gray raster algorithm (26.6 edges, 24.8
   accumulation, exact area) computes the 0..255 value; its output is
   deterministic for the same flattened outline and clip box. An independent
   supersampling rasterizer will not match it.
5. **Rect fast paths.** Axis-aligned rects bypass the outline rasterizer:
   integer row fills when non-AA, `rasterizeLine` area coverage when AA,
   ellipse midpoint when non-AA. Skipping these changes pixels at edges.
6. **Pen selection.** Which of `QCosmeticStroker` / `rasterizeLine` /
   `QStroker` runs changes both pixels and speed; the 1-pixel cosmetic path
   has its own coverage and endpoint rules (e.g. the 1/63 width tweak for
   opaque points, `qpaintengineex.cpp:837-855`).
7. **Glyph masks.** Same font engine and FreeType rendering path (hinting,
   gamma flag, 26.6 positioning, subpixel quantization to 12 steps) or the
   same outline path fallback. Sati's own glyph rasterizer must match
   FreeType's grey output, or text will differ while shapes match.
8. **Clip spans.** Rect/region/path clips reduce to the same span coverage
   multiplication; path clips are themselves rasterized by the same engine
   with the current AA flag.

## 10. What the real showcase actually paints

Measured with GDB breakpoints on the exported
`Qt_6_PRIVATE_API` symbols of `/usr/lib/libQt6Gui.so.6` (Qt 6.12.1)
while running `~/Projects/qt-widget-showcase/build/qt-widget-showcase`.
Counts are calls during the first two `QBackingStore::endPaint` paint
passes (paint 1 is the full first page, paint 2 is a smaller update):

| Entry point | Paint 1 | Paint 2 |
| --- | ---: | ---: |
| `QRasterPaintEngine::fill(QVectorPath)` | 297 | 57 |
| `QRasterPaintEngine::stroke(QVectorPath)` | 112 | 34 |
| `QRasterPaintEngine::fillRect(QRectF, QColor)` | 12 | 12 |
| `QRasterPaintEngine::fillRect(QRectF, QBrush)` | 14 | 16 |
| `QRasterPaintEngine::fillRect(QRectF, QSpanData*)` | 26 | 28 |
| `QRasterPaintEngine::drawRects(QRect)` | 7 | 10 |
| `QRasterPaintEngine::drawRects(QRectF)` | 26 | 4 |
| `QRasterPaintEngine::drawPolygon` | 89 | 9 |
| `QRasterPaintEngine::drawEllipse` | 46 | 6 |
| `QRasterPaintEngine::drawLines(QLine)` | 41 | 1 |
| `QRasterPaintEngine::drawLines(QLineF)` | 45 | 5 |
| `QRasterPaintEngine::drawTextItem` | 44 | 45 |
| `QRasterPaintEngine::drawCachedGlyphs` | 44 | 45 |
| `QRasterPaintEngine::alphaPenBlt` | 341 | 357 |
| `QRasterPaintEngine::drawPixmap(QRectF, QPixmap, QRectF)` | 3 | 3 |
| `QRasterPaintEngine::fillPath` | 0 | 0 |
| `QRasterPaintEngine::drawImage` | 0 | 0 |
| `QStrokerOps::strokePath` | 0 | 0 |
| `QTextureGlyphCache::populate` | 0 | 0 |
| `QImageTextureGlyphCache::fillTexture` | 0 | 0 |

What this says about the path Breeze takes:

* Almost every filled shape goes through `fill(QVectorPath)` and the
  outline rasterizer, not `fillPath`; `fillPath` is only the
  rotated/sheared `fillRect` and image-transform fallback.
* The original `strokePath` breakpoint missed the general stroker's normal
  streamed entry. A repeat of paint 1 with breakpoints at
  `QPaintEngineEx::stroke` and `QStroker::processCurrentSubpath` recorded
  180 hits on each, alongside 112 hits on the raster engine's exported
  `stroke` entry. These are separate symbol counts, not a partition of
  the same calls. The general stroker belongs in the Breeze parity work.
  Evidence: `odin-port-stroker.log` next to `raster-probe.log`.
* The `drawEllipse` and `drawRects` counts are entry points and do not
  distinguish geometry branches. The later state probe observed AA on all
  six outer ellipse calls in paint 1. It confirmed the normalized
  rectangle path's importance through the large non-AA background fill.
* Text is the largest single contributor to call count: 44 text items
  produce 341 `alphaPenBlt` glyph blits (about 7.8 glyphs per item), all via
  the FreeType engine's internal cache; the Qt glyph atlas path is unused
  here.
* Pixmaps are rare (3 calls) — Breeze's icons/check marks mostly come from
  painting primitives; image blitting is not where the widget time goes.
* The counts are calls, not time; they indicate which code paths must be
  identical, not their cost ranking.

### Timings and state from the runtime hook

An LD_PRELOAD probe wrapped the exported raster engine vtable entries and
timed each call; hooks on `alphaPenBlt`, `QFontEngineFT::glyphData`, and
FreeType calls recorded glyph work. It ran on the same 1010x690 RGB32
showcase. In the first paint, the measured engine interval was 3.49 ms;
the sum of outermost wrapped-call intervals was 2.30 ms. The gap includes
engine work outside those virtual calls and probe overhead, so these are not
a decomposition into exclusive CPU costs.

| Outermost call, paint 1 | Count | Inclusive time | Largest call |
| --- | ---: | ---: | ---: |
| `fillRect(QRectF,QBrush)` | 14 | 1.09 ms | 0.930 ms |
| `drawTextItem` | 44 | 0.697 ms | 0.098 ms |
| `drawRoundedRect` | 23 | 0.286 ms | 0.057 ms |
| `stroke(QVectorPath)` | 4 | 0.080 ms | 0.030 ms |
| `drawEllipse(QRectF)` | 6 | 0.055 ms | 0.012 ms |
| `drawPolygon(QPointF)` | 9 | 0.020 ms | 0.004 ms |
| `drawRects(QRect)` | 7 | 0.018 ms | 0.013 ms |

The 0.930 ms outlier is identified by the captured call arguments: opaque
`#eff0f1`, composition mode `Source`, identity transform, rectangle
`(119,69 891x621)`, about 553k pixels. It takes the un-antialiased
normalized-rectangle path and is eligible for the format's direct row-fill
callback; it is not a gradient or path-rasterization cost. On the forced
warm repaint, engine time was 2.30 ms, with 1.69 ms summed outer-call time;
the same large background fill took 0.953 ms. The forced repaint is useful
for repeatability but is not the showcase's naturally scheduled second
paint (the latter was intermittent).

In paint 1, 160/164 outer calls used SourceOver and four used Source;
all had opacity 1. The live brush-data types after calls were 77 Solid and
87 None; pen data were 152 Solid and 12 None. No gradient or texture span
data appeared on these outer calls. State render-hint bitmasks were 2:67,
3:7, 6:39, and 7:51. The effective matrix was identity for 29 calls,
a translation for 133, and rotated for two. The captured geometry includes
the 553k-pixel background, 1010x30 top strip, small control fills, and
stroked rounded controls; the hook cannot count the actual spans or
touched pixels for arbitrary path calls.

Clip entry points during this paint were 9 `clip(QRegion)`, 13
`clip(QRect)`, and one `clip(QVectorPath)`. The path call resolved to a
rect clip even with the AA hint set; no antialiased clip coverage was
observed. Clip entry-point counts do not imply each primitive had a distinct
clip: widget clips are commonly inherited and reused.

### Glyph runtime configuration

The loaded FreeType runtime reported version 2.15.0. Paint 1 used Noto Sans
Regular at 13 px and 18 px; its Qt engine reported default hint style
`HintLight`, default load flags `0x200` (ignore global advance width),
antialiasing enabled, subpixel rendering disabled, LCD filter 1, embedded
bitmaps disabled, force-autohint disabled, stem darkening disabled, no
transform/embolden/oblique, A8 glyph format, and no gamma correction.
FreeType saw 142 regular glyph loads with `0x10208` and 142 with
`0x12a09`; it rendered 142 glyphs in `FT_RENDER_MODE_NORMAL`. The latter
flags include the no-scale/linear-design/ignore-transform metrics query
flags in addition to the light target and default flags; they are not a
second raster mode. Separate pre-paint metrics-only loads occurred while
warming glyph data. The 341 glyph blits are not one-to-one with these load
calls because cached glyphs and metric queries have different lifetimes.

### Repeatability and SIMD comparison

Two independent forced warm-paint runs produced identical full raw backing
images (SHA-256
`3b91e2aea6d7e52bbc8cfcefb48b49df6a8d4e76e1191815b2abaf238d0af423`).
A fixed offscreen `QImage::Format_ARGB32_Premultiplied` scene exercising
rect fills, a gradient, a cubic path, clipping, translucent ellipses and
Noto Sans text also produced byte-identical output with the default CPU
features and with optional features disabled using
`QT_NO_CPU_FEATURE="avx2 avx sse4.2 sse4.1 ssse3 sse3 fma"`. The raw
image SHA-256 was
`fba18c2b52c97c4adb1804df06745fab4c8f141c9736ac6381ec59a41173ae53`
in both runs (zero differing bytes/pixels).

This compares the runtime-selected path to the remaining x86 baseline, not
to the scalar C table: this Qt build is compiled with SSE2 and installs its
SSE2 composition functions unconditionally. Disabling `sse2` would violate
that baseline and cannot restore the scalar table. The measured equality is
evidence for this scene and build, not a proof for every format/operator.

### Thread-pool threshold and participation

The real showcase paint 1 and forced paint 2 submitted no GUI thread-pool
work. This is expected for its mostly small fills; its 553k opaque background
uses the direct rectangle row-fill path rather than span blending.

A separate offscreen RGB16 harness verified the interposition and boundary.
The solid-color span path submitted no jobs for 256x511 (130,816 pixels)
and eight jobs for 256x512 (131,072 pixels). A gradient path submitted none
for 64x511 (32,704 pixels) and eight jobs for 64x512 (32,768 pixels).
These outcomes match `MinParallelSolidPixels = 1<<17` and
`MinParallelBlendPixels = 1<<15` together with the required multi-segment
span count. With `QT_NO_GUI_THREADPOOL=1`, the 64x512 gradient submitted
zero jobs. A 2560x1600 RGB16 stress scene submitted 24 jobs. Thus the
`QThreadPool::start(QRunnable*, int)` hook is confirmed to see the calls,
and the thresholds are reachable; they were simply not reached by the
showcase's span fills.

## 11. What porting it to Sati would take

### Translate the data flow, not the class hierarchy

The first implementation lives in [`src/raster/`](../src/raster/README.md)
and runs in the native Wayland SHM demo. The design below also covers Qt
features that the port does not yet implement.

Port the rasterizer as an Odin package that accepts ordered paint commands,
a borrowed pixel target, and reusable scratch memory. Keep it independent of
SDL and Wayland. The same entry point can render test images in memory or
write directly into the pixel slice from
[`wayland_shm.Frame`](../src/presentation/wayland_shm/README.md). Qt's private
class and struct layouts are reference material, not an ABI for the port.

| Qt 6.12.1 source construct | Idiomatic Odin representation |
| --- | --- |
| `QPainter → QPaintEngineEx → QRasterPaintEngine`, virtual overrides, and `Q_DECLARE_PRIVATE` (`qpaintengine_raster_p.h`) | One raster context struct with ordinary package procedures. Dispatch over the tagged paint-command union, then select the same fast path Qt selects. Keep the backend interface at the application boundary; there is no need for a vtable per primitive. |
| `QPainterState` and derived `QRasterPaintEngineState`; `QPainter::save/restore`, `createState`, and lazy `ensurePen/ensureBrush` | Use explicit state values: transform, hints, opacity, composition, clip and pen/brush. Resolve state per command, or snapshot it on a value stack if the command stream has save/restore. Share immutable clip/material data by index. Keep derived flags separate so restoring or changing state cannot retain a stale fast-path decision. |
| `QSpanData` enum, raw union, bitfields and cached callback fields (`qdrawhelper_p.h`) | Use a tagged union of solid, gradient and texture source data; separate prepared source, destination and clip. Select the clip/blend procedure once per draw or batch. Use Odin booleans or a `bit_set` for independent flags. No C++ field-layout compatibility is needed. |
| `QVectorPath`, `QOutlineMapper`, `QScanConverter`, and the C `QT_FT_Outline` contract | Represent path verbs and points as borrowed slices; keep transformed contours and active edges in scratch arrays. Pass a compact outline to the AA converter. Preserve its tags, contour ends, fill rule and flattening order. `qgrayraster.c` is already C; its math does not need an object-model translation. |
| `QStrokerOps` subclasses, virtual `processCurrentSubpath`, and move/line/cubic hooks (`qstroker_p.h`, `qpaintengineex.cpp`) | Keep a pen value and explicit cosmetic-line, simple-line and outline-stroke procedures. General stroking writes verbs and points into an outline builder, which goes back through fill. Dashing can feed the builder or line walker as appropriate; no base class is needed. Preserve transform order relative to outlining, especially for cosmetic pens. |
| `QClipData` owns a growable span array and stores pointers to spans per row | Keep a rect fast path. Represent complex coverage with a span slice and row ranges indexed into it. Indices stay valid when a growable backing array moves. Distinguish no clip, an empty clip, and a full-coverage clip. |
| `QSpanBuffer` invokes `ProcessSpans(count, ptr, void*)`; its destructor flushes the final partial batch (`qrasterizer.cpp`) | Use a fixed batch array plus a count and pass a borrowed `[]Span` to a typed procedure with explicit context. Flush on a full batch and explicitly finish the final batch on success. If an operation can fail, don't use an unconditional `defer` to write an incomplete batch. |
| `QScopedPointer`, `unique_ptr`, `shared_ptr`, Qt containers and temporary images | Assign each resource an owner. The presenter owns the target, the frame owns command data, the raster context owns persistent caches, and scratch allocations last through a draw or frame as needed. Use slices for borrows, allocator-backed dynamic arrays for growth, and explicit cleanup. |
| `template<class Ops>` kernels in `qcompositionfunctions.cpp`, `scanConvert<AllVertical>`, and SIMD table overrides in `qdrawhelper.cpp` | Start with concrete 32-bit solid-source and pixel-source kernels. Odin `$T` and `when` can express compile-time specialization if another format or a proven hot path needs it. Match the selected Qt implementation byte for byte before swapping in a faster kernel. |
| `QFixed` overloaded conversions/operators, `QTransform`, and `QRect`/`QRectF` overloads | Use explicitly named conversions and distinct integer types for raw 26.6 and 16.16 values. Keep transform math at the source precision through quantization. Convert sizes and edges at the same point as Qt, including its inclusive integer rectangle APIs. Odin's procedure groups can offer convenient call syntax without conflating the algorithms. |

For example, `Argb32OperationsC::multiplyAlpha8bit` calls `BYTE_MUL`.
The packed implementation in `qdrawhelper_p.h` applies this exact
calculation independently per channel. The unrolled integer spelling can
come later:

```odin
scale_channel :: proc(channel, coverage: u8) -> u8 {
	product := u32(channel) * u32(coverage)
	return u8((product + (product >> 8) + 128) >> 8)
}
```

An Odin check matched the packed Qt calculation for all 65,536
channel/coverage pairs. This checks the arithmetic helper, not the entire
composition path.

For solid SourceOver, `comp_func_solid_SourceOver_template` first scales
the already-premultiplied source by the coverage, then computes the
destination factor from that scaled source alpha. Do not combine the two
multiplications in a float expression and round once at the end. The
`fillRect` fast path also rounds transformed **edges**, not width and height
independently. These are behavior contracts; changing languages does not
change them.

Sati already has a tagged `Paint_Data` inside `Render_Command` and an ordered
`Paint_Frame` built in `src/paint.odin`. Reuse their command semantics where
they retain the information Qt's raster paths need. Those types currently
live in `src/renderer/renderer_sdl3.odin`; the CPU package should consume
platform-independent commands rather than import the SDL renderer. The
current SDF-shaped commands are not a complete Qt path representation.
Add explicit paths and stroke parameters where matching a rounded shape,
join, cap or clip depends on data Sati currently discards.

### Implementation order and verification

First match opaque and translucent 32-bit rects, including translated clips
and negative/fractional edges. Then match AA rectangles, path fills and
stroked rounded controls. Add glyph masks and image blits once those can be
tested independently. Keep Qt in the reference harness: feed each renderer
the same parameters and compare raw pixels, including both opaque RGB32 and
premultiplied targets. Check the source file's license before translating
implementation code: Qt's `qgrayraster.c` lists different terms from
`qrasterizer.cpp` and `qcompositionfunctions.cpp`.

### Source pieces

None of the rasterizer above is large or architecture-specific, and none of
it needs the GPU:

* `qgrayraster.c` (~2,000 lines C, fixed-point FreeType-derived) is the
  biggest standalone piece; it is what defines antialiased path coverage.
* The outline mapper (~240 lines of path conversion plus Bézier flattening)
  and the `QOutlineMapper` clipping/26.6 packing are small.
* `QScanConverter` is ~400-500 lines of fixed-point active-edge-list code.
* `QCosmeticStroker` is ~1,000 lines including the dashed/AA variants; the
  parts Breeze exercises are the 1-pixel solid/AA line walkers and pixel
  stores.
* `QStroker` (~1,250 lines) produces outlines when neither the cosmetic
  nor the simple line fast path applies. The showcase exercises it, so a
  parity milestone needs general outlining for the observed pens.
* Span blending for the operators Breeze uses is a few hundred lines of
  integer code; the full composition table is ~4,400 lines (many rare
  operators, RGB64/float formats), not all needed for parity with the
  current designs.
* Glyphs: either link the same FreeType engine invoked with the same load
  flags and rasterizer settings, or reproduce its grey raster for outlines;
  the existing Sati font/cache path already owns glyph atlases.

The verification oracle is also direct: render the same display list into an
offscreen `QImage` with Qt (or reuse the showcase's Qt exporter images) and
compare bytes against Sati's software backend for each primitive family in
the order above — rects, AA rects, paths, ellipses, lines, clips, text,
images, then whole pages. A mismatch localizes to one of the algorithms in
section 9 rather than to a whole-scene diff.

## 12. Remaining limits

The runtime probe now measures entry-point timing/state, clipping calls,
glyph settings and FreeType load/render activity. It does **not** intercept
the private `ProcessSpans` callbacks or the private/static blend functions.
Consequently exact span counts, per-span coverage and exact touched-pixel
counts for path/AA operations remain unavailable from this instrumented
showcase run. The `alphaPenBlt` hook does give exact glyph bitmap blit
counts and pixel totals.

The SIMD A/B checks cover one representative fixed scene and the two
forced-paint raw images; they do not exhaust every image format,
composition operator, CPU-feature table or font/cache state. The SSE2
baseline prevents a true scalar-table comparison in this build. No
antialiased path clip occurred in the captured showcase paint. These are
scope limits, not inferred equivalence claims.

## 13. Reproduce

The probe is `rasterprobe.py` in
`~/.local/share/opencode/files/docs/sati-breeze-comparison/latency/qt-deep`.
It sets GDB breakpoints on the exported raster entry points, counts hits per
`QBackingStore::endPaint` pass, and stops after two passes:

```
cd ~/.local/share/opencode/files/docs/sati-breeze-comparison/latency/qt-deep
gdb -q -batch -x rasterprobe.py \
    --args ~/Projects/qt-widget-showcase/build/qt-widget-showcase
```

The captured run is `raster-probe.log` next to the script. Qt symbols are
read from `libQt6Gui.so.6`'s exported `Qt_6_PRIVATE_API` set; static
helpers such as `blend_color_argb` and `QOutlineMapper` are not exported
and so are absent from the count.

The deeper vtable/FreeType/thread-pool probe and raw captures are in the same
directory as `paintprobe.cpp` and `paintprobe.so`. For example:

```
LD_PRELOAD=./paintprobe.so PAINTPROBE_FORCE_UPDATE=1 PAINTPROBE_STOP=2 \
  PAINTPROBE_OUT=run.out PAINTPROBE_DUMP=run.raw \
  ~/Projects/qt-widget-showcase/build/qt-widget-showcase
```

The fixed SIMD/thread-pool harness is `qtbench.cpp`; build it against
`Qt6Gui Qt6Core`. Its normal mode writes a raw 720x740
`ARGB32_Premultiplied` image to `/tmp/opencode/qtbench.raw`. `poolhook.cpp`
wraps the exported `QThreadPool::start(QRunnable*, int)` method to count
parallel-fill submissions; `qtbench big WIDTH HEIGHT [solidonly]` runs the
RGB16 threshold scene. Set `QT_QPA_PLATFORM=offscreen` for both harnesses.
