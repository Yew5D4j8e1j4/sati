# Behavior audit — commit `c7e7424`

## Purpose and method

This audit supplements the reference-count audits by asking what they cannot ask: **what behavior is missing?** Counting existing reads finds dead state, but it cannot see a reader that should have been written.

- Baseline: clean `git archive c7e7424`; no production code was changed.
- Probe copy: `/tmp/opencode/sati-behavior-c7e7424`; the probe file was added only there.
- Command: `odin test sati -define:ODIN_TEST_THREADS=1` — 8 tests passed.
- Artifacts: `scenarios.odin.txt` (probe source) and `probe-results.txt` (full output).
- Events were synthetic `Input_Event` values, except where noted; no real SDL event pump, device-loss injection, or framebuffer comparison was used.

## Scenario results

| Scenario | Observed | Verdict |
|---|---|---|
| Held Tab (`repeat = true`) | `repeat=true` and `repeat=false` both move focus to `id("a")` (`probe-results.txt:5-7`) | **Bug**: repeat is ignored |
| Ignored event burst | 64 wheel events fill the queue, warn, and drop a following left press; accumulated wheel still goes `[0, 64]` → `[0, 0]` (`:8-12`) | Queue pressure is real |
| Non-left press | Right-button down gives no gesture owner, no `pointer.down`, no focus change (`:13`) | Missing feature or inert event |
| Press and release outside | `cancelled = true`, `clicked = false` (`:20-24`) | Correct |
| Release within slop, outside box | `cancelled = false`, `clicked = false` (`:25-27`) | Correct: slop cancels drag, not hit test |
| Overlapping buttons | Inner button wins hover and click; outer stays false (`:14-19`) | Correct |
| Resize into newly exposed area | Stale scene misses press; next frame hits and clicks (`:28-31`) | Known one-frame latency |

## Ranked findings

### 1. Held Tab walks focus on auto-repeat

`input.odin:88-95` captures `event.key.repeat`, but `input_route` at `input.odin:144-150` only checks `.Key_Down` and `.TAB`. `focus_step` at `input.odin:267-284` therefore advances on every repeated key-down. The probe sent one synthetic repeated Tab and focus moved from `0` to `3392050243`, exactly the same result as a single non-repeat Tab.

**Fix:** add `&& !event.repeat` to the condition at `input.odin:146`. Keep the field and assignment. This is a one-line behavior fix and should be first.

**Verify:** repeat probe must show `focus.id = 0` for `repeat=true` and `id("a")` for `repeat=false`; check Shift+Tab too.

### 2. Keyboard focus has no reader

Tab writes `focus.id` and `visible = true` (`input.odin:279-283`); pointer-down writes `focus.id` and `visible = false` (`input.odin:358-361`). The probe confirms both states (`:5-7`, `:22`). `widgets.odin:51-52` styles only hover and held, so keyboard focus is invisible.

This is a **missing read**, not dead state. The writes encode "show a focus ring for keyboard users only".

**Decision:** either add a public `keyboard_focused(id)` query and use it in widget styling, or explicitly choose invisible keyboard focus and delete `Focus.visible` with that decision recorded. Do not delete it as a pure cleanup.

**Verify:** with a query, Tab must produce the focus style and pointer-down must remove it.

### 3. Ignored events consume the queue

`Pointer_Wheel` has an empty route case (`input.odin:172-173`), yet `feed_event` pushes one per wheel event (`:116-121`). `Key_Up` is grouped with `Key_Down` at `:144` but the only body requires `.Key_Down` at `:146`. Non-left pointer events are pushed at `:101-114` and rejected at `:353-355` and `:379-381`.

The probe put 64 wheel events in the queue, then a left press. The warning fired, the press was dropped (`owner = 0`, `down = false`), while `Pointer_State.wheel` was consumed normally by `app.odin:380-381`.

**Missing-read check:**

- Wheel payload: the real value is already read from `Pointer_State.wheel`; the per-event payload has no public path. Deleting the payload is safe unless a public event API is planned.
- Key-up and right/middle button: plausible missing features, but no current reader or widget exists. Treat filtering as a feature decision, not a pure delete.

### 4. Resize hit testing is one frame behind

`frame_begin` resolves input against the scene built by the previous `frame_end` (`app.odin:364`, `:412`; `input.odin:224-236`). After changing Clay layout dimensions to 400×200, a press at `(350, 150)` had no owner; after one more frame the same press owned and clicked the background button.

