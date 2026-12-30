#+build linux
package platform

import "core:c"
import "core:fmt"
import "core:sys/linux"
import "core:sys/posix"

// Linux evdev + inotify zero-polling Gamepad backend.
// Scans /dev/input/event0..63 on init and whenever inotify reports a new/removed
// device in /dev/input, reading non-blocking input_event packets each frame.

@(private = "file")
EV_SYN :: u16(0x00)
@(private = "file")
EV_KEY :: u16(0x01)
@(private = "file")
EV_ABS :: u16(0x03)
@(private = "file")
EV_FF  :: u16(0x15)

@(private = "file")
FF_RUMBLE :: u16(0x50)

@(private = "file")
Linux_FF_Trigger :: struct {
	button:   u16,
	interval: u16,
}

@(private = "file")
Linux_FF_Replay :: struct {
	length: u16,
	delay:  u16,
}

@(private = "file")
Linux_FF_Rumble_Effect :: struct {
	strong_magnitude: u16,
	weak_magnitude:   u16,
}

@(private = "file")
Linux_FF_Effect :: struct {
	type:      u16,
	id:        i16,
	direction: u16,
	trigger:   Linux_FF_Trigger,
	replay:    Linux_FF_Replay,
	u:         struct #raw_union {
		rumble: Linux_FF_Rumble_Effect,
		_pad:   [32]u8,
	},
}

@(private = "file")
EVIOCSFF :: c.ulong((u32(1) << 30) | (size_of(Linux_FF_Effect) << 16) | (u32('E') << 8) | 0x80)

@(private = "file")
BTN_SOUTH  :: u16(0x130)
@(private = "file")
BTN_EAST   :: u16(0x131)
@(private = "file")
BTN_NORTH  :: u16(0x133)
@(private = "file")
BTN_WEST   :: u16(0x134)
@(private = "file")
BTN_TL     :: u16(0x136)
@(private = "file")
BTN_TR     :: u16(0x137)
@(private = "file")
BTN_SELECT :: u16(0x13a)
@(private = "file")
BTN_START  :: u16(0x13b)
@(private = "file")
BTN_MODE   :: u16(0x13c)
@(private = "file")
BTN_THUMBL :: u16(0x13d)
@(private = "file")
BTN_THUMBR :: u16(0x13e)
@(private = "file")
BTN_DPAD_UP    :: u16(0x220)
@(private = "file")
BTN_DPAD_DOWN  :: u16(0x221)
@(private = "file")
BTN_DPAD_LEFT  :: u16(0x222)
@(private = "file")
BTN_DPAD_RIGHT :: u16(0x223)

@(private = "file")
ABS_X     :: u16(0x00)
@(private = "file")
ABS_Y     :: u16(0x01)
@(private = "file")
ABS_Z     :: u16(0x02)
@(private = "file")
ABS_RX    :: u16(0x03)
@(private = "file")
ABS_RY    :: u16(0x04)
@(private = "file")
ABS_RZ    :: u16(0x05)
@(private = "file")
ABS_HAT0X :: u16(0x10)
@(private = "file")
ABS_HAT0Y :: u16(0x11)
@(private = "file")
ABS_CNT   :: 0x40

@(private = "file")
Linux_Input_Event :: struct {
	tv_sec:  c.long,
	tv_usec: c.long,
	type:    u16,
	code:    u16,
	value:   i32,
}

@(private = "file")
Linux_Input_Absinfo :: struct {
	value:      i32,
	minimum:    i32,
	maximum:    i32,
	fuzz:       i32,
	flat:       i32,
	resolution: i32,
}

@(private = "file")
evdev_ior :: #force_inline proc(type_ch: u32, nr: u32, size: u32) -> c.ulong {
	return c.ulong((u32(2) << 30) | (size << 16) | (type_ch << 8) | nr)
}

@(private = "file")
EVIOCGNAME_128 :: c.ulong((u32(2) << 30) | (128 << 16) | (u32('E') << 8) | 0x06)

@(private = "file")
evdev_eviocgbit :: #force_inline proc(ev_type: u32, size: u32) -> c.ulong {
	return evdev_ior(u32('E'), 0x20 + ev_type, size)
}

@(private = "file")
evdev_eviocgabs :: #force_inline proc(axis: u32) -> c.ulong {
	return evdev_ior(u32('E'), 0x40 + axis, size_of(Linux_Input_Absinfo))
}

