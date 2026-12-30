package platform

import "core:mem"
import "core:sync"

// -----------------------------------------------------------------------------
// Window types
// -----------------------------------------------------------------------------

Window_Handle :: distinct u64
INVALID_WINDOW :: Window_Handle(0)

Window_Role :: enum u8 {
	Toplevel,
	Dialog,
	Popup,   // Grabbing menu or dropdown
	Tooltip, // Non-grabbing transient popup
}

Window_Flag :: enum u8 {
	Resizable,
	Borderless,
	Transparent,
	Hidden,
	Modal,
	Always_On_Top,
}

Window_Flags :: bit_set[Window_Flag; u16]

Popup_Placement :: enum u8 {
	Below_Start, // Below anchor rect, left-aligned (default for dropdowns/menus)
	Below_End,   // Below anchor rect, right-aligned
	Above_Start, // Above anchor rect, left-aligned
	Above_End,   // Above anchor rect, right-aligned
	Right_Start, // Right of anchor rect, top-aligned (submenus)
	Left_Start,  // Left of anchor rect, top-aligned (submenus)
}

Window_Desc :: struct {
	title:           string,
	app_id:          string,
	width:           i32,
	height:          i32,
	min_w:           i32,
	min_h:           i32,
	max_w:           i32,
	max_h:           i32,
	role:            Window_Role,
	flags:           Window_Flags,
	parent:          Window_Handle,
	popup_anchor:    [4]i32, // x, y, w, h in parent logical coordinates
	popup_placement: Popup_Placement,
}

// Official xdg_positioner anchor & gravity enum values (xdg-shell.xml):
// 1=top, 2=bottom, 3=left, 4=right, 5=top_left, 6=bottom_left, 7=top_right, 8=bottom_right.
popup_wayland_anchor_gravity :: proc(placement: Popup_Placement) -> (anchor, gravity: u32) {
	switch placement {
	case .Below_Start: return 6, 8 // bottom_left anchor, bottom_right gravity
	case .Below_End:   return 8, 6 // bottom_right anchor, bottom_left gravity
	case .Above_Start: return 5, 7 // top_left anchor, top_right gravity
	case .Above_End:   return 7, 5 // top_right anchor, top_left gravity
	case .Right_Start: return 7, 8 // top_right anchor, bottom_right gravity
	case .Left_Start:  return 5, 6 // top_left anchor, bottom_left gravity
	}
	return 6, 8
}

// Computes screen-space popup top-left coordinates given an anchor rect {x, y, w, h},
// popup size {w, h}, preferred placement, and monitor work area {left, top, right, bottom}.
// Flips along the primary axis when constrained, then slides inside the work area.
popup_place_in_work_area :: proc(
	anchor: [4]i32,
	size: [2]i32,
	placement: Popup_Placement,
	work: [4]i32,
) -> [2]i32 {
	ax, ay := anchor[0], anchor[1]
	aw := max(anchor[2], i32(1))
	ah := max(anchor[3], i32(1))
	pw, ph := size[0], size[1]

	px, py: i32
	switch placement {
	case .Below_Start:
		px = ax
		py = ay + ah
		if py + ph > work[3] && ay - ph >= work[1] {py = ay - ph}
	case .Below_End:
		px = ax + aw - pw
		py = ay + ah
		if py + ph > work[3] && ay - ph >= work[1] {py = ay - ph}
	case .Above_Start:
		px = ax
		py = ay - ph
		if py < work[1] && ay + ah + ph <= work[3] {py = ay + ah}
	case .Above_End:
		px = ax + aw - pw
		py = ay - ph
		if py < work[1] && ay + ah + ph <= work[3] {py = ay + ah}
	case .Right_Start:
		px = ax + aw
		py = ay
		if px + pw > work[2] && ax - pw >= work[0] {px = ax - pw}
	case .Left_Start:
		px = ax - pw
		py = ay
		if px < work[0] && ax + aw + pw <= work[2] {px = ax + aw}
	}

	if px + pw > work[2] {px = max(work[0], work[2] - pw)}
	if py + ph > work[3] {py = max(work[1], work[3] - ph)}
	if px < work[0] {px = work[0]}
	if py < work[1] {py = work[1]}
	return {px, py}
}

