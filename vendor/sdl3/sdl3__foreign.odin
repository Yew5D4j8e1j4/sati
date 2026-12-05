package sdl3

SDL3_WASM_LIB :: #config(SDL3_WASM_LIB, "env.o")
SDL3_BUNDLED :: ODIN_ARCH == .amd64 &&
	ODIN_PLATFORM_SUBTARGET != .Android &&
	(ODIN_OS == .Linux || ODIN_OS == .Windows) &&
	!#config(SATI_SYSTEM_SDL, false)

when ODIN_ARCH == .wasm32 || ODIN_ARCH == .wasm64p32 {
	@(export) foreign import lib { SDL3_WASM_LIB }
} else when SDL3_BUNDLED && ODIN_OS == .Linux {
	@(export) foreign import lib {"linux-amd64/libSDL3.a", "system:dl", "system:pthread", "system:m"}
} else when SDL3_BUNDLED && ODIN_OS == .Windows {
	@(export) foreign import lib {
		"windows-amd64/SDL3-static.lib",
		"system:kernel32.lib", "system:user32.lib", "system:gdi32.lib",
		"system:winmm.lib", "system:imm32.lib", "system:ole32.lib", "system:oleaut32.lib",
		"system:version.lib", "system:uuid.lib", "system:advapi32.lib", "system:setupapi.lib",
		"system:shell32.lib", "system:dinput8.lib",
	}
} else when ODIN_OS == .Windows {
	@(export) foreign import lib "system:SDL3.lib"
} else {
	@(export) foreign import lib { "system:SDL3" }
}
