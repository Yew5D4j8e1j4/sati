# Text Input

## 1. Overview & Sati API

Full single-line and multiline UTF-8 editable field supporting selection granularity (char/word/line), preferred vertical column, undo/redo coalescing, system/headless clipboard, password masking, read-only/disabled states, and inline IME composition (`TEXT_EDITING`). Implemented in [text_edit.odin](../../src/text_edit.odin).

```odin
Text_Selection :: struct {
	anchor, cursor: int,
}

Text_Input_Config :: struct {
	using box:      Box_Config,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	text_alignment: Text_Alignment, // Single-line inputs only; defaults to Left.
	placeholder:    string,
	text_color:     Color,
	max_bytes:      int,
	multiline:      bool,
	wrap_words:     bool, // Opt-in word wrapping for multiline inputs.
	password:       bool,
	read_only:      bool,
	disabled:       bool,
	revision:       u64,
	colors:         Control_Colors,
}

DEFAULT_TEXT_INPUT :: Text_Input_Config{
	box = {
		width   = {mode = .Fixed, value = 220},
		height  = {mode = .Fixed, value = 30},
		padding = {left = 8, right = 8, top = 5, bottom = 5},
	},
	font_size = 13,
}

Text_Input_Result :: struct {
	changed:      bool,
	submitted:    bool,
	focused:      bool,
	gained_focus: bool,
	lost_focus:   bool,
	composing:    bool,
	selection:    Text_Selection,
	response:     Response,
}

text_input :: proc(
	buffer: ^[dynamic]u8,
	config: Text_Input_Config = DEFAULT_TEXT_INPUT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Text_Input_Result
```

For a rich multiline input, `rich_text_assign_blocks` accepts one
`Rich_Block` per newline-delimited paragraph. Headings, paragraphs and
bulleted items use the field's `rich_layout`. List markers are drawn in
the margin rather than stored in the buffer, so wrapped rows share the
same indent and plain-text copy excludes the marker glyph.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Unfocused
    Unfocused --> Focused : "Click (place caret) / Tab (select all if single-line)"
    Focused --> Selecting : "Drag (Char / Word / Line granularity)"
    Selecting --> Focused : "Pointer release"
    Focused --> Composing : "Non-empty Text_Edit (IME preedit overlay)"
    Composing --> Focused : "Text_Input commit (1 undo entry) / Escape cancel / blur"
    Focused --> Unfocused : "Tab away / click outside / disabled"
