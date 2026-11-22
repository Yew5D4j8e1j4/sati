# Input / UI / app lifecycle audit — commit `c7e7424`

Scope: input event capture and filtering, pointer/keyboard state, hit and focus state, pointer gestures, UI context and box/text helpers, widget interaction, the frame loop, and the public boundaries around those paths. Primary files are `sati/input.odin`, `sati/ui.odin`, `sati/widgets.odin`, `sati/app.odin`, and `src/main.odin`; boundaries were traced through `sati/layout.odin`, `sati/paint.odin`, `sati/renderer_frame.odin`, `sati/renderer_gpu.odin`, `clay/clay.odin`, and `sati/test.odin`.

Earlier audits already covered Clay layout translation and clip resolution, paint command building, GPU device/resource lifecycle, font shaping/measurement, glyph atlas behavior, and image loading/mips/samplers. Those are not repeated here. In this audit every finding is classified unconditional; tradeoffs and verification steps are constraints, not optionality. No production code was changed.

## Baseline and inventories

- Clean baseline: `git archive c7e7424` passed `odin test sati` and `odin build src`.
- Inventories in this directory:
  - `file_sizes.txt` — exact line counts for every `.odin` file and shader at the pinned commit.
  - `procs_by_refs.txt`, `types_by_refs.txt`, `fields_by_refs.txt` — every textual whole-word occurrence in all `.odin` files, with every `file:line`. Counts include definitions, comments, strings, and homonyms; they are not semantic call counts.
  - `zero_or_one_refs.txt` — definitions with at most one textual reference.
  - `rg-evidence.txt` — grouped raw evidence for frame lifecycle, event queue, focus/hit/pointer, UI/context, widgets, warnings/config, and the frame-end boundary.
  - `probe.odin.txt` — disposable size probe run against a clean baseline copy; the probe source was added only to that copy.
- Measured sizes from the probe:
  - `Context` 8 B; `Options` 56 B; `State` 503,192 B.
  - `Interaction` 4,296 B; `Input` 2,584 B; `Input_Event` 40 B; `Focus` 1,040 B.
  - `Pointer_State` 20 B; `Pointer_Gesture` 668 B.
  - `Hit_Entry` 8 B; `Hit_Scene` 6,152 B; `UI_Clip` 36 B; `Clip_Geometry` 40 B.
  - `Box_Config` 616 B; `Text_Config` 40 B; `Button_Config` 664 B.
  - Capacities: 64 queued events, 128 focus/hit entries, 128 clips, 4 shadows, 4 borders.
- `odin doc ./sati` lists `init`, `deinit`, `feed_event`, `frame_begin`, `frame_end`, `pointer_pressed`, `pointer_clicked`, `pointer_held`, `pointer_hovered`, `scroll_offset`, and the `button` overload set.

## Core design

A context is a small public `Context` handle whose `internal` pointer owns a zero-initialized private `State` (`app.odin:10-32`, `:66-97`). `State` owns the SDL window, Clay context and arenas, fonts, layout/hit data, interaction state, renderer, and images. `get_state` validates the owner pointer on every public entry point (`app.odin:287-293`). `init_platform` increments a process-wide SDL context count and creates a hidden window that is shown on the first successful frame (`app.odin:133-181`, `:441-452`).

`feed_event` copies SDL events into a private 64-entry `Input_Event` queue (`input.odin:65-132`, `:179-186`). `frame_begin` resolves pointer targets from the last completed hit scene, routes queued events, advances scroll containers, computes hover, clears focus candidates and scratch, then begins Clay layout (`app.odin:337-398`). Widgets register focusable IDs and query pointer state (`widgets.odin:46-54`). `frame_end` ends layout, rebuilds the hit scene, and paints (`app.odin:401-462`; `layout.odin:126-139`).

Pointer hit testing deliberately uses the previous frame's geometry: `ui_hits_resolve` runs at `frame_end` (`app.odin:412`) and `ui_resolve_pointer_targets` reads that scene at the next `frame_begin` (`app.odin:364`). That one-frame latency is inherent to this immediate-mode layout order and is not treated as a finding.

## Unconditional findings

### 1. Press tracking is dead behind an uncalled public wrapper

Every reference to the press-tracking path:

- `pointer_pressed`: definition only at `input.odin:335`. `odin doc ./sati` lists it, but there are no callers in `sati/`, `src/`, or `clay/`.
- `interaction_pressed`: definition at `input.odin:409`; sole call at `input.odin:336` from `pointer_pressed`.
- `Pointer_Gesture.pressed`: field `input.odin:313`; write `:372`; read `:413`.
- `Pointer_Gesture.press_counts`: field `input.odin:321`; write `:373`; read `:414`.
- `Pointer_Gesture.pressed_count`: field `input.odin:315`; reset `:137`; bound assert `:371`; index/write `:372-374`; loop bound `:412`.

