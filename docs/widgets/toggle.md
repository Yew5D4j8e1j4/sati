# Toggle (Switch)

## 1. Overview & Sati API

Binary on/off switch control pairing a track + sliding thumb with a label row. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Toggle_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_checked:     Color,
	color_thumb:       Color,
	track_width:       f32,
	track_height:      f32,
	drag_to_toggle:    bool,
}

DEFAULT_TOGGLE :: Toggle_Config{
	alignment    = {y = .Center},
	child_gap    = 8,
	padding      = {top = 2, bottom = 2},
	track_width  = 32,
	track_height = 16,
	drag_to_toggle = true,
}

toggle :: proc(
	label: string,
	value: ^bool,
	config: Toggle_Config = DEFAULT_TOGGLE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` when `value^` flips.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Off
    Off --> On : "Click release / Space up / Enter down (changed=true)"
    On --> Off : "Click release / Space up / Enter down (changed=true)"
    state "Focus & Pointer Overlay" as State {
        Idle --> Hovered : "Pointer enters track OR label"
        Hovered --> Pressed : "Left press / Space down"
        Pressed --> Hovered : "Release inside -> flip value"
    }
```

*(Unlike checkboxes, switches are strictly binary — no indeterminate state.)*

## 3. Standard Expected Control Flow & Control Paths

### Pointer Paths
- Clicking anywhere on the switch row (track or label) and releasing inside toggles `value^` and gives non-visible focus (`keep_focus` configurable).
- A tap released off the control cancels. With `drag_to_toggle` enabled, a horizontal drag that starts on the track previews the thumb position; release commits at the midpoint or in the direction of a fast flick. Cancelling capture leaves the value unchanged.
- The grabbed thumb stretches horizontally and springs into place on release. Reduced motion disables the stretch and spring. Press-activated switches retain tap-only behavior.
- Hovering/pressing gives visual feedback on the track and/or thumb (e.g., brightens track or widens/stretches thumb slightly during press) and sets `.Pointer` cursor.

### Keyboard & Focus Paths (W3C ARIA APG Switch)
- Single Tab stop (`role="switch"`, checked state); skipped when `disabled`.
- **`Space`** (KeyUp) toggles state; W3C ARIA APG Switch also allows **`Enter`** (KeyDown).
- Focus outline renders around the track capsule.

### Layout, Visual & Motion Invariants
- Track is typically capsule/pill rounded (`corner_radius = corners(track_height / 2)`), with rounded thumb inset by padding (`2px`) sliding smoothly from left (`off`) to right (`on`).
- `thumb_size` must always fit inside `[track_width - 2*pad, track_height - 2*pad]` even for unusual caller dimensions.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/switch.rs`):
  - `Switch::new(checked)` with macOS capsule sizing presets (`Mini` 36×16 through `ExtraLarge` 80×36, standard 28×16, web 24×16) and capsule radii.
  - Knob smoothly translates with spring animation (`k.motion.control`) AND stretches horizontally inward toward center on hover (`+15%` knob height) and press (`+35%`), while whole row is clickable (`on_toggle`) and focus ring draws cleanly around the track (`focus_ring(2.0, 1.0, border_focus)`). Dimmed at `0.5` opacity when disabled.
- **egui**: No dedicated built-in `Switch`; idiomatic pattern uses `Sense::click()` + `ctx.animate_bool_responsive(id, *on)` interpolating a circle inside a `radius = rect.height() / 2` pill.

## 5. Special & Edge Cases

- **Unusual `track_width` / `track_height`**: If `track_width <= track_height`, thumb width/height must clamp to `min(track_w, track_h) - 2*pad` so the thumb never overflows outside the track box.
- **Animated thumb transition + rapid clicking**: Mid-flight re-target must reverse smoothly and schedule OnDemand frames until settled.
- **`value == nil`**: Renders off safely without crashing.
- **Disabled while focused/pressed**: Stops mutations and clears interaction state cleanly.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Full row (track + label) toggles on pointer release inside, `Space` KeyUp, and `Enter` KeyDown ([widgets.odin](../../src/widgets.odin)).
- Focus border applied around track box; safe `value == nil` and `!disabled` guards.

### Concrete Bugs & Gaps
1. **Bug — Thumb overflows track if `track_width < track_height`**: `thumb_size := max(track_h - 4, 4)` ignores `track_w` ([widgets.odin](../../src/widgets.odin)); narrow `track_width` causes thumb to protrude horizontally outside the bordered track.
2. **UX Divergence — Sharp square corners & instant snap (no pill radius or slide animation)**: Track and thumb omit `corner_radius`, and position flips immediately via `alignment.x` (`Start`/`End`) without using `animate_f32`.
3. **Unused `Control_Colors` overrides**: `color_hovered`, `color_pressed`, and `color_focused` are never applied to track or thumb fills.
5. **Shared engine gaps** (see [README](README.md#cross-cutting-interaction--overlay-engine-invariants)): disabled `.Not_Allowed` cursor dead code & click-through; stuck `held` border when dragging off; focus ring visible when OS window unfocused.
