# Progress & Progress Circle

## 1. Overview & Sati API

Non-interactive determinate progress indicators: a horizontal linear bar (`progress`) and a 12-o'clock clockwise circular ring (`progress_circle`). Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Progress_Config :: struct {
	using box:  Box_Config,
	color_fill: Color,
}

DEFAULT_PROGRESS :: Progress_Config{
	box = {
		width  = {mode = .Fixed, value = 200},
		height = {mode = .Fixed, value = 8},
	},
}

Progress_Circle_Config :: struct {
	size:        f32,
	thickness:   f32,
	color_track: Color,
	color_fill:  Color,
}

DEFAULT_PROGRESS_CIRCLE :: Progress_Circle_Config{
	size      = 36,
	thickness = 3,
}

progress :: proc(fraction: f32, config: Progress_Config = DEFAULT_PROGRESS, id: ID = {}, ctx: ^Context = nil)
progress_circle :: proc(fraction: f32, config: Progress_Circle_Config = DEFAULT_PROGRESS_CIRCLE, id: ID = {}, ctx: ^Context = nil)
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Determinate
    Determinate : "fraction clamped 0..1 (track only at 0, full at 1)"
    Indeterminate : "Optional unknown-duration pulse / spinner (not yet in Sati)"
```

Both controls are read-only status displays: non-focusable (`Tab` skips) and non-capturing (never block clicks unless explicitly wrapped).

## 3. Standard Expected Control Flow & Control Paths

### Pointer & Keyboard Paths (W3C ARIA `progressbar`)
- Excluded from Tab focus order and keyboard input.
- Should never capture pointer presses or steal scroll/hover unless explicitly wrapped by an interactive parent (e.g., tooltip target).

### Layout, Visual & Timing Invariants
- **Linear (`progress`)**: Outer track (`0..1`) contains an inner fill rect scaled to `percent(f)` clamped cleanly in `[0, 1]`. Track clips rounded fill so small non-zero values with `corner_radius` do not distort past track ends.
- **Circular (`progress_circle`)**: Draws a full `2π` track ring first, then draws a clockwise fill arc starting at 12 o'clock (`-π/2`) sweeping `f * 2π`. Radius remains inside box `[size, size]` even when `thickness` is large relative to `size`.
- **Non-finite `fraction`**: `NaN` or `±Inf` must sanitize safely (`NaN -> 0`, `-Inf -> 0`, `+Inf -> 1`) so layout `percent(NaN)` never corrupts or rejects frames.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/feedback.rs`):
  - `Progress::new(Option<f32>)`: `Some(v)` clamps `[0, 1]`; `None` runs an indeterminate looping pill inside a clipped track (`LoopSpec::slide`), optional header label + percentage text, `role("progressbar")`.
  - `ProgressCircle::new(f32)`: quantized arc segments with `0` (track only) and full ring special cases; separate `Loader` / `Spinner` widgets for indeterminate waits.
- **egui** (`egui/src/widgets/progress_bar.rs`, `spinner.rs`):
  - `ProgressBar::new(f32)` clamps `[0, 1]` with `Role::ProgressIndicator`, sets `filled_width = (w * p).at_least(2 * corner_radius)` to avoid pinched corners, and optionally animates/repaints while `< 1.0`.

## 5. Special & Edge Cases

- **`fraction < 0` or `> 1`**: Must clamp cleanly (`percent(> 1)` rejects Sati frames!).
- **`fraction == NaN` or `±Inf`**: Must sanitize explicitly before emitting geometry or arc sweeps.
- **Tiny `size <= thickness + 2` in `progress_circle`**: Forcing `radius >= 1` can push outer arc stroke outside the declared `size × size` bounds.
- **Rounded linear bars at tiny `fraction > 0`**: Fill box with corners wider than fill width can clip awkwardly if track lacks clipping or minimum width handling.
- **Indeterminate / busy tasks**: Unknown completion fraction (`animate` / `spinner`) must request frames only while visible and stop cleanly when unmounted.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Both `progress` and `progress_circle` are non-interactive and excluded from Tab order ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Linear bar clamps `[0, 1]` and omits the inner fill child at `<= 0`.
- Circular ring draws full `2π` track + `-π/2` clockwise `f * 2π` fill (`test.odin`).

### Concrete Bugs & Gaps
1. **Bug — No explicit `NaN` check**: `clamp(fraction, 0, 1)` does not guard `math.is_nan(fraction)` explicitly before checking `f > 0` / drawing arcs.
2. **Bug — `progress` overwrites caller `padding`**: `style.padding = insets(1)` silently discards any user-supplied `config.padding`.
3. **Bug — Tiny `progress_circle` overflows its box**: `radius := max(size * 0.5 - thick * 0.5 - 1, 1)` forces `radius = 1` when `size <= thick + 2`, making `radius + thick/2 > size/2`.
4. **Missing standard features**:
   - No indeterminate / animated mode or standalone `spinner` widget.
   - `progress` has no `clip` on the track or optional text/percentage overlay; `Progress_Circle_Config` does not embed `Box_Config` and `draw_arc` lacks round-cap styling.