Window_Geometry :: struct {
	logical_w: i32,
	logical_h: i32,
	pixel_w:   i32,
	pixel_h:   i32,
	scale:     f32,
}

Window_Hit_Region :: enum {
	Normal,
	Draggable,
	Resize_Top_Left,
	Resize_Top,
	Resize_Top_Right,
	Resize_Right,
	Resize_Bottom_Right,
	Resize_Bottom,
	Resize_Bottom_Left,
	Resize_Left,
}

Window_Hit_Test :: proc(user: rawptr, position: [2]f32) -> Window_Hit_Region

@(private)
window_hit_resize_edge :: proc(region: Window_Hit_Region) -> (Resize_Edge, bool) {
	switch region {
	case .Normal, .Draggable: return {}, false
	case .Resize_Top_Left:     return .Top_Left, true
	case .Resize_Top:          return .Top, true
	case .Resize_Top_Right:    return .Top_Right, true
	case .Resize_Right:        return .Right, true
	case .Resize_Bottom_Right: return .Bottom_Right, true
	case .Resize_Bottom:       return .Bottom, true
	case .Resize_Bottom_Left:  return .Bottom_Left, true
	case .Resize_Left:         return .Left, true
	}
	return {}, false
}

Resize_Edge :: enum u8 {
	Top,
	Bottom,
	Left,
	Right,
	Top_Left,
	Top_Right,
	Bottom_Left,
	Bottom_Right,
}

Window_State_Flag :: enum u8 {
	Maximized,
	Minimized,
	Fullscreen,
	Suspended,
}

Window_State_Flags :: bit_set[Window_State_Flag; u8]

Clipboard_Kind :: enum u8 {
	Clipboard,
	Primary,
}

Theme_Mode :: enum u8 {
	Unspecified,
	Light,
	Dark,
}

Insets :: struct {
	left:   f32,
	top:    f32,
	right:  f32,
	bottom: f32,
}

// -----------------------------------------------------------------------------
// Input types
// -----------------------------------------------------------------------------

Mouse_Button :: enum u8 {
	Left,
	Middle,
	Right,
	X1,
	X2,
}

Modifier :: enum u8 {
	Shift,
	Ctrl,
	Alt,
	Super,
	Caps_Lock,
	Num_Lock,
	Alt_Graph,
}

Modifiers :: bit_set[Modifier; u8]

PRIMARY_MODIFIER :: Modifier.Super when ODIN_OS == .Darwin else Modifier.Ctrl
WORD_MODIFIER    :: Modifier.Alt   when ODIN_OS == .Darwin else Modifier.Ctrl

Cursor_Kind :: enum u8 {
	Default,
	Pointer,
	Text,
	Resize_Horizontal,
	Resize_Vertical,
	Grab,
	Grabbing,
	Not_Allowed,
	Wait,
	Crosshair,
	Progress,
	Resize_Northwest_Southeast,
	Resize_Northeast_Southwest,
	Move,
	Resize_Northwest,
	Resize_North,
	Resize_Northeast,
	Resize_East,
	Resize_Southeast,
	Resize_South,
	Resize_Southwest,
	Resize_West,
	Context_Menu,
	Help,
	Cell,
	Vertical_Text,
	Alias,
	Copy,
	No_Drop,
	Resize_Column,
	Resize_Row,
	All_Scroll,
	Zoom_In,
	Zoom_Out,
	None,
}

Pointer_Kind :: enum u8 {
	Mouse,
	Touch,
	Pen,
}

Scroll_Phase :: enum u8 {
	None,
	Begin,
	Update,
	End,
}

Touch_Phase :: enum u8 {
	Down,
	Move,
	Up,
	Cancel,
}

Text_Input_Kind :: enum u8 {
	Text,
	Name,
	Email,
	Username,
	Password,
	Number,
	Search,
	URL,
}

Text_Capitalization :: enum u8 {
	Default,
	None,
	Sentences,
	Words,
	Characters,
}

Text_Return_Key :: enum u8 {
	Default,
	Done,
	Search,
	Next,
	Send,
	Go,
}

Scancode :: distinct u32

