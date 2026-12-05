# Virtual List

## 1. Overview & Sati API

Windowed virtualized list emitting only `[first ..< last)` visible rows plus overscan over uniform (`row_height`) or variable (`row_offsets`) row heights, with `Multi_Selection`, `source_rows` mapping, `Scroll_Strategy`, keyboard navigation, and 0-frame-lag scrollbar sync. Implemented in [widgets_collections.odin](../../src/widgets_collections.odin).

```odin
Scroll_Strategy :: enum u8 {Nearest, Top, Center, Bottom}

Multi_Selection :: struct {
	items:  [dynamic]int,
	anchor: int,
}

Virtual_List_Config :: struct {
	using pane:          Scroll_Pane_Config,
	row_height:          f32,
	row_offsets:         []f32,
	overscan:            int,
	load_more_threshold: int,
	multi_selection:     ^Multi_Selection,
	source_rows:         []int,
	color_row_even:      Color,
	color_row_odd:       Color,
	color_row_hovered:   Color,
	color_row_selected:  Color,
	row_padding:         Insets,
	has_row_padding:     bool,
	focus_id:            Element_ID,
}

Virtual_List_Result :: struct {
	first, last: int,
	changed:     bool,
	activated:   bool,
	near_end:    bool,
	focused:     bool,
	clicked_row: int,
}

virtual_list      :: proc(scope: ^Virtual_List_Scope, count: int, selected: ^int, config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST, id: ID = {}, ctx: ^Context = nil) -> Virtual_List_Result
open_virtual_list :: proc(scope: ^Virtual_List_Scope, count: int, selected: ^int, config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST, id: ID = {}, ctx: ^Context = nil) -> (Virtual_List_Result, bool)
close_virtual_list:: proc(scope: ^Virtual_List_Scope)
list_row          :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> NavScrollSync : "Pre-sync scroll_bar -> recompute [first..last]"
    NavScrollSync --> RowClick : "Click row -> single / Shift-range / Ctrl-toggle (update cursor & anchor)"
    NavScrollSync --> KeyNav : "Arrows / PgUp / PgDn / Home / End / Ctrl+A -> update selection, reveal row, recompute [first..last]"
    KeyNav --> EmitRows : "Emit top_spacer + visible [first..last] + bottom_spacer"
    RowClick --> EmitRows : "Commit changed / activated"
```

## 3. Standard Expected Control Flow & Control Paths

### Cursor, Anchor & Multi-Selection Semantics
- **Three distinct concepts**:
  - `cursor` (`selected^`): active keyboard-navigation index (shows focus outline when focused in multi-select even if deselected via Ctrl+Click!).
  - `anchor`: Shift-range pivot; moved on plain clicks, unmodified arrows, and Ctrl-clicks (both selecting AND deselecting!), **never** moved on Shift-click / Shift-arrow.
  - `multi_selection`: set of **source** IDs/indices (using $O(1)$ hash/membership lookups rather than $O(N^2)$ scans).
- **Ctrl/Cmd+Click on cursor row**: Toggles the row OUT of `multi_selection`; visual highlight MUST immediately turn off (cursor ring remains, selected fill does not!).
- **`Shift+Up/Down/PgUp/PgDn/Home/End`**: Extends contiguous display-order range from `anchor` to `next`, preserving `anchor`. **`Escape`**: Collapses multi-selection to cursor row.

### Keyboard Navigation & Boundary Paths
- **`selected == -1` (nothing selected)**: Standard desktop lists send `Down`/`Home`/`PgDn` to `0`, and **`Up`/`End` to `count - 1`**.
- **Shrunk list (`selected >= count`)**: Clamp safely into `[0, count - 1]` before applying `Up`/`Down`/`PgUp`/`PgDn`!
- **`Enter` / `Space` / Double-click**: Fires `activated = true` strictly when `!event.repeat` and cursor points to a valid enabled row (`>= 0 && < count`).

### Windowing & Precision Paths
- **0-frame lag**: Sync scrollbars *before* computing `[first..last]`, and recompute `[first..last]` immediately after keyboard `virtual_scroll_to_row`.
- **1M+ items (`f64` math)**: Converting large item offsets to `f64` relative to `scroll_top` avoids `f32` precision breakdown above `~16.7M px` (~600k rows at 28px).

