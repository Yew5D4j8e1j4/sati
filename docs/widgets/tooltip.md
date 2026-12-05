# Tooltip

## 1. Overview & Sati API

Non-blocking hover-delayed floating explanation callout anchored to a target element. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Tooltip_Config :: struct {
	using box:        Box_Config,
	target_alignment: Alignment,
	self_alignment:   Alignment,
	offset:           [2]f32,
	z_index:          i16,
	delay_seconds:    f32,
	color_text:       Color,
}

DEFAULT_TOOLTIP :: Tooltip_Config{
	padding          = {6, 4, 6, 4},
	target_alignment = {x = .Center, y = .End},
	self_alignment   = {x = .Center, y = .Start},
	offset           = {0, 6},
	z_index          = 150,
	delay_seconds    = 0.4,
}

tooltip :: proc(
	target: ID,
	label: string,
	config: Tooltip_Config = DEFAULT_TOOLTIP,
	id: ID = {},
	ctx: ^Context = nil,
)
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Waiting : "Hover target (schedule wake after delay_seconds ~400ms)"
    Waiting --> Open : "Delay elapsed while pointer stays over target"
    Waiting --> Idle : "Pointer leaves / scroll / keydown"
    Open --> Warm : "Pointer leaves (skip delay for adjacent targets within ~300ms grace)"
    Warm --> Open : "Hover another tooltip target -> instant 0ms show"
    Warm --> Idle : "Grace window expires"
    Open --> Suppressed : "Pointer press on target -> stay hidden until pointer leaves"
    Suppressed --> Idle : "Pointer leaves target"
```

## 3. Standard Expected Control Flow & Control Paths

### Pointer, Focus & Timing Paths (W3C ARIA / WCAG 1.4.13)
- **Delay & Warm grace group**: First hovered target waits `~400ms` (using OnDemand timer scheduling without spinning frames). Once open, moving directly between adjacent targets (e.g., toolbar icons) within a `~300ms` grace period shows subsequent tooltips immediately without re-waiting.
- **Click-and-rest suppression**: Clicking a button suppresses its tooltip (`Suppressed`) until the pointer *leaves* that button — releasing the click with mouse stationary must NOT re-trigger the countdown!
- **Disabled controls & occlusion**: Hovering a **disabled** button should still show its explanatory tooltip (why it's disabled), whereas background controls covered by a popup/modal/menu must never show tooltips.
- **Keyboard focus & Escape**: Showing on keyboard `:focus-visible` (accessibility) and dismissing on `Escape` / scroll / drag.
- **Non-blocking & highest z-layer**: `pointer_blocker = false` (never steals clicks or hover), rendered in tooltip z-layer **above modals and menus**, with flip-on-overflow + viewport clamping + text wrapping `max_width`.

## 4. Reference Implementation Patterns

- **rune / rune-kit** (`rune-kit/src/overlay.rs`, `rune/src/runtime/input/help.rs`):
  - Explicit 5-state machine `Tip::{Idle, Warm{until}, Waiting{target,since}, Open{target,since}, Suppressed{target}}` (`delay = 0.4s`, `skip_delay = 0.3s`, `fade in 120ms / out 80ms`), exact `WakeAt(due)`, occlusion checks (`!self.popups.is_empty()`), and `Suppressed` state until pointer exits target.
- **egui** (`egui/src/containers/tooltip.rs`):
  - Global `when_was_a_tooltip_last_shown` grace window, explicit `Tooltip::for_disabled` (`rect_contains_pointer`), suppresses during clicks (`clicked_more_recently_than_moved`), scrolls, drags, or open popups, interactive tooltip ray-toward-rect keep-open, and `Order::Tooltip` above modals/menus.

## 5. Special & Edge Cases

- **Click button and rest cursor on it**: Tooltip must stay suppressed on release until pointer moves away and returns.
- **Disabled button explanation**: `"Save (no unsaved changes)"` must still trigger on hover.
- **Tooltip on control inside `modal` or `context_menu`**: Must paint *above* modal (`> 200`) and menu (`> 220`).
- **Very long tooltip label**: Must constrain max width and wrap instead of spanning full viewport width.
- **Target declared after `tooltip()` or removed mid-hover**: Should fail cleanly or skip instead of rejecting frame.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Non-blocking (`pointer_blocker = false`), `delay_seconds = 0.4` OnDemand wake timer via `request_frame_at`, `flip_on_overflow = true`, `clamp_to_viewport = true`, suppresses while `held` or `dragging`, and hides background tooltips under active `Focus_Scope` (`tooltip_waits_for_delay_and_flips_on_overflow`).

### Concrete Bugs & Gaps
1. **Bug — Click-and-rest immediately restarts tooltip**: Releasing a click sets `held = false` while `hovered` stays `true`, restarting the `400ms` timer and popping the tooltip right back over the just-clicked button!
2. **Bug — Completely broken on `disabled` targets**: `get_target_at_pointer` skips disabled targets and `get_response` returns `{}`, so tooltips **never appear** on disabled controls.
3. **Bug — Z-index inversion inside `modal` and `context_menu`**: `DEFAULT_TOOLTIP.z_index = 150` renders **underneath** `modal` (`200`) and `context_menu` (`220`).
4. **Bug — Missing `target` aborts the whole frame**: Calling `tooltip` before target declaration or when target unmounts triggers `layout_submit_failed`.
5. **Missing standard features**: No global warm-group skip-delay across adjacent targets, no keyboard-focus trigger, no `Escape` / scroll / pointer-stillness suppression, no default `max_width` + word wrapping, and no hoverable/custom-content tooltip scope.
