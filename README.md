# Sati Phoenix

Sati Phoenix is an immediate-mode GUI library for Odin. Declare your interface each frame, keep application values in your own structs, and use built-in widgets or compose custom ones from layout, interaction, SDF vector shapes, and typography primitives. Sati's standalone [Odin layout package](src/layout/layout.odin) computes geometry, and SDL3 (with an SDL_GPU Vulkan shader pipeline and SDL3_ttf) handles native windows, input, IME, and rendering.

- **[The Sati Book](docs/README.md)** walks through getting started, frame identity & state, controls, collections, overlays & drag-and-drop, painting & motion, runtime integration, and a searchable inventory app.
- **[API Reference](docs/api/README.md)** documents the public procedures, config defaults, return values, and lifetimes, alongside [the declaration index](docs/api/declarations.md).
- **[Widget Behavior & Control-Flow Specs](docs/widgets/README.md)** documents standard expected behavior, pointer/keyboard/IME control paths, edge cases, and current gap audits for each widget.
- **[Demo Application](examples/demo)** showcases four interactive tabs: controls & scrolling, a 10,000-row virtual table, a collapsible tree view, and composed inputs with internal/OS drag-and-drop and a right-click context menu.

## Quick start

The `sati` package lives in [`src/`](src). Run these commands from the repository root (requires [Odin](https://odin-lang.org/) and [Nushell](https://www.nushell.sh/); bundles [SDL3, SDL3_ttf, and SDL3_image](vendor/sdl3/README.md) for Linux and Windows x86-64):

```sh
nu build.nu run              # Build and launch ./demo
odin test src/layout -linker:lld
odin test src -linker:lld
```

See [Getting started](docs/01-getting-started.md) for platform requirements, build flags, and a complete first program.

See [Android demo](docs/android.md) to build and install the APK.
