#!/bin/sh
# Rebuild the bundled static libraries from the pinned upstream release trees.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ "$#" -ne 3 ] || [ "$(uname -sm)" != "Linux x86_64" ]; then
	printf 'Usage on Linux x86-64: sh %s /path/to/SDL /path/to/SDL_ttf /path/to/SDL_image\n' "$0" >&2
	exit 2
fi

check_version() {
	version=$(awk -v prefix="$2" '
		$1 == "#define" && $2 == prefix "_MAJOR_VERSION" { major = $3 }
		$1 == "#define" && $2 == prefix "_MINOR_VERSION" { minor = $3 }
		$1 == "#define" && $2 == prefix "_MICRO_VERSION" { micro = $3 }
		END { print major "." minor "." micro }
	' "$1")
	if [ "$version" != "$3" ]; then
		printf 'Expected %s %s, found %s in %s\n' "$2" "$3" "$version" "$1" >&2
		exit 1
	fi
}

check_version "$1/include/SDL3/SDL_version.h" SDL 3.4.20
check_version "$2/include/SDL3_ttf/SDL_ttf.h" SDL_TTF 3.2.2
check_version "$3/include/SDL3_image/SDL_image.h" SDL_IMAGE 3.4.8

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

compile() {
	source=$1
	build=$2
	shift 2
	if [ -n "${SATI_WINDOWS_TOOLCHAIN:-}" ]; then
		set -- "-DCMAKE_TOOLCHAIN_FILE=$SATI_WINDOWS_TOOLCHAIN" -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded "$@"
	fi
	cmake -S "$source" -B "$tmp/$build" -DCMAKE_BUILD_TYPE=Release "$@"
	cmake --build "$tmp/$build"
}

cp -R "$1" "$tmp/SDL"
sdl_source="$tmp/SDL"
patch --batch --fuzz=0 -s -d "$sdl_source" -p1 < "$here/system-cursors.patch"
if [ -z "${SATI_WINDOWS_TOOLCHAIN:-}" ]; then
	patch --batch --fuzz=0 -s -d "$sdl_source" -p1 < "$here/transparent-vulkan.patch"
fi
patch --batch --fuzz=0 -s -d "$sdl_source" -p1 < "$here/nonblocking-vulkan-acquire.patch"
compile "$sdl_source" sdl-build -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TESTS=OFF -DSDL_TEST_LIBRARY=OFF

if [ -n "${SATI_WINDOWS_TOOLCHAIN:-}" ]; then
	compile "$2" ttf-build -DSDL3_DIR="$tmp/sdl-build" -DBUILD_SHARED_LIBS=OFF \
		-DSDLTTF_VENDORED=ON -DSDLTTF_SAMPLES=OFF
	compile "$3" image-build -DSDL3_DIR="$tmp/sdl-build" -DBUILD_SHARED_LIBS=OFF \
		-DSDLIMAGE_VENDORED=OFF -DSDLIMAGE_SAMPLES=OFF -DSDLIMAGE_TESTS=OFF \
		-DSDLIMAGE_PNG_LIBPNG=OFF -DSDLIMAGE_AVIF=OFF -DSDLIMAGE_TIF=OFF -DSDLIMAGE_WEBP=OFF
	mkdir -p "$here/windows-amd64"
	install -m 644 "$tmp/sdl-build/SDL3-static.lib" "$tmp/ttf-build/SDL3_ttf-static.lib" \
		"$tmp/image-build/SDL3_image-static.lib" "$here/windows-amd64/"
else
	compile "$2" ttf-build -DSDL3_DIR="$tmp/sdl-build" -DBUILD_SHARED_LIBS=OFF \
		-DSDLTTF_VENDORED=OFF -DSDLTTF_SAMPLES=OFF
	compile "$3" image-build -DSDL3_DIR="$tmp/sdl-build" -DBUILD_SHARED_LIBS=OFF \
		-DSDLIMAGE_VENDORED=OFF -DSDLIMAGE_SAMPLES=OFF -DSDLIMAGE_TESTS=OFF -DSDLIMAGE_JXL=ON
	strip -g "$tmp/sdl-build/libSDL3.a" "$tmp/ttf-build/libSDL3_ttf.a" "$tmp/image-build/libSDL3_image.a"
	mkdir -p "$here/linux-amd64"
	install -m 644 "$tmp/sdl-build/libSDL3.a" "$tmp/ttf-build/libSDL3_ttf.a" \
		"$tmp/image-build/libSDL3_image.a" "$here/linux-amd64/"
fi
