# Scrollbar

## 1. Overview & Sati API

Vertical or horizontal proportional thumb/track scrollbar controlling a scrollable element `target: ID` with 0-frame-lag drag sync. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Scrollbar_Axis :: enum u8 {
	Vertical,
	Horizontal,
}

Scrollbar_Config :: struct {
	using box:           Box_Config,
	color_track:         Color,
	color_thumb:         Color,
	color_thumb_hovered: Color,
	color_thumb_pressed: Color,
	thickness:           f32,
	thumb_min:           f32,
	auto_hide:           bool,
}

DEFAULT_SCROLLBAR :: Scrollbar_Config{
	thickness = 10,
	thumb_min = 24,
	auto_hide = true,
}

scrollbar :: proc(
	target: ID,
	axis: Scrollbar_Axis = .Vertical,
	config: Scrollbar_Config = DEFAULT_SCROLLBAR,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` when pointer input updates the target scroll offset.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Hovered : "Pointer enters bar/thumb"
    Hovered --> Idle : "Pointer leaves"
    Hovered --> DraggingThumb : "Thumb hit (anchor press - thumb_start) OR Track jump (anchor press - clamped_center)"
    DraggingThumb --> DraggingThumb : "Pointer moves along scroll axis (overshoot-safe clamp, off-axis tolerant)"
    DraggingThumb --> Idle : "Pointer release / window blur / target removed"
    Idle --> Hidden : "auto_hide && offset_max <= 0"
```

## 3. Standard Expected Control Flow & Control Paths

### Thumb Sizing & Sync Paths
- **Proportional thumb**: `ratio = clamp(viewport / content, 0, 1)`, `thumb_len = clamp(track_len * ratio, min(thumb_min, track_len), track_len)`, `travel_max = max(track_len - thumb_len, 0)`, `thumb_pos = (offset / offset_max) * travel_max`.
- **0-frame-lag sync**: When paired with `scroll_pane` or virtualized views, scrollbar drag must update `set_scroll_offset` **before** child rows compute visible range so content and thumb move in lockstep on the exact same frame (zero blank frames during fast drags).

### Thumb Hit vs Track Click Paths
- **Thumb hit**: Anchor `grab_offset = press_axis - thumb_start` — **zero jump** on pointer down.
- **Track hit outside thumb**:
  - *Jump-to-spot* (macOS pref / Alt+click / `egui` / Sati): compute `clamped_new_thumb_start = clamp(press - thumb_len/2, track_start, track_start + travel_max)` and set `grab_offset = press - clamped_new_thumb_start` so immediate dragging from any click point (including track ends) is overshoot-safe.
  - *Page-toward-click* (default Windows/macOS/rune-kit): step `±viewport` toward click on press, then repeat every ~60ms after ~300ms initial delay until thumb reaches pointer.
- **Overshoot & off-axis tolerance**: Keep `grab_offset` constant past ends; dragging perpendicularly off the bar stays attached cleanly.

### Visibility Modes
- *Gutter (solid)* shrinks adjacent viewport by `thickness`.
- *Overlay (floating)* renders on top of viewport without layout reflow, fading in on scroll/hover, widening subtly on hover, holding ~750–800ms, then fading out.

## 4. Reference Implementation Patterns

- **rune-kit** (`scroll_bar.rs`, `scroll_bar/press.rs`, `scroll_bar/visibility.rs`, `grip.rs`):
  - Separates `BarPress::{Thumb{grab}, Pages{toward}}` (`300ms` initial delay, `60ms` repeat) wrapped in lost-release-safe `Grip<T>`, full visibility state machine (`Uninit | NoOverflow | Always | Overlay {Hidden|Pulsing|Held}`), `0.5s` thumb glide when content resizes while visible (snapping immediately on manual drag/wheel), device-pixel snapping with `1px` minimum offset clue, and RTL axis mirroring.
- **egui** (`containers/scroll_area.rs`):
  - Floating vs solid gutter modes (`ScrollStyle::floating`), always hit-tests full `max_bar_rect` to prevent hover jitter during widening, distinguishes **thumb-rect hover** (`handle_rect.contains(p)`) vs empty-track hover, computes clamped track-click `grab_offset`, shifts bars inside parent `clip_rect`, and recomputes thumb rect in-frame after offset change.

## 5. Special & Edge Cases

- **`track_len <= thumb_min` (`travel_max == 0`) or `offset_max <= 0`**: Guard divide-by-zero cleanly; clamp `thumb_len <= track_len`; hide if `auto_hide` and cancel active drag cleanly if bar vanishes mid-drag.
- **Dynamic content height during active drag**: GPUI (`list.rs`) freezes scrollbar drag reference height during drag so offscreen measurements never shove the thumb away from the cursor.
- **Lost pointer release / window blur**: Clears capture immediately.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Exact proportional thumb with `min(thumb_min, track_len)` clamping, anchored thumb hit (no jump), clamped-center jump on track click (`scrollbar_anchored_drag_overshoot_reentry_and_zero_lag`), overshoot/re-entry invariance, off-axis drag tolerance, `Scrollbar_Sync_State` per-frame dedup guard, and `set_scroll_offset` updating both `completed` and `building` `child_offset` for 0-frame lag ([widgets.odin](../../src/widgets.odin), [prepaint.odin](../../src/prepaint.odin)).

### Concrete Bugs & Gaps
1. **UX Divergence — Whole-track hover instead of thumb-only hover**: Checks `response.hovered` on the entire track rather than hit-testing the thumb rect (`egui` / `rune-kit` highlight thumb only when pointer is over the thumb).
2. **Bug — Track geometry ignores 1px track border**: `scrollbar()` sets `border = 1px` on track box while computing `track_len` and laying out `[spacer, thumb]` directly inside without `1px` border inset/padding compensation.
3. **Missing standard features**:
   - No **track click-to-page / hold-to-repeat** paging mode (`Alt+click` or default paging).
   - No **overlay / floating** fade+widen visibility mode: `auto_hide` omits the bar outright on crossover, causing a 1-frame layout reflow when `offset_max` crosses `0`.
   - No device-pixel minimum offset clue, RTL mirroring, or accessibility role/step actions.