Key :: enum u16 {
	None,
	Space,
	Enter,
	Keypad_Enter,
	Tab,
	Backspace,
	Delete,
	Insert,
	Escape,
	Left,
	Right,
	Up,
	Down,
	Home,
	End,
	Page_Up,
	Page_Down,
	Left_Shift,
	Right_Shift,
	Left_Ctrl,
	Right_Ctrl,
	Left_Alt,
	Right_Alt,
	Left_Super,
	Right_Super,
	F1, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12,
	A, B, C, D, E, F, G, H, I, J, K, L, M,
	N, O, P, Q, R, S, T, U, V, W, X, Y, Z,
	Num_0, Num_1, Num_2, Num_3, Num_4, Num_5, Num_6, Num_7, Num_8, Num_9,
	Minus,
	Equal,
	Left_Bracket,
	Right_Bracket,
	Backslash,
	Semicolon,
	Apostrophe,
	Grave,
	Comma,
	Period,
	Slash,
	Menu,
}

is_modifier_key :: proc(key: Key) -> bool {
	#partial switch key {
	case .None, .Left_Shift, .Right_Shift, .Left_Ctrl, .Right_Ctrl,
	     .Left_Alt, .Right_Alt, .Left_Super, .Right_Super:
		return true
	}
	return false
}

key_name :: proc(key: Key) -> string {
	switch key {
	case .None:          return ""
	case .Space:         return "Space"
	case .Enter:         return "Return"
	case .Keypad_Enter:  return "Enter"
	case .Tab:           return "Tab"
	case .Backspace:     return "Backspace"
	case .Delete:        return "Del"
	case .Insert:        return "Ins"
	case .Escape:        return "Esc"
	case .Left:          return "Left"
	case .Right:         return "Right"
	case .Up:            return "Up"
	case .Down:          return "Down"
	case .Home:          return "Home"
	case .End:           return "End"
	case .Page_Up:       return "PgUp"
	case .Page_Down:     return "PgDown"
	case .Left_Shift, .Right_Shift: return "Shift"
	case .Left_Ctrl, .Right_Ctrl:   return "Ctrl"
	case .Left_Alt, .Right_Alt:     return "Alt"
	case .Left_Super, .Right_Super: return "Meta"
	case .F1:    return "F1"
	case .F2:    return "F2"
	case .F3:    return "F3"
	case .F4:    return "F4"
	case .F5:    return "F5"
	case .F6:    return "F6"
	case .F7:    return "F7"
	case .F8:    return "F8"
	case .F9:    return "F9"
	case .F10:   return "F10"
	case .F11:   return "F11"
	case .F12:   return "F12"
	case .A:     return "A"
	case .B:     return "B"
	case .C:     return "C"
	case .D:     return "D"
	case .E:     return "E"
	case .F:     return "F"
	case .G:     return "G"
	case .H:     return "H"
	case .I:     return "I"
	case .J:     return "J"
	case .K:     return "K"
	case .L:     return "L"
	case .M:     return "M"
	case .N:     return "N"
	case .O:     return "O"
	case .P:     return "P"
	case .Q:     return "Q"
	case .R:     return "R"
	case .S:     return "S"
	case .T:     return "T"
	case .U:     return "U"
	case .V:     return "V"
	case .W:     return "W"
	case .X:     return "X"
	case .Y:     return "Y"
	case .Z:     return "Z"
	case .Num_0: return "0"
	case .Num_1: return "1"
	case .Num_2: return "2"
	case .Num_3: return "3"
	case .Num_4: return "4"
	case .Num_5: return "5"
	case .Num_6: return "6"
	case .Num_7: return "7"
	case .Num_8: return "8"
	case .Num_9: return "9"
	case .Minus:         return "-"
	case .Equal:         return "="
	case .Left_Bracket:  return "["
	case .Right_Bracket: return "]"
	case .Backslash:     return "\\"
	case .Semicolon:     return ";"
	case .Apostrophe:    return "'"
	case .Grave:         return "`"
	case .Comma:         return ","
	case .Period:        return "."
	case .Slash:         return "/"
	case .Menu:          return "Menu"
	}
	return ""
}

// -----------------------------------------------------------------------------
// Normalized Event Stream & Queue
// -----------------------------------------------------------------------------

Event :: struct {
	window:       Window_Handle,
	timestamp_ns: u64,
	payload:      Event_Payload,
}

