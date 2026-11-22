# Input / UI / app lifecycle audit — commit `c7e7424`

Scope: input event capture and filtering, pointer/keyboard state, hit and focus state, pointer gestures, UI context and box/text helpers, widget interaction, the frame loop, and the public boundaries around those paths. Primary files are `sati/input.odin`, `sati/ui.odin`, `sati/widgets.odin`, `sati/app.odin`, and `src/main.odin`; boundaries were traced through `sati/layout.odin`, `sati/paint.odin`, `sati/renderer_frame.odin`, `sati/renderer_gpu.odin`, `clay/clay.odin`, and `sati/test.odin`.

Earlier audits already covered Clay layout translation and clip resolution, paint command building, GPU device/resource lifecycle, font shaping/measurement, glyph atlas behavior, and image loading/mips/samplers. Those are not repeated here. Findings are ranked by action, not equal weight: behavior fix, missing-read decision, pure deletion, or design change. The companion `audit/behavior/README.md` supersedes the earlier blanket "unconditional" label on the focus, wheel, and event-filtering items. No production code was changed by the audit.

## Baseline and inventories

- Clean baseline: a fresh `git archive c7e7424` extraction diffed clean against the audited baseline for all production files; `odin test sati` and `odin build src` passed.
- Disposable probes were run in a separate copy, never in the audited baseline. The `repeat` probe used two headless buttons and pushed a synthetic Tab key-down with `repeat = true`; focus still moved, confirming the flag is ignored.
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

### 1. Held Tab is captured as a repeat but routed as a fresh press

Every reference to `repeat`:

- `input.odin:34` — `Input_Event.repeat: bool` declaration.
- `input.odin:94` — assignment from `event.key.repeat`.
- No reads. `input_route` handles key events at `input.odin:144-150` and checks only `event.kind == .Key_Down` at `:146` and `event.scancode == .TAB` there; it never tests `event.repeat`.

The temporary two-button headless probe pushed `{kind = .Key_Down, scancode = .TAB, repeat = true}` and focus moved from `0` to `id("a").id` after `frame_begin`. The captured flag is the exact signal needed to suppress auto-repeat.

`focus_step` (`input.odin:267-284`) advances the focus label on every accepted Tab down. With OS key auto-repeat, holding Tab rapidly walks every focusable widget instead of stepping once; `Shift+Tab` reverse traversal (`input.odin:274-276`) has the same issue.

**Change:** add `&& !event.repeat` to the condition at `input.odin:146` before `focus_step(ui, event.modifiers)` at `:148`. Keep the field and the assignment.

**Tradeoff:** synthesized repeated Tab events would no longer walk multiple steps in one frame; no such caller exists in this tree. `sati/test.odin:35` synthesizes one non-repeat event.

**Verification:** rerun the two-button probe with `repeat = false` and `repeat = true`; the latter must leave `focus.id` unchanged. Check both Shift and non-Shift modifiers at `:274`, and confirm `TAB_SHORTCUT_MODIFIERS` filtering at `:206` is unaffected.

### 2. `frame_end` reports success when the render gate skips the frame

Evidence:

- `app.odin:439` wraps image sync, first-frame show, and `gpu_render` in `if gpu_prepare(&state.renderer)`; there is no `else`.
- `app.odin:462` returns `true` unconditionally afterward.
- `gpu_prepare` returns false when the device is nil, in the backoff window, or after a failed rebuild: `renderer_gpu.odin:252`, `:253`, `:255`.
- The headless path skips the whole block at `app.odin:418`.
- The caller treats false as fatal: `src/main.odin:29` breaks the loop on `!sati.frame_end()`.

During device loss or backoff the application receives `true` and keeps presenting a stale image with no signal that drawing was skipped. Layout/input still advance (`app.odin:412`, `:405`), so UI state and the screen can diverge.

**Change:** return an explicit render status from the skipped-render branch, or at minimum emit a one-time warning at the `app.odin:439` else path. Do not simply return `false`: `src/main.odin:29` would terminate on a transient GPU failure. Keep the existing distinction between layout failure (`app.odin:413-417`), paint failure (`:436-438`), and window-size failure (`:420-423`).

**Tradeoff:** an explicit status is a public API change. A warning-only change makes the skip observable but does not let callers react.

**Verification:** device-loss injection is needed. Force `gpu_prepare` to false with a temporary stub, assert the chosen status, then confirm `src/main.odin:19-32` still behaves as intended.

### 3. Frame delta is unclamped

Evidence:

- `app.odin:370-375` computes `delta_seconds` directly from `SDL.GetTicksNS()`.
- The only guards are first frame and non-monotonic time at `app.odin:372`, which yield `0`; there is no upper bound.
- The value feeds `CLAY.UpdateScrollContainers` at `app.odin:380`, is stored at `:388`, and is passed to `CLAY.EndLayout` at `:410`.

