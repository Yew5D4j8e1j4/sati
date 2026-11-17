# Sati

The library lives in this package. `src/` is an importing example application.
This is the first extraction batch, **not the completed foundation repair**.

## Ownership and frame order

1. `sati.init({title = "My app", width = 900, height = 600})` starts SDL video,
   creates the window, and creates the layout arena, bounded scratch, and GPU
   resources.
2. `sati.load_font({path = "assets/NotoSans-Regular.ttf"})` registers a face; the
   first face loaded becomes the context default. Startup failure unwinds the
   resources already created.
3. Poll SDL events once and pass each event to `sati.feed_event(&event)`.
4. `sati.begin_frame(delta_seconds)` routes against the preceding layout. Stop the
   loop if it returns `false`; no frame was opened.
5. Declare boxes, text, and buttons.
6. `sati.end_frame()` completes layout and renders. Stop if it returns `false`;
   the failed frame has already been closed and reported.
7. `sati.deinit()` releases rendering resources, closes fonts, and destroys its
   window. Releasing the last window context also calls `SDL.Quit()`.

`sati.init()` uses a resizable, high-density 900×600 window titled "Sati".
Zero creation dimensions/title/flags select defaults; nonzero `window_flags`
replace the default flags. Negative creation dimensions are rejected.

Sati currently owns SDL and all windows. There is no existing-window integration
mode: do not initialize or shut down SDL independently while using Sati.
SDL starts with the first window context and quits after the last one is released.
Failed startup unwinds its resources without quitting another live context's SDL
session. The executable needs no SDL initialization or shutdown calls.
Lifecycle calls must run on the main thread. Headless contexts do not initialize
SDL video or create a window.

These calls use one library-owned default context. It is not initialized
automatically. To use another context, pass it as the optional final argument:

```odin
other: sati.Context
error := sati.init({title = "Other window"}, &other)
// After successful initialization:
// sati.load_font({path = "assets/NotoSans-Regular.ttf"}, &other)
// sati.begin_frame(delta_seconds, &other)
// sati.text("Hello", text_config, &other)
// sati.end_frame(&other)
// sati.deinit(&other)
```

The default never follows the last explicitly used context. Mixing calls is
explicit: omitting the argument always chooses the same default instance.
Passing `nil` also selects the default.

Sati reports failures at their source; applications do not need to print the
same error again. Initialization returns an `Error` and unwinds partially created
resources. Font operations retain their detailed error codes so the application
can decide whether to stop or use another font. The first loaded face is already
the default; calling `set_default_font` again is unnecessary.

`begin_frame` and `end_frame` return a continue/stop `bool`, not an `Error`.
A quit request makes `begin_frame` return `false` silently. Other begin failures
are logged before returning `false`; do not call `end_frame` in either case.
A failed layout is logged by Clay's error callback, and `end_frame` returns
`false` after closing it. Existing callers comparing frame results to `.None` or
`.Quit_Requested` must switch to boolean checks:

```odin
if !sati.begin_frame(delta_seconds) { break }
render_frame()
if !sati.end_frame() { break }
```

GPU rendering keeps its existing internal diagnostics and device-recovery policy;
the frame boolean does not report whether a frame reached the display.
The default allocator is captured at initialization; `Options.allocator` overrides
it. Frame decoration/image metadata uses a context-owned arena, 2 MiB by default;
`Options.scratch_bytes` overrides that budget. Exhausting it currently asserts.
Sati never resets the application's temporary allocator.

Keep a live context at its initialization address; copying or moving it asserts.
Calls are single-threaded and non-reentrant because Clay has a current-context API.
Entry points restore the previous Clay context. Per-context state is now separate,
but multi-window GPU execution has not been exercised.

## Scoped layout

```odin
{
    sati.box({
        layout = {sizing = {width = CLAY.SizingGrow(), height = CLAY.SizingGrow()}},
        backgroundColor = {24, 26, 32, 255},
        shadows = sati.shadows({color = {0, 0, 0, 100}, blur = 12}),
    }, CLAY.ID("card"))
    sati.text("Hello", {fontSize = 20, textColor = {255, 255, 255, 255}})
}
```

