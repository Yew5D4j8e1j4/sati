package sati

import "core:unicode/utf8"

// Self-contained UAX #9 (Unicode Bidirectional Algorithm) paragraph/line run resolver
// for mixed LTR + RTL text shaping, visual cursor stepping, and split selection rects.
// Zero allocations for pure-LTR/ASCII strings via fast-path `bidi_has_rtl`.

Bidi_Class :: enum u8 {
	L,   // Left-to-Right
	R,   // Right-to-Left (Hebrew, etc.)
	AL,  // Arabic Letter
	EN,  // European Number
	AN,  // Arabic Number
	ET,  // European Terminator (+, -, $, %, etc.)
	ES,  // European Separator
	CS,  // Common Separator (., :, ,)
	NSM, // Non-Spacing Mark
	WS,  // Whitespace
	ON,  // Other Neutral
}

Bidi_Run :: struct {
	start: int,  // UTF-8 byte start (inclusive)
	end:   int,  // UTF-8 byte end (exclusive)
	level: u8,   // Even = LTR, Odd = RTL
	rtl:   bool,
}

// Fast O(N) check for any RTL codepoint (Hebrew/Arabic/Syriac/Thaana/NKo/etc.).
// Pure ASCII / Latin / CJK strings return false immediately with zero allocations.
bidi_has_rtl :: proc(s: string) -> bool {
	bytes := transmute([]u8)s
	has_non_ascii := false
	for b in bytes {
		if b >= 0x80 {
			has_non_ascii = true
			break
		}
	}
	if !has_non_ascii {return false}
	for r in s {
		c := bidi_classify_rune(r)
		if c == .R || c == .AL {return true}
	}
	return false
}

bidi_classify_rune :: proc(r: rune) -> Bidi_Class {
	if r < 0x80 {
		switch r {
		case '0' ..= '9': return .EN
		case 'A' ..= 'Z', 'a' ..= 'z': return .L
		case ' ', '\t', '\n', '\r', '\f': return .WS
		case '+', '-': return .ES
		case '$', '%', '#': return .ET
		case '.', ',', ':', '/': return .CS
		}
		return .ON
	}
	// Hebrew (U+0590..U+05FF)
	if r >= 0x0590 && r <= 0x05FF {
		if r >= 0x0591 && r <= 0x05BD || r == 0x05BF || r == 0x05C1 || r == 0x05C2 || r == 0x05C4 || r == 0x05C5 || r == 0x05C7 {
			return .NSM
		}
		return .R
	}
	// Arabic (U+0600..U+06FF), Syriac (U+0700..U+074F), Arabic Supplement (U+0750..U+077F),
	// Thaana (U+0780..U+07BF), NKo (U+07C0..U+07FF), Arabic Extended (U+08A0..U+08FF)
	if (r >= 0x0600 && r <= 0x06FF) || (r >= 0x0750 && r <= 0x077F) || (r >= 0x08A0 && r <= 0x08FF) {
		if (r >= 0x064B && r <= 0x065F) || r == 0x0670 || (r >= 0x06D6 && r <= 0x06ED) {
			return .NSM
		}
		if r >= 0x0660 && r <= 0x0669 {return .AN}
		if r >= 0x06F0 && r <= 0x06F9 {return .EN}
		return .AL
	}
	if (r >= 0x0700 && r <= 0x074F) || (r >= 0x0780 && r <= 0x089F) {
		return .R
	}
	// Hebrew/Arabic Presentation Forms (U+FB1D..U+FDFF, U+FE70..U+FEFF)
	if (r >= 0xFB1D && r <= 0xFB4F) {return .R}
	if (r >= 0xFB50 && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFE) {return .AL}
	// Combining diacritical marks
	if (r >= 0x0300 && r <= 0x036F) || (r >= 0x20D0 && r <= 0x20FF) {return .NSM}
	// Whitespace / punctuation
	if r == 0x00A0 || (r >= 0x2000 && r <= 0x200A) || r == 0x3000 {return .WS}
	if r >= 0x2000 && r <= 0x206F {return .ON}
	return .L
}