After a long stall such as a debugger pause, suspended window, or blocking image decode (`app.odin:440`; `images.odin:98-105`), one frame carries a multi-second delta into Clay's scroll interpolation and transitions.

**Change:** clamp the computed value at `app.odin:373`, for example `delta_seconds = min(raw, 0.1)`, before both consumers.

**Tradeoff:** animations and scroll settle more slowly after a real stall; a low cap changes fast-scroll feel. The cap should be configurable if exposed.

**Verification:** temporary probe that overrides the tick source with a 10 s gap; compare scroll-container state and emitted command geometry with and without the clamp. No such probe was run in this audit.

### 4. Public press tracking and its entire backing store are never called in-tree

Every reference to the press-only path:

- `pointer_pressed`: definition only at `input.odin:335`. Unlike the private helpers at `:351`, `:377`, `:399`, `:408`, `:421`, and `:434`, it has no `@(private)` attribute. `odin doc ./sati` lists it, but there are no callers in `sati/`, `src/`, or `clay/`.
- `interaction_pressed`: sole call `input.odin:336` inside `pointer_pressed`; definition `:409`; `press_counts` comparison `:414`.
- `Pointer_Gesture.pressed`: field `input.odin:313`; write `:372`; read `:413`.
- `Pointer_Gesture.press_counts`: field `input.odin:321`; write `:373`; read `:414`.
- `Pointer_Gesture.pressed_count`: reset `input.odin:137`; field `:315`; bound assert `:371`; index/write `:372-374`; loop bound `:412`.
- The forwarded `click_count` parameter is distinct from the live click path: press side `input.odin:335-336`, `:409-419`; click side `input.odin:37`, `:113`, `:319`, `:339`, `:366-373`, `:391`, `:422-432`.

`input_route_pointer_down` unconditionally builds this state on every left press at `input.odin:371-374`. The live widget path uses only `pointer_clicked`, `pointer_hovered`, and `pointer_held` at `widgets.odin:36,51,52`.

**Change:** delete `pointer_pressed`, `interaction_pressed`, the `pressed`, `press_counts`, and `pressed_count` fields, the reset at `input.odin:137`, and the writes/assert at `:371-374`. Keep the clicked path.

**Tradeoff:** breaks out-of-tree callers of `pointer_pressed`; no in-tree caller exists. If "pressed this frame" is a supported feature, keep the API and add a test that exercises `input.odin:409-419` instead.

**Verification:** build/test; press/release a button in a windowed frame and confirm hover/held/clicked styling at `widgets.odin:51-52` and the click return at `:36` are unchanged.

### 5. Wheel events duplicate accumulated wheel state and are ignored

Every reference to the event-side wheel payload:

- `Input_Event_Kind.Pointer_Wheel`: enum case `input.odin:15`.
- `Input_Event.wheel`: field `input.odin:28`.
- `feed_event` `MOUSE_WHEEL` case: delta computed `input.odin:118-119`, accumulated into `Pointer_State.wheel` at `:120`, and pushed as an event at `:121`.
- `input_route`: empty `.Pointer_Wheel` case at `input.odin:172-173`.
- `Pointer_State.wheel`: field `input.odin:306`; consumed by `CLAY.UpdateScrollContainers` at `app.odin:380`; cleared at `app.odin:381`.

No other code reads `Input_Event.wheel`. The useful value is the accumulated `Pointer_State.wheel`; the queued event only occupies one of 64 slots (`input.odin:8`, `:180-185`) and can trigger `input_overflow_warn` (`:189-199`) for wheel traffic that has no effect on routing. The behavior probe reproduced this: 64 wheel events filled the queue, a following left press was dropped, and the accumulated wheel still went from `[0, 64]` to `[0, 0]` through `app.odin:380-381` (`audit/behavior/probe-results.txt:8-12`).

**Missing-read check:** no read is missing in the current design. The real wheel value is already read from `Pointer_State.wheel`; the per-event payload has no public path because `Input` is private. If per-event wheel introspection becomes public API, keep the kind and add the reader instead of deleting it.

**Change:** delete the `Pointer_Wheel` enum case, the `Input_Event.wheel` field, the `input_push` call at `input.odin:121`, and the empty switch case at `:172-173`. Keep `input.odin:118-120` and `app.odin:380-381`.

**Tradeoff:** removes per-event wheel introspection; none exists because `Input` is private at `input.odin:44-49`.

**Verification:** build/test; drive more than 64 wheel events in one frame and confirm no spurious overflow warning while scroll offset from `app.odin:380` is identical.

### 6. Key-up is filtered; non-left pointer filtering is a separate decision

Evidence from the audited baseline:

