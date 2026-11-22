# Text/fonts audit — commit `c7e7424`

Scope: font loading, font handles and default selection, pixel-size conversion, SDL_ttf shaping, measurement caching, glyph keys/rasterization, the CPU side of glyph submission, and the text-configuration boundary. Primary files are `sati/fonts.odin`, `sati/renderer_text.odin`, `sati/layout.odin`, `sati/ui.odin`, `sati/paint.odin`, `sati/renderer_quad.odin`, `sati/app.odin`, `clay/clay.odin`, and `shaders/quad.frag`.

The renderer/GPU lifecycle audit already covered atlas page storage, fallback texture, nearest-sampler ownership, `Glyph.frame_last_used`, and device-loss/recovery behavior. Those findings are not repeated here unless they specifically concern font shaping, measurement caching, glyph identity, or CPU→GPU glyph submission. No production code was changed by this audit.

## Baseline and inventories

- Clean baseline: `git archive c7e7424` passed `odin test sati` and `odin build src`.
- Inventories in this directory:
  - `file_sizes.txt` — exact line counts for every `.odin` file and the relevant shaders.
  - `procs_by_refs.txt`, `types_by_refs.txt`, `fields_by_refs.txt` — every textual whole-word occurrence in all `.odin` files, with every `file:line`. Counts include definitions, comments, strings, and homonyms; they are not semantic call counts.
  - `zero_or_one_refs.txt` — definitions with at most one textual reference.
  - `rg-evidence.txt` — grouped raw evidence for font lifecycle, size conversion, shaping, measurement cache, text config, paint text, atlas, instance emission, shader glyphs, warnings, and config constants.
  - `probe.odin.txt` — disposable size probe run against the clean baseline.
- Measured sizes from the probe:
  - `Fonts` 560 B; `Font_Entry` 32 B; `Font_Options` 32 B.
  - `Text_Run` 24 B; `Text_Glyph` 44 B; `Glyph_Key` 12 B; `Glyph_Bitmap` 32 B.
  - `Paint_Text` 40 B; `CLAY.TextElementConfig` 40 B; `FONT_COUNT_MAX` 16.
- `odin doc ./sati` was also checked. It lists `font_shape`, `font_rasterize`, `font_engine_create/destroy`, `set_default_font`, `default_font`, `Font_Options`, `Fonts`, `Glyph_Key`, `Glyph_Bitmap`, `Text_Glyph`, and `Text_Run`, even though several cannot be called usefully from another package.

## Core design

`load_font` opens an SDL_ttf face from a path or embedded bytes and stores it in a 16-entry flat table (`fonts.odin:177-256`, `:318-340`). `FONT_DEFAULT` is handle zero and aliases `Fonts.font_default` through `font_resolve` (`fonts.odin:12`, `:355-365`). Glyph size is derived from `Text_Config.font_size × pixel_density` in `font_shape` (`fonts.odin:81-86`), and SDL_ttf's custom text engine records shaped COPY operations as `Text_Glyph` values (`fonts.odin:70-79`, `:93-149`).

Clay measures text through `measure_text` (`ui.odin:168-188`, registered at `app.odin:260`) and later emits `Paint_Text` commands from Clay render data (`paint.odin:296-303`). `gpu_append_text` looks up or rasterizes each glyph, then emits a `KIND_GLYPH` instance (`renderer_text.odin:60-94`). The fragment shader samples atlas coverage from one of 16 bound textures (`shaders/quad.frag:18-24`, `:98-119`, `:377-383`).

## Ranked findings

### 1. Dead `image_type` local in `font_rasterize` — delete

Evidence / all `image_type` references:

- `sati/fonts.odin:156` — `image_type := SDL_TTF.ImageType.ALPHA`
- `sati/fonts.odin:157` — `SDL_TTF.GetGlyphImageForIndex(entry.font, key.index, &image_type)`

There are no other `image_type` references in `sati/`, `src/`, or `clay/`. The local is passed by address but never read afterward. SDL documents the parameter as a pointer filled in by SDL that may be `NULL` (`vendor/sdl3/ttf/include/SDL_ttf.h:1133`).