Event_App_Quit         :: struct {}
Event_Wake             :: struct {}
Event_Window_Resize    :: struct {geometry: Window_Geometry}
Event_Window_Expose    :: struct {}
Event_Window_Focus     :: struct {focused: bool}
Event_Window_Close     :: struct {}
Event_Window_Moved     :: struct {}
Event_Window_Hit_Test  :: struct {}
Event_Window_Minimized :: struct {}
Event_Window_State     :: struct {states: Window_State_Flags}
Event_Metrics_Changed  :: struct {}
Event_Screen_Keyboard  :: struct {visible: bool}

GAMEPAD_MAX :: 4

Gamepad_Button :: enum u8 {
	A,
	B,
	X,
	Y,
	Left_Bumper,
	Right_Bumper,
	Back,
	Start,
	Guide,
	Left_Thumb,
	Right_Thumb,
	DPad_Up,
	DPad_Down,
	DPad_Left,
	DPad_Right,
}

Gamepad_Buttons :: bit_set[Gamepad_Button; u32]

Gamepad_Axis :: enum u8 {
	Left_X,        // -1.0 (left) .. +1.0 (right)
	Left_Y,        // -1.0 (up)   .. +1.0 (down)
	Right_X,       // -1.0 (left) .. +1.0 (right)
	Right_Y,       // -1.0 (up)   .. +1.0 (down)
	Left_Trigger,  //  0.0        .. +1.0
	Right_Trigger, //  0.0        .. +1.0
}

Gamepad_State :: struct {
	id:        u32,
	connected: bool,
	name_buf:  [128]u8,
	name_len:  u8,
	buttons:   Gamepad_Buttons,
	pressed:   Gamepad_Buttons,
	released:  Gamepad_Buttons,
	axes:      [Gamepad_Axis]f32,
}

gamepad_name :: proc(gp: ^Gamepad_State) -> string {
	if gp == nil || gp.name_len == 0 {return ""}
	return string(gp.name_buf[:min(int(gp.name_len), len(gp.name_buf))])
}

Event_Pointer_Enter    :: struct {x, y: f32, kind: Pointer_Kind}
Event_Pointer_Leave    :: struct {kind: Pointer_Kind}
Event_Pointer_Move     :: struct {x, y: f32, kind: Pointer_Kind, left_down: bool, pressure: f32, tilt_x, tilt_y: f32}
Event_Pointer_Relative :: struct {dx, dy, dx_unaccel, dy_unaccel: f32}
Event_Pointer_Button   :: struct {x, y: f32, button: Mouse_Button, mods: Modifiers, pressed: bool, clicks: u8, kind: Pointer_Kind}
Event_Pointer_Wheel    :: struct {x, y, dx, dy, pixel_dx, pixel_dy: f32, mods: Modifiers, phase: Scroll_Phase}

Event_Touch           :: struct {id: u64, x, y: f32, normalized: bool, phase: Touch_Phase}
Event_Pinch           :: struct {scale: f32}
Event_Navigation_Back :: struct {}

Event_Key :: struct {
	key:      Key,
	scancode: Scancode,
	mods:     Modifiers,
	pressed:  bool,
	repeat:   bool,
	text:     [32]u8,
	text_len: u8,
}

Event_Text_Commit  :: struct {text: string, owner: u64, delete_before, delete_after: u32}
Event_Text_Preedit :: struct {text: string, cursor_begin, cursor_end: i32, owner: u64}

Event_Drop_Begin    :: struct {x, y: f32}
Event_Drop_Enter    :: struct {x, y: f32, mime_types: []string}
Event_Drop_Motion   :: struct {x, y: f32}
Event_Drop_File     :: struct {x, y: f32, path: string}
Event_Drop_Text     :: struct {x, y: f32, text: string}
Event_Drop_Complete :: struct {x, y: f32}
Event_Drop_Leave    :: struct {}

Event_Theme_Changed :: struct {mode: Theme_Mode}

