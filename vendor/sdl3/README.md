# Bundled SDL

| Library | Version |
| --- | --- |
| [SDL3](https://github.com/libsdl-org/SDL/tree/release-3.4.20) | 3.4.20 |
| [SDL3_ttf](https://github.com/libsdl-org/SDL_ttf/tree/release-3.2.2) | 3.2.2 |
| [SDL3_image](https://github.com/libsdl-org/SDL_image/tree/release-3.4.8) | 3.4.8 |

The Odin bindings were copied from the local Odin checkout at [`e28f5d1`](https://github.com/odin-lang/Odin/tree/e28f5d1ff420ce2cfd7f1f5a9a91f8b37956445e/vendor/sdl3), with SDL3 updated to 3.4.20. Sati is an Odin source library in `src/`; applications normally import Sati, for example `import sati "../../src"` from a directory under `examples/`. Import these SDL bindings directly only when application code itself needs SDL APIs,.

## Linux x86-64

The archives in `linux-amd64/` link SDL3, SDL3_ttf, and SDL3_image into the executable. No SDL `.so` files need to be distributed with it. The build still links against the system C library, FreeType, and HarfBuzz; SDL uses the system graphics driver, desktop libraries, and optional image codecs.

The Linux SDL3 archive includes [`system-cursors.patch`](system-cursors.patch), a backport of the SDL 3.6 system cursor names and implementations from [SDL commit `e50faf4`](https://github.com/libsdl-org/SDL/commit/e50faf4e6aa48d2684818420201260e0c4caf957), and [`transparent-vulkan.patch`](transparent-vulkan.patch), which enables SDL_GPU transparency on Vulkan surfaces with premultiplied alpha.

To rebuild the Linux bundle, unpack the three releases above and run the following from the Sati root. The rebuild uses CMake, a C compiler, `patch`, `strip`, and the development libraries for the desired desktop, font, and image backends. It patches a copy of the SDL source tree and writes the finished libraries into `linux-amd64/`.

The Linux SDL3 archive also includes [`nonblocking-vulkan-acquire.patch`](nonblocking-vulkan-acquire.patch).
It makes `SDL_AcquireGPUSwapchainTexture` poll for a Vulkan image with a zero
timeout; the blocking SDL API keeps its original behavior. The rebuild
script applies this patch on both targets.

```sh
CMAKE_BUILD_PARALLEL_LEVEL=8 sh vendor/sdl3/rebuild.sh /path/to/SDL /path/to/SDL_ttf /path/to/SDL_image
```

## Windows x86-64

The `.lib` files in `windows-amd64/` contain the SDL code. Odin links it into `demo.exe`, so there are no SDL DLLs to install or copy. The Windows bundle uses SDL_image’s built-in decoders and doesn’t include the Linux transparency change. Windows text rendering uses FreeType, HarfBuzz, PlutoSVG, and PlutoVG; their licenses are in `ttf/`. Sati still needs a graphics driver with Vulkan support.

To cross-build the Windows archives on Linux, use an x86-64 MSVC CMake toolchain and the SDL_ttf release checkout with its `external` submodules initialized. The script builds with the static MSVC runtime.

```sh
SATI_WINDOWS_TOOLCHAIN=/path/to/x64-msvc.cmake \
    sh vendor/sdl3/rebuild.sh /path/to/SDL /path/to/SDL_ttf /path/to/SDL_image
```

Static SDL is the default on the bundled targets. `odin check src -no-entry-point -define:SATI_SYSTEM_SDL=true` checks the package under the system-SDL configuration. For an application built with Odin directly, import Sati from `src/` and pass `-define:SATI_SYSTEM_SDL=true`. Shared mode needs the matching development libraries at build time and the shared libraries at runtime. Stock SDL does not include Sati’s Linux transparency fix. Other platforms use system SDL by default. The checked-in Windows archive and older system SDL builds fall back to the default cursor for unsupported shapes. The rebuild script applies the cursor backport to both bundled targets.