**Change:** delete `fonts.odin:156` and pass `nil` at `:157`. Format validation, if wanted, is a separate design change.

**Tradeoff:** none. The alpha extraction at `fonts.odin:170-171` already assumes the format; this edit does not change that assumption.

### 2. `sizing_*` aliases are unused relabels — delete

Evidence / all references:

- `sati/layout.odin:40` — `sizing_fit :: fit`
- `sati/layout.odin:41` — `sizing_grow :: grow`
- `sati/layout.odin:42` — `sizing_fixed :: fixed`
- `sati/layout.odin:43` — `sizing_percent :: percent`

`rg -F` finds only these four definition lines. The underlying `fit`, `grow`, `fixed`, and `percent` definitions remain used (`layout.odin:16-33`, `src/layout.odin:19,47,68,81`).

**Change:** delete `layout.odin:40-43`.

**Tradeoff:** source-breaking for hypothetical out-of-tree callers; no in-tree caller exists.

### 3. Every text element is shaped twice per frame — optional cache

Evidence / all `font_shape` references:

- `sati/fonts.odin:81` — definition.
- `sati/ui.odin:176` — measurement path using `positions = false`.
- `sati/paint.odin:299` — paint path using the default `positions = true`.

The frame sequence is `CLAY.SetMeasureTextFunction(measure_text, state)` at `app.odin:260`, `CLAY.BeginLayout()` at `app.odin:394`, measurement at `ui.odin:168-188`, `CLAY.EndLayout(...)` at `app.odin:410`, then `ui_paint_build(...)` at `app.odin:436`. `font_shape` performs `CreateText` → `UpdateText` → `GetTextSize` → two op scans every time (`fonts.odin:93-110`). Clay's cache stores only dimensions (`clay/clay.odin:499`, `:509`); it does not retain glyph runs.

**Why it matters:** full shaping and op traversal are paid twice for the same text. The measurement pass computes the positions and then throws them away; the paint pass rebuilds them.

**Change:** in `measure_text`, store the shaped `Text_Run` in a per-frame table keyed by font handle, size, letter spacing, and text bytes; look it up in `paint.odin:299`, falling back to a fresh shape on miss. Invalidate with the same events that drive `measure_cache_dirty`.

**Tradeoff:** retains glyph slices from layout into paint and requires a reliable key. **Unverified:** the C Clay source is not vendored here, so the assumption that the measure callback runs once per distinct text element per frame needs confirmation.

### 4. `Paint_Text` carries unused dimensions; the paint path pays for them — simplify

Evidence / all relevant references:

- `Text_Run` definition: `fonts.odin:60-63`; constructed with `width/height` at `:99`; `width` modified at `:110`.
- `run.width` accesses: `fonts.odin:110` (write), `ui.odin:187` (read). `run.height` access: `ui.odin:187` (read). The field declarations are at `fonts.odin:62`.
- The cluster scan at `fonts.odin:101-109` exists solely to feed `fonts.odin:110`; it runs even when `positions == true`.
- `Paint_Text` references: `paint.odin:37` (definition), `:38` (`run` field), `:55` (union member), `:303` (construction), `renderer_quad.odin:140` (switch case), `renderer_text.odin:61` (constructor parameter).
- The GPU consumer reads only `data.run.glyphs` at `renderer_text.odin:62` and `data.color` at `:83`.

**Why it matters:** the paint call at `paint.odin:299` pays for an extra cluster-count pass and then carries two floats that no renderer reads.

**Change:** make `Paint_Text { glyphs: []Text_Glyph, color: CLAY.Color }`, read `glyphs` in `gpu_append_text`, and move the `fonts.odin:101-110` block under `if !positions` or split measurement and shaping into two procedures.

**Tradeoff:** measurement still needs width including inter-cluster spacing; keep that arithmetic in the measurement path. Verify dimensions are unchanged before removing the paint-side pass.

### 5. Glyph raster is staged through an ARGB surface and a temporary `Glyph_Bitmap` — optional

Evidence / all `Glyph_Bitmap` references:

- `sati/fonts.odin:65` — definition.
- `sati/fonts.odin:153` — return type of `font_rasterize`.
- `sati/renderer_text.odin:423` — only consumer.

