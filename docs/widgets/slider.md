# Slider

## 1. Overview & Sati API

Horizontal continuous or stepped numeric range control with thumb grab, track click-jump, overshoot-safe drag capture, and keyboard stepping. Implemented in [widgets.odin](../../src/widgets.odin).
Set `config.orientation = .Vertical` for a vertical control; its minimum is at the bottom and maximum at the top. The default remains horizontal.

```odin
Slider_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_track:       Color,
	color_fill:        Color,
	color_thumb:       Color,
	orientation:       Slider_Orientation,
	track_height:      f32,
	thumb_width:       f32,
	precision_scrubbing: bool,
	haptic_steps:        bool,
}

Slider_Orientation :: enum u8 { Horizontal, Vertical }

DEFAULT_SLIDER :: Slider_Config{
	width        = {mode = .Grow},
	height       = {mode = .Fixed, value = 24},
	track_height = 6,
	thumb_width  = 12,
}

slider :: proc(
	value: ^f32,
	value_min: f32 = 0,
	value_max: f32 = 1,
	value_step: f32 = 0,
	config: Slider_Config = DEFAULT_SLIDER,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` whenever `value^` updates.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Hovered : "Pointer enters bounds (cursor Grab)"
    Hovered --> Idle : "Pointer leaves"
    Hovered --> Dragging : "Left press (anchor grab_offset, cursor Grabbing)"
    Dragging --> Dragging : "Pointer move (clamp travel, snap step)"
    Dragging --> Idle : "Release / Escape cancel / blur / disabled"
    Idle --> Focused : "Tab nav (visible ring)"
    Focused --> Focused : "Arrows / PageUp / PageDown / Home / End"
