# Number Input

## 1. Overview & Sati API

Numeric editor separating caller-owned committed `value: ^f64` from editable text draft state (`^Number_Input_State`), with bounds clamping, integer/decimal formatting, optional chevron steppers, `Up`/`Down` stepping, and `Escape` revert. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Number_Input_State :: struct {
	draft:      [dynamic]u8,
	synced:     bool,
	last_value: f64,
}

Number_Input_Config :: struct {
	using box:     Box_Config,
	min_value:     Maybe(f64),
	max_value:     Maybe(f64),
	step:          f64,
	precision:     int,
	integer:       bool,
	show_steppers: bool,
	read_only:     bool,
	disabled:      bool,
	font:          Font,
	font_size:     u16,
}

DEFAULT_NUMBER_INPUT :: Number_Input_Config{
	box = {
		width   = {mode = .Fixed, value = 140},
		height  = {mode = .Fixed, value = 30},
		padding = {left = 8, right = 4, top = 5, bottom = 5},
	},
	step          = 1,
	precision     = 2,
	show_steppers = true,
	font_size     = 13,
}

Number_Input_Result :: struct {
	changed:       bool,
	draft_changed: bool,
	submitted:     bool,
	invalid:       bool,
	focused:       bool,
}

number_input :: proc(
	value: ^f64,
	edit_state: ^Number_Input_State,
	config: Number_Input_Config = DEFAULT_NUMBER_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Number_Input_Result
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Synced
    Synced --> EditingValid : "Type valid in-range draft (live-commits value^)"
    Synced --> EditingInvalid : "Type partial '-' / '1.' / out-of-range (red border, keeps value^)"
    EditingInvalid --> Synced : "Finish valid number / Enter clamp / Blur revert / Step / Escape"
    EditingValid --> Synced : "Enter / Blur reformat canonical / Step"
    Synced --> Synced : "External value^ changes -> reformat draft"
```

## 3. Standard Expected Control Flow & Control Paths

### Draft vs Committed Lifecycle
- **Partial & out-of-range editing**: While focused, drafts like `""`, `"-"`, `"."`, `"1."`, `"1e-"`, or `"1"` (on the way to `"15"` in `[10, 20]`) must stay intact and display `invalid` styling without corrupting committed `value^`.
- **`Enter` commit**: Parses draft -> if numeric and finite, clamps to `[min, max]` (rounding if `integer`), commits `value^`, **reformats draft canonically**, clears `invalid`, and emits `submitted`. If non-numeric (e.g., `"-"`, `""`), reverts draft to committed value (or reports invalid without false submit).
- **Blur (`lost_focus`)**: Clamps parseable out-of-range drafts (e.g. `"999"` -> `max_value`), reverts unparseable drafts (`"-"`, `"abc"`), and reformats valid non-canonical drafts (`" 0012.500 "` -> `"12.5"`).
- **`Escape`**: If IME preedit active, cancels composition ONLY; otherwise reverts draft to committed (or focus-entry) value and clears `invalid`.

### Stepping, Modifiers & External Sync Paths
- **`Up` / `Down` arrows & stepper buttons**: Increment/decrement by `step` (not stealing `Left`/`Right` caret motion), clamped to `[min, max]`, quantized cleanly to avoid binary float drift (`0.1 + 0.2 -> 0.30000000000000004`). Holding a stepper auto-repeats after ~400–500ms; steppers disable visually at bounds.
- **External mutation**: If caller modifies `value^` externally (`!= last_value`), draft immediately resyncs to clamped/formatted external value even if `invalid` was previously flagged (and guards `NaN`/`±Inf` safely).
- **`precision = 0` & `integer` parsing**: Float `precision = 0` formats whole numbers cleanly; integer spinboxes parse strict base-10 (`"12"`), rejecting `"0x10"` or `"1_000"`.

## 4. Reference Implementation Patterns

- **egui `DragValue`** (`widgets/drag_value.rs`, `value_format.rs`):
  - Single-ID transition between scrub-drag button (`Shift` = `0.1×` fine) and inline `TextEdit` (click or Tab enters edit + select-all). Separates `EditState { text, value }` so external `value` changes immediately discard stale text; supports `update_while_editing` (`true` live or `false` deferred until Enter/blur); always **clamps** parsed out-of-range text on commit; uses `f64::total_cmp` (`min > max` swap) and strips Unicode `'−'`/`whitespace`.
- **rune**: General `PressRepeat` timer machine cleanly implements held-button auto-repeat with attempt sequencing.

## 5. Special & Edge Cases

- **External `NaN` or `±Inf` in `value^`**: IEEE `NaN != NaN` triggers an infinite per-frame overwrite loop unless `!math.is_finite` is sanitized! `i64(math.round(Inf))` overflows in `integer` mode.
- **Negative zero `-0.0`**: Clamp/format cleanly to `"0"`.
- **Inverted bounds (`min_value > max_value`)**: Swap or handle safely rather than rejecting all input.
- **Clicking/hovering stepper inside 1px outer border**: Stepper boxes must stay strictly inset inside outer padding so hover/pressed fills don't bleed over outer border, and stepper hover shouldn't tint outer border.
- **Disabled / `read_only`**: Hide steppers, disable stepping and Escape revert, keep Copy working in `read_only`.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Separate `value: ^f64` and `edit_state.draft`, `Number_View_State.invalid`, `"-0"` -> `"0"` normalization, trailing-zero stripping, and `NaN`/`Inf` rejection in `number_parse_draft` ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Keyboard `Up`/`Down` stepping (leaving `Left`/`Right` to `text_input`) + SDF chevron steppers cleanly inset inside outer 1px border (stepper hover doesn't change outer border).
- Hides steppers and blocks edits/steps when `read_only` or `disabled`.

### Concrete Bugs & Gaps
1. **Bug — External `NaN` / `±Inf` causes infinite resync loop / integer UB**: Sync check `value^ != edit_state.last_value` and `number_clamp_bounds` never guard `math.is_nan` / `math.is_inf` (`NaN != NaN` resyncs every frame forever).
2. **Bug — External `value^` changes ignored while `is_invalid == true`**: `value^ != edit_state.last_value && !is_invalid` drops programmatic updates to `value^` whenever the user currently holds an invalid draft.
3. **Bug — Out-of-range drafts revert on blur instead of clamping; valid non-canonical drafts never reformat; invalid Enter returns `submitted = true`**:
   - Typing `"999"` in `[0, 100]` and blurring reverts to old value instead of clamping to `100`.
   - `" 0012.500 "` never reformats to `"12.5"` on `Enter` or blur.
   - Pressing `Enter` on `"abc"` returns `submitted = true` AND `invalid = true`.
4. **Critical IME Bug — `Escape` wipes composition**: `key_pressed(.Escape, input_id, ctx = ctx)` executes *before* `text_input` without checking active IME composition; also sets `draft_changed = true` unconditionally and cannot revert valid edits live-committed during the focus session.
5. **Bug — False `changed = true` when stepping at bound from invalid draft**: `if next != value^ || is_invalid` reports `changed = true` even when `next == value^` (only `draft_changed` occurred).
6. **Bug — Float precision drift & `precision = 0` / inverted bounds / hex parsing**:
   - Stepping `value^ + f64(dir) * step` accumulates binary FP noise (no decimal quantization).
   - `cfg.precision > 0 ? cfg.precision : 2` prevents explicit `precision = 0` on float fields.
   - `min_value > max_value` makes `number_clamp_bounds` return `< min_value` and reject all input.
   - `strconv.parse_i64` accepts `"0x10"` and `"1_000"` instead of strict base-10.
7. **Missing standard features**: No press-and-hold auto-repeat on steppers, no bound-disabled visual on steppers at min/max, no `Shift`/`PageUp`/`PageDown` multipliers or drag-to-scrub mode, no deferred commit (`update_while_editing = false`), and stepping resets inner `text_input` undo history.
