#!/usr/bin/env python3
"""Build the SDLActivity-based Sati demo APK with the Android SDK tools."""

import argparse
import hashlib
from io import BytesIO
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
from urllib.request import urlopen
from zipfile import ZIP_DEFLATED, ZipFile
import zlib


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
GMAIL = HERE.parent.relative_to(ROOT)
ASSETS = ROOT / GMAIL / "assets"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "sati" / "android"
ACTIVITY = "org.satiphoenix.demo/org.sati.SatiActivity"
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
        raise SystemExit(f"Missing {path}. See README.md for Android toolchain setup.")
    return path


def run(*command, env=None):
    subprocess.run(command, cwd=ROOT, env=env, check=True)


def sdl_package(repo, library, version, checksum):
    filename = f"{library}-devel-{version}-android.zip"
    cached = CACHE / filename
    if not cached.exists():
        url = f"https://github.com/libsdl-org/{repo}/releases/download/release-{version}/{filename}"
        print(f"Downloading {filename}", flush=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as temp:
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
    keystore = CACHE / "debug.keystore"
    if not keystore.exists():
        run(keytool, "-genkeypair", "-keystore", keystore,
            "-storepass", "android", "-keypass", "android", "-alias", "androiddebugkey",
            "-dname", "CN=Android Debug,O=Android,C=US", "-keyalg", "RSA",
            "-keysize", "2048", "-validity", "10000")
    return keystore


def make_square_icon(src_png: Path, dst_png: Path, pad_ratio: float = 0.0):
    """Pad an 8-bit RGBA PNG into a square transparent-background PNG."""
    raw = src_png.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"Invalid PNG: {src_png}")
    pos = 8
    w = h = bit_depth = color_type = 0
    idat = bytearray()
    while pos + 8 <= len(raw):
        length = struct.unpack(">I", raw[pos:pos + 4])[0]
        ctype = raw[pos + 4:pos + 8]
        data = raw[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, bit_depth, color_type = struct.unpack(">IIBB", data[:10])
            if bit_depth != 8 or color_type != 6:
                raise SystemExit(f"Expected 8-bit RGBA PNG for {src_png}, got depth={bit_depth} type={color_type}")
        elif ctype == b"IDAT":
            idat.extend(data)
        elif ctype == b"IEND":
            break
    decompressed = zlib.decompress(bytes(idat))
    bpp = 4
    stride = w * bpp
    rows = []
    prev = bytearray(stride)
    idx = 0
    for _ in range(h):
        ftype = decompressed[idx]
        idx += 1
        scan = bytearray(decompressed[idx:idx + stride])
        idx += stride
        if ftype == 1:
            for i in range(bpp, stride):
                scan[i] = (scan[i] + scan[i - bpp]) & 0xFF
        elif ftype == 2:
            for i in range(stride):
                scan[i] = (scan[i] + prev[i]) & 0xFF
        elif ftype == 3:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(stride):
                a = scan[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                scan[i] = (scan[i] + pr) & 0xFF
        rows.append(bytes(scan))
        prev = scan

    base = max(w, h)
    side = int(round(base * (1.0 + 2.0 * pad_ratio)))
    if side % 2 == 1:
        side += 1
    ox = (side - w) // 2
    oy = (side - h) // 2
    out_raw = bytearray()
    empty_row = b"\x00" + (b"\x00" * (side * 4))
    left_pad = b"\x00" * (ox * 4)
    right_pad = b"\x00" * ((side - ox - w) * 4)
    for y in range(side):
        if y < oy or y >= oy + h:
            out_raw.extend(empty_row)
        else:
            out_raw.append(0)
            out_raw.extend(left_pad)
            out_raw.extend(rows[y - oy])
            out_raw.extend(right_pad)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", side, side, 8, 6, 0, 0, 0)
    png_bytes = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(out_raw), 6)) + chunk(b"IEND", b"")
    dst_png.parent.mkdir(parents=True, exist_ok=True)
    dst_png.write_bytes(png_bytes)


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
    javac = require(Path(java_home) / "bin" / "javac") if java_home else shutil.which("javac")
    if not keytool or not javac:
        raise SystemExit("Install a JDK or set JAVA_HOME.")

    env = {**os.environ, "ODIN_ANDROID_NDK": str(ndk)}
    CACHE.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="sati-android-") as temp:
        stage = Path(temp)
        native = stage / "native"
        native.mkdir()
        classes = stage / "classes.jar"
        for repo, library, version, checksum in SDL_RELEASES:
            with sdl_package(repo, library, version, checksum) as aar:
                basename = f"lib{library}.so"
                custom_so = ROOT / "vendor" / "sdl3" / f"android-{abi}" / basename
                if custom_so.exists():
                    shutil.copy2(custom_so, native / basename)
                else:
                    path = f"prefab/modules/{library}-shared/libs/android.{abi}/{basename}"
                    (native / basename).write_bytes(aar.read(path))
                if library == "SDL3":
                    classes.write_bytes(aar.read("classes.jar"))

        run("odin", "build", GMAIL, f"-target:{TARGETS[abi]}", "-subtarget:android",
            f"-minimum-os-version:{MIN_API}", "-build-mode:shared", "-o:speed",
            f'-extra-linker-flags:-L"{native}"', f"-out:{native / 'libmain.so'}", env=env)
        libraries = sorted(native.glob("*.so"))
        run(strip, "--strip-unneeded", *libraries)
        java_src_dir = require(ROOT / "src" / "android_bridge" / "java" / "org" / "sati")
        java_sources = sorted(java_src_dir.glob("*.java"))
        d8_inputs = [classes]
        if java_sources:
            java_classes = stage / "java_classes"
            java_classes.mkdir()
            run(javac, "-source", "17", "-target", "17", "-cp", f"{android_jar}:{classes}",
                "-d", java_classes, *java_sources)
            d8_inputs.extend(sorted(java_classes.rglob("*.class")))
        run(d8, "--lib", android_jar, "--min-api", MIN_API, "--output", stage, *d8_inputs)

        unaligned = stage / "unaligned.apk"
        aligned = stage / "aligned.apk"
        signed = stage / "signed.apk"
        apk = ROOT / f"sati-demo-{abi}.apk"
        res_dir = stage / "res"
        icon_dir = res_dir / "mipmap-xxxhdpi"
        anydpi_dir = res_dir / "mipmap-anydpi-v26"
        anydpi_dir.mkdir(parents=True, exist_ok=True)
        src_icon = ASSETS / "magik.jpg"
        if src_icon.exists():
            icon_png = src_icon
            if src_icon.suffix.lower() in (".jpg", ".jpeg"):
                icon_png = stage / "icon_src.png"
                run("magick", src_icon, "-auto-orient", f"png32:{icon_png}")
            make_square_icon(icon_png, icon_dir / "ic_launcher.png", pad_ratio=0.0)
            make_square_icon(icon_png, icon_dir / "ic_launcher_foreground.png", pad_ratio=0.18)
        else:
            # Minimal fallback 64x64 RGBA icon.
            fallback_icon = stage / "fallback_icon.png"
            s = 64
            raw = bytearray()
            for y in range(s):
                raw.append(0)
                for x in range(s):
                    dx, dy = x - s // 2, y - s // 2
                    if dx * dx + dy * dy <= (s // 2 - 4) ** 2:
                        raw.extend((0x5C, 0x6B, 0xC0, 0xFF))
                    else:
                        raw.extend((0, 0, 0, 0))
            def _chunk(tag: bytes, payload: bytes) -> bytes:
                return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
            ihdr = struct.pack(">IIBBBBB", s, s, 8, 6, 0, 0, 0)
            fallback_icon.write_bytes(b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + _chunk(b"IEND", b""))
            make_square_icon(fallback_icon, icon_dir / "ic_launcher.png", pad_ratio=0.0)
            make_square_icon(fallback_icon, icon_dir / "ic_launcher_foreground.png", pad_ratio=0.18)
        (anydpi_dir / "ic_launcher.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@android:color/transparent" />\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
            '</adaptive-icon>\n',
            encoding="utf-8",
        )
        res_zip = stage / "res.zip"
        run(aapt2, "compile", "--dir", res_dir, "-o", res_zip)
        run(aapt2, "link", "-I", android_jar, "--manifest", HERE / "AndroidManifest.xml",
            "--min-sdk-version", MIN_API, "--target-sdk-version", TARGET_API, "-o", unaligned, res_zip)
        # SDLActivity loads extracted native libraries (see the manifest).
        with ZipFile(unaligned, "a", compression=ZIP_DEFLATED) as package:
            for dex in sorted(stage.glob("classes*.dex")):
                package.write(dex, dex.name)
            for library in libraries:
                package.write(library, f"lib/{abi}/{library.name}")
            logo = ASSETS / "Google-G-Sign-In.png"
            package.write(logo, f"assets/{logo.relative_to(ROOT).as_posix()}")
            for license_file in (
                *sorted((ROOT / "vendor" / "sdl3").rglob("LICENSE*.txt")),
                *sorted(ASSETS.glob("*-LICENSE.txt")),
            ):
                if license_file.exists():
                    package.write(license_file, f"assets/notices/{license_file.relative_to(ROOT).as_posix()}")
        run(zipalign, "-P", "16", "-f", "4", unaligned, aligned)
        run(apksigner, "sign", "--ks", debug_key(keytool), "--ks-pass", "pass:android",
            "--out", signed, aligned)
        run(apksigner, "verify", signed)
        with tempfile.NamedTemporaryFile(dir=ROOT, prefix=".sati-apk-", delete=False) as output:
            staged_apk = Path(output.name)
        try:
            shutil.copyfile(signed, staged_apk)
            staged_apk.replace(apk)
        finally:
            staged_apk.unlink(missing_ok=True)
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
        run(adb, "shell", "am", "start", "-n", ACTIVITY)


if __name__ == "__main__":
    main()