- `Key_Up`: enum arm `input.odin:17`; selected by the ternary at `:90`; grouped with `Key_Down` in `input_route` at `:144`; the only body condition checks `event.kind == .Key_Down` at `:146`. No `Key_Up` read exists. `src/main.odin:22` checks the raw `SDL.Event`, which is a different struct and value.
- Non-left pointer events: `feed_event` pushes every `MOUSE_BUTTON_DOWN` and `MOUSE_BUTTON_UP` at `input.odin:101-114`; `input_route_pointer_down` returns immediately for non-left at `:353-355`; `input_route_pointer_up` does the same at `:379-381`. `Pointer_State.down` is gated on left at `:106-108`.
- `Input_Event.button` itself is live at `input.odin:36`, `:112`, `:353`, and `:379`; only its non-left values are inert.

These events consume queue capacity and can force `input_overflow_warn` (`input.odin:180-199`) without affecting UI state. The behavior probe confirmed a right-button press produces no gesture owner, no `pointer.down`, and no focus change (`audit/behavior/probe-results.txt:12`).

**Missing-read check:** key-release and right/middle-click handling are plausible missing features, not just dead stores. No public API or widget reads either event today. Each filter is therefore an explicit feature decision, not a pure delete.

**Decision applied for key-up:** Sati has no key-release consumer, while `src/main.odin:22` already handles raw Escape key-up before `feed_event`. `feed_event` now returns on `.KEY_UP`; the `Key_Up` enum arm is deleted and `input_route` handles only `.Key_Down`. The raw SDL event is unchanged.

**Tradeoff:** a future key-release feature must restore the capture path. No current widget or public API loses behavior.

**Verification:** the probe fed 64 key-ups and one left press. Before the change, `event_count = 64`, `Input_Overflow` was set, and the press was dropped. After the change, `event_count = 1`, no overflow warning, and the extended `sati/test.odin` test asserts both. Tab traversal and Escape handling still pass.

**Decision applied for non-left pointers:** no widget or public API reads right/middle clicks; `src/main.odin` only checks Escape. `feed_event` still records the pointer position from every button event, but now returns before queueing unless `event.button.button == SDL.BUTTON_LEFT`. The private `Input_Event.button` field and the two non-left guards in `input_route_pointer_down` / `input_route_pointer_up` are deleted.

**Tradeoff:** a future right/middle-click feature must restore capture and the event field. Left press, release, hover, and click behavior is unchanged.

**Verification:** the probe fed 64 right-button downs and one left press. Before: `event_count = 64`, `Input_Overflow` set, press dropped. After: `event_count = 1`, no warning; the extended `sati/test.odin` test asserts both.

### 7. `Input_Event.keycode` is written and never read

Every reference:

- `input.odin:31` — `keycode: SDL.Keycode` field.
- `input.odin:92` — assignment from `event.key.key`.
- No reads. `input_route` uses only scancode at `input.odin:146`; `src/main.odin:22` uses the raw `SDL.Event` field before feeding.

`Input_Event` is private at `input.odin:23-24`, so no external consumer can read the field either.

**Change:** delete `input.odin:31` and `:92`.

**Tradeoff:** reintroduce keycode only when adding character/keymap-dependent handling.

**Verification:** build/test; Tab traversal (`sati/test.odin:34-37`) and Escape handling (`src/main.odin:22`) are unaffected.

### 8. `Focus.visible` is an unanswered missing-read question

Every reference:

- `input.odin:212` — `Focus.visible: bool` declaration.
- `input.odin:283` — set `true` in `focus_step`.
- `input.odin:361` — set `false` in `input_route_pointer_down`.
- No reads. The `visible` locals at `renderer_frame.odin:127,151,154,158` are unrelated GPU-instance visibility flags.

The behavior scenario probe confirms the writes are meaningful: Tab sets `focus.id` and `visible = true` (`audit/behavior/probe-results.txt:5-7`); pointer-down sets the same `focus.id` and `visible = false` (`:22`). That is exactly "show a focus ring for keyboard focus, not pointer focus". `widgets.odin:51-52` currently styles only hover and held states, so keyboard focus has no visual affordance.

**Decision applied:** keep `Focus.visible` and add the public `keyboard_focused(id, ui)` query at `input.odin:342-345`. `button_with_content` now uses it at `widgets.odin:53` to paint `Button_Config.color_focused`; the default is amber. Pointer-down still clears `visible`, so the style is keyboard-only.

**Tradeoff:** this is feature work, not a pure delete. `Button_Config` gains a field, and keyboard focus now has a visible affordance where none existed.

**Verification:** the probe failed to compile against `HEAD` because `keyboard_focused` did not exist. After the change, the extended `nested_focus_clips_survive_until_next_frame` test passed: Tab made the query true and a left pointer-down made it false while leaving `focus.id` unchanged.

### 9. Tautological slop assertion

Every reference to `CLICK_SLOP_UNITS`:

- `input.odin:301` — `CLICK_SLOP_UNITS :: f32(6)`.
- `input.odin:401` — `assert(CLICK_SLOP_UNITS > 0)`.
- `input.odin:403` — real use in the squared-distance test.

The assertion compares a compile-time constant to zero and can never fail. The same pattern was already removed elsewhere (`renderer_frame.odin:136-138` in the paint audit).

**Change:** delete `input.odin:401`.

**Tradeoff:** none. Restore the assertion when slop becomes configurable, at the configuration boundary.

**Verification:** build; drag beyond 6 units and confirm `cancelled` still becomes true at `input.odin:404`.

### 10. `Box_Config.custom` is unusable and silently overwritten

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
- Focus registration and clip joining are already implemented: `widgets.odin:47` passes `state.layout.ui_clip_current_index` into `focus_register` (`input.odin:241-254`).
- Clip resolution is single-stage: `app.odin:412` resolves once via `layout.odin:126-139`; `app.odin:436` passes the slice to paint.
- The one-frame hit-scene latency is inherent to the layout order; `ui_hits_resolve` at `app.odin:412` feeds the next frame's pointer resolution.
- Deferred box/button scopes are correct: `@(deferred_out = box_close)` at `ui.odin:75` and `widgets.odin:39`; `widgets.odin:34-35` declares text before the close.
- `sdl_context_count`, `sdl_acquired`, and `deinit_platform` are coherent across failed and successful init: `app.odin:147-160`, `:185-200`, `:98-101`.
- Headless init skips SDL setup at `app.odin:136-138`, yet `app.odin:370` calls `SDL.GetTicksNS()`. The in-tree headless test initializes and runs two frames (`sati/test.odin:8,10,36`); there is no failure evidence.
- `show_on_first_frame` deliberately hides then shows the window: `app.odin:23`, `:168-171`, `:442-452`.
- `color_clicked` is absent from `Button_Config`; the layout audit's deletion is already applied (`widgets.odin:5-10`).
- `focus.hovered` one-frame staleness is consistent with target resolution at `input.odin:325-333`.
- Renderer, text, image, and paint internals are outside this pass and already covered by their own audits.
- `input.odin:218` and `:325` take private `^State` parameters, matching the pattern already reported in `audit/renderer/README.md`; not repeated.
- `FUTURE.txt` feature plans such as frame pacing, text input, screenshot regression, and stress demos are product work, not audit findings, and were deliberately not converted into findings.

## Fix / delete / decide list

Behavior fixes:

- Suppress repeated Tab traversal: `input.odin:146` (add `!event.repeat`; keep `input.odin:34,94`).
- Emit a one-time `Frame_Skipped` warning when the render gate skips: `app.odin:463-471`, `renderer_gpu.odin:44`, `src/main.odin:29` (warning applied; public status enum intentionally not added).
- Clamp frame delta: `app.odin:371-375`, before `app.odin:380,388,410`.

Pure deletions:

- Press-only API and store: `input.odin:335-336`, `:313`, `:315`, `:321`, `:137`, `:371-374`, `:409-419`.
- Wheel event path: `input.odin:15`, `:28`, `:121`, `:172-173`.
- `Input_Event.keycode`: `input.odin:31`, `:92`.
- Tautological slop assertion: `input.odin:401`.
- `Box_Config.custom`: `ui.odin:38`, `:67`.

Feature decisions, not pure deletions:

- `Focus.visible`: `input.odin:212`, `:283`, `:361` — add a keyboard-focus query, or explicitly choose invisible focus and delete.
- Key-up and non-left events: `input.odin:17`, `:88-95`, `:106-114`, `:144`, `:353-355`, `:379-381` — add readers or filter the events; do not delete only because they are unused.

## Ordered plan

1. Apply the Tab repeat fix. Build, test, and rerun the repeat probe.
2. Apply pure deletions in small batches, building and testing after each. Re-run the reference greps to confirm each deleted symbol is gone.
3. Decide the `Focus.visible` and event-filtering feature questions separately from pure deletions.
4. Delete `Box_Config.custom`. Build, test, and verify decorated boxes still paint.
5. Clamp frame delta. Build, test, and run the 10 s tick-gap probe.
6. Keep the one-time render-skip warning; add a public status enum only if a caller needs to react, and do not bundle it with cleanup.
7. Regenerate the inventories and `rg` evidence; confirm every deleted symbol is absent except historical mentions in audit files.

## Verification still needed before implementation

- External consumers of public `pointer_pressed` and `Box_Config.custom` were not searched beyond this repository.
- Real device-loss injection is still needed for the recovery path; the render-skip warning was probed with a stubbed nil-device `gpu_init`.
- The 10 s tick-gap probe for delta clamping was not run.
- No framebuffer or pixel-level comparison was run; verification so far is frame data, synthetic event probes, reference inventories, and build/test results.
