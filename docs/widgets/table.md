# Table

## 1. Overview & Sati API

Composable multi-column data table composed on [virtual_list](virtual_list.md), providing a pinned horizontally synced header, clickable sort toggles, draggable column resize dividers, and automatic horizontal overflow scrolling. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Table_Column :: struct {
	title:     string,
	width:     f32,
	min_width: f32,
	weight:    f32,
	sortable:  bool,
	resizable: bool,
	alignment: Text_Alignment,
}

Table_Config :: struct {
	using box:           Box_Config,
	columns:             []Table_Column,
	column_widths:       []f32,
	source_rows:         []int,
	row_keys:            []u64,
	header_height:       f32,
	row_height:          f32,
	row_offsets:         []f32,
	overscan:            int,
	scroll_bar:          bool,
	scroll_bar_config:   Scrollbar_Config,
	horizontal_scroll:   bool,
	multi_selection:     ^Multi_Selection,
	load_more_threshold: int,
}

Table_Result :: struct {
	first, last:    int,
	changed:        bool,
	activated:      bool,
	sort_changed:   bool,
	column_resized: bool,
	near_end:       bool,
	focused:        bool,
}

table            :: proc(scope: ^Table_Scope, count: int, selected: ^int, sort_column: ^int = nil, sort_descending: ^bool = nil, config: Table_Config = DEFAULT_TABLE, id: ID = {}, ctx: ^Context = nil) -> Table_Result
open_table       :: proc(...) -> (Table_Result, bool)
close_table      :: proc(scope: ^Table_Scope)
table_row        :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool
table_cell       :: proc(scope: ^Table_Scope, col: int) -> bool
table_source_row :: proc(scope: ^Table_Scope, display_row: int) -> int
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> ResizingCol : "Press 6px header divider (store {start_w, press_x}, block header hover)"
    ResizingCol --> ResizingCol : "Drag -> clamp(start_w + dx, min_width) -> write column_widths[col]"
    ResizingCol --> Idle : "Release"
    Idle --> SortingCol : "Click sortable header cell (outside resize handle) -> Asc / toggle Desc"
    Idle --> ScrollingBody : "Wheel / vbar / hbar syncs header & body on same frame"
```

## 3. Standard Expected Control Flow & Control Paths

### Header, Sorting & Horizontal Sync Paths
- **Sticky aligned header**: Fixed vertical strip above `virtual_list` body; horizontal `scroll_x` syncs 1:1 on the exact same frame (`scrollbar_apply_input` for `hbar`), and right-side spacer reserves exact vertical scrollbar thickness so columns stay aligned.
- **Sort cycle**: Clicking an inactive sortable column sets ascending (`sort_col = c, sort_desc = false`); clicking the active column toggles `Asc <-> Desc`. Pressing/dragging a resize divider must **not** trigger header sort.
- **Column sizing & resize**: Supports fixed (`width`) and weighted flex (`weight`) columns with consistent `min_width` and optional `max_width`. Resizing a flex column initializes `start_w` from actual laid-out bounds (`previous_bounds`). Double-clicking divider resets column width; `Escape` cancels drag and restores `start_w`.
- **Horizontal overflow trigger**: Horizontal scroll engages whenever total `min_width` exceeds viewport width (whether columns are fixed OR weighted flex!).

### Selection Across Sort / Filter Paths
- Both single-row `selected` and `Multi_Selection` should stay attached to stable logical row identity (source index) across re-sorts, while `Shift`-range extends visually in display order.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/table.rs`):
  - `TableState` keys `selected: HashSet<String>`, `cursor: Option<String>`, and `anchor: Option<String>` by row ID with O(1) index hints — preserving single and multi selection seamlessly across sorts. Column widths support `Fixed` / `Flex` with `min` (48) and `max`, `laid_out` map for flex resize origins, `9px` divider `Grip<ColumnDrag { restore, from }>` with **Escape cancel restore** and **double-click reset**, 2-state sort with header chevron, and `help_when_truncated` tooltips.

## 5. Special & Edge Cases

- **`count == 0` or `len(columns) == 0`**: Header still renders cleanly with 0 rows; 0 columns skips header without panic.
- **Flex column dragged from `column_widths[col] == 0`**: Must initialize `start_w` from `previous_bounds(cell_id).width` instead of `0`.
- **Single-row `selected` while clicking sort header**: Sorting reverses row display positions; callers expect selection to track their record rather than jumping to whatever landed at row index `N`.
- **Vertical scrollbar toggling `auto_hide`**: Header right-side gutter spacer should update without 1-frame column seam skew.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Composed cleanly on `virtual_list` (`focus_id = table_id`), sticky horizontally clipped header pre-syncing `hbar` in `open_table` for **0-frame horizontal sync**, `no_capture` guard suppressing sort hover during divider drag, `previous_bounds(cell_id)` flex origin lookup, 2-state sort chevron, and `table_source_row` / `Multi_Selection` source preservation (`table_virtualized_sorting_column_resize_and_source_rows`).

### Concrete Bugs & Gaps
1. **Stable single selection**: Supply unique `row_keys` per displayed row, or a complete `source_rows` mapping with stable source indices. `selected^` remains a display index; it updates after a reorder, becomes `-1` while the selected item is filtered out, and is restored when that item returns. Without a mapping it is positional.
2. **Bug — Resize `min_width` mismatch (`40` vs `48`) & no `max_width`**: `table_col_sizing` defaults `min_width = 48`, while resize divider clamps at `max(..., 40)` — creating a dead zone (`40..48`) where dragging between 40 and 48 alters `column_widths` with zero visual movement!
3. **Bug — Horizontal auto-scroll only engages when ALL columns are fixed (`has_fixed_only`)**: Flex/weighted tables whose `sum_min > viewport.x` won't horizontally scroll unless `config.horizontal_scroll = true` is explicitly set.
4. **Bug — Resizing silently ignored if `column_widths` is nil/short**: Caller must pre-allocate `[]f32` matching `len(columns)`.
5. **Bug — 1-frame header right-gutter misalignment on `vbar` show/hide**: `vbar_w` reads `previous_bounds(vbar_id)`.
6. **Inherited & Missing**: Inherits all `virtual_list` gaps (Ctrl-deselect bug, $O(N^2)$ `source_rows` range select, OOB `Up`, key-repeat Enter); no double-click divider reset, no Escape resize cancel, no column drag-reorder, no keyboard header sorting (`pointer_only`), and no truncation tooltips.
