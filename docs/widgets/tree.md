# Tree

## 1. Overview & Sati API

Hierarchical expandable/collapsible virtualized tree view flattening preorder `[]Tree_Node` (`parent: int`, `has_children: bool`) over caller-owned `expanded: []bool` and `selected_node: ^int` (durable flat node index). Implemented in [widgets_collections.odin](../../src/widgets_collections.odin).

```odin
Tree_Node :: struct {
	parent:       int,
	has_children: bool,
}

Tree_Config :: struct {
	using box:         Box_Config,
	row_height:        f32,
	indent:            f32,
	overscan:          int,
	scroll_bar:        bool,
	scroll_bar_config: Scrollbar_Config,
}

Tree_Result :: struct {
	first, last:  int,
	changed:      bool,
	activated:    bool,
	toggled_node: int,
	focused:      bool,
}

tree            :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, expanded: []bool, selected_node: ^int, config: Tree_Config = DEFAULT_TREE, id: ID = {}, ctx: ^Context = nil) -> Tree_Result
open_tree       :: proc(...) -> (Tree_Result, bool)
close_tree      :: proc(scope: ^Tree_Scope)
tree_row        :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool
tree_node_index :: proc(scope: ^Tree_Scope, visible_row: int) -> int
tree_node_depth :: proc(scope: ^Tree_Scope, visible_row: int) -> int
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> ToggleBranch : "Twistie press / Branch double-click / Right on closed / Left on open -> flip expanded & re-flatten"
    Idle --> MoveCursor : "Up/Down/PgUp/PgDn/Home/End / Right on open -> child / Left on leaf or closed -> parent"
    Idle --> ActivateLeaf : "Double-click leaf / Enter or Space on leaf -> activated=true"
```

## 3. Standard Expected Control Flow & Control Paths

### Flattening & Collapsed Ancestor Rules
- DFS preorder walk skipping descendants of collapsed ancestors; cycle/forward/OOB `parent` links must never hang or crash.
- **Collapsing an ancestor of `selected_node`**: Standard desktop/ARIA behavior moves `selected_node` **up to the collapsed ancestor** so keyboard focus/cursor never points to an invisible hidden row!

### Pointer Paths
- **Twistie / chevron click**: Toggles branch expansion (`toggled_node`) on the same frame (0-frame lag) without forcing leaf activation.
- **Row single-click**: Selects row (`selected_node^ = node_idx`) without expanding/collapsing (in classic outline/explorer trees; file-tree sidebars optionally toggle folders on click).
- **Row double-click**: On a **branch** (`has_children`), toggles `expanded[node]` cleanly and **must NOT fire `activated = true`**; on a **leaf**, fires `activated = true`.

### Keyboard Paths (WAI-ARIA TreeView)
- `Up` / `Down` / `PageUp` / `PageDown` / `Home` / `End` traverse *visible* flattened rows (`Up` from `-1` selects last visible row).
- **`Right`** (RTL-mirrored): Closed branch -> expand (`toggled_node`); Open branch with child -> select first child (`vis + 1`); Leaf / empty branch -> no-op.
- **`Left`** (RTL-mirrored): Open branch -> collapse (`toggled_node`); Closed branch or leaf with parent -> jump cursor to parent node and scroll into view.
- **`Enter` / `Space`** (non-repeat): On branch -> toggle expand/collapse (`!activated`); on leaf -> `activated = true`.
- **Type-ahead**: Prefix character jump across visible nodes.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/tree.rs`, `tree/{view.rs,file_tree.rs}`):
  - Lazy dirty-cached `Visible { rows, row_of }` projection avoiding O(N) rebuilds on idle frames; cycle-proof parent/children adjacency list. `set_open(i, false)` promotes hidden `cursor`/`anchor` up to `i`. Keyboard handler ignores `key_repeat` on `Enter`/`Space`, toggles openable branches instead of returning `Open`, supports RTL `Left`/`Right` mirror, and implements 1.0s type-ahead (`TYPE_PAUSE`). `tree/view.rs` attaches double-click handler **only when `!openable`** so branch double-clicks toggle cleanly without activating. Includes indent guides (`guides_on_hover`), `file_tree` path compaction (`a/b/c`), and filter auto-expansion.

## 5. Special & Edge Cases

- **Cyclic / forward (`parent >= i`) / OOB parent indices**: Must never infinite-loop or index out of bounds.
- **Empty branch (`has_children == true`, 0 actual children)**: `Right` twice must NOT step into the next sibling (`nodes[next].parent == sel_node` guard required!).
- **Ancestor collapses while descendant is selected**: Hidden cursor breaks `Left`/`Right`/`Up`/`Down` unless selection moves up or hidden keyboard commands guard `vis_sel >= 0`.
- **Deep nesting / wide labels / 50k+ nodes**: Horizontal overflow and cached visibility matter at scale.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- O(N) preorder flattener safely guards `node.parent >= i`, cycles, and short `expanded` slices without crashing ([widgets_collections.odin](../../src/widgets_collections.odin)).
- Pre-applies twistie `"toggle"` clicks and branch double-click toggles via `Tree_View_Range` *before* `open_virtual_list` for 0-frame-lag re-flatten (`tree_virtualized_expand_collapse_chevron_and_keyboard`).
- `Right` checks `nodes[next_node].parent == sel_node` safely (won't jump into sibling after empty branch); `Left` collapses or jumps to visible parent.

### Concrete Bugs & Gaps
1. **Bug — Collapsed ancestor ghost `selected_node` breaks `Left` / `Right`**: When collapsing an ancestor preserves hidden `selected_node^` (`vis_sel == -1`), keyboard `Left`/`Right` guard `sel_node >= 0` instead of `vis_sel >= 0` — pressing `Right` can expand a *hidden* node off-screen while `Up`/`Down` reset to visible row `0`!
2. **Bug — Double-clicking a branch fires BOTH `toggled_node` AND `res.activated = true`**: `open_tree` toggles the branch on `row_resp.press_count >= 2`, then `open_virtual_list` reads the exact same `row_resp.pressed && press_count >= 2` and sets `res.activated = true` (and if expanding shifted visible rows, `open_virtual_list` checks `row_resp` at post-flatten row positions!).
3. **Bug — `Enter` / `Space` on a branch do NOT toggle expand/collapse**: `open_tree` never intercepts `Enter`/`Space`, passing straight through to `virtual_list` which emits `res.activated = true` (including on key-repeat and when `vis_sel == -1`).
4. **Performance — O(N) flattening allocates scratch slices every frame**: No dirty flag / cached `visible` projection (runs twice on every click/keyboard toggle).
5. **Preorder requirement & missing features**: Out-of-order nodes (`parent > i`) silently vanish; no `multi_selection` on `Tree_Config`; `scroll = {vertical = true}` hardcoded (no horizontal scroll for deep trees); no indent guides, type-ahead, filtering, RTL mirroring, or empty-selection `Left`/`Right -> 0`.
