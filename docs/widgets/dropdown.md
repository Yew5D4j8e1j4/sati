# Dropdown

## 1. Overview & Sati API

Select trigger button with chevron opening a floating virtualized option list (`open_popover` + `virtual_list`) over `selected: ^int`. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Dropdown_Config :: struct {
	using box:       Box_Config,
	placeholder:     string,
	max_list_height: f32,
	row_height:      f32,
	disabled:        bool,
}

DEFAULT_DROPDOWN :: Dropdown_Config{
	box = {
		width   = {mode = .Fixed, value = 200},
		height  = {mode = .Fixed, value = 30},
		padding = {left = 8, right = 8},
	},
	placeholder     = "Select...",
	max_list_height = 200,
	row_height      = 26,
}

dropdown :: proc(
	selected: ^int,
	options: []string,
	config: Dropdown_Config = DEFAULT_DROPDOWN,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` when `selected^` updates.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open : "Trigger click / Up or Down arrow when focused (scroll highlighted into view)"
    Open --> Open : "Up/Down/PgUp/PgDn/Home/End move highlighted / Hover syncs highlighted"
    Open --> Closed : "Enter/Space/Click commits highlighted -> selected^ (changed=true, restore focus)"
    Open --> Closed : "Escape / Outside click / Disabled (discard highlighted, restore focus)"
    Open --> Closed : "Tab / Shift+Tab (discard highlighted, continue focus traversal)"
```

## 3. Standard Expected Control Flow & Control Paths

### Trigger & Open Initialization Paths
- Click, `Enter`, `Space`, `Down`, or `Up` when focused toggles/opens the popup; re-clicking trigger while open closes cleanly without bounce.
- On open: initialize `highlighted` to valid `selected^` (else first enabled option), AND **scroll `highlighted` into view** so opening a long list at option 40 reveals option 40 immediately.
- If `len(options) == 0`, either render disabled/empty state (`"No options"`) or avoid opening a tiny empty frame.

### Unified Highlight, Commit & Dismiss Paths
- **Single highlight invariant**: Hovering an option row with the mouse and navigating with `Up`/`Down` must drive the **same** highlight (`highlighted`), never showing two distinct highlighted rows simultaneously (`hover` color on row A + `selected` color on row B), and pointer hover must only sync highlight when the pointer actually moves.
- **Click release commit**: Clicking an option highlights on press and commits + closes on **release inside** (dragging off cancels selection).
- **Dismiss & focus return**: `Escape` or an outside click closes without changing `selected^` and returns focus to the trigger. `Tab`/ `Shift+Tab` also discard the highlight, but continue from the trigger to the next/previous control in the surrounding scope.
- **Typeahead**: Typing prefix characters jumps highlight to next matching option cleanly.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/select.rs`, `combobox.rs`, `popup_list.rs`):
  - Trigger exposes `.role("combobox").expanded(open)`. Popup uses `modal + scrim + focus_return(&anchor_key) + anchored_fit`. `Toggle` emits `Reveal(current)` (`tx.scroll_into_view(...)`). Single unified `focus_highlight` syncs pointer move + keyboard nav (`Up`/`Down` wrapping, `Home`/`End`, `PageUp`/`PageDown`, type-select), skips disabled items, shows empty state when empty, and restores focus to trigger without focus ring when pointer-opened.
- **egui** (`egui/src/containers/combo_box.rs`):
  - `Popup::menu` + `ScrollArea::vertical().max_height(...)` + `TextWrapMode::Extend` (wide option labels expand popup width cleanly rather than clipping), `Role::ListBox`, closing on `Left` / `Escape` / click.

## 5. Special & Edge Cases

- **Option 40 of 100 currently selected on open**: Popup must pre-scroll to reveal option 40 immediately.
- **`config.disabled` flips `true` while open**: Must force `dd.open = false` so later re-enabling doesn't unexpectedly pop it open.
- **Opened inside a `modal`**: Popup must appear above modal z-index and closing via Escape must only close the dropdown and keep focus inside the modal.
- **Long option labels / small viewport**: Popup width `>= trigger.width` expanding for wide labels; height clamped inside remaining viewport space.
- **`options` empty or `selected^` out-of-range (`-1` / `>= len`)**: Trigger displays `placeholder`.

## 6. Sati Phoenix Current Behavior & Gap Audit

- Pointer movement and keyboard navigation update the same highlight without committing. A stationary pointer does not override keyboard navigation. Opening a long list reveals the current selection once the popup layout is available.
- A pointer press alone does not select an option; release inside the pressed row commits it. Dragging off cancels the click.
- Escape closes the popup without changing the selection. Dismissal and selection return focus to the trigger, including when the dropdown is inside a modal.
- Disabled or empty dropdowns close and cannot be opened.
- Tab and Shift+Tab dismiss without committing and continue focus traversal, including inside a modal.
- Remaining gaps: wide labels can clip, and there is no typeahead or per-option disabled flag.
