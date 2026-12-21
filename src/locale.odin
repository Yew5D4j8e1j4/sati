package sati

import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"

// Locale holds number and date/time formatting conventions modeled on QLocale.
Locale :: struct {
	name:              string,
	decimal_point:     string,
	group_separator:   string,
	negative_sign:     string,
	positive_sign:     string,
	percent:           string,
	date_format_short: string,
	time_format_short: string,
	am_text:           string,
	pm_text:           string,
	first_day_of_week: int, // 0 = Sunday, 1 = Monday
}

LOCALE_C :: Locale{
	name              = "C",
	decimal_point     = ".",
	group_separator   = ",",
	negative_sign     = "-",
	positive_sign     = "+",
	percent           = "%",
	date_format_short = "yyyy-MM-dd",
	time_format_short = "HH:mm",
	am_text           = "AM",
	pm_text           = "PM",
	first_day_of_week = 1,
}

LOCALE_EN_US :: Locale{
	name              = "en_US",
	decimal_point     = ".",
	group_separator   = ",",
	negative_sign     = "-",
	positive_sign     = "+",
	percent           = "%",
	date_format_short = "M/d/yy",
	time_format_short = "h:mm AP",
	am_text           = "AM",
	pm_text           = "PM",
	first_day_of_week = 0,
}

LOCALE_DE_DE :: Locale{
	name              = "de_DE",
	decimal_point     = ",",
	group_separator   = ".",
	negative_sign     = "-",
	positive_sign     = "+",
	percent           = "%",
	date_format_short = "dd.MM.yy",
	time_format_short = "HH:mm",
	am_text           = "AM",
	pm_text           = "PM",
	first_day_of_week = 1,
}

LOCALE_FR_FR :: Locale{
	name              = "fr_FR",
	decimal_point     = ",",
	group_separator   = "\u00a0",
	negative_sign     = "-",
	positive_sign     = "+",
	percent           = "%",
	date_format_short = "dd/MM/yyyy",
	time_format_short = "HH:mm",
	am_text           = "AM",
	pm_text           = "PM",
	first_day_of_week = 1,
}

DEFAULT_LOCALE :: LOCALE_EN_US

locale_normalized :: proc(loc: Locale) -> Locale {
	out := loc
	if out.decimal_point == ""     {out.decimal_point = DEFAULT_LOCALE.decimal_point}
	if out.group_separator == ""   {out.group_separator = DEFAULT_LOCALE.group_separator}
	if out.negative_sign == ""     {out.negative_sign = DEFAULT_LOCALE.negative_sign}
	if out.positive_sign == ""     {out.positive_sign = DEFAULT_LOCALE.positive_sign}
	if out.percent == ""           {out.percent = DEFAULT_LOCALE.percent}
	if out.date_format_short == "" {out.date_format_short = DEFAULT_LOCALE.date_format_short}
	if out.time_format_short == "" {out.time_format_short = DEFAULT_LOCALE.time_format_short}
	if out.am_text == ""           {out.am_text = DEFAULT_LOCALE.am_text}
	if out.pm_text == ""           {out.pm_text = DEFAULT_LOCALE.pm_text}
	return out
}

get_locale :: proc(ctx: ^Context = nil) -> Locale {
	state := get_context_state(ctx)
	if state == nil || state.locale.decimal_point == "" {
		return DEFAULT_LOCALE
	}
	return state.locale
}

set_locale :: proc(locale: Locale, ctx: ^Context = nil) {
	state := get_context_state(ctx)
	if state == nil {return}
	state.locale = locale_normalized(locale)
	request_frame(ctx)
}

locale_resolve :: proc(override: Locale, ctx: ^Context = nil) -> Locale {
	if override.decimal_point != "" || override.name != "" {
		return locale_normalized(override)
	}
	return get_locale(ctx)
}

@(private)
locale_insert_group_separators :: proc(digits: string, sep: string, allocator := context.temp_allocator) -> string {
	if sep == "" || len(digits) <= 3 {return digits}
	b := strings.builder_make(0, len(digits) + (len(digits) / 3) * len(sep), allocator)
	rem := len(digits) % 3
	for i in 0 ..< len(digits) {
		if i > 0 && (i - rem) % 3 == 0 {
			strings.write_string(&b, sep)
		}
		strings.write_byte(&b, digits[i])
	}
	return strings.to_string(b)
}

locale_format_int :: proc(v: i64, loc: Locale, show_group_separator: bool, base: int = 10, allocator := context.temp_allocator) -> string {
	l := locale_normalized(loc)
	eff_base := (base >= 2 && base <= 36) ? base : 10
	neg := v < 0
	mag := u64(neg ? -v : v)
	buf: [68]u8
	digits := strconv.write_uint(buf[:], mag, eff_base)
	if show_group_separator && eff_base == 10 {
		digits = locale_insert_group_separators(digits, l.group_separator, allocator)
	}
	if neg {
		return fmt.aprintf("%s%s", l.negative_sign, digits, allocator = allocator)
	}
	return strings.clone(digits, allocator)
}

locale_format_float :: proc(v: f64, decimals: int, loc: Locale, show_group_separator: bool, allocator := context.temp_allocator) -> string {
	l := locale_normalized(loc)
	dec := max(decimals, 0)
	raw := fmt.tprintf("%.*f", dec, v)
	neg := strings.has_prefix(raw, "-")
	body := neg ? raw[1:] : raw
	dot := strings.index_byte(body, '.')
	int_part := dot >= 0 ? body[:dot] : body
	frac_part := dot >= 0 ? body[dot + 1:] : ""
	if show_group_separator {
		int_part = locale_insert_group_separators(int_part, l.group_separator, allocator)
	}
	b := strings.builder_make(0, len(int_part) + len(frac_part) + 8, allocator)
	if neg {strings.write_string(&b, l.negative_sign)}
	strings.write_string(&b, int_part)
	if dot >= 0 {
		strings.write_string(&b, l.decimal_point)
		strings.write_string(&b, frac_part)
	}
	return strings.to_string(b)
}
