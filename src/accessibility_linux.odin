#+build linux
package sati

import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:strconv"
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
	conn_open:     proc "c" (addr: cstring, err: ^DBus_Error) -> rawptr,
	bus_register:  proc "c" (conn: rawptr, err: ^DBus_Error) -> u32,
	session_conn:  rawptr,
	a11y_conn:     rawptr,
	unique_name:   string,
	last_focus_id: u64,
}

@(private)
linux_atspi_role :: proc(role: Semantics_Role) -> u32 {
	switch role {
	case .None:         return 0  // ATSPI_ROLE_INVALID
	case .Window:       return 22 // ATSPI_ROLE_FRAME
	case .Button:       return 43 // ATSPI_ROLE_PUSH_BUTTON
	case .Checkbox:     return 7  // ATSPI_ROLE_CHECK_BOX
	case .Radio:        return 44 // ATSPI_ROLE_RADIO_BUTTON
	case .Switch:       return 7  // ATSPI_ROLE_CHECK_BOX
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
	if p, ok := dynlib.symbol_address(b.dbus.lib, "dbus_connection_open_private"); ok && p != nil {
		b.conn_open = cast(type_of(b.conn_open))p
	}
	if p, ok := dynlib.symbol_address(b.dbus.lib, "dbus_bus_register"); ok && p != nil {
		b.bus_register = cast(type_of(b.bus_register))p
	}

	err: DBus_Error
	b.dbus.error_init(&err)
	defer b.dbus.error_free(&err)

	// 1. Connect to session bus and query org.a11y.Status.IsEnabled.
	conn := b.dbus.bus_get_private(0, &err) // DBUS_BUS_SESSION = 0
	if conn == nil || b.dbus.error_is_set(&err) != 0 {
		if conn != nil {
			b.dbus.connection_close(conn)
			b.dbus.connection_unref(conn)
		}
		return false
	}

	msg := b.dbus.message_new_method_call("org.a11y.Bus", "/org/a11y/bus", "org.freedesktop.DBus.Properties", "Get")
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

	// 2. Query org.a11y.Bus.GetAddress to connect to the dedicated AT-SPI2 accessibility bus.
	b.session_conn = conn
	if b.conn_open != nil && b.bus_register != nil {
		addr_msg := b.dbus.message_new_method_call("org.a11y.Bus", "/org/a11y/bus", "org.a11y.Bus", "GetAddress")
		if addr_msg != nil {
			defer b.dbus.message_unref(addr_msg)
			addr_reply := b.dbus.connection_send_with_reply_and_block(conn, addr_msg, 50, &err)
			if addr_reply != nil {
				defer b.dbus.message_unref(addr_reply)
				aiter: DBus_Message_Iter
				if b.dbus.message_iter_init(addr_reply, &aiter) != 0 && b.dbus.message_iter_get_arg_type(&aiter) == 's' {
					addr_c: cstring
					b.dbus.message_iter_get_basic(&aiter, &addr_c)
					if addr_c != nil && len(string(addr_c)) > 0 {
						ac := b.conn_open(addr_c, &err)
						if ac != nil && b.dbus.error_is_set(&err) == 0 && b.bus_register(ac, &err) != 0 {
							b.a11y_conn = ac
							if uname := b.dbus.bus_get_unique_name(ac); uname != nil {
								b.unique_name = string(uname)
							}
							// Embed our application root into org.a11y.atspi.Registry.
							emb := b.dbus.message_new_method_call(
								"org.a11y.atspi.Registry",
								"/org/a11y/atspi/accessible/root",
								"org.a11y.atspi.Socket",
								"Embed",
							)
							if emb != nil {
								defer b.dbus.message_unref(emb)
								eiter, st: DBus_Message_Iter
								b.dbus.message_iter_init_append(emb, &eiter)
								_ = b.dbus.message_iter_open_container(&eiter, 'r', nil, &st)
								uname_c := b.dbus.bus_get_unique_name(ac)
								root_p: cstring = "/org/a11y/atspi/accessible/0"
								_ = b.dbus.message_iter_append_basic(&st, 's', &uname_c)
								_ = b.dbus.message_iter_append_basic(&st, 'o', &root_p)
								_ = b.dbus.message_iter_close_container(&eiter, &st)
								_ = b.dbus.connection_send(ac, emb, nil)
								b.dbus.connection_flush(ac)
							}
						} else if ac != nil {
							b.dbus.connection_close(ac)
							b.dbus.connection_unref(ac)
						}
					}
				}
			}
		}
	}
	if b.a11y_conn == nil {
		if uname := b.dbus.bus_get_unique_name(conn); uname != nil {
			b.unique_name = string(uname)
		}
	}
	b.enabled = true
	return true
}

@(private = "file")
linux_atspi_parse_node_index :: proc(path: string, node_count: int) -> int {
	prefix :: "/org/a11y/atspi/accessible/"
	if !strings.has_prefix(path, prefix) {return 0}
	suffix := path[len(prefix):]
	if suffix == "root" || suffix == "0" {return 0}
	if idx, ok := strconv.parse_int(suffix); ok && idx >= 0 && idx < node_count {
		return idx
	}
	return 0
}

@(private = "file")
linux_atspi_handle_message :: proc(state: ^State, b: ^Linux_ATSPI_Bridge, conn: rawptr, msg: rawptr) {
	nodes := state.semantics.completed[:]
	if len(nodes) == 0 {return}
	path_c := b.dbus.message_get_path(msg)
	path := path_c != nil ? string(path_c) : ""
	idx := linux_atspi_parse_node_index(path, len(nodes))
	node := &nodes[idx]

	if b.dbus.message_is_method_call(msg, "org.a11y.atspi.Accessible", "GetRole") != 0 {
		if rep := b.dbus.message_new_method_return(msg); rep != nil {
			defer b.dbus.message_unref(rep)
			it: DBus_Message_Iter
			b.dbus.message_iter_init_append(rep, &it)
			r := linux_atspi_role(node.role)
			_ = b.dbus.message_iter_append_basic(&it, 'u', &r)
			_ = b.dbus.connection_send(conn, rep, nil)
		}
		return
	}

	if b.dbus.message_is_method_call(msg, "org.a11y.atspi.Accessible", "GetChildAtIndex") != 0 {
		it_in: DBus_Message_Iter
		child_n: c.int = -1
		if b.dbus.message_iter_init(msg, &it_in) != 0 && b.dbus.message_iter_get_arg_type(&it_in) == 'i' {
			b.dbus.message_iter_get_basic(&it_in, &child_n)
		}
		target_idx: i32 = -1
		cur := node.first_child
		cur_i: c.int = 0
		for cur >= 0 && int(cur) < len(nodes) {
			if cur_i == child_n {target_idx = cur; break}
			cur = nodes[cur].next_sibling
			cur_i += 1
		}
		if rep := b.dbus.message_new_method_return(msg); rep != nil {
			defer b.dbus.message_unref(rep)
			it, st: DBus_Message_Iter
			b.dbus.message_iter_init_append(rep, &it)
			_ = b.dbus.message_iter_open_container(&it, 'r', nil, &st)
			uname_c, _ := strings.clone_to_cstring(b.unique_name, context.temp_allocator)
			cpath := target_idx >= 0 ? fmt.tprintf("/org/a11y/atspi/accessible/%d", target_idx) : "/org/a11y/atspi/null"
			cpath_c, _ := strings.clone_to_cstring(cpath, context.temp_allocator)
			_ = b.dbus.message_iter_append_basic(&st, 's', &uname_c)
			_ = b.dbus.message_iter_append_basic(&st, 'o', &cpath_c)
			_ = b.dbus.message_iter_close_container(&it, &st)
			_ = b.dbus.connection_send(conn, rep, nil)
		}
		return
	}

	if b.dbus.message_is_method_call(msg, "org.a11y.atspi.Component", "GetExtents") != 0 {
		if rep := b.dbus.message_new_method_return(msg); rep != nil {
			defer b.dbus.message_unref(rep)
			it, st: DBus_Message_Iter
			b.dbus.message_iter_init_append(rep, &it)
			_ = b.dbus.message_iter_open_container(&it, 'r', nil, &st)
			bx := c.int(node.bounds.x)
			by := c.int(node.bounds.y)
			bw := c.int(node.bounds.width)
			bh := c.int(node.bounds.height)
			_ = b.dbus.message_iter_append_basic(&st, 'i', &bx)
			_ = b.dbus.message_iter_append_basic(&st, 'i', &by)
			_ = b.dbus.message_iter_append_basic(&st, 'i', &bw)
			_ = b.dbus.message_iter_append_basic(&st, 'i', &bh)
			_ = b.dbus.message_iter_close_container(&it, &st)
			_ = b.dbus.connection_send(conn, rep, nil)
		}
		return
	}

	if b.dbus.message_is_method_call(msg, "org.a11y.atspi.Action", "DoAction") != 0 {
		ok_val: u32 = 0
		if node.id.id != 0 {
			if semantics_queue_action({target = node.id, kind = .Click}, state.ctx) {
				ok_val = 1
			}
		}
		if rep := b.dbus.message_new_method_return(msg); rep != nil {
			defer b.dbus.message_unref(rep)
			it: DBus_Message_Iter
			b.dbus.message_iter_init_append(rep, &it)
			_ = b.dbus.message_iter_append_basic(&it, 'b', &ok_val)
			_ = b.dbus.connection_send(conn, rep, nil)
		}
		return
	}

	if b.dbus.message_is_method_call(msg, "org.freedesktop.DBus.Properties", "Get") != 0 {
		it_in: DBus_Message_Iter
		if b.dbus.message_iter_init(msg, &it_in) != 0 {
			iface_c, prop_c: cstring
			if b.dbus.message_iter_get_arg_type(&it_in) == 's' {
				b.dbus.message_iter_get_basic(&it_in, &iface_c)
				if b.dbus.message_iter_next(&it_in) != 0 && b.dbus.message_iter_get_arg_type(&it_in) == 's' {
					b.dbus.message_iter_get_basic(&it_in, &prop_c)
					prop_s := prop_c != nil ? string(prop_c) : ""
					if rep := b.dbus.message_new_method_return(msg); rep != nil {
						defer b.dbus.message_unref(rep)
						it, var_it: DBus_Message_Iter
						b.dbus.message_iter_init_append(rep, &it)
						switch prop_s {
						case "Name":
							_ = b.dbus.message_iter_open_container(&it, 'v', "s", &var_it)
							lbl_c, _ := strings.clone_to_cstring(node.label, context.temp_allocator)
							_ = b.dbus.message_iter_append_basic(&var_it, 's', &lbl_c)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						case "Description":
							_ = b.dbus.message_iter_open_container(&it, 'v', "s", &var_it)
							h_c, _ := strings.clone_to_cstring(node.hint, context.temp_allocator)
							_ = b.dbus.message_iter_append_basic(&var_it, 's', &h_c)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						case "ChildCount":
							_ = b.dbus.message_iter_open_container(&it, 'v', "i", &var_it)
							cnt: c.int = 0
							cur := node.first_child
							for cur >= 0 && int(cur) < len(nodes) {cnt += 1; cur = nodes[cur].next_sibling}
							_ = b.dbus.message_iter_append_basic(&var_it, 'i', &cnt)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						case "CurrentValue":
							_ = b.dbus.message_iter_open_container(&it, 'v', "d", &var_it)
							v := f64(node.numeric_value)
							_ = b.dbus.message_iter_append_basic(&var_it, 'd', &v)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						case "MinimumValue":
							_ = b.dbus.message_iter_open_container(&it, 'v', "d", &var_it)
							v := f64(node.min_value)
							_ = b.dbus.message_iter_append_basic(&var_it, 'd', &v)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						case "MaximumValue":
							_ = b.dbus.message_iter_open_container(&it, 'v', "d", &var_it)
							v := f64(node.max_value)
							_ = b.dbus.message_iter_append_basic(&var_it, 'd', &v)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						case:
							_ = b.dbus.message_iter_open_container(&it, 'v', "s", &var_it)
							empty_c: cstring = ""
							_ = b.dbus.message_iter_append_basic(&var_it, 's', &empty_c)
							_ = b.dbus.message_iter_close_container(&it, &var_it)
						}
						_ = b.dbus.connection_send(conn, rep, nil)
					}
				}
			}
		}
	}
}

@(private)
linux_atspi_emit_focus :: proc(b: ^Linux_ATSPI_Bridge, node_idx: int) {
	conn := b.a11y_conn != nil ? b.a11y_conn : b.session_conn
	if !b.enabled || conn == nil {return}
	path_str := fmt.tprintf("/org/a11y/atspi/accessible/%d", node_idx)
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
	_ = b.dbus.connection_send(conn, sig, nil)
	b.dbus.connection_flush(conn)
}

@(private)
linux_atspi_publish :: proc(state: ^State) {
	if state == nil || state.headless {return}
	b := &state.a11y_bridge
	if !b.probed {
		if len(state.semantics.completed) <= 1 {return}
		if !linux_atspi_probe(b) {return}
	}
	if !b.enabled {return}

	conn := b.a11y_conn != nil ? b.a11y_conn : b.session_conn
	if conn != nil {
		_ = b.dbus.connection_read_write(conn, 0)
		for {
			msg := b.dbus.connection_pop_message(conn)
			if msg == nil {break}
			linux_atspi_handle_message(state, b, conn, msg)
			b.dbus.message_unref(msg)
		}
		b.dbus.connection_flush(conn)
	}

	cur_focus := state.interaction.focus.id.id
	if cur_focus != 0 && cur_focus != b.last_focus_id {
		for &node, idx in state.semantics.completed {
			if node.id.id == cur_focus {
				linux_atspi_emit_focus(b, idx)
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
