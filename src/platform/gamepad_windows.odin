#+build windows
package platform

import win32 "core:sys/windows"

// Windows Gamepad backend:
//   1. XInput (xinput1_4 / xinput1_3 / xinput9_1_0) for Xbox / XInput controllers + rumble.
//   2. WinMM joyGetPosEx (winmm.dll) automatic fallback for non-XInput HID/DirectInput
//      controllers (DualShock, DualSense, Switch Pro, 8BitDo D-Input, generic joysticks)
//      with ~0ms startup overhead (no COM/WinRT bloat).

@(private = "file")
XINPUT_GAMEPAD :: struct {
	wButtons:      u16,
	bLeftTrigger:  u8,
	bRightTrigger: u8,
	sThumbLX:      i16,
	sThumbLY:      i16,
	sThumbRX:      i16,
	sThumbRY:      i16,
}

@(private = "file")
XINPUT_STATE :: struct {
	dwPacketNumber: u32,
	Gamepad:        XINPUT_GAMEPAD,
}

@(private = "file")
XINPUT_VIBRATION :: struct {
	wLeftMotorSpeed:  u16,
	wRightMotorSpeed: u16,
}

@(private = "file")
JOYINFOEX :: struct {
	dwSize:         u32,
	dwFlags:        u32,
	dwXpos:         u32,
	dwYpos:         u32,
	dwZpos:         u32,
	dwRpos:         u32,
	dwUpos:         u32,
	dwVpos:         u32,
	dwButtons:      u32,
	dwButtonNumber: u32,
	dwPOV:          u32,
	dwReserved1:    u32,
	dwReserved2:    u32,
}

@(private = "file")
JOY_RETURNALL :: u32(0x000000FF)

@(private = "file")
XInput_Get_State_Proc :: proc "stdcall" (dwUserIndex: u32, pState: ^XINPUT_STATE) -> u32
@(private = "file")
XInput_Set_State_Proc :: proc "stdcall" (dwUserIndex: u32, pVibration: ^XINPUT_VIBRATION) -> u32
@(private = "file")
Joy_Get_Pos_Ex_Proc :: proc "stdcall" (uJoyID: u32, pji: ^JOYINFOEX) -> u32

Gamepad_Manager :: struct {
	dll:         win32.HMODULE,
	winmm_dll:   win32.HMODULE,
	get_state:   XInput_Get_State_Proc,
	set_state:   XInput_Set_State_Proc,
	joy_get_pos: Joy_Get_Pos_Ex_Proc,
	is_xinput:   [GAMEPAD_MAX]bool,
	prev_btns:   [GAMEPAD_MAX]Gamepad_Buttons,
	prev_pkt:    [GAMEPAD_MAX]u32,
	prev_conn:   [GAMEPAD_MAX]bool,
	inited:      bool,
}

gamepad_manager_init :: proc(m: ^Gamepad_Manager) {
	if m == nil || m.inited {return}
	m.inited = true
	dlls := [3]win32.wstring{
		win32.L("xinput1_4.dll"),
		win32.L("xinput1_3.dll"),
		win32.L("xinput9_1_0.dll"),
	}
	for name in dlls {
		h := win32.LoadLibraryW(name)
		if h != nil {
			fn := win32.GetProcAddress(h, "XInputGetState")
			if fn != nil {
				m.dll = h
				m.get_state = cast(XInput_Get_State_Proc)fn
				if sfn := win32.GetProcAddress(h, "XInputSetState"); sfn != nil {
					m.set_state = cast(XInput_Set_State_Proc)sfn
				}
				break
			}
			win32.FreeLibrary(h)
		}
	}
	if wm := win32.LoadLibraryW(win32.L("winmm.dll")); wm != nil {
		if jfn := win32.GetProcAddress(wm, "joyGetPosEx"); jfn != nil {
			m.winmm_dll = wm
			m.joy_get_pos = cast(Joy_Get_Pos_Ex_Proc)jfn
		} else {
			win32.FreeLibrary(wm)
		}
	}
}