`font_rasterize` gets an SDL surface at `fonts.odin:157`, converts it to `.ARGB8888` at `:160`, allocates `w*h` bytes at `:163`, extracts alpha at `:167-172`, and returns the temporary at `:174`. `atlas_add_glyph` immediately deletes it at `renderer_text.odin:425` and copies each row into the page at `:430-433`.

**Why it matters:** two allocations and two full copies per new glyph before the atlas upload; the `Glyph_Bitmap` type exists only for that hop.

**Change:** give `font_rasterize` a destination slice plus stride/origin, or inline alpha extraction into `atlas_add_glyph`; then delete `Glyph_Bitmap`.

**Tradeoff:** a destination parameter couples `fonts.odin` to atlas stride. **Unverified:** the vendored SDL_ttf directory contains headers and binaries but no source; confirm the actual surface format for `TTF_IMAGE_ALPHA` at runtime before assuming `ConvertSurface` is a pure round-trip.

### 6. Glyph positions are divided by density and immediately re-multiplied — optional

Evidence:

- `fonts.odin:85` computes `pixel_size = round(size * density)`.
- SDL emits `copy.dst` in those device pixels; `fonts.odin:141-143` divides it by `density` into logical `Text_Glyph.bounds`.
- `renderer_text.odin:77-82` adds `command.bounds` and calls `device_pixel_rect(bounds, scale)`.
- `device_pixel_rect` multiplies by `scale` at `renderer_quad.odin:347-354`.
- `scale` comes from `state.layout.pixel_density` at `app.odin:457`; that value is set at `app.odin:93,358-359` and used in shaping at `ui.odin:180` and `paint.odin:300`.

**Why it matters:** each glyph rect is divided by the same density that is later re-applied, with rounding only at the far end.

**Change:** keep `Text_Run.width/height` logical for Clay, but store `Text_Glyph.bounds` in device pixels by scaling `copy.dst` directly and applying `spacing * density`; skip `device_pixel_rect` for glyphs and add `command.bounds * scale`.

**Tradeoff:** fractional densities can shift glyph positions by a pixel. Needs pixel-exact comparison at 1.25, 1.5, and 2.0 before adoption.

### 7. `measure_cache_dirty` is Clay cache state living on `Fonts` — optional move

Evidence / all `measure_cache_dirty` references:

- `sati/fonts.odin:44` — definition.
- `sati/fonts.odin:255` — set by `load_font`.
- `sati/fonts.odin:289` — set by `destroy_font`.
- `sati/fonts.odin:310` — set by `set_default_font`, which itself has no caller.
- `sati/app.odin:390` — read.
- `sati/app.odin:392` — cleared.

Separately, `app.odin:354-361` calls `CLAY.ResetMeasureTextCache()` directly when `pixel_density` changes, without touching the flag. Callback registration is at `app.odin:260`.

**Why it matters:** one subsystem owns a flag whose only consumer resets another subsystem's cache, and density changes bypass the flag entirely. One of the three setters is dead code.

**Change:** move the flag to `Layout`/`State`, or route all invalidations through one helper; delete the dead setter branch if `set_default_font` is dropped.

**Unverified:** `clay/clay.odin:509` does not document whether `Clay_ResetMeasureTextCache` is safe outside a frame, so direct calls from `load_font`/`destroy_font` need validation.

### 8. Every glyph key repeats `pixel_size` — optional split

Evidence / all `Glyph_Key` references:

- `sati/fonts.odin:48-52` — definition.
- `sati/fonts.odin:55` — `Text_Glyph.key` field.
- `sati/fonts.odin:152` — `font_rasterize` parameter.
- `sati/renderer_text.odin:416` — `atlas_add_glyph` parameter.
- `sati/renderer_text.odin:435` — copied into an atlas `Glyph`.

`pixel_size` is computed once at `fonts.odin:85` and placed in every glyph at `:138`. `gpu_append_text` reads `key.font`, `key.index`, and `key.pixel_size` at `renderer_text.odin:63-65`.

