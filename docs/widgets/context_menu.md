# Context Menu

## 1. Overview & Sati API

Floating action menu opened on right-press (`secondary_pressed`) on `target: ID`, supporting keyboard navigation, disabled items, separators, shortcut hint labels, and outside-click/`Escape` dismissal. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Menu_Item :: struct {
	label:     string,
	shortcut:  string,
	disabled:  bool,
	separator: bool,
}

Context_Menu_Config :: struct {
	width:       f32,
	item_height: f32,
	z_index:     i16,
}

DEFAULT_CONTEXT_MENU :: Context_Menu_Config{
	width       = 180,
	item_height = 26,
	z_index     = 220,
}

context_menu :: proc(
	target: ID,
	items: []Menu_Item,
	config: Context_Menu_Config = DEFAULT_CONTEXT_MENU,
	id: ID = {},
	ctx: ^Context = nil,
) -> (clicked_index: int, clicked: bool)
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open : "target.secondary_pressed / Shift+F10 or Menu key"
    Open --> Open : "Down/Up/Home/End skip disabled/separators / pointer move syncs active"
    Open --> Closed : "Click or Enter/Space on enabled item -> return (idx, true)"
    Open --> Closed : "Left or Right click outside / Escape -> return (-1, false)"
```

## 3. Standard Expected Control Flow & Control Paths

### Opening & Viewport Positioning Paths
- **Pointer trigger**: Right-press (`secondary_pressed`, which enables press-drag-release menu selection like macOS/GTK) or right-release (`secondary_clicked`, Windows/web). Keyboard `Shift+F10` / `Menu` key opens anchored to focused element.
- **Anchor at 0×0 cursor point with overflow flip**: Menu flips cleanly to the **left/above** the cursor near viewport right/bottom edges rather than sliding directly *underneath* the cursor (preventing accidental item hover or release-activation on open!).

### Mouse vs Keyboard Unified Highlight & Navigation
- **`Down` / `Up` / `Home` / `End`**: Wrap around items skipping `separator` and `disabled` rows; typeahead prefix jump; `Right`/`Left` for submenus.
- **Mouse move vs stationary pointer (CRITICAL)**: Pointer hover updates `active_index` **only when pointer moved** (delta `!= 0` or entered a different item), and moving off enabled rows clears hover highlight (`active_index = -1`). A stationary cursor resting over an item must **never** overwrite arrow-key navigation!

### Activation & Dismissal Paths
- Clicking or pressing `Enter`/`Space` (non-repeat) on an enabled item returns `(idx, true)` and closes immediately (no 1-frame linger). Clicking a `disabled` item or `separator` does nothing and leaves the menu open.
- Left **or right** clicks outside the menu dismiss it (or right-click outside reopens at the new cursor position cleanly).

## 4. Reference Implementation Patterns

- **rune-kit / rune** (`rune-kit/src/menu.rs`, `rune/src/runtime/input/{secondary.rs,hover.rs,focus.rs}`):
  - `context_menu` anchors to a `0×0` box at `(x, y)` using `anchored_fit` (flips cleanly left/above cursor and scrolls if taller than viewport). `apply_hovered` fires `HoverFocus` strictly on hover *path change* (stationary pointer never steals keyboard focus!) and clears highlight on item leave. Separators/disabled items have `focusable(false)`.
- **egui** (`egui/src/containers/menu.rs`, `popup.rs`):
  - Opens at `PopupAnchor::PointerFixed` (0×0 rect at cursor so it flips cleanly around cursor). `MenuState::handle_keyboard` sets `ignore_hover = true` until `pointer.delta() != 0 || any_click()`, solving stationary-mouse vs arrow fighting cleanly, plus diagonal ray grace (`is_moving_towards_rect`) for submenus.

## 5. Special & Edge Cases

- **Stationary mouse sitting over item 0 while pressing `Down` arrow**: Arrow nav MUST stay on item 1 instead of snapping back to item 0!
- **Right-clicking near bottom-right corner of window**: Menu must flip left/above `(x, y)`, not slide right under the pointer.
- **Empty `items` or all items disabled/separators**: Must never infinite-loop or activate `-1`; empty slice shouldn't open an empty 8×8 frame.
- **Right-click elsewhere while menu open**: Dismisses cleanly (or re-anchors cleanly).
- **Tall menu exceeding viewport height**: Needs scrollable inner list.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Opens on `target` `secondary_pressed` at pointer coords; immediately returns early on backdrop click / Escape (`dropdown_and_context_menu_open_select_escape_and_clamp`).
- `menu_step_enabled` wraps modulo length and skips `separator` and `disabled` rows cleanly (safely returning `-1` if none enabled).
- Clicking disabled items or separators keeps the menu open cleanly.

### Concrete Bugs & Gaps
1. **Critical Bug — Stationary pointer completely breaks arrow-key navigation**: Inside the item loop, `if iresp.hovered { if !item.disabled { cm.active_index = idx } }` executes unconditionally every frame (even when the pointer hasn't moved!). Resting the cursor over item 0 causes every `Down` press to snap right back from `1` to `0` on the very same frame.
2. **Bug — Slides directly under cursor near viewport edges**: Uses `anchor = .Viewport, offset = cm.position, clamp_to_viewport = true` without a cursor-point `.Element` anchor or `flip_on_overflow`, sliding the menu directly beneath the cursor near right/bottom edges.
3. **Bug — Opens on right-PRESS without right-drag-release, and ignores right-click outside**: Triggered on `secondary_pressed`, but items only respond to left `activated`; backdrop only listens to left `activated` so right-clicking elsewhere does nothing.
4. **Bug — State & panel IDs ignore caller `id` parameter**: Both `Context_Menu_State` and `"__menu_panel"` key strictly on `target_id.id` (cannot attach multiple distinct context menus or distinct IDs cleanly).
5. **Bug — 1-frame linger on item activation & empty `items` opens blank box**: Activating via Enter or click sets `cm.open = false` mid-panel and finishes building the panel for that frame; empty `len(items) == 0` still renders a padded box.
6. **Missing standard features**: No `Shift+F10`/`Menu` keyboard trigger, no `Home`/`End`/typeahead, no hover-leave highlight clear, no scroll container for tall menus, and no submenus/icons/checked items. Disabled `.Not_Allowed` cursor is unreachable.
