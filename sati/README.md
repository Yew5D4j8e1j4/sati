# Widgets

All widgets are immediate-mode compositions of Sati's existing boxes, paint,
input, and animation APIs. Widget behavior lives in `widgets.odin`; the renderer
and application event loop do not need widget-specific cases.

The application owns values and selections. Widgets take pointers to those
values and return change/activation results. No persistent per-widget heap
state or application event callbacks are required. The optional virtual-list
label callback generates only visible rows. Each UI context has its own theme,
input, and layout; decoration uses the existing frame scratch allocator.

## Defaults and identity

After `init`, `widgets_get()` returns a mutable pointer to the context's
widget defaults. The pointer is valid until `deinit`.

```odin
settings := sati.widgets_get()
settings.padding = 0
settings.control_height = 36
settings.motion = sati.INSTANT
```

Fields you don't assign keep their current values. To reset all settings, assign
`sati.WIDGETS_DEFAULT` to `settings^`. Resolution is library defaults → context
settings → individual config. Explicit zero padding,
spacing, radius, and border width, or `INSTANT` motion, remain real overrides.
Button width, tab width, list width, viewport height, slider length, thumb size,
and widget font size are also configurable. Raw `box` and `text` do not inherit
widget settings. An effective row height of zero suppresses lists, trees, and tables.

Partial configs inherit widget defaults. Explicit transparency, zero radii,
left alignment, and `INSTANT` motion remain real overrides. Default colors come
from the current theme. Hover and keyboard focus feedback are instant; value
animation is optional.

Use stable IDs when widgets can move, repeat, or appear conditionally. Composite
widgets scope internal IDs under their root ID. Only interactive controls are
keyboard stops; labels and decoration are not.

```odin
sati.button("Save", {icon = save_icon, disabled = !can_save}, id = "save")
sati.label("Read-only themed text")
sati.checkbox("Mipmaps", &mipmaps, id = "mipmaps")
sati.toggle("Enabled", &enabled, {disabled = locked}, id = "enabled")
sati.tabs(tab_labels[:], &selected_tab, id = "tabs")
sati.slider(&volume, {min = 0, max = 100, step = 1}, id = "volume")
```

- Buttons, checkboxes, and switches: Enter activates on press; Space on release.
  Disabled controls dim, skip Tab, and reject activation.
- Enabled buttons use the pointer cursor. Split dividers and scrollbar tracks
  use an axis-specific resize cursor, which stays active during a drag.
- Tabs: one Tab stop, Left/Right wrap selection, Home/End jump. Clicking a tab
  selects it and keeps navigation owned by the group. If the tabs do not fit,
  use a horizontal wheel or trackpad gesture; keyboard navigation automatically
  scrolls the selected tab into view.
- Tabs, radio groups, accordions, and dropdowns accept `disabled_items: []bool`
  indexed by label. Missing flags mean enabled. Selection controls skip
  disabled entries and report `-1` if none are enabled. Disabling the open
  accordion section closes it.
- Sliders: click/drag, arrow keys, Page Up/Down (ten steps), Home/End. Horizontal
  is the default; `axis = .Vertical` puts larger values at the top.
- `label` is non-interactive. `text` remains available for lower-level use.
- No text-input widgets are included.

## Scrolling

```odin
{
    sati.scrollpane({height = 240, child_gap = 8}, "results")
    // Draw content here. The widget clips it and supplies the scrollbar.
}
```

`scrollpane` closes at the end of the caller's scope, like `box`. It defaults
to vertical flow and vertical scrolling. `horizontal = true` enables horizontal
scrolling too. `bars = false` hides both bars without disabling wheel scrolling.
Use `horizontal_bar = false` or `vertical_bar = false` to hide just one; those
per-axis settings override `bars`. A bar is only drawn when its axis is scrollable.

Bars support thumb dragging, page clicks, arrows, Page Up/Down, and Home/End.
Scrollpanes only lay out bars for overflowing axes. Standalone `scrollbar`
takes a positive offset pointer plus viewport and content lengths; it is
disabled when its supplied content fits.

