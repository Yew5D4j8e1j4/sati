# Declaration index

[API reference](README.md)

Application-facing declarations in `package sati` (matching `odin doc sati -in-source-order`, excluding test files) plus the standalone `package layout` solver, grouped by task.

## Sections

- [Contexts and frames](#contexts-and-frames)
- [Layout and geometry (`sati` + `layout`)](#layout-and-geometry)
- [Input, focus, and drag-and-drop](#input-focus-and-drag-and-drop)
- [Widget controls and overlays](#widget-controls-and-overlays)
- [Text editing and composed inputs](#text-editing-and-composed-inputs)
- [Virtual collections](#virtual-collections)
- [Themes, shapes, fonts, images, and motion](#themes-shapes-fonts-images-and-motion)

## Contexts and frames

[Source](../../src/app.odin) · [Platform events](../../src/platform.odin)

```odin
Context :: struct {internal: rawptr}
GPU_Preference :: enum {Default, Integrated, Discrete}
Frame_Mode :: enum {Vsync, Mailbox, Uncapped, OnDemand}
Frame_Rate :: union {f32, Frame_Mode}
Window_Options :: struct {
	window_flags:         SDL.WindowFlags,
	allocator:            mem.Allocator,
	scratch_bytes:        u32,
	fps:                  Frame_Rate,
	gpu:                  GPU_Preference,
	vulkan_driver:        cstring,
	vulkan_driver_filter: cstring,
}
when ODIN_PLATFORM_SUBTARGET == .Android {
	DEFAULT_WINDOW :: Window_Options{window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY}, gpu = .Integrated}
} else {
	DEFAULT_WINDOW :: Window_Options{window_flags = {.RESIZABLE, .HIGH_PIXEL_DENSITY, .TRANSPARENT}, gpu = .Integrated}
}
Headless_Options :: struct {
	allocator:     mem.Allocator,
	scratch_bytes: u32,
	fps:           Frame_Rate,
}
Error :: enum {
	None, Invalid_Options, Out_Of_Memory, SDL_Init, Window_Create, Window_Size,
	Font_Init, Font_Load, Font_Table_Full, Font_Not_Loaded, Layout_Init, Renderer_Init, Already_Initialized,
}

init :: proc(title: cstring = "Sati", width: i32 = 900, height: i32 = 600, options: Window_Options = DEFAULT_WINDOW, build_ui: proc(ctx: ^Context) = nil, ctx: ^Context = nil) -> Error
open_window :: proc(build_ui: proc(ctx: ^Context), title: cstring = "Sati", width: i32 = 900, height: i32 = 600, options: Window_Options = DEFAULT_WINDOW, ctx: ^Context = nil) -> Error
init_headless :: proc(width: f32 = 320, height: f32 = 200, options: Headless_Options = {}, ctx: ^Context = nil) -> Error
set_headless_viewport :: proc(size: [2]f32, ctx: ^Context = nil) -> bool
set_headless_pixel_density :: proc(density: f32, ctx: ^Context = nil) -> bool
deinit :: proc(ctx: ^Context = nil)
get_window_id :: proc(ctx: ^Context = nil) -> SDL.WindowID
next_frame :: proc(ctx: ^Context = nil) -> bool
next_window_frame :: proc() -> ^Context
run :: proc() -> bool
close_window :: proc(ctx: ^Context = nil)
request_close :: proc(ctx: ^Context = nil)
set_window_title :: proc(title: cstring, ctx: ^Context = nil) -> bool
get_window_size :: proc(ctx: ^Context = nil) -> (size: [2]i32, ok: bool)
set_window_size :: proc(size: [2]i32, ctx: ^Context = nil) -> bool
get_window_position :: proc(ctx: ^Context = nil) -> (position: [2]i32, ok: bool)
set_window_position :: proc(position: [2]i32, ctx: ^Context = nil) -> bool
show_window :: proc(ctx: ^Context = nil) -> bool
hide_window :: proc(ctx: ^Context = nil) -> bool
raise_window :: proc(ctx: ^Context = nil) -> bool
maximize_window :: proc(ctx: ^Context = nil) -> bool
minimize_window :: proc(ctx: ^Context = nil) -> bool
restore_window :: proc(ctx: ^Context = nil) -> bool
request_frame :: proc(ctx: ^Context = nil)
set_fps :: proc(fps: Frame_Rate, ctx: ^Context = nil) -> bool
begin_frame :: proc(ctx: ^Context = nil) -> bool
end_frame :: proc(ctx: ^Context = nil) -> bool

handle_event :: proc(event: ^SDL.Event, ctx: ^Context = nil)
set_clipboard_text :: proc(text: string, ctx: ^Context = nil) -> bool
get_clipboard_text :: proc(allocator := context.allocator, ctx: ^Context = nil) -> (string, bool)
```

## Layout and geometry

[UI boxes, IDs & element state](../../src/ui.odin) · [Standalone solver](../../src/layout/layout.odin)

```odin
Bounds         :: layout_engine.Bounds
Axis_Sizing    :: layout_engine.Axis_Sizing
Axis_Alignment :: layout_engine.Axis_Alignment
Alignment      :: layout_engine.Alignment
Insets         :: struct {left, top, right, bottom: f32}
Corner_Radius  :: struct {top_left, top_right, bottom_right, bottom_left: f32}
Layout_Direction :: enum {LeftToRight, TopToBottom}
Clip_Config      :: struct {horizontal, vertical: bool}
Scroll_Source :: enum {Wheel, Touch, Momentum}
Nested_Scroll_Phase :: enum {Pre_Scroll, Post_Scroll, Pre_Fling, Post_Fling}
Nested_Scroll_Event :: struct {phase: Nested_Scroll_Phase, source: Scroll_Source, available, consumed: [2]f32}
Nested_Scroll_Connection :: struct {
	consume: proc(event: Nested_Scroll_Event, user_data: rawptr) -> [2]f32,
	user_data: rawptr,
}
Scroll_Config :: struct {
	horizontal, vertical: bool,
	child_offset: [2]f32,
	handoff, elastic: bool,
	nested: Nested_Scroll_Connection,
}
Floating_Anchor  :: enum {None, Parent, Viewport, Element}
Floating_Config  :: struct {
	anchor:                           Floating_Anchor,
	target:                           ID,
	target_alignment, self_alignment: Alignment,
	offset, expand:                   [2]f32,
	z_index:                          i16,
	inherit_clip:                     bool,
	clamp_to_viewport:                bool,
	flip_on_overflow:                 bool,
}
Sizing :: struct {width, height: Axis_Sizing}
Window_Hit_Region :: enum {
	Normal, Draggable,
	Resize_Top_Left, Resize_Top, Resize_Top_Right, Resize_Right,
	Resize_Bottom_Right, Resize_Bottom, Resize_Bottom_Left, Resize_Left,
}
Box_Config :: struct {
	using sizing:      Sizing,
	padding:           Insets,
	child_gap:         f32,
	alignment:         Alignment,
	layout_direction:  Layout_Direction,
	color:             Color,
	overlay_color:     Color,
	corner_radius:     Corner_Radius,
	border:            []Border,
	shadow:            []Shadow,
	image:             Image_Handle,
	image_fit:         Image_Fit,
	image_focus:       [2]f32,
	image_zoom:        f32,
	aspect_ratio:      f32,
	floating:          Floating_Config,
	clip:              Clip_Config,
	scroll:            Scroll_Config,
	consume_pointer:   bool,
}

insets :: proc(value: f32) -> Insets
corners :: proc(value: f32) -> Corner_Radius
fit :: proc(min: f32 = 0, max: f32 = 0) -> Axis_Sizing
grow :: proc(min: f32 = 0, max: f32 = 0, weight: f32 = 0) -> Axis_Sizing
fixed :: proc(size: f32) -> Axis_Sizing
percent :: proc(fraction: f32) -> Axis_Sizing
box :: proc(config: Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool
open_box :: proc(config: Box_Config = {}, id: ID = {}, ctx: ^Context = nil) -> bool
close_box :: proc(ctx: ^Context = nil)
Window_Resize_Edge :: enum {Top_Left, Top, Top_Right, Right, Bottom_Right, Bottom, Bottom_Left, Left}
window_drag_region :: proc(ctx: ^Context = nil)
window_resize_region :: proc(edge: Window_Resize_Edge, ctx: ^Context = nil)

Element_Key        :: struct {name: string, index: u64}
Scoped_Element_Key :: struct {parent: Element_ID, key: Element_Key}
ID                 :: union {string, Element_Key, Scoped_Element_Key, Element_ID}
id :: proc(label: string, index: u64 = 0) -> Element_Key
child_id :: proc(parent: ID, name: string, index: u64 = 0, ctx: ^Context = nil) -> ID
get_element_id :: proc(id: ID = {}, ctx: ^Context = nil) -> Element_ID

element_state :: proc($T: typeid, id: ID = {}, ctx: ^Context = nil) -> (value: ^T, created: bool)
element_state_remove :: proc($T: typeid, id: ID = {}, ctx: ^Context = nil)

Scroll_Info :: struct {offset, viewport, content: [2]f32, found: bool}
previous_bounds :: proc(id: ID = {}, ctx: ^Context = nil) -> (Bounds, bool)
get_scroll_info :: proc(id: ID = {}, ctx: ^Context = nil) -> Scroll_Info
set_scroll_offset :: proc(offset: [2]f32, id: ID = {}, ctx: ^Context = nil)
get_viewport_size :: proc(ctx: ^Context = nil) -> [2]f32
get_pixel_density :: proc(ctx: ^Context = nil) -> f32
get_window_hit_region :: proc(position: [2]f32, ctx: ^Context = nil) -> Window_Hit_Region

// package layout (src/layout/layout.odin)
Axis :: enum {X, Y}
Axis_Alignment :: enum {Start, Center, End, Space_Between}
Alignment :: struct {x, y: Axis_Alignment}
Sizing_Mode :: enum {Fit, Grow, Fixed, Percent}
Axis_Sizing :: struct {mode: Sizing_Mode, min, max, value: f32}
Bounds :: struct {x, y, width, height: f32}
Intrinsic :: struct {size, minimum: [Axis]f32, reflow_height: bool}
Attachment :: struct {active: bool, target: int, target_alignment, node_alignment: Alignment, offset: [Axis]f32, clamp_to_viewport, flip_on_overflow: bool}
Layout_Rules :: struct {...}
Layout_Result :: struct {...}
Node :: struct {...}
compute_layout :: proc(elements: []$Element, viewport: [Axis]f32, measure_height: proc(element: ^Element, width: f32) -> (height: f32, ok: bool) = nil) -> bool
position_nodes :: proc(elements: []$Element)
flow_element :: proc(elements: []$Element, index: int) -> int
```

## Input, focus, and drag-and-drop

[Input and drag and drop](../../src/input.odin)

```odin
Mouse_Button :: enum u8 {Left, Middle, Right, X1, X2}
Modifier     :: enum u8 {Shift, Ctrl, Alt, Super, Caps_Lock, Num_Lock, Alt_Graph}
Modifiers    :: bit_set[Modifier; u8]
Scancode     :: distinct u32
Raw_Key_Event_Kind :: enum u8 {Key_Down, Key_Up, Text_Commit}
Raw_Key_Event :: struct {kind: Raw_Key_Event_Kind, key: Key, scancode: Scancode, modifiers: Modifiers, repeat: bool, timestamp_ns: u64, text: string}
raw_key_events :: proc(out: []Raw_Key_Event, ctx: ^Context = nil) -> int
PRIMARY_MODIFIER :: Modifier.Super when ODIN_OS == .Darwin else Modifier.Ctrl
WORD_MODIFIER    :: Modifier.Alt   when ODIN_OS == .Darwin else Modifier.Ctrl
Cursor_Kind :: enum u8 {
	Default, Pointer, Text, Resize_Horizontal, Resize_Vertical, Grab, Grabbing, Not_Allowed,
	Wait, Crosshair, Progress, Resize_Northwest_Southeast, Resize_Northeast_Southwest, Move,
	Resize_Northwest, Resize_North, Resize_Northeast, Resize_East, Resize_Southeast, Resize_South,
	Resize_Southwest, Resize_West, Context_Menu, Help, Cell, Vertical_Text, Alias, Copy, No_Drop,
	Resize_Column, Resize_Row, All_Scroll, Zoom_In, Zoom_Out,
}
Key :: enum u16 {
	None, A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z,
	Num_0, Num_1, Num_2, Num_3, Num_4, Num_5, Num_6, Num_7, Num_8, Num_9,
	F1, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12,
	Enter, Keypad_Enter, Escape, Backspace, Tab, Space, Delete, Insert,
	Left, Right, Up, Down, Home, End, Page_Up, Page_Down,
	Minus, Equal, Left_Bracket, Right_Bracket, Backslash, Semicolon, Apostrophe, Grave, Comma, Period, Slash,
}
Element_ID         :: struct {id: u64}
External_Drop_Kind :: enum u8 {Begin, Position, File, Text, Complete}
External_Drop_Event :: struct {kind: External_Drop_Kind, position: [2]f32, data: string}
Focus_Scope        :: struct {previous, id: Element_ID}
Activation_Trigger :: enum u8 {Default, Press, Release}
Interaction_Config :: struct {activate_on: Activation_Trigger, click_count: u8, keep_focus, disabled, pointer_only, text_input: bool}
Response :: struct {
	hovered, pressed, held, activated, focused, captured: bool,
	dragging:                                             bool,
	secondary_pressed, secondary_clicked:                 bool,
	middle_pressed, middle_clicked:                       bool,
	middle_held, middle_released:                          bool,
	middle_origin, middle_position:                        [2]f32,
	press_count, click_count:                             u8,
	press_modifiers:                                      Modifiers,
	press_origin, pointer_position:                       [2]f32,
}
DEFAULT_SCROLL_STEP :: f32(10)

set_scroll_step :: proc(step: f32, ctx: ^Context = nil)
get_scroll_step :: proc(ctx: ^Context = nil) -> f32
poll_external_drop :: proc(ctx: ^Context = nil) -> (event: External_Drop_Event, ok: bool)
key_pressed :: proc(key: Key, id: ID = {}, modifiers: Modifiers = {}, ctx: ^Context = nil) -> bool
shortcut_pressed :: proc(key: Key, modifiers: Modifiers, ctx: ^Context = nil) -> bool
begin_focus_scope :: proc(id: ID, ctx: ^Context = nil) -> Focus_Scope
end_focus_scope :: proc(scope: Focus_Scope, ctx: ^Context = nil)
interact :: proc(id: ID = {}, config: Interaction_Config = {}, ctx: ^Context = nil) -> Response
set_capture_anchor :: proc(anchor: [2]f32, id: ID = {}, ctx: ^Context = nil)
get_capture_anchor :: proc(id: ID = {}, ctx: ^Context = nil) -> [2]f32
get_response :: proc(id: ID = {}, ctx: ^Context = nil) -> Response
set_focus :: proc(id: ID, visible := true, ctx: ^Context = nil)
get_focus :: proc(ctx: ^Context = nil) -> Element_ID
get_pointer_position :: proc(ctx: ^Context = nil) -> [2]f32
set_cursor :: proc(cursor: Cursor_Kind, ctx: ^Context = nil)
get_cursor :: proc(ctx: ^Context = nil) -> Cursor_Kind
set_text_input_area :: proc(bounds: Bounds, cursor_x: f32, owner: Element_ID = {}, ctx: ^Context = nil)

DRAG_START_DISTANCE :: f32(5)
Drag_Source_Result  :: struct {dragging: bool}
Drop_Target_Result  :: struct {hovered, dropped: bool, payload: []u8, position: [2]f32}
drag_source :: proc(kind: u32, payload: []u8, id: ID = {}, ctx: ^Context = nil) -> Drag_Source_Result
drop_target :: proc(kind: u32, id: ID = {}, ctx: ^Context = nil) -> Drop_Target_Result
is_dragging :: proc(kind: u32 = 0, ctx: ^Context = nil) -> (active: bool, position: [2]f32, drag_kind: u32)
```

## Widget controls and overlays

[Widgets](../../src/widgets.odin)

```odin
Control_Colors  :: struct {color_hovered, color_pressed, color_focused, color_focus_border: Color}
Button_Config   :: struct {using box: Box_Config, using interaction: Interaction_Config, using colors: Control_Colors}
DEFAULT_BUTTON  :: Button_Config{height = {mode = .Fixed, value = 32}, padding = {left = 13, right = 13, top = 1, bottom = 1}, alignment = {x = .Center, y = .Center}}
button :: proc(label: string, config: Button_Config = DEFAULT_BUTTON, id: ID = {}, ctx: ^Context = nil) -> bool

Checkbox_Config  :: struct {using box: Box_Config, using interaction: Interaction_Config, using colors: Control_Colors, color_checked: Color, box_size: f32}
DEFAULT_CHECKBOX :: Checkbox_Config{alignment = {y = .Center}, child_gap = 8, padding = {top = 2, bottom = 2}, box_size = 16}
checkbox :: proc(label: string, value: ^bool, config: Checkbox_Config = DEFAULT_CHECKBOX, id: ID = {}, ctx: ^Context = nil) -> bool

Toggle_Config  :: struct {using box: Box_Config, using interaction: Interaction_Config, using colors: Control_Colors, color_checked, color_thumb: Color, track_width, track_height: f32, drag_to_toggle: bool}
DEFAULT_TOGGLE :: Toggle_Config{alignment = {y = .Center}, child_gap = 8, padding = {top = 2, bottom = 2}, track_width = 32, track_height = 16}
toggle :: proc(label: string, value: ^bool, config: Toggle_Config = DEFAULT_TOGGLE, id: ID = {}, ctx: ^Context = nil) -> bool

Slider_Config  :: struct {using box: Box_Config, using interaction: Interaction_Config, using colors: Control_Colors, color_track, color_fill, color_thumb: Color, orientation: Slider_Orientation, track_height, thumb_width: f32, precision_scrubbing, haptic_steps: bool}
DEFAULT_SLIDER :: Slider_Config{width = {mode = .Grow}, height = {mode = .Fixed, value = 24}, track_height = 6, thumb_width = 12}
slider :: proc(value: ^f32, value_min: f32 = 0, value_max: f32 = 1, value_step: f32 = 0, config: Slider_Config = DEFAULT_SLIDER, id: ID = {}, ctx: ^Context = nil) -> bool

Scrollbar_Axis   :: enum u8 {Vertical, Horizontal}
Scrollbar_Config :: struct {using box: Box_Config, color_track, color_thumb, color_thumb_hovered, color_thumb_pressed: Color, thickness, thumb_min: f32, auto_hide: bool}
DEFAULT_SCROLLBAR :: Scrollbar_Config{thickness = 10, thumb_min = 24, auto_hide = true}
scrollbar :: proc(target: ID, axis: Scrollbar_Axis = .Vertical, config: Scrollbar_Config = DEFAULT_SCROLLBAR, id: ID = {}, ctx: ^Context = nil) -> bool

Scroll_Pane_Config  :: struct {using box: Box_Config, scroll_bar: bool, scroll_bar_config: Scrollbar_Config}
DEFAULT_SCROLL_PANE :: Scroll_Pane_Config{width = {mode = .Grow}, height = {mode = .Grow}, scroll = {vertical = true}, scroll_bar = true, scroll_bar_config = DEFAULT_SCROLLBAR}
scroll_pane :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, id: ID = {}, ctx: ^Context = nil) -> bool
scroll_pane_viewport_id :: proc(id: ID, ctx: ^Context = nil) -> Element_ID
open_scroll_pane :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, id: ID = {}, ctx: ^Context = nil) -> bool
close_scroll_pane :: proc(config: Scroll_Pane_Config = DEFAULT_SCROLL_PANE, ctx: ^Context = nil)

Overlay_Scope   :: struct {opened: bool, focus_scope: Focus_Scope}
Popover_Config  :: struct {using box: Box_Config, target_alignment, self_alignment: Alignment, offset: [2]f32, z_index: i16, dismiss_on_outside_click, dismiss_on_escape, block_outside: bool}
DEFAULT_POPOVER :: Popover_Config{padding = {8, 8, 8, 8}, child_gap = 6, layout_direction = .TopToBottom, target_alignment = {x = .Start, y = .End}, self_alignment = {x = .Start, y = .Start}, offset = {0, 4}, z_index = 100, dismiss_on_outside_click = true, dismiss_on_escape = true, block_outside = true}
popover :: proc(open: ^bool, target: ID, config: Popover_Config = DEFAULT_POPOVER, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
open_popover :: proc(open: ^bool, target: ID, config: Popover_Config = DEFAULT_POPOVER, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
close_popover :: proc(handle: Overlay_Scope, ctx: ^Context = nil)

Modal_Config  :: struct {using box: Box_Config, color_backdrop: Color, z_index: i16, dismiss_on_outside_click, dismiss_on_escape: bool}
DEFAULT_MODAL :: Modal_Config{width = {mode = .Fixed, value = 320}, padding = {16, 16, 16, 16}, child_gap = 12, layout_direction = .TopToBottom, z_index = 200, dismiss_on_outside_click = true, dismiss_on_escape = true}
modal :: proc(open: ^bool, config: Modal_Config = DEFAULT_MODAL, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
open_modal :: proc(open: ^bool, config: Modal_Config = DEFAULT_MODAL, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
close_modal :: proc(handle: Overlay_Scope, ctx: ^Context = nil)

Tooltip_Config  :: struct {using box: Box_Config, target_alignment, self_alignment: Alignment, offset: [2]f32, z_index: i16, delay_seconds: f32, color_text: Color}
DEFAULT_TOOLTIP :: Tooltip_Config{padding = {6, 4, 6, 4}, target_alignment = {x = .Center, y = .End}, self_alignment = {x = .Center, y = .Start}, offset = {0, 6}, z_index = 150, delay_seconds = 0.4}
tooltip :: proc(target: ID, label: string, config: Tooltip_Config = DEFAULT_TOOLTIP, id: ID = {}, ctx: ^Context = nil)

Splitter_Axis    :: enum u8 {Horizontal, Vertical}
Splitter_Config  :: struct {thickness, step: f32, color, color_hovered, color_pressed: Color, disabled: bool, resize_target: ID}
DEFAULT_SPLITTER :: Splitter_Config{thickness = 6, step = 16}
splitter :: proc(value: ^f32, axis: Splitter_Axis, min_value, max_value: f32, config: Splitter_Config = DEFAULT_SPLITTER, id: ID = {}, ctx: ^Context = nil) -> bool

Dropdown_Config  :: struct {using box: Box_Config, placeholder: string, max_list_height, row_height: f32, disabled: bool}
DEFAULT_DROPDOWN :: Dropdown_Config{box = {width = {mode = .Fixed, value = 200}, height = {mode = .Fixed, value = 30}, padding = {left = 8, right = 8}}, placeholder = "Select...", max_list_height = 200, row_height = 26}
dropdown :: proc(selected: ^int, options: []string, config: Dropdown_Config = DEFAULT_DROPDOWN, id: ID = {}, ctx: ^Context = nil) -> bool

Menu_Item           :: struct {label, shortcut: string, disabled, separator: bool}
Context_Menu_Config :: struct {width, item_height: f32, z_index: i16}
DEFAULT_CONTEXT_MENU :: Context_Menu_Config{width = 180, item_height = 26, z_index = 220}
context_menu :: proc(target: ID, items: []Menu_Item, config: Context_Menu_Config = DEFAULT_CONTEXT_MENU, id: ID = {}, ctx: ^Context = nil) -> (clicked_index: int, clicked: bool)

Tabs_Config        :: struct {using box: Box_Config, tab_height: f32, color_selected: Color, disabled, scroll_overflow: bool, draw_label: proc(index: int, ink: RGBA, ctx: ^Context)}
DEFAULT_TABS       :: Tabs_Config{box = {child_gap = 6, layout_direction = .LeftToRight, alignment = {y = .Center}}, tab_height = 28}
tabs :: proc(selected: ^int, labels: []string, config: Tabs_Config = DEFAULT_TABS, id: ID = {}, ctx: ^Context = nil) -> bool

Radio_Group_Config  :: struct {using box: Box_Config, disabled: bool}
DEFAULT_RADIO_GROUP :: Radio_Group_Config{box = {child_gap = 6, layout_direction = .TopToBottom}}
radio_group :: proc(selected: ^int, labels: []string, config: Radio_Group_Config = DEFAULT_RADIO_GROUP, id: ID = {}, ctx: ^Context = nil) -> bool

Disclosure_Config  :: struct {using box: Box_Config, disabled: bool}
DEFAULT_DISCLOSURE :: Disclosure_Config{box = {layout_direction = .LeftToRight, alignment = {y = .Center}, child_gap = 6, padding = {top = 4, bottom = 4, left = 4, right = 4}}}
disclosure :: proc(label: string, expanded: ^bool, config: Disclosure_Config = DEFAULT_DISCLOSURE, id: ID = {}, ctx: ^Context = nil) -> bool

Progress_Config         :: struct {using box: Box_Config, color_fill: Color}
DEFAULT_PROGRESS        :: Progress_Config{box = {width = {mode = .Fixed, value = 200}, height = {mode = .Fixed, value = 8}}}
progress :: proc(fraction: f32, config: Progress_Config = DEFAULT_PROGRESS, id: ID = {}, ctx: ^Context = nil)

Progress_Circle_Config  :: struct {size, thickness: f32, color_track, color_fill: Color}
DEFAULT_PROGRESS_CIRCLE :: Progress_Circle_Config{size = 36, thickness = 3}
progress_circle :: proc(fraction: f32, config: Progress_Circle_Config = DEFAULT_PROGRESS_CIRCLE, id: ID = {}, ctx: ^Context = nil)
```

## Text editing and composed inputs

[Text edit](../../src/text_edit.odin) · [Composed inputs](../../src/widgets.odin)

```odin
Text_Selection :: struct {anchor, cursor: int}
Text_Input_Config :: struct {
	using box:      Box_Config,
	font:           Font,
	font_size:      u16,
	letter_spacing: u16,
	line_height:    u16,
	text_alignment: Text_Alignment,
	placeholder:    string,
	text_color:     Color,
	max_bytes:      int,
	multiline:      bool,
	wrap_words:     bool,
	password:       bool,
	read_only:      bool,
	disabled:       bool,
	revision:       u64,
	colors:         Control_Colors,
}
DEFAULT_TEXT_INPUT :: Text_Input_Config{box = {width = {mode = .Fixed, value = 220}, height = {mode = .Fixed, value = 30}, padding = {left = 8, right = 8, top = 5, bottom = 5}}, font_size = 13}
Text_Input_Result :: struct {changed, submitted, focused, gained_focus, lost_focus, composing: bool, selection: Text_Selection, response: Response}
text_input :: proc(buffer: ^[dynamic]u8, config: Text_Input_Config = DEFAULT_TEXT_INPUT, id: ID = {}, ctx: ^Context = nil) -> Text_Input_Result
rich_text_assign_blocks :: proc(doc: ^Rich_Text, blocks: []Rich_Block) -> bool

Selectable_Text_Config  :: struct {using text: Text_Config, width, height: Axis_Sizing, padding: Insets, multiline: bool}
DEFAULT_SELECTABLE_TEXT :: Selectable_Text_Config{text = {font_size = 13}}
selectable_text :: proc(value: string, config: Selectable_Text_Config = DEFAULT_SELECTABLE_TEXT, id: ID = {}, ctx: ^Context = nil) -> Text_Input_Result

Search_Input_Config  :: struct {using input: Text_Input_Config, show_clear: bool}
DEFAULT_SEARCH_INPUT :: Search_Input_Config{input = {box = {width = {mode = .Fixed, value = 220}, height = {mode = .Fixed, value = 30}, padding = {left = 8, right = 4, top = 5, bottom = 5}}, font_size = 13, placeholder = "Search..."}, show_clear = true}
Search_Input_Result  :: struct {using text: Text_Input_Result, cleared: bool}
search_input :: proc(buffer: ^[dynamic]u8, config: Search_Input_Config = DEFAULT_SEARCH_INPUT, id: ID = {}, ctx: ^Context = nil) -> Search_Input_Result

Number_Input_State  :: struct {draft: [dynamic]u8, synced: bool, last_value: f64}
Number_Input_Config :: struct {using box: Box_Config, min_value, max_value: Maybe(f64), step: f64, precision: int, integer, show_steppers, read_only, disabled: bool, font: Font, font_size: u16}
DEFAULT_NUMBER_INPUT :: Number_Input_Config{box = {width = {mode = .Fixed, value = 140}, height = {mode = .Fixed, value = 30}, padding = {left = 8, right = 4, top = 5, bottom = 5}}, step = 1, precision = 2, show_steppers = true, font_size = 13}
Number_Input_Result  :: struct {changed, draft_changed, submitted, invalid, focused: bool}
number_input :: proc(value: ^f64, edit_state: ^Number_Input_State, config: Number_Input_Config = DEFAULT_NUMBER_INPUT, id: ID = {}, ctx: ^Context = nil) -> Number_Input_Result
```

## Virtual collections

[Collections](../../src/widgets.odin)

```odin
Scroll_Strategy :: enum u8 {Nearest, Top, Center, Bottom}
Multi_Selection :: struct {items: [dynamic]int, anchor: int}
multi_selection_contains :: proc(sel: ^Multi_Selection, item: int) -> bool
multi_selection_clear :: proc(sel: ^Multi_Selection)
multi_selection_set_single :: proc(sel: ^Multi_Selection, item: int)
multi_selection_toggle :: proc(sel: ^Multi_Selection, item: int)
multi_selection_select_range :: proc(sel: ^Multi_Selection, start_item, end_item: int, count: int = 0, source_rows: []int = nil)

DEFAULT_VIRTUAL_ROW_HEIGHT :: f32(28)
virtual_row_span :: proc(row, count: int, row_height: f32, row_offsets: []f32 = nil) -> (top, height: f32)
virtual_total_height :: proc(count: int, row_height: f32, row_offsets: []f32 = nil) -> f32
virtual_visible_range :: proc(count: int, row_height: f32, row_offsets: []f32, scroll_y, viewport_h: f32, overscan: int = 2) -> (first, last: int)
virtual_scroll_to_row :: proc(viewport_id: Element_ID, row_top, row_height: f32, strategy: Scroll_Strategy = .Nearest, ctx: ^Context = nil)

Virtual_List_Config  :: struct {using pane: Scroll_Pane_Config, row_height: f32, row_offsets: []f32, overscan, load_more_threshold: int, multi_selection: ^Multi_Selection, source_rows: []int, color_row_even, color_row_odd, color_row_hovered, color_row_selected: Color, row_padding: Insets, has_row_padding: bool, focus_id: Element_ID}
DEFAULT_VIRTUAL_LIST :: Virtual_List_Config{pane = {box = {width = {mode = .Grow}, height = {mode = .Fixed, value = 240}, layout_direction = .TopToBottom}, scroll = {vertical = true}, scroll_bar = true, scroll_bar_config = DEFAULT_SCROLLBAR}, row_height = 28, overscan = 2}
Virtual_List_Scope   :: struct {...}
Virtual_List_Result  :: struct {first, last: int, changed, activated, near_end, focused: bool, clicked_row: int}
virtual_list :: proc(scope: ^Virtual_List_Scope, count: int, selected: ^int, config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST, id: ID = {}, ctx: ^Context = nil) -> Virtual_List_Result
open_virtual_list :: proc(scope: ^Virtual_List_Scope, count: int, selected: ^int, config: Virtual_List_Config = DEFAULT_VIRTUAL_LIST, id: ID = {}, ctx: ^Context = nil) -> (Virtual_List_Result, bool)
close_virtual_list :: proc(scope: ^Virtual_List_Scope)
list_row :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool
open_list_row :: proc(scope: ^Virtual_List_Scope, row: int, ink: ^RGBA = nil) -> bool
close_list_row :: proc(scope: ^Virtual_List_Scope)

Table_Column  :: struct {title: string, width, min_width, weight: f32, sortable, resizable: bool, alignment: Text_Alignment}
Table_Config  :: struct {using box: Box_Config, columns: []Table_Column, column_widths: []f32, source_rows: []int, row_keys: []u64, header_height, row_height: f32, row_offsets: []f32, overscan: int, scroll_bar: bool, scroll_bar_config: Scrollbar_Config, horizontal_scroll: bool, multi_selection: ^Multi_Selection, load_more_threshold: int}
DEFAULT_TABLE :: Table_Config{box = {width = {mode = .Grow}, height = {mode = .Fixed, value = 260}}, header_height = 28, row_height = 26, overscan = 2, scroll_bar = true, scroll_bar_config = DEFAULT_SCROLLBAR}
Table_Scope   :: struct {...}
Table_Result  :: struct {first, last: int, changed, activated, sort_changed, column_resized, near_end, focused: bool}
table_source_row :: proc(scope: ^Table_Scope, display_row: int) -> int
table :: proc(scope: ^Table_Scope, count: int, selected: ^int, sort_column: ^int = nil, sort_descending: ^bool = nil, config: Table_Config = DEFAULT_TABLE, id: ID = {}, ctx: ^Context = nil) -> Table_Result
open_table :: proc(scope: ^Table_Scope, count: int, selected: ^int, sort_column: ^int = nil, sort_descending: ^bool = nil, config: Table_Config = DEFAULT_TABLE, id: ID = {}, ctx: ^Context = nil) -> (Table_Result, bool)
close_table :: proc(scope: ^Table_Scope)
table_row :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool
open_table_row :: proc(scope: ^Table_Scope, row: int, ink: ^RGBA = nil) -> bool
close_table_row :: proc(scope: ^Table_Scope)
table_cell :: proc(scope: ^Table_Scope, col: int) -> bool
open_table_cell :: proc(scope: ^Table_Scope, col: int) -> bool
close_table_cell :: proc(scope: ^Table_Scope)

Tree_Node    :: struct {parent: int, has_children: bool}
Tree_Config  :: struct {using box: Box_Config, row_height, indent: f32, overscan: int, scroll_bar: bool, scroll_bar_config: Scrollbar_Config}
DEFAULT_TREE :: Tree_Config{box = {width = {mode = .Grow}, height = {mode = .Fixed, value = 220}}, row_height = 26, indent = 16, overscan = 2, scroll_bar = true, scroll_bar_config = DEFAULT_SCROLLBAR}
Tree_Scope   :: struct {...}
Tree_Result  :: struct {first, last: int, changed, activated: bool, toggled_node: int, focused: bool}
tree_node_index :: proc(scope: ^Tree_Scope, visible_row: int) -> int
tree_node_depth :: proc(scope: ^Tree_Scope, visible_row: int) -> int
tree :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, expanded: []bool, selected_node: ^int, config: Tree_Config = DEFAULT_TREE, id: ID = {}, ctx: ^Context = nil) -> Tree_Result
open_tree :: proc(scope: ^Tree_Scope, nodes: []Tree_Node, expanded: []bool, selected_node: ^int, config: Tree_Config = DEFAULT_TREE, id: ID = {}, ctx: ^Context = nil) -> (Tree_Result, bool)
close_tree :: proc(scope: ^Tree_Scope)
tree_row :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool
open_tree_row :: proc(scope: ^Tree_Scope, row: int, ink: ^RGBA = nil) -> bool
close_tree_row :: proc(scope: ^Tree_Scope)
```

## Themes, shapes, fonts, images, and motion

[Theme](../../src/theme.odin) · [UI & Shapes](../../src/ui.odin) · [Fonts](../../src/fonts.odin) · [Images](../../src/image_loader.odin) · [Animation](../../src/animation.odin)

```odin
RGBA  :: [4]f32
Color :: union {RGBA, Gradient}
srgb_to_linear_f32 :: proc(encoded: f32) -> f32
color_from_srgb :: proc(encoded: RGBA) -> RGBA

Theme_Mode      :: enum {Dark, Light, Unchanged}
Theme_Palette   :: struct {...}
Theme           :: struct {name: string, dark, light: Theme_Palette}
GRUVBOX         :: Theme{...}
Theme_Selection :: union {Theme, Theme_Mode}
set_theme :: proc(selection: Theme_Selection, mode: Theme_Mode = .Unchanged, ctx: ^Context = nil)
get_palette :: proc(ctx: ^Context = nil) -> Theme_Palette

Border :: struct {inset: f32, width: Insets, color: Color}
Shadow :: struct {color: Color, offset: [2]f32, blur, spread: f32, inset: bool}
Gradient_Kind       :: enum {None, Linear}
GRADIENT_STOP_MAX   :: 4
Gradient_Stop       :: struct {color: Color, offset: f32}
Gradient_Color_Stop :: struct {color: RGBA, offset: f32}
Gradient            :: struct {kind: Gradient_Kind, stops: [GRADIENT_STOP_MAX]Gradient_Color_Stop, count: u8, angle_degrees: f32}
linear_gradient     :: proc{gradient_linear_solids, gradient_linear_colors, gradient_linear_stops}

Shape_Space     :: enum u8 {Local, Normalized}
Shape_Direction :: enum u8 {Up, Down, Left, Right}
Shape_Layer     :: enum u8 {Background, Foreground}
draw_rect :: proc(bounds: Bounds, color: Color, radii: Corner_Radius = {}, space: Shape_Space = .Local, layer: Shape_Layer = .Background, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
draw_custom :: proc(paint: Custom_Paint_Proc, data: $T, layer: Shape_Layer = .Background, ctx: ^Context = nil)
paint_canvas_rect :: proc(canvas: ^Paint_Canvas, bounds: Bounds, color: Color, radii: Corner_Radius = {}, space: Shape_Space = .Local)
paint_canvas_border :: proc(canvas: ^Paint_Canvas, bounds: Bounds, radii: Corner_Radius, border: Border)
paint_canvas_line :: proc(canvas: ^Paint_Canvas, a, b: [2]f32, color: Color, thickness: f32 = 1, cap: bool = true, space: Shape_Space = .Local)
paint_canvas_arc :: proc(canvas: ^Paint_Canvas, center: [2]f32, radius, start_angle, sweep_angle: f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local)
paint_canvas_circle :: proc(canvas: ^Paint_Canvas, center: [2]f32, radius: f32, color: Color, stroke_width: f32 = 0, space: Shape_Space = .Local)
draw_line :: proc(a, b: [2]f32, color: Color, thickness: f32 = 1, cap: bool = true, space: Shape_Space = .Local, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
draw_polyline :: proc(points: [][2]f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local, ctx: ^Context = nil)
draw_triangle :: proc(p0, p1, p2: [2]f32, color: Color, stroke_width: f32 = 0, corner_radius: f32 = 0, space: Shape_Space = .Local, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
draw_arc :: proc(center: [2]f32, radius: f32, start_angle, sweep_angle: f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
draw_circle :: proc(center: [2]f32, radius: f32, color: Color, stroke_width: f32 = 0, space: Shape_Space = .Local, layer: Shape_Layer = .Background, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
draw_ring :: proc(center: [2]f32, radius: f32, color: Color, thickness: f32 = 2, space: Shape_Space = .Local, layer: Shape_Layer = .Background, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
draw_diamond :: proc(center, half_size: [2]f32, color: Color, corner_radius: f32 = 0, stroke_width: f32 = 0, space: Shape_Space = .Local, layer: Shape_Layer = .Background, ctx: ^Context = nil, op: Shape_Combine_Op = .Union, smooth_radius: f32 = 0)
shape_group :: proc(config: Shape_Group_Config = {}, layer: Shape_Layer = .Background, ctx: ^Context = nil) -> bool
draw_checkmark :: proc(color: Color, thickness: f32 = 2, ctx: ^Context = nil)
draw_chevron :: proc(direction: Shape_Direction, color: Color, thickness: f32 = 1.75, ctx: ^Context = nil)
draw_cross :: proc(color: Color, thickness: f32 = 1.75, ctx: ^Context = nil)

Text_Wrap_Mode :: enum {Words, Newlines, None}
Text_Alignment :: enum {Left, Center, Right}
Text_Config    :: struct {color: Color, font: Font, font_size, letter_spacing, line_height: u16, wrap_mode: Text_Wrap_Mode, alignment: Text_Alignment, ellipsis, unscaled_text, right_to_left: bool}
text :: proc(value: string, config: Text_Config = {}, ctx: ^Context = nil)

Font :: u16
DEFAULT_FONT :: 0
INVALID_FONT :: max(u16)
DEFAULT_FONT_POINT_SIZE :: 20
Font_Hinting :: enum {Default, Light}
load_font :: proc(path: cstring, point_size: f32 = DEFAULT_FONT_POINT_SIZE, ctx: ^Context = nil, hinting: Font_Hinting = .Default) -> (Font, Error)
load_font_face :: proc(path: cstring, face_index: int, point_size: f32 = DEFAULT_FONT_POINT_SIZE, ctx: ^Context = nil, hinting: Font_Hinting = .Default) -> (Font, Error)
load_font_data :: proc(data: []u8, point_size: f32 = DEFAULT_FONT_POINT_SIZE, ctx: ^Context = nil) -> (Font, Error)
destroy_font :: proc(font: Font, ctx: ^Context = nil) -> Error
add_font_fallback :: proc(primary, fallback: Font, ctx: ^Context = nil) -> bool
set_default_font :: proc(font: Font, ctx: ^Context = nil) -> Error
get_default_font :: proc(ctx: ^Context = nil) -> Font

Image_Handle         :: int
INVALID_IMAGE_HANDLE :: 0
Image_Status         :: enum {Invalid, Loading, Ready, Failed}
Image_Fit            :: enum u8 {Stretch, Cover}
image_fit :: proc(image: Image_Handle, width_max: f32 = 200.0, height_max: f32 = 200.0, width_min: f32 = 0.0, height_min: f32 = 0.0, ctx: ^Context = nil) -> Sizing
load_image :: proc(path: cstring, mipmaps := true, ctx: ^Context = nil) -> Image_Handle
load_image_rgba :: proc(pixels: []u8, width, height: i32, premultiplied := false, ctx: ^Context = nil) -> Image_Handle
load_images :: proc(paths: []string, mipmaps := true, ctx: ^Context = nil) -> []Image_Handle
get_image_status :: proc(handle: Image_Handle, ctx: ^Context = nil) -> Image_Status
destroy_image :: proc(handle: Image_Handle, ctx: ^Context = nil)
get_image_size :: proc(handle: Image_Handle, ctx: ^Context = nil) -> (f32, f32)

FRAME_DT_MAX :: f32(0.05)
get_frame_dt :: proc(ctx: ^Context = nil) -> f32
get_frame_time :: proc(ctx: ^Context = nil) -> f64
advance_time :: proc(dt_seconds: f32, ctx: ^Context = nil)
schedule_frame_in :: proc(delay_seconds: f32, ctx: ^Context = nil)
animate_f32 :: proc(id: ID, target: f32, half_life_ms: f32 = 50, ctx: ^Context = nil) -> f32
Spring_Config :: struct {duration, bounce: f32, effect: bool}
Spring_F32 :: struct {value, velocity: f32}
step_spring :: proc(spring: ^Spring_F32, target, dt: f32, config := DEFAULT_SPRING) -> (settled: bool)
animate_spring_f32 :: proc(id: ID, target: f32, config := DEFAULT_SPRING, ctx: ^Context = nil) -> f32
scaled_text_size :: proc(size: u16, ctx: ^Context = nil) -> u16
```
