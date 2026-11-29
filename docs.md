# Sati documentation

Sati is an immediate-mode Odin UI library. The application owns values and
submits widgets each frame; Sati handles layout, input, focus, and drawing.

## Contents

- [Build and run](#build-and-run)
- [Application loop and contexts](#application-loop-and-contexts)
- [Layout, IDs, and geometry](#layout-ids-and-geometry)
- [Grid and TilePane](#grid-and-tilepane)
- [Paint and themes](#paint-and-themes)
- [Fonts and text](#fonts-and-text)
- [Images and icons](#images-and-icons)
- [Input and focus](#input-and-focus)
- [Buttons, toggles, sliders, and progress](#buttons-toggles-sliders-and-progress)
- [Scrolling and split panes](#scrolling-and-split-panes)
- [Tabs, radio groups, and accordions](#tabs-radio-groups-and-accordions)
- [Lists and trees](#lists-and-trees)
- [Tables and multiple selection](#tables-and-multiple-selection)
- [Popups, dropdowns, menus, and tooltips](#popups-dropdowns-menus-and-tooltips)
- [Animation](#animation)
- [Limits and verification](#limits-and-verification)

## Build and run

From the repository root, with Odin, Nushell, and the SDL3, SDL3_ttf, and
SDL3_image libraries installed:

```sh
./build.nu                 # Build builds/sati
./build.nu run             # Build and launch the demo
./build.nu run --shaders   # Requires glslc; rebuild SPIR-V before launching
```

Odin embeds the compiled shaders. Rebuild them when editing the GLSL.
On Linux the script uses `lld` when available.

## Application loop and contexts

This is a complete example for an Odin package next to `sati/`. Run it from
the repository root so `assets/` resolves.

```odin
package main

import sati "../sati"
import SDL "vendor:sdl3"

main :: proc() {
    if sati.init({title = "Example", width = 720, height = 480}) != .None {return}
    defer sati.deinit()
    _, font_err := sati.load_font({path = "assets/NotoSans-Regular.ttf"})
    if font_err != .None {return}

    enabled := true
    for {
        event: SDL.Event
        for SDL.PollEvent(&event) {sati.feed_event(&event)}
        if !sati.frame_begin() {break}
        {
            sati.box({width = sati.grow(), padding = 16, layout_direction = .TopToBottom})
            sati.label("Hello, Sati")
            sati.checkbox("Enabled", &enabled, id = "enabled")
        }
        if !sati.frame_end() {break}
        free_all(context.temp_allocator)
    }
}
```

Feed events between frames. Submit the UI only after `frame_begin` succeeds,
and close every widget scope before `frame_end`. Keep selection, widget values,
and popup state outside the frame loop.

The example uses the default context. For separate state or headless layout,
pass the same `^sati.Context` to every call. Keep an initialized `Context` at
the same address until `deinit`:

```odin
ui: sati.Context
if sati.init({headless = true, layout_size = {400, 300}}, &ui) != .None {return}
defer sati.deinit(&ui)
if sati.frame_begin(&ui) {
    {sati.box({width = 100, height = 40}, "probe", &ui)}
    _ = sati.frame_end(&ui)
}
```

`Options` also controls the allocator and scratch budget, window flags, theme,
window visibility, and GPU preference (`.Default`, `.Integrated`, `.Discrete`).
Headless contexts run layout and input without opening a window or drawing.
Set `gamepad_navigation = true` to opt into controller input.

## Layout, IDs, and geometry

`box` opens a layout scope that closes at the end of its Odin block. Omitted
dimensions fit the contents; nonnegative numbers are fixed sizes. Use `fit`
or `grow` with optional bounds, `fixed` for an exact size, or `percent` for a
fraction of the parent. Sizes and pointer coordinates are in layout units.

```odin
{
    sati.box({width = sati.grow(), height = sati.fit(min = 80), padding = sati.all(12),
        child_gap = 8, layout_direction = .LeftToRight, child_alignment = {y = .Center}}, "tools")
    {sati.box({width = sati.fixed(40), height = 40}, sati.id_child("tools", "icon"))}
    sati.separator({axis = .Vertical, height = 40})
    sati.spacer(8, 0)
    {sati.box({width = sati.percent(0.5), height = 40}, "tools.details")}
}
if bounds, found := sati.bounds_get("tools"); found {
    _ = bounds.width
}
```

- Use a stable string ID, `id("name")`, or `id_child(parent, name, index)` for
  controls that repeat or move. A missing ID on a query inside a box targets
  the current element.
- `bounds_get` and `scroll_get` read the last completed layout. `viewport_get`
  gives the current viewport size. `clip` can clip either axis; `floating`
  uses Clay attachment points for out-of-flow placement.

```odin
{
    sati.box({width = 200, height = 80, clip = {horizontal = true, vertical = true}}, "anchor")
    {
        sati.box({width = 38, height = 20, color = {90, 120, 80, 255},
            floating = {attachTo = .Parent, clipTo = .AttachedParent, offset = {8, 8}}})
        sati.label("New")
    }
}
_ = sati.viewport_get()
```

## Grid and TilePane

**Grid** takes explicit track sizes and zero-based cell coordinates. Submit
cells in any order. A span includes the gaps between its tracks.

```odin
columns := [2]f32{100, 200}
rows := [2]f32{32, 40}
{
    grid: sati.Grid_Scope
    if sati.grid(&grid, {columns = columns[:], rows = rows[:], column_gap = 8, row_gap = 4}, "form") {
        {sati.grid_cell(&grid, 0, 0); sati.label("Status")}
        {sati.grid_cell(&grid, 0, 1); sati.label("Ready")}
        {
            sati.grid_cell(&grid, 1, 0, {column_span = 2})
            sati.button("Continue")
        }
    }
}
```

**TilePane** wraps equal-size tiles in submission order. Set a fixed pane
width for exact first-frame wrapping; flexible widths use measured bounds.
Grid and TilePane leave interaction to their children.

```odin
{
    tiles: sati.Tilepane_Scope
    sati.tilepane(&tiles, {width = 320, tile_width = 100, tile_height = 36, gap = 8}, "tiles")
    for title in ([4]string{"One", "Two", "Three", "Four"}) {
        sati.tile(&tiles)
        sati.button(title, {width = sati.grow(), height = sati.grow()})
    }
}
```

## Paint and themes

Colors are RGBA, with channels in `0..255`. Boxes accept a solid fill, a linear
gradient, borders, shadows, and a tint over their content. `gradient_linear`
accepts two colors or an angle and two to four solid stops. Use `borders` or
`shadows` to layer up to eight of each.

```odin
fill := sati.gradient_linear(f32(90),
    sati.Gradient_Stop{offset = 0, color = {35, 50, 65, 255}},
    sati.Gradient_Stop{offset = 1, color = {75, 105, 130, 255}},
)
{
    sati.box({width = 240, padding = 12, corner_radius = 8, color = fill,
        border = sati.borders({width = 1, color = {255, 255, 255, 60}},
            {width = 2, inset = -2, color = {30, 40, 50, 255}}),
        shadow = sati.shadows({offset = {0, 4}, blur = 12, color = {0, 0, 0, 120}}),
        overlay_color = {0, 0, 0, 20}}, "card")
    sati.text("Painted card", {color = {255, 255, 255, 255}})
}
```

The theme is context-local; Gruvbox has dark and light modes. `widgets_get`
returns mutable per-context defaults. Explicit widget overrides take
precedence; raw `box` and `text` do not use widget metrics.

```odin
sati.theme_set(sati.Theme_Mode.Light)
settings := sati.widgets_get()
settings^ = sati.WIDGETS_DEFAULT
settings.padding = 4
settings.motion = sati.INSTANT
palette := sati.theme_get()
{sati.box({width = 100, height = 30, color = palette.color_accent})}
```

## Fonts and text

Load fonts between frames. Supply exactly one of `Font_Options.path` or `data`;
keep any supplied bytes alive until the font is destroyed. The first loaded
face becomes the default. Register fallbacks on the same context; Sati uses
them for both measurement and drawing.

```odin
regular, err := sati.load_font({path = "assets/NotoSans-Regular.ttf"})
if err != .None {return}
_ = sati.set_default_font(regular)
symbols, symbols_err := sati.load_font({path = "assets/NotoSansSymbols2-UI-Subset.ttf"})
if symbols_err == .None {_ = sati.font_fallback_add(regular, symbols)}
_ = sati.default_font()
// When the face is no longer in use, between frames:
// _ = sati.destroy_font(symbols)
```

`label` uses widget font size; `text` defaults to 18 layout units. Both
accept `Text_Config`, including font, color, wrapping, alignment, line
height, and letter spacing. Neither registers a hit target.

```odin
{
    sati.box({width = 220, layout_direction = .TopToBottom})
    sati.label("Title", {font_size = 22})
    sati.text("Longer text wraps inside this box.", {font = sati.FONT_DEFAULT,
        wrap_mode = .Words, line_height = 20, alignment = .Left})
}
```

## Images and icons

`load_image` queues an asynchronous decode and upload. Live requests with
the same path and mipmap setting share a handle. Check `image_status`
(`.Invalid`, `.Loading`, `.Ready`, `.Failed`) and `image_size`; dimensions
are zero before the first successful upload. Release a handle with
`destroy_image` between frames.

```odin
photo := sati.load_image("assets/Graves.png")
if sati.image_status(photo) == .Ready {
    width, height := sati.image_size(photo)
    _ = width / height
}
sati.image(photo, {width = 160, height = 100, fit = .Cover, focus = {0.5, 0.5}}, "preview")
sati.icon(photo, {size = 24}, "thumbnail")
{sati.box({sizing = sati.image_sizing(photo, 160, 100), image = photo}, "raw-image")}
// When done, between frames: sati.destroy_image(photo)
```

`image` defaults to `.Contain`; `.Cover` crops and `.Stretch` fills the box.
Images and icons reserve layout space while loading and do not take focus.
Mipmaps default to on. Small single-level images (`mipmaps = false`) may
share an atlas; large or mipmapped images use standalone textures.

## Input and focus

Widgets handle their own input. For a custom control, register `focusable`
for keyboard and pointer input, or `pointer_target` for pointer input only.
Hit testing uses the completed layout, so submit each target consistently.

```odin
{
    sati.box({width = 100, height = 34}, "custom")
    sati.focusable()
    if sati.activated() || sati.key_pressed(.Right) {sati.label("Activated")}
    state := sati.interaction()
    if state.hovered {sati.label("Hovered")}
}
{
    sati.box({width = 50, height = 30}, "drag")
    sati.pointer_target()
    if sati.pointer_captured() {_ = sati.pointer_drag_delta()}
}
```

Use `focus_set(id)` after registering a target, `focus_get()` to query it,
and `focus_scope_begin` / `focus_scope_end` for a modal group. The individual
queries are `pointer_hovered`, `pointer_pressed`, `pointer_clicked`,
`pointer_held`, `pointer_captured`, `pointer_drag_delta`, `pointer_position`,
and `keyboard_focused`. `key_pressed` consumes a targeted navigation key.

## Buttons, toggles, sliders, and progress

Keep value variables in application state. A labeled button returns
activation; a content button opens a scope and uses `activated` for input.
Checkboxes, toggles, and sliders return whether they changed their values.

```odin
enabled, checked := true, false
volume: f32 = 50
if sati.button("Save", {disabled = !enabled}, "save") {
    // Save the current settings.
}
{
    sati.button({click_count = 2}, "custom-save")
    sati.label("Double-click")
    if sati.activated() {/* Save. */}
}
sati.checkbox("Checked", &checked, id = "checked")
sati.toggle("Enabled", &enabled, id = "enabled")
sati.slider(&volume, {min = 0, max = 100, step = 1, axis = .Horizontal}, "volume")
sati.progress(volume / 100, id = "volume-meter")
```

Buttons default to Enter on press and Space on release; set `activate_on`
to override. Disabled controls skip Tab and reject activation. Sliders support
dragging, arrows, Page Up/Down, and Home/End. Progress clamps to `0..1`.

## Scrolling and split panes

`scrollpane` clips its children and adds bars only for overflowing axes.
It scrolls vertically by default; `horizontal = true` adds horizontal
scrolling. Hiding bars does not disable wheel input.

Wheel scrolling picks a target for each axis. A pane that cannot scroll in
that direction lets its parent take the gesture. Once picked, the target
stays fixed until 180 ms pass without wheel input on that axis, even when
the pointer crosses another pane or the target reaches its edge.

```odin
{
    sati.scrollpane({width = 240, height = 120, horizontal = true}, "items")
    for _ in 0 ..< 20 {sati.label("Scrollable row")}
}
viewport := sati.id_child("items", "viewport")
info := sati.scroll_get(viewport)
if info.found && info.offset.y > 80 {sati.scroll_set({0, 80}, viewport)}
standalone_offset: f32
sati.scrollbar(&standalone_offset, 120, 480, {axis = .Vertical}, "standalone")
```

`scroll_offset` is the Clay child offset for custom clipped boxes.
`scroll_get` / `scroll_set` use positive scroll distances instead.

The split divider owns drag and keyboard input. Submit exactly two sections:

```odin
ratio: f32 = 0.4
{
    split: sati.Split_Scope
    sati.split_pane(&split, &ratio, {width = 400, height = 140, min_first = 60, min_second = 60}, "split")
    {sati.split_section(&split); sati.label("Left")}
    {sati.split_section(&split); sati.label("Right")}
}
```

## Tabs, radio groups, and accordions

Tabs and radio groups each have one Tab stop. Arrows move the selection;
Home/End select the first/last enabled item. `disabled_items` uses display
indices. Tabs reveal keyboard selection in a narrow strip.

```odin
choices := [2]string{"Basic", "Advanced"}
tab, mode, section := 0, 0, -1
{
    tabs: sati.Tabs_Scope
    sati.tabs(&tabs, len(choices), &tab, id = "tabs")
    for title, index in choices {
        if sati.tab_item(&tabs, index) {sati.label(title)}
    }
}
{
    radio: sati.Radio_Scope
    sati.radio_group(&radio, len(choices), &mode, id = "mode")
    for title, index in choices {
        sati.radio_item(&radio, index)
        sati.label(title)
    }
}
{
    accordion: sati.Accordion_Scope
    sati.accordion(&accordion, len(choices), &section, id = "sections")
    for title, index in choices {
        if sati.accordion_section(&accordion, index, title) {sati.label("Section content")}
    }
}
expanded := false
if sati.disclosure("Details", &expanded, id = "details") {sati.label("More information")}
```

An accordion opens one section (`-1` means none); a disclosure owns a single
boolean. Label-slice overloads remain available for tabs and radio groups.

## Lists and trees

`list` builds every row; `vlist` builds the viewport range plus nearby rows.
Both own keyboard selection and scroll-to-selection. Click selects; Enter,
Space, or double-click activates. Empty or all-disabled lists select `-1`.
Use ordinary Odin calls inside each `list_row`:

```odin
selected := 0
{
    view: sati.List_Scope
    result := sati.vlist(&view, 100_000, &selected, {height = 192, row_height = 24}, "large-list")
    for row in result.first ..< result.last {
        sati.list_row(&view, row)
        if row == selected {sati.label("Selected")} else {sati.label("Item")}
    }
}
```

For plain labels, `list(labels, &selected)` and `vlist(labels, &selected)`
draw the rows for you. Inline row ranges are half-open and submitted in
ascending order. Sati reserves the height of skipped rows.

Tree nodes form a flat slice; a root has parent `-1`, and a parent precedes
its children. Right expands or moves to a child; Left collapses or moves to
the parent. `tree_node_index` converts a display row to a source node index.

```odin
nodes := [3]sati.Tree_Node{{"Files", -1, false}, {"Notes", 0, false}, {"Pictures", -1, false}}
expanded := [3]bool{true, false, false}
selected := 0
{
    view: sati.Tree_Scope
    result := sati.tree(&view, nodes[:], &selected, expanded[:], {height = 160}, "tree")
    for row in result.first ..< result.last {
        sati.tree_row(&view, row)
        sati.label(nodes[sati.tree_node_index(&view, row)].label)
    }
}
```

For a large tree, pass a `Tree_Cache` with at least one entry per node in
`rows`, `disabled_rows`, and `entries`. Clear `valid` if you edit parents,
disabled flags, expansion flags, or backing storage in place.

## Tables and multiple selection

The table draws headers, clips and virtualizes rows, handles selection, and
reports sort requests. Define columns, then use `table_row` and call
`table_column` once per column, even when it returns false for zero width.
`order` maps display rows to source indices; `nil` uses source order. Update
it after the table block when `result.sorted` is true.

```odin
columns := [2]sati.Table_Column{{title = "Name", sortable = true}, {title = "Info"}}
names := [2]string{"Alpha", "Beta"}
order := [2]int{0, 1}
selected, sort_column := 0, -1
descending, sort_changed := false, false
{
    view: sati.Table_Scope
    result := sati.table(&view, len(names), &selected, &sort_column, &descending,
        {columns = columns[:], order = order[:], height = 180}, "table")
    sort_changed = result.sorted
    for row in result.first ..< result.last {
        sati.table_row(&view, row)
        source := sati.table_row_index(&view, row)
        if sati.table_column(&view) {sati.label(names[source])}
        if sati.table_column(&view) {sati.label("Read-only")}
    }
}
if sort_changed {
    order = descending ? [2]int{1, 0} : [2]int{0, 1}
}
```

Lists, trees, and tables can share the same selection model. `selected`
remains the cursor; `Multi_Selection.items` holds flags indexed by **source**
row or node. Ctrl/Cmd toggles and Shift selects a range in display order.
Reset `anchor` when replacing the source data.

```odin
labels := [3]string{"A", "B", "C"}
flags: [3]bool
multi := sati.Multi_Selection{items = flags[:]}
selected := 0
sati.list(labels[:], &selected, {multi = &multi, height = 120}, "multi")
```

Existing content-callback overloads remain available. Inline scopes are the
way to draw custom content without callbacks or user-data pointers.

## Popups, dropdowns, menus, and tooltips

Keep one `Popup_State` per popup. Sati owns placement, outside-click dismissal,
Tab trapping, and returning focus to the anchor. A dropdown commits on
activation and cancels on Escape; a menu returns `-1` until an action is chosen.

```odin
options := [2]string{"Small", "Large"}
commands := [2]sati.Menu_Item{{label = "Refresh"}, {label = "Delete", disabled = true}}
choice := 0
dropdown_state, menu_state, custom_state: sati.Popup_State
sati.dropdown(options[:], &choice, &dropdown_state, id = "choice")
action := sati.menu("Actions", commands[:], &menu_state, id = "actions")
if action == 0 {/* Refresh. */}
sati.tooltip("Sets the preview size.", "choice")

if sati.button("Options", id = "popup-anchor") {sati.popup_open(&custom_state, "popup-anchor")}
{
    if sati.popup(&custom_state) {
        sati.label("Custom content")
        if sati.button("Done", id = "popup-done") {sati.popup_close(&custom_state)}
    }
}
```

Submit a custom popup every frame while it is open. Tooltips do not take focus.

## Animation

Call `animate` during each frame with a target. Tracks are keyed by the call
site, element ID, and optional `salt`; use stable IDs or distinct salts in loops.
`from` supplies the first value. Durations and delays are in seconds.

```odin
open := true
amount := sati.animate(open, sati.spring(0.35, bounce = 0.18), id = "open", from = 0)
width := sati.animate(f32(120), sati.tween(0.2, .In_Out_Cubic), id = "width", from = 40)
{sati.box({width = width, height = f32(32) * clamp(amount, 0, 1), color = sati.theme_get().color_accent})}
_ = sati.animating()
```

`animate` accepts `f32`, `bool` (returns a `0..1` target), arrays of one to
four `f32`s, `Solid_Color`, and `Color` (including gradients). Springs can
overshoot, even for booleans. `animating` reports whether a sampled track
is moving or waiting for a delay.

## Limits and verification

| Resource | Default or control |
|---|---|
| Hit targets | 128 per context; `set_hit_targets` grows between frames |
| Clay layout elements | 8,192; set Clay's limit before first `init` with no current Clay context |
| Frame scratch | 2 MiB; `Options.scratch_bytes` |
| GPU quad instances | 2,048; `SATI_QUAD_INSTANCE_CAPACITY` at build time |
| Paint commands | 4,096; `SATI_PAINT_COMMAND_CAPACITY` at build time |
| Gradient text / overlays | `SATI_TEXT_PAINT_CAPACITY` / `SATI_OVERLAY_PAINT_CAPACITY` |
| Fonts / images | 16 live font faces; image storage starts at 128 and grows as needed |

For example, configure Clay before initialization, then reserve hit targets
on the initialized context if the layout contains that many interactive items:

```odin
CLAY.SetMaxElementCount(16_384) // import CLAY "../clay"; before any Clay context exists
if sati.init() != .None {return}
defer sati.deinit()
if !sati.set_hit_targets(10_000) {return}
```

```sh
odin build src -o:none -define:SATI_QUAD_INSTANCE_CAPACITY=4096 -out:builds/sati
odin test sati
python3 -B bench/stress/run_assertions.py
```

See [execution contracts](sati/contracts.md) for boundary cases, stress runs,
and opt-in GPU tests. [The widget demo](src/demo_widgets.odin) shows the
inline APIs together.
