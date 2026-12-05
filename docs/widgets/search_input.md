# Search Input

## 1. Overview & Sati API

Single-line search field composed on [text_input](text_input.md) with an optional trailing `×` clear button and `Escape`-to-clear shortcut. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Search_Input_Config :: struct {
	using input: Text_Input_Config,
	show_clear:  bool,
}

DEFAULT_SEARCH_INPUT :: Search_Input_Config{
	input = {
		box = {
			width   = {mode = .Fixed, value = 220},
			height  = {mode = .Fixed, value = 30},
			padding = {left = 8, right = 4, top = 5, bottom = 5},
		},
		font_size   = 13,
		placeholder = "Search...",
	},
	show_clear = true,
}

Search_Input_Result :: struct {
	using text: Text_Input_Result,
	cleared:    bool,
}

search_input :: proc(
	buffer: ^[dynamic]u8,
	config: Search_Input_Config = DEFAULT_SEARCH_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Search_Input_Result
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Empty
    Empty --> NonEmpty : "Type / paste (shows clear button when editable)"
    NonEmpty --> Composing : "IME preedit started"
    Composing --> NonEmpty : "Escape cancels preedit ONLY / Commit text"
    NonEmpty --> Empty : "Click clear button release / Escape when not composing (cleared=true, changed=true)"
    Empty --> Empty : "Escape NOT consumed (allows parent modal/bar to close)"
```

## 3. Standard Expected Control Flow & Control Paths

### Clear & Escape Precedence Paths
- **Clear button (`×`) visibility**: Rendered only when `show_clear && !disabled && !read_only && len(buffer^) > 0`. Must be `pointer_only` (not a Tab stop) and `keep_focus = true`, activating on **release inside** so dragging off cancels. Clearing while unfocused empties the buffer and focuses the input so the user can type immediately.
- **2-step IME-safe `Escape` cascade**:
  1. If IME composition (`composing`) is active -> **cancel composition ONLY**; consume Escape and preserve existing query text.
  2. Else if query is non-empty -> clear query (`cleared = true`, `changed = true`, consume Escape, keep focus).
  3. Else (already empty) -> leave Escape unconsumed so an enclosing search overlay, popover, or modal can dismiss.
- **Undo preservation**: Clearing via `×` or `Escape` should push an undo step so `Mod+Z` restores an accidentally cleared query.

### Enter, Shell Click & Display Paths
- **`Enter` (`Shift+Enter`)**: Submits / advances match (`submitted = true`) and keeps focus inside the search box unless composing (in which case Enter confirms IME preedit without submitting).
- **Shell padding & single-line guarantee**: Clicking leading/trailing shell padding or optional magnifying-glass icon forwards focus to the inner text field; `multiline` is forced `false`.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/text_input.rs`, `combobox.rs`, `search.rs`):
  - `TextInput::clear_button()` mounts a `28×28` trailing action inside the shell alongside a leading search glyph (`on_action` on click release, clicking shell routes to `"input"`). `Combobox` checks `if state.search.preedit().is_some() { return false; }` *before* handling Escape (`!tx.key_repeat()`) or Enter, keeping IME safe.
- **egui**: Built cleanly on `TextEdit::singleline` with `.hint_text(...)` and prefix/suffix icons inside a single-line non-wrapping container.

## 5. Special & Edge Cases

- **Escape pressed during IME preedit on non-empty query**: Must clear only the IME preedit, NOT wipe committed query characters before it.
- **`Escape` key held (`event.repeat == true`)**: Must not wipe query on repeat 1 and immediately close enclosing modal on repeat 2.
- **Toggling `show_clear = false`**: Should hide the `×` button while still allowing `Escape`-to-clear.
- **Pasting multiline text**: Strictly single-line — `\r` / `\n` flattened to spaces or stripped.
- **`read_only` / `disabled`**: `×` hidden and Escape clearing blocked; selection & Copy allowed in `read_only`.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Composes outer bordered shell + `"input"` (`text_input`) + conditional `20×20` `"clear"` cross (`pointer_only = true, keep_focus = true`, `.Pointer` cursor) ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Hides `"clear"` when `disabled`, `read_only`, `!show_clear`, or empty.
- Leaves `Escape` unconsumed when buffer is already empty (`search_and_number_inputs_clear_parse_step_and_revert`).
- Outer border highlights cleanly across both `"input"` and `"clear"` hover/held/focused states.

### Concrete Bugs & Gaps
1. **Critical IME Bug — `Escape` during active IME composition wipes the entire search query**: `key_pressed(.Escape, input_id, ctx = ctx)` executes at [widgets_controls.odin:71](../../src/widgets_controls.odin#L71) *before* `text_input(...)` at line 89 without checking `state.text_edit.composition.active`, destroying both composition and committed query text!
2. **Bug — Clear activates on mouse-down (`clear_resp.pressed`) instead of release (`activated`)**: Pressing `×` and dragging off cannot cancel.
3. **Bug — Clearing wipes undo history**: Direct `clear(buffer)` before `text_input` triggers external-mutation reset (`text_undo_reset`), preventing `Mod+Z` from restoring a cleared search.
4. **Bug — `Escape`-to-clear disabled when `show_clear = false`**: `can_clear` couples `Escape` clearing to the visual `show_clear` button.
5. **Bug — `multiline` is not forced `false`**: `inner_cfg := config.input` inherits caller `multiline = true` if passed.
6. **UX Divergence / Missing**: Clicking right shell padding blurs instead of focusing `"input"`; `Escape` lacks repeat suppression across step 1 -> step 2; no leading search icon or `Shift+Enter` previous-match indicator.