Event_Payload :: union {
	Event_App_Quit,
	Event_Wake,
	Event_Window_Resize,
	Event_Window_Expose,
	Event_Window_Focus,
	Event_Window_Close,
	Event_Window_Moved,
	Event_Window_Hit_Test,
	Event_Window_Minimized,
	Event_Window_State,
	Event_Metrics_Changed,
	Event_Screen_Keyboard,
	Event_Pointer_Enter,
	Event_Pointer_Leave,
	Event_Pointer_Move,
	Event_Pointer_Relative,
	Event_Pointer_Button,
	Event_Pointer_Wheel,
	Event_Touch,
	Event_Pinch,
	Event_Navigation_Back,
	Event_Key,
	Event_Text_Commit,
	Event_Text_Preedit,
	Event_Drop_Begin,
	Event_Drop_Enter,
	Event_Drop_Motion,
	Event_Drop_File,
	Event_Drop_Text,
	Event_Drop_Complete,
	Event_Drop_Leave,
	Event_Theme_Changed,
}

Event_Sink :: struct {
	data: rawptr,
	push: proc(data: rawptr, ev: Event),
}

Event_Queue :: struct {
	mutex:  sync.Mutex,
	events: [dynamic]Event,
}

queue_init :: proc(q: ^Event_Queue, capacity := 64, allocator := context.allocator) {
	if q == nil {return}
	q.events = make([dynamic]Event, 0, capacity, allocator)
}

queue_destroy :: proc(q: ^Event_Queue) {
	if q == nil {return}
	sync.mutex_lock(&q.mutex)
	delete(q.events)
	q.events = nil
	sync.mutex_unlock(&q.mutex)
}

queue_push :: proc(q: ^Event_Queue, ev: Event) {
	if q == nil {return}
	sync.mutex_lock(&q.mutex)
	// Coalesce consecutive Window_Resize bursts for the same window so rapid compositor
	// resizes deliver the latest geometry instead of queuing stale intermediate sizes.
	if _, is_resize := ev.payload.(Event_Window_Resize); is_resize && len(q.events) > 0 {
		last := &q.events[len(q.events) - 1]
		if _, last_is_resize := last.payload.(Event_Window_Resize); last_is_resize && last.window == ev.window {
			last^ = ev
			sync.mutex_unlock(&q.mutex)
			return
		}
	}
	append(&q.events, ev)
	sync.mutex_unlock(&q.mutex)
}

queue_len :: proc(q: ^Event_Queue) -> int {
	if q == nil {return 0}
	sync.mutex_lock(&q.mutex)
	n := len(q.events)
	sync.mutex_unlock(&q.mutex)
	return n
}

queue_drain :: proc(q: ^Event_Queue, out: ^[dynamic]Event) -> int {
	if q == nil || out == nil {return 0}
	sync.mutex_lock(&q.mutex)
	n := len(q.events)
	if n > 0 {
		append(out, ..q.events[:])
		clear(&q.events)
	}
	sync.mutex_unlock(&q.mutex)
	return n
}

queue_clear :: proc(q: ^Event_Queue) {
	if q == nil {return}
	sync.mutex_lock(&q.mutex)
	clear(&q.events)
	sync.mutex_unlock(&q.mutex)
}

queue_sink :: proc(q: ^Event_Queue) -> Event_Sink {
	return {
		data = q,
		push = proc(data: rawptr, ev: Event) {
			queue_push(cast(^Event_Queue)data, ev)
		},
	}
}

// -----------------------------------------------------------------------------
// Surface Presenter (plain pixel-buffer handoff, zero renderer/raster dependency)
// -----------------------------------------------------------------------------

Pixel_Buffer :: struct {
	pixels: []u32, // Premultiplied 0xAARRGGBB
	width:  int,
	height: int,
	stride: int,   // Row stride in u32 pixels
}

Damage_Rect :: struct {
	left, top, right, bottom: int,
}

Presenter_Result :: enum u8 {
	Presented,
	Skipped_Transient,
	Failed,
	Busy,
}

Surface_Presenter :: struct {
	// Event-driven presenters report whether a target can be acquired without waiting.
	ready:          proc(data: rawptr) -> bool,
	data:           rawptr,
	acquire_target: proc(data: rawptr, width, height: int) -> (buf: Pixel_Buffer, front: Pixel_Buffer, slot_dirty: []Damage_Rect, full_paint: bool, ok: bool),
	present_target: proc(data: rawptr, buf: Pixel_Buffer, damage: []Damage_Rect, reveal_window: bool) -> Presenter_Result,
	commit_noop:    proc(data: rawptr),
	destroy:        proc(data: rawptr),
}