gamepad_manager_destroy :: proc(m: ^Gamepad_Manager) {
	if m == nil || !m.inited {return}
	if m.dll != nil {
		win32.FreeLibrary(m.dll)
		m.dll = nil
	}
	if m.winmm_dll != nil {
		win32.FreeLibrary(m.winmm_dll)
		m.winmm_dll = nil
	}
	m^ = {}
}

@(private = "file")
xinput_norm_thumb :: proc(v: i16, dz: f32, invert: bool) -> f32 {
	norm := clamp(f32(v) / 32767.0, -1, 1)
	if invert {norm = -norm}
	if abs(norm) < dz {return 0}
	sign := norm < 0 ? f32(-1) : f32(1)
	return sign * clamp((abs(norm) - dz) / (1.0 - dz), 0, 1)
}

@(private = "file")
winmm_norm_axis :: proc(v: u32, dz: f32) -> f32 {
	norm := clamp((f32(v) - 32767.5) / 32767.5, -1, 1)
	if abs(norm) < dz {return 0}
	sign := norm < 0 ? f32(-1) : f32(1)
	return sign * clamp((abs(norm) - dz) / (1.0 - dz), 0, 1)
}

gamepad_manager_poll :: proc(m: ^Gamepad_Manager, out: ^[GAMEPAD_MAX]Gamepad_State) -> (connected_count: int, any_changed: bool) {
	if m == nil {return 0, false}
	if !m.inited {gamepad_manager_init(m)}

	for i in u32(0) ..< GAMEPAD_MAX {
		// 1. Try XInput first.
		xs: XINPUT_STATE
		if m.get_state != nil && m.get_state(i, &xs) == 0 {
			if !m.prev_conn[i] || !m.is_xinput[i] || xs.dwPacketNumber != m.prev_pkt[i] {
				any_changed = true
			}
			m.prev_conn[i] = true
			m.is_xinput[i] = true
			m.prev_pkt[i] = xs.dwPacketNumber

			gp := xs.Gamepad
			btns: Gamepad_Buttons
			if (gp.wButtons & 0x0001) != 0 {btns += {.DPad_Up}}
			if (gp.wButtons & 0x0002) != 0 {btns += {.DPad_Down}}
			if (gp.wButtons & 0x0004) != 0 {btns += {.DPad_Left}}
			if (gp.wButtons & 0x0008) != 0 {btns += {.DPad_Right}}
			if (gp.wButtons & 0x0010) != 0 {btns += {.Start}}
			if (gp.wButtons & 0x0020) != 0 {btns += {.Back}}
			if (gp.wButtons & 0x0040) != 0 {btns += {.Left_Thumb}}
			if (gp.wButtons & 0x0080) != 0 {btns += {.Right_Thumb}}
			if (gp.wButtons & 0x0100) != 0 {btns += {.Left_Bumper}}
			if (gp.wButtons & 0x0200) != 0 {btns += {.Right_Bumper}}
			if (gp.wButtons & 0x1000) != 0 {btns += {.A}}
			if (gp.wButtons & 0x2000) != 0 {btns += {.B}}
			if (gp.wButtons & 0x4000) != 0 {btns += {.X}}
			if (gp.wButtons & 0x8000) != 0 {btns += {.Y}}

			st := Gamepad_State{
				id        = i + 1,
				connected = true,
				buttons   = btns,
				pressed   = btns &~ m.prev_btns[i],
				released  = m.prev_btns[i] &~ btns,
				axes = {
					.Left_X        = xinput_norm_thumb(gp.sThumbLX, 0.24, false),
					.Left_Y        = xinput_norm_thumb(gp.sThumbLY, 0.24, true),
					.Right_X       = xinput_norm_thumb(gp.sThumbRX, 0.26, false),
					.Right_Y       = xinput_norm_thumb(gp.sThumbRY, 0.26, true),
					.Left_Trigger  = gp.bLeftTrigger > 30 ? f32(gp.bLeftTrigger - 30) / 225.0 : 0,
					.Right_Trigger = gp.bRightTrigger > 30 ? f32(gp.bRightTrigger - 30) / 225.0 : 0,
				},
			}
			label := "XInput Controller"
			copy(st.name_buf[:], label)
			st.name_len = u8(len(label))
			m.prev_btns[i] = btns
			out[i] = st
			connected_count += 1
			continue
		}

		// 2. Fallback to WinMM joyGetPosEx for non-XInput HID/DirectInput controllers (PS4/PS5/Switch/8BitDo D-Input).
		if m.joy_get_pos != nil {
			ji := JOYINFOEX{dwSize = size_of(JOYINFOEX), dwFlags = JOY_RETURNALL}
			if m.joy_get_pos(i, &ji) == 0 {
				btns: Gamepad_Buttons
				if (ji.dwButtons & (1 << 0)) != 0 {btns += {.X}}
				if (ji.dwButtons & (1 << 1)) != 0 {btns += {.A}}
				if (ji.dwButtons & (1 << 2)) != 0 {btns += {.B}}
				if (ji.dwButtons & (1 << 3)) != 0 {btns += {.Y}}
				if (ji.dwButtons & (1 << 4)) != 0 {btns += {.Left_Bumper}}
				if (ji.dwButtons & (1 << 5)) != 0 {btns += {.Right_Bumper}}
				if (ji.dwButtons & (1 << 8)) != 0 {btns += {.Back}}
				if (ji.dwButtons & (1 << 9)) != 0 {btns += {.Start}}
				if (ji.dwButtons & (1 << 10)) != 0 {btns += {.Left_Thumb}}
				if (ji.dwButtons & (1 << 11)) != 0 {btns += {.Right_Thumb}}
				if (ji.dwButtons & (1 << 12)) != 0 {btns += {.Guide}}
				// POV hat in hundredths of a degree (0=Up, 9000=Right, 18000=Down, 27000=Left, 65535=centered)
				if ji.dwPOV < 36000 {
					if ji.dwPOV <= 4500 || ji.dwPOV >= 31500 {btns += {.DPad_Up}}
					if ji.dwPOV >= 4500 && ji.dwPOV <= 13500 {btns += {.DPad_Right}}
					if ji.dwPOV >= 13500 && ji.dwPOV <= 22500 {btns += {.DPad_Down}}
					if ji.dwPOV >= 22500 && ji.dwPOV <= 31500 {btns += {.DPad_Left}}
				}
				st := Gamepad_State{
					id        = i + 1,
					connected = true,
					buttons   = btns,
					pressed   = btns &~ m.prev_btns[i],
					released  = m.prev_btns[i] &~ btns,
					axes = {
						.Left_X        = winmm_norm_axis(ji.dwXpos, 0.12),
						.Left_Y        = winmm_norm_axis(ji.dwYpos, 0.12),
						.Right_X       = winmm_norm_axis(ji.dwZpos, 0.12),
						.Right_Y       = winmm_norm_axis(ji.dwRpos, 0.12),
						.Left_Trigger  = clamp(f32(ji.dwUpos) / 65535.0, 0, 1),
						.Right_Trigger = clamp(f32(ji.dwVpos) / 65535.0, 0, 1),
					},
				}
				label := "DirectInput/HID Controller"
				copy(st.name_buf[:], label)
				st.name_len = u8(len(label))
				if !m.prev_conn[i] || m.is_xinput[i] || btns != m.prev_btns[i] {
					any_changed = true
				}
				m.prev_conn[i] = true
				m.is_xinput[i] = false
				m.prev_btns[i] = btns
				out[i] = st
				connected_count += 1
				continue
			}
		}

		if m.prev_conn[i] {any_changed = true}
		m.prev_conn[i] = false
		m.is_xinput[i] = false
		m.prev_btns[i] = {}
		out[i] = {}
	}
	return connected_count, any_changed
}

gamepad_manager_set_rumble :: proc(m: ^Gamepad_Manager, index: int, low_freq, high_freq: f32, _: u32) -> bool {
	if m == nil || index < 0 || index >= GAMEPAD_MAX || m.set_state == nil {return false}
	if !m.prev_conn[index] || !m.is_xinput[index] {return false}
	vib := XINPUT_VIBRATION{
		wLeftMotorSpeed  = u16(clamp(low_freq, 0, 1) * 65535.0),
		wRightMotorSpeed = u16(clamp(high_freq, 0, 1) * 65535.0),
	}
	return m.set_state(u32(index), &vib) == 0
}