`box` uses Odin's `deferred_out` to close at the caller's block exit. End every
box scope before `end_frame`. For another context use `sati.box(config, &other)`
or `sati.box(config, CLAY.ID("card"), &other)`. Cleanup always uses the context
selected when the box was opened. Ordinary Clay sizing/configuration values remain
available through the existing `clay` package; application code must not call its
stateful layout functions directly. Use `sati.scroll_offset(id)` inside clip
configs, naming the same id as the clip box.

## Buttons

A button is a scoped box, not a label holder. The caller declares the children,
so a button may contain text, an icon, a row, or nothing at all:

```odin
{
    b := sati.button(CLAY.ID("save"), {
        layout = {sizing = {width = CLAY.SizingFit(), height = CLAY.SizingFixed(36)}},
        backgroundColor = {40, 42, 44, 255},
        hover_color = {54, 57, 60, 255},
        held_color = {30, 31, 32, 255},
        focus_color = {78, 130, 238, 255},
        activate_on = .Release,
    })
    sati.text("Save", text_config)
    if b.activated { save() }
}
```

`activate_on` chooses press or release semantics. A zero-alpha hover or held
colour leaves the box's own fill in place, and a zero-alpha focus colour keeps the
reserved focus border invisible. Like `box`, the button closes at the end of its
block, so declare its children and read its result inside that block.

## Images

Use `sati.img(path)` directly in layout. The selected context caches each exact
path, including failed loads, and `sati.deinit()` releases the textures:

```odin
sati.box({
    layout = {sizing = {width = CLAY.SizingFixed(120), height = CLAY.SizingFixed(160)}},
    image = {imageData = sati.img("assets/Graves.png")},
})
```

The first request synchronously reads and uploads the image. Call `img` before the
loop to preload if that stall is undesirable. Paths are relative to the working
directory, are copied into the context, and are not normalized. The fixed image
pool holds 128 entries; failed cached loads use an entry too. A failed request returns `nil` without retrying every frame. Device recovery
can retry remembered paths.

`img` is a direct alias for `load_image`: both names use the same cached
implementation, including during layout. `destroy_image` optionally releases an
image early, between frames; destroying a cached image
also removes its cache entry so the next `img` request loads it again. Pool slots
are not recycled, so repeated destroy/reload cycles still consume the pool budget.
Image loading is not available in headless contexts.

## Fonts

Fonts are registered faces, not an initialization option. The registry is
per-context and fixed at sixteen faces; ids are never reused, so a stale id
stops resolving instead of naming a different face.

```odin
body, error := sati.load_font({path = "assets/NotoSans-Regular.ttf"})
if error == .None {
    sati.set_default_font(body)
}
mono, _ := sati.load_font({data = #load("assets/mono.ttf")})
```

- `fontId = 0` means **the context default**, so changing the default with
  `set_default_font` changes every text config that left `fontId` at zero.
- Any registered handle selects its own face: `fontId = u16(mono)`. Measurement
  and rendering resolve through the same registry, so layout and glyphs cannot
  disagree.
- `load_font({data = ...})` embeds bytes; the slice must outlive `destroy_font`.
  `path` loads from a file. Exactly one source is required.
- `destroy_font` releases a face; text still naming it draws nothing. Destroying
  the default clears the default.
- Registration, destruction, and default changes reset Clay's measurement cache
  and must happen between frames.
- Rich text with several faces in one string is not supported yet; different
  text elements may use different faces now.

Exit transitions retaining frame scratch are not supported.

## Remaining repair batches

Multiple activations of the same button in one frame still coalesce into the
single `activated` flag. Ordered actions, shared behavior registration, safe queue
overflow, offscreen focus, floating clip identity, atlas exhaustion/bounds, image
generations/mips/budgets, and rendering failure/pacing policies still require the
planned repairs. Moving code has not fixed those defects.

`Options.headless = true` initializes real Clay/input state without a window,
font, or GPU, for logic-only consumers. An optional `layout_size` supplies its size.
All tests live in `sati/test.odin`, including the headless UI regression cases
and image cache tests. Run them with `odin test sati` from the workspace root.