This is the known immediate-mode ordering, not a new bug. Keep it unless the frame order itself is being redesigned; do not "fix" it by adding a second hit-scene resolution.

## Verified correct behavior

- **Outside release:** drag beyond 6 units sets `cancelled` and produces no click (`input.odin:384-405`).
- **Slop boundary:** release 5 units outside a 4×4 button does not cancel, but also does not click because the release target is empty. Slop is a drag threshold, not an enlarged hit box. This is consistent and should be documented, not changed without a UX decision.
- **Overlap:** `focus_candidate_under_pointer` walks Clay's pointer-over list from last to first (`input.odin:225-235`), so the inner button wins. Down, hover, up, and click all agree.

## What the reference audits missed

The input reference audit correctly found the `repeat` field but labelled it delete-only until the behavior probe and follow-up agent corrected it. The same class of mistake applies to `Focus.visible`, key-up, and non-left buttons: a missing reader can look exactly like dead state to a textual count. Future audits should ask, for every write-only field:

1. What state transition does this write encode?
2. Who would read it if the feature were complete?
3. Is the missing reader a bug, a planned feature, or truly unnecessary?

## Implementation order

1. **Pure deletes only.** Compile, test, and commit after each batch. From existing reports: paint #1, #2, #8; renderer #1–#4; text #1, #2; images dead `version`; layout #10–#12; input wheel payload, `keycode`, and slop assertion.
2. **Behavior fixes.** First the one-line Tab repeat guard. Then frame-delta clamping and the render-skip signal only with their probes.
3. **Missing-read decisions.** Done in three separate commits: keep `Focus.visible` with a public query and focus style; filter key-up; filter non-left pointer events. Feature choices were not hidden inside cleanup commits.
4. **Structural changes, one per session.** Layout #1 (second sizing language), layout #4 (parallel arrays), images #3 (handles), and GPU mipmaps.
5. **Skip optional/profile items** until a profile asks for them.
6. **Audit hygiene.** Once findings are implemented, keep the generator scripts and delete generated audit outputs, as requested.

## Stage 2 outcome

- Held Tab is fixed at `input.odin:140` with `!event.repeat`. The focused probe changed `tab_repeat_focus` from `id("a")` to `0` while a non-repeat Tab still passes the existing test.
- Frame delta is clamped at `app.odin:373` by `FRAME_DELTA_MAX_SECONDS = 0.1`. The 1 s tick-gap probe changed `delta_seconds` from `1.000025` to `0.1`.
- Skipped renders now emit a one-time `Frame_Skipped` warning from `app.odin:463-471` instead of being silent. The probe stubbed `gpu_init` so `gpu_prepare` returned false; `frame_end` still returned `true`, and the warning appeared once. Returning `false` was rejected because `src/main.odin:29` treats it as fatal.

## Stage 3 outcome — keyboard focus

- `Focus.visible` was kept. The public `keyboard_focused(id, ui)` query at `input.odin:342-345` reads it, and `widgets.odin:53` applies `Button_Config.color_focused` (default amber) to keyboard-focused buttons.
- The focus query probe failed to compile against `HEAD` with `Undeclared name: keyboard_focused`. After the change, the extended `nested_focus_clips_survive_until_next_frame` test passed: Tab set the query true; a left pointer-down set it false without changing `focus.id`.
- Key-up filtering was the next separate decision. Sati has no key-release reader and `src/main.odin:22` handles raw Escape before `feed_event`, so `.KEY_UP` now returns early and the private `Key_Up` event arm is gone.
- The key-up probe fed 64 key-ups plus one left press. Before: `event_count = 64`, `Input_Overflow` set, press dropped. After: `event_count = 1`, no warning; the extended `sati/test.odin` test asserts both.
- Non-left pointer filtering was the final separate decision. No widget or public API reads right/middle clicks, so `feed_event` now records pointer position but queues only left-button events. The private `Input_Event.button` field and both non-left routing guards were deleted.
- The non-left probe fed 64 right-button downs plus one left press. Before: `event_count = 64`, `Input_Overflow` set, press dropped. After: `event_count = 1`, no warning; the extended `sati/test.odin` test asserts both.

## Not verified here

- No real device-loss injection; the render-skip probe stubbed `gpu_init` with a nil device.
- No real SDL wheel/key-up event pump; wheel and button scenarios used synthetic `Input_Event` values.
- No framebuffer or pixel comparison.
