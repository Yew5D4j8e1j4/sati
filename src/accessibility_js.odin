#+build js
package sati

// Web/WASM ARIA Live-Region Accessibility Bridge.
// Announces focused Semantics_Node role + label to browser screen readers
// (NVDA, VoiceOver, Orca, TalkBack) via a visually-hidden ARIA live region.

@(private)
Platform_A11y_Bridge :: Web_ARIA_Bridge

@(private)
Web_ARIA_Bridge :: struct {
	last_focus_id: u64,
}

foreign import sati_web_a11y "sati_web"

@(private)
foreign sati_web_a11y {
	@(link_name = "a11y_announce")
	js_a11y_announce :: proc "contextless" (role: u32, label_ptr: rawptr, label_len: i32, state_bits: u32) ---
}

@(private)
web_aria_publish :: proc(state: ^State) {
	if state == nil || state.headless {return}
	b := &state.a11y_bridge
	cur_focus := state.interaction.focus.id.id
	if cur_focus != 0 && cur_focus != b.last_focus_id {
		for &node in state.semantics.completed {
			if node.id.id == cur_focus {
				lbl_ptr := len(node.label) > 0 ? raw_data(node.label) : nil
				js_a11y_announce(u32(node.role), lbl_ptr, i32(len(node.label)), u32(transmute(u16)node.state))
				break
			}
		}
		b.last_focus_id = cur_focus
	}
}
