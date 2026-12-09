# Widget API

[Reference index](README.md) · [Declarations](declarations.md) · [Per-Widget Behavior Specs](../widgets/README.md)

All widgets store mutable domain values in application memory and take optional `config = DEFAULT_*`, `id = {}`, and `ctx = nil`. Always start from `DEFAULT_*` when customizing structs.

## Controls and navigation

| Widget | API & Behavior | Behavior Spec |
| --- | --- | --- |
| **Button** | `button(label, config = DEFAULT_BUTTON, id, ctx) -> bool` — Returns `true` on activation (pointer release, `Enter` down, or `Space` up). Embeds `Box_Config`, `Interaction_Config`, `Control_Colors`. | [button](../widgets/button.md) |
| **Checkbox** | `checkbox(label, value: ^bool, config = DEFAULT_CHECKBOX, id, ctx) -> bool` — Toggles `value^` and returns `changed: bool`; renders `box_size` (`16`) square with SDF checkmark. | [checkbox](../widgets/checkbox.md) |
| **Toggle** | `toggle(label, value: ^bool, config = DEFAULT_TOGGLE, id, ctx) -> bool` — Toggles `value^` and returns `changed: bool`; renders `32×16` track with start/end thumb. | [toggle](../widgets/toggle.md) |
| **Slider** | `slider(value: ^f32, value_min = 0, value_max = 1, value_step = 0, config = DEFAULT_SLIDER, id, ctx) -> bool` — Quantized/continuous drag (`thumb_width = 12`), horizontal by default or vertical with `config.orientation = .Vertical` (minimum at bottom), plus axis-aware arrows and `Home`/`End`; returns `changed: bool`. | [slider](../widgets/slider.md) |
| **Tabs** | `tabs(selected: ^int, labels: []string, config = DEFAULT_TABS, id, ctx) -> bool` — Horizontal tab bar (`tab_height = 28`), arrow navigation, returns `changed: bool`. | [tabs](../widgets/tabs.md) |
| **Radio Group** | `radio_group(selected: ^int, labels: []string, config = DEFAULT_RADIO_GROUP, id, ctx) -> bool` — Single-Tab-stop group with SDF radio circles and arrow selection; returns `changed: bool`. | [radio_group](../widgets/radio_group.md) |
| **Disclosure** | `disclosure(label, expanded: ^bool, config = DEFAULT_DISCLOSURE, id, ctx) -> bool` — Collapsible header with chevron (`Right`/`Down`); toggles `expanded^` and returns `expanded^`. | [disclosure](../widgets/disclosure.md) |
| **Splitter** | `splitter(value: ^f32, axis: Splitter_Axis, min_value, max_value: f32, config = DEFAULT_SPLITTER, id, ctx) -> bool` — Anchored `.Horizontal`/`.Vertical` drag divider (`thickness = 6`) + arrow stepping (`step = 16`); returns `changed: bool`. | [splitter](../widgets/splitter.md) |
| **Progress** | `progress(fraction: f32, config = DEFAULT_PROGRESS, id, ctx)` and `progress_circle(fraction: f32, config = DEFAULT_PROGRESS_CIRCLE, id, ctx)` — Clamped `0..1` linear bar and 12-o'clock clockwise SDF ring. | [progress](../widgets/progress.md) |
| **Scrollbar / Scroll Pane** | `scrollbar(target, axis, config = DEFAULT_SCROLLBAR, id, ctx) -> bool` and scoped `scroll_pane(config = DEFAULT_SCROLL_PANE, id, ctx) -> bool` (plus `open_scroll_pane`/`close_scroll_pane`/`scroll_pane_viewport_id`) with 0-frame-lag drag sync. | [scrollbar](../widgets/scrollbar.md), [scroll_pane](../widgets/scroll_pane.md) |

## Text and numeric inputs

| Widget | State, Config & Return | Behavior Spec |
| --- | --- | --- |
| **Text Input** | `text_input(buffer: ^[dynamic]u8, config = DEFAULT_TEXT_INPUT, id, ctx) -> Text_Input_Result` — UTF-8 single-line & multiline editing, char/word/triple-click selection, preferred X, clipboard, undo/redo (`TEXT_UNDO_MAX = 64`), password mask, `read_only`, `disabled`, `revision`, and inline IME `preedit_text` composition (`result.composing`). `submitted` fires on `Enter` (single-line) or `Primary+Enter` (multiline). | [text_input](../widgets/text_input.md) |
| **Selectable Text** | `selectable_text(value: string, config = DEFAULT_SELECTABLE_TEXT, id, ctx) -> Text_Input_Result` — Read-only transparent selectable/copyable text with `.Fit` intrinsic sizing and word/line selection. | [selectable_text](../widgets/selectable_text.md) |
| **Search Input** | `search_input(buffer: ^[dynamic]u8, config = DEFAULT_SEARCH_INPUT, id, ctx) -> Search_Input_Result` — Wraps `text_input` with `show_clear` SDF `×` button and `Escape`-to-clear; returns `using text: Text_Input_Result` and `cleared: bool`. | [search_input](../widgets/search_input.md) |
| **Number Input** | `number_input(value: ^f64, edit_state: ^Number_Input_State, config = DEFAULT_NUMBER_INPUT, id, ctx) -> Number_Input_Result` — Draft-vs-committed numeric field with `min_value`/`max_value: Maybe(f64)`, `step`, `precision`, `integer`, `show_steppers`, `Up`/`Down`, `Escape` revert, returning `{changed, draft_changed, submitted, invalid, focused}`. | [number_input](../widgets/number_input.md) |