## 4. Reference Implementation Patterns

- **gpui `uniform_list.rs` & `list.rs`**:
  - `uniform_list` measures 1 sample row and computes positions in **`f64` relative to `scroll_top`** (`uniform_list.rs:473-500`, test-verified at **10,000,000 rows**) with NO huge spacer boxes. Queues `DeferredScrollToItem` during prepaint (so frame-1 `scroll_to_item` works!). `list.rs` stores variable heights in `SumTree<ListItem>` with item-anchored `ListOffset { item_ix, offset_in_item }`, preserves off-screen focused items, and freezes drag reference height.
- **rune / rune-kit** (`virtual_rows.rs`, `table.rs`):
  - Keys `cursor`/`anchor`/`selected` by row identity + O(1) lookup hints, sends `Up` from `None` to `len - 1`, rejects key-repeat on `Enter`, collapses multi-select on `Escape`, and throttles off-screen mounting.
- **egui** (`scroll_area.rs:show_rows`):
  - Shifts content viewport without spacer nodes and calls `skip_ahead_auto_ids(min_row)`.

## 5. Special & Edge Cases

- **`count == 0`**: `[0, 0)` range, no spacers, no division by zero, keyboard/click no-ops.
- **`row_offsets` length mismatch or shrinking list while `selected >= count`**: Clamp cleanly before indexing/stepping.
- **500k–10M rows**: `f32` top/bottom spacer heights lose pixel granularity (`ULP >= 1px` above 16.7M px).
- **`source_rows` permutation with 100k items**: `Ctrl+A` and `Shift+Click` must complete in linear $O(N)$, not $O(N^2)$.
- **First-frame programmatic `virtual_scroll_to_row`**: Must defer until first layout rather than dropping silently (`!info.found`).

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Windowing with `overscan`, binary-searched cumulative `row_offsets`, `source_rows` translation, `load_more_threshold`, `Scroll_Strategy`, 0-frame-lag scrollbar pre-sync + post-keyboard recompute (`virtual_list_fixed_100k_rows_navigation_selection_and_multi_select`, `virtual_list_scrollbar_click_and_fast_drag_no_blank_frames`), and `focus_id` delegation cleanly reused by `table` and `tree`.

### Concrete Bugs & Gaps
1. **Bug — `Ctrl+Click` cannot visually deselect the active cursor row**: `open_virtual_list` unconditionally assigns `selected^ = row` on `Ctrl+Click` even when toggling `src` OFF in `multi_selection`, and `open_list_row` checks `scope.selected^ == row` *before* `multi_selection_contains`, rendering the deselected row highlighted!
2. **Bug — $O(N^2)$ `multi_selection_select_range` with `source_rows`**: Loops `lo..=hi` and calls linear `multi_selection_contains` per row; `Ctrl+A` or large Shift-select on 100k rows does $\sim 5 \times 10^9$ comparisons, and `open_list_row` linearly scans `multi_selection.items` for every visible row.
3. **Bug — Out-of-range `selected^ >= count` stays OOB on `Up`/`Page_Up`**: `max(cur - 1, 0)` never clamps to `eff_count - 1` when `count` shrinks below `selected^`.
4. **Bug — `Up` when `selected == -1` jumps to `0` instead of `count - 1`**.
5. **Bug — `multi_selection_toggle` fails to update `anchor` on deselect** (returns early before `sel.anchor = item`).
6. **Bug — `Enter`/`Space` fire on key-repeat and even when `selected^ == -1`**.
7. **Precision & variable-height gaps**:
   - All offsets and `top_spacer` / `bottom_spacer` heights are `f32` (pixel quantization breaks past ~600k rows).
   - Row click check (`widgets_collections.odin:386`) inspects `first..last` *after* same-frame wheel/scrollbar scroll rather than the prior rendered range; `PageUp`/`PageDown` use uniform `row_h` instead of `row_offsets`; `virtual_scroll_to_row` drops frame-1 calls (`!info.found`).
   - Missing `Shift+PageUp/PageDown/Home/End`, `Escape` collapse, `Ctrl+Arrow`/`Ctrl+Space`, disabled rows, and typeahead.
