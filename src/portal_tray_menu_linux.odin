#+build linux
package sati

import "core:c"
import "core:mem"
import "core:strings"
import "core:sync"

when ODIN_PLATFORM_SUBTARGET != .Android {

@(private)
SNI_MENU_PATH :: "/MenuBar"
@(private)
SNI_MENU_IFACE :: "com.canonical.dbusmenu"

@(private)
SNI_Menu_Node :: struct {
	id: i32,
	action: u32,
	kind: Menu_Entry_Kind,
	label, shortcut: string,
	checked, disabled: bool,
	first_child, next_sibling: int,
}

@(private)
sni_menu_append :: proc(nodes: ^[dynamic]SNI_Menu_Node, parent: int,
	entries: []Menu_Entry, last_id: ^i32, inherited_disabled: bool, alloc: mem.Allocator,
	old: []SNI_Menu_Node, old_parent: int, claimed: []bool) -> bool {
	previous := 0
	for entry in entries {
		index := len(nodes)
		old_index := 0
		if old_parent >= 0 && old_parent < len(old) {
			for candidate := old[old_parent].first_child; candidate != 0; candidate = old[candidate].next_sibling {
				node := old[candidate]
				if !claimed[candidate] && node.kind == entry.kind && node.action == entry.id &&
				   (entry.id != 0 || node.label == entry.label) {
					old_index = candidate
					claimed[candidate] = true
					break
				}
			}
		}
		id: i32
		if old_index != 0 {
			id = old[old_index].id
		} else {
			if last_id^ == max(i32) {return false}
			last_id^ += 1
			id = last_id^
		}
		label, label_err := strings.clone(entry.label, alloc)
		if label_err != nil {return false}
		shortcut, shortcut_err := strings.clone(entry.shortcut, alloc)
		if shortcut_err != nil {
			delete(label, alloc)
			return false
		}
		node := SNI_Menu_Node{
			id = id, action = entry.id, kind = entry.kind,
			label = label, shortcut = shortcut, checked = entry.checked,
			disabled = entry.disabled || inherited_disabled,
		}
		if _, err := append(nodes, node); err != nil {
			delete(label, alloc)
			delete(shortcut, alloc)
			return false
		}
		if previous == 0 {nodes[parent].first_child = index}
		else {nodes[previous].next_sibling = index}
		previous = index
		if entry.kind == .Submenu {
			child_parent := old_index == 0 ? -1 : old_index
			if !sni_menu_append(nodes, index, entry.children, last_id, node.disabled, alloc, old, child_parent, claimed) {
				return false
			}
		}
	}
	return true
}

@(private)
sni_menu_free :: proc(nodes: [dynamic]SNI_Menu_Node, allocator: mem.Allocator) {
	for node in nodes {
		delete(node.label, allocator)
		delete(node.shortcut, allocator)
	}
	delete(nodes)
}

@(private)
sni_menu_index :: proc(nodes: []SNI_Menu_Node, id: i32) -> (int, bool) {
	if id == 0 {return 0, true}
	for node, index in nodes {
		if node.id == id {return index, true}
	}
	return 0, false
}

@(private)
sni_menu_label :: proc(text: string) -> cstring {
	builder := strings.builder_make(0, len(text) + 1, context.temp_allocator)
	for i := 0; i < len(text); i += 1 {
		ch := text[i]
		if ch == '&' && i + 1 < len(text) {
			if text[i + 1] == '&' {i += 1}
			else {ch = '_'}
		} else if ch == '_' {
			strings.write_byte(&builder, '_')
		}
		if ch != 0 {strings.write_byte(&builder, ch)}
	}
	strings.write_byte(&builder, 0)
	return cstring(raw_data(builder.buf))
}

@(private)
sni_menu_shortcut :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter, shortcut: string) {
	sequences: DBus_Message_Iter
	_ = api.message_iter_open_container(iter, DBUS_TYPE_ARRAY, "as", &sequences)
	remaining := shortcut
	for part in strings.split_iterator(&remaining, ",") {
		chord := strings.trim_space(part)
		keys: DBus_Message_Iter
		_ = api.message_iter_open_container(&sequences, DBUS_TYPE_ARRAY, "s", &keys)
		plus := strings.has_suffix(chord, "+")
		for key_name in strings.split_iterator(&chord, "+") {
			token := strings.trim_space(key_name)
			switch token {
			case "Ctrl": token = "Control"
			case "Meta", "Win", "Cmd": token = "Super"
			case "-": token = "minus"
			case "":
				continue
			}
			key := strings.clone_to_cstring(token, context.temp_allocator)
			if key != nil {_ = api.message_iter_append_basic(&keys, DBUS_TYPE_STRING, &key)}
		}
		if plus {
			key: cstring = "plus"
			_ = api.message_iter_append_basic(&keys, DBUS_TYPE_STRING, &key)
		}
		_ = api.message_iter_close_container(&sequences, &keys)
	}
	_ = api.message_iter_close_container(iter, &sequences)
}

