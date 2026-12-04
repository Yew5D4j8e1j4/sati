# Sati

Sati is an immediate-mode GUI library for Odin. Declare the interface each frame, keep application values in your own structs, and use widgets or compose your own from layout, paint, and interaction primitives. Sati's [Odin layout code](sati/measure_layout.odin) computes geometry for painting and input. SDL3 handles native windows, input, and rendering.

- **[The Sati Book](docs/README.md)** walks through a first program, application state, custom controls, collections, and overlays.
- **[API Reference](docs/api/README.md)** documents the application-facing procedures, configuration, return values, and lifetimes.
- **[Sati Studio](src/layout.odin)** is the interactive demo. Its tabs cover controls, forms, navigation, collections, layout, overlays, graphics, and motion.

From the repository root, run `./build.nu run` with Odin and Nushell. Sati includes [SDL3, SDL3_ttf, and SDL3_image](sati/vendor/sdl3/README.md) for Linux and Windows x86-64. See [Getting started](docs/01-getting-started.md) for platform requirements and a complete first program.
