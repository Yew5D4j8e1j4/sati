# Splitter

## 1. Overview & Sati API

Draggable and keyboard-steppable pane divider adjusting a caller-owned `value: ^f32` within `[min_value, max_value]` along `.Horizontal` (vertical bar separating left/right panes) or `.Vertical` (horizontal bar separating top/bottom panes). Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Splitter_Axis :: enum u8 {
	Horizontal, // Vertical bar dividing left/right panes (.Resize_Horizontal cursor)
	Vertical,   // Horizontal bar dividing top/bottom panes (.Resize_Vertical cursor)
}

Splitter_Config :: struct {
	thickness:     f32,
	step:          f32,
	color:         Color,
	color_hovered: Color,
	color_pressed: Color,
	disabled:      bool,
}

DEFAULT_SPLITTER :: Splitter_Config{
	thickness = 6,
	step      = 16,
}

splitter :: proc(
	value: ^f32,
	axis: Splitter_Axis,
	min_value, max_value: f32,
	config: Splitter_Config = DEFAULT_SPLITTER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` when `value^` changes.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Hovered : "Pointer enters 6px divider (Resize_Horizontal / Resize_Vertical)"
    Hovered --> Idle : "Pointer leaves"
    Hovered --> Dragging : "Left press (anchor {start_val, press_origin})"
    Dragging --> Dragging : "Pointer move -> clamp(anchor.val + delta, min, max)"
    Dragging --> Idle : "Release / Window blur / (Escape revert in full spec)"
    Idle --> Focused : "Tab nav -> Left/Right or Up/Down arrows step"
```

## 3. Standard Expected Control Flow & Control Paths

### Pointer Drag Paths
- **Overshoot-safe anchored drag**: Capture `{start_val, press_origin}` on press; compute `clamp(start_val + sign * (pointer - press_origin), min, max)`. Dragging past `min`/`max` and reversing direction keeps the divider pinned until the pointer crosses back past the boundary.
- **Cancel on `Escape` / blur**: Pressing `Escape` while dragging cancels capture and restores `start_val`; window blur terminates drag cleanly without stranded capture.
- **Double-click reset**: Double-clicking the handle resets `value^` to `default_value` (when configured).
- **Wider hit strip over 1px visual divider**: `thickness` (6px) provides comfortable mouse targeting around a centered `1px` line.

### Keyboard Paths (W3C ARIA Window Splitter)
- Single Tab stop (`role="separator"`, value range metadata).
- Horizontal axis uses `Left`/`Right`; vertical axis uses `Up`/`Down` to adjust by `step` (optional `Shift` for coarse/fine step).
- `Home` / `End` jump to `min_value` / `max_value`; `Enter` optionally collapses/restores primary pane.

### Layout & Clamping Invariants
- Passive range clamp: If viewport/parent resize shrinks `max_value` below `value^` while idle, caller's pane size must stay clamped inside `[min_value, max_value]` (or preserve requested desired width separately like `rune-kit`).
- Non-finite `value^`, `min_value`, or `max_value` guarded safely.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/shell/split.rs`, `shell/pane.rs`):
  - `PaneState` maintains `asked: [current, default]` (unclamped requested size so narrowing then widening restores user size cleanly), `Grip<GripStart { width, open }>` drag state, leading (`+1`) / trailing (`-1`) direction sign, collapse threshold (`< min * 0.5`), `Escape` cancel restoring pre-drag `(width, open)`, double-click `reset_width()`, `GRIP_STEP = 8.0` stepping, and lost-release recovery hooks (`on_window_focus`, `on_pointer_move`).
- **egui** (`egui/src/containers/resize.rs`):
  - Clamps `desired_size` against `[min_size, max_size]` **every frame** (idle or dragging), and optionally runs a 1-frame sizing pass on drag start to enforce true minimum content size.

## 5. Special & Edge Cases

- **Parent resize makes `max_value < value^` while idle**: Clicking without dragging shouldn't wait until press to snap a previously overflowing pane!
- **`value^ == NaN`**: `clamp(NaN, min, max)` yields `NaN` in IEEE float and never equals itself (`next != value^` fires endlessly).
- **`min_value > max_value` or `min_value == max_value`**: Rejects inverted range cleanly; equal range (`min == max`) still renders visual divider without moving.
- **Trailing/right/bottom split pane**: Positive pointer movement shrinks a right-hand inspector unless direction sign is configurable.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Set `resize_target` to the ID of an earlier sibling pane to apply its new width or height in the same frame as the drag.
- Opt into `skip_drag_followup` if an inline sibling resize settles the drag's visuals in the current frame. Touch, rubber-band, mixed input batches, hover changes on other targets, and explicit frame requests still schedule follow-ups.
- Overshoot-safe anchored drag (`set_capture_anchor({current, origin}, element, ctx)`), `max_value >= min_value` and `value == nil` guards, 6px hit target + 1px centered line, `.Resize_Horizontal` / `.Resize_Vertical` cursors, and directional `Left`/`Right` or `Up`/`Down` stepping ([widgets.odin](../../src/widgets.odin), verified in `splitter_anchored_overshoot_safe_drag_and_keyboard`).

### Concrete Bugs & Gaps
1. **Bug — No passive clamping when `[min_value, max_value]` shrinks while idle**: If parent resizes so `max_value < value^`, `value^` remains out of range until user clicks or presses a key (and mere click without movement snaps `value^`).
2. **Bug — `NaN` in `value^` not guarded**: `clamp(NaN, min, max)` propagates `NaN`.
3. **Bug — Weak keyboard focus distinction**: `response.focused` shares `color_hovered` (`color_border_hovered`) on the 1px line — indistinguishable from hover with no distinct focus ring.
4. **Missing standard features**:
   - No **double-click reset** (`default_value`).
   - No **`Escape` drag-cancel** reverting to pre-drag width while captured.
   - No **`Home` / `End`**, **`Enter`** collapse toggle, or **`Shift`** fine/coarse modifier.
   - Positive-axis sign only (no trailing-pane `-1` polarity option).
   - Shared engine gap: disabled `.Not_Allowed` cursor is unreachable.