@(private)
SNI_Menu_Property :: union {cstring, bool, i32, u32, string}

@(private)
sni_menu_value :: proc(node: SNI_Menu_Node, property: string) -> SNI_Menu_Property {
	switch property {
	case "label":
		if node.id != 0 && node.kind != .Separator {return sni_menu_label(node.label)}
	case "enabled": return !node.disabled
	case "visible": return true
	case "type":
		return cstring(node.kind == .Separator ? "separator" : "standard")
	case "children-display":
		if node.kind == .Submenu {return cstring("submenu")}
	case "toggle-type":
		if node.kind == .Checkbox || node.kind == .Radio {
			return cstring(node.kind == .Radio ? "radio" : "checkmark")
		}
	case "toggle-state":
		if node.kind == .Checkbox || node.kind == .Radio {return i32(node.checked)}
	case "shortcut":
		if node.shortcut != "" {return node.shortcut}
	}
	return nil
}

@(private)
sni_menu_variant :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter, value: SNI_Menu_Property) {
	var: DBus_Message_Iter
	selected := value
	switch &v in selected {
	case cstring:
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "s", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_STRING, &v)
	case bool:
		b := u32(v)
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "b", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b)
	case i32:
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "i", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_INT32, &v)
	case u32:
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "u", &var)
		_ = api.message_iter_append_basic(&var, DBUS_TYPE_UINT32, &v)
	case string:
		_ = api.message_iter_open_container(iter, DBUS_TYPE_VARIANT, "aas", &var)
		sni_menu_shortcut(api, &var, v)
	case nil:
		return
	}
	_ = api.message_iter_close_container(iter, &var)
}

@(private)
sni_menu_dict_entry :: proc(api: ^DBus_API, dict: ^DBus_Message_Iter, property: cstring, value: SNI_Menu_Property) {
	if value == nil {return}
	entry: DBus_Message_Iter
	name := property
	_ = api.message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, nil, &entry)
	_ = api.message_iter_append_basic(&entry, DBUS_TYPE_STRING, &name)
	sni_menu_variant(api, &entry, value)
	_ = api.message_iter_close_container(dict, &entry)
}

@(private)
sni_menu_properties :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter, node: SNI_Menu_Node, requested: []cstring) {
	dict: DBus_Message_Iter
	_ = api.message_iter_open_container(iter, DBUS_TYPE_ARRAY, "{sv}", &dict)
	defaults := [?]cstring{"label", "enabled", "visible", "type", "children-display", "toggle-type", "toggle-state", "shortcut"}
	names := len(requested) == 0 ? defaults[:] : requested
	for property in names {sni_menu_dict_entry(api, &dict, property, sni_menu_value(node, string(property)))}
	_ = api.message_iter_close_container(iter, &dict)
}

@(private)
sni_menu_node :: proc(nodes: []SNI_Menu_Node, index: int) -> SNI_Menu_Node {
	if index == 0 && len(nodes) == 0 {return {kind = .Submenu}}
	return nodes[index]
}

@(private)
sni_menu_layout :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter, nodes: []SNI_Menu_Node,
	index: int, depth: i32, requested: []cstring) {
	entry, children: DBus_Message_Iter
	node := sni_menu_node(nodes, index)
	_ = api.message_iter_open_container(iter, DBUS_TYPE_STRUCT, nil, &entry)
	_ = api.message_iter_append_basic(&entry, DBUS_TYPE_INT32, &node.id)
	sni_menu_properties(api, &entry, node, requested)
	_ = api.message_iter_open_container(&entry, DBUS_TYPE_ARRAY, "v", &children)
	if depth != 0 {
		for i := node.first_child; i != 0; i = nodes[i].next_sibling {
			child: DBus_Message_Iter
			_ = api.message_iter_open_container(&children, DBUS_TYPE_VARIANT, "(ia{sv}av)", &child)
			sni_menu_layout(api, &child, nodes, i, depth < 0 ? depth : depth - 1, requested)
			_ = api.message_iter_close_container(&children, &child)
		}
	}
	_ = api.message_iter_close_container(&entry, &children)
	_ = api.message_iter_close_container(iter, &entry)
}