// -----------------------------------------------------------------------------
// Platform Backend API
// -----------------------------------------------------------------------------

Capability :: enum u8 {
	Native_File_Dialog,
	Native_Folder_Dialog,
	Native_Alert,
	Native_Color_Picker,
	Native_Menu_Bar,
	Native_Context_Menu,
	Native_Edit_Menu,
	Native_Selection_Handles,
	System_Tray,
	Primary_Selection,
	Clipboard_MIME,
	Touch_Screen,
	Haptics,
	Popup_Windows,
	Accessibility,
}

Capabilities :: bit_set[Capability; u32]

Metrics :: struct {
	safe_area:        Insets,
	keyboard_inset:   f32,
	keyboard_visible: bool,
	system_theme:     Theme_Mode,
	ui_scale:         f32,
	font_scale:       f32,
	reduced_motion:   bool,
	is_tablet:        bool,
}

Haptic_Kind :: enum u8 {
	Tap,
	Long_Press,
	Text_Handle_Move,
	Selection_Tick,
	Confirm,
	Reject,
}

Clipboard_Provide_Proc :: #type proc(mime_type: string, user_data: rawptr, allocator: mem.Allocator) -> ([]u8, bool)

External_Drag_Action :: enum u8 {
	None,
	Copy,
	Move,
	Ask,
}

External_Drag_Actions :: bit_set[External_Drag_Action; u8]

External_Drag_Offer :: struct {
	mime_type: string,
	payload:   []u8,
}

External_Drag_Provide_Proc :: #type proc(mime_type: string, user_data: rawptr, allocator: mem.Allocator) -> ([]u8, bool)

External_Drag_Status :: enum u8 {
	Idle,
	Active,
	Dropped,
	Finished,
	Cancelled,
}

External_Drag_Result :: struct {
	status:        External_Drag_Status,
	action:        External_Drag_Action,
	accepted_mime: string,
}

Text_Input_State :: struct {
	active:            bool,
	x, y, w, h:        f32,
	cursor_x:          f32,
	input_kind:        Text_Input_Kind,
	capitalization:    Text_Capitalization,
	autocorrect:       Maybe(bool),
	multiline:         bool,
	return_key:        Text_Return_Key,
	clear_composition: bool,
	owner:             u64,
	surrounding:       string,
	has_surrounding:   bool,
	cursor, anchor:    int,
	ime_changed_text:  bool,
}

Custom_Cursor_Image :: struct {
	pixels: []u8, // RGBA8 straight alpha
	width:  u32,
	height: u32,
	hot_x:  i32,
	hot_y:  i32,
	active: bool,
}

Output :: struct {
	cursor:          Cursor_Kind,
	custom_cursor:   Custom_Cursor_Image,
	capture_pointer: bool,
	text_input:      Text_Input_State,
}

Window_State_Action :: enum u8 {
	Maximize,
	Restore,
	Minimize,
	Raise,
}

