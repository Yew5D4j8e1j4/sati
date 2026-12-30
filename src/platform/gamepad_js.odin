#+build js
package platform

// Web/WASM Gamepad API backend (`navigator.getGamepads()` + `vibrationActuator`).
// Zero startup cost; lazy-initialized on first `get_gamepad` / `get_gamepad_all` call.

foreign import sati_web_gp "sati_web"

@(private)
foreign sati_web_gp {
	@(link_name = "gamepad_poll")
	js_gamepad_poll :: proc "contextless" (index: i32, out_axes: [^]f32, out_buttons: ^u32) -> i32 ---
	@(link_name = "gamepad_rumble")
	js_gamepad_rumble :: proc "contextless" (index: i32, low_freq, high_freq: f32, duration_ms: u32) -> i32 ---
}

Gamepad_Manager :: struct {
	initialized: bool,
	slots:       [GAMEPAD_MAX]Gamepad_State,
	prev_btns:   [GAMEPAD_MAX]Gamepad_Buttons,
}

gamepad_manager_init :: proc(m: ^Gamepad_Manager) {
	if m == nil || m.initialized {return}
	m.initialized = true
}

gamepad_manager_destroy :: proc(m: ^Gamepad_Manager) {
	if m == nil {return}
	m^ = {}
}

gamepad_manager_poll :: proc(m: ^Gamepad_Manager, out: ^[GAMEPAD_MAX]Gamepad_State) -> (connected_count: int, any_changed: bool) {
	if m == nil {return 0, false}
	if !m.initialized {gamepad_manager_init(m)}
	for i in 0 ..< GAMEPAD_MAX {
		axes: [6]f32
		btns: u32
		connected := js_gamepad_poll(i32(i), raw_data(&axes), &btns) != 0
		slot := &m.slots[i]
		if slot.connected != connected {any_changed = true}
		slot.connected = connected
		if !connected {
			slot.buttons = {}
			slot.pressed = {}
			slot.released = {}
			slot.axes = {}
			m.prev_btns[i] = {}
			if out != nil {out[i] = {}}
			continue
		}
		connected_count += 1
		new_btns := transmute(Gamepad_Buttons)btns
		if new_btns != slot.buttons {any_changed = true}
		slot.buttons = new_btns
		slot.pressed = new_btns &~ m.prev_btns[i]
		slot.released = m.prev_btns[i] &~ new_btns
		m.prev_btns[i] = new_btns
		new_axes := [Gamepad_Axis]f32{
			.Left_X        = axes[0],
			.Left_Y        = axes[1],
			.Right_X       = axes[2],
			.Right_Y       = axes[3],
			.Left_Trigger  = axes[4],
			.Right_Trigger = axes[5],
		}
		if new_axes != slot.axes {any_changed = true}
		slot.axes = new_axes
		if out != nil {out[i] = slot^}
	}
	return connected_count, any_changed
}

gamepad_manager_set_rumble :: proc(m: ^Gamepad_Manager, index: int, low_freq, high_freq: f32, duration_ms: u32) -> bool {
	if m == nil || index < 0 || index >= GAMEPAD_MAX {return false}
	if !m.initialized {gamepad_manager_init(m)}
	if !m.slots[index].connected {return false}
	return js_gamepad_rumble(i32(index), clamp(low_freq, 0, 1), clamp(high_freq, 0, 1), duration_ms) != 0
}