@(private)
sni_read_int :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter) -> (i32, bool) {
	if api.message_iter_get_arg_type(iter) != DBUS_TYPE_INT32 {return 0, false}
	value: i32
	api.message_iter_get_basic(iter, &value)
	return value, true
}

@(private)
sni_menu_requested_properties :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter) -> []cstring {
	if api.message_iter_get_arg_type(iter) != DBUS_TYPE_ARRAY {return nil}
	names: [dynamic]cstring
	names.allocator = context.temp_allocator
	array: DBus_Message_Iter
	api.message_iter_recurse(iter, &array)
	for api.message_iter_get_arg_type(&array) == DBUS_TYPE_STRING {
		name: cstring
		api.message_iter_get_basic(&array, &name)
		append(&names, name)
		_ = api.message_iter_next(&array)
	}
	return names[:]
}

@(private)
sni_menu_group_item :: proc(api: ^DBus_API, array: ^DBus_Message_Iter, node: SNI_Menu_Node, requested: []cstring) {
	entry: DBus_Message_Iter
	id := node.id
	_ = api.message_iter_open_container(array, DBUS_TYPE_STRUCT, nil, &entry)
	_ = api.message_iter_append_basic(&entry, DBUS_TYPE_INT32, &id)
	sni_menu_properties(api, &entry, node, requested)
	_ = api.message_iter_close_container(array, &entry)
}

@(private)
sni_menu_event :: proc(api: ^DBus_API, iter: ^DBus_Message_Iter, item: ^SNI_Tray_Item) -> (i32, bool) {
	id, ok := sni_read_int(api, iter)
	if !ok || api.message_iter_next(iter) == 0 || api.message_iter_get_arg_type(iter) != DBUS_TYPE_STRING {
		return id, false
	}
	index, found := sni_menu_index(item.menu[:], id)
	if !found {return id, false}
	node := sni_menu_node(item.menu[:], index)
	event: cstring
	api.message_iter_get_basic(iter, &event)
	if event != nil && string(event) == "clicked" && !node.disabled && node.kind != .Separator && node.kind != .Submenu {
		menu_push_tray_action(item.state, item.id, node.action)
	}
	return id, true
}

