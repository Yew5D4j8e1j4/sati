# Radio Group

## 1. Overview & Sati API

Single-choice mutually exclusive radio option group with a circular indicator dot + label per item over `selected: ^int`. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Radio_Group_Config :: struct {
	using box: Box_Config,
	disabled:  bool,
}

DEFAULT_RADIO_GROUP :: Radio_Group_Config{
	box = {
		child_gap        = 6,
		layout_direction = .TopToBottom,
	},
}

radio_group :: proc(
	selected: ^int,
	labels: []string,
	config: Radio_Group_Config = DEFAULT_RADIO_GROUP,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` when `selected^` changes.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> UncheckedOrSelected
    UncheckedOrSelected --> Selected : "Click item / Down or Right or Up or Left (wrap) / Space when -1"
    state "Focus Model (W3C ARIA Radio Group)" as Focus {
        Blurred --> FocusedGroup : "Tab enters SINGLE stop (ring on checked/first radio)"
        FocusedGroup --> Blurred : "Tab leaves group / click outside"
    }
```

## 3. Standard Expected Control Flow & Control Paths

### Focus & Navigation Paths (W3C ARIA APG Radio Group)
- **Single Tab stop**: Entire group consumes one Tab stop (`pointer_only` children). `Tab` lands on the currently checked radio (or first enabled radio if `selected == -1`; `Shift+Tab` enters on last enabled if none checked). Next `Tab` exits the group.
- **Wrapping arrow navigation**:
  - `Down` / `Right` move selection to next enabled item (wrapping `last -> first`).
  - `Up` / `Left` move selection to previous enabled item (wrapping `first -> last`).
  - `Home` / `End` jump to first / last enabled item.
  - Disabled items are skipped seamlessly during arrow traversal.
- **`Space` on unselected (`selected == -1`)**: Checks focused radio (`0`); pressing `Space` on an already-checked radio never unchecks it.
- **Focus indicator**: Visible focus ring wraps the checked radio circle (or active radio row) when focused via keyboard.

### Pointer Paths
- Clicking either the circle or text label selects `idx` (`changed = true` only if `selected^ != idx`) and places non-visible group focus without flashing a keyboard ring.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/radio.rs`, `rune/src/runtime/input/focus.rs`):
  - `RadioGroup` uses `.role("radiogroup").focus_group()`; `RadioItem` uses `.role("radio").focusable(!disabled).focus_selected(checked)` with `.focus_ring(2.0, 1.0, c.border_focus)` around the radio circle. `Up`/`Down`/RTL-aware `Left`/`Right` **wrap**, skip disabled items, and automatically call `on_press` + `scroll_into_view`. Supports per-item `disabled`, `invalid`, and `description`.
- **egui** (`egui/src/widgets/radio_button.rs`):
  - Individual `RadioButton` stateless control (`Sense::click()`, `Role::RadioButton`) without built-in roving group management; each radio is a separate Tab stop unless caller wires arrow navigation.

## 5. Special & Edge Cases

- **Unchecked start (`selected^ == -1`)**: First arrow or `Space` must move cleanly to valid item `0` (or `len - 1` on `Up`/`Left`), and clamped indices `< -1` or `>= len(labels)` must never step to another invalid index (`5 -> 4`).
- **Clicking an already-checked option**: Keeps focus, does NOT emit `changed = true`, does NOT uncheck.
- **Horizontal layout (`config.layout_direction = .LeftToRight`)**: All 4 arrows still function consistently.
- **Empty `labels` or `selected == nil`**: Safe no-op returning `false`.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Correct single-Tab-stop group wiring (`grp_id` interactive; item rows set `pointer_only = true, keep_focus = true`) ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Clicking circle or label selects `idx`, preserves `changed = false` on re-click, sets `visible = false` focus, and renders SDF ring + filled inner dot.
- Supports all 4 arrow directions (`Up`/`Down`/`Left`/`Right`) cleanly regardless of horizontal/vertical layout.

### Concrete Bugs & Gaps
1. **Bug — ZERO keyboard focus ring visual**: `_ = interact(grp_id, ...)` discards `Response`, so Tabbing into a `radio_group` draws no focus border anywhere on the group or active radio circle!
2. **Bug — Out-of-range arithmetic when `selected^` is OOB**: If `selected^ >= len(labels)`, `Up`/`Left` decrements `5 -> 4`; if `< -1`, `Down`/`Right` increments `-3 -> -2`.
3. **Bug — `Space` does not select when `selected^ == -1`**: Unchecked initial state stays `-1` when pressing `Space` (`grp_id`'s `activated` flag is ignored).
4. **UX Divergence — Clamps at ends instead of wrapping**: Standard WAI-ARIA Radio Group + `rune-kit` wrap from last to first and first to last on arrow navigation.
5. **Missing standard features**: No `Home`/`End`, no per-item `disabled` slice, and disabled `.Not_Allowed` cursor is dead code due to engine target skip.
