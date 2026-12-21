#+build windows
package main

import "core:os"
import "core:slice"
import "core:strings"
import win32 "core:sys/windows"

// Enumerate installed Windows fonts from HKLM/HKCU\...\Fonts registry keys
// (replaces Linux `fc-list` in kde_showcase Font Dialog).
font_catalog_discover_windows :: proc(dialog: ^Font_Dialog) -> bool {
	builder := strings.builder_make(context.allocator)

	scan_key :: proc(root: win32.HKEY, builder: ^strings.Builder) {
		subkey := win32.utf8_to_wstring(`SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts`, context.temp_allocator)
		hkey: win32.HKEY
		if win32.RegOpenKeyExW(root, subkey, 0, win32.KEY_READ, &hkey) != 0 {return}
		defer win32.RegCloseKey(hkey)

		name_buf: [256]u16
		data_buf: [512]u16
		for idx: win32.DWORD = 0; ; idx += 1 {
			name_len := win32.DWORD(len(name_buf))
			data_bytes := win32.DWORD(len(data_buf) * size_of(u16))
			val_type: win32.DWORD
			res := win32.RegEnumValueW(hkey, idx, &name_buf[0], &name_len, nil, &val_type, cast(win32.LPBYTE)&data_buf[0], &data_bytes)
			if res != 0 {break}
			if val_type != win32.REG_SZ {continue}

			raw_name, nerr := win32.utf16_to_utf8_alloc(name_buf[:name_len], context.temp_allocator)
			if nerr != nil || len(raw_name) == 0 {continue}
			wlen := int(data_bytes) / 2
			for wlen > 0 && data_buf[wlen - 1] == 0 {wlen -= 1}
			raw_file, ferr := win32.utf16_to_utf8_alloc(data_buf[:wlen], context.temp_allocator)
			if ferr != nil || len(raw_file) == 0 {continue}

			lower_file := strings.to_lower(raw_file, context.temp_allocator)
			if !strings.has_suffix(lower_file, ".ttf") && !strings.has_suffix(lower_file, ".otf") && !strings.has_suffix(lower_file, ".ttc") {
				continue
			}

			full_path := raw_file
			if !strings.contains(raw_file, `\`) && !strings.contains(raw_file, `/`) {
				full_path = strings.concatenate({`C:\Windows\Fonts\`, raw_file}, context.temp_allocator)
			}
			if !os.is_file(full_path) {continue}

			display := raw_name
			if paren := strings.index(display, " ("); paren > 0 {
				display = display[:paren]
			}
			family := display
			style := "Regular"
			for suf in ([?]string{" Bold Italic", " Semibold Italic", " Light Italic", " Bold", " Semibold", " Semilight", " Light", " Italic", " Black", " Medium"}) {
				if strings.has_suffix(display, suf) {
					family = display[:len(display) - len(suf)]
					style = strings.trim_space(suf)
					break
				}
			}
			strings.write_string(builder, family)
			strings.write_byte(builder, '\t')
			strings.write_string(builder, style)
			strings.write_byte(builder, '\t')
			strings.write_string(builder, full_path)
			strings.write_byte(builder, '\n')
		}
	}

	scan_key(win32.HKEY_LOCAL_MACHINE, &builder)
	scan_key(win32.HKEY_CURRENT_USER, &builder)
	if len(builder.buf) == 0 {
		strings.builder_destroy(&builder)
		return false
	}

	dialog.catalog = builder.buf[:]
	entries := make([dynamic]Font_Catalog_Entry, 0, 256, context.temp_allocator)
	lines := string(dialog.catalog)
	for line in strings.split_lines_iterator(&lines) {
		cols := strings.split(line, "\t", context.temp_allocator)
		if len(cols) != 3 || cols[0] == "" || cols[1] == "" || cols[2] == "" {continue}
		append(&entries, Font_Catalog_Entry{cols[0], cols[1], cols[2], 0})
	}
	slice.sort_by(entries[:], proc(a, b: Font_Catalog_Entry) -> bool {
		if a.family != b.family {return a.family < b.family}
		if a.style != b.style {return a.style < b.style}
		return a.path < b.path
	})
	for entry in entries {
		if len(dialog.families) == 0 || dialog.families[len(dialog.families) - 1].name != entry.family {
			append(&dialog.families, Font_Family{name = entry.family})
		}
		family := &dialog.families[len(dialog.families) - 1]
		if len(family.faces) == 0 || family.faces[len(family.faces) - 1].style != entry.style {
			font_catalog_add_face(family, entry.style, entry.path, entry.index)
		}
	}
	return len(dialog.families) > 0
}