```

## 3. Standard Expected Control Flow & Control Paths

### Focus, Caret & Scroll Paths
- **Focus gain**: Single-line Tab focus selects `[0..len]` (unless clicked); pointer click focuses at hit byte offset. Window blur hides/pauses caret blink (`CARET_BLINK_PERIOD_NS = 530ms`) and dims selection. Blur commits or cleanly cancels IME and preserves undo history across brief blurs when desired.
- **Scroll-to-caret**: Editing, typing, navigation, and focus gain scroll minimally along X (single-line) and X/Y (multiline) to reveal caret without fighting manual mouse-wheel scrolling on idle frames.
- **`read_only` vs `disabled`**: `read_only` permits focus, caret/word selection, `Mod+C`, `.Text` cursor, hides blinking caret, suppresses OS IME, and ignores edits, `Mod+X` mutation, paste, and submission (`submitted`). `disabled` blocks all interaction and sets `.Not_Allowed` cursor.

### Pointer Selection Paths
- **1-click / drag**: Character/grapheme-cluster selection (`anchor` fixed, `cursor` tracks pointer).
- **2-click / drag**: Word selection + word-granular drag keeping initial word selected when dragging backwards or forwards (`Shift+Click` preserves/extends unit). `password = true` treats entire buffer as one unit (never exposing word breaks).
- **3-click / drag**: Line/paragraph selection + line-granular drag.

### Keyboard & Undo Paths
- **Unmodified `Left`/`Right`** with active selection: collapse to selection `min`/`max`. **Modified (`WORD_MODIFIER` / `PRIMARY_MODIFIER`)**: jump by word or line end even when selection is non-empty!
- **Vertical navigation (`Up`/`Down` in multiline)**: Capture visual `preferred_x` on first vertical move and keep across shorter/empty lines; reset on horizontal move, click, edit, or undo.
- **Undo/Redo**: Typing runs coalesce within time window (~800ms); Backspace/Delete runs should coalesce cleanly; **cursor moves, clicks, Tab/blur, paste, and IME commits break coalescing** (`last_edit_kind = .None`). Password fields disable undo, copy, cut, and OS IME hints.
- **IME Composition**: Preedit renders inline (`1px` preedit underline + `2px` active conversion clause underline) without mutating caller `buffer` prematurely; `Enter`, `Escape`, and navigation keys during active preedit belong to IME rather than submitting or mutating real text. `ClearComposition` triggers when switching focus between fields.

## 4. Reference Implementation Patterns

- **egui** (`text_edit/{builder.rs,state.rs}`, `text_cursor_state.rs`, `util/undoer.rs`):
  - Per-widget `TextEditState` preserves selection/undoer across blurs. `move_single_cursor` handles `Mod+Arrow` before collapsing selection. Granular drag activates on 2nd/3rd **press** (`extend_granular_select`). `Undoer` coalesces time-based snapshots; ignores empty Wayland `Preedit("")`/`Commit("")` when idle; hides caret when IME conversion range is non-empty; multiline supports `EventFilter.tab` and soft wrapping.
- **rune** (`rune/src/edit.rs`, `edit/{history.rs,ime.rs,caret_motion.rs,secure.rs}`, `runtime/input/keys.rs`):
  - Separate `Inserting` vs `Deleting` run coalescing; cursor movement/clicks call `break_history_group()`, and `leads_to()` drops stale undo history if external code modified `text`. Password fields zeroize undo/clipboard and block IME. `Backspace` matches Chromium `BackspaceStateMachine` while Left/Right/Delete step full UAX #29 grapheme clusters and visual bidi affinity.

## 5. Special & Edge Cases

- **Multi-byte UTF-8 & ZWJ/combining clusters**: Clamp/snap offsets to valid UTF-8 boundaries; `max_bytes` truncation must never produce invalid UTF-8 (ideally respect cluster boundaries).
- **External `buffer` mutation while focused**: Detect via `revision` or `(len, hash)` change, cancel IME, clamp selection, reset undo/preferred_x.
- **Empty `""` / whitespace / rapid Tab+Escape**: All navigation, deletion, select-all, copy, and IME cancel calls must be safe no-ops on empty buffers.
- **Focus switch between two `text_input`s mid-composition**: Must flush/clear OS preedit via `SDL.ClearComposition` so text never leaks into the newly focused input.
- **`read_only` on Enter or `Ctrl+X`**: Must not trigger `submitted = true` or modify clipboard via cut.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- UTF-8-safe snapping & `max_bytes` truncation, single-line newline->space sanitization, control-char stripping, external mutation detection (`revision` + len + FNV-64a hash) ([text_edit.odin](../../src/text_edit.odin)).
- Granular 1/2/3-click selection + backwards/forwards `text_extend_granular_select`, multiline `preferred_x`, non-intrusive scroll-to-caret on `reveal_caret`, cluster-aware stepping via SDL_TTF (`fonts.odin`), RTL hit-testing, 530ms OnDemand blink paused on blur/`read_only`.
- Non-mutating `preedit_text` IME overlay, UTF-8 codepoint-to-byte clause offsets, `1px`/`2px` underlines, `SDL.ClearComposition` on owner switch (`platform_sdl.odin`), single undo entry on IME commit (`test.odin`).

### Concrete Bugs & Gaps
1. **Bug — Cursor movement & pointer clicks do NOT break undo coalescing**: `Left`/`Right`/`Up`/`Down`/`Home`/`End`, `Select All`, and pointer clicks never clear `edit.last_edit_kind`. Typing `"abc"`, moving Left, and typing `"X"` within 800ms merges non-contiguous edits into one undo step.
2. **Bug — Deletes never coalesce**: `Backspace`/`Delete` pass `coalesce = false`. Undo and redo history survive focus changes while the field remains mounted; an external buffer change or revision invalidates the old history.
3. **Bug — `WORD_MODIFIER` / `PRIMARY+Left/Right` only collapse selection**: `if !shift && !sel_empty` executes *before* checking `word` or `primary` modifiers, so `Ctrl+Left` on a selection collapses to start instead of jumping to word/line boundary.
4. **Bug — Password mode leaks word structure & enables IME**: Double-click word selection and `WORD_MODIFIER+Backspace/Delete` inspect `real_text` punctuation boundaries without checking `config.password`, and `password = true` still accepts `.Text_Edit` IME preedit without setting SDL password hint.
5. **Bug — Non-Escape `Key_Down` breaks IME & window blur leaves stale preedit**: Any non-Escape `Key_Down` clears composition AND still executes the key action (risking accidental Enter submit or Backspace deletion), window blur calls `SDL.StopTextInput` without clearing/committing `preedit_text`, and caret still draws over active non-empty IME clauses.
6. **Bug — `read_only` still fires `submitted = true` on `Enter` and copies on `Ctrl+X`**: Checked after key handling/clipboard copy.
7. **Missing standard features**:
   - No **soft word-wrapping** in multiline (`text_edit_build_lines` splits only on `'\n'`).
   - Bidi stepping in `text_step_cluster_left/right` walks logical order rather than `visual_order` with affinity.
   - No `Ctrl/Cmd+Up/Down`, `PageUp`/`PageDown`, timed edge-autoscroll while dragging past viewport edge, or multiline `Tab` insertion option.
   - `Ctrl+Y` triggers Redo even on macOS; `now_ns - edit.last_edit_ns` lacks underflow guard; multiline wheel consumes events even at scroll boundaries and ignores horizontal wheel; headless cluster stepping is per-rune; `max_bytes` can split combining marks.
