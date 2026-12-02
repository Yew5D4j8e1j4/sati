# Declaration index

[API reference](README.md)

Application-facing declarations, grouped by task. Procedure bodies are omitted. The index lists callable overloads under their public names. Scope and popup structs are shown without their implementation fields. Use the linked source for full definitions.

Run `odin doc sati -in-source-order` from the repository root to inspect the current compiler output.

## Sections

- [Contexts and frames](#contexts-and-frames)
- [Geometry and sizing](#geometry-and-sizing)
- [Input](#input)
- [Widget controls and text entry](#widget-controls-and-text-entry)
- [Widget scopes and collections](#widget-scopes-and-collections)
- [Layout widgets](#layout-widgets)
- [Overlays](#overlays)
- [Box, color and text](#box-color-and-text)
- [Paths and triangles](#paths-and-triangles)
- [Themes](#themes)
- [Fonts](#fonts)
- [Image resources](#image-resources)
- [Image widgets](#image-widgets)
- [Motion](#motion)

## Contexts and frames

[Source](../../sati/app.odin)

```odin
Context :: struct {...}
GPU_Preference :: enum {Default, Integrated, Discrete}
Options :: struct {
    title: cstring,
    width: i32,
    height: i32,
    window_flags: SDL.WindowFlags,
    allocator: mem.Allocator,
    scratch_bytes: u32,
    fps: i32,
    headless: bool,
    gamepad_navigation: bool,
    layout_size: CLAY.Dimensions,
    theme: Theme_Name,
    theme_mode: Theme_Mode,
    gpu: GPU_Preference,
    vulkan_driver: cstring,
    vulkan_driver_filter: cstring,
    show_before_first_frame: bool,
}
Error :: enum {
    None,
    Invalid_Options,
    Out_Of_Memory,
    SDL_Init,
    Window_Create,
    Window_Size,
    Font_Init,
    Font_Load,
    Font_Table_Full,
    Font_Not_Loaded,
    Layout_Init,
    Renderer_Init,
    Already_Initialized,
}
init :: proc(options: Options = {}, ui: ^Context = nil) -> Error
deinit :: proc(ui: ^Context = nil)
window_id_get :: proc(ui: ^Context = nil) -> SDL.WindowID
window_should_close :: proc(ui: ^Context = nil) -> bool
window_close_request :: proc(ui: ^Context = nil)
window_title_set :: proc(title: cstring, ui: ^Context = nil) -> bool
window_size_get :: proc(ui: ^Context = nil) -> (size: [2]i32, ok: bool)
window_size_set :: proc(size: [2]i32, ui: ^Context = nil) -> bool
window_position_get :: proc(ui: ^Context = nil) -> (position: [2]i32, ok: bool)
window_position_set :: proc(position: [2]i32, ui: ^Context = nil) -> bool
window_show :: proc(ui: ^Context = nil) -> bool
window_hide :: proc(ui: ^Context = nil) -> bool
window_raise :: proc(ui: ^Context = nil) -> bool
window_maximize :: proc(ui: ^Context = nil) -> bool
window_minimize :: proc(ui: ^Context = nil) -> bool
window_restore :: proc(ui: ^Context = nil) -> bool
frame_request :: proc(ui: ^Context = nil)
set_fps :: proc(fps: i32, ui: ^Context = nil) -> bool
frame_begin :: proc(ui: ^Context = nil) -> bool
frame_end :: proc(ui: ^Context = nil) -> bool
```

## Geometry and sizing

[Source](../../sati/layout.odin)

```odin
Padding :: CLAY.Padding
Corner_Radius :: CLAY.CornerRadius
Clay_Border_Width :: CLAY.BorderWidth
Uniform_Value :: distinct f64
Edge_Value :: union ($T: typeid) {T, int, f32, Uniform_Value}
all :: proc{all_uniform, all_u16, all_f32}
padding_all :: CLAY.PaddingAll
corner_radius_all :: CLAY.CornerRadiusAll
clay_border_width_all :: CLAY.BorderAll
Sizing_Axis :: union {CLAY.SizingAxis, int, f32}
Sizing :: struct {width, height: Sizing_Axis}
Child_Alignment :: struct {x: Maybe(CLAY.LayoutAlignmentX), y: Maybe(CLAY.LayoutAlignmentY)}
fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis
grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis
fixed :: proc(size: f32) -> Sizing_Axis
percent :: proc(fraction: f32) -> Sizing_Axis
Bounds :: CLAY.BoundingBox
bounds_get :: proc(id: ID = {}, ui: ^Context = nil) -> (Bounds, bool)
id_child :: proc(parent: ID, name: string, index: u32 = 0, ui: ^Context = nil) -> CLAY.ElementId
Scroll_Info :: struct {offset: [2]f32, viewport: [2]f32, content: [2]f32, found: bool}
scroll_get :: proc(id: ID = {}, ui: ^Context = nil) -> Scroll_Info
scroll_set :: proc(offset: [2]f32, id: ID = {}, ui: ^Context = nil)
viewport_get :: proc(ui: ^Context = nil) -> [2]f32
```

## Input

[Source](../../sati/input.odin)

```odin
feed_event :: proc(event: ^SDL.Event, ui: ^Context = nil)
Shortcut_Key :: SDL.Keycode
Shortcut_Modifier :: enum {Primary, Shift, Control, Alt, Super}
Shortcut_Modifiers :: bit_set[Shortcut_Modifier]
Shortcut :: struct {key: Shortcut_Key, modifiers: Shortcut_Modifiers}
Shortcut_Config :: struct {scope: ID, repeat: bool, allow_modal: bool}
shortcut_pressed :: proc(shortcut: Shortcut, config: Shortcut_Config = {}, ui: ^Context = nil) -> bool
Key :: enum {Left, Right, Up, Down, Home, End, Page_Up, Page_Down, Escape}
key_pressed :: proc(key: Key, id: ID = {}, ui: ^Context = nil) -> bool
focus_set :: proc(id: ID, visible := true, ui: ^Context = nil)
pointer_position :: proc(ui: ^Context = nil) -> [2]f32
Focus_Scope :: struct {...}
focus_scope_begin :: proc(id: ID, ui: ^Context = nil) -> Focus_Scope
focus_scope_end :: proc(scope: Focus_Scope, ui: ^Context = nil)
focus_get :: proc(ui: ^Context = nil) -> ID
Activation_Trigger :: enum u8 {Default, Press, Release}
Keyboard_Policy :: enum {Default, Read_Only, Editable, Password, Masked}
Direction_Key_Ownership :: enum {Keyboard_Vertical, Gamepad}
Direction_Keys :: bit_set[Direction_Key_Ownership]
Interaction_Config :: struct {
    activate_on: Activation_Trigger,
    click_count: u8,
    keep_focus: bool,
    keyboard: Keyboard_Policy,
    disabled: bool,
    pointer_only: bool,
    cursor: Cursor_Style,
    touch_drag: bool,
    direction_keys: Direction_Keys,
    selection_keys: bool,
}
interact :: proc(id: ID = {}, config: Interaction_Config = {}, ui: ^Context = nil) -> Response
Cursor_Style :: enum {Default, Pointer, Resize_Horizontal, Resize_Vertical, Text, Crosshair, Move, Not_Allowed}
set_cursor :: proc(style: Cursor_Style, ui: ^Context = nil)
cursor_image_set :: proc(surface: ^SDL.Surface, hotspot: [2]i32 = {}, ui: ^Context = nil) -> bool
Response :: struct {hovered, pressed, held, clicked, focused, captured: bool, press_count, click_count: u8}
activated :: proc(id: ID = {}, ui: ^Context = nil) -> bool
pointer_drag_delta :: proc(id: ID = {}, ui: ^Context = nil) -> [2]f32
drag_source :: proc(kind: u64, payload: []u8, id: ID = {}, ui: ^Context = nil) -> bool
drag_active :: proc(ui: ^Context = nil) -> bool
drag_transfer :: proc(source, destination: ^Context, position: [2]f32) -> bool
Drop_Result :: struct {
    hovered, dropped: bool,
    source: CLAY.ElementId,
    source_window: SDL.WindowID,
    payload: []u8,
    position: [2]f32,
}
drop_target :: proc(kind: u64, id: ID = {}, ui: ^Context = nil) -> Drop_Result
External_Drop_Kind :: enum {Begin, Position, File, Text, Complete}
External_Drop :: struct {kind: External_Drop_Kind, position: [2]f32, text: string}
external_drop_next :: proc(ui: ^Context = nil) -> (External_Drop, bool)
```

## Widget controls and text entry

[Source](../../sati/widgets.odin)

```odin
Widget_Settings :: struct {
    spacing, padding, button_padding, choice_gap: u16,
    choice_height, checkbox_size, radio_size, radio_dot: f32,
    switch_width, switch_height, switch_thumb: f32,
    switch_inset: u16,
    control_height, button_width, row_height, tab_width, content_width, popup_min_width: f32,
    tree_row_height, tree_indent, tree_disclosure_width, table_header_height: f32,
    corner_radius, border_width, focus_width, icon_size: f32,
    scrollbar_width, scrollbar_thumb_width, scrollbar_min_thumb, slider_length, viewport_height: f32,
    slider_hit_size, slider_thumb_length, slider_thumb_width: f32,
    scrollbar_gap: u16,
    slider_padding: u16,
    slider_track_width, slider_step_fraction: f32,
    slider_page_steps: u16,
    scrollbar_step: f32,
    splitter_width, splitter_step, splitter_page_step: f32,
    tab_indicator_height, tab_page_button_size, document_tab_height, segment_height: f32,
    segment_padding, segment_gap: u16,
    font_size, button_font_size: u16,
    button_font: Font,
    motion: Motion,
}
WIDGETS_DEFAULT :: Widget_Settings{...}
widgets_get :: proc(ui: ^Context = nil) -> ^Widget_Settings
Control_Colors :: struct {
    color_hovered: Color,
    color_pressed: Color,
    color_focused: Color,
    color_focus_border: Color,
}
Button_Variant :: enum {Default, Primary, Ghost, Destructive}
Button_Config :: struct {
    variant: Button_Variant,
    selected: Maybe(bool),
    using box: Box_Config,
    icon: Image_Handle,
    icon_size: Maybe(f32),
    loading: bool,
    using interaction: Interaction_Config,
    using colors: Control_Colors,
    motion: Maybe(Motion),
}
button :: proc(
    label: string,
    config: Button_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    label_style: Text_Config = {},
) -> bool
button :: proc(config: Button_Config = {}, id: ID = {}, ui: ^Context = nil,) -> ^Context
label :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil)
link :: proc(label: string, url: cstring = nil, id: ID = {}, ui: ^Context = nil, disabled := false) -> bool
Toggle_Config :: struct {disabled: bool, color: Color, label_style: Text_Config}
Check_State :: enum {Unchecked, Checked, Mixed}
checkbox :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool
checkbox :: proc(label: string, checked: ^bool, element: ID, ui: ^Context = nil) -> bool
checkbox :: proc(
    label: string,
    checked: ^Check_State,
    config: Toggle_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
toggle :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool
toggle_group :: proc(
    labels: []string,
    selected: []bool,
    single := false,
    config: Button_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
Axis :: enum {Horizontal, Vertical}
Slider_Mapping :: enum {Linear, Logarithmic}
Slider_Result :: struct {changed, captured, released: bool}
Slider_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    min, max, step: Maybe(f32),
    axis: Axis,
    mapping: Slider_Mapping,
    right_to_left, disabled: bool,
    color_track, color_fill, color_thumb: Color,
}
slider :: proc(value: ^f32, config: Slider_Config = {}, id: ID = {}, ui: ^Context = nil) -> bool
slider_response :: proc(value: ^f32, config: Slider_Config = {}, id: ID = {}, ui: ^Context = nil) -> Slider_Result
range_slider :: proc(values: ^[2]f32, config: Slider_Config = {}, id: ID = {}, ui: ^Context = nil) -> Slider_Result
Progress_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    color_fill: Color,
    motion: Motion,
    indeterminate: bool,
}
progress :: proc(value: f32, config: Progress_Config = {}, id: ID = {}, ui: ^Context = nil)
Progress_Circle_Config :: struct {size, stroke_width: f32, color_fill, color_track: Color, indeterminate: bool}
progress_circle :: proc(value: f32, config: Progress_Circle_Config = {}, id: ID = {}, ui: ^Context = nil)
Text_Input_Config :: struct {
    using sizing: Sizing,
    placeholder: string,
    font: Font,
    font_size: u16,
    letter_spacing: u16,
    disabled, read_only, invalid, right_to_left: bool,
    multiline, wrap, masked: bool,
    auto_grow_rows: Maybe([2]int),
    max_bytes: int,
    revision: u64,
}
Text_Input_Status :: enum {
    OK,
    Invalid_Arguments,
    Invalid_Text,
    Limit,
    Out_Of_Memory,
    Clipboard,
    Undo_Unavailable,
    Shape,
}
Text_Input_Result :: struct {changed, submitted, canceled, focused: bool, status: Text_Input_Status}
text_input :: proc(
    buffer: ^[dynamic]u8,
    config: Text_Input_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> Text_Input_Result
search_input :: proc(
    buffer: ^[dynamic]u8,
    config: Text_Input_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    shortcut_hint: string = "",
) -> Text_Input_Result
password_input :: proc(
    buffer: ^[dynamic]u8,
    revealed: ^bool,
    config: Text_Input_Config = {},
    id: ID,
    ui: ^Context = nil,
) -> Text_Input_Result
Number_Input_State :: struct {
    draft: [dynamic]u8,
    revision, editor_revision: u64,
    committed: f64,
    initialized, focused, dirty, invalid: bool,
}
Number_Input_Config :: struct {
    using sizing: Sizing,
    minimum, maximum, step: Maybe(f64),
    unit: string,
    font: Font,
    integer, disabled, read_only: bool,
    revision: u64,
}
Number_Input_Result :: struct {
    changed, draft_changed, submitted, canceled, focused, invalid: bool,
    status: Text_Input_Status,
}
number_input :: proc(
    value: ^f64,
    edit: ^Number_Input_State,
    config: Number_Input_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> (result: Number_Input_Result)
```

## Widget scopes and collections

[Source](../../sati/widgets.odin)

```odin
Tabs_Kind :: enum {Section, Document, Segmented}
Tabs_Config :: struct {
    kind: Tabs_Kind,
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    item_width, item_height: Maybe(f32),
    page_button_size: f32,
    page_button_labels: [2]string,
    arrows, right_to_left: bool,
    elide: string,
    disabled: bool,
    disabled_items: []bool,
    color_selected: Color,
}
Tabs_Scope :: struct {...}
tabs :: proc(
    labels: []string,
    selected: ^int,
    config: Tabs_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    label_style: Text_Config = {},
) -> bool
tabs :: proc(
    scope: ^Tabs_Scope,
    count: int,
    selected: ^int,
    config: Tabs_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> (changed, opened: bool) #optional_ok
tab_item :: proc(scope: ^Tabs_Scope, index: int) -> bool
Radio_Config :: struct {using box: Box_Config, disabled: bool, disabled_items: []bool}
Radio_Scope :: struct {...}
radio_group :: proc(
    labels: []string,
    selected: ^int,
    config: Radio_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    label_style: Text_Config = {},
) -> bool
radio_group :: proc(
    scope: ^Radio_Scope,
    count: int,
    selected: ^int,
    config: Radio_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> (changed, opened: bool) #optional_ok
radio_item :: proc(scope: ^Radio_Scope, index: int) -> ^Context
disclosure :: proc(
    label: string,
    expanded: ^bool,
    config: Button_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
Accordion_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    disabled: bool,
    disabled_items: []bool,
}
Accordion_Scope :: struct {...}
accordion :: proc(
    scope: ^Accordion_Scope,
    count: int,
    selected: ^int,
    config: Accordion_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
accordion :: proc(
    scope: ^Accordion_Scope,
    expanded: []bool,
    config: Accordion_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
accordion_section :: proc(scope: ^Accordion_Scope, index: int, title: string) -> bool
List_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    row_height: f32,
    item_offsets: []f32,
    offsets_revision: u64,
    load_more_threshold: int,
    horizontal, disabled: bool,
    disabled_items: []bool,
    multi: ^Multi_Selection,
    color_selected: Color,
}
Multi_Selection :: struct {items: []bool, anchor: Maybe(int)}
List_Result :: struct {opened: bool, changed: bool, activated: bool, load_more: bool, first, last: int}
List_Scope :: struct {...}
list :: proc(
    labels: []string,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    label_style: Text_Config = {},
) -> List_Result
list :: proc(
    scope: ^List_Scope,
    count: int,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> List_Result
vlist :: proc(
    labels: []string,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    label_style: Text_Config = {},
) -> List_Result
vlist :: proc(
    scope: ^List_Scope,
    count: int,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> List_Result
list_row :: proc(scope: ^List_Scope, index: int, foreground: ^RGBA = nil) -> ^Context
Tree_Node :: struct {label: string, parent: int, disabled: bool}
Tree_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    indent: Maybe(f32),
    row_height: Maybe(f32),
    disabled: bool,
    multi: ^Multi_Selection,
    children_pending: []bool,
    revision: u64,
    color_selected: Color,
}
Tree_Result :: struct {
    opened: bool,
    changed: bool,
    activated: bool,
    visible: int,
    pending_children: []int,
    first, last: int,
}
Tree_Scope :: struct {...}
tree :: proc(
    nodes: []Tree_Node,
    selected: ^int,
    expanded: []bool,
    config: Tree_Config = {},
    id: ID = {},
    ui: ^Context = nil,
    label_style: Text_Config = {},
) -> Tree_Result
tree :: proc(
    scope: ^Tree_Scope,
    nodes: []Tree_Node,
    selected: ^int,
    expanded: []bool,
    config: Tree_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> Tree_Result
tree_node_index :: proc(scope: ^Tree_Scope, row: int) -> int
tree_row :: proc(scope: ^Tree_Scope, row: int, show_marker := true, foreground: ^RGBA = nil) -> ^Context
Table_Compare :: #type proc(a, b: int, column: int, data: rawptr) -> int
Table_Column_Resize :: struct {minimum, maximum, fit_width: Maybe(f32)}
Table_Column :: struct {
    title: string,
    width: Maybe(f32),
    sortable, movable: bool,
    numeric: bool,
    resize: Maybe(Table_Column_Resize),
}
Table_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    columns: []Table_Column,
    column_order: []int,
    visible_rows: Maybe([]int),
    load_more_threshold: int,
    order: []int,
    row_height: Maybe(f32),
    header_height: Maybe(f32),
    disabled: bool,
    disabled_items: []bool,
    multi: ^Multi_Selection,
    header_style: Text_Config,
    color_selected: Color,
    compare: Table_Compare,
    revision: u64,
    data: rawptr,
}
Table_Result :: struct {
    opened: bool,
    changed: bool,
    activated: bool,
    sorted, resized, reordered, load_more: bool,
    first, last: int,
}
Table_Scope :: struct {...}
table :: proc(
    scope: ^Table_Scope,
    row_count: int,
    selected: ^int,
    sort_column: ^int,
    sort_descending: ^bool,
    config: Table_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> Table_Result
table_row_index :: proc(scope: ^Table_Scope, row: int) -> int
table_row :: proc(scope: ^Table_Scope, row: int, foreground: ^RGBA = nil) -> ^Context
table_column_index :: proc(scope: ^Table_Scope, display_column: int) -> int
Table_Cell_Config :: struct {using layout: Box_Layout, using paint: Box_Paint, clip: CLAY.ClipElementConfig}
table_column :: proc(scope: ^Table_Scope, config: Table_Cell_Config = {}, id: ID = {}) -> bool
```

## Layout widgets

[Source](../../sati/widgets.odin)

```odin
Scrollbar_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    axis: Axis,
    disabled: bool,
    pointer_only: bool,
    min_thumb: Maybe(f32),
}
scrollbar :: proc(
    offset: ^f32,
    viewport, content: f32,
    config: Scrollbar_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
Scrollpane_Config :: struct {
    using box: Box_Config,
    horizontal: bool,
    vertical: Maybe(bool),
    bars: Maybe(bool),
    horizontal_bar: Maybe(bool),
    vertical_bar: Maybe(bool),
    scrollbar_tab_stop: Maybe(bool),
}
scrollpane :: proc(config: Scrollpane_Config = {}, id: ID = {}, ui: ^Context = nil) -> ^Context
spacer :: proc(width: Sizing_Axis = nil, height: Sizing_Axis = nil, ui: ^Context = nil)
Separator_Config :: struct {using sizing: Sizing, using paint: Box_Paint, axis: Axis}
separator :: proc(config: Separator_Config = {}, id: ID = {}, ui: ^Context = nil)
Split_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    axis: Axis,
    min_first, min_second, divider_width: Maybe(f32),
    disabled: bool,
}
Split_Scope :: struct {...}
split_pane :: proc(
    scope: ^Split_Scope,
    ratio: ^f32,
    config: Split_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> (changed, opened: bool)
split_section :: proc(scope: ^Split_Scope) -> ^Context
Grid_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    aspect_ratio: CLAY.AspectRatioElementConfig,
    floating: CLAY.FloatingElementConfig,
    clip: CLAY.ClipElementConfig,
    user_data: rawptr,
    columns, rows: []f32,
    column_gap, row_gap: u16,
}
Grid_Scope :: struct {...}
grid :: proc(scope: ^Grid_Scope, config: Grid_Config, id: ID = {}, ui: ^Context = nil) -> bool
Grid_Cell_Config :: struct {
    using layout: Box_Layout,
    using paint: Box_Paint,
    clip: CLAY.ClipElementConfig,
    user_data: rawptr,
    row_span, column_span: Maybe(int),
}
grid_cell :: proc(scope: ^Grid_Scope, row, column: int, config: Grid_Cell_Config = {}, id: ID = {}) -> bool
Tilepane_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    aspect_ratio: CLAY.AspectRatioElementConfig,
    floating: CLAY.FloatingElementConfig,
    clip: CLAY.ClipElementConfig,
    user_data: rawptr,
    tile_width, tile_height: f32,
    gap: u16,
}
Tilepane_Scope :: struct {...}
tilepane :: proc(scope: ^Tilepane_Scope, config: Tilepane_Config, id: ID = {}, ui: ^Context = nil) -> bool
Tile_Config :: struct {
    using layout: Box_Layout,
    using paint: Box_Paint,
    clip: CLAY.ClipElementConfig,
    user_data: rawptr,
}
tile :: proc(scope: ^Tilepane_Scope, config: Tile_Config = {}, id: ID = {}) -> bool
```

## Overlays

[Source](../../sati/widgets.odin)

```odin
Popup_State :: struct {...}
Popup_Side :: enum {Auto, Below, Above, Right, Left}
Popup_Alignment :: enum {Start, Center, End}
Popup_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    anchor: ID,
    gap: Maybe(f32),
    side: Popup_Side,
    alignment: Popup_Alignment,
}
popup_open :: proc(popup: ^Popup_State, anchor: ID, ui: ^Context = nil)
popup_close :: proc(popup: ^Popup_State, ui: ^Context = nil)
popup :: proc(state: ^Popup_State, config: Popup_Config = {}, ui: ^Context = nil) -> bool
Dialog_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    dismiss_outside: bool,
    lock_escape: bool,
}
dialog_open :: proc(popup: ^Popup_State, id: ID, ui: ^Context = nil)
dialog :: proc(popup: ^Popup_State, config: Dialog_Config = {}, ui: ^Context = nil) -> bool
Tooltip_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    delay: Maybe(f32),
    side: Popup_Side,
    alignment: Popup_Alignment,
}
tooltip :: proc(message: string, anchor: ID, config: Tooltip_Config = {}, ui: ^Context = nil)
tooltip_content :: proc(anchor: ID, config: Tooltip_Config = {}, ui: ^Context = nil) -> bool
Dropdown_Config :: struct {
    using button: Button_Config,
    popup: Popup_Config,
    disabled_items: []bool,
    allow_empty, clearable, highlight_matches: bool,
    placeholder: string,
}
dropdown :: proc(
    labels: []string,
    selected: ^int,
    popup: ^Popup_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
combobox :: proc(
    labels: []string,
    selected: ^int,
    query: ^[dynamic]u8,
    popup: ^Popup_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
Menu_Item :: struct {label, hint: string, icon: Image_Handle, disabled, checked, separator, hidden: bool}
menu :: proc(
    title: string,
    labels: []string,
    popup: ^Popup_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> int
menu :: proc(
    title: string,
    entries: []Menu_Item,
    popup: ^Popup_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> int
context_menu :: proc(
    anchor: ID,
    entries: []Menu_Item,
    popup: ^Popup_State,
    config: Popup_Config = {},
    ui: ^Context = nil,
) -> int
```

## Box, color and text

[Source](../../sati/ui.odin)

```odin
RGBA :: CLAY.Color
Color :: union {RGBA, Gradient}
id :: CLAY.ID
ID :: union {string, CLAY.ElementId}
Text_Wrap_Mode :: CLAY.TextWrapMode
Text_Alignment :: CLAY.TextAlignment
Text_Config :: struct {
    color: Color,
    font: Font,
    font_size: u16,
    letter_spacing: u16,
    line_height: u16,
    wrap_mode: Text_Wrap_Mode,
    alignment: Text_Alignment,
    user_data: rawptr,
}
Box_Layout :: struct {
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    layout_direction: Maybe(CLAY.LayoutDirection),
}
Box_Paint :: struct {
    color: Color,
    overlay_color: Color,
    corner_radius: Edge_Value(Corner_Radius),
    border: Borders,
    shadow: Shadows,
    image: Image_Handle,
    image_fit: Image_Fit,
    image_focus: CLAY.Vector2,
    image_zoom: f32,
}
Box_Config :: struct {
    using sizing: Sizing,
    using layout: Box_Layout,
    using paint: Box_Paint,
    aspect_ratio: CLAY.AspectRatioElementConfig,
    floating: CLAY.FloatingElementConfig,
    clip: CLAY.ClipElementConfig,
    scrollable: bool,
    user_data: rawptr,
}
box :: proc(config: Box_Config, id: ID = {}, ui: ^Context = nil) -> bool
box_open :: proc(config: Box_Config, id: ID = {}, ui: ^Context = nil) -> ^Context
text :: proc(value: string, config: Text_Config = {}, ui: ^Context = nil)
Shadow :: struct {color: Color, offset: [2]f32, blur: f32, spread: f32, inset: bool}
Borders :: Paint_Layers(Border)
Shadows :: Paint_Layers(Shadow)
Gradient_Kind :: enum {None, Linear}
GRADIENT_STOP_MAX :: 4
Gradient_Stop :: struct {color: Color, offset: f32}
Gradient_Color_Stop :: struct {color: RGBA, offset: f32}
Gradient :: struct {
    kind: Gradient_Kind,
    stops: [GRADIENT_STOP_MAX]Gradient_Color_Stop,
    count: u8,
    angle_degrees: f32,
}
gradient_linear :: proc(start, end: RGBA, angle_degrees: f32) -> Gradient
gradient_linear :: proc(start, end: Color, angle_degrees: f32) -> Gradient
gradient_linear :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient
gradient_linear_stops :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient
Border_Width :: struct {left, top, right, bottom: f32}
border_width_all :: proc(width: f32) -> Border_Width
Border :: struct {inset: f32, width: Edge_Value(Border_Width), color: Color}
Image_Fit :: enum u8 {Stretch, Cover}
Draw_Rect :: struct {bounds: Bounds, radius: f32, color: Color}
Draw_Circle :: struct {center: [2]f32, radius: f32, color: Color}
Draw_Line :: struct {start, end: [2]f32, width: f32, color: Color}
Draw_Primitive :: union {Draw_Rect, Draw_Circle, Draw_Line, Draw_Path, Draw_Triangles}
canvas :: proc(primitives: []Draw_Primitive, sizing: Sizing, id: ID = {}, ui: ^Context = nil) -> bool
Text_Span :: struct {first, last: int, font: Maybe(Font), font_size: u16, letter_spacing: Maybe(u16), color: Color}
Rich_Text_Config :: struct {
    font: Font,
    font_size, letter_spacing: u16,
    color: Color,
    wrap_width, line_height: f32,
    alignment: Text_Alignment,
}
rich_text :: proc(
    value: string,
    spans: []Text_Span,
    config: Rich_Text_Config = {},
    id: ID = {},
    ui: ^Context = nil,
) -> bool
```

## Paths and triangles

[Source](../../sati/drawing.odin)

```odin
Path_Operation :: enum {Move, Line, Quadratic, Cubic, Close}
Path_Command :: struct {operation: Path_Operation, end, control, control_end: [2]f32}
Path_Fill_Rule :: enum {Non_Zero, Even_Odd}
Path_Join :: enum {Miter, Bevel, Round}
Path_Cap :: enum {Butt, Square, Round}
Path_Stroke :: struct {color: Color, width: f32, join: Path_Join, cap: Path_Cap, miter_limit: f32}
Draw_Path :: struct {commands: []Path_Command, fill: Color, fill_rule: Path_Fill_Rule, stroke: Path_Stroke}
Draw_Triangles :: struct {triangles: [][3][2]f32, color: Color}
```

## Themes

[Source](../../sati/theme.odin)

```odin
Theme_Name :: enum {Gruvbox}
Theme_Mode :: enum {Dark, Light}
Theme_Palette :: struct {
    color_background: RGBA,
    color_recessed: RGBA,
    color_input: RGBA,
    color_sidebar: RGBA,
    color_header: RGBA,
    color_menu: RGBA,
    color_surface: RGBA,
    color_hovered: RGBA,
    color_pressed: RGBA,
    color_line: RGBA,
    color_border: RGBA,
    color_border_hovered: RGBA,
    color_menu_border: RGBA,
    color_text: RGBA,
    color_text_bright: RGBA,
    color_text_secondary: RGBA,
    color_text_muted: RGBA,
    color_text_subtle: RGBA,
    color_text_disabled: RGBA,
    color_accent: RGBA,
    color_primary: RGBA,
    color_primary_hovered: RGBA,
    color_primary_pressed: RGBA,
    color_accent_border: RGBA,
    color_accent_text: RGBA,
    color_selected: RGBA,
    color_selected_border: RGBA,
    color_selection_inactive: RGBA,
    color_focus_border: RGBA,
    color_text_selection: RGBA,
    color_danger: RGBA,
    color_danger_border: RGBA,
    color_danger_fill: RGBA,
    color_danger_hovered: RGBA,
    color_danger_pressed: RGBA,
    color_folder: RGBA,
    color_scroll_thumb: RGBA,
}
Theme :: struct {dark, light: Theme_Palette}
GRUVBOX :: Theme{...}
Theme_Selection :: union {Theme_Name, Theme_Mode}
theme_set :: proc(selection: Theme_Selection, mode: Maybe(Theme_Mode) = nil, ui: ^Context = nil)
theme_get :: proc(ui: ^Context = nil) -> Theme_Palette
```

## Fonts

[Source](../../sati/fonts.odin)

```odin
Font :: distinct u16
FONT_DEFAULT :: Font(0)
FONT_POINT_SIZE_DEFAULT :: f32(20)
Font_Options :: struct {path: cstring, data: []u8, point_size: f32}
load_font :: proc(options: Font_Options, ui: ^Context = nil) -> (Font, Error)
destroy_font :: proc(font: Font, ui: ^Context = nil) -> Error
font_fallback_add :: proc(primary, fallback: Font, ui: ^Context = nil) -> bool
set_default_font :: proc(font: Font, ui: ^Context = nil) -> Error
default_font :: proc(ui: ^Context = nil) -> Font
```

## Image resources

[Source](../../sati/image.odin)

```odin
Image_Handle :: int
INVALID_IMAGE_HANDLE :: 0
Image_Status :: enum {Invalid, Loading, Ready, Failed}
SVG_Config :: struct {width, height: f32, revision: u64, mipmaps: bool}
load_image :: proc(path: cstring, mipmaps := true, ui: ^Context = nil) -> Image_Handle
load_svg :: proc(path: cstring, config: SVG_Config, ui: ^Context = nil) -> Image_Handle
image_status :: proc(handle: Image_Handle, ui: ^Context = nil) -> Image_Status
destroy_image :: proc(handle: Image_Handle, ui: ^Context = nil)
image_size :: proc(handle: Image_Handle, ui: ^Context = nil) -> (f32, f32)
image_sizing :: proc(
    image: Image_Handle,
    width_max: f32 = 200.0,
    height_max: f32 = 200.0,
    width_min: f32 = 0.0,
    height_min: f32 = 0.0,
    ui: ^Context = nil,
) -> Sizing
```

## Image widgets

[Source](../../sati/widgets.odin)

```odin
Image_Mode :: enum {Contain, Cover, Stretch}
Image_Config :: struct {
    using sizing: Sizing,
    color: Color,
    overlay_color: Color,
    border: Borders,
    shadow: Shadows,
    corner_radius: Edge_Value(Corner_Radius),
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    image_zoom: f32,
    fit: Image_Mode,
    focus: Maybe([2]f32),
}
image :: proc(handle: Image_Handle, config: Image_Config = {}, id: ID = {}, ui: ^Context = nil) -> Image_Status
Icon_Config :: struct {using image: Image_Config, size: Maybe(f32)}
icon :: proc(handle: Image_Handle, config: Icon_Config = {}, id: ID = {}, ui: ^Context = nil) -> Image_Status
```

## Motion

[Source](../../sati/animation.odin)

```odin
Ease :: enum u8 {
    None,
    Linear,
    In_Quad,
    Out_Quad,
    In_Out_Quad,
    In_Cubic,
    Out_Cubic,
    In_Out_Cubic,
    Out_Expo,
    Out_Back,
}
Motion :: struct {duration: f32, bounce: f32, ease: Ease, delay: f32}
spring :: proc(duration: f32 = 0.3, bounce: f32 = 0, delay: f32 = 0) -> Motion
tween :: proc(duration: f32 = 0.3, ease: Ease = .Out_Cubic, delay: f32 = 0) -> Motion
INSTANT :: Motion{}
SNAPPY :: Motion{duration = 0.18}
SMOOTH :: Motion{duration = 0.3}
SLOW :: Motion{duration = 0.6}
BOUNCY :: Motion{duration = 0.5, bounce = 0.3}
animate :: proc{animate_bool, animate_scalar, animate_vector, animate_rgba, animate_color}
animate_bool :: proc(
    target: bool,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(f32) = nil,
    salt: u32 = 0,
    ui: ^Context = nil,
    loc := #caller_location,
) -> f32
animate_scalar :: proc(
    target: f32,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(f32) = nil,
    salt: u32 = 0,
    ui: ^Context = nil,
    loc := #caller_location,
) -> f32
animate_vector :: proc(
    target: [$N]f32,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe([N]f32) = nil,
    salt: u32 = 0,
    ui: ^Context = nil,
    loc := #caller_location,
) -> [N]f32
animate_rgba :: proc(
    target: RGBA,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(RGBA) = nil,
    salt: u32 = 0,
    ui: ^Context = nil,
    loc := #caller_location,
) -> RGBA
animate_color :: proc(
    target: Color,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(Color) = nil,
    salt: u32 = 0,
    ui: ^Context = nil,
    loc := #caller_location,
) -> Color
animating :: proc(ui: ^Context = nil) -> bool
```