The live widget path uses `pointer_clicked`, `pointer_hovered`, and `pointer_held` at `widgets.odin:36,51,52`. Those map to `interaction_clicked` (`input.odin:422`), `focus.hovered.id` (`input.odin:348`), and `interaction_held` (`input.odin:435`). None reads the press arrays.

**Change:** delete `pointer_pressed`, `interaction_pressed`, the `pressed` and `press_counts` arrays, `pressed_count`, and every write/assert that maintains them. Keep click, hover, and held tracking unchanged.

**Tradeoff:** removes a public helper. No in-tree consumer exists; downstream source users would need to switch to `pointer_clicked` or `pointer_held`.

**Verification:** build/test after deletion; exercise `sati.button` with and without a label, including hover and held states, to confirm `widgets.odin:36,51,52` still drive colors and activation.

### 2. Wheel events duplicate accumulated wheel state and are ignored

Every reference to the event-side wheel payload:

- `Input_Event_Kind.Pointer_Wheel`: enum case `input.odin:15`.
- `Input_Event.wheel`: field `input.odin:28`.
- `feed_event` `MOUSE_WHEEL` case: delta computed `input.odin:118-119`, accumulated into `Pointer_State.wheel` `:120`, and pushed as an event `:121`.
- `input_route`: empty `.Pointer_Wheel` case at `input.odin:172-173`.
- `Pointer_State.wheel`: field `input.odin:306`; consumed by `CLAY.UpdateScrollContainers` at `app.odin:380`; cleared at `app.odin:381`.

No other code reads `Input_Event.wheel`. The useful value is the accumulated `Pointer_State.wheel`; the queued event only consumes one of 64 slots.

**Change:** delete the `Pointer_Wheel` enum case, the `Input_Event.wheel` field, the `input_push` call at `input.odin:121`, and the empty switch case at `:172-173`. Keep the accumulation at `:118-120`.

**Tradeoff:** removes per-event wheel deltas. There is no public event-queue accessor, so no current consumer can observe them.

**Verification:** feed a wheel event, run `frame_begin`, and confirm `scroll_offset` (`layout.odin:141-152`) still reflects the Clay scroll container update from `app.odin:380`.

### 3. Non-left button events are recorded but cannot produce interaction

Every reference to `Input_Event.button`:

- Field definition: `input.odin:36`.
- Assignment from SDL: `input.odin:113`.
- Read/guard in pointer down: `input.odin:353-355`.
- Read/guard in pointer up: `input.odin:379-381`.

`feed_event` pushes every `MOUSE_BUTTON_DOWN` and `MOUSE_BUTTON_UP` event at `input.odin:101-114`, but both routing functions immediately return unless `event.button == SDL.BUTTON_LEFT`. `Pointer_State.down` is also updated only for the left button at `input.odin:106-108`. Right and middle button events therefore occupy queue slots and can only be discarded by the guards.

**Change:** filter non-left button events in `feed_event` before `input_push`, then delete the `button` field and the two guards that exist only to reject those events.

**Tradeoff:** no current API consumes right or middle clicks; filtering makes that limitation explicit instead of silently dropping the events later. A future multi-button API needs a new event design.

**Verification:** synthesize left, right, and middle button events; confirm only left events set `pointer.down`, fill gesture owner state, and produce `pointer_clicked` results.

### 4. Keyboard payload fields `keycode` and `repeat` are write-only

Every reference to each field:

- `Input_Event.keycode`: field `input.odin:31`; assignment `input.odin:92`; no reads.
- `Input_Event.repeat`: field `input.odin:34`; assignment `input.odin:94`; no reads.

Key events are consumed only by `input_route` at `input.odin:144-150`. That branch reads `event.scancode` at `:146` and `event.modifiers` at `:147` to implement Tab focus traversal. It never reads `keycode` or `repeat`.

**Change:** delete both fields and their assignments in `feed_event`.

**Tradeoff:** future text input or auto-repeat policy will need an explicit event/payload design. The current queue exposes no keyboard event data publicly.

**Verification:** build/test; send Tab, Shift+Tab, Ctrl+Tab, plain key down, and repeated key down events; confirm focus traversal still depends only on scancode and modifiers.

### 5. `Focus.visible` is write-only

Every reference:

- Field definition: `input.odin:212`.
- Set to `true` by Tab focus: `input.odin:283`.
- Set to `false` by pointer press: `input.odin:361`.
- No reads anywhere. `pointer_hovered` reads `focus.hovered.id` at `input.odin:348`; Tab traversal reads and writes `focus.id` at `input.odin:277-282`.

No widget, paint path, or app path draws a focus ring from this flag.

**Change:** delete the field and both writes.

**Tradeoff:** if focus-ring rendering is added later, add explicit state at that time. Keeping a write-only flag does not preserve behavior.

**Verification:** build/test; confirm Tab still moves `focus.id` and pointer down still sets `focus.id` to the pressed candidate.

### 6. `Box_Config.custom` is unusable and silently overwritten

Every relevant reference:

- `Box_Config.custom`: field `ui.odin:38`.
- `clay_element` copies it into the Clay element at `ui.odin:67`.
- `box_open` unconditionally replaces `element.custom` with `{customData = Box_Style}` whenever a gradient, border list, or shadow list is present: condition `ui.odin:128`, assignment `:138-140`.
- Paint accepts only that `Box_Style` magic: `paint.odin:231-235`. Any other `customData` logs `"Paint: unknown custom style"` and is ignored.
- `custom` also appears in the Clay binding at `clay/clay.odin:128,298,320,441`, but no Sati caller outside `ui.odin:38,67,138` sets a user custom config.

A caller that sets `Box_Config.custom` gets either a warning and no rendering, or has it replaced by decoration data. It is not a usable public extension point.

**Change:** delete `Box_Config.custom` and the `custom = config.custom` assignment at `ui.odin:67`. Keep the `Box_Style` path. If custom render hooks are wanted later, carry a user payload inside `Box_Style` and dispatch it in paint.

**Tradeoff:** removes a public field that never worked. Source code that sets it must be updated.

**Verification:** build/test; compare boxes with gradients, borders, and shadows before and after; confirm no new `"Paint: unknown custom style"` warnings.

## Non-findings — keep as-is

- `Input_Event.target`, `position`, `focused`, `scancode`, `modifiers`, and `click_count` all have consumers: target reads at `input.odin:358,388`; position at `:159,364`; focused at `:162`; scancode/modifiers at `:146-147`; click_count at `:366-373`.
- `Focus.hovered` is written at `app.odin:382-384` and read by `pointer_hovered` at `input.odin:348`. `Focus.id` and `Focus.candidates` drive Tab traversal and hit-scene construction (`input.odin:277-282`, `:241-264`; `layout.odin:132-138`).
- `Pointer_State.wheel` is the actual scroll input and is consumed at `app.odin:380`.
- Repeated `CLAY.SetPointerState` calls are intentional ambient-state handling and are not flagged: `input.odin:221-222`, `:332`, `app.odin:376-379`.
- Repeated Clay current-context save/restore is intentional and is not flagged: `ui.odin:84-86`, `:157-159`, `:193-195`, `:144-146`; `app.odin:231-233`, `:340-342`, `:407-409`.
- The one-frame hit-scene latency is inherent to the layout order; `ui_hits_resolve` at `app.odin:412` feeds the next frame's pointer resolution.
- `sdl_context_count`, `sdl_acquired`, and `deinit_platform` are coherent across failed and successful init: `app.odin:147-160`, `:185-200`, `:98-101`.
- `button_with_label` deferred close semantics are intentional composition, not a leak of scope: `widgets.odin:39-54`; `ui.odin:75-81`.
- `measure_text` double shaping and `measure_cache_dirty` are text-phase findings and are not repeated.
- Clip construction, `clip_contains_point`, and `Hit_Scene.clips` are layout/paint-phase findings and are not repeated.
- `FUTURE.txt` feature plans such as frame pacing, text input, screenshot regression, and stress demos are product work, not audit findings, and were deliberately not converted into findings.

## Delete list

- `pointer_pressed`: `input.odin:335`.
- `interaction_pressed`: `input.odin:409`.
- Press gesture state: `input.odin:137`, `:313`, `:315`, `:321`, `:371-374`, `:412-414`.
- Wheel event path: `input.odin:15`, `:28`, `:118-121`, `:172-173`.
- Non-left button event path and field: `input.odin:36`, `:101-114`, `:353-355`, `:379-381`.
- Keyboard payload fields: `input.odin:31`, `:34`, `:92`, `:94`.
- `Focus.visible`: `input.odin:212`, `:283`, `:361`.
- `Box_Config.custom`: `ui.odin:38`, `:67`.

## Ordered plan

1. Delete the dead press-tracking path. Build, test, and confirm the reference lists for `pointer_pressed`, `interaction_pressed`, and `press_counts` disappear.
2. Delete the wheel event path while keeping `Pointer_State.wheel`. Build, test, and verify scroll offsets still update.
3. Filter non-left button events in `feed_event` and remove the button field/guards. Build, test, and verify left-click activation.
4. Delete `keycode` and `repeat`. Build, test, and verify Tab focus traversal.
5. Delete `Focus.visible`. Build, test, and verify Tab/pointer focus IDs still change.
6. Delete `Box_Config.custom` and its assignment. Build, test, and verify decorated boxes still paint.
7. Regenerate the inventories and `rg` evidence; confirm every deleted symbol is absent except historical mentions in audit files.

## Verification still needed before implementation

- External consumers of the public `pointer_pressed` and `Box_Config.custom` symbols were not searched beyond this repository.
- No synthetic SDL event probe was run for right/middle buttons, wheel scrolling, or key repeat; the proposed probes are listed with each finding.
- No framebuffer or pixel-level comparison was run; verification so far is frame data, reference inventories, and build/test results.
