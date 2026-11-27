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
- Tabs: one Tab stop, Left/Right wrap selection, Home/End jump. Clicking a tab
  selects it and keeps navigation owned by the group.
- Sliders: click/drag, arrow keys, Page Up/Down (ten steps), Home/End. Horizontal
  is the default; `axis = .Vertical` puts larger values at the top.
- `label` is non-interactive. `text` remains available for lower-level use.
- No text-input widgets are included.

## Scrolling

```odin
{
    sati.scroll_area({height = 240, child_gap = 8}, "results")
    // Draw content here. The widget clips it and supplies the scrollbar.
}
```

`scroll_area` closes at the end of the caller's scope, like `box`. It defaults
to vertical flow and vertical scrolling. `horizontal = true` enables horizontal
scrolling too. `bars = false` hides bars without disabling wheel scrolling.

Bars support thumb dragging, page clicks, arrows, Page Up/Down, and Home/End.
No-overflow bars are inactive and skipped by Tab. Standalone `scrollbar` takes a
positive offset pointer plus viewport and content lengths.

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
still be scrolled for inspection.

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