// Resolve UTF-8 string `value` into visually ordered directional runs per UAX #9.
// Base paragraph direction is determined by `base_rtl` (when true, base level = 1; else 0).
bidi_resolve_visual_runs :: proc(
	value: string,
	base_rtl: bool,
	allocator := context.temp_allocator,
) -> []Bidi_Run {
	if len(value) == 0 {return nil}

	Char_Info :: struct {
		byte_start: int,
		byte_end:   int,
		cls:        Bidi_Class,
		level:      u8,
	}

	chars := make([dynamic]Char_Info, 0, len(value), allocator)
	idx := 0
	for idx < len(value) {
		r, sz := utf8.decode_rune_in_string(value[idx:])
		if sz <= 0 {sz = 1}
		append(&chars, Char_Info{
			byte_start = idx,
			byte_end   = idx + sz,
			cls        = bidi_classify_rune(r),
		})
		idx += sz
	}
	n := len(chars)
	if n == 0 {return nil}

	base_level: u8 = base_rtl ? 1 : 0
	sos_cls: Bidi_Class = base_rtl ? .R : .L
	eos_cls: Bidi_Class = sos_cls

	// W1: NSM takes previous char's class (or sos).
	for i in 0 ..< n {
		if chars[i].cls == .NSM {
			chars[i].cls = i == 0 ? sos_cls : chars[i - 1].cls
		}
	}
	// W2: EN -> AN when preceded by AL as last strong type.
	last_strong := sos_cls
	for i in 0 ..< n {
		c := chars[i].cls
		if c == .L || c == .R || c == .AL {
			last_strong = c
		} else if c == .EN && last_strong == .AL {
			chars[i].cls = .AN
		}
	}
	// W3: AL -> R.
	for i in 0 ..< n {
		if chars[i].cls == .AL {chars[i].cls = .R}
	}
	// W4: ES between EN..EN -> EN; CS between EN..EN or AN..AN -> same.
	for i := 1; i + 1 < n; i += 1 {
		if chars[i].cls == .ES && chars[i - 1].cls == .EN && chars[i + 1].cls == .EN {
			chars[i].cls = .EN
		} else if chars[i].cls == .CS {
			if chars[i - 1].cls == .EN && chars[i + 1].cls == .EN {
				chars[i].cls = .EN
			} else if chars[i - 1].cls == .AN && chars[i + 1].cls == .AN {
				chars[i].cls = .AN
			}
		}
	}
	// W5: ET adjacent to EN -> EN.
	for i in 0 ..< n {
		if chars[i].cls == .ET {
			adj_en := (i > 0 && chars[i - 1].cls == .EN) || (i + 1 < n && chars[i + 1].cls == .EN)
			if adj_en {chars[i].cls = .EN}
		}
	}
	// W6: remaining ES, ET, CS -> ON.
	for i in 0 ..< n {
		if chars[i].cls == .ES || chars[i].cls == .ET || chars[i].cls == .CS {
			chars[i].cls = .ON
		}
	}
	// W7: EN -> L when last strong type is L.
	last_strong = sos_cls
	for i in 0 ..< n {
		c := chars[i].cls
		if c == .L || c == .R {
			last_strong = c
		} else if c == .EN && last_strong == .L {
			chars[i].cls = .L
		}
	}

	// N1 & N2: Resolve neutrals (WS, ON) between strong types (L vs R/EN/AN).
	is_neutral :: proc(c: Bidi_Class) -> bool {return c == .WS || c == .ON}
	strong_dir :: proc(c: Bidi_Class) -> Bidi_Class {
		return c == .L ? .L : .R // R, EN, AN all act as R for neutral resolution
	}
	i := 0
	for i < n {
		if !is_neutral(chars[i].cls) {
			i += 1
			continue
		}
		j := i
		for j < n && is_neutral(chars[j].cls) {j += 1}
		left_dir := i > 0 ? strong_dir(chars[i - 1].cls) : sos_cls
		right_dir := j < n ? strong_dir(chars[j].cls) : eos_cls
		resolved := left_dir == right_dir ? left_dir : (base_rtl ? Bidi_Class.R : Bidi_Class.L)
		for k in i ..< j {chars[k].cls = resolved}
		i = j
	}

	// I1 & I2: Implicit embedding levels.
	for k in 0 ..< n {
		lvl := base_level
		c := chars[k].cls
		if (base_level & 1) == 0 {
			if c == .R {lvl += 1} else if c == .AN || c == .EN {lvl += 2}
		} else {
			if c == .L || c == .EN || c == .AN {lvl += 1}
		}
		chars[k].level = lvl
	}

	// Merge contiguous characters with identical embedding level into logical runs.
	runs := make([dynamic]Bidi_Run, 0, 8, allocator)
	cur_start := chars[0].byte_start
	cur_level := chars[0].level
	for k in 1 ..< n {
		if chars[k].level != cur_level {
			append(&runs, Bidi_Run{
				start = cur_start,
				end   = chars[k - 1].byte_end,
				level = cur_level,
				rtl   = (cur_level & 1) != 0,
			})
			cur_start = chars[k].byte_start
			cur_level = chars[k].level
		}
	}
	append(&runs, Bidi_Run{
		start = cur_start,
		end   = chars[n - 1].byte_end,
		level = cur_level,
		rtl   = (cur_level & 1) != 0,
	})

	// L2: Visual reordering — from highest level down to lowest odd level,
	// reverse any contiguous sequence of runs at or above that level.
	max_level: u8 = 0
	min_odd: u8 = 255
	for r in runs {
		if r.level > max_level {max_level = r.level}
		if (r.level & 1) != 0 && r.level < min_odd {min_odd = r.level}
	}
	if min_odd <= max_level {
		for lvl := max_level; lvl >= min_odd; lvl -= 1 {
			ri := 0
			for ri < len(runs) {
				if runs[ri].level < lvl {
					ri += 1
					continue
				}
				rj := ri
				for rj < len(runs) && runs[rj].level >= lvl {rj += 1}
				// Reverse runs[ri ..< rj]
				lo, hi := ri, rj - 1
				for lo < hi {
					runs[lo], runs[hi] = runs[hi], runs[lo]
					lo += 1
					hi -= 1
				}
				ri = rj
			}
			if lvl == 0 {break}
		}
	}

	return runs[:]
}
