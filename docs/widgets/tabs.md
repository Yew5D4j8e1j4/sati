# Tabs

## 1. Overview & Sati API

Horizontal peer-view switcher rendering tab buttons from `labels: []string` over a single integer index `selected: ^int`. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Tabs_Config :: struct {
	using box:      Box_Config,
	tab_height:     f32,
	color_selected: Color,
	disabled:       bool,
	scroll_overflow: bool,
	draw_label: proc(index: int, ink: RGBA, ctx: ^Context),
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

- The strip is one keyboard focus stop; child tabs handle pointer activation. The selected tab shows the strip’s keyboard-focus border.
- Left/Right wraps, and Home/End selects the first/last tab. An enabled strip clamps an out-of-range selection and reports the correction as a change.
- Set `scroll_overflow = true` on a width-constrained strip to allow horizontal scrolling and reveal newly selected tabs.
- Remaining gaps: manual activation, vertical/RTL navigation, and per-tab disabled states.