Keep `[dynamic]u8` text buffers and `Number_Input_State.draft` on an allocator outliving the widget, and `delete` them when tearing down your view/app. Increment `Text_Input_Config.revision` if mutating buffers externally while focused.

## Collections

All collections use caller-owned storage and submit only `[result.first ..< result.last]` visible rows (plus `overscan`) via scoped `@(deferred_in_out)` builders or explicit `open_*` / `close_*` pairs.

| Widget | API & Submission Model | Behavior Spec |
| --- | --- | --- |
| **Virtual List** | `virtual_list(&scope, count, &selected, config = DEFAULT_VIRTUAL_LIST, id, ctx) -> Virtual_List_Result`, `list_row(&scope, row, &ink) -> bool`. Supports uniform `row_height`, variable cumulative `row_offsets` (`count + 1` entries), `source_rows` mapping, `multi_selection: ^Multi_Selection` (`Shift`/`Primary+Click`/`Primary+A`), `load_more_threshold` (`near_end`), `virtual_row_span`, `virtual_total_height`, `virtual_visible_range`, and `virtual_scroll_to_row` (`Scroll_Strategy`: `.Nearest`, `.Top`, `.Center`, `.Bottom`). | [virtual_list](../widgets/virtual_list.md) |
| **Table** | `table(&scope, count, &selected, &sort_col, &sort_desc, config = DEFAULT_TABLE, id, ctx) -> Table_Result`, `table_row(&scope, row, &ink) -> bool`, `table_cell(&scope, col) -> bool`, `table_source_row(&scope, display_row) -> int`. Adds sticky horizontally synced header, sortable `Table_Column` toggles (`res.sort_changed`), 6px column resize dividers mutating `column_widths`, and auto horizontal scrolling. | [table](../widgets/table.md) |
| **Tree** | `tree(&scope, nodes: []Tree_Node, expanded: []bool, &selected_node, config = DEFAULT_TREE, id, ctx) -> Tree_Result`, `tree_row(&scope, row, &ink) -> bool`, `tree_node_index(&scope, row)`, `tree_node_depth(&scope, row)`. Flattens preorder `{parent, has_children}` nodes, supports chevron clicks, branch double-click, and `Left`/`Right` expand/collapse/parent-jump. | [tree](../widgets/tree.md) |

## Overlays

| Widget | API & Usage | Behavior Spec |
| --- | --- | --- |
| **Popover** | `popover(&open, target, config = DEFAULT_POPOVER, id, ctx) -> Overlay_Scope` (or `open_popover`/`close_popover`) — Anchors above/below an earlier-declared `target` (`z_index = 100`), flips on overflow, clamps to viewport, creates `Focus_Scope`, and sets `open^ = false` on outside click / Escape. | [popover](../widgets/popover.md) |
| **Modal** | `modal(&open, config = DEFAULT_MODAL, id, ctx) -> Overlay_Scope` (or `open_modal`/`close_modal`) — Centered dialog (`width = 320`, `z_index = 200`) over dark backdrop scrim; traps Tab focus, restores focus on close, dismisses on Escape / outside click. | [modal](../widgets/modal.md) |
| **Tooltip** | `tooltip(target, label, config = DEFAULT_TOOLTIP, id, ctx)` — Hover-delayed (`0.4s`) non-blocking callout (`z_index = 150`) anchored to `target` with overflow flip and OnDemand wake timer. | [tooltip](../widgets/tooltip.md) |
| **Dropdown** | `dropdown(&selected, options: []string, config = DEFAULT_DROPDOWN, id, ctx) -> bool` — Trigger + chevron composing `open_popover` and `virtual_list` with keyboard highlight. | [dropdown](../widgets/dropdown.md) |
| **Context Menu** | `context_menu(target, items: []Menu_Item, config = DEFAULT_CONTEXT_MENU, id, ctx) -> (clicked_index: int, clicked: bool)` — Opens at pointer on `target`'s `secondary_pressed` (`z_index = 220`), supports separators, disabled entries, shortcut hint labels, and keyboard navigation. | [context_menu](../widgets/context_menu.md) |
