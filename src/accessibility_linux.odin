#+build linux
package sati

import "core:c"
import "core:strings"

// Lazy Linux AT-SPI2 D-Bus Accessibility Bridge.
// Zero startup cost (0.00 ms) when no screen reader / AT-SPI2 status is enabled.
// Reuses `libdbus-1.so.3` via `portal_dbus_load` from `portal_linux.odin`.

when ODIN_PLATFORM_SUBTARGET != .Android {

@(private)
Platform_A11y_Bridge :: Linux_ATSPI_Bridge

@(private)
Linux_ATSPI_Bridge :: struct {
	probed:        bool,
	enabled:       bool,
	dbus:          DBus_API,
	session_conn:  rawptr,
	a11y_conn:     rawptr,
	unique_name:   string,
	last_focus_id: u64,
}

@(private)
linux_atspi_role :: proc(role: Semantics_Role) -> u32 {
	// Standard AT-SPI2 AtspiRole enum constants.
	switch role {
	case .None:         return 0  // ATSPI_ROLE_INVALID
	case .Window:       return 22 // ATSPI_ROLE_FRAME
	case .Button:       return 43 // ATSPI_ROLE_PUSH_BUTTON
	case .Checkbox:     return 7  // ATSPI_ROLE_CHECK_BOX
	case .Radio:        return 44 // ATSPI_ROLE_RADIO_BUTTON
	case .Switch:       return 7  // ATSPI_ROLE_CHECK_BOX (toggle)
	case .Slider:       return 51 // ATSPI_ROLE_SLIDER
	case .Text_Field:   return 61 // ATSPI_ROLE_TEXT
	case .Label:        return 29 // ATSPI_ROLE_LABEL
	case .Heading:      return 83 // ATSPI_ROLE_HEADING
	case .List:         return 31 // ATSPI_ROLE_LIST
	case .List_Item:    return 32 // ATSPI_ROLE_LIST_ITEM
	case .Tab:          return 38 // ATSPI_ROLE_PAGE_TAB
	case .Tab_List:     return 39 // ATSPI_ROLE_PAGE_TAB_LIST
	case .Menu:         return 33 // ATSPI_ROLE_MENU
	case .Menu_Item:    return 35 // ATSPI_ROLE_MENU_ITEM
	case .Dialog:       return 16 // ATSPI_ROLE_DIALOG
	case .Scroll_Area:  return 49 // ATSPI_ROLE_SCROLL_PANE
	case .Progress_Bar: return 42 // ATSPI_ROLE_PROGRESS_BAR
	case .Link:         return 88 // ATSPI_ROLE_LINK
	case .Image:        return 27 // ATSPI_ROLE_IMAGE
	}
	return 0
}

@(private)
linux_atspi_probe :: proc(b: ^Linux_ATSPI_Bridge) -> bool {
	if b.probed {return b.enabled}
	b.probed = true
	if !portal_dbus_load(&b.dbus) {return false}

	err: DBus_Error
	b.dbus.error_init(&err)
	defer b.dbus.error_free(&err)

	// Connect to session bus and query org.a11y.Status.IsEnabled.
	conn := b.dbus.bus_get_private(0, &err) // DBUS_BUS_SESSION = 0
	if conn == nil || b.dbus.error_is_set(&err) != 0 {
		if conn != nil {
			b.dbus.connection_close(conn)
			b.dbus.connection_unref(conn)
		}
		return false
	}

	msg := b.dbus.message_new_method_call(
		"org.a11y.Bus",
		"/org/a11y/bus",
		"org.freedesktop.DBus.Properties",
		"Get",
	)
	if msg == nil {
		b.dbus.connection_close(conn)
		b.dbus.connection_unref(conn)
		return false
	}
	defer b.dbus.message_unref(msg)

	iter: DBus_Message_Iter
	b.dbus.message_iter_init_append(msg, &iter)
	iface: cstring = "org.a11y.Status"
	prop: cstring = "IsEnabled"
	_ = b.dbus.message_iter_append_basic(&iter, 's', &iface)
	_ = b.dbus.message_iter_append_basic(&iter, 's', &prop)

	reply := b.dbus.connection_send_with_reply_and_block(conn, msg, 40, &err)
	if reply == nil || b.dbus.error_is_set(&err) != 0 {
		if reply != nil {b.dbus.message_unref(reply)}
		b.dbus.connection_close(conn)
		b.dbus.connection_unref(conn)
		return false
	}
	defer b.dbus.message_unref(reply)

	is_enabled: u32 = 0
	riter: DBus_Message_Iter
	if b.dbus.message_iter_init(reply, &riter) != 0 && b.dbus.message_iter_get_arg_type(&riter) == 'v' {
		viter: DBus_Message_Iter
		b.dbus.message_iter_recurse(&riter, &viter)
		if b.dbus.message_iter_get_arg_type(&viter) == 'b' {
			b.dbus.message_iter_get_basic(&viter, &is_enabled)
		}
	}
	if is_enabled == 0 {
		b.dbus.connection_close(conn)
		b.dbus.connection_unref(conn)
		return false
	}

	b.session_conn = conn
	if uname := b.dbus.bus_get_unique_name(conn); uname != nil {
		b.unique_name = string(uname)
	}
	b.enabled = true
	return true
}

@(private)
linux_atspi_emit_focus :: proc(b: ^Linux_ATSPI_Bridge, node: ^Semantics_Node) {
	if !b.enabled || b.session_conn == nil || node == nil {return}
	path_str := strings.concatenate({"/org/a11y/atspi/accessible/", node.id.id == 0 ? "root" : "focus"}, context.temp_allocator)
	path_c, err := strings.clone_to_cstring(path_str, context.temp_allocator)
	if err != nil {return}
	sig := b.dbus.message_new_signal(path_c, "org.a11y.atspi.Event.Object", "StateChanged")
	if sig == nil {return}
	defer b.dbus.message_unref(sig)

	iter: DBus_Message_Iter
	b.dbus.message_iter_init_append(sig, &iter)
	detail: cstring = "focused"
	d1: c.int = 1
	d2: c.int = 0
	_ = b.dbus.message_iter_append_basic(&iter, 's', &detail)
	_ = b.dbus.message_iter_append_basic(&iter, 'i', &d1)
	_ = b.dbus.message_iter_append_basic(&iter, 'i', &d2)
	_ = b.dbus.connection_send(b.session_conn, sig, nil)
	b.dbus.connection_flush(b.session_conn)
}

@(private)
linux_atspi_publish :: proc(state: ^State) {
	if state == nil || state.headless {return}
	b := &state.a11y_bridge
	if !b.probed {
		// Only probe once on first non-headless frame with semantics nodes.
		if len(state.semantics.completed) <= 1 {return}
		if !linux_atspi_probe(b) {return}
	}
	if !b.enabled {return}

	// Non-blocking pump & focus signal emission.
	_ = b.dbus.connection_read_write(b.session_conn, 0)
	for {
		msg := b.dbus.connection_pop_message(b.session_conn)
		if msg == nil {break}
		b.dbus.message_unref(msg)
	}

	cur_focus := state.interaction.focus.id.id
	if cur_focus != 0 && cur_focus != b.last_focus_id {
		for &node in state.semantics.completed {
			if node.id.id == cur_focus {
				linux_atspi_emit_focus(b, &node)
				break
			}
		}
		b.last_focus_id = cur_focus
	}
}

@(private)
linux_atspi_shutdown :: proc(b: ^Linux_ATSPI_Bridge) {
	if b == nil {return}
	if b.a11y_conn != nil && b.dbus.loaded {
		b.dbus.connection_close(b.a11y_conn)
		b.dbus.connection_unref(b.a11y_conn)
	}
	if b.session_conn != nil && b.dbus.loaded {
		b.dbus.connection_close(b.session_conn)
		b.dbus.connection_unref(b.session_conn)
	}
	if b.dbus.loaded {
		portal_dbus_unload(&b.dbus)
	}
	b^ = {}
}

}
