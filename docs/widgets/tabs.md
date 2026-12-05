# Tabs

## 1. Overview & Sati API

Horizontal peer-view switcher rendering tab buttons from `labels: []string` over a single integer index `selected: ^int`. Implemented in [widgets_controls.odin](../../src/widgets_controls.odin).

```odin
Tabs_Config :: struct {
	using box:      Box_Config,
	tab_height:     f32,
	color_selected: Color,
	disabled:       bool,
}

DEFAULT_TABS :: Tabs_Config{
	box = {
		child_gap        = 6,
		layout_direction = .LeftToRight,
		alignment        = {y = .Center},
	},
	tab_height = 28,
}

tabs :: proc(
	selected: ^int,
	labels: []string,
	config: Tabs_Config = DEFAULT_TABS,
	id: ID = {},
	ctx: ^Context = nil,
) -> bool
```

Returns `changed: bool` when `selected^` updates.

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Active
    Active --> Active : "Click tab / Left or Right arrow -> update selected^ (changed=true)"
    state "Focus Model (Standard ARIA Roving Tabindex)" as Focus {
        Unfocused --> FocusedStrip : "Tab enters tablist ONCE (focuses active tab)"
        FocusedStrip --> FocusedStrip : "Left / Right / Home / End navigate enabled tabs"
        FocusedStrip --> Unfocused : "Tab leaves entire tablist to panel / next control"
    }
```

## 3. Standard Expected Control Flow & Control Paths

### Roving Tabindex Focus Paths (W3C ARIA APG Tabs)
- **Single Tab stop**: The tablist occupies **one** Tab stop total regardless of tab count; `Tab` enters on the active tab (or first enabled tab) and the next `Tab` moves directly out to page content / next control.
- **Navigation keys**: `Left`/`Right` (horizontal, RTL-mirrored) or `Up`/`Down` (vertical) move among enabled tabs; `Home`/`End` jump to first/last enabled tab. Standard ARIA wraps cleanly at ends (desktop tabbars optionally clamp).
- **Automatic vs manual activation**: Automatic selects immediately on arrow navigation; manual moves focus highlight and requires `Enter`/`Space` to switch heavy views.
- **Focus indicator**: Active/focused tab renders a visible focus ring without being masked by selected tab border styling.

### Pointer & Overflow Paths
- **Click**: Selects clicked enabled tab (`set_focus(tablist, visible = false)`), returning `changed = true` only if selection actually switched.
- **Overflow**: Wide tab strips shrink to `min_width` or scroll horizontally (`scroll_into_view` on keyboard select), optional close button excluded from Tab order.

## 4. Reference Implementation Patterns

- **rune-kit** (`rune-kit/src/shell/tab_strip.rs`, `tab_strip/tab.rs`, `rune/src/runtime/input/focus.rs`):
  - `.role("tablist").focus_group()` collapses child `.role("tab").focusable(!editing).focus_selected(at.active)` items into **one** Tab stop (entering on active item). Wraps on `Left`/`Right` + `Home`/`End` + type-select, activates automatically (`follows = true`), scrolls active tab into view (`ShrinkThenScroll`), and omits close buttons from Tab order by default.
  - Horizontal tabs default `select_on_drag_start = true` (press); vertical use `false` (release) to permit reorder drags without switching view.

## 5. Special & Edge Cases

- **`len(labels) == 0` or `selected == nil`**: Render nothing, occupy zero Tab stops, return `false`.
- **Out-of-range `selected^` (`< 0` or `>= len(labels)`)**: Pressing `Left` when `selected^ == 5` (with `len == 3`) must jump/clamp into `[0, len-1]`, not decrement `5 -> 4`!
- **All tabs disabled**: Strip skipped from Tab order.
- **Tab removed while active/focused**: Clamp index and fall back focus cleanly.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Guards `selected == nil || len(labels) == 0` ([widgets_controls.odin](../../src/widgets_controls.odin)).
- Highlights active tab with `color_selected` + `color_selected_border`; click sets `visible = false` focus on `tabs_id` and updates `selected^`.
- Supports `Left`/`Right` switching when `focus.id == tabs_id`.

### Concrete Bugs & Gaps
1. **Bug — Single Tab stop is BROKEN (`tabs` steals N+1 Tab stops & breaks arrow keys)**: Child `button()` calls set `bcfg.keep_focus = true` *without* `bcfg.pointer_only = true` (unlike `radio_group`), so `Tab` visits `tabs_id` AND every individual tab button! Once Tab advances onto child tab `[0]`, `focus.id != tabs_id`, completely breaking `Left`/`Right` arrow navigation.
2. **Bug — Missing focus indicator on `tabs_id` & custom border hides ring on active button**: `_ = interact(tabs_id, ...)` discards response (no focus ring when `tabs_id` holds focus), and `bcfg.border` on selected child suppresses `button()`'s built-in focus ring.
3. **Bug — Out-of-range index arithmetic**: If `selected^ == 5` when `len == 3`, pressing `Left` (`selected^ > 0`) sets `selected^ = 4` (still out of bounds); if `selected^ == -3`, pressing `Right` sets `-2`.
4. **Missing standard features**: No wrapping option, no `Home`/`End`, no manual activation mode, hardcoded `.LeftToRight` orientation (cannot configure vertical tabs), no per-tab `disabled` state, and no overflow scrolling/reveal.
