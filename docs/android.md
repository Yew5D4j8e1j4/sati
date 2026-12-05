# Android demo

The Sati demo runs under SDL3's stock `SDLActivity`. The build uses Odin to cross-compile `examples/demo` as `libmain.so`, then packages it with SDL3, SDL3_ttf and SDL3_image in a debug-signed APK. Sati still renders with SDL_GPU and Vulkan.

## Build on Linux

Install an Android-capable Odin compiler (this build uses the `dev-2026-12` toolchain), Python 3.8 or newer, JDK 17, and the Android SDK command-line tools. Set `ANDROID_HOME` to the SDK directory and make `java` and `keytool` available through `JAVA_HOME` or `PATH`. Install these SDK packages:

```sh
sdkmanager "platforms;android-36" "build-tools;36.0.0" "ndk;28.2.13676358" "platform-tools"
```

From the repository root:

```sh
python3 examples/demo/android/build.py                         # arm64 phone APK
python3 examples/demo/android/build.py --run                   # install and launch via adb
python3 examples/demo/android/build.py --abi x86_64 --run      # x86-64 emulator or device
```

The first build downloads the pinned SDL Android releases from GitHub. The APK, SDL downloads, and local debug signing key live under `examples/demo/android/build/`. Set `ODIN_ANDROID_NDK` to use an NDK installed elsewhere. `--run` requires an emulator or a device with USB or wireless debugging enabled.

The APK requires Android 10 (API 29) or newer and a Vulkan implementation that supports SDL_GPU. The upstream SDL3_ttf 3.2.2 Android binary has 4 KB ELF segment alignment, so a 16 KB page-size device may need Android's 16 KB compatibility mode.

The demo uses an opaque window and density-independent layout, with padding for the system bars and display cutouts. Touch input is not routed to Sati controls in this build.

The APK strips and compresses the native libraries. Android extracts them on install. The built-in font and shaders are embedded in `libmain.so`.
