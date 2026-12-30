#+build windows
package platform

import win32 "core:sys/windows"

// Windows XInput Gamepad backend (dynamically loads xinput1_4 / xinput1_3 / xinput9_1_0).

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
XInput_Get_State_Proc :: proc "stdcall" (dwUserIndex: u32, pState: ^XINPUT_STATE) -> u32

Gamepad_Manager :: struct {
	dll:       win32.HMODULE,
	get_state: XInput_Get_State_Proc,
	prev_btns: [GAMEPAD_MAX]Gamepad_Buttons,
	prev_pkt:  [GAMEPAD_MAX]u32,
	prev_conn: [GAMEPAD_MAX]bool,
	inited:    bool,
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
				return
			}
			win32.FreeLibrary(h)
		}
	}
}

gamepad_manager_destroy :: proc(m: ^Gamepad_Manager) {
	if m == nil || !m.inited {return}
	if m.dll != nil {
		win32.FreeLibrary(m.dll)
		m.dll = nil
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

gamepad_manager_poll :: proc(m: ^Gamepad_Manager, out: ^[GAMEPAD_MAX]Gamepad_State) -> (connected_count: int, any_changed: bool) {
	if m == nil {return 0, false}
	if !m.inited {gamepad_manager_init(m)}
	if m.get_state == nil {
		out^ = {}
		return 0, false
	}
	for i in u32(0) ..< GAMEPAD_MAX {
		xs: XINPUT_STATE
		if m.get_state(i, &xs) != 0 {
			if m.prev_conn[i] {any_changed = true}
			m.prev_conn[i] = false
			m.prev_btns[i] = {}
			out[i] = {}
			continue
		}
		if !m.prev_conn[i] || xs.dwPacketNumber != m.prev_pkt[i] {
			any_changed = true
		}
		m.prev_conn[i] = true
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
	}
	return connected_count, any_changed
}