**Why it matters:** a u16 is repeated in every 44-byte `Text_Glyph`, and the full key is constructed per glyph. The atlas must still keep `pixel_size` in `Glyph` because different text sizes collide otherwise (`renderer_text.odin:250-286`).

**Change:** put `pixel_size: u16` on `Text_Run`; reduce `Text_Glyph` to `{font, index, source, bounds}`; pass the run size once to `gpu_append_text`/`atlas_add_glyph`.

**Tradeoff:** `font` cannot be hoisted: fallback fonts change it per glyph at `fonts.odin:126-135`.

### 9. Load-time `point_size` is always overwritten before rasterization — optional API cleanup

Evidence / all references:

- `FONT_POINT_SIZE_DEFAULT`: `fonts.odin:19`, `:204`.
- `Font_Options.point_size`: `fonts.odin:25`, `:204`.
- Local `point_size`: `fonts.odin:204`, `:208`, `:220`.
- Every shaping/rasterizing path calls `font_ensure_pixel_size` at `fonts.odin:86` and `:155`, which calls `SDL_TTF.SetFontSize` at `:374`.
- The only in-tree `load_font` call is `src/main.odin:15`; it supplies only `path`.

**Why it matters:** two size concepts are exposed where only the derived pixel size is observable.

**Change:** drop `Font_Options.point_size` and `FONT_POINT_SIZE_DEFAULT`; use one internal constant solely to satisfy `OpenFont`, and document that glyph size comes from `font_size × density`.

**Unverified:** `TTF_SetFontSize` point-vs-pixel semantics in the linked SDL_ttf version; behavior is unchanged by this cleanup.

### 10. Internal shaping types/functions are exported but uncallable; two public helpers have no callers — API retirement

Evidence:

- `odin doc ./sati` lists `font_shape` (`fonts.odin:81`; calls at `ui.odin:176`, `paint.odin:299`), `font_rasterize` (`fonts.odin:152`; call at `renderer_text.odin:423`), `font_engine_create/destroy` (`fonts.odin:72,77`; references at `:90`), `Text_Run` (`fonts.odin:60`), `Text_Glyph` (`fonts.odin:54`), `Glyph_Key` (`fonts.odin:48`), `Glyph_Bitmap` (`fonts.odin:65`), and `Fonts` (`fonts.odin:38`).
- `set_default_font` has exactly one textual reference: its definition at `fonts.odin:293`.
- `default_font` has exactly one textual reference: its definition at `fonts.odin:314`.
- External callers cannot name `^Fonts`: `State` is `@(private)` at `app.odin:14-15`, and `get_state` is `@(private)` at `app.odin:286-287`.
- Internal helpers are already private: `font_add` `fonts.odin:318`, `font_entry` `:342`, `font_resolve` `:355`, `font_ensure_pixel_size` `:367`, `font_shutdown` `:383`.

**Why it matters:** the documented API advertises support that external packages cannot use, and two public APIs are dead in-tree.

**Change:** add `@(private)` to the internal types/functions; delete `set_default_font` and `default_font` unless intentionally public. Keep `load_font`, `destroy_font`, and `Font_Options` public.

**Tradeoff:** source-breaking for hypothetical downstream users; no in-tree external use exists.

### 11. Glyph slice is overallocated to `num_ops` — optional exact sizing

Evidence:

- `fonts.odin:112` allocates `make([]Text_Glyph, int(data.num_ops), allocator)`.
- Only `.COPY` ops are written at `fonts.odin:118-146`; `glyph_count` is incremented at `:146`.
- The slice is truncated at `fonts.odin:148`.
- The cluster count is derived manually at `fonts.odin:101-109`, while SDL exposes `num_clusters: c.int` and `clusters: [^]SubString` in `vendor/sdl3/ttf/sdl3_textengine.odin:44-45` / `include/SDL_textengine.h:120-121`.
- The same text-offset change detection is repeated at `fonts.odin:114-123`.

**Why it matters:** arena capacity for FILL/NOOP slots stays reserved until frame end, and cluster identity is derived twice from the op stream.

**Change:** count `.COPY` ops during the existing cluster scan and allocate exactly that many `Text_Glyph` values; optionally use SDL's cluster fields instead of `text_offset_previous`.

