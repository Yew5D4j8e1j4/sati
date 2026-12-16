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

The [KDE widget showcase](examples/kde_showcase/README.md) exercises the separate
[widget kit](src/widgets_kde.odin). Run it with `odin run examples/kde_showcase`. Its
README has screenshot and pointer replay commands.

Run the interactive [widget gallery](examples/widgets/main.odin) from the
repository root:

```sh
odin run examples/widgets -linker:lld
```

The gallery has Controls, Text, Collections, and Overlays tabs. Try selecting
a table row and sorting a column, or opening a dropdown inside the modal and
using Tab, Shift+Tab, and Escape.

Source checks and tests run directly with Odin. Regenerating shaders requires
Nushell and `glslc`.

```sh
odin check src -no-entry-point
odin check src -no-entry-point -define:SATI_SYSTEM_SDL=true
nu shaders.nu
odin test src -linker:lld
odin test src/layout -linker:lld
odin test src/renderer -linker:lld
```
