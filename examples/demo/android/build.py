#!/usr/bin/env python3
"""Build the SDLActivity-based Sati demo APK with the Android SDK tools."""

import argparse
import hashlib
from io import BytesIO
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.request import urlopen
from zipfile import ZIP_DEFLATED, ZipFile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BUILD = HERE / "build"
MIN_API = "29"
TARGET_API = "36"
BUILD_TOOLS = "36.0.0"
NDK_VERSION = "28.2.13676358"
TARGETS = {"arm64-v8a": "linux_arm64", "x86_64": "linux_amd64"}
SDL_RELEASES = (
    ("SDL", "SDL3", "3.4.20", "535320e58f3bd7235b3e15f940595cdeeb9b8c0aa6b3810ff127345e3567d4da"),
    ("SDL_ttf", "SDL3_ttf", "3.2.2", "48e534daf88eec5c7f0c95fa6ca0e8a5f38f5fc7276824573131cebc403ee14c"),
    ("SDL_image", "SDL3_image", "3.4.8", "275bf00a3b74da31df80fe98b194489e150ebd5efb70f04bf3b938bd51a112a9"),
)


def sdk_path():
    for name in ("ANDROID_HOME", "ANDROID_SDK_ROOT", "ODIN_ANDROID_SDK"):
        if value := os.environ.get(name):
            return Path(value).expanduser().resolve()
    raise SystemExit("Set ANDROID_HOME to your Android SDK directory.")


def require(path):
    if not path.exists():
        raise SystemExit(f"Missing {path}. See docs/android.md for toolchain setup.")
    return path


def run(*command, env=None):
    subprocess.run(command, cwd=ROOT, env=env, check=True)


def sdl_package(repo, library, version, checksum):
    filename = f"{library}-devel-{version}-android.zip"
    cached = BUILD / filename
    if not cached.exists():
        url = f"https://github.com/libsdl-org/{repo}/releases/download/release-{version}/{filename}"
        print(f"Downloading {filename}", flush=True)
        with tempfile.TemporaryDirectory(dir=BUILD) as temp:
            download = Path(temp) / filename
            with urlopen(url, timeout=60) as response, download.open("wb") as output:
                shutil.copyfileobj(response, output)
            if hashlib.sha256(download.read_bytes()).hexdigest() != checksum:
                raise SystemExit(f"Checksum mismatch for {filename}.")
            download.replace(cached)
    content = cached.read_bytes()
    if hashlib.sha256(content).hexdigest() != checksum:
        raise SystemExit(f"Checksum mismatch for {cached}. Remove it and retry.")
    with ZipFile(BytesIO(content)) as package:
        return ZipFile(BytesIO(package.read(f"{library}-{version}.aar")))


def debug_key(keytool):
    keystore = BUILD / "debug.keystore"
    if not keystore.exists():
        run(keytool, "-genkeypair", "-keystore", keystore,
            "-storepass", "android", "-keypass", "android", "-alias", "androiddebugkey",
            "-dname", "CN=Android Debug,O=Android,C=US", "-keyalg", "RSA",
            "-keysize", "2048", "-validity", "10000")
    return keystore


def build_apk(abi, sdk):
    tools = sdk / "build-tools" / BUILD_TOOLS
    aapt2, d8, zipalign, apksigner = (
        require(tools / name) for name in ("aapt2", "d8", "zipalign", "apksigner")
    )
    android_jar = require(sdk / "platforms" / f"android-{TARGET_API}" / "android.jar")
    ndk = Path(os.environ.get("ODIN_ANDROID_NDK", sdk / "ndk" / NDK_VERSION)).expanduser().resolve()
    require(ndk / "source.properties")
    strip = require(ndk / "toolchains" / "llvm" / "prebuilt" / "linux-x86_64" / "bin" / "llvm-strip")
    java_home = os.environ.get("JAVA_HOME")
    keytool = require(Path(java_home) / "bin" / "keytool") if java_home else shutil.which("keytool")
    if not keytool:
        raise SystemExit("Install a JDK or set JAVA_HOME.")

    env = {**os.environ, "ODIN_ANDROID_NDK": str(ndk)}
    BUILD.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        stage = Path(temp)
        native = stage / "native"
        native.mkdir()
        classes = stage / "classes.jar"
        for repo, library, version, checksum in SDL_RELEASES:
            with sdl_package(repo, library, version, checksum) as aar:
                basename = f"lib{library}.so"
                path = f"prefab/modules/{library}-shared/libs/android.{abi}/{basename}"
                (native / basename).write_bytes(aar.read(path))
                if library == "SDL3":
                    classes.write_bytes(aar.read("classes.jar"))

        run("odin", "build", "examples/demo", f"-target:{TARGETS[abi]}", "-subtarget:android",
            f"-minimum-os-version:{MIN_API}", "-build-mode:shared", "-o:speed",
            f'-extra-linker-flags:-L"{native}"', f"-out:{native / 'libmain.so'}", env=env)
        libraries = sorted(native.glob("*.so"))
        run(strip, "--strip-unneeded", *libraries)
        run(d8, "--lib", android_jar, "--min-api", MIN_API, "--output", stage, classes)

        unaligned = stage / "unaligned.apk"
        aligned = stage / "aligned.apk"
        signed = stage / "signed.apk"
        apk = BUILD / f"sati-demo-{abi}.apk"
        run(aapt2, "link", "-I", android_jar, "--manifest", HERE / "AndroidManifest.xml",
            "--min-sdk-version", MIN_API, "--target-sdk-version", TARGET_API, "-o", unaligned)
        # SDLActivity loads extracted native libraries (see the manifest).
        with ZipFile(unaligned, "a", compression=ZIP_DEFLATED) as package:
            for dex in sorted(stage.glob("classes*.dex")):
                package.write(dex, dex.name)
            for library in libraries:
                package.write(library, f"lib/{abi}/{library.name}")
            for license_file in (
                ROOT / "assets" / "Inter-LICENSE.txt",
                *sorted((ROOT / "vendor" / "sdl3").rglob("LICENSE*.txt")),
            ):
                package.write(license_file, f"assets/notices/{license_file.relative_to(ROOT).as_posix()}")
        run(zipalign, "-P", "16", "-f", "4", unaligned, aligned)
        run(apksigner, "sign", "--ks", debug_key(keytool), "--ks-pass", "pass:android",
            "--out", signed, aligned)
        run(apksigner, "verify", signed)
        signed.replace(apk)
    return apk


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--abi", choices=TARGETS, default="arm64-v8a")
    parser.add_argument("--run", action="store_true", help="install and start with adb")
    args = parser.parse_args()

    sdk = sdk_path()
    apk = build_apk(args.abi, sdk)
    print(f"Built {apk}", flush=True)
    if args.run:
        adb = require(sdk / "platform-tools" / "adb")
        run(adb, "install", "-r", apk)
        run(adb, "shell", "am", "start", "-n", "org.satiphoenix.demo/org.libsdl.app.SDLActivity")


if __name__ == "__main__":
    main()