@(private = "file")
evdev_bit_is_set :: #force_inline proc(bits: []u8, bit: u16) -> bool {
	idx := int(bit / 8)
	if idx >= len(bits) {return false}
	return (bits[idx] & (u8(1) << (bit % 8))) != 0
}

@(private = "file")
Linux_Gamepad_Slot :: struct {
	fd:        posix.FD,
	event_num: i32,
	can_write: bool,
	ff_id:     i16,
	abs_info:  [ABS_CNT]Linux_Input_Absinfo,
	has_abs:   [ABS_CNT]bool,
	prev_btns: Gamepad_Buttons,
	state:     Gamepad_State,
}

Gamepad_Manager :: struct {
	slots:      [GAMEPAD_MAX]Linux_Gamepad_Slot,
	inotify_fd: linux.Fd,
	watch_wd:   linux.Wd,
	next_id:    u32,
	inited:     bool,
}

foreign import libc "system:c"
@(private = "file")
foreign libc {
	@(link_name = "ioctl")
	evdev_ioctl :: proc "c" (fd: posix.FD, req: c.ulong, arg: rawptr) -> c.int ---
}

gamepad_manager_init :: proc(m: ^Gamepad_Manager) {
	if m == nil || m.inited {return}
	m.inited = true
	m.next_id = 1
	for &s in m.slots {
		s.fd = -1
		s.event_num = -1
	}
	m.inotify_fd = -1
	if ifd, err := linux.inotify_init1({.NONBLOCK, .CLOEXEC}); err == .NONE {
		m.inotify_fd = ifd
		if wd, werr := linux.inotify_add_watch(ifd, "/dev/input", {.CREATE, .ATTRIB, .DELETE}); werr == .NONE {
			m.watch_wd = wd
		}
	}
	gamepad_scan_devices(m)
}

gamepad_manager_destroy :: proc(m: ^Gamepad_Manager) {
	if m == nil || !m.inited {return}
	for &s in m.slots {
		if s.fd >= 0 {
			_ = posix.close(s.fd)
			s.fd = -1
		}
	}
	if m.inotify_fd >= 0 {
		_ = linux.close(m.inotify_fd)
		m.inotify_fd = -1
	}
	m^ = {}
}

@(private = "file")
gamepad_normalize_axis :: proc(info: Linux_Input_Absinfo, val: i32, is_trigger: bool) -> f32 {
	span := f32(info.maximum - info.minimum)
	if span <= 0 {return 0}
	if is_trigger {
		t := clamp(f32(val - info.minimum) / span, 0, 1)
		return t < 0.03 ? 0 : t
	}
	center := f32(info.minimum + info.maximum) * 0.5
	half := span * 0.5
	norm := clamp((f32(val) - center) / half, -1, 1)
	dz := max(f32(info.flat) / half, f32(0.08))
	if abs(norm) < dz {return 0}
	sign := norm < 0 ? f32(-1) : f32(1)
	return sign * clamp((abs(norm) - dz) / (1.0 - dz), 0, 1)
}