```

## 3. Standard Expected Control Flow & Control Paths

### Pointer Paths
- **Thumb hit**: Pressing inside the thumb rectangle stores `grab_offset = press_x - thumb_start` so the thumb does **not** jump on mouse down.
- **Vertical thumb hit**: Uses the Y-axis grab offset; minimum is at the bottom. Vertical `Up`/`Down` increase/decrease, while horizontal `Left`/`Right` increase/decrease. `Home`/`End` remain minimum/maximum.
- **Track hit (outside thumb)**: Immediately moves thumb center to click X, anchors drag from the thumb center (`pointer - new_thumb_start`), and continues tracking drag in the same gesture without requiring a second press.
- **Overshoot & re-entry**: In direct mode, dragging past `[track_start, track_start + travel_max]` clamps `value^` to `[min, max]` while keeping the original `grab_offset` fixed, so reversing while outside travel bounds does not move the thumb until the pointer crosses back past the boundary.
- **Precision scrubbing**: Set `precision_scrubbing = true` to reduce sensitivity as the pointer moves perpendicularly away from the slider. Returning toward the track restores sensitivity without jumping the value. This works on both orientations.
- **Step feedback**: Set `haptic_steps = true` to request a selection tick when a touch drag changes the value of a stepped slider. Unsupported platforms remain silent.
- **Single-frame fast swipe**: A `Pointer_Down + Pointer_Move + Pointer_Up` arriving in one input batch still applies the drag endpoint before releasing.
- **Step snapping**: When `value_step > 0`, snaps `value_min + round((raw - value_min) / value_step) * value_step`, clamped to `[value_min, value_max]`.

### Keyboard & Focus Paths (W3C ARIA APG Slider)
- Single Tab stop (`role="slider"`).
- `Right` / `Up`: `+step` (`value_range / 20` when continuous `value_step <= 0`).
- `Left` / `Down`: `-step`.
- `PageUp` / `PageDown`: larger step (typically `10 * step` or `10%` of range).
- `Home` / `End`: jump to `value_min` / `value_max`.
- Optional fine-tuning: `Shift+Drag` or `Shift+Arrow` reduces step sensitivity.

### Layout, Visual & Timing Invariants
- Active fill bar spans `[0, thumb_center]` over inactive track; thumb remains constrained inside `[0, travel_max]` even on narrow boxes (`width <= thumb_width`).
- Must guard non-finite inputs (`NaN`/`±Inf` in `value^`, `value_min`, `value_max`, `value_step`) so layout dimensions (`percent(...)` / `fixed(...)`) never receive `NaN`.

## 4. Reference Implementation Patterns

- **egui** (`egui/src/widgets/slider.rs`, `slider_core.rs`, `drag_value.rs`):
  - Supports `Horizontal`/`Vertical` orientation (vertical flips so top = max), logarithmic scaling, inverted `min > max`, equal `min == max` (centered at `0.5`), `SliderClamping::{Never, Edits, Always}`, `smart_aim::best_in_range_f64` for nice round drag values, and `DragValue` `Shift` (`0.1×` fine) companion. Locks directional focus (`set_focus_lock_filter`) while focused so arrow keys never jump focus off the slider.
- **rune** (`rune/src/runtime/input/focus.rs`):
  - Built-in slider keyboard handler routes RTL-aware `Left`/`Right`, `Down`/`Up` (`±1`), `PageDown`/`PageUp` (`±10`), and `Home`/`End` limits before group navigation.

## 5. Special & Edge Cases

- **`value^` is `NaN` or `±Inf`**: Must sanitize before computing `fraction` so `percent(fraction * ...)` never feeds `NaN` to layout.
- **`value_min == value_max` or inverted `value_min > value_max`**: Should clamp/render visibly disabled/centered or invert cleanly, not silently disappear.
- **`value_step <= 0` vs `+Inf` vs non-divisible step**: `value_max` must remain reachable at right end even when `(max - min)` is not an integer multiple of `step`.
- **Tiny box width (`bounds.width <= thumb_width`)**: `travel_max == 0` must guard division-by-zero cleanly.
- **Escape while dragging**: Optional revert to pre-drag value and release capture.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Anchored thumb grab (zero jump on thumb click), immediate track click-jump, overshoot-safe drag + re-entry invariance, single-frame swipe support, and `travel_max > 0` division guard ([widgets.odin](../../src/widgets.odin), verified in `slider_thumb_grab_track_jump_overshoot_step_and_keyboard`).
- Keyboard `Left`/`Down`, `Right`/`Up`, `Home`, and `End` consume keys even at bounds and step cleanly with `value_range / 20` continuous default.
- `.Grab` / `.Grabbing` cursors requested (falls back to `.Default` on SDL 3.4.20 Linux/Wayland).

### Concrete Bugs & Gaps
1. **Bug — Incomplete `NaN` / `±Inf` guards**: `!(value_max > value_min)` misses `value_min = -Inf, value_max = 100` (`value_range = +Inf`, producing `0 * Inf = NaN` in layout/math), does not sanitize `value^ = NaN`, and lets `value_step = +Inf` produce `math.round(0) * Inf = NaN` in `slider_snap`.
2. **Bug — Extreme left/right track-click deadzone**: Clicking track near left edge (`press_origin.x == bounds.x`) stores unconditional `grab_offset = thumb_width * 0.5` (`6px`), creating a `6px` deadzone before rightward dragging moves the thumb (contrast `scrollbar` using `origin - clamped_new_thumb_start`).
3. **Bug — `min >= max` silently renders nothing**: Returns `false` before `open_element`, vanishing without warning if caller passes equal or inverted bounds.
4. **Bug — Custom `border` suppresses focus ring**: `if response.focused && len(style.border) == 0` hides focus borders when caller provides `config.border`.
5. **Missing standard controls**:
   - No **`PageUp` / `PageDown`** coarse stepping (and `input.odin` `route_key_down` omits `.Page_Up`/`.Page_Down` from setting `focus.visible = true`).
   - No **`Shift` fine stepping** (`key_pressed` passes `modifiers = {}`), or **Escape drag-cancel**.
   - **Shared engine gaps**: disabled `.Not_Allowed` cursor dead code & click-through; focus ring visible when OS window unfocused.
