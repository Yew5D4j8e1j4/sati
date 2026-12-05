# Scroll Pane

## 1. Overview & Sati API

Scrollable clipped viewport wrapper optionally embedding vertical and horizontal [scrollbars](scrollbar.md), pre-syncing scrollbar drags in `open_scroll_pane` before child declarations for 0-frame lag. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Scroll_Pane_Config :: struct {
	using box:         Box_Config,
	scroll_bar:        bool,
	scroll_bar_config: Scrollbar_Config,
}

DEFAULT_SCROLL_PANE :: Scroll_Pane_Config{
	width             = {mode = .Grow},
	height            = {mode = .Grow},
	scroll            = {vertical = true},
	scroll_bar        = true,
	scroll_bar_config = DEFAULT_SCROLLBAR,
}

scroll_pane             :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, id: ID = {}, ctx: ^Context = nil) -> bool
open_scroll_pane        :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, id: ID = {}, ctx: ^Context = nil) -> bool
close_scroll_pane       :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, ctx: ^Context = nil)
scroll_pane_viewport_id :: proc(id: ID, ctx: ^Context = nil) -> Element_ID
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Stable
    Stable --> Clamping : "Content shrinks OR viewport grows -> clamp offset in prepaint & reposition"
    Stable --> WheelScrolling : "Pointer wheel over viewport (skip axis if limit<=0; handoff optional)"
    Stable --> DraggingBars : "vbar / hbar input pre-applied in open_scroll_pane (0-frame lag)"
```

## 3. Standard Expected Control Flow & Control Paths

### Layout & H+V Corner Intersection
- **Independent viewport identity**: Keeping a stable `"viewport"` element ID preserves scroll offsets when outer chrome or `scroll_bar` toggles dynamically.
- **Corner square (when BOTH H and V bars show)**: Vertical bar height must equal `viewport.height` (stopping above horizontal bar) AND horizontal bar width must equal `viewport.width` (stopping before vertical bar), leaving a `thickness × thickness` dead corner with zero overlap or track length distortion!

### Wheel Routing, Shift+Wheel & Chaining
- **Deepest scrollable target wins** respecting z-order and `pointer_blocker`.
- **`Shift+Wheel`**: Vertical scroll ticks remap to horizontal scroll delta when Shift is held (and optionally when a pane is horizontal-only).
- **Boundary handoff**: Unscrollable axes (`limit == 0`) pass events upward immediately; at scroll limits (`0` or `max`), `Scroll_Config.handoff` controls whether remaining delta bubbles to an ancestor scroll container (`true`) or stops (`false`).

### Clamping, Drag-Scroll & Focus Reveal
- **Same-frame shrink clamp**: Shrinking content below `scroll.offset` clamps in `prepaint` and re-runs `position_nodes` on the same frame so content never detaches upward leaving blank space.
- **Focus reveal**: Keyboard Tab / arrow focus change scrolls each clipped ancestor minimally (`focus_bounds_reveal`) to keep focused items visible.

## 4. Reference Implementation Patterns

- **egui** (`containers/scroll_area.rs`, `scroll_physics.rs`, `input_state/wheel_state.rs`):
  - Places horizontal bar across `inner_rect.x_range()` and vertical bar across `inner_rect.y_range()` so corners never overlap; maps Shift+wheel to horizontal (latching Shift across continuous gestures); supports `handoff` vs stop, exponential kinetic inertia + iOS rubber-band springs, stick-to-bottom (`stick_to_end`), touch/drag-to-scroll sensing background before child widgets, and `min_scrolled_size = 64` against nested collapse.
- **rune-kit** (`scroll_bar.rs`):
  - Overlay/gutter scroll bars tracking live viewport offset with `track_offset(top, end)` for sticky headers and `stick_bottom` tail-following without view rebuilds.

## 5. Special & Edge Cases

- **Both `scroll.horizontal` and `scroll.vertical` overflowing with visible scrollbars**: Horizontal track must stop short of vertical bar width!
- **Borderline content width causing `auto_hide` scrollbar oscillation**: Turning vertical bar on narrows viewport by `10px`, causing horizontal overflow / wrap height change, potentially oscillating if bars reserve layout space instead of overlaying cleanly.
- **Nested scroll panes**: Inner pane with no overflow on an axis passes wheel cleanly to outer pane (`nested_scroll_only_passes_remainder_when_enabled`).
- **`NaN` / `±Inf` passed to `set_scroll_offset`**: Ignored cleanly before clamping.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Stable `"viewport"` child ID preserves offset across `scroll_bar` toggles (`scroll_pane_toggles_scrollbar_and_scrolls_content`).
- `open_scroll_pane` pre-applies `scrollbar_apply_input` on `vbar` and `hbar` before building content (**0-frame lag**) ([widgets.odin](../../src/widgets.odin)).
- `prepaint` clamps overflowing offsets immediately when content shrinks and re-runs `position_nodes`; `set_scroll_offset` rejects `NaN`/`Inf` and mirrors `building` `child_offset`; `focus_bounds_reveal` scrolls ancestor panes on keyboard focus; `handoff` toggles parent wheel bubbling cleanly (`input.odin`, `prepaint.odin`).

### Concrete Bugs & Gaps
1. **Bug — H+V corner overlap (`widgets.odin`)**: `vbar` sits inside `row(LeftToRight)`, while `hbar` is a sibling of `row` directly inside `outer(TopToBottom)`. When both scrollbars appear, `hbar` spans `viewport.width + vbar.width` and runs straight **underneath `vbar`** at the bottom-right corner with no corner spacer!
2. **Missing — `Shift+Wheel` horizontal scroll**: `platform_sdl.odin` does not store modifier state on `.Wheel` events, and `wheel_route_scroll` never maps Shift+vertical ticks to horizontal scrolling (nor single-axis horizontal fallback).
3. **Other gaps**: No stick-to-bottom/tail mode (needed for logs/chat), no touch/drag-to-scroll or kinetic inertia/rubber-banding, no keyboard scrolling (`Up`/`Down`/`PgUp`/`PgDn`/`Home`/`End`) on a focused `scroll_pane` itself, no edge fade shadows, and toggling solid `auto_hide` bars shifts viewport width/height by `10px` 1 frame late.