Backend :: struct {
	data: rawptr,

	capabilities: proc(data: rawptr) -> Capabilities,
	metrics:      proc(data: rawptr) -> Metrics,

	poll_events:          proc(data: rawptr, sink: Event_Sink),
	wait_events:          proc(data: rawptr, timeout_ms: i32, sink: Event_Sink) -> bool,
	wake_up:              proc(data: rawptr),
	set_modal_frame_hook: proc(data: rawptr, hook: proc(user: rawptr) -> i32, user: rawptr),

	create_window:       proc(data: rawptr, desc: Window_Desc) -> (Window_Handle, bool),
	destroy_window:      proc(data: rawptr, handle: Window_Handle),
	window_geometry:     proc(data: rawptr, handle: Window_Handle) -> Window_Geometry,
	set_client_size:     proc(data: rawptr, handle: Window_Handle, size: [2]i32) -> bool,
	window_position:     proc(data: rawptr, handle: Window_Handle) -> ([2]i32, bool),
	set_window_position: proc(data: rawptr, handle: Window_Handle, position: [2]i32) -> bool,
	is_window_focused:   proc(data: rawptr, handle: Window_Handle) -> bool,
	set_visible:         proc(data: rawptr, handle: Window_Handle, visible: bool),
	set_title:           proc(data: rawptr, handle: Window_Handle, title: string),
	set_size_hints:      proc(data: rawptr, handle: Window_Handle, min_w, min_h, max_w, max_h: i32) -> bool,
	set_modal:           proc(data: rawptr, handle: Window_Handle, parent: Window_Handle, modal: bool) -> bool,
	set_window_hit_test: proc(data: rawptr, handle: Window_Handle, user: rawptr, hit_test: Window_Hit_Test),
	set_window_state:    proc(data: rawptr, handle: Window_Handle, action: Window_State_Action) -> bool,
	capture_pointer:     proc(data: rawptr, enabled: bool) -> bool,
	set_pointer_lock:    proc(data: rawptr, handle: Window_Handle, locked: bool) -> bool,
	start_system_move:   proc(data: rawptr, handle: Window_Handle) -> bool,
	start_system_resize: proc(data: rawptr, handle: Window_Handle, edge: Resize_Edge) -> bool,

	apply_output: proc(data: rawptr, handle: Window_Handle, out: ^Output),

	clipboard_get_text: proc(data: rawptr, kind: Clipboard_Kind, alloc: mem.Allocator) -> (string, bool),
	clipboard_set_text: proc(data: rawptr, kind: Clipboard_Kind, text: string) -> bool,
	clipboard_has_text: proc(data: rawptr, kind: Clipboard_Kind) -> bool,
	clipboard_get:      proc(data: rawptr, kind: Clipboard_Kind, mime: string, alloc: mem.Allocator) -> ([]u8, bool),
	clipboard_set:      proc(data: rawptr, kind: Clipboard_Kind, mimes: []string, provide: Clipboard_Provide_Proc, user_data: rawptr) -> bool,

	create_presenter:        proc(data: rawptr, handle: Window_Handle) -> (Surface_Presenter, bool),
	create_dmabuf_presenter: proc(data: rawptr, handle: Window_Handle) -> (DMABUF_Presenter, bool),

	shutdown: proc(data: rawptr),
}

// Zero-swapchain DMA-BUF buffer presenter (Linux Wayland zwp_linux_dmabuf_v1).
// Completely decoupled from Vulkan: the renderer exports DMA-BUF fds and hands
// them to import_buffer; the presenter owns wl_buffer.release, wp_viewport crop,
// xdg_surface.ack_configure, and wl_surface.damage_buffer/commit.
DMABUF_Buffer :: distinct u64
Sync_Timeline :: distinct u64

Sync_Points :: struct {
	acquire_timeline: Sync_Timeline,
	acquire_point:    u64,
	release_timeline: Sync_Timeline,
	release_point:    u64,
}

DMABUF_Plane :: struct {
	fd:     i32,
	offset: u32,
	stride: u32,
}

DMABUF_Buffer_Desc :: struct {
	width:       i32,
	height:      i32,
	drm_format:  u32,
	modifier:    u64,
	planes:      [4]DMABUF_Plane,
	plane_count: int,
}

DMABUF_Presenter :: struct {
	data:                   rawptr,
	wake:                   proc(data: rawptr),
	ready:                  proc(data: rawptr) -> bool,
	modifiers_for_format:   proc(data: rawptr, drm_format: u32) -> []u64,
	import_buffer:          proc(data: rawptr, desc: DMABUF_Buffer_Desc) -> (DMABUF_Buffer, bool),
	destroy_buffer:         proc(data: rawptr, buf: DMABUF_Buffer),
	buffer_busy:            proc(data: rawptr, buf: DMABUF_Buffer) -> bool,
	supports_explicit_sync: proc(data: rawptr) -> bool,
	import_timeline:        proc(data: rawptr, fd: i32) -> (Sync_Timeline, bool),
	destroy_timeline:       proc(data: rawptr, tl: Sync_Timeline),
	present_buffer:         proc(data: rawptr, buf: DMABUF_Buffer, active_w, active_h: i32, damage: []Damage_Rect, sync: Sync_Points = {}) -> Presenter_Result,
	commit_noop:            proc(data: rawptr),
}
