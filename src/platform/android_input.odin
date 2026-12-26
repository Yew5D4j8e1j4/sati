package platform

// Pure Android input & pixel-format helpers (host-compilable and unit-testable).

ANDROID_TOUCH_DOWN   :: i32(0)
ANDROID_TOUCH_MOVE   :: i32(1)
ANDROID_TOUCH_UP     :: i32(2)
ANDROID_TOUCH_CANCEL :: i32(3)

ANDROID_MOUSE_ENTER   :: i32(0)
ANDROID_MOUSE_MOVE    :: i32(1)
ANDROID_MOUSE_LEAVE   :: i32(2)
ANDROID_MOUSE_PRESS   :: i32(3)
ANDROID_MOUSE_RELEASE :: i32(4)
ANDROID_MOUSE_SCROLL  :: i32(5)

ANDROID_LIFECYCLE_RESUMED   :: i32(0)
ANDROID_LIFECYCLE_PAUSED    :: i32(1)
ANDROID_LIFECYCLE_STOPPED   :: i32(2)
ANDROID_LIFECYCLE_DESTROYED :: i32(3)

// Android KeyEvent.META_* flags
ANDROID_META_ALT_ON       :: i32(0x00000002)
ANDROID_META_ALT_RIGHT_ON :: i32(0x00000020)
ANDROID_META_SHIFT_ON     :: i32(0x00000001)
ANDROID_META_CTRL_ON      :: i32(0x00001000)
ANDROID_META_META_ON      :: i32(0x00010000)
ANDROID_META_CAPS_LOCK_ON :: i32(0x00100000)
ANDROID_META_NUM_LOCK_ON  :: i32(0x00200000)

// Android MotionEvent.BUTTON_* constants
ANDROID_BUTTON_PRIMARY   :: i32(1 << 0)
ANDROID_BUTTON_SECONDARY :: i32(1 << 1)
ANDROID_BUTTON_TERTIARY  :: i32(1 << 2)
ANDROID_BUTTON_BACK      :: i32(1 << 3)
ANDROID_BUTTON_FORWARD   :: i32(1 << 4)

android_meta_to_mods :: proc(meta: i32) -> (mods: Modifiers) {
	if (meta & ANDROID_META_SHIFT_ON) != 0     {mods += {.Shift}}
	if (meta & ANDROID_META_CTRL_ON) != 0      {mods += {.Ctrl}}
	if (meta & ANDROID_META_ALT_ON) != 0       {mods += {.Alt}}
	if (meta & ANDROID_META_META_ON) != 0      {mods += {.Super}}
	if (meta & ANDROID_META_CAPS_LOCK_ON) != 0 {mods += {.Caps_Lock}}
	if (meta & ANDROID_META_NUM_LOCK_ON) != 0  {mods += {.Num_Lock}}
	if (meta & ANDROID_META_ALT_RIGHT_ON) != 0 {mods += {.Alt_Graph}}
	return
}

android_button_to_mouse :: proc(button: i32) -> Mouse_Button {
	switch button {
	case ANDROID_BUTTON_SECONDARY: return .Right
	case ANDROID_BUTTON_TERTIARY:  return .Middle
	case ANDROID_BUTTON_BACK:      return .X1
	case ANDROID_BUTTON_FORWARD:   return .X2
	case:                          return .Left
	}
}

android_keycode_to_key :: proc(keycode: i32) -> Key {
	switch keycode {
	case 7:   return .Num_0
	case 8:   return .Num_1
	case 9:   return .Num_2
	case 10:  return .Num_3
	case 11:  return .Num_4
	case 12:  return .Num_5
	case 13:  return .Num_6
	case 14:  return .Num_7
	case 15:  return .Num_8
	case 16:  return .Num_9
	case 19:  return .Up
	case 20:  return .Down
	case 21:  return .Left
	case 22:  return .Right
	case 29:  return .A
	case 30:  return .B
	case 31:  return .C
	case 32:  return .D
	case 33:  return .E
	case 34:  return .F
	case 35:  return .G
	case 36:  return .H
	case 37:  return .I
	case 38:  return .J
	case 39:  return .K
	case 40:  return .L
	case 41:  return .M
	case 42:  return .N
	case 43:  return .O
	case 44:  return .P
	case 45:  return .Q
	case 46:  return .R
	case 47:  return .S
	case 48:  return .T
	case 49:  return .U
	case 50:  return .V
	case 51:  return .W
	case 52:  return .X
	case 53:  return .Y
	case 54:  return .Z
	case 55:  return .Comma
	case 56:  return .Period
	case 57:  return .Left_Alt
	case 58:  return .Right_Alt
	case 59:  return .Left_Shift
	case 60:  return .Right_Shift
	case 61:  return .Tab
	case 62:  return .Space
	case 66:  return .Enter
	case 67:  return .Backspace
	case 68:  return .Grave
	case 69:  return .Minus
	case 70:  return .Equal
	case 71:  return .Left_Bracket
	case 72:  return .Right_Bracket
	case 73:  return .Backslash
	case 74:  return .Semicolon
	case 75:  return .Apostrophe
	case 76:  return .Slash
	case 82:  return .Menu
	case 92:  return .Page_Up
	case 93:  return .Page_Down
	case 111: return .Escape
	case 112: return .Delete
	case 113: return .Left_Ctrl
	case 114: return .Right_Ctrl
	case 117: return .Left_Super
	case 118: return .Right_Super
	case 122: return .Home
	case 123: return .End
	case 124: return .Insert
	case 131: return .F1
	case 132: return .F2
	case 133: return .F3
	case 134: return .F4
	case 135: return .F5
	case 136: return .F6
	case 137: return .F7
	case 138: return .F8
	case 139: return .F9
	case 140: return .F10
	case 141: return .F11
	case 142: return .F12
	case 160: return .Keypad_Enter
	}
	return .None
}

// Compute the clamped bounding box of damage rects in pixel coordinates.
android_damage_bounds :: proc(damage: []Damage_Rect, width, height: int) -> (left, top, right, bottom: int, ok: bool) {
	if width <= 0 || height <= 0 {return 0, 0, 0, 0, false}
	if len(damage) == 0 {
		return 0, 0, width, height, true
	}
	l := width
	t := height
	r := 0
	b := 0
	for rect in damage {
		rl := clamp(rect.left, 0, width)
		rt := clamp(rect.top, 0, height)
		rr := clamp(rect.right, rl, width)
		rb := clamp(rect.bottom, rt, height)
		if rl < rr && rt < rb {
			if rl < l {l = rl}
			if rt < t {t = rt}
			if rr > r {r = rr}
			if rb > b {b = rb}
		}
	}
	if l >= r || t >= b {
		return 0, 0, width, height, true
	}
	return l, t, r, b, true
}

// Swizzle Sati CPU premultiplied 0xAARRGGBB pixels to Android WINDOW_FORMAT_RGBA_8888 (0xAABBGGRR)
// strictly inside the [left, right) x [top, bottom) rectangle.
android_swizzle_argb_to_rgba :: proc(
	dst: [^]u32,
	dst_stride: int,
	src: []u32,
	src_stride: int,
	left, top, right, bottom: int,
) {
	if dst == nil || dst_stride <= 0 || src_stride <= 0 || left >= right || top >= bottom {return}
	for y in top ..< bottom {
		src_row := y * src_stride
		dst_row := y * dst_stride
		if src_row + right > len(src) {break}
		for x in left ..< right {
			p := src[src_row + x]
			dst[dst_row + x] = (p & 0xFF00FF00) | ((p & 0x00FF0000) >> 16) | ((p & 0x000000FF) << 16)
		}
	}
}
