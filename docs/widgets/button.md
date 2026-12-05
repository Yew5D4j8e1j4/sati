# Button

## 1. Overview & Sati API

Trigger widget emitting one-shot activation on click release, `Enter` press, or `Space` release. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Button_Config :: struct {
	using box:         Box_Config,
	using interaction: Interaction_Config,
	using colors:      Control_Colors,
}

DEFAULT_BUTTON :: Button_Config{
	height    = {mode = .Fixed, value = 32},
	padding   = {left = 13, right = 13, top = 1, bottom = 1},
	alignment = {x = .Center, y = .Center},
}

button :: proc(label: string, config: Button_Config = DEFAULT_BUTTON, id: ID = {}, ctx: ^Context = nil) -> bool
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Hovered : "Pointer enters (enabled)"
    Hovered --> Idle : "Pointer leaves"
    Hovered --> Pressed : "Left press / Space down"
    Pressed --> CapturedOutside : "Pointer drags out (still down)"
    CapturedOutside --> Pressed : "Pointer re-enters"
    CapturedOutside --> Idle : "Release outside / blur / cancel (no fire)"
    Pressed --> Hovered : "Release inside / Space up -> ACTIVATE"
    Idle --> Focused : "Tab / arrow nav (visible ring)"
    Focused --> Pressed : "Enter down -> ACTIVATE immediately / Space down"
    Focused --> Idle : "Tab away / click elsewhere / window blur"
    Idle --> Disabled : "disabled = true"
```

## 3. Standard Expected Control Flow & Control Paths

### Pointer Paths
- **Hover**: Moving over an enabled button highlights background/border and sets `.Pointer` cursor (`Cursor_Kind.Pointer`).
- **Press & Capture (`Release` default)**: Primary button press captures the button target and enters `Pressed`. Moving outside bounds while held reverts pressed styling (`CapturedOutside`) while preserving capture so accidental clicks can be cancelled by releasing outside; re-entering before release re-arms pressed styling. Releasing inside bounds activates (`true` once) and gives non-visible focus (unless `keep_focus = true`, e.g., toolbar actions or scrollbars).
- **Press-trigger mode**: Controls configured with `activate_on = .Press` fire immediately on press and skip release activation.
- **Secondary / middle click**: Exposed separately (`Response.secondary_pressed`/`secondary_clicked`, `middle_pressed`/`middle_clicked`) without triggering primary button activation.
- **Double/multi-click**: Each completed click activates normally; `click_count` increments only for rapid consecutive clicks targeting the *same* element.

### Keyboard & Focus Paths (W3C ARIA APG Button)
- **Focus order**: Enters Tab/Shift+Tab traversal in declaration order; skips when `disabled` or `pointer_only` or zero-size; shows focus ring only when window is focused and focus entered via keyboard.
- **`Enter` (`Keypad_Enter`)**: Fires activation on unmodified **KeyDown** (non-repeat) so held `Enter` does not machine-gun actions.
- **`Space`**: Shows `Held` visual on **KeyDown**, waits for **KeyUp** while still focused (and without Tab/window-blur/cancel intervening) to fire activation.

### Layout, Visual & Timing Invariants
- Label centered horizontally and vertically by default (`DEFAULT_BUTTON`).
- Borders/focus ring must remain visible even when background fill is overridden for selected/active variants.
- Disabled buttons appear muted, do not focus or activate, block pointer click-through to underlying siblings, and show `.Not_Allowed` (or default) cursor on hover.

## 4. Reference Implementation Patterns

- **rune-kit / rune** (`rune-kit/src/actions.rs`, `rune/src/runtime/input/{pointer.rs,capture.rs,focus.rs,focus_machine.rs}`):
  - `capture::Held` tracks `Hit::{Inside, Outside, Cancelled}` so `:active` visual immediately releases when dragging off target, and scrolling an enclosing scroll container flips held presses to `Hit::Cancelled`.
  - Focus modality (`FocusState::modality`) separates pointer-acquired focus from keyboard `:focus-visible`. `Acts::apply(..., enabled)` drops handlers when disabled.
- **egui** (`egui/src/widgets/button.rs`, `interaction.rs`, `context.rs`):
  - Uses `Sense::click()` (`Role::Button`); activates on release iff pointer travel `<= 6.0pt` and press duration `<= 0.8s` and not dragging. Focused widgets fire synthetic click on Space or Enter.
- **gpui** (`gpui/src/elements/div.rs`):
  - `MouseUp` checks `hitbox.is_hovered(window)` before firing `on_click`. Keyboard Space/Enter stores `window.focus_generation` on KeyDown and verifies generation invariance on KeyUp so focus shifts mid-hold cannot misfire.

## 5. Special & Edge Cases

- **Disabled mid-press or while focused**: Capture and `release_owners` must clear immediately; release must never activate.
- **Window focus lost while `Space` or pointer held**: Blur clears capture and pending release activation so refocusing never triggers a phantom click.
- **Cross-target rapid double-click**: Clicking Button A then immediately clicking Button B resets `click_count` to `1` on B.
- **Auto-repeat key hold**: Holding `Enter` or `Space` fires at most one activation.
- **Empty label**: `button("", ...)` still allocates a sized box and works as an icon/blank hit target.
- **`Shift+Space` / `Shift+Enter`**: Standard ARIA expects Shift+activation keys to NOT trigger button click unless explicitly bound.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Default `Activation_Trigger.Default` activates on pointer release inside bounds, `Enter`/`Keypad_Enter` KeyDown, and `Space` KeyUp (`input.odin`, verified in `button_press_leave_return_and_drag_off` and `tab_follows_declaration_order_and_activates_button`).
- Re-entering before release re-arms click; releasing outside cancels; cross-target clicks reset `click_count`.
- Key repeats are ignored (`if event.repeat {return}`); Tab focus change and OS window blur clear `release_owners` and capture.
- Click sets focus with `visible = false`; Tab sets `visible = true`.

### Concrete Bugs & Gaps
1. **Bug — Pressed visual stays stuck when pointer drags off bounds**: `get_resolved_response` sets `held = captured && !cancelled || keyboard_activation_held(...)` without checking `response.hovered`, so `resolve_button_style` keeps rendering `color_pressed` outside the button until release.
2. **Bug — Custom `border` suppresses focus ring**: `button()` only attaches the computed `border_color` (which includes `color_focus_border`) when `len(style.border) == 0` ([widgets.odin](../../src/widgets.odin)); passing any custom border (like active tabs in `widgets_controls.odin`) hides keyboard focus borders.
3. **Bug — Disabled `.Not_Allowed` cursor is dead code & click passes through**: Disabled targets are skipped during pointer hit-testing and `interact` returns `{}`, so `apply_control_cursor` never sets `.Not_Allowed` and clicks pass through disabled buttons to targets underneath.
4. **Bug — Focus ring persists on unfocused window**: `response.focused` ignores `window_focused`.
5. **UX Divergence — `Shift+Space` / `Shift+Enter` activate**: `KEY_SHORTCUT_MODIFIERS` omits `.Shift`.
6. **Missing feature — Ancestor scroll does not cancel held pointer press**: Scrolling an ancestor container while holding a button leaves capture armed if the pointer lands over the scrolled area.