@(private = "file")
gamepad_try_open :: proc(m: ^Gamepad_Manager, event_num: i32) {
	for &s in m.slots {
		if s.fd >= 0 && s.event_num == event_num {return}
	}
	slot_idx := -1
	for i in 0 ..< GAMEPAD_MAX {
		if m.slots[i].fd < 0 {slot_idx = i; break}
	}
	if slot_idx < 0 {return}

	path_buf: [64]u8
	path_str := fmt.bprintf(path_buf[:len(path_buf) - 1], "/dev/input/event%d\x00", event_num)
	can_write := true
	fd := posix.open(cstring(raw_data(path_str)), {.RDWR, .NONBLOCK, .CLOEXEC})
	if fd < 0 {
		can_write = false
		fd = posix.open(cstring(raw_data(path_str)), {.NONBLOCK, .CLOEXEC})
	}
	if fd < 0 {return}

	ev_bits: [4]u8
	key_bits: [96]u8
	abs_bits: [8]u8
	if evdev_ioctl(fd, evdev_eviocgbit(0, len(ev_bits)), &ev_bits[0]) < 0 ||
	   evdev_ioctl(fd, evdev_eviocgbit(u32(EV_KEY), len(key_bits)), &key_bits[0]) < 0 ||
	   evdev_ioctl(fd, evdev_eviocgbit(u32(EV_ABS), len(abs_bits)), &abs_bits[0]) < 0 {
		_ = posix.close(fd)
		return
	}
	// Require standard gamepad button (BTN_SOUTH) + main stick axes (ABS_X, ABS_Y).
	is_gp := evdev_bit_is_set(ev_bits[:], EV_KEY) &&
	         evdev_bit_is_set(ev_bits[:], EV_ABS) &&
	         evdev_bit_is_set(key_bits[:], BTN_SOUTH) &&
	         evdev_bit_is_set(abs_bits[:], ABS_X) &&
	         evdev_bit_is_set(abs_bits[:], ABS_Y)
	if !is_gp {
		_ = posix.close(fd)
		return
	}

	s := &m.slots[slot_idx]
	s^ = {fd = fd, event_num = event_num, can_write = can_write, ff_id = -1}
	s.state.id = m.next_id
	m.next_id += 1
	s.state.connected = true
	if nlen := evdev_ioctl(fd, EVIOCGNAME_128, &s.state.name_buf[0]); nlen > 0 {
		// Trim trailing NUL byte.
		actual := int(nlen)
		for actual > 0 && s.state.name_buf[actual - 1] == 0 {actual -= 1}
		s.state.name_len = u8(min(actual, len(s.state.name_buf)))
	}
	for code in u16(0) ..< ABS_CNT {
		if !evdev_bit_is_set(abs_bits[:], code) {continue}
		info: Linux_Input_Absinfo
		if evdev_ioctl(fd, evdev_eviocgabs(u32(code)), &info) >= 0 {
			s.abs_info[code] = info
			s.has_abs[code] = true
		}
	}
	// Initialize resting axis values from EVIOCGABS.
	if s.has_abs[ABS_X]  {s.state.axes[.Left_X]        = gamepad_normalize_axis(s.abs_info[ABS_X],  s.abs_info[ABS_X].value,  false)}
	if s.has_abs[ABS_Y]  {s.state.axes[.Left_Y]        = gamepad_normalize_axis(s.abs_info[ABS_Y],  s.abs_info[ABS_Y].value,  false)}
	if s.has_abs[ABS_RX] {s.state.axes[.Right_X]       = gamepad_normalize_axis(s.abs_info[ABS_RX], s.abs_info[ABS_RX].value, false)}
	if s.has_abs[ABS_RY] {s.state.axes[.Right_Y]       = gamepad_normalize_axis(s.abs_info[ABS_RY], s.abs_info[ABS_RY].value, false)}
	if s.has_abs[ABS_Z]  {s.state.axes[.Left_Trigger]  = gamepad_normalize_axis(s.abs_info[ABS_Z],  s.abs_info[ABS_Z].value,  true)}
	if s.has_abs[ABS_RZ] {s.state.axes[.Right_Trigger] = gamepad_normalize_axis(s.abs_info[ABS_RZ], s.abs_info[ABS_RZ].value, true)}
}

@(private = "file")
gamepad_scan_devices :: proc(m: ^Gamepad_Manager) {
	for i in i32(0) ..< 64 {
		gamepad_try_open(m, i)
	}
}

@(private = "file")
gamepad_map_key :: proc(code: u16) -> (Gamepad_Button, bool) {
	switch code {
	case BTN_SOUTH:      return .A, true
	case BTN_EAST:       return .B, true
	case BTN_WEST:       return .X, true
	case BTN_NORTH:      return .Y, true
	case BTN_TL:         return .Left_Bumper, true
	case BTN_TR:         return .Right_Bumper, true
	case BTN_SELECT:     return .Back, true
	case BTN_START:      return .Start, true
	case BTN_MODE:       return .Guide, true
	case BTN_THUMBL:     return .Left_Thumb, true
	case BTN_THUMBR:     return .Right_Thumb, true
	case BTN_DPAD_UP:    return .DPad_Up, true
	case BTN_DPAD_DOWN:  return .DPad_Down, true
	case BTN_DPAD_LEFT:  return .DPad_Left, true
	case BTN_DPAD_RIGHT: return .DPad_Right, true
	}
	return .A, false
}

