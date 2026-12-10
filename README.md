# Sati Phoenix

Sati Phoenix is an immediate-mode GUI library for Odin. Declare your interface each frame, keep application values in your own structs, and use built-in widgets or compose custom ones from layout, interaction, SDF vector shapes, and typography primitives. Sati's standalone [Odin layout package](src/layout/layout.odin) computes geometry, and SDL3 (with an SDL_GPU Vulkan shader pipeline and SDL3_ttf) handles native windows, input, IME, and rendering.

- **[API Reference](docs/api/README.md)** documents the public procedures, config defaults, return values, and lifetimes, alongside [the declaration index](docs/api/declarations.md).
- **[Widget Behavior & Control-Flow Specs](docs/widgets/README.md)** documents standard expected behavior, pointer/keyboard/IME control paths, edge cases, and current gap audits for each widget.

## Using Sati

Import the Odin package in `src/` and build your own application with Odin. Sati
is compiled with the importing application. See [SDL linkage and requirements](vendor/sdl3/README.md).

On Android, the application owns its entry point, manifest, libraries and APK
packaging. The [Android bridge](src/android_bridge/java/org/sati) provides native
text input, selection actions and accessibility for apps that use `SatiActivity`.

## Maintaining Sati

Nushell is only needed for the optional source-check and shader shortcut.
`glslc` is required only when regenerating shaders.

```sh
odin check src -no-entry-point
./build.nu
./build.nu --shaders
odin test src -linker:lld
odin test src/layout -linker:lld
odin test src/renderer -linker:lld
```
