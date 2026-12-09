package sati

import "core:c"
import "core:dynlib"
import "core:strings"

@(private)
try_load_system_font :: proc(state: ^State, path: cstring) -> (Font, bool) {
	if state == nil || path == nil || (cast(^u8)path)^ == 0 {return INVALID_FONT, false}
	handle, err := load_font_source(path, nil, DEFAULT_FONT_POINT_SIZE, state.ctx, quiet = true)
	if err != .None || handle == INVALID_FONT {return INVALID_FONT, false}
	return handle, true
}

@(private)
attach_system_fallbacks :: proc(state: ^State, primary: Font, primary_path: string, candidates: []string) {
	if state == nil || primary == INVALID_FONT {return}
	seen := make(map[string]struct{}, context.temp_allocator)
	if primary_path != "" {
		seen[primary_path] = {}
	}
	for cand in candidates {
		if cand == "" || cand in seen {continue}
		seen[cand] = {}
		c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
		if err != nil {continue}
		if fb, ok := try_load_system_font(state, c_path); ok {
			_ = add_font_fallback(primary, fb, state.ctx)
		}
	}
}

when ODIN_OS == .Linux && ODIN_PLATFORM_SUBTARGET != .Android {
	@(private)
	FcPattern :: struct {}
	@(private)
	FcResult :: enum c.int {
		Match = 0,
		NoMatch,
		TypeMismatch,
		NoId,
		OutOfMemory,
	}

	@(private)
	Fontconfig_API :: struct {
		lib:                 dynlib.Library,
		FcInitLoadConfigAndFonts: proc "c" () -> rawptr,
		FcNameParse:         proc "c" (name: cstring) -> ^FcPattern,
		FcConfigSubstitute:  proc "c" (config: rawptr, p: ^FcPattern, kind: c.int) -> c.int,
		FcDefaultSubstitute: proc "c" (p: ^FcPattern),
		FcFontMatch:         proc "c" (config: rawptr, p: ^FcPattern, result: ^FcResult) -> ^FcPattern,
		FcPatternGetString:  proc "c" (p: ^FcPattern, object: cstring, n: c.int, s: ^cstring) -> FcResult,
		FcPatternDestroy:    proc "c" (p: ^FcPattern),
		FcConfigDestroy:     proc "c" (config: rawptr),
	}

	@(private)
	fc_match_path :: proc(api: ^Fontconfig_API, cfg: rawptr, query: cstring) -> (string, bool) {
		if api == nil || api.FcNameParse == nil {return "", false}
		pat := api.FcNameParse(query)
		if pat == nil {return "", false}
		defer api.FcPatternDestroy(pat)
		_ = api.FcConfigSubstitute(cfg, pat, 0) // FcMatchPattern = 0
		api.FcDefaultSubstitute(pat)
		res: FcResult
		matched := api.FcFontMatch(cfg, pat, &res)
		if matched == nil {return "", false}
		defer api.FcPatternDestroy(matched)
		file: cstring
		if api.FcPatternGetString(matched, "file", 0, &file) != .Match || file == nil {return "", false}
		cloned, err := strings.clone(string(file), context.temp_allocator)
		return cloned, err == nil && cloned != ""
	}

	@(private)
	init_system_fonts :: proc(state: ^State) -> (primary: Font, ok: bool) {
		primary = INVALID_FONT
		primary_path := ""
		fallback_paths := make([dynamic]string, 0, 8, context.temp_allocator)

		if lib, lib_ok := dynlib.load_library("libfontconfig.so.1"); lib_ok {
			defer dynlib.unload_library(lib)
			api := Fontconfig_API{
				lib                      = lib,
				FcInitLoadConfigAndFonts = cast(proc "c" () -> rawptr)(dynlib.symbol_address(lib, "FcInitLoadConfigAndFonts") or_else nil),
				FcNameParse              = cast(proc "c" (cstring) -> ^FcPattern)(dynlib.symbol_address(lib, "FcNameParse") or_else nil),
				FcConfigSubstitute       = cast(proc "c" (rawptr, ^FcPattern, c.int) -> c.int)(dynlib.symbol_address(lib, "FcConfigSubstitute") or_else nil),
				FcDefaultSubstitute      = cast(proc "c" (^FcPattern))(dynlib.symbol_address(lib, "FcDefaultSubstitute") or_else nil),
				FcFontMatch              = cast(proc "c" (rawptr, ^FcPattern, ^FcResult) -> ^FcPattern)(dynlib.symbol_address(lib, "FcFontMatch") or_else nil),
				FcPatternGetString       = cast(proc "c" (^FcPattern, cstring, c.int, ^cstring) -> FcResult)(dynlib.symbol_address(lib, "FcPatternGetString") or_else nil),
				FcPatternDestroy         = cast(proc "c" (^FcPattern))(dynlib.symbol_address(lib, "FcPatternDestroy") or_else nil),
				FcConfigDestroy          = cast(proc "c" (rawptr))(dynlib.symbol_address(lib, "FcConfigDestroy") or_else nil),
			}
			if api.FcInitLoadConfigAndFonts != nil && api.FcFontMatch != nil && api.FcPatternGetString != nil && api.FcPatternDestroy != nil {
				cfg := api.FcInitLoadConfigAndFonts()
				defer if cfg != nil && api.FcConfigDestroy != nil {api.FcConfigDestroy(cfg)}
				if p, pok := fc_match_path(&api, cfg, "sans-serif:weight=regular:slant=roman"); pok {
					if c_path, err := strings.clone_to_cstring(p, context.temp_allocator); err == nil {
						if h, hok := try_load_system_font(state, c_path); hok {
							primary = h
							primary_path = p
						}
					}
				}
				for q in ([?]cstring{
					"emoji",
					"sans-serif:lang=ja",
					"sans-serif:lang=zh-cn",
					"sans-serif:lang=ko",
					"sans-serif:lang=ar",
					"Noto Sans Symbols 2",
				}) {
					if p, pok := fc_match_path(&api, cfg, q); pok {
						append(&fallback_paths, p)
					}
				}
			}
		}

		if primary == INVALID_FONT {
			static_primaries := [?]string{
				"/usr/share/fonts/noto/NotoSans-Regular.ttf",
				"/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
				"/usr/share/fonts/TTF/DejaVuSans.ttf",
				"/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
				"/usr/share/fonts/liberation/LiberationSans-Regular.ttf",
				"/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
			}
			for cand in static_primaries {
				c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
				if err != nil {continue}
				if h, hok := try_load_system_font(state, c_path); hok {
					primary = h
					primary_path = cand
					break
				}
			}
		}
		if primary == INVALID_FONT {return INVALID_FONT, false}

		for extra in ([?]string{
			"/usr/share/fonts/noto/NotoColorEmoji.ttf",
			"/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf",
		}) {
			append(&fallback_paths, extra)
		}
		attach_system_fallbacks(state, primary, primary_path, fallback_paths[:])
		if state.fonts.font_default == primary {
			state.fonts.font_default = DEFAULT_FONT
		}
		return primary, true
	}
} else when ODIN_PLATFORM_SUBTARGET == .Android {
	@(private)
	AFontMatcher_Create_Proc :: #type proc "c" () -> rawptr
	@(private)
	AFontMatcher_Destroy_Proc :: #type proc "c" (matcher: rawptr)
	@(private)
	AFontMatcher_SetStyle_Proc :: #type proc "c" (matcher: rawptr, weight: u16, italic: bool)
	@(private)
	AFontMatcher_Match_Proc :: #type proc "c" (matcher: rawptr, family_name: cstring, text: [^]u16, text_length: u32, run_length_out: ^u32) -> rawptr
	@(private)
	AFont_GetFontFilePath_Proc :: #type proc "c" (font: rawptr) -> cstring
	@(private)
	AFont_Close_Proc :: #type proc "c" (font: rawptr)

	@(private)
	android_match_font_path :: proc(
		matcher: rawptr,
		match_fn: AFontMatcher_Match_Proc,
		get_path_fn: AFont_GetFontFilePath_Proc,
		close_fn: AFont_Close_Proc,
		sample: []u16,
	) -> string {
		if matcher == nil || match_fn == nil || get_path_fn == nil || close_fn == nil || len(sample) == 0 {
			return ""
		}
		run_len: u32 = 0
		afont := match_fn(matcher, "sans-serif", raw_data(sample), u32(len(sample)), &run_len)
		if afont == nil {return ""}
		defer close_fn(afont)
		c_path := get_path_fn(afont)
		if c_path == nil {return ""}
		path, err := strings.clone_from_cstring(c_path, context.temp_allocator)
		if err != nil {return ""}
		return path
	}

	@(private)
	init_system_fonts :: proc(state: ^State) -> (primary: Font, ok: bool) {
		primary = INVALID_FONT
		primary_path := ""

		fallback_paths := make([dynamic]string, 0, 16, context.temp_allocator)

		if lib, lib_ok := dynlib.load_library("libandroid.so"); lib_ok {
			defer dynlib.unload_library(lib)
			create_fn := cast(AFontMatcher_Create_Proc)dynlib.symbol_address(lib, "AFontMatcher_create")
			destroy_fn := cast(AFontMatcher_Destroy_Proc)dynlib.symbol_address(lib, "AFontMatcher_destroy")
			set_style_fn := cast(AFontMatcher_SetStyle_Proc)dynlib.symbol_address(lib, "AFontMatcher_setStyle")
			match_fn := cast(AFontMatcher_Match_Proc)dynlib.symbol_address(lib, "AFontMatcher_match")
			get_path_fn := cast(AFont_GetFontFilePath_Proc)dynlib.symbol_address(lib, "AFont_getFontFilePath")
			close_fn := cast(AFont_Close_Proc)dynlib.symbol_address(lib, "AFont_close")

			if create_fn != nil && destroy_fn != nil && match_fn != nil && get_path_fn != nil && close_fn != nil {
				matcher := create_fn()
				if matcher != nil {
					defer destroy_fn(matcher)
					if set_style_fn != nil {
						set_style_fn(matcher, 400, false)
					}

					latin_sample := [?]u16{'A', 'a'}
					matched_primary := android_match_font_path(matcher, match_fn, get_path_fn, close_fn, latin_sample[:])
					if matched_primary != "" {
						c_path, err := strings.clone_to_cstring(matched_primary, context.temp_allocator)
						if err == nil {
							if h, hok := try_load_system_font(state, c_path); hok {
								primary = h
								primary_path = matched_primary
							}
						}
					}

					// Query non-emoji script fallbacks via AFontMatcher so Samsung/AOSP system fonts are resolved dynamically.
					script_samples := [?][2]u16{
						{'\u2605', ' '}, // Symbols (★)
						{0xAC00, ' '},   // Hangul (가)
						{0x3042, ' '},   // Hiragana (あ)
						{0x4E2D, ' '},   // CJK (中)
						{0x0627, ' '},   // Arabic (ا)
						{0x05D0, ' '},   // Hebrew (א)
						{0x0905, ' '},   // Devanagari (अ)
						{0x0414, ' '},   // Cyrillic (Д)
						{0x03A9, ' '},   // Greek (Ω)
						{0x0E01, ' '},   // Thai (ก)
					}
					for &sample in script_samples {
						if p := android_match_font_path(matcher, match_fn, get_path_fn, close_fn, sample[:1]); p != "" {
							append(&fallback_paths, p)
						}
					}
				}
			}
		}

		// Last-resort static fallback for Android < API 29 where AFontMatcher is unavailable.
		if primary == INVALID_FONT {
			primaries := [?]string{
				"/system/fonts/RobotoStatic-Regular.ttf",
				"/system/fonts/Roboto-Regular.ttf",
				"/system/fonts/DroidSans.ttf",
			}
			for cand in primaries {
				c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
				if err != nil {continue}
				if h, hok := try_load_system_font(state, c_path); hok {
					primary = h
					primary_path = cand
					break
				}
			}
		}
		if primary == INVALID_FONT {return INVALID_FONT, false}

		attach_system_fallbacks(state, primary, primary_path, fallback_paths[:])
		if state.fonts.font_default == primary {
			state.fonts.font_default = DEFAULT_FONT
		}
		return primary, true
	}
} else when ODIN_OS == .Windows {
	@(private)
	init_system_fonts :: proc(state: ^State) -> (primary: Font, ok: bool) {
		primary = INVALID_FONT
		primary_path := ""
		primaries := [?]string{
			`C:\Windows\Fonts\segoeui.ttf`,
			`C:\Windows\Fonts\arial.ttf`,
		}
		for cand in primaries {
			c_path, err := strings.clone_to_cstring(cand, context.temp_allocator)
			if err != nil {continue}
			if h, hok := try_load_system_font(state, c_path); hok {
				primary = h
				primary_path = cand
				break
			}
		}
		if primary == INVALID_FONT {return INVALID_FONT, false}

		fallbacks := [?]string{
			`C:\Windows\Fonts\seguiemj.ttf`,
			`C:\Windows\Fonts\seguisym.ttf`,
			`C:\Windows\Fonts\YuGothR.ttc`,
			`C:\Windows\Fonts\msyh.ttc`,
			`C:\Windows\Fonts\malgun.ttf`,
		}
		attach_system_fallbacks(state, primary, primary_path, fallbacks[:])
		if state.fonts.font_default == primary {
			state.fonts.font_default = DEFAULT_FONT
		}
		return primary, true
	}
} else {
	@(private)
	init_system_fonts :: proc(_: ^State) -> (Font, bool) {
		return INVALID_FONT, false
	}
}
