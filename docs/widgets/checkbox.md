# Checkbox

## 1. Overview & Sati API

Binary (or tri-state in extended kits) boolean toggle control pairing an indicator box + SDF checkmark with an interactive label row. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Checkbox_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
	color_checked:     Color,
	box_size:          f32,
}

DEFAULT_CHECKBOX :: Checkbox_Config{
	alignment = {y = .Center},
	child_gap = 8,
	padding   = {top = 2, bottom = 2},
	box_size  = 16,
}

checkbox :: proc(
	label: string,
	value: ^bool,
	config: Checkbox_Config = DEFAULT_CHECKBOX,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` (true on the frame `value^` flipped).

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Unchecked
    Unchecked --> Checked : "Click release / Space up (returns changed=true)"
    Checked --> Unchecked : "Click release / Space up (returns changed=true)"
    state "Focus & Pointer Overlay" as State {
        Idle --> Hovered : "Pointer enters indicator box OR label"
        Hovered --> Pressed : "Left press / Space down"
        Pressed --> Hovered : "Release inside -> toggle"
    }
```

*(Note: Indeterminate/mixed state is a standard third value in tri-state checkboxes, typically transitioning `Mixed -> Checked` on user activation.)*

## 3. Standard Expected Control Flow & Control Paths

### Pointer Paths
- **Unified hit target**: Both the square check indicator AND the text label belong to one interactive target; clicking anywhere along the row toggles `value^` on release inside bounds.
- **Hover & press feedback**: Hovering either the indicator box or label highlights the indicator box border/fill and brightens the label (`Pointer` cursor). Dragging off before release cancels toggle.

### Keyboard & Focus Paths (W3C ARIA APG Checkbox)
- **Single Tab stop**: Participates in Tab traversal unless `disabled` or `pointer_only`.
- **Focus indicator**: Focus ring is typically drawn tightly around the 16×16 indicator box (or the whole row) so adjacent form rows align cleanly.
- **`Space` vs `Enter`**:
  - W3C ARIA APG reserves **`Space`** (KeyUp) for toggling checkboxes; **`Enter`** is typically left to submit an enclosing form (though some immediate-mode toolkits like `egui` accept both).

### Layout & Visual Invariants
- Indicator size defaults to `box_size` (`16×16` logical units) aligned vertically centered with the label.
- When `label == ""`, renders only the indicator box with no trailing gap artifact.
- `value == nil` must degrade gracefully to rendering unchecked without dereferencing `nil`.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/checkbox.rs`):
  - Supports `checked: bool`, `indeterminate: bool` (`checked_mixed()` ARIA attribute), optional `label`, `hide_label`, `description`, and custom icon.
  - Entire `row().role("checkbox")` handles `on_toggle` (`Space` / click release) and Tab focus, while `.focus_ring(1.0, 0.0, c.border_active)` is attached specifically to the 16×16 `control` indicator box with spring transitions and hover fill (`surface_hover`). `Return` does not toggle unless `web_focus` mode is active.
- **egui** (`egui/src/widgets/checkbox.rs`):
  - `Checkbox::new(&mut bool, text)` plus `.indeterminate(bool)` (draws a horizontal dash bar instead of a checkmark). Allocates combined icon + label `WidgetAtom` with `Sense::click()` and calls `mark_changed()` on click/Space/Enter.

## 5. Special & Edge Cases

- **`value == nil`**: Must render safely without crashing and always return `false`.
- **Disabled while focused or held**: `value^` must never mutate; visual dims cleanly.
- **Indeterminate ("select all" parent)**: Mixed dash rendering; activation advances deterministically.
- **Empty label vs long label**: Clicking empty-label checkbox works; long labels still keep indicator box fixed `box_size`.
- **Rapid double-click**: Flips `false -> true -> false` across two clicks, reporting `changed = true` both times.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Entire row (`box_size` square + gap + label) is registered as one `.Control` hit target; clicking label or box toggles cleanly on release ([widgets.odin](../../src/widgets.odin)).
- Focus border renders around the 16×16 indicator box rather than an awkward wide row border.
- Safe `value == nil` and `!config.disabled` guards; draws SDF checkmark (`draw_checkmark`).

### Concrete Bugs & Gaps
1. **No indeterminate / tri-state support**: `checkbox` accepts `^bool` only with no `.Mixed` visual dash or `indeterminate` config flag.
2. **Unused `Control_Colors` overrides (`color_hovered`, `color_pressed`, `color_focused`)**: `Checkbox_Config` embeds `Control_Colors`, but `checkbox()` only passes it to `control_border_color` (`color_focus_border`) — indicator box fill never changes on hover or press and custom hover/press colors are ignored.
3. **UX Divergence — `Enter` toggles checkbox**: Default interaction enables both `Enter` and `Space` (verified in `test.odin`), diverging from W3C ARIA APG where `Enter` is reserved for form submission.
4. **Shared engine gaps** (see [README](README.md#cross-cutting-interaction--overlay-engine-invariants)): disabled `.Not_Allowed` cursor dead code & click-through; stuck `held` border when dragging off; focus ring visible when OS window unfocused; `Shift+Space` toggles.