gamepad_manager_poll :: proc(m: ^Gamepad_Manager, out: ^[GAMEPAD_MAX]Gamepad_State) -> (connected_count: int, any_changed: bool) {
	if m == nil {return 0, false}
	if !m.inited {gamepad_manager_init(m)}

	// Drain non-blocking inotify events for hotplug / hot-unplug without polling.
	if m.inotify_fd >= 0 {
		ibuf: [1024]u8
		rescan := false
		for {
			n, err := linux.read(m.inotify_fd, ibuf[:])
			if err != .NONE || n <= 0 {break}
			rescan = true
		}
		if rescan {gamepad_scan_devices(m)}
	}

	evs: [32]Linux_Input_Event
	for i in 0 ..< GAMEPAD_MAX {
		s := &m.slots[i]
		if s.fd < 0 {
			out[i] = {}
			continue
		}
		for {
			n := posix.read(s.fd, cast([^]u8)&evs[0], size_of(evs))
			if n < 0 {
				err := posix.errno()
				if err == .EAGAIN || err == .EWOULDBLOCK {break}
				// Device unplugged (ENODEV / EIO).
				_ = posix.close(s.fd)
				s^ = {fd = -1, event_num = -1}
				any_changed = true
				break
			}
			if n == 0 {break}
			count := int(n) / size_of(Linux_Input_Event)
			for ei in 0 ..< count {
				ev := evs[ei]
				switch ev.type {
				case EV_KEY:
					if btn, ok := gamepad_map_key(ev.code); ok {
						if ev.value != 0 {
							s.state.buttons += {btn}
						} else {
							s.state.buttons -= {btn}
						}
						any_changed = true
					}
				case EV_ABS:
					if int(ev.code) < ABS_CNT && s.has_abs[ev.code] {
						info := s.abs_info[ev.code]
						switch ev.code {
						case ABS_X:  s.state.axes[.Left_X]        = gamepad_normalize_axis(info, ev.value, false); any_changed = true
						case ABS_Y:  s.state.axes[.Left_Y]        = gamepad_normalize_axis(info, ev.value, false); any_changed = true
						case ABS_RX: s.state.axes[.Right_X]       = gamepad_normalize_axis(info, ev.value, false); any_changed = true
						case ABS_RY: s.state.axes[.Right_Y]       = gamepad_normalize_axis(info, ev.value, false); any_changed = true
						case ABS_Z:  s.state.axes[.Left_Trigger]  = gamepad_normalize_axis(info, ev.value, true);  any_changed = true
						case ABS_RZ: s.state.axes[.Right_Trigger] = gamepad_normalize_axis(info, ev.value, true);  any_changed = true
						case ABS_HAT0X:
							s.state.buttons -= {.DPad_Left, .DPad_Right}
							if ev.value < 0 {s.state.buttons += {.DPad_Left}}
							if ev.value > 0 {s.state.buttons += {.DPad_Right}}
							any_changed = true
						case ABS_HAT0Y:
							s.state.buttons -= {.DPad_Up, .DPad_Down}
							if ev.value < 0 {s.state.buttons += {.DPad_Up}}
							if ev.value > 0 {s.state.buttons += {.DPad_Down}}
							any_changed = true
						}
					}
				case EV_SYN:
				}
			}
		}
		if s.fd >= 0 {
			s.state.pressed = s.state.buttons &~ s.prev_btns
			s.state.released = s.prev_btns &~ s.state.buttons
			s.prev_btns = s.state.buttons
			out[i] = s.state
			connected_count += 1
		} else {
			out[i] = {}
		}
	}
	return connected_count, any_changed
}


gamepad_manager_set_rumble :: proc(m: ^Gamepad_Manager, index: int, low_freq, high_freq: f32, duration_ms: u32) -> bool {
	if m == nil || index < 0 || index >= GAMEPAD_MAX {return false}
	s := &m.slots[index]
	if s.fd < 0 || !s.can_write {return false}

	strong := u16(clamp(low_freq, 0, 1) * 65535.0)
	weak := u16(clamp(high_freq, 0, 1) * 65535.0)
	eff := Linux_FF_Effect{
		type   = FF_RUMBLE,
		id     = s.ff_id,
		replay = {length = u16(min(duration_ms, 65535)), delay = 0},
	}
	eff.u.rumble = {strong_magnitude = strong, weak_magnitude = weak}
	if evdev_ioctl(s.fd, EVIOCSFF, &eff) < 0 {return false}
	s.ff_id = eff.id

	play := Linux_Input_Event{
		type  = EV_FF,
		code  = u16(s.ff_id),
		value = (strong > 0 || weak > 0) && duration_ms > 0 ? 1 : 0,
	}
	return posix.write(s.fd, cast([^]u8)&play, size_of(play)) == size_of(play)
}