Bounds and scroll extents come from the previous completed layout, so bar
geometry settles on the next frame after content or viewport size changes.
Offsets are clamped to valid extents. Standard Clay wheel routing handles nested
containers.

## Lists

```odin
result := sati.list(names[:], &selected, {height = 200}, "names")
if result.changed { /* selection changed */ }
if result.activated { /* open the selected item */ }

result = sati.vlist(names[:], &selected, {height = 200}, "large-list")
```

Lists use one keyboard stop, Up/Down, Page Up/Down, Home/End, and automatic
scroll-to-selection. Enter/Space or a row double-click reports activation.
Single clicks select. An empty list sets selection to `-1`; nonempty selections
are clamped. Disabled lists reject selection/activation; their contents can
still be scrolled for inspection. `List_Config.disabled_items` is an optional
`[]bool` of per-row flags; keyboard navigation skips disabled rows, pointer
activation ignores them, and a disabled selection is resolved to the next
enabled row. All-disabled lists use a disabled keyboard stop.

`list` builds all rows; `vlist` builds only the visible range plus one overscan
row per edge. Rows have a fixed height (default 32), with spacers preserving the
full scroll extent. `List_Result.first/last` report the built half-open range.
Padding and gaps belong to the outer list; rows use a uniform internal pitch.

For generated data, avoid allocating an entire label array:

```odin
row_label :: proc(index: int, data: rawptr) -> string {
    return fmt.tprintf("Row %d", index)
}

result := sati.vlist(100_000, &selected, row_label, id = "generated")
```

The callback is synchronous and is called only for built rows. Strings need
only remain valid until the frame ends. Ordinary lists consume a hit-test slot
per row; use `vlist` for lists that could exceed the shared focus/hit capacity.

For custom row content, provide `List_Config.draw_row` and optional `row_data`.
`Tabs_Config.draw_item` and `Radio_Config.draw_item` work the same way. The
callback receives `(index, data, ui)` and draws inside the widget-owned hit
target. It does not need to register focus or process input.

### Multiple selection

Lists, virtual lists, trees, and tables are single-select unless their config
sets `multi = &selection`. Supply a `sati.Multi_Selection` with one `items`
boolean per source row or node; the widget still uses `selected` as its keyboard
cursor. Plain clicks and navigation replace the set, Ctrl/Cmd-click toggles an
item, and Shift-click or Shift navigation selects a range, skipping disabled
items. Ctrl/Cmd+Shift-click adds a range to the set. Ranges follow the order on
screen, but flags and the anchor use source indices, so sorting does not move
the flags. Reset `anchor` to `nil` when replacing the underlying data.

## Selection, progress, and disclosure

```odin
sati.radio_group(options[:], &selected_mode, id = "mode")
sati.progress(download_fraction, id = "download")
if sati.disclosure("Advanced", &expanded, id = "advanced") {
    // Ordinary child widgets.
}
sati.accordion(section_labels[:], &open_section, draw_section, id = "sections")
```

Radio groups use one Tab stop and arrow/Home/End navigation. Progress is
non-interactive and clamps to 0..1. Disclosure headers activate like buttons;
accordions keep one section open (`-1` means none). Content callbacks compose
ordinary widgets.

## Popups, dropdowns, menus, and tooltips

Keep a `Popup_State` per popup in application state. Open/selection state is
explicit; placement, backdrop capture, Tab trapping, dismissal, and focus
restoration are library behavior.

```odin
sati.dropdown(options[:], &selected, &choice_popup, id = "choice")
command := sati.menu("Actions", commands[:], &actions_popup, id = "actions")
// commands is []sati.Menu_Item; items can be disabled.

sati.tooltip("Available from hover or keyboard focus.", "choice")
```

Dropdown arrows change the pending choice; Enter/Space or a row click commits
it. Escape cancels. Menus skip disabled items. Outside presses dismiss without
activating the control underneath. Tab stays within the open popup, and closing
restores focus to its trigger if that trigger still exists. Popup placement
flips above the anchor when needed and clamps to the window.

For custom content, call `popup_open(&state, anchor_id)` and compose:

```odin
{
    if sati.popup(&state) {
        // Buttons and other ordinary widgets.
    }
}
```

The popup's layout scope closes at the caller's scope boundary; its open state
persists. Use `popup_close` to dismiss it programmatically. Keep drawing the popup each frame while open. Anchors and
popup bounds use the last completed layout. Tooltips are non-interactive
floating surfaces and never take focus.

Keyboard Tab navigation reveals controls in their enclosing scrollpanes.
Removing a focused or captured control cancels its stale interaction state.

## Layout helpers, images, trees, and tables

```odin
sati.spacer(8, 0)                         // Empty layout space.
sati.separator({axis = .Vertical})        // Themed line.
sati.image(handle, {width = 96, height = 96}, id = "cover") // Contain by default.
sati.icon(handle, {size = 32}, id = "icon")
if sati.split_pane(&ratio, draw_pane, nil, {min_first = 60}, "split") {
    // The ratio changed.
}
```

`image` and `icon` are non-interactive and use ordinary image boxes. `image`
defaults to `.Contain`; `.Cover` and `.Stretch` are available. They return the
image status and reserve space while loading. `split_pane` owns the divider's
hit target; the callback receives pane index 0 or 1, and minimum sizes keep
both panes usable. Only one divider is a keyboard stop.

Tree nodes are a flat slice:

```odin
nodes := []sati.Tree_Node{
    {"Documents", -1, false}, {"Notes", 0, false}, {"Pictures", -1, false},
}
expanded := []bool{true, false, false}
result := sati.tree(nodes, &selected, expanded, id = "files")
```

Parents must precede their children. Right expands or steps into children;
Left collapses or goes to the parent. Up/Down, Page Up/Down, and Home/End
navigate visible nodes. One Tab stop covers the whole tree. The tree builds
only the viewport range plus one overscan row per edge. `result.visible`
counts all expanded rows; `result.first/last` report the built range in that
order. Set `Tree_Node.disabled` to skip a node during navigation and reject
pointer activation. `Tree_Config.draw_row` renders custom node content.

Tables own headers, scrolling, selection, and virtualization:

```odin
columns := []sati.Table_Column{{title = "Name", sortable = true}, {title = "Info"}}
result := sati.table(row_count, &selected, &sort_column, &descending, {
    columns = columns, compare = compare_rows, data = &rows, draw_cell = draw_cell,
}, id = "data")
```

`compare(a, b, column, data) -> int` returns negative when `a` sorts before
`b`; ties fall back to original order. Clicking a sortable header toggles
ascending/descending and reports `result.sorted`. `draw_cell(row, col, data,
ui)` composes ordinary widgets inside each cell. Selection and sort state stay
in application variables. Row virtualization reports `result.first/last`.
`Table_Config.disabled_items` is an optional `[]bool` indexed by original row
index; disabled rows are skipped by keyboard and pointer selection while
headers stay sortable.

Unsorted tables use source row indices directly. For stable data, pass an optional
`sort_cache = &cache` to reuse sorted indices between frames. Keep one
`Table_Sort_Cache` per table and set `cache.order` to a caller-owned slice with
room for `row_count` indices. Set `cache.valid = false` after editing sort keys
in place or replacing the buffer. Without a cache, sorting reads current data
on every frame.

## Font fallback

Load fallback faces on the same context and register them between frames:

```odin
symbols, err := sati.load_font({path = "assets/NotoSansSymbols2-UI-Subset.ttf"})
if err == .None {
    _ = sati.font_fallback_add(sati.FONT_DEFAULT, symbols)
}
```

SDL_ttf tries the registered faces in order for missing glyphs, using the
same fallback for measurement and drawing. `FONT_DEFAULT` refers to the
current default face at registration time. No system fonts are loaded
implicitly. The demo defaults to [JetBrainsMono Nerd Font](../assets/JetBrainsMonoNerdFont-LICENSE.txt)
and falls back to Noto Sans, then to a [UI-symbol subset of Noto Sans Symbols 2](../assets/NotoSansSymbols2-LICENSE.txt).
