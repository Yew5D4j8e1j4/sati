# Disclosure

## 1. Overview & Sati API

Expandable header trigger with directional chevron that toggles a caller-owned `expanded: ^bool` and returns `expanded^` so callers guard collapsible body declarations inside an `if disclosure(...) { ... }` block. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Disclosure_Config :: struct {
	using box: Box_Config,
	disabled:  bool,
}

DEFAULT_DISCLOSURE :: Disclosure_Config{
	box = {
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
		child_gap        = 6,
		padding          = {top = 4, bottom = 4, left = 4, right = 4},
	},
}

disclosure :: proc(
	label: string,
	expanded: ^bool,
	config: Disclosure_Config = DEFAULT_DISCLOSURE,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns current `expanded^` (not `changed`).

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Collapsed
    Collapsed --> Expanded : "Click release / Enter down / Space up (expanded^ = true)"
    Expanded --> Collapsed : "Click release / Enter down / Space up (expanded^ = false)"
    state "Header Interaction" as UI {
        Idle --> Hovered : "Pointer enters header row"
        Hovered --> Pressed : "Left press / Space down"
        Pressed --> Hovered : "Release inside -> flip"
    }
```

## 3. Standard Expected Control Flow & Control Paths

### Pointer Paths
- Full header row (chevron box + gap + label) is clickable; toggles on primary button release inside bounds (`Pointer` cursor on hover).
- Dragging off before release cancels toggle.

### Keyboard & Focus Paths (W3C ARIA APG Disclosure)
- Single Tab stop on the header button (`role="button"`, expanded boolean).
- **`Enter`** (KeyDown) and **`Space`** (KeyUp) toggle `expanded^`.
- Focus ring draws visibly around the header trigger on keyboard navigation.
- When collapsing hides a focused descendant inside the body, focus reconciles cleanly (clears or returns to trigger rather than lingering on an unmounted target).

### Layout, Visual & Motion Invariants
- Chevron points `.Right` when collapsed and rotates/switches `.Down` when expanded.
- Standard desktop kits optionally animate content clip height cleanly on expand/collapse.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/collapsible.rs`, `accordion.rs`):
  - 32pt full-width trigger row with `role("button").expanded(open).focusable(enabled).focus_ring(2.0, 0.0, border_focus)`. Body mounts inside `role("region")` only when `open`.
- **egui** (`egui/src/containers/collapsing_header.rs`):
  - Full header uses `Sense::click()` (`Role::DisclosureTriangle`), toggles on click/Space/Enter, and animates both triangle rotation and clipped body `open_height` via `ctx.animate_bool_responsive(id, open)`. `CollapsingState::show_header` also allows custom widgets inside headers with an arrow-only toggle button.

## 5. Special & Edge Cases

- **`expanded == nil`**: Safe no-op returning `false` without dereferencing nil.
- **Child focused inside expanded body on collapse**: Target unmounts on the next frame; focus must clear cleanly (or return to header) without dangling state.
- **Disabled while expanded**: Remains open read-only; pointer/keyboard cannot collapse it.
- **Multiple adjacent disclosures**: Distinct IDs prevent shared hover/focus collisions.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Full header row (`14×14` chevron + label) toggles on release inside, `Enter` KeyDown, and `Space` KeyUp; swaps `.Right`/`.Down` chevron; guards `expanded == nil` and `disabled` ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Returning `expanded^` lets callers wrap body elements cleanly; unmounted children cleanly drop focus via `input_targets_reconcile`.

### Concrete Bugs & Gaps
1. **Bug — ZERO keyboard focus visual**: `resp.focused` is completely ignored ([widgets_controls.odin](../../src/widgets_controls.odin)) — Tab navigation onto a `disclosure` gives zero visual indication of focus!
2. **No `Interaction_Config` / `Control_Colors` embedding**: Unlike `button`, `checkbox`, `toggle`, and `slider`, `Disclosure_Config` exposes only `disabled: bool` — callers cannot configure `color_hovered`, `color_pressed`, `color_focus_border`, `keep_focus`, or `activate_on`.
3. **No open/close animation or separate `changed` flag**: Collapses abruptly and returns `expanded^` only without signaling whether a toggle occurred on this frame.
4. **Shared engine gaps** (see [README](README.md#cross-cutting-interaction--overlay-engine-invariants)): disabled `.Not_Allowed` cursor dead code & click-through; stuck `held` background when dragging off bounds.
