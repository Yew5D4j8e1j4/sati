# Selectable Text

## 1. Overview & Sati API

Read-only copyable text display (`value: string`) with intrinsic `.Fit` sizing, char/word/line pointer drag selection, and `Mod+C` / `Mod+A` clipboard support. Implemented in [text_edit.odin](../../src/text_edit.odin).

```odin
Selectable_Text_Config :: struct {
	using text: Text_Config,
	width:      Axis_Sizing,
	height:     Axis_Sizing,
	padding:    Insets,
	multiline:  bool,
}

DEFAULT_SELECTABLE_TEXT :: Selectable_Text_Config{
	text = {font_size = 13},
}

selectable_text :: proc(
	value: string,
	config: Selectable_Text_Config = DEFAULT_SELECTABLE_TEXT,
	id: ID = {},
	ctx: ^Context = nil,
) -> Text_Input_Result
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Dragging : "Left press (Char / Word / Line unit, blurs active text_input)"
    Dragging --> Selected : "Pointer release (anchor..focus retained)"
    Selected --> Idle : "Escape / click outside / content changed under selection"
    Selected --> Selected : "Mod+C copy / Mod+A select all / Shift+click extend"
```

## 3. Standard Expected Control Flow & Control Paths

### Pointer & Focus Paths
- **Excluded from Tab focus order**: Read-only labels, logs, and prose should **not** act as Tab stops, should never render a caret, and should never activate OS IME/virtual keyboards.
- **Pointer selection**: Sets `.Text` I-beam cursor; clicking starts selection (and blurs unrelated text inputs); single/double/triple-click and drag behave identically to `text_input` granularity; `Shift+Click` extends; clicking outside or `Escape` clears the selection highlight.
- **Preserve selection on toolbar click**: Pressing a `keep_focus` toolbar button (e.g., "Copy") should not wipe the selection before the button runs.

### Keyboard Paths
- `Mod+C` copies selected substring to clipboard (no-op if empty).
- `Mod+A` selects entire value (or multi-element selection group).
- `Escape` clears selection without bubbling unnecessarily (or clears cleanly).
- Must **never** mutate text, accept `Text_Input`/`Text_Edit`, or trigger `submitted` on `Enter`.

### Dynamic Content & Wrapping Invariants
- Multiline prose/logs usually wrap softly to available width (`Text_Wrap_Mode.Words`) and copy logical `value` without injecting fake `\n` breaks at soft-wrap boundaries.
- If `value` appends past the selection end (streaming log), selection survives; if bytes *within* the selected range mutate, selection clears cleanly.

## 4. Reference Implementation Patterns

- **egui** (`egui/src/widgets/label.rs`, `text_selection/label_text_selection.rs`):
  - `Label::selectable` explicitly strips `Sense::FOCUSABLE` (`Tab` skips labels!). Viewport-level `LabelSelectionState` tracks selection across multiple labels (`multi_widget_text_select`), joins multi-label copies with space/`\n`/`\n\n` from geometry, clears on `Escape`/outside click or endpoint disappearance, and ignores `submitted`.
- **rune** (`rune/src/runtime/selection/{selectable.rs,phase.rs,select_all.rs}`):
  - Dedicated non-Tab-focusable state (`Empty | Placed | Dragging { selection, unit }`), dictionary word boundaries, paragraph triple-click, prefix-preservation (`kept(then, now, upto)`) for streaming logs, right-click Copy menu integration, and multi-element `selection_group` virtualization.

## 5. Special & Edge Cases

- **Empty `value == ""`**: Zero-width hit target must not crash on click, double-click, `Mod+A`, or `Mod+C`.
- **100 selectable labels on a form**: Pressing `Tab` must jump strictly across interactive controls without visiting every paragraph/status label.
- **Content changes identically in byte length**: E.g., `"Status: OK"` -> `"Status: NO"` while `"OK"` was selected — pure length clamping leaves stale selection on `"NO"` unless content prefix/hash is tracked cleanly.
- **Disabled / empty copy**: Pressing `Enter`, typing characters, or pasting must be completely ignored (`submitted == false`, `changed == false`).

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Delegates to `text_input` with `read_only = true`, transparent border/fill, `.Fit` intrinsic sizing, `.Text` cursor, single/double/triple-click + granular drag selection, `Mod+A` / `Mod+C` copy, hidden caret, and zero OS IME activation (`selectable_text_selects_and_copies_without_mutating`).

### Concrete Bugs & Gaps
1. **UX Divergence — Pollutes `Tab` order & auto-selects all on Tab**: Delegating directly to `text_input` registers `interact(..., {text_input = true})` without `pointer_only`, so `Tab` visits every `selectable_text` widget and single-line `Tab` selects its entire string.
2. **Bug — `Enter` sets `submitted = true` and consumes key**: Inherited from `text_input` not gating Enter submission on `!config.read_only`.
3. **Bug — `Ctrl+X` still copies to clipboard**: `read_only` checks occur after clipboard copy.
4. **Bug — `Escape` does not clear selection**: Inherited from `text_input` ignoring Escape when not composing.
5. **Missing standard features & performance notes**:
   - **No soft word-wrapping** on `multiline` `selectable_text`.
   - **Stale selection on equal-length replacement**: Replacing `value` with another string of equal/longer byte length clamps offsets rather than clearing an invalidated selection (`text_input` preserves selection across edits).
   - **Per-frame scratch clone** copies the entire `value` string into a scratch `[dynamic]u8` every frame even when unfocused.
   - No invisible-caret suppression for keyboard navigation, no multi-widget selection group, and `Selectable_Text_Config` omits `wrap_mode` and `disabled`.