@(private)
sni_menu_reply :: proc(api: ^DBus_API, msg, reply: rawptr, item: ^SNI_Tray_Item) -> bool {
	sync.mutex_guard(&item.mutex)
	args, out: DBus_Message_Iter
	_ = api.message_iter_init(msg, &args)
	api.message_iter_init_append(reply, &out)
	nodes := item.menu[:]
	switch {
	case api.message_is_method_call(msg, SNI_MENU_IFACE, "GetLayout") != 0:
		parent, valid := sni_read_int(api, &args)
		index, found := sni_menu_index(nodes, parent)
		if !valid || !found || api.message_iter_next(&args) == 0 {return false}
		depth, depth_ok := sni_read_int(api, &args)
		if !depth_ok || depth < -1 {return false}
		_ = api.message_iter_next(&args)
		_ = api.message_iter_append_basic(&out, DBUS_TYPE_UINT32, &item.menu_revision)
		sni_menu_layout(api, &out, nodes, index, depth, sni_menu_requested_properties(api, &args))
	case api.message_is_method_call(msg, SNI_MENU_IFACE, "GetGroupProperties") != 0:
		if api.message_iter_get_arg_type(&args) != DBUS_TYPE_ARRAY {return false}
		ids, array: DBus_Message_Iter
		api.message_iter_recurse(&args, &ids)
		_ = api.message_iter_next(&args)
		requested := sni_menu_requested_properties(api, &args)
		_ = api.message_iter_open_container(&out, DBUS_TYPE_ARRAY, "(ia{sv})", &array)
		if api.message_iter_get_arg_type(&ids) == DBUS_TYPE_INVALID {
			for i in 0 ..< max(len(nodes), 1) {sni_menu_group_item(api, &array, sni_menu_node(nodes, i), requested)}
		} else {
			for {
				id, ok := sni_read_int(api, &ids)
				if !ok {break}
				if i, found := sni_menu_index(nodes, id); found {sni_menu_group_item(api, &array, sni_menu_node(nodes, i), requested)}
				if api.message_iter_next(&ids) == 0 {break}
			}
		}
		_ = api.message_iter_close_container(&out, &array)
	case api.message_is_method_call(msg, SNI_MENU_IFACE, "GetProperty") != 0:
		id, ok := sni_read_int(api, &args)
		index, found := sni_menu_index(nodes, id)
		if !ok || !found || api.message_iter_next(&args) == 0 || api.message_iter_get_arg_type(&args) != DBUS_TYPE_STRING {return false}
		name: cstring
		api.message_iter_get_basic(&args, &name)
		value := sni_menu_value(sni_menu_node(nodes, index), string(name))
		if value == nil {return false}
		sni_menu_variant(api, &out, value)
	case api.message_is_method_call(msg, SNI_MENU_IFACE, "AboutToShow") != 0:
		id, ok := sni_read_int(api, &args)
		_, found := sni_menu_index(nodes, id)
		if !ok || !found {return false}
		update_needed: u32
		_ = api.message_iter_append_basic(&out, DBUS_TYPE_BOOLEAN, &update_needed)
	case api.message_is_method_call(msg, SNI_MENU_IFACE, "Event") != 0:
		// Event is declared no-reply; ignore unknown IDs from an older layout.
		_, _ = sni_menu_event(api, &args, item)
	case api.message_is_method_call(msg, SNI_MENU_IFACE, "EventGroup") != 0,
	     api.message_is_method_call(msg, SNI_MENU_IFACE, "AboutToShowGroup") != 0:
		if api.message_iter_get_arg_type(&args) != DBUS_TYPE_ARRAY {return false}
		events := api.message_is_method_call(msg, SNI_MENU_IFACE, "EventGroup") != 0
		array, errors: DBus_Message_Iter
		api.message_iter_recurse(&args, &array)
		if !events {
			// The immediate-mode application publishes complete snapshots.
			_ = api.message_iter_open_container(&out, DBUS_TYPE_ARRAY, "i", &errors)
			_ = api.message_iter_close_container(&out, &errors)
		}
		_ = api.message_iter_open_container(&out, DBUS_TYPE_ARRAY, "i", &errors)
		for api.message_iter_get_arg_type(&array) != DBUS_TYPE_INVALID {
			id: i32
			found: bool
			if events {
				if api.message_iter_get_arg_type(&array) != DBUS_TYPE_STRUCT {break}
				event: DBus_Message_Iter
				api.message_iter_recurse(&array, &event)
				id, found = sni_menu_event(api, &event, item)
			} else {
				ok: bool
				id, ok = sni_read_int(api, &array)
				if !ok {break}
				_, found = sni_menu_index(nodes, id)
			}
			if !found {_ = api.message_iter_append_basic(&errors, DBUS_TYPE_INT32, &id)}
			if api.message_iter_next(&array) == 0 {break}
		}
		_ = api.message_iter_close_container(&out, &errors)
	case api.message_is_method_call(msg, "org.freedesktop.DBus.Properties", "Get") != 0,
	     api.message_is_method_call(msg, "org.freedesktop.DBus.Properties", "GetAll") != 0:
		if api.message_iter_get_arg_type(&args) != DBUS_TYPE_STRING {return false}
		iface: cstring
		api.message_iter_get_basic(&args, &iface)
		if iface == nil || string(iface) != SNI_MENU_IFACE {return false}
		if api.message_is_method_call(msg, "org.freedesktop.DBus.Properties", "GetAll") != 0 {
			dict: DBus_Message_Iter
			_ = api.message_iter_open_container(&out, DBUS_TYPE_ARRAY, "{sv}", &dict)
			sni_menu_dict_entry(api, &dict, "Version", u32(4))
			sni_menu_dict_entry(api, &dict, "Status", cstring("normal"))
			_ = api.message_iter_close_container(&out, &dict)
		} else {
			if api.message_iter_next(&args) == 0 || api.message_iter_get_arg_type(&args) != DBUS_TYPE_STRING {return false}
			property: cstring
			api.message_iter_get_basic(&args, &property)
			switch string(property) {
			case "Version": sni_menu_variant(api, &out, u32(4))
			case "Status": sni_menu_variant(api, &out, cstring("normal"))
			case: return false
			}
		}
	case:
		return false
	}
	return true
}

}

when ODIN_PLATFORM_SUBTARGET != .Android {

@(private)
sni_menu_layout_updated :: proc(api: ^DBus_API, conn: rawptr, revision: u32, parent_id: i32) {
	sig := api.message_new_signal(SNI_MENU_PATH, SNI_MENU_IFACE, "LayoutUpdated")
	if sig == nil {return}
	defer api.message_unref(sig)
	iter: DBus_Message_Iter
	api.message_iter_init_append(sig, &iter)
	rev, parent := revision, parent_id
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_UINT32, &rev)
	_ = api.message_iter_append_basic(&iter, DBUS_TYPE_INT32, &parent)
	_ = api.connection_send(conn, sig, nil)
}

}
