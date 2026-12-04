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
    window_flags: Maybe(SDL.WindowFlags),
    allocator: mem.Allocator,
    scratch_bytes: u32,
    fps: i32,
    gamepad_navigation: bool,
    gpu: GPU_Preference,
    vulkan_driver: cstring,
    vulkan_driver_filter: cstring,
}
Headless_Options :: struct {
    allocator: mem.Allocator,
    scratch_bytes: u32,
    fps: i32,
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
init :: proc(title: cstring = "Sati", width: i32 = 900, height: i32 = 600, options: Options = {}, ui_context: ^Context = nil, build_ui: proc(ui_context: ^Context) = nil) -> Error
open_window :: proc(build_ui: proc(ui_context: ^Context), title: cstring = "Sati", width: i32 = 900, height: i32 = 600, options: Options = {}, ui_context: ^Context = nil) -> Error
close_window :: proc(ui_context: ^Context = nil)
init_headless :: proc(width: f32 = 320, height: f32 = 200, options: Headless_Options = {}, ui_context: ^Context = nil) -> Error
deinit :: proc(ui_context: ^Context = nil)
get_window_id :: proc(ui_context: ^Context = nil) -> SDL.WindowID
next_frame :: proc(ui_context: ^Context = nil) -> bool
next_window_frame :: proc() -> ^Context
run :: proc() -> bool
request_close :: proc(ui_context: ^Context = nil)
set_window_title :: proc(title: cstring, ui_context: ^Context = nil) -> bool
get_window_size :: proc(ui_context: ^Context = nil) -> (size: [2]i32, ok: bool)
set_window_size :: proc(size: [2]i32, ui_context: ^Context = nil) -> bool
get_window_position :: proc(ui_context: ^Context = nil) -> (position: [2]i32, ok: bool)
set_window_position :: proc(position: [2]i32, ui_context: ^Context = nil) -> bool
show_window :: proc(ui_context: ^Context = nil) -> bool
hide_window :: proc(ui_context: ^Context = nil) -> bool
raise_window :: proc(ui_context: ^Context = nil) -> bool
maximize_window :: proc(ui_context: ^Context = nil) -> bool
minimize_window :: proc(ui_context: ^Context = nil) -> bool
restore_window :: proc(ui_context: ^Context = nil) -> bool
request_frame :: proc(ui_context: ^Context = nil)
set_fps :: proc(fps: i32, ui_context: ^Context = nil) -> bool
begin_frame :: proc(ui_context: ^Context = nil) -> bool
end_frame :: proc(ui_context: ^Context = nil) -> bool
```

## Geometry and sizing

[Source](../../sati/layout.odin)

```odin
Insets :: struct {left, top, right, bottom: f32}
Corner_Radius :: struct {top_left, top_right, bottom_right, bottom_left: f32}
insets :: proc(value: f32) -> Insets
corners :: proc(value: f32) -> Corner_Radius
Sizing_Axis :: union {Axis_Sizing, int, f32}
Sizing :: struct {width, height: Sizing_Axis}
Alignment :: struct {x: Align_X, y: Align_Y}
fit :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis
grow :: proc(min: f32 = 0, max: f32 = 0) -> Sizing_Axis
fixed :: proc(size: f32) -> Sizing_Axis
percent :: proc(fraction: f32) -> Sizing_Axis
Bounds :: struct {x, y, width, height: f32}
get_bounds :: proc(id: ID = {}, ui_context: ^Context = nil) -> (Bounds, bool)
child_id :: proc(parent: ID, name: string, index: u64 = 0, ui_context: ^Context = nil) -> ID
get_element_id :: proc(id: ID = {}, ui_context: ^Context = nil) -> Element_ID
Scroll_Info :: struct {offset: [2]f32, viewport: [2]f32, content: [2]f32, found: bool}
get_scroll_info :: proc(id: ID = {}, ui_context: ^Context = nil) -> Scroll_Info
set_scroll_offset :: proc(offset: [2]f32, id: ID = {}, ui_context: ^Context = nil)
get_viewport_size :: proc(ui_context: ^Context = nil) -> [2]f32
```

## Input

[Source](../../sati/input.odin)

```odin
handle_event :: proc(event: ^SDL.Event, ui_context: ^Context = nil)
Shortcut_Key :: SDL.Keycode
Shortcut_Modifier :: enum {Primary, Shift, Control, Alt, Super}
Shortcut_Modifiers :: bit_set[Shortcut_Modifier]
Shortcut :: struct {key: Shortcut_Key, modifiers: Shortcut_Modifiers}
Shortcut_Config :: struct {scope: ID, repeat: bool, allow_modal: bool}
shortcut :: proc(binding: Shortcut, config: Shortcut_Config = {}, ui_context: ^Context = nil) -> bool
Key :: enum {Left, Right, Up, Down, Home, End, Page_Up, Page_Down, Escape}
consume_key_press :: proc(key: Key, id: ID = {}, ui_context: ^Context = nil) -> bool
set_focus :: proc(id: ID, visible := true, ui_context: ^Context = nil)
get_pointer_position :: proc(ui_context: ^Context = nil) -> [2]f32
Focus_Scope :: struct {...}
begin_focus_scope :: proc(id: ID, ui_context: ^Context = nil) -> Focus_Scope
end_focus_scope :: proc(scope: Focus_Scope, ui_context: ^Context = nil)
get_focus :: proc(ui_context: ^Context = nil) -> ID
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
interact :: proc(id: ID = {}, config: Interaction_Config = {}, ui_context: ^Context = nil) -> Response
Cursor_Style :: enum {Default, Pointer, Resize_Horizontal, Resize_Vertical, Text, Crosshair, Move, Not_Allowed}
set_cursor :: proc(style: Cursor_Style, ui_context: ^Context = nil)
set_default_cursor_image :: proc(surface: ^SDL.Surface, hotspot: [2]i32 = {}, ui_context: ^Context = nil) -> bool
Response :: struct {hovered, pressed, held, activated, focused, captured: bool, press_count, click_count: u8}
get_response :: proc(id: ID = {}, ui_context: ^Context = nil) -> Response
get_drag_delta :: proc(id: ID = {}, ui_context: ^Context = nil) -> [2]f32
drag_source :: proc(kind: u64, payload: []u8, id: ID = {}, ui_context: ^Context = nil) -> bool
is_dragging :: proc(ui_context: ^Context = nil) -> bool
transfer_drag :: proc(source, destination: ^Context, position: [2]f32) -> bool
Drop_Result :: struct {
    hovered, dropped: bool,
    source: Element_ID,
    source_window: SDL.WindowID,
    payload: []u8,
    position: [2]f32,
}
drop_target :: proc(kind: u64, id: ID = {}, ui_context: ^Context = nil) -> Drop_Result
External_Drop_Kind :: enum {Begin, Position, File, Text, Complete}
External_Drop :: struct {kind: External_Drop_Kind, position: [2]f32, text: string}
poll_external_drop :: proc(ui_context: ^Context = nil) -> (External_Drop, bool)
```

## Widget controls and text entry

[Source](../../sati/widgets.odin)

```odin
Control_Colors :: struct {
    color_hovered: Color,
    color_pressed: Color,
    color_focused: Color,
    color_focus_border: Color,
}
Button_Config :: struct {
    using box: Box_Config,
    using interaction: Interaction_Config,
    using colors: Control_Colors,
}
button :: proc(
    label: string,
    config: Button_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> bool
label :: proc(value: string, config: Text_Config = {}, ui_context: ^Context = nil)
link :: proc(label: string, url: cstring = nil, id: ID = {}, ui_context: ^Context = nil, disabled := false) -> bool
Toggle_Config :: struct {disabled: bool, color: Color, label_style: Text_Config}
Check_State :: enum {Unchecked, Checked, Mixed}
checkbox :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> bool
checkbox :: proc(
    label: string,
    checked: ^Check_State,
    config: Toggle_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> bool
toggle :: proc(label: string, checked: ^bool, config: Toggle_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> bool
toggle_group :: proc(
    labels: []string,
    selected: []bool,
    single := false,
    config: Button_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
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
slider :: proc(value: ^f32, config: Slider_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> Slider_Result
range_slider :: proc(values: ^[2]f32, config: Slider_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> Slider_Result
Progress_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    color_fill: Color,
    motion: Motion,
    indeterminate: bool,
}
progress :: proc(value: f32, config: Progress_Config = {}, id: ID = {}, ui_context: ^Context = nil)
Progress_Circle_Config :: struct {size, stroke_width: f32, color_fill, color_track: Color, indeterminate: bool}
progress_circle :: proc(value: f32, config: Progress_Circle_Config = {}, id: ID = {}, ui_context: ^Context = nil)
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
    ui_context: ^Context = nil,
) -> Text_Input_Result
search_input :: proc(
    buffer: ^[dynamic]u8,
    config: Text_Input_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
    shortcut_hint: string = "",
) -> Text_Input_Result
password_input :: proc(
    buffer: ^[dynamic]u8,
    revealed: ^bool,
    config: Text_Input_Config = {},
    id: ID,
    ui_context: ^Context = nil,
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
    ui_context: ^Context = nil,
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
    ui_context: ^Context = nil,
    label_style: Text_Config = {},
) -> bool
tabs :: proc(
    scope: ^Tabs_Scope,
    count: int,
    selected: ^int,
    config: Tabs_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> (changed, opened: bool) #optional_ok
tab_item :: proc(scope: ^Tabs_Scope, index: int) -> bool
Radio_Config :: struct {using box: Box_Config, disabled: bool, disabled_items: []bool}
Radio_Scope :: struct {...}
radio_group :: proc(
    labels: []string,
    selected: ^int,
    config: Radio_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
    label_style: Text_Config = {},
) -> bool
radio_group :: proc(
    scope: ^Radio_Scope,
    count: int,
    selected: ^int,
    config: Radio_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> (changed, opened: bool) #optional_ok
radio_item :: proc(scope: ^Radio_Scope, index: int) -> ^Context
disclosure :: proc(
    label: string,
    expanded: ^bool,
    config: Button_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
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
    ui_context: ^Context = nil,
) -> bool
accordion :: proc(
    scope: ^Accordion_Scope,
    expanded: []bool,
    config: Accordion_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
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
    ui_context: ^Context = nil,
    label_style: Text_Config = {},
) -> List_Result
list :: proc(
    scope: ^List_Scope,
    count: int,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> List_Result
virtual_list :: proc(
    labels: []string,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
    label_style: Text_Config = {},
) -> List_Result
virtual_list :: proc(
    scope: ^List_Scope,
    count: int,
    selected: ^int,
    config: List_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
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
    ui_context: ^Context = nil,
    label_style: Text_Config = {},
) -> Tree_Result
tree :: proc(
    scope: ^Tree_Scope,
    nodes: []Tree_Node,
    selected: ^int,
    expanded: []bool,
    config: Tree_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> Tree_Result
get_tree_source_node :: proc(scope: ^Tree_Scope, row: int) -> int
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
    ui_context: ^Context = nil,
) -> Table_Result
get_table_source_row :: proc(scope: ^Table_Scope, row: int) -> int
table_row :: proc(scope: ^Table_Scope, row: int, foreground: ^RGBA = nil) -> ^Context
get_table_source_column :: proc(scope: ^Table_Scope, display_column: int) -> int
Table_Cell_Config :: struct {using layout: Box_Layout, using paint: Box_Paint, clip: Clip_Config}
table_cell :: proc(scope: ^Table_Scope, config: Table_Cell_Config = {}, id: ID = {}) -> bool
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
    ui_context: ^Context = nil,
) -> bool
Scroll_Pane_Config :: struct {
    using box: Box_Config,
    horizontal: bool,
    vertical: Maybe(bool),
    bars: Maybe(bool),
    horizontal_bar: Maybe(bool),
    vertical_bar: Maybe(bool),
    scrollbar_tab_stop: Maybe(bool),
}
scroll_pane :: proc(config: Scroll_Pane_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> ^Context
spacer :: proc(width: Sizing_Axis = nil, height: Sizing_Axis = nil, ui_context: ^Context = nil)
Separator_Config :: struct {using sizing: Sizing, using paint: Box_Paint, axis: Axis}
separator :: proc(config: Separator_Config = {}, id: ID = {}, ui_context: ^Context = nil)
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
    ui_context: ^Context = nil,
) -> (changed, opened: bool)
split_pane_section :: proc(scope: ^Split_Scope) -> ^Context
Grid_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    aspect_ratio: Aspect_Ratio,
    floating: Floating_Config,
    clip: Clip_Config,
    user_data: rawptr,
    columns, rows: []f32,
    column_gap, row_gap: u16,
}
Grid_Scope :: struct {...}
grid :: proc(scope: ^Grid_Scope, config: Grid_Config, id: ID = {}, ui_context: ^Context = nil) -> bool
Grid_Cell_Config :: struct {
    using layout: Box_Layout,
    using paint: Box_Paint,
    clip: Clip_Config,
    user_data: rawptr,
    row_span, column_span: Maybe(int),
}
grid_cell :: proc(scope: ^Grid_Scope, row, column: int, config: Grid_Cell_Config = {}, id: ID = {}) -> bool
Tile_Pane_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    aspect_ratio: Aspect_Ratio,
    floating: Floating_Config,
    clip: Clip_Config,
    user_data: rawptr,
    tile_width, tile_height: f32,
    gap: u16,
}
Tile_Pane_Scope :: struct {...}
tile_pane :: proc(scope: ^Tile_Pane_Scope, config: Tile_Pane_Config, id: ID = {}, ui_context: ^Context = nil) -> bool
Tile_Config :: struct {
    using layout: Box_Layout,
    using paint: Box_Paint,
    clip: Clip_Config,
    user_data: rawptr,
}
tile :: proc(scope: ^Tile_Pane_Scope, config: Tile_Config = {}, id: ID = {}) -> bool
```

## Overlays

[Source](../../sati/widgets.odin)

```odin
Overlay_State :: struct {...}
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
open_popup :: proc(popup: ^Overlay_State, anchor: ID, ui_context: ^Context = nil)
close_overlay :: proc(popup: ^Overlay_State, ui_context: ^Context = nil)
popup :: proc(state: ^Overlay_State, config: Popup_Config = {}, ui_context: ^Context = nil) -> bool
Dialog_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_gap: Maybe(u16),
    child_alignment: Child_Alignment,
    dismiss_outside: bool,
    lock_escape: bool,
}
open_dialog :: proc(popup: ^Overlay_State, id: ID, ui_context: ^Context = nil)
dialog :: proc(popup: ^Overlay_State, config: Dialog_Config = {}, ui_context: ^Context = nil) -> bool
Tooltip_Config :: struct {
    using sizing: Sizing,
    using paint: Box_Paint,
    padding: Edge_Value(Padding),
    child_alignment: Child_Alignment,
    delay: Maybe(f32),
    side: Popup_Side,
    alignment: Popup_Alignment,
}
tooltip :: proc(anchor: ID, message: string, config: Tooltip_Config = {}, ui_context: ^Context = nil)
tooltip_content :: proc(anchor: ID, config: Tooltip_Config = {}, ui_context: ^Context = nil) -> bool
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
    popup: ^Overlay_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> bool
combobox :: proc(
    labels: []string,
    selected: ^int,
    query: ^[dynamic]u8,
    popup: ^Overlay_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> bool
Menu_Item :: struct {label, hint: string, icon: Image_Handle, disabled, checked, separator, hidden: bool}
menu :: proc(
    title: string,
    labels: []string,
    popup: ^Overlay_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> int
menu :: proc(
    title: string,
    entries: []Menu_Item,
    popup: ^Overlay_State,
    config: Dropdown_Config = {},
    id: ID = {},
    ui_context: ^Context = nil,
) -> int
context_menu :: proc(
    anchor: ID,
    entries: []Menu_Item,
    popup: ^Overlay_State,
    config: Popup_Config = {},
    ui_context: ^Context = nil,
) -> int
```

## Box, color and text

[Source](../../sati/ui_context.odin)

```odin
RGBA :: [4]f32
Color :: union {RGBA, Gradient}
color_from_srgb :: proc(encoded: RGBA) -> RGBA
Element_ID :: struct {id: u64}
Element_Key :: struct {name: string, index: u64}
Scoped_Element_Key :: struct {parent: Element_ID, key: Element_Key}
id :: proc(label: string, index: u64 = 0) -> Element_Key
ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}
Text_Wrap_Mode :: enum {Words, Newlines, None}
Text_Alignment :: enum {Left, Center, Right}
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
    padding: Maybe(Insets),
    child_gap: f32,
    alignment: Alignment,
    layout_direction: Layout_Direction,
}
Box_Config :: struct {
    width, height: Sizing_Axis,
    sizing: Sizing,
    padding: Maybe(Insets),
    child_gap: Maybe(f32),
    alignment: Maybe(Alignment),
    layout_direction: Maybe(Layout_Direction),
    layout: Box_Layout,
    color: Color,
    overlay_color: Color,
    corner_radius: Corner_Radius,
    border: Borders,
    shadow: Shadows,
    image: Image_Handle,
    image_fit: Image_Fit,
    image_focus: [2]f32,
    image_zoom: f32,
    aspect_ratio: f32,
    floating: Maybe(Floating_Config),
    clip: Clip_Config,
    scrollable: bool,
}
Floating_Anchor :: enum {Parent, Viewport, Element}
Floating_Config :: struct {
    anchor: Floating_Anchor,
    target: ID,
    target_alignment, self_alignment: Alignment,
    offset, expand: [2]f32,
    z_index: i16,
    passthrough, inherit_clip: bool,
}
box :: proc(config: Box_Config, id: ID = {}, ui_context: ^Context = nil, site := #caller_location) -> bool
text :: proc(value: string, config: Text_Config = {}, ui_context: ^Context = nil, site := #caller_location)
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
linear_gradient :: proc(start, end: RGBA, angle_degrees: f32) -> Gradient
linear_gradient :: proc(start, end: Color, angle_degrees: f32) -> Gradient
linear_gradient :: proc(angle_degrees: f32, stops: ..Gradient_Stop) -> Gradient
Border :: struct {inset: f32, width: Insets, color: Color}
Image_Fit :: enum u8 {Stretch, Cover}
Draw_Rect :: struct {bounds: Bounds, radius: f32, color: Color}
Draw_Circle :: struct {center: [2]f32, radius: f32, color: Color}
Draw_Line :: struct {start, end: [2]f32, width: f32, color: Color}
Draw_Primitive :: union {Draw_Rect, Draw_Circle, Draw_Line, Draw_Path, Draw_Triangles}
canvas :: proc(primitives: []Draw_Primitive, sizing: Sizing, id: ID = {}, ui_context: ^Context = nil) -> bool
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
    ui_context: ^Context = nil,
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
set_theme :: proc(selection: Theme_Selection, mode: Maybe(Theme_Mode) = nil, ui_context: ^Context = nil)
get_palette :: proc(ui_context: ^Context = nil) -> Theme_Palette
```

## Fonts

[Source](../../sati/fonts.odin)

```odin
Font :: u16
FONT_DEFAULT :: 0
FONT_INVALID :: max(u16)
FONT_POINT_SIZE_DEFAULT :: f32(20)
load_font :: proc(path: cstring, point_size: f32 = FONT_POINT_SIZE_DEFAULT, ui_context: ^Context = nil) -> (Font, Error)
load_font_data :: proc(data: []u8, point_size: f32 = FONT_POINT_SIZE_DEFAULT, ui_context: ^Context = nil) -> (Font, Error)
destroy_font :: proc(font: Font, ui_context: ^Context = nil) -> Error
add_font_fallback :: proc(primary, fallback: Font, ui_context: ^Context = nil) -> bool
set_default_font :: proc(font: Font, ui_context: ^Context = nil) -> Error
get_default_font :: proc(ui_context: ^Context = nil) -> Font
```

## Image resources

[Source](../../sati/image.odin)

```odin
Image_Handle :: int
INVALID_IMAGE_HANDLE :: 0
Image_Status :: enum {Invalid, Loading, Ready, Failed}
load_image :: proc(path: cstring, mipmaps := true, ui_context: ^Context = nil) -> Image_Handle
load_images :: proc(paths: []string, mipmaps := true) -> []Image_Handle
get_image_status :: proc(handle: Image_Handle, ui_context: ^Context = nil) -> Image_Status
destroy_image :: proc(handle: Image_Handle, ui_context: ^Context = nil)
get_image_size :: proc(handle: Image_Handle, ui_context: ^Context = nil) -> (f32, f32)
image_fit :: proc(
    image: Image_Handle,
    width_max: f32 = 200.0,
    height_max: f32 = 200.0,
    width_min: f32 = 0.0,
    height_min: f32 = 0.0,
    ui_context: ^Context = nil,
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
image :: proc(handle: Image_Handle, config: Image_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> Image_Status
Icon_Config :: struct {using image: Image_Config, size: Maybe(f32)}
icon :: proc(handle: Image_Handle, config: Icon_Config = {}, id: ID = {}, ui_context: ^Context = nil) -> Image_Status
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
    ui_context: ^Context = nil,
    loc := #caller_location,
) -> f32
animate_scalar :: proc(
    target: f32,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(f32) = nil,
    salt: u32 = 0,
    ui_context: ^Context = nil,
    loc := #caller_location,
) -> f32
animate_vector :: proc(
    target: [$N]f32,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe([N]f32) = nil,
    salt: u32 = 0,
    ui_context: ^Context = nil,
    loc := #caller_location,
) -> [N]f32
animate_rgba :: proc(
    target: RGBA,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(RGBA) = nil,
    salt: u32 = 0,
    ui_context: ^Context = nil,
    loc := #caller_location,
) -> RGBA
animate_color :: proc(
    target: Color,
    motion: Motion = SMOOTH,
    id: ID = {},
    from: Maybe(Color) = nil,
    salt: u32 = 0,
    ui_context: ^Context = nil,
    loc := #caller_location,
) -> Color
is_animating :: proc(ui_context: ^Context = nil) -> bool
```
