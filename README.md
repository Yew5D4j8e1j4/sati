# Sati Phoenix

Sati Phoenix is an immediate-mode GUI library for Odin. Declare your interface each frame, keep application values in your own structs, and use built-in widgets or compose custom ones from layout, interaction, SDF vector shapes, and typography primitives. Sati's standalone [Odin layout package](src/layout/layout.odin) computes geometry, and SDL3 (with an SDL_GPU Vulkan shader pipeline and SDL3_ttf) handles native windows, input, IME, and rendering.

- **[API Reference](docs/api/README.md)** documents the public procedures, config defaults, return values, and lifetimes, alongside [the declaration index](docs/api/declarations.md).
- **[Widget Behavior & Control-Flow Specs](docs/widgets/README.md)** documents standard expected behavior, pointer/keyboard/IME control paths, edge cases, and current gap audits for each widget.
- **[Gmail demo](examples/gmail)** is an optional offline UI example with interactive mail fixtures.
- **[Card canvas](examples/card_canvas)** is a desktop demo of an endless animated grid.

## Quick start

Sati is an Odin source library in [`src/`](src), not a prebuilt archive. Applications import that directory (for example, `import sati "../../src"` from a folder under `examples/`). The build script validates the library source without creating a binary. Run commands from the repository root (requires [Odin](https://odin-lang.org/) and [Nushell](https://www.nushell.sh/); bundles [SDL3, SDL3_ttf, and SDL3_image](vendor/sdl3/README.md) for Linux and Windows x86-64):

```sh
nu build.nu                    # Validate src with odin check; creates no binary
./build.nu run --gmail_demo   # Build ./gmail_demo and launch it
./build.nu run --card_canvas  # Scroll to zoom, drag to pan, click to send a colour wave
nu build.nu --shaders          # Recompile bundled Vulkan shaders, then validate src
nu build.nu --shared-sdl       # Validate with the system-SDL configuration
odin test src/layout -linker:lld
odin test src -linker:lld
```

Omit `run` to build without launching. The executables are written beside `build.nu`. Pass `--shared-sdl` with an example to link against the system SDL libraries.

## Android

The Gmail demo is the Android target. Set `ANDROID_HOME` to an SDK with Android API 36, build-tools 36.0.0 and NDK 28.2.13676358. Use JDK 17 and put Odin on your `PATH`.

```sh
python3 examples/gmail/android/build.py --abi arm64-v8a
python3 examples/gmail/android/build.py --abi x86_64 --run # emulator
```

The debug-signed APK is written beside `build.nu` as `sati-demo-<abi>.apk`. SDL downloads and the debug keystore are cached under `${XDG_CACHE_HOME:-$HOME/.cache}/sati/android`.