**Unverified:** whether `num_clusters` is populated for all engines; the vendored binding does not document that guarantee.

### 12. Relabel-only wrappers and inconsistent key plumbing — low-value cleanup

Evidence:

- `color_to_fcolor`: definition `renderer_quad.odin:366`; uses `renderer_text.odin:83`, `renderer_quad.odin:132,133,219,247,248,285,323,339`.
- `atlas_lookup_glyph`: definition `renderer_text.odin:269`; only call `renderer_text.odin:64`, which destructures three fields from the key at `:63`.
- `atlas_add_glyph` takes the whole key at `renderer_text.odin:416`.
- `text()` maps `Text_Config` field-for-field into `CLAY.TextElementConfig` at `ui.odin:190-209`; in-tree calls are `widgets.odin:35` and `src/layout.odin:34,149,164`.

**Change:** make `atlas_lookup_glyph(renderer, key: Glyph_Key)` and pass `placed.key` directly. Leave `color_to_fcolor` and `text()` alone unless readability specifically benefits; inlining them buys nothing.

## Non-findings — keep as-is

- `font_engine_create` writing `text.internal.engine_text` at `fonts.odin:73` and clearing it at `:78` is required by the SDL text-engine contract (`vendor/sdl3/ttf/include/SDL_textengine.h:147-149`); it is not a dead write.
- `Glyph_Key.font` cannot be hoisted into `Text_Run`: fallback fonts change it per glyph at `fonts.odin:126-135`, and each glyph key is used by `gpu_append_text` at `renderer_text.odin:63-65`.
- `run.width/height` are needed by Clay measurement at `ui.odin:187`; only the paint-path copy is redundant.
- `point_size` must still be supplied to `OpenFont`; the finding is about exposing it as configuration, not about removing the argument.
- Atlas page storage, fallback texture ownership, nearest sampler sharing, and glyph `frame_last_used` are renderer-phase findings; do not relitigate them here.

## Delete list

Unconditional:

- `sati/fonts.odin:156` — dead `image_type` local; pass `nil` at `:157`.
- `sati/layout.odin:40-43` — four unused `sizing_*` aliases.

Optional, after verification:

- `sati/paint.odin:37-40,303` and `sati/renderer_text.odin:61-62` — replace `Paint_Text.run` with glyphs.
- `sati/fonts.odin:101-110` — skip paint-side cluster counting.
- `sati/fonts.odin:65,153` and `sati/renderer_text.odin:423-433` — remove the `Glyph_Bitmap` staging hop.
- `sati/fonts.odin:25,19,204` — drop configurable load-time `point_size`.
- `sati/fonts.odin:293,314` — dead public helpers.

## Ordered plan

1. Apply only the unconditional deletions. Run `odin test sati`, `odin build src`, and confirm `rg -F` finds no remaining `image_type` or `sizing_*` names.
2. Split `Paint_Text` from `Text_Run` and skip paint-side cluster counting. Snapshot Clay dimensions and glyph-rect data at default and fractional densities before/after.
3. Add a per-frame shaped-run cache only after confirming Clay's callback frequency. Compare glyph counts and rects against the baseline.
4. Rework glyph raster staging only after a runtime check of the SDL surface format. Pixel-compare glyphs at several sizes.
5. Move `measure_cache_dirty`, retire public internals, and drop `point_size` as separate API changes; run `odin doc ./sati` and resolve downstream compatibility first.
6. Treat exact glyph-slice sizing, the density round-trip, and key/wrapper cleanup as independent follow-ups; do not bundle them with behavior changes.

## Unverified

- No framebuffer or pixel-level comparison was run for text/glyph output.
- SDL_ttf surface format for `TTF_IMAGE_ALPHA` and `TTF_SetFontSize` point-vs-pixel semantics were not verified; the vendored source is not available here.
- Clay's measure-callback frequency and `Clay_ResetMeasureTextCache` behavior outside a frame are not documented in the vendored binding.
- SDL's `num_clusters` guarantee for all text engines is not documented in the vendored binding.
- No external consumers were searched beyond this repository; API retirement is a compatibility decision.
