# Dropdown

## 1. Overview & Sati API

Select trigger button with chevron opening a floating virtualized option list (`open_popover` + `virtual_list`) over `selected: ^int`. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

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
```

## 3. Standard Expected Control Flow & Control Paths

### Trigger & Open Initialization Paths
- Click, `Enter`, `Space`, `Down`, or `Up` when focused toggles/opens the popup; re-clicking trigger while open closes cleanly without bounce.
- On open: initialize `highlighted` to valid `selected^` (else first enabled option), AND **scroll `highlighted` into view** so opening a long list at option 40 reveals option 40 immediately.
- If `len(options) == 0`, either render disabled/empty state (`"No options"`) or avoid opening a tiny empty frame.

### Unified Highlight, Commit & Dismiss Paths
- **Single highlight invariant**: Hovering an option row with the mouse and navigating with `Up`/`Down` must drive the **same** highlight (`highlighted`), never showing two distinct highlighted rows simultaneously (`hover` color on row A + `selected` color on row B), and pointer hover must only sync highlight when the pointer actually moves.
- **Click release commit**: Clicking an option highlights on press and commits + closes on **release inside** (dragging off cancels selection).
- **Dismiss & focus return**: `Escape`, `Tab`, or outside click closes WITHOUT changing `selected^` and **returns focus to the trigger** (non-visible if pointer-opened, visible if keyboard-opened) cleanly after ending the popup focus scope.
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

### Matches Standard
- Composes `open_popover` + `virtual_list`, cleanly separating uncommitted `dd.highlighted` from committed `selected^` ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Trigger flips `.Up`/`.Down` chevron, displays `placeholder` when `selected^` out of range, opens via click / `Up` / `Down`, and virtualizes huge option lists cleanly (`dropdown_and_context_menu_open_select_escape_and_clamp`).

### Concrete Bugs & Gaps
1. **Bug — Broken focus restoration & dead Escape block**: `open_popover` runs *before* `dropdown`'s line 617 and consumes `.Escape`, making `shortcut_pressed(.Escape)` dead code; meanwhile `set_focus(trig_id, ...)` calls run **inside** `open_popover`'s still-active `Focus_Scope`, which silently rejects external `trig_id` (`is_target_in_scope == false`), losing trigger focus on Escape/select!
2. **Bug — Does NOT scroll initial `selected^` into view on open**: Opening a long list with row 40 selected leaves scroll at `0`, hiding the active option.
3. **Bug — Dual highlight & hover/keyboard disconnect**: Mouse hover paints `color_row_hovered` while `dd.highlighted` simultaneously paints `color_row_selected` on a different row; moving mouse over row B doesn't update `dd.highlighted`, so `Enter` selects row A instead of B.
4. **Bug — Commits on pointer DOWN instead of RELEASE**: `open_virtual_list` selects on `row_resp.pressed`, preventing drag-off cancellation.
5. **Bug — 1-frame linger on selection/Escape & stale `dd.open` when disabled**: Setting `dd.open = false` mid-frame renders the popup 1 extra frame, and becoming `disabled = true` leaves `dd.open = true` hidden until re-enabled.
6. **Bug — Empty `options` opens blank 28px box**: No empty-options guard or `"No options"` placeholder.
7. **Other gaps**: Inside a `modal`, `popover` z-index (`100`) renders behind modal (`200`); `pop_w` fixed to `max(trig_b.width, 120)` clipping wider labels; no typeahead search; no per-option disabled/separator flags; `Tab` traps inside popup instead of closing; disabled `.Not_Allowed` cursor is unreachable.
